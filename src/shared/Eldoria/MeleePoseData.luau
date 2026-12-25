--!strict
-- R15 melee swing animations as pure pose DATA (no Roblox services). Client presentation only.
--
-- TWO CONSUMERS: (1) at runtime the client samples this data through MeleePoseDriver.luau and writes the
-- joint Transforms itself (procedural swing, no upload needed; MeleeAnimations marks those steps
-- `procedural = true`). (2) The Studio-only builder tools/studio/melee-pose-builder.luau turns the same data
-- into KeyframeSequence instances; the USER may save/publish them under the game's account in the Animation
-- Editor and paste the ids into MeleeAnimations.luau (an authored id wins over the procedural swing; see
-- docs/MELEE-ANIMATION.md). MeleeAnimations.luau stays the single authority for hitDelay/duration;
-- validate() checks this data against it. STATUS: tuned in scratch places with screenshots (contact sheets,
-- top/side views) and forward-kinematics blade-direction targets; the driver ran in Studio (2026-12-20/21,
-- see docs/MELEE-ANIMATION.md). Still placeholder poses on a procedural tool, no real mouse.
-- GRIP CAVEAT: the hand keys were re-tuned in ONE Studio round WITH the -50 deg Tool.Grip (blade pitch at
-- contact +6/+6 sword_1/2, -35 sword_3 (lowered to -15 since, see SWORD_3 RETUNE) and axe_1, 0 axe_2). NOT
-- iterated: sword_2 and axe_2 windups, torso keys, left-arm placement beyond the axe check. The stills are single
-- instants; swing speed was never reviewed visually.
-- GRIP -70 COMPENSATION (Studio at f6ef170/625d086, OLD sword_3 keys: sword contact elevations within 1 deg of the
-- targets; axe elevations were not measured separately; the sword_3 kf3-kf5 retune: Studio at f0a91c9 -15.0 deg
-- at contact): the prototype grip moved to -70 deg
-- (WeaponGrips.luau). Every non-neutral RightHand key was rewritten as oldKey * Rx(-20 deg), re-decomposed to
-- YXZ (2 decimals), so the blade direction of each key equals the tuned -50 deg one (tests/shared/
-- WeaponGripCases.luau, frozen baseline). Exception axe_1 wind-up: plain composition bent the wrist ~96 deg,
-- so the elbow went 50 -> 30 and the hand to Rx(20) * oldKey * Rx(-20) (same blade direction, wrist ~76 deg).
-- Neutral first/last keys stay zero, so the ready hold raises the blade 20 deg.
-- EDGE TWIST (Studio at f6ef170/625d086: idle -Y edge 19 deg off forward; edge-vs-velocity at contact sword_1 9.1,
-- sword_3 13.2 on its OLD kf3-kf5 keys, sword_2 71 before its twist): the prototype sword edge is now Handle Y
-- (Handle -Y faces forward at idle). The four sword_1 hand keys were rewritten as key * Rx(-20) * Rz(-90) * Rx(20) (YXZ,
-- 2 decimals), so the forward edge (-Y) lies where the old Handle X edge was (it led the tip velocity at
-- contact, 8.2 deg in Studio) and the blade direction is unchanged. sword_3 is not twisted (its -Y edge already
-- leads; retuned keys: Studio at f0a91c9 3.9 deg). sword_2: all four hand keys twisted with s = +1 (key * Rx(-20) * Rz(+90) * Rx(20)) AND its first
-- segment (neutral -> wind-up, 0.06 s) is Linear instead of CubicV2 Out: with CubicV2 the twisted wind-up trips
-- the 60 deg per-frame pop guard (74.3; Linear 27.5). The twist cancels the untwisted wind-up roll; offline model:
-- edge-vs-velocity at contact 71.7 -> 20.1, handle roll <= 43.8 deg/frame over the whole step (recovery ~29).
-- Studio at f0a91c9: edge-vs-velocity at contact 18.3, handle roll 41.8 deg/frame (docs/MELEE-ANIMATION.md).
-- AXE_1 RETUNE (offline FK, then Studio at 625d086: head 0.73/0.78/0.74 above terrain, no penetration, handle to
-- right thigh 0.61/0.49/0.44): contact hand rx -49.9 -> -42.9 -> -27.9; overshoot elbow
-- 10 -> 30 and hand rx -23.92 -> -36.92 -> -21.92; settle hand rx -38.91 -> -19.91 (second retune after the Studio
-- run at f6ef170: head 0.17/0.19/0.02 above terrain); offline head >= 0.77 above the recalibrated ground.
-- Axe right-arm keys: verified once in Studio (frozen frames, 625d086); real-time feel not reviewed. The axe
-- left-arm keys changed since (one-handed axe, sword balance keys): Studio at f0a91c9: left arm never nearer than 2.4 to the axe head.
-- SWORD_3 RETUNE (owner decision: contact elevation -35 -> about -15; with the hand 1.83 above the ground and a 4.4
-- reach, -35 cannot be reached without the blade entering the terrain). Studio at f6ef170, OLD keys: tip 0.66 below
-- the terrain at contact, overshoot blade clipped the right thigh at t = 0.21. kf3-kf5: RightUpperArm rx 75/55/60 ->
-- 80/75/75 plus rz 20 (abducted: keeps the pommel off the UpperTorso), RightHand rx -69.86/-34.91/-46.9 ->
-- -57.2/-29.91/-41.9 and rz 9.36/5.89/6.53 -> -15 (turns the chop back toward the centre). Studio at f0a91c9:
-- contact -15.0 deg, lowest blade point 0.97 above terrain, no thigh clip at t = 0.21 (0.69 at overshoot).
-- Details and limits: docs/MELEE-ANIMATION.md, Held-weapon grip.
-- SWORD CUTS (POSE_REV 2): sword_1..3 are new keys. The sword parts of the notes above describe the OLD keys, which
-- were flat slashes and an overhead step that rose again after the contact; they live on only as frozen literals in
-- tests/shared/WeaponGripCases.luau (calibration). The new keys come from an offline solver (not in the repository) on
-- the same offline R15 model: sword_1 cuts from the upper right to the lower left, sword_2 from the upper left to the
-- lower right, sword_3 from behind the head down the front. Forward edge (-Y) leads. Times, markers, neutral ends and
-- the Left* balance keys are unchanged. LowerTorso is skipped while walking: the cuts hold with and without it.
-- NOT verified in Studio. Changing one torso or right-arm key alone breaks the cut: see the sword cut cases there.
--
-- CONVENTIONS (one fixed set, the builder and the driver rely on them)
-- - Keys are R15 PART names (see PARENT). A pose is the joint-local Transform of the joint that drives that
--   part (AnimationConstraint on current R15 players, Motor6D on older rigs; Part1/Attachment1 == part),
--   relative to the REST pose (all zero = rest; NOT relative to the toolnone hold). Builder: Pose.CFrame = CFrame.new(x, y, z) * CFrame.fromEulerAnglesYXZ(rad(rx),
--   rad(ry), rad(rz)). So rotation order is YXZ: rz is applied first, then rx, then ry (ry = azimuth
--   about the vertical axis, rx = elevation, rz = side tilt). Angles in DEGREES, offsets in STUDS.
-- - Character frame: -Z forward, +X right, +Y up. Assumes the default R15 joint C0/C1 rotations are
--   identity (the builder's probe() checks this in Studio). Signs that follow:
--   arms/legs  rx > 0 swings the limb FORWARD/up (rx 90 = right arm held straight forward, 180 = overhead)
--              ry > 0 turns a raised arm toward the character's LEFT, ry < 0 toward the RIGHT
--              rz > 0 moves the RIGHT arm outward (abduct) and the LEFT arm inward
--   lower arm  rx > 0 bends the elbow; lower leg rx < 0 bends the knee
--   hand       (statement below measured with the old -50 deg grip; the blade tilt from the hand's vertical is
--              Grip pitch + 90, see WeaponGrips.luau) rx > 0 raises the tip (arm horizontal),
--              rx < 0 drops it (verified in Studio: the first data had the opposite sign and pointed the blade
--              at the ground at contact); rz swings the tip sideways; ry only rolls the blade
--   torso/head ry > 0 twists to the LEFT, rx < 0 leans FORWARD; LowerTorso z < 0 lunges forward, y < 0 dips
-- - Keyframe `easing`/`direction` are Enum.PoseEasingStyle / Enum.PoseEasingDirection names and describe
--   the motion LEAVING that keyframe toward the next one (Roblox semantics). Only Linear and CubicV2 are
--   allowed (validate() rejects the rest): the procedural driver implements exactly these two; Elastic,
--   Bounce, Constant and the legacy Cubic are unsupported. A keyframe without a part keeps that part
--   interpolating between its neighbours (engine rule).
-- - `neutral = true` keyframes are expanded at load time to NEUTRAL for every part the animation uses.
--   First and last keyframe are neutral so combo steps and the toolnone hold blend without pops.
-- - markers: TrailOn (start of the strike), Hit (contact, == hitDelay), TrailOff (end of the
--   follow-through, strictly after Hit), End (== the last keyframe time). Each marker time must also be a
--   keyframe time; the first keyframe is at time 0.
--
-- HOW TO TUNE
-- 1. Change numbers below (degrees/studs; omitted fields are 0). Keep the Hit keyframe time equal to the
--    step's hitDelay in MeleeAnimations.luau, last keyframe <= duration and < 0.6.
-- 2. `lune run tests/run.luau` (validate() runs against the real MeleeAnimations config).
-- 3. In Studio: run the builder, preview on an R15 rig, compare screenshots; repeat. Then the user
--    re-publishes and updates the ids. sample() below is LINEAR and only for tests/diagnostics: what
--    plays (engine track or MeleePoseDriver) uses the keyframe easing.

export type Pose = { rx: number?, ry: number?, rz: number?, x: number?, y: number?, z: number? }
export type Keyframe = {
	time: number,
	easing: string?, -- Enum.PoseEasingStyle name, default "Linear"
	direction: string?, -- Enum.PoseEasingDirection name, default "In"
	neutral: boolean?,
	poses: { [string]: Pose }?,
}
export type Markers = { TrailOn: number, Hit: number, TrailOff: number, End: number }
export type Animation = {
	name: string,
	description: string,
	markers: Markers,
	keyframes: { Keyframe },
}

local MeleePoseData = {}

MeleePoseData.EULER_ORDER = "YXZ" -- CFrame.fromEulerAnglesYXZ(rx, ry, rz)
MeleePoseData.MAX_LENGTH = 0.6 -- server weapon cooldown; a track must end before it
MeleePoseData.MARKER_ORDER = { "TrailOn", "Hit", "TrailOff", "End" }
-- Supported Enum.PoseEasingStyle names (MeleePoseDriver implements exactly these).
MeleePoseData.EASING_STYLES = { "Linear", "CubicV2" }
MeleePoseData.EASING_DIRECTIONS = { "In", "Out", "InOut" }
MeleePoseData.POSE_FIELDS = { "rx", "ry", "rz", "x", "y", "z" }
-- Bump with every edit of the sword/axe/hammer/dagger/spear/staff pose data (pinned with a checksum in
-- tests/shared/MeleePathReportCases.luau); the client logs it so a stale place is recognisable.
MeleePoseData.POSE_REV = 3

-- R15 part -> parent part in the Pose tree (HumanoidRootPart is the root). Also the allowed key set.
MeleePoseData.PARENT = {
	HumanoidRootPart = "",
	LowerTorso = "HumanoidRootPart",
	UpperTorso = "LowerTorso",
	Head = "UpperTorso",
	RightUpperArm = "UpperTorso",
	RightLowerArm = "RightUpperArm",
	RightHand = "RightLowerArm",
	LeftUpperArm = "UpperTorso",
	LeftLowerArm = "LeftUpperArm",
	LeftHand = "LeftLowerArm",
	RightUpperLeg = "LowerTorso",
	RightLowerLeg = "RightUpperLeg",
	RightFoot = "RightLowerLeg",
	LeftUpperLeg = "LowerTorso",
	LeftLowerLeg = "LeftUpperLeg",
	LeftFoot = "LeftLowerLeg",
} :: { [string]: string }

-- Ready pose shared by the first and last keyframe of every swing: the toolnone hold as measured on the real
-- character in Studio (RightUpperArm rx 79.2, RightLowerArm rx 12.8, constant). Parts not listed are rest.
-- LEGS ARE NOT KEYED on purpose: the idle stance (knees bent, hips 18-26 deg) and the run cycle keep playing,
-- so swings neither pop the legs at the start nor freeze them while walking (checked with a run clip).
MeleePoseData.NEUTRAL = {
	RightUpperArm = { rx = 79 },
	RightLowerArm = { rx = 13 },
} :: { [string]: Pose }

local function neutral(time: number, easing: string, direction: string): Keyframe
	return { time = time, easing = easing, direction = direction, neutral = true }
end

-- ---------------------------------------------------------------- sword

-- Step 1, diagonal cut from the upper right to the lower left. hitDelay 0.12, duration 0.5. See SWORD CUTS above.
local sword1: Animation = {
	name = "sword_1",
	description = "diagonal cut upper right to lower left",
	markers = { TrailOn = 0.07, Hit = 0.12, TrailOff = 0.25, End = 0.44 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: torso turns right, hand beside the head, blade up and tilted back on the right
			time = 0.07,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 4.2, ry = -8.9, y = -0.003, z = -0.127 },
				UpperTorso = { rx = -8.3, ry = -32.8 },
				Head = { rx = 2, ry = 31 },
				RightUpperArm = { rx = 97.9, ry = 2, rz = -15.4 },
				RightLowerArm = { rx = 48.4 },
				RightHand = { rx = -15.8, ry = -16, rz = 9.7 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: the blade falls through the front on its way to the lower left, torso unwinds left, lunge
			time = 0.12,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -1, ry = 8, y = -0.002, z = -0.182 },
				UpperTorso = { rx = -5, ry = 13.7 },
				Head = { rx = 3, ry = -16 },
				RightUpperArm = { rx = 73.3, ry = 4.7, rz = 20.9 },
				RightLowerArm = { rx = 13.6 },
				RightHand = { rx = -44.3, ry = -2.6, rz = -26.7 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- follow-through: the cut runs on down to the left
			time = 0.17,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -2.4, ry = 9.5, z = -0.181 },
				UpperTorso = { rx = -4.4, ry = 19.2 },
				Head = { rx = 3, ry = -22 },
				RightUpperArm = { rx = 60.3, ry = 14.3, rz = 21.1 },
				RightLowerArm = { rx = 6.9 },
				RightHand = { rx = -50.2, ry = 22.3, rz = -25.9 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle (end of follow-through): blade low on the left, tip 0.9 above the ground in the model
			time = 0.25,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -1.4, ry = 10.8, y = 0.002, z = -0.198 },
				UpperTorso = { rx = -0.9, ry = 25.5 },
				Head = { rx = 1, ry = -27 },
				RightUpperArm = { rx = 56.4, ry = 25.9, rz = 20.9 },
				RightLowerArm = { rx = 7 },
				RightHand = { rx = -51.5, ry = 42.5, rz = -25.7 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.44, "Linear", "In"),
	},
}

