--!nonstrict
--[[
	Inventory — the server-authoritative inventory data layer. SERVER-ONLY.

	A slots + carry-weight model (ported from The Counter Earth): every player has a number
	of inventory slots and a carry-weight limit; equipping a backpack raises BOTH. Items stack
	(up to the item def's `stack`) and carry weight. All state lives in auto-replicating Player
	Attributes (see InventoryTypes for the schema) — no read RemoteEvents, exactly like the
	survival stats. Clients request mutations through validated write RemoteEvents.

	What it owns:
	  • add / remove / move / swap / split across inventory slots (weight- and stack-checked). With a
	    capacity gate (Eldoria) the slots are only a projection of the item ledger behind it.
	  • A 9-slot quick-use hotbar (pin / unpin / reorder / use; auto-pin on pickup).
	  • Equipment slots (head/top/pants/shoes/back/quiver). `back` is the backpack slot and
	    recomputes capacity; the rest are display + occupancy only (a future EquipEffects layer
	    can apply attribute modifiers via the `inventory:changed` hook).
	  • Consumables: using one applies its `onConsume` deltas via the stat-effects layer
	    (SurvivalStats.adjust) and fires the `item:use` hook.

	Runtime API is surfaced on SurvivorCore.Inventory after start() (it acts on live players).
	Tuning: the "Inventory" Config section. Started by SurvivorCore.start().

	DEFERRED (documented seams, not built): dropping items to the world / loot bags (#19),
	physical Tool instances + equip-to-swing (#1), durability, spoilage, the 2D backpack grid.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "SurvivorCore.Inventory is server-only — require it via SurvivorCore.start()")

local Registries = require(script.Parent.Parent.registries)
local SurvivalStats = require(script.Parent.SurvivalStats)
local InventoryConfig = require(script.Parent.Parent.shared.InventoryConfig)
local InventoryTypes = require(script.Parent.Parent.shared.InventoryTypes)
local ItemData = require(script.Parent.Parent.shared.ItemData)
local Remotes = require(script.Parent.Parent.shared.Remotes)
local Hooks = require(script.Parent.Parent.foundation.Hooks)
local EventBridge = require(script.Parent.Parent.foundation.EventBridge)

local Items = Registries.Items

local Inventory = {}

local started = false

-- Cached config (defaults here are a safety net; start() overwrites from the Config section).
local BASE_POCKET_SLOTS = 5
local BASE_POCKET_WEIGHT = 5
local HOTBAR_SIZE = 9
local USE_COOLDOWN = 2.0
local AUTO_HOTBAR_CATEGORIES: { [string]: boolean } = {}

-- Per-player consume cooldown (os.clock timestamps); cleared on PlayerRemoving.
local lastUse: { [Player]: number } = {}

-- ── Item-def accessors (defs are free-form on the Items registry) ──────────

local function readDef(itemId: string): any
	if itemId == "" then
		return nil
	end
	return Items.get(itemId)
end

local function stackMax(def: any): number
	local s = def and tonumber(def.stack)
	return if s and s >= 1 then math.floor(s) else 1
end

local function weightOf(def: any): number
	local w = def and tonumber(def.weight)
	return if w and w > 0 then w else 0
end

-- ── Input sanitising ──────────────────────────────────────────────────────

local function sanitizeItemId(value: any): string
	if type(value) ~= "string" then
		return ""
	end
	local s = string.sub(value, 1, 40)
	if s == "" or not string.match(s, "^[%w_%-%s]+$") then
		return ""
	end
	return s
end

local function toSlot(value: any): number
	return math.floor(tonumber(value) or 0)
end

-- ── Slot helpers (mirror InventoryTypes attribute schema) ──────────────────

local function getMaxSlots(player: Player): number
	return math.max(1, math.floor(tonumber(player:GetAttribute(InventoryTypes.MAX_SLOTS_ATTR)) or BASE_POCKET_SLOTS))
end

local function getSlotItemId(player: Player, n: number): string
	return sanitizeItemId(player:GetAttribute(InventoryTypes.invSlotAttr(n)) or "")
end

local function getSlotQty(player: Player, n: number): number
	return math.max(0, math.floor(tonumber(player:GetAttribute(InventoryTypes.invQtyAttr(n))) or 0))
end

local function setSlot(player: Player, n: number, itemId: string, qty: number)
	if qty <= 0 then
		player:SetAttribute(InventoryTypes.invSlotAttr(n), nil)
		player:SetAttribute(InventoryTypes.invQtyAttr(n), nil)
	else
		player:SetAttribute(InventoryTypes.invSlotAttr(n), itemId)
		player:SetAttribute(InventoryTypes.invQtyAttr(n), math.floor(qty + 0.5))
	end
end

local function getTotalQty(player: Player, itemId: string): number
	local total = 0
	for n = 1, getMaxSlots(player) do
		if getSlotItemId(player, n) == itemId then
			total += getSlotQty(player, n)
		end
	end
	return total
end

-- ── Weight ─────────────────────────────────────────────────────────────────

local function computeWeight(player: Player): number
	local total = 0
	for n = 1, getMaxSlots(player) do
		local itemId = getSlotItemId(player, n)
		if itemId ~= "" then
			total += weightOf(readDef(itemId)) * getSlotQty(player, n)
		end
	end
	return total
end

local function refreshWeight(player: Player)
	player:SetAttribute(InventoryTypes.CARRY_WEIGHT_ATTR, math.floor(computeWeight(player) * 100 + 0.5) / 100)
end

-- ── Backpack capacity recompute ─────────────────────────────────────────────

local function recalcBackpackCapacity(player: Player)
	local equipped = player:GetAttribute(InventoryTypes.equipSlotAttr(InventoryTypes.BACK_SLOT))
	if type(equipped) == "string" and equipped ~= "" then
		local def = readDef(equipped)
		if def and def.backpack then
			player:SetAttribute(InventoryTypes.MAX_SLOTS_ATTR, BASE_POCKET_SLOTS + (tonumber(def.backpack.slots) or 0))
			player:SetAttribute(
				InventoryTypes.MAX_CARRY_WEIGHT_ATTR,
				BASE_POCKET_WEIGHT + (tonumber(def.backpack.maxWeight) or 0)
			)
			return
		end
	end
	player:SetAttribute(InventoryTypes.MAX_SLOTS_ATTR, BASE_POCKET_SLOTS)
	player:SetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR, BASE_POCKET_WEIGHT)
end

-- ── Hooks ────────────────────────────────────────────────────────────────────

local function fireChanged(player: Player, kind: string, extra: { [string]: any }?)
	local payload: { [string]: any } = { player = player, kind = kind }
	if extra then
		for k, v in extra do
			payload[k] = v
		end
	end
	Hooks.run("inventory:changed", payload)
end

-- ── Add / Remove (weight-checked; partial-then-empty fill; LIFO removal) ────

-- ── Capacity gate (Eldoria G2b seam; nil = the original behaviour) ──────────

-- A gate is a plain table of functions (so this vendor module requires no Eldoria module). With a gate the
-- items live in the ledger behind it (Eldoria ADR 0027) and the attributes here are only a projection:
--   plan(player, { kind = "add" | "remove", itemId, n, instanceId? }) -> (planned?, code?)   -- never mutates
--   planExchange(player, removing, adding) -> (planned?, code?)     both { [itemId] = n }, one change
--   planClear(player) -> (planned?, code?)
--       planned.changes = { { itemId, delta } }: what the change does to the carried units
--   commit(player, planned) -> (boolean, code?)
--   fitCount(player, itemId, wanted) -> number
--   canAcceptBasket(player, basket, alsoRemoving?) -> boolean   -- pure
--   totals(player) -> { [itemId] = n }
-- Every change runs plan -> write the projection under pcall -> commit. When anything fails nothing is
-- committed and the projection is rebuilt from `totals`. No yields in between. equip, unequip and
-- restoreEquip fail closed while a gate is set (Eldoria has its own equipment slots).
local capacityGate: { [string]: any }? = nil

function Inventory.setCapacityGate(gate: { [string]: any }?)
	if gate ~= nil then
		assert(type(gate) == "table", "capacity gate must be a table of functions")
		for _, name in
			{ "plan", "planExchange", "planClear", "commit", "fitCount", "canAcceptBasket", "totals" }
		do
			assert(type(gate[name]) == "function", "capacity gate lacks " .. name)
		end
	end
	capacityGate = gate
end

function Inventory.hasCapacityGate(): boolean
	return capacityGate ~= nil
end

-- Raw slot writes of an add: partial stacks first, then empty slots. Returns true only if ALL were
-- placed; on false the caller must restore the slots (it may have written some of them).
local function writeAdd(player: Player, itemId: string, def: any, amount: number): boolean
	local maxSlots = getMaxSlots(player)
	local cap = stackMax(def)
	local remaining = amount

	-- Fill partial stacks first.
	for n = 1, maxSlots do
		if remaining <= 0 then
			break
		end
		if getSlotItemId(player, n) == itemId then
			local qty = getSlotQty(player, n)
			local canAdd = math.min(remaining, cap - qty)
			if canAdd > 0 then
				setSlot(player, n, itemId, qty + canAdd)
				remaining -= canAdd
			end
		end
	end

	-- Then empty slots.
	for n = 1, maxSlots do
		if remaining <= 0 then
			break
		end
		if getSlotItemId(player, n) == "" then
			local take = math.min(remaining, cap)
			setSlot(player, n, itemId, take)
			remaining -= take
		end
	end

	return remaining == 0
end

-- Raw slot writes of a remove (LIFO). Returns true only if ALL units were there.
local function writeRemove(player: Player, itemId: string, amount: number): boolean
	local remaining = amount
	for n = getMaxSlots(player), 1, -1 do
		if remaining <= 0 then
			break
		end
		if getSlotItemId(player, n) == itemId then
			local qty = getSlotQty(player, n)
			local take = math.min(remaining, qty)
			setSlot(player, n, itemId, qty - take)
			remaining -= take
		end
	end
	return remaining == 0
end

-- ── Hotbar helpers ───────────────────────────────────────────────────────────

local function findFreeHotbarSlot(player: Player): number?
	for slot = 1, HOTBAR_SIZE do
		local v = player:GetAttribute(InventoryTypes.hotbarSlotAttr(slot))
		if type(v) ~= "string" or v == "" then
			return slot
		end
	end
	return nil
end

local function isAutoHotbarEligible(def: any): boolean
	if not def then
		return false
	end
	if def.onConsume then
		return true
	end
	return type(def.category) == "string" and AUTO_HOTBAR_CATEGORIES[def.category] == true
end

-- Auto-pin a freshly picked-up, hotbar-eligible item to the smallest free hotbar slot, so
-- quick-use items are reachable without opening the menu (the "ground pickup → quick slot" rule).
local function tryAutoHotbar(player: Player, itemId: string)
	local def = readDef(itemId)
	if not isAutoHotbarEligible(def) then
		return
	end
	for slot = 1, HOTBAR_SIZE do
		if player:GetAttribute(InventoryTypes.hotbarSlotAttr(slot)) == itemId then
			return -- already pinned somewhere
		end
	end
	local freeSlot = findFreeHotbarSlot(player)
	if freeSlot then
		player:SetAttribute(InventoryTypes.hotbarSlotAttr(freeSlot), itemId)
	end
end

-- Clear hotbar pins whose item no longer exists anywhere in inventory. Pass `onlyItemId` to scope
-- the sweep to pins for that ONE item — so removing/consuming item X never clears an unrelated pin Y
-- (e.g. a hotbar-pinned weapon with no inventory stack). nil sweeps every pin.
local function cleanOrphanedHotbarPins(player: Player, onlyItemId: string?)
	for slot = 1, HOTBAR_SIZE do
		local pinned = tostring(player:GetAttribute(InventoryTypes.hotbarSlotAttr(slot)) or "")
		local consider = pinned ~= "" and (onlyItemId == nil or pinned == onlyItemId)
		if consider and getTotalQty(player, pinned) == 0 then
			player:SetAttribute(InventoryTypes.hotbarSlotAttr(slot), nil)
			if math.floor(tonumber(player:GetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR)) or 0) == slot then
				player:SetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR, nil)
			end
		end
	end
end

-- ── The projection of the ledger behind the gate ────────────────────────────

-- Players whose last rebuild failed: tried again before their next change.
local outdated: { [Player]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Makes the slots hold exactly the carried units of the ledger, with as few writes as possible, plus weight
-- and hotbar. The ONLY repair of the projection. Returns false (and warns) when a write failed again.
function Inventory.reproject(player: Player): boolean
	local gate = capacityGate
	if gate == nil then
		return false
	end
	local ok, problem = pcall(function()
		local want = gate.totals(player)
		local held: { [string]: number } = {}
		for n = 1, getMaxSlots(player) do
			local itemId, qty = getSlotItemId(player, n), getSlotQty(player, n)
			if itemId == "" or qty == 0 then
				setSlot(player, n, "", 0) -- half a write
			else
				held[itemId] = (held[itemId] or 0) + qty
			end
		end
		for itemId, qty in held do
			local excess = qty - (want[itemId] or 0)
			if excess > 0 then
				writeRemove(player, itemId, excess)
			end
		end
		local ids: { string } = {}
		for itemId in want do
			table.insert(ids, itemId)
		end
		table.sort(ids)
		for _, itemId in ids do
			local missing = want[itemId] - (held[itemId] or 0)
			if missing > 0 and not writeAdd(player, itemId, readDef(itemId), missing) then
				error("no free slot for " .. itemId, 0)
			end
		end
		cleanOrphanedHotbarPins(player)
		refreshWeight(player)
	end)
	outdated[player] = if ok then nil else true
	if not ok then
		warn("[SurvivorCore] inventory projection not rebuilt: " .. tostring(problem))
	end
	return ok
end

-- Asks the gate for a plan. An error of the gate is a refusal: nothing was written yet.
local function askGate(name: string, player: Player, ...: any): (any, string?)
	local gate = capacityGate :: { [string]: any }
	local called, planned, code = pcall(gate[name], player, ...)
	if not called then
		warn("[SurvivorCore] inventory " .. name .. " raised: " .. tostring(planned))
		return nil, "unavailable"
	end
	if planned == nil then
		return nil, if type(code) == "string" then code else "unavailable"
	end
	return planned, nil
end

-- `write` (the projection) under pcall, then the commit. All or nothing; false plus "unavailable" when
-- anything failed. No events: they belong to the caller, after this returned true.
local function writeAndCommit(player: Player, planned: any, write: () -> boolean): (boolean, string?)
	local gate = capacityGate :: { [string]: any }
	if outdated[player] and not Inventory.reproject(player) then
		return false, "unavailable"
	end
	local called, done, code = pcall(function(): (boolean, string?)
		if not write() then
			return false, "the projection does not match"
		end
		return gate.commit(player, planned)
	end)
	if called and done == true then
		return true, nil
	end
	warn("[SurvivorCore] inventory change not made: " .. tostring(if called then code else done))
	Inventory.reproject(player)
	return false, "unavailable"
end

local function applyPlanned(player: Player, planned: any): (boolean, string?)
	return writeAndCommit(player, planned, function(): boolean
		for _, change in planned.changes do
			local itemId, delta = change.itemId, change.delta
			local def = readDef(itemId)
			if def == nil then
				return false
			elseif delta > 0 then
				if not writeAdd(player, itemId, def, delta) then
					return false
				end
				tryAutoHotbar(player, itemId)
			elseif not writeRemove(player, itemId, -delta) then
				return false
			else
				cleanOrphanedHotbarPins(player, itemId)
			end
		end
		refreshWeight(player)
		return true
	end)
end

-- Makes a change the gate has planned: projection, commit, then one event per item whose carried units
-- changed. (true) or (false, code); after a refusal nothing changed.
function Inventory.commitPlanned(player: Player, planned: any): (boolean, string?)
	if capacityGate == nil or type(planned) ~= "table" or type(planned.changes) ~= "table" then
		return false, "unavailable"
	end
	local ok, code = applyPlanned(player, planned)
	if ok then
		for _, change in planned.changes do
			fireChanged(player, if change.delta > 0 then "add" else "remove", { itemId = change.itemId })
		end
	end
	return ok, code
end

-- Without a gate the slots are the items: `write` on a slot snapshot, restored when it fails.
local function writeOwnSlots(player: Player, write: () -> boolean): boolean
	local snap = {}
	for n = 1, getMaxSlots(player) do
		snap[n] = { itemId = getSlotItemId(player, n), qty = getSlotQty(player, n) }
	end
	local ok, result = pcall(write)
	if not ok or not result then
		for n, slot in snap do
			setSlot(player, n, slot.itemId, slot.qty)
		end
	end
	refreshWeight(player)
	if not ok then
		error(result, 0)
	end
	return result
end

local function addQty(player: Player, itemId: string, amount: number): (boolean, string?)
	local def = readDef(itemId)
	if not def then
		return false, "unknown-item"
	end
	amount = math.floor(amount)
	if amount <= 0 then
		return false, "bad-amount"
	end

	local maxWeight = tonumber(player:GetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR)) or BASE_POCKET_WEIGHT
	if computeWeight(player) + weightOf(def) * amount > maxWeight + 0.001 then
		return false, "full"
	end

	if capacityGate ~= nil then
		local planned, code = askGate("plan", player, { kind = "add", itemId = itemId, n = amount })
		if planned == nil then
			return false, code -- the grid refuses: nothing was written
		end
		return applyPlanned(player, planned)
	end
	local placed = writeOwnSlots(player, function()
		return writeAdd(player, itemId, def, amount)
	end)
	return placed, if placed then nil else "full"
end

-- Eldoria G3a: `instanceId` (optional) pins the grid stack the gate removes from (drop by stack);
-- the slot writes stay LIFO.
local function removeQty(
	player: Player,
	itemId: string,
	amount: number,
	instanceId: string?
): (boolean, string?)
	amount = math.floor(amount)
	if amount <= 0 then
		return false, "bad-amount"
	end
	if capacityGate ~= nil then
		local planned, code =
			askGate("plan", player, { kind = "remove", itemId = itemId, n = amount, instanceId = instanceId })
		if planned == nil then
			return false, code
		end
		return applyPlanned(player, planned)
	end
	if instanceId ~= nil or getTotalQty(player, itemId) < amount then
		return false, "insufficient" -- a pinned removal needs the grid
	end
	return writeOwnSlots(player, function()
		return writeRemove(player, itemId, amount)
	end), nil
end

-- ── Consume ───────────────────────────────────────────────────────────────────

local function consume(player: Player, itemId: string, slot: number?): boolean
	local def = readDef(itemId)
	if not def or not def.onConsume then
		return false
	end

	local now = os.clock()
	if lastUse[player] and now - lastUse[player] < USE_COOLDOWN then
		return false
	end
	lastUse[player] = now

	-- Decrement first (authoritative) so a double-fire can't double-apply effects.
	if not removeQty(player, itemId, 1) then
		return false
	end

	-- Apply every onConsume entry through the stat-effects layer. Keys are stat names; values
	-- are signed deltas (afflictions rise toward 100=bad, so feeding is e.g. Hunger = -15).
	for statName, delta in def.onConsume do
		if type(statName) == "string" and type(delta) == "number" then
			SurvivalStats.adjust(player, statName, delta)
		end
	end

	cleanOrphanedHotbarPins(player, itemId)
	-- Every successful consume fires item:use — the seam for eat animations, sounds, or
	-- modifier logic (e.g. Stats.removeModifier to stop an ongoing poison tick).
	Hooks.run("item:use", { player = player, itemId = itemId, def = def, slot = slot })
	EventBridge.fire("item:use", player, { itemId = itemId, slot = slot })
	fireChanged(player, "use", { itemId = itemId })
	return true
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Public API (surfaced on SurvivorCore.Inventory after start; acts on live players)
-- ═══════════════════════════════════════════════════════════════════════════

-- Add `amount` of an item; weight-checked. Returns true only if ALL were placed. Auto-pins
-- hotbar-eligible items. This is the pickup path (gather grants, demo pickups, etc.).
-- A refusal answers false plus a code: "full", or one of the gate's.
function Inventory.add(player: Player, itemId: string, amount: number?): (boolean, string?)
	local id = sanitizeItemId(itemId)
	if id == "" then
		return false, "unknown-item"
	end
	local ok, code = addQty(player, id, math.max(1, math.floor(tonumber(amount) or 1)))
	if ok then
		tryAutoHotbar(player, id)
		fireChanged(player, "add", { itemId = id })
	end
	return ok, code
end

-- Remove `amount` of an item (LIFO across slots). Returns false (plus a code) if the player has fewer.
-- Eldoria G3a: optional `instanceId` = pinned grid stack (see removeQty).
function Inventory.remove(
	player: Player,
	itemId: string,
	amount: number?,
	instanceId: string?
): (boolean, string?)
	local id = sanitizeItemId(itemId)
	if id == "" then
		return false, "unknown-item"
	end
	if instanceId ~= nil and type(instanceId) ~= "string" then
		return false, "bad-op"
	end
	local ok, code = removeQty(player, id, math.max(1, math.floor(tonumber(amount) or 1)), instanceId)
	if ok then
		cleanOrphanedHotbarPins(player, id)
		fireChanged(player, "remove", { itemId = id })
	end
	return ok, code
end

-- Take `removing` out and put `adding` in as ONE change (both { [itemId] = n }): all or nothing, so a craft or a
-- basket needs no refund. Only with a gate. (true) or (false, code).
function Inventory.exchange(
	player: Player,
	removing: { [string]: number },
	adding: { [string]: number }
): (boolean, string?)
	if capacityGate == nil then
		return false, "unavailable"
	end
	local weight = computeWeight(player)
	for itemId, n in removing do
		weight -= weightOf(readDef(itemId)) * n
	end
	for itemId, n in adding do
		weight += weightOf(readDef(itemId)) * n
	end
	local maxWeight = tonumber(player:GetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR)) or BASE_POCKET_WEIGHT
	if weight > maxWeight + 0.001 and next(adding) ~= nil then
		return false, "full"
	end
	local planned, code = askGate("planExchange", player, removing, adding)
	if planned == nil then
		return false, code
	end
	return Inventory.commitPlanned(player, planned)
end

function Inventory.getQty(player: Player, itemId: string): number
	return getTotalQty(player, sanitizeItemId(itemId))
end

function Inventory.has(player: Player, itemId: string, amount: number?): boolean
	return getTotalQty(player, sanitizeItemId(itemId)) >= math.max(1, math.floor(tonumber(amount) or 1))
end

-- A read-only snapshot of the occupied slots (for tools / tests / custom UIs).
function Inventory.getSlots(player: Player): { { slot: number, itemId: string, qty: number } }
	local out = {}
	for n = 1, getMaxSlots(player) do
		local id = getSlotItemId(player, n)
		if id ~= "" then
			table.insert(out, { slot = n, itemId = id, qty = getSlotQty(player, n) })
		end
	end
	return out
end

-- A read-only snapshot of WORN equipment: { { slot = "back", itemId = "reed_satchel" }, … }.
function Inventory.getEquipment(player: Player): { { slot: string, itemId: string } }
	local out = {}
	for _, slotName in InventoryTypes.EQUIP_SLOTS do
		local id = tostring(player:GetAttribute(InventoryTypes.equipSlotAttr(slotName)) or "")
		if id ~= "" then
			table.insert(out, { slot = slotName, itemId = id })
		end
	end
	return out
end

-- Add as many of `amount` as actually fit (weight + slots), one unit at a time, and return the
-- granted count. `Inventory.add` is all-or-nothing on weight but can PARTIALLY place on slot
-- exhaustion — loot-bag restore needs the exact number granted so nothing dupes or vanishes.
function Inventory.addUpTo(player: Player, itemId: string, amount: number): number
	local id = sanitizeItemId(itemId)
	if id == "" then
		return 0
	end
	local want = math.max(0, math.floor(tonumber(amount) or 0))
	local granted = 0
	local gate = capacityGate
	if gate ~= nil then
		-- One question to the grid instead of one addQty(1) per unit; the carry weight (zero today)
		-- still caps the count, then the whole fitting amount is added all-or-nothing.
		local def = readDef(id)
		if def and want > 0 then
			local w = weightOf(def)
			if w > 0 then
				local maxWeight = tonumber(player:GetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR))
					or BASE_POCKET_WEIGHT
				want = math.min(want, math.max(0, math.floor((maxWeight + 0.001 - computeWeight(player)) / w)))
			end
			local fit = if want > 0 then math.min(want, gate.fitCount(player, id, want)) else 0
			if fit > 0 and addQty(player, id, fit) then -- the first result only
				granted = fit
			end
		end
	else
		for _ = 1, want do
			if not addQty(player, id, 1) then
				break
			end
			granted += 1
		end
	end
	if granted > 0 then
		tryAutoHotbar(player, id)
		fireChanged(player, "add", { itemId = id })
	end
	return granted
