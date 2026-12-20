--!strict
--[[
	Eldoria – achievement definitions and the panel view model (shared, pure; no Roblox services).

	Defs are Eldoria content in the flat vendor shape { key, name, description, counter, threshold }
	(vendor registries/init.luau Achievements). The server port validates them strictly with
	SurvivorCoreAdapter.toAchievementDefs against the counters Eldoria really produces and halts the
	boot on any rejected def. Counter amounts: kills, crafts and uses count 1 per event; gathers
	count the granted yield, so "gathers_total = 10" means ten resources, not ten prompt uses.

	State is SESSION-ONLY: SurvivorCore Achievements keeps counters in server memory and replicates
	them as the JSON player attribute "AchievementState" ({ v = 1, c = { [counter] = n },
	u = { [key] = true } }); nothing is saved until persistence v2 (#12).
]]

local AchievementDefs = {}

-- The player attribute written by vendor Achievements (shared/AchievementData.luau STATE_ATTR).
AchievementDefs.STATE_ATTR = "AchievementState"

AchievementDefs.Defs = {
	{
		key = "first_blood",
		name = "First Blood",
		description = "Defeat your first enemy.",
		counter = "kills_total",
		threshold = 1,
	},
	{
		key = "goblin_bane",
		name = "Goblin Bane",
		description = "Defeat 10 goblins.",
		counter = "kills_Goblin",
		threshold = 10,
	},
	{
		key = "wolf_hunter",
		name = "Wolf Hunter",
		description = "Defeat 5 Greenvale wolves.",
		counter = "kills_Wolf",
		threshold = 5,
	},
	{
		key = "wyvern_slayer",
		name = "Wyvern Slayer",
		description = "Defeat a young wyvern.",
		counter = "kills_YoungWyvern",
		threshold = 1,
	},
	{
		key = "monster_slayer",
		name = "Monster Slayer",
		description = "Defeat 50 enemies.",
		counter = "kills_total",
		threshold = 50,
	},
	{
		key = "first_craft",
		name = "Handiwork",
		description = "Craft your first item.",
		counter = "crafts_total",
		threshold = 1,
	},
	{
		key = "artisan",
		name = "Artisan",
		description = "Craft 10 items.",
		counter = "crafts_total",
		threshold = 10,
	},
	{
		key = "herbalist",
		name = "Herbalist",
		description = "Craft 5 healing salves.",
		counter = "crafts_HealingSalve",
		threshold = 5,
	},
	{
		key = "first_harvest",
		name = "First Harvest",
		description = "Gather your first resource.",
		counter = "gathers_total",
		threshold = 1,
	},
	{
		key = "gatherer",
		name = "Gatherer",
		description = "Gather 10 resources.",
		counter = "gathers_total",
		threshold = 10,
	},
	{
		key = "lumberjack",
		name = "Lumberjack",
		description = "Gather 25 wood.",
		counter = "gathers_Wood",
		threshold = 25,
	},
	{
		key = "patched_up",
		name = "Patched Up",
		description = "Use a healing item.",
		counter = "uses_total",
		threshold = 1,
	},
}

export type Row = {
	key: string,
	name: string,
	description: string,
	unlocked: boolean,
	progress: number,
	threshold: number,
}

local function count(value: any): number
	if type(value) ~= "number" or value ~= value or value == math.huge or value < 0 then
		return 0
	end
	return math.floor(value)
end

-- Panel rows in def order from a decoded AchievementState (any value; garbage reads as empty).
-- progress is clamped to the threshold. Returns rows and the number unlocked. Pure.
function AchievementDefs.view(defs: { any }, state: any): ({ Row }, number)
	local counters = if type(state) == "table" and type(state.c) == "table" then state.c else {}
	local unlockedSet = if type(state) == "table" and type(state.u) == "table" then state.u else {}
	local rows: { Row } = {}
	local unlocked = 0
	for _, def in ipairs(defs) do
		if type(def) == "table" and type(def.key) == "string" then
			local threshold = math.max(1, count(def.threshold))
			local isUnlocked = unlockedSet[def.key] == true
			if isUnlocked then
				unlocked += 1
			end
			table.insert(rows, {
				key = def.key,
				name = if type(def.name) == "string" then def.name else def.key,
				description = if type(def.description) == "string" then def.description else "",
				unlocked = isUnlocked,
				progress = if isUnlocked
					then threshold
					else math.min(threshold, count(counters[def.counter])),
				threshold = threshold,
			})
		end
	end
	return rows, unlocked
end

return AchievementDefs
