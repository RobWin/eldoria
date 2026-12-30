--!strict
-- Tests for src/server/CampDirector.luau and src/server/RealmEnemies.luau (both pure) and a source guard for
-- their wiring in EldoriaServer. No Studio execution.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- A director over fake ports; `camps` are x positions on a line, each with `size` enemies 16 studs apart.
-- `guards` are the guard ids of the camps, by index.
local function setup(s: any, camps: { number }, size: number?, guards: { string }?): any
	local w: any =
		{ players = {}, t = 0, spawned = {}, despawned = {}, mode = "ok", attempts = 0, gaveUp = {} }
	local list = {}
	for campIndex, x in ipairs(camps) do
		local enemies = {}
		for index = 1, size or 2 do
			table.insert(enemies, { x = x, y = 10, z = index * 16, camp = x })
		end
		table.insert(
			list,
			{ x = x, z = 0, enemies = enemies, guard = if guards then guards[campIndex] else nil }
		)
	end
	w.director = s.director.new(list, {
		playerPositions = function()
			return w.players
		end,
		spawn = function(enemy: any): (any, boolean?)
			w.attempts += 1
			if w.mode == "permanent" then
				return nil, true
			elseif w.mode == "fail" then
				return nil, false
			elseif w.mode == "throw" then
				error("no template")
			end
			local handle = { enemy = enemy, alive = true }
			table.insert(w.spawned, handle)
			return handle, false
		end,
		isAlive = function(handle: any): boolean
			return handle.alive
		end,
		despawn = function(handle: any)
			table.insert(w.despawned, handle)
			handle.alive = false
		end,
		now = function()
			return w.t
		end,
		guardGivenUp = function(guard: string)
			table.insert(w.gaveUp, guard)
		end,
	})
	function w.kill(...: number)
		for _, index in ipairs({ ... }) do
			w.spawned[index].alive = false
		end
	end
	function w.at(x: number, z: number?)
		w.players = { { x = x, z = z or 0 } }
		w.director.step()
	end
	function w.alive(): number
		local n = 0
		for _, handle in ipairs(w.spawned) do
			n += if handle.alive then 1 else 0
		end
		return n
	end
	return w
end

