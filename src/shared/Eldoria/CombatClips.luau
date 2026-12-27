--!strict
-- The converted sword cuts of AnimationClips (KayKit) as swings in the MeleePoseData format: MeleePoseDriver plays them as
-- the variant LIBRARY of the sword combo. Pure presentation data, no Roblox services; see docs/ANIMATION-PIPELINE.md.
--
-- RETIMING: the step keeps the markers and the duration of its MeleePoseData clip, so trails, hit and send time do not
-- change. The library clip is warped piecewise linearly: its start lies LEAD after the start of the swing, its TrailOn, Hit
-- and TrailOff lie exactly on the markers of the step and its end TAIL before End. The first and last key of the swing are
-- the neutral pose, like in every other clip.
-- The library keys a part only where it moves. A part with no key at a warp anchor would be eased straight across the change
-- of speed, so every anchor keys ALL parts with the pose the clip shows there: retimed(warp(t)) == source(t).

local MeleePoseData = require(script.Parent.MeleePoseData)
local PoseSample = require(script.Parent.PoseSample)

export type Anchor = { source: number, target: number }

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
function CombatClips.anchors(source: any, markers: MeleePoseData.Markers): { Anchor }
	local from = source.markers
	local list: { Anchor } = {
		{ source = 0, target = CombatClips.LEAD },
		{ source = from.TrailOn, target = markers.TrailOn },
		{ source = from.Hit, target = markers.Hit },
		{ source = from.TrailOff, target = markers.TrailOff },
		{ source = from.End, target = markers.End - CombatClips.TAIL },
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
function CombatClips.retime(source: any, markers: MeleePoseData.Markers): MeleePoseData.Animation
	local anchors = CombatClips.anchors(source, markers)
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

return CombatClips
