--!strict
--[[
	Eldoria – SurvivorCore Layer 1 adapter (pure; no Roblox services, no require).

	Maps Eldoria data onto the vendored SurvivorCore Inventory system and back. Lune-testable.
	Nothing here touches a DataStore or a Player; EldoriaSurvivorCorePort applies the results.

	(a) Item definitions: Eldoria ItemData stays the item-definition source. toItemDefs turns it
	    into SurvivorCore Items registry defs (vendor shared/InventoryTypes.luau ItemDef shape).
	(b) Inventory: a v1 blob { Inventory = { [itemId] = count }, EquippedTools = { itemId } } is
	    turned into a SurvivorCore slot snapshot (fromV1) and back into the v1 projection (toV1).
	(c) Layer 2 combat: weaponFields (Tool -> melee def),
	    scaleDamage (race DamageMult) and mobAttributes (enemy archetype -> Mobs attributes).

	Why capacity must be configured: v1 counts are unbounded and Eldoria Tools have maxStack 1,
	while SurvivorCore defaults to 5 pocket slots (vendor shared/InventoryConfig.luau:20) and a
	def without `stack` stacks to 1. SurvivorCore's addQty (vendor systems/Inventory.luau:177-225)
	places PARTIALLY on slot exhaustion and the remainder vanishes. So the adapter uses one slot per
	distinct item, a huge per-item stack, zero weight, no category (no auto-hotbar pin), and an
	explicit overflow ledger for anything that still does not fit. Invalid input goes to a
	quarantine ledger (ideas from InventorySchema.luau; GridInventory is not used). Nothing is
	dropped silently and the input is never mutated.

	Unlike InventorySchema v2, Layer 1 does NOT clamp the inflated starter-kit tool counts: the
	projection must reproduce the v1 counts exactly so canResumeV1Writes can compare them.
]]

export type EldoriaDef = { [string]: any }
export type ScDef = {
	id: string,
	name: string,
	description: string?,
	stack: number,
	weight: number,
	eldoriaType: string?,
	-- Layer 2 (Tool defs only): SurvivorCore Combat weapon fields (vendor systems/Combat.luau:7-10).
	weaponKind: string?,
	weaponDamage: number?,
	weaponRange: number?,
	weaponCooldown: number?,
}
export type WeaponFields = {
	weaponKind: string,
	weaponDamage: number,
	weaponRange: number,
	weaponCooldown: number,
}
export type Slot = { slot: number, itemId: string, qty: number }
export type Overflow = { itemId: string, qty: number, reason: string }
export type Quarantined = { reason: string, itemId: string?, value: any? }
export type Snapshot = {
	slots: { Slot },
	overflow: { Overflow },
	quarantine: { Quarantined },
	equippedTools: { string },
	capacity: number,
}
export type Projection = { Inventory: { [string]: number }, EquippedTools: { string } }
export type Options = {
	capacity: number,
	-- Per-item stack limit; defaults to STACK_LIMIT (the value toItemDefs registers).
	stackOf: ((itemId: string, def: EldoriaDef) -> number)?,
}

local Adapter = {}

-- Largest per-slot quantity the adapter registers (fits a 32-bit signed integer attribute).
Adapter.STACK_LIMIT = 2147483647
-- Carry weight override: every Eldoria def weighs 0, this is only a safety net.
Adapter.CARRY_WEIGHT = 1e12
-- SurvivorCore's pocket-slot default (vendor shared/InventoryConfig.luau:20). Documentation only.
Adapter.SURVIVORCORE_DEFAULT_SLOTS = 5
-- SurvivorCore sanitizeItemId (vendor systems/Inventory.luau:78-87): ids failing this are rejected.
Adapter.ID_MAX_LENGTH = 40
Adapter.ID_PATTERN = "^[%w_%-%s]+$"

