--!strict
-- One-handed overhand spear throw as pure pose data and its sampler (requires only MeleePoseData and PoseSample; no
-- Roblox services). Client presentation only: the server decides the throw. Played by src/client/ThrowPoseView.luau, see
-- docs/RANGED-ANIMATION.md section 15.
--
-- Part names, Euler order, units and easing are those of MeleePoseData. A module of its own, because a throw ends with an
-- empty hand and has other markers than a swing. Upper body only: the legs and the LowerTorso keep standing or walking.
-- TIME: neutral 0 -> Windup -> Release -> follow-through -> neutral End. The neutral ends are the pose below the layer (the
-- ready stance of the race, see RangedPose.resolve); their numbers here (MeleePoseData.NEUTRAL) only serve offline checks.
-- The raise is Linear on purpose: with it every race guard stays inside the turn limits of the weapon without a key between.
--
-- The keys come from an offline solver (not in the repository) that raised the spear from all four race spear guards.
-- Wind-up and Release belong together; changing one arm key alone breaks the clearance (tests/shared/ThrowPoseCases.luau).
-- ALL TIMES ARE PLACEHOLDERS. Not run in Studio.

local MeleePoseData = require(script.Parent.MeleePoseData)
local PoseSample = require(script.Parent.PoseSample)

local ThrowPoseData = {}

ThrowPoseData.BLEND = 0.1 -- seconds from the pose already shown into a pose that starts later than its first key
ThrowPoseData.FADE_OUT = 0.15 -- seconds back to the pose below after a refusal or a cancel
ThrowPoseData.MARKER_ORDER = { "Windup", "Release", "End" }
ThrowPoseData.PARTS = {
	"UpperTorso",
	"Head",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
}
local MAX_ANGLE = 180

ThrowPoseData.throw = {
	markers = { Windup = 0.13, Release = 0.2, End = 0.5 },
	keyframes = {
		{ time = 0, easing = "Linear", neutral = true },
		{ -- torso turned right, fist beside and above the head, shaft forward, free arm pointing ahead
			time = 0.13,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = 6.6, ry = -35.9 },
				Head = { rx = -5.3, ry = 34.1 },
				RightUpperArm = { rx = 22.2, ry = -10.4, rz = 97.6 },
				RightLowerArm = { rx = 97.7 },
				RightHand = { rx = 17.9, ry = 1, rz = -1.2 },
				LeftUpperArm = { rx = 62, ry = -8, rz = -12 },
				LeftLowerArm = { rx = 24 },
				LeftHand = {},
			},
		},
		{ -- torso turned left, arm nearly straight, shaft still forward and level
			time = 0.2,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = -14.7, ry = 18.3, rz = 0.7 },
				Head = { rx = 11.8, ry = -17.4 },
				RightUpperArm = { rx = 33.4, ry = 43.9, rz = 107.9 },
				RightLowerArm = { rx = 22.9 },
				RightHand = { rx = -9.1, ry = 2.2, rz = -10.6 },
				LeftUpperArm = { rx = 18, rz = -22 },
				LeftLowerArm = { rx = 58 },
				LeftHand = {},
			},
		},
		{ -- follow-through with the empty hand, down in front of the body
			time = 0.31,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = -20, ry = 26 },
				Head = { rx = 16, ry = -24 },
				RightUpperArm = { rx = 52, ry = 22, rz = 18 },
				RightLowerArm = { rx = 26 },
				RightHand = { rx = -12 },
				LeftUpperArm = { rx = -8, rz = -24 },
				LeftLowerArm = { rx = 62 },
				LeftHand = {},
			},
		},
		{ time = 0.5, neutral = true },
	},
} :: any

