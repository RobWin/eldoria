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
SpellPoseData.POSE_REV = 2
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

-- The other spells: a few family templates (wind-up pose at TrailOn, release pose at Hit), retimed so that Hit is the end
-- of the spell's first catalogue phase. Each is scaled per spell by `amp`; the follow-through and the hold are scaled
-- copies of the release, so the arms keep their natural bend (elbows and wrists only bend on one axis, no twist).
type Pose = { [string]: { [string]: number } }
type Family = { description: string, wind: Pose, release: Pose }

local FAMILIES: { [string]: Family } = {
	thrust = {
		description = "torso turns back, staff arm cocked, then a straight thrust at the target",
		wind = {
			LowerTorso = { y = -0.05, z = 0.05 },
			UpperTorso = { rx = 2, ry = -22 },
			Head = { ry = 18 },
			RightUpperArm = { rx = 70, ry = -6, rz = 14 },
			RightLowerArm = { rx = 70 },
			RightHand = { rx = -20 },
			LeftUpperArm = { rx = 40, ry = 15, rz = 10 },
			LeftLowerArm = { rx = 30 },
		},
		release = {
			LowerTorso = { y = -0.05, z = -0.3 },
			UpperTorso = { rx = -10, ry = 14 },
			Head = { rx = 6, ry = -12 },
			RightUpperArm = { rx = 85, ry = 4, rz = 8 },
			RightLowerArm = { rx = 8 },
			RightHand = { rx = -30 },
			LeftUpperArm = { rx = 55, ry = 10, rz = 8 },
			LeftLowerArm = { rx = 40 },
		},
	},
	sweep = {
		description = "torso wound back, the staff arm out to the side, then swept across the body",
		wind = {
			LowerTorso = { y = -0.04, z = 0.04 },
			UpperTorso = { rx = 2, ry = -35 },
			Head = { ry = 30 },
			RightUpperArm = { rx = 60, ry = -25, rz = 30 },
			RightLowerArm = { rx = 30 },
			RightHand = { rx = -15 },
			LeftUpperArm = { rx = 30, ry = 20, rz = 12 },
			LeftLowerArm = { rx = 40 },
		},
		release = {
			LowerTorso = { y = -0.05, z = -0.15 },
			UpperTorso = { rx = -6, ry = 30 },
			Head = { ry = -25 },
			RightUpperArm = { rx = 80, ry = 28, rz = 6 },
			RightLowerArm = { rx = 20 },
			RightHand = { rx = -20 },
			LeftUpperArm = { rx = 35, ry = 10, rz = 10 },
			LeftLowerArm = { rx = 45 },
		},
	},
	raise = {
		description = "crouch with the staff low, then both hands thrown up overhead, head tipped back",
		wind = {
			LowerTorso = { y = -0.14, z = 0.03 },
			UpperTorso = { rx = -8 },
			Head = { rx = 4 },
			RightUpperArm = { rx = 30, rz = 10 },
			RightLowerArm = { rx = 40 },
			RightHand = { rx = -10 },
			LeftUpperArm = { rx = 35, ry = 15, rz = 8 },
			LeftLowerArm = { rx = 40 },
		},
		release = {
			LowerTorso = { y = 0.02 },
			UpperTorso = { rx = 8 },
			Head = { rx = -12 },
			RightUpperArm = { rx = 150, rz = 14 },
			RightLowerArm = { rx = 10 },
			RightHand = { rx = -20 },
			LeftUpperArm = { rx = 140, ry = 15, rz = 10 },
			LeftLowerArm = { rx = 15 },
		},
	},
	plant = {
		description = "staff raised in both hands, then driven down into the ground with a crouch",
		wind = {
			LowerTorso = { y = -0.05, z = 0.02 },
			UpperTorso = { rx = 4, ry = -10 },
			Head = { rx = -4 },
			RightUpperArm = { rx = 120, rz = 12 },
			RightLowerArm = { rx = 40 },
			RightHand = { rx = -25 },
			LeftUpperArm = { rx = 100, ry = 20 },
			LeftLowerArm = { rx = 40 },
		},
		release = {
			LowerTorso = { y = -0.22, z = -0.12 },
			UpperTorso = { rx = -22, ry = 6 },
			Head = { rx = 12 },
			RightUpperArm = { rx = 60, rz = 8 },
			RightLowerArm = { rx = 15 },
			RightHand = { rx = -20 },
			LeftUpperArm = { rx = 55, ry = 15 },
			LeftLowerArm = { rx = 20 },
		},
	},
	ward = {
		description = "arms drawn to the chest, then the off hand pushes out, palm forward, staff held upright",
		wind = {
			LowerTorso = { y = -0.02, z = 0.04 },
			UpperTorso = { rx = 3 },
			RightUpperArm = { rx = 50, rz = 10 },
			RightLowerArm = { rx = 90 },
			RightHand = { rx = -15 },
			LeftUpperArm = { rx = 60, ry = 25, rz = 5 },
			LeftLowerArm = { rx = 90 },
		},
		release = {
			LowerTorso = { y = -0.03, z = -0.08 },
			UpperTorso = { rx = -4 },
			Head = { rx = 2 },
			RightUpperArm = { rx = 70, rz = 14 },
			RightLowerArm = { rx = 50 },
			RightHand = { rx = -20 },
			LeftUpperArm = { rx = 90, ry = 12, rz = 10 },
			LeftLowerArm = { rx = 10 },
			LeftHand = { rx = -70 },
		},
	},
	offering = {
		description = "head bowed and hands drawn in, then both arms opened forward and lifted, palms up",
		wind = {
			UpperTorso = { rx = 4 },
			Head = { rx = 6 },
			RightUpperArm = { rx = 35, rz = 10 },
			RightLowerArm = { rx = 60 },
			RightHand = { rx = -10 },
			LeftUpperArm = { rx = 35, ry = 10, rz = 10 },
			LeftLowerArm = { rx = 60 },
		},
		release = {
			LowerTorso = { z = -0.05 },
			UpperTorso = { rx = -6 },
			Head = { rx = -6 },
			RightUpperArm = { rx = 75, ry = 10, rz = 25 },
			RightLowerArm = { rx = 25 },
			RightHand = { rx = -10 },
			LeftUpperArm = { rx = 80, ry = 14, rz = 22 },
			LeftLowerArm = { rx = 30 },
		},
	},
}