local function isInteger(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge and n % 1 == 0
end

function Adapter.isValidId(itemId: any): boolean
	return type(itemId) == "string"
		and itemId ~= ""
		and #itemId <= Adapter.ID_MAX_LENGTH
		and string.match(itemId, Adapter.ID_PATTERN) ~= nil
end

-- Layer 2 melee constants, carried over from the former Eldoria melee handler (removed):
-- 9 studs reach, Damage attribute default 5, 0.6 s swing cooldown.
Adapter.MELEE_RANGE = 9
Adapter.MELEE_COOLDOWN = 0.6
Adapter.DEFAULT_TOOL_DAMAGE = 5
-- Enemy AI constants carried over from the former Eldoria enemy loop (removed): attack every
-- 1.2 s within 5 studs, wander up to 20 studs around spawn.
Adapter.ENEMY_ATTACK_COOLDOWN = 1.2
Adapter.ENEMY_ATTACK_RANGE = 5
Adapter.ENEMY_WANDER_RADIUS = 20
Adapter.ENEMY_LEASH_FACTOR = 2

-- ItemData def -> SurvivorCore melee weapon fields, or nil for non-Tool items. Every Eldoria Tool
-- (swords, axes, pickaxes, staff) damaged enemies in the former Eldoria handler, so all are melee.
-- No toolType: ToolEquip is not booted; Eldoria's makeToolInstance keeps creating the Tool.
function Adapter.weaponFields(def: EldoriaDef?): WeaponFields?
	if type(def) ~= "table" or def.Type ~= "Tool" then
		return nil
	end
	local damage = def.Damage
	if type(damage) ~= "number" or damage ~= damage or damage < 0 or damage == math.huge then
		damage = Adapter.DEFAULT_TOOL_DAMAGE
	end
	return {
		weaponKind = "melee",
		weaponDamage = damage,
		weaponRange = Adapter.MELEE_RANGE,
		weaponCooldown = Adapter.MELEE_COOLDOWN,
	}
end

-- Race damage multiplier, same rounding as the former Eldoria melee handler:
-- math.floor(damage * DamageMult + 0.5) when the character carries a DamageMult attribute.
-- A missing, non-numeric, negative or non-finite multiplier leaves the damage unchanged.
function Adapter.scaleDamage(damage: number, mult: any): number
	if type(mult) ~= "number" or mult ~= mult or mult < 0 or mult == math.huge then
		return damage
	end
	return math.floor(damage * mult + 0.5)
end

-- Eldoria enemy archetype config -> SurvivorCore Mobs attributes (vendor systems/Mobs.luau:59-95).
-- Must be set on the model BEFORE Mobs.adopt, otherwise it resolves to neutral / 50 HP / speed 6.
-- Values are positive: Mobs treats 0 and "" as unset.
function Adapter.mobAttributes(config: EldoriaDef): { [string]: any }
	local aggro = tonumber(config.AggroRange) or 40
	return {
		MobType = tostring(config.Template or config.Name),
		Faction = "hostile",
		Health = config.Health,
		WalkSpeed = config.WalkSpeed,
		-- Eldoria chased and wandered at the same speed.
		RunSpeed = config.WalkSpeed,
		AttackDamage = config.Damage,
		AttackCooldown = Adapter.ENEMY_ATTACK_COOLDOWN,
		AttackRange = Adapter.ENEMY_ATTACK_RANGE,
		AggroRange = aggro,
		-- Eldoria had no leash; give a chase room beyond the aggro radius.
		LeashRange = aggro * Adapter.ENEMY_LEASH_FACTOR,
		WanderRadius = Adapter.ENEMY_WANDER_RADIUS,
	}
end

-- (a) Eldoria ItemData.Items -> SurvivorCore Items registry defs, sorted by id.
-- Returns defs and a list of ids that cannot be registered (invalid for SurvivorCore).
-- Tool defs always carry the Layer 2 melee weapon fields (weaponFields).
function Adapter.toItemDefs(items: { [any]: EldoriaDef }): ({ ScDef }, { Quarantined })
	local ids: { string } = {}
	local rejected: { Quarantined } = {}
	for itemId in pairs(items) do
		if Adapter.isValidId(itemId) then
			table.insert(ids, itemId)
		else
			table.insert(rejected, { reason = "invalid-item-id", itemId = tostring(itemId) })
		end
	end
	table.sort(ids)
	local defs: { ScDef } = {}
	for _, itemId in ipairs(ids) do
		local def = items[itemId]
		local scDef: ScDef = {
			id = itemId,
			name = if type(def.Name) == "string" then def.Name else itemId,
			description = if type(def.Description) == "string" then def.Description else nil,
			stack = Adapter.STACK_LIMIT,
			weight = 0,
			eldoriaType = if type(def.Type) == "string" then def.Type else nil,
		}
		local weapon = Adapter.weaponFields(def)
		if weapon then
			scDef.weaponKind = weapon.weaponKind
			scDef.weaponDamage = weapon.weaponDamage
			scDef.weaponRange = weapon.weaponRange
			scDef.weaponCooldown = weapon.weaponCooldown
		end
		table.insert(defs, scDef)
	end
	return defs, rejected
end

-- One slot per registrable item id: any valid v1 inventory then fits without overflow.
function Adapter.slotCapacity(items: { [any]: EldoriaDef }): number
	local defs = Adapter.toItemDefs(items)
	return math.max(1, #defs)
end

-- The Config.override("Inventory", ...) delta (vendor shared/InventoryConfig.luau:18-36).
-- AutoHotbarCategories is not overridden: Config deep-merges tables, and the defs carry no
-- category and no onConsume, so no auto-pin happens anyway.
function Adapter.inventoryConfig(capacity: number): { [string]: any }
	return {
		BasePocketSlots = math.max(1, math.floor(capacity)),
		BasePocketWeight = Adapter.CARRY_WEIGHT,
	}
end

-- Mirrors SurvivorCore addQty fill order (partial stacks first, then empty slots) on plain
-- arrays and returns the amount placed. Weight is ignored (every Eldoria def weighs 0).
local function place(
	slotItem: { string },
	slotQty: { number },
	capacity: number,
	cap: number,
	itemId: string,
	amount: number
): number
	local remaining = amount
	for n = 1, capacity do
		if remaining <= 0 then
			break
		end
		if slotItem[n] == itemId then
			local canAdd = math.min(remaining, cap - slotQty[n])
			if canAdd > 0 then
				slotQty[n] += canAdd
				remaining -= canAdd
			end
		end
	end
	for n = 1, capacity do
		if remaining <= 0 then
			break
		end
		if slotItem[n] == "" then
			local take = math.min(remaining, cap)
			slotItem[n] = itemId
			slotQty[n] = take
			remaining -= take
		end
	end
	return amount - remaining
end

-- (b) v1 blob -> SurvivorCore slot snapshot. `getItem` resolves an id (ItemData.Get).
function Adapter.fromV1(blob: any, getItem: (string) -> EldoriaDef?, options: Options): Snapshot
	local capacity = math.max(1, math.floor(options.capacity))
	local stackOf = options.stackOf
	local out: Snapshot =
		{ slots = {}, overflow = {}, quarantine = {}, equippedTools = {}, capacity = capacity }
	if type(blob) ~= "table" then
		table.insert(out.quarantine, { reason = "blob-not-a-table", value = tostring(blob) })
		return out
	end

	local inventory = blob.Inventory
	if inventory ~= nil and type(inventory) ~= "table" then
		table.insert(out.quarantine, { reason = "inventory-not-a-table", value = tostring(inventory) })
		inventory = nil
	end

	local ids: { string } = {}
	local badKeys: { any } = {}
	for itemId in pairs(inventory or {}) do
		if Adapter.isValidId(itemId) then
			table.insert(ids, itemId)
		else
			table.insert(badKeys, itemId)
		end
	end
	table.sort(ids)
	table.sort(badKeys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	for _, key in ipairs(badKeys) do
		table.insert(
			out.quarantine,
			{ reason = "invalid-item-id", itemId = tostring(key), value = inventory[key] }
		)
	end

	local slotItem: { string } = {}
	local slotQty: { number } = {}
	for n = 1, capacity do
		slotItem[n] = ""
		slotQty[n] = 0
	end

	for _, itemId in ipairs(ids) do
		local count = (inventory :: any)[itemId]
		local def = getItem(itemId)
		if def == nil then
			table.insert(out.quarantine, { reason = "unknown-item", itemId = itemId, value = count })
		elseif type(count) ~= "number" or count ~= count then
			table.insert(
				out.quarantine,
				{ reason = "invalid-count", itemId = itemId, value = tostring(count) }
			)
		elseif not isInteger(count) then
			table.insert(out.quarantine, { reason = "non-integer-count", itemId = itemId, value = count })
		elseif count <= 0 then
			table.insert(out.quarantine, { reason = "non-positive-count", itemId = itemId, value = count })
		else
			local cap = if stackOf then stackOf(itemId, def) else Adapter.STACK_LIMIT
			cap = if isInteger(cap) and cap >= 1 then cap else 1
			local placed = place(slotItem, slotQty, capacity, cap, itemId, count)
			if placed < count then
				table.insert(out.overflow, { itemId = itemId, qty = count - placed, reason = "no-capacity" })
			end
		end
	end

	for n = 1, capacity do
		if slotItem[n] ~= "" then
			table.insert(out.slots, { slot = n, itemId = slotItem[n], qty = slotQty[n] })
		end
	end

	local equipped = blob.EquippedTools
	if equipped ~= nil and type(equipped) ~= "table" then
		table.insert(out.quarantine, { reason = "equipped-not-a-table", value = tostring(equipped) })
		equipped = nil
	end
	-- EquippedTools are physical Tool instances, not inventory quantity: passed through verbatim.
	for _, itemId in ipairs((equipped or {}) :: { any }) do
		if type(itemId) == "string" then
			table.insert(out.equippedTools, itemId)
		else
			table.insert(out.quarantine, { reason = "invalid-equipped-entry", value = tostring(itemId) })
		end
	end

	return out
end

-- SurvivorCore slots (Inventory.getSlots shape) -> Eldoria itemId -> count map.
function Adapter.projectSlots(slots: { Slot }): { [string]: number }
	local map: { [string]: number } = {}
	for _, s in ipairs(slots) do
		if type(s.itemId) == "string" and s.itemId ~= "" and isInteger(s.qty) and s.qty > 0 then
			map[s.itemId] = (map[s.itemId] or 0) + s.qty
		end
	end
	return map
end

-- Snapshot -> v1 projection. Only what SurvivorCore holds; ledgers stay separate.
function Adapter.toV1(snapshot: Snapshot): Projection
	local tools: { string } = {}
	for _, itemId in ipairs(snapshot.equippedTools) do
		table.insert(tools, itemId)
	end
	return { Inventory = Adapter.projectSlots(snapshot.slots), EquippedTools = tools }
end

-- Quantity of an item held in the overflow and quarantine ledgers (numeric values only).
function Adapter.ledgerQuantity(snapshot: Snapshot, itemId: string): number
	local total = 0
	for _, entry in ipairs(snapshot.overflow) do
		if entry.itemId == itemId then
			total += entry.qty
		end
	end
	for _, entry in ipairs(snapshot.quarantine) do
		if entry.itemId == itemId and type(entry.value) == "number" and entry.value == entry.value then
			total += entry.value
		end
	end
	return total
end

-- Fail-closed decision whether v1 writes could resume: true only if writing `projection` back
-- as the v1 blob would lose nothing that `blobBefore` holds. Any malformed, unknown, quarantined
-- or mismatching entry returns false with reasons. Pure; not called from the autosave path.
function Adapter.canResumeV1Writes(blobBefore: any, projection: any): (boolean, { string })
	local reasons: { string } = {}
	if type(blobBefore) ~= "table" then
		return false, { "blobBefore is not a table" }
	end
	if type(projection) ~= "table" or type(projection.Inventory) ~= "table" then
		return false, { "projection.Inventory is not a table" }
	end
	local before = blobBefore.Inventory
	if before == nil then
		before = {}
	elseif type(before) ~= "table" then
		return false, { "blobBefore.Inventory is not a table" }
	end

	for itemId, count in pairs(before) do
		if not Adapter.isValidId(itemId) then
			table.insert(reasons, "invalid item id " .. tostring(itemId))
		elseif not isInteger(count) or count <= 0 then
			table.insert(reasons, "invalid count for " .. itemId)
		elseif projection.Inventory[itemId] ~= count then
			table.insert(
				reasons,
				string.format(
					"%s: before %d, projection %s",
					itemId,
					count,
					tostring(projection.Inventory[itemId])
				)
			)
		end
	end
	for itemId in pairs(projection.Inventory) do
		if type(itemId) ~= "string" or before[itemId] == nil then
			table.insert(reasons, "projection has item absent before: " .. tostring(itemId))
		end
	end

	local toolsBefore = blobBefore.EquippedTools
	if toolsBefore == nil then
		toolsBefore = {}
	end
	local toolsAfter = projection.EquippedTools
	if toolsAfter == nil then
		toolsAfter = {}
	end
	if type(toolsBefore) ~= "table" or type(toolsAfter) ~= "table" then
		table.insert(reasons, "EquippedTools is not a list")
	elseif #toolsBefore ~= #toolsAfter then
		table.insert(reasons, "EquippedTools length differs")
	else
		for i, itemId in ipairs(toolsBefore) do
			if type(itemId) ~= "string" or toolsAfter[i] ~= itemId then
				table.insert(reasons, "EquippedTools differ at " .. i)
			end
		end
	end

	table.sort(reasons)
	return #reasons == 0, reasons
end

return Adapter
