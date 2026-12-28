--!strict
--[[
	RaceGuard - weapon-drawn guard stance per race and weapon animation type (pure, presentation only; no requires, no
	Roblox services). EldoriaRaceGuard.client puts it on the CharacterJointWriter below the crouch and the melee swing.

	Types are the ones of MeleeAnimations.typeFor. staff, torch and tools have no guard (get returns nil). bow and crossbow
	have a ready stance in a table of their own (bows, bow): it is no guard for a swing, and get returns nil for them too.
	Conventions are the ones of MeleePoseData: R15 part names, degrees, CFrame.fromEulerAnglesYXZ, character looks along -Z.
	A guard has only UpperTorso, Head, arms and hands. The legs are foot targets (stances, legs), not joint angles:
	MovementPose solves them with its foot IK and lowers the pelvis to match.

	With a worn shield the left arm of a one-handed guard is the one of `shields`, and a shield block the one of `blocks`.

	The torso and head turns are ADDED to the Animator pose (idle breathing and the run keep showing); the arms are
	absolute, so the weapon points where it was solved for. While running, a free left arm gives most of its weight back
	to the run cycle and the torso part of it (partWeight); a left hand on a two-handed haft never lets go.

	The one-handed rows are ORIGINAL poses from an offline solver (not in the repository); the rows of axe2h, hammer2h and
	sword2h were re-solved by tools/anim/guard_solver.luau (deterministic Lune compass search on the forward kinematics of
	tests/shared/GuardRigs: the R15 model below and the bodies of RosterManifest, KitManifest, KitManifestHumanF and
	KitManifestRobeliorHumanM, with the larger head of the axe v3 meshes): in the idle guard neither weapon, forearm nor hand
	covers the front view of the face box, and the haft clears the torso. The left arm of those rows is only the fallback and the
	default-body number: players wear other bodies, so HaftHand (src/shared/Eldoria/HaftHand.luau) solves the left arm to the
	haft at runtime. Checked by tests/shared/HaftHandCases.luau. The numbers are poses on the R15 model of
	tests/shared/WeaponGripCases.luau with the grips of WeaponGrips; the sword arms of Human and Elf also on the measured
	bodies of tests/shared/BowRigs.luau, against the directional guards and wind-ups. Every arm depends on its torso key,
	and the two arms of a two-handed guard on each other: do not change one alone. The Orc rows are a compromise between
	the default body and the Orc body scales. Checked by tests/shared/RaceGuardCases.luau, SwordGuardCases.luau and
	ShieldPoseCases.luau (Lune); not seen in Studio.
]]

-- twist: turn about the limb's own length after the other three (MovementPose.limb), shield arm only.
export type Pose = { rx: number?, ry: number?, rz: number?, twist: number? }
export type Guard = { [string]: Pose }

local RaceGuard = {}

RaceGuard.ORDER = 40 -- under the crouch (50), melee (100), block (150) and roll (200)
RaceGuard.CHARACTER_ORDER = 105 -- the race lean of a swing: over the melee pose, under the crouch legs (110)
RaceGuard.SHIELD_ORDER = 120 -- the shield arm: over the melee swing, under the shield block (150)
RaceGuard.FALLBACK_RACE = "Human"

-- Driven parts. additive: turned on top of the Animator pose. moving: share of the weight kept while running, for a
-- free arm (left arm) or always (torso, head).
RaceGuard.PARTS = {
	{ key = "UpperTorso", joint = "Waist", optional = false, additive = true, moving = 0.6 },
	{ key = "Head", joint = "Neck", optional = true, additive = true, moving = 0.6 },
	{ key = "RightUpperArm", joint = "RightShoulder", optional = false, additive = false, moving = 1 },
	{ key = "RightLowerArm", joint = "RightElbow", optional = false, additive = false, moving = 1 },
	{ key = "RightHand", joint = "RightWrist", optional = false, additive = false, moving = 1 },
	{ key = "LeftUpperArm", joint = "LeftShoulder", optional = false, additive = false, moving = 0.3 },
	{ key = "LeftLowerArm", joint = "LeftElbow", optional = false, additive = false, moving = 0.3 },
	{ key = "LeftHand", joint = "LeftWrist", optional = false, additive = false, moving = 0.3 },
}

local partOf: { [string]: any } = {}
for _, part in ipairs(RaceGuard.PARTS) do
	partOf[part.key] = part
end

RaceGuard.TWO_HANDED =
	{ sword2h = true, axe2h = true, hammer2h = true, spear2h = true } :: { [string]: boolean }

-- Weapons with a ready stance (bows) and their `free` for partWeight: while running the hand of a bow lets go of the string,
-- the one of a crossbow stays on the fore-end.
RaceGuard.BOWS = { bow = 1, crossbow = 0 } :: { [string]: number }

-- Largest allowed angle per part and axis (degrees), checked by validate.
RaceGuard.BOUNDS = {
	UpperTorso = { rx = 40, ry = 55, rz = 15 },
	Head = { rx = 45, ry = 60, rz = 35 },
	RightUpperArm = { rx = 200, ry = 120, rz = 90 },
	RightLowerArm = { rx = 145, ry = 0, rz = 0 },
	RightHand = { rx = 85, ry = 70, rz = 50 },
	LeftUpperArm = { rx = 200, ry = 120, rz = 90 },
	LeftLowerArm = { rx = 145, ry = 0, rz = 0 },
	LeftHand = { rx = 85, ry = 70, rz = 50 },
} :: { [string]: { [string]: number } }

