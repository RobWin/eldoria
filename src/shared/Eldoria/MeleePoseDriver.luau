--!strict
-- Pure sampler for the procedural melee swing (no Roblox services). Client presentation only.
-- Source data: MeleePoseData (R15 part poses, degrees/studs, Euler order YXZ); for the weapon type swordDirectional
-- DirectionalPoseData, for the weapon type spellCast SpellPoseData (one clip per spell), in the same format. MeleeAnimator writes the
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

local CombatClips = require(script.Parent.CombatClips)
local DirectionalPoseData = require(script.Parent.DirectionalPoseData)
local MeleePoseData = require(script.Parent.MeleePoseData)
local PoseSample = require(script.Parent.PoseSample)
local RaceMotion = require(script.Parent.RaceMotion)
local RaceSwordPoses = require(script.Parent.RaceSwordPoses)
local SpellPoseData = require(script.Parent.SpellPoseData)

export type Pose = PoseSample.Pose
export type Sample = PoseSample.Sample
export type Markers = { TrailOn: number, Hit: number, TrailOff: number, End: number }

local MeleePoseDriver = {}

MeleePoseDriver.FADE_IN = 0.05
MeleePoseDriver.FADE_OUT = 0.08
MeleePoseDriver.RECOIL_SECONDS = 0.3
MeleePoseDriver.CANCEL_FADE = 0.1 -- a cancelled directional swing fades out from the pose it had
MeleePoseDriver.POSE_REV = MeleePoseData.POSE_REV

-- The sampling and easing maths is shared with RangedPose (PoseSample.luau).
MeleePoseDriver.ease = PoseSample.ease

-- The clip played instead of the normal one while a shield is worn. Every lookup takes the variant as its last argument.
MeleePoseDriver.SHIELD = "shield"
-- The Orc's own directional clips with a shield (OrcSwordPoses). They own the whole body: MeleePoseDriver.ownsBody.
MeleePoseDriver.ORC_SHIELD = "orcShield"
-- The converted library cuts of the sword combo (CombatClips), only while the Workspace attribute LIBRARY_SWITCH is true.
MeleePoseDriver.LIBRARY = "library"
MeleePoseDriver.LIBRARY_SWITCH = CombatClips.SWITCH_ATTRIBUTE
-- The gripped library cuts of the directional sword (CombatClips.DIRECTIONAL). MeleeAnimator plays them for an upright body
-- without a shield; LIBRARY_SWITCH does not belong to them.
MeleePoseDriver.DIRECTIONAL_LIBRARY = "directionalLibrary"
MeleePoseDriver.OWN_FROM = 0.15 -- such a clip takes over the left arm and the legs between these times ...
MeleePoseDriver.OWN_FULL = 0.3 -- ... and gives them back between its TrailOff and End markers

local function shieldAnimation(weaponType: string, stepIndex: number): any
	if weaponType == DirectionalPoseData.WEAPON_TYPE then
		return DirectionalPoseData.shieldClips[stepIndex]
	end
	local steps = MeleePoseData.shieldAnimations[weaponType]
	return steps and steps[stepIndex]
end

local function animation(weaponType: string?, stepIndex: number?, variant: string?): any
	if type(weaponType) ~= "string" or type(stepIndex) ~= "number" then
		return nil
	end
	local data = nil
	if variant == MeleePoseDriver.SHIELD then
		data = shieldAnimation(weaponType, stepIndex)
	elseif variant == MeleePoseDriver.LIBRARY then
		data = CombatClips.get(weaponType, stepIndex)
	elseif variant == MeleePoseDriver.DIRECTIONAL_LIBRARY then
		data = CombatClips.getDirectional(weaponType, stepIndex)
	elseif weaponType == DirectionalPoseData.WEAPON_TYPE then
		local entry = RaceSwordPoses.byVariant(variant)
		data = entry and entry.shieldClips and entry.shieldClips[stepIndex]
	end
	if data then
		return data
	end
	if weaponType == DirectionalPoseData.WEAPON_TYPE then
		return DirectionalPoseData.get(stepIndex)
	elseif weaponType == SpellPoseData.WEAPON_TYPE then
		return SpellPoseData.get(stepIndex)
	end
	return MeleePoseData.get(weaponType, stepIndex)