-- Step 2, reverse diagonal (backhand) cut from the upper left to the lower right. hitDelay 0.10, duration 0.5.
local sword2: Animation = {
	name = "sword_2",
	description = "reverse diagonal cut upper left to lower right",
	markers = { TrailOn = 0.06, Hit = 0.1, TrailOff = 0.23, End = 0.42 },
	keyframes = {
		neutral(0, "Linear", "In"),
		{ -- wind-up: torso turns left, hand in front of the left shoulder, blade up and tilted back
			time = 0.06,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 3.6, ry = 19.5, y = -0.021, z = -0.068 },
				UpperTorso = { rx = 1.6, ry = 41.2 },
				Head = { rx = -3, ry = -35 },
				RightUpperArm = { rx = 89.9, ry = 1.4, rz = 9.1 },
				RightLowerArm = { rx = 34 },
				RightHand = { rx = -19.2, ry = 22, rz = 24.3 },
				LeftUpperArm = { rx = 10, rz = -10 },
				LeftLowerArm = { rx = 30 },
			},
		},
		{ -- contact: the blade falls through the front on its way to the lower right, torso unwinds right, lunge
			time = 0.1,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -2, ry = -2.2, y = -0.021, z = -0.324 },
				UpperTorso = { rx = -5.5, ry = -25.8 },
				Head = { rx = 4, ry = 21 },
				RightUpperArm = { rx = 74.7, ry = -2.2, rz = 2.5 },
				RightLowerArm = { rx = 23.8 },
				RightHand = { rx = -49.2, ry = 55.9, rz = -13.9 },
				LeftUpperArm = { rx = 25, rz = -30 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- follow-through: the cut runs on down to the right
			time = 0.15,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -2.6, ry = -3.6, y = -0.021, z = -0.323 },
				UpperTorso = { rx = -7.8, ry = -30.5 },
				Head = { rx = 5, ry = 26 },
				RightUpperArm = { rx = 66.1, ry = -10.3, rz = 7.3 },
				RightLowerArm = { rx = 15.2 },
				RightHand = { rx = -59.3, ry = 59.5, rz = -14 },
				LeftUpperArm = { rx = 30, rz = -35 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle: blade low on the right
			time = 0.23,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -2.8, ry = -5, y = -0.022, z = -0.325 },
				UpperTorso = { rx = -7.4, ry = -34 },
				Head = { rx = 5, ry = 29 },
				RightUpperArm = { rx = 64.8, ry = -16.9, rz = 11.1 },
				RightLowerArm = { rx = 13.1 },
				RightHand = { rx = -65.5, ry = 60.2, rz = -13.3 },
				LeftUpperArm = { rx = 25, rz = -25 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.42, "Linear", "In"),
	},
}

-- Step 3, overhead chop through the front. hitDelay 0.15, duration 0.55.
local sword3: Animation = {
	name = "sword_3",
	description = "overhead chop",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: sword raised over the shoulder, blade past vertical behind the head, body leans back
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -0.7, ry = 3.4, y = 0.014, z = -0.05 },
				UpperTorso = { rx = 14, ry = 12.5 },
				Head = { rx = -7, ry = -12 },
				RightUpperArm = { rx = 162.9, ry = -19, rz = 19.1 },
				RightLowerArm = { rx = 6.9 },
				RightHand = { rx = -21.3, ry = 10.2, rz = -17.3 },
				LeftUpperArm = { rx = 80, ry = 15 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: the blade is still falling (12 deg above horizontal), torso folds forward, lunge
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -5.6, ry = 5.2, y = -0.054, z = -0.233 },
				UpperTorso = { rx = -28, ry = 15.9 },
				Head = { rx = 16, ry = -16 },
				RightUpperArm = { rx = 102.8, ry = 10, rz = 16.5 },
				RightLowerArm = { rx = 14.6 },
				RightHand = { rx = -51.3, ry = -4.9, rz = 5.1 },
				LeftUpperArm = { rx = 60, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- follow-through: the blade ends below horizontal; deeper would put the tip into the ground
			time = 0.21,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -1.1, ry = 4.8, y = -0.066, z = -0.288 },
				UpperTorso = { rx = -27.4, ry = 14.7 },
				Head = { rx = 14, ry = -15 },
				RightUpperArm = { rx = 90.5, ry = -0.3, rz = 12.8 },
				RightLowerArm = { rx = 6 },
				RightHand = { rx = -64.7, ry = 25, rz = -1.7 },
				LeftUpperArm = { rx = 45, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- settle: blade 17 deg below horizontal, no rise after the contact
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -0.6, ry = 5.5, y = -0.062, z = -0.323 },
				UpperTorso = { rx = -28, ry = 21.2 },
				Head = { rx = 14, ry = -20 },
				RightUpperArm = { rx = 91.2, ry = 4.7, rz = 16.4 },
				RightLowerArm = { rx = 6.5 },
				RightHand = { rx = -66.9, ry = 21.8, rz = 3.4 },
				LeftUpperArm = { rx = 45, ry = 15 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.52, "Linear", "In"),
	},
}

-- ---------------------------------------------------------------- axe

-- Step 1, one-handed overhead chop (heavier than the sword finisher). hitDelay 0.15, duration 0.55.
-- ONE-HANDED AXE (owner decision): the left hand cannot reach the shortened handle, the offline model has no
-- calibrated left-arm chain and there is no runtime IK, so axe_1 / axe_2 use the sword balance keys (literal
-- copies of sword_3 / sword_1 Left* keys at the time of copy). Studio at f0a91c9: left arm never nearer than 2.4 to the axe head.
local axe1: Animation = {
	name = "axe_1",
	description = "overhead chop",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: axe arm high behind the head, axe up and back, torso arched back, left arm for balance
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -8, y = 0.015 },
				UpperTorso = { rx = 15, ry = -15 },
				Head = { rx = -10, ry = 10 },
				RightUpperArm = { rx = 160, ry = -15, rz = 10 },
				RightLowerArm = { rx = 30 },
				RightHand = { rx = -73.88, ry = -21.9, rz = 29.96 },
				LeftUpperArm = { rx = 80, ry = 15 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: chop forward and down (about 13 deg below horizontal, retuned twice), full forward fold
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -10, y = -0.09, z = -0.35 },
				UpperTorso = { rx = -30, ry = 3 },
				Head = { rx = 14 },
				RightUpperArm = { rx = 65, ry = 3 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -27.9, ry = -2.65, rz = 6.73 },
				LeftUpperArm = { rx = 60, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: body folds further, head stays above the ground (retuned twice, see header)
			time = 0.2,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -12, y = -0.102, z = -0.38 },
				UpperTorso = { rx = -34, ry = 3 },
				Head = { rx = 16 },
				RightUpperArm = { rx = 50, ry = 3 },
				RightLowerArm = { rx = 30 },
				RightHand = { rx = -21.92, ry = -1.87, rz = 5.46 },
				LeftUpperArm = { rx = 45, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- settle (hand retuned: head was 0.02 above terrain in Studio at f6ef170)
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -10, y = -0.084, z = -0.32 },
				UpperTorso = { rx = -30, ry = 3 },
				Head = { rx = 14 },
				RightUpperArm = { rx = 55, ry = 3 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -19.91, ry = -2.2, rz = 6.08 },
				LeftUpperArm = { rx = 45, ry = 15 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.52, "Linear", "In"),
	},
}

-- Step 2, side chop right -> left, low and heavy. hitDelay 0.15, duration 0.55.
local axe2: Animation = {
	name = "axe_2",
	description = "side chop right to left",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: torso wound far right, axe pulled out right and back at shoulder height
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -15, y = -0.015 },
				UpperTorso = { rx = 5, ry = -50 },
				Head = { ry = 40 },
				RightUpperArm = { rx = 80, ry = -70 },
				RightLowerArm = { rx = 60 },
				RightHand = { rx = -64.51, ry = 7.93, rz = -16.58 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: flat arc across the front, hips and torso unwind
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 12, y = -0.06, z = -0.3 },
				UpperTorso = { rx = -10, ry = 22 },
				Head = { ry = -14 },
				RightUpperArm = { rx = 80 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -60.96, ry = -0.51, rz = 23.34 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot
			time = 0.2,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 20, y = -0.066, z = -0.34 },
				UpperTorso = { rx = -12, ry = 42 },
				Head = { ry = -30 },
				RightUpperArm = { rx = 78, ry = 20 },
				RightLowerArm = { rx = 15 },
				RightHand = { rx = -59.21, ry = -13.21, rz = 30.28 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 16, y = -0.048, z = -0.26 },
				UpperTorso = { rx = -8, ry = 35 },
				Head = { ry = -24 },
				RightUpperArm = { rx = 75, ry = 15 },
				RightLowerArm = { rx = 20 },
				RightHand = { rx = -56.89, ry = 6.87, rz = 7.32 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.52, "Linear", "In"),
	},
}