-- The same for the shield arm. Wider: it holds the disc, not a weapon, and its forearm twists.
RaceGuard.SHIELD_BOUNDS = {
	LeftUpperArm = { rx = 90, ry = 140, rz = 80 },
	LeftLowerArm = { rx = 130, twist = 165 },
	LeftHand = {},
} :: { [string]: { [string]: number } }

RaceGuard.guards = {
	-- upright and square, weapon forward, off-hand (shield) in front of the chest; sword raised, fist beside the
	-- jaw, elbow low, ready to strike
	Human = {
		sword = {
			UpperTorso = { rx = -2, ry = -16 },
			Head = { rx = 1.9, ry = 18, rz = 0.6 },
			RightUpperArm = { rx = 47.2, ry = 46.7, rz = 57.2 },
			RightLowerArm = { rx = 80.5 },
			RightHand = { rx = -69.6, ry = 21.7, rz = 10.1 },
			LeftUpperArm = { rx = 9.6, ry = -21.8, rz = -14.2 },
			LeftLowerArm = { rx = 105.2 },
			LeftHand = { rx = 0.2, ry = -0.3, rz = 3.3 },
		},
		dagger = {
			UpperTorso = { rx = -2, ry = -16 },
			Head = { rx = 1.9, ry = 18, rz = 0.6 },
			RightUpperArm = { rx = 59, ry = 29.4, rz = 12.7 },
			RightLowerArm = { rx = 36 },
			RightHand = { rx = -43.5, ry = 7.5, rz = 1 },
			LeftUpperArm = { rx = 7.9, ry = -23, rz = -14.1 },
			LeftLowerArm = { rx = 106.7 },
			LeftHand = { rx = -0.6, ry = -0.1, rz = 0.1 },
		},
		axe = {
			UpperTorso = { rx = -2, ry = -16 },
			Head = { rx = 1.9, ry = 18, rz = 0.6 },
			RightUpperArm = { rx = 44.3, ry = 19.8, rz = 9 },
			RightLowerArm = { rx = 43.9 },
			RightHand = { rx = -13.5, ry = -0.6, rz = 0.4 },
			LeftUpperArm = { rx = 8.9, ry = -23, rz = -15 },
			LeftLowerArm = { rx = 104.6 },
			LeftHand = { rx = 3.1, ry = -1.8, rz = 1.4 },
		},
		hammer = {
			UpperTorso = { rx = -2, ry = -16 },
			Head = { rx = 1.9, ry = 18, rz = 0.6 },
			RightUpperArm = { rx = 41.4, ry = 23.7, rz = 12.8 },
			RightLowerArm = { rx = 45.4 },
			RightHand = { rx = -12.7, ry = -4.7, rz = 1.3 },
			LeftUpperArm = { rx = 9, ry = -22.5, rz = -15 },
			LeftLowerArm = { rx = 105.2 },
			LeftHand = { rx = 1, rz = 3.4 },
		},
		spear = {
			UpperTorso = { rx = -2, ry = -16 },
			Head = { rx = 1.9, ry = 18, rz = 0.6 },
			RightUpperArm = { rx = -9.7, ry = 10.3, rz = 15.4 },
			RightLowerArm = { rx = 94.2 },
			RightHand = { rx = 4.3, ry = 4.9, rz = -4.2 },
			LeftUpperArm = { rx = 6.1, ry = -24.6, rz = -16 },
			LeftLowerArm = { rx = 107.7 },
			LeftHand = { rx = -0.9, rz = -3.1 },
		},
		sword2h = {
			UpperTorso = { rx = -2, ry = -14 },
			Head = { rx = 7.4, ry = 24, rz = 0.6 },
			RightUpperArm = { rx = 73.7, ry = 60.3, rz = 16.9 },
			RightLowerArm = { rx = 12.2 },
			RightHand = { rx = 5.1, ry = -29, rz = 20.3 },
			LeftUpperArm = { rx = 67.1, ry = -31, rz = 25.6 },
			LeftLowerArm = { rx = -0.6 },
			LeftHand = { rx = -5.5, ry = -4.8, rz = -9.6 },
		},
		axe2h = {
			UpperTorso = { rx = 5, ry = -48.2 },
			Head = { rx = 17.3, ry = 48.8, rz = 4 },
			RightUpperArm = { rx = 41.1, ry = 43.4, rz = -1.6 },
			RightLowerArm = { rx = 52.5 },
			RightHand = { rx = -50.8, ry = 50.3, rz = -28.8 },
			LeftUpperArm = { rx = 54.9, ry = -13.4, rz = 24.3 },
			LeftLowerArm = { rx = 36 },
			LeftHand = { rx = -20.5, ry = -37.3, rz = 21.3 },
		},
		hammer2h = {
			UpperTorso = { rx = -3, ry = -46 },
			Head = { rx = 18.3, ry = 48, rz = 2.2 },
			RightUpperArm = { rx = 46.1, ry = 53.5, rz = 13.8 },
			RightLowerArm = { rx = 58.7 },
			RightHand = { rx = -53, ry = 23.4, rz = -23.5 },
			LeftUpperArm = { rx = 59.5, ry = 32.4, rz = 74 },
			LeftLowerArm = { rx = 31.2 },
			LeftHand = { rx = -10.5, ry = -50, rz = 4.2 },
		},
		spear2h = {
			UpperTorso = { rx = -3, ry = -44 },
			Head = { rx = 2.1, ry = 46, rz = 2.2 },
			RightUpperArm = { rx = 16.7, ry = 46, rz = 9.3 },
			RightLowerArm = { rx = 68.8 },
			RightHand = { rx = 4.5, ry = 9, rz = -21.6 },
			LeftUpperArm = { rx = 38.4, ry = -61.5, rz = -28.4 },
			LeftLowerArm = { rx = 42.4 },
			LeftHand = { rx = -11.2, ry = -2.4, rz = 3.5 },
		},
	},
	-- upright and side-on, blade light and extended, rear arm lifted; sword raised high, fist level with the top of the head,
	-- overhead-ready; two hands: upright blade, level spear
	Elf = {
		sword = {
			UpperTorso = { rx = 5, ry = 34 },
			Head = { rx = -1.4, ry = -28, rz = 2.3 },
			RightUpperArm = { rx = 143, ry = -116.7, rz = -45.2 },
			RightLowerArm = { rx = 39.5 },
			RightHand = { rx = -60.4, ry = 36.4, rz = -47.3 },
			LeftUpperArm = { rx = 67.3, ry = 30.2, rz = 5.8 },
			LeftLowerArm = { rx = 104.2 },
			LeftHand = { rx = 0.4, ry = 0.3, rz = 4.1 },
		},
		dagger = {
			UpperTorso = { rx = 5, ry = 34 },
			Head = { rx = -1.4, ry = -28, rz = 2.3 },
			RightUpperArm = { rx = 57.5, ry = 32.8, rz = 66.6 },
			RightLowerArm = { rx = 34.7 },
			RightHand = { rx = -76.3, ry = -14.2, rz = 4.2 },
			LeftUpperArm = { rx = 64.2, ry = 21, rz = -5.8 },
			LeftLowerArm = { rx = 106.2 },
			LeftHand = { rx = -0.5, ry = -0.9, rz = -1.1 },
		},
		axe = {
			UpperTorso = { rx = 5, ry = 34 },
			Head = { rx = -1.4, ry = -28, rz = 2.3 },
			RightUpperArm = { rx = 58.7, ry = -15.8, rz = 20.4 },
			RightLowerArm = { rx = 78.9 },
			RightHand = { rx = -71.2, ry = -16.1, rz = 6.1 },
			LeftUpperArm = { rx = 69.3, ry = 37.5, rz = 14.7 },
			LeftLowerArm = { rx = 103.5 },
			LeftHand = { rx = -0.5, ry = -1.3, rz = 6.5 },
		},
		hammer = {
			UpperTorso = { rx = 5, ry = 34 },
			Head = { rx = -1.4, ry = -28, rz = 2.3 },
			RightUpperArm = { rx = 58.7, ry = -15.8, rz = 20.4 },
			RightLowerArm = { rx = 78.9 },
			RightHand = { rx = -71.2, ry = -16.1, rz = 6.1 },
			LeftUpperArm = { rx = 69.3, ry = 37.5, rz = 14.7 },
			LeftLowerArm = { rx = 103.5 },
			LeftHand = { rx = -0.5, ry = -1.3, rz = 6.5 },
		},
		spear = {
			UpperTorso = { rx = 4, ry = -34 },
			Head = { rx = -0.1, ry = 39.9, rz = -2.6 },
			RightUpperArm = { rx = -8.2, ry = 17.6, rz = 65.8 },
			RightLowerArm = { rx = 112.9 },
			RightHand = { rx = -12.4, ry = 4.7, rz = -4.2 },
			LeftUpperArm = { rx = 44, ry = -4.5, rz = -9.9 },
			LeftLowerArm = { rx = 78.6 },
			LeftHand = { rx = -3, ry = 1, rz = -0.8 },
		},
		sword2h = {
			UpperTorso = { rx = 5, ry = -34 },
			Head = { rx = 7.2, ry = 47.9, rz = -2.2 },
			RightUpperArm = { rx = 79.4, ry = 6.7, rz = -39.1 },
			RightLowerArm = { rx = 15.8 },
			RightHand = { rx = 15.2, ry = -12.6, rz = 1.6 },
			LeftUpperArm = { rx = 64, ry = -49.4, rz = 1.3 },
			LeftLowerArm = { rx = 26.3 },
			LeftHand = { rx = -6.5, ry = -50.8, rz = -15.7 },
		},
		axe2h = {
			UpperTorso = { rx = 5, ry = -36 },
			Head = { rx = 7.3, ry = 51.9, rz = 4.4 },
			RightUpperArm = { rx = 72.1, ry = 58.5, rz = 7.3 },
			RightLowerArm = { rx = -7.3 },
			RightHand = { rx = 16.7, ry = -7.3, rz = -0.5 },
			LeftUpperArm = { rx = 85.1, ry = 19.4, rz = 54.6 },
			LeftLowerArm = { rx = 9.2 },
			LeftHand = { rx = -15.5, ry = 28.5, rz = 17.4 },
		},
		hammer2h = {
			UpperTorso = { rx = 5.3, ry = -36 },
			Head = { rx = 11.3, ry = 54.4, rz = 11 },
			RightUpperArm = { rx = 50.9, ry = 93.9, rz = 35.6 },
			RightLowerArm = { rx = 4.1 },
			RightHand = { rx = 30.3, ry = -33, rz = 13.3 },
			LeftUpperArm = { rx = 85.9, ry = -0.5, rz = 45.5 },
			LeftLowerArm = { rx = 23 },
			LeftHand = { rx = -20.6, ry = 32.1, rz = -26.5 },
		},
		spear2h = {
			UpperTorso = { rx = 4, ry = -48 },
			Head = { rx = 0.6, ry = 53.9, rz = -3.2 },
			RightUpperArm = { rx = 29.9, ry = 40.8, rz = 31.1 },
			RightLowerArm = { rx = 101.1 },
			RightHand = { rx = -27, ry = 17.2, rz = -43.7 },
			LeftUpperArm = { rx = 77, ry = -40.8, rz = 5.8 },
			LeftLowerArm = { rx = 43.9 },
			LeftHand = { rx = -38.9, ry = -12.8, rz = -12.4 },
		},
	},
	-- bent low, head forward, weapon across the chest
	Dwarf = {
		sword = {
			UpperTorso = { rx = -34, ry = 8 },
			Head = { rx = 25.7, ry = -8.8, rz = -5 },
			RightUpperArm = { rx = 25.9, ry = 28.1, rz = 25.1 },
			RightLowerArm = { rx = 98.6 },
			RightHand = { rx = -37, ry = 9, rz = -44 },
			LeftUpperArm = { rx = 6.8, ry = -58.4, rz = -23.2 },
			LeftLowerArm = { rx = 71.4 },
			LeftHand = { rx = 0.6, ry = 14.4, rz = 9.9 },
		},
		dagger = {
			UpperTorso = { rx = -34, ry = 8 },
			Head = { rx = 25.7, ry = -8.8, rz = -5 },
			RightUpperArm = { rx = 1.6, ry = 38.3, rz = 31.2 },
			RightLowerArm = { rx = 111.8 },
			RightHand = { rx = -47.9, ry = 17.3, rz = 22.4 },
			LeftUpperArm = { rx = 12, ry = -53.7, rz = -16.4 },
			LeftLowerArm = { rx = 71.1 },
			LeftHand = { rx = 0.6, ry = 2.1, rz = 5.7 },
		},
		axe = {
			UpperTorso = { rx = -34, ry = 8 },
			Head = { rx = 25.7, ry = -8.8, rz = -5 },
			RightUpperArm = { rx = 44.7, ry = 37.1, rz = 37.6 },
			RightLowerArm = { rx = 47.7 },
			RightHand = { rx = 10.2, ry = 8.7, rz = 12.8 },
			LeftUpperArm = { rx = 27, ry = -49.4, rz = -14.9 },
			LeftLowerArm = { rx = 52.3 },
			LeftHand = { rx = 1.5, ry = 0.4, rz = 23.5 },
		},
		hammer = {
			UpperTorso = { rx = -34, ry = 8 },
			Head = { rx = 25.7, ry = -8.8, rz = -5 },
			RightUpperArm = { rx = 24.5, ry = 25.3, rz = 7.8 },
			RightLowerArm = { rx = 100.7 },
			RightHand = { rx = -22.9, ry = 38.9, rz = 18 },
			LeftUpperArm = { rx = 10.5, ry = -56.5, rz = -20.1 },
			LeftLowerArm = { rx = 70.1 },
			LeftHand = { rx = 1.8, ry = -1, rz = 7.4 },
		},
		spear = {
			UpperTorso = { rx = -32, ry = -8 },
			Head = { rx = 23.7, ry = 8.7, rz = 4.6 },
			RightUpperArm = { rx = -8.6, ry = -14.1, rz = 2.9 },
			RightLowerArm = { rx = 75.2 },
			RightHand = { rx = 61.4, ry = 18.7, rz = -8 },
			LeftUpperArm = { rx = -7.8, ry = -39.9, rz = -11.1 },
			LeftLowerArm = { rx = 86.4 },
			LeftHand = { rx = 2.9, ry = -3.8, rz = 2.8 },
		},
		sword2h = {
			UpperTorso = { rx = -30 },
			Head = { rx = 45 },
			RightUpperArm = { rx = 67.9, ry = 37.5, rz = -16.4 },
			RightLowerArm = { rx = 28.6 },
			RightHand = { rx = -37.3, ry = 43.2, rz = -28.8 },
			LeftUpperArm = { rx = 56.3, ry = -105.5, rz = -37.2 },
			LeftLowerArm = { rx = 4.6 },
			LeftHand = { rx = -15, ry = -13.6, rz = -10.2 },
		},
		axe2h = {
			UpperTorso = { rx = -31.5, ry = -12 },
			Head = { rx = 25.2, ry = 13.2, rz = 7.4 },
			RightUpperArm = { rx = 64.6, ry = 61.4, rz = -0.8 },
			RightLowerArm = { rx = 37.6 },
			RightHand = { rx = -70.6, ry = 70, rz = 13.6 },
			LeftUpperArm = { rx = 75, ry = -8.5, rz = 19.4 },
			LeftLowerArm = { rx = 34.2 },
			LeftHand = { rx = -13, ry = -38.5, rz = 21.7 },
		},
		hammer2h = {
			UpperTorso = { rx = -34, ry = -12 },
			Head = { rx = 25.2, ry = 13.2, rz = 7.4 },
			RightUpperArm = { rx = 13.3, ry = 65.1, rz = 30.1 },
			RightLowerArm = { rx = 62.1 },
			RightHand = { rx = -27.1, ry = 31.5, rz = 26.3 },
			LeftUpperArm = { rx = 63.6, ry = -0.7, rz = 48.5 },
			LeftLowerArm = { rx = 34.4 },
			LeftHand = { rx = -27.1, ry = -5.1, rz = -19.4 },
		},
		spear2h = {
			UpperTorso = { rx = -32, ry = -28 },
			Head = { rx = 20.2, ry = 29.7, rz = 15.4 },
			RightUpperArm = { rx = 11.4, ry = 40.5, rz = 19.1 },
			RightLowerArm = { rx = 63.6 },
			RightHand = { rx = 41.3, ry = 14.8, rz = -10.6 },
			LeftUpperArm = { rx = 86.2, ry = -6.7, rz = 36.4 },
			LeftLowerArm = { rx = 7.9 },
			LeftHand = { rx = -44.1, ry = 20.5, rz = 18.6 },
		},
	},
	-- hunched and wide-armed, weapon raised over the shoulder; two hands: raised in front
	Orc = {
		sword = {
			UpperTorso = { rx = -24, ry = -8 },
			Head = { rx = 19.8, ry = 8.5, rz = 3.4 },
			RightUpperArm = { rx = 111, ry = 4.4, rz = 37.6 },
			RightLowerArm = { rx = 109.1 },
			RightHand = { rx = -39.5, ry = -32.5, rz = 11.8 },
			LeftUpperArm = { rx = -0.4, ry = 23.2, rz = -44.1 },
			LeftLowerArm = { rx = 80.6 },
			LeftHand = { rx = 0.7, ry = 0.8, rz = 7.8 },
		},
		dagger = {
			UpperTorso = { rx = -24, ry = -8 },
			Head = { rx = 19.8, ry = 8.5, rz = 3.4 },
			RightUpperArm = { rx = 99.8, ry = -86.7, rz = -21.2 },
			RightLowerArm = { rx = 88.1 },
			RightHand = { rx = -75.5, ry = -17.3, rz = -32.1 },
			LeftUpperArm = { rx = -8.8, ry = 20.6, rz = -49.8 },
			LeftLowerArm = { rx = 80.3 },
			LeftHand = { rx = 0.5, ry = 0.2, rz = 0.8 },
		},
		axe = {
			UpperTorso = { rx = -24, ry = -8 },
			Head = { rx = 19.8, ry = 8.5, rz = 3.4 },
			RightUpperArm = { rx = 100.5, ry = 7.1, rz = 47.7 },
			RightLowerArm = { rx = 111.5 },
			RightHand = { rx = -30.2, ry = -37.3, rz = 24.9 },
			LeftUpperArm = { rx = -2.9, ry = 21.6, rz = -46.7 },
			LeftLowerArm = { rx = 79.9 },
			LeftHand = { rx = -2, ry = -2.3, rz = 8 },
		},
		hammer = {
			UpperTorso = { rx = -24, ry = -8 },
			Head = { rx = 19.8, ry = 8.5, rz = 3.4 },
			RightUpperArm = { rx = 85.1, ry = -91.5, rz = -48.5 },
			RightLowerArm = { rx = 115.5 },
			RightHand = { rx = -20.9, ry = -42.2, rz = 12.7 },
			LeftUpperArm = { rx = -2.9, ry = 21.7, rz = -45.8 },
			LeftLowerArm = { rx = 79.2 },
			LeftHand = { rx = -0.3, rz = 3.2 },
		},
		spear = {
			UpperTorso = { rx = -24, ry = -8 },
			Head = { rx = 19.8, ry = 8.5, rz = 3.4 },
			RightUpperArm = { rx = 73.9, ry = -28.1, rz = 64.5 },
			RightLowerArm = { rx = 95.7 },
			RightHand = { rx = 13, ry = 11.1, rz = -48 },
			LeftUpperArm = { rx = -6.8, ry = 20.9, rz = -48.4 },
			LeftLowerArm = { rx = 79.3 },
			LeftHand = { rx = 3.2, ry = -0.5, rz = 0.7 },
		},
		sword2h = {
			UpperTorso = { rx = -18, ry = -36 },
			Head = { rx = 25.5, ry = 45.4, rz = 17.6 },
			RightUpperArm = { rx = 105.3, ry = 49.6, rz = 0.2 },
			RightLowerArm = { rx = -0.5 },
			RightHand = { rx = 25.5, ry = -18.8, rz = 2.9 },
			LeftUpperArm = { rx = 96.3, ry = -23.4, rz = 30.7 },
			LeftLowerArm = { rx = 4 },
			LeftHand = { rx = -16.1, ry = 26.9, rz = -33.4 },
		},
		axe2h = {
			UpperTorso = { rx = -14, ry = -20 },
			Head = { rx = 27.5, ry = -13.5, rz = -8.4 },
			RightUpperArm = { rx = 77.8, ry = 28.4, rz = -24.3 },
			RightLowerArm = { rx = 41.3 },
			RightHand = { rx = -55.1, ry = 67.9, rz = -40.6 },
			LeftUpperArm = { rx = 195.4, ry = -98.8, rz = -59.7 },
			LeftLowerArm = { rx = -33.1 },
			LeftHand = { rx = 39.1, ry = 68.4, rz = 19 },
		},
		hammer2h = {
			UpperTorso = { rx = -14, ry = -20 },
			Head = { rx = 41.2, ry = 5.2, rz = 5.1 },
			RightUpperArm = { rx = 119.2, ry = -7.8, rz = -48.3 },
			RightLowerArm = { rx = 1.5 },
			RightHand = { rx = -31.1, ry = 56.6, rz = -37.5 },
			LeftUpperArm = { rx = 124.5, ry = 47.2, rz = 85 },
			LeftLowerArm = { rx = 20.7 },
			LeftHand = { rx = -33.4, ry = -25.6, rz = -32.1 },
		},
		spear2h = {
			UpperTorso = { rx = -20, ry = -46 },
			Head = { rx = 9.9, ry = 46.8, rz = 14.5 },
			RightUpperArm = { rx = 34.9, ry = 88, rz = 53.7 },
			RightLowerArm = { rx = 47.6 },
			RightHand = { rx = -9.9, ry = -41.8, rz = -37.5 },
			LeftUpperArm = { rx = 51.7, ry = 22.1, rz = 72 },
			LeftLowerArm = { rx = 73.5 },
			LeftHand = { rx = 4.2, ry = 33.9, rz = 39.7 },
		},
	},
} :: { [string]: { [string]: Guard } }

