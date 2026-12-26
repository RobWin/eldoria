--!strict
--[[
	Eldoria - animal behaviour (pure: no Instances, no services; injected clock and RNG).
	States idle / graze / rest / walk / alert / flee (birds: idle / graze / flap / walk, they never rest).
	Positions are { x, z } in studs. A threat (wild animals) or an alarm ends graze and rest at once; a tame animal
	ignores both and finishes what it does.

	  local brain = WildlifeBrain.new(species, home, { now = os.clock, random = function() return ... end,
	      valid = function(from, to) return true end })   -- may the animal walk from `from` to `to`
	  local state, goal, speed = brain:step(position, threat) -- threat: nearest player { x, z } or nil; goal nil: stand
	  brain:alarm(threat)                                     -- a herd member fled

	With a fifth argument, `wander` in studs, the animal is tame: it stays around its fixed home, ignores threats and
	alarms, and birds flap now and then (state "flap").
]]

export type Point = { x: number, z: number }

local WildlifeBrain = {}
WildlifeBrain.__index = WildlifeBrain

-- PLACEHOLDER balancing numbers (studs, studs per second). graze / rest: seconds { min, max }. A graze or rest state is
-- never shorter than the longest clip the client plays in it (WildlifeClips: deer graze 9 s, deer lie 14 s, ...), so
-- a clip is not cut by the next state; tests/shared/WildlifeCases.luau compares the two.
local GRAZE_DEER = { 9, 14 }
local REST_DEER = { 20, 32 } -- one lying clip (14 s), then standing clips
WildlifeBrain.SPECIES = {
	Deer = {
		walk = 3.6,
		run = 22,
		alert = 42,
		flee = 24,
		safe = 75,
		wander = 30,
		graze = GRAZE_DEER,
		rest = REST_DEER,
	},
	RoeDeer = {
		walk = 2.4,
		run = 20,
		alert = 38,
		flee = 22,
		safe = 70,
		wander = 24,
		graze = GRAZE_DEER,
		rest = REST_DEER,
	},
	Rabbit = {
		walk = 4,
		run = 17,
		alert = 28,
		flee = 14,
		safe = 45,
		wander = 14,
		graze = { 6, 10 },
		rest = { 14, 26 },
	},
}
WildlifeBrain.TAME = {
	Deer = { walk = 3, graze = GRAZE_DEER, rest = REST_DEER },
	RoeDeer = { walk = 2.4, graze = GRAZE_DEER, rest = REST_DEER },
	Rabbit = { walk = 3.5, graze = { 6, 10 }, rest = { 14, 26 } },
	Wolf = { walk = 3.5, graze = { 6, 10 }, rest = { 16, 28 } },
	Pig = { walk = 2.4, graze = { 6, 10 }, rest = { 16, 28 } },
	Sheep = { walk = 2.2, graze = { 6, 10 }, rest = { 16, 28 } },
	Goat = { walk = 2.6, graze = { 6, 10 }, rest = { 16, 28 } },
	Cow = { walk = 2.6, graze = { 6, 10 }, rest = { 18, 30 } },
	Horse = { walk = 3.8, graze = { 6, 10 }, rest = { 16, 28 } },
	Hen = { walk = 1.3, flap = true },
	Rooster = { walk = 1.5, flap = true },
	Goose = { walk = 1.7, flap = true },
}
local FLAP = { 2, 2 } -- one wing beat clip
local IDLE = { 2, 5 }
local GRAZE = { 5, 12 } -- birds (peck), no clip length to respect
local WALK_TIMEOUT = 12
local ALERT_PATIENCE = 4 -- seconds a threat inside the alert radius is watched before the animal leaves
local ALERT_MARGIN = 8
local FLEE_MIN = 3
local FLEE_LEG = 30
local ARRIVE = 2.5
local STUCK_SECONDS = 1.5
local STUCK_STUDS = 1
-- Flight headings tried, degrees off the direction away from the threat.
local TURNS = { 0, 35, -35, 70, -70, 110, -110 }

local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

function WildlifeBrain.new(species: string, home: Point, deps: any, wander: number?): any
	local stats = ((if wander then WildlifeBrain.TAME else WildlifeBrain.SPECIES) :: any)[species]
	assert(stats, "unknown species " .. species)
	local self = setmetatable({
		stats = stats,
		tame = wander ~= nil,
		wander = wander or stats.wander,
		home = { x = home.x, z = home.z },
		deps = deps,
		state = "idle",
		goal = nil :: Point?,
		since = 0,
		duration = 0,
		threat = nil :: Point?,
		checkAt = 0,
		checkPos = nil :: Point?,
	}, WildlifeBrain)
	self:enter("idle", IDLE)
	return self