-- The neutral keys hold MeleePoseData.NEUTRAL for every part, as in the melee data.
for _, keyframe in ipairs(ThrowPoseData.throw.keyframes) do
	if keyframe.neutral then
		keyframe.poses = {}
		for _, part in ipairs(ThrowPoseData.PARTS) do
			keyframe.poses[part] = table.clone(MeleePoseData.NEUTRAL[part] or {})
		end
	end
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- Problems of a throw animation as "kind:where" strings, empty when it is usable. Never raises, does not change `data`.
function ThrowPoseData.validate(data: any): { string }
	local problems: { string } = {}
	local function fail(kind: string, where: any)
		table.insert(problems, kind .. ":" .. tostring(where))
	end
	if type(data) ~= "table" or type(data.keyframes) ~= "table" or type(data.markers) ~= "table" then
		return { "shape:animation" }
	end
	local count = #data.keyframes
	if count < 4 then
		return { "shape:keyframes" }
	end
	local times: { [number]: boolean } = {}
	local previous = -math.huge
	for index, keyframe in ipairs(data.keyframes) do
		if type(keyframe) ~= "table" or type(keyframe.poses) ~= "table" then
			fail("shape", index)
			continue
		end
		local time = keyframe.time
		if not isFinite(time) or time <= previous or (index == 1 and time ~= 0) then
			fail("time", index)
		else
			previous = time
			times[time] = true
		end
		if keyframe.easing ~= nil and not table.find(MeleePoseData.EASING_STYLES, keyframe.easing) then
			fail("easing", index)
		end
		if
			keyframe.direction ~= nil and not table.find(MeleePoseData.EASING_DIRECTIONS, keyframe.direction)
		then
			fail("direction", index)
		end
		if (keyframe.neutral == true) ~= (index == 1 or index == count) then
			fail("neutral", index)
		end
		for part in pairs(keyframe.poses) do
			if not table.find(ThrowPoseData.PARTS, part) then
				fail("part", string.format("%d.%s", index, tostring(part)))
			end
		end
		for _, part in ipairs(ThrowPoseData.PARTS) do
			local where = string.format("%d.%s", index, part)
			local pose = keyframe.poses[part]
			if type(pose) ~= "table" then
				fail("missing", where)
				continue
			end
			for field, value in pairs(pose) do
				if not table.find(PoseSample.FIELDS, field) then
					fail("field", where .. "." .. tostring(field))
				elseif not isFinite(value) then
					fail("finite", where .. "." .. field)
				elseif string.sub(field, 1, 1) == "r" and math.abs(value) > MAX_ANGLE then
					fail("angle", where .. "." .. field)
				end
			end
			if index == 1 or index == count then
				local neutral = MeleePoseData.NEUTRAL[part] or {}
				for _, field in ipairs(PoseSample.FIELDS) do
					if (pose[field] or 0) ~= ((neutral :: any)[field] or 0) then
						fail("neutral", where .. "." .. field)
					end
				end
			end
		end
	end
	local before = 0
	for _, name in ipairs(ThrowPoseData.MARKER_ORDER) do
		local time = data.markers[name]
		if not isFinite(time) or time <= before or not times[time] then
			fail("marker", name)
		else
			before = time
		end
	end
	for name in pairs(data.markers) do
		if not table.find(ThrowPoseData.MARKER_ORDER, name) then
			fail("marker", name)
		end
	end
	if data.markers.End ~= previous then
		fail("marker", "End")
	end
	return problems
end

-- Copy of the marker times { Windup, Release, End }, seconds from the key press.
function ThrowPoseData.markers(): { Windup: number, Release: number, End: number }
	return table.clone(ThrowPoseData.throw.markers)
end

-- Samples of every part `elapsed` seconds into the throw; the ends are held outside the range.
function ThrowPoseData.sample(elapsed: number): { PoseSample.Sample }
	return PoseSample.keyframes(ThrowPoseData.throw.keyframes, ThrowPoseData.PARTS, elapsed)
end

-- As sample(), blended out of `from` ({ [part] = the pose shown when this began }) during BLEND seconds. shownFor: seconds
-- since then. The clock of the throw runs on meanwhile, so nothing is delayed. A part without a pose starts at the target.
function ThrowPoseData.blended(
	elapsed: number,
	from: { [string]: PoseSample.Pose },
	shownFor: number
): { PoseSample.Sample }
	local samples = ThrowPoseData.sample(elapsed)
	local alpha = math.clamp(PoseSample.finite(shownFor) / ThrowPoseData.BLEND, 0, 1)
	if alpha < 1 then
		for index, sample in ipairs(samples) do
			local start = from[sample.part]
			if start then
				local target = PoseSample.lerp(sample.from, sample.to, sample.alpha)
				local blend = PoseSample.make(sample.part, PoseSample.fullPose(start), target, alpha)
				blend.target = sample -- its neutral ends are still resolved against the pose below
				samples[index] = blend
			end
		end
	end
	return samples
end

return ThrowPoseData
