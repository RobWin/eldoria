--!strict
--[[
	Weapon instances, SESSION ONLY: rolled rarity, damage and condition for the WeaponDefs rows, and rarity and condition
	for the ShieldDefs rows. Pure and server-only (ADR-0006: weights and the salt never replicate). No Roblox globals, no
	requires: ItemRules and the rows are injected. No persistence, no UI. docs/WEAPON-ITEMS.md "Instances (session only)".

	The store keeps REAL records: per player and item the units held, the units in the settlement/extraction stash, and
	one list of records that left the inventory in this place (`loose`). A record is rolled once, from a random server
	salt and a running number per player, and then moves between these lists, so drop/retake cannot reroll and wear
	stays on the weapon. docs/WEAPON-ITEMS.md "Instances (session only)".

	Bindings: each held record can be bound to one inventory stack (grid stack id -> uid), so the owner sees the rarity
	and wear of each cell. A binding dies with its stack and is NOT a durable identity (#12 owns that). Combat does not
	read it, except for a worn weapon: a hit uses the record of the worn one, else the best record.

	Generator: 32-bit murmur3-style mixing on (salt, userId, itemId bytes, k, stream). bit32 is part of the Luau standard
	library (Lune and Roblox); products are split into 16-bit halves so they stay exact below 2^53. It is a game roll,
	not cryptography. Changing it changes every roll (golden test).

	Damage: damageRoll is an integer in [round(0.85 D), round(1.15 D)], D = ItemData.Damage of the item, which already
	contains the class damage index (WeaponStats; not row.damage, so it is never applied twice). The rows'
	damageMin/damageMax are not used. Rarity and wear are applied in resolve(), never stored in the roll.
	A row without `damage` (a shield) has the fixed damageRoll 1 and the effective damage 0.

	Attributes (ADR 0027 slice 4b-1, NOT wired): toAttributes and fromAttributes convert a record to the attributes of
	an owned entry and back: { rarity, damageRoll, durability, maxDurability, rev, enchant? }. rev is condition.rev.
	The item id and the identity belong to the entry: its instance id replaces the uid. condition.ops is dropped on
	purpose, because every repair fills it and the journal owns replay protection. Anything else that the attributes
	cannot hold is refused, never dropped. attributeRules gives the owner of the entries one rule per row; it knows no
	catalog numbers, so a changed definition makes no owned item illegal. The converters check the exact ranges.

	normalize (ADR 0027 slice 4b-2 step 4, NOT wired) brings attributes of an older catalog into the ranges of the
	current one, so that fromAttributes takes them: the durability keeps its share of the maximum, the damage roll is
	clamped into the current range. The clamp keeps no share: after a large buff every old weapon has the lowest roll,
	after a large nerf the highest one.
]]

export type Record = {
	uid: string,
	itemId: string,
	rarity: string, -- the only stored rarity; condition.rarity must equal it
	damageRoll: number,
	condition: any, -- ItemRules.Condition
	rev: number,
	schemaVersion: number,
}
export type Resolved = {
	damage: number,
	rarity: string,
	durability: number,
	maxDurability: number,
	broken: boolean,
}
type Pool = {
	held: { Record },
	stash: { Record },
	bound: { [string]: string }, -- inventory stack id -> uid of a held record
}
type PlayerPools = { userId: number, items: { [string]: Pool }, loose: { Record } }

local WeaponInstances = {}

-- Common, Uncommon, Rare, Epic, Legendary (ItemRules order). Legendary comes from named definitions only.
WeaponInstances.ORDINARY_RARITY_WEIGHTS = { 60, 25, 11, 3.5, 0 }
WeaponInstances.SCHEMA_VERSION = 1
WeaponInstances.MAX_RECORDS_PER_PLAYER = 64 -- held plus stashed; beyond it no NEW record is rolled
WeaponInstances.MAX_LOOSE_PER_PLAYER = 64 -- oldest out first
WeaponInstances.MAX_IMPORT_PER_PLAYER = 128 -- records that already exist elsewhere may exceed the cap
-- Note: Settlement.MAX_IMPORT_UNITS (shared) mirrors this value as the same cap on marked units entering the chest.
-- Shields have their own budget for each of the three limits above, so weapons can never use it up: 7 in the grid, 1
-- worn, 20 in the settlement chest (Settlement.STASH_CAPACITY), plus a margin.
WeaponInstances.MAX_SHIELD_RECORDS = 32
WeaponInstances.LOW_DURABILITY = 0.25 -- share of the maximum at which the owner is warned
-- Bounds of stored attributes, independent of the catalog: the largest base of ItemRules, and that times Legendary.
WeaponInstances.MAX_DAMAGE_ROLL = 1000000
WeaponInstances.MAX_DURABILITY = 3000000

local CAP = WeaponInstances.MAX_RECORDS_PER_PLAYER
local LOOSE_CAP = WeaponInstances.MAX_LOOSE_PER_PLAYER
local IMPORT_CAP = WeaponInstances.MAX_IMPORT_PER_PLAYER
local SHIELD_CAP = WeaponInstances.MAX_SHIELD_RECORDS
local TOP_ORDINARY = "Epic"
local FORBIDDEN = "Legendary"
local U32 = 4294967296
local STREAM_RARITY = 1
local STREAM_DAMAGE = 2

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isInt(n: any): boolean
	return isFinite(n) and n % 1 == 0 and math.abs(n) < 9007199254740992
end

local function keySet(...: string): { [string]: boolean }
	local set: { [string]: boolean } = {}
	for _, key in { ... } do
		set[key] = true
	end
	return set
end

local RECORD_KEYS = keySet("uid", "itemId", "rarity", "damageRoll", "condition", "rev", "schemaVersion")
local CONDITION_KEYS = keySet("rarity", "durability", "maxDurability", "enchant", "rev", "ops")
local ATTRIBUTE_KEYS = keySet("rarity", "damageRoll", "durability", "maxDurability", "rev", "enchant")
local ENCHANT_KEYS = keySet("element", "charges", "maxCharges")

-- A plain table without any other key.
local function hasOnly(value: any, allowed: { [string]: boolean }): boolean
	if type(value) ~= "table" or getmetatable(value) ~= nil then
		return false
	end
	for key in pairs(value) do
		if not allowed[key] then
			return false
		end
	end
	return true
end

local function mul32(a: number, b: number): number
	local high = math.floor(a / 65536)
	local low = a % 65536
	return (((high * b) % 65536) * 65536 + low * b) % U32
end

local function finish(h: number): number
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 0x85EBCA6B)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 0xC2B2AE35)
	return bit32.bxor(h, bit32.rshift(h, 16))
