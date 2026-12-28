--!strict
--[[
	OrcSwordPoses - sword and shield poses of the Orc for the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md). Pure
	pose data, client presentation only; the only require is PoseSample. MeleePoseDriver plays `clips` as variant "orcShield".

	poses    owner-approved key poses, JOINT rotations in the format of MeleePoseData (degrees, studs, Euler order YXZ),
	         made for the Orc sword grip (WeaponGrips.raceOverride, pitch -50). `guard` is the stance they were drawn with;
	         no clip contains it, because a clip leaves and re-enters whatever stands below it.
	blocks   the four blocks by guard direction, the defender's own sides. EldoriaMovementPose shows them
	         while EldoriaBlocking and EldoriaBlockDir are set.
	clips    the four attacks in the order of DirectionalSwing.STEPS (right, left, overhead, thrust). ownsBody: the clip also
	         owns the left arm, the legs and the pelvis (MeleeAnimator, EldoriaRaceGuard, EldoriaMovementPose).

	Keyframes know only Linear and CubicV2, so the easing of the timelines is baked into linear keys every STEP seconds plus
	the times of the timeline and the markers. The two neutral ends cannot be baked: they run CubicV2 InOut. Torso, pelvis,
	head and legs run LEAD seconds ahead of the arms.
]]

local PoseSample = require(script.Parent.PoseSample)

type Poses = { [string]: { [string]: number } }
type Keyframe = { time: number, easing: string, direction: string?, neutral: boolean?, poses: Poses }
type Markers = { TrailOn: number, Hit: number, TrailOff: number, End: number }
export type Clip = {
	name: string,
	description: string,
	ownsBody: boolean,
	markers: Markers,
	keyframes: { Keyframe },
}

local OrcSwordPoses = {}

-- Bump with every edit of poses, timelines or baking (pinned with a checksum in OrcSwordPoseCases).
OrcSwordPoses.POSE_REV = 1
OrcSwordPoses.STEP = 0.04
OrcSwordPoses.LEAD = 0.03
OrcSwordPoses.MARKERS = { TrailOn = 0.48, Hit = 0.6, TrailOff = 0.72, End = 0.95 } :: Markers
OrcSwordPoses.ARM_PARTS = {
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
}
OrcSwordPoses.BODY_PARTS = {
	"LowerTorso",
	"UpperTorso",
	"Head",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}

-- Largest absolute value per field of a key pose; a missing field must be 0. The forearms turn about their own axis, which
-- in these Euler angles shows as ry and rz.
OrcSwordPoses.BOUNDS = {
	LowerTorso = { rx = 20, ry = 35, x = 0.2, y = 1, z = 1 },
	UpperTorso = { rx = 40, ry = 55, rz = 15 },
	Head = { rx = 45, ry = 60, rz = 35 },
	RightUpperArm = { rx = 200, ry = 120, rz = 90 },
	RightLowerArm = { rx = 90, ry = 130, rz = 155 },
	RightHand = { rx = 85, ry = 70, rz = 50 },
	LeftUpperArm = { rx = 90, ry = 140, rz = 84 },
	LeftLowerArm = { rx = 90, ry = 110, rz = 140 },
	LeftHand = {},
	LeftUpperLeg = { rx = 90, ry = 110, rz = 110 },
	LeftLowerLeg = { rx = 110 },
	LeftFoot = { rx = 50, ry = 35, rz = 30 },
	RightUpperLeg = { rx = 90, ry = 110, rz = 110 },
	RightLowerLeg = { rx = 110 },
	RightFoot = { rx = 50, ry = 35, rz = 30 },
} :: Poses

