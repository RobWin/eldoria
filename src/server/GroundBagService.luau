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
	authoritative: the prompt path names nothing; the loot window sends intent only (bag, item and an
	optional unit count), validated here before anything moves.

	deps:
	  core            Eldoria.GroundBagCore (normalize, planEviction, ttlFor, applyPickup)
	  addUpTo(player, itemId, n) -> placed count
	  drainForDeath(player, starters) -> basket
	  notify(player, text)
	  resync(player)
	  now() -> seconds
	  delay(seconds, fn) -> handle; cancel(handle)
	  makeVisual(position, kind, handlers, ownerUserId, bagId, basket, details) -> object with :Destroy(); handlers =
	    { onTrigger(player), onGone() }. Of a "thrown" bag it stays hidden until the service calls its :reveal().
	  adoptRecord(player, record, grant) -> ... (optional, WeaponInstances store.adopt): runs the grant of a bag with a
	    weapon record, so that the record goes to the taker with the unit. Without it no bag ever gets a record.
	  isAlive(player), rootPosition(player) -> {x,y,z}|vector|nil, itemKnown(itemId)
	  isInventoryEmpty(player)
	  tryAcquire(player, now) -> boolean (per-player cooldown), forgetCooldown(player)
	  warn(text) (optional)
	  deathBagWindows() -> ttlSeconds, ownerOnlySeconds (optional, live tuning, epic #1): read when a death bag is
	    created and stored on that bag, so a later change never alters a bag that already exists. Anything
	    unusable (throws, not finite numbers, lock >= ttl) keeps the core defaults for that bag.
	  fits(player, itemId) -> number (optional): units of itemId that fit right now; only "> 0" is used
	    by the interim prompt (`trigger`) to skip entries that cannot fit (access checks run first, at
	    most MAX_FITS_PER_TRIGGER ids are probed, warnings are rate limited). Absent = the prompt takes
	    the first id in order (current behaviour). The production wiring comes with G2b-2b.

	Loot window (G3c-1, docs/INVENTORY-PROTOCOL.md). Optional deps, unused until wired:
	  openViaPrompt   true = the prompt trigger opens the viewer instead of taking (default OFF)
	  addBasket(player, basket) -> (true) | (false, code)  ALL-OR-NOTHING add of { [itemId] = n }
	                  ('full' | 'invalid' | 'unavailable'); never addUpTo here (no partial entry)
	  footprint(itemId) -> w, h   grid footprint for the loot message (1x1 when absent or invalid)
	  send(player, message)       server -> client loot / lootClosed message
	  gridRev(player) -> integer  the collector's grid revision (0 when unreadable)
	takeEntry(player, bagId, itemId, n?) takes the whole entry (n nil) or exactly n units; the bag keeps
	{ [itemId] = count } and an entry leaves it only when its count reaches 0.
	The range sweep reuses `delay`/`cancel`. One open bag per player; every handler is synchronous
	(no yields between the access check and the commit). takeEntry/takeAll skip tryAcquire: the
	command token bucket limits the rate on this path.

	Thrown spears (kind "thrown", docs/RANGED-ANIMATION.md section 13): the bag exists from the throw on, but it is
	hidden and refuses every pickup until its flight time is over. It is the only bag that can hold a weapon record
	(attachRecord): the record leaves with the unit, comes back on a refused pickup and ends with the bag.
]]

local GroundBagService = {}
GroundBagService.__index = GroundBagService

-- Prompt MaxActivationDistance is 8; the server allows a little slack for latency.
GroundBagService.PICKUP_RANGE = 10
-- Bounded work per prompt trigger and a warn rate limit (seconds, from the injected clock).
GroundBagService.MAX_FITS_PER_TRIGGER = 16
GroundBagService.WARN_INTERVAL = 10
-- Loot window: range sweep period (seconds) and the protocol bounds of a loot message
-- (InventoryProtocol.MAX_LOOT_ITEMS, MAX_COUNT, MAX_FOOTPRINT_SIDE; this module requires nothing).
GroundBagService.SWEEP_INTERVAL = 0.5
GroundBagService.MAX_LOOT_ITEMS = 64
GroundBagService.MAX_LOOT_COUNT = 9999
GroundBagService.MAX_FOOTPRINT_SIDE = 16
-- Longest time a thrown bag stays hidden, whatever the caller asks for (seconds).
GroundBagService.MAX_FLIGHT = 5

