--!strict
--[[
	DirectionalPoseData - the four attack clips of the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md) as pure pose
	data. Client presentation only. MeleePoseDriver plays them as weapon type WEAPON_TYPE; MeleePoseData.animations and
	POSE_REV do not know them. Format, part names, signs and easing are the ones of MeleePoseData.

	Shape of every clip: 0 - 0.20 s linear to about 70 % of the wind-up (torso ahead of the arm), 0.20 - 0.48 s linear on to
	the wind-up key, so the sword never stops before the strike; strike 0.48 - 0.60 s, then follow-through and recovery.
	Hit is the end of the server's wind-up (DirectionalMeleeRules.WINDUP). A clip plays 1:1, its time is never stretched.

	The numbers come from an offline solver (not in the repository) on the R15 model of tests/shared/WeaponGripCases.luau
	with the -70 deg sword grip. The contact, follow-through and settle keys of the three cuts start from sword_1 - sword_3.
	Changing one torso or right-arm key alone breaks a cut: see tests/shared/DirectionalPoseCases.luau. NOT seen in Studio.

	guards: the sword arm of the four guards (EldoriaMovementPose, block layer), from an offline solver of the same kind on the
	block body and the measured bodies of tests/shared/BowRigs.luau. The sides are the DEFENDER's own: guard "left" stops the
	attack "right" (DirectionalMeleeRules). The upper arm is in ROOT space, elbow and wrist are joint rotations; torso, head
	and left arm stay in the race's stance.
]]

local DirectionalMeleeRules = require(script.Parent.DirectionalMeleeRules)
local MeleePoseData = require(script.Parent.MeleePoseData)

type Animation = MeleePoseData.Animation
type Keyframe = MeleePoseData.Keyframe

local DirectionalPoseData = {}

DirectionalPoseData.WEAPON_TYPE = "swordDirectional"
-- Bump with every edit of the clips (pinned with a checksum in DirectionalPoseCases); the swing path log shows it.
DirectionalPoseData.POSE_REV = 1
-- The same for `guards`, with a checksum of its own.
DirectionalPoseData.GUARD_REV = 1
-- The shortest swing interval, and the time MeleePoseDriver fades out after End: the next swing starts from rest.
DirectionalPoseData.MAX_LENGTH = DirectionalMeleeRules.WINDUP + DirectionalMeleeRules.SWING_RECOVERY
DirectionalPoseData.FADE_OUT = 0.08

local MARKERS = { TrailOn = 0.48, Hit = 0.6, TrailOff = 0.72, End = 0.87 }

local function neutral(time: number): Keyframe
	return { time = time, easing = "Linear", neutral = true }
end

local right: Animation = {
	name = "directional_right",
	description = "cut from the right to the lower left",
	markers = MARKERS,
	keyframes = {
		neutral(0),
		{ -- most of the way back, torso ahead of the arm
			time = 0.2,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 1.7, ry = -7.6, z = -0.043 },
				UpperTorso = { rx = -0.3, ry = -25.3 },
				Head = { ry = 23.8 },
				RightUpperArm = { rx = 70.1, ry = -14.3, rz = -26.8 },
				RightLowerArm = { rx = 59.8 },
				RightHand = { rx = -12, ry = -26.4, rz = 17 },
				LeftUpperArm = { rx = 27.3, ry = 19.3, rz = -2.6 },
				LeftLowerArm = { rx = 27.2 },
			},
		},
		{ -- wind-up: sword out to the right, fist beside the shoulder, torso turned right
			time = 0.48,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 2, ry = -9, z = -0.05 },
				UpperTorso = { rx = -0.3, ry = -29.8 },
				Head = { ry = 35 },
				RightUpperArm = { rx = 65.6, ry = -15.6, rz = -34.1 },
				RightLowerArm = { rx = 81.8 },
				RightHand = { rx = -14.6, ry = -40.1, rz = 26.8 },
				LeftUpperArm = { rx = 40, ry = 30 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact
			time = 0.6,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -1, ry = 8, y = -0.002, z = -0.182 },
				UpperTorso = { rx = -4.8, ry = 10.5 },
				Head = { rx = 2, ry = -17 },
				RightUpperArm = { rx = 77.2, ry = 2.1, rz = 21.5 },
				RightLowerArm = { rx = 15.6 },
				RightHand = { rx = -41.8, ry = -5.4, rz = -30.5 },
				LeftUpperArm = { rx = 20, rz = -35 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- follow-through
			time = 0.65,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -2.4, ry = 9.5, z = -0.181 },
				UpperTorso = { rx = -1.3, ry = 18.8 },
				Head = { rx = 1, ry = -25 },
				RightUpperArm = { rx = 61.2, ry = 13.3, rz = 23.3 },
				RightLowerArm = { rx = 7.4 },
				RightHand = { rx = -52.3, ry = 22.9, rz = -26.1 },
				LeftUpperArm = { rx = 15, rz = -40 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.72,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -1.4, ry = 10.8, y = 0.002, z = -0.198 },
				UpperTorso = { ry = 25.8 },
				Head = { ry = -33 },
				RightUpperArm = { rx = 55.9, ry = 25.5, rz = 21.6 },
				RightLowerArm = { rx = 7.6 },
				RightHand = { rx = -52, ry = 39.9, rz = -24.6 },
				LeftUpperArm = { rx = 15, rz = -30 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.87),
	},
}

