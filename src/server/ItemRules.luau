--!strict
-- Pure, server-side item rules slice 1: rarity, wear/repair and charged enchantments.
-- No Instances, DataStore, remotes, MarketplaceService or UI; no requires (standalone, like PolicyGate).
-- Lives under src/server so drop weights never replicate to clients (ADR-0006).
-- ItemRules owns NO identity: it defines a `Condition` record that a caller stores per owned item
-- (PROPOSED v2 `Instance.gear`; not wired). Every number here is a balancing hypothesis.
--
-- Contract for every mutator: returns (Condition, ok, code?, effect?), NEVER mutates its input and
-- returns the input unchanged on failure. Each accepted state change bumps `rev` by exactly 1.
-- Op-based mutators (repair, enchant, spend charge, recharge) take op = { id, rev } and are idempotent:
--   step 0  argument validation: "invalid-state", "invalid-op", then argument codes
--   step 1  same kind+id already stored -> ok=true, code "replayed", effect all zeros
--   step 2  same id stored under another kind -> "op-id-conflict"
--   step 3  op.rev ~= c.rev -> "stale-revision" (an evicted opId replays with an old rev and is rejected)
--   step 4  operation-specific rejections, then apply, rev += 1, push "kind:id", trim to OPS_CAP
-- applyWear takes no op id (server-internal per hit) but bumps rev on change: callers must re-read rev
-- after wear before issuing a repair/recharge op.
export type EnchantState = { element: string, charges: number, maxCharges: number }
export type Condition = {
	rarity: string,
	durability: number,
	maxDurability: number,
	enchant: EnchantState?,
	rev: number,
	ops: { string },
}
export type Op = { id: string, rev: number }
export type Quote = { method: string, rev: number, restores: number, gold: number, kits: number }
export type Rarity = {
	name: string,
	dropWeight: number,
	statMult: number,
	durabilityMult: number,
	valueMult: number,
	maxCharges: number,
}

local ItemRules = {}

ItemRules.Rarities = {
	{ name = "Common", dropWeight = 60, statMult = 1.0, durabilityMult = 1.0, valueMult = 1, maxCharges = 0 },
	{
		name = "Uncommon",
		dropWeight = 25,
		statMult = 1.15,
		durabilityMult = 1.3,
		valueMult = 2,
		maxCharges = 6,
	},
	{ name = "Rare", dropWeight = 11, statMult = 1.35, durabilityMult = 1.7, valueMult = 5, maxCharges = 10 },
	{
		name = "Epic",
		dropWeight = 3.5,
		statMult = 1.6,
		durabilityMult = 2.2,
		valueMult = 12,
		maxCharges = 15,
	},
	{
		name = "Legendary",
		dropWeight = 0.5,
		statMult = 2.0,
		durabilityMult = 3.0,
		valueMult = 30,
		maxCharges = 20,
	},
} :: { Rarity }

ItemRules.ELEMENTS = { "Fire", "Frost", "Storm", "Venom", "Holy", "Shadow" }
ItemRules.WEAR = { hit = 1, blocked = 2, harvest = 1, struck = 1 }
ItemRules.MAX_WEAR = 100
ItemRules.BROKEN_STAT_MULT = 0.5
ItemRules.REPAIR_COST_FRAC = 0.5
ItemRules.OPS_CAP = 16
ItemRules.MAX_ID_LENGTH = 64

local OPS_CAP = ItemRules.OPS_CAP
local MAX_BASE = 1000000
local MAX_VALUE = 1000000000

local function isInt(x: any): boolean
	-- NaN and +-inf fail `x % 1 == 0`.
	return type(x) == "number" and x % 1 == 0 and x > -9007199254740992 and x < 9007199254740992
end

local function isFiniteNumber(x: any): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

function ItemRules.rarity(name: any): Rarity?
	for _, entry in ipairs(ItemRules.Rarities) do
		if entry.name == name then
			return entry
		end
	end
	return nil
end

local function isElement(e: any): boolean
	for _, name in ipairs(ItemRules.ELEMENTS) do
		if name == e then
			return true
		end
	end
	return false
end

function ItemRules.rollRarity(u: any, weights: any?): string
	local list: { number } = {}
	local valid = false
	if type(weights) == "table" then
		local w = weights :: { any }
		valid = #w == #ItemRules.Rarities
		local sum = 0
		if valid then
			for i = 1, #ItemRules.Rarities do
				local v = w[i]
				if not isFiniteNumber(v) or v < 0 then
					valid = false
					break
				end
				sum += v
				list[i] = v
			end
		end
		valid = valid and sum > 0
	end
	if not valid then
		list = {}
		for i, entry in ipairs(ItemRules.Rarities) do
			list[i] = entry.dropWeight
		end
	end
	-- Anything that is not a number in [0, 1) falls to the lowest tier (never clamp upward).
	if type(u) ~= "number" or u ~= u or u < 0 or u >= 1 then
		return "Common"
	end
	local total = 0
	for _, v in ipairs(list) do
		total += v
	end
	local cumulative = 0
	for i, entry in ipairs(ItemRules.Rarities) do
		cumulative += list[i]
		if u * total < cumulative then
			return entry.name
		end
	end
	return "Common"
