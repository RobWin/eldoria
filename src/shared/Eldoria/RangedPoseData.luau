--!strict
-- Bow and crossbow draw / hold / release as pure pose DATA (requires only the pure MeleePoseData and PoseSample). Presentation only;
-- no gameplay rule reads it. RangedPose samples it. Part names, Euler order YXZ, degrees/studs, the easing of the LEAVING
-- keyframe and `neutral` are the MeleePoseData conventions. STATUS: offline forward kinematics on an approximate R15 rig
-- (tests/shared/WeaponGripCases.luau, bow block, bow and crossbow); never seen in Studio.
--
-- CROSSBOW: the same Tool-in-the-right-hand rule. The right fist holds the stock grip (WeaponGrips gripPosZ 1, the butt
-- only 0.4 behind the fist), the torso turns right (left shoulder forward) and the left hand holds the fore-end. The
-- arms are tuned, the grip is not. The butt does NOT touch the shoulder: arm lengths and that 0.4 keep it about 1 stud
-- in front of the shoulder joint (measured by the FK case, not claimed to be shouldered). Pose only; the draw time stays
-- the item's own (2 s), the pop guard stays at the 0.05 s floor, so every segment is at least 0.5 of the draw.
--
-- HANDS: the Roblox Tool is welded to the RIGHT hand, so the right arm holds the bow forward and the LEFT hand draws
-- the string. The upper body turns left (the bow shoulder forward), the head turns back to the target. RightHand keys
-- keep the bow upright and pointing straight ahead (they undo shoulder, elbow and torso turn).
--
-- FORMAT (one sequence per weaponType)
-- - draw.keyframes: `time` is the FRACTION of the draw time, 0..1. The first key is the neutral hold, the last one
--   (time 1, `hold = true`) is the full draw where evaluation freezes until release or cancel (open-ended).
--   draw.nock (bow only): fraction from which the left hand holds the string (RangedPose.strung).
--   draw.solve (bow only): fraction from which BowIK replaces the arm keys on a body it could measure.
-- - release: seconds from the release. `keyframes` are joint-local OFFSETS turned on top of the pose shown at the
--   release (CFrame(pose) * rotation(offset)), so an early release recoils from where the arms are. First key all
--   zero. markers: Release = 0 (start of the recoil; arrow visual and sound), End = last key.
--
-- POP GUARD: the melee 60 degrees per frame and field at 60 fps lives in tests/shared/MeleeDriverCases.luau and depends on
-- the real step times. A draw has no fixed length, so validate() applies the same bound to the SHORTEST draw time
-- RangedPose plays (MIN_DRAW_TIME); every longer draw is slower.

local MeleePoseData = require(script.Parent.MeleePoseData)
local PoseSample = require(script.Parent.PoseSample)

local RangedPoseData = {}

RangedPoseData.MIN_DRAW_TIME = 0.05 -- seconds; RangedPose floors every draw time here
RangedPoseData.MAX_STEP = 60 -- degrees (or studs) per frame and field
RangedPoseData.FPS = 60
RangedPoseData.MAX_ANGLE = 180
RangedPoseData.MAX_OFFSET = 1 -- studs
RangedPoseData.MAX_RELEASE = 0.4 -- seconds; the shortest server cooldown is 0.35 plus the round trip
RangedPoseData.MARKERS = { "Release", "End" }