OrcSwordPoses.poses = {
	guard = {
		LowerTorso = { rx = -8, ry = -16, y = -0.5 },
		UpperTorso = { rx = -14, ry = -10 },
		Head = { rx = 18.2, ry = 27.4, rz = 8.6 },
		RightUpperArm = { rx = 19.8, ry = 10.5, rz = 31 },
		RightLowerArm = { rx = 49.7, ry = -124.6, rz = -132.1 },
		RightHand = { rx = -21.7, ry = 0.2, rz = -0.9 },
		LeftUpperArm = { rx = 39.6, ry = -57.6, rz = -64.9 },
		LeftLowerArm = { rx = -45.4, ry = 73, rz = 113.3 },
		LeftHand = {},
		LeftUpperLeg = { rx = 64.5, ry = 25.4, rz = 1.4 },
		LeftLowerLeg = { rx = -60.6 },
		LeftFoot = { rx = 3.4, rz = 2.7 },
		RightUpperLeg = { rx = 47.8, ry = -15.3, rz = 27.6 },
		RightLowerLeg = { rx = -82.5 },
		RightFoot = { rx = 21.4, ry = 7.4, rz = -19 },
	},
	right_w = {
		LowerTorso = { ry = -26, y = -0.5, z = 0.15 },
		UpperTorso = { rx = -4, ry = -34 },
		Head = { rx = 0.1, ry = 57.9, rz = 3.4 },
		RightUpperArm = { rx = 97.1, ry = -9, rz = 4.2 },
		RightLowerArm = { rx = 24.1, ry = -57.5, rz = -32.7 },
		RightHand = { rx = -21.5, ry = -2, rz = 10.5 },
		LeftUpperArm = { rx = 7.9, ry = 13.4, rz = -46.5 },
		LeftLowerArm = { rx = -36.9, ry = 73.3, rz = 116.6 },
		LeftHand = {},
		LeftUpperLeg = { rx = 56.7, ry = 26.5, rz = -8.9 },
		LeftLowerLeg = { rx = -56.4 },
		LeftFoot = { rx = -0.6, rz = 4.9 },
		RightUpperLeg = { rx = 42, ry = -19.8, rz = 20.8 },
		RightLowerLeg = { rx = -71.3 },
		RightFoot = { rx = 27.4, rz = -15.3 },
	},
	right_c = {
		LowerTorso = { rx = -6, ry = 16, y = -0.6, z = -0.3 },
		UpperTorso = { rx = -10, ry = 26, rz = 4 },
		Head = { rx = 8.8, ry = -41.4, rz = -11.1 },
		RightUpperArm = { rx = 63, ry = 36.1, rz = 31.1 },
		RightLowerArm = { rx = 30.3, ry = -54.3, rz = -35 },
		RightHand = { rx = -27.6, ry = -1.1, rz = 4.6 },
		LeftUpperArm = { rx = -41.5, ry = 11.2, rz = -81.5 },
		LeftLowerArm = { rx = -28.3, ry = 63.1, rz = 136.9 },
		LeftHand = {},
		LeftUpperLeg = { rx = 69.4, ry = -5.6, rz = -4 },
		LeftLowerLeg = { rx = -60.7 },
		LeftFoot = { rx = -2.8, rz = 1.2 },
		RightUpperLeg = { rx = 20.7, ry = -36.3, rz = 31.3 },
		RightLowerLeg = { rx = -77.7 },
		RightFoot = { rx = 31.4, ry = 18.8, rz = -19.7 },
	},
	right_f = {
		LowerTorso = { rx = -6, ry = 22, y = -0.6, z = -0.3 },
		UpperTorso = { rx = -12, ry = 38, rz = 4 },
		Head = { rx = 6.5, ry = -59.5, rz = -14.4 },
		RightUpperArm = { rx = 18, ry = 51.1, rz = 62.8 },
		RightLowerArm = { rx = 17, ry = -79.3, rz = -57 },
		RightHand = { rx = -26.6, ry = -8.4, rz = 5.8 },
		LeftUpperArm = { rx = -22.2, ry = -10.9, rz = -71.4 },
		LeftLowerArm = { rx = -37.2, ry = 74.2, rz = 115.1 },
		LeftHand = {},
		LeftUpperLeg = { rx = 69.1, ry = -13.6, rz = -6.1 },
		LeftLowerLeg = { rx = -57.9 },
		LeftFoot = { rx = -5.3, rz = 1.4 },
		RightUpperLeg = { rx = 20.9, ry = -37.1, rz = 31.4 },
		RightLowerLeg = { rx = -81.6 },
		RightFoot = { rx = 27.2, ry = 22.5, rz = -16.9 },
	},
	left_w = {
		LowerTorso = { ry = 18, y = -0.5, z = 0.1 },
		UpperTorso = { rx = -2, ry = 36 },
		Head = { rx = -0.7, ry = -50, rz = -1.5 },
		RightUpperArm = { rx = 145, ry = -88.1, rz = -80.7 },
		RightLowerArm = { rx = 36.2, ry = 13.7, rz = 8.2 },
		RightHand = { rx = -12.4, ry = -1.1, rz = 9.9 },
		LeftUpperArm = { rx = -21.1, ry = -42.8, rz = -61.1 },
		LeftLowerArm = { rx = -38.9, ry = 80, rz = 105.6 },
		LeftHand = {},
		LeftUpperLeg = { rx = 55.5, ry = 5.6, rz = 4.3 },
		LeftLowerLeg = { rx = -43 },
		LeftFoot = { rx = -12.6, rz = -2.5 },
		RightUpperLeg = { rx = 21.5, ry = -38.5, rz = 24.5 },
		RightLowerLeg = { rx = -70.9 },
		RightFoot = { rx = 38.1, ry = 4.9, rz = -19.3 },
	},
	left_c = {
		LowerTorso = { rx = -6, ry = -4, y = -0.6, z = -0.3 },
		UpperTorso = { rx = -10, ry = -10 },
		Head = { rx = 13.7, ry = 14.4, rz = 2.9 },
		RightUpperArm = { rx = 19.1, ry = 37.7, rz = 80.3 },
		RightLowerArm = { rx = 50.8, ry = -21.2, rz = -16.7 },
		RightHand = { rx = -28, ry = -0.3, rz = 1.1 },
		LeftUpperArm = { rx = 16.9, ry = -31.4, rz = -41.3 },
		LeftLowerArm = { rx = -32.5, ry = 68.6, rz = 126.1 },
		LeftHand = {},
		LeftUpperLeg = { rx = 67.7, ry = -2.4, rz = -12.9 },
		LeftLowerLeg = { rx = -70.7 },
		LeftFoot = { rx = 8.4, rz = 5.8 },
		RightUpperLeg = { rx = 29.4, ry = -31.3, rz = 32 },
		RightLowerLeg = { rx = -72.4 },
		RightFoot = { rx = 33, ry = 7.5, rz = -27.2 },
	},
	left_f = {
		LowerTorso = { rx = -6, ry = -18, y = -0.6, z = -0.25 },
		UpperTorso = { rx = -10, ry = -30 },
		Head = { rx = 10.3, ry = 49, rz = 9.4 },
		RightUpperArm = { rx = 34, ry = 30.1, rz = 63.8 },
		RightLowerArm = { rx = 45, ry = 5.5, rz = 3.9 },
		RightHand = { rx = -28, rz = 0.1 },
		LeftUpperArm = { rx = -38, ry = 40.5, rz = -78.9 },
		LeftLowerArm = { rx = -29.5, ry = 61.7, rz = 137.6 },
		LeftHand = {},
		LeftUpperLeg = { rx = 65.4, ry = 2.3, rz = -18.1 },
		LeftLowerLeg = { rx = -72.5 },
		LeftFoot = { rx = 11.8, rz = 9.3 },
		RightUpperLeg = { rx = 36.7, ry = -19.4, rz = 31.2 },
		RightLowerLeg = { rx = -75.5 },
		RightFoot = { rx = 32.5, ry = 4.5, rz = -25.6 },
	},
	over_w = {
		LowerTorso = { rx = 4, ry = -6, y = -0.35 },
		UpperTorso = { rx = 9, ry = -14 },
		Head = { rx = -14.4, ry = 20.6, rz = -3.6 },
		RightUpperArm = { rx = 129.4, ry = 8.3, rz = 2.8 },
		RightLowerArm = { rx = 13.2, ry = -8.4, rz = -1.9 },
		RightHand = { rx = 15.1, ry = -1.1, rz = -8.1 },
		LeftUpperArm = { rx = 8.4, ry = -34.5, rz = -46.1 },
		LeftLowerArm = { rx = -39.8, ry = 85.8, rz = 96.5 },
		LeftHand = {},
		LeftUpperLeg = { rx = 43.1, ry = 9.5, rz = -6.1 },
		LeftLowerLeg = { rx = -45.6 },
		LeftFoot = { rx = -1.6, rz = 3.5 },
		RightUpperLeg = { rx = 23.2, ry = -26.6, rz = 26.5 },
		RightLowerLeg = { rx = -63.8 },
		RightFoot = { rx = 23.5, ry = 4.8, rz = -19.3 },
	},
	over_v = {
		LowerTorso = { rx = -3, y = -0.5, z = -0.2 },
		UpperTorso = { rx = -6 },
		Head = { rx = 7 },
		RightUpperArm = { rx = 132.5, ry = -59.1, rz = -27.2 },
		RightLowerArm = { rx = 32.2, ry = -56, rz = -38.3 },
		RightHand = { rx = -26.9, ry = -2, rz = 8.2 },
		LeftUpperArm = { rx = 28.6, ry = -59.7, rz = -64.1 },
		LeftLowerArm = { rx = -38.8, ry = 100.7, rz = 73.2 },
		LeftHand = {},
		LeftUpperLeg = { rx = 60.1, ry = 4.2, rz = -5.7 },
		LeftLowerLeg = { rx = -56.4 },
		LeftFoot = { rx = -0.9, rz = 3.3 },
		RightUpperLeg = { rx = 26.5, ry = -28.3, rz = 30.9 },
		RightLowerLeg = { rx = -73.5 },
		RightFoot = { rx = 27.8, ry = 10.9, rz = -22.7 },
	},
	over_c = {
		LowerTorso = { rx = -12, ry = 8, y = -0.75, z = -0.5 },
		UpperTorso = { rx = -26, ry = 14 },
		Head = { rx = 31.7, ry = -25.9, rz = -12.8 },
		RightUpperArm = { rx = 74.7, ry = 9.5, rz = 23 },
		RightLowerArm = { rx = 43.4, ry = -19.2, rz = -13.4 },
		RightHand = { rx = -25.7, ry = -2.6, rz = 11.6 },
		LeftUpperArm = { rx = -7.5, ry = -49.8, rz = -75.8 },
		LeftLowerArm = { rx = -28.3, ry = 65.4, rz = 134 },
		LeftHand = {},
		LeftUpperLeg = { rx = 82.7, ry = -28.6, rz = -31.6 },
		LeftLowerLeg = { rx = -75.4 },
		LeftFoot = { rx = 3.6, rz = 4.3 },
		RightUpperLeg = { rx = 26.6, ry = -30.7, rz = 36.8 },
		RightLowerLeg = { rx = -83.4 },
		RightFoot = { rx = 31.1, ry = 26.1, rz = -21.3 },
	},
	over_f = {
		LowerTorso = { rx = -14, ry = 8, y = -0.85, z = -0.5 },
		UpperTorso = { rx = -32, ry = 16 },
		Head = { rx = 36.5, ry = -30.1, rz = -17.5 },
		RightUpperArm = { rx = 45.5, ry = -6.5, rz = -12.9 },
		RightLowerArm = { rx = 46.7, ry = -33, rz = -25.3 },
		RightHand = { rx = -19.1, ry = -1.7, rz = 10.1 },
		LeftUpperArm = { rx = 57.6, ry = -66.5, rz = -69.1 },
		LeftLowerArm = { rx = -32.2, ry = 64.8, rz = 131.5 },
		LeftHand = {},
		LeftUpperLeg = { rx = 85.8, ry = -103.1, rz = -106.1 },
		LeftLowerLeg = { rx = -82 },
		LeftFoot = { rx = 4.9, rz = 4.6 },
		RightUpperLeg = { rx = 30.5, ry = -27.5, rz = 40.3 },
		RightLowerLeg = { rx = -90.3 },
		RightFoot = { rx = 31.8, ry = 30.3, rz = -20.3 },
	},
	thrust_w = {
		LowerTorso = { rx = -4, ry = -28, y = -0.6, z = 0.25 },
		UpperTorso = { rx = -10, ry = -28 },
		Head = { rx = 7.1, ry = 56.6, rz = 10.2 },
		RightUpperArm = { rx = -4.7, ry = 0.6, rz = 83.5 },
		RightLowerArm = { rx = 48.4, ry = -107.9, rz = -113.4 },
		RightHand = { rx = -7, ry = 1.7, rz = -27.2 },
		LeftUpperArm = { rx = 49, ry = 19, rz = -27.6 },
		LeftLowerArm = { rx = -51.5, ry = 50.3, rz = 136.7 },
		LeftHand = {},
		LeftUpperLeg = { rx = 66.2, ry = 26.3, rz = -7.6 },
		LeftLowerLeg = { rx = -59.2 },
		LeftFoot = { rx = -3.8, rz = 5.2 },
		RightUpperLeg = { rx = 52.6, ry = -24, rz = 16.9 },
		RightLowerLeg = { rx = -81.1 },
		RightFoot = { rx = 30.5, rz = -12.6 },
	},
	thrust_c = {
		LowerTorso = { rx = -6, ry = 28, y = -0.75, z = -0.8 },
		UpperTorso = { rx = -8, ry = 30 },
		Head = { rx = 8.5, ry = -52.7, rz = -8.6 },
		RightUpperArm = { rx = 60.5, ry = -37.8, rz = -1.6 },
		RightLowerArm = { rx = 26.5, ry = -33, rz = -16.2 },
		RightHand = { rx = -18.8, ry = -2, rz = 12 },
		LeftUpperArm = { rx = -18.8, ry = -34.6, rz = -56.2 },
		LeftLowerArm = { rx = -44.3, ry = 76.4, rz = 109.2 },
		LeftHand = {},
		LeftUpperLeg = { rx = 75.5, ry = -47.2, rz = -30.7 },
		LeftLowerLeg = { rx = -69.7 },
		LeftFoot = { rx = -2, rz = 5.5 },
		RightUpperLeg = { rx = -0.4, ry = -61.3, rz = 41.4 },
		RightLowerLeg = { rx = -55.2 },
		RightFoot = { rx = 26.2, ry = 31.4, rz = -23.9 },
	},
} :: { [string]: Poses }

