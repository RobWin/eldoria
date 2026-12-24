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
		name = "guard camp: an enemy skipped for a near player appears later; a plain camp does not retry",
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
			local plain = setup(s, { 0 }, 5)
			plain.at(0, 0)
			plain.at(0, 200)
			expect(#plain.spawned == 2, "as before")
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
			for _, kind in ipairs({ "Goblin", "Kobold", "Bandit", "Wolf", "WildBoar", "Skeleton", "GiantRat" }) do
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
			expect(has(block, "RealmEnemies.roster(require(script.Parent.RealmLayout).get().camps)"))
			expect(has(block, "makeEnemy(") and has(block, "isAlive = isAliveEnemy"))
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
