--!strict
-- Tests for src/server/EnemyRankLoot.luau and its wiring in the Died handler (source pins).
-- Subject: { load, stats, weapon, armor, rows, read, listAll }. No Studio execution.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local LADDER = { "Normal", "Veteran", "Elite", "Boss" }
local BAD_UNITS = { 0 / 0, math.huge, -math.huge, -0.1, 1, "0.5", false } :: { any }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function occurrences(text: string, needle: string): number
	local count, at = 0, 1
	while true do
		local first, last = string.find(text, needle, at, true)
		if not first then
			return count
		end
		count += 1
		at = (last :: number) + 1
	end
end

local function slice(text: string, first: string, last: string): string
	local from = string.find(text, first, 1, true)
	check(from, "anchor not found: " .. first)
	local _, to = string.find(text, last, from :: number, true)
	check(to, "anchor not found: " .. last)
	return string.sub(text, from :: number, to)
end

-- { template, min, max } of every archetype in the server source.
local function lootRanges(s: any): { { template: string, min: number, max: number } }
	local server = s.read(SERVER)
	local out = {}
	for body in string.gmatch(server, "\nlocal [A-Z]+ = {\n(\tTemplate = .-)\n}") do
		local template = string.match(body, 'Template = "(%w+)"')
		local min = tonumber(string.match(body, "LootMin = (%d+),"))
		local max = tonumber(string.match(body, "LootMax = (%d+),"))
		check(template and min and max, "archetype without a loot range: " .. body)
		table.insert(out, { template = template :: string, min = min :: number, max = max :: number })
	end
	-- Nothing was skipped by the pattern.
	check(#out == select(2, string.gsub(server, "\n%s*LootMin = ", "")), "every LootMin parsed")
	check(#out == select(2, string.gsub(server, "\n%s*LootMax = ", "")), "every LootMax parsed")
	return out
end

local cases: { Case } = {
	{
		name = "rankloot: for the same roll the count rises strictly with rank for every archetype in the source",
		run = function(s)
			local loot = s.load()
			local seen: { [string]: boolean } = {}
			for _, range in lootRanges(s) do
				seen[range.template] = true
				local lowest, highest = math.huge, -math.huge
				for i = 0, 99 do
					local u = i / 100
					local last = 0
					for _, rank in LADDER do
						local count = loot.rollCount(range.min, range.max, u, rank)
						check(count > last, `{range.template} {rank} at {u}: {count} after {last}`)
						last = count
					end
					local normal = loot.rollCount(range.min, range.max, u, "Normal")
					lowest, highest = math.min(lowest, normal), math.max(highest, normal)
				end
				check(
					lowest == range.min and highest == range.max,
					"Normal covers the range: " .. range.template
				)
			end
			for template in s.stats.Templates do
				check(seen[template], "no archetype parsed for " .. template)
			end
		end,
	},
	{
		name = "rankloot: proposal values, and exactly the ranks of EnemyStats",
		run = function(s)
			local loot = s.load()
			local want: { [string]: { number } } =
				{ Normal = { 0, 1 }, Veteran = { 1, 1.5 }, Elite = { 2, 3 }, Boss = { 4, 3 } }
			for rank, values in want do
				check(loot.RANKS[rank].countBonus == values[1], "bonus " .. rank)
				check(loot.RANKS[rank].chanceScale == values[2], "scale " .. rank)
				check(s.stats.Ranks[rank], "not in EnemyStats: " .. rank)
			end
			for rank in s.stats.Ranks do
				check(want[rank], "no loot values for " .. rank)
			end
			for rank in loot.RANKS do
				check(want[rank], "extra rank " .. rank)
			end
			check(#loot.validate(s.stats.Ranks) == 0, table.concat(loot.validate(s.stats.Ranks), "; "))
		end,
	},
	{
		name = "rankloot: the unchanged weapon and armor gates drop at chance x scale",
		run = function(s)
			local loot = s.load()
			local steps = 10000
			local function drops(roll: (number) -> string?, rank: any): number
				local count = 0
				for i = 0, steps - 1 do
					local u = loot.scaleChanceRoll((i + 0.5) / steps, rank)
					check(u >= 0 and u < 1, "gate argument in range")
					if roll(u) ~= nil then
						count += 1
					end
				end
				return count
			end
			local function weapon(u: number): string?
				return s.weapon.rollEnemyDrop("Goblin", s.rows, u, 0.5, nil, 0.5)
			end
			local function armor(u: number): string?
				return s.armor.rollEnemyDrop("Goblin", u, 0.5)
			end
			local gates: { { name: string, roll: (number) -> string?, chance: number } } = {
				{ name = "weapon", roll = weapon, chance = s.weapon.DROP_CHANCE.goblin },
				{ name = "armor", roll = armor, chance = s.armor.DROP_CHANCE.Goblin },
			}
			for _, gate in ipairs(gates) do
				local name, roll, chance = gate.name, gate.roll, gate.chance
				for _, rank in LADDER do
					local want = steps * chance * loot.RANKS[rank].chanceScale
					local got = drops(roll, rank)
					check(math.abs(got - want) <= 1, `{name} {rank}: {got}, expected {want}`)
				end
				check(math.abs(drops(roll, nil) - steps * chance) <= 1, name .. " without a rank")
			end
		end,
	},
	{
		name = "rankloot: unknown rank and invalid u or range fail closed, the count limit always holds",
		run = function(s)
			local loot = s.load()
			for _, rank in { "Champion", "", 3, false, {} } :: { any } do
				check(loot.rollCount(1, 3, 0.999, rank) == 3, "no bonus for " .. tostring(rank))
				check(loot.scaleChanceRoll(0.6, rank) == 0.6, "no scale for " .. tostring(rank))
			end
			check(loot.rollCount(1, 3, 0.999, nil) == 3 and loot.scaleChanceRoll(0.6, nil) == 0.6, "nil rank")
			for _, bad in BAD_UNITS do
				check(loot.rollCount(2, 4, bad, "Boss") == 2, "count for u " .. tostring(bad))
				local gate = loot.scaleChanceRoll(bad, "Boss")
				check(gate == 1, "gate for u " .. tostring(bad))
				check(s.weapon.rollEnemyDrop("Goblin", s.rows, gate, 0, nil, 0) == nil, "no weapon")
				check(s.armor.rollEnemyDrop("Goblin", gate, 0) == nil, "no armor")
			end
			check(loot.rollCount(2, 4, nil, "Boss") == 2 and loot.scaleChanceRoll(nil, "Boss") == 1, "nil u")
			for _, bad in { 0 / 0, math.huge, -math.huge, 0, -1, 1.5, "2", false } :: { any } do
				check(loot.rollCount(bad, 3, 0, "Boss") == 0, "min " .. tostring(bad))
				check(loot.rollCount(1, bad, 0, "Boss") == 0, "max " .. tostring(bad))
			end
			check(loot.rollCount(3, 2, 0, "Boss") == 0, "min above max")
			check(loot.MAX_COUNT == 50, "limit value")
			check(loot.rollCount(49, 49, 0, "Boss") == 50, "bonus is limited")
			check(loot.rollCount(1, 1e9, 0.999, nil) == 50, "base is limited")
			check(loot.rollCount(60, 70, 0 / 0, "Boss") == 50, "fallback is limited")
			loot.RANKS.Boss.countBonus = 1e6
			check(loot.rollCount(1, 1, 0, "Boss") == 50, "a wrong bonus is limited")
		end,
	},
	{
		name = "rankloot: validate reports bad values and rank mismatches",
		run = function(s)
			local function reports(change: (any) -> (), text: string)
				local loot = s.load()
				change(loot)
				local problems = table.concat(loot.validate(s.stats.Ranks), "; ")
				check(string.find(problems, text, 1, true), `expected "{text}", got "{problems}"`)
			end
			for _, bad in { -1, 0.5, 0 / 0, math.huge, "1" } :: { any } do
				reports(function(loot)
					loot.RANKS.Elite.countBonus = bad
				end, "count bonus must be a non-negative integer: Elite")
			end
			for _, bad in { 0, 0.5, -1, 0 / 0, math.huge, "3" } :: { any } do
				reports(function(loot)
					loot.RANKS.Elite.chanceScale = bad
				end, "chance scale must be finite and at least 1: Elite")
			end
			reports(function(loot)
				loot.RANKS.Elite = nil
			end, "no loot row for rank Elite")
			reports(function(loot)
				loot.RANKS.Champion = { countBonus = 1, chanceScale = 1 }
			end, "unknown rank: Champion")
			reports(function(loot)
				loot.MAX_COUNT = math.huge
			end, "count limit")
			check(#s.load().validate(nil) == 1, "no rank list")
		end,
	},
	{
		name = "rankloot wiring: server rank only, gated at start, no extra rolls (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			local gate = slice(server, "local rankLootOk = true", "\nend\n")
			check(string.find(gate, "EnemyRankLoot.validate(EnemyStats.Ranks)", 1, true), "validated")
			check(string.find(gate, "\t\trankLootOk = false\n", 1, true), "fails closed")
			check(occurrences(server, "rankLootOk") == 3, "flag: declared, cleared, read once")
			local make = slice(server, "local function makeEnemy(config, position, post)", "\nend\n")
			check(
				string.find(
					make,
					"local lootRank = if rankLootOk then applied.stats.rank else nil\n",
					1,
					true
				),
				"rank from the resolved stats"
			)
			check(occurrences(server, "lootRank") == 5, "rank: declared once, used by the four rolls")
			check(occurrences(server, 'GetAttribute("Rank")') == 0, "the Rank attribute is never read back")
			local died = slice(make, "humanoid.Died:Connect(function()", "model:Destroy()")
			check(occurrences(died, "EnemyRankLoot.rollCount(") == 1, "one count roll")
			check(occurrences(died, "EnemyRankLoot.scaleChanceRoll(") == 3, "weapon, armor and supply chance")
			-- count, weapon chance, pick, people, armor chance, armor pick, supply chance
			check(occurrences(died, "math.random(") == 7, "no extra rolls")
			check(occurrences(died, "SurvivorCorePort.addUpTo(") == 3, "no extra grants")
		end,
	},
	{
		name = "rankloot wiring: only the server-stamped last damager is paid, no remote reaches the roll (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			local died = slice(server, "\tlocal looted = false\n", "model:Destroy()")
			local last = 0
			for _, needle in
				{
					"if looted then\n\t\t\treturn",
					"looted = true",
					'local killerId = model:GetAttribute("LastDamagerUserId")',
					"local killer = killerId and Players:GetPlayerByUserId(killerId)",
					"if killer then",
					"EnemyRankLoot.rollCount(",
					"EnemyRankLoot.scaleChanceRoll(",
				}
			do
				local at = string.find(died, needle, 1, true)
				check(at and at > last, "missing or out of order: " .. needle)
				last = at :: number
			end
			check(occurrences(died, "killer = ") == 1, "the killer is set once")

			local writers, users = {}, {}
			for _, path in s.listAll("src") do
				local source = s.read(path)
				if string.find(source, 'SetAttribute%(%s*"LastDamagerUserId"') then
					table.insert(writers, path)
				end
				if
					string.find(source, "EnemyRankLoot", 1, true)
					and path ~= "src/server/EnemyRankLoot.luau"
				then
					table.insert(users, path)
				end
			end
			check(table.concat(writers, ",") == "src/server/EldoriaSurvivorCorePort.luau", "one writer")
			check(table.concat(users, ",") == SERVER, "one user: " .. table.concat(users, ","))
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			check(occurrences(port, 'SetAttribute("LastDamagerUserId"') == 1, "one write")
			local probe = slice(port, "local damageProbe = {", "\n}\n")
			check(
				string.find(
					probe,
					'stamp = function(model, userId)\n\t\tmodel:SetAttribute("LastDamagerUserId", userId)',
					1,
					true
				),
				"written by the damage probe"
			)
			check(
				string.find(
					probe,
					'if typeof(source) == "Instance" and source:IsA("Player") then\n\t\t\treturn source.UserId',
					1,
					true
				),
				"the id comes from the Player instance"
			)

			local make = slice(server, "local function makeEnemy(config, position, post)", "\nend\n")
			for _, needle in { "OnServerEvent", "OnServerInvoke", "Remotes", "RemoteEvent", "RemoteFunction" } do
				check(occurrences(make, needle) == 0, "makeEnemy contains " .. needle)
			end
			check(
				occurrences(make, "EnemyRankLoot.") == occurrences(server, "EnemyRankLoot.") - 1,
				"rolls only here"
			)
		end,
	},
}

table.insert(cases, {
	name = "enemy loot: bandits and all three raider peoples drop the gold item",
	run = function(s)
		local server = s.read(SERVER)
		for _, template in ipairs({ "Bandit", "OrcRaider", "ElfRogue", "DwarfOutlaw" }) do
			local body = slice(server, '\tTemplate = "' .. template .. '",', "LootMax = ")
			check(string.find(body, '\tLoot = "BanditCoin",', 1, true), template .. " drops gold")
		end
	end,
})

return cases
