--!strict
--[[
	EnemyShots - the arrows and spell bolts of enemies in flight (issue #619). Server simulation without Instances: a shot goes straight on
	from where it was released, never turns, and ends at the first player, the first solid thing or RANGE. It no longer
	needs its shooter. The rules are in EnemyShotRules, the place is behind the ports (EnemyShotService).

	EnemyShots.new(ports) -> shots, installed with Mobs.setShots
	  shots.launch({ kind, model, from, direction, hit }) -> boolean   false = nothing flies (too many, unusable).
	      hit(player, position, source) is called at most once; whatever it does, the shot is gone before
	  shots.count()   shots.clear() ends all of them without a hit
	ports, none may yield:
	  up                                      the unit vector upwards
	  targets() -> { { player, position } }   living players; called first in every launch and step
	  ray(from, to) -> point?                 the first solid thing that is neither an enemy nor a player
	  listen(step) -> stop                    calls step(seconds) every frame until stop()
	  show(launch) -> audience   finish(audience, ending)   the two messages of EnemyShotRules
	  warn(text)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rules = require(ReplicatedStorage.Eldoria.EnemyShotRules)

local EnemyShots = {}

function EnemyShots.new(ports: any): any
	local shots: any = {}
	local live: { any } = {}
	local stopListening: any = nil
	local lastId = 0

	-- Takes the shot out first: an error after this can neither repeat the hit nor keep the frame listener alive.
	local function finish(shot: any, reason: string, position: any)
		local index = table.find(live, shot)
		if not index then
			return
		end
		table.remove(live, index)
		if #live == 0 and stopListening then
			stopListening()
			stopListening = nil
		end
		ports.finish(shot.audience, { id = shot.id, reason = reason, position = position })
	end

	-- The first player on the next `length` studs with nothing solid between shot and body.
	local function firstHit(shot: any, length: number, targets: { any }): (any, any)
		local best, bestWay, bestPoint = nil, math.huge, nil
		for _, target in ipairs(targets) do
			local way, height = Rules.closest(shot.at, shot.dir, target.position, shot.radius)
			if way and way < bestWay and Rules.reaches(way, length, shot.flown) then
				local point = shot.at + shot.dir * way
				local body = target.position + shot.up * height
				if ports.ray(point, body) == nil then
					best, bestWay, bestPoint = target, way, point
				end
			end
		end
		return best, bestPoint
	end

	local function advance(shot: any, seconds: number, targets: { any })
		local length = math.min(Rules.SPEED * seconds, Rules.RANGE - shot.flown)
		local wall = ports.ray(shot.at, shot.at + shot.dir * length)
		if wall then
			length = math.min(length, (wall - shot.at).Magnitude)
		end
		local victim, point = firstHit(shot, length, targets)
		if victim then
			finish(shot, "hit", point)
			shot.hit(victim.player, victim.position, shot.source)
			return
		end
		shot.at += shot.dir * length
		shot.flown += length
		if wall then
			finish(shot, "wall", wall)
		elseif shot.flown >= Rules.RANGE - 1e-3 then
			finish(shot, "range", shot.at)
		end
	end

	local function step(seconds: number)
		local targets = ports.targets()
		for _, shot in ipairs(table.clone(live)) do
			local ok, problem = pcall(advance, shot, seconds, targets)
			if not ok then
				ports.warn("[EnemyShots] " .. tostring(problem))
				pcall(finish, shot, "cancel", shot.at)
			end
		end
	end

	function shots.launch(order: any): boolean
		local kind = Rules.KINDS[order.kind]
		local length = order.direction.Magnitude
		if not kind or #live >= Rules.MAX_LIVE or not (length > 1e-3 and length < math.huge) then
			return false
		end
		ports.targets() -- the ray leaves out whoever is there now
		local dir = order.direction / length
		local far = order.from + dir * Rules.RANGE
		lastId += 1
		local shot = {
			id = lastId,
			at = order.from,
			dir = dir,
			up = ports.up,
			flown = 0,
			radius = kind.radius,
			source = kind.source,
			hit = order.hit,
			audience = nil,
		}
		shot.audience = ports.show({
			id = shot.id,
			kind = order.kind,
			model = order.model,
			path = { order.from, ports.ray(order.from, far) or far },
			speed = Rules.SPEED,
		})
		table.insert(live, shot)
		stopListening = stopListening or ports.listen(step)
		return true
	end

	function shots.count(): number
		return #live
	end

	function shots.clear()
		for _, shot in ipairs(table.clone(live)) do
			finish(shot, "cancel", shot.at)
		end
	end

	return shots
end

return EnemyShots
