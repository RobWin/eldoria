--!strict
--[[
	RaceGuard - weapon-drawn guard stance per race and weapon animation type (pure, presentation only; no requires, no
	Roblox services). EldoriaRaceGuard.client puts it on the CharacterJointWriter below the crouch and the melee swing.

	Types are the ones of MeleeAnimations.typeFor. staff, bow, crossbow, torch and tools have no guard (get returns nil).
	Conventions are the ones of MeleePoseData: R15 part names, degrees, CFrame.fromEulerAnglesYXZ, character looks along -Z.
	A guard has only UpperTorso, Head, arms and hands. The legs are foot targets (stances, legs), not joint angles:
	MovementPose solves them with its foot IK and lowers the pelvis to match.

	The torso and head turns are ADDED to the Animator pose (idle breathing and the run keep showing); the arms are
	absolute, so the weapon points where it was solved for. While running, a free left arm gives most of its weight back
	to the run cycle and the torso part of it (partWeight); a left hand on a two-handed haft never lets go.

	The numbers are ORIGINAL poses from an offline solver (not in the repository) on the R15 model of
	tests/shared/WeaponGripCases.luau with the grips of WeaponGrips. Every arm depends on its torso key, and the two arms of
	a two-handed guard on each other: do not change one alone. The Orc rows are a compromise between the default body and
	the Orc body scales. Checked by tests/shared/RaceGuardCases.luau (Lune); not seen in Studio.
]]

export type Pose = { rx: number?, ry: number?, rz: number? }
export type Guard = { [string]: Pose }

local RaceGuard = {}

RaceGuard.ORDER = 40 -- under the crouch (50), melee (100), block (150) and roll (200)
RaceGuard.CHARACTER_ORDER = 105 -- the race lean of a swing: over the melee pose, under the crouch legs (110)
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

