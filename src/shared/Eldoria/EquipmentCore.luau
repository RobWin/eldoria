--!strict
--[[
	Eldoria equipment, pure core (S1/S1b). No Roblox types or services, no wiring: nothing here touches an
	inventory, a profile, a Tool or a character. Every function returns a NEW state and never mutates
	its input. Definitions are injected (itemId -> def); an Armor def has Type == "Armor", equipSlot
	(a category, see CATEGORY_SLOTS) and armor (finite number >= 0). A Tool def (Type == "Tool") has the
	equipSlot "weapon" or "tool": hand gear, which never counts as armor.

	State: { slots = { [slotId] = Entry } }, Entry = { instanceId, itemId, extras }. `extras` is opaque
	owner data (wear, enchantments, ...): it is deep-copied on every way in and out and never inspected.
	An equipped entry is a REFERENCE to an owned instance (InventorySchema v2 `equipped` holds only
	instance ids); the instance record stays in the overflow list, so serialize() returns ids only.

	Slots (stable ids, SLOT_ORDER): head, chest, legs, feet, hands, offhand, ring1, neck, then HAND_SLOTS:
	weapon1, weapon2 (category "weapon") and tool (category "tool"). With the config
	ringSlots = 2 a "ring2" slot is added after ring1; saved data stays valid because it never stores slot
	ids (lowering ringSlots 2 -> 1 makes the second ring `slot_taken` on deserialize, never lost).

	Configuration (S1b): EquipmentCore.create(opts) -> api, issues builds an instance bound to a deeply
	frozen, validated config. A bad field falls back to its default and is reported in `issues`; unknown
	option keys are reported and ignored. The module-level functions are the DEFAULT instance
	(create(nil)), so existing callers are unchanged.
	  armorFormula = { maxReduction in (0,1) = 0.8, halfPoint finite > 0 = 100 }
	  twoHandedBlocksOffhand = true     (bool)
	  ringSlots = 1                     (1 or 2)
	  deathRules = { normal = "keep", hardcore = "drop" }   (values "keep" | "drop")

	Two-handed: a def with twoHanded == true (a Tool/weapon, see ItemData) blocks the offhand slot. canEquip
	and planEquip take an optional ctx { heldWeaponId } and refuse an offhand with code "two_handed".
	weaponConflict(state, defs, weaponItemId) covers the reverse order (refuse only, no auto-unequip).
	The rule is about the weapon in the HAND: a two-handed weapon may sit in a weapon slot beside a worn
	offhand, only drawing it is refused.

	Death: deathOutcome(mode, state, isStarter?) is pure and treats weapons and tools in their slots like
	armor. Units in the grid stay with the drainForDeath path. The mode is a plain string passed in (this
	module does not require GameMode); an unknown mode uses "normal".
]]

local EquipmentCore = {}

export type Entry = { instanceId: string, itemId: string, extras: any }
export type State = { slots: { [string]: Entry } }
export type Plan = { state: State, displaced: Entry?, entry: Entry? }
export type DeathOutcome = { keep: State, drop: { [string]: Entry }, state: State }
export type Api = {
	config: any,
	SLOT_ORDER: { string },
	HAND_SLOTS: { string },
	CATEGORY_SLOTS: { [string]: { string } },
	new: () -> State,
	canEquip: (State, any, any, string?, any?) -> (boolean, string?),
	planEquip: (State, any, any, string?, any?) -> (any, string?),
	planUnequip: (State, string) -> (any, string?),
	get: (State, string) -> Entry?,
	totalArmor: (State, any, ((Entry, any) -> number)?) -> number,
	mitigate: (number, number) -> number,
	weaponConflict: (State, any, string) -> (boolean, string?),
	deathOutcome: (any, State, ((Entry) -> any)?) -> DeathOutcome,
	serialize: (State) -> { string },
	deserialize: (any, (string) -> any, any) -> (State, { { instanceId: any, reason: string } }),
}

-- Informational defaults of the armor formula. mitigate() reads the BOUND config, never these fields.
-- Reduction fraction = maxReduction * a / (a + halfPoint) for armor total a: strictly increasing, 0 at
-- a = 0, approaches but never reaches maxReduction (< 1, so armor alone never drops damage to zero).
EquipmentCore.MAX_REDUCTION = 0.8
EquipmentCore.ARMOR_HALF = 100

local DEFAULT_CONFIG = {
	maxReduction = 0.8,
	halfPoint = 100,
	twoHandedBlocksOffhand = true,
	ringSlots = 1,
	deathNormal = "keep",
	deathHardcore = "drop",
}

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