end

-- Normalize a basket given as either a list ({ { itemId, qty }, … }) or a map ({ itemId = qty })
-- into a clean list, dropping empty ids / non-positive quantities.
local function normalizeBasket(basket: any): { { itemId: string, qty: number } }
	local out = {}
	if type(basket) ~= "table" then
		return out
	end
	if #basket > 0 then
		for _, e in ipairs(basket) do
			if type(e) == "table" then
				local id = sanitizeItemId(e.itemId)
				local qty = math.floor(tonumber(e.qty) or 0)
				if id ~= "" and qty > 0 then
					table.insert(out, { itemId = id, qty = qty })
				end
			end
		end
	else
		for k, v in pairs(basket) do
			if type(k) == "string" then
				local id = sanitizeItemId(k)
				local qty = math.floor(tonumber(v) or 0)
				if id ~= "" and qty > 0 then
					table.insert(out, { itemId = id, qty = qty })
				end
			end
		end
	end
	return out
end

-- Non-mutating fit oracle: would ALL of `incoming` fit (weight + slots) if the player ALSO shed
-- `opts.alsoRemoving` first? Mirrors addQty's fill order exactly (partial stacks, then empties) on
-- a working copy of the slot occupancy, so it's an exact predicate — the anti-dupe pre-flight the
-- trade commit needs (there is otherwise no whole-basket capacity check). `incoming` /
-- `alsoRemoving` accept either a { { itemId, qty } } list or an { itemId = qty } map.
function Inventory.canAccept(player: Player, incoming: any, opts: { alsoRemoving: any? }?): boolean
	local maxWeight = tonumber(player:GetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR)) or BASE_POCKET_WEIGHT
	local maxSlots = getMaxSlots(player)

	-- Working copy of slot occupancy.
	local sItem, sQty = {}, {}
	for n = 1, maxSlots do
		sItem[n] = getSlotItemId(player, n)
		sQty[n] = getSlotQty(player, n)
	end
	local weightLeft = maxWeight - computeWeight(player)

	-- Simulate the player shedding their own basket first (LIFO, like removeQty), freeing weight.
	for _, r in normalizeBasket(opts and opts.alsoRemoving) do
		local def = readDef(r.itemId)
		local left = r.qty
		for n = maxSlots, 1, -1 do
			if left <= 0 then
				break
			end
			if sItem[n] == r.itemId then
				local t = math.min(left, sQty[n])
				sQty[n] -= t
				if sQty[n] == 0 then
					sItem[n] = ""
				end
				left -= t
				weightLeft += weightOf(def) * t
			end
		end
	end

	-- Simulate placing the incoming basket (partial stacks first, then empty slots) + weight.
	for _, it in normalizeBasket(incoming) do
		local def = readDef(it.itemId)
		if not def then
			return false
		end
		if weightLeft - weightOf(def) * it.qty < -0.001 then
			return false
		end
		weightLeft -= weightOf(def) * it.qty
		local cap, remaining = stackMax(def), it.qty
		for n = 1, maxSlots do
			if remaining <= 0 then
				break
			end
			if sItem[n] == it.itemId then
				local add = math.min(remaining, cap - sQty[n])
				if add > 0 then
					sQty[n] += add
					remaining -= add
				end
			end
		end
		for n = 1, maxSlots do
			if remaining <= 0 then
				break
			end
			if sItem[n] == "" then
				local take = math.min(remaining, cap)
				sItem[n] = it.itemId
				sQty[n] = take
				remaining -= take
			end
		end
		if remaining > 0 then
			return false
		end
	end

	-- With a capacity gate the grid is the capacity authority: it must accept the same basket after
	-- the same shedding. Without a gate nothing changes.
	local gate = capacityGate
	if gate ~= nil then
		local incomingMap: { [string]: number } = {}
		for _, it in normalizeBasket(incoming) do
			incomingMap[it.itemId] = (incomingMap[it.itemId] or 0) + it.qty
		end
		local removingMap: { [string]: number } = {}
		for _, r in normalizeBasket(opts and opts.alsoRemoving) do
			removingMap[r.itemId] = (removingMap[r.itemId] or 0) + r.qty
		end
		local alsoRemoving = if next(removingMap) ~= nil then removingMap else nil
		if next(incomingMap) ~= nil then
			-- Fail closed: a gate that errors refuses the basket instead of crashing the caller.
			local okGate, accepted = pcall(gate.canAcceptBasket, player, incomingMap, alsoRemoving)
			if not okGate or accepted ~= true then
				return false
			end
		end
	end

	return true
