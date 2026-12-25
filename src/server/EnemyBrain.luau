--!strict
--[[
	EnemyBrain - the mind of every hostile enemy (ADR 0026): it senses (EnemySenses), decides (EnemyUtility), carries
	out (EnemyTactics) and shares with its group (EnemySquad). Pure; EnemyHost supplies the world and the vendor
	Mobs.luau remains the only owner of bodies, blows and damage. Nothing here can hurt a player except ports.strike.

	brain.adopt(body, info)   info = { template, boss?, sight, walkSpeed, group?, post? }
	  group  id of the camp; enemies of one group warn each other and fight together
	  post   { x, y, z, radius, spot, duty, wander, round = { points }, loop }; missing = around its own place
	brain.step(body)   one decision step (0.2 s)   brain.struck(body, playerId?)   brain.forget(body, died)

	ports, none may yield:
	  now(), random()   players() -> { { id, x, y, z, speed, lookX, lookZ, blocking } } living ones
	  position(body) -> { x, y, z }   facing(body) -> lookX, lookZ   health(body) -> 0..1
	  sees(body, id) -> boolean       nothing solid between the two
	  clear(body, from, to), path(body, from, to, done)   see EnemyNavigator
	  ground(body, point) -> y?       height of the root of this body when it stands on the ground below the point;
	                                  nil = nothing below. Everything the navigator gets has such a standing height.
	  walk(body, point, speed, jump)  halt(body)  look(body, point?)  nil = look where it walks
	  strike(body, id, move) -> boolean   striking(body) -> boolean   feint(body, id, move)   say(body, bark)
	  warp(body, point)   puts a stuck enemy back to its post; only used when no player is near
]]

local BehaviorTree = require(script.Parent.BehaviorTree)
local EnemyGeometry = require(script.Parent.EnemyGeometry)
local EnemyNavigator = require(script.Parent.EnemyNavigator)
local EnemyPersonalities = require(script.Parent.EnemyPersonalities)
local EnemySenses = require(script.Parent.EnemySenses)
local EnemySquad = require(script.Parent.EnemySquad)
local EnemyTactics = require(script.Parent.EnemyTactics)
local EnemyUtility = require(script.Parent.EnemyUtility)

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

local distance = EnemyGeometry.distance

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
		local group = groups[id] or { id = id, members = {}, fallen = 0, rallyUntil = 0 }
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
		local close = agent.personality.keep * 1.2 + 4
		if distance(agent.position, target) < close and target.visible and away < limit * 1.3 then
			return false
		end
		return agent.tethered or distance(centre, target) > limit
	end

	-- Its place in the formation: an angle around the target, counted from the side of the group.
	local function takeSlots(group: any, now: number)
		if now < (group.slotsAt or 0) then
			return
		end
		group.slotsAt = now + 1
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

	local function facts(agent: any, seen: any): any
		local target = agent.target
		local known = target ~= nil and target.known
		local visible = known and target.visible
		local count = #living(agent.group)
		local outside = isOutside(agent)
		agent.outsideSince = if outside then agent.outsideSince or agent.now else nil
		local token = false
		local noWay = agent.now < agent.noWayUntil
		if visible and not outside and not noWay then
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
		agent.committed = false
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
			agent.pauseUntil = agent.now + 1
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
		function agent.strike(move: any): boolean
			return agent.targetId ~= nil and ports.strike(body, agent.targetId, move) == true
		end
		function agent.striking(): boolean
			return ports.striking(body)
		end
		function agent.feint(move: any)
			if agent.targetId ~= nil then
				ports.feint(body, agent.targetId, move)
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
		local base = EnemyPersonalities.get(info.template, info.boss)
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
			noWayUntil = -math.huge,
			hurtAt = -math.huge,
			provokedUntil = -math.huge,
			spokenAt = {},
			pauseUntil = -math.huge,
			calledAt = -math.huge,
			committed = false,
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
		agent.now, agent.steppedAt = now, now
		agent.position = ports.position(body)
		agent.health = ports.health(body)

		-- Senses.
		local eye = { x = agent.position.x, z = agent.position.z, lookX = 0, lookZ = 0 }
		eye.lookX, eye.lookZ = ports.facing(body)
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
			knewSomebody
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
		takeSlots(agent.group, now)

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
		agent.hurtAt = now
		agent.provokedUntil = now + EnemyBrain.PROVOKED_SECONDS
		agent.thinkAt = now
		for _, player in ipairs(ports.players()) do
			if player.id == id then
				EnemySenses.hit(agent.beliefs, id, ports.position(body), player, now)
			end
		end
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
