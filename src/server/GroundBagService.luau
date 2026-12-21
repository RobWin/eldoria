--!nonstrict
--[[
	Eldoria-owned ground bags, server service (L7b-2, ADR 0021). A dead body or a bag is ONE container
	holding several items. Items are taken ONE BY ONE (pickupOne); "take all" (pickupAll) exists only
	when the collector's own inventory is empty (isInventoryEmpty). These two operations are the API
	the later two-inventory UI (G4) will call; the interim prompt trigger uses `trigger`.

	No top-level game/service access and no import side effects: every effect is injected through
	`deps` (inventory grant/drain, notify, clock, timers, visual factory, player queries). The
	module does not require the Port or any Roblox module; the production wiring is in
	EldoriaServer.server.luau. Bags are session-only and lost when the server ends. Server
	authoritative: clients never name a bag, an item or a count.

	deps:
	  core            Eldoria.GroundBagCore (normalize, planEviction, ttlFor, applyPickup)
	  addUpTo(player, itemId, n) -> placed count
	  drainForDeath(player, starters, equippedIds) -> basket
	  notify(player, text)
	  resync(player)
	  now() -> seconds
	  delay(seconds, fn) -> handle; cancel(handle)
	  makeVisual(position, kind, handlers) -> object with :Destroy(); handlers = { onTrigger(player), onGone() }
	  isAlive(player), rootPosition(player) -> {x,y,z}|vector|nil, itemKnown(itemId)
	  isInventoryEmpty(player)
	  tryAcquire(player, now) -> boolean (per-player cooldown), forgetCooldown(player)
	  warn(text) (optional)
	  fits(player, itemId) -> number (optional): units of itemId that fit right now; only "> 0" is used
	    by the interim prompt (`trigger`) to skip entries that cannot fit (access checks run first, at
	    most MAX_FITS_PER_TRIGGER ids are probed, warnings are rate limited). Absent = the prompt takes
	    the first id in order (current behaviour). The production wiring comes with G2b-2b.
]]

local GroundBagService = {}
GroundBagService.__index = GroundBagService

-- Prompt MaxActivationDistance is 8; the server allows a little slack for latency.
GroundBagService.PICKUP_RANGE = 10
-- Bounded work per prompt trigger and a warn rate limit (seconds, from the injected clock).
GroundBagService.MAX_FITS_PER_TRIGGER = 16
GroundBagService.WARN_INTERVAL = 10

local KINDS = { death = true, drop = true, spill = true }

type Position = { x: number, y: number, z: number }

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function readPosition(p: any): Position?
	local kind = type(p)
	if (kind == "table" or kind == "vector") and finite(p.x) and finite(p.y) and finite(p.z) then
		return { x = p.x, y = p.y, z = p.z }
	end
	return nil
end

local function sortedIds(basket: { [string]: number }): { string }
	local ids: { string } = {}
	for id in basket do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

function GroundBagService.new(deps: any)
	assert(type(deps) == "table", "deps required")
	for _, name in
		{
			"core",
			"addUpTo",
			"drainForDeath",
			"notify",
			"resync",
			"now",
			"delay",
			"cancel",
			"makeVisual",
			"isAlive",
			"rootPosition",
			"itemKnown",
			"isInventoryEmpty",
			"tryAcquire",
			"forgetCooldown",
		}
	do
		assert(deps[name] ~= nil, "GroundBagService dependency missing: " .. name)
	end
	local self = setmetatable({}, GroundBagService)
	self.deps = deps
	self.bags = {} :: { [number]: any }
	self.nextId = 1
	self.down = false
	self.lastWarnAt = nil :: number?
	return self
end

-- Rate-limited warning for client-triggerable paths: at most one per WARN_INTERVAL seconds.
function GroundBagService:_warnLimited(text: string)
	local okNow, now = pcall(self.deps.now)
	if okNow and type(now) == "number" then
		local last = self.lastWarnAt
		if last ~= nil and now - last < GroundBagService.WARN_INTERVAL then
			return
		end
		self.lastWarnAt = now
	end
	self:_warn(text)