end

-- Directly restore an item into an EMPTY equip slot (the loot-bag pickup path: re-equipping a
-- dropped satchel FIRST re-grows slots/weight before ordinary stacks restore). Validates the def
-- actually belongs in that slot.
function Inventory.restoreEquip(player: Player, slotName: string, itemId: string): boolean
	if capacityGate ~= nil then
		return false -- fail closed: equipment is not accounted by the capacity gate
	end
	if not table.find(InventoryTypes.EQUIP_SLOTS, slotName) then
		return false
	end
	local attr = InventoryTypes.equipSlotAttr(slotName)
	if tostring(player:GetAttribute(attr) or "") ~= "" then
		return false -- occupied; caller falls back to a normal stack grant
	end
	local def = readDef(sanitizeItemId(itemId))
	local slotOk = def and typeof(def.equipment) == "table" and def.equipment.slot == slotName
	if not slotOk then
		return false
	end
	player:SetAttribute(attr, def.id or itemId)
	recalcBackpackCapacity(player)
	refreshWeight(player)
	fireChanged(player, "equip", { itemId = itemId, equipSlot = slotName })
	return true
end

-- Snapshot-and-clear EVERYTHING (death path). Raises, with nothing changed, when the gate refuses. Returns the snapshot so the caller (loot bags) can
-- spill it into the world. Order is load-bearing: slots are captured and cleared while the
-- backpack bonus is still live — clearing the Back slot first would shrink MaxInvSlots and orphan
-- the bonus slots' items mid-flight.
function Inventory.clearAll(
	player: Player,
	opts: { equipment: boolean? }?
): {
	slots: { { itemId: string, qty: number } },
	equipment: { { slot: string, itemId: string } },
}
	local dropEquipment = (opts and opts.equipment) ~= false

	-- 1-2. Capture maxSlots with the satchel bonus live, snapshot slots — plus a defensive sweep
	-- for orphaned InvSlot_N beyond the current max (leftovers from an earlier capacity shrink).
	local maxSlots = getMaxSlots(player)
	local slotNumbers: { number } = {}
	for n = 1, maxSlots do
		table.insert(slotNumbers, n)
	end
	for attr in player:GetAttributes() do
		local n = tonumber(string.match(attr, "^InvSlot_(%d+)$"))
		if n and n > maxSlots then
			table.insert(slotNumbers, n)
		end
	end
	local slots = {}
	for _, n in slotNumbers do
		local id = getSlotItemId(player, n)
		if id ~= "" then
			table.insert(slots, { itemId = id, qty = getSlotQty(player, n) })
		end
	end

	-- 3. Snapshot equipment (before any clearing).
	local equipment = if dropEquipment then Inventory.getEquipment(player) else {}

	-- With a gate the ledger decides: a refused plan or commit raises, with every item still there.
	local planned: any = nil
	if capacityGate ~= nil then
		local code
		planned, code = askGate("planClear", player)
		if planned == nil then
			error("inventory not cleared: " .. tostring(code), 0)
		end
	end
	local function write(): boolean
		-- 4. Hotbar pins + the equipped-slot attr (ToolEquip drops the held tool off this signal).
		for slot = 1, HOTBAR_SIZE do
			player:SetAttribute(InventoryTypes.hotbarSlotAttr(slot), nil)
		end
		player:SetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR, nil)

		-- 5. Clear the slots (including orphans), THEN 6. equipment.
		for _, n in slotNumbers do
			setSlot(player, n, "", 0)
		end
		if dropEquipment then
			for _, slotName in InventoryTypes.EQUIP_SLOTS do
				player:SetAttribute(InventoryTypes.equipSlotAttr(slotName), nil)
			end
		end

		-- 7. Recalc capacity/weight once, and let every UI seam re-render.
		recalcBackpackCapacity(player)
		refreshWeight(player)
		return true
	end
	if planned == nil then
		write()
	else
		local cleared, code = writeAndCommit(player, planned, write)
		if not cleared then
			error("inventory not cleared: " .. tostring(code), 0)
		end
	end
	fireChanged(player, "clear")

	return { slots = slots, equipment = equipment }
