--!strict
-- Tests for Layer 3c: strict achievement validation (SurvivorCoreAdapter.counterVocabulary /
-- toAchievementDefs) and the AchievementDefs panel view model. Pure.
-- Subject: { adapter, defs = AchievementDefs, items = ItemData.Items, recipes = ItemData.Recipes }.
type Case = { name: string, run: (any) -> () }

local function vocabOf(ctx: any): { [string]: boolean }
	return ctx.adapter.counterVocabulary(ctx.items, ctx.recipes, ctx.adapter.ENEMY_TEMPLATES)
end

local function valid(): { [string]: any }
	return { key = "k1", name = "Name", description = "Desc", counter = "kills_total", threshold = 3 }
end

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

local function rejectReason(ctx: any, def: any): string?
	local defs, rejected = ctx.adapter.toAchievementDefs({ def }, vocabOf(ctx))
	if #rejected == 0 then
		assert(#defs == 1, "accepted def missing")
		return nil
	end
	assert(#defs == 0, "rejected def must not be returned")
	return rejected[1].reason
end

local cases: { Case } = {
	{
		name = "AC counter vocabulary holds exactly the counters Eldoria produces",
		run = function(ctx)
			local vocab = vocabOf(ctx)
			for _, id in ipairs({ "kills_total", "crafts_total", "gathers_total", "uses_total" }) do
				assert(vocab[id], "missing " .. id)
			end
			assert(#ctx.adapter.ENEMY_TEMPLATES == 24, "24 enemy templates")
			for _, template in ipairs(ctx.adapter.ENEMY_TEMPLATES) do
				assert(vocab["kills_" .. template], "missing kills_" .. template)
			end
			for productId in pairs(ctx.recipes) do
				assert(vocab["crafts_" .. productId], "missing crafts_" .. productId)
			end
			assert(vocab.gathers_Wood and vocab.gathers_Stone, "material gathers")
			assert(vocab.uses_HealingSalve and vocab.uses_MoonSalve, "consumable uses")
			assert(not vocab.uses_Wood, "materials are never used")
			assert(not vocab.gathers_HealingSalve, "consumables are not gathered")
			assert(not vocab.crafts_Wood, "no recipe for Wood")
			assert(not vocab.kills_Dragon and not vocab.kills_goblin, "unknown or miscased template")
			-- quests_* counters are produced since Layer 4B but deliberately not in the vocabulary.
			assert(
				not vocab.quests_total and not vocab.quests_completed,
				"quest counters are not in the vocabulary"
			)
			local n = 0
			for _ in pairs(vocab) do
				n += 1
			end
			local materials, consumables, recipes = 0, 0, 0
			for _, def in pairs(ctx.items) do
				if def.Type == "Material" then
					materials += 1
				elseif def.Type == "Consumable" then
					consumables += 1
				end
			end
			for _ in pairs(ctx.recipes) do
				recipes += 1
			end
			assert(n == 4 + 2 + 2 + 24 + recipes + materials + consumables, "unexpected extra counters")
		end,
	},
	{
		name = "AC Eldoria achievement defs all pass strict validation",
		run = function(ctx)
			local before = deepCopy(ctx.defs.Defs)
			local defs, rejected = ctx.adapter.toAchievementDefs(ctx.defs.Defs, vocabOf(ctx))
			for _, entry in ipairs(rejected) do
				error("rejected " .. tostring(entry.itemId) .. ": " .. entry.reason)
			end
			assert(#defs == #ctx.defs.Defs and #defs >= 10, "all defs accepted")
			assert(deepEqual(before, ctx.defs.Defs), "input mutated")
			for i, def in ipairs(defs) do
				assert(def ~= ctx.defs.Defs[i], "output must be a copy")
				assert(deepEqual(def, ctx.defs.Defs[i]), "copy differs at " .. i)
			end
			local counters: { [string]: boolean } = {}
			for _, def in ipairs(defs) do
				counters[string.match(def.counter, "^(%a+)_") or ""] = true
			end
			for _, kind in ipairs({ "kills", "crafts", "gathers", "uses" }) do
				assert(counters[kind], "no achievement for " .. kind)
			end
		end,
	},
	{
		name = "AC valid def passes and optional fields may be absent",
		run = function(ctx)
			assert(rejectReason(ctx, valid()) == nil, "valid def rejected")
			assert(
				rejectReason(ctx, { key = "k", name = "N", counter = "uses_HealingSalve", threshold = 1 })
					== nil,
				"minimal def rejected"
			)
			local withIcon = valid()
			withIcon.icon = "rbxassetid://1"
			assert(rejectReason(ctx, withIcon) == nil, "icon rejected")
		end,
	},
	{
		name = "AC typos and unknown counters are rejected",
		run = function(ctx)
			for _, counter in ipairs({
				"kill_total",
				"kills_goblin",
				"kills_Goblins",
				"kills_Dragon",
				"crafts_Wood",
				"gathers_HealingSalve",
				"uses_Wood",
				"quests_completed",
				"kills_",
				"",
			}) do
				local def = valid()
				def.counter = counter
				local reason = rejectReason(ctx, def)
				assert(reason and string.find(reason, "unknown-counter", 1, true), "accepted " .. counter)
			end
			local def = valid()
			def.counter = 5
			assert(rejectReason(ctx, def), "non-string counter")
			def.counter = nil
			assert(rejectReason(ctx, def), "missing counter")
		end,
	},
	{
		name = "AC bad thresholds are rejected",
		run = function(ctx)
			for _, threshold in ipairs({ 0, -1, 1.5, 0 / 0, math.huge, "3", true } :: { any }) do
				local def = valid()
				def.threshold = threshold
				assert(rejectReason(ctx, def) == "invalid-threshold", "accepted " .. tostring(threshold))
			end
			local def = valid()
			def.threshold = nil
			assert(rejectReason(ctx, def) == "invalid-threshold", "missing threshold")
		end,
	},
	{
		name = "AC bad keys, names, unknown fields and non-tables are rejected",
		run = function(ctx)
			for _, key in ipairs({ "", "has space", "dash-key", string.rep("a", 41), 7 } :: { any }) do
				local def = valid()
				def.key = key
				assert(rejectReason(ctx, def) == "invalid-key", "accepted key " .. tostring(key))
			end
			local def = valid()
			def.name = ""
			assert(rejectReason(ctx, def) == "invalid-name", "empty name")
			def = valid()
			def.description = 3
			assert(rejectReason(ctx, def) == "invalid-description", "bad description")
			def = valid()
			def.treshold = 3
			local reason = rejectReason(ctx, def)
			assert(reason and string.find(reason, "unknown-field", 1, true), "typo field accepted")
			assert(rejectReason(ctx, "x") == "def-not-a-table", "non-table def")
			local _, rejected = ctx.adapter.toAchievementDefs("x", vocabOf(ctx))
			assert(#rejected == 1, "non-list defs")
			local _, sparse = ctx.adapter.toAchievementDefs({ [1] = valid(), [3] = valid() }, vocabOf(ctx))
			assert(#sparse >= 1, "sparse list rejected")
		end,
	},
	{
		name = "AC duplicate keys reject the later def; input is not mutated",
		run = function(ctx)
			local a = valid()
			local b = valid()
			b.counter = "crafts_total"
			local input = { a, b }
			local before = deepCopy(input)
			local defs, rejected = ctx.adapter.toAchievementDefs(input, vocabOf(ctx))
			assert(#defs == 1 and defs[1].counter == "kills_total", "first def kept")
			assert(#rejected == 1 and rejected[1].reason == "duplicate-key", "duplicate rejected")
			assert(rejected[1].itemId == "k1", "rejected key reported")
			assert(deepEqual(before, input), "input mutated")
		end,
	},
	{
		name = "AC view model reads state safely and clamps progress",
		run = function(ctx)
			local defs: { any } = {
				{ key = "a", name = "A", description = "d", counter = "kills_total", threshold = 3 },
				{ key = "b", name = "B", counter = "crafts_total", threshold = 2 },
			}
			local nilRows, nilUnlocked = ctx.defs.view(defs, nil)
			assert(#nilRows == 2 and nilUnlocked == 0 and nilRows[1].progress == 0, "nil state")
			for _, garbage in ipairs({ "x", 5, {}, { c = "x", u = 3 } } :: { any }) do
				local rows, unlocked = ctx.defs.view(defs, garbage)
				assert(#rows == 2 and unlocked == 0, "garbage state")
				assert(rows[1].progress == 0 and not rows[1].unlocked, "no progress")
			end
			local state = { v = 1, c = { kills_total = 7, crafts_total = 1 }, u = { a = true } }
			local before = deepCopy(state)
			local rows, unlocked = ctx.defs.view(defs, state)
			assert(unlocked == 1, "one unlocked")
			assert(rows[1].unlocked and rows[1].progress == 3 and rows[1].threshold == 3, "clamped")
			assert(not rows[2].unlocked and rows[2].progress == 1, "partial progress")
			assert(rows[2].description == "", "missing description is empty")
			assert(deepEqual(before, state), "state mutated")
			local weird =
				ctx.defs.view(defs, { c = { kills_total = -4, crafts_total = 0 / 0 }, u = { a = "yes" } })
			assert(weird[1].progress == 0 and not weird[1].unlocked, "negative counter, non-true unlock")
			assert(weird[2].progress == 0, "NaN counter")
			local all = ctx.defs.view(ctx.defs.Defs, nil)
			assert(#all == #ctx.defs.Defs, "every Eldoria def has a row")
		end,
	},
}

return cases
