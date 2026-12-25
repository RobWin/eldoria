--!strict
--[[
	EnemyTactics - how an enemy carries out each goal (EnemyUtility), as small behaviour trees. Pure: the board is the
	enemy's agent (EnemyBrain), which offers now, personality, target (its belief; aim = the last one it had), and the actions
	  go(point, pace) -> "arrived" | "moving" | "blocked"   stand()   look(point)
	  strike(move) -> boolean   striking() -> boolean   feint(move)   dash(point, speed)   say(bark)   random()
	Trees are shared and hold no state.
]]

local BehaviorTree = require(script.Parent.BehaviorTree)
local EnemyGeometry = require(script.Parent.EnemyGeometry)
local EnemyMoves = require(script.Parent.EnemyMoves)
local EnemySquad = require(script.Parent.EnemySquad)

local sequence, action, wait, guard =
	BehaviorTree.sequence, BehaviorTree.action, BehaviorTree.wait, BehaviorTree.guard

local APPROACH_SECONDS = 4
local STAND_CLOSE = 4 -- studs in front of the target where a blow starts
local SAME_LEVEL = 4 -- studs of height within which a blow can hit
local NO_WAY_SECONDS = 5 -- after finding no way to the target it does not try to attack for this long
local WALK_SECONDS = 15 -- a search does not walk longer than this to one place

local function between(agent: any, low: number, high: number): number
	return low + agent.random() * (high - low)
end

local function own(agent: any): any
	return agent.position
end

local function onLevel(agent: any): boolean
	return math.abs(agent.position.y - agent.target.y) <= SAME_LEVEL
end

local function hasTarget(agent: any): boolean
	return agent.target ~= nil
end

-- ===== duty: what it does while nothing happens =====

local function sentry(agent: any)
	if agent.go(agent.post.spot, "patrol") == "moving" then
		return
	end
	agent.stand()
	if agent.now >= (agent.lookUntil or 0) then
		-- Outwards from the middle of the area, sweeping to both sides.
		local dx, dz = EnemyGeometry.direction(agent.post, agent.post.spot)
		if dx == 0 and dz == 0 then
			dx = 1
		end
		agent.lookUntil = agent.now + between(agent, 2, 4.5)
		agent.lookAt = EnemyGeometry.around(own(agent), dx, dz, between(agent, -75, 75), 20)
	end
	agent.look(agent.lookAt)
end

local function wander(agent: any)
	if agent.now < (agent.restUntil or 0) then
		agent.stand()
		return
	end
	if agent.wanderTo == nil then
		agent.wanderTo = EnemyGeometry.around(
			agent.post.spot,
			1,
			0,
			between(agent, 0, 360),
			between(agent, 3, agent.post.wander)
		)
	end
	if agent.go(agent.wanderTo, "patrol") ~= "moving" then
		agent.wanderTo = nil
		agent.restUntil = agent.now + between(agent, 2, 6)
	end
end

local function march(agent: any, leader: any, index: number)
	local back, right = EnemySquad.marchOffset(index)
	local ahead = leader.heading
	local place = {
		x = leader.position.x - ahead.x * back - ahead.z * right,
		y = leader.position.y,
		z = leader.position.z - ahead.z * back + ahead.x * right,
	}
	-- The column closes up when somebody falls behind.
	local behind = EnemyGeometry.distance(own(agent), place)
	if behind < 2.5 then
		agent.stand()
	else
		agent.go(place, if behind > 14 then "chase" else "patrol")
	end
end

local function patrol(agent: any)
	local leader, index = agent.leaderOfRound()
	if leader ~= agent then
		march(agent, leader, index)
		return
	end
	if agent.now < (agent.restUntil or 0) then
		agent.stand()
		return
	end
	local round = agent.post.round
	agent.roundIndex = agent.roundIndex or agent.nearestOfRound()
	if agent.go(round[agent.roundIndex], "patrol") ~= "moving" then
		agent.advanceRound()
		agent.restUntil = agent.now + between(agent, 0.5, 3)
	end
end

local duty = action({
	tick = function(agent)
		if agent.post.duty == "patrol" and #agent.post.round >= 2 then
			patrol(agent)
		elseif agent.post.duty == "sentry" then
			sentry(agent)
		else
			wander(agent)
		end
		return "running"
	end,
	halt = function(agent)
		agent.wanderTo, agent.roundIndex = nil, nil
	end,
})

-- ===== looking for somebody =====

local function lookAround(seconds: number): any
	return action({
		enter = function(agent)
			agent.lookUntil = 0
			agent.lookEnds = agent.now + seconds
		end,
		tick = function(agent)
			agent.stand()
			if agent.now >= agent.lookUntil then
				agent.lookUntil = agent.now + 0.8
				agent.lookAt = EnemyGeometry.around(own(agent), 1, 0, between(agent, 0, 360), 20)
			end
			agent.look(agent.lookAt)
			return if agent.now >= agent.lookEnds then "success" else "running"
		end,
	})