end

-- Move/merge/swap two inventory slots (the drag-and-drop primitive). Same item → merge up to
-- the stack cap (overflow stays in the source); different (or one empty) → swap.
function Inventory.move(player: Player, fromSlot: number, destSlot: number): boolean
	local maxSlots = getMaxSlots(player)
	local a, b = toSlot(fromSlot), toSlot(destSlot)
	if a < 1 or a > maxSlots or b < 1 or b > maxSlots or a == b then
		return false
	end

	local itemA, qtyA = getSlotItemId(player, a), getSlotQty(player, a)
	local itemB, qtyB = getSlotItemId(player, b), getSlotQty(player, b)

	if itemA ~= "" and itemA == itemB then
		local cap = stackMax(readDef(itemA))
		local transfer = math.min(qtyA, cap - qtyB)
		if transfer > 0 then
			setSlot(player, b, itemB, qtyB + transfer)
			setSlot(player, a, itemA, qtyA - transfer)
		end
	else
		setSlot(player, a, itemB, qtyB)
		setSlot(player, b, itemA, qtyA)
	end

	refreshWeight(player)
	fireChanged(player, "move")
	return true
end

-- Documented alias (the issue lists both names; one implementation).
Inventory.swap = Inventory.move

-- Split `qty` off a slot into the first free slot. `1 <= qty < slotQty`; needs a free slot.
function Inventory.split(player: Player, slot: number, qty: number): boolean
	local maxSlots = getMaxSlots(player)
	local s = toSlot(slot)
	if s < 1 or s > maxSlots then
		return false
	end
	local itemId = getSlotItemId(player, s)
	if itemId == "" then
		return false
	end
	local slotQty = getSlotQty(player, s)
	local splitQty = toSlot(qty)
	if splitQty < 1 or splitQty >= slotQty then
		return false
	end

	local freeSlot: number? = nil
	for n = 1, maxSlots do
		if n ~= s and getSlotItemId(player, n) == "" then
			freeSlot = n
			break
		end
	end
	if not freeSlot then
		return false
	end

	setSlot(player, s, itemId, slotQty - splitQty)
	setSlot(player, freeSlot, itemId, splitQty)
	fireChanged(player, "split")
	return true
