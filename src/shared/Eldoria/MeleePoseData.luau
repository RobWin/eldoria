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

-- Step 1, horizontal slash right -> left. hitDelay 0.12, duration 0.5.
local sword1: Animation = {
	name = "sword_1",
	description = "horizontal slash right to left",
	markers = { TrailOn = 0.07, Hit = 0.12, TrailOff = 0.25, End = 0.44 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: torso turns right, sword arm out to the right and back, blade cocked up and behind
			time = 0.07,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = -10, y = -0.015 },
				UpperTorso = { rx = 5, ry = -35 },
				Head = { ry = 30 },
				RightUpperArm = { rx = 95, ry = -60 },
				RightLowerArm = { rx = 60 },
				RightHand = { rx = -54.92, ry = -57.86, rz = -24.4 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: blade crosses the front (about 15 deg left of forward), torso unwinds left, lunge
			time = 0.12,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = 10, y = -0.036, z = -0.25 },
				UpperTorso = { rx = -8, ry = 22 },
				Head = { ry = -14 },
				RightUpperArm = { rx = 88 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -59.77, ry = -65.16, rz = -3.94 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: blade sweeps on to the left
			time = 0.17,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 18, y = -0.042, z = -0.3 },
				UpperTorso = { rx = -10, ry = 40 },
				Head = { ry = -26 },
				RightUpperArm = { rx = 82, ry = 30 },
				RightLowerArm = { rx = 15 },
				RightHand = { rx = -45.14, ry = -63.26, rz = -23.37 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle (end of follow-through): blade held out to the left
			time = 0.25,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = 14, y = -0.03, z = -0.22 },
				UpperTorso = { rx = -6, ry = 34 },
				Head = { ry = -22 },
				RightUpperArm = { rx = 78, ry = 25 },
				RightLowerArm = { rx = 20 },
				RightHand = { rx = -60.8, ry = -59.87, rz = -19.72 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.44, "Linear", "In"),
	},
}