local function round3(value: number): number
	return math.floor(value * 1000 + 0.5) / 1000
end

local function scaled(pose: Pose, factor: number): Pose
	local result: Pose = {}
	for part, fields in pairs(pose) do
		local copy: { [string]: number } = {}
		for field, value in pairs(fields) do
			copy[field] = round3(value * factor)
		end
		result[part] = copy
	end
	return result
end

-- hit: the end of the first catalogue phase (SpellCatalog phases[1].seconds); the clip must end by `finish`.
local function buildClip(id: string, familyName: string, hit: number, amp: number, finish: number?): Animation
	local family = FAMILIES[familyName]
	local windAt, followAt, trailOff = round3(hit * 0.6), round3(hit + 0.12), round3(hit + 0.3)
	local endAt = finish or math.min(round3(hit + 0.6), 1.42)
	return {
		name = "spell_" .. id,
		description = family.description,
		markers = { TrailOn = windAt, Hit = hit, TrailOff = trailOff, End = endAt },
		keyframes = {
			neutral(0),
			{ time = windAt, easing = "CubicV2", direction = "Out", poses = scaled(family.wind, amp) },
			{ time = hit, easing = "CubicV2", direction = "In", poses = scaled(family.release, amp) },
			{
				time = followAt,
				easing = "CubicV2",
				direction = "Out",
				poses = scaled(family.release, amp * 0.9),
			},
			{
				time = trailOff,
				easing = "CubicV2",
				direction = "InOut",
				poses = scaled(family.release, amp * 0.6),
			},
			neutral(endAt),
		},
	}
end

-- id, family, Hit (= phases[1].seconds in SpellCatalog), amplitude, optional latest End.
local OTHERS: { { any } } = {
	{ "storm_thread", "thrust", 0.3, 1.0 },
	{ "shard_rain", "raise", 0.9, 1.0 },
	{ "moon_crescent", "sweep", 0.3, 1.0 },
	{ "thorn_grasp", "plant", 0.7, 1.0 },
	{ "prism_ward", "ward", 0.6, 1.0 },
	{ "rime_ring", "plant", 0.7, 0.85 },
	{ "bark_mantle", "ward", 0.7, 0.8 },
	{ "leaf_wall", "raise", 0.9, 0.8 },
	{ "light_thread", "thrust", 0.4, 0.75 },
	{ "dew_blessing", "offering", 0.5, 0.9 },
	{ "silver_pool", "offering", 0.9, 1.0 },
	{ "grove_bloom", "offering", 0.8, 1.0, 1.25 }, -- End plus fade-out inside 1.33 s
}

-- In the order of `ids`: the step number of a clip is its place in this list (ember_lance stays step 1).
SpellPoseData.ids = { "ember_lance" } :: { string }
SpellPoseData.clips = { MeleePoseData.expand(emberLance) } :: { Animation }
for _, entry in ipairs(OTHERS) do
	table.insert(SpellPoseData.ids, entry[1])
	table.insert(
		SpellPoseData.clips,
		MeleePoseData.expand(buildClip(entry[1], entry[2], entry[3], entry[4], entry[5]))
	)
end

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