end

-- Equip the item in inventory slot `invSlot` into its equipment slot. The item dictates its
-- slot (via def.equipment.slot, or `back` for a def with a backpack table); an explicit
-- equipSlotName must match. `back` recomputes capacity.
function Inventory.equip(player: Player, invSlot: number, equipSlotName: string?): boolean
	if capacityGate ~= nil then
		return false -- fail closed: the slot write would leave the grid out of sync
	end
	local maxSlots = getMaxSlots(player)
	local s = toSlot(invSlot)
	if s < 1 or s > maxSlots then
		return false
	end
	local itemId = getSlotItemId(player, s)
	if itemId == "" then
		return false
	end
	local def = readDef(itemId)
	if not def then
		return false
	end

	-- Resolve the slot the item declares.
	local resolved: string? = nil
	if def.equipment and type(def.equipment.slot) == "string" then
		resolved = string.lower(def.equipment.slot)
	elseif def.backpack then
		resolved = InventoryTypes.BACK_SLOT
	end
	if not resolved or not InventoryTypes.isEquipSlot(resolved) then
		return false
	end
	if equipSlotName ~= nil and string.lower(equipSlotName) ~= resolved then
		return false -- can't force an item into a slot it doesn't declare
	end
	if resolved == InventoryTypes.BACK_SLOT and not def.backpack then
		return false
	end

	local attr = InventoryTypes.equipSlotAttr(resolved)
	local current = player:GetAttribute(attr)
	if type(current) == "string" and current ~= "" then
		return false -- slot occupied
	end

	setSlot(player, s, "", 0)
	player:SetAttribute(attr, itemId)
	if resolved == InventoryTypes.BACK_SLOT then
		recalcBackpackCapacity(player)
	end
	refreshWeight(player)
	-- TODO (EquipEffects): a future layer subscribes to inventory:changed{kind="equip"} and
	-- applies an item's attribute modifiers (armor → defense, etc.) via Stats.addModifier.
	fireChanged(player, "equip", { equipSlot = resolved, itemId = itemId })
	return true