local KINDS = { death = true, drop = true, spill = true, thrown = true }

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
	self.openViaPrompt = deps.openViaPrompt == true
	-- player -> bagId of the one open loot window; each bag keeps its own viewer set.
	self.viewerOf = {} :: { [any]: number }
	self.sweepHandle = nil :: any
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
-- per-owner drop-bag cap. ownerUserId is also read by the owner-only window of death bags (_access).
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
	if bag.landTimer ~= nil then
		pcall(self.deps.cancel, bag.landTimer)
		bag.landTimer = nil
	end
	bag.record = nil -- expired, evicted or destroyed: the record ends with the bag
	bag.gone = true
	if destroyVisual and bag.visual ~= nil then
		pcall(function()
			bag.visual:Destroy()
		end)
	end
	-- The single place that closes every loot window of a bag (TTL, eviction, onGone, shutdown,
	-- emptied): clear the viewers first, then tell each of them.
	local viewers = bag.viewers
	bag.viewers = {}
	for viewer in viewers do
		if self.viewerOf[viewer] == bagId then
			self.viewerOf[viewer] = nil
		end
		self:_sendClosed(viewer, bagId)
	end
end

-- Loot window helpers -------------------------------------------------------------------------

function GroundBagService:_send(player: any, message: any)
	local send = self.deps.send
	if send == nil then
		return
	end
	local ok, err = pcall(send, player, message)
	if not ok then
		self:_warnLimited("[GroundBag] loot message could not be sent: " .. tostring(err))
	end
end

function GroundBagService:_sendClosed(player: any, bagId: number)
	self:_send(player, { t = "lootClosed", bagId = bagId })
end

local function footprintSide(v: any): number
	if finite(v) and v >= 1 then
		return math.min(math.floor(v), GroundBagService.MAX_FOOTPRINT_SIDE)
	end
	return 1
end

-- Same shape as InventoryProtocol.encodeLoot: sorted entries, at most MAX_LOOT_ITEMS, counts
-- clamped to the protocol MAX_COUNT (the bag keeps the real count), rev = the viewer's grid rev.
function GroundBagService:_lootMessage(player: any, bag: any): any
	local deps = self.deps
	local items = {}
	for _, id in sortedIds(bag.basket) do
		if #items >= GroundBagService.MAX_LOOT_ITEMS then
			break
		end
		local w, h = 1, 1
		if deps.footprint ~= nil then
			local ok, fw, fh = pcall(deps.footprint, id)
			if ok then
				w, h = footprintSide(fw), footprintSide(fh)
			end
		end
		local count = math.clamp(bag.basket[id], 1, GroundBagService.MAX_LOOT_COUNT)
		table.insert(items, { itemId = id, count = count, w = w, h = h })
	end
	local rev = 0
	if deps.gridRev ~= nil then
		local ok, value = pcall(deps.gridRev, player)
		if ok and finite(value) and value >= 0 and value % 1 == 0 then
			rev = value
		end
	end
	return { t = "loot", bagId = bag.id, items = items, rev = rev }
end

-- Removes the player's open loot window (if any); sends lootClosed when `notify` is true.
function GroundBagService:_detach(player: any, notify: boolean)
	local bagId = self.viewerOf[player]
	if bagId == nil then
		return
	end
	self.viewerOf[player] = nil
	local bag = self.bags[bagId]
	if bag ~= nil then
		bag.viewers[player] = nil
	end
	if notify then
		self:_sendClosed(player, bagId)
	end
end

-- Pushes the current contents to every viewer of the bag, each with its own grid revision.
function GroundBagService:_pushContents(bag: any)
	local viewers: { any } = {}
	for viewer in bag.viewers do
		table.insert(viewers, viewer)
	end
	for _, viewer in viewers do
		if self.viewerOf[viewer] == bag.id then
			self:_send(viewer, self:_lootMessage(viewer, bag))
		end
	end
end

