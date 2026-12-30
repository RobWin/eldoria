--!strict
--[[
	EnemyBrain - the mind of every hostile enemy (ADR 0026): it senses (EnemySenses), decides (EnemyUtility), carries
	out (EnemyTactics) and shares with its group (EnemySquad). Pure; EnemyHost supplies the world and the vendor
	Mobs.luau remains the only owner of bodies, blows and damage. Nothing here can hurt a player except ports.strike.

	brain.adopt(body, info)   info = { template, boss?, sight, walkSpeed, group?, post? }
	  group  id of the camp; enemies of one group warn each other and fight together
	  post   { x, y, z, radius, spot, duty, wander, round = { points }, loop }; missing = around its own place
	brain.step(body)   one decision step (0.2 s)   brain.struck(body, playerId?)   brain.forget(body, died)
	brain.push(body, from, studs) -> boolean   knockback: slides away from the point `from`, facing it. Refused for a boss, for
	  IMMUNE_SECONDS after the last push, from the wind-up to the end of a blow, and where there is no free, even ground in
	  its area; then nothing changes. A push breaks off no plan: the enemy goes on with it SHOVE_SECONDS later.
	  A fourth argument true ignores IMMUNE_SECONDS, and nothing else (last blow of a player's combo).
	brain.interrupt(body, seconds) -> boolean   a blow of a player's combo: its plan ends at once, also in the middle of a
	  blow, and it stands still for `seconds`. Never a boss. The caller (Mobs.interrupt) takes back the blow itself.

	ports, none may yield:
	  now(), random()   players() -> { { id, x, y, z, speed, lookX, lookZ, blocking, sneaking } } living ones
	  position(body) -> { x, y, z }   facing(body) -> lookX, lookZ   health(body) -> 0..1
	  sees(body, id) -> boolean       nothing solid between the two
	  clear(body, from, to), path(body, from, to, done)   see EnemyNavigator
	  ground(body, point) -> y?       height of the root of this body when it stands on the ground below the point;
	                                  nil = nothing below. Everything the navigator gets has such a standing height.
	  walk(body, point, speed, jump)  halt(body)  look(body, point?)  nil = look where it walks
	  strike(body, id, move) -> boolean   striking(body) -> boolean   feint(body, id, move)   say(body, bark)
	  warp(body, point)   puts a stuck enemy back to its post; only used when no player is near
	  ranged                          true: archers and casters shoot (switch EldoriaEnemyRanged)
	  hides(body, point, target) -> boolean   a body of this kind standing at point (a standing height, as from ground) cannot
	                                  be seen from the place of the target belief
]]

local BehaviorTree = require(script.Parent.BehaviorTree)
local EnemyGeometry = require(script.Parent.EnemyGeometry)
local EnemyMoves = require(script.Parent.EnemyMoves)
local EnemyNavigator = require(script.Parent.EnemyNavigator)
local EnemyPersonalities = require(script.Parent.EnemyPersonalities)
local EnemySenses = require(script.Parent.EnemySenses)
local EnemySquad = require(script.Parent.EnemySquad)
local EnemyTactics = require(script.Parent.EnemyTactics)
local EnemyUtility = require(script.Parent.EnemyUtility)
local KnockbackRules = require(script.Parent.KnockbackRules)

local EnemyBrain = {}

EnemyBrain.THINK_SECONDS = 0.4 -- between two decisions
EnemyBrain.SHOUT_SECONDS = 1.1 -- an enemy killed before its shout ends has warned nobody
EnemyBrain.CALL_SECONDS = 1 -- between two updates to the comrades during a fight
EnemyBrain.PROVOKED_SECONDS = 8 -- after a hit it may leave its area by PROVOKED_FACTOR
EnemyBrain.PROVOKED_FACTOR = 1.5
EnemyBrain.BARK_SECONDS = 6 -- the same enemy does not say the same thing again sooner
EnemyBrain.CIRCLE_PACE = 0.7
EnemyBrain.MAX_SPEED = 22
EnemyBrain.LOST_SECONDS = 20 -- without a way to its post for this long it is put back
EnemyBrain.UNSEEN = 150 -- only with no player this near
EnemyBrain.DEFAULT_WANDER = 12
EnemyBrain.EDGE_FACTOR = 1.3 -- it fights, and takes cover, up to this far beyond the border of its area
EnemyBrain.NO_WAY_SECONDS = 5 -- after finding no way to the target it does not try to attack for this long
EnemyBrain.PERCH_SECONDS = 25 -- a place nobody can reach is remembered for this long (and PERCH_SPREAD more, by agent)
EnemyBrain.PERCH_SPREAD = 6 -- seconds; each enemy has its own, so a group does not leave cover in the same moment
EnemyBrain.PERCH_HEIGHT = 4 -- studs above the enemy from which on a player stands out of reach
EnemyBrain.PERCH_RADIUS = 6 -- studs; on the same level the player must still be at the place where there was no way
EnemyBrain.COVER_SECONDS = 6 -- a shot makes the group take cover for this long
EnemyBrain.CLOSE_RANGE = 7 -- somebody this near, in sight and on its level, is fought, not hidden from
EnemyBrain.SAME_LEVEL = 4

local distance = EnemyGeometry.distance
local function shotOf(agent: any): any
	return EnemyMoves.shots[agent.personality.shot or ""]
end

local BAD_COVER_KEPT = 4 -- places where hiding failed that the group remembers
local COVER_APART = 4 -- studs between the places of two hiding enemies
local SHOVE_LOOK = 30 -- studs to the point a pushed enemy looks at; far away, so the direction stays while it slides

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function EnemyBrain.new(ports: any): any
	local brain: any = {}
	local agents: { [any]: any } = {}
	local groups: { [any]: any } = {}
	local turns = EnemySquad.newTurns()
	local born = 0

	local function living(group: any): { any }
		return group.members
	end

	local function newGroup(id: any): any
		local group = groups[id]
			or { id = id, members = {}, fallen = 0, rallyUntil = 0, perches = {}, shotAt = {}, badCover = {} }
		groups[id] = group
		return group
	end

	-- What the caller knows now, told to everybody of the group within `range`.
	local function share(agent: any, range: number)
		for _, comrade in ipairs(living(agent.group)) do
			if comrade ~= agent and distance(comrade.position, agent.position) <= range then
				for id, belief in pairs(agent.beliefs) do
					if belief.known then
						EnemySenses.told(comrade.beliefs, id, belief, belief.seenAt)
					end
				end
			end
		end
	end

	-- The nearest known player; otherwise the most suspicious place. It keeps its target unless another is much nearer.
	local function chooseTarget(agent: any)
		local best, bestScore, bestId = nil, math.huge, nil
		for id, belief in pairs(agent.beliefs) do
			if belief.known or belief.sure >= EnemySenses.SUSPICIOUS then
				local score = distance(agent.position, belief)
					+ (if belief.known then 0 else 10000)
					+ (if belief.visible then 0 else 40)
					- (if id == agent.targetId then 12 else 0)
				if score < bestScore then
					best, bestScore, bestId = belief, score, id
				end
			end
		end
		agent.target, agent.targetId = best, bestId
		agent.aim = best or agent.aim
	end

	-- May it fight there? The area is the circle of its post; an enemy on its round fights around where it met somebody.
	local function isOutside(agent: any): boolean
		local target = agent.target
		if not target or not target.known then
			agent.tethered = false
			return false
		end
		local limit = agent.post.radius
			* (if agent.now < agent.provokedUntil then EnemyBrain.PROVOKED_FACTOR else 1)
		local centre = agent.anchor
		local away = distance(centre, agent.position)
		-- Once turned back it stays turned back until it is well inside again; no yo-yo at the border.
		if away > limit then
			agent.tethered = true
		elseif away < limit * 0.6 then
			agent.tethered = false
		end
		-- It neither turns its back on somebody next to it nor stands there idle: as long as the player stays within
		-- the distance at which it circles, it fights, a little beyond the border too.
		-- An archer or caster does so as far as it shoots.
		local shot = shotOf(agent)
		local close = if shot then shot.to else agent.personality.keep * 1.2 + 4
		if
			distance(agent.position, target) < close
			and target.visible
			and away < limit * EnemyBrain.EDGE_FACTOR
		then
			return false
		end
		return agent.tethered or distance(centre, target) > limit
	end

	-- Its place in the formation: an angle around the target, counted from the side of the group. `alive` = the ids of
	-- the living players; the group forgets what it knows about the others.
	local function takeSlots(group: any, now: number, alive: { [any]: any })
		if now < (group.slotsAt or 0) then
			return
		end
		group.slotsAt = now + 1
		for id in pairs(group.perches) do
			group.perches[id] = if alive[id] then group.perches[id] else nil
		end
		for id in pairs(group.shotAt) do
			group.shotAt[id] = if alive[id] then group.shotAt[id] else nil
		end
		local fighting: { [any]: { any } } = {}
		for _, agent in ipairs(living(group)) do
			agent.slot = 0
			if agent.target and agent.target.known then
				local list = fighting[agent.targetId] or {}
				table.insert(list, agent)
				fighting[agent.targetId] = list
			end
		end
		for _, list in pairs(fighting) do
			table.sort(list, function(a, b)
				if a.personality.boss ~= b.personality.boss then
					return a.personality.boss
				end
				return a.born < b.born
			end)
			local x, z = 0, 0
			for _, agent in ipairs(list) do
				x += agent.position.x / #list
				z += agent.position.z / #list
			end
			for index, agent in ipairs(list) do
				agent.slot = EnemySquad.slotAngle(list[1].personality.formation, index, #list)
				agent.slotFrom = { x = x, z = z }
			end
		end
	end

	local function isBehind(agent: any, seen: any): boolean
		if not seen then
			return false
		end
		local dx, dz = EnemyGeometry.direction(seen, agent.position)
		return EnemyGeometry.angle(seen.lookX, seen.lookZ, dx, dz) > 80
	end

	-- Where the target would stand if it had its feet on the ground (a jump changes nothing).
	local function levelOf(agent: any, belief: any): number
		return ports.ground(agent.body, belief) or belief.y
	end

	-- Does the target stand where the group found no way: above the enemy, or still where it stood then?
	local function onPerch(agent: any): boolean
		local target = agent.target
		local perch = if target and target.known then agent.group.perches[agent.targetId] else nil
		if not perch or agent.now >= perch.untilAt + agent.perchSpread then
			return false
		end
		-- Up there the shooter may walk about; on the level it is the same place.
		if perch.raised then
			return levelOf(agent, target) > agent.position.y + EnemyBrain.PERCH_HEIGHT
		end
		return distance(target, perch) <= EnemyBrain.PERCH_RADIUS
	end

	local function facts(agent: any, seen: any): any
		local target = agent.target
		local known = target ~= nil and target.known
		local visible = known and target.visible
		local count = #living(agent.group)
		local outside = isOutside(agent)
		agent.outsideSince = if outside then agent.outsideSince or agent.now else nil
		-- Who shoots and sees the target needs no way to it.
		local perched = onPerch(agent) and not (visible and shotOf(agent))
		agent.wasPerched, agent.wasOutside = perched, outside -- what brain.struck goes by
		local noWay = agent.now < agent.noWayUntil and perched
		-- Hit from where it cannot fight back. Somebody right in front of it is fought instead.
		local close = agent.close()
		local shot = agent.now - (agent.group.shotAt[agent.targetId] or -math.huge) < EnemyBrain.COVER_SECONDS
		local underFire = known and (perched or outside) and not close and (shot or agent.goal == "cover")
		local token = false
		local ready = close or not shotOf(agent) or agent.now >= agent.shotReadyAt -- else it takes no turn
		if visible and not outside and not noWay and not underFire and ready then
			local limit = if agent.now < agent.group.rallyUntil
				then EnemySquad.RALLY_TURNS
				else EnemySquad.TURNS
			token = agent.personality.boss
				or turns.request(agent.targetId, agent, agent.now, agent.lastStrike, limit)
		end
		return {
			suspicious = target ~= nil and not known,
			known = known,
			visible = visible,
			outside = outside,
			watched = if outside then agent.now - agent.outsideSince else 0,
			distance = if target then distance(agent.position, target) else math.huge,
			health = agent.health,
			comrades = count - 1,
			morale = count / math.max(1, count + agent.group.fallen),
			token = token,
			noWay = noWay,
			underFire = underFire,
			flankRole = EnemySquad.isFlank(agent.slot),
			behind = visible and isBehind(agent, seen),
			blocking = visible and seen ~= nil and seen.blocking == true,
			sinceStrike = agent.now - agent.lastStrike,
			sinceHurt = agent.now - agent.hurtAt,
		}
	end

	local function endPlan(agent: any)
		if agent.plan then
			BehaviorTree.stop(agent.plan)
			agent.plan = nil
		end
		agent.committed, agent.recovering = false, false
	end

	local function setGoal(agent: any, goal: string)
		if agent.goal ~= goal then
			endPlan(agent)
			agent.goal = goal
			ports.look(agent.body, nil)
		end
		if goal ~= "strike" then
			turns.release(agent) -- a turn it does not use belongs to the next one
		end
		if not agent.plan then
			agent.plan = BehaviorTree.start(EnemyTactics[goal], agent)
		end
	end

	-- A boss crosses into its next phase: it stops for a moment, says so, and changes.
	local function checkPhase(agent: any)
		local phases = agent.base.phases
		local phase = agent.phase
		while phases[phase + 1] and agent.health <= phases[phase + 1].below do
			phase += 1
		end
		if phase == agent.phase then
			return
		end
		agent.phase = phase
		agent.personality = EnemyPersonalities.inPhase(agent.base, phase)
		agent.spokenAt.phase = nil -- never left out
		agent.say("phase")
		if phases[phase].rally then
			agent.group.rallyUntil = agent.now + 10
			agent.group.fallen = 0
			share(agent, agent.post.radius * 1.5)
		end
		if not agent.committed then
			endPlan(agent)
			agent.pauseUntil = math.max(agent.pauseUntil, agent.now + 1)
		end
	end

	local function equip(agent: any)
		local body = agent.body
		local navigator = EnemyNavigator.new({
			clear = function(from: any, to: any): boolean
				return ports.clear(body, from, to)
			end,
			path = function(from: any, to: any, done: any)
				ports.path(body, from, to, done)
			end,
		})
		agent.random = ports.random
		agent.directional = ports.directional == true -- blows carry a direction (EnemyTactics)

		local function speed(pace: string): number
			local factor = if pace == "circle" then EnemyBrain.CIRCLE_PACE else agent.personality.pace[pace]
			return math.min(agent.walkSpeed * factor, EnemyBrain.MAX_SPEED)
		end

		-- near: stop this many studs before the point.
		function agent.go(point: any, pace: string, near: number?): string
			if near and distance(agent.position, point) <= near then
				agent.stand()
				return "arrived"
			end
			-- A copy: the point may be a belief or a post. Whoever jumps or stands on something is reached on the ground.
			local goal = { x = point.x, y = ports.ground(body, point) or point.y, z = point.z }
			local nextPoint, jump, state = navigator.step(agent.position, goal, agent.now)
			if state == "arrived" then
				agent.halt()
			elseif nextPoint then
				agent.walking = true
				local hx, hz = EnemyGeometry.direction(agent.position, nextPoint)
				if hx ~= 0 or hz ~= 0 then
					agent.heading = { x = hx, z = hz }
				end
				if pace ~= "circle" then
					ports.look(body, nil)
				end
				ports.walk(body, nextPoint, speed(pace), jump)
			end
			return state
		end
		function agent.halt()
			if agent.walking then
				agent.walking = false
				ports.halt(body)
			end
		end
		function agent.stand()
			navigator.reset()
			agent.halt()
		end
		function agent.dash(point: any, studsPerSecond: number)
			agent.walking = true
			ports.walk(body, point, studsPerSecond, false)
		end
		-- Pushed to `point`, away from the direction (dx, dz) it keeps looking in.
		function agent.shove(point: any, dx: number, dz: number)
			navigator.reset()
			agent.look(EnemyGeometry.around(agent.position, dx, dz, 0, SHOVE_LOOK))
			agent.dash(point, KnockbackRules.SPEED)
		end
		function agent.look(point: any)
			ports.look(body, point)
		end
		function agent.clearTo(point: any): boolean
			return ports.clear(body, agent.position, point)
		end
		-- How near it must be to begin this move.
		function agent.reachOf(move: any): number
			return if move then math.min(move.to, 5.5) else 5.5
		end
		-- Somebody it sees stands right in front of it.
		function agent.close(): boolean
			local target = agent.target
			return target ~= nil
				and target.known
				and target.visible
				and distance(agent.position, target) < EnemyBrain.CLOSE_RANGE
				and math.abs(agent.position.y - target.y) <= EnemyBrain.SAME_LEVEL
		end
		function agent.strike(move: any, direction: string?): boolean
			if move.shot and agent.now < agent.shotReadyAt then
				return false
			end
			local begun = agent.targetId ~= nil
				and ports.strike(body, agent.targetId, move, direction) == true
			if begun and move.shot then
				agent.shotReadyAt = agent.now + move.cooldown
			elseif begun then
				agent.group.perches[agent.targetId] = nil -- somebody reaches it after all
			end
			return begun
		end
		-- No way to the target: it is not attacked for a while, and the group remembers where it stands.
		function agent.noWay()
			local group, target = agent.group, agent.target
			agent.noWayUntil = agent.now + EnemyBrain.NO_WAY_SECONDS
			if not target then
				return
			end
			local old = group.perches[agent.targetId]
			if not old or agent.now >= old.untilAt then
				table.clear(group.badCover) -- another place, other hiding places
			end
			group.perches[agent.targetId] = {
				x = target.x,
				z = target.z,
				raised = levelOf(agent, target) > agent.position.y + EnemyBrain.PERCH_HEIGHT,
				untilAt = agent.now + EnemyBrain.PERCH_SECONDS,
			}
			if agent.hurtBy == agent.targetId and agent.now - agent.hurtAt < EnemyBrain.COVER_SECONDS then
				group.shotAt[agent.targetId] = agent.now
			end
		end
		-- Hiding: where may it stand, can the target see that place, and where did it not work.
		function agent.inArea(point: any): boolean
			return distance(agent.anchor, point) <= agent.post.radius * EnemyBrain.EDGE_FACTOR
		end
		function agent.intoArea(point: any): any
			if agent.inArea(point) then
				return point
			end
			return EnemyGeometry.toward(
				{ x = agent.anchor.x, y = point.y, z = agent.anchor.z },
				point,
				agent.post.radius * EnemyBrain.EDGE_FACTOR
			)
		end
		function agent.groundAt(point: any): number?
			return ports.ground(body, point)
		end
		function agent.hides(point: any): boolean
			return agent.target ~= nil and ports.hides(body, point, agent.target) == true
		end
		function agent.coverTaken(point: any): boolean
			for _, comrade in ipairs(living(agent.group)) do
				if
					comrade ~= agent
					and comrade.coverAt
					and distance(comrade.coverAt, point) < COVER_APART
				then
					return true
				end
			end
			for _, bad in ipairs(agent.group.badCover) do
				if distance(bad, point) < COVER_APART then
					return true
				end
			end
			return false
		end
		function agent.badCover(point: any)
			table.insert(agent.group.badCover, { x = point.x, y = point.y, z = point.z })
			if #agent.group.badCover > BAD_COVER_KEPT then
				table.remove(agent.group.badCover, 1)
			end
		end
		function agent.striking(): boolean
			return ports.striking(body)
		end
		function agent.feint(move: any, direction: string?)
			if agent.targetId ~= nil then
				ports.feint(body, agent.targetId, move, direction)
			end
		end
		function agent.endTurn()
			turns.release(agent)
		end
		function agent.say(bark: string)
			local last = agent.spokenAt[bark] or -math.huge
			if agent.personality.voice ~= nil and agent.now - last > EnemyBrain.BARK_SECONDS then
				agent.spokenAt[bark] = agent.now
				ports.say(body, bark)
			end
		end
		function agent.slotPoint(gap: number): any
			local target = agent.target
			local dx, dz = EnemyGeometry.direction(target, agent.slotFrom or agent.position)
			if dx == 0 and dz == 0 then
				dx = 1
			end
			return EnemyGeometry.around(target, dx, dz, agent.slot, gap)
		end
		function agent.callForHelp()
			agent.say("help")
			share(agent, agent.post.radius)
		end
		function agent.findRefuge(): any
			local best, bestDistance = nil, math.huge
			for _, comrade in ipairs(living(agent.group)) do
				if comrade ~= agent then
					local d = distance(agent.position, comrade.position)
					if d > 12 and d < bestDistance then
						best, bestDistance = comrade.position, d
					end
				end
			end
			local target = agent.target
			best = best or agent.post.spot
			if target and distance(best, target) < distance(best, agent.position) then
				-- The refuge lies behind the player: straight away instead.
				local dx, dz = EnemyGeometry.direction(target, agent.position)
				return EnemyGeometry.around(agent.position, dx, dz, 0, 30)
			end
			return best
		end

		-- The first living member on the same round leads it. Returns the leader and the own place in the column.
		function agent.leaderOfRound(): (any, number)
			local leader, place = nil, 0
			for _, comrade in ipairs(living(agent.group)) do
				if comrade.post.duty == "patrol" and comrade.goal == "duty" then
					if leader == nil then
						leader = comrade
					else
						place += 1
					end
					if comrade == agent then
						return leader, place
					end
				end
			end
			return agent, 0
		end
		function agent.nearestOfRound(): number
			local best, bestDistance = 1, math.huge
			for index, point in ipairs(agent.post.round) do
				local d = distance(agent.position, point)
				if d < bestDistance then
					best, bestDistance = index, d
				end
			end
			return best
		end
		function agent.advanceRound()
			local count = #agent.post.round
			if agent.post.loop then
				agent.roundIndex = agent.roundIndex % count + 1
				return
			end
			-- There and back again.
			if agent.roundIndex >= count then
				agent.roundStep = -1
			elseif agent.roundIndex <= 1 then
				agent.roundStep = 1
			end
			agent.roundIndex += agent.roundStep
		end
	end

	-- An enemy that cannot get back to its post is put there, but never in front of a player.
	local function rescue(agent: any, sightings: { any })
		local home = agent.goal == "duty"
			and (
				agent.post.duty == "patrol"
				or distance(agent.position, agent.post.spot) <= agent.post.radius
			)
		if agent.goal ~= "duty" or home then
			agent.homeSince = nil
			return
		end
		agent.homeSince = agent.homeSince or agent.now
		if agent.now - agent.homeSince < EnemyBrain.LOST_SECONDS then
			return
		end
		for _, seen in ipairs(sightings) do
			if
				distance(seen, agent.position) < EnemyBrain.UNSEEN
				or distance(seen, agent.post.spot) < EnemyBrain.UNSEEN
			then
				return
			end
		end
		agent.homeSince = nil
		agent.stand()
		ports.warp(agent.body, agent.post.spot)
	end

	function brain.adopt(body: any, info: any): any
		if agents[body] then
			return agents[body]
		end
		born += 1
		local at = ports.position(body)
		local base = EnemyPersonalities.get(info.template, info.boss, ports.ranged == true)
		local post = info.post
			or {
				x = at.x,
				y = at.y,
				z = at.z,
				radius = info.sight * 2,
				spot = at,
				duty = "wander",
				round = {},
				loop = true,
			}
		post.wander = post.wander or EnemyBrain.DEFAULT_WANDER
		local group = newGroup(info.group or body)
		local now = ports.now()
		local agent: any = {
			body = body,
			born = born,
			base = base,
			personality = base,
			phase = 0,
			sight = info.sight,
			walkSpeed = info.walkSpeed,
			post = post,
			anchor = post,
			group = group,
			beliefs = {},
			position = at,
			heading = { x = 1, z = 0 },
			health = 1,
			now = now,
			steppedAt = now,
			thinkAt = now + ports.random() * EnemyBrain.THINK_SECONDS, -- not all of them in the same step
			goal = "duty",
			slot = 0,
			combo = 0,
			roundStep = 1,
			lastStrike = -math.huge,
			shotReadyAt = -math.huge,
			noWayUntil = -math.huge,
			perchSpread = born * 1.7 % EnemyBrain.PERCH_SPREAD, -- its own, see PERCH_SPREAD
			hurtAt = -math.huge,
			provokedUntil = -math.huge,
			spokenAt = {},
			pauseUntil = -math.huge,
			calledAt = -math.huge,
			committed = false,
			recovering = false,
			shovedUntil = nil, -- while it is being pushed
			shoveImmuneUntil = -math.huge,
			tethered = false,
		}
		equip(agent)
		agents[body] = agent
		table.insert(group.members, agent)
		return agent
	end

	function brain.step(body: any)
		local agent = agents[body]
		if not agent then
			return
		end
		local now = ports.now()
		local dt = math.clamp(now - agent.steppedAt, 0, 1)
		agent.now = now
		agent.position = ports.position(body)
		if agent.shovedUntil then
			if now < agent.shovedUntil then
				return
			end
			agent.shovedUntil = nil
			agent.stand()
			agent.look(nil)
		end
		agent.steppedAt = now
		agent.health = ports.health(body)

		-- Senses.
		local eye = { x = agent.position.x, z = agent.position.z, lookX = 0, lookZ = 0 }
		eye.lookX, eye.lookZ = ports.facing(body)
		agent.facing = eye
		local sightings, byId = {}, {}
		for _, player in ipairs(ports.players()) do
			local seen = table.clone(player)
			-- The costly look through the world only where it can matter.
			seen.visible = distance(player, agent.position) <= agent.sight * 1.5
				and ports.sees(body, player.id)
			byId[player.id] = seen
			table.insert(sightings, seen)
		end
		local knewSomebody = agent.target ~= nil and agent.target.known
		local noticed = EnemySenses.update(
			agent.beliefs,
			agent.personality.senses,
			agent.sight,
			eye,
			sightings,
			now,
			dt,
			knewSomebody,
			if agent.goal == "cover" then agent.targetId else nil -- hiding from somebody is not forgetting about it
		)
		chooseTarget(agent)
		local knows = agent.target ~= nil and agent.target.known
		if knows and not knewSomebody then
			agent.anchor = if agent.post.duty == "patrol"
				then { x = agent.position.x, y = agent.position.y, z = agent.position.z }
				else agent.post
		elseif knewSomebody and not knows then
			agent.say("lost")
		end

		-- The alarm: first the shout, then everybody who hears it knows.
		if #noticed > 0 and not knewSomebody then
			agent.say("alarm")
			if agent.personality.calls and not agent.shoutAt then
				agent.shoutAt = now + EnemyBrain.SHOUT_SECONDS
			end
		end
		if agent.shoutAt and now >= agent.shoutAt then
			agent.shoutAt = nil
			agent.calledAt = now
			share(agent, agent.post.radius)
		elseif
			knows
			and agent.target.visible
			and agent.personality.calls
			and not agent.shoutAt
			and now - agent.calledAt >= EnemyBrain.CALL_SECONDS
		then
			agent.calledAt = now
			share(agent, agent.post.radius)
		end

		checkPhase(agent)
		if now < agent.pauseUntil then
			agent.stand()
			if agent.target then
				agent.look(agent.target)
			end
			return
		end
		takeSlots(agent.group, now, byId)

		-- Decide, unless it is in the middle of a blow.
		if not agent.committed and (now >= agent.thinkAt or not agent.plan or knows ~= knewSomebody) then
			agent.thinkAt = now + EnemyBrain.THINK_SECONDS
			local scores = EnemyUtility.score(facts(agent, byId[agent.targetId]), agent.personality)
			setGoal(agent, EnemyUtility.choose(scores, agent.goal, ports.random))
		end
		if agent.goal == "strike" then
			turns.keep(agent, now)
		end
		if BehaviorTree.tick(agent.plan) ~= "running" then
			endPlan(agent)
			if agent.goal == "search" or agent.goal == "investigate" then
				agent.beliefs[agent.targetId or false] = nil -- looked there, found nobody
			end
			agent.thinkAt = now
			agent.goal = "" -- done; it decides afresh in the next step
		end
		rescue(agent, sightings)
	end

	-- Was hit. id = the player who did it, if any.
	function brain.struck(body: any, id: any)
		local agent = agents[body]
		if not agent then
			return
		end
		local now = ports.now()
		agent.hurtAt, agent.hurtBy = now, id
		agent.provokedUntil = now + EnemyBrain.PROVOKED_SECONDS
		agent.thinkAt = now
		for _, player in ipairs(ports.players()) do
			if player.id == id then
				EnemySenses.hit(agent.beliefs, id, ports.position(body), player, now)
			end
		end
		-- The target hits it from where it cannot fight back (as the last decision found it): the group takes cover.
		if id ~= nil and id == agent.targetId and (agent.wasPerched or agent.wasOutside) then
			agent.group.shotAt[id] = now
		end
	end

	-- How far it goes: the whole way, half of it, or nil when neither is free, even and in its area.
	local function shoveTarget(agent: any, dx: number, dz: number, studs: number): any
		local at = agent.position
		for _, length in ipairs({ studs, studs / 2 }) do
			if length >= KnockbackRules.MIN_STUDS then
				local point = EnemyGeometry.around(at, dx, dz, 0, length)
				local beyond = EnemyGeometry.around(at, dx, dz, 0, length + KnockbackRules.MARGIN)
				local allowed = agent.inArea(point)
					or distance(agent.anchor, point) < distance(agent.anchor, at)
				if allowed and ports.clear(agent.body, at, beyond) then
					return point
				end
			end
		end
		return nil
	end

	-- A hit from `from` pushes it. True when it moves.
	function brain.push(body: any, from: any, studs: any, force: boolean?): boolean
		local agent = agents[body]
		if not agent or type(from) ~= "table" then
			return false
		end
		if not (finite(from.x) and finite(from.z) and finite(studs)) then
			return false
		end
		local now = ports.now()
		if agent.personality.boss or (now < agent.shoveImmuneUntil and force ~= true) then
			return false
		end
		-- A blow that has begun is carried out; only afterwards, while it stands open, it can be pushed.
		if ports.striking(body) or (agent.committed and not agent.recovering) then
			return false
		end
		local way = math.min(studs * agent.personality.knock, KnockbackRules.MAX_STUDS)
		if way < KnockbackRules.MIN_STUDS then
			return false
		end
		agent.position = ports.position(body)
		local dx, dz = EnemyGeometry.direction(from, agent.position)
		if dx == 0 and dz == 0 then
			-- Both at the same place: backwards.
			local lookX, lookZ = ports.facing(body)
			dx, dz = -lookX, -lookZ
			if dx == 0 and dz == 0 then
				return false
			end
		end
		local point = shoveTarget(agent, dx, dz, way)
		if not point then
			return false
		end
		agent.shovedUntil = now + KnockbackRules.SHOVE_SECONDS
		agent.interrupted = true -- ends a combo (EnemyTactics)
		agent.shoveImmuneUntil = now + KnockbackRules.IMMUNE_SECONDS
		agent.shove(point, -dx, -dz)
		return true
	end

	-- True when it was broken off and is held now. The turn to attack goes to a comrade.
	function brain.interrupt(body: any, seconds: any): boolean
		local agent = agents[body]
		if not agent or agent.personality.boss or not finite(seconds) or seconds <= 0 then
			return false
		end
		endPlan(agent)
		turns.release(agent)
		agent.stand()
		agent.pauseUntil = math.max(agent.pauseUntil, ports.now() + seconds)
		return true
	end

	-- The body is gone. died = false when the camp was only put away because nobody is near.
	function brain.forget(body: any, died: boolean)
		local agent = agents[body]
		if not agent then
			return
		end
		agents[body] = nil
		turns.forget(agent)
		local group = agent.group
		table.remove(group.members, table.find(group.members, agent) :: number)
		if died then
			group.fallen += 1
		end
		if #group.members == 0 then
			groups[group.id] = nil
		end
	end

	-- For tests and debugging.
	function brain.agentOf(body: any): any
		return agents[body]
	end

	return brain
end

return EnemyBrain