end

-- Return an equipped item to inventory. `back` enforces the unequip rules. Returns
-- (false, reason) on rejection so the caller can surface a message.
function Inventory.unequip(player: Player, equipSlotName: string): (boolean, string?)
	if capacityGate ~= nil then
		-- Fail closed before anything is touched (the equip attribute is never cleared here).
		return false, "Equipment is unavailable while the grid gate is active"
	end
	if type(equipSlotName) ~= "string" or not InventoryTypes.isEquipSlot(equipSlotName) then
		return false, "Unknown equipment slot"
	end
	local slotName = string.lower(equipSlotName)
	local attr = InventoryTypes.equipSlotAttr(slotName)
	local equipped = player:GetAttribute(attr)
	if type(equipped) ~= "string" or equipped == "" then
		return false, "Nothing equipped"
	end

	if slotName == InventoryTypes.BACK_SLOT then
		local def = readDef(equipped)
		local bpSlots = (def and def.backpack and tonumber(def.backpack.slots)) or 0
		-- The backpack-granted slots must be empty (they vanish when capacity shrinks).
		for n = BASE_POCKET_SLOTS + 1, BASE_POCKET_SLOTS + bpSlots do
			if getSlotItemId(player, n) ~= "" then
				return false, "Empty backpack slots first"
			end
		end
		-- A pocket slot must be free to hold the satchel itself.
		local hasFree = false
		for n = 1, BASE_POCKET_SLOTS do
			if getSlotItemId(player, n) == "" then
				hasFree = true
				break
			end
		end
		if not hasFree then
			return false, "No free inventory slot"
		end
		player:SetAttribute(attr, nil)
		recalcBackpackCapacity(player)
		addQty(player, equipped, 1)
	else
		local hasFree = false
		for n = 1, getMaxSlots(player) do
			if getSlotItemId(player, n) == "" then
				hasFree = true
				break
			end
		end
		if not hasFree then
			return false, "No free inventory slot"
		end
		player:SetAttribute(attr, nil)
		addQty(player, equipped, 1)
	end

	refreshWeight(player)
	fireChanged(player, "unequip", { equipSlot = slotName, itemId = equipped })
	return true