end

local function absorb(h: number, word: number): number
	return (mul32(finish(bit32.bxor(h, word % U32)), 5) + 0xE6546B64) % U32
end

-- u in [0, 1) for one named stream. Integers may use the full 53 bits (and be negative: Studio test users).
function WeaponInstances.unit(salt: number, userId: number, itemId: string, k: number, stream: number): number
	local h = 0x9747B28C
	for _, n in ipairs({ salt, userId }) do
		h = absorb(h, n)
		h = absorb(h, math.floor(n / U32))
	end
	for i = 1, #itemId do
		h = absorb(h, string.byte(itemId, i))
	end
	h = absorb(h, #itemId)
	h = absorb(h, k)
	h = absorb(h, stream)
	return finish(h) / U32
end

-- Problems as text; an empty list means the table may be used for ordinary rolls.
function WeaponInstances.validateWeights(weights: any): { string }
	if type(weights) ~= "table" then
		return { "rarity weights must be a table" }
	end
	local problems: { string } = {}
	local entries = 0
	for _ in pairs(weights) do
		entries += 1
	end
	if entries ~= 5 or #weights ~= 5 then
		table.insert(problems, "rarity weights must have exactly five entries")
		return problems
	end
	local sum = 0
	for i = 1, 5 do
		local weight = weights[i]
		if not isFinite(weight) or weight < 0 then
			table.insert(problems, "rarity weight " .. i .. " must be finite and non-negative")
		else
			sum += weight
		end
	end
	if weights[5] ~= 0 then
		table.insert(problems, "the Legendary weight must be 0 for ordinary rolls")
	end
	if not isFinite(sum) or sum <= 0 then
		table.insert(problems, "the sum of the rarity weights must be positive and finite")
	end
	return problems
end

-- Interim roll range for a definition damage (integer, see the header); nil for a bad damage.
function WeaponInstances.rollRange(damage: any): (number?, number?)
	if not isInt(damage) or damage < 1 then
		return nil, nil
	end
	return math.floor((85 * damage + 50) / 100), math.floor((115 * damage + 50) / 100)
end

--[[
	deps = { itemRules = ItemRules, rows = the weapon and shield rows, weights? (default ORDINARY_RARITY_WEIGHTS) }.
	Returns the api, or nil plus the problems: a bad weight table never reaches ItemRules.rollRarity, which would
	otherwise fall back to its defaults WITH Legendary.
]]
function WeaponInstances.new(deps: any): (any, { string })
	local itemRules = deps.itemRules
	local source = if deps.weights == nil then WeaponInstances.ORDINARY_RARITY_WEIGHTS else deps.weights
	local problems = WeaponInstances.validateWeights(source)
	if #problems > 0 then
		return nil, problems
	end
	local weights = table.clone(source)

	local rowById: { [string]: any } = {}
	local rank: { [string]: number } = {}
	for _, row in ipairs(deps.rows) do
		rowById[row.id] = row
	end
	for index, entry in ipairs(itemRules.Rarities) do
		rank[entry.name] = index
	end

	local api = {}

	local function isDamageFree(row: any): boolean
		return row.damage == nil
	end

	local function rangeOf(row: any, damage: any): (number?, number?)
		if isDamageFree(row) then
			return 1, 1
		end
		return WeaponInstances.rollRange(damage)
	end

	-- One ordinary roll. The weights already exclude Legendary; if the roller still returns it: reroll once with a u
	-- derived from the first one, then settle for Epic.
	function api.rollRarity(u: number): string
		local rarity = itemRules.rollRarity(u, weights)
		if rarity == FORBIDDEN then
			local derived = if isFinite(u) then (u * 7919 + 0.5) % 1 else 0
			rarity = itemRules.rollRarity(derived, weights)
		end
		if rarity == FORBIDDEN then
			return TOP_ORDINARY
		end
		return rarity
	end

	-- `def` (the ItemData definition) supplies the damage base, and every production caller passes it. Without it the
	-- range is the one of row.damage, the base WITHOUT the class index: right for swords only.
	function api.validate(record: any, def: any?): (boolean, { string })
		if type(record) ~= "table" then
			return false, { "record is not a table" }
		end
		local errors: { string } = {}
		local row = if type(record.itemId) == "string" then rowById[record.itemId] else nil
		if row == nil then
			table.insert(errors, "unknown itemId")
		else
			local prefix, k = string.match(tostring(record.uid), "^wi%-%-?%d+%-(.+)%-(%d+)$")
			if type(record.uid) ~= "string" or prefix ~= record.itemId or (tonumber(k) or 0) < 1 then
				table.insert(errors, "malformed uid")
			end
			local low, high = rangeOf(row, if def ~= nil then def.Damage else row.damage)
			if low == nil or high == nil then
				table.insert(errors, "definition damage must be an integer >= 1")
			elseif not isInt(record.damageRoll) or record.damageRoll < low or record.damageRoll > high then
				table.insert(errors, "damageRoll out of range")
			end
		end
		if rank[record.rarity] == nil then
			table.insert(errors, "unknown rarity")
		end
		if not isInt(record.rev) or record.rev < 1 then
			table.insert(errors, "rev must be an integer >= 1")
		end
		if record.schemaVersion ~= WeaponInstances.SCHEMA_VERSION then
			table.insert(errors, "unknown schemaVersion")
		end
		local okCondition, conditionErrors = itemRules.validate(record.condition)
		if not okCondition then
			for _, message in ipairs(conditionErrors) do
				table.insert(errors, "condition: " .. message)
			end
		else
			if record.condition.rarity ~= record.rarity then
				table.insert(errors, "condition rarity differs from the record rarity")
			end
			if
				row ~= nil
				and record.condition.maxDurability
					~= itemRules.maxDurability(row.baseDurability, record.rarity)
			then
				table.insert(errors, "maxDurability does not match the definition")
			end
		end
		return #errors == 0, errors
	end

	-- The condition that attributes describe, sharing no table with them. Their keys were checked before.
	local function conditionOf(attributes: any): any
		return {
			rarity = attributes.rarity,
			durability = attributes.durability,
			maxDurability = attributes.maxDurability,
			enchant = if attributes.enchant ~= nil then table.clone(attributes.enchant) else nil,
			rev = attributes.rev,
			ops = {},
		}
	end

	local function attributeRule(row: any): (any) -> (boolean, string?)
		local highest = if isDamageFree(row) then 1 else WeaponInstances.MAX_DAMAGE_ROLL
		return function(attributes: any): (boolean, string?)
			if
				not hasOnly(attributes, ATTRIBUTE_KEYS)
				or (attributes.enchant ~= nil and not hasOnly(attributes.enchant, ENCHANT_KEYS))
			then
				return false, "unknown-attribute"
			end
			local roll = attributes.damageRoll
			if not isInt(roll) or roll < 1 or roll > highest then
				return false, "bad-damage-roll"
			end
			if
				not itemRules.validate(conditionOf(attributes))
				or attributes.maxDurability > WeaponInstances.MAX_DURABILITY
			then
				return false, "bad-condition"
			end
			return true, nil
		end
	end

	local ruleById: { [string]: (any) -> (boolean, string?) } = {}
	for itemId, row in pairs(rowById) do
		ruleById[itemId] = attributeRule(row)
	end

	-- { [itemId] = rule(attributes) -> true | false, code } for every row, as a new table. Pure.
	function api.attributeRules(): { [string]: (any) -> (boolean, string?) }
		return table.clone(ruleById)
	end

	-- The attributes of a record, or nil plus a code (and the problems): unknown-definition, invalid-record,
	-- unsupported-rev (a record rev other than 1 has no place), unrepresentable (a field the attributes do not know).
	function api.toAttributes(record: any, def: any): ({ [string]: any }?, string?, string?)
		if type(record) ~= "table" then
			return nil, "invalid-record", "record is not a table"
		end
		if not hasOnly(record, RECORD_KEYS) then
			return nil, "unrepresentable", "record"
		end
		local rule = if type(record.itemId) == "string" then ruleById[record.itemId] else nil
		if rule == nil or type(def) ~= "table" then
			return nil, "unknown-definition", nil
		end
		if record.rev ~= 1 then
			return nil, "unsupported-rev", nil
		end
		local ok, errors = api.validate(record, def)
		if not ok then
			return nil, "invalid-record", table.concat(errors, "; ")
		end
		local condition = record.condition
		if not hasOnly(condition, CONDITION_KEYS) then
			return nil, "unrepresentable", "condition"
		elseif condition.enchant ~= nil and not hasOnly(condition.enchant, ENCHANT_KEYS) then
			return nil, "unrepresentable", "enchant"
		end
		local attributes = {
			rarity = record.rarity,
			damageRoll = record.damageRoll,
			durability = condition.durability,
			maxDurability = condition.maxDurability,
			rev = condition.rev,
			enchant = if condition.enchant ~= nil then table.clone(condition.enchant) else nil,
		}
		local fits, code = rule(attributes)
		if not fits then
			return nil, "unrepresentable", code
		end
		return attributes, nil, nil
	end

	-- The record of attributes, or nil plus a code (and the problems): unknown-definition, no-attributes (the caller
	-- decides what a unit without a roll gets), invalid-attributes (the rule refuses them), invalid-record (outside the
	-- exact ranges of the definition, or a bad uid). `uid` is a fresh uid of this server for this item.
	function api.fromAttributes(itemId: any, attributes: any, def: any, uid: any): (Record?, string?, string?)
		local rule = if type(itemId) == "string" then ruleById[itemId] else nil
		if rule == nil or type(def) ~= "table" then
			return nil, "unknown-definition", nil
		end
		if attributes == nil then
			return nil, "no-attributes", nil
		end
		local fits, code = rule(attributes)
		if not fits then
			return nil, "invalid-attributes", code
		end
		local record: Record = {
			uid = uid,
			itemId = itemId,
			rarity = attributes.rarity,
			damageRoll = attributes.damageRoll,
			condition = conditionOf(attributes),
			rev = 1,
			schemaVersion = WeaponInstances.SCHEMA_VERSION,
		}
		local ok, errors = api.validate(record, def)
		if not ok then
			return nil, "invalid-record", table.concat(errors, "; ")
		end
		return record, nil, nil
	end

	-- Attributes in the ranges of the current definition, as a new table, or nil plus a code: unknown-definition,
	-- no-attributes, invalid-attributes (damaged, whatever the catalog says), invalid-damage (the definition gives no
	-- usable result). Pure; normalizing twice changes nothing more.
	function api.normalize(itemId: any, attributes: any, def: any): ({ [string]: any }?, string?)
		local row = if type(itemId) == "string" then rowById[itemId] else nil
		if row == nil or type(def) ~= "table" then
			return nil, "unknown-definition"
		end
		if attributes == nil then
			return nil, "no-attributes"
		end
		-- Not the rule of the row: only its roll limit of 1 (a shield) may judge the result; the global bounds hold for
		-- input. conditionOf clones the enchantment, so that has to be a table by then.
		if
			not hasOnly(attributes, ATTRIBUTE_KEYS)
			or (attributes.enchant ~= nil and not hasOnly(attributes.enchant, ENCHANT_KEYS))
			or not isInt(attributes.damageRoll)
			or attributes.damageRoll < 1
			or attributes.damageRoll > WeaponInstances.MAX_DAMAGE_ROLL
			or not itemRules.validate(conditionOf(attributes))
			or attributes.maxDurability > WeaponInstances.MAX_DURABILITY
		then
			return nil, "invalid-attributes"
		end
		local low, high = rangeOf(row, def.Damage)
		if low == nil or high == nil then
			return nil, "invalid-damage"
		end
		local newMax = itemRules.maxDurability(row.baseDurability, attributes.rarity)
		local durability = attributes.durability
		if durability > 0 then
			-- Multiplied first: an unchanged maximum gives the same number. Only a broken weapon is broken.
			durability = math.max(1, math.floor(durability * newMax / attributes.maxDurability))
		end
		local out = {
			rarity = attributes.rarity,
			damageRoll = math.clamp(attributes.damageRoll, low, high),
			durability = durability,
			maxDurability = newMax,
			rev = attributes.rev,
			enchant = if attributes.enchant ~= nil then table.clone(attributes.enchant) else nil,
		}
		if not ruleById[itemId](out) then
			return nil, "invalid-damage"
		end
		return out, nil
	end

	-- The record of unit k; nil plus a reason when the inputs or the definition are unusable.
	function api.deriveRecord(row: any, def: any, salt: number, userId: number, k: number): (Record?, string?)
		if type(row) ~= "table" or rowById[row.id] ~= row or type(def) ~= "table" then
			return nil, "unknown-definition"
		end
		if not isInt(salt) or not isInt(userId) or not isInt(k) or k < 1 then
			return nil, "invalid-input"
		end
		local low, high = rangeOf(row, def.Damage)
		if low == nil or high == nil then
			return nil, "invalid-damage"
		end
		local rarity = api.rollRarity(WeaponInstances.unit(salt, userId, row.id, k, STREAM_RARITY))
		local condition, code = itemRules.newCondition(rarity, row.baseDurability)
		if condition == nil then
			return nil, code
		end
		local u = WeaponInstances.unit(salt, userId, row.id, k, STREAM_DAMAGE)
		local record: Record = {
			uid = string.format("wi-%.0f-%s-%.0f", userId, row.id, k),
			itemId = row.id,
			rarity = rarity,
			damageRoll = low + math.floor(u * (high - low + 1)),
			condition = condition,
			rev = 1,
			schemaVersion = WeaponInstances.SCHEMA_VERSION,
		}
		local ok, errors = api.validate(record, def)
		if not ok then
			return nil, table.concat(errors, "; ")
		end
		return record, nil
	end

	-- Effective values, or nil for an invalid record (the caller then uses the plain definition).
	function api.resolve(record: any, def: any): Resolved?
		if type(def) ~= "table" or not api.validate(record, def) then
			return nil
		end
		local condition = record.condition
		local damage = 0
		if not isDamageFree(rowById[record.itemId]) then
			local scaled = itemRules.scaledStat(record.damageRoll, record.rarity)
			damage = math.max(1, math.floor(scaled * itemRules.effectiveStatMult(condition) + 0.5))
		end
		return {
			damage = damage,
			rarity = record.rarity,
			durability = condition.durability,
			maxDurability = condition.maxDurability,
			broken = itemRules.isBroken(condition),
		}
	end

	local function isBroken(record: Record): boolean
		return itemRules.isBroken(record.condition)
	end

	-- Unbroken before broken, then higher rarity, then higher damageRoll (shields: higher durability, their rolls are
	-- all the same); false for equals. Both records belong to one itemId.
	local function better(a: Record, b: Record): boolean
		if isBroken(a) ~= isBroken(b) then
			return isBroken(b)
		end
		local ra, rb = rank[a.rarity] or 0, rank[b.rarity] or 0
		if ra ~= rb then
			return ra > rb
		end
		if isDamageFree(rowById[a.itemId]) then
			return a.condition.durability > b.condition.durability
		end
		return a.damageRoll > b.damageRoll
	end

	-- Removal comparator for grid entries (flat attribute fields, see the grid translator): true when `a` goes
	-- before `b`. Strict. Consistent with takeWorst's `better`: a unit without valid attributes forms one class that
	-- goes first (the cap leaves such units, see ensureForOwned); entries of an item without a weapon row are equal.
	-- Ties are left to the caller (quantity, then highest instanceId). Unwired: nothing passes it yet.
	local function unitOf(entry: any): Record?
		if type(entry) ~= "table" then
			return nil
		end
		local rule = ruleById[entry.itemId]
		if rule == nil then
			return nil
		end
		local attributes: any = {}
		for key in pairs(ATTRIBUTE_KEYS) do
			attributes[key] = entry[key]
		end
		if attributes.enchant ~= nil and type(attributes.enchant) ~= "table" then
			return nil
		end
		local ok, fits = pcall(rule, attributes)
		if not ok or not fits then
			return nil
		end
		return {
			uid = "",
			itemId = entry.itemId,
			rarity = attributes.rarity,
			damageRoll = attributes.damageRoll,
			condition = conditionOf(attributes),
			rev = 1,
			schemaVersion = WeaponInstances.SCHEMA_VERSION,
		}
	end

	function api.worse(a: any, b: any): boolean
		if
			type(a) ~= "table"
			or type(b) ~= "table"
			or ruleById[a.itemId] == nil
			or ruleById[b.itemId] == nil
		then
			return false
		end
		local ua, ub = unitOf(a), unitOf(b)
		if ua == nil or ub == nil then
			return ua == nil and ub ~= nil
		end
		return a.itemId == b.itemId and better(ub, ua)
	end

	-- The first of equals wins, so a k-ordered array prefers the lower k.
	function api.best(records: { Record }): Record?
		local best: Record? = nil
		for _, record in ipairs(records) do
			if best == nil or better(record, best) then
				best = record
			end
		end
		return best
	end

	-- Plain display payload (contract for issue #93, docs/WEAPON-ITEMS.md). No salt, weights or seed.
	-- damageMin/damageMax are the interim roll range before rarity and wear; `damage` is the effective value.
	function api.tooltip(record: any, def: any, row: any): { [string]: any }?
		local resolved = api.resolve(record, def)
		if resolved == nil or type(row) ~= "table" or row.id ~= record.itemId then
			return nil
		end
		local hasDamage = not isDamageFree(row)
		local low, high = nil, nil
		if hasDamage then
			low, high = WeaponInstances.rollRange(def.Damage)
		end
		return {
			uid = record.uid,
			itemId = record.itemId,
			name = def.Name,
			rarity = resolved.rarity,
			weaponType = row.weaponType,
			hands = row.hands,
			damage = if hasDamage then resolved.damage else nil,
			damageRoll = if hasDamage then record.damageRoll else nil,
			damageMin = low,
			damageMax = high,
			durability = resolved.durability,
			maxDurability = resolved.maxDurability,
			broken = resolved.broken,
			value = (itemRules.value(row.baseValue, record.condition)),
			lengthStuds = row.lengthStuds,
			people = row.people,
			statsStatus = row.statsStatus,
		}
	end

	-- Plain sentence for the owner: "Rare Dagger, damage 21, 78/102"; a shield names no damage.
	function api.describe(record: any, def: any): string?
		local resolved = api.resolve(record, def)
		if resolved == nil then
			return nil
		end
		return string.format(
			"%s %s, %s%d/%d",
			resolved.rarity,
			def.Name,
			if isDamageFree(rowById[record.itemId]) then "" else string.format("damage %d, ", resolved.damage),
			resolved.durability,
			resolved.maxDurability
		)
	end

	local function serialOf(record: Record): number
		return tonumber(string.match(record.uid, "(%d+)$")) or 0
	end

	--[[
		Per-session store. getDef(itemId) -> the ItemData definition. `player` is only a table key.
		host (optional for the pure record calls, needed by found/stashRemoval/stashGrant), none may yield:
		  projection(player) -> { [itemId] = count }, { [itemId] = { stackId } }?
		                                              the live inventory; without stack ids nothing is bound
		                                              (with the worn pieces and their instance ids)
		  userId(player) -> number
		  worn(player) -> { { itemId, instanceId } } (optional)
		                                              the worn pieces in slot order, instanceId = their stack id: no
		                                              unpinned removal takes their records
		  shieldWorn(player, notice?, record) (optional)   a block wore this record; notice = "low" | "broken"
		  announce(player, record) (optional)          a new weapon was rolled, or one came out of the stash
		  bindingsChanged(player) (optional)          another record belongs to a stack now
		  warn(message) (optional)
		Every operation that moves records first aligns `held` with the live inventory; nothing relies on the
		deferred inventory sync.
	]]
	function api.newStore(salt: number, getDef: (itemId: string) -> any, host: any?): any
		assert(isInt(salt), "WeaponInstances: the salt must be an integer")
		local players: { [any]: PlayerPools } = {}
		local serials: { [number]: number } = {} -- per user; kept over a leave, so a number is never used twice
		local finding: { [any]: boolean } = {} -- set while a world source grants: nothing comes back from loose
		local swung: { [any]: { itemId: string, record: Record } } = {}
		local store = {}

		local function announce(player: any, record: Record)
			if host and host.announce then
				pcall(host.announce, player, record)
			end
		end

		local function poolsOf(player: any, userId: number): PlayerPools
			local pools = players[player]
			if pools == nil then
				pools = { userId = userId, items = {}, loose = {} }
				players[player] = pools
			end
			return pools
		end

		local function poolOf(pools: PlayerPools, itemId: string): Pool
			local pool = pools.items[itemId]
			if pool == nil then
				pool = { held = {}, stash = {}, bound = {} }
				pools.items[itemId] = pool
			end
			return pool
		end

		local function isShield(itemId: string): boolean
			return isDamageFree(rowById[itemId])
		end

		-- Records in one list of all pools, of the shields or of the weapons.
		local function count(pools: PlayerPools, list: string, shields: boolean): number
			local n = 0
			for itemId, pool in pairs(pools.items) do
				if isShield(itemId) == shields then
					n += #(pool :: any)[list]
				end
			end
			return n
		end

		local function nextSerial(userId: number): number
			serials[userId] = (serials[userId] or 0) + 1
			return serials[userId]
		end

		local function toLoose(pools: PlayerPools, record: Record)
			table.insert(pools.loose, record)
			local shields = isShield(record.itemId)
			local n, oldest = 0, nil
			for i, other in ipairs(pools.loose) do
				if isShield(other.itemId) == shields then
					n += 1
					oldest = oldest or i
				end
			end
			if oldest and n > (if shields then SHIELD_CAP else LOOSE_CAP) then
				table.remove(pools.loose, oldest)
			end
		end

		-- Takes exactly this record out of loose, or out of the inventory when an align has already given it to a unit
		-- without one (cap). Returns whether it was there.
		local function pull(pools: PlayerPools, record: Record): boolean
			local pool = pools.items[record.itemId]
			for _, list in ipairs({ pools.loose, if pool then pool.held else {} }) do
				local at = table.find(list, record)
				if at then
					table.remove(list, at)
					return true
				end
			end
			return false
		end

		-- The newest loose record of itemId. After several drops the first one retaken can be another weapon than the
		-- one in that bag: a bag stores counts only.
		local function takeLoose(pools: PlayerPools, itemId: string): Record?
			for i = #pools.loose, 1, -1 do
				if pools.loose[i].itemId == itemId then
					return table.remove(pools.loose, i)
				end
			end
			return nil
		end

		local function wornPieces(player: any): { any }
			return if host and host.worn then host.worn(player) else {}
		end

		-- The uids of this pool that belong to worn pieces.
		local function wornUids(pool: Pool, pieces: { any }): { [string]: boolean }
			local uids: { [string]: boolean } = {}
			for _, piece in ipairs(pieces) do
				local uid = pool.bound[piece.instanceId]
				if uid then
					uids[uid] = true
				end
			end
			return uids
		end

		-- The worst held record, but never one of a worn piece (read live on every call); nil when none is left.
		local function takeWorst(player: any, pool: Pool): Record?
			local list = pool.held
			local okWorn, pieces = pcall(wornPieces, player)
			if not okWorn then
				return nil -- unknown is not "nothing worn"
			end
			local spared = wornUids(pool, pieces)
			local at = nil
			for i, record in ipairs(list) do
				local worst = if at then list[at] else nil
				if
					not spared[record.uid]
					and (
						worst == nil
						or better(worst, record)
						or (not better(record, worst) and serialOf(record) > serialOf(worst))
					)
				then
					at = i
				end
			end
			return if at then table.remove(list, at) else nil
		end

		-- A copy in the bestFor order, equals by the lower serial.
		local function bestFirst(list: { Record }): { Record }
			local records = table.clone(list)
			table.sort(records, function(a, b)
				if better(a, b) then
					return true
				end
				return not better(b, a) and serialOf(a) < serialOf(b)
			end)
			return records
		end

		--[[
			Binds the held records of a pool to its stacks. A binding stays while its stack and its record are there; the
			other stacks take the unbound records best-first, in string order of the ids. Unpinned removals take the
			highest id first (GridInventory.removeQuantity) and the worst record, so after a load both mostly meet.
			A stack without a record (cap) stays unbound. Returns whether anything changed.
		]]
		local function rebind(pool: Pool, stackIds: { string }): boolean
			local ids = table.clone(stackIds)
			table.sort(ids)
			local free: { [string]: boolean } = {}
			for _, record in ipairs(pool.held) do
				free[record.uid] = true
			end
			local bound: { [string]: string } = {}
			for _, id in ipairs(ids) do
				local uid = pool.bound[id]
				if uid and free[uid] then
					bound[id] = uid
					free[uid] = nil
				end
			end
			local unbound = {}
			for _, record in ipairs(bestFirst(pool.held)) do
				if free[record.uid] then
					table.insert(unbound, record.uid)
				end
			end
			local at = 1
			for _, id in ipairs(ids) do
				if bound[id] == nil and unbound[at] then
					bound[id] = unbound[at]
					at += 1
				end
			end
			local changed = false
			for id, uid in pairs(bound) do
				changed = changed or pool.bound[id] ~= uid
			end
			for id in pairs(pool.bound) do
				changed = changed or bound[id] == nil
			end
			pool.bound = bound
			return changed
		end

		-- Makes the held records of itemId match ownedCount. Ids outside the rows are ignored (legacy tools).
		function store.ensureForOwned(player: any, userId: number, itemId: string, ownedCount: any)
			local row = rowById[itemId]
			if row == nil or not isInt(userId) then
				return
			end
			local wanted = if isFinite(ownedCount)
				then math.clamp(math.floor(ownedCount), 0, IMPORT_CAP)
				else 0
			local pools = players[player]
			if pools == nil and wanted == 0 then
				return
			end
			pools = poolsOf(player, userId)
			local pool = poolOf(pools :: PlayerPools, itemId)
			local held = pool.held
			local shields = isDamageFree(row)
			local cap = if shields then SHIELD_CAP else CAP
			while #held > wanted do
				local record = takeWorst(player, pool)
				if record == nil then
					break
				end
				toLoose(pools :: PlayerPools, record)
			end
			while #held < wanted do
				local record = if finding[player] then nil else takeLoose(pools :: PlayerPools, itemId)
				if record == nil then
					local p = pools :: PlayerPools
					if count(p, "held", shields) + count(p, "stash", shields) >= cap then
						break -- refused: this unit uses the definition damage
					end
					record = api.deriveRecord(row, getDef(itemId), salt, p.userId, nextSerial(p.userId))
					if record == nil then
						break
					end
					table.insert(held, record)
					announce(player, record)
				else
					table.insert(held, record)
				end
			end
		end

		-- Every row at once from an { [itemId] = count } projection (missing = 0).
		function store.ensureOwned(player: any, userId: number, counts: { [string]: number })
			for _, row in ipairs(deps.rows) do
				store.ensureForOwned(player, userId, row.id, counts[row.id] or 0)
			end
		end

		function store.align(player: any)
			local h = host :: any
			local counts, stackIds = h.projection(player)
			store.ensureOwned(player, h.userId(player), counts)
			local pools = players[player]
			local changed = false
			for itemId, pool in pairs(if pools then pools.items else {}) do
				if rebind(pool, stackIds and stackIds[itemId] or {}) then
					changed = true
				end
			end
			if changed and h.bindingsChanged then
				pcall(h.bindingsChanged, player)
			end
		end

		-- A failure of the records must never make a finished inventory step look failed (that would duplicate
		-- items at the caller), so it is only reported.
		local function safeAlign(player: any)
			local ok, err = pcall(store.align, player)
			if not ok and host and host.warn then
				pcall(host.warn, "weapon records not aligned: " .. tostring(err))
			end
		end

		local function held(player: any, itemId: string): number
			local n = (host :: any).projection(player)[itemId]
			return if type(n) == "number" then n else 0
		end

		-- Runs a grant from a world source: what it adds is rolled NEW. Returns the grant's results.
		function store.found(player: any, grant: () -> ...any): ...any
			safeAlign(player)
			finding[player] = true
			local results = table.pack(pcall(grant))
			safeAlign(player)
			finding[player] = nil
			assert(results[1], tostring(results[2]))
			return table.unpack(results, 2, results.n)
		end

		local function boundRecord(player: any, itemId: string, stackId: string): Record?
			local pools = players[player]
			local pool = pools and pools.items[itemId]
			local uid = pool and pool.bound[stackId]
			if pool and uid then
				for _, record in ipairs(pool.held) do
					if record.uid == uid then
						return record
					end
				end
			end
			return nil
		end

		-- Runs a removal towards the stash: the records of what disappeared go along, worst first.
		function store.stashRemoval(player: any, itemId: string, remove: () -> ...any): ...any
			if rowById[itemId] == nil then
				return remove()
			end
			store.align(player)
			local before = held(player, itemId)
			local results = table.pack(pcall(remove))
			local moved = before - held(player, itemId)
			local pools = players[player]
			local pool = pools and pools.items[itemId]
			if pool then
				for _ = 1, moved do
					local record = takeWorst(player, pool)
					if record == nil then
						break
					end
					table.insert(pool.stash, record)
				end
			end
			safeAlign(player) -- the surviving stacks get the records that stayed
			assert(results[1], tostring(results[2]))
			return table.unpack(results, 2, results.n)
		end

		-- The record bound to stackId goes to loose, or to the stash. The binding itself ends in the next align, which
		-- reports the change.
		local function releaseBound(player: any, stackId: string, toStash: boolean?)
			local pools = players[player]
			for _, pool in pairs(if pools then pools.items else {}) do
				local uid = pool.bound[stackId]
				for i, record in ipairs(pool.held) do
					if record.uid == uid then
						table.remove(pool.held, i)
						if toStash then
							table.insert(pool.stash, record)
						else
							toLoose(pools :: PlayerPools, record)
						end
						return
					end
				end
			end
		end

		--[[
			Runs a removal of several worn pieces at once. `remove` returns the stack ids that left; exactly their records
			go to the stash (toStash, in that order: the last one is the newest) or to loose. A stack without a record
			(cap) moves none.
		]]
		function store.releaseWorn(player: any, toStash: boolean, remove: () -> { string })
			safeAlign(player)
			for _, stackId in ipairs(remove()) do
				releaseBound(player, stackId, toStash)
			end
			safeAlign(player)
		end

		--[[
			Runs the removal of one whole stack (the drop of a chosen cell): its own record leaves, not the worst one.
			`remove` returns true first when the stack is gone; only then the record goes to loose. Record errors are only
			reported: the caller must get the result of a finished removal, or the item would be lost.
		]]
		function store.releaseStack(player: any, stackId: string, remove: () -> ...any): ...any
			safeAlign(player)
			local results = table.pack(pcall(remove))
			if results[1] and results[2] == true then
				local ok, err = pcall(releaseBound, player, stackId)
				if not ok and host and host.warn then
					pcall(host.warn, "weapon record not released: " .. tostring(err))
				end
			end
			safeAlign(player)
			assert(results[1], tostring(results[2]))
			return table.unpack(results, 2, results.n)
		end

		-- Runs a grant of up to n units out of the stash: the newest n stashed records lie on top of loose while
		-- it runs; those that did not arrive go back.
		function store.stashGrant(player: any, itemId: string, n: number, grant: () -> ...any): ...any
			if rowById[itemId] == nil then
				return grant()
			end
			store.align(player)
			local pools = poolsOf(player, (host :: any).userId(player))
			local pool = poolOf(pools, itemId)
			local moved: { Record } = {}
			local first = math.max(1, #pool.stash - n + 1)
			while #pool.stash >= first do
				local record = table.remove(pool.stash, first) :: Record
				table.insert(moved, record)
				toLoose(pools, record)
			end
			local results = table.pack(pcall(grant))
			safeAlign(player)
			for _, record in ipairs(moved) do
				local at = table.find(pools.loose, record)
				if at then
					table.remove(pools.loose, at)
					table.insert(pool.stash, record)
				elseif table.find(pool.held, record) then
					announce(player, record)
				end
			end
			assert(results[1], tostring(results[2]))
			return table.unpack(results, 2, results.n)
		end

		-- The record of the last throw, after its spear became a ground bag: it leaves the thrower and belongs to that bag
		-- (GroundBagService:attachRecord). Nil when the spear had none (cap). The hit that follows still wears it.
		function store.takeThrown(player: any): Record?
			local pools, throw = players[player], swung[player]
			if pools == nil or throw == nil or not pull(pools, throw.record) then
				return nil
			end
			safeAlign(player)
			return throw.record
		end

		--[[
			Runs grant() -> (arrived, ...) of one unit whose record lies in a ground bag, for any player. The record lies
			on top of loose while it runs, as in stashGrant, but pushes no other record out. Arrived: the record is the
			player's, and no earlier swing or throw can wear it any more. Not arrived: it is with nobody again and the
			caller keeps it. A raising grant drops it, unless the unit had already taken it.
		]]
		function store.adopt(player: any, record: Record, grant: () -> ...any): ...any
			safeAlign(player)
			local pools = poolsOf(player, (host :: any).userId(player))
			table.insert(pools.loose, record)
			local results = table.pack(pcall(grant))
			safeAlign(player)
			local arrived = results[1] and results[2] == true
			if not results[1] then
				local at = table.find(pools.loose, record)
				if at then
					table.remove(pools.loose, at)
				end
			elseif not arrived then
				pull(pools, record)
				safeAlign(player)
			end
			if arrived or not results[1] then
				for other, throw in pairs(swung) do
					if throw.record == record then
						swung[other] = nil
					end
				end
			end
			if arrived and table.find(poolOf(pools, record.itemId).held, record) then
				announce(player, record)
			end
			assert(results[1], tostring(results[2]))
			return table.unpack(results, 2, results.n)
		end

		-- The newest n stashed units leave the stash without reaching the inventory (they become a ground bag).
		function store.unstash(player: any, itemId: string, n: number)
			local pools = players[player]
			local pool = pools and pools.items[itemId]
			if pools and pool then
				for _ = 1, math.min(n, #pool.stash) do
					toLoose(pools, table.remove(pool.stash) :: Record)
				end
			end
		end

		-- { [itemId] = { { rarity, damageRoll, durability }, ... } } of the stash, oldest first; nil when empty.
		function store.exportStash(player: any): { [string]: { any } }?
			local pools = players[player]
			local out: { [string]: { any } } = {}
			for itemId, pool in pairs(if pools then pools.items else {}) do
				if #pool.stash > 0 then
					local list = {}
					for _, record in ipairs(pool.stash) do
						table.insert(list, {
							rarity = record.rarity,
							damageRoll = record.damageRoll,
							durability = record.condition.durability,
						})
					end
					out[itemId] = list
				end
			end
			return if next(out) then out else nil
		end

		-- A record from an arrived entry, or nil when anything in it is not allowed.
		local function restored(row: any, userId: number, entry: any): Record?
			if type(entry) ~= "table" or rank[entry.rarity] == nil or not isInt(entry.durability) then
				return nil
			end
			local condition = itemRules.newCondition(entry.rarity, row.baseDurability)
			if condition == nil or entry.durability < 0 or entry.durability > condition.maxDurability then
				return nil
			end
			condition.durability = entry.durability
			local record: Record = {
				uid = string.format("wi-%.0f-%s-%.0f", userId, row.id, nextSerial(userId)),
				itemId = row.id,
				rarity = entry.rarity,
				damageRoll = entry.damageRoll,
				condition = condition,
				rev = 1,
				schemaVersion = WeaponInstances.SCHEMA_VERSION,
			}
			return if api.validate(record, getDef(row.id)) then record else nil
		end

		-- Appends arrived entries to the stash, weapons and shields each up to their own limit. Bad entries are dropped:
		-- that unit rolls fresh later.
		function store.importStash(player: any, weapons: any)
			if type(weapons) ~= "table" then
				return
			end
			local pools = poolsOf(player, (host :: any).userId(player))
			local room = {
				[false] = IMPORT_CAP - count(pools, "stash", false),
				[true] = SHIELD_CAP - count(pools, "stash", true),
			}
			for _, row in ipairs(deps.rows) do
				local list = weapons[row.id]
				if type(list) == "table" then
					local shields = isDamageFree(row)
					for _, entry in ipairs(list) do
						if room[shields] <= 0 then
							break
						end
						local record = restored(row, pools.userId, entry)
						if record then
							room[shields] -= 1
							table.insert(poolOf(pools, row.id).stash, record)
						end
					end
				end
			end
		end

		function store.clearStash(player: any)
			local pools = players[player]
			for _, pool in pairs(if pools then pools.items else {}) do
				table.clear(pool.stash)
			end
		end

		local function listOf(player: any, itemId: string, list: string): { Record }
			local pools = players[player]
			local pool = pools and pools.items[itemId]
			return if pool then table.clone((pool :: any)[list]) else {}
		end

		-- The held records in roll order (a new array), empty when there are none.
		function store.recordsFor(player: any, itemId: string): { Record }
			local records = listOf(player, itemId, "held")
			table.sort(records, function(a, b)
				return serialOf(a) < serialOf(b)
			end)
			return records
		end

		function store.stashFor(player: any, itemId: string): { Record }
			return listOf(player, itemId, "stash")
		end

		function store.bestFor(player: any, itemId: string): Record?
			return api.best(store.recordsFor(player, itemId))
		end

		local function entryOf(record: Record): any
			local resolved = api.resolve(record, getDef(record.itemId))
			return {
				rarity = record.rarity,
				durability = record.condition.durability,
				maxDurability = record.condition.maxDurability,
				broken = isBroken(record),
				damage = if resolved then resolved.damage else 0,
			}
		end

		--[[
			Rarity, condition and effective damage (api.resolve) of the HELD records per itemId, best-first (the bestFor order, equals by lower serial).
			Copied plain values: no uid, serial or roll. A list may be shorter than the number of owned units
			(cap), and entry i is not inventory stack i.
		]]
		function store.conditionsFor(player: any): { [string]: { any } }
			local pools = players[player]
			local out: { [string]: { any } } = {}
			for itemId, pool in pairs(if pools then pools.items else {}) do
				if #pool.held > 0 then
					local list = {}
					for _, record in ipairs(bestFirst(pool.held)) do
						table.insert(list, entryOf(record))
					end
					out[itemId] = list
				end
			end
			return out
		end

		-- Rarity, condition and effective damage per stack id (grid and worn), as copied plain values without the uid. A
		-- stack that has no record is missing.
		function store.stacksFor(player: any): { [string]: any }
			local pools = players[player]
			local out: { [string]: any } = {}
			for _, pool in pairs(if pools then pools.items else {}) do
				local byUid: { [string]: Record } = {}
				for _, record in ipairs(pool.held) do
					byUid[record.uid] = record
				end
				for stackId, uid in pairs(pool.bound) do
					local record = byUid[uid]
					if record then
						out[stackId] = entryOf(record)
					end
				end
			end
			return out
		end

		-- The record in use when itemId is in the hand: that of the worn piece stackId, which tells two worn weapons of one
		-- item apart. Without a stackId (displays) that of the first worn one, else the best one of the backpack. Nil for a
		-- piece without a record or one that is not worn: it never borrows another record.
		function store.activeFor(player: any, itemId: string, stackId: string?): Record?
			local ok, pieces = pcall(wornPieces, player)
			for _, piece in ipairs(if ok then pieces else {}) do
				if piece.itemId == itemId and (stackId == nil or piece.instanceId == stackId) then
					return boundRecord(player, itemId, piece.instanceId)
				end
			end
			return if stackId == nil then store.bestFor(player, itemId) else nil
		end

		-- The record a melee swing or a throw uses; remembered, so that the wear of its hit lands on the same weapon. A
		-- thrown one has left the inventory by then: it is the same table in its ground bag (or in loose).
		function store.swing(player: any, itemId: string, stackId: string?): Record?
			local record = store.activeFor(player, itemId, stackId)
			swung[player] = if record then { itemId = itemId, record = record } else nil
			return record
		end

		-- Wears the record; "low" or "broken" when a threshold was just crossed.
		local function wear(record: Record, amount: number): string?
			local before = record.condition.durability
			local condition = itemRules.applyWear(record.condition, amount)
			record.condition = condition
			local after, low = condition.durability, condition.maxDurability * WeaponInstances.LOW_DURABILITY
			if after == 0 and before > 0 then
				return "broken"
			elseif after <= low and before > low then
				return "low"
			end
			return nil
		end

		-- The vendor "combat:hit" context. Returns ("low" | "broken", record) when a threshold was just crossed.
		function store.wearHit(ctx: any): (string?, Record?)
			local swing = if type(ctx) == "table" then swung[ctx.attacker] else nil
			if
				swing == nil
				or (ctx.source ~= "melee" and ctx.source ~= "throw")
				or ctx.weapon ~= swing.itemId
				or not (isFinite(ctx.damage) and ctx.damage > 0)
			then
				return nil, nil
			end
			if ctx.source == "throw" then
				swung[ctx.attacker] = nil -- one throw, one hit: the spear is out of the hand
			end
			local record = swing.record
			local notice = wear(record, itemRules.WEAR.hit)
			return notice, if notice then record else nil
		end

		-- One successful block with the worn shield stackId. A shield without a record (cap) does not wear.
		function store.wearBlock(player: any, itemId: string, stackId: string): string?
			local record = boundRecord(player, itemId, stackId)
			if record == nil then
				return nil
			end
			local notice = wear(record, itemRules.WEAR.blocked)
			if host and host.shieldWorn then
				pcall(host.shieldWorn, player, notice, record)
			end
			return notice
		end

		--[[
			What a repair kit works on: the damaged record with the lowest share of its durability among all weapons in the
			inventory or worn (each is one record, so a broken duplicate that bestFor hides counts too) and the WORN shield.
			A carried shield, the stash and loose records never. Equal shares: weapon before shield, then itemId, then the
			earlier roll. Nil when nothing is damaged.
		]]
		local function repairTarget(player: any): Record?
			local function precedes(a: Record, b: Record): boolean
				local x, y = a.condition, b.condition
				local left, right = x.durability * y.maxDurability, y.durability * x.maxDurability
				if left ~= right then
					return left < right
				end
				local shieldA, shieldB = isShield(a.itemId), isShield(b.itemId)
				if shieldA ~= shieldB then
					return shieldB
				elseif a.itemId ~= b.itemId then
					return a.itemId < b.itemId
				end
				return serialOf(a) < serialOf(b)
			end
			local pools = players[player]
			local pieces = wornPieces(player)
			local target: Record? = nil
			for itemId, pool in pairs(if pools then pools.items else {}) do
				local worn = wornUids(pool, pieces)
				for _, record in ipairs(pool.held) do
					if
						record.condition.durability < record.condition.maxDurability
						and (not isShield(itemId) or worn[record.uid])
						and (target == nil or precedes(record, target))
					then
						target = record
					end
				end
			end
			return target
		end

		--[[
			One repair kit. consume() removes exactly one kit and returns true, or changes nothing; it must not yield.
			The repair is computed on a copy first, so a refusal costs no kit and a paid kit always repairs. Returns the
			record and the restored durability, or nil plus "nothing" (nothing damaged), "not-consumed" or a rule code.
		]]
		function store.repair(player: any, consume: () -> boolean): (Record?, any)
			store.align(player)
			local record = repairTarget(player)
			if record == nil then
				return nil, "nothing"
			end
			local before = record.condition
			local baseValue = rowById[record.itemId].baseValue
			local quote, quoteCode = itemRules.repairQuote(before, "kit", baseValue)
			if quote == nil then
				return nil, quoteCode
			end
			-- Every change bumps rev, so it names the operation; uid plus rev could pass the 64 characters of an op id.
			local op = { id = string.format("repair-%.0f", before.rev), rev = before.rev }
			local repaired, ok, code, effect = itemRules.applyRepair(before, quote, baseValue, op)
			if not ok or code == "replayed" or effect == nil or effect.kits ~= 1 then
				return nil, code or "failed"
			end
			if consume() ~= true then
				return nil, "not-consumed"
			end
			record.condition = repaired
			return record, effect.restored
		end

		-- Whether the record bound to stackId is broken; false without a record. Cheap: asked every tick while blocking.
		function store.isStackBroken(player: any, itemId: string, stackId: string): boolean
			local record = boundRecord(player, itemId, stackId)
			return record ~= nil and record.condition.durability <= 0
		end

		function store.releasePlayer(player: any)
			players[player] = nil
			finding[player] = nil
			swung[player] = nil
		end

		return store
	end

	return api, {}
end

return WeaponInstances