local bow = {
	name = "bow",
	description = "right arm holds the bow forward, left hand draws the string back to the cheek",
	draw = {
		solve = 0.25, -- from this key on BowIK fits the arms to the real body; full weight from the nock on
		nock = 0.5, -- from this key on the left hand holds the string
		keyframes = {
			{ time = 0, easing = "Linear", neutral = true },
			{ -- lift: the left arm swings out sideways first, so the hand clears the hip and chest
				time = 0.25,
				easing = "Linear",
				poses = {
					UpperTorso = { ry = -4 },
					Head = { ry = 4 },
					RightUpperArm = { rx = 82, ry = 29, rz = 3 },
					RightLowerArm = { rx = 8 },
					RightHand = { rx = 1, ry = -0.25, rz = 22 },
					LeftUpperArm = { rx = 36, ry = -41, rz = -42 },
					LeftLowerArm = { rx = 2 },
					LeftHand = { rx = 11, ry = -4 },
				},
			},
			{ -- nock: bow in front, left hand on the string at rest
				time = 0.5,
				easing = "Linear",
				poses = {
					UpperTorso = { ry = -8 },
					Head = { ry = 8 },
					RightUpperArm = { rx = 85, ry = 58, rz = 6 },
					RightLowerArm = { rx = 3 },
					RightHand = { rx = 2, ry = -0.5, rz = 44 },
					LeftUpperArm = { rx = 71, ry = -78, rz = -24 },
					LeftLowerArm = { rx = 16 },
					LeftHand = { rx = 22, ry = -8 },
				},
			},
			{ -- half way: the string elbow is already up, so the forearm passes below the head
				time = 0.75,
				easing = "Linear",
				poses = {
					UpperTorso = { ry = 35 },
					Head = { ry = -35 },
					RightUpperArm = { rx = 93, ry = 15, rz = -17 },
					RightLowerArm = { rx = 14 },
					RightHand = { rx = -16.9, ry = -0.9, rz = 67.2 },
					LeftUpperArm = { rx = 35, ry = -119, rz = -68 },
					LeftLowerArm = { rx = 37 },
					LeftHand = { rx = -6, ry = 26, rz = -10 },
				},
			},
			{ -- full draw: string hand at the left cheek, its elbow above the shoulder, bow arm a little bent
				time = 1,
				hold = true,
				poses = {
					UpperTorso = { ry = 51 },
					Head = { ry = -51 },
					RightUpperArm = { rx = 97, ry = 7, rz = -2 },
					RightLowerArm = { rx = 16 },
					RightHand = { rx = -23, ry = -0.3, rz = 60.1 },
					LeftUpperArm = { rx = 36, ry = -138, rz = -78 },
					LeftLowerArm = { rx = 37 },
					LeftHand = { rx = -20, ry = 37, rz = -35 },
				},
			},
		},
	},
	release = {
		markers = { Release = 0, End = 0.25 },
		keyframes = {
			{ time = 0, easing = "CubicV2", direction = "Out", neutral = true },
			{ -- kick: the string hand springs open and back, the bow arm lifts a little
				time = 0.07,
				easing = "CubicV2",
				direction = "InOut",
				poses = {
					UpperTorso = { ry = 4 },
					Head = { ry = -4 },
					RightUpperArm = { rx = 4 },
					RightLowerArm = { rx = 2 },
					RightHand = { rx = 3 },
					LeftUpperArm = { rz = -6 },
					LeftLowerArm = { rx = -10 },
					LeftHand = { rx = -18 },
				},
			},
			{ -- settle, half of the kick; RangedPose then fades to idle
				time = 0.25,
				poses = {
					UpperTorso = { ry = 2 },
					Head = { ry = -2 },
					RightUpperArm = { rx = 1 },
					RightLowerArm = { rx = 1 },
					RightHand = { rx = 1 },
					LeftUpperArm = { rz = -3 },
					LeftLowerArm = { rx = -5 },
					LeftHand = { rx = -9 },
				},
			},
		},
	},
}

-- Full draw of one race where its body scales move the string hand off the cheek; everything else is the shared bow. On
-- the Orc rig (width 1.25, height 1.1, depth 1.15, head 0.92) the shared key misses the cheek anchor by 0.35 studs, this
-- one by 0.23 (offline, WeaponGripCases). Closer keys put the broad hand or forearm into the head, or turn too fast.
local RACE_FULL_DRAW: { [string]: { [string]: any } } = {
	Orc = {
		UpperTorso = { ry = 42 },
		Head = { ry = -42 },
		RightUpperArm = { rx = 105, ry = 17, rz = -11 },
		RightLowerArm = { rx = 4 },
		RightHand = { rx = -18.7, ry = -3, rz = 70.6 },
		LeftUpperArm = { rx = 35, ry = -135, rz = -76 },
		LeftLowerArm = { rx = 45 },
		LeftHand = { rx = -31, ry = 27, rz = -28 },
	},
}

