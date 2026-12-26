--!strict
-- Which library movement clip (AnimationRegistry "movement.*") a character shows, how fast it runs and how much it weighs.
-- Pure: no requires, no services, no CFrames; the caller (EldoriaLibraryMovement) measures the character and writes the
-- joints. Presentation only. docs/ANIMATION-PIPELINE.md (Library movement).
--
-- walk, jog and sprint share ONE normalised phase, so a cross-fade between them keeps the feet in step (all three clips
-- start with the left leg ahead).

export type Clip = { duration: number, speed: number? } -- seconds; studs/s the loop was authored for
export type Motion = {
	clips: { [string]: Clip },
	current: string,
	weights: { [string]: number }, -- cross-fade share per clip; not normalised
	phase: number, -- 0..1 of walk, jog and sprint
	times: { [string]: number }, -- seconds into the other clips
	weight: number, -- of the whole layer, 0 = the Animator's own pose
	arm: number, -- share of the right arm, 0 while a Tool is held
}
export type Input = {
	dt: number,
	speed: number, -- horizontal, studs/s
	vertical: number, -- vertical, studs/s
	base: number, -- own walking speed of the race (baseSpeed)
	airborne: boolean,
	reversed: boolean, -- the walk cycle plays backward
	yield: boolean, -- something else owns the body
	tool: boolean, -- a Tool is held
}

local MovementClips = {}

MovementClips.ORDER = 35 -- lowest layer: under the race guard (40), so every other pose wins
MovementClips.SWITCH_ATTRIBUTE = "EldoriaLibraryMovement" -- of ServerStorage, mirrored to Workspace by the server
MovementClips.BASE_WALK_SPEED = 16 -- SurvivorCoreAdapter.BASE_WALK_SPEED, scaled by RaceData WalkSpeedMult
MovementClips.IDLE_BELOW = 0.5 -- studs/s
MovementClips.WALK_BELOW = 6
MovementClips.SPRINT_ENTER = 1.2 -- times the own base speed (the real sprint is 1.5 times)
MovementClips.SPRINT_LEAVE = 1.1
MovementClips.CLIP_FADE = 0.2 -- seconds for a whole cross-fade between two clips
MovementClips.LAYER_FADE = 0.15 -- seconds for the whole layer (and the right arm) in or out
MovementClips.JUMP_FROM = 10 -- studs/s upward at take-off: a jump, below it a fall
-- The source take-off and landing last 1.3 s, a jump about 0.5 s: both run faster, a landing at a run is cut short.
MovementClips.ONE_SHOT_RATE = 2
MovementClips.LAND_MOVING = 0.12 -- seconds of the landing while already moving

MovementClips.IDS = {
	"movement.idle",
	"movement.walk",
	"movement.jog",
	"movement.sprint",
	"movement.jumpStart",
	"movement.fall",
	"movement.land",
}

local RATES: { [string]: { min: number, max: number } } = {
	["movement.walk"] = { min = 0.5, max = 2 },
	["movement.jog"] = { min = 0.7, max = 1.8 },
	["movement.sprint"] = { min = 0.7, max = 1.6 },
}
local ONE_SHOT = { ["movement.jumpStart"] = true, ["movement.land"] = true }
local IN_AIR = { ["movement.jumpStart"] = true, ["movement.fall"] = true }
local RIGHT_ARM = { RightUpperArm = true, RightLowerArm = true, RightHand = true }
local MAX_STEP = 0.1 -- seconds; bounds a hitch

local function finite(value: number): number
	return if value ~= value or math.abs(value) == math.huge then 0 else value
end

local function towards(value: number, target: number, step: number): number
	return if value < target then math.min(value + step, target) else math.max(value - step, target)
end

function MovementClips.new(clips: { [string]: Clip }): Motion
	local motion: Motion = {
		clips = clips,
		current = "movement.idle",
		weights = {},
		phase = 0,
		times = {},
		weight = 0,
		arm = 1,
	}
	for _, id in ipairs(MovementClips.IDS) do
		motion.weights[id] = if id == motion.current then 1 else 0
		motion.times[id] = 0
	end
	return motion
end

function MovementClips.baseSpeed(walkSpeedMult: any): number
	local mult = if type(walkSpeedMult) == "number" then finite(walkSpeedMult) else 0
	return MovementClips.BASE_WALK_SPEED * (if mult > 0 then mult else 1)
end