end

function GroundBagService:_warn(text: string)
	local w = self.deps.warn
	if w ~= nil then
		w(text)
	end
end

-- Count of live bags (for tests and diagnostics).
function GroundBagService:count(): number
	local n = 0
	for _ in self.bags do
		n += 1
	end
	return n
end

-- G3b-1: live bags of one owner and kind (kind nil = every kind). Used by the drop command for the
-- per-owner drop-bag cap; ownerUserId stays metadata for access (anyone in range may loot).
function GroundBagService:countLive(ownerUserId: any, kind: any): number
	local n = 0
	for _, bag in self.bags do
		if bag.ownerUserId == ownerUserId and (kind == nil or bag.kind == kind) and not bag.gone then
			n += 1
		end
	end
	return n
end

-- Copy of a bag's basket, or nil when the bag does not exist.
function GroundBagService:contents(bagId: number): { [string]: number }?
	local bag = self.bags[bagId]
	if bag == nil then
		return nil
	end
	return table.clone(bag.basket)
end

function GroundBagService:_remove(bagId: number, destroyVisual: boolean)
	local bag = self.bags[bagId]
	if bag == nil then
		return
	end
	self.bags[bagId] = nil
	if bag.timer ~= nil then
		pcall(self.deps.cancel, bag.timer)
		bag.timer = nil
	end
	bag.gone = true
	if destroyVisual and bag.visual ~= nil then
		pcall(function()
			bag.visual:Destroy()
		end)
	end
end

-- Returns ok, cutEntries (entries cut by the 64-entry cap: the caller keeps them), bagId.
-- An empty basket spawns nothing (ok = true, no bagId). On ok = false nothing was spawned and the
-- caller still owns the whole basket. ownerUserId is metadata only: _checkAccess never reads it, so
-- anyone in range may loot any bag (death, drop or spill). When the 40-bag cap is reached the core
-- evicts spill bags first, then drop bags, then death bodies; a spill or drop bag never evicts a
-- death body (G2b-2b-3b): when only death bodies could make room the spawn is REFUSED (ok = false,
-- the visual is destroyed, nothing is evicted) and the caller keeps the basket (spill re-queues).
function GroundBagService:spawnBag(
	position: any,
	basket: any,
	kind: any,
	ownerUserId: any
): (boolean, { [string]: number }, number?)
	local deps = self.deps
	local pos = readPosition(position)
	if self.down or pos == nil or type(kind) ~= "string" or KINDS[kind] ~= true then
		return false, {}, nil
	end
	local kept, cut = deps.core.normalize(basket, deps.itemKnown)
	if next(kept) == nil then
		return true, cut, nil
	end
	local bagId = self.nextId
	-- The id is consumed before the visual exists: a refused or failed spawn must never share its id with a later bag,
	-- because the discarded visual's Destroying handler may still fire later and would otherwise remove that bag.
	self.nextId += 1
	local createdAt = deps.now()
	-- Visual first: when it fails nothing was changed.
	local handlers = {
		onTrigger = function(player: any)
			self:trigger(player, bagId)
		end,
		onGone = function()
			local bag = self.bags[bagId]
			if bag ~= nil then
				self:_warn("[GroundBag] bag " .. bagId .. " destroyed externally; its items are lost")
				self:_remove(bagId, false)
			end
		end,
	}
	local okVisual, visual = pcall(deps.makeVisual, pos, kind, handlers, ownerUserId, bagId)
	if not okVisual or visual == nil then
		return false, {}, nil
	end
	-- Everything that can throw is evaluated before any state changes; on failure the visual is
	-- destroyed and the caller rolls its drain back.
	local live: { any } = {}
	for id, bag in self.bags do
		table.insert(live, { id = id, createdAt = bag.createdAt, kind = bag.kind })
	end
	local okPlan, evictIds, refusal =
		pcall(deps.core.planEviction, live, { id = bagId, createdAt = createdAt, kind = kind })
	local okTtl, ttl = pcall(deps.core.ttlFor, kind)
	if not okPlan or not okTtl or type(evictIds) ~= "table" then
		pcall(function()
			visual:Destroy()
		end)
		if okPlan and refusal == "refused" then
			self:_warnLimited(
				"[GroundBag] bag cap reached; " .. kind .. " bag refused (death bodies are kept)"
			)
		end
		return false, {}, nil
	end
	for _, evictId in evictIds do
		local old = self.bags[evictId]
		if old ~= nil then
			self:_warn("[GroundBag] bag cap reached; evicting bag " .. tostring(evictId) .. " (items lost)")
			self:_remove(evictId, true)
		end
	end
	local bag = {
		id = bagId,
		kind = kind,
		createdAt = createdAt,
		basket = kept,
		position = pos,
		visual = visual,
		busy = false,
		gone = false,
		ownerUserId = ownerUserId,
	}
	self.bags[bagId] = bag
	local okTimer, handle = pcall(deps.delay, ttl, function()
		bag.timer = nil
		self:_remove(bagId, true)
	end)
	if okTimer then
		bag.timer = handle
	end
	return true, cut, bagId