end

local function walkTo(choose: (any) -> any, pace: string): any
	return action({
		enter = function(agent)
			agent.walkTo = choose(agent)
			agent.walkEnds = agent.now + WALK_SECONDS
		end,
		tick = function(agent)
			if agent.now >= agent.walkEnds then
				return "success"
			end
			return if agent.go(agent.walkTo, pace) == "moving" then "running" else "success"
		end,
	})
end

local function lastSeen(agent: any): any
	local target = agent.target or own(agent)
	return { x = target.x, y = target.y, z = target.z }
end

-- Somewhere near the last known place, never the real one.
local function nearLastSeen(agent: any): any
	return EnemyGeometry.around(lastSeen(agent), 1, 0, between(agent, 0, 360), between(agent, 8, 16))
end

local investigate = guard(
	hasTarget,
	sequence({
		action({
			tick = function(agent)
				agent.say("suspicious")
				return "success"
			end,
		}),
		wait(function(agent)
			return between(agent, 0.3, 0.9)
		end),
		walkTo(lastSeen, "patrol"),
		lookAround(3),
	})
)

local search = guard(
	hasTarget,
	sequence({
		walkTo(lastSeen, "chase"),
		lookAround(1.6),
		walkTo(nearLastSeen, "patrol"),
		lookAround(1.6),
		walkTo(nearLastSeen, "patrol"),
		lookAround(1.6),
	})
)

local hold = action({
	enter = function(agent)
		agent.say("taunt")
	end,
	tick = function(agent)
		if not agent.target then
			return "failure"
		end
		agent.stand()
		agent.look(agent.target)
		return "running"
	end,
})

-- ===== the fight =====

local function chooseMove(agent: any)
	local distance = EnemyGeometry.distance(own(agent), agent.target)
	agent.move = EnemyMoves.pick(agent.personality.moves, distance, agent.random())
end

local approach = action({
	enter = function(agent)
		agent.approachEnds = agent.now + APPROACH_SECONDS
		chooseMove(agent)
	end,
	tick = function(agent)
		local move = agent.move
		local distance = EnemyGeometry.distance(own(agent), agent.target)
		local level = onLevel(agent)
		if agent.now > agent.approachEnds then
			if not level and distance <= agent.reachOf(move) then
				agent.noWayUntil = agent.now + NO_WAY_SECONDS -- right above or below it
			end
			return "failure"
		end
		if move and move.dash then
			if distance >= move.from and distance <= move.to and agent.clearTo(agent.target) then
				return "success"
			end
			agent.move = nil
		elseif level and distance <= agent.reachOf(move) then
			if move == nil then
				chooseMove(agent)
			end
			return if agent.move then "success" else "running"
		end
		if agent.go(agent.target, "chase", if level then STAND_CLOSE else nil) == "blocked" then
			agent.noWayUntil = agent.now + NO_WAY_SECONDS
			return "failure"
		end
		return "running"
	end,
})

local windUp = action({
	enter = function(agent)
		local move = agent.move
		agent.committed = true
		agent.stand()
		agent.look(agent.aim)
		if move.feint then
			agent.feint(move)
			agent.windUpEnds = agent.now + move.feint
		elseif move.tell then
			agent.say("charge")
			agent.windUpEnds = agent.now + move.tell
		else
			agent.windUpEnds = agent.now
		end
	end,
	tick = function(agent)
		if agent.now < agent.windUpEnds then
			agent.look(agent.aim)
			return "running"
		end
		if agent.move.dash then
			-- The spot is fixed here: whoever steps aside is not followed.
			agent.dashTo =
				EnemyGeometry.toward(own(agent), agent.aim, EnemyGeometry.distance(own(agent), agent.aim) + 3)
			agent.dashEnds = agent.now
				+ EnemyGeometry.distance(own(agent), agent.dashTo) / agent.move.dash
				+ 0.2
		end
		return "success"
	end,
})

local rush = action({
	tick = function(agent)
		if not agent.move.dash then
			return "success"
		end
		local distance = EnemyGeometry.distance(own(agent), agent.aim)
		if
			agent.now >= agent.dashEnds
			or distance <= 4.5
			or EnemyGeometry.distance(own(agent), agent.dashTo) < 2
		then
			agent.stand()
			return "success"
		end
		agent.dash(agent.dashTo, agent.move.dash)
		return "running"
	end,
})

-- During the wind-up it turns with whoever walks around it; who is quick enough gets out of its arc (Mobs). A charge
-- does not turn: it hits what is in its way.
local function follow(agent: any, move: any)
	if not move.dash and agent.target then
		agent.look(agent.target)
	end
end

local blow = action({
	enter = function(agent)
		agent.struck = agent.strike(agent.move)
	end,
	tick = function(agent)
		follow(agent, agent.move)
		if agent.struck and agent.striking() then
			return "running"
		end
		agent.lastStrike = agent.now
		return "success"
	end,
})

