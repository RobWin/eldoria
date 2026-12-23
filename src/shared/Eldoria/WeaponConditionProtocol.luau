--!strict
--[[
	Weapon condition message (server -> owning client only, RemoteEvent "WeaponCondition"): rarity, durability and
	effective damage of the held weapon records per itemId. Pure; the only require is the rarity list of UiTheme. docs/WEAPON-ITEMS.md
	"Weapon condition". Both directions work on a whitelist: uid, serial and roll never enter a message.

	The lists are per itemId and best-first. Entry i is NOT inventory stack i: `stacks` says which rarity and condition
	an inventory stack (grid stack id) has. A message without `stacks` comes from a server that does not know it.
]]

local UiTheme = require(script.Parent.UiTheme)

export type Entry = {
	rarity: string,
	durability: number,
	maxDurability: number,
	broken: boolean,
	damage: number, -- server-computed (rarity and wear applied), integer
}
export type Items = { [string]: { Entry } }
export type StackEntry = { rarity: string, durability: number, maxDurability: number, broken: boolean }
export type Stacks = { [string]: StackEntry }
export type Message = { t: string, rev: number, items: Items, stacks: Stacks? }

local WeaponConditionProtocol = {}

WeaponConditionProtocol.TYPE = "weaponCondition"
WeaponConditionProtocol.MAX_ENTRIES = 64 -- per itemId and in total
WeaponConditionProtocol.MAX_STACKS = 64
WeaponConditionProtocol.MAX_ID_LENGTH = 64 -- item ids and stack ids
WeaponConditionProtocol.MAX_DURABILITY = 1000000000
WeaponConditionProtocol.MAX_REV = 9007199254740991

local MAX_ENTRIES = WeaponConditionProtocol.MAX_ENTRIES
local ENTRY_FIELDS = { rarity = true, durability = true, maxDurability = true, broken = true, damage = true }
local STACK_FIELDS = { rarity = true, durability = true, maxDurability = true, broken = true }
local MESSAGE_FIELDS = { t = true, rev = true, items = true, stacks = true }

-- Rolled weapons are Common..Epic; Legendary (named definitions only) is not part of this message.
local rank: { [string]: number } = {}
for index, name in ipairs(UiTheme.rarities) do
	if name ~= "Legendary" then
		rank[name] = index
	end
end

-- NaN fails both comparisons, infinity the upper one.
local function inRange(n: any, low: number, high: number): boolean
	return type(n) == "number" and n >= low and n <= high
end

local function isId(id: any): boolean
	return type(id) == "string" and #id >= 1 and #id <= WeaponConditionProtocol.MAX_ID_LENGTH
end

local function onlyFields(value: any, allowed: { [string]: boolean }): boolean
	for key in pairs(value) do
		if type(key) ~= "string" or not allowed[key] then
			return false
		end
	end
	return true
end

-- A plain copy of the four fields of a stack, or nil when one of them is not allowed.
local function copyStack(raw: any): StackEntry?
	if
		type(raw) ~= "table"
		or type(raw.rarity) ~= "string"
		or rank[raw.rarity] == nil
		or not inRange(raw.maxDurability, 0, WeaponConditionProtocol.MAX_DURABILITY)
		or not inRange(raw.durability, 0, raw.maxDurability)
		or type(raw.broken) ~= "boolean"
	then
		return nil
	end
	return {
		rarity = raw.rarity,
		durability = raw.durability,
		maxDurability = raw.maxDurability,
		broken = raw.broken,
	}
end

-- The same plus the damage.
local function copyEntry(raw: any): Entry?
	local stack = copyStack(raw)
	if
		stack == nil
		or not inRange(raw.damage, 0, WeaponConditionProtocol.MAX_DURABILITY)
		or raw.damage % 1 ~= 0
	then
		return nil
	end
	return {
		rarity = stack.rarity,
		durability = stack.durability,
		maxDurability = stack.maxDurability,
		broken = stack.broken,
		damage = raw.damage,
	}
end