-- ---------------------------------------------------------------- hammer
-- Warhammer / mace (dwarven, heavy crushing), presentation only. hitDelay stays 0.15 (send authority), so the
-- weight comes from a deeper wind-up (torso counter-rotation larger than the axe), a held impact pose
-- (contact -> impact hold barely moves) and a long slow recovery (TrailOff 0.30 -> End 0.58, CubicV2 InOut).
-- One-handed like the axe: the left arm only keys balance poses (no IK). Legs are not keyed. Tuned OFFLINE only
-- (forward kinematics with ASSUMED head geometry, tests/shared/WeaponGripCases.luau); not seen in Studio.

-- Step 1, overhead smash. hitDelay 0.15, duration 0.58.
local hammer1: Animation = {
	name = "hammer_1",
	description = "overhead smash",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.58 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: hammer high behind the head, torso arched back and wound right (deeper than axe_1)
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -10, y = 0.02 },
				UpperTorso = { rx = 20, ry = -25 },
				Head = { rx = -12, ry = 16 },
				RightUpperArm = { rx = 165, ry = -15, rz = 10 },
				RightLowerArm = { rx = 30 },
				RightHand = { rx = -73.88, ry = -21.9, rz = 29.96 },
				LeftUpperArm = { rx = 85, ry = 15 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: smash forward and down, full forward fold
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -6, y = -0.08, z = -0.34 },
				UpperTorso = { rx = -18, ry = 4 },
				Head = { rx = 14 },
				RightUpperArm = { rx = 82, ry = 3 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -60, ry = -2.65, rz = 6.73 },
				LeftUpperArm = { rx = 50, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- impact hold: the head stays down, the body sinks a little further
			time = 0.22,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -7, y = -0.09, z = -0.36 },
				UpperTorso = { rx = -20, ry = 4 },
				Head = { rx = 15 },
				RightUpperArm = { rx = 80, ry = 3 },
				RightLowerArm = { rx = 12 },
				RightHand = { rx = -60, ry = -2.65, rz = 6.73 },
				LeftUpperArm = { rx = 45, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- settle: start of the slow lift out of the fold
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -8, y = -0.07, z = -0.3 },
				UpperTorso = { rx = -24, ry = 3 },
				Head = { rx = 12 },
				RightUpperArm = { rx = 62, ry = 3 },
				RightLowerArm = { rx = 18 },
				RightHand = { rx = -30, ry = -2.2, rz = 6.08 },
				LeftUpperArm = { rx = 45, ry = 15 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.58, "Linear", "In"),
	},
}

-- Step 2, sideways horizontal swing right -> left. hitDelay 0.15, duration 0.58.
local hammer2: Animation = {
	name = "hammer_2",
	description = "sideways swing right to left",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.58 },
	keyframes = {
		neutral(0, "Linear", "In"), -- Linear into the deep wind-up: CubicV2 Out rolled the handle 53 deg/frame (model)
		{ -- wind-up: torso wound far right (deeper than axe_2), hammer pulled out right and back
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -20, y = -0.02 },
				UpperTorso = { rx = 6, ry = -60 },
				Head = { ry = 48 },
				RightUpperArm = { rx = 80, ry = -75 },
				RightLowerArm = { rx = 60 },
				RightHand = { rx = -64.51, ry = 7.93, rz = -16.58 },
				LeftUpperArm = { rx = 45, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: flat arc across the front, hips and torso unwind
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 10, y = -0.07, z = -0.32 },
				UpperTorso = { rx = -10, ry = 18 },
				Head = { ry = -16 },
				RightUpperArm = { rx = 80 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -60.96, ry = -0.51, rz = 23.34 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- impact hold: the swing carries on only a little
			time = 0.22,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 13, y = -0.075, z = -0.34 },
				UpperTorso = { rx = -11, ry = 24 },
				Head = { ry = -26 },
				RightUpperArm = { rx = 79, ry = 4 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -60.5, ry = -3, rz = 25 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle: start of the slow recovery
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 16, y = -0.055, z = -0.28 },
				UpperTorso = { rx = -8, ry = 34 },
				Head = { ry = -24 },
				RightUpperArm = { rx = 75, ry = 14 },
				RightLowerArm = { rx = 20 },
				RightHand = { rx = -56.89, ry = 6.87, rz = 7.32 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.58, "Linear", "In"),
	},
}

-- ---------------------------------------------------------------- spear (SPEAR BLOCK: presentation data only)
-- Assumed visual geometry (NO spear item/model exists yet; see WeaponGrips.byType.spear and docs/MELEE-ANIMATION.md,
-- Spear): shaft + head 4.8 studs long along the Handle Z axis (half length 2.4, tip at part-local -Z), grip
-- gripPosZ 2.0, so the butt trails 0.4 behind the right fist and the fist-to-tip reach is 4.4 (sword 4.4). Grip
-- pitch -20: with the neutral hold (arm 79 + forearm 13) the shaft points 22 deg above horizontal; the thrust keys
-- level it to 3-10 deg at contact. Legs are not keyed (the step forward is LowerTorso z), the left hand is off the
-- shaft (balance keys, like the one-handed axe). Numbers tuned ONLY with the offline FK model of
-- tests/shared/WeaponGripCases.luau (spear block): no Studio measurement exists.
-- Step 1, straight thrust at chest height with a step forward. hitDelay 0.13, duration 0.5.
local spear1: Animation = {
	name = "spear_1",
	description = "straight thrust at chest height",
	markers = { TrailOn = 0.08, Hit = 0.13, TrailOff = 0.28, End = 0.46 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: elbow folded, fist drawn back beside the ribs, shaft cocked up
			time = 0.08,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -4, y = -0.015, z = 0.04 },
				UpperTorso = { rx = 3, ry = -10 },
				Head = { ry = 8 },
				RightUpperArm = { rx = 48, ry = 14 },
				RightLowerArm = { rx = 68 },
				RightHand = { rx = -30 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: arm fully extended, shaft about 6 deg above horizontal, lunge forward
			time = 0.13,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { y = -0.03, z = -0.4 },
				UpperTorso = { rx = -6 },
				Head = { ry = -1 },
				RightUpperArm = { rx = 88, ry = 3 },
				RightLowerArm = { rx = 4 },
				RightHand = { rx = -10 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: full reach
			time = 0.18,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 1, y = -0.035, z = -0.45 },
				UpperTorso = { rx = -8, ry = 2 },
				Head = { ry = -2 },
				RightUpperArm = { rx = 90, ry = 3 },
				RightLowerArm = { rx = 3 },
				RightHand = { rx = -12 },
				LeftUpperArm = { rx = 15, rz = -38 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle: pull back
			time = 0.28,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 1, y = -0.02, z = -0.2 },
				UpperTorso = { rx = -3, ry = 1 },
				Head = { ry = -1 },
				RightUpperArm = { rx = 84, ry = 2 },
				RightLowerArm = { rx = 9 },
				RightHand = { rx = -5 },
				LeftUpperArm = { rx = 25, rz = -25 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.46, "Linear", "In"),
	},
}

-- Step 2, quicker jab with a shorter draw. hitDelay 0.10, duration 0.42.
local spear2: Animation = {
	name = "spear_2",
	description = "quick short jab",
	markers = { TrailOn = 0.06, Hit = 0.10, TrailOff = 0.23, End = 0.36 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- short draw
			time = 0.06,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -2, y = -0.01, z = 0.02 },
				UpperTorso = { rx = 2, ry = -6 },
				Head = { ry = 5 },
				RightUpperArm = { rx = 62, ry = 8 },
				RightLowerArm = { rx = 50 },
				RightHand = { rx = -20 },
				LeftUpperArm = { rx = 35, ry = 25 },
				LeftLowerArm = { rx = 35 },
			},
		},
		{ -- contact
			time = 0.10,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { y = -0.025, z = -0.3 },
				UpperTorso = { rx = -4 },
				Head = { ry = -1 },
				RightUpperArm = { rx = 90, ry = 3 },
				RightLowerArm = { rx = 3 },
				RightHand = { rx = -9 },
				LeftUpperArm = { rx = 20, rz = -30 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot
			time = 0.15,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 1, y = -0.03, z = -0.34 },
				UpperTorso = { rx = -5, ry = 1 },
				Head = { ry = -1 },
				RightUpperArm = { rx = 92, ry = 3 },
				RightLowerArm = { rx = 2 },
				RightHand = { rx = -10 },
				LeftUpperArm = { rx = 18, rz = -32 },
				LeftLowerArm = { rx = 22 },
			},
		},
		{ -- settle
			time = 0.23,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 1, y = -0.015, z = -0.15 },
				UpperTorso = { rx = -2, ry = 1 },
				Head = { ry = -1 },
				RightUpperArm = { rx = 84, ry = 2 },
				RightLowerArm = { rx = 9 },
				RightHand = { rx = -4 },
				LeftUpperArm = { rx = 25, rz = -20 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.36, "Linear", "In"),
	},
}

-- Step 3, horizontal sweep right -> left at chest height (the shaft turns about the vertical axis, so it hardly
-- rolls about its own axis). hitDelay 0.15, duration 0.55.
local spear3: Animation = {
	name = "spear_3",
	description = "horizontal sweep right to left",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.32, End = 0.52 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: torso turned right, shaft out to the right
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -8, y = -0.015 },
				UpperTorso = { rx = 3, ry = -16 },
				Head = { ry = 20 },
				RightUpperArm = { rx = 84, ry = -14 },
				RightLowerArm = { rx = 30 },
				RightHand = { rx = -22 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: the shaft crosses the front about 12 deg left of forward
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 4, y = -0.04, z = -0.3 },
				UpperTorso = { rx = -6, ry = 6 },
				Head = { ry = -10 },
				RightUpperArm = { rx = 86, ry = 2 },
				RightLowerArm = { rx = 6 },
				RightHand = { rx = -10 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: shaft sweeps on to the left
			time = 0.21,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 8, y = -0.045, z = -0.34 },
				UpperTorso = { rx = -8, ry = 16 },
				Head = { ry = -20 },
				RightUpperArm = { rx = 84, ry = 12 },
				RightLowerArm = { rx = 12 },
				RightHand = { rx = -12 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.32,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 10, y = -0.03, z = -0.2 },
				UpperTorso = { rx = -4, ry = 12 },
				Head = { ry = -14 },
				RightUpperArm = { rx = 82, ry = 8 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -8 },
				LeftUpperArm = { rx = 22, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.52, "Linear", "In"),
	},
}

-- ---------------------------------------------------------------- dagger

-- Short quick steps, low crouching stance (UpperTorso rx -10..-20, LowerTorso y >= -0.10 and z >= -0.40; legs
-- stay at rest). Right-arm hand keys carry rx only (no ry/rz), so the blade does not roll. Left arm = sword
-- balance keys (literal copies). Offline-FK only, see docs/MELEE-ANIMATION.md, Dagger.

-- Step 1, forward stab. hitDelay 0.10, duration 0.40.
local dagger1: Animation = {
	name = "dagger_1",
	description = "forward stab",
	markers = { TrailOn = 0.06, Hit = 0.1, TrailOff = 0.22, End = 0.4 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: elbow drawn back, blade cocked slightly above horizontal
			time = 0.06,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -6, y = -0.05 },
				UpperTorso = { rx = -10, ry = -12 },
				Head = { ry = 10 },
				RightUpperArm = { rx = 35 },
				RightLowerArm = { rx = 60 },
				RightHand = { rx = -70 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: arm thrust forward, blade level in the arm frame, torso folded 14 deg
			time = 0.1,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 4, y = -0.08, z = -0.3 },
				UpperTorso = { rx = -14, ry = 5 },
				Head = { rx = 8 },
				RightUpperArm = { rx = 70 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -60 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: full extension
			time = 0.14,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 5, y = -0.09, z = -0.38 },
				UpperTorso = { rx = -16, ry = 6 },
				Head = { rx = 10 },
				RightUpperArm = { rx = 78 },
				RightLowerArm = { rx = 5 },
				RightHand = { rx = -55 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle (end of follow-through)
			time = 0.22,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 3, y = -0.06, z = -0.2 },
				UpperTorso = { rx = -10, ry = 3 },
				Head = { rx = 6 },
				RightUpperArm = { rx = 60 },
				RightLowerArm = { rx = 25 },
				RightHand = { rx = -45 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.4, "Linear", "In"),
	},
}