local left: Animation = {
	name = "directional_left",
	description = "backhand cut from the left to the lower right",
	markers = MARKERS,
	keyframes = {
		neutral(0),
		{ -- most of the way back, torso ahead of the arm
			time = 0.2,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 1.7, ry = 12.7, z = -0.043 },
				UpperTorso = { rx = 4.5, ry = 27.7, rz = -0.2 },
				Head = { rx = -2.1, ry = -29.2, rz = -0.2 },
				RightUpperArm = { rx = 92.5, ry = 9.6, rz = -13 },
				RightLowerArm = { rx = 14.4 },
				RightHand = { rx = -32.5, ry = 14.9, rz = -15.6 },
				LeftUpperArm = { rx = -6.8, ry = -0.5, rz = -16.9 },
				LeftLowerArm = { rx = 20.4 },
			},
		},
		{ -- wind-up: arm across the chest, sword out to the left, torso turned left
			time = 0.48,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 2, ry = 15, z = -0.05 },
				UpperTorso = { rx = 5.3, ry = 32.6 },
				Head = { rx = -3, ry = -43 },
				RightUpperArm = { rx = 98.9, ry = 15.9, rz = -17.3 },
				RightLowerArm = { rx = 15 },
				RightHand = { rx = -45.6, ry = 28.4, rz = -29.3 },
				LeftUpperArm = { rx = -10, rz = -25 },
				LeftLowerArm = { rx = 30 },
			},
		},
		{ -- contact
			time = 0.6,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -2, ry = -2.2, y = -0.021, z = -0.324 },
				UpperTorso = { rx = -10.6, ry = -22.4 },
				Head = { rx = 5, ry = 22 },
				RightUpperArm = { rx = 56.4, ry = 11.3, rz = 0.5 },
				RightLowerArm = { rx = 16.5 },
				RightHand = { rx = -40.1, ry = 45 },
				LeftUpperArm = { rx = 25, rz = -30 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- follow-through
			time = 0.65,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -2.6, ry = -3.6, y = -0.021, z = -0.323 },
				UpperTorso = { rx = -13, ry = -25.3 },
				Head = { rx = 7, ry = 26 },
				RightUpperArm = { rx = 66.2, ry = 3.6, rz = -1.9 },
				RightLowerArm = { rx = 8.7 },
				RightHand = { rx = -45.7, ry = 42.3, rz = -18.8 },
				LeftUpperArm = { rx = 30, rz = -35 },
				LeftLowerArm = { rx = 25 },
			},
		},
		{ -- settle
			time = 0.72,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -2.8, ry = -5, y = -0.022, z = -0.325 },
				UpperTorso = { rx = -12.5, ry = -33.9 },
				Head = { rx = 6, ry = 35 },
				RightUpperArm = { rx = 66.3, ry = -11.8, rz = 9.5 },
				RightLowerArm = { rx = 15.5 },
				RightHand = { rx = -61.1, ry = 41.4, rz = -16.5 },
				LeftUpperArm = { rx = 25, rz = -25 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.87),
	},
}