-- equipSlot categories of Tools; an Armor def can never use them and a Tool def only them.
local HAND_CATEGORIES: { [string]: boolean } = { weapon = true, tool = true }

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

-- Anything that has a slot: armor, or a Tool with a declared hand category.
local function equipDef(defs: any, itemId: string): any
	local armor = armorDef(defs, itemId)
	if armor ~= nil then
		return if HAND_CATEGORIES[armor.equipSlot] then nil else armor
	end
	local def = if type(defs) == "table" then defs[itemId] else nil
	if type(def) == "table" and def.Type == "Tool" and HAND_CATEGORIES[def.equipSlot] then
		return def
	end
	return nil
end

local function deepFreeze(value: any)
	if type(value) == "table" and not table.isfrozen(value) then
		for _, v in value do
			deepFreeze(v)
		end
		table.freeze(value)
	end
end

local function describe(v: any): string
	if type(v) == "table" or type(v) == "function" or type(v) == "thread" then
		return type(v)
	end
	return tostring(v)
end

-- Validates opts field by field. Returns the plain config values and the issues list.
local function resolveConfig(opts: any): ({ [string]: any }, { string })
	local issues: { string } = {}
	local cfg: { [string]: any } = {
		maxReduction = DEFAULT_CONFIG.maxReduction,
		halfPoint = DEFAULT_CONFIG.halfPoint,
		twoHandedBlocksOffhand = DEFAULT_CONFIG.twoHandedBlocksOffhand,
		ringSlots = DEFAULT_CONFIG.ringSlots,
		deathNormal = DEFAULT_CONFIG.deathNormal,
		deathHardcore = DEFAULT_CONFIG.deathHardcore,
	}
	if opts == nil then
		return cfg, issues
	end
	if type(opts) ~= "table" then
		table.insert(issues, "opts: must be a table, got " .. describe(opts))
		return cfg, issues
	end
	local known = { armorFormula = true, twoHandedBlocksOffhand = true, ringSlots = true, deathRules = true }
	for key in opts do
		if not known[key] then
			table.insert(issues, "opts." .. tostring(key) .. ": unknown option ignored")
		end
	end
	local formula = opts.armorFormula
	if formula ~= nil then
		if type(formula) ~= "table" then
			table.insert(issues, "armorFormula: must be a table, got " .. describe(formula))
		else
			for key in formula do
				if key ~= "maxReduction" and key ~= "halfPoint" then
					table.insert(issues, "armorFormula." .. tostring(key) .. ": unknown option ignored")
				end
			end
			local mr = formula.maxReduction
			if mr ~= nil then
				if finite(mr) and mr > 0 and mr < 1 then
					cfg.maxReduction = mr
				else
					table.insert(issues, "armorFormula.maxReduction: must be in (0,1), got " .. describe(mr))
				end
			end
			local hp = formula.halfPoint
			if hp ~= nil then
				if finite(hp) and hp > 0 then
					cfg.halfPoint = hp
				else
					table.insert(
						issues,
						"armorFormula.halfPoint: must be finite and > 0, got " .. describe(hp)
					)
				end
			end
		end
	end
	local blocks = opts.twoHandedBlocksOffhand
	if blocks ~= nil then
		if type(blocks) == "boolean" then
			cfg.twoHandedBlocksOffhand = blocks
		else
			table.insert(issues, "twoHandedBlocksOffhand: must be a boolean, got " .. describe(blocks))
		end
	end
	local rings = opts.ringSlots
	if rings ~= nil then
		if rings == 1 or rings == 2 then
			cfg.ringSlots = rings
		else
			table.insert(issues, "ringSlots: must be 1 or 2, got " .. describe(rings))
		end
	end
	local rules = opts.deathRules
	if rules ~= nil then
		if type(rules) ~= "table" then
			table.insert(issues, "deathRules: must be a table, got " .. describe(rules))
		else
			for key in rules do
				if key ~= "normal" and key ~= "hardcore" then
					table.insert(issues, "deathRules." .. tostring(key) .. ": unknown mode ignored")
				end
			end
			for _, mode in { "normal", "hardcore" } do
				local value = rules[mode]
				if value ~= nil then
					if value == "keep" or value == "drop" then
						cfg["death" .. (if mode == "normal" then "Normal" else "Hardcore")] = value
					else
						table.insert(
							issues,
							"deathRules." .. mode .. ': must be "keep" or "drop", got ' .. describe(value)
						)
					end
				end
			end
		end
	end
	return cfg, issues
end