-- Ready stance with a bow or crossbow in hand, not drawing. Same conventions as guards. The right fist holds the bow (grip)
-- or the stock; the left hand waits beside the string (Orc: arm wide) or holds the fore-end, the muzzle then points left.
RaceGuard.bows = {
	-- bow low in front, slightly canted; crossbow across the hip, muzzle low
	Human = {
		bow = {
			UpperTorso = { rx = -3, ry = 20 },
			Head = { rx = 2.8, ry = -20, rz = -1 },
			RightUpperArm = { rx = 56.7, ry = -17, rz = -15.8 },
			RightLowerArm = { rx = -0.1 },
			RightHand = { rx = 6.7, ry = 19.3, rz = 7.2 },
			LeftUpperArm = { rx = 11.7, ry = -46.9, rz = -24.6 },
			LeftLowerArm = { rx = 68 },
			LeftHand = { rx = -9.7, ry = 10.5, rz = 29.2 },
		},
		crossbow = {
			UpperTorso = { rx = -3, ry = -24 },
			Head = { rx = 2.7, ry = 24, rz = 1.2 },
			RightUpperArm = { rx = 42.5, ry = 31.1, rz = 2.8 },
			RightLowerArm = { rx = 47 },
			RightHand = { rx = -51.5, ry = -33.9, rz = -31.3 },
			LeftUpperArm = { rx = 40.6, ry = -46.3, rz = -16 },
			LeftLowerArm = { rx = 8.7 },
			LeftHand = { rx = 8.1, ry = 20.3, rz = 10.1 },
		},
	},
	-- upright and side-on; bow nearly vertical, crossbow muzzle up
	Elf = {
		bow = {
			UpperTorso = { rx = 4, ry = 38 },
			Head = { rx = -3.2, ry = -38.1, rz = 2.5 },
			RightUpperArm = { rx = 6.5, ry = 15.8, rz = 7.7 },
			RightLowerArm = { rx = 82 },
			RightHand = { rx = -4.3, ry = -16.2, rz = 41.6 },
			LeftUpperArm = { rx = -22.7, ry = -55.3, rz = -54.2 },
			LeftLowerArm = { rx = 89.3 },
			LeftHand = { rx = 5, ry = 21.4, rz = 10.8 },
		},
		crossbow = {
			UpperTorso = { rx = 4, ry = -36 },
			Head = { rx = -3.2, ry = 36.1, rz = -2.4 },
			RightUpperArm = { rx = 74.3, ry = 34.5, rz = 5.5 },
			RightLowerArm = { rx = -2.8 },
			RightHand = { rx = 56.4, ry = 11.6, rz = -45.7 },
			LeftUpperArm = { rx = 51.3, ry = -18.2, rz = 4.4 },
			LeftLowerArm = { rx = 65 },
			LeftHand = { rx = 11.4, ry = -19.9, rz = -2.1 },
		},
	},
	-- bent and compact; bow slanted over the lead knee, crossbow level in front of the belly
	Dwarf = {
		bow = {
			UpperTorso = { rx = -30, ry = 14 },
			Head = { rx = 23.1, ry = -15.2, rz = -7.6 },
			RightUpperArm = { rx = 22, ry = 25.3, rz = 14.4 },
			RightLowerArm = { rx = 98 },
			RightHand = { rx = -1.8, ry = -37.5, rz = 23.2 },
			LeftUpperArm = { rx = 10.5, ry = -62.1, rz = -51.4 },
			LeftLowerArm = { rx = 72.6 },
			LeftHand = { rx = 0.2, ry = 8.6, rz = 22.7 },
		},
		crossbow = {
			UpperTorso = { rx = -30, ry = -12 },
			Head = { rx = 23.3, ry = 13, rz = 6.5 },
			RightUpperArm = { rx = 40.2, ry = 63.8, rz = 34.3 },
			RightLowerArm = { rx = 48.1 },
			RightHand = { rx = 5.7, ry = -12.1, rz = -41.2 },
			LeftUpperArm = { rx = 47, ry = -12.2, rz = 3.6 },
			LeftLowerArm = { rx = 56.4 },
			LeftHand = { rx = 2.9, ry = -21.6, rz = 3.6 },
		},
	},
	-- bent and wide; bow off to the side, crossbow slung low
	Orc = {
		bow = {
			UpperTorso = { rx = -22, ry = 16 },
			Head = { rx = 17.1, ry = -16.7, rz = -6.2 },
			RightUpperArm = { rx = 4.9, ry = -18.1, rz = 18.7 },
			RightLowerArm = { rx = 84.1 },
			RightHand = { rx = -0.5, ry = -5.5, rz = -2 },
			LeftUpperArm = { rx = -14.1, ry = -14.7, rz = -47.3 },
			LeftLowerArm = { rx = 74.6 },
			LeftHand = { rx = 1, ry = -0.3, rz = -0.2 },
		},
		crossbow = {
			UpperTorso = { rx = -22, ry = -26 },
			Head = { rx = 15.7, ry = 27, rz = 9.8 },
			RightUpperArm = { rx = 5.5, ry = 71, rz = 59.9 },
			RightLowerArm = { rx = 72.4 },
			RightHand = { rx = 25.5, ry = 7.3, rz = -15.3 },
			LeftUpperArm = { rx = 17.6, ry = -55.8, rz = -32.8 },
			LeftLowerArm = { rx = 71.3 },
			LeftHand = { rx = 28.3, ry = 41.5, rz = 20.4 },
		},
	},
} :: { [string]: { [string]: Guard } }