-- Open after the blow, or straight on into another one.
local recover = action({
	enter = function(agent)
		agent.openUntil = agent.now + agent.move.recover
		local again = agent.target ~= nil
			and agent.combo < 2
			and EnemyGeometry.distance(own(agent), agent.target) < 7
			and onLevel(agent)
			and agent.random() < agent.personality.combo
		agent.combo = if again then agent.combo + 1 else 0
		if again then
			agent.move = EnemyMoves.byId.quick
			agent.strikeAgain = agent.now + EnemyMoves.MIN_RECOVER
		else
			agent.strikeAgain = nil
		end
	end,
	tick = function(agent)
		agent.stand()
		if agent.strikeAgain or agent.striking() then
			follow(agent, agent.move)
		end
		if agent.strikeAgain and agent.now >= agent.strikeAgain then
			agent.strikeAgain = nil
			agent.struck = agent.target ~= nil and agent.strike(agent.move)
			agent.openUntil = agent.now + EnemyMoves.byId.quick.windup + agent.move.recover
			return "running"
		end
		if agent.strikeAgain or agent.striking() or agent.now < agent.openUntil then
			return "running"
		end
		agent.lastStrike = agent.now
		agent.committed = false
		agent.endTurn()
		return "success"
	end,
})

-- No guard on the target here: a blow that has begun is carried out, also at the place where somebody just was.
local strike = sequence({ guard(hasTarget, approach), windUp, rush, blow, recover })

-- Moves around the target at its own distance while it waits for an opening.
local circle = action({
	enter = function(agent)
		agent.turnAt = 0
	end,
	tick = function(agent)
		local target = agent.target
		if not target then
			return "failure"
		end
		if agent.now >= agent.turnAt then
			agent.turnAt = agent.now + between(agent, 1.2, 3)
			agent.turn = if agent.random() < 0.5 then -1 else 1
			agent.gap = agent.personality.keep * between(agent, 0.8, 1.2)
		end
		local distance = EnemyGeometry.distance(own(agent), target)
		if distance > agent.gap + 10 then
			-- On the way in it already heads for its own place in the formation.
			agent.go(agent.slotPoint(agent.gap), "chase")
			return "running"
		end
		local dx, dz = EnemyGeometry.direction(target, own(agent))
		agent.look(target)
		if
			agent.go(EnemyGeometry.around(target, dx, dz, agent.turn * 30, agent.gap), "circle") == "blocked"
		then
			agent.turnAt = 0 -- something is in the way: the other way round
		end
		return "running"
	end,
})

local flank = action({
	enter = function(agent)
		agent.flankEnds = agent.now + 5
	end,
	tick = function(agent)
		if not agent.target or agent.now > agent.flankEnds then
			return "failure"
		end
		-- In steps along a circle, so it does not run through the target's reach.
		local target = agent.target
		local goal = agent.slotPoint(agent.personality.keep * 0.8)
		local ax, az = EnemyGeometry.direction(target, own(agent))
		local gx, gz = EnemyGeometry.direction(target, goal)
		local turn = EnemyGeometry.angle(ax, az, gx, gz)
		if turn < 15 then
			return if agent.go(goal, "chase") == "moving" then "running" else "success"
		end
		local side = if ax * gz - az * gx >= 0 then 1 else -1
		local step =
			EnemyGeometry.around(target, ax, az, side * math.min(turn, 45), agent.personality.keep * 0.9)
		return if agent.go(step, "chase") == "blocked" then "failure" else "running"
	end,
})

local withdraw = sequence({
	action({
		enter = function(agent)
			agent.backEnds = agent.now + between(agent, 0.7, 1.4)
		end,
		tick = function(agent)
			local target = agent.target
			if not target or agent.now >= agent.backEnds then
				return "success"
			end
			local dx, dz = EnemyGeometry.direction(target, own(agent))
			agent.look(target)
			agent.go(EnemyGeometry.around(target, dx, dz, 0, agent.personality.keep + 4), "circle")
			return "running"
		end,
	}),
})

-- Runs to its comrades (or its post), calls them, and comes back when it dares to.
local flee = sequence({
	action({
		enter = function(agent)
			agent.say("flee")
			agent.fleeEnds = agent.now + 7
			agent.refuge = agent.findRefuge()
		end,
		tick = function(agent)
			if agent.now >= agent.fleeEnds then
				return "success"
			end
			return if agent.go(agent.refuge, "chase") == "moving" then "running" else "success"
		end,
	}),
	action({
		tick = function(agent)
			agent.callForHelp()
			return "success"
		end,
	}),
	wait(function(agent)
		return between(agent, 1, 2.5)
	end),
})

return {
	duty = duty,
	investigate = investigate,
	search = search,
	hold = hold,
	strike = strike,
	circle = circle,
	flank = flank,
	withdraw = withdraw,
	flee = flee,
} :: { [string]: any }
