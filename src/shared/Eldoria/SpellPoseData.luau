--!strict
--[[
	SpellPoseData - procedural cast poses of single spells (docs/CASTING-ANIMATION.md, "Spell cast poses") as pure pose
	data. Client presentation only: no Animation asset, no server, hit timing or cooldown involved. MeleePoseDriver plays
	a clip as weapon type WEAPON_TYPE with the step number of `stepFor(spellId)`; MeleePoseData.animations and
	POSE_REV do not know them. Format, part names, signs and easing are the ones of MeleePoseData (R15 part poses,
	degrees and studs, Euler YXZ; torso ry < 0 twists to the right, rx < 0 leans forward, arm rx 90 = straight forward).

	ember_lance: 1.2 s for a spell whose windup is 0.55 s (SpellCatalog). The release key (Hit) is the end of that
	windup. 0 - 0.28 s: the caster crouches a little and turns the torso back to the right, the staff is drawn back and
	up behind the shoulder and the off hand reaches out toward the target. 0.28 - 0.43 s: the draw peaks (the staff
	leans back past the vertical, the body is coiled). 0.43 - 0.55 s: the torso drives forward in a step-like lunge, the
	right arm thrusts and the staff head comes to point at the target (the key is eased in, so it is fastest at the
	release). 0.55 - 0.70 s: the body overshoots a little and the staff kicks up; then a short hold and a smooth
	recovery to the ready pose. Legs are not keyed.

	The numbers were tuned on the offline FK model of tests/shared/WeaponGripCases.luau (tests/shared/SpellPoseCases.luau
	checks the staff head direction at the release and the clearance there). NOT seen in Studio.
]]

local MeleePoseData = require(script.Parent.MeleePoseData)

type Animation = MeleePoseData.Animation
type Keyframe = MeleePoseData.Keyframe

local SpellPoseData = {}

SpellPoseData.WEAPON_TYPE = "spellCast"
-- Bump with every edit of the clips (pinned with a checksum in SpellPoseCases); the swing path log shows it.
SpellPoseData.POSE_REV = 1
-- The time MeleePoseDriver keeps fading out after End (the last key is the ready pose, so nothing jumps).
SpellPoseData.FADE_OUT = 0.08
-- Longest clip; a cast pose plus its fade-out must be over before the next one can be shown.
SpellPoseData.MAX_LENGTH = 1.5

local function neutral(time: number): Keyframe
	return { time = time, easing = "Linear", neutral = true }
end

local emberLance: Animation = {
	name = "spell_ember_lance",
	description = "crouch and turn back, staff drawn up behind the shoulder, thrust at the target",
	markers = { TrailOn = 0.43, Hit = 0.55, TrailOff = 0.85, End = 1.2 },
	keyframes = {
		neutral(0),
		{ -- gather: crouch begins, torso turns back, staff rises, the off hand starts to reach
			time = 0.28,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { y = -0.08, z = 0.06 },
				UpperTorso = { rx = 3, ry = -20 },
				Head = { ry = 19 },
				RightUpperArm = { rx = 96, ry = -8, rz = 20 },
				RightLowerArm = { rx = 36 },
				RightHand = { rx = -30 },
				LeftUpperArm = { rx = 70, ry = 22 },
				LeftLowerArm = { rx = 24 },
			},
		},
		{ -- full draw: coiled, staff head up and back past the vertical, off hand out toward the target
			time = 0.43,
			easing = "CubicV2",
			direction = "In",
			poses = {
				LowerTorso = { y = -0.12, z = 0.1 },
				UpperTorso = { rx = 6, ry = -34 },
				Head = { rx = -2, ry = 32 },
				RightUpperArm = { rx = 112, ry = -14, rz = 28 },
				RightLowerArm = { rx = 58 },
				RightHand = { rx = -40 },
				LeftUpperArm = { rx = 98, ry = 36 },
				LeftLowerArm = { rx = 12 },
			},
		},
		{ -- release: torso driven forward in a lunge, arm thrust, staff head points at the target
			time = 0.55,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { y = -0.08, z = -0.42 },
				UpperTorso = { rx = -14, ry = 12 },
				Head = { rx = 8, ry = -11 },
				RightUpperArm = { rx = 80, ry = 4, rz = 12 },
				RightLowerArm = { rx = 12 },
				RightHand = { rx = -47 },
				LeftUpperArm = { rx = 52, ry = 12, rz = 8 },
				LeftLowerArm = { rx = 48 },
			},
		},
		{ -- recoil: the body overshoots, the staff kicks up
			time = 0.7,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { y = -0.06, z = -0.36 },
				UpperTorso = { rx = -10, ry = 7 },
				Head = { rx = 5, ry = -7 },
				RightUpperArm = { rx = 88, ry = 2, rz = 12 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -48 },
				LeftUpperArm = { rx = 40, ry = 10, rz = 6 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- hold
			time = 0.85,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { y = -0.04, z = -0.26 },
				UpperTorso = { rx = -8, ry = 5 },
				Head = { rx = 4, ry = -5 },
				RightUpperArm = { rx = 86, ry = 0, rz = 10 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -56 },
				LeftUpperArm = { rx = 34, ry = 8, rz = 4 },
				LeftLowerArm = { rx = 34 },
			},
		},
		neutral(1.2),
	},
}

