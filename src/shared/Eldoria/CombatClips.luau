--!strict
-- The converted sword cuts of AnimationClips as swings in the MeleePoseData format. The KayKit cuts (get) are what
-- MeleePoseDriver plays as the variant LIBRARY of the sword combo; the gripped UAL2 cuts (getDirectional) are its variant
-- DIRECTIONAL_LIBRARY of the directional sword, which the directional prototype
-- plays without a shield, not sneaking. Pure presentation data, no Roblox services; see
-- docs/ANIMATION-PIPELINE.md.
--
-- RETIMING of the combo: the step keeps the markers and the duration of its MeleePoseData clip, so trails, hit and send
-- time do not change. The library clip is warped piecewise linearly: its start lies LEAD after the start of the swing, its TrailOn, Hit
-- and TrailOff lie exactly on the markers of the step and its end TAIL before End. The first and last key of the swing are
-- the neutral pose, like in every other clip.
-- The directional cuts use the same warp with a Timing of their own, see DIRECTIONAL.
-- The library keys a part only where it moves. A part with no key at a warp anchor would be eased straight across the change
-- of speed, so every anchor keys ALL parts with the pose the clip shows there: retimed(warp(t)) == source(t).

local DirectionalMeleeRules = require(script.Parent.DirectionalMeleeRules)
local MeleePoseData = require(script.Parent.MeleePoseData)
local PoseSample = require(script.Parent.PoseSample)

export type Anchor = { source: number, target: number }
-- How a clip is laid into a swing; a missing field is the default of the combo. anchors: the whole list, in place of the one
-- made from the markers, lead and tail. It must still hit every marker, because each marker needs a key.
export type Timing = { lead: number?, tail: number?, anchors: { Anchor }? }
-- Joint-local turns { rx, ry, rz } in degrees (YXZ order) on top of the poses of a swing at `time`, see CombatClips.correct.
export type Correction = { time: number, turns: { [string]: { number } } }
export type DirectionalCut = {
	source: any,
	markers: MeleePoseData.Markers,
	timing: Timing,
	corrections: { Correction },
}

local CombatClips = {}

CombatClips.SWITCH_ATTRIBUTE = "EldoriaLibraryCombat" -- of ServerStorage, mirrored to Workspace by the server
CombatClips.WEAPON_TYPE = "sword"
CombatClips.REV = 101 -- of this mapping, shown as poseRev in the swing path log; 101 is no revision of another table
CombatClips.LEAD = 0.03 -- from the pose below to the first pose of the clip, seconds
CombatClips.TAIL = 0.08 -- from the last pose of the clip back to the pose below, seconds

local EPSILON = 1e-6

-- [combo step] = converted clip
CombatClips.SOURCES = {
	require(script.Parent.AnimationClips.CombatSliceDiagonal),
	require(script.Parent.AnimationClips.CombatSliceHorizontal),
	require(script.Parent.AnimationClips.CombatChop),
} :: { any }

-- Source times and the swing times they are moved to, both strictly increasing.
function CombatClips.anchors(source: any, markers: MeleePoseData.Markers, timing: Timing?): { Anchor }
	local from = source.markers
	local lead = timing and timing.lead or CombatClips.LEAD
	local tail = timing and timing.tail or CombatClips.TAIL
	local list: { Anchor } = timing and timing.anchors
		or {
			{ source = 0, target = lead },
			{ source = from.TrailOn, target = markers.TrailOn },
			{ source = from.Hit, target = markers.Hit },
			{ source = from.TrailOff, target = markers.TrailOff },
			{ source = from.End, target = markers.End - tail },
		}
	for index = 2, #list do
		local a, b = list[index - 1], list[index]
		assert(b.source > a.source and b.target > a.target, "warp anchors must increase")
	end
	return list
end