-- Range sweep: runs only while loot windows are open; cancelled on shutdown.
function GroundBagService:_ensureSweep()
	if self.down or self.sweepHandle ~= nil or next(self.viewerOf) == nil then
		return
	end
	local okTimer, handle = pcall(self.deps.delay, GroundBagService.SWEEP_INTERVAL, function()
		self.sweepHandle = nil
		if self.down then
			return
		end
		self:_sweep()
		self:_ensureSweep()
	end)
	if okTimer and handle ~= nil then
		self.sweepHandle = handle
	end
end

function GroundBagService:_sweep()
	local players: { any } = {}
	for player in self.viewerOf do
		table.insert(players, player)
	end
	for _, player in players do
		local bagId = self.viewerOf[player]
		if bagId ~= nil then
			local _, reason = self:_access(player, bagId)
			if reason == "gone" or reason == "dead" or reason == "far" then
				self:_detach(player, true)
			end
		end
	end
end

-- Returns ok, cutEntries (entries cut by the 64-entry cap: the caller keeps them), bagId.
-- An empty basket spawns nothing (ok = true, no bagId). On ok = false nothing was spawned and the
-- caller still owns the whole basket. spawnBag itself sets no lock: anyone in range may loot the bag.
-- Only onDeath marks its bag ownerOnly, and only then does _access compare ownerUserId with the
-- collector for OWNER_ONLY_SECONDS (drop and spill bags stay open to everyone). When the 40-bag cap is reached the core
-- evicts spill bags first, then drop bags, then thrown ones, then death bodies; no other bag evicts a
-- death body (G2b-2b-3b): when only death bodies could make room the spawn is REFUSED (ok = false,
-- the visual is destroyed, nothing is evicted) and the caller keeps the basket (spill re-queues).
-- `details` (thrown bags only) = { flightTime = seconds until it lands, ... }; the visual gets all of it.
function GroundBagService:spawnBag(
	position: any,
	basket: any,
	kind: any,
	ownerUserId: any,
	details: any?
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
	local okVisual, visual = pcall(deps.makeVisual, pos, kind, handlers, ownerUserId, bagId, kept, details)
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
	local ownerOnlySeconds: number? = nil
	if kind == "death" and deps.deathBagWindows ~= nil then
		local okWin, winTtl, winLock = pcall(deps.deathBagWindows)
		if okWin and finite(winTtl) and finite(winLock) and winLock >= 0 and winLock < winTtl then
			ttl = winTtl
			ownerOnlySeconds = winLock
		end
	end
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
		ownerOnlySeconds = ownerOnlySeconds,
		viewers = {},
		flying = kind == "thrown",
		record = nil,
	}
	self.bags[bagId] = bag
	local okTimer, handle = pcall(deps.delay, ttl, function()
		bag.timer = nil
		self:_remove(bagId, true)
	end)
	if okTimer then
		bag.timer = handle
	end
	if bag.flying then
		self:_startFlight(bag, details)
	end
	return true, cut, bagId
end

-- Cosmetic only: the hit is long decided. Until the spear lands the bag is hidden and refuses every pickup.
function GroundBagService:_startFlight(bag: any, details: any)
	local seconds = if type(details) == "table" then details.flightTime else nil
	if finite(seconds) and seconds > 0 then
		local okTimer, handle = pcall(
			self.deps.delay,
			math.min(seconds, GroundBagService.MAX_FLIGHT),
			function()
				bag.landTimer = nil
				self:_land(bag)
			end
		)
		if okTimer and handle ~= nil then
			bag.landTimer = handle
			return
		end
	end
	self:_land(bag)
end

function GroundBagService:_land(bag: any)
	if bag.gone then
		return
	end
	bag.flying = false
	local ok, err = pcall(function()
		bag.visual:reveal()
	end)
	if not ok then
		self:_warn("[GroundBag] thrown bag " .. tostring(bag.id) .. " stays hidden: " .. tostring(err))
	end
end

-- Hands a weapon record to a live thrown bag. `take()` moves it away from its present owner and returns it (nil = the
-- unit has none); it runs only when the bag can hold the record, so a record never ends up nowhere. Never throws.
function GroundBagService:attachRecord(bagId: any, take: () -> any): boolean
	local bag = if type(bagId) == "number" then self.bags[bagId] else nil
	if
		bag == nil
		or bag.gone
		or bag.kind ~= "thrown"
		or bag.record ~= nil
		or self.deps.adoptRecord == nil
	then
		return false
	end
	local ok, record = pcall(take)
	if not ok then
		self:_warn("[GroundBag] weapon record not handed over: " .. tostring(record))
		return false
	end
	if type(record) ~= "table" then
		return false
	end
	bag.record = record
	return true
