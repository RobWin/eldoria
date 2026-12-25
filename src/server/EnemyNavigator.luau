--!strict
--[[
	EnemyNavigator - the way of one enemy to a point. Pure; the world is asked through ports (none may yield):
	  clear(from, to) -> boolean        can walk there in a straight line
	  path(from, to, done)              done({ { x, y, z, jump? } }?) later or at once; nil = no way
	A straight walk costs nothing, so a path is requested only when something is in between or the enemy is stuck.
	Failed paths are asked for again after 1, 2, 4 and at most 8 seconds.

	step(from, goal, now) -> next point?, jump?, state
	  state "moving" | "arrived" | "blocked" (no way, and no answer is awaited; the caller decides what to do)
]]

local EnemyNavigator = {}

EnemyNavigator.ARRIVE = 3
EnemyNavigator.WAYPOINT_REACHED = 3
EnemyNavigator.CLEAR_EVERY = 0.6 -- seconds between two looks along the straight way
EnemyNavigator.REPATH_DISTANCE = 8 -- the goal moved this far since the path was made
EnemyNavigator.REPATH_SECONDS = 0.8
EnemyNavigator.STUCK_SECONDS = 1.4
EnemyNavigator.STUCK_STUDS = 1.5
EnemyNavigator.ANSWER_SECONDS = 5

local function distance(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

function EnemyNavigator.new(ports: any): any
	local self: any = {}
	local straight, lookedAt, lookedGoal = true, -math.huge, nil :: any
	local route: { any }?, index, routeGoal = nil, 1, nil :: any
	local token, waitingSince = 0, nil :: number?
	local requestedAt, failures, retryAt = -math.huge, 0, 0
	local failedGoal = nil :: any
	local markAt, mark, forced = 0, nil :: any, false

	local function dropRoute()
		route, index, routeGoal = nil, 1, nil
	end

	local function request(from: any, goal: any, now: number)
		token += 1
		local mine = token
		waitingSince, requestedAt = now, now
		ports.path(from, goal, function(points: { any }?)
			if mine ~= token then
				return -- an answer to an old question
			end
			waitingSince = nil
			if points and #points > 0 then
				route, index, routeGoal, failures = points, 1, goal, 0
			else
				dropRoute()
				failures += 1
				failedGoal = goal
				forced = false -- without a path the straight way is the better guess
				retryAt = requestedAt + math.min(2 ^ (failures - 1), 8)
			end
		end)
	end

	-- Forgets the way. Call it when the enemy stops walking on purpose, so standing does not count as stuck.
	function self.reset()
		token += 1
		waitingSince, mark, forced = nil, nil, false
		lookedAt = -math.huge
		dropRoute()
	end

	function self.step(from: any, goal: any, now: number): (any, boolean, string)
		if distance(from, goal) <= EnemyNavigator.ARRIVE and math.abs(from.y - goal.y) < 8 then
			self.reset()
			failures = 0
			return nil, false, "arrived"
		end

		-- No progress although it walks: the straight way is wrong, or the path is.
		if mark == nil or distance(from, mark) > EnemyNavigator.STUCK_STUDS then
			mark, markAt = { x = from.x, z = from.z }, now
		elseif now - markAt > EnemyNavigator.STUCK_SECONDS then
			mark, markAt = nil, now
			dropRoute()
			forced = true
		end

		if
			now - lookedAt >= EnemyNavigator.CLEAR_EVERY
			or lookedGoal == nil
			or distance(lookedGoal, goal) > EnemyNavigator.REPATH_DISTANCE
		then
			lookedAt, lookedGoal = now, goal
			straight = ports.clear(from, goal)
		end
		if straight and not forced then
			if route or waitingSince then
				token += 1
				waitingSince = nil
				dropRoute()
			end
			failures = 0
			return goal, false, "moving"
		end

		-- That there was no way to another place says nothing about this one.
		if failures > 0 and distance(failedGoal, goal) > EnemyNavigator.REPATH_DISTANCE then
			failures, retryAt = 0, 0
		end
		if waitingSince and now - waitingSince > EnemyNavigator.ANSWER_SECONDS then
			token += 1
			waitingSince = nil
		end
		local outdated = route == nil or distance(routeGoal, goal) > EnemyNavigator.REPATH_DISTANCE
		if
			outdated
			and waitingSince == nil
			and now >= retryAt
			and now - requestedAt >= EnemyNavigator.REPATH_SECONDS
		then
			request(from, goal, now)
		end
		if route then
			while index <= #route and distance(from, route[index]) <= EnemyNavigator.WAYPOINT_REACHED do
				index += 1
			end
			local point = route[index]
			if point then
				return point, point.jump == true, "moving"
			end
			-- The end of the path, and yet not there: look again from here.
			dropRoute()
			forced = false
			lookedAt = -math.huge
			return nil, false, "moving"
		end
		mark = nil -- it waits for an answer, so it is not stuck
		-- Not "blocked" while it waits: the caller would give up and reset, which throws the coming answer away.
		return nil, false, if failures > 0 and waitingSince == nil then "blocked" else "moving"
	end

	return self
end

return EnemyNavigator