end

-- Pin (itemId present, must exist in inventory) or unpin (nil) a hotbar slot.
function Inventory.setHotbar(player: Player, hotbarSlot: number, itemId: string?): boolean
	local slot = toSlot(hotbarSlot)
	if slot < 1 or slot > HOTBAR_SIZE then
		return false
	end
	local attr = InventoryTypes.hotbarSlotAttr(slot)

	if itemId == nil then
		-- Unpin.
		if tostring(player:GetAttribute(attr) or "") == "" then
			return false
		end
		player:SetAttribute(attr, nil)
		if math.floor(tonumber(player:GetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR)) or 0) == slot then
			player:SetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR, nil)
		end
		fireChanged(player, "hotbar")
		return true
	end

	-- Pin: no category gate — an explicit drag to the hotbar is always allowed.
	local id = sanitizeItemId(itemId)
	if id == "" or not readDef(id) or getTotalQty(player, id) < 1 then
		return false
	end
	player:SetAttribute(attr, id)
	fireChanged(player, "hotbar")
	return true
end

-- Reorder two hotbar slots, keeping the active-slot pointer accurate.
function Inventory.swapHotbar(player: Player, slotA: number, slotB: number): boolean
	local a, b = toSlot(slotA), toSlot(slotB)
	if a < 1 or a > HOTBAR_SIZE or b < 1 or b > HOTBAR_SIZE or a == b then
		return false
	end
	local attrA, attrB = InventoryTypes.hotbarSlotAttr(a), InventoryTypes.hotbarSlotAttr(b)
	local itemA = tostring(player:GetAttribute(attrA) or "")
	local itemB = tostring(player:GetAttribute(attrB) or "")
	player:SetAttribute(attrA, itemB ~= "" and itemB or nil)
	player:SetAttribute(attrB, itemA ~= "" and itemA or nil)

	local equipped = math.floor(tonumber(player:GetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR)) or 0)
	if equipped == a then
		player:SetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR, b)
	elseif equipped == b then
		player:SetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR, a)
	end
	fireChanged(player, "hotbar")
	return true
