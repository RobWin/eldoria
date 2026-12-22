--!strict
--[[
	Weapon instances, SESSION ONLY: rolled rarity, damage and condition for the WeaponDefs rows. Pure and server-only
	(ADR-0006: weights and the salt never replicate). No Roblox globals, no requires: ItemRules and the rows are
	injected. No persistence, no wear events, no UI. docs/WEAPON-ITEMS.md "Instances (session only)".

	Determinism rule: a record depends ONLY on (salt, userId, itemId, k), and the records of an item are exactly
	k = 1..n. When the owned count drops the HIGHEST k goes first; when it rises again the same record comes back, so
	drop/retake, death and respawn cannot reroll. Consequences: which physical unit left is not tracked, and two pickups
	that land on the same k in one session have the same roll. A recreated record is fresh: once something mutates
	records (wear, repair), this rule would reset that state, so the instance carrier must come first.

	Generator: 32-bit murmur3-style mixing on (salt, userId, itemId bytes, k, stream). bit32 is part of the Luau standard
	library (Lune and Roblox); products are split into 16-bit halves so they stay exact below 2^53. It is a game roll,
	not cryptography. Changing it changes every roll (golden test).

	Damage: damageRoll is an integer in [round(0.85 D), round(1.15 D)], D = the definition Damage. This is an INTERIM
	range for the fixed 0.6 s cooldown; the rows' damageMin/damageMax (design ranges for per-class cooldowns) are not
	used until those cooldowns apply. Rarity and wear are applied in resolve(), never stored in the roll.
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
type Pool = { count: number, records: { Record } }
type PlayerPools = { userId: number, items: { [string]: Pool } }

local WeaponInstances = {}

-- Fixed, so that the same held weapon rolls the same in every place (hub and realm are different servers).
-- Server-only, but readable by anyone with the source: acceptable while nothing is saved or traded.
WeaponInstances.SALT = 0x1D07A6E5C3B2

-- Common, Uncommon, Rare, Epic, Legendary (ItemRules order). Legendary comes from named definitions only.
WeaponInstances.ORDINARY_RARITY_WEIGHTS = { 60, 25, 11, 3.5, 0 }
WeaponInstances.SCHEMA_VERSION = 1
WeaponInstances.MAX_RECORDS_PER_PLAYER = 64

local CAP = WeaponInstances.MAX_RECORDS_PER_PLAYER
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
	deps = { itemRules = ItemRules, rows = WeaponDefs.rows, weights? (default ORDINARY_RARITY_WEIGHTS) }.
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

	-- `def` (optional) supplies the damage base; without it the row damage is used (ItemData copies it).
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
			local low, high = WeaponInstances.rollRange(if def ~= nil then def.Damage else row.damage)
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

	-- The record of unit k; nil plus a reason when the inputs or the definition are unusable.
	function api.deriveRecord(row: any, def: any, salt: number, userId: number, k: number): (Record?, string?)
		if type(row) ~= "table" or rowById[row.id] ~= row or type(def) ~= "table" then
			return nil, "unknown-definition"
		end
		if not isInt(salt) or not isInt(userId) or not isInt(k) or k < 1 then
			return nil, "invalid-input"
		end
		local low, high = WeaponInstances.rollRange(def.Damage)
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
		local scaled = itemRules.scaledStat(record.damageRoll, record.rarity)
		return {
			damage = math.max(1, math.floor(scaled * itemRules.effectiveStatMult(condition) + 0.5)),
			rarity = record.rarity,
			durability = condition.durability,
			maxDurability = condition.maxDurability,
			broken = itemRules.isBroken(condition),
		}
	end

	-- `records` is a k-ordered array: higher rarity, then higher damageRoll, then the lower k (first one wins).
	function api.best(records: { Record }): Record?
		local best: Record? = nil
		for _, record in ipairs(records) do
			if best == nil then
				best = record
			else
				local a, b = rank[record.rarity] or 0, rank[best.rarity] or 0
				if a > b or (a == b and record.damageRoll > best.damageRoll) then
					best = record
				end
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
		local low, high = WeaponInstances.rollRange(def.Damage)
		return {
			uid = record.uid,
			itemId = record.itemId,
			name = def.Name,
			rarity = resolved.rarity,
			weaponType = row.weaponType,
			hands = row.hands,
			damage = resolved.damage,
			damageRoll = record.damageRoll,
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

	--[[
		Per-session store. getDef(itemId) -> the ItemData definition. `player` is only a table key.
		At most CAP records per player: units are ranked by (itemId, k) and the ones beyond the cap have no record
		(definition damage), so the result depends on the owned counts and not on the order of the calls.
	]]
	function api.newStore(salt: number, getDef: (itemId: string) -> any): any
		assert(isInt(salt), "WeaponInstances: the salt must be an integer")
		local players: { [any]: PlayerPools } = {}
		local store = {}

		local function fill(pools: PlayerPools, itemId: string, wanted: number)
			local pool = pools.items[itemId]
			local records = pool.records
			for k = #records, wanted + 1, -1 do
				records[k] = nil
			end
			for k = #records + 1, wanted do
				local record = api.deriveRecord(rowById[itemId], getDef(itemId), salt, pools.userId, k)
				if record == nil then
					break
				end
				records[k] = record
			end
		end

		-- Makes the records of itemId match ownedCount. Ids outside the rows are ignored (legacy tools).
		function store.ensureForOwned(player: any, userId: number, itemId: string, ownedCount: any)
			if rowById[itemId] == nil or not isInt(userId) then
				return
			end
			local count = if isFinite(ownedCount) then math.clamp(math.floor(ownedCount), 0, CAP) else 0
			local pools = players[player]
			if pools == nil then
				if count == 0 then
					return
				end
				pools = { userId = userId, items = {} }
				players[player] = pools
			end
			local pool = pools.items[itemId]
			if (if pool then pool.count else 0) == count then
				return
			end
			if count == 0 then
				pools.items[itemId] = nil
			elseif pool then
				pool.count = count
			else
				pools.items[itemId] = { count = count, records = {} }
			end

			local ids: { string } = {}
			for id in pairs(pools.items) do
				table.insert(ids, id)
			end
			table.sort(ids)
			local left = CAP
			for _, id in ipairs(ids) do
				local wanted = math.min(pools.items[id].count, left)
				left -= wanted
				fill(pools, id, wanted)
			end
		end

		-- Every row at once from an { [itemId] = count } projection (missing = 0).
		function store.ensureOwned(player: any, userId: number, counts: { [string]: number })
			for _, row in ipairs(deps.rows) do
				store.ensureForOwned(player, userId, row.id, counts[row.id] or 0)
			end
		end

		-- The k-ordered records (a new array), empty when there are none.
		function store.recordsFor(player: any, itemId: string): { Record }
			local pools = players[player]
			local pool = pools and pools.items[itemId]
			return if pool then table.clone(pool.records) else {}
		end

		function store.bestFor(player: any, itemId: string): Record?
			return api.best(store.recordsFor(player, itemId))
		end

		function store.releasePlayer(player: any)
			players[player] = nil
		end

		return store
	end

	return api, {}
end

return WeaponInstances