OrcSwordPoses.blocks = {
	right = {
		LowerTorso = { rx = -2, ry = -14, x = -0.1, y = -0.55 },
		UpperTorso = { rx = -8, ry = -18 },
		Head = { rx = 7.9, ry = 4, rz = 0.1 },
		RightUpperArm = { rx = 99, ry = -76.7, rz = -75.9 },
		RightLowerArm = { rx = 17, ry = -3.6, rz = -1 },
		RightHand = { rx = 7.4, ry = 0.9, rz = 14.2 },
		LeftUpperArm = { rx = 32.5, ry = -26.2, rz = -30.1 },
		LeftLowerArm = { rx = -34.5, ry = 68.3, rz = 125.1 },
		LeftHand = {},
		LeftUpperLeg = { rx = 61.8, ry = 32.9, rz = 4.5 },
		LeftLowerLeg = { rx = -66.4 },
		LeftFoot = { rx = 6.3, rz = -1.2 },
		RightUpperLeg = { rx = 36.3, ry = -18.8, rz = 28.6 },
		RightLowerLeg = { rx = -68.1 },
		RightFoot = { rx = 29.9, rz = -23.9 },
	},
	left = {
		LowerTorso = { rx = -4, ry = 10, x = 0.1, y = -0.6 },
		UpperTorso = { rx = -12, ry = 14 },
		Head = { rx = 13.9, ry = 1, rz = 1.2 },
		RightUpperArm = { rx = -55.9, ry = -115.4, rz = 89.8 },
		RightLowerArm = { rx = 31.8, ry = -114.5, rz = -130.9 },
		RightHand = { rx = 21, ry = -2.8, rz = -15.2 },
		LeftUpperArm = { rx = 82, ry = -100.1, rz = -71.8 },
		LeftLowerArm = { rx = -36.8, ry = 74.2, rz = 115.3 },
		LeftHand = {},
		LeftUpperLeg = { rx = 66.8, ry = 27.7, rz = 8.6 },
		LeftLowerLeg = { rx = -58.4 },
		LeftFoot = { rx = -4.8, rz = -2 },
		RightUpperLeg = { rx = 26.2, ry = -40.5, rz = 22.7 },
		RightLowerLeg = { rx = -70.3 },
		RightFoot = { rx = 45, rz = -23.3 },
	},
	overhead = {
		LowerTorso = { rx = 2, y = -0.6 },
		UpperTorso = { rx = 2, rz = -4 },
		Head = { rx = -8, ry = -0.6, rz = 4 },
		RightUpperArm = { rx = 151.3, ry = -95, rz = -45.2 },
		RightLowerArm = { rx = 26, ry = 17.7, rz = 8 },
		RightHand = { rx = 12.4, ry = 0.7, rz = 6.9 },
		LeftUpperArm = { rx = 28.5, ry = -92.3, rz = -77.4 },
		LeftLowerArm = { rx = -38, ry = 103.6, rz = 68.5 },
		LeftHand = {},
		LeftUpperLeg = { rx = 61.6, ry = 17.6, rz = -2.7 },
		LeftLowerLeg = { rx = -63.3 },
		LeftFoot = { rx = -0.2, rz = 0.6 },
		RightUpperLeg = { rx = 25.3, ry = -26.5, rz = 28 },
		RightLowerLeg = { rx = -71.6 },
		RightFoot = { rx = 41.7, rz = -23.8 },
	},
	thrust = {
		LowerTorso = { rx = -6, ry = -12, y = -0.85 },
		UpperTorso = { rx = -18, ry = -8 },
		Head = { rx = 20.7, ry = 21.4, rz = 7.7 },
		RightUpperArm = { rx = -23.4, ry = -44.4, rz = 45.4 },
		RightLowerArm = { rx = 20.6, ry = -122.4, rz = -151 },
		RightHand = { rx = -18.9, ry = -3.3, rz = 19.5 },
		LeftUpperArm = { rx = 64.6, ry = -118.5, rz = -83.3 },
		LeftLowerArm = { rx = -28.5, ry = 89.9, rz = 90.1 },
		LeftHand = {},
		LeftUpperLeg = { rx = 82.1, ry = 2.4, rz = -20.1 },
		LeftLowerLeg = { rx = -82.7 },
		LeftFoot = { rx = 5.6, rz = 5 },
		RightUpperLeg = { rx = 47.4, ry = -5.5, rz = 43.7 },
		RightLowerLeg = { rx = -101.3 },
		RightFoot = { rx = 34.2, ry = 11.3, rz = -24 },
	},
} :: { [string]: Poses }

