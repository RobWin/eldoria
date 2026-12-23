--!strict
-- Tests for src/server/EnemyStats.luau (server-only, unwired). Subject: { stats, adapter, enemies }.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local BASE = { Health = 60, Damage = 12, WalkSpeed = 14, Defence = 10 }
local MID = { 0.5, 0.5, 0.5, 0.5, 0, 0 }
local STATS = { "Health", "Damage", "WalkSpeed", "Defence" }

local function resolve(s: any, race: any, role: any, rank: any, rolls: any?): any
	local value, ok, code = s.stats.resolve(BASE, { race = race, role = role, rank = rank }, rolls or MID)
	check(ok, `{race}/{role}/{rank}: {code}`)
	return value
end

local function rollsFor(s: any, campSeed: number, index: number): { number }
	local seed, ok = s.stats.seedFor(campSeed, index)
	check(ok, "seed")
	return s.stats.rolls(seed)
end

local function close(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

local function combinations(s: any, visit: (string, string, string) -> ())
	for race in pairs(s.stats.Races) do
		for role in pairs(s.stats.Roles) do
			for rank in pairs(s.stats.Ranks) do
				visit(race, role, rank)
			end
		end
	end
end

local cases: { Case } = {
	{
		name = "enemystats: every race x role x rank stays within spread, caps and limits",
		run = function(s)
			local count = 0
			combinations(s, function(race, role, rank)
				count += 1
				local mid = resolve(s, race, role, rank)
				for _, u in { 0, 0.999999 } do
					local edge = resolve(s, race, role, rank, { u, u, u, u, 0, 0 })
					for _, stat in STATS do
						local ratio = edge.raw[stat] / mid.raw[stat]
						check(
							ratio >= 0.9 - 1e-9 and ratio <= 1.1 + 1e-9,
							`{race}/{role}/{rank} spread {stat}`
						)
						local range = s.stats.LIMITS[stat]
						check(
							edge[stat] >= range.min and edge[stat] <= range.max,
							`{race}/{role}/{rank} limit {stat}`
						)
					end
					if rank ~= "Boss" then
						check(edge.Health <= 3 * BASE.Health, "health cap")
						check(edge.WalkSpeed <= BASE.WalkSpeed * 1.15, "speed cap")
					end
				end
			end)
			check(count == 5 * 3 * 4, "combinations: " .. count)
		end,
	},
	{
		name = "enemystats: factors give the race and rank tendencies",
		run = function(s)
			local human = resolve(s, "Human", "brawler", "Normal")
			local orc = resolve(s, "Orc", "brawler", "Normal")
			local elf = resolve(s, "Elf", "brawler", "Normal")
			local dwarf = resolve(s, "Dwarf", "brawler", "Normal")
			check(close(human.raw.Health, 60 * 1.1), "human brawler health")
			check(close(human.raw.Defence, 15), "defence is base plus points")
			check(orc.raw.Health > human.raw.Health and orc.raw.Damage > human.raw.Damage, "orc tougher")
			check(orc.raw.WalkSpeed < human.raw.WalkSpeed, "orc slower")
			check(elf.raw.WalkSpeed > human.raw.WalkSpeed and elf.raw.Health < human.raw.Health, "elf")
			check(
				dwarf.raw.Defence > human.raw.Defence and dwarf.raw.WalkSpeed < human.raw.WalkSpeed,
				"dwarf"
			)
			local veteran = resolve(s, "Human", "brawler", "Veteran")
			check(close(veteran.raw.Health, human.raw.Health * 1.3), "veteran health")
			check(close(veteran.raw.Damage, human.raw.Damage), "veteran damage")
			local elite, ok = s.stats.resolve(
				BASE,
				{ race = "Human", role = "brawler", rank = "Elite", traits = { "swift" } },
				MID
			)
			check(ok, "elite")
			check(close(elite.raw.Health, human.raw.Health * 1.8), "elite health")
			check(close(elite.raw.Damage, human.raw.Damage * 1.25), "elite damage")
		end,
	},
	{
		name = "enemystats: missing Defence counts as zero",
		run = function(s)
			local value, ok = s.stats.resolve(
				{ Health = 60, Damage = 12, WalkSpeed = 14 },
				{ race = "Neutral", role = "brawler", rank = "Normal" },
				MID
			)
			check(ok and value.Defence == 0, "defence")
		end,
	},
	{
		name = "enemystats: caps cut non-bosses, absolute limits cut bosses",
		run = function(s)
			local high = { 0.999999, 0.999999, 0.999999, 0.999999, 0, 0 }
			local elite, ok = s.stats.resolve(
				BASE,
				{ race = "Orc", role = "guard", rank = "Elite", traits = { "tough" } },
				high
			)
			check(ok and elite.raw.Health > 180 and elite.Health == 180, "health cap 3x")
			local fast = s.stats.resolve(
				BASE,
				{ race = "Elf", role = "skirmisher", rank = "Elite", traits = { "swift" } },
				high
			)
			check(fast.raw.WalkSpeed > 14 * 1.15 and close(fast.WalkSpeed, 14 * 1.15), "speed cap 15%")
			local boss, bossOk = s.stats.resolve(
				{ Health = 1000, Damage = 100, WalkSpeed = 30, Defence = 100 },
				{ race = "Orc", role = "brawler", rank = "Boss" },
				high
			)
			check(bossOk, "boss")
			for _, stat in STATS do
				check(boss[stat] == s.stats.LIMITS[stat].max, "boss limit " .. stat)
			end
		end,
	},
	{
		name = "enemystats: same seed gives identical stats; ten bandits of one camp differ",
		run = function(s)
			local template = s.stats.Templates.Bandit
			local seen = { Damage = {}, Defence = {}, WalkSpeed = {} } :: any
			local differs = false
			for index = 1, 10 do
				local a = resolve(s, template.race, template.role, "Normal", rollsFor(s, 4711, index))
				local b = resolve(s, template.race, template.role, "Normal", rollsFor(s, 4711, index))
				for _, stat in STATS do
					check(a[stat] == b[stat] and a.raw[stat] == b.raw[stat], "deterministic " .. stat)
				end
				for stat, values in pairs(seen) do
					values[a[stat]] = true
					local first = next(values)
					if next(values, first) ~= nil then
						differs = true
					end
				end
			end
			check(differs, "ten bandits are identical")
		end,
	},
	{
		name = "enemystats: PRNG golden values",
		run = function(s)
			-- Computed by an independent Python implementation of the same mixing.
			check(s.stats.seedFor(12345, 1) == 1208369647, "seed 1")
			check(s.stats.seedFor(12345, 2) == 3203393912, "seed 2")
			check(s.stats.seedFor(-7, 1) == 4294555055, "negative camp seed")
			local function golden(seed: number, stream: number, word: number)
				check(s.stats.unit(seed, stream) == word / 4294967296, `unit({seed}, {stream})`)
			end
			golden(0, 1, 3736168440)
			golden(12345, 6, 1949777717)
			golden(-1, 100, 1704278255)
			golden(2 ^ 40 + 3, 2, 4078245578)
			local rolls = s.stats.rolls(12345)
			check(#rolls == s.stats.ROLL_COUNT and rolls[6] == 1949777717 / 4294967296, "rolls")
		end,
	},
	{
		name = "enemystats: template keys equal Adapter.ENEMY_TEMPLATES and all resolve",
		run = function(s)
			local listed = {}
			for _, id in ipairs(s.adapter.ENEMY_TEMPLATES) do
				listed[id] = true
				local template = s.stats.Templates[id]
				check(template, "unmapped " .. id)
				resolve(s, template.race, template.role, "Normal")
			end
			for id in pairs(s.stats.Templates) do
				check(listed[id], "unknown template " .. id)
			end
			check(s.stats.Templates.Bandit.race == "Human", "bandits are human")
		end,
	},
	{
		name = "enemystats: traits per rank, rolled traits are distinct, boss data is valid",
		run = function(s)
			for rank, data in pairs(s.stats.Ranks) do
				for _, u in { 0, 0.5, 0.999999 } do
					local value = resolve(s, "Human", "guard", rank, { 0.5, 0.5, 0.5, 0.5, u, u })
					check(#value.traits == data.traits, "count " .. rank)
					check(data.traits < 2 or value.traits[1] ~= value.traits[2], "distinct")
				end
			end
			for id, boss in pairs(s.stats.Bosses) do
				check(type(boss.name) == "string" and boss.name ~= "", "name " .. id)
				local template = s.stats.Templates[boss.template]
				local value, ok, code = s.stats.resolve(
					BASE,
					{ race = template.race, role = template.role, rank = "Boss", traits = boss.traits },
					MID
				)
				check(ok, `{id}: {code}`)
				check(value.traits ~= boss.traits, "traits are copied")
			end
		end,
	},
	{
		name = "enemystats: boss entries match the RealmEnemies bosses in both directions",
		run = function(s)
			local camps = {}
			for i = 1, 3 do
				camps[i] = { x = i, z = 0, boss = true, spawns = { { x = i, y = 0, z = 0 } } }
			end
			local placed: { [string]: string } = {}
			for _, camp in ipairs(s.enemies.roster(camps)) do
				local boss = camp.enemies[1].boss
				check(boss, "boss camp without boss")
				placed[boss.Name] = boss.kind
			end
			local listed: { [string]: string } = {}
			for id, boss in pairs(s.stats.Bosses) do
				check(listed[boss.name] == nil, "duplicate name " .. id)
				listed[boss.name] = boss.template
				check(placed[boss.name] == boss.template, "not in RealmEnemies: " .. id)
			end
			for name, kind in pairs(placed) do
				check(listed[name] == kind, "not in EnemyStats: " .. name)
			end
		end,
	},
	{
		name = "enemystats: rejects unknown ids, bad traits, bad and non-finite input",
		run = function(s)
			local good = { race = "Human", role = "guard", rank = "Normal" }
			local function rejected(code: string, base: any, spec: any, rolls: any)
				local value, ok, got = s.stats.resolve(base, spec, rolls)
				check(value == nil and ok == false and got == code, `want {code}, got {got}`)
			end
			local function with(field: string, v: any): any
				local spec: any = table.clone(good)
				spec[field] = v
				return spec
			end
			rejected("unknown_race", BASE, with("race", "Troll"), MID)
			rejected("unknown_race", BASE, with("race", nil), MID)
			rejected("unknown_role", BASE, with("role", "archer"), MID)
			rejected("unknown_rank", BASE, with("rank", "Champion"), MID)
			rejected("trait_count", BASE, with("traits", { "tough" }), MID)
			local elite = with("rank", "Elite")
			elite.traits = { "vampiric" }
			rejected("unknown_trait", BASE, elite, MID)
			elite.traits = "tough"
			rejected("bad_traits", BASE, elite, MID)
			local boss = with("rank", "Boss")
			boss.traits = { "tough", "tough" }
			rejected("duplicate_trait", BASE, boss, MID)
			rejected("bad_spec", BASE, nil, MID)
			rejected("bad_base", nil, good, MID)
			for _, stat in STATS do
				for _, bad in { 0 / 0, math.huge, -math.huge, -1, "1" :: any } do
					local base: any = table.clone(BASE)
					base[stat] = bad
					rejected("bad_base", base, good, MID)
				end
			end
			rejected("bad_roll", BASE, good, nil)
			rejected("bad_roll", BASE, good, { 0.5, 0.5, 0.5, 0.5, 0 })
			for _, bad in { 1, -0.1, 0 / 0, math.huge } do
				rejected("bad_roll", BASE, good, { 0.5, 0.5, bad, 0.5, 0, 0 })
			end
			for _, args in { { 0 / 0, 1 }, { 1.5, 1 }, { 1, 0 }, { 1, math.huge } } do
				local seed, ok = s.stats.seedFor(args[1], args[2])
				check(seed == nil and not ok, "bad seed input")
			end
		end,
	},
	{
		name = "enemystats: inputs and tables are not mutated",
		run = function(s)
			local base = { Health = 60, Damage = 12, WalkSpeed = 14 }
			local traits = { "tough", "swift" }
			local spec = { race = "Human", role = "guard", rank = "Boss", traits = traits }
			local rolls = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 }
			local _, ok = s.stats.resolve(base, spec, rolls)
			check(ok, "resolve")
			check(base.Health == 60 and base.Damage == 12 and base.WalkSpeed == 14, "base")
			check((base :: any).Defence == nil, "no Defence added")
			check(spec.traits == traits and traits[1] == "tough" and #traits == 2, "spec")
			check(rolls[1] == 0.1 and rolls[5] == 0.5 and #rolls == 6, "rolls")
			check(s.stats.Races.Human.health == 1 and s.stats.Ranks.Boss.health == 4, "tables")
		end,
	},
	{
		name = "enemystats: rank roll follows the weights and never yields a boss",
		run = function(s)
			local seen: { [string]: number } = {}
			for i = 0, 999 do
				local rank, ok = s.stats.rankRoll(i / 1000)
				check(ok, "rank")
				seen[rank] = (seen[rank] or 0) + 1
			end
			check(seen.Normal == 800 and seen.Veteran == 150 and seen.Elite == 50, "weights")
			check(seen.Boss == nil, "boss rolled")
			for _, bad in { 1, -1, 0 / 0 } do
				local rank, ok, code = s.stats.rankRoll(bad)
				check(rank == nil and not ok and code == "bad_roll", "bad roll")
			end
		end,
	},
}

return cases