end

local function rarityOrCommon(name: any): Rarity
	return ItemRules.rarity(name) or ItemRules.Rarities[1]
end

function ItemRules.scaledStat(base: any, rarity: any): number
	if not isFiniteNumber(base) or base <= 0 then
		return 0
	end
	local b = math.min(base :: number, MAX_BASE)
	return math.floor(b * rarityOrCommon(rarity).statMult + 0.5)
end

function ItemRules.maxDurability(base: any, rarity: any): number
	local b = 0
	if isFiniteNumber(base) and base > 0 then
		b = math.min(base :: number, MAX_BASE)
	end
	return math.max(1, math.floor(b * rarityOrCommon(rarity).durabilityMult + 0.5))
end

function ItemRules.newCondition(rarity: any, baseDurability: any): (Condition?, string?)
	if ItemRules.rarity(rarity) == nil then
		return nil, "unknown-rarity"
	end
	if not isFiniteNumber(baseDurability) or baseDurability < 1 then
		return nil, "invalid-durability"
	end
	local max = ItemRules.maxDurability(baseDurability, rarity)
	return {
		rarity = rarity :: string,
		durability = max,
		maxDurability = max,
		enchant = nil,
		rev = 0,
		ops = {},
	},
		nil
end

function ItemRules.validate(c: any): (boolean, { string })
	local errors: { string } = {}
	if type(c) ~= "table" then
		return false, { "condition is not a table" }
	end
	local t = c :: { [string]: any }
	local rar = ItemRules.rarity(t.rarity)
	if rar == nil then
		table.insert(errors, "unknown rarity")
	end
	if not isInt(t.maxDurability) or t.maxDurability < 1 then
		table.insert(errors, "maxDurability must be an integer >= 1")
	end
	if not isInt(t.durability) or t.durability < 0 then
		table.insert(errors, "durability must be an integer >= 0")
	elseif isInt(t.maxDurability) and t.durability > t.maxDurability then
		table.insert(errors, "durability exceeds maxDurability")
	end
	if not isInt(t.rev) or t.rev < 0 then
		table.insert(errors, "rev must be an integer >= 0")
	end
	if type(t.ops) ~= "table" then
		table.insert(errors, "ops must be a table")
	else
		local ops = t.ops :: { any }
		if #ops > OPS_CAP then
			table.insert(errors, "ops exceeds cap")
		end
		for _, entry in ipairs(ops) do
			if type(entry) ~= "string" then
				table.insert(errors, "ops entry is not a string")
				break
			end
		end
	end
	if t.enchant ~= nil then
		local e = t.enchant
		if type(e) ~= "table" then
			table.insert(errors, "enchant is not a table")
		else
			local et = e :: { [string]: any }
			if not isElement(et.element) then
				table.insert(errors, "unknown enchant element")
			end
			if
				not isInt(et.maxCharges)
				or et.maxCharges < 1
				or (rar ~= nil and et.maxCharges > rar.maxCharges)
			then
				table.insert(errors, "enchant maxCharges out of range for rarity")
			end
			if
				not isInt(et.charges)
				or et.charges < 0
				or (isInt(et.maxCharges) and et.charges > et.maxCharges)
			then
				table.insert(errors, "enchant charges out of range")
			end
		end
	end
	return #errors == 0, errors
end

local function isBroken(c: Condition): boolean
	return c.durability <= 0
end

function ItemRules.isBroken(c: any): boolean
	local ok = ItemRules.validate(c)
	return ok and isBroken(c :: Condition)
end

function ItemRules.effectiveStatMult(c: any): number
	-- Fail closed: an invalid record gets the broken multiplier.
	if not ItemRules.validate(c) or isBroken(c :: Condition) then
		return ItemRules.BROKEN_STAT_MULT
	end
	return 1
end

function ItemRules.value(baseValue: any, c: any): (number?, string?)
	if not ItemRules.validate(c) then
		return nil, "invalid-state"
	end
	if not isInt(baseValue) or baseValue < 0 or baseValue > MAX_VALUE then
		return nil, "invalid-value"
	end
	local cond = c :: Condition
	local v = rarityOrCommon(cond.rarity).valueMult
	return (baseValue * v * (cond.maxDurability + cond.durability)) // (2 * cond.maxDurability), nil