-- One key of a timeline: the easing runs from it to the next key; nil = smooth.
type Key = { time: number, pose: string, ease: string? }
-- Between the neutral ends (0 and End). The thrust stays at its contact pose until TrailOff.
local TIMELINES: { { name: string, description: string, keys: { Key } } } = {
	{
		name = "orc_right",
		description = "cut from the right",
		keys = {
			{ time = 0.4, pose = "right_w", ease = "lin" },
			{ time = 0.48, pose = "right_w", ease = "inn" },
			{ time = 0.6, pose = "right_c", ease = "lin" },
			{ time = 0.72, pose = "right_f" },
		},
	},
	{
		name = "orc_left",
		description = "cut from the left",
		keys = {
			{ time = 0.4, pose = "left_w", ease = "lin" },
			{ time = 0.48, pose = "left_w", ease = "inn" },
			{ time = 0.6, pose = "left_c", ease = "lin" },
			{ time = 0.72, pose = "left_f" },
		},
	},
	{
		name = "orc_overhead",
		description = "cut from above",
		keys = {
			{ time = 0.38, pose = "over_w", ease = "lin" },
			{ time = 0.45, pose = "over_w", ease = "inn" },
			{ time = 0.53, pose = "over_v", ease = "lin" },
			{ time = 0.6, pose = "over_c", ease = "out" },
			{ time = 0.72, pose = "over_f" },
		},
	},
	{
		name = "orc_thrust",
		description = "thrust",
		keys = {
			{ time = 0.4, pose = "thrust_w", ease = "lin" },
			{ time = 0.48, pose = "thrust_w", ease = "inn" },
			{ time = 0.6, pose = "thrust_c", ease = "lin" },
			{ time = 0.7, pose = "thrust_c", ease = "lin" },
			{ time = 0.72, pose = "thrust_c" },
		},
	},
}