end

-- Death hook. Drains everything except the starter kit and the materialized Tools, spawns one body
-- container and always resyncs once. A failed spawn or cut entries are rolled back into the
-- inventory with addUpTo; anything that does not fit is reported (never claimed lost-free).
function GroundBagService:onDeath(player: any, equippedIds: any, deathPosition: any)
	local deps = self.deps
	local okDrain, drained = pcall(deps.drainForDeath, player, nil, equippedIds)
	if not okDrain or type(drained) ~= "table" then
		self:_warn("[GroundBag] drain failed: " .. tostring(drained))
		pcall(deps.resync, player)
		return
	end
	if next(drained) ~= nil then
		local okSpawn, ok, cut = pcall(function()
			return self:spawnBag(deathPosition, drained, "death", player.UserId)
		end)
		if not okSpawn or ok ~= true then
			self:_rollback(player, drained)
		elseif type(cut) == "table" and next(cut) ~= nil then
			self:_rollback(player, cut)
		end
	end
	pcall(deps.resync, player)
end

function GroundBagService:_rollback(player: any, entries: { [string]: number })
	for _, id in sortedIds(entries) do
		local n = entries[id]
		local ok, placed = pcall(self.deps.addUpTo, player, id, n)
		local granted = 0
		if ok and finite(placed) then
			granted = math.clamp(math.floor(placed), 0, n)
		end
		if granted < n then
			self:_warn(
				"[GroundBag] rollback could not return "
					.. tostring(n - granted)
					.. "x "
					.. id
					.. " (not placed)"
			)
		end
	end
end

-- Shared checks for pickups. Returns the bag when the collector may act on it.
function GroundBagService:_checkAccess(player: any, bagId: any): any
	local deps = self.deps
	if self.down or type(bagId) ~= "number" then
		return nil
	end
	local bag = self.bags[bagId]
	if bag == nil or bag.gone or bag.busy then
		return nil
	end
	if deps.isAlive(player) ~= true then
		return nil
	end
	local root = readPosition(deps.rootPosition(player))
	if root == nil then
		return nil
	end
	local dx, dy, dz = root.x - bag.position.x, root.y - bag.position.y, root.z - bag.position.z
	if math.sqrt(dx * dx + dy * dy + dz * dz) > GroundBagService.PICKUP_RANGE then
		return nil
	end
	if not deps.tryAcquire(player, deps.now()) then
		return nil
	end
	return bag
end