local crossbow = {
	name = "crossbow",
	description = "torso turned right, right fist on the stock grip, butt near the shoulder, left hand on the fore-end",
	draw = {
		keyframes = {
			{ time = 0, easing = "Linear", neutral = true },
			{ -- lift: both arms come up and the torso starts to turn
				time = 0.5,
				easing = "Linear",
				poses = {
					UpperTorso = { rx = 3, ry = -28 },
					Head = { rx = -3, ry = 28 },
					RightUpperArm = { rx = 58, ry = 10, rz = 12 },
					RightLowerArm = { rx = -46 },
					RightHand = { rx = 37, ry = -13, rz = -23 },
					LeftUpperArm = { rx = 24, ry = -35, rz = -18 },
					LeftLowerArm = { rx = 2 },
					LeftHand = { rx = 1, ry = 1, rz = -8 },
				},
			},
			{ -- aim hold: butt in front of the right shoulder, left hand on the fore-end
				time = 1,
				hold = true,
				poses = {
					UpperTorso = { rx = 7, ry = -64 },
					Head = { rx = -7, ry = 64 },
					RightUpperArm = { rx = 110, ry = 26, rz = -17 },
					RightLowerArm = { rx = -98 },
					RightHand = { rx = 70, ry = -29, rz = -49 },
					LeftUpperArm = { rx = 48, ry = -69, rz = -36 },
					LeftLowerArm = { rx = 5 },
					LeftHand = { rx = 2, ry = 3, rz = -18 },
				},
			},
		},
	},
	release = {
		markers = { Release = 0, End = 0.25 },
		keyframes = {
			{ time = 0, easing = "CubicV2", direction = "Out", neutral = true },
			{ -- recoil: the stock kicks back into the shoulder
				time = 0.06,
				easing = "CubicV2",
				direction = "InOut",
				poses = {
					UpperTorso = { rx = -2, ry = 3 },
					Head = { rx = 2, ry = -3 },
					RightUpperArm = { rx = -3 },
					RightLowerArm = { rx = 2 },
					RightHand = { rx = -3 },
					LeftUpperArm = { rx = -2 },
					LeftLowerArm = { rx = -2 },
					LeftHand = { rx = 2 },
				},
			},
			{ -- settle, half of the kick; RangedPose then fades to idle
				time = 0.25,
				poses = {
					UpperTorso = { rx = -1, ry = 1.5 },
					Head = { rx = 1, ry = -1.5 },
					RightUpperArm = { rx = -1.5 },
					RightLowerArm = { rx = 1 },
					RightHand = { rx = -1.5 },
					LeftUpperArm = { rx = -1 },
					LeftLowerArm = { rx = -1 },
					LeftHand = { rx = 1 },
				},
			},
		},
	},
}

local ZERO = PoseSample.fullPose(nil)

-- Every part the draw keys, sorted (the release may key only these).
function RangedPoseData.partsUsed(data: any): { string }
	return MeleePoseData.partsUsed(data.draw)
end

-- Expands `neutral` keys: the neutral hold for the draw, zero offsets for the release. Idempotent.
function RangedPoseData.expand(data: any): any
	MeleePoseData.expand(data.draw)
	for _, keyframe in ipairs(data.release.keyframes) do
		if keyframe.neutral then
			local poses = {}
			for _, part in ipairs(RangedPoseData.partsUsed(data)) do
				poses[part] = {}
			end
			keyframe.poses = poses
		end
	end
	return data
end

