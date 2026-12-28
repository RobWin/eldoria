--!strict
--[[
	Eldoria – quest definitions, the quest panel view model and the reward message (shared, pure;
	no Roblox services, no require).

	Quests are Eldoria content. The server port validates them strictly with
	SurvivorCoreAdapter.toQuestDefs (objective targets must be counters Eldoria really produces,
	reward items must be registered ItemData items with small counts, no requires, no turn-in) and
	halts the boot on any rejected def. Every quest auto-starts when a player joins and completes as
	soon as its objectives are met (no quest giver, no client remote). Objective amounts follow the
	Progression stream: kills, crafts and uses count 1 per event; gathers count the granted yield.

	Rewards are paid by Eldoria (not by the vendor) once per player and quest per server session.
	State is SESSION-ONLY: vendor Quests keeps it in server memory and replicates it as the JSON
	player attribute "QuestLog" ({ v = 1, active = { [id] = { p = { n, ... } } },
	ready = { [id] = true }, done = { [id] = true } }, vendor shared/QuestData.luau LOG_ATTR).
	Nothing is saved until persistence v2 (#12): a rejoin on another server restarts every quest
	and pays its reward again. That includes the gold of goblin_trouble: it repeats per server. The "build" objective is state
	based: the settlement server emits it whenever the player's hideout stage is campfire or higher
	(on quest start and on every stage change or import); realms have no settlement and never emit it.
	The "clear" objective counts the defeated enemies of one guarded camp (GuardSite); only the last damager gets
	the credit. See docs/QUEST-TORFESTUNG.md.
]]

local QuestDefs = {}

-- The player attribute written by vendor Quests (shared/QuestData.luau LOG_ATTR).
QuestDefs.LOG_ATTR = "QuestLog"

QuestDefs.Defs = {
	{
		id = "goblin_trouble",
		name = "Goblin Trouble",
		description = "Goblins raid the Greenvale paths. Defeat three of them.",
		objectives = {
			{ type = "kill", target = "Goblin", count = 3 },
		},
		rewards = {
			{ item = "HealingSalve", count = 2 },
			{ item = "BanditCoin", count = 5 }, -- gold
		},
	},
	{
		id = "gathering_supplies",
		name = "Gathering Supplies",
		description = "Gather wood and stone for the settlement.",
		objectives = {
			{ type = "gather", target = "Wood", count = 10 },
			{ type = "gather", target = "Stone", count = 5 },
		},
		rewards = {
			{ item = "IronOre", count = 2 },
		},
	},
	{
		id = "first_blade",
		name = "First Blade",
		description = "Craft a wooden sword from four pieces of wood.",
		objectives = {
			{ type = "craft", target = "WoodenSword", count = 1 },
		},
		rewards = {
			{ item = "Herb", count = 3 },
		},
	},
	{
		id = "leather_cap",
		name = "Leather Cap",
		description = "Craft a leather cap at the workbench. The recipe needs workbench level 2: upgrade it in the settlement chest first.",
		objectives = {
			{ type = "craft", target = "LeatherCap", count = 1 },
		},
		rewards = {
			{ item = "Bandage", count = 2 },
		},
	},
	{
		id = "make_camp",
		name = "Make Camp",
		description = "Build a campfire on your hideout plot in the settlement. A tent or a house counts too.",
		objectives = {
			{ type = "build", target = "Campfire", count = 1 },
		},
		rewards = {
			{ item = "Bandage", count = 2 },
		},
	},
	{
		id = "torfestung",
		name = "Gate of Bandits",
		description = "Bandits hold the gate fortress in Vier Reiche. Travel there and defeat four of them.",
		objectives = {
			{ type = "clear", target = "torfestung", count = 4 },
		},
		rewards = {
			{ item = "HealingSalve", count = 2 },
			{ item = "IronOre", count = 3 },
		},
	},
}

local VERBS =
	{ kill = "Defeat", craft = "Craft", gather = "Gather", use = "Use", build = "Build", clear = "Clear" }

export type ObjectiveRow = { label: string, progress: number, count: number }
export type Row = {
	id: string,
	name: string,
	description: string,
	-- "active", "ready" (objectives met, reward pending), "done" or "pending" (not started yet).
	status: string,
	objectives: { ObjectiveRow },
	rewards: string,
}

local function count(value: any): number
	if type(value) ~= "number" or value ~= value or value == math.huge or value < 0 then
		return 0
	end
	return math.floor(value)
end

-- Display name for an item or enemy id: nameOf(id) when it returns a non-empty string, otherwise
-- the id with spaces before inner capitals ("CaveSpider" -> "Cave Spider").
function QuestDefs.displayName(id: string, nameOf: ((string) -> any)?): string
	if nameOf then
		local ok, name = pcall(nameOf, id)
		if ok and type(name) == "string" and name ~= "" then
			return name
		end
	end
	return (string.gsub(id, "(%l)(%u)", "%1 %2"))
end

-- "2x Healing Salve, 1x Wood" for a reward list (any value; invalid entries are skipped).
function QuestDefs.rewardText(rewards: any, nameOf: ((string) -> any)?): string
	local parts: { string } = {}
	if type(rewards) == "table" then
		for _, reward in ipairs(rewards) do
			if type(reward) == "table" and type(reward.item) == "string" and count(reward.count) > 0 then
				table.insert(parts, count(reward.count) .. "x " .. QuestDefs.displayName(reward.item, nameOf))
			end
		end
	end
	return table.concat(parts, ", ")
end

-- Panel rows in def order from a decoded QuestLog (any value; garbage reads as "not started").
-- Progress is clamped to 0..count; done quests show full progress. Pure: nothing is mutated.
function QuestDefs.view(defs: { any }, log: any, nameOf: ((string) -> any)?): { Row }
	local active = if type(log) == "table" and type(log.active) == "table" then log.active else {}
	local ready = if type(log) == "table" and type(log.ready) == "table" then log.ready else {}
	local done = if type(log) == "table" and type(log.done) == "table" then log.done else {}
	local rows: { Row } = {}
	for _, def in ipairs(defs) do
		if type(def) == "table" and type(def.id) == "string" then
			local entry = active[def.id]
			local progress = if type(entry) == "table" and type(entry.p) == "table" then entry.p else nil
			local status = if done[def.id] == true
				then "done"
				elseif ready[def.id] == true then "ready"
				elseif progress ~= nil then "active"
				else "pending"
			local objectives: { ObjectiveRow } = {}
			for i, obj in ipairs(if type(def.objectives) == "table" then def.objectives else {}) do
				if type(obj) == "table" and type(obj.target) == "string" then
					local needed = math.max(1, count(obj.count))
					local have = if status == "done" or status == "ready"
						then needed
						else math.min(needed, count(progress and progress[i]))
					table.insert(objectives, {
						label = (VERBS[obj.type] or "Do") .. " " .. QuestDefs.displayName(obj.target, nameOf),
						progress = have,
						count = needed,
					})
				end
			end
			table.insert(rows, {
				id = def.id,
				name = if type(def.name) == "string" then def.name else def.id,
				description = if type(def.description) == "string" then def.description else "",
				status = status,
				objectives = objectives,
				rewards = QuestDefs.rewardText(def.rewards, nameOf),
			})
		end
	end
	return rows
end

-- What the small quest panel shows: the first active quest that has progress, else the first active one, and its first
-- unfinished objective (index in the def). nil without an active quest.
function QuestDefs.focus(rows: { Row }): (Row?, number?)
	local best: Row? = nil
	local bestIndex: number? = nil
	for _, row in ipairs(rows) do
		if row.status == "active" then
			local open: number? = nil
			local begun = false
			for index, objective in ipairs(row.objectives) do
				begun = begun or objective.progress > 0
				if open == nil and objective.progress < objective.count then
					open = index
				end
			end
			if open ~= nil and begun then
				return row, open
			elseif open ~= nil and best == nil then
				best, bestIndex = row, open
			end
		end
	end
	return best, bestIndex
end

-- The defs entry with this id, or nil.
function QuestDefs.get(defs: { any }, id: any): any
	for _, def in ipairs(defs) do
		if type(def) == "table" and def.id == id then
			return def
		end
	end
	return nil
end

-- Eldoria notify text and colour for a reward payout (SurvivorCoreAdapter.payQuestReward shape).
-- "duplicate" means already rewarded on this server; "partial" names what did not land (the grid
-- was full; payout.missing is never re-granted; EldoriaServer spills it into a 'spill' ground bag
-- at the player, G2b-2b-3).
-- Returns nil for "unknown-quest".
function QuestDefs.rewardMessage(quest: any, payout: any, nameOf: ((string) -> any)?): (string?, string?)
	if type(payout) ~= "table" or type(quest) ~= "table" then
		return nil, nil
	end
	local name = if type(quest.name) == "string" then quest.name else tostring(quest.id)
	if payout.status == "duplicate" then
		return "Quest complete: " .. name .. " (already rewarded this session).", "yellow"
	elseif payout.status == "paid" then
		local text = QuestDefs.rewardText(payout.granted, nameOf)
		if text == "" then
			return "Quest complete: " .. name .. "!", "yellow"
		end
		return "Quest complete: " .. name .. "! Reward: " .. text, "yellow"
	elseif payout.status == "partial" then
		local missing = QuestDefs.rewardText(payout.missing, nameOf)
		local granted = QuestDefs.rewardText(payout.granted, nameOf)
		local got = if granted == "" then "" else " Received: " .. granted .. "."
		return "Quest complete: "
			.. name
			.. "."
			.. got
			.. " Not delivered: "
			.. missing
			.. " (dropped in a bag near you, or once you respawn).",
			"red"
	end
	return nil, nil
end

return QuestDefs