-- Step 2, short diagonal slash right -> left. hitDelay 0.10, duration 0.40.
local dagger2: Animation = {
	name = "dagger_2",
	description = "short diagonal slash",
	markers = { TrailOn = 0.06, Hit = 0.1, TrailOff = 0.22, End = 0.4 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: torso turns right, dagger high on the right
			time = 0.06,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -8, y = -0.04 },
				UpperTorso = { rx = -10, ry = -25 },
				Head = { ry = 18 },
				RightUpperArm = { rx = 100, ry = -25 },
				RightLowerArm = { rx = 60 },
				RightHand = { rx = -65 },
				LeftUpperArm = { rx = 10, rz = -10 },
				LeftLowerArm = { rx = 30 },
			},
		},
		{ -- contact: blade crosses the front about 17 deg left of forward, slightly up
			time = 0.1,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 4, y = -0.07, z = -0.2 },
				UpperTorso = { rx = -12, ry = 8 },
				Head = { ry = -8 },
				RightUpperArm = { rx = 80, ry = 5 },
				RightLowerArm = { rx = 20 },
				RightHand = { rx = -60 },
				LeftUpperArm = { rx = 25, rz = -30 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: blade sweeps on to the left
			time = 0.14,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 10, y = -0.08, z = -0.25 },
				UpperTorso = { rx = -14, ry = 14 },
				Head = { ry = -14 },
				RightUpperArm = { rx = 72, ry = 20 },
				RightLowerArm = { rx = 25 },
				RightHand = { rx = -55 },
				LeftUpperArm = { rx = 30, rz = -35 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.22,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 6, y = -0.05, z = -0.15 },
				UpperTorso = { rx = -10, ry = 10 },
				Head = { ry = -10 },
				RightUpperArm = { rx = 70, ry = 12 },
				RightLowerArm = { rx = 25 },
				RightHand = { rx = -40 },
				LeftUpperArm = { rx = 25, rz = -25 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.4, "Linear", "In"),
	},
}

-- Step 3, lunging stab (deepest crouch, longest reach). hitDelay 0.12, duration 0.45.
local dagger3: Animation = {
	name = "dagger_3",
	description = "lunging stab",
	markers = { TrailOn = 0.07, Hit = 0.12, TrailOff = 0.26, End = 0.45 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: weight back, dagger drawn to the hip
			time = 0.07,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -6, y = -0.04, z = 0.05 },
				UpperTorso = { rx = -10, ry = -12 },
				Head = { ry = 10 },
				RightUpperArm = { rx = 30 },
				RightLowerArm = { rx = 65 },
				RightHand = { rx = -70 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: full lunge, torso folded 20 deg
			time = 0.12,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 4, y = -0.1, z = -0.4 },
				UpperTorso = { rx = -20, ry = 4 },
				Head = { rx = 12 },
				RightUpperArm = { rx = 80 },
				RightLowerArm = { rx = 8 },
				RightHand = { rx = -55 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot
			time = 0.17,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 5, y = -0.1, z = -0.4 },
				UpperTorso = { rx = -20, ry = 5 },
				Head = { rx = 12 },
				RightUpperArm = { rx = 86 },
				RightLowerArm = { rx = 5 },
				RightHand = { rx = -50 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.26,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 3, y = -0.08, z = -0.3 },
				UpperTorso = { rx = -16, ry = 3 },
				Head = { rx = 8 },
				RightUpperArm = { rx = 70 },
				RightLowerArm = { rx = 20 },
				RightHand = { rx = -40 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.45, "Linear", "In"),
	},
}

-- ---------------------------------------------------------------- staff
-- Generic staff cast (weaponType "staff", docs/CASTING-ANIMATION.md), presentation only: raise, a short channel hold
-- that ends at TrailOn, then the release points the staff forward-up at the Hit marker. The send delay of 0.15 s
-- (hitDelay == Hit) was decided by the repo owner (relayed by the coordinating session). One-handed like the axe: the left arm only keys balance poses (no IK, no
-- claim of two-handed shaft contact). Legs are not keyed. The pose is generic per weaponType. Status: TUNED OFFLINE
-- together with WeaponGrips.byType.staff against the clearance and cast-intent asserts of the STAFF BLOCK in
-- tests/shared/WeaponGripCases.luau (prototype, the four staff models and generic lengths, model scale 1). OFFLINE FK
-- only, NOT Studio-verified.