end

local function copyCondition(c: Condition): Condition
	local ops: { string } = table.clone(c.ops)
	local enchant: EnchantState? = nil
	if c.enchant then
		enchant = {
			element = c.enchant.element,
			charges = c.enchant.charges,
			maxCharges = c.enchant.maxCharges,
		}
	end
	return {
		rarity = c.rarity,
		durability = c.durability,
		maxDurability = c.maxDurability,
		enchant = enchant,
		rev = c.rev,
		ops = ops,
	}
end

local function fail(c: Condition, code: string): (Condition, boolean, string?, { [string]: number }?)
	return c, false, code, nil
end

local function validOp(op: any): boolean
	if type(op) ~= "table" then
		return false
	end
	local o = op :: { [string]: any }
	return type(o.id) == "string"
		and #o.id >= 1
		and #o.id <= ItemRules.MAX_ID_LENGTH
		and isInt(o.rev)
		and o.rev >= 0
end

-- Steps 1-3. Returns (done, state, ok, code, effect); done=false means proceed to step 4.
local function checkOp(
	c: Condition,
	kind: string,
	op: Op,
	zeros: { [string]: number }
): (boolean, Condition, boolean, string?, { [string]: number }?)
	local wanted = kind .. ":" .. op.id
	local conflict = false
	for _, entry in ipairs(c.ops) do
		if entry == wanted then
			return true, c, true, "replayed", zeros
		end
		local otherKind, otherId = string.match(entry, "^([^:]+):(.*)$")
		if otherId == op.id and otherKind ~= kind then
			conflict = true
		end
	end
	if conflict then
		return true, c, false, "op-id-conflict", nil
	end
	if op.rev ~= c.rev then
		return true, c, false, "stale-revision", nil
	end
	return false, c, false, nil, nil
end

-- Step 4 bookkeeping on a fresh copy: bump rev, record op, trim to cap.
local function commit(c: Condition, kind: string, op: Op): Condition
	local n = copyCondition(c)
	n.rev += 1
	table.insert(n.ops, kind .. ":" .. op.id)
	while #n.ops > OPS_CAP do
		table.remove(n.ops, 1)
	end
	return n
end

function ItemRules.applyWear(c: any, amount: any): (Condition, boolean, string?, { [string]: number }?)
	if not ItemRules.validate(c) then
		return c, false, "invalid-state", nil
	end
	local cond = c :: Condition
	if not isFiniteNumber(amount) or math.floor(amount :: number) < 1 then
		return fail(cond, "invalid-amount")
	end
	if cond.durability <= 0 then
		return cond, true, "already-broken", { worn = 0, broke = 0 }
	end
	local want = math.min(math.floor(amount :: number), ItemRules.MAX_WEAR)
	local worn = math.min(want, cond.durability)
	local n = copyCondition(cond)
	n.durability -= worn
	n.rev += 1
	return n, true, nil, { worn = worn, broke = if n.durability == 0 then 1 else 0 }
end