end

-- The variant a step plays with a worn shield: ORC_SHIELD for a directional swing of an Orc, SHIELD when the step has a
-- clip for it, else nil (the normal clip). raceId nil: no race clip.
function MeleePoseDriver.variant(
	weaponType: string?,
	stepIndex: number?,
	shielded: boolean,
	raceId: any
): string?
	if not shielded or type(weaponType) ~= "string" or type(stepIndex) ~= "number" then
		return nil
	end
	local entry = RaceSwordPoses.get(raceId)
	if
		entry
		and weaponType == DirectionalPoseData.WEAPON_TYPE
		and entry.shieldClips
		and entry.shieldClips[stepIndex] ~= nil
	then
		return entry.variant
	end
	return if shieldAnimation(weaponType, stepIndex) then MeleePoseDriver.SHIELD else nil
end

-- LIBRARY when the step has a converted library clip, else nil. The caller asks only with the switch on, standing upright and
-- without another variant.
function MeleePoseDriver.libraryVariant(weaponType: string?, stepIndex: number?): string?
	return if CombatClips.get(weaponType, stepIndex) then MeleePoseDriver.LIBRARY else nil
end

-- DIRECTIONAL_LIBRARY when the directional step has a library clip, else nil (the thrust, every other weapon type). Kept apart
-- from libraryVariant, which MeleeAnimator asks for every weapon type.
function MeleePoseDriver.directionalLibraryVariant(weaponType: string?, stepIndex: number?): string?
	return if CombatClips.getDirectional(weaponType, stepIndex)
		then MeleePoseDriver.DIRECTIONAL_LIBRARY
		else nil
end

-- Whether the clip also owns the left arm, the legs and the pelvis, over the stance and the shield arm.
function MeleePoseDriver.ownsBody(weaponType: string?, stepIndex: number?, variant: string?): boolean
	local data = animation(weaponType, stepIndex, variant)
	return data ~= nil and data.ownsBody == true
end

-- How far such a clip holds these parts at `elapsed`, 0..1 with smooth ends.
function MeleePoseDriver.ownShare(elapsed: number, markers: Markers): number
	local function smooth(from: number, to: number): number
		local u = math.clamp((PoseSample.finite(elapsed) - from) / (to - from), 0, 1)
		return u * u * (3 - 2 * u)
	end
	return smooth(MeleePoseDriver.OWN_FROM, MeleePoseDriver.OWN_FULL)
		* (1 - smooth(markers.TrailOff, markers.End))
end

-- Revision of the pose data a weapon type plays, shown in the swing path log (MeleePathReport).
-- stepIndex: only DIRECTIONAL_LIBRARY needs it, because a step without a library clip plays, and reports, the normal one.
function MeleePoseDriver.poseRev(weaponType: string?, variant: string?, stepIndex: number?): number
	local directional = weaponType == DirectionalPoseData.WEAPON_TYPE
	local entry = if directional then RaceSwordPoses.byVariant(variant) else nil
	if entry then
		return entry.poseRev
	end
	if variant == MeleePoseDriver.SHIELD then
		return if directional then DirectionalPoseData.SHIELD_REV else MeleePoseData.SHIELD_REV
	end
	if weaponType == SpellPoseData.WEAPON_TYPE then
		return SpellPoseData.POSE_REV
	end
	if variant == MeleePoseDriver.LIBRARY and weaponType == CombatClips.WEAPON_TYPE then
		return CombatClips.REV
	end
	if
		variant == MeleePoseDriver.DIRECTIONAL_LIBRARY and CombatClips.getDirectional(weaponType, stepIndex)
	then
		return CombatClips.DIRECTIONAL_REV
	end
	return if directional then DirectionalPoseData.POSE_REV else MeleePoseDriver.POSE_REV
end