-- Step 1, cast. hitDelay 0.15, duration 0.5.
local staff1: Animation = {
	name = "staff_cast",
	description = "raise, short channel, release forward",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.5 },
	keyframes = {
		neutral(0, "Linear", "In"),
		{ -- raise: staff head up, arm lifted and slightly abducted
			time = 0.04,
			easing = "Linear",
			poses = {
				LowerTorso = { y = 0.01 },
				UpperTorso = { rx = 4 },
				RightUpperArm = { rx = 85, rz = 10 },
				RightLowerArm = { rx = 13 },
				RightHand = { rx = 0 },
				LeftUpperArm = { rx = 60, ry = 20 },
				LeftLowerArm = { rx = 30 },
			},
		},
		{ -- channel hold (ends at TrailOn): staff up, body gathered back
			time = 0.09,
			easing = "CubicV2",
			direction = "In",
			poses = {
				LowerTorso = { y = 0.015, z = 0.04 },
				UpperTorso = { rx = 5 },
				RightUpperArm = { rx = 90, rz = 15 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -1 },
				LeftUpperArm = { rx = 70, ry = 20 },
				LeftLowerArm = { rx = 35 },
			},
		},
		{ -- release: arm thrown forward, staff head points forward-up, small lunge
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { y = -0.03, z = -0.3 },
				UpperTorso = { rx = -9, ry = 1 },
				Head = { rx = 6 },
				RightUpperArm = { rx = 70, rz = 37 },
				RightLowerArm = { rx = 16 },
				RightHand = { rx = -32 },
				LeftUpperArm = { rx = 40, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- settle (end of follow-through): the staff drops back toward the ready hold
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { y = -0.02, z = -0.15 },
				UpperTorso = { rx = -3 },
				Head = { rx = 3 },
				RightUpperArm = { rx = 90, ry = -6, rz = 6 },
				RightLowerArm = { rx = 15 },
				RightHand = { rx = -16 },
				LeftUpperArm = { rx = 45, ry = 15 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.5, "Linear", "In"),
	},
}

-- ---------------------------------------------------------------- two-handed variants (#184 T10)
-- axe2h, hammer2h, spear2h and sword2h: played for items with twoHanded (MeleeAnimations.typeFor), same step count,
-- hit timing and duration as the base type; the grip stays the one of the base type (WeaponGrips.byType).
-- LEFT HAND ON THE HAFT: there is no runtime IK, so the left arm is baked. The left fingers sit on the weapon axis at a
-- fixed distance from the right fist: 0.8 (axe2h, hammer2h) or 1.1 (spear2h) studs ahead of it, 0.5 behind it (sword2h);
-- this fits the prototype and the mesh haft of every two-handed row. With the left hand ahead the torso stays turned
-- about 45 deg to the right in the strike, otherwise the left arm cannot reach past the right fist.
-- GENERATED numbers (one-off offline solver, not committed): the keys between wind-up and settle are close together
-- and Linear, so the CFrame slerp of the single joints keeps the hand on the haft. Do NOT tune one track alone: a change
-- to the torso or the right arm moves the haft away from the left hand. The checks are in WeaponGripCases (two-handed
-- block). Offline model only, not seen in Studio; legs are not keyed.

type Tracks = { [string]: { [string]: { number } } }

-- Neutral start, one Linear key per entry of `times` (tracks[part][field][i] belongs to times[i]), neutral End. The last
-- baked key (TrailOff) eases out slowly. Every key lists every part.
local function baked(
	name: string,
	description: string,
	markers: Markers,
	times: { number },
	tracks: Tracks
): Animation
	local keyframes: { Keyframe } = { neutral(0, "Linear", "In") }
	for index, time in ipairs(times) do
		local poses: { [string]: Pose } = {}
		for part, fields in pairs(tracks) do
			local pose: Pose = {}
			for field, values in pairs(fields) do
				(pose :: any)[field] = values[index]
			end
			poses[part] = pose
		end
		local last = index == #times
		table.insert(keyframes, {
			time = time,
			easing = if last then "CubicV2" else "Linear",
			direction = if last then "InOut" else "In",
			poses = poses,
		})
	end
	table.insert(keyframes, neutral(markers.End, "Linear", "In"))
	return { name = name, description = description, markers = markers, keyframes = keyframes }
end

local axe2h1 = baked(
	"axe2h_1",
	"two-handed overhead chop",
	{ TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	{ 0.09, 0.105, 0.12, 0.135, 0.15, 0.175, 0.2, 0.2333, 0.2667, 0.3 },
	{
		LowerTorso = {
			rx = { 3.4, 0.1, -3.3, -6.7, -10, -10, -10, -10, -10, -10 },
			ry = { -14.7, -10.2, -5.7, -1.2, 3.3, 3.1, 3, 3.2, 4.1, 4.3 },
			y = { 0.016, -0.01, -0.037, -0.064, -0.091, -0.099, -0.1, -0.1, -0.1, -0.1 },
			z = { -0.052, -0.108, -0.163, -0.219, -0.275, -0.332, -0.34, -0.319, -0.22, -0.199 },
		},
		UpperTorso = {
			rx = { 5.1, 5, 5, 4.9, 4.8, 12.7, 13.9, 13.9, 14, 14 },
			ry = { -25.4, -31.6, -37.7, -43.9, -50.1, -50, -50, -50, -50, -50 },
		},
		Head = {
			rx = { -5.1, -3.1, -1, 1.1, 3.1, -1.6, -2.3, -2.3, -2.4, -2.4 },
			ry = { 32.1, 33.4, 34.7, 36.1, 37.4, 37.5, 37.6, 37.4, 36.7, 36.6 },
		},
		RightUpperArm = {
			rx = { 77.3, 79, 80.6, 82.3, 83.9, 81.6, 81.2, 80.4, 76.7, 75.9 },
			ry = { 35.5, 36.9, 38.2, 39.5, 40.9, 51.8, 53.4, 56.3, 70, 72.9 },
			rz = { -27, -24.2, -21.4, -18.6, -15.8, -3, -1.2, 0.9, 10.4, 12.4 },
		},
		RightLowerArm = {
			rx = { 14.4, 12.3, 10.1, 8, 5.8, 5.9, 6, 6, 6, 6 },
		},
		RightHand = {
			rx = { 23, 0.1, -22.8, -45.7, -68.6, -70.2, -70.4, -69, -62.5, -61.1 },
			ry = { -11.4, -2.2, 6.9, 16.1, 25.3, 42.9, 45.4, 42.9, 31.1, 28.6 },
			rz = { -9.6, -10.4, -11.2, -11.9, -12.7, -35.4, -38.6, -32.5, -3.5, 2.6 },
		},
		LeftUpperArm = {
			rx = { 101.1, 77.1, 60.9, 40.2, 22, 16.9, 16.2, 16.5, 30, 29 },
			ry = { 36.5, 7.4, 18.5, 35, 56.4, 53, 52.7, 53.4, 46.9, 46 },
			rz = { 82.2, 53.5, 63.5, 79.4, 90.5, 86.9, 86.5, 86.3, 79.7, 77.8 },
		},
		LeftLowerArm = {
			rx = { 39.5, 66.5, 79.4, 71.3, 41.4, 42.6, 42.4, 41.8, 41, 42.4 },
		},
		LeftHand = {
			rx = { -10.6, -11.7, -21.8, -12.5, -20.5, -15.5, -14.8, -15.1, 2, 4.1 },
			ry = { 9.7, 2.8, 7.1, 9.6, 17.1, 18.3, 18.5, 18.1, 17.3, 23 },
			rz = { -4.7, -7.9, -18.6, -18.3, -31.7, -36.7, -37.5, -36.8, -36.4, -20.5 },
		},
	}
)
local axe2h2 = baked(
	"axe2h_2",
	"two-handed side chop right to left",
	{ TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	{ 0.09, 0.105, 0.12, 0.135, 0.15, 0.175, 0.2, 0.2333, 0.2667, 0.3 },
	{
		LowerTorso = {
			rx = { -4.2, -5.3, -6.3, -7.4, -8.5, -3.8, -3.1, -3, -2.5, -2.4 },
			ry = { -19.6, -12.3, -5.1, 2.2, 9.5, 5, 4.4, 5.5, 11.1, 12.2 },
			y = { 0.02, 0.02, 0.02, 0.02, 0.02, 0.019, 0.019, 0.01, -0.034, -0.044 },
			z = { -0.107, -0.135, -0.162, -0.19, -0.217, -0.324, -0.34, -0.319, -0.22, -0.199 },
		},
		UpperTorso = {
			rx = { -28, -28, -28, -28, -28, -21.9, -21.1, -18.6, -6.8, -4.3 },
			ry = { -36.8, -36.9, -37.1, -37.2, -37.3, -16.4, -13.5, -14.8, -21, -22.3 },
		},
		Head = {
			rx = { 16, 16, 16, 16, 16, 15.4, 14.5, 13, 5.6, 4 },
			ry = { 45, 39.4, 33.8, 28, 22.2, 9.1, 7.3, 7.4, 7.9, 8.1 },
		},
		RightUpperArm = {
			rx = { 73.9, 77.1, 80.3, 83.4, 86.6, 86.1, 86, 84.8, 79, 77.8 },
			ry = { 63, 57.4, 51.7, 46, 40.3, 35.1, 34.4, 38.3, 57.2, 61.2 },
			rz = { -2.3, -3.9, -5.5, -7.1, -8.6, -10.9, -11.3, -9.3, 0.1, 2 },
		},
		RightLowerArm = {
			rx = { 6, 6, 6, 6, 6, 6, 6, 6.1, 6.8, 7 },
		},
		RightHand = {
			rx = { 26.7, 9.6, -7.6, -24.7, -41.9, -54.3, -56.1, -55.6, -53.1, -52.6 },
			ry = { -9, -9.7, -10.4, -11.1, -11.8, -0.8, 0.8, 3.1, 14.2, 16.5 },
			rz = { 23.4, 7.8, -7.9, -23.5, -39.1, -44.3, -45, -37, 0.9, 8.9 },
		},
		LeftUpperArm = {
			rx = { 81, 71.2, 60.9, 60.4, 59.1, 52.5, 51.5, 49.8, 46, 45.8 },
			ry = { 24, 52.2, 62, 58.5, 55.5, 45.5, 44.8, 42.1, 40.1, 38.3 },
			rz = { 71.1, 95.9, 103.4, 98.4, 96.8, 86.9, 86.1, 81.4, 72.5, 70.7 },
		},
		LeftLowerArm = {
			rx = { 39.1, 37.3, 38.2, 39.3, 40, 40.4, 39.9, 41.1, 39.3, 42.2 },
		},
		LeftHand = {
			rx = { -6.7, -2.5, -17.3, -10.6, -4.1, 6.2, 7.6, 7.7, 7.6, 6.1 },
			ry = { 2.3, 4.9, 6.4, 15.8, 21.3, 24.8, 25.3, 27, 30.3, 29.6 },
			rz = { 2.5, 2.7, 1.2, -4.1, -10, -12.5, -13.2, -13.8, -16.9, -18.8 },
		},
	}
)
local hammer2h1 = baked(
	"hammer2h_1",
	"two-handed overhead smash",
	{ TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.58 },
	{ 0.09, 0.105, 0.12, 0.135, 0.15, 0.185, 0.22, 0.2467, 0.2733, 0.3 },
	{
		LowerTorso = {
			rx = { 5, 1.3, -2.5, -6.3, -10, -10, -10, -9.9, -9.4, -9.3 },
			ry = { -9.4, -7.9, -6.4, -4.8, -3.3, 0, 0.4, 0.8, 2.8, 3.2 },
			y = { 0.02, -0.01, -0.04, -0.07, -0.1, -0.1, -0.1, -0.1, -0.1, -0.1 },
			z = { -0.036, -0.099, -0.163, -0.227, -0.29, -0.335, -0.342, -0.321, -0.221, -0.2 },
		},
		UpperTorso = {
			rx = { 11.7, 12.3, 12.9, 13.4, 14, 14, 14, 14, 14, 14 },
			ry = { -34.5, -38.4, -42.3, -46.2, -50.1, -50, -50, -50, -50, -50 },
		},
		Head = {
			rx = { -10, -8.2, -6.2, -4.3, -2.4, -2.4, -2.4, -2.5, -2.8, -2.8 },
			ry = { 35.1, 37, 39, 40.8, 42.7, 40, 39.7, 39.4, 37.8, 37.4 },
		},
		RightUpperArm = {
			rx = { 72, 72.9, 73.7, 74.6, 75.4, 74.1, 73.9, 74, 74.7, 74.8 },
			ry = { 70.9, 67.4, 63.9, 60.4, 56.8, 69.1, 70.8, 70.3, 68, 67.5 },
			rz = { 4.8, 3.1, 1.4, -0.3, -1.9, 8.9, 10.4, 9.9, 7.3, 6.8 },
		},
		RightLowerArm = {
			rx = { 17.6, 14.7, 11.7, 8.7, 5.8, 5.9, 5.9, 5.9, 6, 6 },
		},
		RightHand = {
			rx = { 7.9, -9.6, -27.2, -44.8, -62.3, -62.8, -62.9, -62.4, -60.2, -59.7 },
			ry = { -0.4, 12.2, 24.9, 37.6, 50.2, 56.8, 57.7, 55.9, 47.4, 45.6 },
			rz = { 45, 29.5, 14, -1.5, -17, -17, -17, -13.9, 0.5, 3.5 },
		},
		LeftUpperArm = {
			rx = { 84.2, 59.6, 40.8, 19.8, 1.8, 1.7, 1.7, 2.4, 18.8, 29.9 },
			ry = { 52.4, 25.7, 26.9, 38.3, 59.5, 59.5, 59.5, 59.7, 54.6, 46.7 },
			rz = { 98.4, 75.2, 76.4, 85.6, 88.6, 87.9, 87.9, 88.6, 86, 76.2 },
		},
		LeftLowerArm = {
			rx = { 36.7, 69.4, 83.7, 74, 42.2, 42.8, 42.8, 42.7, 43.1, 43 },
		},
		LeftHand = {
			rx = { -1.8, -3.6, -14.1, -8.3, -19.3, -18.9, -18.9, -19.2, -16, -8.4 },
			ry = { 4.2, -5.4, -1.8, -3.3, 3.1, 6.1, 6.5, 5.5, 15.1, 30.9 },
			rz = { -3.7, -1.5, -6.1, -16, -27.9, -29.9, -30.2, -30.3, -35.2, -21.6 },
		},
	}
)
local hammer2h2 = baked(
	"hammer2h_2",
	"two-handed sideways swing right to left",
	{ TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.58 },
	{ 0.09, 0.105, 0.12, 0.135, 0.15, 0.185, 0.22, 0.2467, 0.2733, 0.3 },
	{
		LowerTorso = {
			rx = { -9.9, -10, -10, -10, -10, -10, -10, -9.1, -5.1, -4.3 },
			ry = { -20, -15, -9.9, -4.9, 0.2, 16.6, 19, 18.1, 13.9, 13.1 },
			y = { -0.034, -0.05, -0.067, -0.083, -0.1, -0.081, -0.078, -0.071, -0.038, -0.031 },
			z = { -0.062, -0.11, -0.159, -0.208, -0.257, -0.317, -0.326, -0.307, -0.217, -0.198 },
		},
		UpperTorso = {
			rx = { -9.8, -3.9, 2.1, 8.1, 14, 1.8, 0, -0.9, -5.2, -6.1 },
			ry = { -50.1, -50.1, -50.1, -50.1, -50.1, -49.9, -49.9, -46.2, -28.6, -24.9 },
		},
		Head = {
			rx = { 11.8, 8.3, 4.7, 1.1, -2.4, 4.9, 6, 6, 6.2, 6.2 },
			ry = { 45, 45, 45, 44, 39.9, 26.6, 24.7, 22.5, 11.8, 9.4 },
		},
		RightUpperArm = {
			rx = { 76, 76.7, 77.5, 78.3, 79, 81.7, 82.1, 81.5, 78.8, 78.2 },
			ry = { 63.4, 63.4, 63.5, 63.6, 63.6, 38.9, 35.3, 38.2, 51.7, 54.5 },
			rz = { 12.7, 10, 7.3, 4.6, 1.9, -19.4, -22.4, -19.7, -6.8, -4 },
		},
		RightLowerArm = {
			rx = { 19.3, 16, 12.6, 9.2, 5.9, 7.4, 7.6, 8.5, 12.9, 13.8 },
		},
		RightHand = {
			rx = { -12.2, -23.9, -35.7, -47.4, -59.1, -55.5, -55, -55.1, -55.4, -55.5 },
			ry = { -19.8, -5, 9.8, 24.7, 39.5, 31.5, 30.4, 30.3, 29.8, 29.7 },
			rz = { -44.5, -28.1, -11.8, 4.5, 20.8, 4.5, 2.1, 2.9, 6.5, 7.3 },
		},
		LeftUpperArm = {
			rx = { 71.8, 47, 41.4, 37.6, 36.7, 38.5, 38.8, 38.6, 38.8, 38.9 },
			ry = { 71.1, 43.5, 38.7, 44.1, 51.8, 52, 52.3, 52.4, 54.1, 55 },
			rz = { 121.1, 96.6, 83.1, 79.4, 82.3, 84.8, 85.3, 85.1, 85.8, 86.4 },
		},
		LeftLowerArm = {
			rx = { 36.3, 60.3, 65.4, 55.8, 40.8, 42.3, 42.1, 41.7, 39, 37.6 },
		},
		LeftHand = {
			rx = { 2.5, -2.1, -10.7, -18.4, -12.1, -14, -14, -13.9, -13.2, -12.7 },
			ry = { 3.7, -6.2, 8.7, 22.4, 29.9, 25.4, 25.1, 25.2, 25.6, 25.6 },
			rz = { -2.6, 4.4, -0.7, -5.4, -9.4, -14.1, -12.6, -10.7, -3.2, -1.7 },
		},
	}
)
local spear2h1 = baked(
	"spear2h_1",
	"two-handed thrust",
	{ TrailOn = 0.08, Hit = 0.13, TrailOff = 0.28, End = 0.46 },
	{ 0.08, 0.0925, 0.105, 0.1175, 0.13, 0.155, 0.18, 0.2133, 0.2467, 0.28 },
	{
		LowerTorso = {
			rx = { 0.7, -2, -4.6, -7.3, -10, -7.9, -7.6, -6.9, -3.7, -3 },
			ry = { -15.2, -13.4, -11.5, -9.7, -7.9, -5.8, -5.5, -5.6, -6, -6.1 },
			y = { -0.056, -0.067, -0.078, -0.089, -0.1, -0.092, -0.091, -0.089, -0.077, -0.074 },
			z = { -0.001, -0.082, -0.163, -0.244, -0.325, -0.339, -0.34, -0.32, -0.221, -0.2 },
		},
		UpperTorso = {
			rx = { 3.4, 4.7, 5.9, 7.2, 8.4, 6.3, 5.9, 5.5, 3.6, 3.1 },
			ry = { -43.2, -44.9, -46.6, -48.3, -50, -50, -50, -49.9, -49.6, -49.5 },
		},
		Head = {
			rx = { -2.5, -1.6, -0.8, 0.1, 1, 1, 1, 0.8, 0.1, -0.1 },
			ry = { 45, 45, 45, 45, 45, 44.6, 44.4, 44.4, 44.5, 44.5 },
		},
		RightUpperArm = {
			rx = { 60.9, 65.5, 70.1, 74.6, 79.2, 78.6, 78.5, 76.8, 68.9, 67.2 },
			ry = { 57.3, 51.7, 46.1, 40.5, 34.9, 63.4, 67.4, 69.2, 77.6, 79.4 },
			rz = { 1.9, -5.2, -12.2, -19.2, -26.3, 1.4, 5.4, 7.2, 16, 17.9 },
		},
		RightLowerArm = {
			rx = { 6, 6, 6, 6, 6, 6, 6, 6.5, 8.9, 9.4 },
		},
		RightHand = {
			rx = { 4.9, 2.2, -0.5, -3.1, -5.8, -5.9, -6, -4.9, 0.1, 1.2 },
			ry = { -13.7, -10, -6.4, -2.7, 0.9, 4.8, 5.3, 4.2, -1.3, -2.5 },
			rz = { -20.4, -16.2, -12.1, -7.9, -3.7, -1.3, -0.9, -1.1, -1.7, -1.9 },
		},
		LeftUpperArm = {
			rx = { 31.7, 24.5, 15.5, 20, 24.4, 23.5, 23.6, 22.7, 32.4, 43.8 },
			ry = { 50.3, 61, 70.5, 73.2, 77.4, 76.5, 77, 76.1, 68.5, 58.5 },
			rz = { 68.2, 79.4, 88.5, 93, 98.5, 96.3, 96.5, 95.2, 84.1, 72.8 },
		},
		LeftLowerArm = {
			rx = { 42.1, 45.5, 44.9, 44.5, 42, 43.2, 42.3, 43.1, 41.2, 41 },
		},
		LeftHand = {
			rx = { -0.2, -11.8, -19.1, -21.8, -23.3, -22.9, -22.3, -22.4, -13.9, -6.6 },
			ry = { 23.1, 11.3, 6.3, 7.9, 9.9, 12.2, 12.5, 12, 24.2, 37.3 },
			rz = { -19.4, -19.8, -6.4, -12.1, -18, -16.9, -16.8, -15.4, -12.5, -13.2 },
		},
	}
)
local spear2h2 = baked(
	"spear2h_2",
	"two-handed short jab",
	{ TrailOn = 0.06, Hit = 0.1, TrailOff = 0.23, End = 0.36 },
	{ 0.06, 0.07, 0.08, 0.09, 0.1, 0.125, 0.15, 0.1767, 0.2033, 0.23 },
	{
		LowerTorso = {
			rx = { -0.7, -3, -5.2, -7.5, -9.8, -7, -6.6, -6.1, -3.3, -2.7 },
			ry = { -16.6, -14.7, -12.8, -10.8, -8.9, -6.5, -6.2, -6.6, -8.4, -8.8 },
			y = { -0.06, -0.07, -0.08, -0.09, -0.1, -0.092, -0.091, -0.088, -0.075, -0.072 },
			z = { -0.004, -0.083, -0.161, -0.24, -0.318, -0.337, -0.34, -0.319, -0.221, -0.2 },
		},
		UpperTorso = {
			rx = { 0.7, 3.3, 5.9, 8.6, 11.2, 8.2, 7.8, 7, 3.3, 2.6 },
			ry = { -39.5, -42.1, -44.7, -47.4, -50, -50, -50, -49.4, -46.9, -46.3 },
		},
		Head = {
			rx = { 0, -0.2, -0.4, -0.7, -0.8, -0.7, -0.7, -0.5, 0, 0.1 },
			ry = { 44.9, 45, 45, 45, 45, 45, 45, 44.8, 44.2, 44.1 },
		},
		RightUpperArm = {
			rx = { 66.1, 68.9, 71.7, 74.6, 77.4, 76.1, 75.9, 74.8, 69.5, 68.4 },
			ry = { 65.1, 59.4, 53.6, 47.8, 42.1, 59.8, 62.4, 64.4, 74.3, 76.4 },
			rz = { 6.7, 0.4, -6, -12.3, -18.6, -1.1, 1.5, 3.6, 13.6, 15.7 },
		},
		RightLowerArm = {
			rx = { 6, 6, 6, 6, 6, 6.8, 6.9, 7.1, 8.1, 8.3 },
		},
		RightHand = {
			rx = { 5.2, 2.9, 0.6, -1.7, -4.1, -5.1, -5.2, -4.2, 0.8, 1.9 },
			ry = { -8.6, -6.7, -4.9, -3.1, -1.2, -3.2, -3.5, -4.6, -9.7, -10.8 },
			rz = { -11.2, -9.7, -8.1, -6.5, -4.9, -4.8, -4.7, -4.9, -6, -6.2 },
		},
		LeftUpperArm = {
			rx = { 39.3, 29.5, 18, 20.5, 22.9, 21.6, 21.6, 21, 32.3, 44.1 },
			ry = { 54.5, 64.8, 72.8, 74.2, 76, 75.2, 75.4, 75.3, 68.1, 58.5 },
			rz = { 71.6, 83.2, 91, 93.8, 96.9, 94.5, 94.4, 93.9, 84.5, 73.6 },
		},
		LeftLowerArm = {
			rx = { 42.5, 43.6, 42.5, 42.6, 42.4, 42.8, 42.4, 41.6, 41.4, 41.5 },
		},
		LeftHand = {
			rx = { -5.6, -14.5, -19.9, -21.6, -23.1, -22, -21.7, -21.1, -13.9, -7 },
			ry = { 26.9, 13.7, 7.1, 7.2, 7.6, 10, 10.3, 10.1, 23.2, 36.4 },
			rz = { -21.8, -22, -8.2, -12.9, -17.9, -15.8, -15.6, -14.1, -11.9, -13 },
		},
	}
)
local spear2h3 = baked(
	"spear2h_3",
	"two-handed sweep right to left",
	{ TrailOn = 0.09, Hit = 0.15, TrailOff = 0.32, End = 0.52 },
	{ 0.09, 0.105, 0.12, 0.135, 0.15, 0.18, 0.21, 0.2467, 0.2833, 0.32 },
	{
		LowerTorso = {
			rx = { -4.1, -5.2, -6.3, -7.4, -8.5, -3.1, -2.4, -2.3, -2.1, -2.1 },
			ry = { -20, -15.6, -11.3, -6.9, -2.6, 4.3, 5.2, 4.4, 0.7, -0.1 },
			y = { -0.026, -0.044, -0.063, -0.081, -0.1, -0.065, -0.06, -0.061, -0.067, -0.068 },
			z = { -0.034, -0.098, -0.162, -0.226, -0.29, -0.341, -0.348, -0.325, -0.217, -0.195 },
		},
		UpperTorso = {
			rx = { -7.7, -3.2, 1.4, 5.9, 10.4, 0.9, -0.4, -0.4, 0, 0.1 },
			ry = { -50, -50, -50, -50, -50, -33.6, -31.3, -30.8, -28.7, -28.3 },
		},
		Head = {
			rx = { 7.1, 5, 2.9, 0.9, -1.1, 1.3, 1.7, 1.6, 1.3, 1.2 },
			ry = { 45, 45, 45, 45, 42.1, 23.4, 20.9, 21.1, 22.4, 22.7 },
		},
		RightUpperArm = {
			rx = { 70.5, 71.7, 72.8, 74, 75.2, 73.8, 73.6, 73.6, 73.9, 74 },
			ry = { 50.4, 53.5, 56.6, 59.7, 62.8, 69.4, 70.3, 67.4, 53.5, 50.6 },
			rz = { -7.9, -5.7, -3.4, -1.1, 1.1, 8.4, 9.5, 6.7, -6.7, -9.5 },
		},
		RightLowerArm = {
			rx = { 6.1, 6.1, 6.1, 6.1, 6.2, 7, 7.2, 7.1, 6.6, 6.5 },
		},
		RightHand = {
			rx = { 18.4, 13.1, 7.8, 2.5, -2.9, -4.9, -5.2, -4.7, -2.4, -1.9 },
			ry = { -27.7, -19.7, -11.7, -3.7, 4.3, -4.4, -5.7, -5.3, -3.4, -3 },
			rz = { -22.4, -17.2, -11.9, -6.7, -1.4, -4.9, -5.4, -5.6, -6.2, -6.4 },
		},
		LeftUpperArm = {
			rx = { 50.7, 36.7, 22.6, 21.7, 21.4, 20.6, 20.4, 20.3, 33.4, 45.8 },
			ry = { 66.3, 65.6, 69.3, 71.2, 75.4, 74.3, 74.4, 74.2, 68.5, 59.2 },
			rz = { 92.1, 93.2, 97.5, 94.9, 94, 93.3, 93.1, 93, 86, 75.3 },
		},
		LeftLowerArm = {
			rx = { 40.4, 51.3, 53.9, 50.9, 42.3, 43.3, 42.9, 43, 42.6, 43 },
		},
		LeftHand = {
			rx = { -13.4, -21.8, -27.2, -25.4, -22.2, -22.5, -22, -21.9, -16, -9.6 },
			ry = { 21.8, 12.1, 1.4, 5.5, 9, 6.8, 7.4, 6.9, 19.4, 32.6 },
			rz = { -8.1, -9.1, -7.2, -11.7, -15.9, -21, -20.1, -19.6, -22.1, -24.6 },
		},
	}
)
local sword2h1 = baked(
	"sword2h_1",
	"two-handed slash right to left",
	{ TrailOn = 0.07, Hit = 0.12, TrailOff = 0.25, End = 0.44 },
	{ 0.07, 0.0825, 0.095, 0.1075, 0.12, 0.145, 0.17, 0.1967, 0.2233, 0.25 },
	{
		LowerTorso = {
			rx = { -1.1, -3.3, -5.6, -7.8, -10, -10, -10, -9.3, -5.8, -5.1 },
			ry = { -4.4, -8.3, -12.2, -16.1, -20, 15, 20, 19.6, 17.5, 17.1 },
			y = { 0.019, 0.019, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 },
			z = { -0.051, -0.108, -0.165, -0.222, -0.28, -0.334, -0.342, -0.321, -0.221, -0.2 },
		},
		UpperTorso = {
			rx = { 1.8, -5.7, -13.1, -20.6, -28, -28, -28, -28, -28, -28 },
			ry = { -20.2, -7.8, 4.6, 17.1, 29.5, -10.9, -16.7, -16.4, -14.9, -14.6 },
		},
		Head = {
			rx = { -0.4, 5.4, 11.2, 16, 16, 16, 16, 16, 16, 16 },
			ry = { 19.7, 12.9, 6.1, -0.8, -7.6, -3.3, -2.6, -2.6, -2.1, -2 },
		},
		RightUpperArm = {
			rx = { 71.9, 77.7, 83.4, 89.1, 94.9, 94.6, 94.5, 93.4, 88, 86.9 },
			ry = { 33, 29.7, 26.4, 23.1, 19.9, 58.1, 63.6, 61.8, 53.4, 51.7 },
			rz = { -17, -17.4, -17.7, -18, -18.3, 10.1, 14.1, 11.7, 0.1, -2.4 },
		},
		RightLowerArm = {
			rx = { 6.3, 6.2, 6.1, 6, 6, 7.6, 7.9, 9.4, 16.4, 17.8 },
		},
		RightHand = {
			rx = { 43.9, 28.1, 12.3, -3.5, -19.3, -31.6, -33.4, -34, -37, -37.6 },
			ry = { -45.7, -44.3, -42.8, -41.4, -40, -5.6, -0.7, 0.2, 4.7, 5.6 },
			rz = { 19.3, 11.5, 3.8, -3.9, -11.7, -20.8, -22.1, -17.7, 2.6, 6.9 },
		},
		LeftUpperArm = {
			rx = { 41.9, 43.2, 44.8, 51.5, 60.9, 58.7, 58.5, 58.7, 57.6, 58.4 },
			ry = { -58.2, -61.4, -65.2, -68.9, -72.8, -64.7, -63.3, -63, -61.8, -35.1 },
			rz = { -12, -15.1, -14.8, -15.3, -13, -3.5, -1.1, -1, -0.3, 26.7 },
		},
		LeftLowerArm = {
			rx = { 40.6, 44.3, 49.7, 44.1, 37.3, 35.3, 35.1, 34.5, 34.2, 35.3 },
		},
		LeftHand = {
			rx = { -18.9, -20.8, -18.1, -7.8, 3.7, 11.4, 16.6, 17, 16.7, 9.6 },
			ry = { 1.7, 20.6, 29.2, 41.3, 41.5, 36.7, 35.5, 36.3, 39.1, 26.1 },
			rz = { 12.7, 10.3, -4.8, -0.8, -7.2, 0.7, -1.4, -0.9, 0.3, 1.2 },
		},
	}
)
local sword2h2 = baked(
	"sword2h_2",
	"two-handed backhand left to right",
	{ TrailOn = 0.06, Hit = 0.1, TrailOff = 0.23, End = 0.42 },
	{ 0.06, 0.07, 0.08, 0.09, 0.1, 0.125, 0.15, 0.1767, 0.2033, 0.23 },
	{
		LowerTorso = {
			rx = { 5, 1.2, -2.5, -6.3, -10.1, -9.4, -9.3, -7.9, -1.5, -0.1 },
			ry = { -20, -16.5, -12.9, -9.3, -5.8, 11.8, 14.3, 13.3, 8.4, 7.4 },
			y = { -0.057, -0.038, -0.019, 0.001, 0.02, 0.02, 0.02, 0.011, -0.03, -0.039 },
			z = { -0.013, -0.088, -0.162, -0.237, -0.311, -0.34, -0.344, -0.322, -0.223, -0.202 },
		},
		UpperTorso = {
			rx = { -0.6, -7.4, -14.3, -21.2, -28.1, -22.1, -21.3, -19.9, -13.4, -12.1 },
			ry = { 11.6, 0, -11.6, -23.2, -34.8, -25, -23.6, -21.4, -11.4, -9.2 },
		},
		Head = {
			rx = { -2.6, 3.7, 10.1, 16, 16, 16, 16, 16, 8.9, 7.3 },
			ry = { 6.7, 13.2, 19.6, 26, 32.5, 10.6, 7.4, 6.5, 2.4, 1.4 },
		},
		RightUpperArm = {
			rx = { 78, 82.3, 86.6, 90.9, 95.1, 91.6, 91.1, 89.7, 83, 81.6 },
			ry = { 68, 56.5, 45, 33.5, 22, 39, 41.5, 43.6, 53.4, 55.5 },
			rz = { 13.7, 1.5, -10.7, -22.8, -35, -7, -3, -0.2, 13, 15.8 },
		},
		RightLowerArm = {
			rx = { 11.8, 11.1, 10.3, 9.6, 8.9, 6.3, 6, 6, 6, 6 },
		},
		RightHand = {
			rx = { -6.7, -16.7, -26.7, -36.7, -46.8, -1.2, 5.4, 5.7, 7.4, 7.8 },
			ry = { 2, 4.8, 7.6, 10.4, 13.2, -30.2, -36.4, -39.9, -56.5, -60 },
			rz = { -23.5, -6.2, 11, 28.2, 45.4, 45.2, 45.2, 42.6, 30.7, 28.2 },
		},
		LeftUpperArm = {
			rx = { 53.8, 52, 54.5, 60.4, 67.7, 52.1, 52, 51.4, 50.5, 55.8 },
			ry = { -50.1, -53.9, -57.6, -61.7, -66.2, -66.9, -69.7, -69.1, -65.1, -42.5 },
			rz = { 6.3, 4.1, 1.6, -1.2, -3.7, -13, -17.3, -16.6, -9.4, 14 },
		},
		LeftLowerArm = {
			rx = { 19.2, 28.2, 31.3, 29.6, 26.2, 40.9, 42.9, 43.5, 43, 41.6 },
		},
		LeftHand = {
			rx = { 36, 26.4, 19.7, 15.3, 12.8, 3.1, -8.5, -10.6, -5.1, -12.6 },
			ry = { 19.1, 28.7, 36.2, 41.5, 44.4, 31, 23.4, 26.5, 21.2, 9.8 },
			rz = { 7.3, 7.5, 7, 6, 4, -2, -7.7, -7.4, -13.7, -9.5 },
		},
	}
)
local sword2h3 = baked(
	"sword2h_3",
	"two-handed overhead finisher",
	{ TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	{ 0.09, 0.105, 0.12, 0.135, 0.15, 0.18, 0.21, 0.24, 0.27, 0.3 },
	{
		LowerTorso = {
			rx = { 0.4, -1.4, -3.1, -4.9, -6.7, -9.4, -9.7, -8.6, -3.1, -1.9 },
			ry = { -1.7, -4.9, -8, -11.2, -14.4, -19.2, -19.9, -16.7, -1.1, 2.1 },
			y = { -0.047, -0.03, -0.013, 0.003, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 },
			z = { -0.032, -0.097, -0.163, -0.229, -0.295, -0.338, -0.344, -0.323, -0.224, -0.203 },
		},
		UpperTorso = {
			rx = { 2, -5.5, -13, -20.5, -28, -17, -15.4, -16.8, -23.5, -24.9 },
			ry = { -10.5, 0.6, 11.8, 23, 34.1, 41.1, 42.1, 37.2, 13.7, 8.8 },
		},
		Head = {
			rx = { -1.4, 4.1, 9.7, 15.2, 16, 15.8, 15.1, 15.2, 16, 16 },
			ry = { 9.8, 3.4, -3, -9.4, -15.8, -17.5, -17.8, -16.4, -10.1, -8.7 },
		},
		RightUpperArm = {
			rx = { 75.7, 80.3, 84.8, 89.3, 93.8, 94.8, 95, 94.7, 93.3, 93 },
			ry = { 35.8, 33.5, 31.2, 28.8, 26.5, 56.4, 60.6, 59.1, 51.7, 50.1 },
			rz = { -15, -14.1, -13.3, -12.5, -11.6, 19.5, 24, 22.2, 13.6, 11.8 },
		},
		RightLowerArm = {
			rx = { 37.6, 29.7, 21.7, 13.8, 5.8, 5.9, 5.9, 5.9, 6, 6 },
		},
		RightHand = {
			rx = { 10.9, 5.3, -0.3, -5.9, -11.5, -5.3, -4.5, -5.1, -8, -8.6 },
			ry = { -12.1, -21.8, -31.5, -41.3, -51, -58.9, -60, -58.3, -50, -48.2 },
			rz = { -24.6, -7.2, 10.2, 27.7, 45.1, 45, 45, 40.9, 21.1, 16.9 },
		},
		LeftUpperArm = {
			rx = { 41, 45.1, 49.8, 57.1, 63.6, 61, 61.6, 60.8, 59.3, 63.9 },
			ry = { -67.7, -68.7, -72.3, -77.3, -78.2, -82.1, -83.4, -81.4, -77.6, -48.6 },
			rz = { -22.1, -18.5, -19.8, -21.9, -18, -23.9, -25.8, -23.2, -19, 10.7 },
		},
		LeftLowerArm = {
			rx = { 58.9, 53.8, 50.1, 43, 37.1, 41.8, 40.9, 41.8, 42.3, 41.9 },
		},
		LeftHand = {
			rx = { -8, -2.6, -13.7, -23.7, -19.4, -23.1, -24.2, -21.7, -15.6, -13.9 },
			ry = { 1.8, 5.9, 19.8, 32.1, 31.8, 23.9, 25.8, 22.5, 29.6, 23.6 },
			rz = { -1.3, -14.1, -17.6, -24.5, -30.8, -28.8, -27.7, -29, -30.1, -18.1 },
		},
	}
)

-- ---------------------------------------------------------------- helpers

local function poseField(pose: Pose?, field: string): number
	if pose == nil then
		return 0
	end
	local value = (pose :: any)[field]
	return if type(value) == "number" then value else 0
end

-- Every part keyed anywhere in the animation (plus NEUTRAL parts), sorted for stable output.
function MeleePoseData.partsUsed(animation: Animation): { string }
	local seen: { [string]: boolean } = {}
	for part in pairs(MeleePoseData.NEUTRAL) do
		seen[part] = true
	end
	for _, keyframe in ipairs(animation.keyframes) do
		for part in pairs(keyframe.poses or {}) do
			seen[part] = true
		end
	end
	local list = {}
	for part in pairs(seen) do
		table.insert(list, part)
	end
	table.sort(list)
	return list
end

-- Expands `neutral = true` keyframes into explicit NEUTRAL poses for every used part. Idempotent.
function MeleePoseData.expand(animation: Animation): Animation
	local parts = MeleePoseData.partsUsed(animation)
	for _, keyframe in ipairs(animation.keyframes) do
		if keyframe.neutral then
			local poses: { [string]: Pose } = {}
			for _, part in ipairs(parts) do
				local source = MeleePoseData.NEUTRAL[part]
				local copy: Pose = {}
				for _, field in ipairs(MeleePoseData.POSE_FIELDS) do
					local value = poseField(source, field)
					if value ~= 0 then
						(copy :: any)[field] = value
					end
				end
				poses[part] = copy
			end
			keyframe.poses = poses
		end
	end
	return animation
end

-- sword_3 while a shield is worn. The key poses follow a fencer's overhead cut from behind the shield (video study): a small
-- wind-up, then hand first, blade second. The torso turns little, so the shield stays in front, and there are NO left-arm
-- keys: that arm belongs to the shield (RaceGuard.shield) and to the crouch while sneaking. Times and markers are those of
-- sword_3. From an offline solver (not in the repository) against tests/shared/ShieldStrikeCases.luau; changing one key alone
-- breaks the cut. NOT seen in Studio.
local sword3Shield: Animation = {
	name = "sword_3_shield",
	description = "overhead chop from behind a shield",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	keyframes = {
		neutral(0, "Linear", "In"),
		{ -- chamber: hand beside the head, elbow folded, blade hanging down behind the shoulder
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -0.7, ry = 3.4, y = 0.014, z = -0.05 },
				UpperTorso = { rx = 1.8, ry = -6.3 },
				Head = { rx = -1, ry = 6.3 },
				RightUpperArm = { rx = 115.5, ry = 2.8, rz = 10 },
				RightLowerArm = { rx = 121 },
				RightHand = { rx = -8.1, ry = -26.9, rz = 6 },
			},
		},
		{ -- the hand leads, the blade still points back
			time = 0.105,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = 4, ry = -4.8 },
				Head = { rx = -2.2, ry = 4.8 },
				RightUpperArm = { rx = 71.5, ry = -3.2, rz = -0.2 },
				RightLowerArm = { rx = 81.4 },
				RightHand = { rx = 22.2, ry = -21.6, rz = 0.8 },
			},
		},
		{ -- hand in front of the chest, blade passes the vertical
			time = 0.124,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = -14.5, ry = 13.1 },
				Head = { rx = 8, ry = -13.1 },
				RightUpperArm = { rx = 65, ry = 13.9, rz = 14.7 },
				RightLowerArm = { rx = 57.7 },
				RightHand = { rx = -4.4, ry = -6.4, rz = 2.9 },
			},
		},
		{ -- contact: arm nearly straight, blade 22 degrees above level
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -5.6, ry = 5.2, y = -0.054, z = -0.233 },
				UpperTorso = { rx = -15.7, ry = 12.6 },
				Head = { rx = 8.6, ry = -12.6 },
				RightUpperArm = { rx = 72.8, ry = 2.4, rz = 0.5 },
				RightLowerArm = { rx = 19.2 },
				RightHand = { rx = -29.5, ry = -0.6, rz = 13.4 },
			},
		},
		{ -- follow-through
			time = 0.21,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -1.1, ry = 4.8, y = -0.066, z = -0.288 },
				UpperTorso = { rx = -19, ry = 8.2 },
				Head = { rx = 10.5, ry = -8.2 },
				RightUpperArm = { rx = 89.7, ry = -0.4, rz = 0.7 },
				RightLowerArm = { rx = 8.9 },
				RightHand = { rx = -45.4, ry = 15.2, rz = 6.9 },
			},
		},
		{ -- settle
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -0.6, ry = 5.5, y = -0.062, z = -0.323 },
				UpperTorso = { rx = -17.5, ry = 8.9 },
				Head = { rx = 9.6, ry = -8.9 },
				RightUpperArm = { rx = 46, ry = -2.7, rz = 11.2 },
				RightLowerArm = { rx = 26.8 },
				RightHand = { rx = -18, ry = -2.1, rz = 0.1 },
			},
		},
		{ -- recovery: the hand comes back first, the point stays up
			time = 0.44,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				UpperTorso = { rx = -8.1, ry = 5.9 },
				Head = { rx = 4.5, ry = -5.9 },
				RightUpperArm = { rx = 53.4, ry = -0.2, rz = 0.3 },
				RightLowerArm = { rx = 83.6 },
				RightHand = { rx = -32.4, ry = -0.2, rz = -0.5 },
			},
		},
		neutral(0.52, "Linear", "In"),
	},
}