-- Other weapon types have no entry: RangedPose answers "unsupported" for them.
RangedPoseData.sequences = {
	bow = RangedPoseData.expand(bow),
	crossbow = RangedPoseData.expand(crossbow),
} :: { [string]: any }

-- Bows of single races, keyed "bow/<RaceId>".
RangedPoseData.variants = {} :: { [string]: any }
for race, poses in pairs(RACE_FULL_DRAW) do
	local variant = table.clone(bow)
	variant.name = "bow/" .. race
	variant.draw = table.clone(bow.draw)
	variant.draw.keyframes = table.clone(bow.draw.keyframes)
	variant.draw.keyframes[#variant.draw.keyframes] = { time = 1, hold = true, poses = poses } :: any
	RangedPoseData.variants[variant.name] = variant
end

-- What to pass as weaponType to get() and RangedPose for a character of this race: the variant, or weaponType itself.
function RangedPoseData.forRace(weaponType: any, race: any): any
	local name = tostring(weaponType) .. "/" .. tostring(race)
	return if RangedPoseData.variants[name] then name else weaponType
end

function RangedPoseData.get(weaponType: any): any
	return if type(weaponType) == "string"
		then RangedPoseData.sequences[weaponType] or RangedPoseData.variants[weaponType]
		else nil
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function matches(pose: any, expected: any): boolean
	local a, b = PoseSample.fullPose(pose), PoseSample.fullPose(expected)
	for _, field in ipairs(PoseSample.FIELDS) do
		if math.abs((a :: any)[field] - (b :: any)[field]) > 1e-6 then
			return false
		end
	end
	return true
end

-- Checks one sequence; returns a list of error strings (empty when valid). Does not mutate `data`.
function RangedPoseData.validate(weaponType: string, data: any): { string }
	local errors: { string } = {}
	local function fail(message: string, ...: any)
		table.insert(errors, tostring(weaponType) .. ": " .. string.format(message, ...))
	end
	local draw = type(data) == "table" and data.draw
	local release = type(data) == "table" and data.release
	if
		type(draw) ~= "table"
		or type(release) ~= "table"
		or type(draw.keyframes) ~= "table"
		or type(release.keyframes) ~= "table"
		or type(release.markers) ~= "table"
	then
		fail("needs draw.keyframes, release.keyframes and release.markers")
		return errors
	end

	-- secondsPerUnit: how long one unit of key time lasts in the fastest playback.
	local function checkKeys(label: string, keyframes: { any }, secondsPerUnit: number)
		if #keyframes < 2 then
			fail("%s needs at least two keyframes", label)
			return
		end
		local sound = true
		local previous = -math.huge
		for index, keyframe in ipairs(keyframes) do
			if not isFinite(keyframe.time) then
				fail("%s key %d time is not a finite number", label, index)
				sound = false
			else
				if keyframe.time <= previous then
					fail("%s key %d time is not strictly increasing", label, index)
					sound = false
				end
				previous = keyframe.time
			end
			if keyframe.easing ~= nil and not table.find(MeleePoseData.EASING_STYLES, keyframe.easing) then
				fail("%s key %d easing %s is not supported", label, index, tostring(keyframe.easing))
			end
			if
				keyframe.direction ~= nil
				and not table.find(MeleePoseData.EASING_DIRECTIONS, keyframe.direction)
			then
				fail("%s key %d direction %s is not supported", label, index, tostring(keyframe.direction))
			end
			if type(keyframe.poses) ~= "table" then
				fail("%s key %d has no poses", label, index)
				sound = false
				continue
			end
			for part, pose in pairs(keyframe.poses) do
				if type(part) ~= "string" or MeleePoseData.PARENT[part] == nil then
					fail("%s key %d: unknown R15 part name %s", label, index, tostring(part))
				end
				if type(pose) ~= "table" then
					fail("%s key %d %s: pose is not a table", label, index, tostring(part))
					sound = false
					continue
				end
				for field, value in pairs(pose) do
					local limit = if field == "rx"
							or field == "ry"
							or field == "rz"
						then RangedPoseData.MAX_ANGLE
						else RangedPoseData.MAX_OFFSET
					if not table.find(PoseSample.FIELDS, field) then
						fail("%s key %d %s: unknown field %s", label, index, tostring(part), tostring(field))
					elseif not isFinite(value) then
						fail("%s key %d %s.%s is not a finite number", label, index, tostring(part), field)
						sound = false
					elseif math.abs(value) > limit then
						fail("%s key %d %s.%s exceeds %g", label, index, tostring(part), field, limit)
					end
				end
			end
		end
		if keyframes[1].time ~= 0 then
			fail("%s first key must be at time 0", label)
		end
		if not sound then
			return
		end
		-- Every key names the same parts, so each field moves only between adjacent keys.
		for index = 2, #keyframes do
			local a, b = keyframes[index - 1], keyframes[index]
			for part in pairs(b.poses) do
				if a.poses[part] == nil then
					fail("%s key %d does not key %s", label, index - 1, tostring(part))
				end
			end
			local frames = (b.time - a.time) * secondsPerUnit * RangedPoseData.FPS
			for part, pose in pairs(a.poses) do
				if b.poses[part] == nil then
					fail("%s key %d does not key %s", label, index, tostring(part))
					continue
				end
				local from, to = PoseSample.fullPose(pose), PoseSample.fullPose(b.poses[part])
				for _, field in ipairs(PoseSample.FIELDS) do
					local delta = math.abs((to :: any)[field] - (from :: any)[field])
					local step = PoseSample.maxSlope(a.easing) * delta / frames
					if step > RangedPoseData.MAX_STEP + 1e-6 then
						fail(
							"%s key %d %s.%s moves %.1f per frame (guard %d)",
							label,
							index,
							tostring(part),
							field,
							step,
							RangedPoseData.MAX_STEP
						)
					end
				end
			end
		end
	end
	checkKeys("draw", draw.keyframes, RangedPoseData.MIN_DRAW_TIME)
	checkKeys("release", release.keyframes, 1)

	-- Neutral start of the draw, hold on its last key only.
	local first, last = draw.keyframes[1], draw.keyframes[#draw.keyframes]
	if type(first) == "table" and type(first.poses) == "table" then
		for _, part in ipairs(RangedPoseData.partsUsed(data)) do
			if not matches(first.poses[part], MeleePoseData.NEUTRAL[part]) then
				fail("draw key 1 %s is not the neutral value", part)
			end
		end
	end
	for index, keyframe in ipairs(draw.keyframes) do
		if (keyframe.hold == true) ~= (index == #draw.keyframes) then
			fail("draw key %d: hold must be set on the last key and only there", index)
		end
	end
	if last and last.time ~= 1 then
		fail("draw hold key must be at time 1")
	end

	-- Release: starts at the pose of the release moment (zero offset), Release at 0, End on the last key.
	local kick, settle = release.keyframes[1], release.keyframes[#release.keyframes]
	if type(kick) == "table" and type(kick.poses) == "table" then
		for part, pose in pairs(kick.poses) do
			if not matches(pose, ZERO) then
				fail("release key 1 %s must be a zero offset", tostring(part))
			end
			if last and type(last.poses) == "table" and last.poses[part] == nil then
				fail("release keys %s, which the draw does not key", tostring(part))
			end
		end
	end
	if release.markers.Release ~= 0 then
		fail("marker Release must be at time 0")
	end
	if settle and release.markers.End ~= settle.time then
		fail("marker End must equal the last release key")
	end
	if settle and isFinite(settle.time) and settle.time > RangedPoseData.MAX_RELEASE then
		fail("release is longer than %.2f", RangedPoseData.MAX_RELEASE)
	end
	for name in pairs(release.markers) do
		if not table.find(RangedPoseData.MARKERS, name) then
			fail("unknown marker %s", tostring(name))
		end
	end
	return errors
end

return RangedPoseData