RaceGuard.guards = {
	-- upright and square, weapon forward, off-hand (shield) in front of the chest
	Human = {
		sword = {
			UpperTorso = { rx = -2, ry = -16 },
			Head = { rx = 1.9, ry = 18, rz = 0.6 },
			RightUpperArm = { rx = 49.4, ry = 24.6, rz = 13.7 },
			RightLowerArm = { rx = 39.8 },
			RightHand = { rx = -26.2, ry = -1.3, rz = -0.2 },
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
			Head = { rx = 1.9, ry = 16, rz = 0.6 },
			RightUpperArm = { rx = 70.7, ry = 68.3, rz = 16.9 },
			RightLowerArm = { rx = 11.4 },
			RightHand = { rx = -1.4, ry = -13.5, rz = 19.8 },
			LeftUpperArm = { rx = 66.8, ry = -31, rz = 25.6 },
			LeftLowerArm = { rx = -0.6 },
			LeftHand = { rx = -5.5, ry = -4.8, rz = -9.6 },
		},
		axe2h = {
			UpperTorso = { rx = -3, ry = -46 },
			Head = { rx = 2, ry = 48, rz = 2.2 },
			RightUpperArm = { rx = 30.6, ry = 51.4, rz = 3.4 },
			RightLowerArm = { rx = 77 },
			RightHand = { rx = -45.6, ry = 37.8, rz = -7.6 },
			LeftUpperArm = { rx = 64.9, ry = -15.4, rz = 27.3 },
			LeftLowerArm = { rx = 48.7 },
			LeftHand = { rx = -18.3, ry = -34.8, rz = 26.5 },
		},
		hammer2h = {
			UpperTorso = { rx = -3, ry = -46 },
			Head = { rx = 2, ry = 48, rz = 2.2 },
			RightUpperArm = { rx = 45.6, ry = 53.5, rz = 10.8 },
			RightLowerArm = { rx = 56.7 },
			RightHand = { rx = -48.5, ry = 15.4, rz = -23 },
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
	-- upright and side-on, blade light and extended, rear arm lifted; two hands: upright blade, level spear
	Elf = {
		sword = {
			UpperTorso = { rx = 5, ry = 34 },
			Head = { rx = -1.4, ry = -28, rz = 2.3 },
			RightUpperArm = { rx = 67.1, ry = 14.6, rz = 54.3 },
			RightLowerArm = { rx = 54 },
			RightHand = { rx = -75.1, ry = -23.7, rz = 6.5 },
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
			Head = { rx = -0.8, ry = 39.9, rz = -3.2 },
			RightUpperArm = { rx = 87.4, ry = 8.7, rz = -39.1 },
			RightLowerArm = { rx = 11.5 },
			RightHand = { rx = 15.2, ry = -8.6, rz = 1.1 },
			LeftUpperArm = { rx = 64.2, ry = -49.4, rz = 1.3 },
			LeftLowerArm = { rx = 26.3 },
			LeftHand = { rx = -6.5, ry = -50.8, rz = -15.7 },
		},
		axe2h = {
			UpperTorso = { rx = 5, ry = -36 },
			Head = { rx = -0.7, ry = 41.9, rz = -3.3 },
			RightUpperArm = { rx = 64.6, ry = 66.2, rz = 15 },
			RightLowerArm = { rx = -0.3 },
			RightHand = { rx = 17.9, ry = 0.7, rz = 7.5 },
			LeftUpperArm = { rx = 93.1, ry = 18.6, rz = 55.1 },
			LeftLowerArm = { rx = 3.2 },
			LeftHand = { rx = -15.8, ry = 28.5, rz = 17.4 },
		},
		hammer2h = {
			UpperTorso = { rx = 5, ry = -36 },
			Head = { rx = -0.7, ry = 41.9, rz = -3.3 },
			RightUpperArm = { rx = 50.9, ry = 101.9, rz = 43.6 },
			RightLowerArm = { rx = -2.4 },
			RightHand = { rx = 29.3, ry = -17, rz = 27.3 },
			LeftUpperArm = { rx = 89.9, ry = 0.5, rz = 45 },
			LeftLowerArm = { rx = 25.5 },
			LeftHand = { rx = -23.1, ry = 32.6, rz = -28.3 },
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
			UpperTorso = { rx = -32 },
			Head = { rx = 24 },
			RightUpperArm = { rx = 60.1, ry = 28.2, rz = -23.9 },
			RightLowerArm = { rx = 51.3 },
			RightHand = { rx = -19.9, ry = 11.9, rz = -19.8 },
			LeftUpperArm = { rx = 55.5, ry = -100, rz = -37.2 },
			LeftLowerArm = { rx = 7.5 },
			LeftHand = { rx = -25.5, ry = -9.4, rz = -0.8 },
		},
		axe2h = {
			UpperTorso = { rx = -34, ry = -12 },
			Head = { rx = 25.2, ry = 13.2, rz = 7.4 },
			RightUpperArm = { rx = 30.5, ry = 43.8, rz = 2.4 },
			RightLowerArm = { rx = 67.6 },
			RightHand = { rx = -30.4, ry = 62.3, rz = -5.4 },
			LeftUpperArm = { rx = 63.9, ry = -16.1, rz = 25.9 },
			LeftLowerArm = { rx = 35.7 },
			LeftHand = { rx = -12.3, ry = -37, rz = 26.6 },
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
			Head = { rx = 10.5, ry = 36.6, rz = 10.6 },
			RightUpperArm = { rx = 105.3, ry = 49.6, rz = 0.2 },
			RightLowerArm = { rx = 7.5 },
			RightHand = { rx = 33, ry = -18.6, rz = 5.4 },
			LeftUpperArm = { rx = 96.3, ry = -23.4, rz = 30.7 },
			LeftLowerArm = { rx = 12 },
			LeftHand = { rx = -5.1, ry = 20.4, rz = -29.2 },
		},
		axe2h = {
			UpperTorso = { rx = -14, ry = -20 },
			Head = { rx = 9.2, ry = 20.2, rz = 4.8 },
			RightUpperArm = { rx = 90, ry = 24.4, rz = -24.3 },
			RightLowerArm = { rx = 41.8 },
			RightHand = { rx = -39.1, ry = 59.9, rz = -38.9 },
			LeftUpperArm = { rx = 190.4, ry = -118.3, rz = -39.7 },
			LeftLowerArm = { rx = -19.4 },
			LeftHand = { rx = 44.3, ry = 64.1, rz = 27.3 },
		},
		hammer2h = {
			UpperTorso = { rx = -14, ry = -20 },
			Head = { rx = 9.2, ry = 20.2, rz = 4.8 },
			RightUpperArm = { rx = 127.2, ry = -7.8, rz = -48.3 },
			RightLowerArm = { rx = 1.5 },
			RightHand = { rx = -29.6, ry = 47.3, rz = -39.5 },
			LeftUpperArm = { rx = 122.2, ry = 47.2, rz = 85 },
			LeftLowerArm = { rx = 39.2 },
			LeftHand = { rx = -35.2, ry = -27.1, rz = -37.4 },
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

-- Combat legs of a race for MovementPose (left foot, right foot; radians), nil without a guard. The foot under the
-- shoulder that the guard's torso turns forward is ahead: turned left (ry > 0) means the right one.
function RaceGuard.legs(raceId: any, weaponType: any): any?
	local guard = RaceGuard.get(raceId, weaponType)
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
				for axis, value in pairs(pose) do
					local limit = bounds[axis]
					-- `not (<=)` also rejects NaN.
					if type(value) ~= "number" or not limit or not (math.abs(value) <= limit) then
						table.insert(out, "out-of-range:" .. path .. "." .. key .. "." .. tostring(axis))
					end
				end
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
