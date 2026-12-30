--!strict
-- A tiny world for the enemy mind (EnemyBrain): flat ground, box walls, a fake clock and seeded chance. Bodies walk in
-- straight lines and stop at walls; blows resolve after their wind-up like in vendor Mobs. No Roblox.

local EnemyWorld = {}

local STEP = 0.2 -- the decision rate of vendor Mobs

local function distance(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- ranged: archers and casters shoot (EldoriaEnemyRanged); a shot is listed in world.blows like a blow.
-- directional: blows carry a direction (the Studio-only prototype); world.feints lists the feints.
-- options: { seed?, walls = { { minX, maxX, minZ, maxZ } }?, path = (from, to) -> { points }?, pathSeconds? }
-- pits = { box }: places without ground (a ledge, water): a body can get there, but no way counts as clear.
-- pathSeconds: answers come later, as in Roblox; without it at once.
-- block = { minX, maxX, minZ, maxZ, y }: solid, its top is y high and nobody gets up there; it hides nobody. Bodies and
-- players on the ground have y = 0, so a standing height is the height of the ground here. A wall hides: from behind
-- it a point cannot be seen, and a shot cannot pass it.
function EnemyWorld.new(modules: any, options: any?): any
	local o = options or {}
	local world: any = {
		now = 100,
		players = {},
		bodies = {},
		barks = {},
		blows = {},
		feints = {},
		paths = 0,
		warps = 0,
		shots = 0,
	}
	local state = o.seed or 1
	local answers: { any } = {}

	local function random(): number
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end

	local function blocked(from: any, to: any): boolean
		for _, wall in ipairs(o.walls or {}) do
			for index = 0, 40 do
				local x = from.x + (to.x - from.x) * index / 40
				local z = from.z + (to.z - from.z) * index / 40
				if x >= wall.minX and x <= wall.maxX and z >= wall.minZ and z <= wall.maxZ then
					return true
				end
			end
		end
		return false
	end

	local function overPit(from: any, to: any): boolean
		for _, pit in ipairs(o.pits or {}) do
			for index = 0, 40 do
				local x = from.x + (to.x - from.x) * index / 40
				local z = from.z + (to.z - from.z) * index / 40
				if x >= pit.minX and x <= pit.maxX and z >= pit.minZ and z <= pit.maxZ then
					return true
				end
			end
		end
		return false
	end

	local function onBlock(point: any): boolean
		local block = o.block
		return block ~= nil
			and point.x >= block.minX
			and point.x <= block.maxX
			and point.z >= block.minZ
			and point.z <= block.maxZ
	end

	local function crossesBlock(from: any, to: any): boolean
		if o.block then
			for index = 0, 40 do
				local x = from.x + (to.x - from.x) * index / 40
				local z = from.z + (to.z - from.z) * index / 40
				if onBlock({ x = x, z = z }) then
					return true
				end
			end
		end
		return false
	end

	local brain = modules.brain.new({
		now = function()
			return world.now
		end,
		random = random,
		directional = o.directional,
		ranged = o.ranged,
		players = function()
			local out = {}
			for _, player in ipairs(world.players) do
				if player.alive then
					table.insert(out, player)
				end
			end
			return out
		end,
		position = function(body: any)
			return { x = body.x, y = body.y, z = body.z }
		end,
		facing = function(body: any)
			return body.lookX, body.lookZ
		end,
		health = function(body: any)
			return body.health
		end,
		sees = function(body: any, id: any)
			for _, player in ipairs(world.players) do
				if player.id == id then
					return not player.hidden and not blocked(body, player)
				end
			end
			return false
		end,
		hides = function(_body: any, point: any, target: any): boolean
			return blocked(target, point)
		end,
		clear = function(_body: any, from: any, to: any)
			return not blocked(from, to) and not crossesBlock(from, to) and not overPit(from, to)
		end,
		ground = function(_body: any, point: any): number?
			return if onBlock(point) then o.block.y else 0
		end,
		path = function(_body: any, from: any, to: any, done: any)
			world.paths += 1
			local points = if o.path and not onBlock(to) then o.path(from, to) else nil
			if o.pathSeconds then
				table.insert(answers, { at = world.now + o.pathSeconds, done = done, points = points })
			else
				done(points)
			end
		end,
		walk = function(body: any, point: any, speed: number)
			body.goal, body.speed = point, speed
			body.topSpeed = math.max(body.topSpeed or 0, speed)
		end,
		halt = function(body: any)
			body.goal = nil
			body.halts += 1
		end,
		look = function(body: any, point: any)
			body.lookPoint = if point then { x = point.x, z = point.z } else nil
		end,
		strike = function(body: any, id: any, move: any, direction: any)
			if body.striking then
				return false
			end
			local windup = move.windup or 0.35
			body.striking = { id = id, move = move, at = world.now + windup }
			table.insert(world.blows, {
				at = world.now,
				body = body,
				id = id,
				move = move,
				direction = direction,
				lands = nil,
			})
			body.striking.record = world.blows[#world.blows]
			return true
		end,
		striking = function(body: any)
			return body.striking ~= nil
		end,
		feint = function(body: any, _id: any, move: any, direction: any)
			table.insert(world.feints, { at = world.now, body = body, move = move, direction = direction })
		end,
		say = function(body: any, bark: string)
			table.insert(world.barks, { at = world.now, body = body, bark = bark })
		end,
		warp = function(body: any, point: any)
			world.warps += 1
			body.x, body.z = point.x, point.z
		end,
	})
	world.brain = brain

	function world.player(x: number, z: number, extra: any?): any
		local player: any =
			{ id = #world.players + 1, x = x, y = 0, z = z, speed = 0, lookX = -1, lookZ = 0, alive = true }
		for key, value in pairs(extra or {}) do
			player[key] = value
		end
		table.insert(world.players, player)
		return player
	end

	-- info: as for brain.adopt; look: direction it faces at first.
	function world.enemy(template: string, x: number, z: number, info: any?): any
		local body: any =
			{ x = x, y = 0, z = z, lookX = 1, lookZ = 0, health = 1, halts = 0, template = template }
		table.insert(world.bodies, body)
		local mind: any = { template = template, sight = 45, walkSpeed = 12 }
		for key, value in pairs(info or {}) do
			mind[key] = value
		end
		if mind.post then
			mind.post = table.clone(mind.post)
			mind.post.spot = { x = x, y = 0, z = z }
			mind.post.round = mind.post.round or {}
		end
		body.agent = brain.adopt(body, mind)
		return body
	end

	-- The player shoots at body: at most once a second, and only when nothing solid is in between. True when it hit.
	function world.shoot(player: any, body: any): boolean
		if world.now - (player.shotAt or -math.huge) < 1 or blocked(player, body) then
			return false
		end
		player.shotAt = world.now
		world.shots += 1
		brain.struck(body, player.id)
		return true
	end

	function world.kill(body: any)
		table.remove(world.bodies, table.find(world.bodies, body) :: number)
		brain.forget(body, true)
	end

	-- Runs `seconds`; each(dt) moves the players and checks what must always hold.
	function world.run(seconds: number, each: ((number) -> ())?)
		for _ = 1, math.round(seconds / STEP) do
			world.now += STEP
			while answers[1] and world.now >= answers[1].at do
				local answer = table.remove(answers, 1) :: any
				answer.done(answer.points)
			end
			if each then
				each(STEP)
			end
			for _, body in ipairs(table.clone(world.bodies) :: { any }) do
				local striking = body.striking
				if striking and world.now >= striking.at then
					body.striking = nil
					for _, player in ipairs(world.players) do
						if player.id == striking.id then
							striking.record.lands = player.alive
								and distance(player, body) <= 5 + (striking.move.reach or 2)
								and modules.windup.inArc(
									body.lookX,
									body.lookZ,
									player.x - body.x,
									player.z - body.z,
									if striking.move.sweep then 180 else 120
								)
						end
					end
				end
				brain.step(body)
				if body.goal and distance(body, body.goal) > 0.01 then
					local length = distance(body, body.goal)
					local studs = math.min(body.speed * STEP, length)
					local dx, dz = (body.goal.x - body.x) / length, (body.goal.z - body.z) / length
					local nextPlace = { x = body.x + dx * studs, z = body.z + dz * studs }
					if not blocked(body, nextPlace) and not crossesBlock(body, nextPlace) then
						body.x, body.z = nextPlace.x, nextPlace.z
					end
					if not body.lookPoint then
						body.lookX, body.lookZ = dx, dz
					end
				end
				if body.lookPoint and distance(body, body.lookPoint) > 0.01 then
					local length = distance(body, body.lookPoint)
					body.lookX = (body.lookPoint.x - body.x) / length
					body.lookZ = (body.lookPoint.z - body.z) / length
				end
			end
		end
	end

	function world.said(bark: string): number
		local count = 0
		for _, entry in ipairs(world.barks) do
			count += if entry.bark == bark then 1 else 0
		end
		return count
	end

	return world
end

EnemyWorld.distance = distance

return EnemyWorld
