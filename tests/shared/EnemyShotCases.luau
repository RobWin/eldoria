--!strict
-- Enemies that shoot (switch EldoriaEnemyRanged): the flight, the release in the real vendor Mobs with the real
-- IncomingDamage, the mind in EnemyWorld, the remote and the weapon in the hand. Fake clock, no Studio execution.
-- Subject: { rules, moves, personalities, world, windup, incoming, load, roblox, piece, read }.
type Case = { name: string, run: (any) -> () }

local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"
local SERVER = "src/server/EldoriaServer.server.luau"
local TYPES = { "SkeletonArcher", "OrcShaman", "ShadowCultist", "Necromancer" }
local STEP = 1 / 60

local function expect(condition: any, message: string)
	assert(condition, message)
end

local function near(a: number, b: number, message: string)
	assert(math.abs(a - b) < 1e-3, string.format("%s: expected %f, got %f", message, b, a))
end

local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	assert(first, "missing: " .. from)
	local last = string.find(text, to, first, true)
	assert(last, "missing end of: " .. from)
	return string.sub(text, first, last - 1)
end

-- The real EnemyShots in a place with players and walls at x = wall.
local function range(s: any): any
	local V = s.roblox.Vector3
	local place: any =
		{ players = {}, wall = nil, launches = {}, endings = {}, warnings = {}, steps = 0, step = nil }
	local shots = s.load("src/server/EnemyShots.luau").new({
		up = V.new(0, 1, 0),
		targets = function()
			return place.players
		end,
		ray = function(from: any, to: any): any
			local wall = place.wall
			if not wall or (from.X < wall) == (to.X < wall) then
				return nil
			end
			return from + (to - from) * ((wall - from.X) / (to.X - from.X))
		end,
		listen = function(step: any): any
			expect(place.step == nil, "one listener for all shots")
			place.step = step
			return function()
				place.step = nil
			end
		end,
		show = function(launch: any): any
			table.insert(place.launches, launch)
			return "audience " .. launch.id
		end,
		finish = function(audience: any, ending: any)
			expect(audience == "audience " .. ending.id, "the end goes to whoever saw the launch")
			table.insert(place.endings, ending)
		end,
		warn = function(text: string)
			table.insert(place.warnings, text)
		end,
	})
	place.shots = shots
	function place.player(x: number, y: number, z: number): any
		local entry = { player = {}, position = V.new(x, y, z) }
		table.insert(place.players, entry)
		return entry
	end
	function place.run(seconds: number, each: any?)
		for _ = 1, math.ceil(seconds / STEP) do
			if place.step then
				place.step(STEP)
			end
			if each then
				each()
			end
		end
	end
	function place.shoot(x: number?, z: number?, hit: any?): boolean
		return shots.launch({
			kind = "arrow",
			model = {},
			from = V.new(0, 1, 0),
			direction = V.new(x or 1, 0, z or 0),
			hit = hit or function() end,
		})
	end
	return place
end

