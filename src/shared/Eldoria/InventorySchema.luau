--!strict
--[[
	Eldoria – Inventory schema v2 (pure, UNWIRED; issues #8 / #27).

	No Roblox services, no require of other modules. Nothing in the game calls this module yet:
	persistence still reads and writes the legacy v1 shape, real saves are never migrated or
	rewritten. This module only defines the target shape and a tested, non-destructive converter.

	Legacy v1 shape (EldoriaPersistence collectData):
		{ Inventory = { [itemId] = count }, EquippedTools = { itemId, ... }, Race, Position, SavedAt }
	Known v1 quirk: the starter kit (OldSword, StoneAxe, StonePickaxe) is re-granted with addItem
	on every session, so stored Tool counts are inflated (+1 per session) and EquippedTools repeats
	items that are also counted in Inventory.

	v2 shape:
		{
			SchemaVersion = 2,
			overflow = { Instance, ... },   -- unbounded container; nothing is placed on a grid
			equipped = { instanceId, ... }, -- REFERENCES to overflow instances, not extra items
			quarantine = { { reason, itemId?, value? }, ... }, -- invalid input kept, never dropped
			notes = { { kind, itemId, from, to }, ... },       -- documented clamping, auditable
			(Race, Position, SavedAt copied through when present)
		}
		Instance = { instanceId = string, itemId = string, quantity = int, secured = boolean }

	Migration rules:
	  * Clamp rule: an item whose definition is a Tool with maxStack 1 is clamped to quantity 1,
	    because a count above 1 cannot be told apart from the per-session starter kit inflation.
	    The removed amount is recorded in `notes` (kind = "tool-clamp"), so it is auditable.
	  * Other items are split into stacks of at most maxStack (deterministic: sorted itemIds,
	    full stacks first, remainder last). ItemData maxStack is 20 for most materials, with
	    per-item overrides (e.g. Wood 10, BanditCoin 99); 99 is only the fallback for a
	    definition without a valid maxStack.
	  * Every migrated instance is secured = true (legacy items were never at extraction risk).
	  * Equipped tools bind to the first unreferenced instance of that itemId. An equipped entry
	    with no matching instance, a duplicate, or a non-string entry is quarantined.
	  * Unknown item ids, non-string ids, non-number / NaN / infinite / non-integer / non-positive
	    counts go to quarantine with a reason; the input is never mutated.
]]

export type Instance = { instanceId: string, itemId: string, quantity: number, secured: boolean }
export type Quarantined = { reason: string, itemId: string?, value: any? }
export type Note = { kind: string, itemId: string, from: number, to: number }
export type Blob = {
	SchemaVersion: number,
	overflow: { Instance },
	equipped: { string },
	quarantine: { Quarantined },
	notes: { Note },
	[string]: any,
}
export type Definition = { Type: string?, maxStack: number? }
export type Catalog = (string) -> Definition?

local InventorySchema = {}

InventorySchema.SCHEMA_VERSION = 2

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[deepCopy(k)] = deepCopy(v)
	end
	return copy
end

local function isInteger(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge and n % 1 == 0
end

-- Tools granted again every session by the starter kit (EldoriaServer starter kit); only these are inflated in v1 saves.
local STARTER_KIT_TOOLS: { [string]: boolean } = { OldSword = true, StoneAxe = true, StonePickaxe = true }

local PASSTHROUGH = { "Race", "Position", "SavedAt" }

-- `getItem` resolves an item id to a definition (e.g. ItemData.Get); nil = unknown item.
function InventorySchema.migrateV1(blob: any, newId: () -> string, getItem: Catalog): Blob
	if type(blob) == "table" and blob.SchemaVersion == InventorySchema.SCHEMA_VERSION then
		return blob -- idempotent: already v2, returned unchanged
	end

	local out: Blob = {
		SchemaVersion = InventorySchema.SCHEMA_VERSION,
		overflow = {},
		equipped = {},
		quarantine = {},
		notes = {},
	}
	if type(blob) ~= "table" then
		table.insert(out.quarantine, { reason = "blob-not-a-table", value = tostring(blob) })
		return out
	end
	for _, key in ipairs(PASSTHROUGH) do
		if blob[key] ~= nil then
			out[key] = deepCopy(blob[key])
		end
	end

	local inventory = blob.Inventory
	if inventory ~= nil and type(inventory) ~= "table" then
		table.insert(out.quarantine, { reason = "inventory-not-a-table", value = tostring(inventory) })
		inventory = nil
	end

	-- Deterministic order: valid string ids sorted; invalid keys quarantined first in tostring order.
	local ids: { string } = {}
	local badKeys: { any } = {}
	for itemId in pairs(inventory or {}) do
		if type(itemId) == "string" then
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
			local maxStack = def.maxStack
			if not isInteger(maxStack) or (maxStack :: number) < 1 then
				maxStack = if def.Type == "Tool" then 1 else 99
			end
			local remaining: number = count
			-- Only the starter-kit tools are inflated by per-session re-granting. Any other
			-- tool (e.g. a crafted second IronSword) is a real item and keeps every copy.
			if STARTER_KIT_TOOLS[itemId] and count > 1 then
				table.insert(out.notes, { kind = "tool-clamp", itemId = itemId, from = count, to = 1 })
				table.insert(
					out.quarantine,
					{ reason = "starter-kit-surplus", itemId = itemId, value = count - 1 }
				)
				remaining = 1
			end
			while remaining > 0 do
				local take = math.min(remaining, maxStack :: number)
				table.insert(
					out.overflow,
					{ instanceId = newId(), itemId = itemId, quantity = take, secured = true }
				)
				remaining -= take
			end
		end
	end

	-- Equipped tools: references to existing instances, never new items.
	local equipped = blob.EquippedTools
	if equipped ~= nil and type(equipped) ~= "table" then
		table.insert(out.quarantine, { reason = "equipped-not-a-table", value = tostring(equipped) })
		equipped = nil
	end
	local referenced: { [string]: boolean } = {}
	for _, itemId in ipairs((equipped or {}) :: { any }) do
		if type(itemId) ~= "string" then
			table.insert(out.quarantine, { reason = "invalid-equipped-entry", value = tostring(itemId) })
		else
			local found: Instance? = nil
			local sawAny = false
			for _, inst in ipairs(out.overflow) do
				if inst.itemId == itemId then
					sawAny = true
					if not referenced[inst.instanceId] then
						found = inst
						break
					end
				end
			end
			if found then
				referenced[found.instanceId] = true
				table.insert(out.equipped, found.instanceId)
			elseif sawAny then
				table.insert(out.quarantine, { reason = "equipped-duplicate", itemId = itemId })
			else
				table.insert(out.quarantine, { reason = "equipped-without-inventory", itemId = itemId })
			end
		end
	end

	return out
end

-- Returns ok, errors.
function InventorySchema.validate(blob: any): (boolean, { string })
	local errors: { string } = {}
	local function err(message: string)
		table.insert(errors, message)
	end
	if type(blob) ~= "table" then
		return false, { "blob is not a table" }
	end
	if blob.SchemaVersion ~= InventorySchema.SCHEMA_VERSION then
		err("SchemaVersion must be 2")
	end
	for _, field in ipairs({ "overflow", "equipped", "quarantine", "notes" }) do
		if type(blob[field]) ~= "table" then
			err(field .. " must be a list")
		end
	end
	local seen: { [string]: boolean } = {}
	if type(blob.overflow) == "table" then
		for i, inst in ipairs(blob.overflow) do
			if type(inst) ~= "table" then
				err("overflow[" .. i .. "] is not a record")
			else
				if type(inst.instanceId) ~= "string" or inst.instanceId == "" then
					err("overflow[" .. i .. "].instanceId must be a non-empty string")
				elseif seen[inst.instanceId] then
					err("overflow[" .. i .. "].instanceId duplicated: " .. inst.instanceId)
				else
					seen[inst.instanceId] = true
				end
				if type(inst.itemId) ~= "string" or inst.itemId == "" then
					err("overflow[" .. i .. "].itemId must be a non-empty string")
				end
				if not isInteger(inst.quantity) or inst.quantity < 1 then
					err("overflow[" .. i .. "].quantity must be an integer >= 1")
				end
				if type(inst.secured) ~= "boolean" then
					err("overflow[" .. i .. "].secured must be a boolean")
				end
			end
		end
	end
	if type(blob.equipped) == "table" then
		local used: { [string]: boolean } = {}
		for i, ref in ipairs(blob.equipped) do
			if type(ref) ~= "string" or not seen[ref] then
				err("equipped[" .. i .. "] does not reference an overflow instance")
			elseif used[ref] then
				err("equipped[" .. i .. "] references an instance twice")
			else
				used[ref] = true
			end
		end
	end
	return #errors == 0, errors
end

-- Total quantity of an item held in the overflow container (quarantine and notes excluded).
function InventorySchema.quantityOf(blob: any, itemId: string): number
	local total = 0
	if type(blob) == "table" and type(blob.overflow) == "table" then
		for _, inst in ipairs(blob.overflow) do
			if inst.itemId == itemId then
				total += inst.quantity
			end
		end
	end
	return total
end

-- Total quantity of an item parked in quarantine (only valid numeric values count).
function InventorySchema.quarantinedQuantityOf(blob: any, itemId: string): number
	local total = 0
	if type(blob) == "table" and type(blob.quarantine) == "table" then
		for _, entry in ipairs(blob.quarantine) do
			if entry.itemId == itemId and type(entry.value) == "number" then
				total += entry.value
			end
		end
	end
	return total
end

return InventorySchema
