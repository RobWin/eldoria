--!strict
--[[
	View model of the weapon condition on the inventory grid and the hotbar. Pure; the only require is the rarity list
	of UiTheme. docs/WEAPON-ITEMS.md "Weapon condition".

	records = the best-first list of ONE itemId (WeaponConditionClient.get); stackCount = units of that itemId in the
	inventory stacks. Entry i is NOT stack i, so from the list a statement about a stack is made only when it holds for
	every unit.
	perStack, own = what WeaponConditionClient.getStack says about ONE stack: with perStack the stack shows its own record.
]]

local UiTheme = require(script.Parent.UiTheme)

export type Record = { rarity: string, durability: number, maxDurability: number, broken: boolean }
export type Wear = { fraction: number, tier: string }
export type Resolved = { rarity: string?, wear: Wear?, mixed: boolean }
export type Held = { rarity: string?, wear: Wear?, lines: { string } }

local WeaponConditionView = {}

-- Placeholder thresholds (share of the maximum durability) until playtests; both are inclusive.
WeaponConditionView.NEW_FROM = 0.9
WeaponConditionView.WORN_UNTIL = 0.25 -- same share as WeaponInstances.LOW_DURABILITY (a test compares them)

local known: { [string]: boolean } = {}
for _, name in ipairs(UiTheme.rarities) do
	known[name] = true
end

-- Nil when the share is undefined (no maximum). Broken comes from the flag only.
local function wearOf(record: Record): Wear?
	if record.broken then
		return { fraction = 0, tier = "broken" }
	end
	if not (record.maxDurability > 0) then
		return nil
	end
	local fraction = math.clamp(record.durability / record.maxDurability, 0, 1)
	local tier = "used"
	if fraction >= WeaponConditionView.NEW_FROM then
		tier = "new"
	elseif fraction <= WeaponConditionView.WORN_UNTIL then
		tier = "worn"
	end
	return { fraction = fraction, tier = tier }
end

local function wearText(record: Record): string?
	local wear = wearOf(record)
	if wear == nil then
		return nil
	end
	return string.format("%d/%d (%s)", record.durability, record.maxDurability, wear.tier)
end

-- Units of itemId over all stacks.
function WeaponConditionView.stackCount(stacks: { any }, itemId: string): number
	local total = 0
	for _, stack in ipairs(stacks) do
		if stack.itemId == itemId then
			total += stack.quantity
		end
	end
	return total
end

-- With perStack: the own record of the stack, or mixed for a rolled item without one. Otherwise (other callers, or a
-- server without stacks) what is certain about every stack of the itemId. mixed = no rarity can be named: the records
-- do not agree or do not cover every unit, or a rolled item (ShieldDefs.isConditioned) has none. Without records an item
-- that is not rolled gets mixed = false: the rarity of its definition is right.
function WeaponConditionView.resolve(
	records: { Record },
	stackCount: number,
	isRolled: boolean,
	perStack: boolean?,
	own: Record?
): Resolved
	if perStack then
		local ownRarity = if own and known[own.rarity] then own.rarity else nil
		return {
			rarity = ownRarity,
			wear = if own then wearOf(own) else nil,
			mixed = ownRarity == nil and (own ~= nil or isRolled),
		}
	end
	if #records == 0 then
		return { rarity = nil, wear = nil, mixed = isRolled }
	end
	local rarity: string? = nil
	if #records == stackCount and known[records[1].rarity] then
		rarity = records[1].rarity
		for _, record in ipairs(records) do
			if record.rarity ~= rarity then
				rarity = nil
				break
			end
		end
	end
	local wear = if stackCount == 1 and #records == 1 then wearOf(records[1]) else nil
	return { rarity = rarity, wear = wear, mixed = rarity == nil }
end

-- One row that stands for several stacks of an itemId (settlement chest panel): the rarity all of them share by their
-- own records. getStack = WeaponConditionClient.getStack. Nil when that cannot be asked (no stack ids, or a server
-- without stacks): the caller then uses resolve. No wear.
function WeaponConditionView.resolveStacks(
	stackIds: any,
	stackCount: number,
	isRolled: boolean,
	getStack: (string) -> (Record?, boolean)
): Resolved?
	if type(stackIds) ~= "table" or #stackIds == 0 then
		return nil
	end
	local shared: string? = nil
	local agree = #stackIds >= stackCount -- a cell without an id is unknown
	for i, stackId in ipairs(stackIds) do
		local own, perStack = getStack(stackId)
		if not perStack then
			return nil
		end
		local rarity = WeaponConditionView.resolve({}, 1, isRolled, true, own).rarity
		if i == 1 then
			shared = rarity
		end
		agree = agree and rarity ~= nil and rarity == shared
	end
	return { rarity = if agree then shared else nil, wear = nil, mixed = not agree }
end

-- The hotbar shows the best record: it is the one combat uses. Nil when nothing is known.
function WeaponConditionView.heldView(records: { Record }): Held?
	local best = records[1]
	if best == nil then
		return nil
	end
	local rarity = if known[best.rarity] then best.rarity else nil
	local parts = {}
	if rarity then
		table.insert(parts, rarity)
	end
	local text = wearText(best)
	if text then
		table.insert(parts, text)
	end
	return {
		rarity = rarity,
		wear = wearOf(best),
		lines = if #parts > 0 then { "Best: " .. table.concat(parts, ", ") } else {},
	}
end

-- With perStack: rarity and condition of the selected stack and, when there are more units, the best rarity ("Best:
-- Epic"), because a hit uses the best record. Otherwise the rarity counts of the itemId ("Rare x1, Common x2", best
-- rarity first; never a statement about one cell) and, for a single unit, its condition.
function WeaponConditionView.tooltipLines(
	records: { Record },
	stackCount: number,
	perStack: boolean?,
	own: Record?
): { string }
	if perStack then
		local stackLines = {}
		if own then
			if known[own.rarity] then
				table.insert(stackLines, own.rarity)
			end
			local text = wearText(own)
			if text then
				table.insert(stackLines, "Condition " .. text)
			end
		end
		if stackCount > 1 and records[1] and known[records[1].rarity] then
			table.insert(stackLines, "Best: " .. records[1].rarity)
		end
		return stackLines
	end
	local counts: { [string]: number } = {}
	for _, record in ipairs(records) do
		counts[record.rarity] = (counts[record.rarity] or 0) + 1
	end
	local parts = {}
	for i = #UiTheme.rarities, 1, -1 do
		local name = UiTheme.rarities[i]
		if counts[name] then
			table.insert(parts, name .. " x" .. counts[name])
		end
	end
	local lines = {}
	if #parts > 0 then
		table.insert(lines, table.concat(parts, ", "))
	end
	if stackCount == 1 and #records == 1 then
		local text = wearText(records[1])
		if text then
			table.insert(lines, "Condition " .. text)
		end
	end
	return lines
end

return WeaponConditionView