-- The real Mobs from the damage to the end of strike, and interrupt, with that place for its shots.
local function mobs(s: any): any
	local V, C = s.roblox.Vector3, s.roblox.CFrame
	local world: any = { hooks = {}, asked = {}, delayed = {}, place = range(s) }
	local root = { Position = V.new(0, 0, 0), CFrame = C.lookAt(V.new(0, 0, 0), V.new(1, 0, 0)) }
	local model: any = { Parent = {} }
	function model.SetAttribute() end
	local state: any = {
		model = model,
		mobType = "SkeletonArcher",
		faction = "hostile",
		humanoid = { Health = 50 },
		attackDamage = 10,
		attackRange = 5,
		attackReach = 2,
		attackWindup = 0.35,
	}
	local function character(x: number, z: number): any
		local entry = world.place.player(x, 0, z)
		local humanoid: any = { Health = 100, damage = {} }
		function humanoid.TakeDamage(self: any, amount: number)
			self.Health -= amount
			table.insert(self.damage, amount)
		end
		local body = { Position = entry.position }
		entry.player.Character = {
			FindFirstChildOfClass = function()
				return humanoid
			end,
			FindFirstChild = function()
				return body
			end,
		}
		entry.humanoid, entry.body = humanoid, body
		return entry
	end
	local incoming = s.incoming()
	incoming.set(function(player: any, raw: number, source: any, from: any, direction: any, attacker: any)
		table.insert(
			world.asked,
			{ player = player, source = source, from = from, direction = direction, attacker = attacker }
		)
		return raw
	end)
	local text = s.read(MOBS)
	local source = slice(text, "-- Damage the target and fire", "function Mobs.isStriking(")
		.. slice(text, "function Mobs.interrupt(", "\nend\n")
		.. "\nend\nfunction Mobs.setShots(new: any)\n\tshots = new\nend\nreturn Mobs, cancelWindup"
	local module, cancel = s.piece("local shots: any = nil\n" .. source, {
		Mobs = {},
		activeMobs = { [model] = state },
		mobRoot = function()
			return root
		end,
		playMobAnim = function() end,
		think = function()
			return true
		end,
		AttackWindup = s.windup,
		IncomingDamage = incoming,
		Hooks = {
			run = function(name: string, ctx: any)
				table.insert(world.hooks, { name = name, ctx = ctx })
			end,
		},
		Reactions = { run = function() end },
		EventBridge = { fire = function() end },
		Workspace = {
			GetServerTimeNow = function()
				return 1
			end,
		},
		task = {
			delay = function(seconds: number, body: any, ...: any)
				local arguments = table.pack(...)
				table.insert(world.delayed, {
					seconds = seconds,
					run = function()
						body(table.unpack(arguments, 1, arguments.n))
					end,
				})
			end,
		},
		Vector3 = V,
		CFrame = C,
	})
	world.module, world.model, world.state, world.root, world.character =
		module, model, state, root, character
	function world.cancel()
		cancel(state)
	end
	function world.release()
		for _, entry in table.clone(world.delayed) :: { any } do
			entry.run()
		end
		table.clear(world.delayed)
	end
	function world.count(name: string): number
		local count = 0
		for _, entry in world.hooks do
			count += if entry.name == name then 1 else 0
		end
		return count
	end
	return world
end

local function armed(s: any): any
	local world = mobs(s)
	world.module.setShots(world.place.shots)
	return world
end

-- The blows of one enemy in front of a player who does nothing.
local function fight(
	s: any,
	template: string,
	options: any,
	x: number,
	seconds: number,
	setup: any?
): (any, any, any)
	options.seed = options.seed or 7
	local world = s.world(options)
	local enemy = world.enemy(template, 0, 0, { sight = 60 })
	local player = world.player(x, 0)
	if setup then
		setup(world, enemy, player)
	end
	world.run(seconds)
	return world, enemy, player
end

local function shotsOf(world: any): { any }
	local out = {}
	for _, blow in world.blows do
		if blow.move.shot then
			table.insert(out, blow)
		end
	end
	return out
end