-- Swing time of a source time, clamped to the clip. Exact at the anchors.
function CombatClips.warp(anchors: { Anchor }, time: number): number
	if time <= anchors[1].source then
		return anchors[1].target
	end
	for index = 2, #anchors do
		local a, b = anchors[index - 1], anchors[index]
		if time < b.source then
			return a.target + (b.target - a.target) * (time - a.source) / (b.source - a.source)
		elseif time == b.source then
			return b.target
		end
	end
	return anchors[#anchors].target
end

-- The library clip `source` as a swing with exactly `markers`. Does not change its inputs.
function CombatClips.retime(
	source: any,
	markers: MeleePoseData.Markers,
	timing: Timing?
): MeleePoseData.Animation
	local anchors = CombatClips.anchors(source, markers, timing)
	local seen: { [string]: boolean } = {}
	for _, keyframe in ipairs(source.keyframes) do
		assert(keyframe.easing == nil or keyframe.easing == "Linear", "only Linear keys can be split")
		for part in pairs(keyframe.poses) do
			seen[part] = true
		end
	end
	local parts: { string } = {}
	for part in pairs(seen) do
		table.insert(parts, part)
	end
	table.sort(parts)

	local keyframes: { MeleePoseData.Keyframe } =
		{ { time = 0, easing = "Linear", direction = "In", neutral = true } }
	local function add(time: number, poses: any)
		table.insert(keyframes, { time = time, easing = "Linear", direction = "In", poses = poses })
	end
	local function addAnchor(anchor: Anchor)
		local poses: any = {}
		for _, sample in ipairs(PoseSample.keyframes(source.keyframes, parts, anchor.source)) do
			poses[sample.part] = PoseSample.lerp(sample.from, sample.to, sample.alpha)
		end
		add(anchor.target, poses)
	end
	local nextAnchor = 1
	for _, keyframe in ipairs(source.keyframes) do
		while anchors[nextAnchor] and anchors[nextAnchor].source < keyframe.time - EPSILON do
			addAnchor(anchors[nextAnchor])
			nextAnchor += 1
		end
		local anchor = anchors[nextAnchor]
		if anchor and math.abs(anchor.source - keyframe.time) <= EPSILON then
			addAnchor(anchor)
			nextAnchor += 1
		else
			local poses: any = {}
			for part, pose in pairs(keyframe.poses) do
				poses[part] = PoseSample.fullPose(pose)
			end
			add(CombatClips.warp(anchors, keyframe.time), poses)
		end
	end
	for index = nextAnchor, #anchors do
		addAnchor(anchors[index])
	end
	table.insert(keyframes, { time = markers.End, easing = "Linear", direction = "In", neutral = true })
	return MeleePoseData.expand({
		name = source.name,
		description = source.description,
		markers = {
			TrailOn = markers.TrailOn,
			Hit = markers.Hit,
			TrailOff = markers.TrailOff,
			End = markers.End,
		},
		keyframes = keyframes,
	})
end

-- Turn of a part at a swing time: linear between the corrections that name it, held before the first and after the last one.
local function turnAt(corrections: { Correction }, part: string, time: number): PoseSample.Pose
	local before: Correction? = nil
	local after: Correction? = nil
	for _, correction in ipairs(corrections) do
		if correction.turns[part] then
			if correction.time <= time + EPSILON then
				before = correction
			elseif after == nil then
				after = correction
			end
		end
	end
	local a = (before or after) :: Correction
	local b = (after or before) :: Correction
	local alpha = if b.time > a.time then (time - a.time) / (b.time - a.time) else 0
	local from, to = a.turns[part], b.turns[part]
	return PoseSample.fullPose({
		rx = from[1] + (to[1] - from[1]) * alpha,
		ry = from[2] + (to[2] - from[2]) * alpha,
		rz = from[3] + (to[3] - from[3]) * alpha,
	})
end

-- A retimed swing with corrections of its joints, as a new animation. Every key between the two neutral ends gets a pose of
-- each corrected part, also where the clip does not key it (the sampled pose, then the turn): a sparse part would otherwise
-- take the turn of a far key. The other parts, all times and the markers stay.
function CombatClips.correct(
	animation: MeleePoseData.Animation,
	corrections: { Correction }
): MeleePoseData.Animation
	local parts: { string } = {}
	for _, correction in ipairs(corrections) do
		for part in pairs(correction.turns) do
			if not table.find(parts, part) then
				table.insert(parts, part)
			end
		end
	end
	table.sort(parts)
	local keyframes: { MeleePoseData.Keyframe } = {}
	for _, keyframe in ipairs(animation.keyframes) do
		local copy = table.clone(keyframe)
		copy.poses = table.clone(keyframe.poses :: any)
		if not keyframe.neutral then
			for _, sample in ipairs(PoseSample.keyframes(animation.keyframes, parts, keyframe.time)) do
				local shown = PoseSample.lerp(sample.from, sample.to, sample.alpha);
				(copy.poses :: any)[sample.part] =
					PoseSample.compose(shown, turnAt(corrections, sample.part, keyframe.time))
			end
		end
		table.insert(keyframes, copy)
	end
	local corrected = table.clone(animation)
	corrected.keyframes = keyframes
	return corrected
end

local built: { [number]: MeleePoseData.Animation } = {}

-- The library swing of a combo step, nil for every other weapon type and step. Built once, at its first use.
function CombatClips.get(weaponType: string?, stepIndex: number?): MeleePoseData.Animation?
	if weaponType ~= CombatClips.WEAPON_TYPE or type(stepIndex) ~= "number" then
		return nil
	end
	local source = CombatClips.SOURCES[stepIndex]
	local normal = MeleePoseData.get(CombatClips.WEAPON_TYPE, stepIndex)
	if not source or not normal then
		return nil
	end
	local animation = built[stepIndex]
	if not animation then
		animation = CombatClips.retime(source, normal.markers)
		built[stepIndex] = animation
	end
	return animation
end

-- ===== directional cuts =====

CombatClips.DIRECTIONAL_TYPE = "swordDirectional"
CombatClips.DIRECTIONAL_REV = 103 -- like REV, of the directional mapping
CombatClips.DIRECTIONAL_END = 0.87 -- End of the DirectionalPoseData clips: with the fade-out the shortest swing interval

-- What the gripped cuts lack on R15 bodies: right and overhead cut through the ground, right also grazed legs and head, left went
-- through head, torso and left arm. From an offline solver (not in the repository) over the swing on the bodies of
-- tests/shared/SwordGuardCases.luau with small turns preferred; tests/shared/CombatClipsCases.luau holds the result. The blade at
-- Hit moves by 1 degree (right, left) and 8 degrees (overhead). The left cut needs up to 41 degrees between 0.42 and 0.57 s, because its source
-- lays the blade over the shoulder. NOT seen in Studio.
local CORRECTIONS: { [string]: { Correction } } = {
	right = {
		{
			time = 0.2,
			turns = {
				RightUpperArm = { -0.5, -11.5, 9 },
				RightLowerArm = { 1, -2.5, 1 },
				RightHand = { 0.5, 0, 1 },
				Head = { 0, 0, 0 },
			},
		},
		{
			time = 0.3111,
			turns = {
				RightUpperArm = { -1, -5, 8.5 },
				RightLowerArm = { 2.5, -2, 0.5 },
				RightHand = { 1.5, -0.5, 1.5 },
				Head = { 0, 0, 0 },
			},
		},
		{
			time = 0.4222,
			turns = {
				RightUpperArm = { -5, -5.5, 9.5 },
				RightLowerArm = { 6, -2.5, 1.5 },
				RightHand = { 3, -1.5, 1 },
				Head = { 0, 0, 0 },
			},
		},
		{
			time = 0.4778,
			turns = {
				RightUpperArm = { -5.5, -4, 6.5 },
				RightLowerArm = { 4, -1, 1 },
				RightHand = { 1.5, -1, 0.5 },
				Head = { 0, 0, 0 },
			},
		},
		{
			time = 0.5333,
			turns = {
				RightUpperArm = { -3, -1, 3 },
				RightLowerArm = { 1, 0.5, 0 },
				RightHand = { 0.5, 0.5, 0 },
				Head = { 0, 0, 0 },
			},
		},
		{
			time = 0.5667,
			turns = {
				RightUpperArm = { -6, 1, 1 },
				RightLowerArm = { 0, 2, -0.5 },
				RightHand = { 0, 1.5, -1.5 },
				Head = { 1, 0, -0.5 },
			},
		},
		{
			time = 0.6,
			turns = {
				RightUpperArm = { -13.5, 1, -6 },
				RightLowerArm = { -1.5, -2.5, -4.5 },
				RightHand = { -6, -2, -1 },
				Head = { 5, 2, -0.5 },
			},
		},
		{
			time = 0.6333,
			turns = {
				RightUpperArm = { -13, -2, -9 },
				RightLowerArm = { -2.5, 2.5, 1 },
				RightHand = { 0.5, 2.5, 0 },
				Head = { 3, 1, -0.5 },
			},
		},
		{
			time = 0.67,
			turns = {
				RightUpperArm = { -13, -5.5, -10 },
				RightLowerArm = { -6.5, 3.5, 1.5 },
				RightHand = { 2.5, 3.5, 0.5 },
				Head = { 4, 1, -2 },
			},
		},
	},
	left = {
		{
			time = 0.2,
			turns = {
				RightUpperArm = { -15.5, -8, -17 },
				RightLowerArm = { -18, 0, 0.5 },
				RightHand = { -15.5, 0, 1 },
				Head = { 1, -0.5, -6 },
				LeftUpperArm = { -1.5, -0.5, 1 },
				LeftLowerArm = { -1, -0.5, 0 },
			},
		},
		{
			time = 0.3111,
			turns = {
				RightUpperArm = { -12.5, -9.5, -12 },
				RightLowerArm = { -28.5, 0.5, 0.5 },
				RightHand = { -21, -0.5, 3.5 },
				Head = { 0, -4, -6.5 },
				LeftUpperArm = { -4, -1.5, 3 },
				LeftLowerArm = { -2.5, -1, 0.5 },
			},
		},
		{
			time = 0.4222,
			turns = {
				RightUpperArm = { -19, -18, -13 },
				RightLowerArm = { -33.5, -1.5, 0 },
				RightHand = { -32.5, -5, 3.5 },
				Head = { 0, -6.5, -11.5 },
				LeftUpperArm = { -10.5, -3, 6 },
				LeftLowerArm = { -6, -1, 0.5 },
			},
		},
		{
			time = 0.4778,
			turns = {
				RightUpperArm = { -32, -10.5, -12 },
				RightLowerArm = { -34, 0, 0 },
				RightHand = { -33.5, -4, 1 },
				Head = { 1, -2.5, -14.5 },
				LeftUpperArm = { -8.5, 2.5, 9 },
				LeftLowerArm = { -2.5, -0.5, 0.5 },
			},
		},
		{
			time = 0.5333,
			turns = {
				RightUpperArm = { -36, -13, -14 },
				RightLowerArm = { -35.5, -2, 2 },
				RightHand = { -27.5, -12, 1.5 },
				Head = { 4.5, 0, -14 },
				LeftUpperArm = { -11.5, 6.5, 12.5 },
				LeftLowerArm = { -2, -1, 1.5 },
			},
		},
		{
			time = 0.5667,
			turns = {
				RightUpperArm = { -30, -8.5, -18 },
				RightLowerArm = { -29, 4.5, 1 },
				RightHand = { -14.5, 4, 0 },
				Head = { -8, 0.5, -20.5 },
				LeftUpperArm = { -3.5, 2, 4 },
				LeftLowerArm = { -0.5, -0.5, 0 },
			},
		},
		{
			time = 0.6,
			turns = {
				RightUpperArm = { -1.5, -2.5, 0 },
				RightLowerArm = { -1.5, 1, -1.5 },
				RightHand = { 1.5, 0.5, -1.5 },
				Head = { -1, 0, -2.5 },
				LeftUpperArm = { -1, 0.5, 1 },
				LeftLowerArm = { 0, 0, 0 },
			},
		},
		{
			time = 0.6333,
			turns = {
				RightUpperArm = { 1, -4, 0.5 },
				RightLowerArm = { 1, -1, 0 },
				RightHand = { 1.5, 0, 0 },
				Head = { 0, 0, -0.5 },
				LeftUpperArm = { -0.5, 0, 0.5 },
				LeftLowerArm = { 0, 0, 0 },
			},
		},
		{
			time = 0.71,
			turns = {
				RightUpperArm = { 4.5, -12, 2.5 },
				RightLowerArm = { 6, -5, 1.5 },
				RightHand = { 6.5, -2.5, 1 },
				Head = { 0, 0, 0 },
				LeftUpperArm = { 0, 0, 0 },
				LeftLowerArm = { 0, 0, 0 },
			},
		},
	},
	overhead = {
		{
			time = 0.32,
			turns = {
				RightUpperArm = { -3, -5.5, 3 },
				RightLowerArm = { 2.5, 1.5, 0 },
				RightHand = { 2, 2.5, -4 },
			},
		},
		{
			time = 0.41,
			turns = {
				RightUpperArm = { -1, -2.5, 0 },
				RightLowerArm = { 1, 0, -0.5 },
				RightHand = { 0.5, 1, -1 },
			},
		},
		{
			time = 0.5,
			turns = {
				RightUpperArm = { 0, -2.5, -0.5 },
				RightLowerArm = { -0.5, -2, -0.5 },
				RightHand = { -1, -0.5, -1 },
			},
		},
		{
			time = 0.5333,
			turns = {
				RightUpperArm = { 0.5, -8.5, -2 },
				RightLowerArm = { -0.5, -5, -0.5 },
				RightHand = { -2, -1.5, -3.5 },
			},
		},
		{
			time = 0.5667,
			turns = {
				RightUpperArm = { 2, -8, 1 },
				RightLowerArm = { 3.5, -4, -0.5 },
				RightHand = { -1.5, 0.5, -9 },
			},
		},
		{
			time = 0.6,
			turns = {
				RightUpperArm = { 9.5, -19.5, 6 },
				RightLowerArm = { 12.5, -11, -2 },
				RightHand = { -3.5, 4, -31 },
			},
		},
		{
			time = 0.6333,
			turns = {
				RightUpperArm = { 8.5, -10.5, 18.5 },
				RightLowerArm = { 16, -10.5, 2 },
				RightHand = { 0.5, 0, -16.5 },
			},
		},
		{
			time = 0.71,
			turns = {
				RightUpperArm = { 10.5, -9, 28 },
				RightLowerArm = { 26, -16.5, 2.5 },
				RightHand = { -2, -6, -15 },
			},
		},
	},
}

-- Hit is the end of the server's wind-up; the trail starts and ends as long before and after it as in the clip, so the strike
-- itself plays at the speed of the source. Only the wind-up is stretched and the follow-through shortened.
local function directionalCut(source: any, timing: Timing, corrections: { Correction }): DirectionalCut
	local from, hit = source.markers, DirectionalMeleeRules.WINDUP
	return {
		source = source,
		markers = {
			TrailOn = hit - (from.Hit - from.TrailOn),
			Hit = hit,
			TrailOff = hit + (from.TrailOff - from.Hit),
			End = CombatClips.DIRECTIONAL_END,
		},
		timing = timing,
		corrections = corrections,
	}
end

-- [DirectionalSwing step]: right, left, overhead. The thrust (4) has no clip. The clips start and end turned (pelvis up to 117
-- degrees), so lead and tail are long: the tail is the only way back to the guard. The overhead cut
-- starts furthest from the guard: with a lead of 0.2 s its tip moved at up to 245 studs/s, now 145. Its wind-up up to TrailOn
-- therefore runs at 1.5 times the speed of the source.
CombatClips.DIRECTIONAL = {
	directionalCut(
		require(script.Parent.AnimationClips.CombatSwordRight),
		{ lead = 0.2, tail = 0.2 },
		CORRECTIONS.right
	),
	directionalCut(
		require(script.Parent.AnimationClips.CombatSwordLeft),
		{ lead = 0.2, tail = 0.16 },
		CORRECTIONS.left
	),
	directionalCut(
		require(script.Parent.AnimationClips.CombatSwordOverhead),
		{ lead = 0.32, tail = 0.16 },
		CORRECTIONS.overhead
	),
} :: { DirectionalCut }

local builtDirectional: { [number]: MeleePoseData.Animation } = {}

-- The library cut of a directional step, nil for every other weapon type and for a step without a clip. Built once.
function CombatClips.getDirectional(weaponType: string?, stepIndex: number?): MeleePoseData.Animation?
	if weaponType ~= CombatClips.DIRECTIONAL_TYPE or type(stepIndex) ~= "number" then
		return nil
	end
	local cut = CombatClips.DIRECTIONAL[stepIndex]
	if not cut then
		return nil
	end
	local animation = builtDirectional[stepIndex]
	if not animation then
		animation =
			CombatClips.correct(CombatClips.retime(cut.source, cut.markers, cut.timing), cut.corrections)
		builtDirectional[stepIndex] = animation
	end
	return animation
end

return CombatClips