local function build(opts: any): (Api, { string })
	local cfg, issues = resolveConfig(opts)
	local config = {
		armorFormula = { maxReduction = cfg.maxReduction, halfPoint = cfg.halfPoint },
		twoHandedBlocksOffhand = cfg.twoHandedBlocksOffhand,
		ringSlots = cfg.ringSlots,
		deathRules = { normal = cfg.deathNormal, hardcore = cfg.deathHardcore },
	}
	deepFreeze(config)

	local slotOrder: { string } = { "head", "chest", "legs", "feet", "hands", "offhand", "ring1" }
	local ringCategory: { string } = { "ring1" }
	if config.ringSlots == 2 then
		table.insert(slotOrder, "ring2")
		table.insert(ringCategory, "ring2")
	end
	table.insert(slotOrder, "neck")
	local handSlots: { string } = { "weapon1", "weapon2", "tool" }
	for _, slot in handSlots do
		table.insert(slotOrder, slot)
	end
	-- ItemData equipSlot category -> slot ids allowed, in auto-pick order.
	local categorySlots: { [string]: { string } } = {
		head = { "head" },
		chest = { "chest" },
		legs = { "legs" },
		feet = { "feet" },
		hands = { "hands" },
		offhand = { "offhand" },
		ring = ringCategory,
		neck = { "neck" },
		weapon = { "weapon1", "weapon2" },
		tool = { "tool" },
	}
	deepFreeze(slotOrder)
	deepFreeze(handSlots)
	deepFreeze(categorySlots)
	local slotSet: { [string]: boolean } = {}
	for _, slot in slotOrder do
		slotSet[slot] = true
	end

	local api = {} :: any
	api.config = config
	api.SLOT_ORDER = slotOrder
	api.HAND_SLOTS = handSlots
	api.CATEGORY_SLOTS = categorySlots

	function api.new(): State
		return { slots = {} }
	end

	-- Picks the target slot. Explicit slot must be one of the def's allowed slots. Auto-pick takes the
	-- first free allowed slot, else the first allowed slot (the occupant is then displaced).
	local function pickSlot(state: State, def: any, slot: any): (string?, string?)
		local allowed = categorySlots[def.equipSlot]
		if slot ~= nil then
			if type(slot) ~= "string" or not slotSet[slot] then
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

	local function isTwoHanded(defs: any, itemId: any): boolean
		if type(defs) ~= "table" or type(itemId) ~= "string" then
			return false
		end
		local def = defs[itemId]
		return type(def) == "table" and def.twoHanded == true
	end

	-- entry.quantity is optional (an instance record carries it); anything but 1 is refused.
	-- ctx (optional) = { heldWeaponId }. Returns ok, slot|code. Never mutates.
	local function check(state: any, defs: any, entry: any, slot: any, ctx: any): (boolean, string)
		if not validState(state) or type(entry) ~= "table" then
			return false, "invalid"
		end
		if not nonEmptyString(entry.instanceId) or not nonEmptyString(entry.itemId) then
			return false, "invalid"
		end
		if slot ~= nil and (type(slot) ~= "string" or not slotSet[slot]) then
			return false, "bad_slot"
		end
		local def = equipDef(defs, entry.itemId)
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
		if
			target == "offhand"
			and config.twoHandedBlocksOffhand
			and type(ctx) == "table"
			and isTwoHanded(defs, ctx.heldWeaponId)
		then
			return false, "two_handed"
		end
		return true, target
	end

	-- Codes: invalid, bad_slot, not_armor (nothing that can be worn), quantity, wrong_slot, two_handed (ctx.heldWeaponId is a
	-- twoHanded def and the offhand slot is the target). Returns true or false, code.
	function api.canEquip(state: State, defs: any, entry: any, slot: string?, ctx: any?): (boolean, string?)
		local ok, result = check(state, defs, entry, slot, ctx)
		if ok then
			return true, nil
		end
		return false, result
	end

	-- Plan: { state = new state, displaced = previous occupant (same instanceId and extras) or nil }.
	function api.planEquip(state: State, defs: any, entry: any, slot: string?, ctx: any?): (any, string?)
		local ok, result = check(state, defs, entry, slot, ctx)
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
	function api.planUnequip(state: State, slot: string): (any, string?)
		if not validState(state) then
			return false, "invalid"
		end
		if type(slot) ~= "string" or not slotSet[slot] then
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

	function api.get(state: State, slot: string): Entry?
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
	function api.totalArmor(state: State, defs: any, statMultiplier: ((Entry, any) -> number)?): number
		if not validState(state) then
			return 0
		end
		local total = 0
		for _, slot in slotOrder do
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
	-- Otherwise raw * (1 - maxReduction * a / (a + halfPoint)) from the BOUND config: never above raw,
	-- never negative, never below raw * (1 - maxReduction), non-increasing in a, non-decreasing in raw.
	function api.mitigate(rawDamage: number, armorTotal: number): number
		if not finite(rawDamage) or rawDamage <= 0 then
			return 0
		end
		if not finite(armorTotal) or armorTotal <= 0 then
			return rawDamage
		end
		local formula = config.armorFormula
		local reduction = formula.maxReduction * armorTotal / (armorTotal + formula.halfPoint)
		local result = rawDamage * (1 - reduction)
		if result > rawDamage then
			return rawDamage
		end
		if result < 0 then
			return 0
		end
		return result
	end

	-- A two-handed weapon is about to be wielded: returns true when allowed, or false, "offhand_blocked"
	-- when the rule is on, the weapon def is twoHanded and an offhand is worn. Refuse only: nothing is
	-- unequipped. Anything else (one-handed or unknown weapon, rule off, bad state) returns true.
	function api.weaponConflict(state: State, defs: any, weaponItemId: string): (boolean, string?)
		if not config.twoHandedBlocksOffhand or not isTwoHanded(defs, weaponItemId) then
			return true, nil
		end
		if validState(state) and state.slots.offhand ~= nil then
			return false, "offhand_blocked"
		end
		return true, nil
	end

	-- What a death does to the worn pieces. The mode is
	-- a string; an unknown one uses "normal". Rule "keep": everything stays. Rule "drop": every entry
	-- goes to `drop` (by slot) unless isStarter(entryCopy) returns true, which exempts ONE unit per item
	-- id (the first in SLOT_ORDER). isStarter runs under pcall; an
	-- error or any non-true result means NOT starter (fail-safe: the entry is treated as droppable
	-- gear, never silently exempted). Returns NEW tables: { keep = state kept, drop = entries by slot,
	-- state = resulting state (equal to keep, separate copy) }. The input is never mutated.
	function api.deathOutcome(mode: any, state: State, isStarter: ((Entry) -> any)?): DeathOutcome
		local keep: State = { slots = {} }
		local drop: { [string]: Entry } = {}
		if not validState(state) then
			return { keep = keep, drop = drop, state = { slots = {} } }
		end
		local rule = if mode == "hardcore" then config.deathRules.hardcore else config.deathRules.normal
		local order = table.clone(slotOrder)
		for slot in state.slots do
			if not slotSet[slot] then
				table.insert(order, slot) -- a slot of another config is judged too, never lost
			end
		end
		local exempted: { [string]: boolean } = {}
		for _, slot in order do
			local entry = state.slots[slot]
			if type(entry) == "table" then
				local kept = rule == "keep"
				if not kept and isStarter ~= nil and not exempted[entry.itemId] then
					local callOk, value = pcall(isStarter, copyEntry(entry))
					kept = callOk and value == true
					exempted[entry.itemId] = kept
				end
				if kept then
					keep.slots[slot] = copyEntry(entry)
				else
					drop[slot] = copyEntry(entry)
				end
			end
		end
		return { keep = keep, drop = drop, state = copyState(keep) }
	end

	-- InventorySchema v2 `equipped`: a list of instance ids in SLOT_ORDER (references, not items).
	function api.serialize(state: State): { string }
		local ids: { string } = {}
		if not validState(state) then
			return ids
		end
		for _, slot in slotOrder do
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
	function api.deserialize(
		ids: any,
		resolve: (string) -> any,
		defs: any
	): (State, { { instanceId: any, reason: string } })
		local state = api.new()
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
					local ok, result = check(state, defs, entry, nil, nil)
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

	return api :: Api, issues
end

-- create(opts) -> api, issues. See the header. `issues` is empty for a valid (or nil) opts.
function EquipmentCore.create(opts: any): (Api, { string })
	return build(opts)
end

-- The default instance: the module-level functions below delegate to it.
local default = build(nil)

EquipmentCore.config = default.config
EquipmentCore.SLOT_ORDER = default.SLOT_ORDER
EquipmentCore.HAND_SLOTS = default.HAND_SLOTS
EquipmentCore.CATEGORY_SLOTS = default.CATEGORY_SLOTS
EquipmentCore.new = default.new
EquipmentCore.canEquip = default.canEquip
EquipmentCore.planEquip = default.planEquip
EquipmentCore.planUnequip = default.planUnequip
EquipmentCore.get = default.get
EquipmentCore.totalArmor = default.totalArmor
EquipmentCore.mitigate = default.mitigate
EquipmentCore.weaponConflict = default.weaponConflict
EquipmentCore.deathOutcome = default.deathOutcome
EquipmentCore.serialize = default.serialize
EquipmentCore.deserialize = default.deserialize

return EquipmentCore