local overhead: Animation = {
	name = "directional_overhead",
	description = "overhead chop",
	markers = MARKERS,
	keyframes = {
		neutral(0),
		{ -- most of the way back, torso ahead of the arm
			time = 0.2,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 0.9, ry = 1.7, z = -0.017 },
				UpperTorso = { rx = 4.8, ry = 1.3 },
				Head = { rx = -2, ry = -2 },
				RightUpperArm = { rx = 137.6, ry = -12.5, rz = -12.7 },
				RightLowerArm = { rx = 13.9 },
				RightHand = { rx = -24.3, ry = -1.9, rz = 8.5 },
				LeftUpperArm = { rx = 54.4, ry = 7.1, rz = -4.1 },
				LeftLowerArm = { rx = 27.2 },
			},
		},
		{ -- wind-up: arm up, blade tilted back behind the head
			time = 0.48,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 1, ry = 2, z = -0.02 },
				UpperTorso = { rx = 5.7, ry = 1.5 },
				Head = { rx = -3, ry = -3 },
				RightUpperArm = { rx = 165.1, ry = -11.5, rz = -11.8 },
				RightLowerArm = { rx = 14.3 },
				RightHand = { rx = -35.5, ry = -4.4, rz = 13.5 },
				LeftUpperArm = { rx = 80, ry = 15 },
				LeftLowerArm = { rx = 40 },
			},
		},
		{ -- contact
			time = 0.6,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -5.6, ry = 5.2, y = -0.054, z = -0.233 },
				UpperTorso = { rx = -26.6, ry = 14 },
				Head = { rx = 13, ry = -17 },
				RightUpperArm = { rx = 102.4, ry = 10.3, rz = 20.4 },
				RightLowerArm = { rx = 15.1 },
				RightHand = { rx = -50, ry = -4.2, rz = 5.4 },
				LeftUpperArm = { rx = 60, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- follow-through
			time = 0.65,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -1.1, ry = 4.8, y = -0.066, z = -0.288 },
				UpperTorso = { rx = -29.2, ry = 13 },
				Head = { rx = 15, ry = -16 },
				RightUpperArm = { rx = 91.5, ry = 0.9, rz = 13.6 },
				RightLowerArm = { rx = 8 },
				RightHand = { rx = -62, ry = 23.3, rz = -1.2 },
				LeftUpperArm = { rx = 45, ry = 20 },
				LeftLowerArm = { rx = 20 },
			},
		},
		{ -- settle
			time = 0.72,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -0.6, ry = 5.5, y = -0.062, z = -0.323 },
				UpperTorso = { rx = -26.2, ry = 21.7 },
				Head = { rx = 13, ry = -24 },
				RightUpperArm = { rx = 89.1, ry = 6, rz = 16.8 },
				RightLowerArm = { rx = 7 },
				RightHand = { rx = -63.7, ry = 21.2, rz = 5.1 },
				LeftUpperArm = { rx = 45, ry = 15 },
				LeftLowerArm = { rx = 25 },
			},
		},
		neutral(0.87),
	},
}

local thrust: Animation = {
	name = "directional_thrust",
	description = "straight thrust",
	markers = MARKERS,
	keyframes = {
		neutral(0),
		{ -- most of the way back, torso ahead of the arm
			time = 0.2,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 0.9, ry = -8.5, z = 0.068 },
				UpperTorso = { rx = 6.6, ry = -20.8, rz = 0.2 },
				Head = { rx = -2.7, ry = 21.1, rz = 0.2 },
				RightUpperArm = { rx = -17.1, ry = 10.4, rz = 33.4 },
				RightLowerArm = { rx = 49.9 },
				RightHand = { rx = 16.5, ry = -14.5, rz = -21.2 },
				LeftUpperArm = { rx = 34, ry = -6.2, rz = 1.2 },
				LeftLowerArm = { rx = 23.8 },
			},
		},
		{ -- wind-up: fist drawn back beside the hip, point forward, torso turned right
			time = 0.48,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 1, ry = -10, z = 0.08 },
				UpperTorso = { rx = 7.7, ry = -24.5 },
				Head = { rx = -4, ry = 31 },
				RightUpperArm = { rx = -59.7, ry = -11.7, rz = 57.7 },
				RightLowerArm = { rx = 67.3 },
				RightHand = { rx = 22, ry = -23.7, rz = -33.2 },
				LeftUpperArm = { rx = 50, ry = -10 },
				LeftLowerArm = { rx = 35 },
			},
		},
		{ -- contact
			time = 0.6,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -3, ry = 8, y = -0.05, z = -0.32 },
				UpperTorso = { rx = -16.6, ry = 28.9 },
				Head = { rx = 8, ry = -33 },
				RightUpperArm = { rx = 63.8, ry = -13.2, rz = 32.9 },
				RightLowerArm = { rx = 29.6 },
				RightHand = { rx = -50.9, ry = 29.5, rz = 8.3 },
				LeftUpperArm = { rx = -15, rz = -20 },
				LeftLowerArm = { rx = 35 },
			},
		},
		{ -- follow-through
			time = 0.65,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -3, ry = 9, y = -0.05, z = -0.34 },
				UpperTorso = { rx = -10.1, ry = 29.1 },
				Head = { rx = 5, ry = -34 },
				RightUpperArm = { rx = 83.1, ry = -11.3, rz = 7.5 },
				RightLowerArm = { rx = 11.1 },
				RightHand = { rx = -64.1, ry = 2.6, rz = 1.2 },
				LeftUpperArm = { rx = -20, rz = -20 },
				LeftLowerArm = { rx = 35 },
			},
		},
		{ -- settle
			time = 0.72,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -2, ry = 7, y = -0.04, z = -0.3 },
				UpperTorso = { rx = -4.9, ry = 24.2 },
				Head = { rx = 2, ry = -28 },
				RightUpperArm = { rx = 76.3, ry = -10.6, rz = 8.5 },
				RightLowerArm = { rx = 21.2 },
				RightHand = { rx = -63.9, ry = 0.9, rz = -0.2 },
				LeftUpperArm = { rx = -10, rz = -18 },
				LeftLowerArm = { rx = 30 },
			},
		},
		neutral(0.87),
	},
}

