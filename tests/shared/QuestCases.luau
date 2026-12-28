--!strict
-- Tests for Layer 4B: strict quest validation (SurvivorCoreAdapter.toQuestDefs), the reward
-- once-guard and payout (newQuestRewardGuard / payQuestReward), and the QuestDefs view model and
-- reward message. Pure.
-- Subject: { adapter, quests = QuestDefs, items = ItemData.Items, recipes = ItemData.Recipes }.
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

local function valid(): { [string]: any }
	return {
		id = "q1",
		name = "Quest",
		description = "Desc",
		objectives = { { type = "kill", target = "Goblin", count = 2 } },
		rewards = { { item = "HealingSalve", count = 2 } },
	}
end

local function convert(ctx: any, defs: any): (any, any, any)
	return ctx.adapter.toQuestDefs(defs, ctx.items, ctx.recipes, ctx.adapter.ENEMY_TEMPLATES)
end

local function rejectReason(ctx: any, def: any): string?
	local defs, rejected, rewards = convert(ctx, { def })
	if #rejected == 0 then
		assert(#defs == 1, "accepted def missing")
		return nil
	end
	assert(#defs == 0, "rejected def must not be returned")
	assert(next(rewards) == nil, "rejected def must not carry rewards")
	return rejected[1].reason
end

local function startsWith(reason: string?, prefix: string): boolean
	return reason ~= nil and string.sub(reason, 1, #prefix) == prefix
end

local cases: { Case } = {
	{
		name = "QC Eldoria quest defs pass strict validation; vendor defs carry no rewards",
		run = function(ctx)
			local before = deepCopy(ctx.quests.Defs)
			local defs, rejected, rewards = convert(ctx, ctx.quests.Defs)
			for _, entry in ipairs(rejected) do
				error("rejected " .. tostring(entry.itemId) .. ": " .. entry.reason)
			end
			assert(#defs == #ctx.quests.Defs and #defs >= 3, "all defs accepted")
			assert(deepEqual(before, ctx.quests.Defs), "input mutated")
			local kinds: { [string]: boolean } = {}
			for i, def in ipairs(defs) do
				local source = ctx.quests.Defs[i]
				assert(def.id == source.id and def.name == source.name, "id/name copied")
				assert(def.autoStart == true and def.turnIn == false, "autoStart on, turnIn off")
				assert(def.requires == nil, "no requires")
				assert(type(def.rewards) == "table" and #def.rewards == 0, "vendor rewards must be empty")
				assert(def.objectives ~= source.objectives, "objectives must be copied")
				assert(deepEqual(def.objectives, source.objectives), "objectives differ")
				assert(rewards[def.id] ~= source.rewards, "rewards must be copied")
				assert(deepEqual(rewards[def.id], source.rewards), "Eldoria rewards differ")
				for _, obj in ipairs(def.objectives) do
					kinds[obj.type] = true
				end
			end
			assert(kinds.kill and kinds.craft and kinds.gather, "starter quests cover kill, craft, gather")
		end,
	},
	{
		name = "QC gold is the reward of goblin_trouble only, within the reward limits",
		run = function(ctx)
			for _, def in ipairs(ctx.quests.Defs) do
				for _, reward in ipairs(def.rewards) do
					if reward.item == "BanditCoin" then
						assert(def.id == "goblin_trouble" and reward.count == 5, "gold of " .. def.id)
					end
				end
			end
			local text = ctx.quests.rewardText(
				ctx.quests.get(ctx.quests.Defs, "goblin_trouble").rewards,
				function(id)
					return ctx.items[id].Name
				end
			)
			assert(text == "2x Healing Salve, 5x Gold", text)
		end,
	},
	{
		name = "QC valid quest passes; optional fields, empty rewards and explicit defaults are allowed",
		run = function(ctx)
			assert(rejectReason(ctx, valid()) == nil, "valid def rejected")
			local minimal = {
				id = "m",
				name = "M",
				objectives = { { type = "use", target = "HealingSalve", count = 1 } },
			}
			assert(rejectReason(ctx, minimal) == nil, "minimal def rejected")
			local explicit = valid()
			explicit.autoStart = true
			explicit.turnIn = false
			explicit.rewards = {}
			assert(rejectReason(ctx, explicit) == nil, "explicit defaults rejected")
			local _, _, rewards = convert(ctx, { minimal })
			assert(type(rewards.m) == "table" and #rewards.m == 0, "missing rewards become an empty list")
		end,
	},
	{
		name = "QC turn-in, auto-start off and requires are rejected",
		run = function(ctx)
			local def = valid()
			def.turnIn = true
			assert(rejectReason(ctx, def) == "turn-in-not-supported", "turnIn = true accepted")
			def = valid()
			def.turnIn = "yes"
			assert(rejectReason(ctx, def) == "turn-in-not-supported", "non-boolean turnIn accepted")
			def = valid()
			def.autoStart = false
			assert(rejectReason(ctx, def) == "auto-start-required", "autoStart = false accepted")
			-- No requires at all (vendor chains insert into the active table during iteration).
			local first = valid()
			local second = valid()
			second.id = "q2"
			second.requires = "q1"
			local defs, rejected = convert(ctx, { first, second })
			assert(#defs == 1 and defs[1].id == "q1", "independent quest kept")
			assert(#rejected == 1 and rejected[1].reason == "requires-not-supported", "requires rejected")
			def = valid()
			def.requires = ""
			assert(rejectReason(ctx, def) == "requires-not-supported", "empty requires accepted")
		end,
	},
	{
		name = "QC objectives: empty, unknown or miscased targets, bad types and counts are rejected",
		run = function(ctx)
			local function withObjective(obj: any): string?
				local def = valid()
				def.objectives = { obj }
				return rejectReason(ctx, def)
			end
			assert(
				withObjective({ type = "kill", target = "", count = 1 }) == "empty-objective-target",
				"blank"
			)
			assert(withObjective({ type = "kill", count = 1 }) == "empty-objective-target", "missing target")
			for _, obj in ipairs({
				{ type = "kill", target = "goblin", count = 1 },
				{ type = "kill", target = "Dragon", count = 1 },
				{ type = "craft", target = "Wood", count = 1 },
				{ type = "gather", target = "HealingSalve", count = 1 },
				{ type = "use", target = "Wood", count = 1 },
			}) do
				local reason = withObjective(obj)
				assert(
					startsWith(reason, "unknown-objective-target"),
					"accepted " .. obj.type .. " " .. obj.target
				)
			end
			for _, kind in ipairs({ "quest", "kills", "", 3 } :: { any }) do
				assert(
					withObjective({ type = kind, target = "Goblin", count = 1 }) == "invalid-objective-type",
					"type " .. tostring(kind)
				)
			end
			for _, n in ipairs({ 0, -1, 1.5, 0 / 0, math.huge, 1001, "2" } :: { any }) do
				assert(
					withObjective({ type = "kill", target = "Goblin", count = n })
						== "invalid-objective-count",
					"count " .. tostring(n)
				)
			end
			assert(
				startsWith(
					withObjective({ type = "kill", target = "Goblin", count = 1, amount = 2 }),
					"unknown-objective-field"
				),
				"objective typo field"
			)
			assert(withObjective("kill") == "objective-not-a-table", "non-table objective")
			local def = valid()
			def.objectives = {}
			assert(rejectReason(ctx, def) == "invalid-objectives", "no objectives")
			def.objectives = nil
			assert(rejectReason(ctx, def) == "invalid-objectives", "missing objectives")
			def.objectives = {
				[1] = { type = "kill", target = "Goblin", count = 1 },
				[3] = { type = "kill", target = "Wolf", count = 1 },
			}
			assert(rejectReason(ctx, def) == "invalid-objectives", "sparse objectives")
			def.objectives = {
				{ type = "kill", target = "Goblin", count = 1 },
				{ type = "kill", target = "Goblin", count = 2 },
			}
			assert(rejectReason(ctx, def) == "duplicate-objective", "duplicate objective")
			def.objectives = {}
			for i = 1, 6 do
				def.objectives[i] = { type = "kill", target = ctx.adapter.ENEMY_TEMPLATES[i], count = 1 }
			end
			assert(rejectReason(ctx, def) == "too-many-objectives", "objective cap")
		end,
	},
	{
		name = "QC rewards: unregistered items, bad or oversized counts, duplicates and typos are rejected",
		run = function(ctx)
			local function withRewards(rewards: any): string?
				local def = valid()
				def.rewards = rewards
				return rejectReason(ctx, def)
			end
			for _, item in ipairs({ "Gold", "healingsalve", "", "has space!", 5 } :: { any }) do
				assert(
					startsWith(withRewards({ { item = item, count = 1 } }), "unknown-reward-item"),
					"item " .. tostring(item)
				)
			end
			assert(ctx.adapter.QUEST_REWARD_MAX_COUNT == 10, "documented reward cap")
			for _, n in ipairs({ 0, -2, 1.5, 0 / 0, math.huge, 11, "1" } :: { any }) do
				assert(
					withRewards({ { item = "Wood", count = n } }) == "invalid-reward-count",
					"count " .. tostring(n)
				)
			end
			assert(withRewards({ { item = "Wood", count = 10 } }) == nil, "cap itself allowed")
			assert(
				withRewards({ { item = "Wood", count = 1 }, { item = "Wood", count = 2 } })
					== "duplicate-reward-item",
				"duplicate reward"
			)
			assert(withRewards({
				{ item = "Wood", count = 1 },
				{ item = "Stone", count = 1 },
				{ item = "Herb", count = 1 },
				{ item = "IronOre", count = 1 },
			}) == "too-many-rewards", "reward cap")
			assert(
				startsWith(withRewards({ { item = "Wood", count = 1, qty = 3 } }), "unknown-reward-field"),
				"typo"
			)
			assert(withRewards({ "Wood" }) == "reward-not-a-table", "non-table reward")
			assert(withRewards("Wood") == "invalid-rewards", "non-list rewards")
		end,
	},
	{
		name = "QC bad ids, names, unknown fields, duplicates and non-lists are rejected; input not mutated",
		run = function(ctx)
			for _, id in ipairs({ "", "has space", "dash-id", string.rep("a", 41), 7 } :: { any }) do
				local def = valid()
				def.id = id
				assert(rejectReason(ctx, def) == "invalid-id", "accepted id " .. tostring(id))
			end
			local def = valid()
			def.name = ""
			assert(rejectReason(ctx, def) == "invalid-name", "empty name")
			def = valid()
			def.description = ""
			assert(rejectReason(ctx, def) == "invalid-description", "empty description")
			def = valid()
			def.reward = {}
			assert(startsWith(rejectReason(ctx, def), "unknown-field"), "typo field accepted")
			assert(rejectReason(ctx, "x") == "def-not-a-table", "non-table def")
			local _, rejected = convert(ctx, "x")
			assert(#rejected == 1 and rejected[1].reason == "defs-not-a-list", "non-list defs")
			local _, sparse = convert(ctx, { [1] = valid(), [3] = valid() })
			assert(#sparse >= 1 and sparse[1].reason == "defs-not-a-list", "sparse list")

			local a = valid()
			local b = valid()
			b.name = "Second"
			local input = { a, b }
			local before = deepCopy(input)
			local defs, dupes, rewards = convert(ctx, input)
			assert(#defs == 1 and defs[1].name == "Quest", "first def kept")
			assert(#dupes == 1 and dupes[1].reason == "duplicate-id" and dupes[1].itemId == "q1", "dup")
			assert(deepEqual(rewards.q1, a.rewards), "rewards of the kept def")
			assert(deepEqual(before, input), "input mutated")
		end,
	},
	{
		name = "QC reward guard claims each (player, quest) exactly once",
		run = function(ctx)
			local guard = ctx.adapter.newQuestRewardGuard()
			assert(not guard.isClaimed(1, "q1"), "fresh guard")
			assert(guard.claim(1, "q1") == true, "first claim")
			assert(guard.claim(1, "q1") == false, "second claim")
			assert(guard.claim(1, "q1") == false, "third claim")
			assert(guard.isClaimed(1, "q1"), "claimed")
			assert(guard.claim(2, "q1") == true, "other player independent")
			assert(guard.claim(1, "q2") == true, "other quest independent")
			local other = ctx.adapter.newQuestRewardGuard()
			assert(other.claim(1, "q1") == true, "guards are independent")
		end,
	},
	{
		name = "QC payQuestReward pays once, never re-grants, clamps results and survives add errors",
		run = function(ctx)
			local adapter = ctx.adapter
			local rewardsById = {
				q1 = { { item = "HealingSalve", count = 2 }, { item = "Wood", count = 3 } },
				empty = {},
			}
			local before = deepCopy(rewardsById)
			local calls: { string } = {}
			local function addAll(itemId: string, count: number): number
				table.insert(calls, itemId .. ":" .. count)
				return count
			end
			local guard = adapter.newQuestRewardGuard()
			local paid = adapter.payQuestReward(guard, 7, "q1", rewardsById, addAll)
			assert(paid.status == "paid" and #paid.missing == 0, "paid")
			assert(deepEqual(paid.granted, rewardsById.q1), "granted equals rewards")
			assert(#calls == 2, "one add per reward line")
			-- A second hook for the same player and quest pays nothing.
			local dup = adapter.payQuestReward(guard, 7, "q1", rewardsById, addAll)
			assert(dup.status == "duplicate" and #dup.granted == 0 and #calls == 2, "duplicate pays nothing")
			-- Unknown quests claim nothing and pay nothing.
			local unknown = adapter.payQuestReward(guard, 7, "nope", rewardsById, addAll)
			assert(unknown.status == "unknown-quest" and #calls == 2, "unknown quest")
			assert(not guard.isClaimed(7, "nope"), "unknown quest must not be claimed")
			assert(
				adapter.payQuestReward(guard, 7, 5, rewardsById, addAll).status == "unknown-quest",
				"non-string id"
			)
			-- Empty rewards: claimed and paid with nothing granted.
			local empty = adapter.payQuestReward(guard, 7, "empty", rewardsById, addAll)
			assert(empty.status == "paid" and #empty.granted == 0, "empty rewards")
			assert(guard.isClaimed(7, "empty"), "empty rewards are claimed")

			-- Full inventory: partial grant reported, the guard stays claimed, no retry.
			local partialGuard = adapter.newQuestRewardGuard()
			local partial = adapter.payQuestReward(
				partialGuard,
				8,
				"q1",
				rewardsById,
				function(itemId, _count)
					return if itemId == "Wood" then 1 else 0
				end
			)
			assert(partial.status == "partial", "partial status")
			assert(deepEqual(partial.granted, { { item = "Wood", count = 1 } }), "granted part")
			assert(
				deepEqual(
					partial.missing,
					{ { item = "HealingSalve", count = 2 }, { item = "Wood", count = 2 } }
				),
				"missing part"
			)
			local retry = adapter.payQuestReward(partialGuard, 8, "q1", rewardsById, addAll)
			assert(retry.status == "duplicate", "a partial payout is never re-granted")

			-- Garbage results and errors count as 0; oversized results are clamped to the count.
			local weirdGuard = adapter.newQuestRewardGuard()
			local results: { [string]: any } = { HealingSalve = 0 / 0, Wood = 99 }
			local weird = adapter.payQuestReward(weirdGuard, 9, "q1", rewardsById, function(itemId)
				return results[itemId]
			end)
			assert(deepEqual(weird.granted, { { item = "Wood", count = 3 } }), "oversized clamped")
			assert(deepEqual(weird.missing, { { item = "HealingSalve", count = 2 } }), "NaN is 0")
			local erroring = adapter.payQuestReward(
				adapter.newQuestRewardGuard(),
				9,
				"q1",
				rewardsById,
				function()
					error("boom")
				end
			)
			assert(
				erroring.status == "partial" and #erroring.granted == 0 and #erroring.missing == 2,
				"errors"
			)
			local negative = adapter.payQuestReward(
				adapter.newQuestRewardGuard(),
				9,
				"q1",
				rewardsById,
				function()
					return -5
				end
			)
			assert(#negative.granted == 0 and #negative.missing == 2, "negative is 0")
			assert(deepEqual(before, rewardsById), "rewardsById mutated")
		end,
	},
	{
		name = "QC vendor assumptions the Eldoria-paid rewards rely on (stack, weight, slots)",
		run = function(ctx)
			-- Port.add places a reward whole or refuses it ("full": the 10x6 grid has no room); the
			-- vendor side never limits it: every def stacks to STACK_LIMIT, weighs 0, and there is one
			-- pocket slot per registered item.
			local defs = ctx.adapter.toItemDefs(ctx.items)
			for _, def in ipairs(defs) do
				assert(
					def.stack == ctx.adapter.STACK_LIMIT and def.weight == 0,
					"stack/weight for " .. def.id
				)
			end
			assert(ctx.adapter.slotCapacity(ctx.items) == #defs, "one slot per item")
			assert(ctx.adapter.inventoryConfig(#defs).BasePocketSlots == #defs, "slots configured")
			assert(ctx.adapter.QUESTS_CONFIG.Toasts == false, "vendor quest toast off")
			assert(
				deepEqual(ctx.adapter.DISABLED_QUEST_REMOTES, { "QuestAccept", "QuestTurnIn", "Notify" }),
				"quest remotes to destroy"
			)
		end,
	},
	{
		name = "QC quest view model reads the QuestLog safely and clamps progress",
		run = function(ctx)
			local quests = ctx.quests
			local defs: { any } = {
				{
					id = "a",
					name = "A",
					description = "d",
					objectives = {
						{ type = "kill", target = "CaveSpider", count = 3 },
						{ type = "craft", target = "WoodenSword", count = 1 },
					},
					rewards = { { item = "HealingSalve", count = 2 } },
				},
				{ id = "b", name = "B", objectives = { { type = "gather", target = "Wood", count = 5 } } },
				{ id = "c", name = "C", objectives = { { type = "gather", target = "Stone", count = 2 } } },
			}
			local garbageLogs: { any } =
				{ false, "x", 5, {}, { active = "x", done = 3 }, { active = { a = { p = "x" } } } }
			table.insert(garbageLogs, 1, "nil")
			for _, garbage in ipairs(garbageLogs) do
				local rows = quests.view(defs, if garbage == "nil" then nil else garbage)
				assert(#rows == 3, "every def has a row")
				for _, row in ipairs(rows) do
					assert(row.status == "pending", "garbage reads as not started")
					assert(row.objectives[1].progress == 0, "no progress")
				end
			end
			local names: { [string]: string } =
				{ HealingSalve = "Healing Salve", WoodenSword = "Wooden Sword" }
			local function nameOf(id: string): string?
				return names[id]
			end
			local log =
				{ v = 1, active = { a = { p = { 7, -1 } }, b = { p = { "x" } } }, done = { c = true } }
			local before = deepCopy(log)
			local rows = quests.view(defs, log, nameOf)
			assert(rows[1].status == "active", "active")
			assert(
				rows[1].objectives[1].progress == 3 and rows[1].objectives[1].count == 3,
				"clamped to count"
			)
			assert(rows[1].objectives[2].progress == 0, "negative progress is 0")
			assert(rows[1].objectives[1].label == "Defeat Cave Spider", "enemy label")
			assert(rows[1].objectives[2].label == "Craft Wooden Sword", "item label")
			assert(rows[1].rewards == "2x Healing Salve", "reward text")
			assert(rows[2].status == "active" and rows[2].objectives[1].progress == 0, "non-number progress")
			assert(rows[2].description == "" and rows[2].rewards == "", "missing optional fields")
			assert(rows[3].status == "done" and rows[3].objectives[1].progress == 2, "done shows full")
			assert(deepEqual(before, log), "log mutated")
			local ready = quests.view(defs, { ready = { b = true } })
			assert(ready[2].status == "ready" and ready[2].objectives[1].progress == 5, "ready")
			local throwing = quests.view(defs, nil, function()
				error("boom")
			end)
			assert(throwing[1].rewards == "2x Healing Salve", "nameOf errors fall back to the id")
			assert(#quests.view(quests.Defs, nil) == #quests.Defs, "every Eldoria quest has a row")
			assert(quests.LOG_ATTR == "QuestLog", "log attribute")
			assert(quests.get(quests.Defs, quests.Defs[1].id) == quests.Defs[1], "get by id")
			assert(quests.get(quests.Defs, "nope") == nil, "unknown id")
		end,
	},
	{
		name = "QC reward message covers paid, partial, duplicate and unknown payouts",
		run = function(ctx)
			local quests = ctx.quests
			local quest = { id = "q", name = "Goblin Trouble" }
			local msg: string?, color: string? = quests.rewardMessage(
				quest,
				{ status = "paid", granted = { { item = "HealingSalve", count = 2 } }, missing = {} }
			)
			assert(
				msg == "Quest complete: Goblin Trouble! Reward: 2x Healing Salve" and color == "yellow",
				tostring(msg)
			)
			local msg2 = quests.rewardMessage(quest, { status = "paid", granted = {}, missing = {} })
			assert(msg2 == "Quest complete: Goblin Trouble!", "no reward")
			local msg3, color3 = quests.rewardMessage(quest, {
				status = "partial",
				granted = { { item = "Wood", count = 1 } },
				missing = { { item = "Wood", count = 2 } },
			})
			assert(
				msg3
					== "Quest complete: Goblin Trouble. Received: 1x Wood. Not delivered: 2x Wood (dropped in a bag near you, or once you respawn).",
				tostring(msg3)
			)
			assert(color3 == "red", "partial is red")
			local msg4 = quests.rewardMessage(quest, { status = "duplicate", granted = {}, missing = {} })
			assert(msg4 and string.find(msg4, "already rewarded", 1, true), "duplicate message")
			assert(
				quests.rewardMessage(quest, { status = "unknown-quest", granted = {}, missing = {} }) == nil,
				"unknown"
			)
			assert(quests.rewardMessage(nil, { status = "paid" }) == nil, "no quest")
			assert(quests.rewardMessage(quest, nil) == nil, "no payout")
		end,
	},
	{
		name = "QC build objective: only Campfire passes; the camp and cap quests are Bandage-only, no gold",
		run = function(ctx)
			local function with(obj: any): string?
				local def = valid()
				def.objectives = { obj }
				return rejectReason(ctx, def)
			end
			assert(with({ type = "build", target = "Campfire", count = 1 }) == nil, "build Campfire")
			assert(
				startsWith(with({ type = "build", target = "Tent", count = 1 }), "unknown-objective-target"),
				"Tent"
			)
			assert(
				startsWith(
					with({ type = "build", target = "campfire", count = 1 }),
					"unknown-objective-target"
				),
				"case"
			)
			assert(
				startsWith(
					with({ type = "craft", target = "Campfire", count = 1 }),
					"unknown-objective-target"
				),
				"kind"
			)
			assert(
				with({ type = "build", target = "Campfire", count = 0 }) == "invalid-objective-count",
				"count"
			)
			local vocab = ctx.adapter.counterVocabulary(ctx.items, ctx.recipes, ctx.adapter.ENEMY_TEMPLATES)
			assert(vocab.builds_total and vocab.builds_Campfire, "build counters")
			for _, stage in ipairs({ "campfire", "tent", "house" }) do
				assert(ctx.adapter.buildTarget(stage) == "Campfire", stage)
			end
			for _, stage in ipairs({ "none", "", "Campfire", 5 } :: { any }) do
				assert(ctx.adapter.buildTarget(stage) == nil, tostring(stage))
			end
			assert(ctx.adapter.buildTarget(nil) == nil, "nil")
			for _, id in ipairs({ "leather_cap", "make_camp" }) do
				local def = ctx.quests.get(ctx.quests.Defs, id)
				assert(def and #def.rewards == 1 and def.rewards[1].item == "Bandage", id)
				assert(def.rewards[1].count == 2, id .. " count")
			end
			local cap = ctx.quests.get(ctx.quests.Defs, "leather_cap")
			assert(string.find(cap.description, "workbench level 2", 1, true), "level hint")
			local rows = ctx.quests.view({ ctx.quests.get(ctx.quests.Defs, "make_camp") }, nil)
			assert(rows[1].objectives[1].label == "Build Campfire", rows[1].objectives[1].label)
		end,
	},
	{
		name = "QC clear objective: only a listed site passes; the torfestung quest needs four bandits and pays items",
		run = function(ctx)
			local function with(kind: string, target: string): string?
				local def = valid()
				def.objectives = { { type = kind, target = target, count = 4 } }
				return rejectReason(ctx, def)
			end
			assert(with("clear", "torfestung") == nil, "listed site")
			for _, target in ipairs({ "Torfestung", "Bandit", "elsewhere" }) do
				assert(startsWith(with("clear", target), "unknown-objective-target"), target)
			end
			assert(startsWith(with("kill", "torfestung"), "unknown-objective-target"), "kind")
			local vocab = ctx.adapter.counterVocabulary(ctx.items, ctx.recipes, ctx.adapter.ENEMY_TEMPLATES)
			assert(vocab.clears_total and vocab.clears_torfestung, "clear counters")
			local clear: any = ctx.adapter.clearTarget
			assert(clear("torfestung", "Bandit") == "torfestung", "bandit of the site")
			assert(clear("torfestung", "Wolf") == nil and clear("torfestung", nil) == nil, "other enemy")
			assert(clear("elsewhere", "Bandit") == nil and clear("elsewhere", nil) == nil, "other site")
			assert(clear(nil, "Bandit") == nil and clear(5, "Bandit") == nil, "no site")
			for site, template in pairs(ctx.adapter.CLEAR_SITES) do
				assert(table.find(ctx.adapter.ENEMY_TEMPLATES, template), site .. " template")
			end
			local def = ctx.quests.get(ctx.quests.Defs, "torfestung")
			assert(#def.objectives == 1 and def.objectives[1].type == "clear", "one clear objective")
			assert(def.objectives[1].target == "torfestung" and def.objectives[1].count == 4, "four")
			assert(ctx.quests.rewardText(def.rewards) == "2x Healing Salve, 3x Iron Ore", "reward")
			assert(string.find(def.description, "Vier Reiche", 1, true), "says where")
		end,
	},
}

return cases