local cases: { Case } = {
	{
		name = "Enemy shots: both switches must be exactly true; the numbers fit the view",
		run = function(s)
			local rules = s.rules
			expect(rules.enabled(true, true), "both")
			local halves: { any } =
				{ { true, false }, { false, true }, { true, "true" :: any }, { true, 1 :: any }, {} }
			for _, off in halves do
				expect(not rules.enabled(off[1], off[2]), "off")
			end
			expect(rules.RANGE / rules.SPEED < 1.5, "ShotPath ends a flight after 1.5 s")
			for id, move in s.moves.shots do
				expect(id == move.id and rules.KINDS[move.shot], id .. " has a kind")
				expect(s.moves.byId[id] == nil, id .. " is no blow")
				expect(move.windup >= 0.8 and move.windup <= 1, id .. " telegraph")
				expect(move.recover >= s.moves.MIN_RECOVER and move.damage > 0 and move.damage <= 1.5, id)
				expect(
					move.cooldown > move.windup + move.recover and move.to < rules.RANGE,
					id .. " cooldown, range"
				)
			end
		end,
	},
	{
		name = "Enemy shots: without the switch the personalities are the same tables, with it only the four types shoot",
		run = function(s)
			local p = s.personalities
			for template, entry in p.byTemplate do
				expect(p.get(template) == entry and p.get(template, nil, false) == entry, template .. " off")
				expect(entry.shot == nil, template .. " has no shot in the shipped table")
				local on = p.get(template, nil, true)
				if table.find(TYPES, template) then
					expect(s.moves.shots[on.shot] and on.keep > 20, template .. " shoots")
					expect(
						on.moves == entry.moves and on.drives == entry.drives,
						template .. " is the same character"
					)
				else
					expect(on == entry, template .. " unchanged")
				end
			end
			expect(
				p.get("Necromancer", "Grave Knight", true) == p.byBoss["Grave Knight"],
				"a boss does not shoot"
			)
		end,
	},
	{
		name = "Enemy shots: the server makes the remote, the shots and the weapons only behind the switch",
		run = function(s)
			local text = s.read(SERVER)
			expect(
				string.find(text, 'ServerStorage:GetAttribute("EldoriaEnemyRanged")', 1, true),
				"attribute"
			)
			local at = string.find(text, "if enemyRanged then\n\tSurvivorCorePort.setEnemyShots(", 1, true)
			expect(at, "installed behind the switch")
			local _, starts = string.gsub(text, "EnemyShotService", "")
			expect(starts == 1, "started in one place")
			expect(
				string.find(
					text,
					"local armed = enemyRanged\n\t\t\tand not config.Boss\n\t\t\tand require",
					1,
					true
				),
				"weapon behind the switch"
			)
			local client = s.read("src/client/EldoriaEnemyShots.client.luau")
			for _, name in { "FireServer", "InvokeServer" } do
				expect(not string.find(client, name, 1, true), "the client sends nothing")
			end
			local service = s.read("src/server/EnemyShotService.luau")
			expect(not string.find(service, "OnServerEvent", 1, true), "the server listens to no client")
		end,
	},
	{
		name = "Enemy shots: EnemyShotService creates one remote at start, tells the audience both ends and lets go of the frame",
		run = function(s)
			local created, sent, connected = {}, {}, 0
			local V = s.roblox.Vector3
			local step: any = nil
			local players: any = { list = {} }
			function players.GetPlayers()
				return players.list
			end
			local watcher = { Parent = players }
			players.list = { watcher }
			local services: any = {
				Players = players,
				ReplicatedStorage = { Eldoria = { EnemyShotRules = s.rules } },
				RunService = {
					Heartbeat = {
						Connect = function(_: any, body: any): any
							connected += 1
							step = body
							return {
								Disconnect = function()
									connected -= 1
								end,
							}
						end,
					},
				},
				Workspace = {
					FindFirstChild = function() end,
					Raycast = function() end,
					GetServerTimeNow = function()
						return 5
					end,
				},
			}
			local service = s.load("src/server/EnemyShotService.luau", {
				game = {
					GetService = function(_: any, name: string): any
						return services[name]
					end,
				},
				script = { Parent = { EnemyShots = s.load("src/server/EnemyShots.luau") } },
				RaycastParams = {
					new = function(): any
						return {}
					end,
				},
				Enum = { RaycastFilterType = { Exclude = 1 } },
				Vector3 = { yAxis = V.new(0, 1, 0) },
				Instance = {
					new = function(class: string): any
						local remote: any = { class = class }
						function remote.FireClient(_: any, player: any, message: any)
							table.insert(sent, { player = player, message = message })
						end
						table.insert(created, remote)
						return remote
					end,
				},
				warn = function() end,
			})
			expect(#created == 0, "loading it creates nothing")
			local shots = service.start(function(candidates: any, path: any): any
				expect(#candidates == 1 and #path == 2, "candidates and path")
				return { watcher }
			end)
			expect(#created == 1 and created[1].class == "RemoteEvent", "one remote")
			expect(created[1].Name == s.rules.REMOTE, "its name")
			local shaman = {
				GetAttribute = function()
					return "OrcShaman"
				end,
			}
			expect(
				shots.launch({
					kind = "bolt",
					model = shaman,
					from = V.new(0, 0, 0),
					direction = V.new(1, 0, 0),
					hit = function() end,
				}),
				"released"
			)
			expect(connected == 1 and sent[1].message.element == "storm", "in flight, in its colour")
			for _ = 1, 100 do
				if connected > 0 then
					step(STEP)
				end
			end
			expect(connected == 0, "no connection without a shot")
			expect(#sent == 2 and sent[2].message.reason == "range", "the end was told")
			expect(sent[2].message.id == sent[1].message.id, "of the same shot")
		end,
	},
	{
		name = "Enemy shots: a shot flies 60 studs/s straight on, hits the first player once and is gone",
		run = function(s)
			local place = range(s)
			local hits = {}
			local first, second = place.player(30, 0, 0), place.player(40, 0, 0)
			expect(
				place.shoot(1, 0, function(player: any, _: any, source: string)
					table.insert(hits, { player = player, source = source })
					expect(place.shots.count() == 0, "gone before the hit")
				end),
				"released"
			)
			place.run(0.45)
			expect(#hits == 0, "27 studs: not there yet")
			place.run(1.5)
			expect(
				#hits == 1 and hits[1].player == first.player and hits[1].source == "bow",
				"the first one, once"
			)
			expect(second and #place.endings == 1 and place.endings[1].reason == "hit", "one end")
			expect(place.step == nil, "no listener without a shot")
		end,
	},
	{
		name = "Enemy shots: whoever steps aside is missed, the shot does not turn; without a hit it ends after its range",
		run = function(s)
			local place = range(s)
			local hits = 0
			local target = place.player(40, 0, 0)
			place.shoot(1, 0, function()
				hits += 1
			end)
			place.run(3, function()
				target.position += s.roblox.Vector3.new(0, 0, 14 * STEP) -- walking speed
			end)
			expect(hits == 0, "dodged")
			expect(place.endings[1].reason == "range", "to the end")
			near(place.endings[1].position.X, s.rules.RANGE, "range")
			near(place.endings[1].position.Z, 0, "straight")
		end,
	},
	{
		name = "Enemy shots: a wall stops the shot and protects whoever stands behind it, also in the same frame",
		run = function(s)
			for _, x in { 21, 20.2, 60 } do
				local place = range(s)
				place.wall = 20
				place.player(x, 0, 0)
				place.shoot(1, 0, function()
					error("hit through the wall")
				end)
				place.run(2)
				expect(#place.warnings == 0, tostring(place.warnings[1]))
				expect(#place.endings == 1 and place.endings[1].reason == "wall", "wall at " .. x)
				near(place.endings[1].position.X, 20, "where the wall is")
				near(place.launches[1].path[2].X, 20, "the view ends there too")
			end
		end,
	},
	{
		name = "Enemy shots: the body is an upright capsule, and a frame hitch cannot jump over it",
		run = function(s)
			local V = s.roblox.Vector3
			local r = s.rules
			local along = V.new(1, 0, 0)
			local way = r.closest(V.new(0, 2.5, 0), along, V.new(10, 0, 0), 1.2)
			near(way or -1, 10, "at the head")
			expect(r.closest(V.new(0, 3.5, 0), along, V.new(10, 0, 0), 1.2) == nil, "over the head")
			expect(r.closest(V.new(0, 0, 0), along, V.new(10, 0, 1.3), 1.2) == nil, "beside")
			expect(r.closest(V.new(0, 9, 0), V.new(0, -1, 0), V.new(0.5, 0, 0), 1.2) ~= nil, "from above")
			local place = range(s)
			local hits = 0
			place.player(30, 0, 0)
			place.shoot(1, 0, function()
				hits += 1
			end);
			(place.step :: any)(1)
			expect(hits == 1, "a step of a whole second")
			expect(not r.reaches(-1, 5, 0), "nobody behind the archer")
		end,
	},
	{
		name = "Enemy shots: at most MAX_LIVE at once, junk is refused, clear ends all, an error does not repeat a hit",
		run = function(s)
			local place = range(s)
			for index = 1, s.rules.MAX_LIVE do
				expect(place.shoot(), "shot " .. index)
			end
			expect(not place.shoot() and place.shots.count() == s.rules.MAX_LIVE, "the cap")
			expect(#place.launches == s.rules.MAX_LIVE, "a refused one is not shown")
			place.shots.clear()
			expect(place.shots.count() == 0 and place.step == nil, "all gone")
			expect(#place.endings == s.rules.MAX_LIVE and place.endings[1].reason == "cancel", "all told")
			expect(
				not place.shoot(0, 0) and not place.shoot(0 / 0, 0) and not place.shoot(math.huge, 0),
				"junk"
			)
			local calls = 0
			place.player(10, 0, 0)
			place.shoot(1, 0, function()
				calls += 1
				error("boom")
			end)
			place.run(1)
			expect(calls == 1 and #place.warnings == 1 and place.step == nil, "one call, one warning")
		end,
	},
	{
		name = "Enemy shots: the view starts at the weapon, leaves out the delay and knows an early end",
		run = function(s)
			local V, r = s.roblox.Vector3, s.rules
			local path = { V.new(0, 0, 0), V.new(60, 0, 0) }
			local shown = r.shownPath(path, nil, 0.05)
			near(shown[1].X, 3, "0.05 s on its way")
			near(r.shownPath(path, nil, 9)[1].X, 6, "never more than 0.1 s")
			near(r.shownPath(path, V.new(2, 0, 0), 0 / 0)[1].X, 2, "from the weapon")
			expect(r.shownPath({ path[1], V.new(0.5, 0, 0) }, nil, 0) == nil, "too short to show")
			expect(r.endsEarly(path, "hit", path[2]) and r.endsEarly(path, "wall", V.new(30, 0, 0)), "early")
			expect(
				not r.endsEarly(path, "wall", V.new(59, 0, 0)) and not r.endsEarly(path, "range", path[2]),
				"as told"
			)
		end,
	},
	{
		name = "Enemy shots in Mobs: released after the wind-up at the place of the target, one hit through IncomingDamage",
		run = function(s)
			local world = armed(s)
			local target = world.character(30, 0)
			local move = s.moves.shots.arrow
			expect(world.module.strike(world.model, target.player, move) == true, "begun")
			expect(
				world.delayed[1].seconds == move.windup and world.count("mob:windup") == 1,
				"visible wind-up"
			)
			expect(world.place.shots.count() == 0, "nothing flies yet")
			expect(world.module.strike(world.model, target.player, move) == false, "no second one meanwhile")
			world.release()
			expect(world.place.shots.count() == 1 and not world.state.winding, "released")
			expect(#target.humanoid.damage == 0, "no damage at the release")
			world.root.Position = s.roblox.Vector3.new(0, 0, 25) -- it walks on
			world.place.run(2)
			expect(#target.humanoid.damage == 1 and target.humanoid.damage[1] == 9, "0.9 of 10, once")
			expect(
				#world.asked == 1 and world.count("mob:attack") == 1 and world.count("mob:whiff") == 0,
				"one hit"
			)
			local asked = world.asked[1]
			expect(asked.source == "bow" and asked.attacker == world.model, "source and shooter")
			near(asked.from.Z, 0, "the place of the release, not of the archer now")
			world.module.strike(world.model, target.player, s.moves.shots.bolt)
			world.root.Position = s.roblox.Vector3.new(0, 0, 0)
			world.release()
			world.place.run(2)
			expect(world.asked[2].source == "magic", "a bolt is magic")
		end,
	},
	{
		name = "Enemy shots in Mobs: death, interrupt, removal and a gone target before the release: nothing flies",
		run = function(s)
			for name, change in
				{
					death = function(world: any)
						world.state.dead = true
						world.cancel()
					end,
					dying = function(world: any)
						world.state.humanoid.Health = 0
					end,
					interrupt = function(world: any)
						expect(world.module.interrupt(world.model, 0.5), "interrupted")
					end,
					removal = function(world: any)
						world.model.Parent = nil
					end,
					target = function(world: any)
						world.target.player.Character = nil
					end,
				} :: { [string]: any }
			do
				local world = armed(s)
				world.target = world.character(30, 0)
				world.module.strike(world.model, world.target.player, s.moves.shots.arrow)
				change(world)
				world.release()
				expect(#world.place.launches == 0 and world.place.step == nil, name .. ": nothing flies")
				expect(world.count("mob:whiff") == (if name == "target" then 1 else 0), name .. ": whiff")
			end
		end,
	},
	{
		name = "Enemy shots in Mobs: a shot outlives its shooter; a target behind it is not aimed at",
		run = function(s)
			local world = armed(s)
			local target = world.character(30, 0)
			world.module.strike(world.model, target.player, s.moves.shots.arrow)
			world.release()
			world.state.dead, world.model.Parent, world.state.humanoid.Health = true, nil, 0
			world.cancel()
			world.place.run(2)
			expect(#target.humanoid.damage == 1, "it still hits")

			world = armed(s)
			target = world.character(30, 0)
			world.module.strike(world.model, target.player, s.moves.shots.arrow)
			target.body.Position = s.roblox.Vector3.new(-20, 0, 0)
			world.release()
			expect(world.place.launches[1].path[2].X > 70, "straight on")
		end,
	},
	{
		name = "Enemy shots in Mobs: without the provider no mob shoots and blows stay as they are; too many shots whiff",
		run = function(s)
			local world = mobs(s)
			local target = world.character(4, 0)
			expect(world.module.strike(world.model, target.player, s.moves.shots.arrow) == false, "refused")
			expect(not world.state.winding and #world.hooks == 0 and #world.delayed == 0, "nothing began")
			expect(
				world.module.strike(world.model, target.player, s.moves.byId.strike) == true,
				"a blow does"
			)
			world = armed(s)
			target = world.character(30, 0)
			for _ = 1, s.rules.MAX_LIVE do
				world.place.shoot(0, 1)
			end
			world.module.strike(world.model, target.player, s.moves.shots.arrow)
			world.release()
			expect(world.count("mob:whiff") == 1 and world.place.shots.count() == s.rules.MAX_LIVE, "the cap")
		end,
	},
	{
		name = "Enemy shots mind: off, nobody shoots; on, the four shoot from a distance and keep the cooldown",
		run = function(s)
			for _, template in TYPES do
				local off = fight(s, template, {}, 26, 30)
				expect(#off.blows > 0 and #shotsOf(off) == 0, template .. " off: blows only")
				local world, enemy, player = fight(s, template, { ranged = true, directional = true }, 26, 40)
				local shots = shotsOf(world)
				expect(#shots >= 4, template .. " shoots, got " .. #shots)
				expect(#shots == #world.blows, template .. " strikes nobody far away")
				for index, blow in shots do
					expect(blow.direction == nil, "a shot has no attack direction")
					expect(
						index == 1 or blow.at - shots[index - 1].at >= blow.move.cooldown - 1e-6,
						template .. " cooldown"
					)
				end
				local gap = math.abs(enemy.x - player.x) + math.abs(enemy.z - player.z)
				expect(gap > 14, template .. " keeps its distance, got " .. gap)
			end
		end,
	},
	{
		name = "Enemy shots mind: somebody close is struck; through a wall nothing is shot",
		run = function(s)
			local world, enemy, player = fight(s, "SkeletonArcher", { ranged = true }, 5, 0)
			world.run(20, function()
				player.x, player.z = enemy.x + 4, enemy.z
			end)
			expect(#world.blows > 0 and #shotsOf(world) == 0, "the dagger")
			local closed = { ranged = true, walls = { { minX = 10, maxX = 12, minZ = -500, maxZ = 500 } } }
			world = fight(s, "SkeletonArcher", closed, 26, 20, function(w: any, e: any, p: any)
				w.run(0.4)
				w.brain.struck(e, p.id)
			end)
			expect(#world.blows == 0, "no shot without sight")
		end,
	},
	{
		name = "Enemy shots mind: under fire from a rock without a way up it shoots back; without the switch it hides as before",
		run = function(s)
			local function onRock(template: string, ranged: boolean): (any, number)
				local world = s.world({
					seed = 3,
					ranged = ranged,
					block = { minX = 20, maxX = 28, minZ = -4, maxZ = 4, y = 12 },
				})
				local enemy = world.enemy(template, 0, 0, { sight = 60 })
				local player = world.player(24, 0, { y = 12 })
				local hiding = 0
				world.run(40, function()
					world.shoot(player, enemy)
					hiding += if enemy.agent.goal == "cover" then 1 else 0
				end)
				return world, hiding
			end
			for _, template in TYPES do
				local world, hiding = onRock(template, true)
				expect(hiding == 0, template .. " hid " .. hiding .. " steps")
				expect(#shotsOf(world) >= 4, template .. " shoots back")
			end
			local _, hiding = onRock("SkeletonArcher", false)
			expect(hiding > 0, "as before without the switch")
		end,
	},
	{
		name = "Enemy ranged weapon: bow left, staff right, held by a weld; without mesh or hand nothing is attached",
		run = function(s)
			local I, V, C = s.roblox.Instance, s.roblox.Vector3, s.roblox.CFrame
			local module = s.load("src/server/EnemyRangedWeapon.luau", {
				Instance = I,
				Vector3 = V,
				CFrame = C,
				warn = function(text: string)
					error(text)
				end,
			})
			local data = s.load("src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau", {})
			local function body(): any
				local model = I.new("Model")
				for _, side in { "Left", "Right" } do
					local hand = I.new("Part")
					hand.Name = side .. "Hand"
					hand.CFrame = C.new(3, 4, 5)
					hand.Parent = model
					local anchor = I.new("Attachment")
					anchor.Name = side .. "GripAttachment"
					anchor.CFrame = C.new(0, -0.15, 0)
					anchor.Parent = hand
				end
				return model
			end
			local deps = {
				mesh = function(id: string): (any, any)
					local part = I.new("Part")
					return part, data[id]
				end,
				bow = function(holder: any, mesh: any)
					local handle = I.new("Part")
					handle.Name = "Handle"
					handle.Parent = holder
					mesh.Parent = holder
				end,
			}
			for _, template in TYPES do
				local hold = module.BY_TEMPLATE[template]
				local entry = data[hold.item]
				expect(entry, hold.item .. " has a mesh")
				expect(
					(entry.bow ~= nil) == (s.personalities.get(template, nil, true).shot == "arrow"),
					"bow for arrows"
				)
				local model = body()
				expect(module.attach(model, template, deps), template)
				local holder = model:FindFirstChild("HeldWeapon")
				local handle = holder:FindFirstChild("Handle")
				local weld = handle:FindFirstChild(hold.hand .. "Grip")
				expect(
					weld.Part0 == model:FindFirstChild(hold.hand .. "Hand") and weld.Part1 == handle,
					"joint"
				)
				local expected = weld.Part0.CFrame * weld.C0 * weld.C1:Inverse()
				expect(
					(expected.Position - handle.CFrame.Position).Magnitude < 1e-3,
					"it is where the joint holds it"
				)
				for _, part in holder:GetDescendants() do
					if part:IsA("BasePart") then
						expect(part.Massless and not part.CanCollide and not part.CanQuery, "in nobody's way")
					end
				end
			end
			local model = body()
			expect(not module.attach(model, "OrcRaider", deps), "no ranged type")
			expect(not module.attach(model, "OrcShaman", {
				mesh = function() end,
			}), "mesh not loaded")
			expect(model:FindFirstChild("HeldWeapon") == nil, "the melee weapon can come")
			expect(not module.attach(I.new("Model"), "OrcShaman", deps), "no hand")
		end,
	},
}

return cases
