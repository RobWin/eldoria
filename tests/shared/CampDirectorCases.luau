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
local function setup(s: any, camps: { number }, size: number?): any
	local w: any = { players = {}, t = 0, spawned = {}, despawned = {}, mode = "ok", attempts = 0 }
	local list = {}
	for _, x in ipairs(camps) do
		local enemies = {}
		for index = 1, size or 2 do
			table.insert(enemies, { x = x, y = 10, z = index * 16, camp = x })
		end
		table.insert(list, { x = x, z = 0, enemies = enemies })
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
	})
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
			expect(has(block, "RealmEnemies.livingPositions(Players:GetPlayers())"))
			expect(has(block, "if RealmEnemies.mayDestroy(model) then"))
			expect(has(block, "script.Destroying:Connect(") and has(block, "director.shutdown()"))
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
}

return cases