-- Applies a pickup of `entries` (a basket) from the bag with no yield between reading and writing.
function GroundBagService:_apply(player: any, bag: any, entries: { [string]: number })
	local deps = self.deps
	bag.busy = true
	local okApply, result = pcall(deps.core.applyPickup, entries, function(id: string, n: number)
		return deps.addUpTo(player, id, n)
	end)
	bag.busy = false
	if not okApply or type(result) ~= "table" then
		return
	end
	local anyTaken = false
	for id, n in result.taken do
		anyTaken = true
		local left = (bag.basket[id] or 0) - n
		if left > 0 then
			bag.basket[id] = left
		else
			bag.basket[id] = nil
		end
	end
	if next(bag.basket) == nil then
		self:_remove(bag.id, true)
	end
	if anyTaken then
		pcall(deps.resync, player)
	end
	if next(result.remainder) ~= nil then
		pcall(deps.notify, player, "Inventory full")
	end
end

-- Takes ONE entry (all units of that id that fit); the remainder of that entry stays in the bag.
function GroundBagService:pickupOne(player: any, bagId: any, itemId: any)
	local bag = self:_checkAccess(player, bagId)
	if bag == nil or type(itemId) ~= "string" then
		return
	end
	local n = bag.basket[itemId]
	if n == nil then
		return
	end
	self:_apply(player, bag, { [itemId] = n })
end

-- Takes every entry; refused unless the collector's own inventory is empty.
function GroundBagService:pickupAll(player: any, bagId: any)
	local bag = self:_checkAccess(player, bagId)
	if bag == nil then
		return
	end
	local okEmpty, empty = pcall(self.deps.isInventoryEmpty, player)
	if not okEmpty or empty ~= true then
		pcall(self.deps.notify, player, "Inventory must be empty to take all")
		return
	end
	self:_apply(player, bag, table.clone(bag.basket))
end

-- Interim prompt behaviour (no UI yet): empty inventory takes all, otherwise the NEXT single entry
-- in deterministic id order.
function GroundBagService:trigger(player: any, bagId: any)
	if type(bagId) ~= "number" then
		return
	end
	local bag = self.bags[bagId]
	if bag == nil then
		return
	end
	local okEmpty, empty = pcall(self.deps.isInventoryEmpty, player)
	if okEmpty and empty == true then
		self:pickupAll(player, bagId)
		return
	end
	local ids = sortedIds(bag.basket)
	if ids[1] == nil then
		return
	end
	-- Range, alive and cooldown come BEFORE any fits scan or warning, so a client spamming a bag
	-- from out of range cannot make the server run the fit oracle or write log lines. This is the
	-- one cooldown acquisition of the trigger; the chosen pickup does not acquire again.
	local checked = self:_checkAccess(player, bagId)
	if checked == nil then
		return
	end
	local fits = self.deps.fits
	if fits == nil then
		-- No fit oracle injected (current production wiring until G2b-2b): the first id in order.
		self:_apply(player, checked, { [ids[1]] = checked.basket[ids[1]] })
		return
	end
	-- Take the FIRST id in sorted order that fits at least one unit, so an entry that cannot fit (for
	-- example a 2x4 sword in a nearly full grid) does not block every entry behind it. At most
	-- MAX_FITS_PER_TRIGGER ids are probed per trigger (bounded work); a bag with more distinct ids
	-- than that may report "Inventory full" although a later id would fit.
	for i = 1, math.min(#ids, GroundBagService.MAX_FITS_PER_TRIGGER) do
		local id = ids[i]
		local okFit, count = pcall(fits, player, id)
		if not okFit then
			self:_warnLimited("[GroundBag] fits failed, falling back to the first entry")
			self:_apply(player, checked, { [ids[1]] = checked.basket[ids[1]] })
			return
		end
		if finite(count) and count > 0 then
			self:_apply(player, checked, { [id] = checked.basket[id] })
			return
		end
	end
	pcall(self.deps.notify, player, "Inventory full")
end

function GroundBagService:forgetPlayer(player: any)
	pcall(self.deps.forgetCooldown, player)
end

-- Removes every bag and its timer; further spawns are refused.
function GroundBagService:shutdown()
	self.down = true
	local ids: { number } = {}
	for id in self.bags do
		table.insert(ids, id)
	end
	for _, id in ids do
		self:_remove(id, true)
	end
end

return GroundBagService