end

-- Runs grant() -> (arrived, ...) for `entries` of the bag; a record of the bag goes along and comes back when the unit
-- did not arrive. It is off the bag while the grant runs, so it is given away at most once; a raise drops it.
function GroundBagService:_withRecord(
	player: any,
	bag: any,
	entries: { [string]: number },
	grant: () -> ...any
): ...any
	local record = bag.record
	if record == nil or entries[record.itemId] == nil then
		return grant()
	end
	bag.record = nil
	local results = table.pack(self.deps.adoptRecord(player, record, grant))
	if results[1] ~= true and not bag.gone then
		bag.record = record
	end
	return table.unpack(results, 1, results.n)
end

-- Death hook. Drains everything except the starter kit and what stays worn, spawns one body
-- container and always resyncs once. A failed spawn or cut entries are rolled back into the
-- inventory with addUpTo; anything that does not fit is reported (never claimed lost-free).
function GroundBagService:onDeath(player: any, deathPosition: any)
	local deps = self.deps
	local okDrain, drained = pcall(deps.drainForDeath, player, nil)
	if not okDrain or type(drained) ~= "table" then
		self:_warn("[GroundBag] drain failed: " .. tostring(drained))
		pcall(deps.resync, player)
		return
	end
	if next(drained) ~= nil then
		local okSpawn, ok, cut, bagId = pcall(function()
			return self:spawnBag(deathPosition, drained, "death", player.UserId)
		end)
		if not okSpawn or ok ~= true then
			self:_rollback(player, drained)
		else
			-- Owner-only window: set here and nowhere else (manual drops and spills stay open).
			local bag = if bagId ~= nil then self.bags[bagId] else nil
			if bag ~= nil then
				bag.ownerOnly = true
			end
			if type(cut) == "table" and next(cut) ~= nil then
				self:_rollback(player, cut)
			end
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

-- Access check without the cooldown. Returns (bag, nil) or (bag?, reason) with the FIRST failing
-- reason in this order: "down", "bad_id", "gone", "flying" (a thrown spear before it lands), "busy", "dead",
-- "far" (no root counts as far), "locked" (owner-only window of a death bag; mapped to the not_allowed family).
-- A failing isAlive/rootPosition is treated like dead / far (fail closed).
function GroundBagService:_access(player: any, bagId: any): (any, string?)
	local deps = self.deps
	if self.down then
		return nil, "down"
	end
	if type(bagId) ~= "number" then
		return nil, "bad_id"
	end
	local bag = self.bags[bagId]
	if bag == nil or bag.gone then
		return nil, "gone"
	end
	if bag.flying then
		return bag, "flying"
	end
	if bag.busy then
		return bag, "busy"
	end
	local okAlive, alive = pcall(deps.isAlive, player)
	if not okAlive or alive ~= true then
		return bag, "dead"
	end
	local okRoot, rawRoot = pcall(deps.rootPosition, player)
	local root = if okRoot then readPosition(rawRoot) else nil
	if root == nil then
		return bag, "far"
	end
	local dx, dy, dz = root.x - bag.position.x, root.y - bag.position.y, root.z - bag.position.z
	if math.sqrt(dx * dx + dy * dy + dz * dz) > GroundBagService.PICKUP_RANGE then
		return bag, "far"
	end
	-- Death bags are owner-only for OWNER_ONLY_SECONDS after creation (see _ownerLockLeft).
	if self:_ownerLockLeft(player, bag) > 0 then
		return bag, "locked"
	end
	return bag, nil
end

