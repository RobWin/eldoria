--!strict
-- Pure sampler for the procedural melee swing (no Roblox services). Client presentation only.
-- Source data: MeleePoseData (R15 part poses, degrees/studs, Euler order YXZ). MeleeAnimator writes the
-- result into the joint Transforms every PreSimulation; see docs/MELEE-ANIMATION.md.
--
-- INTERPOLATION (the client applies exactly this):
-- - Per part only the keyframes that key that part are used (engine rule, like MeleePoseData.sample). Each
--   segment runs from the previous key `from` to the next key `to` with alpha = ease(style, direction, u),
--   u = (t - from.time) / (to.time - from.time). The easing is the one of the keyframe LEAVING the segment.
-- - The client composes each key as CFrame.new(x, y, z) * CFrame.fromEulerAnglesYXZ(rad(rx), rad(ry), rad(rz))
--   and uses keyFrom:Lerp(keyTo, alpha) (rotation slerp, like the engine between Poses). The rx..z numbers that
--   evaluate() also returns are the per-component interpolation with the SAME alpha: identical at keyframe
--   times and for single-axis keys, an approximation of the CFrame Lerp in between (tests/diagnostics only).
-- - Easing: Linear -> u. CubicV2 -> the cubic curves of TweenService EasingStyle.Cubic (In u^3, Out
--   1 - (1 - u)^3, InOut piecewise). This is an approximation of the engine's PoseEasingStyle.CubicV2,
--   not measured between keyframes. Any other style (Elastic, Bounce, Constant, Cubic) is rejected by
--   MeleePoseData.validate and falls back to Linear here.
-- - Outside the keyframe range the first/last pose is held (clamped). First and last keyframes are the
--   neutral pose, so t <= 0 and t >= stepDuration return the neutral pose.

local MeleePoseData = require(script.Parent.MeleePoseData)

export type Pose = { rx: number, ry: number, rz: number, x: number, y: number, z: number }
export type Sample = {
	part: string,
	rx: number,
	ry: number,
	rz: number,
	x: number,
	y: number,
	z: number,
	from: Pose, -- key pose before t (full numbers, missing fields 0)
	to: Pose, -- key pose after t (== from when clamped)
	alpha: number, -- eased 0..1 between from and to
}
export type Markers = { TrailOn: number, Hit: number, TrailOff: number, End: number }

local MeleePoseDriver = {}

MeleePoseDriver.FADE_IN = 0.05
MeleePoseDriver.FADE_OUT = 0.08

local FIELDS = { "rx", "ry", "rz", "x", "y", "z" }

local function finite(value: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return 0
	end
	return value
end

local function fullPose(source: any): Pose
	local pose = { rx = 0, ry = 0, rz = 0, x = 0, y = 0, z = 0 }
	if type(source) == "table" then
		for _, field in ipairs(FIELDS) do
			local value = source[field]
			if type(value) == "number" then
				(pose :: any)[field] = finite(value)
			end
		end
	end
	return pose
end

-- Eased alpha for u in [0, 1] (clamped). Unknown styles are treated as Linear.
function MeleePoseDriver.ease(style: string?, direction: string?, u: number): number
	local x = math.clamp(finite(u), 0, 1)
	if style ~= "CubicV2" then
		return x
	end
	if direction == "Out" then
		return 1 - (1 - x) ^ 3
	elseif direction == "InOut" then
		if x < 0.5 then
			return 4 * x ^ 3
		end
		return 1 - ((-2 * x + 2) ^ 3) / 2
	end
	return x ^ 3 -- "In" (Roblox default direction)
end

local function animation(weaponType: string?, stepIndex: number?): any
	if type(weaponType) ~= "string" or type(stepIndex) ~= "number" then
		return nil
	end
	return MeleePoseData.get(weaponType, stepIndex)
end

-- Seconds from swing start to the last keyframe (== the End marker); 0 without pose data.
function MeleePoseDriver.stepDuration(weaponType: string?, stepIndex: number?): number
	local data = animation(weaponType, stepIndex)
	if not data or #data.keyframes == 0 then
		return 0
	end
	return data.keyframes[#data.keyframes].time
end

-- Copy of the marker times {TrailOn, Hit, TrailOff, End} (seconds from swing start), or nil.
function MeleePoseDriver.markers(weaponType: string?, stepIndex: number?): Markers?
	local data = animation(weaponType, stepIndex)
	if not data then
		return nil
	end
	local m = data.markers
	return { TrailOn = m.TrailOn, Hit = m.Hit, TrailOff = m.TrailOff, End = m.End }
end

-- Blend weight of the procedural pose over the animator's own pose: 0 -> 1 during fadeIn after the start,
-- 1 until `duration`, then 1 -> 0 during fadeOut. Always within [0, 1]; NaN input gives 0.
function MeleePoseDriver.weight(elapsed: number, duration: number, fadeIn: number?, fadeOut: number?): number
	local t = elapsed
	if t ~= t or duration ~= duration then
		return 0
	end
	local inTime = math.max(0, fadeIn or MeleePoseDriver.FADE_IN)
	local outTime = math.max(0, fadeOut or MeleePoseDriver.FADE_OUT)
	if t <= 0 then
		return 0
	end
	if t <= duration then
		if inTime > 0 and t < inTime then
			return math.clamp(t / inTime, 0, 1)
		end
		return 1
	end
	if outTime > 0 and t < duration + outTime then
		return math.clamp(1 - (t - duration) / outTime, 0, 1)
	end
	return 0
end

-- Samples every part of one swing at `elapsed` seconds after its start. Sorted by part name; empty list
-- for a weapon/step without pose data.
function MeleePoseDriver.evaluate(weaponType: string?, stepIndex: number?, elapsed: number): { Sample }
	local data = animation(weaponType, stepIndex)
	local result: { Sample } = {}
	if not data then
		return result
	end
	local t = finite(elapsed)
	local keyframes = data.keyframes
	for _, part in ipairs(MeleePoseData.partsUsed(data)) do
		local before: any = nil
		local after: any = nil
		for _, keyframe in ipairs(keyframes) do
			if keyframe.poses and (keyframe.poses :: any)[part] then
				if keyframe.time <= t then
					before = keyframe
				elseif after == nil then
					after = keyframe
				end
			end
		end
		local fromKey = before or after
		local toKey = after or before
		if fromKey == nil or toKey == nil then
			continue
		end
		local from = fullPose(fromKey.poses[part])
		local to = fullPose(toKey.poses[part])
		local alpha = 0
		if before and after then
			local span = after.time - before.time
			local u = if span > 0 then (t - before.time) / span else 1
			alpha = MeleePoseDriver.ease(before.easing, before.direction, u)
		end
		local sample: Sample = {
			part = part,
			rx = 0,
			ry = 0,
			rz = 0,
			x = 0,
			y = 0,
			z = 0,
			from = from,
			to = to,
			alpha = alpha,
		}
		for _, field in ipairs(FIELDS) do
			local a = (from :: any)[field]
			local b = (to :: any)[field];
			(sample :: any)[field] = a + (b - a) * alpha
		end
		table.insert(result, sample)
	end
	return result
end

return MeleePoseDriver
