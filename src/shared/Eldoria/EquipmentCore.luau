--!strict
--[[
	Eldoria equipment, pure core (S1). No Roblox types or services, no wiring: nothing here touches an
	inventory, a profile, a Tool or a character. Every function returns a NEW state and never mutates
	its input. Definitions are injected (itemId -> def); an Armor def has Type == "Armor", equipSlot
	(a category, see CATEGORY_SLOTS) and armor (finite number >= 0).

	State: { slots = { [slotId] = Entry } }, Entry = { instanceId, itemId, extras }. `extras` is opaque
	owner data (wear, enchantments, ...): it is deep-copied on every way in and out and never inspected.
	An equipped entry is a REFERENCE to an owned instance (InventorySchema v2 `equipped` holds only
	instance ids); the instance record stays in the overflow list, so serialize() returns ids only.

	Slots (stable ids, SLOT_ORDER): head, chest, legs, feet, hands, offhand, ring1, neck.
	Future extension (NOT added): a second ring slot "ring2" would be appended to SLOT_ORDER and to
	CATEGORY_SLOTS.ring; saved data stays valid because it never stores slot ids.
]]

local EquipmentCore = {}

export type Entry = { instanceId: string, itemId: string, extras: any }
export type State = { slots: { [string]: Entry } }
export type Plan = { state: State, displaced: Entry?, entry: Entry? }

-- Tunables for mitigate(). Reduction fraction = MAX_REDUCTION * a / (a + ARMOR_HALF) for armor total a:
-- strictly increasing, 0 at a = 0, approaches but never reaches MAX_REDUCTION (< 1, so damage never
-- drops to zero from armor alone). ARMOR_HALF is the armor that gives half of MAX_REDUCTION.
EquipmentCore.MAX_REDUCTION = 0.8
EquipmentCore.ARMOR_HALF = 100

EquipmentCore.SLOT_ORDER = { "head", "chest", "legs", "feet", "hands", "offhand", "ring1", "neck" }

-- ItemData equipSlot category -> slot ids allowed, in auto-pick order.
EquipmentCore.CATEGORY_SLOTS = {
	head = { "head" },
	chest = { "chest" },
	legs = { "legs" },
	feet = { "feet" },
	hands = { "hands" },
	offhand = { "offhand" },
	ring = { "ring1" },
	neck = { "neck" },
}

local SLOT_SET: { [string]: boolean } = {}
for _, slot in EquipmentCore.SLOT_ORDER do
	SLOT_SET[slot] = true
end

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function deepCopy(value: any, seen: { [any]: any }?): any
	if type(value) ~= "table" then
		return value
	end
	local memo = seen or {}
	if memo[value] ~= nil then
		return memo[value]
	end
	local out = {}
	memo[value] = out
	for k, v in value do
		out[deepCopy(k, memo)] = deepCopy(v, memo)
	end
	return out
end

local function copyEntry(entry: Entry): Entry
	return { instanceId = entry.instanceId, itemId = entry.itemId, extras = deepCopy(entry.extras) }
end

local function copyState(state: State): State
	local slots: { [string]: Entry } = {}
	for slot, entry in state.slots do
		slots[slot] = copyEntry(entry)
	end
	return { slots = slots }
end

local function validState(state: any): boolean
	return type(state) == "table" and type(state.slots) == "table"
end

local function nonEmptyString(v: any): boolean
	return type(v) == "string" and v ~= ""
end

local function armorDef(defs: any, itemId: string): any
	if type(defs) ~= "table" then
		return nil
	end
	local def = defs[itemId]
	if type(def) == "table" and def.Type == "Armor" and finite(def.armor) and def.armor >= 0 then
		return def
	end
	return nil
end

function EquipmentCore.new(): State
	return { slots = {} }
end

-- Picks the target slot. Explicit slot must be one of the def's allowed slots. Auto-pick takes the
-- first free allowed slot, else the first allowed slot (the occupant is then displaced).
local function pickSlot(state: State, def: any, slot: any): (string?, string?)
	local allowed = EquipmentCore.CATEGORY_SLOTS[def.equipSlot]
	if slot ~= nil then
		if type(slot) ~= "string" or not SLOT_SET[slot] then
			return nil, "bad_slot"
		end
		if allowed ~= nil and table.find(allowed, slot) ~= nil then
			return slot, nil
		end
		return nil, "wrong_slot"
	end
	if allowed == nil then
		return nil, "wrong_slot"
	end
	for _, candidate in allowed do
		if state.slots[candidate] == nil then
			return candidate, nil
		end
	end
	return allowed[1], nil
end

-- entry.quantity is optional (an instance record carries it); anything but 1 is refused.
-- Returns ok, slot|code. Never mutates.
local function check(state: any, defs: any, entry: any, slot: any): (boolean, string)
	if not validState(state) or type(entry) ~= "table" then
		return false, "invalid"
	end
	if not nonEmptyString(entry.instanceId) or not nonEmptyString(entry.itemId) then
		return false, "invalid"
	end
	if slot ~= nil and (type(slot) ~= "string" or not SLOT_SET[slot]) then
		return false, "bad_slot"
	end
	local def = armorDef(defs, entry.itemId)
	if def == nil then
		return false, "not_armor"
	end
	if entry.quantity ~= nil and entry.quantity ~= 1 then
		return false, "quantity"
	end
	-- The same instance can never sit in two slots (or twice in one).
	for _, equipped in state.slots do
		if equipped.instanceId == entry.instanceId then
			return false, "invalid"
		end
	end
	local target, code = pickSlot(state, def, slot)
	if target == nil then
		return false, code or "wrong_slot"
	end
	return true, target
end

