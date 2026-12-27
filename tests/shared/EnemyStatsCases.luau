--!strict
-- Tests for src/server/EnemyStats.luau, its wiring in makeEnemy (source pins) and the defence step of
-- Adapter.wrapDamage. Subject: { stats, adapter, enemies, core, read }. No Studio execution.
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

-- The archetypes of EldoriaServer by Template, read from the source.
local function archetypes(s: any): { [string]: any }
	local out = {}
	local server = s.read("src/server/EldoriaServer.server.luau")
	local pattern =
		'Template = "(%w+)",\n\tName = "([^"]+)",\n\tHealth = (%d+),\n\tDamage = ([%d%.]+),\n\tWalkSpeed = (%d+),'
	for template, name, health, damage, speed in string.gmatch(server, pattern) do
		out[template] = {
			Template = template,
			Name = name,
			Health = tonumber(health),
			Damage = tonumber(damage),
			WalkSpeed = tonumber(speed),
		}
	end
	return out
end

-- Wraps a recording raw damage function `wraps` times with the real EquipmentCore formula and returns the
-- damage that reaches it. A player source is { userId, mult }.
local function dealt(s: any, amount: number, defence: any, source: any, wraps: number?): number
	local received = -1
	local calls = 0
	local fn: any = function(_model: any, value: number, _source: any)
		received = value
		calls += 1
	end
	for _ = 1, wraps or 1 do
		fn = s.adapter.wrapDamage(fn, {
			playerUserId = function(from: any): number?
				return from and from.userId
			end,
			damageMult = function(from: any): any
				return from.mult
			end,
			isAlive = function(): boolean
				return true
			end,
			stamp = function() end,
			defence = function(model: any): any
				return model.Defence
			end,
			mitigate = s.core.mitigate,
		})
	end
	fn({ Defence = defence }, amount, source)
	check(calls == 1, "one raw damage call")
	return received
end

