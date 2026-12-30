--!strict
--[[
	EnemyTactics - how an enemy carries out each goal (EnemyUtility), as small behaviour trees. Pure: the board is the
	enemy's agent (EnemyBrain), which offers now, personality, target (its belief; aim = the last one it had), and the actions
	  go(point, pace) -> "arrived" | "moving" | "blocked"   stand()   look(point)
	  strike(move) -> boolean   striking() -> boolean   feint(move)   dash(point, speed)   say(bark)   random()
	  close()   noWay()   inArea(point)   intoArea(point)   groundAt(point)   hides(point)   coverTaken(point)   badCover(point)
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
local WALK_SECONDS = 15 -- a search does not walk longer than this to one place
local COVER_RINGS = { 6, 14, 24, 36 } -- studs around itself in which hiding places are looked for, one ring per step
local COVER_ANGLES = 12 -- places on a ring
local COVER_DROP = 8 -- studs of height it may climb or drop to a hiding place
local COVER_WALK_SECONDS = 6
local COMBO_ARC = 60 -- degrees to either side within which a combo goes on; Mobs would turn it at once
local COVER_AWAY = 25 -- studs it backs off at a time when there is nothing to hide behind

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

-- ===== cover: out of the line of fire of somebody it cannot reach =====

local function leaveCover(agent: any)
	agent.coverAt = nil
end

-- A place the target cannot see, in its area, not taken by a comrade and not already tried. Ground and rays are the
-- costly part, so the cheap checks come first.
local function hidingPlace(agent: any, point: any): any
	if not agent.inArea(point) or agent.coverTaken(point) then
		return nil
	end
	local height = agent.groundAt(point)
	if not height or math.abs(height - agent.position.y) > COVER_DROP then
		return nil
	end
	local standing = { x = point.x, y = height, z = point.z }
	return if agent.hides(standing) then standing else nil
end

-- With nothing to hide behind it gets out of the way: farther from the target, inside the area.
local function backOff(agent: any): any
	local target = agent.target
	local dx, dz = EnemyGeometry.direction(target, own(agent))
	local gap = EnemyGeometry.distance(own(agent), target) + COVER_AWAY
	local side = if agent.random() < 0.5 then -1 else 1
	local first
	for _, angle in ipairs({ between(agent, -40, 40), side * 80, -side * 80, side * 120, -side * 120 }) do
		local point = EnemyGeometry.around(target, dx, dz, angle, gap)
		point.y = own(agent).y
		first = first or point
		if agent.inArea(point) then
			return point
		end
	end
	return agent.intoArea(first)
end

-- Its own place first, then ring by ring around it.
local findCover = action({
	enter = function(agent)
		agent.stand()
		leaveCover(agent)
		agent.coverRing = 0
		agent.coverStart = between(agent, 0, 360)
		agent.coverGo = nil
		if agent.target then
			agent.target.hitAt = agent.now -- it remembers where the shots come from while it hides
		end
	end,
	tick = function(agent)
		if not agent.target then
			return "failure"
		end
		agent.coverRing += 1
		if agent.coverRing == 1 then
			agent.coverAt = hidingPlace(agent, own(agent))
		end
		local radius, index = COVER_RINGS[agent.coverRing], 0
		while not agent.coverAt and index < COVER_ANGLES do
			local angle = agent.coverStart + index * 360 / COVER_ANGLES
			agent.coverAt = hidingPlace(agent, EnemyGeometry.around(own(agent), 1, 0, angle, radius))
			index += 1
		end
		if agent.coverAt then
			agent.coverGo = agent.coverAt
			return "success"
		end
		if agent.coverRing < #COVER_RINGS then
			return "running"
		end
		agent.coverGo = backOff(agent)
		return "success"
	end,
	halt = leaveCover,
})

local walkToCover = action({
	enter = function(agent)
		agent.coverEnds = agent.now + COVER_WALK_SECONDS
	end,
	tick = function(agent)
		local point = agent.coverGo
		local state = if agent.now >= agent.coverEnds then "blocked" else agent.go(point, "chase")
		if state == "blocked" then
			if agent.coverAt then
				agent.badCover(agent.coverAt)
				leaveCover(agent)
			end
			return "failure"
		end
		return if state == "moving" then "running" else "success"
	end,
	halt = leaveCover,
})

-- Waits there, looking at where the shots come from. It has not found a good place when it is hit or sees the target.
local waitInCover = action({
	enter = function(agent)
		agent.coverSince = agent.now
		agent.coverEnds = agent.now + between(agent, 2.5, 5)
	end,
	tick = function(agent)
		local target = agent.target
		if not agent.coverAt or not target then
			return "success"
		end
		agent.stand()
		agent.look(target)
		if agent.hurtAt > agent.coverSince or target.visible then
			agent.badCover(agent.coverAt)
			leaveCover(agent)
			return "failure"
		end
		if agent.now >= agent.coverEnds then
			leaveCover(agent)
			return "success"
		end
		return "running"
	end,
	halt = leaveCover,
})

local cover = guard(hasTarget, sequence({ findCover, walkToCover, waitInCover }))

-- ===== the fight =====

-- An archer or caster shoots; only somebody close is struck.
local function chooseMove(agent: any)
	if agent.personality.shot and not agent.close() then
		agent.move = EnemyMoves.shots[agent.personality.shot]
		return
	end
	local distance = EnemyGeometry.distance(own(agent), agent.target)
	agent.move = EnemyMoves.pick(agent.personality.moves, distance, agent.random())
end

-- Before a shot it only needs to see the target from near enough. No blow to reach, so no "no way" either: with
-- nowhere to go it ends the attempt and keeps its distance.
local function takeAim(agent: any, move: any): string
	local target = agent.target
	if agent.now > agent.approachEnds then
		return "failure"
	end
	if target.visible and EnemyGeometry.distance(own(agent), target) <= move.to then
		agent.stand()
		agent.look(target)
		return if agent.now >= agent.shotReadyAt then "success" else "failure"
	end
	return if agent.go(target, "chase") == "blocked" then "failure" else "running"
end

local approach = action({
	enter = function(agent)
		agent.approachEnds = agent.now + APPROACH_SECONDS
		chooseMove(agent)
	end,
	tick = function(agent)
		if agent.personality.shot then
			local aims = agent.move ~= nil and agent.move.shot ~= nil
			if aims == agent.close() then
				chooseMove(agent) -- the target came close or got away
			end
			if agent.move and agent.move.shot then
				return takeAim(agent, agent.move)
			end
		end
		local move = agent.move
		local distance = EnemyGeometry.distance(own(agent), agent.target)
		local level = onLevel(agent)
		if agent.now > agent.approachEnds then
			if not level and distance <= agent.reachOf(move) then
				agent.noWay() -- right above or below it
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
			agent.noWay()
			return "failure"
		end
		return "running"
	end,
})

-- Where a blow comes from. Only in the directional prototype: otherwise nil, and no chance is used up.
local function chooseDirection(agent: any, move: any): string?
	return if agent.directional and not move.shot then EnemyMoves.directionOf(move, agent.random()) else nil
end

local windUp = action({
	enter = function(agent)
		local move = agent.move
		agent.committed = true
		agent.recovering = false
		agent.turnBlows, agent.turnDamage = 0, 0
		agent.stand()
		agent.look(agent.aim)
		if move.feint then
			agent.feint(move, chooseDirection(agent, move)) -- the real blow chooses again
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

-- Every blow of a turn begins here. False when it cannot strike now.
local function begin(agent: any, move: any): boolean
	if not agent.strike(move, chooseDirection(agent, move)) then
		return false
	end
	agent.turnBlows += 1
	agent.turnDamage += move.damage
	return true
end

local blow = action({
	enter = function(agent)
		agent.struck = begin(agent, agent.move)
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

-- ===== combos: agent.move is the last blow that was struck, agent.nextMove the one that comes =====

-- Gets the next blow of the combo ready; false (and no combo any more) when there is none or the turn is full.
local function planFollowUp(agent: any): boolean
	agent.comboStep += 1
	local id = agent.chain and agent.chain.moves[agent.comboStep]
	local move = if id then EnemyMoves.byId[id] else nil
	if not move or not EnemyMoves.fitsTurn(agent.turnBlows, agent.turnDamage, move) then
		agent.chain = nil
		return false
	end
	agent.nextMove = move
	agent.followUpAt = agent.now + EnemyMoves.MIN_RECOVER
	return true
end

local function canFollowUp(agent: any, move: any): boolean
	local target = agent.target
	if agent.interrupted or not target or not onLevel(agent) then
		return false
	end
	if EnemyGeometry.distance(own(agent), target) > move.to then
		return false
	end
	local dx, dz = EnemyGeometry.direction(own(agent), target)
	return EnemyGeometry.angle(agent.facing.lookX, agent.facing.lookZ, dx, dz) <= COMBO_ARC
end

-- One step of a combo; false when it is over. All times count from the moment a blow has been decided.
local function followCombo(agent: any): boolean
	if not agent.chain then
		return false
	end
	if agent.followingUp then
		if agent.striking() then
			follow(agent, agent.move)
			return true
		end
		agent.followingUp = false
		agent.lastStrike = agent.now
		agent.openUntil = agent.now + agent.move.recover
		return planFollowUp(agent)
	end
	if agent.now < agent.followUpAt then
		follow(agent, agent.nextMove)
		return true
	end
	if not canFollowUp(agent, agent.nextMove) or not begin(agent, agent.nextMove) then
		agent.chain = nil
		return false
	end
	agent.move = agent.nextMove
	agent.followingUp = true
	return true
end

-- Open after the blow, or straight on into another one.
local recover = action({
	enter = function(agent)
		agent.recovering = true -- the blow is over: from here on a hit may push it (EnemyBrain.push)
		agent.openUntil = agent.now + agent.move.recover
		local again = agent.target ~= nil
			and not agent.move.shot
			and agent.combo < 2
			and EnemyGeometry.distance(own(agent), agent.target) < 7
			and onLevel(agent)
			and agent.random() < agent.personality.combo
		agent.chain, agent.comboStep = nil, 0
		agent.followingUp, agent.interrupted = false, false
		local combos = agent.personality.combos
		if again and combos then
			agent.chain = EnemyMoves.pickCombo(combos, agent.random())
			again = planFollowUp(agent)
		end
		agent.combo = if again then agent.combo + 1 else 0
		if again and not combos then
			agent.move = EnemyMoves.byId.quick
			agent.strikeAgain = agent.now + EnemyMoves.MIN_RECOVER
		else
			agent.strikeAgain = nil
		end
	end,
	tick = function(agent)
		agent.stand()
		if followCombo(agent) then
			return "running"
		end
		if agent.strikeAgain or agent.striking() then
			follow(agent, agent.move)
		end
		if agent.strikeAgain and agent.now >= agent.strikeAgain then
			agent.strikeAgain = nil
			agent.struck = agent.target ~= nil and begin(agent, agent.move)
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
	cover = cover,
} :: { [string]: any }