-- Left arm with a worn shield, instead of the one of the guard, per race and one-handed type. Relative to the guard's own
-- torso key, like every arm here: the disc was solved in root space, so an arm depends on that key. The disc sits in front
-- of the forearm (EquipmentVisualDefs, -Z of LeftLowerArm); `twist` turns the forearm, and the disc, about its length.
-- `default` serves the types without a row of their own (their guards share one torso key).
RaceGuard.shields = {
	-- shield straight ahead of the left half of the chest
	Human = {
		default = {
			LeftUpperArm = { rx = -4.3, ry = -93.5, rz = -42.1 },
			LeftLowerArm = { rx = 56.9, twist = 137 },
			LeftHand = {},
		},
	},
	-- light: elbow out, disc beside the body; with a spear the shield shoulder is ahead
	Elf = {
		default = {
			LeftUpperArm = { rx = -68.4, ry = -132.6, rz = 8.5 },
			LeftLowerArm = { rx = 64.2, twist = 105.6 },
			LeftHand = {},
		},
		spear = {
			LeftUpperArm = { rx = 48.1, ry = 101.8, rz = 3 },
			LeftLowerArm = { rx = 120.7, twist = -130.3 },
			LeftHand = {},
		},
	},
	-- close in front of the bent body; one pose per weapon, because the weapon lies across the chest next to the disc
	Dwarf = {
		sword = {
			LeftUpperArm = { rx = -22.7, ry = -94.6, rz = -46.8 },
			LeftLowerArm = { rx = 72, twist = 102.5 },
			LeftHand = {},
		},
		dagger = {
			LeftUpperArm = { rx = -12.9, ry = -75.5, rz = -69 },
			LeftLowerArm = { rx = 107.6, twist = 118.7 },
			LeftHand = {},
		},
		axe = {
			LeftUpperArm = { rx = 21.7, ry = -103.4, rz = -65.6 },
			LeftLowerArm = { rx = 98.7, twist = 126.4 },
			LeftHand = {},
		},
		hammer = {
			LeftUpperArm = { rx = -10.1, ry = -94.5, rz = -44.7 },
			LeftLowerArm = { rx = 63.8, twist = 96.6 },
			LeftHand = {},
		},
		spear = {
			LeftUpperArm = { rx = 7.6, ry = -91.9, rz = -59.5 },
			LeftLowerArm = { rx = 78.7, twist = 107.9 },
			LeftHand = {},
		},
	},
	-- shield held wide to the side and turned outward, the raised weapon arm stays open
	Orc = {
		default = {
			LeftUpperArm = { rx = 50.8, ry = 115.6, rz = 42.9 },
			LeftLowerArm = { rx = 123.2, twist = -137.1 },
			LeftHand = {},
		},
	},
} :: { [string]: { [string]: Guard } }

