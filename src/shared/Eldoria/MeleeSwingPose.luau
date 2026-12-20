--!strict
-- Pure keyframe evaluation for the procedural melee swing (no Roblox services, see docs/MELEE-ANIMATION.md).
-- A pose is a list of keyframes {t seconds, pitch/roll/yaw/waist in DEGREES}; evaluate returns RADIANS.
-- pitch = RightShoulder X, roll = RightShoulder Z, yaw = RightShoulder Y, waist = Waist Y.

export type Keyframe = { t: number, pitch: number, roll: number, yaw: number, waist: number }
export type Pose = { Keyframe }
export type Angles = { pitch: number, roll: number, yaw: number, waist: number }

local MeleeSwingPose = {}

local function finite(value: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return 0
	end
	return value
end

local function smoothstep(x: number): number
	return x * x * (3 - 2 * x)
end

local function zero(): Angles
	return { pitch = 0, roll = 0, yaw = 0, waist = 0 }
end

-- Angles in radians at `elapsed` seconds after the swing start. Zeros before the first and from the last keyframe on.
function MeleeSwingPose.evaluate(pose: Pose?, elapsed: number): Angles
	local count = if pose then #pose else 0
	if not pose or count < 2 then
		return zero()
	end
	local time = finite(elapsed)
	local first, last = pose[1], pose[count]
	if time <= first.t or time >= last.t then
		return zero()
	end
	for index = 2, count do
		local b = pose[index]
		if time <= b.t then
			local a = pose[index - 1]
			local span = b.t - a.t
			local alpha = if span > 0 then smoothstep(math.clamp((time - a.t) / span, 0, 1)) else 1
			local function mix(from: number, to: number): number
				return math.rad(from + (to - from) * alpha)
			end
			return {
				pitch = mix(a.pitch, b.pitch),
				roll = mix(a.roll, b.roll),
				yaw = mix(a.yaw, b.yaw),
				waist = mix(a.waist, b.waist),
			}
		end
	end
	return zero()
end

-- Strike phase = from the windup keyframe (highest pitch) to the next keyframe. Returns (start, end) seconds,
-- or nil for a pose without a usable windup. The send time (hitDelay) must lie inside [start - 0.02, end].
function MeleeSwingPose.strikeWindow(pose: Pose?): (number?, number?)
	local count = if pose then #pose else 0
	if not pose or count < 3 then
		return nil, nil
	end
	local windup = 2
	for index = 2, count - 1 do
		if pose[index].pitch > pose[windup].pitch then
			windup = index
		end
	end
	return pose[windup].t, pose[windup + 1].t
end

-- Total length in seconds (time of the last keyframe).
function MeleeSwingPose.length(pose: Pose?): number
	local count = if pose then #pose else 0
	if not pose or count == 0 then
		return 0
	end
	return pose[count].t
end

return MeleeSwingPose