-- In the order of `ids`: the step number of a clip is its place in this list.
SpellPoseData.ids = { "ember_lance" } :: { string }
SpellPoseData.clips = { MeleePoseData.expand(emberLance) } :: { Animation }

-- The step number a spell plays, nil for a spell without a pose of its own (it keeps the generic staff cast).
function SpellPoseData.stepFor(spellId: any): number?
	if type(spellId) ~= "string" then
		return nil
	end
	return table.find(SpellPoseData.ids, spellId)
end

function SpellPoseData.get(stepIndex: number): Animation?
	return SpellPoseData.clips[stepIndex]
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Problems of one clip, empty when valid. Own rules, because MeleePoseData.validate only accepts clips shorter than 0.6 s:
-- strictly increasing keys from 0 to End, supported easing, known parts, finite numbers, markers on keys and in order,
-- End plus fade-out inside MAX_LENGTH, neutral first and last key. `hit` (optional): the time Hit must have.
function SpellPoseData.validate(data: any, hit: number?): { string }
	local errors: { string } = {}
	local function check(ok: boolean, message: string)
		if not ok then
			table.insert(errors, message)
		end
	end
	if type(data) ~= "table" or type(data.keyframes) ~= "table" or type(data.markers) ~= "table" then
		return { "needs keyframes and markers" }
	end
	local keyframes, markers = data.keyframes, data.markers
	if #keyframes < 2 then
		return { "needs at least two keyframes" }
	end
	local keyAt: { [number]: boolean } = {}
	local previous = -math.huge
	for index, keyframe in ipairs(keyframes) do
		local at = "keyframe " .. index
		if not isFinite(keyframe.time) or type(keyframe.poses) ~= "table" then
			return { at .. " needs a finite time and poses" }
		end
		check(keyframe.time > previous, at .. " time is not increasing")
		previous = keyframe.time
		keyAt[keyframe.time] = true
		check(table.find(MeleePoseData.EASING_STYLES, keyframe.easing or "Linear") ~= nil, at .. " easing")
		check(
			table.find(MeleePoseData.EASING_DIRECTIONS, keyframe.direction or "In") ~= nil,
			at .. " easing direction"
		)
		for part, pose in pairs(keyframe.poses) do
			check(MeleePoseData.PARENT[part] ~= nil, at .. " unknown part " .. tostring(part))
			for field, value in pairs(pose) do
				check(
					table.find(MeleePoseData.POSE_FIELDS, field) ~= nil and isFinite(value),
					string.format("%s %s.%s", at, tostring(part), tostring(field))
				)
			end
		end
	end
	check(keyframes[1].time == 0, "first keyframe is not at 0")
	local last = 0
	for _, name in ipairs(MeleePoseData.MARKER_ORDER) do
		local time = markers[name]
		if not isFinite(time) then
			table.insert(errors, "marker " .. name .. " is missing")
			continue
		end
		check(keyAt[time] == true, "marker " .. name .. " has no keyframe")
		check(time > last, "marker " .. name .. " is out of order")
		last = time
	end
	if hit ~= nil then
		check(markers.Hit == hit, "Hit is not the end of the wind-up")
	end
	check(last == previous, "End is not the last keyframe")
	check(
		last + SpellPoseData.FADE_OUT <= SpellPoseData.MAX_LENGTH + 1e-9,
		"End plus fade-out is longer than MAX_LENGTH"
	)
	for _, index in ipairs({ 1, #keyframes }) do
		for _, part in ipairs(MeleePoseData.partsUsed(data)) do
			local pose, rest = keyframes[index].poses[part], MeleePoseData.NEUTRAL[part] or {}
			for _, field in ipairs(MeleePoseData.POSE_FIELDS) do
				check(
					pose ~= nil and (pose[field] or 0) == ((rest :: any)[field] or 0),
					string.format("keyframe %d %s.%s is not neutral", index, part, field)
				)
			end
		end
	end
	return errors
end

return SpellPoseData
