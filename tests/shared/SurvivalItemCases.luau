--!strict
-- Tests for Layer 5B: strict food/water validation (SurvivorCoreAdapter.toSurvivalItemDefs), the
-- restore deltas (survivalDeltas), the HUD-rounded missing points and the no-effect refusal
-- predicate (wouldHaveEffect). Pure.
-- Subject: { adapter, survival = SurvivalDefs, items = ItemData.Items, recipes = ItemData.Recipes }.
type Case = { name: string, run: (any) -> () }

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = deepCopy(v)
	end
	return out
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function rejectReason(ctx: any, defs: any): string
	local out, rejected = ctx.adapter.toSurvivalItemDefs(defs, ctx.items)
	assert(#rejected >= 1, "expected a rejection")
	assert(next(out) == nil, "a rejected def must not be emitted")
	return rejected[1].reason
end

local FULL = { Hunger = 100, Thirst = 100 }

local cases: { Case } = {
	{
		name = "SV Eldoria SurvivalDefs pass strict validation and the input is not mutated",
		run = function(ctx)
			local before = deepCopy(ctx.survival.Defs)
			local out, rejected = ctx.adapter.toSurvivalItemDefs(ctx.survival.Defs, ctx.items)
			assert(#rejected == 0, "rejected: " .. tostring(rejected[1] and rejected[1].reason))
			assert(deepEqual(ctx.survival.Defs, before), "input mutated")
			local n = 0
			for itemId, def in pairs(out) do
				n += 1
				local item = ctx.items[itemId]
				assert(item and item.Type == "Consumable", itemId .. " must be a Consumable")
				assert(item.HealAmount == 1, itemId .. " placeholder heals 1")
				assert(ctx.recipes[itemId] == nil, itemId .. " must have no recipe")
				assert(type(def.hunger) == "number" and type(def.thirst) == "number", "both fields filled")
				assert(def.hunger > 0 or def.thirst > 0, "some effect")
				assert(def ~= ctx.survival.Defs[itemId], "fresh copy")
			end
			assert(n >= 2 and n <= 4, "two to four placeholder items, got " .. n)
			assert(deepEqual(out.WaterFlask, { hunger = 0, thirst = 35 }), "omitted field is 0")
		end,
	},
	{
		name = "SV toSurvivalItemDefs rejects invalid tables, items, fields and amounts",
		run = function(ctx)
			assert(rejectReason(ctx, nil) == "defs-not-a-map", "nil")
			assert(rejectReason(ctx, {}) == "defs-not-a-map", "empty")
			assert(rejectReason(ctx, { { thirst = 5 } }) == "defs-not-a-map", "list")
			assert(rejectReason(ctx, { Nope = { thirst = 5 } }) == "unknown-item", "unknown item")
			assert(rejectReason(ctx, { Wood = { hunger = 5 } }) == "not-a-consumable", "material")
			assert(rejectReason(ctx, { OldSword = { hunger = 5 } }) == "not-a-consumable", "tool")
			assert(rejectReason(ctx, { ["bad id!"] = { hunger = 5 } }) == "invalid-id", "id")
			assert(rejectReason(ctx, { Bread = 5 }) == "not-a-table", "def not a table")
			assert(rejectReason(ctx, { Bread = { hunger = 5, mana = 3 } }) == "unknown-field:mana", "field")
			assert(rejectReason(ctx, { Bread = { Hunger = 5 } }) == "unknown-field:Hunger", "case")
			assert(rejectReason(ctx, { Bread = { hunger = 0 } }) == "no-effect", "zero")
			assert(rejectReason(ctx, { Bread = {} }) == "no-effect", "no fields")
			assert(rejectReason(ctx, { Bread = { hunger = -1 } }) == "invalid-amount:hunger", "negative")
			assert(rejectReason(ctx, { Bread = { hunger = 101 } }) == "invalid-amount:hunger", "above 100")
			assert(rejectReason(ctx, { Bread = { thirst = 0 / 0 } }) == "invalid-amount:thirst", "NaN")
			assert(rejectReason(ctx, { Bread = { thirst = math.huge } }) == "invalid-amount:thirst", "inf")
			assert(rejectReason(ctx, { Bread = { thirst = "5" } }) == "invalid-amount:thirst", "string")
			local out, rejected =
				ctx.adapter.toSurvivalItemDefs({ Bread = { hunger = 100, thirst = 0 } }, ctx.items)
			assert(#rejected == 0 and out.Bread.hunger == 100, "boundary 100 and 0 accepted")
		end,
	},
	{
		name = "SV toSurvivalItemDefs rejects case-insensitive duplicate ids",
		run = function(ctx)
			local items = deepCopy(ctx.items)
			items.bread = deepCopy(items.Bread)
			local _, rejected =
				ctx.adapter.toSurvivalItemDefs({ Bread = { hunger = 5 }, bread = { hunger = 5 } }, items)
			assert(#rejected == 1 and rejected[1].reason == "duplicate-item", "duplicate")
		end,
	},
	{
		name = "SV survivalDeltas keeps only finite deltas > 0 for Hunger/Thirst",
		run = function(ctx)
			local A = ctx.adapter
			assert(deepEqual(A.survivalDeltas(30, 0), { { name = "Hunger", delta = 30 } }), "zero skipped")
			assert(deepEqual(A.survivalDeltas(0, 35), { { name = "Thirst", delta = 35 } }), "thirst")
			assert(
				deepEqual(
					A.survivalDeltas(10, 5),
					{ { name = "Hunger", delta = 10 }, { name = "Thirst", delta = 5 } }
				),
				"both"
			)
			assert(#A.survivalDeltas(-5, 0 / 0) == 0, "negative and NaN")
			assert(#A.survivalDeltas(math.huge, "5") == 0, "inf and string")
			assert(#A.survivalDeltas(nil, nil) == 0, "nil")
		end,
	},
	{
		name = "SV survivalMissingPoints follows the HUD rounding; invalid counts as full",
		run = function(ctx)
			local m = ctx.adapter.survivalMissingPoints
			assert(m(100) == 0, "full")
			assert(m(99.6) == 0, "99.6 shows 100%")
			assert(m(99.4) == 1, "99.4 shows 99%")
			assert(m(99) == 1, "99")
			assert(m(0) == 100, "empty")
			assert(m(-3) == 100, "clamped low")
			assert(m(150) == 0, "clamped high")
			assert(m(nil) == 0 and m(0 / 0) == 0 and m("50") == 0 and m(math.huge) == 0, "invalid = full")
		end,
	},
	{
		name = "SV wouldHaveEffect: one whole missing point on a restored stat, HealAmount 1 never counts",
		run = function(ctx)
			local A = ctx.adapter
			local items = ctx.items
			local water = { hunger = 0, thirst = 35 }
			local bread = { hunger = 30, thirst = 0 }
			-- Full or nearly full (drain right after spawn): refused, even with missing health.
			assert(not A.wouldHaveEffect(items.WaterFlask, water, FULL, 10, 100), "full refused")
			assert(
				not A.wouldHaveEffect(items.WaterFlask, water, { Hunger = 100, Thirst = 99.9 }, 10, 100),
				"0.1 missing refused"
			)
			assert(
				not A.wouldHaveEffect(items.WaterFlask, water, { Hunger = 100, Thirst = 99.6 }, 100, 100),
				"rounds to 100"
			)
			assert(
				A.wouldHaveEffect(items.WaterFlask, water, { Hunger = 100, Thirst = 99.4 }, 100, 100),
				"99.4"
			)
			-- Only the stats the item restores count.
			assert(
				not A.wouldHaveEffect(items.WaterFlask, water, { Hunger = 10, Thirst = 100 }, 100, 100),
				"water does not feed"
			)
			assert(
				A.wouldHaveEffect(items.Bread, bread, { Hunger = 10, Thirst = 100 }, 100, 100),
				"bread feeds"
			)
			assert(
				A.wouldHaveEffect(
					items.Wildberries,
					{ hunger = 10, thirst = 5 },
					{ Hunger = 100, Thirst = 50 },
					100,
					100
				),
				"either stat"
			)
			-- Missing, NaN or non-number attributes count as full.
			assert(not A.wouldHaveEffect(items.Bread, bread, {}, 100, 100), "missing attribute")
			assert(not A.wouldHaveEffect(items.Bread, bread, { Hunger = 0 / 0 }, 100, 100), "NaN")
			assert(not A.wouldHaveEffect(items.Bread, bread, { Hunger = "10" }, 100, 100), "string")
			assert(not A.wouldHaveEffect(items.Bread, bread, nil, 100, 100), "no stats table")
			-- A survival item with a real heal counts when a whole health point is missing.
			local stew = { Type = "Consumable", HealAmount = 20 }
			assert(A.wouldHaveEffect(stew, bread, FULL, 50, 100), "real heal")
			assert(not A.wouldHaveEffect(stew, bread, FULL, 99.5, 100), "less than a point of health")
			assert(not A.wouldHaveEffect(stew, bread, FULL, 0, 100), "dead")
			assert(not A.wouldHaveEffect(stew, bread, FULL, 0 / 0, 100), "NaN health")
			-- Pure healing consumables keep their existing behaviour (always usable while alive).
			assert(A.wouldHaveEffect(items.HealingSalve, nil, FULL, 100, 100), "salve unchanged")
			assert(A.wouldHaveEffect(items.MoonSalve, nil, {}, 1, 100), "moon salve unchanged")
			-- Non-consumables never.
			assert(not A.wouldHaveEffect(items.Wood, nil, FULL, 10, 100), "material")
			assert(not A.wouldHaveEffect(items.OldSword, bread, FULL, 10, 100), "tool")
			assert(not A.wouldHaveEffect(nil, bread, FULL, 10, 100), "nil item")
			assert(not A.wouldHaveEffect(items.Bread, "bread", { Hunger = 0 }, 10, 100), "bad def")
		end,
	},
	{
		name = "SV a refused use removes nothing, restores nothing and counts no use",
		run = function(ctx)
			local A = ctx.adapter
			local defs = A.toSurvivalItemDefs(ctx.survival.Defs, ctx.items)
			-- Mirrors the server order: refusal check, then removal, then itemUsed, then effects.
			local function use(itemId: string, stats: any): { string }
				local log = {}
				local def = defs[itemId]
				if not A.wouldHaveEffect(ctx.items[itemId], def, stats, 100, 100) then
					return log
				end
				table.insert(log, "remove")
				table.insert(log, "used")
				for _, entry in ipairs(A.survivalDeltas(def.hunger, def.thirst)) do
					table.insert(log, "restore:" .. entry.name)
				end
				return log
			end
			for itemId in pairs(defs) do
				assert(#use(itemId, FULL) == 0, itemId .. " at full must remove nothing")
				assert(#use(itemId, {}) == 0, itemId .. " without attributes must remove nothing")
			end
			assert(
				deepEqual(
					use("WaterFlask", { Hunger = 100, Thirst = 40 }),
					{ "remove", "used", "restore:Thirst" }
				),
				"effective use"
			)
		end,
	},
}

return cases