local cases: { Case } = {
	{
		name = "camp director: dormant until 350 studs, spawns once, despawns only beyond 500",
		run = function(s)
			local w = setup(s, { 1000 })
			w.director.step()
			w.at(1000 - 360)
			expect(#w.spawned == 0, "dormant")
			w.at(1000 - 340)
			w.at(1000 - 300)
			expect(#w.spawned == 2, "once: " .. #w.spawned)
			w.at(1000 - 490)
			expect(w.alive() == 2, "kept between the radii")
			w.at(1000 - 510)
			expect(w.alive() == 0 and #w.despawned == 2, "despawned")
			w.at(1000 - 340)
			expect(w.alive() == 2, "survivors come back")
		end,
	},
	{
		name = "camp director: the dead stay dead for 600 s and never respawn while a player is near",
		run = function(s)
			local w = setup(s, { 1000 })
			w.at(700)
			w.spawned[1].alive = false
			w.at(700)
			w.t = 5000
			w.at(700)
			expect(#w.spawned == 2, "nothing while the player stays")
			w.spawned[2].alive = false
			w.at(700)
			w.at(0)
			w.t += 599
			w.at(700)
			expect(#w.spawned == 3, "only the earlier death is over: " .. #w.spawned)
			w.at(0)
			w.t += 2
			w.at(700)
			expect(w.alive() == 2, "both again")
		end,
	},
	{
		name = "camp director: at most two camps per step, nearest first; several players count",
		run = function(s)
			local w = setup(s, { 100, 200, 300 }, 1)
			w.at(0)
			expect(#w.spawned == 2, "two camps")
			expect(w.spawned[1].enemy.camp == 100 and w.spawned[2].enemy.camp == 200, "nearest first")
			w.at(0)
			expect(#w.spawned == 3, "the third follows")
			w.players = { { x = 5000, z = 0 }, { x = 100, z = 0 } }
			w.director.step()
			expect(w.alive() == 3, "one near player keeps the camps")
		end,
	},
	{
		name = "camp director: no enemy is created within 60 studs of a player",
		run = function(s)
			local w = setup(s, { 0 }, 5) -- enemies at z = 16 .. 80
			w.at(0, 0)
			expect(#w.spawned == 2, "only the two beyond 60 studs: " .. #w.spawned)
			for _, handle in ipairs(w.spawned) do
				expect(handle.enemy.z >= 60)
			end
			w.at(0, 700)
			w.at(0, 300)
			expect(w.alive() == 5, "all when the camp is entered from afar")
		end,
	},
	{
		name = "camp director: failing spawns are retried on the next visit and then given up",
		run = function(s)
			for mode, expected in pairs({ permanent = 1, fail = 3, throw = 3 }) do
				local w = setup(s, { 0 }, 1)
				w.mode = mode
				for _ = 1, 6 do
					w.at(300)
					w.at(300)
					w.at(900)
				end
				expect(w.attempts == expected, mode .. ": " .. w.attempts)
			end
		end,
	},
	{
		name = "camp director: shutdown despawns what is alive",
		run = function(s)
			local w = setup(s, { 0 })
			w.at(300)
			w.director.shutdown()
			expect(w.alive() == 0)
		end,
	},
	{
		name = "guard camp: cleared only when every enemy was killed; dormant, unknown and partly killed are not",
		run = function(s)
			local w = setup(s, { 1000 }, 2, { "Wreck" })
			expect(not w.director.cleared("Wreck"), "dormant")
			expect(not w.director.cleared("Mound"), "unknown id")
			w.at(700)
			expect(not w.director.cleared("Wreck"), "alive")
			w.kill(1)
			w.at(700)
			expect(not w.director.cleared("Wreck"), "one is left")
			w.kill(2)
			w.at(700)
			expect(w.director.cleared("Wreck"), "all killed")
			expect(not setup(s, { 1000 }, 0).director.cleared(nil), "no id never matches a plain camp")
		end,
	},
	{
		name = "guard camp: a despawn alive stays locked, one after the fight stays open until the respawn",
		run = function(s)
			local w = setup(s, { 1000 }, 2, { "Wreck" })
			w.at(700)
			w.kill(1)
			w.at(700)
			w.at(0)
			expect(w.alive() == 0 and not w.director.cleared("Wreck"), "one left alive, then despawned")
			w.at(700)
			expect(#w.spawned == 3, "only the survivor returns")
			w.kill(3)
			w.at(700)
			expect(w.director.cleared("Wreck"), "the survivor was killed too")
			w.at(0)
			expect(w.director.cleared("Wreck"), "open while the camp is dormant")
			w.at(700)
			expect(w.director.cleared("Wreck") and #w.spawned == 3, "open again on an early return")
			w.t = 5000
			w.at(700)
			expect(w.director.cleared("Wreck") and #w.spawned == 3, "no respawn while the player stays")
			w.at(0)
			expect(w.director.cleared("Wreck"), "open until they are back")
			w.at(700)
			expect(#w.spawned == 5 and not w.director.cleared("Wreck"), "respawned: locked again")
		end,
	},
	{
		name = "guard camp: every camp of the same id counts; a camp without enemies is cleared",
		run = function(s)
			local w = setup(s, { 100, 200 }, 1, { "Wreck", "Wreck" })
			w.at(0)
			w.kill(1)
			w.at(0)
			expect(not w.director.cleared("Wreck"), "the second camp lives")
			w.kill(2)
			w.at(0)
			expect(w.director.cleared("Wreck"))
			expect(setup(s, { 100 }, 0, { "Wreck" }).director.cleared("Wreck"), "no enemy place: open")
		end,
	},
	{
		name = "guard camp: an enemy skipped for a near player appears later",
		run = function(s)
			local w = setup(s, { 0 }, 5, { "Wreck" }) -- enemies at z = 16 .. 80
			w.at(0, 0)
			expect(#w.spawned == 2, "two beyond 60 studs")
			w.kill(1, 2)
			w.at(0, 0)
			expect(not w.director.cleared("Wreck"), "three have not appeared yet")
			w.at(0, 200)
			expect(#w.spawned == 5, "the missing ones appear, the killed ones do not: " .. #w.spawned)
			w.kill(3, 4, 5)
			w.at(0, 200)
			expect(w.director.cleared("Wreck"))
		end,
	},
	{
		name = "plain camp: a late first step fills it once the player is beyond 60 studs",
		run = function(s)
			local w = setup(s, { 0 }, 5) -- enemies at z = 16 .. 80
			w.at(0, 0)
			expect(#w.spawned == 2, "two beyond 60 studs")
			w.t += 30
			w.at(0, 0)
			expect(#w.spawned == 2, "nothing near the player")
			w.at(0, 200)
			expect(#w.spawned == 5 and w.alive() == 5, "the skipped ones follow: " .. #w.spawned)
			for _ = 1, 3 do
				w.at(0, 200)
			end
			expect(w.attempts == 5, "each once: " .. w.attempts)

			local close = setup(s, { 0 }, 1) -- the only enemy at z = 16
			close.at(0, 16)
			close.at(0, 75)
			expect(close.attempts == 0, "59 studs is too near")
			close.at(0, 76)
			expect(close.alive() == 1, "60 studs is allowed")
		end,
	},
	{
		name = "plain camp: killed and failed slots are not retried",
		run = function(s)
			local w = setup(s, { 0 }, 5)
			w.at(0, 0)
			w.kill(1, 2)
			w.at(0, 200)
			expect(#w.spawned == 5 and w.alive() == 3, "only the skipped ones: " .. #w.spawned)
			w.t = 5000
			w.at(0, 200)
			expect(#w.spawned == 5, "the killed stay dead while the camp is active")

			for _, mode in { "fail", "throw", "permanent" } do
				local failed = setup(s, { 0 }, 1)
				failed.mode = mode
				failed.at(300)
				failed.mode = "ok"
				failed.t = 100
				failed.at(300)
				expect(failed.attempts == 1, mode .. ": " .. failed.attempts)

				local late = setup(s, { 0 }, 1)
				late.mode = mode
				late.at(0, 16)
				late.at(0, 200)
				late.mode = "ok"
				late.t = 100
				late.at(0, 200)
				expect(late.attempts == 1, "skipped, then " .. mode .. ": " .. late.attempts)
			end
		end,
	},
	{
		name = "guard camp: failed spawns wait 10 s, are given up after three and then no longer lock",
		run = function(s)
			local w = setup(s, { 0 }, 1, { "Wreck" })
			w.mode = "fail"
			w.at(300)
			for _ = 1, 9 do
				w.t += 1
				w.at(300)
			end
			expect(w.attempts == 1, "backoff: " .. w.attempts)
			w.t = 10
			w.at(300)
			expect(w.attempts == 2 and not w.director.cleared("Wreck") and #w.gaveUp == 0, "second try")
			w.t = 20
			w.at(300)
			expect(w.attempts == 3 and w.director.cleared("Wreck"), "given up")
			w.t = 100
			w.at(300)
			expect(w.attempts == 3 and #w.gaveUp == 1 and w.gaveUp[1] == "Wreck", "reported once")

			local recovered = setup(s, { 0 }, 1, { "Wreck" })
			recovered.mode = "throw"
			recovered.at(300)
			recovered.mode = "ok"
			recovered.t = 10
			recovered.at(300)
			expect(recovered.alive() == 1 and not recovered.director.cleared("Wreck"), "a late guard counts")

			local two = setup(s, { 0 }, 2, { "Wreck" })
			two.mode = "permanent"
			two.at(300)
			expect(#two.gaveUp == 1, "one report per camp")
			local plain = setup(s, { 0 }, 1)
			plain.mode = "permanent"
			plain.at(300)
			expect(#plain.gaveUp == 0, "plain camps do not report")
		end,
	},
	{
		name = "guard camp: when the dead are due again a failed respawn locks too",
		run = function(s)
			local w = setup(s, { 0 }, 1, { "Wreck" })
			w.at(300)
			w.kill(1)
			w.at(300)
			w.at(900)
			w.t = 700
			w.mode = "fail"
			w.at(300)
			expect(w.attempts == 2 and not w.director.cleared("Wreck"), "attempted, so not killed any more")
			w.mode = "ok"
			w.t = 710
			w.at(300)
			expect(w.alive() == 1, "and it is retried")
		end,
	},
	{
		name = "realm enemies: the guard id is passed on; a bandit camp has bandits and the captain only",
		run = function(s)
			local function camp(boss: boolean, kind: string?, guard: string?): any
				local spawns = {}
				for n = 1, 5 do
					table.insert(spawns, { x = n, y = 0, z = 0 })
				end
				return { x = 0, z = 0, boss = boss, guardKind = kind, guard = guard, spawns = spawns }
			end
			local bandit = camp(true, "bandit", "Bandit camp_1")
			local roster = s.enemies.roster({
				camp(true),
				bandit,
				camp(true, "burial", "Mound"),
				bandit,
				camp(true),
				bandit,
				bandit,
			})
			expect(
				roster[1].guard == nil and roster[2].guard == "Bandit camp_1" and roster[3].guard == "Mound"
			)
			for _, index in ipairs({ 2, 4, 6, 7 }) do
				local pack = { "Bandit", "Bandit", "Wolf", "Bandit" }
				expect(#roster[index].enemies >= 2, "enemies")
				for n, enemy in ipairs(roster[index].enemies) do
					expect(enemy.kind == pack[n], "bandit pack at every index")
				end
				expect(roster[index].enemies[1].boss.Name == "Bandit Captain")
				expect(roster[index].enemies[2].boss == nil, "one boss")
			end
			expect(roster[1].enemies[1].boss.Name == "Bandit Captain", "rotation 1")
			expect(roster[3].enemies[1].boss.Name == "Goblin Warlord", "rotation 2")
			expect(roster[5].enemies[1].boss.Name == "Grave Knight", "rotation 3")
			expect(s.enemies.roster({ camp(false, "bandit") })[1].enemies[1].boss == nil, "no boss camp")
		end,
	},
	{
		name = "realm enemies: GuardKind values of the figure peoples yield their packs in every realm",
		run = function(s)
			local function camps(kind: string?): { any }
				local out = {}
				for index = 1, 6 do
					local spawns = {}
					for n = 1, 5 do
						table.insert(spawns, { x = n, y = 0, z = 0 })
					end
					out[index] = { x = index, z = 0, guardKind = kind, spawns = spawns }
				end
				return out
			end
			for _, realm in ipairs({ "none", "Humans", "Elves", "Dwarves", "Orcs", "four" }) do
				local packs: { [string]: string } =
					{ orc_raiders = "OrcRaider", dwarf_outlaws = "DwarfOutlaw", elf_rogues = "ElfRogue" }
				for kind, expected in packs do
					for _, camp in ipairs(s.enemies.roster(camps(kind), realm)) do
						for _, enemy in ipairs(camp.enemies) do
							expect(enemy.kind == expected, kind .. " in " .. realm)
						end
					end
				end
				local mixed: { [string]: boolean } = {}
				for _, camp in ipairs(s.enemies.roster(camps("raiders"), realm)) do
					for _, enemy in ipairs(camp.enemies) do
						mixed[enemy.kind] = true
					end
				end
				expect(mixed.OrcRaider and mixed.DwarfOutlaw and mixed.ElfRogue, "raiders in " .. realm)
				for _, camp in ipairs(s.enemies.roster(camps("bandit"), realm)) do
					for n, enemy in ipairs(camp.enemies) do
						expect(enemy.kind == ({ "Bandit", "Bandit", "Wolf", "Bandit" })[n], "bandit camp")
					end
				end
			end
		end,
	},
	{
		name = "realm enemies: each realm mixes its people into the default camps without reshuffling them",
		run = function(s)
			local camps = {}
			for index = 1, 30 do
				local spawns = {}
				for n = 1, 5 do
					table.insert(spawns, { x = n, y = 0, z = 0 })
				end
				camps[index] = { x = index, z = 0, boss = index % 5 == 0, spawns = spawns }
			end
			local plain = s.enemies.roster(camps)
			local realms: { [string]: string } = {
				Humans = "ElfRogue OrcRaider",
				Elves = "OrcRaider",
				Dwarves = "OrcRaider",
				Orcs = "DwarfOutlaw ElfRogue",
				four = "DwarfOutlaw ElfRogue OrcRaider",
			}
			for realm, expected in realms do
				local seen, names = {}, {}
				for index, camp in ipairs(s.enemies.roster(camps, realm)) do
					expect(#camp.enemies == #plain[index].enemies, "same count")
					for n, enemy in ipairs(camp.enemies) do
						expect(enemy.boss == plain[index].enemies[n].boss, "same boss")
						if n ~= 2 or enemy.boss then
							expect(enemy.kind == plain[index].enemies[n].kind, "the pack keeps its place")
						elseif not seen[enemy.kind] then
							seen[enemy.kind] = true
							table.insert(names, enemy.kind)
						end
					end
				end
				table.sort(names)
				expect(table.concat(names, " ") == expected, realm .. ": " .. table.concat(names, " "))
			end
		end,
	},
	{
		name = "realm enemies: a realm has every species of the plain roster plus its peoples",
		run = function(s)
			local camps = {}
			for index = 1, 30 do
				local spawns = {}
				for n = 1, 5 do
					table.insert(spawns, { x = n, y = 0, z = 0 })
				end
				camps[index] = { x = index, z = 0, boss = index % 5 == 0, spawns = spawns }
			end
			local function species(realm: string?): { [string]: boolean }
				local out: { [string]: boolean } = {}
				for _, camp in ipairs(s.enemies.roster(camps, realm)) do
					for _, enemy in ipairs(camp.enemies) do
						out[enemy.kind] = true
					end
				end
				return out
			end
			local function sorted(set: { [string]: boolean }): string
				local names = {}
				for name in set do
					table.insert(names, name)
				end
				table.sort(names)
				return table.concat(names, " ")
			end
			local peoples: { [string]: { string } } = {
				Humans = { "OrcRaider", "ElfRogue" },
				Elves = { "OrcRaider" },
				Dwarves = { "OrcRaider" },
				Orcs = { "DwarfOutlaw", "ElfRogue" },
				four = { "OrcRaider", "DwarfOutlaw", "ElfRogue" },
			}
			expect(species(nil).WildBoar, "the plain roster has boars")
			for realm, added in peoples do
				local expected = species(nil)
				for _, name in added do
					expected[name] = true
				end
				expect(sorted(species(realm)) == sorted(expected), realm .. ": " .. sorted(species(realm)))
			end
		end,
	},
	{
		name = "realm enemies: shipwreck, burial, bandit and GuardSite-only camps get no people mixed in",
		run = function(s)
			local camps = {}
			local marks: { { kind: string?, guard: string? } } = {
				{ kind = "shipwreck", guard = "Shipwreck_1" },
				{ kind = "burial", guard = "Burial_1" },
				{ guard = "Chapel_1" },
				{ kind = "shipwreck" },
				{ kind = "bandit", guard = "Camp_1" },
			}
			for index = 1, 20 do
				local mark = marks[(index - 1) % #marks + 1]
				local spawns = {}
				for n = 1, 5 do
					table.insert(spawns, { x = n, y = 0, z = 0 })
				end
				camps[index] = {
					x = index,
					z = 0,
					boss = index % 4 == 0,
					guardKind = mark.kind,
					guard = mark.guard,
					spawns = spawns,
				}
			end
			local plain = s.enemies.roster(camps)
			for _, realm in ipairs({ "Humans", "Elves", "Dwarves", "Orcs", "four" }) do
				for index, camp in ipairs(s.enemies.roster(camps, realm)) do
					for n, enemy in ipairs(camp.enemies) do
						expect(enemy.kind == plain[index].enemies[n].kind, realm .. " camp " .. index)
					end
				end
			end
		end,
	},
	{
		name = "realm enemies: 2 to 4 per camp, deterministic, a boss first in a boss camp",
		run = function(s)
			local camps = {}
			for index = 1, 12 do
				local spawns = {}
				for n = 1, 5 do
					table.insert(spawns, { x = index * 100 + n, y = 10, z = n })
				end
				table.insert(
					camps,
					{ x = index * 100, y = 10, z = 0, boss = index % 2 == 0, spawns = spawns }
				)
			end
			local roster = s.enemies.roster(camps)
			local again = s.enemies.roster(camps)
			local archetypes = {}
			for _, kind in ipairs({
				"Goblin",
				"Kobold",
				"Bandit",
				"Wolf",
				"WildBoar",
				"Skeleton",
				"GiantRat",
				"OrcRaider",
				"DwarfOutlaw",
				"ElfRogue",
			}) do
				archetypes[kind] = { Template = kind, Name = kind, Health = 40, Damage = 8, AggroRange = 45 }
			end
			local bosses = {}
			for index, camp in ipairs(roster) do
				expect(camp.x == camps[index].x and camp.z == 0)
				expect(#camp.enemies >= 2 and #camp.enemies <= 4, "count " .. #camp.enemies)
				expect(#camp.enemies == #again[index].enemies)
				for n, enemy in ipairs(camp.enemies) do
					expect(enemy.x == camps[index].spawns[n].x and enemy.y == 10, "spawn place")
					expect(enemy.kind == again[index].enemies[n].kind, "deterministic")
					expect(enemy.boss == (if camps[index].boss and n == 1 then enemy.boss else nil))
					local config = s.enemies.config(archetypes, enemy)
					expect(config.Template == enemy.kind, "an existing archetype")
					if camps[index].boss and n == 1 then
						expect(
							config.Boss
								and config.Health >= 240
								and config.Health <= 300
								and config.Damage == 18
						)
						bosses[config.Name] = config.Template
						expect(archetypes[enemy.kind].Health == 40, "the archetype stays unchanged")
					else
						expect(not config.Boss and config.Health == 40)
					end
				end
			end
			expect(bosses["Bandit Captain"] == "Bandit" and bosses["Goblin Warlord"] == "Goblin")
			expect(bosses["Grave Knight"] == "Skeleton")
			local small = s.enemies.roster({ { x = 0, y = 0, z = 0, spawns = { { x = 1, y = 0, z = 1 } } } })
			expect(#small[1].enemies == 1, "never more than the places")
		end,
	},
	{
		name = "camp ports: positions of living players only, x and z of the root",
		run = function(s)
			local function player(health: number?, x: number, z: number, noRoot: boolean?): any
				if health == nil then
					return { Character = nil }
				end
				local humanoid = { Health = health }
				local root = { Position = { X = x, Y = 99, Z = z } }
				return {
					Character = {
						FindFirstChildOfClass = function(_self: any, class: string): any
							return if class == "Humanoid" then humanoid else nil
						end,
						FindFirstChild = function(_self: any, name: string): any
							return if name == "HumanoidRootPart" and not noRoot then root else nil
						end,
					},
				}
			end
			local out = s.enemies.livingPositions({
				player(100, 1, 2),
				player(0, 3, 4),
				player(nil, 0, 0),
				player(100, 5, 6, true),
				player(1, 7, 8),
			})
			expect(#out == 2, "living with a root: " .. #out)
			expect(out[1].x == 1 and out[1].z == 2 and out[2].x == 7 and out[2].z == 8)
		end,
	},
	{
		name = "camp ports: a dead body stays for its Died handler, also before it is marked",
		run = function(s)
			local function model(dead: boolean?, health: number?): any
				return {
					GetAttribute = function(_self: any, name: string): any
						return if name == "Dead" then dead else nil
					end,
					FindFirstChildOfClass = function(_self: any, _class: string): any
						return if health then { Health = health } else nil
					end,
				}
			end
			expect(s.enemies.mayDestroy(model(nil, 50)), "living")
			expect(s.enemies.mayDestroy(model(nil, nil)), "husk without a Humanoid")
			expect(not s.enemies.mayDestroy(model(true, 0)), "marked dead")
			expect(not s.enemies.mayDestroy(model(nil, 0)), "died, the handler has not run yet")
			expect(not s.enemies.mayDestroy(model(nil, -5)))
		end,
	},
	{
		name = "realm enemies wiring: a realm-only loop with the existing enemy factory, boss loot and marks",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local at = string.find(server, 'if placeBoot.role == "realm" then', 1, true)
			local directorAt = string.find(server, "CampDirector.new(", 1, true)
			expect(at and directorAt and at < directorAt, "realm only")
			local block = string.sub(server, at :: number, string.find(server, "\nend\n", at, true) :: number)
			expect(has(block, "RealmEnemies.roster(camps, realm, regionOf, enemyRigs)"))
			expect(has(block, "require(script.Parent.RealmLayout).get().camps"))
			expect(has(block, "PlaceConfig).realmOf(game.PlaceId)"))
			for _, kind in ipairs({
				"OrcRaider",
				"DwarfOutlaw",
				"ElfRogue",
				"CaveTroll",
				"Minotaur",
				"Zombie",
				"SkeletonArcher",
				"OrcShaman",
				"ShadowCultist",
				"Necromancer",
				"AxeKnight",
			}) do
				expect(has(block, kind .. " = " .. string.upper(kind) .. ","), kind .. " archetype")
			end
			expect(
				has(block, 'if realm == "four" then require(ReplicatedStorage.Eldoria.RealmRegions).dominant')
			)
			expect(
				has(block, "makeEnemy(config, Vector3.new(enemy.x, enemy.y, enemy.z), enemy.post)"),
				"the post reaches the enemy mind"
			)
			expect(has(block, "isAlive = isAliveEnemy"))
			expect(has(block, "spawn = RealmEnemies.spawner(archetypes, {"), "one spawn port")
			expect(has(block, "RealmEnemies.livingPositions(Players:GetPlayers())"))
			expect(has(block, "if RealmEnemies.mayDestroy(model) then"))
			expect(has(block, "script.Destroying:Connect(") and has(block, "director.shutdown()"))
			expect(has(block, "CampGuards.register(director.cleared)"), "the chests can ask")
			expect(has(block, "guardGivenUp = function(guard)"), "given-up guards are reported")
			expect(has(block, "task.wait(1)") and not has(block, "expeditionWorld"), "independent of a run")
			expect(
				string.find(
					server,
					"local uChance = if config%.Boss%s+then 0%s+else EnemyRankLoot%.scaleChanceRoll%(math%.random%(%), lootRank%)\n"
				) ~= nil
			)
			expect(has(server, "if config.Boss then") and has(server, 'Instance.new("Highlight")'))
		end,
	},
	{
		name = "realm enemies: an authored camp mans every place and the pack wraps",
		run = function(s)
			local spawns = {}
			for n = 1, 5 do
				table.insert(spawns, { x = n, y = n, z = 0, instance = "p" .. n })
			end
			local function camp(authored: boolean?, kind: string?): any
				return { x = 0, z = 0, boss = false, spawns = spawns, authored = authored, guardKind = kind }
			end
			for index = 1, 5 do
				local camps: { any } = {}
				for _ = 1, index do
					table.insert(camps, camp(true))
				end
				local enemies = s.enemies.roster(camps)[index].enemies
				expect(#enemies == 5, "every place at every camp index")
				expect(enemies[5].kind ~= nil and enemies[5].kind == enemies[1].kind, "wrapped")
				expect(enemies[5].instance == "p5" and enemies[5].authored == true)
			end
			expect(s.enemies.roster({ camp(true, "bandit") })[1].enemies[5].kind == "Bandit", "bandits too")
			local plain = s.enemies.roster({ camp(nil) })[1].enemies
			expect(#plain == 3 and plain[1].authored == nil and plain[1].instance == nil, "as before")
		end,
	},
	{
		name = "realm enemies: an authored camp gives all five a post with the values of its marker",
		run = function(s)
			local spawns = {}
			for n = 1, 5 do
				table.insert(spawns, { x = n, y = 50, z = 0, instance = "p" .. n })
			end
			local function enemies(mob: any): { any }
				local camp: any = { x = 7, y = 48, z = 9, boss = false, guard = "Tree", guardKind = "goblin" }
				camp.spawns, camp.authored, camp.mob = spawns, true, mob
				camp.radius, camp.round, camp.loop = 14, {}, true
				return s.enemies.roster({ camp })[1].enemies
			end
			local out = enemies({ LeashRange = 14, WanderRadius = 5 })
			expect(#out == 5, "five")
			for n, enemy in ipairs(out) do
				local post = enemy.post
				expect(enemy.kind == ({ "Goblin", "Goblin", "Kobold", "Goblin", "Goblin" })[n], "kind")
				expect(post.group == 1 and post.index == n and post.radius == 14, "post")
				expect(post.x == 7 and post.y == 48 and post.z == 9 and #post.round == 0, "camp centre")
				expect(post.wander == 5, "WanderRadius")
				expect(post.site == "Tree", "the GuardSite, for site quests")
			end
			expect(enemies({ WanderRadius = 1 })[1].post.wander == 3, "never below what the brain needs")
			expect(enemies({ LeashRange = 14 })[1].post.wander == nil, "else the default of the brain")
			expect(enemies(nil)[1].post.wander == nil, "no attributes")
		end,
	},
	{
		name = "realm enemies: the torfestung camp has four bandits with its site; a camp without GuardSite has none",
		run = function(s)
			local spawns = {}
			for n = 1, 5 do
				table.insert(spawns, { x = n, y = 0, z = 0, instance = "p" .. n })
			end
			local function camp(guard: string?): any
				return {
					x = 0,
					y = 0,
					z = 0,
					boss = true,
					guardKind = "bandit",
					guard = guard,
					authored = true,
					spawns = spawns,
				}
			end
			local function region(): string
				return "humans"
			end
			local rigs = s.enemies.roster({ camp("torfestung") }, "four", region, true)[1].enemies
			local roster = s.enemies.roster({ camp("torfestung"), camp(nil) }, "four", region)
			for n, enemy in ipairs(rigs) do
				expect(enemy.kind == roster[1].enemies[n].kind, "the same with the rig switch")
			end
			local bandits = 0
			for _, enemy in ipairs(roster[1].enemies) do
				expect(enemy.post.site == "torfestung", "site")
				bandits += if enemy.kind == "Bandit" then 1 else 0
			end
			expect(#roster[1].enemies == 5 and bandits == 4, "enough bandits for the quest, got " .. bandits)
			for _, enemy in ipairs(roster[2].enemies) do
				expect(enemy.post.site == nil, "no site")
			end
		end,
	},
	{
		name = "realm enemies: troll, goblin, undead and beast camps have their pack and boss",
		run = function(s)
			local spawns = {}
			for n = 1, 5 do
				table.insert(spawns, { x = n, y = 0, z = 0 })
			end
			local packs: { [string]: { string } } = {
				troll = { "CaveTroll", "CaveTroll", "CaveTroll", "CaveTroll", "CaveTroll" },
				goblin = { "Goblin", "Goblin", "Kobold", "Goblin", "Goblin" },
				undead = { "Skeleton", "Zombie", "SkeletonArcher", "Skeleton", "Skeleton" },
				beast = { "Wolf", "Wolf", "Wolf", "WildBoar", "Wolf" },
			}
			local bosses: { [string]: string } = {
				troll = "Goblin Warlord",
				goblin = "Goblin Warlord",
				undead = "Grave Knight",
			}
			for kind, pack in packs do
				local function camp(boss: boolean, guardKind: string?): any
					return {
						x = 0,
						z = 0,
						boss = boss,
						guardKind = guardKind,
						spawns = spawns,
						authored = true,
					}
				end
				-- At every camp index, so not by the turn of the packs.
				local quiet = {}
				for index = 1, 5 do
					quiet[index] = camp(false, kind)
				end
				for _, group in ipairs(s.enemies.roster(quiet, "four", nil, true)) do
					for n, enemy in ipairs(group.enemies) do
						expect(enemy.kind == pack[n] and enemy.boss == nil, kind .. " " .. n)
					end
				end
				local led =
					s.enemies.roster({ camp(true, kind), camp(true, kind), camp(true) }, nil, nil, true)
				local first, second = led[1].enemies, led[2].enemies
				expect(first[1].kind == first[1].boss.kind and first[2].kind == pack[2], "boss, then pack")
				if bosses[kind] then
					expect(first[1].boss.Name == bosses[kind] and second[1].boss.Name == bosses[kind], kind)
					expect(led[3].enemies[1].boss.Name == "Bandit Captain", "no turn in the rotation")
				else
					expect(first[1].boss.Name == "Bandit Captain", "rotation 1")
					expect(second[1].boss.Name == "Goblin Warlord", "rotation 2")
				end
			end
		end,
	},
	{
		name = "realm enemies: in four the override sites get their enemies, never a boss, same count",
		run = function(s)
			local spawns = {}
			for n = 1, 3 do
				table.insert(spawns, { x = n, y = 0, z = 0 })
			end
			local function camp(guard: string, boss: boolean?): any
				return { x = 0, z = 0, boss = boss == true, guard = guard, spawns = spawns, authored = true }
			end
			local function kinds(group: any): string
				local out = {}
				for _, enemy in ipairs(group.enemies) do
					table.insert(out, enemy.kind)
				end
				return table.concat(out, " ")
			end
			local camps = {
				camp("Kriegsfestung_Vorfeld"),
				camp("Kriegsfestung_Tor"),
				camp("Nachtstollen_Vorplatz"),
			}
			local plain = s.enemies.roster(camps)
			local four, missing = s.enemies.roster(camps, "four", nil, true)
			expect(#missing == 0, "all sites matched")
			for index, first in ipairs({ "Minotaur", "CaveTroll" }) do
				local rest = string.match(kinds(plain[index]), " .*$") :: string
				expect(kinds(four[index]) == first .. rest, first)
				expect(four[index].enemies[1].post.site == camps[index].guard, "site quest stays")
			end
			expect(kinds(four[3]) == "ShadowCultist Necromancer Skeleton", "cultists")
			local other, none = s.enemies.roster(camps, "Humans", nil, true)
			expect(#none == 0, "other realms do not report")
			expect(kinds(other[1]) == kinds(plain[1]), "other realms keep their enemies")

			local led = s.enemies.roster({
				camp("Kriegsfestung_Vorfeld", true),
				camp("Nachtstollen_Vorplatz", true),
			}, "four", nil, true)
			for _, group in ipairs(led) do
				local first = group.enemies[1]
				expect(first.boss ~= nil and first.kind == first.boss.kind, "boss stays")
				expect(#group.enemies == 3, "same count")
			end
			expect(
				led[2].enemies[2].kind == "Necromancer" and led[2].enemies[3].kind == "Skeleton",
				"behind the boss"
			)

			local _, unmatched = s.enemies.roster({ camp("Kriegsfestung_Tor") }, "four", nil, true)
			expect(table.concat(unmatched, " ") == "Kriegsfestung_Vorfeld Nachtstollen_Vorplatz", "reported")
		end,
	},
	{
		name = "realm enemies: the toy enemies stand in undead, orc and default skeleton camps with the switch only",
		run = function(s)
			local spawns = {}
			for n = 1, 4 do
				table.insert(spawns, { x = n, y = 0, z = 0 })
			end
			local function camp(kind: string?, boss: boolean?): any
				return {
					x = 0,
					z = 0,
					boss = boss == true,
					guardKind = kind,
					spawns = spawns,
					authored = true,
				}
			end
			local function kinds(camps: { any }, index: number, switch: boolean?, realm: string?): string
				local out = {}
				for _, enemy in ipairs(s.enemies.roster(camps, realm, nil, switch)[index].enemies) do
					table.insert(out, enemy.kind)
				end
				return table.concat(out, " ")
			end
			local function eq(got: string, want: string)
				expect(got == want, `{got} instead of {want}`)
			end
			for _, kind in { "orc", "orc_raiders" } do
				local camps = { camp(kind), camp(kind), camp(kind, true) }
				eq(kinds(camps, 1, true), "OrcRaider OrcShaman OrcRaider OrcShaman")
				eq(kinds(camps, 2, true), "OrcShaman OrcRaider OrcShaman OrcRaider")
				eq(kinds(camps, 1), "OrcRaider OrcRaider OrcRaider OrcRaider")
				local led = s.enemies.roster(camps, nil, nil, true)[3].enemies
				expect(led[1].boss ~= nil and led[1].kind == led[1].boss.kind, "the boss stays")
				expect(led[2].kind == "OrcShaman", "a shaman behind the boss")
				if kind == "orc" then
					expect(led[1].boss.Name == "Goblin Warlord", "its boss")
				end
			end
			eq(kinds({ camp("undead") }, 1), "Skeleton Skeleton GiantRat Skeleton")
			-- The default skeleton camp is the fourth; the people of the realm take slot 2, the archer stays.
			local plain = { camp(), camp(), camp(), camp(), camp() }
			eq(kinds(plain, 4, true), "Skeleton Zombie SkeletonArcher Skeleton")
			eq(kinds(plain, 4, true, "Elves"), "Skeleton OrcRaider SkeletonArcher Skeleton")
			eq(kinds(plain, 4, false, "Elves"), "Skeleton OrcRaider GiantRat Skeleton")
			-- Bandit camps and the other people packs are the same with the switch.
			for _, kind in { "bandit", "raiders", "goblin", "beast", "elf_rogues", "dwarf_outlaws" } do
				eq(kinds({ camp(kind) }, 1, true), kinds({ camp(kind) }, 1))
			end
			-- Without the switch no roster holds one of the new types.
			local new = {
				Zombie = true,
				SkeletonArcher = true,
				OrcShaman = true,
				ShadowCultist = true,
				Necromancer = true,
			}
			local all: { any } = plain
			for _, kind in { "undead", "orc", "orc_raiders", "troll", "raiders", "bandit" } do
				table.insert(all, camp(kind))
			end
			local cave = camp()
			cave.guard = "Nachtstollen_Vorplatz"
			table.insert(all, cave)
			for _, realm in { "four", "Humans", "Elves", "Dwarves", "Orcs" } do
				for _, group in ipairs(s.enemies.roster(all, realm)) do
					for _, enemy in ipairs(group.enemies) do
						expect(not (new :: any)[enemy.kind], `{enemy.kind} in {realm} without the switch`)
					end
				end
			end
		end,
	},
	{
		name = "realm enemies: without the rig switch four keeps the old roster and reports no site",
		run = function(s)
			local spawns = {}
			for n = 1, 3 do
				table.insert(spawns, { x = n, y = 0, z = 0 })
			end
			local function camp(guard: string?, guardKind: string?): any
				return {
					x = 0,
					z = 0,
					boss = false,
					guard = guard,
					guardKind = guardKind,
					spawns = spawns,
					authored = true,
				}
			end
			local camps = {
				camp("Kriegsfestung_Vorfeld", "troll"),
				camp("Kriegsfestung_Tor", "orc"),
				camp("Nachtstollen_Vorplatz", "goblin"),
				camp(nil, "troll"),
			}
			local expected = {
				"OrcRaider OrcRaider OrcRaider",
				"OrcRaider OrcRaider OrcRaider",
				"Goblin Goblin Kobold",
				"OrcRaider OrcRaider OrcRaider",
			}
			-- No argument and false are the same.
			for _, switch in { {}, { false } } do
				local roster, unmatched = s.enemies.roster(camps, "four", nil, switch[1])
				for index, group in ipairs(roster) do
					local kinds = {}
					for _, enemy in ipairs(group.enemies) do
						table.insert(kinds, enemy.kind)
					end
					expect(table.concat(kinds, " ") == expected[index], "camp " .. index)
				end
				expect(#unmatched == 0)
				local _, missing = s.enemies.roster({ camp(nil) }, "four", nil, switch[1])
				expect(#missing == 0, "no unmatched-site warning")
			end
		end,
	},
	{
		name = "realm enemies: with regions a bandit camp is all of the people there, its captain stays",
		run = function(s)
			local spawns = {}
			for n = 1, 5 do
				table.insert(spawns, { x = n, y = 0, z = 0 })
			end
			local regions = { "elves", "dwarves", "orcs", "humans" }
			local camps: { any } = {}
			for index = 1, 4 do
				local camp: any = { x = index, z = -index, boss = false, guardKind = "bandit" }
				camp.spawns, camp.authored = spawns, true
				table.insert(camps, camp)
			end
			local function regionOf(x: number, z: number): string?
				expect(z == -x, "asked with the place of the camp")
				return regions[x]
			end
			local bandits = { "Bandit", "Bandit", "Wolf", "Bandit", "Bandit" }
			local people = { "ElfRogue", "DwarfOutlaw", "OrcRaider" }
			for index, group in ipairs(s.enemies.roster(camps, "four", regionOf)) do
				for n, enemy in ipairs(group.enemies) do
					expect(enemy.kind == (people[index] or bandits[n]), regions[index] .. " " .. n)
				end
			end
			for _, group in ipairs(s.enemies.roster(camps, "four")) do
				for n, enemy in ipairs(group.enemies) do
					expect(enemy.kind == bandits[n], "bandits without regions")
				end
			end
			camps[1].boss = true
			local led = s.enemies.roster(camps, "four", regionOf)[1].enemies
			expect(led[1].boss.Name == "Bandit Captain" and led[1].kind == "Bandit", "captain")
			expect(led[2].kind == "ElfRogue" and led[3].kind == "ElfRogue", "of elves")
			camps[1].guardKind, camps[1].boss = "goblin", false
			expect(s.enemies.roster(camps, "four", regionOf)[1].enemies[1].kind == "Goblin", "bandits only")
		end,
	},
	{
		name = "camp spawner: a computed enemy is made from the shared archetype and never asks for a floor",
		run = function(s)
			local archetypes = { Goblin = { Template = "Goblin", Name = "Goblin", Health = 40, Damage = 8 } }
			local made: { any } = {}
			local spawn = s.enemies.spawner(archetypes, {
				floorBelow = function(): number?
					error("the terrain path must not look for a floor")
				end,
				make = function(config: any, enemy: any): (any, any)
					table.insert(made, { config = config, enemy = enemy })
					return "model", nil
				end,
				warn = function(text: string)
					error(text)
				end,
			})
			local enemy = { x = 1, y = 2, z = 3, kind = "Goblin" }
			local model, permanent = spawn(enemy)
			expect(model == "model" and permanent == false)
			expect(made[1].config == archetypes.Goblin and made[1].enemy == enemy, "nothing is copied")
			local boss = { kind = "Goblin", Name = "Goblin Warlord", Health = 240, Damage = 18 }
			spawn({ x = 1, y = 2, z = 3, kind = "Goblin", boss = boss })
			local config = made[2].config
			expect(
				config.Boss and config.FloorY == nil and config.SeedY == nil and config.MobOverrides == nil
			)
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(
				has(server, "local groundY = config.FloorY or terrainGroundY(position)"),
				"Terrain fallback"
			)
			expect(has(server, "if seed and config.SeedY then"), "the seed changes only for authored places")
		end,
	},
	{
		name = "camp spawner: an authored enemy stands on the floor below its point, else it is skipped",
		run = function(s)
			local base = { Template = "Goblin", Name = "Goblin", Health = 40, Damage = 8 }
			local asked: { any }, made: { any }, warned: { string } = {}, {}, {}
			local floorY: number? = 29.5
			local spawn = s.enemies.spawner({ Goblin = base }, {
				floorBelow = function(x: number, y: number, z: number, depth: number, ignore: any): number?
					table.insert(asked, { x, y, z, depth, ignore })
					return floorY
				end,
				make = function(config: any, _enemy: any): (any, any)
					table.insert(made, config)
					return "model", nil
				end,
				warn = function(text: string)
					table.insert(warned, text)
				end,
			})
			local function enemy(y: number): any
				return {
					x = 1,
					y = y,
					z = 3,
					kind = "Goblin",
					authored = true,
					instance = "p",
					mob = { AggroRange = 9 },
				}
			end
			local low, high = enemy(30.5), enemy(60.5)
			expect(spawn(low) == "model")
			expect(
				asked[1][2] == 32.5 and asked[1][4] == 14 and asked[1][5] == "p",
				"from just above the point"
			)
			expect(made[1].FloorY == 29.5 and made[1].SeedY == 30 and made[1].MobOverrides.AggroRange == 9)
			expect((base :: any).FloorY == nil and (base :: any).MobOverrides == nil, "archetype untouched")
			spawn(high)
			expect(made[2].SeedY == 60, "stacked points have different seeds")
			floorY = nil
			for _ = 1, 3 do
				local model, permanent = spawn(low)
				expect(model == nil and permanent == false, "skipped")
			end
			spawn(high)
			expect(#made == 2, "never placed anywhere else")
			expect(#warned == 2 and has(warned[1], "(1.0, 30.5, 3.0)"), "once per point: " .. #warned)
		end,
	},
}

return cases