function ItemRules.repairQuote(c: any, method: any, baseValue: any): (Quote?, string?)
	if not ItemRules.validate(c) then
		return nil, "invalid-state"
	end
	if method ~= "gold" and method ~= "kit" then
		return nil, "invalid-method"
	end
	if not isInt(baseValue) or baseValue < 0 or baseValue > MAX_VALUE then
		return nil, "invalid-value"
	end
	local cond = c :: Condition
	local missing = cond.maxDurability - cond.durability
	if missing <= 0 then
		return nil, "not-damaged"
	end
	if method == "gold" then
		local numerator = baseValue * rarityOrCommon(cond.rarity).valueMult * missing
		local denominator = 2 * cond.maxDurability
		return {
			method = "gold",
			rev = cond.rev,
			restores = missing,
			gold = math.max(1, (numerator + denominator - 1) // denominator),
			kits = 0,
		},
			nil
	end
	return {
		method = "kit",
		rev = cond.rev,
		restores = math.min(missing, math.ceil(cond.maxDurability / 2)),
		gold = 0,
		kits = 1,
	},
		nil
end

local function validQuote(q: any): boolean
	if type(q) ~= "table" then
		return false
	end
	local t = q :: { [string]: any }
	return (t.method == "gold" or t.method == "kit")
		and isInt(t.rev)
		and isInt(t.restores)
		and isInt(t.gold)
		and isInt(t.kits)
		and t.restores >= 0
		and t.gold >= 0
		and t.kits >= 0
end

function ItemRules.applyRepair(
	c: any,
	quote: any,
	baseValue: any,
	op: any
): (Condition, boolean, string?, { [string]: number }?)
	if not ItemRules.validate(c) then
		return c, false, "invalid-state", nil
	end
	local cond = c :: Condition
	if not validOp(op) then
		return fail(cond, "invalid-op")
	end
	if not isInt(baseValue) or baseValue < 0 or baseValue > MAX_VALUE then
		return fail(cond, "invalid-value")
	end
	if not validQuote(quote) then
		return fail(cond, "invalid-quote")
	end
	local o = op :: Op
	local q = quote :: Quote
	local done, same, dok, dcode, deffect = checkOp(cond, "repair", o, { restored = 0, gold = 0, kits = 0 })
	if done then
		return same, dok, dcode, deffect
	end
	local fresh, code = ItemRules.repairQuote(cond, q.method, baseValue)
	if fresh == nil then
		return fail(cond, code or "not-damaged")
	end
	if fresh.rev ~= q.rev or fresh.restores ~= q.restores or fresh.gold ~= q.gold or fresh.kits ~= q.kits then
		return fail(cond, "stale-quote")
	end
	local n = commit(cond, "repair", o)
	n.durability = math.min(n.maxDurability, n.durability + fresh.restores)
	return n, true, nil, { restored = fresh.restores, gold = fresh.gold, kits = fresh.kits }
end

function ItemRules.enchant(
	c: any,
	element: any,
	charges: any,
	op: any
): (Condition, boolean, string?, { [string]: number }?)
	if not ItemRules.validate(c) then
		return c, false, "invalid-state", nil
	end
	local cond = c :: Condition
	if not validOp(op) then
		return fail(cond, "invalid-op")
	end
	if not isElement(element) then
		return fail(cond, "invalid-element")
	end
	if not isInt(charges) then
		return fail(cond, "invalid-charges")
	end
	local o = op :: Op
	local done, same, dok, dcode, deffect = checkOp(cond, "enchant", o, { charges = 0 })
	if done then
		return same, dok, dcode, deffect
	end
	local rar = rarityOrCommon(cond.rarity)
	if rar.maxCharges < 1 then
		return fail(cond, "rarity-cannot-enchant")
	end
	if cond.enchant ~= nil then
		return fail(cond, "already-enchanted")
	end
	if (charges :: number) < 1 or (charges :: number) > rar.maxCharges then
		return fail(cond, "invalid-charges")
	end
	local n = commit(cond, "enchant", o)
	n.enchant = { element = element :: string, charges = charges :: number, maxCharges = rar.maxCharges }
	return n, true, nil, { charges = charges :: number }
end

-- Spent at an accepted activation and never refunded (ADR-0009): there is deliberately no refund API.
function ItemRules.spendCharge(c: any, op: any): (Condition, boolean, string?, { [string]: number }?)
	if not ItemRules.validate(c) then
		return c, false, "invalid-state", nil
	end
	local cond = c :: Condition
	if not validOp(op) then
		return fail(cond, "invalid-op")
	end
	local o = op :: Op
	local done, same, dok, dcode, deffect = checkOp(cond, "spend", o, { spent = 0 })
	if done then
		return same, dok, dcode, deffect
	end
	if cond.enchant == nil then
		return fail(cond, "no-enchant")
	end
	if cond.enchant.charges < 1 then
		return fail(cond, "no-charges")
	end
	if isBroken(cond) then
		return fail(cond, "broken")
	end
	local n = commit(cond, "spend", o)
	if n.enchant then
		n.enchant.charges -= 1
	end
	return n, true, nil, { spent = 1 }
end

function ItemRules.recharge(
	c: any,
	gemElement: any,
	gemCharges: any,
	op: any
): (Condition, boolean, string?, { [string]: number }?)
	if not ItemRules.validate(c) then
		return c, false, "invalid-state", nil
	end
	local cond = c :: Condition
	if not validOp(op) then
		return fail(cond, "invalid-op")
	end
	if not isElement(gemElement) then
		return fail(cond, "invalid-element")
	end
	if not isInt(gemCharges) or gemCharges < 1 then
		return fail(cond, "invalid-charges")
	end
	local o = op :: Op
	local done, same, dok, dcode, deffect = checkOp(cond, "recharge", o, { restored = 0, gemsConsumed = 0 })
	if done then
		return same, dok, dcode, deffect
	end
	local e = cond.enchant
	if e == nil then
		return fail(cond, "no-enchant")
	end
	if e.element ~= gemElement then
		return fail(cond, "element-mismatch")
	end
	if e.charges >= e.maxCharges then
		return fail(cond, "already-full")
	end
	-- The whole gem is consumed even when only part of it fits.
	local restored = math.min(gemCharges :: number, e.maxCharges - e.charges)
	local n = commit(cond, "recharge", o)
	if n.enchant then
		n.enchant.charges += restored
	end
	return n, true, nil, { restored = restored, gemsConsumed = 1 }
end

return ItemRules