-- Step 2, backhand slash left -> right. hitDelay 0.10, duration 0.5.
local sword2: Animation = {
	name = "sword_2",
	description = "backhand slash left to right",
	markers = { TrailOn = 0.06, Hit = 0.1, TrailOff = 0.23, End = 0.42 },
	keyframes = {
		neutral(0, "Linear", "In"), -- Linear into the twisted wind-up: CubicV2 Out trips the pop guard (74.3)
		{ -- wind-up: torso turns left, sword hand across to the left, blade cocked up and behind on the left
			time = 0.06,
			easing = "Linear",
			poses = {
				LowerTorso = { ry = 12 },
				UpperTorso = { rx = 4, ry = 40 },
				Head = { ry = -30 },
				RightUpperArm = { rx = 95, ry = 60 },
				RightLowerArm = { rx = 70 },
				RightHand = { rx = -73.21, ry = 89.17, rz = -0.37 },
				LeftUpperArm = { rx = 10, rz = -10 },
				LeftLowerArm = { rx = 30 },
			},
		},
		{ -- contact: backhand arc, blade about 15 deg right of forward, torso unwinds
			time = 0.1,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { ry = -10, y = -0.03, z = -0.2 },
				UpperTorso = { rx = -6, ry = -26 },
				Head = { ry = 18 },
				RightUpperArm = { rx = 90, ry = 19 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -69.9, ry = 84.52, rz = 5.83 },
				LeftUpperArm = { rx = 25, rz = -30 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: blade sweeps on to the right
			time = 0.15,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = -16, y = -0.036, z = -0.25 },
				UpperTorso = { rx = -8, ry = -40 },
				Head = { ry = 28 },
				RightUpperArm = { rx = 85 },
				RightLowerArm = { rx = 15 },
				RightHand = { rx = -72.95, ry = 100.7, rz = -7.18 },
				LeftUpperArm = { rx = 30, rz = -35 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.23,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { ry = -12, y = -0.024, z = -0.18 },
				UpperTorso = { rx = -5, ry = -34 },
				Head = { ry = 22 },
				RightUpperArm = { rx = 80, ry = -16 },
				RightLowerArm = { rx = 18 },
				RightHand = { rx = -68.86, ry = 71.49, rz = 19.75 },
				LeftUpperArm = { rx = 25, rz = -25 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.42, "Linear", "In"),
	},
}

-- Step 3, overhead finisher. hitDelay 0.15, duration 0.55.
local sword3: Animation = {
	name = "sword_3",
	description = "overhead finisher",
	markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
	keyframes = {
		neutral(0, "CubicV2", "Out"),
		{ -- wind-up: sword raised over and behind the head, body leans back, rises slightly
			time = 0.09,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 4, y = 0.015 },
				UpperTorso = { rx = 12, ry = -10 },
				Head = { rx = -8 },
				RightUpperArm = { rx = 165, ry = -10 },
				RightLowerArm = { rx = 45 },
				RightHand = { rx = -64.51, ry = -7.93, rz = 16.58 },
				LeftUpperArm = { rx = 80, ry = 15 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact: big downward arc, torso folds forward, blade about 15 deg below horizontal (owner decision, was
			-- -35: unreachable without the blade entering the terrain); arm raised and abducted 20 deg so the pommel
			-- stays off the UpperTorso (Studio at f0a91c9: 0.62)
			time = 0.15,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -8, y = -0.075, z = -0.35 },
				UpperTorso = { rx = -22, ry = 3 },
				Head = { rx = 10 },
				RightUpperArm = { rx = 80, rz = 20 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -57.2, ry = -4.97, rz = -15 },
				LeftUpperArm = { rx = 60, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- overshoot: blade about level (retuned with the contact key; the old key put the tip below the terrain)
			time = 0.21,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -10, y = -0.09, z = -0.4 },
				UpperTorso = { rx = -28, ry = 4 },
				Head = { rx = 14 },
				RightUpperArm = { rx = 75, rz = 20 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -29.91, ry = -2.08, rz = -15 },
				LeftUpperArm = { rx = 45, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- settle (retuned with the contact key)
			time = 0.3,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -8, y = -0.072, z = -0.32 },
				UpperTorso = { rx = -24, ry = 3 },
				Head = { rx = 12 },
				RightUpperArm = { rx = 75, rz = 20 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -41.9, ry = 2.5, rz = -15 },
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
-- that ends at TrailOn, then the release points the staff forward-up at the Hit marker. The send delay of 0.15 s is an
-- accepted owner decision (hitDelay == Hit). One-handed like the axe: the left arm only keys balance poses (no IK, no
-- claim of two-handed shaft contact). Legs are not keyed. The pose is generic per weaponType: it is tuned and tested
-- against a RANGE of staff geometries (tests/shared/WeaponGripCases.luau, staff block), not one model. OFFLINE FK only,
-- not Studio-verified.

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
				RightUpperArm = { rx = 100, rz = 10 },
				RightLowerArm = { rx = 14 },
				RightHand = { rx = -8 },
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
				UpperTorso = { rx = 6 },
				RightUpperArm = { rx = 105, rz = 15 },
				RightLowerArm = { rx = 12 },
				RightHand = { rx = -18 },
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
				UpperTorso = { rx = -8 },
				Head = { rx = 6 },
				RightUpperArm = { rx = 90, rz = 45 },
				RightLowerArm = { rx = 4 },
				RightHand = { rx = -35 },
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
				UpperTorso = { rx = -4 },
				Head = { rx = 3 },
				RightUpperArm = { rx = 85, rz = 10 },
				RightLowerArm = { rx = 10 },
				RightHand = { rx = -20 },
				LeftUpperArm = { rx = 45, ry = 15 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.5, "Linear", "In"),
	},
}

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

MeleePoseData.animations = {
	sword = { MeleePoseData.expand(sword1), MeleePoseData.expand(sword2), MeleePoseData.expand(sword3) },
	axe = { MeleePoseData.expand(axe1), MeleePoseData.expand(axe2) },
	spear = { MeleePoseData.expand(spear1), MeleePoseData.expand(spear2), MeleePoseData.expand(spear3) },
	hammer = { MeleePoseData.expand(hammer1), MeleePoseData.expand(hammer2) },
	dagger = { MeleePoseData.expand(dagger1), MeleePoseData.expand(dagger2), MeleePoseData.expand(dagger3) },
	staff = { MeleePoseData.expand(staff1) },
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