-- Left arm of a shield block per race. LeftUpperArm is the direction in ROOT space (MovementPose.shieldBlock takes the
-- composed torso out of it), so the disc faces forward whatever the guard, the crouch or the run do to the torso.
RaceGuard.blocks = {
	Human = {
		LeftUpperArm = { rx = 39.4, ry = -82.3, rz = -14.3 },
		LeftLowerArm = { rx = 110.1, twist = 107.1 },
		LeftHand = {},
	},
	Elf = {
		LeftUpperArm = { rx = 24, ry = -69.1, rz = -62.3 },
		LeftLowerArm = { rx = 108.9, twist = 162.2 },
		LeftHand = {},
	},
	Dwarf = {
		LeftUpperArm = { rx = -50.9, ry = -75, rz = -37.5 },
		LeftLowerArm = { rx = 117, twist = 118.1 },
		LeftHand = {},
	},
	Orc = {
		LeftUpperArm = { rx = 12.3, ry = -68.1, rz = -28.4 },
		LeftLowerArm = { rx = 119.7, twist = 123 },
		LeftHand = {},
	},
} :: { [string]: Guard }

-- Combat legs per race, standing. drop: the pelvis, studs; x: a foot out from its standing place, z: ahead (negative) or
-- behind, studs, both for the reference leg of MovementPose (1.748) and scaled with the measured one; turn: toes outward,
-- heel: raised over the toes, degrees. Own starting values, not seen in Studio.
RaceGuard.stances = {
	-- one foot ahead, hip-wide, knees soft
	Human = {
		drop = 0.17,
		lead = { x = 0.08, z = -0.42, turn = 6, heel = 0 },
		rear = { x = 0.12, z = 0.42, turn = 30, heel = 8 },
	},
	-- both feet nearly on one line, rear foot turned side-on, tall and light on the rear toes
	Elf = {
		drop = 0.16,
		lead = { x = -0.2, z = -0.42, turn = 0, heel = 0 },
		rear = { x = -0.2, z = 0.4, turn = 60, heel = 16 },
	},
	-- square, widest, low, both feet flat
	Dwarf = {
		drop = 0.36,
		lead = { x = 0.5, z = 0, turn = 30, heel = 0 },
		rear = { x = 0.5, z = 0.36, turn = 14, heel = 0 },
	},
	-- long, wide and low, rear heel up: about to jump
	Orc = {
		drop = 0.42,
		lead = { x = 0.34, z = -0.62, turn = 20, heel = 0 },
		rear = { x = 0.36, z = 0.5, turn = 42, heel = 26 },
	},
} :: { [string]: any }