-- Seconds a non-owner must still wait for a death bag (0 = open to this player). Only bags marked
-- ownerOnly (set by onDeath) are ever locked; manual drops and spills never are. Fails open on a bad clock.
function GroundBagService:_ownerLockLeft(player: any, bag: any): number
	if bag.ownerOnly ~= true or bag.ownerUserId == player.UserId then
		return 0
	end
	local deps = self.deps
	local okNow, now = pcall(deps.now)
	if not okNow then
		return 0
	end
	local okLeft, left = pcall(deps.core.ownerOnlyRemaining, bag.createdAt, now, bag.ownerOnlySeconds)
	if okLeft and finite(left) and left > 0 then
		return left
	end
	return 0
end

-- Tells a refused collector how long the owner-only window of a death bag still lasts.
function GroundBagService:_notifyLocked(player: any, bag: any)
	local left = math.ceil(self:_ownerLockLeft(player, bag))
	if left > 0 then
		pcall(self.deps.notify, player, "Only the owner can loot this body for " .. left .. " more seconds")
	end
end

-- Shared checks for pickups (old behaviour): the bag when the collector may act on it, else nil.
-- Adds the per-player cooldown on top of _access.
function GroundBagService:_checkAccess(player: any, bagId: any): any
	local bag, reason = self:_access(player, bagId)
	if reason == "locked" then
		self:_notifyLocked(player, bag)
	end
	if reason ~= nil then
		return nil
	end
	local deps = self.deps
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
		local _, placed = self:_withRecord(player, bag, { [id] = n }, function(): (boolean, any)
			local count = deps.addUpTo(player, id, n)
			return finite(count) and count >= 1, count
		end)
		return placed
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
	if self.openViaPrompt then
		-- G3c: the prompt opens the loot window; takes go through takeEntry/takeAll.
		self:openViewer(player, bagId)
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

-- Loot window API (G3c-1) ------------------------------------------------------------------------
-- Every function answers a protocol code: "ok", "not_found", "not_allowed", "out_of_range", "full"
-- or "unavailable". Nothing here yields.

local ACCESS_CODE = {
	down = "unavailable",
	bad_id = "not_found",
	gone = "not_found",
	busy = "unavailable",
	flying = "unavailable",
	dead = "not_allowed",
	far = "out_of_range",
	locked = "not_allowed",
}

-- Opens the loot window of bagId for the player (alive, in range) and sends the contents. An open
-- window on another bag is closed first ({t='lootClosed'}); reopening the same bag resends.
function GroundBagService:openViewer(player: any, bagId: any): string
	if self.deps.send == nil then
		return "unavailable"
	end
	local bag, reason = self:_access(player, bagId)
	if reason == "locked" then
		self:_notifyLocked(player, bag)
	end
	if reason ~= nil then
		return ACCESS_CODE[reason] or "unavailable"
	end
	if self.viewerOf[player] ~= bagId then
		self:_detach(player, true)
		self.viewerOf[player] = bagId
		bag.viewers[player] = true
	end
	self:_send(player, self:_lootMessage(player, bag))
	self:_ensureSweep()
	return "ok"
end

-- Client-initiated close (lootClose): leaves the viewer set without a message. The lootClosed
-- answer (always, also for a non-viewer) is sent by InventoryCommands, not here.
function GroundBagService:closeViewer(player: any, bagId: any): string
	if self.viewerOf[player] == nil or self.viewerOf[player] ~= bagId then
		return "not_allowed"
	end
	self:_detach(player, false)
	return "ok"
end

-- Player left: drop the viewer silently.
function GroundBagService:forgetViewer(player: any)
	self:_detach(player, false)
end

-- Shared gate of takeEntry/takeAll. Returns (bag, nil) or (nil, code).
function GroundBagService:_takeAccess(player: any, bagId: any): (any, string?)
	local bag, reason = self:_access(player, bagId)
	if reason == "down" then
		return nil, "unavailable"
	end
	if reason == "bad_id" or reason == "gone" then
		return nil, "not_found"
	end
	if self.viewerOf[player] ~= bagId then
		return nil, "not_allowed"
	end
	if reason == "far" then
		self:_detach(player, true)
		return nil, "out_of_range"
	end
	if reason ~= nil then
		return nil, ACCESS_CODE[reason] or "unavailable"
	end
	if self.deps.addBasket == nil then
		return nil, "unavailable"
	end
	return bag, nil
end

