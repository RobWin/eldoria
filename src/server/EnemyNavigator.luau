--!strict
--[[
	EnemyNavigator - the way of one enemy to a point. Pure; the world is asked through ports (none may yield):
	  clear(from, to) -> boolean        can walk there in a straight line
	  path(from, to, done)              done({ { x, y, z, jump? } }?) later or at once; nil = no way
	A straight walk costs nothing, so a path is requested only when something is in between or the enemy is stuck.
	Every y is a standing height: the root of this body when it stands there. So heights compare root to root.
	Failed ways are asked for again after 1, 2, 4 and at most 8 seconds. A way also fails when its path ends elsewhere
	(an unreachable goal may be answered with the foot of its rock), or when the enemy is stuck twice at the same point.

	step(from, goal, now) -> next point?, jump?, state
	  state "moving" | "arrived" | "blocked" (no way, and no answer is awaited; the caller decides what to do)
]]

local EnemyNavigator = {}

EnemyNavigator.ARRIVE = 3
EnemyNavigator.ARRIVE_HEIGHT = 5
EnemyNavigator.WAYPOINT_REACHED = 3
EnemyNavigator.WAYPOINT_EXACT = 1.2 -- after being stuck, so it does not cut the same corner again
EnemyNavigator.WAYPOINT_HEIGHT = 4
EnemyNavigator.JUMP_BELOW = 1.5 -- a jump is done when it stands at most this far below its point
EnemyNavigator.CLEAR_EVERY = 0.6 -- seconds between two looks along the straight way
EnemyNavigator.REPATH_DISTANCE = 8 -- the goal moved this far since the path was made
EnemyNavigator.REPATH_SECONDS = 0.8
EnemyNavigator.STUCK_SECONDS = 1.4
EnemyNavigator.STUCK_STUDS = 1.5
EnemyNavigator.ANSWER_SECONDS = 5

local function distance(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function near(a: any, b: any, studs: number, height: number): boolean
	return distance(a, b) <= studs and math.abs(a.y - b.y) <= height
end

local function arrivedAt(a: any, goal: any): boolean
	return near(a, goal, EnemyNavigator.ARRIVE, EnemyNavigator.ARRIVE_HEIGHT)
end

local function sameGoal(a: any, b: any): boolean
	return near(a, b, EnemyNavigator.REPATH_DISTANCE, EnemyNavigator.ARRIVE_HEIGHT)
end

local function samePoint(a: any, b: any): boolean
	return near(a, b, EnemyNavigator.STUCK_STUDS, EnemyNavigator.STUCK_STUDS)
end

local function reached(from: any, point: any, exact: boolean): boolean
	local radius = if exact then EnemyNavigator.WAYPOINT_EXACT else EnemyNavigator.WAYPOINT_REACHED
	return near(from, point, radius, EnemyNavigator.WAYPOINT_HEIGHT)
		and (not point.jump or from.y >= point.y - EnemyNavigator.JUMP_BELOW)
end

function EnemyNavigator.new(ports: any): any
	local self: any = {}
	local straight, lookedAt, lookedGoal = true, -math.huge, nil :: any
	local route: { any }?, index, routeGoal = nil, 1, nil :: any
	local token, waitingSince = 0, nil :: number?
	local requestedAt, failures, retryAt = -math.huge, 0, 0
	local failedGoal = nil :: any
	local markAt, mark, forced = 0, nil :: any, false -- forced: was stuck, so not the straight way
	local offLevel = nil :: any -- a goal it stood right below or above
	local stuckPoint, stuckGoal = nil :: any, nil :: any -- where it was stuck last, and on the way to what

	local function dropRoute()
		route, index, routeGoal, offLevel = nil, 1, nil, nil
	end

	local function fail(goal: any, since: number)
		dropRoute()
		failures += 1
		failedGoal = goal
		forced = false -- without a path the straight way is the better guess
		retryAt = since + math.min(2 ^ (failures - 1), 8)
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
				route, index, routeGoal = points, 1, goal
			else
				fail(goal, requestedAt)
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
		if arrivedAt(from, goal) then
			self.reset()
			failures, stuckPoint = 0, nil
			return nil, false, "arrived"
		end

		-- No progress although it walks: the straight way is wrong, or the path is.
		if mark == nil or distance(from, mark) > EnemyNavigator.STUCK_STUDS then
			mark, markAt = { x = from.x, z = from.z }, now
		elseif now - markAt > EnemyNavigator.STUCK_SECONDS then
			mark, markAt = nil, now
			local point, pointGoal = route and route[index], routeGoal
			local again = point ~= nil
				and stuckPoint ~= nil
				and samePoint(point, stuckPoint)
				and sameGoal(stuckGoal, pointGoal)
			if point then
				stuckPoint, stuckGoal = point, pointGoal
			end
			dropRoute()
			forced = true
			if again and sameGoal(pointGoal, goal) then
				token += 1
				waitingSince = nil
				fail(pointGoal, now)
				return nil, false, "blocked"
			end
		end

		-- Right below or above the goal the straight way leads nowhere, also after a path has led away from there.
		if distance(from, goal) <= EnemyNavigator.ARRIVE then
			offLevel = goal
		end

		if
			now - lookedAt >= EnemyNavigator.CLEAR_EVERY
			or lookedGoal == nil
			or not sameGoal(lookedGoal, goal)
		then
			lookedAt, lookedGoal = now, goal
			straight = ports.clear(from, goal)
		end
		if straight and not forced and not (offLevel and sameGoal(offLevel, goal)) then
			if route or waitingSince then
				token += 1
				waitingSince = nil
				dropRoute()
			end
			failures = 0
			return goal, false, "moving"
		end

		-- That there was no way to another place says nothing about this one.
		if failures > 0 and not sameGoal(failedGoal, goal) then
			failures, retryAt = 0, 0
		end
		if waitingSince and now - waitingSince > EnemyNavigator.ANSWER_SECONDS then
			token += 1
			waitingSince = nil
		end
		local outdated = route == nil or not sameGoal(routeGoal, goal)
		if
			outdated
			and waitingSince == nil
			and now >= retryAt
			and now - requestedAt >= EnemyNavigator.REPATH_SECONDS
		then
			request(from, goal, now)
		end
		if route then
			while index <= #route and reached(from, route[index], forced) do
				if stuckPoint and samePoint(route[index], stuckPoint) then
					stuckPoint = nil
				end
				index += 1
			end
			local point = route[index]
			if point then
				return point, point.jump == true, "moving"
			end
			if not arrivedAt(route[#route], routeGoal) and sameGoal(routeGoal, goal) then
				fail(routeGoal, now)
				return nil, false, if waitingSince then "moving" else "blocked"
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