-- Guard of a race and animation type; unknown races use Human, types without a guard give nil.
function RaceGuard.get(raceId: any, weaponType: any): Guard?
	if type(weaponType) ~= "string" then
		return nil
	end
	local race = if type(raceId) == "string" then RaceGuard.guards[raceId] else nil
	return (race or RaceGuard.guards[RaceGuard.FALLBACK_RACE])[weaponType]
end

-- Ready stance of a race with a bow or crossbow, not drawing; nil for every other type.
function RaceGuard.bow(raceId: any, weaponType: any): Guard?
	if type(weaponType) ~= "string" or not RaceGuard.BOWS[weaponType] then
		return nil
	end
	local race = if type(raceId) == "string" then RaceGuard.bows[raceId] else nil
	return (race or RaceGuard.bows[RaceGuard.FALLBACK_RACE])[weaponType]
end

-- Shield arm of a race for a one-handed type; nil for two-handed types, bows (both hands work) and types without a guard.
function RaceGuard.shield(raceId: any, weaponType: any): Guard?
	if
		not RaceGuard.get(raceId, weaponType)
		or RaceGuard.TWO_HANDED[weaponType]
		or RaceGuard.BOWS[weaponType]
	then
		return nil
	end
	local race = (if type(raceId) == "string" then RaceGuard.shields[raceId] else nil)
		or RaceGuard.shields[RaceGuard.FALLBACK_RACE]
	return race[weaponType] or race.default