-- All-or-nothing grant of `entries` from the bag, then the pushes. No yield between the access
-- check and the bag update. A RAISING addBasket counts as "maybe granted": the entries are removed
-- anyway (warn "UNKNOWN grant", pushes as after a take) and the answer is "unavailable".
function GroundBagService:_takeBasket(player: any, bag: any, entries: { [string]: number }): string
	local deps = self.deps
	bag.busy = true
	local okCall, ok, code = pcall(function(): ...any
		return self:_withRecord(player, bag, entries, function(): ...any
			return deps.addBasket(player, entries)
		end)
	end)
	bag.busy = false
	if not okCall then
		-- The grant may already have happened before the raise. Keeping the entries would allow a
		-- second grant (duplicate), so they leave the bag: a possible loss is reported, never a
		-- possible duplicate (the same rule as the drop path's "UNKNOWN loss").
		local parts: { string } = {}
		for _, id in sortedIds(entries) do
			table.insert(parts, tostring(entries[id]) .. "x " .. id)
		end
		self:_warn(
			"[GroundBag] UNKNOWN grant: addBasket raised ("
				.. tostring(ok)
				.. "); bag "
				.. tostring(bag.id)
				.. " entries removed: "
				.. table.concat(parts, ", ")
		)
		self:_afterTake(player, bag, entries)
		return "unavailable"
	end
	if ok ~= true then
		return if code == "full" then "full" else "unavailable"
	end
	self:_afterTake(player, bag, entries)
	return "ok"
end

-- Decrements each entry by exactly the taken units (an entry leaves the bag only at 0), resyncs the
-- taker (fresh grid snapshot and revision), then pushes the contents to the viewers, or removes the
-- bag (closing every window) when empty.
function GroundBagService:_afterTake(player: any, bag: any, entries: { [string]: number })
	for id, n in entries do
		local left = (bag.basket[id] or 0) - n
		if left > 0 then
			bag.basket[id] = left
		else
			bag.basket[id] = nil
		end
	end
	pcall(self.deps.resync, player)
	if bag.gone then
		return
	end
	if next(bag.basket) == nil then
		self:_remove(bag.id, true)
	else
		self:_pushContents(bag)
	end
end

-- Takes ONE whole entry (all units of itemId, `count` nil) or exactly `count` units of it, or
-- nothing. `count` must be an integer >= 1 (validated by InventoryProtocol); more than the entry
-- holds answers not_found and changes nothing. A partial take is NOT idempotent by design: every
-- accepted command takes its units once (the command token bucket bounds the rate).
function GroundBagService:takeEntry(player: any, bagId: any, itemId: any, count: any): string
	local bag, code = self:_takeAccess(player, bagId)
	if bag == nil then
		return code or "unavailable"
	end
	if type(itemId) ~= "string" then
		return "not_found"
	end
	local have = bag.basket[itemId]
	if have == nil then
		return "not_found"
	end
	local n = have
	if count ~= nil then
		if not finite(count) or count < 1 or count % 1 ~= 0 then
			return "not_found"
		end
		if count > have then
			return "not_found"
		end
		n = count
	end
	return self:_takeBasket(player, bag, { [itemId] = n })
end

-- Takes every entry or nothing; only while the collector's inventory is empty (isInventoryEmpty,
-- the same rule as pickupAll: the starter kit is ignored).
function GroundBagService:takeAll(player: any, bagId: any): string
	local bag, code = self:_takeAccess(player, bagId)
	if bag == nil then
		return code or "unavailable"
	end
	local okEmpty, empty = pcall(self.deps.isInventoryEmpty, player)
	if not okEmpty or empty ~= true then
		return "not_allowed"
	end
	return self:_takeBasket(player, bag, table.clone(bag.basket))
end

function GroundBagService:forgetPlayer(player: any)
	pcall(self.deps.forgetCooldown, player)
	self:forgetViewer(player)
end

-- Removes every bag and its timer (closing every loot window) and stops the range sweep; further
-- spawns are refused.
function GroundBagService:shutdown()
	self.down = true
	if self.sweepHandle ~= nil then
		pcall(self.deps.cancel, self.sweepHandle)
		self.sweepHandle = nil
	end
	local ids: { number } = {}
	for id in self.bags do
		table.insert(ids, id)
	end
	for _, id in ids do
		self:_remove(id, true)
	end
end

return GroundBagService