end

-- Use an item. Pass a hotbar slot index (sets the active slot + uses that pin) or an itemId.
function Inventory.useSlot(player: Player, hotbarSlotOrItemId: number | string): boolean
	if type(hotbarSlotOrItemId) == "number" then
		local slot = toSlot(hotbarSlotOrItemId)
		if slot < 1 or slot > HOTBAR_SIZE then
			return false
		end
		player:SetAttribute(InventoryTypes.HOTBAR_EQUIPPED_ATTR, slot)
		local itemId = tostring(player:GetAttribute(InventoryTypes.hotbarSlotAttr(slot)) or "")
		if itemId == "" then
			return false
		end
		return consume(player, sanitizeItemId(itemId), nil)
	end
	return consume(player, sanitizeItemId(hotbarSlotOrItemId), nil)
end

-- ── Per-player lifecycle ───────────────────────────────────────────────────

local function initPlayer(player: Player)
	if player:GetAttribute(InventoryTypes.MAX_SLOTS_ATTR) == nil then
		player:SetAttribute(InventoryTypes.MAX_SLOTS_ATTR, BASE_POCKET_SLOTS)
	end
	if player:GetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR) == nil then
		player:SetAttribute(InventoryTypes.MAX_CARRY_WEIGHT_ATTR, BASE_POCKET_WEIGHT)
	end
	if player:GetAttribute(InventoryTypes.CARRY_WEIGHT_ATTR) == nil then
		player:SetAttribute(InventoryTypes.CARRY_WEIGHT_ATTR, 0)
	end

	-- Recompute weight on out-of-band slot writes; recompute capacity if the backpack changes
	-- (future-proofs a DataStore restore that sets EquipSlot_Back after init).
	player.AttributeChanged:Connect(function(attrName)
		if string.sub(attrName, 1, 8) == "InvSlot_" or string.sub(attrName, 1, 7) == "InvQty_" then
			refreshWeight(player)
		elseif attrName == InventoryTypes.equipSlotAttr(InventoryTypes.BACK_SLOT) then
			recalcBackpackCapacity(player)
			refreshWeight(player)
		end
	end)

	task.defer(function()
		if player.Parent then
			recalcBackpackCapacity(player)
			refreshWeight(player)
		end
	end)
end

-- ── Remote handlers (validated client → server requests) ────────────────────

local function wireRemotes()
	Remotes.event("InventorySwapSlots").OnServerEvent:Connect(function(player, slotA, slotB)
		Inventory.move(player, slotA, slotB)
	end)
	Remotes.event("InventorySplitStack").OnServerEvent:Connect(function(player, slot, qty)
		Inventory.split(player, slot, qty)
	end)
	Remotes.event("InventoryUseItem").OnServerEvent:Connect(function(player, invSlot)
		local maxSlots = getMaxSlots(player)
		local s = toSlot(invSlot)
		if s < 1 or s > maxSlots then
			return
		end
		consume(player, getSlotItemId(player, s), s)
	end)
	Remotes.event("InventoryEquip").OnServerEvent:Connect(function(player, invSlot, equipSlotName)
		Inventory.equip(player, invSlot, type(equipSlotName) == "string" and equipSlotName or nil)
	end)
	Remotes.event("InventoryUnequip").OnServerEvent:Connect(function(player, equipSlotName)
		if type(equipSlotName) == "string" then
			Inventory.unequip(player, equipSlotName)
		end
	end)
	Remotes.event("InventorySetHotbar").OnServerEvent:Connect(function(player, hotbarSlot, itemId)
		Inventory.setHotbar(player, hotbarSlot, type(itemId) == "string" and itemId or nil)
	end)
	Remotes.event("InventorySwapHotbar").OnServerEvent:Connect(function(player, slotA, slotB)
		Inventory.swapHotbar(player, slotA, slotB)
	end)
	Remotes.event("InventoryUseHotbar").OnServerEvent:Connect(function(player, hotbarSlot)
		Inventory.useSlot(player, toSlot(hotbarSlot))
	end)
end

function Inventory.start(_options: { [string]: any }?)
	assert(not started, "Inventory.start() called twice")
	started = true

	local cfg = InventoryConfig.get()
	BASE_POCKET_SLOTS = math.max(1, math.floor(tonumber(cfg.BasePocketSlots) or 5))
	BASE_POCKET_WEIGHT = math.max(0, tonumber(cfg.BasePocketWeight) or 5)
	HOTBAR_SIZE = math.max(1, math.floor(tonumber(cfg.HotbarSize) or 9))
	USE_COOLDOWN = math.max(0, tonumber(cfg.UseCooldownSeconds) or 2.0)
	AUTO_HOTBAR_CATEGORIES = {}
	for _, category in cfg.AutoHotbarCategories or {} do
		if type(category) == "string" then
			AUTO_HOTBAR_CATEGORIES[category] = true
		end
	end

	-- Replicate item display data (name/icon/stack/…) so client UI can render items the game
	-- registered server-side. Games should register items before SurvivorCore.start().
	ItemData.publish(Items.getAll())

	for _, player in Players:GetPlayers() do
		initPlayer(player)
	end
	Players.PlayerAdded:Connect(initPlayer)
	Players.PlayerRemoving:Connect(function(player)
		lastUse[player] = nil
	end)

	wireRemotes()
end

return Inventory