end

-- Shield block of a race, with any weapon or none.
function RaceGuard.block(raceId: any): Guard
	return (if type(raceId) == "string" then RaceGuard.blocks[raceId] else nil)
		or RaceGuard.blocks[RaceGuard.FALLBACK_RACE]
end

-- Combat legs of a race for MovementPose (left foot, right foot; radians), nil without a guard. The foot under the
-- shoulder that the guard's torso turns forward is ahead: turned left (ry > 0) means the right one. The ready stances turn
-- the same way as the full draw (bow left, crossbow right), so the feet stay where they are for the whole shot.
function RaceGuard.legs(raceId: any, weaponType: any): any?
	local guard = RaceGuard.get(raceId, weaponType) or RaceGuard.bow(raceId, weaponType)
	if not guard then
		return nil
	end
	local stance = (if type(raceId) == "string" then RaceGuard.stances[raceId] else nil)
		or RaceGuard.stances[RaceGuard.FALLBACK_RACE]
	local function foot(data: any): any
		return { x = data.x, z = data.z, turn = math.rad(data.turn), heel = math.rad(data.heel) }
	end
	local lead, rear = foot(stance.lead), foot(stance.rear)
	local rightAhead = (guard.UpperTorso.ry or 0) > 0
	return { drop = stance.drop, feet = if rightAhead then { rear, lead } else { lead, rear } }