end

function WildlifeBrain.enter(self: any, state: string, range: { number }?)
	self.state = state
	self.goal = nil
	self.since = self.deps.now()
	self.duration = if range then range[1] + self.deps.random() * (range[2] - range[1]) else 0
	self.checkPos = nil
end

local function wanderGoal(self: any, position: Point): Point?
	for _ = 1, 6 do
		local angle = self.deps.random() * 2 * math.pi
		local radius = self.wander * (0.3 + 0.7 * self.deps.random())
		local goal =
			{ x = self.home.x + math.cos(angle) * radius, z = self.home.z + math.sin(angle) * radius }
		if self.deps.valid(position, goal) then
			return goal
		end
	end
	return nil
end

local function fleeGoal(self: any, position: Point, threat: Point): Point?
	local away = math.atan2(position.z - threat.z, position.x - threat.x)
		+ math.rad((self.deps.random() - 0.5) * 30)
	for _, turn in TURNS do
		local angle = away + math.rad(turn)
		local goal =
			{ x = position.x + math.cos(angle) * FLEE_LEG, z = position.z + math.sin(angle) * FLEE_LEG }
		if self.deps.valid(position, goal) then
			return goal
		end
	end
	return nil
end

-- True when the animal has not moved for a while (a wall or a tree in the way).
local function stuck(self: any, position: Point): boolean
	local now = self.deps.now()
	if not self.checkPos then
		self.checkPos, self.checkAt = position, now
		return false
	end
	if now - self.checkAt < STUCK_SECONDS then
		return false
	end
	local moved = distance(position, self.checkPos)
	self.checkPos, self.checkAt = position, now
	return moved < STUCK_STUDS
end

function WildlifeBrain.startFlight(self: any, position: Point, threat: Point)
	self:enter("flee", nil)
	self.threat = threat
	self.goal = fleeGoal(self, position, threat)
end

function WildlifeBrain.alarm(self: any, threat: Point)
	if not self.tame and self.state ~= "flee" then
		self:enter("flee", nil)
		self.threat = threat
	end
end

function WildlifeBrain.step(self: any, position: Point, threat: Point?): (string, Point?, number)
	local stats = self.stats
	if self.tame then
		threat = nil
	end
	local elapsed = self.deps.now() - self.since
	local near = if threat then distance(position, threat) else math.huge

	if self.state == "flee" then
		self.threat = threat or self.threat
		if elapsed >= FLEE_MIN and near >= stats.safe then
			self.home = { x = position.x, z = position.z }
			self:enter("idle", IDLE)
		elseif not self.goal or distance(position, self.goal) <= ARRIVE or stuck(self, position) then
			self.goal = fleeGoal(self, position, self.threat)
			self.checkPos = nil
		end
	elseif threat and near <= stats.flee then
		self:startFlight(position, threat)
	elseif self.state == "alert" then
		if near > stats.alert + ALERT_MARGIN then
			self:enter("idle", IDLE)
		elseif threat and elapsed >= ALERT_PATIENCE then
			self:startFlight(position, threat)
		end
	elseif threat and near <= stats.alert then
		self:enter("alert", nil)
	elseif self.state == "walk" then
		local goal = self.goal
		if
			not goal
			or distance(position, goal) <= ARRIVE
			or elapsed >= WALK_TIMEOUT
			or stuck(self, position)
		then
			self:enter("idle", IDLE)
		end
	elseif elapsed >= self.duration then
		local roll = self.deps.random()
		if self.state == "idle" and roll < 0.35 then
			self:enter("graze", stats.graze or GRAZE)
		elseif self.state == "idle" and roll < 0.5 and stats.rest then
			self:enter("rest", stats.rest)
		elseif self.state == "graze" and stats.flap and roll < 0.25 then
			self:enter("flap", FLAP)
		elseif self.state == "graze" and stats.rest and roll < 0.3 then
			self:enter("rest", stats.rest)
		elseif self.state == "rest" then
			self:enter("idle", IDLE) -- gets up and stands a moment before it does anything else
		else
			local goal = if roll < 0.85 then wanderGoal(self, position) else nil
			if goal then
				self:enter("walk", nil)
				self.goal = goal
			else
				self:enter("idle", IDLE)
			end
		end
	end

	local speed = if self.state == "flee" then stats.run else stats.walk
	return self.state, self.goal, speed
end

return WildlifeBrain