-- The clip on the ground for a horizontal speed. current: the clip shown now (hysteresis of the sprint).
function MovementClips.band(current: string, speed: number, base: number): string
	if speed < MovementClips.IDLE_BELOW then
		return "movement.idle"
	elseif speed < MovementClips.WALK_BELOW then
		return "movement.walk"
	end
	if current == "movement.sprint" then
		return if speed < base * MovementClips.SPRINT_LEAVE then "movement.jog" else "movement.sprint"
	end
	return if speed > base * MovementClips.SPRINT_ENTER then "movement.sprint" else "movement.jog"
end

-- Playback rate of a clip: walk, jog and sprint follow the speed (negative while reversed), the others are fixed.
function MovementClips.rate(id: string, clip: Clip, speed: number, reversed: boolean): number
	local limits = RATES[id]
	if not limits then
		return if ONE_SHOT[id] then MovementClips.ONE_SHOT_RATE else 1
	end
	local authored = clip.speed or 0
	local rate = if authored > 0 then math.clamp(speed / authored, limits.min, limits.max) else 1
	return if reversed then -rate else rate
end

local function choose(motion: Motion, input: Input, speed: number): string
	local current = motion.current
	local time = motion.times[current]
	if input.airborne then
		if not IN_AIR[current] then
			return if finite(input.vertical) > MovementClips.JUMP_FROM
				then "movement.jumpStart"
				else "movement.fall"
		elseif current == "movement.jumpStart" and time >= motion.clips[current].duration then
			return "movement.fall"
		end
		return current
	end
	if IN_AIR[current] then
		return "movement.land"
	elseif current == "movement.land" then
		local moving = speed >= MovementClips.IDLE_BELOW
		if time < (if moving then MovementClips.LAND_MOVING else motion.clips[current].duration) then
			return current
		end
	end
	return MovementClips.band(current, speed, input.base)
end

function MovementClips.step(motion: Motion, input: Input)
	local dt = math.clamp(finite(input.dt), 0, MAX_STEP)
	local speed = math.max(finite(input.speed), 0)
	local chosen = choose(motion, input, speed)
	if chosen ~= motion.current then
		motion.current = chosen
		if ONE_SHOT[chosen] or motion.weights[chosen] <= 0 then
			motion.times[chosen] = 0
		end
	end

	local hidden = motion.weight <= 0 -- nothing shows, so nothing has to fade
	for _, id in ipairs(MovementClips.IDS) do
		local target = if id == chosen then 1 else 0
		motion.weights[id] = if hidden
			then target
			else towards(motion.weights[id], target, dt / MovementClips.CLIP_FADE)
		if not RATES[id] and motion.weights[id] > 0 then
			local clip = motion.clips[id]
			local time = motion.times[id] + dt * MovementClips.rate(id, clip, speed, false)
			motion.times[id] = if ONE_SHOT[id] then math.min(time, clip.duration) else time % clip.duration
		end
	end
	if RATES[chosen] then
		local clip = motion.clips[chosen]
		local rate = MovementClips.rate(chosen, clip, speed, input.reversed)
		motion.phase = (motion.phase + dt * rate / clip.duration) % 1
	end

	local arm = if input.tool then 0 else 1
	motion.arm = if hidden then arm else towards(motion.arm, arm, dt / MovementClips.LAYER_FADE)
	motion.weight = towards(motion.weight, if input.yield then 0 else 1, dt / MovementClips.LAYER_FADE)
end

-- Seconds into a clip.
function MovementClips.time(motion: Motion, id: string): number
	return if RATES[id] then motion.phase * motion.clips[id].duration else motion.times[id]
end

-- How much of a part the layer takes, 0..1.
function MovementClips.share(motion: Motion, part: string): number
	return if RIGHT_ARM[part] then motion.weight * motion.arm else motion.weight
end

-- The key at or before `time` in ascending key times and the linear way to the next one. Holds the ends.
function MovementClips.locate(times: { number }, time: number): (number, number)
	local low, high = 1, #times
	if high <= 1 or time <= times[1] then
		return 1, 0
	elseif time >= times[high] then
		return high, 0
	end
	while high - low > 1 do
		local middle = (low + high) // 2
		if times[middle] <= time then
			low = middle
		else
			high = middle
		end
	end
	local span = times[high] - times[low]
	return low, if span > 0 then (time - times[low]) / span else 0
end

return MovementClips