end

-- Weight of one part. weight: the whole guard, 0..1; moving: 0 standing .. 1 running; free: 1 = the left hand is free,
-- 0 = it holds a haft (between: changing weapons).
function RaceGuard.partWeight(key: string, weight: number, moving: number, free: number): number
	local part = partOf[key]
	if not part then
		return 0
	end
	local given = (1 - part.moving) * math.clamp(moving, 0, 1)
	if not part.additive then
		given *= math.clamp(free, 0, 1)
	end
	return math.clamp(weight, 0, 1) * (1 - given)
end

function RaceGuard.isAdditive(key: string): boolean
	local part = partOf[key]
	return part ~= nil and part.additive
end

local function checkPose(out: { string }, path: string, pose: Pose, bounds: { [string]: number })
	for axis, value in pairs(pose :: any) do
		local limit = bounds[axis]
		-- `not (<=)` also rejects NaN.
		if type(value) ~= "number" or not limit or not (math.abs(value) <= limit) then
			table.insert(out, "out-of-range:" .. path .. "." .. tostring(axis))
		end
	end
end

-- The same for one shield arm (a value of RaceGuard.shields or RaceGuard.blocks): exactly the three parts, in bounds.
function RaceGuard.validateShieldArm(path: string, arm: any): { string }
	local out: { string } = {}
	for key, bounds in pairs(RaceGuard.SHIELD_BOUNDS) do
		if type(arm[key]) ~= "table" then
			table.insert(out, "missing-part:" .. path .. "." .. key)
		else
			checkPose(out, path .. "." .. key, arm[key], bounds)
		end
	end
	for key in pairs(arm) do
		if not RaceGuard.SHIELD_BOUNDS[key] then
			table.insert(out, "unknown-part:" .. path .. "." .. key)
		end
	end
	table.sort(out)
	return out
end

-- Sorted list of problems, empty = valid. weaponTypes: the types every race must have.
function RaceGuard.validate(raceIds: { string }, weaponTypes: { string }, guards: any?): { string }
	local source: any = guards or RaceGuard.guards
	local out: { string } = {}
	for _, raceId in ipairs(raceIds) do
		local count = 0
		for weaponType, guard in pairs(source[raceId] or {}) do
			count += 1
			local path = raceId .. "." .. weaponType
			if not table.find(weaponTypes, weaponType) then
				table.insert(out, "unknown-type:" .. path)
			end
			for key in pairs(partOf) do
				if type(guard[key]) ~= "table" then
					table.insert(out, "missing-part:" .. path .. "." .. key)
				end
			end
			for key, pose in pairs(guard) do
				local bounds = RaceGuard.BOUNDS[key]
				if not bounds then
					table.insert(out, "unknown-part:" .. path .. "." .. key)
					continue
				end
				checkPose(out, path .. "." .. key, pose, bounds)
			end
		end
		if count ~= #weaponTypes then
			table.insert(out, "missing-type:" .. raceId)
		end
	end
	table.sort(out)
	return out
end

return RaceGuard