-- In the order of DirectionalSwing.STEPS.
DirectionalPoseData.clips = {
	MeleePoseData.expand(right),
	MeleePoseData.expand(left),
	MeleePoseData.expand(overhead),
	MeleePoseData.expand(thrust),
} :: { Animation }

-- The overhead clip while a shield is worn: the key poses of sword_3_shield (MeleePoseData) in the times of this prototype.
-- No left-arm keys, small torso turn.
local overheadShield: Animation = {
	name = "directional_overhead_shield",
	description = "overhead chop from behind a shield",
	markers = MARKERS,
	keyframes = {
		neutral(0),
		{ -- most of the way back, torso ahead of the arm
			time = 0.2,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 0.9, ry = 1.7, z = -0.017 },
				UpperTorso = { rx = 6.9, ry = -4.4 },
				Head = { rx = -3.1, ry = 3.6 },
				RightUpperArm = { rx = 87.9, ry = -27.4, rz = -19.1 },
				RightLowerArm = { rx = 72.9 },
				RightHand = { rx = 10, ry = -16.6, rz = -5.4 },
			},
		},
		{ -- chamber: hand beside the head, elbow folded, blade hanging down behind the shoulder
			time = 0.48,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = 1, ry = 2, z = -0.02 },
				UpperTorso = { rx = 8, ry = -5.1 },
				Head = { rx = -4.4, ry = 5.1 },
				RightUpperArm = { rx = 93.6, ry = 15.3, rz = 28.4 },
				RightLowerArm = { rx = 121.1 },
				RightHand = { rx = 3.3, ry = -24.5, rz = 4.1 },
			},
		},
		{ -- the hand leads, the blade still points back
			time = 0.517,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = 4, ry = 7.7 },
				Head = { rx = -2.2, ry = -7.7 },
				RightUpperArm = { rx = 68.6, ry = -8.4, rz = -2.3 },
				RightLowerArm = { rx = 101.6 },
				RightHand = { rx = 4.2, ry = -21.1, rz = 11.2 },
			},
		},
		{ -- hand in front of the chest, blade passes the vertical
			time = 0.547,
			easing = "Linear",
			poses = {
				UpperTorso = { rx = -13.7, ry = 6.9 },
				Head = { rx = 7.5, ry = -6.9 },
				RightUpperArm = { rx = 53.2, ry = 1.1, rz = -0.1 },
				RightLowerArm = { rx = 82.6 },
				RightHand = { rx = -11, ry = -5.4, rz = 0.8 },
			},
		},
		{ -- contact: arm nearly straight, blade 22 degrees above level
			time = 0.6,
			easing = "CubicV2",
			direction = "Out",
			poses = {
				LowerTorso = { rx = -5.6, ry = 5.2, y = -0.054, z = -0.233 },
				UpperTorso = { rx = -15.4, ry = 11.5 },
				Head = { rx = 8.5, ry = -11.5 },
				RightUpperArm = { rx = 72.5, ry = 1.7, rz = 8.1 },
				RightLowerArm = { rx = 17.7 },
				RightHand = { rx = -27.1, ry = -7.4, rz = 7.1 },
			},
		},
		{ -- follow-through
			time = 0.65,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				LowerTorso = { rx = -1.1, ry = 4.8, y = -0.066, z = -0.288 },
				UpperTorso = { rx = -18.8, ry = 8.2 },
				Head = { rx = 10.3, ry = -8.2 },
				RightUpperArm = { rx = 80.6, ry = -1, rz = 4.5 },
				RightLowerArm = { rx = 14.8 },
				RightHand = { rx = -38.3, ry = -0.1, rz = 4.9 },
			},
		},
		{ -- settle
			time = 0.72,
			easing = "Linear",
			poses = {
				LowerTorso = { rx = -0.6, ry = 5.5, y = -0.062, z = -0.323 },
				UpperTorso = { rx = -17.2, ry = 10.8 },
				Head = { rx = 9.4, ry = -10.8 },
				RightUpperArm = { rx = 60.4, ry = -2.2, rz = 6.1 },
				RightLowerArm = { rx = 12.4 },
				RightHand = { rx = -16.7, ry = 3.1, rz = 0.5 },
			},
		},
		{ -- recovery: the hand comes back first, the point stays up
			time = 0.795,
			easing = "CubicV2",
			direction = "InOut",
			poses = {
				UpperTorso = { rx = -6.7, ry = 2.4 },
				Head = { rx = 3.7, ry = -2.4 },
				RightUpperArm = { rx = 43.2, ry = 1.7, rz = 0.8 },
				RightLowerArm = { rx = 79.9 },
				RightHand = { rx = -18.2, ry = -4.1, rz = 1.8 },
			},
		},
		neutral(0.87),
	},
}