-- Codes: invalid, bad_slot, not_armor, quantity, wrong_slot. Returns true or false, code.
function EquipmentCore.canEquip(state: State, defs: any, entry: any, slot: string?): (boolean, string?)
	local ok, result = check(state, defs, entry, slot)
	if ok then
		return true, nil
	end
	return false, result
end

-- Plan: { state = new state, displaced = previous occupant (same instanceId and extras) or nil }.
function EquipmentCore.planEquip(state: State, defs: any, entry: any, slot: string?): (any, string?)
	local ok, result = check(state, defs, entry, slot)
	if not ok then
		return false, result
	end
	local out = copyState(state)
	local displaced: Entry? = nil
	local previous = out.slots[result]
	if previous ~= nil then
		displaced = previous
	end
	out.slots[result] = copyEntry(entry :: Entry)
	return { state = out, displaced = displaced }, nil
end

-- Plan: { state = new state, entry = removed entry }. Codes: bad_slot, empty, invalid.
function EquipmentCore.planUnequip(state: State, slot: string): (any, string?)
	if not validState(state) then
		return false, "invalid"
	end
	if type(slot) ~= "string" or not SLOT_SET[slot] then
		return false, "bad_slot"
	end
	local current = state.slots[slot]
	if current == nil then
		return false, "empty"
	end
	local out = copyState(state)
	local removed = out.slots[slot]
	out.slots[slot] = nil
	return { state = out, entry = removed }, nil
end

function EquipmentCore.get(state: State, slot: string): Entry?
	if not validState(state) or type(slot) ~= "string" then
		return nil
	end
	local entry = state.slots[slot]
	if entry == nil then
		return nil
	end
	return copyEntry(entry)
end

-- Sum of armor of equipped Armor defs, scaled by the optional statMultiplier(entry, def) -> number
-- (e.g. rarity or wear). A multiplier that errors, is not finite or is negative counts as 0; unknown
-- or non-Armor defs contribute 0. Result is a finite number >= 0.
function EquipmentCore.totalArmor(state: State, defs: any, statMultiplier: ((Entry, any) -> number)?): number
	if not validState(state) then
		return 0
	end
	local total = 0
	for _, slot in EquipmentCore.SLOT_ORDER do
		local entry = state.slots[slot]
		if entry ~= nil then
			local def = armorDef(defs, entry.itemId)
			if def ~= nil then
				local mult = 1
				if statMultiplier ~= nil then
					local callOk, value = pcall(statMultiplier, copyEntry(entry), def)
					mult = if callOk and finite(value) and value >= 0 then value else 0
				end
				local part = def.armor * mult
				if finite(part) then
					total += part
				end
			end
		end
	end
	return total
end

-- Damage after armor. Raw damage that is not a finite number > 0 yields 0 (invalid input never deals
-- damage). An armor total that is not a finite number > 0 means no armor: raw is returned unchanged.
-- Otherwise raw * (1 - MAX_REDUCTION * a / (a + ARMOR_HALF)): never above raw, never negative, never
-- below raw * (1 - MAX_REDUCTION), non-increasing in a and non-decreasing in raw.
function EquipmentCore.mitigate(rawDamage: number, armorTotal: number): number
	if not finite(rawDamage) or rawDamage <= 0 then
		return 0
	end
	if not finite(armorTotal) or armorTotal <= 0 then
		return rawDamage
	end
	local reduction = EquipmentCore.MAX_REDUCTION * armorTotal / (armorTotal + EquipmentCore.ARMOR_HALF)
	local result = rawDamage * (1 - reduction)
	if result > rawDamage then
		return rawDamage
	end
	if result < 0 then
		return 0
	end
	return result
end

-- InventorySchema v2 `equipped`: a list of instance ids in SLOT_ORDER (references, not items).
function EquipmentCore.serialize(state: State): { string }
	local ids: { string } = {}
	if not validState(state) then
		return ids
	end
	for _, slot in EquipmentCore.SLOT_ORDER do
		local entry = state.slots[slot]
		if entry ~= nil then
			table.insert(ids, entry.instanceId)
		end
	end
	return ids
end

-- Rebuilds a state from `equipped` ids. resolve(instanceId) returns { itemId, extras?, quantity? } for
-- an owned instance or nil. Each id goes to the slot its def allows (auto-pick); anything that cannot
-- be placed is returned in `rejected` as { instanceId, reason } and is never dropped silently
-- (the instance itself stays owned in the overflow list). Reasons: invalid_id, duplicate, unresolved,
-- slot_taken, or a canEquip code.
function EquipmentCore.deserialize(
	ids: any,
	resolve: (string) -> any,
	defs: any
): (State, { { instanceId: any, reason: string } })
	local state = EquipmentCore.new()
	local rejected: { { instanceId: any, reason: string } } = {}
	if type(ids) ~= "table" then
		return state, rejected
	end
	local seen: { [string]: boolean } = {}
	for _, id in ids do
		if not nonEmptyString(id) then
			table.insert(rejected, { instanceId = id, reason = "invalid_id" })
		elseif seen[id] then
			table.insert(rejected, { instanceId = id, reason = "duplicate" })
		else
			seen[id] = true
			local callOk, record = pcall(resolve, id)
			if not callOk or type(record) ~= "table" then
				table.insert(rejected, { instanceId = id, reason = "unresolved" })
			else
				local entry = {
					instanceId = id,
					itemId = record.itemId,
					extras = record.extras,
					quantity = record.quantity,
				}
				local ok, result = check(state, defs, entry, nil)
				if not ok then
					table.insert(rejected, { instanceId = id, reason = result })
				elseif state.slots[result] ~= nil then
					table.insert(rejected, { instanceId = id, reason = "slot_taken" })
				else
					state.slots[result] = copyEntry(entry :: any)
				end
			end
		end
	end
	return state, rejected
end

return EquipmentCore