local cases: { Case } = {
	{
		name = "enemystats: seedForPosition takes negative and zero integers and rejects the rest",
		run = function(s)
			local seen: { [number]: boolean } = {}
			for _, at in
				{ { 0, 0 }, { -1, 0 }, { 0, -1 }, { 1, 0 }, { 0, 1 }, { -140, -730 }, { -730, -140 } }
			do
				local seed, ok = s.stats.seedForPosition(at[1], at[2])
				check(ok and seed % 1 == 0 and seed >= 0 and seed < 4294967296, "32-bit seed")
				check(seed == s.stats.seedForPosition(at[1], at[2]), "deterministic")
				check(not seen[seed], "distinct seeds")
				seen[seed] = true
			end
			for _, bad in { 0.5, 0 / 0, math.huge, "1" :: any } do
				local seed, ok, code = s.stats.seedForPosition(bad, 0)
				check(seed == nil and not ok and code == "bad_position", "x")
				seed, ok, code = s.stats.seedForPosition(0, bad)
				check(seed == nil and not ok and code == "bad_position", "z")
			end
		end,
	},
	{
		name = "enemystats: a boss keeps its configured numbers, only the spread applies",
		run = function(s)
			local list = archetypes(s)
			local bosses = {}
			for i = 1, 3 do
				bosses[i] = { x = i, z = 0, boss = true, spawns = { { x = i, y = 0, z = 0 } } }
			end
			local captain = nil
			for _, camp in ipairs(s.enemies.roster(bosses)) do
				local config = s.enemies.config(list, camp.enemies[1])
				if config.Name == "Bandit Captain" then
					captain = config
				end
				local swift = if config.Name == "Goblin Warlord" then 1.1 else 1
				for seed = 1, 200 do
					local applied, ok, code = s.stats.applyTo(config, seed)
					check(ok, tostring(code))
					local stats = applied.stats
					check(stats.rank == "Boss" and #stats.traits == 2, "boss rank and traits")
					check(close(stats.raw.Health, config.Health * stats.spread.Health), "health factor 1")
					check(close(stats.raw.Damage, config.Damage * stats.spread.Damage), "damage factor 1")
					check(
						close(stats.raw.WalkSpeed, config.WalkSpeed * swift * stats.spread.WalkSpeed),
						"speed only by swift"
					)
				end
			end
			check(captain and captain.Health == 270 and captain.Damage == 18, "captain base")
			for seed = 1, 200 do
				local applied = s.stats.applyTo(captain, seed)
				check(applied.config.Health >= 243 and applied.config.Health <= 297, "270 +-10%")
				local raw = applied.stats.raw.Damage
				check(raw >= 16.2 and raw <= 19.8, "18 +-10%")
				check(math.abs(applied.config.Damage - raw) <= 0.5, "whole number")
				check(applied.config.Defence >= 4 and applied.config.Defence <= 6, "human defence points")
			end
		end,
	},
	{
		name = "enemystats: applyTo copies the archetype, rolls the rank by seed and rejects unknown enemies",
		run = function(s)
			local bandit = archetypes(s).Bandit
			local before = table.clone(bandit)
			local ranks: { [string]: boolean } = {}
			for seed = 1, 300 do
				local applied, ok = s.stats.applyTo(bandit, seed)
				check(ok and applied.config ~= bandit, "copy")
				check(applied.config.Name == "Bandit" and applied.config.Template == "Bandit", "other fields")
				for _, stat in STATS do
					check(applied.config[stat] == applied.stats[stat], stat)
				end
				check(applied.stats.rank == s.stats.applyTo(bandit, seed).stats.rank, "same seed, same rank")
				ranks[applied.stats.rank] = true
			end
			check(ranks.Normal and ranks.Veteran and ranks.Elite and not ranks.Boss, "rolled ranks")
			for key, value in pairs(before) do
				check(bandit[key] == value, "archetype changed: " .. key)
			end
			check(bandit.Defence == nil, "archetype got a Defence")

			local function rejected(code: string, config: any, seed: any)
				local value, ok, got = s.stats.applyTo(config, seed)
				check(value == nil and ok == false and got == code, `want {code}, got {got}`)
			end
			local function with(field: string, value: any): any
				local config: any = table.clone(bandit)
				config[field] = value
				return config
			end
			rejected("bad_base", nil, 1)
			rejected("bad_seed", bandit, nil)
			rejected("bad_base", with("Health", 0 / 0), 1)
			rejected("unknown_template", with("Template", "Dragon"), 1)
			rejected("unknown_boss", with("Boss", true), 1)
		end,
	},
	{
		name = "enemystats: every enemy of the camp rosters resolves from its floored position",
		run = function(s)
			local list = archetypes(s)
			local camps = {}
			for i = 1, 30 do -- all packs with all pack sizes; every fifth camp has a boss
				local spawns = {}
				for n = 1, 4 do
					spawns[n] = { x = -200.7 + i * 13.3, y = 5, z = 90.4 - n * 40.6 }
				end
				camps[i] = { x = i, z = 0, boss = i % 5 == 0, spawns = spawns }
			end
			local count, bosses = 0, 0
			for _, camp in ipairs(s.enemies.roster(camps)) do
				for _, enemy in ipairs(camp.enemies) do
					local seed = s.stats.seedForPosition(math.floor(enemy.x), math.floor(enemy.z))
					local applied, ok, code = s.stats.applyTo(s.enemies.config(list, enemy), seed)
					check(ok, `{enemy.kind}: {code}`)
					check((applied.stats.rank == "Boss") == (enemy.boss ~= nil), "boss rank only for bosses")
					count += 1
					bosses += if enemy.boss then 1 else 0
				end
			end
			check(count >= 60 and bosses == 6, `{count} enemies, {bosses} bosses`)
			for _, id in ipairs(s.adapter.ENEMY_TEMPLATES) do
				local _, ok, code = s.stats.applyTo(list[id], 1)
				check(ok, `{id}: {code}`)
			end
		end,
	},
	{
		name = "enemy defence: reduces every source once, after the race multiplier, with the armor formula",
		run = function(s)
			local orc = { userId = 1, mult = 1.25 }
			for _, wraps in { 1, 2 } do
				check(close(dealt(s, 10, 25, orc, wraps), s.core.mitigate(13, 25)), "after DamageMult, once")
				check(close(dealt(s, 10, 25, nil, wraps), s.core.mitigate(10, 25)), "source without a player")
			end
			check(dealt(s, 10, 25, orc) < 13, "damage is reduced")
			for _, none in { 0, -5, 0 / 0, math.huge, "20" :: any } do
				check(dealt(s, 10, none, orc) == 13, "no reduction for " .. tostring(none))
			end
			check(dealt(s, 10, nil, orc) == 13, "no Defence attribute")
			local least = 1 - s.core.MAX_REDUCTION
			check(dealt(s, 100, 1e12, nil) >= 100 * least - 1e-6, "huge defence is capped")
			for _, bad in { 0 / 0, -10 } do
				check(dealt(s, bad, 25, nil) == 0, "invalid damage never deals or heals")
			end
		end,
	},
	{
		name = "enemystats wiring: makeEnemy applies a copy before building, clients send no damage (source pins)",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local from =
				string.find(server, "local function makeEnemy(config, position, post)", 1, true) :: number
			local make = string.sub(server, from, string.find(server, "\nend\n", from, true) :: number)
			local last = 0
			for _, needle in
				{
					"EnemyStats.seedForPosition(math.floor(position.X), math.floor(position.Z))",
					"EnemyStats.applyTo(config, seed)",
					"if not warnedEnemyStats[enemyName] then",
					"config = applied.config",
					"VisualAssets.GetCreature(",
					"humanoid.MaxHealth = config.Health",
					'model:SetAttribute("Defence", config.Defence)',
					'model:SetAttribute("Rank", applied.stats.rank)',
					'model:SetAttribute("DisplayName", config.Name)',
					'model:SetAttribute("Traits", table.concat(applied.stats.traits, ","))',
					"SurvivorCorePort.adoptEnemy(model, config, post)",
				}
			do
				local at = string.find(make, needle, 1, true)
				check(at and at > last, "missing or out of order: " .. needle)
				last = at :: number
			end
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			check(string.find(port, 'model:GetAttribute("Defence")', 1, true), "probe reads Defence")
			check(string.find(port, "mitigate = EquipmentCore.mitigate,", 1, true), "probe reuses mitigate")
			local combat = s.read("src/shared/SurvivorCore/systems/Combat.luau")
			check(
				string.find(
					combat,
					'Remotes.event("CombatSwing").OnServerEvent:Connect(function(player)\n\t\tonMeleeSwing(player)\n\tend)',
					1,
					true
				),
				"CombatSwing takes only the player"
			)
		end,
	},
	{
		name = "enemy stats wiring adds no connections or tasks",
		run = function(s)
			-- Plain-text pin, comments included. A span runs from `first` to the next `last`; a missing anchor fails.
			local function span(path: string, first: string?, last: string?): string
				local source = s.read(path)
				if not first or not last then
					return source
				end
				local from = string.find(source, first, 1, true)
				check(from, `anchor not found in {path}: {first}`)
				local _, to = string.find(source, last, from :: number, true)
				check(to, `anchor not found in {path}: {last}`)
				return string.sub(source, from :: number, to)
			end
			local spans = {
				EnemyStats = span("src/server/EnemyStats.luau"),
				makeEnemy = span(
					"src/server/EldoriaServer.server.luau",
					"EnemyStats.seedForPosition",
					"VisualAssets.GetCreature("
				),
				damageProbe = span(
					"src/server/EldoriaSurvivorCorePort.luau",
					"local damageProbe = {",
					"\n}\n"
				),
				resolveHit = span(
					"src/shared/Eldoria/SurvivorCoreAdapter.luau",
					"function Adapter.resolveHit(",
					"\nend\n"
				),
			}
			for name, text in pairs(spans) do
				for _, needle in { ":Connect(", "task.", "spawn(", "coroutine." } do
					check(not string.find(text, needle, 1, true), `{name} contains {needle}`)
				end
			end
		end,
	},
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
				{ Health = 2000, Damage = 100, WalkSpeed = 30, Defence = 100 },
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
			check(s.stats.Races.Human.health == 1 and s.stats.Ranks.Elite.health == 1.8, "tables")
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
	{
		name = "enemystats: config.Rank fixes a non-boss rank, anything else is refused and the roll stays the default",
		run = function(s)
			local bandit = archetypes(s).Bandit
			for seed = 1, 200 do
				local fixed: any = table.clone(bandit)
				fixed.Rank = "Normal"
				local applied, ok = s.stats.applyTo(fixed, seed)
				check(ok and applied.stats.rank == "Normal", "fixed Normal whatever the seed")
				check(#applied.stats.traits == 0, "Normal has no traits")
			end
			local veteran: any = table.clone(bandit)
			veteran.Rank = "Veteran"
			local applied = s.stats.applyTo(veteran, 7)
			check(applied.stats.rank == "Veteran", "Veteran")
			for _, bad in { "Boss", "boss", "Legend", "", 1, true, {} } :: { any } do
				local config: any = table.clone(bandit)
				config.Rank = bad
				local value, ok, code = s.stats.applyTo(config, 7)
				check(value == nil and ok == false and code == "bad_rank", "refused: " .. tostring(bad))
			end
			-- Without it the roll is unchanged; config.Boss keeps priority over a Rank.
			local ranks: { [string]: boolean } = {}
			for seed = 1, 300 do
				ranks[s.stats.applyTo(bandit, seed).stats.rank] = true
			end
			check(ranks.Normal and ranks.Veteran and ranks.Elite, "rolled ranks without config.Rank")
			local boss: any = table.clone(bandit)
			boss.Name, boss.Boss, boss.Rank = "Bandit Captain", true, "Normal"
			check(s.stats.applyTo(boss, 3).stats.rank == "Boss", "config.Boss wins")
		end,
	},
}

return cases