-- [DirectionalSwing step]: played instead of `clips` while a shield is worn (MeleePoseDriver.variant). Its own revision and
-- checksum (ShieldStrikeCases).
DirectionalPoseData.SHIELD_REV = 1
DirectionalPoseData.shieldClips = { [3] = MeleePoseData.expand(overheadShield) } :: { [number]: Animation }

-- [direction][part] = degrees, Euler YXZ.
DirectionalPoseData.guards = {
	-- blade up in front of the left shoulder, leaning outward
	left = {
		RightUpperArm = { rx = 48.4, ry = 93, rz = 72 },
		RightLowerArm = { rx = 54.5 },
		RightHand = { rx = -35.6, ry = -37.8, rz = -31.5 },
	},
	-- blade up in front of the right shoulder, leaning outward
	right = {
		RightUpperArm = { rx = 58, ry = 27.6, rz = 24.2 },
		RightLowerArm = { rx = 66.8 },
		RightHand = { rx = -23.3, ry = -35, rz = 30.3 },
	},
	-- blade across in front of and above the head, point to the left
	overhead = {
		RightUpperArm = { rx = 187.4, ry = -114.8, rz = -76.2 },
		RightLowerArm = { rx = 9.6 },
		RightHand = { rx = 4, ry = -10.7, rz = 32.5 },
	},
	-- blade low across the front, point forward
	thrust = {
		RightUpperArm = { rx = -15.4, ry = 39.9, rz = 111.3 },
		RightLowerArm = { rx = 68.7 },
		RightHand = { rx = -60.2, ry = -24, rz = -30.4 },
	},
} :: { [string]: { [string]: { rx: number?, ry: number?, rz: number? } } }

function DirectionalPoseData.get(stepIndex: number): Animation?
	return DirectionalPoseData.clips[stepIndex]
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Problems of one clip, empty when valid. Own rules, because MeleePoseData.validate only accepts clips shorter than 0.6 s:
-- strictly increasing keys from 0 to End, supported easing, known parts, finite numbers, markers on keys and in order, Hit at
-- the end of the wind-up, End plus fade-out inside the swing interval, neutral first and last key.
function DirectionalPoseData.validate(data: any): { string }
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
	check(markers.Hit == DirectionalMeleeRules.WINDUP, "Hit is not the end of the wind-up")
	check(last == previous, "End is not the last keyframe")
	check(
		last + DirectionalPoseData.FADE_OUT <= DirectionalPoseData.MAX_LENGTH + 1e-9,
		"End plus fade-out is longer than the swing interval"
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

return DirectionalPoseData
