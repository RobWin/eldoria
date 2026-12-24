--!strict
-- Shared pose maths for the procedural weapon poses (pure, no requires, no Roblox services): keyframe sampling and
-- easing used by MeleePoseDriver and RangedPose, plus exact pose blending for RangedPose. Conventions (part names,
-- Euler order YXZ, degrees/studs, easing of the LEAVING keyframe) are the ones of MeleePoseData; the interpolation
-- contract is documented in MeleePoseDriver.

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
	fromNeutral: boolean?, -- keyframes() only: the key before / after t is a `neutral` one
	toNeutral: boolean?,
}
type Quat = { number } -- w, x, y, z

local PoseSample = {}

PoseSample.FIELDS = { "rx", "ry", "rz", "x", "y", "z" }
local FIELDS = PoseSample.FIELDS

-- NaN and +-inf become 0.
function PoseSample.finite(value: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return 0
	end
	return value
end
local finite = PoseSample.finite

-- Copy with all six fields; missing, non-number and non-finite values are 0.
function PoseSample.fullPose(source: any): Pose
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
local fullPose = PoseSample.fullPose

-- Eased alpha for u in [0, 1] (clamped). Unknown styles are treated as Linear.
function PoseSample.ease(style: string?, direction: string?, u: number): number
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

-- Largest slope of ease() for a style (CubicV2: 3 at an end or in the middle), for per-frame step bounds.
function PoseSample.maxSlope(style: string?): number
	return if style == "CubicV2" then 3 else 1
end

-- One sample: rx..z are the per-component interpolation with the same alpha (see MeleePoseDriver).
function PoseSample.make(part: string, from: Pose, to: Pose, alpha: number): Sample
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
	return sample
end

-- Samples `parts` (in that order) of a keyframe list at `elapsed`. Per part only the keyframes that key it are used;
-- outside the range the first/last pose is held. A part no keyframe keys is left out.
function PoseSample.keyframes(keyframes: { any }, parts: { string }, elapsed: number): { Sample }
	local result: { Sample } = {}
	local t = finite(elapsed)
	for _, part in ipairs(parts) do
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
		local alpha = 0
		if before and after then
			local span = after.time - before.time
			local u = if span > 0 then (t - before.time) / span else 1
			alpha = PoseSample.ease(before.easing, before.direction, u)
		end
		local sample =
			PoseSample.make(part, fullPose(fromKey.poses[part]), fullPose(toKey.poses[part]), alpha)
		sample.fromNeutral = fromKey.neutral == true
		sample.toNeutral = toKey.neutral == true
		table.insert(result, sample)
	end
	return result
end

local function multiply(a: Quat, b: Quat): Quat
	return {
		a[1] * b[1] - a[2] * b[2] - a[3] * b[3] - a[4] * b[4],
		a[1] * b[2] + a[2] * b[1] + a[3] * b[4] - a[4] * b[3],
		a[1] * b[3] - a[2] * b[4] + a[3] * b[1] + a[4] * b[2],
		a[1] * b[4] + a[2] * b[3] - a[3] * b[2] + a[4] * b[1],
	}
end

local function toQuat(pose: Pose): Quat
	local hx, hy, hz = math.rad(pose.rx) / 2, math.rad(pose.ry) / 2, math.rad(pose.rz) / 2
	return multiply(
		multiply({ math.cos(hy), 0, math.sin(hy), 0 }, { math.cos(hx), math.sin(hx), 0, 0 }),
		{ math.cos(hz), 0, 0, math.sin(hz) }
	)
end

local function fromQuat(q: Quat, x: number, y: number, z: number): Pose
	local n = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
	local w, i, j, k = q[1] / n, q[2] / n, q[3] / n, q[4] / n
	local sinX = math.clamp(-2 * (j * k - w * i), -1, 1)
	local ry, rz
	if math.abs(sinX) > 1 - 1e-12 then -- gimbal: only ry -+ rz is defined, put it all into ry
		ry = math.atan2(-2 * (i * k - w * j), 1 - 2 * (j * j + k * k))
		rz = 0
	else
		ry = math.atan2(2 * (i * k + w * j), 1 - 2 * (i * i + j * j))
		rz = math.atan2(2 * (i * j + w * k), 1 - 2 * (i * i + k * k))
	end
	return { rx = math.deg(math.asin(sinX)), ry = math.deg(ry), rz = math.deg(rz), x = x, y = y, z = z }
end

-- The pose the client really shows for CFrame(from):Lerp(CFrame(to), alpha): shortest-path rotation slerp, linear
-- position. Unlike the component numbers of a Sample it is exact, so it can start a new blend without a pop.
function PoseSample.lerp(from: Pose, to: Pose, alpha: number): Pose
	local a, b = toQuat(from), toQuat(to)
	local dot = a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]
	if dot < 0 then
		b = { -b[1], -b[2], -b[3], -b[4] }
		dot = -dot
	end
	local wa, wb = 1 - alpha, alpha
	if dot < 0.999999 then
		local theta = math.acos(dot)
		wa, wb = math.sin((1 - alpha) * theta) / math.sin(theta), math.sin(alpha * theta) / math.sin(theta)
	end
	local q: Quat = {}
	for index = 1, 4 do
		q[index] = a[index] * wa + b[index] * wb
	end
	return fromQuat(
		q,
		from.x + (to.x - from.x) * alpha,
		from.y + (to.y - from.y) * alpha,
		from.z + (to.z - from.z) * alpha
	)
end

-- CFrame(pose) * rotation(offset): a small joint-local turn on top of any pose. Offset positions are added unrotated.
function PoseSample.compose(pose: Pose, offset: Pose): Pose
	return fromQuat(
		multiply(toQuat(pose), toQuat(offset)),
		pose.x + offset.x,
		pose.y + offset.y,
		pose.z + offset.z
	)
end

return PoseSample