local function eased(ease: string?, u: number): number
	if ease == "lin" then
		return u
	elseif ease == "inn" then
		return u * u
	elseif ease == "out" then
		return 1 - (1 - u) * (1 - u)
	end
	return u * u * (3 - 2 * u)
end

-- Pose of a part at a time of the timeline, held outside its keys.
local function poseAt(keys: { Key }, part: string, time: number): any
	local from, to = keys[1], keys[1]
	for _, key in ipairs(keys) do
		to = key
		if key.time > time then
			break
		end
		from = key
	end
	local a = PoseSample.fullPose(OrcSwordPoses.poses[from.pose][part])
	if from == to or from.pose == to.pose or time <= from.time then
		return a
	end
	local u = eased(from.ease, (time - from.time) / (to.time - from.time))
	return PoseSample.lerp(a, PoseSample.fullPose(OrcSwordPoses.poses[to.pose][part]), u)
end

local function rounded(time: number): number
	return math.round(time * 1e4) / 1e4
end

-- Sorted key times: the timeline, the markers, and every STEP between them unless one of those is right beside it.
local function bakeTimes(keys: { Key }): { number }
	local markers = OrcSwordPoses.MARKERS
	local times = { markers.TrailOn, markers.Hit, markers.TrailOff }
	for _, key in ipairs(keys) do
		if not table.find(times, key.time) then
			table.insert(times, key.time)
		end
	end
	local exact = table.clone(times)
	local first, last = keys[1].time, keys[#keys].time
	for index = 1, math.floor((last - first) / OrcSwordPoses.STEP) do
		local time = rounded(first + index * OrcSwordPoses.STEP)
		local free = time < last
		for _, other in ipairs(exact) do
			free = free and math.abs(other - time) >= OrcSwordPoses.STEP / 4
		end
		if free then
			table.insert(times, time)
		end
	end
	table.sort(times)
	return times
end

local function neutral(time: number): Keyframe
	local poses: Poses = {}
	for part in pairs(OrcSwordPoses.BOUNDS) do
		poses[part] = {}
	end
	return { time = time, easing = "CubicV2", direction = "InOut", neutral = true, poses = poses }
end

local function bake(keys: { Key }): { Keyframe }
	local byTime: { [number]: Keyframe } = {}
	local keyframes = { neutral(0), neutral(OrcSwordPoses.MARKERS.End) }
	local times = bakeTimes(keys)
	local function add(parts: { string }, lead: number)
		for index, time in ipairs(times) do
			local at = rounded(time - lead)
			local keyframe = byTime[at]
			if not keyframe then
				keyframe = { time = at, easing = "Linear", poses = {} }
				byTime[at] = keyframe
				table.insert(keyframes, keyframe)
			end
			if index == #times then -- on the way back to the neutral end; only the last key of a group is one
				keyframe.easing, keyframe.direction = "CubicV2", "InOut"
			end
			for _, part in ipairs(parts) do
				keyframe.poses[part] = poseAt(keys, part, time)
			end
		end
	end
	add(OrcSwordPoses.ARM_PARTS, 0)
	add(OrcSwordPoses.BODY_PARTS, OrcSwordPoses.LEAD)
	table.sort(keyframes, function(a, b)
		return a.time < b.time
	end)
	return keyframes
end

OrcSwordPoses.clips = {} :: { Clip }
for index, timeline in ipairs(TIMELINES) do
	OrcSwordPoses.clips[index] = {
		name = timeline.name,
		description = timeline.description,
		ownsBody = true,
		markers = table.clone(OrcSwordPoses.MARKERS),
		keyframes = bake(timeline.keys),
	}
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function checkPoses(errors: { string }, path: string, poses: any)
	for part, bounds in pairs(OrcSwordPoses.BOUNDS) do
		if type(poses[part]) ~= "table" then
			table.insert(errors, path .. "." .. part .. " is missing")
			continue
		end
		for field, value in pairs(poses[part]) do
			if not table.find(PoseSample.FIELDS, field) then
				table.insert(errors, path .. "." .. part .. " has the unknown field " .. tostring(field))
			elseif not finite(value) or math.abs(value) > (bounds[field] or 0) then
				table.insert(errors, path .. "." .. part .. "." .. field .. " is out of bounds")
			end
		end
	end
	for part in pairs(poses) do
		if not OrcSwordPoses.BOUNDS[part] then
			table.insert(errors, path .. " has the unknown part " .. tostring(part))
		end
	end
end

-- Problems of a set of key poses (`poses` or `blocks`), sorted; empty = valid.
function OrcSwordPoses.validatePoses(set: { [string]: any }): { string }
	local errors: { string } = {}
	for name, poses in pairs(set) do
		checkPoses(errors, name, poses)
	end
	table.sort(errors)
	return errors
end

-- Problems of a clip, sorted; empty = valid.
function OrcSwordPoses.validateClip(clip: any): { string }
	local errors: { string } = {}
	local function check(ok: boolean, text: string)
		if not ok then
			table.insert(errors, tostring(clip.name) .. ": " .. text)
		end
	end
	check(clip.ownsBody == true, "ownsBody is not set")
	local keyframes = clip.keyframes
	local previous, lastEasing = -1, {}
	local armAt: { [number]: boolean } = {}
	for index, keyframe in ipairs(keyframes) do
		local at = "keyframe " .. index
		check(finite(keyframe.time) and keyframe.time > previous, at .. " time does not ascend")
		previous = keyframe.time
		local isEnd = index == 1 or index == #keyframes
		check((keyframe.neutral == true) == isEnd, at .. " neutral flag")
		check(
			keyframe.easing == "Linear" or (keyframe.easing == "CubicV2" and keyframe.direction == "InOut"),
			at .. " easing"
		)
		for part, pose in pairs(keyframe.poses) do
			check(OrcSwordPoses.BOUNDS[part] ~= nil, at .. " unknown part " .. tostring(part))
			for field, value in pairs(pose) do
				check(table.find(PoseSample.FIELDS, field) ~= nil and finite(value), at .. " " .. part)
				check(not isEnd or value == 0, at .. " " .. part .. " is not neutral")
			end
			if index < #keyframes then
				lastEasing[part] = keyframe.easing
			end
		end
		armAt[keyframe.time] = keyframe.poses.RightUpperArm ~= nil
	end
	for part in pairs(OrcSwordPoses.BOUNDS) do
		check(lastEasing[part] == "CubicV2", part .. " does not ease back to the neutral end")
		check(keyframes[1].poses[part] ~= nil and keyframes[#keyframes].poses[part] ~= nil, part .. " ends")
	end
	for name, time in pairs(OrcSwordPoses.MARKERS) do
		check(clip.markers[name] == time, "marker " .. name .. " moved")
		check(armAt[time] == true, "marker " .. name .. " has no key")
	end
	check(keyframes[1].time == 0 and previous == OrcSwordPoses.MARKERS.End, "does not run from 0 to End")
	table.sort(errors)
	return errors
end

-- Problems of everything in this module; empty = valid.
function OrcSwordPoses.validate(): { string }
	local errors = OrcSwordPoses.validatePoses(OrcSwordPoses.poses)
	for _, set in ipairs({ OrcSwordPoses.validatePoses(OrcSwordPoses.blocks) }) do
		table.move(set, 1, #set, #errors + 1, errors)
	end
	for _, clip in ipairs(OrcSwordPoses.clips) do
		local found = OrcSwordPoses.validateClip(clip)
		table.move(found, 1, #found, #errors + 1, errors)
	end
	if #OrcSwordPoses.clips ~= 4 then
		table.insert(errors, "not four clips")
	end
	return errors
end

return OrcSwordPoses