-- Seconds from swing start to the last keyframe (== the End marker); 0 without pose data.
function MeleePoseDriver.stepDuration(weaponType: string?, stepIndex: number?, variant: string?): number
	local data = animation(weaponType, stepIndex, variant)
	if not data or #data.keyframes == 0 then
		return 0
	end
	return data.keyframes[#data.keyframes].time
end

-- Copy of the marker times {TrailOn, Hit, TrailOff, End} (seconds from swing start), or nil.
function MeleePoseDriver.markers(weaponType: string?, stepIndex: number?, variant: string?): Markers?
	local data = animation(weaponType, stepIndex, variant)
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

-- A blocked swing bounces back: `since` seconds after the recoil began at clip time `from`, the clip runs back to `back`
-- (the wind-up key), fast at first, and the pose fades out over the second half. Returns clip time and weight factor;
-- weight 0 = over (also for NaN).
function MeleePoseDriver.recoil(from: number, back: number, since: number): (number, number)
	local u = since / MeleePoseDriver.RECOIL_SECONDS
	if u ~= u or u >= 1 then
		return math.min(from, back), 0
	end
	u = math.max(u, 0)
	local gone = 1 - (1 - u) * (1 - u)
	return from + (math.min(from, back) - from) * gone, math.min(1, 2 * (1 - u))
end

-- Side the torso has turned to at the end of the strike: 1 left, -1 right (the race follow-through goes on that way).
function MeleePoseDriver.swingSide(weaponType: string?, stepIndex: number?, variant: string?): number
	local data = animation(weaponType, stepIndex, variant)
	if data then
		for _, sample in ipairs(PoseSample.keyframes(data.keyframes, { "UpperTorso" }, data.markers.TrailOff)) do
			return if sample.ry < 0 then -1 else 1
		end
	end
	return 1
end

-- Race sweep of the weapon arm: only the plain clips of the one-handed sword, spear, hammer and dagger are scaled (not the
-- two-handed ones, the staff, the directional sword, a shield, library or race clip). Not the axe: its tuned strike sits at
-- the limits of the offline gates on both sides (lowest point 0.057 above the ground, handle roll 45.6 deg per frame).
MeleePoseDriver.SWEEP_PART = "RightUpperArm"
MeleePoseDriver.SWEEP_BOUNDS = { 0.85, 1.15 }
local SWEEP_TYPES = { sword = true, spear = true, hammer = true, dagger = true }

-- Scale of the rotation of the weapon arm's keys around the neutral pose for a race: its combat.swingAmplitudeMult clamped
-- to SWEEP_BOUNDS; exactly 1 for Human, unknown races, a variant clip and every other weapon type. Pure.
function MeleePoseDriver.sweep(raceId: any, weaponType: string?, variant: string?): number
	if variant ~= nil or type(weaponType) ~= "string" or SWEEP_TYPES[weaponType] ~= true then
		return 1
	end
	local scale = RaceMotion.getProfile(raceId).combat.swingAmplitudeMult
	return math.clamp(
		PoseSample.finite(scale),
		MeleePoseDriver.SWEEP_BOUNDS[1],
		MeleePoseDriver.SWEEP_BOUNDS[2]
	)
end

local function scaledPose(pose: Pose, scale: number): Pose
	return {
		rx = pose.rx * scale,
		ry = pose.ry * scale,
		rz = pose.rz * scale,
		x = pose.x,
		y = pose.y,
		z = pose.z,
	}
end

-- Samples every part of one swing at `elapsed` seconds after its start. Sorted by part name; empty list
-- for a weapon/step without pose data. sweep (default 1 = the tuned clip): scale of the RightUpperArm key rotations (not
-- of a neutral end), see MeleePoseDriver.sweep.
function MeleePoseDriver.evaluate(
	weaponType: string?,
	stepIndex: number?,
	elapsed: number,
	variant: string?,
	sweep: number?
): { Sample }
	local data = animation(weaponType, stepIndex, variant)
	if not data then
		return {}
	end
	local samples = PoseSample.keyframes(data.keyframes, MeleePoseData.partsUsed(data), elapsed)
	if sweep ~= nil and sweep ~= 1 and sweep == sweep then
		for index, sample in ipairs(samples) do
			if sample.part == MeleePoseDriver.SWEEP_PART then
				local from = if sample.fromNeutral then sample.from else scaledPose(sample.from, sweep)
				local to = if sample.toNeutral then sample.to else scaledPose(sample.to, sweep)
				local scaled = PoseSample.make(sample.part, from, to, sample.alpha)
				scaled.fromNeutral, scaled.toNeutral = sample.fromNeutral, sample.toNeutral
				samples[index] = scaled
			end
		end
	end
	return samples
end

return MeleePoseDriver