-- [weaponType][step]: played instead of `animations` while a shield is worn (MeleePoseDriver.variant). Its own revision and
-- checksum (ShieldStrikeCases); steps without an entry play their normal clip.
MeleePoseData.SHIELD_REV = 1
MeleePoseData.shieldAnimations = {
	sword = { [3] = MeleePoseData.expand(sword3Shield) },
} :: { [string]: { [number]: Animation } }

MeleePoseData.animations = {
	sword = { MeleePoseData.expand(sword1), MeleePoseData.expand(sword2), MeleePoseData.expand(sword3) },
	axe = { MeleePoseData.expand(axe1), MeleePoseData.expand(axe2) },
	spear = { MeleePoseData.expand(spear1), MeleePoseData.expand(spear2), MeleePoseData.expand(spear3) },
	hammer = { MeleePoseData.expand(hammer1), MeleePoseData.expand(hammer2) },
	dagger = { MeleePoseData.expand(dagger1), MeleePoseData.expand(dagger2), MeleePoseData.expand(dagger3) },
	staff = { MeleePoseData.expand(staff1) },
	axe2h = { MeleePoseData.expand(axe2h1), MeleePoseData.expand(axe2h2) },
	hammer2h = { MeleePoseData.expand(hammer2h1), MeleePoseData.expand(hammer2h2) },
	spear2h = {
		MeleePoseData.expand(spear2h1),
		MeleePoseData.expand(spear2h2),
		MeleePoseData.expand(spear2h3),
	},
	sword2h = {
		MeleePoseData.expand(sword2h1),
		MeleePoseData.expand(sword2h2),
		MeleePoseData.expand(sword2h3),
	},
} :: { [string]: { Animation } }