-- The entries the client accepts, cut to MAX_STACKS: unbroken, then rarity, then stack id.
local function encodeStacks(map: { [string]: any }): Stacks
	local all: { { id: string, entry: StackEntry } } = {}
	for id, raw in pairs(map) do
		local entry = if isId(id) then copyStack(raw) else nil
		if entry then
			table.insert(all, { id = id, entry = entry })
		end
	end
	table.sort(all, function(a, b)
		if a.entry.broken ~= b.entry.broken then
			return b.entry.broken
		end
		local ra, rb = rank[a.entry.rarity], rank[b.entry.rarity]
		return ra > rb or (ra == rb and a.id < b.id)
	end)
	local stacks: Stacks = {}
	for i = 1, math.min(#all, WeaponConditionProtocol.MAX_STACKS) do
		stacks[all[i].id] = all[i].entry
	end
	return stacks
end

--[[
	map = { [itemId] = best-first list }. Entries the client would refuse are left out and the total is cut to
	MAX_ENTRIES best-first over all items (unbroken, then rarity, then list position, then itemId), so the client
	never has to reject a whole update. stacks = { [stackId] = entry }; nil leaves the field out.
]]
function WeaponConditionProtocol.encode(
	map: { [string]: { any } },
	rev: number,
	stacks: { [string]: any }?
): Message
	local all: { { itemId: string, index: number, entry: Entry } } = {}
	for itemId, list in pairs(map) do
		if isId(itemId) then
			for index, raw in ipairs(list) do
				local entry = copyEntry(raw)
				if entry then
					table.insert(all, { itemId = itemId, index = index, entry = entry })
				end
			end
		end
	end
	table.sort(all, function(a, b)
		if a.entry.broken ~= b.entry.broken then
			return b.entry.broken
		end
		local ra, rb = rank[a.entry.rarity], rank[b.entry.rarity]
		if ra ~= rb then
			return ra > rb
		end
		if a.index ~= b.index then
			return a.index < b.index
		end
		return a.itemId < b.itemId
	end)
	local items: Items = {}
	for i = 1, math.min(#all, MAX_ENTRIES) do
		local itemId = all[i].itemId
		if items[itemId] == nil then
			items[itemId] = {}
		end
		table.insert(items[itemId], all[i].entry)
	end
	return {
		t = WeaponConditionProtocol.TYPE,
		rev = rev,
		items = items,
		stacks = if stacks then encodeStacks(stacks) else nil,
	}
end

-- Returns a fresh copy of a valid message, or nil plus the reason. All or nothing.
function WeaponConditionProtocol.validate(msg: any): (Message?, string?)
	if type(msg) ~= "table" or msg.t ~= WeaponConditionProtocol.TYPE then
		return nil, "bad-type"
	end
	if not onlyFields(msg, MESSAGE_FIELDS) then
		return nil, "unknown-field"
	end
	if not inRange(msg.rev, 1, WeaponConditionProtocol.MAX_REV) or msg.rev % 1 ~= 0 then
		return nil, "bad-rev"
	end
	if type(msg.items) ~= "table" then
		return nil, "bad-items"
	end
	local items: Items = {}
	local total = 0
	for itemId, list in pairs(msg.items) do
		if not isId(itemId) then
			return nil, "bad-item-id"
		end
		if type(list) ~= "table" or #list == 0 then
			return nil, "bad-list"
		end
		local size = #list
		total += size
		if total > MAX_ENTRIES then
			return nil, "too-many"
		end
		for key in pairs(list) do
			if not inRange(key, 1, size) or key % 1 ~= 0 then
				return nil, "bad-list"
			end
		end
		local copy: { Entry } = {}
		for index = 1, size do
			local raw = list[index]
			local entry = copyEntry(raw)
			if entry == nil then
				return nil, "bad-entry"
			end
			if not onlyFields(raw, ENTRY_FIELDS) then
				return nil, "unknown-field"
			end
			copy[index] = entry
		end
		items[itemId] = copy
	end
	local stacks: Stacks? = nil
	if msg.stacks ~= nil then
		if type(msg.stacks) ~= "table" then
			return nil, "bad-stacks"
		end
		local copies: Stacks = {}
		local size = 0
		for id, raw in pairs(msg.stacks) do
			if not isId(id) then
				return nil, "bad-stack-id"
			end
			size += 1
			if size > WeaponConditionProtocol.MAX_STACKS then
				return nil, "too-many"
			end
			local entry = copyStack(raw)
			if entry == nil then
				return nil, "bad-entry"
			end
			if not onlyFields(raw, STACK_FIELDS) then
				return nil, "unknown-field"
			end
			copies[id] = entry
		end
		stacks = copies
	end
	return { t = WeaponConditionProtocol.TYPE, rev = msg.rev, items = items, stacks = stacks }, nil
end

local function sameEntry(a: any, b: any): boolean
	return a.rarity == b.rarity
		and a.durability == b.durability
		and a.maxDurability == b.maxDurability
		and a.broken == b.broken
		and a.damage == b.damage
end

local function sameStacks(a: Stacks?, b: Stacks?): boolean
	if a == nil or b == nil then
		return a == b
	end
	for id in pairs(b) do
		if a[id] == nil then
			return false
		end
	end
	for id, entry in pairs(a) do
		if b[id] == nil or not sameEntry(entry, b[id]) then
			return false
		end
	end
	return true
end

-- Same content; the revision is ignored.
function WeaponConditionProtocol.samePayload(a: Message, b: Message): boolean
	for itemId in pairs(b.items) do
		if a.items[itemId] == nil then
			return false
		end
	end
	for itemId, list in pairs(a.items) do
		local other = b.items[itemId]
		if other == nil or #other ~= #list then
			return false
		end
		for index, entry in ipairs(list) do
			if not sameEntry(entry, other[index]) then
				return false
			end
		end
	end
	return sameStacks(a.stacks, b.stacks)
end

return WeaponConditionProtocol