function MeleePoseData.get(weaponType: string, stepIndex: number): Animation?
	local list = MeleePoseData.animations[weaponType]
	return list and list[stepIndex]
end

local function contains(list: { string }, value: any): boolean
	return table.find(list, value) ~= nil
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function hasKeyframeAt(keyframes: { Keyframe }, time: number): boolean
	for _, keyframe in ipairs(keyframes) do
		if type(keyframe.time) == "number" and math.abs(keyframe.time - time) <= 1e-6 then
			return true
		end
	end
	return false
end

-- Checks one animation against its MeleeAnimations step (hitDelay, duration). Returns a list of error
-- strings (empty when valid). Does not mutate `data`.
function MeleePoseData.validate(
	weaponType: string,
	stepIndex: number,
	data: any,
	hitDelay: number,
	duration: number
): { string }
	local errors: { string } = {}
	local prefix = string.format("%s step %d: ", tostring(weaponType), stepIndex)
	local function fail(message: string)
		table.insert(errors, prefix .. message)
	end
	if type(data) ~= "table" or type(data.keyframes) ~= "table" or type(data.markers) ~= "table" then
		fail("animation needs keyframes and markers tables")
		return errors
	end
	local keyframes = data.keyframes :: { Keyframe }
	if #keyframes < 2 then
		fail("needs at least two keyframes")
		return errors
	end
	if not isFinite(duration) or duration >= MeleePoseData.MAX_LENGTH then
		fail(
			string.format(
				"duration %s must be finite and < %.2f",
				tostring(duration),
				MeleePoseData.MAX_LENGTH
			)
		)
	end

	local previous = -math.huge
	for index, keyframe in ipairs(keyframes) do
		local time = keyframe.time
		if not isFinite(time) then
			fail(string.format("keyframe %d time is not a finite number", index))
		else
			if time <= previous then
				fail(string.format("keyframe %d time %.3f is not strictly increasing", index, time))
			end
			if time < 0 then
				fail(string.format("keyframe %d time %.3f is negative", index, time))
			end
			previous = time
		end
		if keyframe.easing ~= nil and not contains(MeleePoseData.EASING_STYLES, keyframe.easing) then
			fail(
				string.format(
					"keyframe %d easing %s is not supported (Linear or CubicV2 only)",
					index,
					tostring(keyframe.easing)
				)
			)
		end
		if
			keyframe.direction ~= nil and not contains(MeleePoseData.EASING_DIRECTIONS, keyframe.direction)
		then
			fail(
				string.format(
					"keyframe %d direction %s is not a PoseEasingDirection",
					index,
					tostring(keyframe.direction)
				)
			)
		end
		if type(keyframe.poses) ~= "table" then
			fail(string.format("keyframe %d has no poses (neutral keyframes must be expanded)", index))
			continue
		end
		for part, pose in pairs(keyframe.poses :: any) do
			if type(part) ~= "string" or MeleePoseData.PARENT[part] == nil then
				fail(string.format("keyframe %d: unknown R15 part name %s", index, tostring(part)))
			end
			if type(pose) ~= "table" then
				fail(string.format("keyframe %d %s: pose is not a table", index, tostring(part)))
				continue
			end
			for field, value in pairs(pose) do
				if not contains(MeleePoseData.POSE_FIELDS, field) then
					fail(
						string.format(
							"keyframe %d %s: unknown field %s",
							index,
							tostring(part),
							tostring(field)
						)
					)
				elseif not isFinite(value) then
					fail(
						string.format(
							"keyframe %d %s.%s is not a finite number",
							index,
							tostring(part),
							field
						)
					)
				end
			end
		end
	end

	local firstTime = keyframes[1].time
	if isFinite(firstTime) and math.abs(firstTime) > 1e-6 then
		fail(string.format("first keyframe time %.3f must be 0", firstTime))
	end

	local markers = data.markers
	local lastTime = keyframes[#keyframes].time
	local order = {}
	for _, name in ipairs(MeleePoseData.MARKER_ORDER) do
		local time = markers[name]
		if not isFinite(time) then
			fail(string.format("marker %s missing or not finite", name))
		else
			table.insert(order, time)
			if not hasKeyframeAt(keyframes, time) then
				fail(string.format("marker %s at %.3f has no keyframe at that time", name, time))
			end
		end
	end
	for name in pairs(markers) do
		if not contains(MeleePoseData.MARKER_ORDER, name) then
			fail(string.format("unknown marker %s", tostring(name)))
		end
	end
	if #order == #MeleePoseData.MARKER_ORDER then
		for i = 2, #order do
			if order[i] < order[i - 1] then
				fail("markers must satisfy TrailOn <= Hit <= TrailOff <= End")
				break
			end
		end
		if isFinite(lastTime) and math.abs(order[#order] - lastTime) > 1e-6 then
			fail(string.format("End %.3f must equal the last keyframe time %.3f", order[#order], lastTime))
		end
		if order[3] - order[2] <= 1e-6 then
			fail("Hit must be strictly before TrailOff")
		end
	end
	if isFinite(markers.Hit) and math.abs(markers.Hit - hitDelay) > 1e-6 then
		fail(string.format("Hit %.3f must equal hitDelay %.3f", markers.Hit, hitDelay))
	end
	if isFinite(lastTime) then
		if lastTime > duration + 1e-6 then
			fail(string.format("last keyframe %.3f is longer than duration %.3f", lastTime, duration))
		end
		if lastTime >= MeleePoseData.MAX_LENGTH then
			fail(string.format("last keyframe %.3f must be < %.2f", lastTime, MeleePoseData.MAX_LENGTH))
		end
	end

	-- First and last keyframe: every used part present with the NEUTRAL values.
	local used: { [string]: boolean } = {}
	for part in pairs(MeleePoseData.NEUTRAL) do
		used[part] = true
	end
	for _, keyframe in ipairs(keyframes) do
		if type(keyframe.poses) == "table" then
			for part in pairs(keyframe.poses :: any) do
				used[part] = true
			end
		end
	end
	for _, which in ipairs({ 1, #keyframes }) do
		local poses = keyframes[which].poses
		if type(poses) ~= "table" then
			continue
		end
		for part in pairs(used) do
			local pose = (poses :: any)[part]
			if pose == nil then
				fail(string.format("keyframe %d must key %s (neutral first/last pose)", which, part))
			else
				for _, field in ipairs(MeleePoseData.POSE_FIELDS) do
					if
						math.abs(poseField(pose, field) - poseField(MeleePoseData.NEUTRAL[part], field))
						> 1e-6
					then
						fail(string.format("keyframe %d %s.%s is not the neutral value", which, part, field))
					end
				end
			end
		end
	end
	return errors
end

-- Linear interpolation of the numbers of every part at time t (clamped to the keyframe range). Per part
-- only keyframes that key it are used (engine rule). DIAGNOSTICS/TESTS ONLY: the engine applies the
-- keyframe easing, so between keyframes it differs; at keyframe times both agree.
function MeleePoseData.sample(keyframes: { Keyframe }, t: number): { [string]: Pose }
	local result: { [string]: Pose } = {}
	local parts: { [string]: boolean } = {}
	for _, keyframe in ipairs(keyframes) do
		for part in pairs(keyframe.poses or {}) do
			parts[part] = true
		end
	end
	for part in pairs(parts) do
		local before: Keyframe? = nil
		local after: Keyframe? = nil
		for _, keyframe in ipairs(keyframes) do
			if keyframe.poses and (keyframe.poses :: any)[part] then
				if keyframe.time <= t then
					before = keyframe
				elseif after == nil then
					after = keyframe
				end
			end
		end
		local pose: Pose = {}
		for _, field in ipairs(MeleePoseData.POSE_FIELDS) do
			local value
			if before and after then
				local a = poseField((before.poses :: any)[part], field)
				local b = poseField((after.poses :: any)[part], field)
				local alpha = (t - before.time) / (after.time - before.time)
				value = a + (b - a) * alpha
			elseif before then
				value = poseField((before.poses :: any)[part], field)
			elseif after then
				value = poseField((after.poses :: any)[part], field)
			else
				value = 0
			end
			(pose :: any)[field] = value
		end
		result[part] = pose
	end
	return result
end

return MeleePoseData
