--!strict
-- Tests for src/shared/Eldoria/WeaponGrips.luau (prototype held-weapon grip data) and the pure forward-
-- kinematics check that the -70 deg grip plus the compensated MeleePoseData RightHand keys keep the blade
-- DIRECTION the keys were tuned for with the old -50 deg grip; the sword edge-axis twist (frozen from the
-- pre-twist keys); and an OFFLINE R15 model (approximate default R15 attachment offsets, torso keys, CFrame
-- slerp, driver easing and fade-in) calibrated against Studio numbers measured before the twist/axe change
-- (edge angles) and at f6ef170 (ground plane, axe butt clearance, handle roll per frame). The model results are
-- not Studio evidence; see docs/MELEE-ANIMATION.md, Held-weapon grip.
-- subject = { grips = WeaponGrips, poses = MeleePoseData, defs = WeaponDefs, ranged = RangedPose,
--             parts = RangedWeaponParts, animations = MeleeAnimations, read = fs.readFile }
type Case = { name: string, run: (any) -> () }
type Vec = { number }
type Mat = { { number } }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Double-precision 3x3 rotations (not Roblox CFrame: float32 would add ~0.03 deg of noise).
local function mul(a: Mat, b: Mat): Mat
	local r: Mat = {}
	for i = 1, 3 do
		r[i] = {}
		for j = 1, 3 do
			r[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
		end
	end
	return r
end
local function rotX(deg: number): Mat
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { { 1, 0, 0 }, { 0, c, -s }, { 0, s, c } }
end
local function rotY(deg: number): Mat
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } }
end
local function rotZ(deg: number): Mat
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { { c, -s, 0 }, { s, c, 0 }, { 0, 0, 1 } }
end
-- The data convention: CFrame.fromEulerAnglesYXZ(rx, ry, rz) = Ry * Rx * Rz.
local function key(pose: any): Mat
	pose = pose or {}
	return mul(mul(rotY(pose.ry or 0), rotX(pose.rx or 0)), rotZ(pose.rz or 0))
end
local function apply(m: Mat, v: Vec): Vec
	return {
		m[1][1] * v[1] + m[1][2] * v[2] + m[1][3] * v[3],
		m[2][1] * v[1] + m[2][2] * v[2] + m[2][3] * v[3],
		m[3][1] * v[1] + m[3][2] * v[2] + m[3][3] * v[3],
	}
end
local function angle(a: Vec, b: Vec): number
	local na = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2)
	local nb = math.sqrt(b[1] ^ 2 + b[2] ^ 2 + b[3] ^ 2)
	local dot = (a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (na * nb)
	return math.deg(math.acos(math.clamp(dot, -1, 1)))
end

-- Blade (-Z of the Handle) in the UpperTorso frame: shoulder * elbow * wrist keys, then the measured
-- Handle = RightHand * Rx(-90) * Grip^-1 (the Grip offset does not change the direction).
local function bladeDirection(poses: any, gripPitchDeg: number): Vec
	local m = mul(mul(key(poses.RightUpperArm), key(poses.RightLowerArm)), key(poses.RightHand))
	m = mul(mul(m, rotX(-90)), rotX(-gripPitchDeg))
	return apply(m, { 0, 0, -1 })
end

-- FROZEN OLD sword_1..3: the complete keyframes before the sword cuts (MeleePoseData at POSE_REV 1). Every calibration
-- against Studio numbers and the frozen blade/edge baselines below run on these literals, never on the current keys; the
-- current keys are checked in the SWORD CUT BLOCK. Do not update them.
local function frozenNeutral(time: number, easing: string, direction: string): any
	return {
		time = time,
		easing = easing,
		direction = direction,
		neutral = true,
		poses = {
			LowerTorso = {},
			UpperTorso = {},
			Head = {},
			RightUpperArm = { rx = 79 },
			RightLowerArm = { rx = 13 },
			RightHand = {},
			LeftUpperArm = {},
			LeftLowerArm = {},
		},
	}
end
local OLD_SWORD: { any } = {
	{
		name = "sword_1",
		description = "horizontal slash right to left",
		markers = { TrailOn = 0.07, Hit = 0.12, TrailOff = 0.25, End = 0.44 },
		keyframes = {
			frozenNeutral(0, "CubicV2", "Out"),
			{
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
			{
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
			{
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
			{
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
			frozenNeutral(0.44, "Linear", "In"),
		},
	},
	{
		name = "sword_2",
		description = "backhand slash left to right",
		markers = { TrailOn = 0.06, Hit = 0.1, TrailOff = 0.23, End = 0.42 },
		keyframes = {
			frozenNeutral(0, "Linear", "In"),
			{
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
			{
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
			{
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
			{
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
			frozenNeutral(0.42, "Linear", "In"),
		},
	},
	{
		name = "sword_3",
		description = "overhead finisher",
		markers = { TrailOn = 0.09, Hit = 0.15, TrailOff = 0.3, End = 0.52 },
		keyframes = {
			frozenNeutral(0, "CubicV2", "Out"),
			{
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
			{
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
			{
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
			{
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
			frozenNeutral(0.52, "Linear", "In"),
		},
	},
}
-- Pose data of a calibration step: the frozen old sword steps, the current data of the other weapons.
local function calibrationStep(s: any, weaponType: string, step: number): any
	return if weaponType == "sword" then OLD_SWORD[step] else s.poses.get(weaponType, step)
end

-- FROZEN BASELINE: blade direction per non-neutral keyframe of the keys tuned in Studio with the -50 deg
-- grip (MeleePoseData at a555240, before the -70 compensation), computed with bladeDirection(poses, -50).
-- Do not regenerate from the current data: that would make the test compare the data with itself.
local OLD_GRIP_PITCH = -50
local BASELINE: { [string]: { [number]: Vec } } = {
	sword_1 = {
		[2] = { 0.217140, 0.973857, 0.066737 },
		[3] = { 0.151969, 0.232172, -0.960730 },
		[4] = { -0.133356, 0.425090, -0.895273 },
		[5] = { -0.311338, 0.323147, -0.893669 },
	},
	sword_2 = {
		[2] = { -0.198328, 0.963627, -0.179137 },
		[3] = { -0.318454, 0.207912, -0.924857 },
		[4] = { 0.056023, 0.140810, -0.988450 },
		[5] = { 0.266245, 0.258819, -0.928507 },
	},
	sword_3 = {
		[2] = { 0.009884, 0.809719, 0.586734 },
		-- [3], [4] and [5] are EXPLICITLY REPLACED entries (owner decision: contact elevation -35 -> about -15). Studio
		-- at f6ef170 measured the OLD keys' tip 0.66 below the terrain at contact and the overshoot blade clipping the
		-- right thigh at t = 0.21; -35 cannot be reached with the hand 1.83 above the ground and a 4.4 reach. Old
		-- vectors (still anchored by OLD_SWORD3 below): [3] { 0.056023, -0.085152, -0.994792 }, [4] { 0.056023,
		-- 0.175220, -0.982934 }, [5] { 0.021658, 0.126798, -0.991692 }. New keys: RightUpperArm rx 80/75/75 rz 20,
		-- RightHand rx -57.2/-29.91/-41.9 rz -15 (22.2 / 26.9 / 21.7 deg away from the old vectors). Frozen from the
		-- retuned keys with bladeDirection(poses, -70); only the offline model cases below guard them.
		[3] = { 0.248147, 0.243655, -0.937579 },
		[4] = { 0.154556, 0.588399, -0.793662 },
		[5] = { 0.147876, 0.460921, -0.875034 },
	},
	axe_1 = {
		[2] = { 0.266693, 0.947741, 0.175106 },
		-- [3], [4] and [5] are EXPLICITLY REPLACED entries. First retune (smaller axe, 4c555f7 -> f6ef170): [3]
		-- { 0.003900, 0.088885, -0.996034 } -> { 0.010015, 0.209353, -0.977789 } and [4] { 0.005743, 0.277005,
		-- -0.960851 } -> { 0.002219, 0.391817, -0.920041 }. Second retune (this slice; Studio at f6ef170 measured the
		-- head 0.17/0.19/0.02 above terrain at contact/overshoot/settle, target 0.3 + model error E): hand rx
		-- -42.9 -> -27.9, -36.92 -> -21.92 and -38.91 -> -19.91 (old [5] { 0.004503, 0.175220, -0.984519 }), so the
		-- blade is 15 / 15 / 19 deg higher. Frozen from the retuned keys with bladeDirection(poses, -70).
		[3] = { 0.024524, 0.454665, -0.890325 },
		[4] = { 0.015634, 0.616145, -0.787477 },
		[5] = { 0.019958, 0.485616, -0.873944 },
	},
	axe_2 = {
		[2] = { 0.491668, 0.818301, -0.297735 },
		[3] = { 0.137126, 0.180381, -0.973991 },
		[4] = { -0.117511, 0.231778, -0.965645 },
		[5] = { -0.230159, 0.316578, -0.920220 },
	},
}
-- Rounding the stored keys to 2 decimals costs < 0.005 deg; a wrong sign costs 40 deg, an rx-only shift
-- 1.5-7.5 deg on every key with rz ~= 0.
local TOLERANCE_DEG = 0.05

local STEPS: { { any } } = { { "sword", 1 }, { "sword", 2 }, { "sword", 3 }, { "axe", 1 }, { "axe", 2 } }

-- Handle frame in the UpperTorso frame (rotation only), same chain as bladeDirection.
local function handleAxis(poses: any, gripPitchDeg: number, axis: Vec): Vec
	local m = mul(mul(key(poses.RightUpperArm), key(poses.RightLowerArm)), key(poses.RightHand))
	return apply(mul(mul(m, rotX(-90)), rotX(-gripPitchDeg)), axis)
end

-- FROZEN EDGE BASELINE: the forward edge (Handle -Y after the prototype sword geometry swap) of the twisted
-- sword_1/sword_2 keys must lie where s * (old Handle X) lay with the PRE-TWIST keys (MeleePoseData at 4c555f7)
-- and the -70 grip: handleAxis(oldPoses, -70, { s, 0, 0 }), s = -1 for sword_1 and +1 for sword_2 (sign rule:
-- that edge led the tip velocity at contact, see the model case below). Not computed from the current keys.
-- sword_2 is twisted on all four hand keys (s = +1) with a Linear first segment: with CubicV2 Out the twisted
-- wind-up (ry ~89 from the neutral 0 in 0.06 s) trips the 60 deg per-frame pop guard in MeleeDriverCases (74.3).
local TWISTED_STEPS = { "sword_1", "sword_2" }
local EDGE_SIGN = { sword_1 = -1, sword_2 = 1 }
local EDGE_BASELINE: { [string]: { [number]: Vec } } = {
	sword_1 = {
		[2] = { -0.288851, 0.129356, -0.948595 },
		[3] = { -0.918380, -0.326133, -0.224086 },
		[4] = { -0.989456, -0.005798, 0.144718 },
		[5] = { -0.947584, -0.176648, 0.266232 },
	},
	sword_2 = {
		[2] = { 0.494564, -0.059381, -0.867111 },
		[3] = { 0.945519, 0.000000, -0.325568 },
		[4] = { 0.996192, 0.058346, 0.064780 },
		[5] = { 0.961262, 0.000000, 0.275637 },
	},
}
-- FROZEN PRE-TWIST sword_2 (MeleePoseData at 5960e3f): the untwisted hand keys and the CubicV2 Out first segment
-- that Studio measured at f6ef170/625d086 (handle roll 42.4 deg/frame, old Handle X edge 19.0 deg from the tip
-- velocity before the blade swap). The calibration cases run on this data, not on the current keys.
local PRE_TWIST_SWORD2 = {
	firstEasing = "CubicV2",
	firstDirection = "Out",
	hand = {
		[2] = { rx = -69.86, ry = -9.97, rz = 9.36 },
		[3] = { rx = -68 },
		[4] = { rx = -71.85, ry = -5.49, rz = 9.92 },
		[5] = { rx = -63 },
	} :: { [number]: any },
}
-- Frozen old sword_2 keyframes with the pre-twist hand keys and first-segment easing (all other parts unchanged).
local function preTwistSword2(): any
	local keyframes = table.clone(OLD_SWORD[2].keyframes)
	local first = table.clone(keyframes[1])
	first.easing = PRE_TWIST_SWORD2.firstEasing
	first.direction = PRE_TWIST_SWORD2.firstDirection
	keyframes[1] = first
	for k, hand in pairs(PRE_TWIST_SWORD2.hand) do
		local keyframe = table.clone(keyframes[k])
		keyframe.poses = table.clone(keyframe.poses)
		keyframe.poses.RightHand = hand
		keyframes[k] = keyframe
	end
	return keyframes
end

-- FROZEN OLD sword_3 (MeleePoseData at 2ecf342): the kf3-kf5 RightUpperArm and RightHand keys Studio measured at
-- f6ef170/625d086 (tip 0.66 below the terrain at contact, edge-vs-velocity 76.8 on the old Handle X). The ground and
-- edge calibration cases run on this data, not on the retuned keys.
local OLD_SWORD3 = {
	[3] = { RightUpperArm = { rx = 75 }, RightHand = { rx = -69.86, ry = -4.97, rz = 9.36 } },
	[4] = { RightUpperArm = { rx = 55 }, RightHand = { rx = -34.91, ry = -2.08, rz = 5.89 } },
	[5] = { RightUpperArm = { rx = 60 }, RightHand = { rx = -46.9, ry = 2.5, rz = 6.53 } },
} :: { [number]: any }
local OLD_SWORD3_BASELINE: { [number]: Vec } = {
	[3] = { 0.056023, -0.085152, -0.994792 },
	[4] = { 0.056023, 0.175220, -0.982934 },
	[5] = { 0.021658, 0.126798, -0.991692 },
}
-- Frozen old sword_3 keyframes with the pre-retune kf3-kf5 arm and hand keys (all other parts unchanged).
local function oldSword3(): any
	local keyframes = table.clone(OLD_SWORD[3].keyframes)
	for k, parts in pairs(OLD_SWORD3) do
		local keyframe = table.clone(keyframes[k])
		keyframe.poses = table.clone(keyframe.poses)
		for part, pose in pairs(parts) do
			keyframe.poses[part] = pose
		end
		keyframes[k] = keyframe
	end
	return keyframes
end

-- ---------------------------------------------------------------- offline R15 model (not Studio evidence)
-- Rigid transforms { R, p }; joint: Part1 = Part0 * C0 * Transform * C1^-1 (attachment rotations identity).
-- Attachment positions are APPROXIMATE default R15 block-rig values (not read from the game's avatar).
type CF = { R: Mat, p: Vec }
local IDENTITY: Mat = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
local function cf(r: Mat?, p: Vec?): CF
	return { R = r or IDENTITY, p = p or { 0, 0, 0 } }
end
local function T(x: number, y: number, z: number): CF
	return cf(nil, { x, y, z })
end
local function cmul(a: CF, b: CF): CF
	local q = apply(a.R, b.p)
	return cf(mul(a.R, b.R), { a.p[1] + q[1], a.p[2] + q[2], a.p[3] + q[3] })
end
local function inv(a: CF): CF
	local t: Mat = {
		{ a.R[1][1], a.R[2][1], a.R[3][1] },
		{ a.R[1][2], a.R[2][2], a.R[3][2] },
		{ a.R[1][3], a.R[2][3], a.R[3][3] },
	}
	local q = apply(t, a.p)
	return cf(t, { -q[1], -q[2], -q[3] })
end
local function point(c: CF, v: Vec): Vec
	local q = apply(c.R, v)
	return { c.p[1] + q[1], c.p[2] + q[2], c.p[3] + q[3] }
end
local function quat(m: Mat): { number }
	local tr = m[1][1] + m[2][2] + m[3][3]
	if tr > 0 then
		local s = math.sqrt(tr + 1) * 2
		return { 0.25 * s, (m[3][2] - m[2][3]) / s, (m[1][3] - m[3][1]) / s, (m[2][1] - m[1][2]) / s }
	elseif m[1][1] > m[2][2] and m[1][1] > m[3][3] then
		local s = math.sqrt(1 + m[1][1] - m[2][2] - m[3][3]) * 2
		return { (m[3][2] - m[2][3]) / s, 0.25 * s, (m[1][2] + m[2][1]) / s, (m[1][3] + m[3][1]) / s }
	elseif m[2][2] > m[3][3] then
		local s = math.sqrt(1 + m[2][2] - m[1][1] - m[3][3]) * 2
		return { (m[1][3] - m[3][1]) / s, (m[1][2] + m[2][1]) / s, 0.25 * s, (m[2][3] + m[3][2]) / s }
	end
	local s = math.sqrt(1 + m[3][3] - m[1][1] - m[2][2]) * 2
	return { (m[2][1] - m[1][2]) / s, (m[1][3] + m[3][1]) / s, (m[2][3] + m[3][2]) / s, 0.25 * s }
end
local function slerp(ma: Mat, mb: Mat, t: number): Mat
	local a, b = quat(ma), quat(mb)
	local d = a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]
	if d < 0 then
		b = { -b[1], -b[2], -b[3], -b[4] }
		d = -d
	end
	local wa, wb = 1 - t, t
	if d < 0.9995 then
		local th = math.acos(d)
		wa, wb = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
	end
	local q = { a[1] * wa + b[1] * wb, a[2] * wa + b[2] * wb, a[3] * wa + b[3] * wb, a[4] * wa + b[4] * wb }
	local n = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
	local w, x, y, z = q[1] / n, q[2] / n, q[3] / n, q[4] / n
	return {
		{ 1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w) },
		{ 2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w) },
		{ 2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y) },
	}
end
-- Same easing as MeleePoseDriver.ease (Linear / CubicV2).
local function ease(style: string?, direction: string?, u: number): number
	local x = math.clamp(u, 0, 1)
	if style ~= "CubicV2" then
		return x
	elseif direction == "Out" then
		return 1 - (1 - x) ^ 3
	elseif direction == "InOut" then
		return if x < 0.5 then 4 * x ^ 3 else 1 - ((-2 * x + 2) ^ 3) / 2
	end
	return x ^ 3
end
local function keyCF(pose: any): CF
	pose = pose or {}
	return cf(key(pose), { pose.x or 0, pose.y or 0, pose.z or 0 })
end
-- Per part as the driver: keyed neighbours, eased alpha of the leaving keyframe, CFrame Lerp (slerp).
local function sampleCF(keyframes: any, part: string, t: number): CF
	local before, after = nil, nil
	for _, kf in ipairs(keyframes) do
		if kf.poses and kf.poses[part] then
			if kf.time <= t then
				before = kf
			elseif after == nil then
				after = kf
			end
		end
	end
	if before == nil or after == nil then
		local only = before or after
		return keyCF(only and only.poses[part])
	end
	local alpha = ease(before.easing, before.direction, (t - before.time) / (after.time - before.time))
	local a, b = keyCF(before.poses[part]), keyCF(after.poses[part])
	local p = {}
	for i = 1, 3 do
		p[i] = a.p[i] + (b.p[i] - a.p[i]) * alpha
	end
	return cf(slerp(a.R, b.R, alpha), p)
end
local RIG = {
	root = { T(0, -1, 0), T(0, -0.2, 0) },
	waist = { T(0, 0.2, 0), T(0, -0.8, 0) },
	rightShoulder = { T(1, 0.563, 0), T(-0.5, 0.42, 0) },
	rightElbow = { T(0, -0.334, 0), T(0, 0.261, 0) },
	rightWrist = { T(0, -0.5, 0), T(0, 0.125, 0) },
	rightHip = { T(0.5, -0.2, 0), T(0, 0.42, 0) },
	leftHip = { T(-0.5, -0.2, 0), T(0, 0.42, 0) },
}
local RIGHT_GRIP = cmul(T(0, -0.15, 0), cf(rotX(-90)))
-- Ground plane in the HumanoidRootPart frame, the ONLY fitted parameter: mean of the four ground numbers measured
-- at f6ef170 (MEASURED_GROUND, residuals <= 0.03). The earlier measurements (sword_3 tip 0.5 and the old axe_1
-- head 1.35 below the ground, 4c555f7) gave -2.76; the same unchanged sword_3 keys measured 0.66 below at f6ef170,
-- so the terrain spot differed by about 0.16-0.19 studs.
local GROUND_Y = -2.57
local IDLE_HIP_FLEX = 22 -- legs are not keyed; the idle stance (hips 18-26 deg) is assumed for the thigh boxes
local function joint(parent: CF, j: { CF }, transform: CF): CF
	return cmul(cmul(cmul(parent, j[1]), transform), inv(j[2]))
end
-- World (HumanoidRootPart) frames at time t; grip = { pitch, z }.
local function frames(keyframes: any, t: number, pitch: number, gripZ: number): { [string]: CF }
	local lower = joint(cf(), RIG.root, sampleCF(keyframes, "LowerTorso", t))
	local upper = joint(lower, RIG.waist, sampleCF(keyframes, "UpperTorso", t))
	local arm = joint(upper, RIG.rightShoulder, sampleCF(keyframes, "RightUpperArm", t))
	local fore = joint(arm, RIG.rightElbow, sampleCF(keyframes, "RightLowerArm", t))
	local hand = joint(fore, RIG.rightWrist, sampleCF(keyframes, "RightHand", t))
	local grip = cmul(T(0, 0, gripZ), cf(rotX(pitch)))
	local flex = cf(rotX(IDLE_HIP_FLEX))
	return {
		lower = lower,
		upper = upper,
		handle = cmul(cmul(hand, RIGHT_GRIP), inv(grip)),
		rightThigh = cmul(cmul(cmul(lower, RIG.rightHip[1]), flex), inv(RIG.rightHip[2])),
		leftThigh = cmul(cmul(cmul(lower, RIG.leftHip[1]), flex), inv(RIG.leftHip[2])),
	}
end
local function sub(a: Vec, b: Vec): Vec
	return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end
local function lineAngle(a: Vec, b: Vec): number
	local g = angle(a, b)
	return math.min(g, 180 - g)
end
-- Tip velocity direction at time t (central difference, +-1/240 s) and the handle frame at t.
local DT = 1 / 240
local function tipMotion(keyframes: any, t: number, tipZ: number, pitch: number, gripZ: number): (Vec, CF)
	local a = point(frames(keyframes, t - DT, pitch, gripZ).handle, { 0, 0, tipZ })
	local b = point(frames(keyframes, t + DT, pitch, gripZ).handle, { 0, 0, tipZ })
	return sub(b, a), frames(keyframes, t, pitch, gripZ).handle
end
-- Signed distance from p to a box (frame c, half sizes h); negative inside.
local function boxDistance(c: CF, h: Vec, p: Vec): number
	local l = apply(inv(c).R, sub(p, c.p))
	local q = { math.abs(l[1]) - h[1], math.abs(l[2]) - h[2], math.abs(l[3]) - h[3] }
	local outside = math.sqrt(math.max(q[1], 0) ^ 2 + math.max(q[2], 0) ^ 2 + math.max(q[3], 0) ^ 2)
	return outside + math.min(math.max(q[1], q[2], q[3]), 0)
end
-- Prototype tool geometry, pinned against the server source in the model case.
local SWORD_TIP_Z = -4.4 -- blade centre -2.7, length 3.4
local AXE = { handleLength = 1.7, handleWidth = 0.35, headLength = 1.0 }
-- State measured in Studio at f6ef170 (before this slice): handle 2.8, gripPosZ 0, axe_1 hand rx per keyframe.
local F6_AXE = { handleLength = 2.8, gripZ = 0, handRx = { [3] = -42.9, [4] = -36.92, [5] = -38.91 } }
-- Studio at f6ef170, height above the terrain surface: { weapon, step, keyframe, tip-or-head-end }.
local MEASURED_GROUND: { { any } } =
	{ { "axe", 1, 3, 0.17 }, { "axe", 1, 4, 0.19 }, { "axe", 1, 5, 0.02 }, { "sword", 3, 3, -0.66 } }
-- Studio at f6ef170, axe butt to LowerTorso / UpperTorso / right thigh: { step, keyframe, l, u, t } (false = not
-- measured). Model metric: butt-end centre (Handle z = +length/2) box distance minus the handle half width.
local MEASURED_BUTT: { { any } } = {
	{ 1, 1, 0.94, 0.92, 0.90 }, -- idle
	{ 1, 3, 0.03, 0.14, 0.07 },
	{ 1, 4, 0.05, 0.15, 0.04 },
	{ 1, 5, 0.05, 0.15, 0.08 },
	{ 2, 3, 0.23, 0.14, 0.41 },
	{ 2, 4, false, 0, false }, -- inside UpperTorso
	{ 2, 5, 0.39, 0.14, 0.57 },
}
-- Model error E = largest residual of all the numbers above, rounded up (axe_2 contact LowerTorso: model 0.645 vs
-- 0.23, 0.415; the butt residuals are systematic, the model is optimistic in the swing and pessimistic at idle).
-- Targets add it as margin: head >= 0.3 + E above the ground, butt >= 0.2 + E from torso and thighs.
local MODEL_E = 0.42
local function bodyBoxes(f: { [string]: CF }): { { any } }
	return {
		{ f.lower, { 1, 0.2, 0.5 } },
		{ f.upper, { 1, 0.8, 0.5 } },
		{ f.rightThigh, { 0.5, 0.61, 0.5 } },
		{ f.leftThigh, { 0.5, 0.61, 0.5 } },
	}
end
-- axe_1 keyframes with the f6ef170 hand keys (only RightHand.rx differs from the current data).
local function f6Axe1(data: any): any
	local keyframes = table.clone(data.keyframes)
	for k, rx in pairs(F6_AXE.handRx) do
		local keyframe = table.clone(keyframes[k])
		keyframe.poses = table.clone(keyframe.poses)
		local hand = table.clone(keyframe.poses.RightHand)
		hand.rx = rx
		keyframe.poses.RightHand = hand
		keyframes[k] = keyframe
	end
	return keyframes
end
-- Handle rotation per frame as measured in Studio: frames at t = k/60 from the swing start; the client blends the
-- procedural pose over the animator pose (the neutral hold) with weight t / FADE_IN for t < FADE_IN
-- (MeleeAnimator: below:Lerp(target, weight)). Joint C0/C1 rotations are identity, so the Handle rotation is the
-- product of the part rotations, Rx(-90) and the grip pitch. Roll = twist about the blade axis (Handle Z) of the
-- handle-local frame-to-frame rotation (swing-twist); total = the whole frame-to-frame rotation angle.
local FADE_IN = 0.05
local CHAIN = { "LowerTorso", "UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand" }
local function handleRotation(neutralPoses: any, keyframes: any, t: number, pitch: number): Mat
	local w = if t <= 0 then 0 elseif t < FADE_IN then t / FADE_IN else 1
	local m = IDENTITY
	for _, part in ipairs(CHAIN) do
		m = mul(m, slerp(key(neutralPoses[part]), sampleCF(keyframes, part, t).R, w))
	end
	return mul(mul(m, rotX(-90)), rotX(-pitch))
end
-- Handle roll about the blade axis and total rotation (degrees) between two handle rotations.
local function handleTurn(previous: Mat, current: Mat): (number, number)
	local q = quat(mul(inv(cf(previous)).R, current))
	local w = math.abs(q[1])
	local z = if q[1] < 0 then -q[4] else q[4]
	return math.abs(math.deg(2 * math.atan2(z, w))), math.deg(2 * math.acos(math.clamp(w, -1, 1)))
end
-- Frames k/60 from `from` (default the swing start) to the last keyframe (recovery included).
local function rollPerFrame(neutralPoses: any, keyframes: any, pitch: number, from: number?): (number, number)
	local maxRoll, maxTotal = 0, 0
	local first = math.ceil((from or 0) * 60)
	local previous = handleRotation(neutralPoses, keyframes, (first - 1) / 60, pitch)
	for k = first, math.ceil(keyframes[#keyframes].time * 60) do
		local current = handleRotation(neutralPoses, keyframes, k / 60, pitch)
		local roll, total = handleTurn(previous, current)
		maxRoll = math.max(maxRoll, roll)
		maxTotal = math.max(maxTotal, total)
		previous = current
	end
	return maxRoll, maxTotal
end

-- Checks every calibrated number (MEASURED_GROUND on the f6ef170 axe_1 and the OLD sword_3 keys, MEASURED_BUTT)
-- and returns the largest residual.
local function calibratedResidual(s: any): number
	local worst = 0
	for _, m in ipairs(MEASURED_GROUND) do
		local data = calibrationStep(s, m[1], m[2])
		local t = data.keyframes[m[3]].time
		local height
		if m[1] == "axe" then
			local f = frames(f6Axe1(data), t, -70, F6_AXE.gripZ)
			height = point(f.handle, { 0, 0, -(F6_AXE.handleLength / 2 + AXE.headLength) })[2] - GROUND_Y
		else
			height = point(frames(oldSword3(), t, -70, 0).handle, { 0, 0, SWORD_TIP_Z })[2] - GROUND_Y
		end
		local residual = math.abs(height - m[4])
		assert(residual <= 0.05, string.format("%s_%d kf%d %.3f vs %.2f", m[1], m[2], m[3], height, m[4]))
		worst = math.max(worst, residual)
	end
	for _, m in ipairs(MEASURED_BUTT) do
		local data = s.poses.get("axe", m[1])
		local keyframes = if m[1] == 1 then f6Axe1(data) else data.keyframes
		local f = frames(keyframes, keyframes[m[2]].time, -70, F6_AXE.gripZ)
		local butt = point(f.handle, { 0, 0, F6_AXE.handleLength / 2 })
		local boxes = bodyBoxes(f)
		for i = 1, 3 do
			local measured = m[2 + i]
			if measured ~= false then
				local got = boxDistance(boxes[i][1], boxes[i][2], butt) - AXE.handleWidth / 2
				local residual = math.abs(got - measured)
				assert(
					residual <= MODEL_E,
					string.format("axe_%d kf%d butt %d: %.3f vs %.2f", m[1], m[2], i, got, measured)
				)
				worst = math.max(worst, residual)
			end
		end
	end
	return worst
end

-- Prototype sword sample points in the Handle frame { point, radius }: blade edge corners (blade 0.12 X x 0.3 Y,
-- z -1.0 .. -4.4), the tip, the guard corners (0.25 X x 1.6 Y x 0.3 Z at z -0.85, ends at Y +-0.8) and the handle
-- centreline from the grip to the pommel (Handle 0.4 x 0.4 x 1.4, pommel end z +0.7, radius = half width 0.2).
local SWORD_SAMPLES: { { p: Vec, r: number } } = {}
for i = 0, 34 do
	local z = -1.0 - 3.4 * i / 34
	for _, y in ipairs({ 0.15, -0.15 }) do
		for _, x in ipairs({ 0.06, -0.06 }) do
			table.insert(SWORD_SAMPLES, { p = { x, y, z }, r = 0 })
		end
	end
end
table.insert(SWORD_SAMPLES, { p = { 0, 0, SWORD_TIP_Z }, r = 0 })
for _, y in ipairs({ 0.8, -0.8 }) do
	for _, x in ipairs({ 0.125, -0.125 }) do
		for _, z in ipairs({ -0.7, -1.0 }) do
			table.insert(SWORD_SAMPLES, { p = { x, y, z }, r = 0 })
		end
	end
end
for j = 0, 7 do
	table.insert(SWORD_SAMPLES, { p = { 0, 0, 0.7 * j / 7 }, r = 0.2 })
end
-- Lowest sample above the ground and smallest sample-to-body distance (LowerTorso, UpperTorso, both thighs).
local function swordClearance(keyframes: any, t: number, pitch: number): (number, number)
	local f = frames(keyframes, t, pitch, 0)
	local boxes = bodyBoxes(f)
	local lowest, body = math.huge, math.huge
	for _, sample in ipairs(SWORD_SAMPLES) do
		local p = point(f.handle, sample.p)
		lowest = math.min(lowest, p[2] - sample.r - GROUND_Y)
		for _, box in ipairs(boxes) do
			body = math.min(body, boxDistance(box[1], box[2], p) - sample.r)
		end
	end
	return lowest, body
end
-- Minimum over t = wind-up key .. End (241 samples plus every keyframe time).
local function swordPathClearance(keyframes: any, pitch: number): (number, number)
	local times = {}
	local from, to = keyframes[2].time, keyframes[#keyframes].time
	for i = 0, 240 do
		table.insert(times, from + (to - from) * i / 240)
	end
	for k = 2, #keyframes do
		table.insert(times, keyframes[k].time)
	end
	local lowest, body = math.huge, math.huge
	for _, t in ipairs(times) do
		local l, b = swordClearance(keyframes, t, pitch)
		lowest, body = math.min(lowest, l), math.min(body, b)
	end
	return lowest, body
end

local cases: { Case } = {
	{
		name = "weapongrips known types: sword and axe -70 deg, both centred",
		run = function(s)
			local sword = s.grips.get("sword")
			assert(sword.gripPitchDeg == -70, "sword pitch")
			assert(sword.gripPosX == 0 and sword.gripPosY == 0 and sword.gripPosZ == 0, "sword grip centred")
			local axe = s.grips.get("axe")
			assert(axe.gripPitchDeg == -70, "axe pitch")
			-- gripPosZ 1.0 (1x1x4 axe) -> 0 (2.8 handle, f6ef170) -> 0.55 (1.7 handle): the butt touched the body in
			-- Studio, so it now ends 0.3 behind the right hand; see WeaponGrips.byType.axe.
			assert(
				axe.gripPosX == 0 and axe.gripPosY == 0 and axe.gripPosZ == 0.55,
				"axe grip 0.55 toward the butt"
			)
		end,
	},
	{
		name = "weapongrips unknown, nil and non-string types keep the legacy -50 deg grip without error",
		run = function(s)
			for _, weaponType in ipairs({ "pickaxe", "", "Sword" }) do
				local grip = s.grips.get(weaponType)
				assert(grip.gripPitchDeg == -50, tostring(weaponType) .. " legacy pitch")
				assert(grip.gripPosX == 0 and grip.gripPosY == 0 and grip.gripPosZ == 0, "legacy offset")
			end
			for _, weaponType in ipairs({ 1, true, {} } :: { any }) do
				assert(s.grips.get(weaponType).gripPitchDeg == -50, "non-string legacy")
			end
			assert(s.grips.get(nil).gripPitchDeg == -50, "nil legacy")
			assert(s.grips.LEGACY.gripPitchDeg == -50, "legacy constant is the pre-module grip")
		end,
	},
	{
		name = "weapongrips returns copies, numbers only, finite and in range",
		run = function(s)
			local copy = s.grips.get("sword")
			copy.gripPitchDeg = 999
			assert(s.grips.get("sword").gripPitchDeg == -70, "get returns a copy")
			local legacy = s.grips.get(nil)
			legacy.gripPosZ = 5
			assert(s.grips.LEGACY.gripPosZ == 0, "legacy not mutated through get")
			local all = { LEGACY = s.grips.LEGACY }
			for weaponType, grip in pairs(s.grips.byType) do
				all[weaponType] = grip
			end
			for name, grip in pairs(all) do
				local fields = 0
				for field, value in pairs(grip) do
					fields += 1
					assert(
						type(field) == "string" and isFinite(value),
						name .. "." .. tostring(field) .. " finite"
					)
				end
				assert(fields == 4, name .. " has exactly the four grip fields")
				-- tilt from vertical = pitch + 90: keep the blade between vertical and horizontal
				assert(grip.gripPitchDeg >= -90 and grip.gripPitchDeg <= 0, name .. " pitch in [-90, 0]")
				for _, field in ipairs({ "gripPosX", "gripPosY", "gripPosZ" }) do
					assert(math.abs(grip[field]) <= 2, name .. "." .. field .. " within 2 studs")
				end
			end
		end,
	},
	{
		name = "weapongrips the melee pose data has a grip for every weaponType it animates",
		run = function(s)
			-- A two-handed variant is held with the grip of its base type (the server knows only weaponType).
			local baseOf: { [string]: string } = {}
			for base, variant in pairs(s.animations.twoHandedType) do
				baseOf[variant] = base
				assert(s.grips.byType[variant] == nil, variant .. " has no grip row of its own")
			end
			for weaponType in pairs(s.poses.animations) do
				assert(s.grips.byType[baseOf[weaponType] or weaponType] ~= nil, weaponType .. " has a grip")
			end
		end,
	},
	{
		name = "weapongrips FK: compensated keys (sword frozen) with the new grip keep the tuned -50 deg blade direction per key",
		run = function(s)
			local checked = 0
			local failures = {}
			for _, step in ipairs(STEPS) do
				local data = calibrationStep(s, step[1], step[2])
				local pitch = s.grips.get(step[1]).gripPitchDeg
				local baseline = BASELINE[data.name]
				assert(baseline, data.name .. " has a baseline")
				for index, keyframe in ipairs(data.keyframes) do
					if keyframe.neutral then
						continue
					end
					local expected = baseline[index]
					assert(expected, string.format("%s keyframe %d has a baseline", data.name, index))
					local err = angle(bladeDirection(keyframe.poses, pitch), expected)
					if err > TOLERANCE_DEG then
						table.insert(
							failures,
							string.format("%s kf%d off by %.3f deg", data.name, index, err)
						)
					end
					checked += 1
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
			assert(checked == 20, "20 non-neutral keys checked, got " .. checked)
		end,
	},
	{
		name = "weapongrips FK: neutral hand keys stay zero, so the ready hold raises the blade 20 deg",
		run = function(s)
			for _, step in ipairs(STEPS) do
				local data = s.poses.get(step[1], step[2])
				local pitch = s.grips.get(step[1]).gripPitchDeg
				for _, which in ipairs({ 1, #data.keyframes }) do
					local poses = data.keyframes[which].poses
					local hand = poses.RightHand
					assert(hand and next(hand) == nil, data.name .. " neutral RightHand is rest")
					local old = bladeDirection(poses, OLD_GRIP_PITCH)
					local new = bladeDirection(poses, pitch)
					assert(math.abs(angle(old, new) - 20) < 1e-6, data.name .. " hold turned by 20 deg")
					local up = { 0, 1, 0 }
					assert(angle(new, up) < angle(old, up), data.name .. " hold is more upright")
				end
			end
		end,
	},
	{
		name = "weapongrips edge twist: frozen sword_1/sword_2 forward edge (-Y) matches the frozen pre-twist s * Handle X",
		run = function(s)
			local checked = 0
			local failures = {}
			for _, name in ipairs(TWISTED_STEPS) do
				local data = OLD_SWORD[tonumber(string.sub(name, -1)) :: number]
				local pitch = s.grips.get("sword").gripPitchDeg
				local baseline = EDGE_BASELINE[data.name]
				assert(EDGE_SIGN[data.name] ~= nil, data.name .. " has a sign")
				for k, keyframe in ipairs(data.keyframes) do
					if keyframe.neutral then
						continue
					end
					local expected = baseline[k]
					assert(expected, string.format("%s keyframe %d has an edge baseline", data.name, k))
					local edge = handleAxis(keyframe.poses, pitch, { 0, -1, 0 })
					local err = angle(edge, expected)
					if err > TOLERANCE_DEG then
						table.insert(
							failures,
							string.format("%s kf%d edge off by %.3f deg", data.name, k, err)
						)
					end
					local blade = handleAxis(keyframe.poses, pitch, { 0, 0, -1 })
					assert(
						math.abs(angle(expected, blade) - 90) < 0.05,
						"frozen edge is perpendicular to the blade"
					)
					checked += 1
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
			assert(
				checked == 8 and #TWISTED_STEPS == 2,
				"8 twisted keys (sword_1, sword_2) checked, got " .. checked
			)
		end,
	},
	{
		name = "weapongrips edge twist: the frozen pre-twist sword_2 keys reproduce both frozen baselines",
		run = function(s)
			-- Ties PRE_TWIST_SWORD2 (used by the calibration cases) to the frozen blade and edge vectors.
			local data = OLD_SWORD[2]
			local pitch = s.grips.get("sword").gripPitchDeg
			local old = preTwistSword2()
			for k = 2, 5 do
				local poses = old[k].poses
				local edge = handleAxis(poses, pitch, { EDGE_SIGN.sword_2, 0, 0 })
				assert(
					angle(edge, EDGE_BASELINE.sword_2[k]) <= TOLERANCE_DEG,
					"pre-twist sword_2 edge kf" .. k
				)
				assert(
					angle(bladeDirection(poses, pitch), BASELINE.sword_2[k]) <= TOLERANCE_DEG,
					"pre-twist sword_2 blade kf" .. k
				)
			end
			assert(
				old[1].easing == "CubicV2" and old[1].direction == "Out",
				"pre-twist first segment CubicV2 Out"
			)
			assert(data.keyframes[1].easing == "Linear", "twisted sword_2 first segment Linear")
		end,
	},
	{
		name = "weapongrips model: offline R15 FK reproduces the pre-change Studio edge angles within 5 deg",
		run = function(s)
			-- Measured BEFORE the change: edge (old Handle X) vs tip velocity at contact sword_1 8.2, sword_2 19.0,
			-- sword_3 76.8 deg; idle Handle +Y about (0.06, 0.33, 0.94). The twist maps old X to -s * new Y and keeps
			-- the tip path (slerp(A Q, B Q) = slerp(A, B) Q), so the frozen twisted sword_1 keys measure the old
			-- edge on Handle Y. sword_2 runs on the FROZEN pre-twist data (its first segment easing changed too, so
			-- the current tip path differs); sword_3 is untwisted (Handle X) and runs on the FROZEN OLD kf3-kf5 keys.
			local pitch = s.grips.get("sword").gripPitchDeg
			local measured = { 8.2, 19.0, 76.8 }
			for index = 1, 3 do
				local data = OLD_SWORD[index]
				local keyframes = if index == 2
					then preTwistSword2()
					elseif index == 3 then oldSword3()
					else data.keyframes
				local velocity, handle = tipMotion(keyframes, data.markers.Hit, SWORD_TIP_Z, pitch, 0)
				local oldEdge = apply(handle.R, if index == 1 then { 0, 1, 0 } else { 1, 0, 0 })
				local got = lineAngle(oldEdge, velocity)
				assert(
					math.abs(got - measured[index]) <= 5,
					string.format("%s model %.1f vs measured %.1f", data.name, got, measured[index])
				)
			end
			local idle = frames(s.poses.get("sword", 1).keyframes, 0, pitch, 0).handle
			assert(angle(apply(idle.R, { 0, 1, 0 }), { 0.06, 0.33, 0.94 }) <= 5, "idle Handle +Y as measured")
		end,
	},
	{
		name = "weapongrips model: ground plane and axe butt reproduce the Studio numbers at f6ef170 within E",
		run = function(s)
			local worst = calibratedResidual(s)
			-- E is the largest residual (rounded up), not an arbitrary margin
			assert(worst > MODEL_E - 0.01, string.format("largest residual %.3f vs E %.2f", worst, MODEL_E))
		end,
	},
	{
		name = "weapongrips model: handle roll per frame reproduces Studio (sword_1 27.8, pre-twist sword_2 42.4)",
		run = function(s)
			local driver = s.read("src/shared/Eldoria/MeleePoseDriver.luau")
			assert(string.find(driver, "MeleePoseDriver.FADE_IN = 0.05", 1, true), "FADE_IN pinned")
			local pitch = s.grips.get("sword").gripPitchDeg
			-- Studio values (f6ef170): max Handle roll about the blade axis per 1/60 s frame over the step. The
			-- sword_1 value was reported for its wind-up; the model maximum lies just after the wind-up key (t 0.10,
			-- wind-up -> contact). sword_2 was measured on the untwisted keys: frozen pre-twist data. Tolerance 2
			-- deg; the sampling phase alone moves the model 0-7 deg.
			local calibrated = { 27.8, 42.4 }
			for index = 1, 2 do
				local data = OLD_SWORD[index]
				local keyframes = if index == 2 then preTwistSword2() else data.keyframes
				local roll, total = rollPerFrame(s.poses.NEUTRAL, keyframes, pitch)
				assert(
					math.abs(roll - calibrated[index]) <= 2,
					string.format("%s roll %.1f vs Studio %.1f", data.name, roll, calibrated[index])
				)
				assert(total >= roll and total < 90, data.name .. " total rotation bounds the roll")
			end
		end,
	},
	{
		name = "weapongrips model: frozen twisted sword_2 handle roll <= 45 deg/frame over the whole step incl. recovery",
		run = function(s)
			local pitch = s.grips.get("sword").gripPitchDeg
			local data = OLD_SWORD[2]
			assert(data.keyframes[#data.keyframes].time == data.markers.End, "frames run to the End marker")
			local roll, total = rollPerFrame(s.poses.NEUTRAL, data.keyframes, pitch)
			assert(roll <= 45, string.format("sword_2 roll %.1f deg/frame <= 45", roll))
			assert(total >= roll and total < 90, "total rotation bounds the roll")
			-- recovery: settle key -> neutral (the twisted settle key rolls back to the untwisted neutral hold)
			local recovery = rollPerFrame(s.poses.NEUTRAL, data.keyframes, pitch, data.markers.TrailOff)
			assert(recovery > 10 and recovery <= 45, string.format("sword_2 recovery roll %.1f", recovery))
		end,
	},
	{
		name = "weapongrips model: the forward edge (-Y) leads the tip velocity at contact for sword_1, sword_2, sword_3",
		run = function(s)
			local pitch = s.grips.get("sword").gripPitchDeg
			for _, index in ipairs({ 1, 2, 3 }) do -- signed angle: the back edge (+Y) leading fails (~160 deg)
				local data = s.poses.get("sword", index)
				local velocity, handle = tipMotion(data.keyframes, data.markers.Hit, SWORD_TIP_Z, pitch, 0)
				local edge = apply(handle.R, { 0, -1, 0 })
				local got = angle(edge, velocity)
				assert(
					got <= 25,
					string.format("%s forward edge %.1f deg from the tip velocity", data.name, got)
				)
			end
		end,
	},
	{
		name = "weapongrips model: axe head >= 0.3 + E above ground, butt >= 0.2 + E from the body, wind-up to settle",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			-- handle 2.8 -> 1.7 and head centre -1.9 -> -1.35 (= -(0.85 + 0.5)) with gripPosZ 0.55: the butt touched
			-- the body in Studio at f6ef170; the hand-to-head-tip reach stays 2.4.
			assert(
				string.find(server, "local AXE_HANDLE_SIZE = Vector3.new(0.35, 0.35, 1.7)", 1, true)
					and string.find(server, "local AXE_HEAD_SIZE = Vector3.new(0.45, 0.45, 1.0)", 1, true)
					and string.find(server, "local AXE_HEAD_Z = -1.35", 1, true),
				"model geometry matches the server prototype axe"
			)
			local sword = s.defs.swordPrototype(nil)
			assert(
				sword.blade.size.x == 0.12
					and sword.blade.size.y == 0.3
					and sword.blade.size.z == 3.4
					and sword.guard.size.x == 0.25
					and sword.guard.size.y == 1.6
					and sword.guard.size.z == 0.3,
				"prototype sword edge on Handle Y (blade 0.12 X x 0.3 Y, guard 1.6 on Y)"
			)
			assert(
				string.find(server, "WeaponDefs.swordPrototype(lengthStuds)", 1, true) ~= nil
					and string.find(server, "Vector3.new(p.size.x, p.size.y, p.size.z)", 1, true) ~= nil
					and string.find(server, "vectorOf(geometry.handle)", 1, true) ~= nil
					and string.find(server, "vectorOf(geometry.guard), data.Color", 1, true) ~= nil
					and string.find(server, "geometry.guard.z }", 1, true) ~= nil
					and string.find(
						server,
						"vectorOf(geometry.blade), Color3.fromRGB(220, 220, 230)",
						1,
						true
					) ~= nil
					and string.find(server, "geometry.blade.z,", 1, true) ~= nil,
				"the server builds the sword from WeaponDefs.swordPrototype (axes and both offsets mapped as is)"
			)
			local grip = s.grips.get("axe")
			local tipZ = -(AXE.handleLength / 2 + AXE.headLength)
			local buttZ = AXE.handleLength / 2
			assert(math.abs(grip.gripPosZ - tipZ - 2.4) < 1e-9, "hand-to-head-tip reach stays 2.4")
			assert(math.abs(buttZ - grip.gripPosZ - 0.3) < 1e-9, "butt ends 0.3 behind the right hand")
			for step = 1, 2 do
				local data = s.poses.get("axe", step)
				local times = {}
				local from, to = data.keyframes[2].time, data.keyframes[5].time
				for i = 0, 60 do
					table.insert(times, from + (to - from) * i / 60)
				end
				for k = 3, 5 do -- contact, overshoot, settle exactly
					table.insert(times, data.keyframes[k].time)
				end
				for _, t in ipairs(times) do
					local f = frames(data.keyframes, t, grip.gripPitchDeg, grip.gripPosZ)
					local head = point(f.handle, { 0, 0, tipZ })[2] - GROUND_Y
					assert(head >= 0.3 + MODEL_E, string.format("%s head %.2f at t=%.3f", data.name, head, t))
					for j = 0, 10 do -- handle from the grip point to the butt end
						local p = point(f.handle, { 0, 0, grip.gripPosZ + (buttZ - grip.gripPosZ) * j / 10 })
						for i, box in ipairs(bodyBoxes(f)) do
							local clear = boxDistance(box[1], box[2], p) - AXE.handleWidth / 2
							assert(
								clear >= 0.2 + MODEL_E,
								string.format(
									"%s handle %.2f from body box %d at t=%.3f",
									data.name,
									clear,
									i,
									t
								)
							)
						end
					end
				end
			end
		end,
	},
	{
		name = "weapongrips sword_3: the frozen old kf3-kf5 keys reproduce the old frozen blade vectors",
		run = function(s)
			-- Ties OLD_SWORD3 (used by the calibration cases) to the pre-retune BASELINE vectors.
			local pitch = s.grips.get("sword").gripPitchDeg
			local old = oldSword3()
			for k = 3, 5 do
				local err = angle(bladeDirection(old[k].poses, pitch), OLD_SWORD3_BASELINE[k])
				assert(err <= TOLERANCE_DEG, string.format("old sword_3 kf%d off by %.3f deg", k, err))
				assert(
					angle(OLD_SWORD3_BASELINE[k], BASELINE.sword_3[k]) > 15,
					"BASELINE holds the retuned keys"
				)
			end
		end,
	},
	{
		name = "weapongrips model: frozen retuned sword_3 blade, guard and pommel clear the ground and body, contact elevation -15",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local sword = s.defs.swordPrototype(nil)
			assert(
				sword.handle.size.x == 0.4
					and sword.handle.size.y == 0.4
					and sword.handle.size.z == 1.4
					and sword.guard.size.x == 0.25
					and sword.guard.size.y == 1.6
					and sword.guard.size.z == 0.3
					and sword.guard.z == -0.85
					and sword.blade.size.x == 0.12
					and sword.blade.size.y == 0.3
					and sword.blade.size.z == 3.4
					and sword.blade.z == -2.7,
				"sample geometry matches the default prototype sword (handle, guard at -0.85, blade at -2.7)"
			)
			assert(
				string.find(server, "WeaponDefs.swordPrototype(lengthStuds)", 1, true) ~= nil
					and string.find(server, "Vector3.new(p.size.x, p.size.y, p.size.z)", 1, true) ~= nil
					and string.find(server, "vectorOf(geometry.handle)", 1, true) ~= nil
					and string.find(server, "vectorOf(geometry.guard), data.Color", 1, true) ~= nil
					and string.find(server, "geometry.guard.z }", 1, true) ~= nil
					and string.find(
						server,
						"vectorOf(geometry.blade), Color3.fromRGB(220, 220, 230)",
						1,
						true
					) ~= nil
					and string.find(server, "geometry.blade.z,", 1, true) ~= nil,
				"the server builds the sword from WeaponDefs.swordPrototype (axes and both offsets mapped as is)"
			)
			-- E = MODEL_E (0.42 >= max(largest calibrated residual, 0.1)): the same E as the axe case.
			local e = MODEL_E -- 0.42 >= max(calibratedResidual, 0.1), same E as the axe case (no threshold lowering)
			local pitch = s.grips.get("sword").gripPitchDeg
			local data = OLD_SWORD[3]
			-- unchanged wind-up key and neutral End hold alone meet the targets (outside the kf3-kf5 retune)
			for _, k in ipairs({ 2, #data.keyframes }) do
				local lowest, body = swordClearance(data.keyframes, data.keyframes[k].time, pitch)
				assert(
					lowest >= 0.3 + e and body >= 0.2 + e,
					string.format("sword_3 kf%d %.2f / %.2f", k, lowest, body)
				)
			end
			local lowest, body = swordPathClearance(data.keyframes, pitch)
			assert(
				lowest >= 0.3 + e,
				string.format("sword_3 lowest sample %.3f above ground < %.3f", lowest, 0.3 + e)
			)
			assert(body >= 0.2 + e, string.format("sword_3 sample %.3f from the body < %.3f", body, 0.2 + e))
			-- the frozen old keys fail the same metric (their tip was 0.66 below the terrain in Studio)
			local oldLowest = swordPathClearance(oldSword3(), pitch)
			assert(
				oldLowest < 0,
				string.format("old sword_3 keys lowest %.3f must be below the ground", oldLowest)
			)
			-- world contact elevation (owner decision: about -15, was -35)
			local f = frames(data.keyframes, data.markers.Hit, pitch, 0)
			local blade = apply(f.handle.R, { 0, 0, -1 })
			local elevation = math.deg(math.asin(blade[2]))
			assert(
				math.abs(elevation - -15) <= 1,
				string.format("sword_3 contact elevation %.2f vs -15", elevation)
			)
			-- handle roll per frame over the whole step (pop guard: MeleeDriverCases; leading edge: case above)
			local roll, total = rollPerFrame(s.poses.NEUTRAL, data.keyframes, pitch)
			assert(roll <= 45 and total < 90, string.format("sword_3 roll %.1f total %.1f", roll, total))
		end,
	},
	{
		name = "weapongrips one-handed axe: the left arm keeps its balance keys and no longer reaches across",
		run = function(s)
			-- Owner decision: the left hand cannot reach the shortened handle and there is no IK, so the axe steps use
			-- the sword balance keys. The old two-handed keys turned the left arm across (ry -60 .. -90).
			for step = 1, 2 do
				local data = s.poses.get("axe", step)
				local keyed = 0
				for k, keyframe in ipairs(data.keyframes) do
					local left = keyframe.poses.LeftUpperArm
					if left ~= nil then
						assert(
							(left.ry or 0) > -30,
							string.format("%s kf%d LeftUpperArm.ry %s", data.name, k, tostring(left.ry))
						)
						if not keyframe.neutral then
							keyed += 1
						end
					end
				end
				assert(keyed == 4, data.name .. " keys LeftUpperArm on every non-neutral keyframe")
			end
		end,
	},
	{
		name = "weapongrips dagger: exact grip values (-70 deg, centred, gripPosZ 0)",
		run = function(s)
			local grip = s.grips.get("dagger")
			assert(grip.gripPitchDeg == -70, "dagger pitch")
			assert(
				grip.gripPosX == 0 and grip.gripPosY == 0 and grip.gripPosZ == 0,
				"dagger grip centred, posZ 0"
			)
			assert(s.grips.byType.dagger ~= s.grips.LEGACY, "dagger has its own entry")
		end,
	},
	{
		name = "weapongrips dagger model: at every Hit marker the blade points forward, tip clear of torso and head",
		run = function(s)
			-- Offline FK only (see the model header). ASSUMED blade: 0.9 studs, tip at part-local -Z from the hand
			-- grip point (gripPosZ 0); no dagger model exists. Cones are stated from intent, not read off the data:
			-- stabs (1, 3) thrust forward and level: within 25 deg of forward (-Z), elevation -25..+10 (a crouch stab
			-- may point slightly down); the short diagonal slash (2) crosses the front: within 45 deg of forward,
			-- elevation -25..+30. "Not into the body / not behind" = every blade is within 45 deg of forward.
			local DAGGER_BLADE_Z = -0.9
			local CONES = { { 25, -25, 10 }, { 45, -25, 30 }, { 25, -25, 10 } }
			local grip = s.grips.get("dagger")
			for step = 1, 3 do
				local data = s.poses.get("dagger", step)
				local hitKey = data.keyframes[3]
				assert(math.abs(hitKey.time - data.markers.Hit) < 1e-9, data.name .. " kf3 is the Hit key")
				local f = frames(data.keyframes, data.markers.Hit, grip.gripPitchDeg, grip.gripPosZ)
				local blade = apply(f.handle.R, { 0, 0, -1 })
				local off = angle(blade, { 0, 0, -1 })
				local elevation = math.deg(math.asin(blade[2]))
				local cone = CONES[step]
				assert(
					off <= cone[1],
					string.format("%s blade %.1f deg off forward > %d", data.name, off, cone[1])
				)
				assert(
					elevation >= cone[2] and elevation <= cone[3],
					string.format("%s elevation %.1f outside %d..%d", data.name, elevation, cone[2], cone[3])
				)
				assert(off <= 45, data.name .. " never into the body or behind")
				local tip = point(f.handle, { 0, 0, DAGGER_BLADE_Z })
				local head = cmul(f.upper, T(0, 1.4, 0)) -- head box centre above the neck, generous 0.6 half size
				local boxes = bodyBoxes(f)
				table.insert(boxes, { head :: any, { 0.6, 0.6, 0.6 } :: any })
				for i, box in ipairs(boxes) do
					local clear = boxDistance(box[1], box[2], tip)
					assert(
						clear >= 0.5,
						string.format("%s tip %.2f from body box %d at Hit", data.name, clear, i)
					)
				end
			end
		end,
	},
	{
		name = "weapongrips dagger model: handle roll <= 45 deg/frame over every dagger step incl. recovery",
		run = function(s)
			local pitch = s.grips.get("dagger").gripPitchDeg
			for step = 1, 3 do
				local data = s.poses.get("dagger", step)
				local roll, total = rollPerFrame(s.poses.NEUTRAL, data.keyframes, pitch)
				assert(roll <= 45, string.format("%s roll %.1f deg/frame <= 45", data.name, roll))
				assert(total < 90, string.format("%s total rotation %.1f < 90", data.name, total))
			end
		end,
	},
	{
		name = "weapongrips dagger: stance limits and resting legs",
		run = function(s)
			for step = 1, 3 do
				local data = s.poses.get("dagger", step)
				for k, keyframe in ipairs(data.keyframes) do
					for part in pairs(keyframe.poses) do
						assert(
							not string.find(part, "Leg") and not string.find(part, "Foot"),
							data.name .. " keys no leg part"
						)
					end
					if keyframe.neutral then
						continue
					end
					local lower, upper = keyframe.poses.LowerTorso, keyframe.poses.UpperTorso
					assert(
						(lower.y or 0) >= -0.10 - 1e-9,
						string.format("%s kf%d LowerTorso.y", data.name, k)
					)
					assert(
						(lower.z or 0) >= -0.40 - 1e-9,
						string.format("%s kf%d LowerTorso.z", data.name, k)
					)
					assert(
						(upper.rx or 0) >= -20 and (upper.rx or 0) <= -10,
						string.format("%s kf%d UpperTorso.rx %s", data.name, k, tostring(upper.rx))
					)
				end
			end
		end,
	},
}

-- ---------------------------------------------------------------- hammer
-- Model geometry: haft as the prototype axe handle
-- (0.35 x 0.35 x 1.7, centred on the Handle, butt at z +0.85) and a head box 0.9 X x 0.9 Y x 1.1 Z at the -Z end
-- (z -0.85 .. -1.95, centre -1.4). Hammer rows no longer use the generic 1x1x4 + 0.6x0.6x2 prototype: the server builds
-- WeaponDefs.prototypeParts, pinned to stay inside this envelope by the case below. No mesh exists. Same model, ground plane and E
-- as the axe case; the model has no Head/neck frame, so head-to-head clearance is NOT checked.
local HAMMER = { haftLength = 1.7, haftWidth = 0.35, headHalf = { 0.45, 0.45, 0.55 }, headZ = -1.4 }
local HAMMER_HEAD_SAMPLES: { Vec } = {}
for _, x in ipairs({ -1, 0, 1 }) do
	for _, y in ipairs({ -1, 0, 1 }) do
		for _, z in ipairs({ -1, 0, 1 }) do
			table.insert(HAMMER_HEAD_SAMPLES, {
				x * HAMMER.headHalf[1],
				y * HAMMER.headHalf[2],
				HAMMER.headZ + z * HAMMER.headHalf[3],
			})
		end
	end
end
-- Lowest head sample above the ground and smallest head/haft distance to the body boxes over wind-up .. End.
local function hammerPathClearance(keyframes: any, grip: any): (number, number)
	local times = {}
	local from, to = keyframes[2].time, keyframes[#keyframes].time
	for i = 0, 240 do
		table.insert(times, from + (to - from) * i / 240)
	end
	for k = 2, #keyframes do
		table.insert(times, keyframes[k].time)
	end
	local headFront = HAMMER.headZ + HAMMER.headHalf[3]
	local lowest, body = math.huge, math.huge
	for _, t in ipairs(times) do
		local f = frames(keyframes, t, grip.gripPitchDeg, grip.gripPosZ)
		local boxes = bodyBoxes(f)
		local samples: { { p: Vec, r: number } } = {}
		for _, v in ipairs(HAMMER_HEAD_SAMPLES) do
			table.insert(samples, { p = point(f.handle, v), r = 0 })
		end
		for j = 0, 20 do -- haft centreline from the head to the butt
			local z = headFront + (HAMMER.haftLength / 2 - headFront) * j / 20
			table.insert(samples, { p = point(f.handle, { 0, 0, z }), r = HAMMER.haftWidth / 2 })
		end
		for _, sample in ipairs(samples) do
			lowest = math.min(lowest, sample.p[2] - sample.r - GROUND_Y)
			for _, box in ipairs(boxes) do
				body = math.min(body, boxDistance(box[1], box[2], sample.p) - sample.r)
			end
		end
	end
	return lowest, body
end
-- World haft direction (Handle -Z) at t: elevation (deg, + up) and azimuth from forward (deg, + toward the left).
local function hammerHaft(keyframes: any, t: number, grip: any): (number, number, Vec)
	local d = apply(frames(keyframes, t, grip.gripPitchDeg, grip.gripPosZ).handle.R, { 0, 0, -1 })
	return math.deg(math.asin(d[2])), math.deg(math.atan2(-d[1], -d[3])), d
end

table.insert(cases, {
	name = "weapongrips hammer: grip as the axe, -70 deg and gripPosZ 0.55 (butt 0.3 behind the hand, ASSUMED haft)",
	run = function(s)
		local grip = s.grips.get("hammer")
		assert(
			grip.gripPitchDeg == -70 and grip.gripPosX == 0 and grip.gripPosY == 0,
			"hammer pitch and centring"
		)
		assert(grip.gripPosZ == 0.55, "hammer gripPosZ 0.55")
		assert(math.abs(HAMMER.haftLength / 2 - grip.gripPosZ - 0.3) < 1e-9, "butt ends 0.3 behind the hand")
	end,
})
table.insert(cases, {
	name = "weapongrips hammer: every prototype hammer stays inside the modelled haft and head envelope",
	run = function(s)
		local hammers = 0
		for _, row in ipairs(s.defs.rows) do
			if row.weaponType == "hammer" then
				hammers += 1
				local parts = s.defs.prototypeParts(row)
				local haft, head = parts[1], parts[2]
				assert(
					haft.size.x == HAMMER.haftWidth
						and haft.size.y == HAMMER.haftWidth
						and haft.size.z == HAMMER.haftLength
						and haft.z == 0,
					row.id .. " haft"
				)
				assert(
					head.size.x / 2 <= HAMMER.headHalf[1] and head.size.y / 2 <= HAMMER.headHalf[2],
					row.id .. " head cross-section"
				)
				assert(
					head.z - head.size.z / 2 >= HAMMER.headZ - HAMMER.headHalf[3] - 1e-9
						and head.z + head.size.z / 2 <= HAMMER.headZ + HAMMER.headHalf[3] + 1e-9,
					row.id .. " head span"
				)
			end
		end
		assert(hammers == 8, "eight hammers")
	end,
})
table.insert(cases, {
	name = "weapongrips getForItem: identity without an override, merges finite known fields, roll only from an override",
	run = function(s)
		local g = s.grips
		local count = 0
		local rolled = { AxeOrcCleaver = true, HammerHumanWarhammer = true, SpearHalberd = true }
		for id, override in pairs(g.byItem) do
			count += 1
			assert(s.defs.byId[id] ~= nil, "override for unknown item " .. id)
			for field, value in pairs(override) do
				assert(rolled[id] and field == "gripRollDeg" and value == 180, id .. "." .. field)
			end
		end
		assert(count == 3, "exactly the three rolled items")
		for _, weaponType in ipairs({ "sword", "axe", "spear", "hammer", "dagger", "unknown" }) do
			local base, item = g.get(weaponType), g.getForItem(weaponType, "IronSword")
			for field, value in pairs(base) do
				assert(item[field] == value, weaponType .. "." .. field)
			end
			assert(item.gripRollDeg == nil, weaponType .. " has no roll")
		end
		local overrides = {
			Cleaver = { gripRollDeg = 180, gripPosZ = 0.4, other = 3 },
			Broken = { gripRollDeg = 0 / 0, gripPitchDeg = math.huge, gripPosX = "1", gripPosY = -math.huge },
		}
		local cleaver = g.getForItem("axe", "Cleaver", overrides)
		assert(cleaver.gripRollDeg == 180 and cleaver.gripPosZ == 0.4, "override applied")
		assert(cleaver.gripPitchDeg == -70 and cleaver.gripPosX == 0, "other fields from the type")
		assert(cleaver.other == nil, "unknown field ignored")
		local broken = g.getForItem("axe", "Broken", overrides)
		assert(broken.gripRollDeg == nil and broken.gripPitchDeg == -70, "non-finite rejected")
		assert(broken.gripPosX == 0 and broken.gripPosY == 0, "non-number and -inf rejected")
		assert(g.getForItem("axe", nil, overrides).gripPosZ == 0.55, "nil item id")
		assert(g.byType.axe.gripPosZ == 0.55, "byType not mutated")
	end,
})
table.insert(cases, {
	name = "weapongrips cleaver: the real override rolls 180 deg, the blade stays, the hatchet has no override",
	run = function(s)
		local g = s.grips
		local axe, cleaver = g.get("axe"), g.getForItem("axe", "AxeOrcCleaver")
		assert(cleaver.gripRollDeg == 180, "cleaver roll")
		for field, value in pairs(axe) do
			assert(cleaver[field] == value, "cleaver keeps the axe " .. field)
		end
		assert(g.byItem.AxeHumanHatchet == nil, "no hatchet override")
		assert(g.getForItem("axe", "AxeHumanHatchet").gripRollDeg == nil, "hatchet has no roll")
		-- Grip rotation R = Rz(roll) * Rx(pitch). Hand-frame vector of a handle vector v is R^-1 * v = Rx(-pitch) * Rz(-roll) * v.
		local function inHand(grip: any, v: Vec): Vec
			return apply(mul(rotX(-grip.gripPitchDeg), rotZ(-(grip.gripRollDeg or 0))), v)
		end
		local blade, plain = inHand(cleaver, { 0, 0, -1 }), inHand(axe, { 0, 0, -1 })
		local edge, forward = inHand(cleaver, { 0, 1, 0 }), inHand(axe, { 0, -1, 0 })
		for i = 1, 3 do
			assert(math.abs(blade[i] - plain[i]) < 1e-12, "blade direction unchanged")
			assert(math.abs(edge[i] - forward[i]) < 1e-12, "cleaver +Y edge lands where the -Y edge is")
		end
	end,
})
table.insert(cases, {
	name = "weapongrips roll: Grip = T * Rz(roll) * Rx(pitch) keeps the blade direction, roll 0 is the old grip",
	run = function(s)
		-- Rotation part of Handle = Hand * Rx(-90) * Grip^-1 (Grip^-1 = transpose of the rotation).
		local function transpose(m: Mat): Mat
			return {
				{ m[1][1], m[2][1], m[3][1] },
				{ m[1][2], m[2][2], m[3][2] },
				{ m[1][3], m[2][3], m[3][3] },
			}
		end
		local function handleOf(gripRotation: Mat): Mat
			return mul(rotX(-90), transpose(gripRotation))
		end
		for _, weaponType in ipairs({ "sword", "axe", "spear", "hammer", "dagger" }) do
			local pitch = s.grips.get(weaponType).gripPitchDeg
			local old = rotX(pitch)
			local zero = mul(rotZ(0), rotX(pitch))
			for i = 1, 3 do
				for j = 1, 3 do
					assert(zero[i][j] == old[i][j], weaponType .. " roll 0 is exactly the old rotation")
				end
			end
			local blade = apply(handleOf(old), { 0, 0, -1 })
			local edge = apply(handleOf(old), { 0, -1, 0 })
			for _, roll in ipairs({ 30, 90, 180, -45 }) do
				local rolled = handleOf(mul(rotZ(roll), rotX(pitch)))
				local direction = apply(rolled, { 0, 0, -1 })
				for i = 1, 3 do
					assert(math.abs(direction[i] - blade[i]) < 1e-12, weaponType .. " blade direction moved")
				end
				local turned = angle(apply(rolled, { 0, -1, 0 }), edge)
				assert(math.abs(turned - math.abs(roll)) < 1e-4, weaponType .. " edge turned by the roll")
			end
			-- Negative control: roll after pitch swings the blade.
			local wrong = apply(handleOf(mul(rotX(pitch), rotZ(180))), { 0, 0, -1 })
			assert(angle(wrong, blade) > 30, weaponType .. " the wrong order must move the blade")
		end
	end,
})
table.insert(cases, {
	name = "weapongrips model: hammer head >= 0.3 + E above ground, head/haft >= 0.2 + E from the body, wind-up to End",
	run = function(s)
		local grip = s.grips.get("hammer")
		for step = 1, 2 do
			local data = s.poses.get("hammer", step)
			assert(data.keyframes[#data.keyframes].time == data.markers.End, data.name .. " runs to End")
			local lowest, body = hammerPathClearance(data.keyframes, grip)
			assert(lowest >= 0.3 + MODEL_E, string.format("%s lowest head sample %.3f", data.name, lowest))
			assert(body >= 0.2 + MODEL_E, string.format("%s head/haft %.3f from the body", data.name, body))
		end
	end,
})
table.insert(cases, {
	name = "weapongrips model: hammer design targets (smash falls forward-down, side swing flat right to left, held impact)",
	run = function(s)
		local grip = s.grips.get("hammer")
		-- hammer_1 overhead smash. Wind-up: head raised above the hand (haft pointing up). Contact: a falling blow,
		-- haft forward and below horizontal (-5 .. -35 deg; lower puts the 0.9 head into the terrain, see the case
		-- above), within 20 deg of straight ahead, head moving down (velocity mostly downward).
		local smash = s.poses.get("hammer", 1)
		local _, _, up = hammerHaft(smash.keyframes, smash.keyframes[2].time, grip)
		assert(up[2] >= 0.5, string.format("hammer_1 wind-up haft y %.2f points up", up[2]))
		local elevation, azimuth = hammerHaft(smash.keyframes, smash.markers.Hit, grip)
		assert(
			elevation <= -5 and elevation >= -35,
			string.format("hammer_1 contact elevation %.1f in [-35, -5]", elevation)
		)
		assert(math.abs(azimuth) <= 20, string.format("hammer_1 contact azimuth %.1f", azimuth))
		local v =
			tipMotion(smash.keyframes, smash.markers.Hit - DT, HAMMER.headZ, grip.gripPitchDeg, grip.gripPosZ)
		assert(
			angle(v, { 0, -1, 0 }) <= 60,
			string.format("hammer_1 head velocity %.1f deg from down", angle(v, { 0, -1, 0 }))
		)
		-- hammer_2 side swing: haft about level at contact (|elevation| <= 20), across the front (azimuth within 30),
		-- head moving right -> left (velocity x < 0) and mostly horizontal (<= 25 deg from the ground plane).
		local side = s.poses.get("hammer", 2)
		local e2, a2 = hammerHaft(side.keyframes, side.markers.Hit, grip)
		assert(math.abs(e2) <= 20, string.format("hammer_2 contact elevation %.1f", e2))
		assert(math.abs(a2) <= 30, string.format("hammer_2 contact azimuth %.1f", a2))
		local v2 =
			tipMotion(side.keyframes, side.markers.Hit - DT, HAMMER.headZ, grip.gripPitchDeg, grip.gripPosZ)
		local n2 = math.sqrt(v2[1] ^ 2 + v2[2] ^ 2 + v2[3] ^ 2)
		assert(v2[1] < 0, "hammer_2 head moves to the left at contact")
		assert(
			math.deg(math.asin(math.abs(v2[2]) / n2)) <= 25,
			string.format(
				"hammer_2 head velocity %.1f deg off horizontal",
				math.deg(math.asin(math.abs(v2[2]) / n2))
			)
		)
		-- Weight: the strike (wind-up -> contact) turns the haft far, the impact hold (contact -> hold key) barely,
		-- and the recovery (TrailOff -> End) is the longest of all melee steps.
		for _, data in ipairs({ smash, side }) do
			local _, _, w = hammerHaft(data.keyframes, data.keyframes[2].time, grip)
			local _, _, c = hammerHaft(data.keyframes, data.keyframes[3].time, grip)
			local _, _, h = hammerHaft(data.keyframes, data.keyframes[4].time, grip)
			assert(angle(w, c) >= 60, string.format("%s strike turns %.1f deg", data.name, angle(w, c)))
			assert(angle(c, h) <= 15, string.format("%s impact hold turns %.1f deg", data.name, angle(c, h)))
			for _, other in ipairs({ s.poses.get("axe", 1), s.poses.get("axe", 2), s.poses.get("sword", 3) }) do
				assert(
					data.markers.End - data.markers.TrailOff > other.markers.End - other.markers.TrailOff,
					data.name .. " recovers slower than " .. other.name
				)
			end
		end
	end,
})
table.insert(cases, {
	name = "weapongrips model: hammer torso wind-up deeper than the axe, LowerTorso within the axe envelope, legs unkeyed",
	run = function(s)
		for step = 1, 2 do
			local data = s.poses.get("hammer", step)
			local axe = s.poses.get("axe", step)
			local w, aw = data.keyframes[2].poses.UpperTorso, axe.keyframes[2].poses.UpperTorso
			assert(
				math.abs(w.ry or 0) > math.abs(aw.ry or 0),
				data.name .. " counter-rotation larger than " .. axe.name
			)
			for k, keyframe in ipairs(data.keyframes) do
				local lower = keyframe.poses.LowerTorso
				assert(
					(lower.y or 0) >= -0.1 and (lower.z or 0) >= -0.4,
					string.format("%s kf%d LowerTorso", data.name, k)
				)
				for part in pairs(keyframe.poses) do
					assert(
						not string.find(part, "Leg") and not string.find(part, "Foot"),
						data.name .. " keys " .. part
					)
				end
			end
		end
	end,
})
table.insert(cases, {
	name = "weapongrips model: hammer handle roll <= 45 deg/frame over the whole step incl. recovery",
	run = function(s)
		local pitch = s.grips.get("hammer").gripPitchDeg
		for step = 1, 2 do
			local data = s.poses.get("hammer", step)
			local roll, total = rollPerFrame(s.poses.NEUTRAL, data.keyframes, pitch)
			assert(
				roll <= 45 and total < 90,
				string.format("%s roll %.1f total %.1f", data.name, roll, total)
			)
		end
	end,
})
-- ================================================================ SPEAR BLOCK (presentation data only)
-- Offline checks for weaponType "spear" (WeaponGrips.byType.spear, MeleePoseData spear_1..3). Uses the file-local
-- FK model above but touches NONE of its frozen results (frames/bodyBoxes/STEPS stay as they are). No Studio
-- measurement exists for the spear: every number below comes from this model (docs/MELEE-ANIMATION.md, Spear).
-- ASSUMED visual geometry (no spear item/model exists): shaft + head 4.8 studs along Handle Z, tip at part-local -Z,
-- half length 2.4; the head (front 0.7) is modelled 0.15 thick (radius), the shaft 0.1.
local SPEAR = { half = 2.4, gripZ = 2.0, pitch = -20, shaftRadius = 0.1, headRadius = 0.15, headLength = 0.7 }
local SWORD_REACH = -SWORD_TIP_Z -- 4.4 from the fist (sword gripPosZ 0)
-- Arm boxes (R15 default limb widths, half sizes) are UNMEASURED approximations; lower legs and feet are NOT modelled.
-- RightHand is the only excluded part (no hand box exists; the fist holds the shaft).
local LEFT_SHOULDER = { T(-1, 0.563, 0), T(0.5, 0.42, 0) }
local UPPER_ARM_HALF = { 0.5, 0.584, 0.5 }
local LOWER_ARM_HALF = { 0.5, 0.526, 0.5 }
-- Largest allowed shaft penetration into an arm box (distance minus shaft radius, negative = inside) and the
-- elevation window of the shaft at contact (degrees above horizontal).
local SPEAR_ARM_FLOOR = -0.3
local SPEAR_CONTACT_ELEVATION = { 0, 12 }
-- FROZEN (offline FK at the current data, tolerance 0.02 for the penetration): the deepest shaft-vs-arm distance
-- per step over every 1/60 s frame and keyframe. NOT hidden: the butt end 0.4 behind the fist lies inside the
-- forearm box when the wrist is nearly straight. { step = { distance } }
local SPEAR_ARM_MIN: { [number]: number } = { [1] = -0.2818, [2] = -0.2676, [3] = -0.2708 }
-- FROZEN world blade direction (HumanoidRootPart frame, -Z of the Handle) at the wind-up key (kf2) and at the Hit
-- key (kf3), pitch -20, tolerance TOLERANCE_DEG.
local SPEAR_BLADE: { [number]: { [number]: Vec } } = {
	[1] = { [2] = { -0.003799, 0.324074, -0.946024 }, [3] = { -0.051192, 0.104669, -0.993189 } },
	[2] = { [2] = { -0.001897, 0.406422, -0.913684 }, [3] = { -0.050781, 0.173741, -0.983481 } },
	[3] = { [2] = { 0.562356, 0.421177, -0.711594 }, [3] = { -0.206212, 0.104591, -0.972901 } },
}

local function spearFrames(keyframes: any, t: number, pitch: number, gripZ: number): { [string]: CF }
	local f = frames(keyframes, t, pitch, gripZ)
	local rightArm = joint(f.upper, RIG.rightShoulder, sampleCF(keyframes, "RightUpperArm", t))
	f.rightUpperArm = rightArm
	f.rightLowerArm = joint(rightArm, RIG.rightElbow, sampleCF(keyframes, "RightLowerArm", t))
	local leftArm = joint(f.upper, LEFT_SHOULDER, sampleCF(keyframes, "LeftUpperArm", t))
	f.leftLowerArm = joint(leftArm, RIG.rightElbow, sampleCF(keyframes, "LeftLowerArm", t))
	return f
end
local function spearSamples(half: number): { { p: Vec, r: number } }
	local list = {}
	local n = math.floor(half * 20 + 0.5)
	for i = 0, n do
		local z = -half + i * 2 * half / n
		table.insert(list, {
			p = { 0, 0, z },
			r = if z < -half + SPEAR.headLength then SPEAR.headRadius else SPEAR.shaftRadius,
		})
	end
	return list
end
-- Smallest distances over the sampled shaft (every sample minus its radius): ground height, arm boxes, torso
-- boxes, thigh boxes. The right lower arm and upper arm and the left lower arm are the arm boxes.
local function spearClearance(
	keyframes: any,
	t: number,
	pitch: number,
	gripZ: number,
	half: number
): { [string]: number }
	local f = spearFrames(keyframes, t, pitch, gripZ)
	local groups: { [string]: { { any } } } = {
		arms = {
			{ f.rightUpperArm, UPPER_ARM_HALF },
			{ f.rightLowerArm, LOWER_ARM_HALF },
			{ f.leftLowerArm, LOWER_ARM_HALF },
		},
		torso = { { f.lower, { 1, 0.2, 0.5 } }, { f.upper, { 1, 0.8, 0.5 } } },
		legs = { { f.rightThigh, { 0.5, 0.61, 0.5 } }, { f.leftThigh, { 0.5, 0.61, 0.5 } } },
	}
	local result = { ground = math.huge, arms = math.huge, torso = math.huge, legs = math.huge }
	for _, sample in ipairs(spearSamples(half)) do
		local p = point(f.handle, sample.p)
		result.ground = math.min(result.ground, p[2] - sample.r - GROUND_Y)
		for name, boxes in pairs(groups) do
			for _, box in ipairs(boxes) do
				result[name] = math.min(result[name], boxDistance(box[1], box[2], p) - sample.r)
			end
		end
	end
	return result
end
-- Minimum over every 1/60 s frame from the start to the End key (recovery included) and every keyframe time.
local function spearMinimum(keyframes: any, pitch: number, gripZ: number, half: number): { [string]: number }
	local times = {}
	for k = 0, math.ceil(keyframes[#keyframes].time * 60) do
		table.insert(times, k / 60)
	end
	for _, keyframe in ipairs(keyframes) do
		table.insert(times, keyframe.time)
	end
	local worst = { ground = math.huge, arms = math.huge, torso = math.huge, legs = math.huge }
	for _, t in ipairs(times) do
		for name, value in pairs(spearClearance(keyframes, t, pitch, gripZ, half)) do
			worst[name] = math.min(worst[name], value)
		end
	end
	return worst
end
local function spearElevation(keyframes: any, t: number, pitch: number, gripZ: number): number
	local blade = apply(frames(keyframes, t, pitch, gripZ).handle.R, { 0, 0, -1 })
	return math.deg(math.asin(blade[2]))
end
-- Violated criteria (empty = fine) for one step with the given grip and geometry. MODEL_E is applied as a margin to
-- the criteria that the model was calibrated for (ground >= 0.3 + E, torso and thighs >= 0.2 + E, like the axe and
-- sword cases); the arm boxes have no Studio calibration, so they use the frozen penetration floor instead.
local function spearViolations(data: any, pitch: number, gripZ: number, half: number): { string }
	local list = {}
	local worst = spearMinimum(data.keyframes, pitch, gripZ, half)
	if worst.ground < 0.3 + MODEL_E then
		table.insert(list, string.format("ground %.3f", worst.ground))
	end
	if worst.torso < 0.2 + MODEL_E then
		table.insert(list, string.format("torso %.3f", worst.torso))
	end
	if worst.legs < 0.2 + MODEL_E then
		table.insert(list, string.format("legs %.3f", worst.legs))
	end
	if worst.arms < SPEAR_ARM_FLOOR then
		table.insert(list, string.format("arms %.3f", worst.arms))
	end
	local elevation = spearElevation(data.keyframes, data.markers.Hit, pitch, gripZ)
	if elevation < SPEAR_CONTACT_ELEVATION[1] or elevation > SPEAR_CONTACT_ELEVATION[2] then
		table.insert(list, string.format("contact elevation %.1f", elevation))
	end
	return list
end

local spearCases: { Case } = {
	{
		name = "weaponspear grip: pitch -20, gripPosZ 2 and the assumed 4.8 stud spear give a 0.4 butt and a 4.4 reach",
		run = function(s)
			local grip = s.grips.get("spear")
			assert(
				grip.gripPitchDeg == SPEAR.pitch and grip.gripPosZ == SPEAR.gripZ,
				"spear pitch and gripPosZ"
			)
			assert(grip.gripPosX == 0 and grip.gripPosY == 0, "spear grip centred sideways")
			assert(
				SPEAR.gripZ <= 2 and SPEAR.half <= 2.8,
				"assumed geometry within the module bound and 5.6 studs"
			)
			local overhang = SPEAR.half - grip.gripPosZ
			local reach = SPEAR.half + grip.gripPosZ
			assert(math.abs(overhang - 0.4) < 1e-9, "butt 0.4 behind the right fist")
			assert(math.abs(reach - SWORD_REACH) < 1e-9, "fist-to-tip reach equals the sword 4.4")
			assert(
				s.grips.byType.sword.gripPosZ == 0 and s.grips.byType.axe.gripPosZ == 0.55,
				"sword/axe untouched"
			)
		end,
	},
	{
		name = "weaponspear FK: the neutral hold points the shaft 22 deg above horizontal, straight ahead",
		run = function(s)
			local data = s.poses.get("spear", 1)
			local f = frames(data.keyframes, 0, SPEAR.pitch, SPEAR.gripZ)
			local blade = apply(f.handle.R, { 0, 0, -1 })
			assert(
				math.abs(math.deg(math.asin(blade[2])) - 22) < 0.01,
				"neutral elevation " .. math.deg(math.asin(blade[2]))
			)
			assert(math.abs(blade[1]) < 1e-9, "neutral shaft points straight ahead")
			-- the formula elevation = 2 - pitch is only a hint; the number above comes from the FK chain
		end,
	},
	{
		name = "weaponspear FK: frozen world blade directions at the wind-up and Hit keys (0.05 deg)",
		run = function(s)
			local failures = {}
			for step = 1, 3 do
				local data = s.poses.get("spear", step)
				assert(data.keyframes[3].time == data.markers.Hit, "kf3 is the Hit key")
				for _, k in ipairs({ 2, 3 }) do
					local f = frames(data.keyframes, data.keyframes[k].time, SPEAR.pitch, SPEAR.gripZ)
					local err = angle(apply(f.handle.R, { 0, 0, -1 }), SPEAR_BLADE[step][k])
					if err > TOLERANCE_DEG then
						table.insert(failures, string.format("spear_%d kf%d off by %.3f deg", step, k, err))
					end
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
		end,
	},
	{
		name = "weaponspear model: ground >= 0.3 + E, torso and thighs >= 0.2 + E, arms within the frozen penetration, every phase",
		run = function(s)
			for step = 1, 3 do
				local data = s.poses.get("spear", step)
				local violations = spearViolations(data, SPEAR.pitch, SPEAR.gripZ, SPEAR.half)
				assert(#violations == 0, string.format("spear_%d: %s", step, table.concat(violations, ", ")))
				local worst = spearMinimum(data.keyframes, SPEAR.pitch, SPEAR.gripZ, SPEAR.half)
				-- Documented, not hidden: the butt end lies inside the forearm box (arm boxes unmeasured).
				assert(
					math.abs(worst.arms - SPEAR_ARM_MIN[step]) <= 0.02,
					string.format(
						"spear_%d arm distance %.4f vs frozen %.4f",
						step,
						worst.arms,
						SPEAR_ARM_MIN[step]
					)
				)
				assert(worst.arms < 0, "the frozen arm number is a real penetration, not an exclusion")
			end
		end,
	},
	{
		name = "weaponspear model: a wrong pitch or a too short gripPosZ violates the clearance/elevation assertions",
		run = function(s)
			for step = 1, 3 do
				local data = s.poses.get("spear", step)
				assert(#spearViolations(data, SPEAR.pitch, SPEAR.gripZ, SPEAR.half) == 0, "baseline passes")
				-- shaft steep (grip of the sword): the contact elevation leaves its window
				assert(#spearViolations(data, -70, SPEAR.gripZ, SPEAR.half) > 0, "pitch -70 must violate")
				-- shaft pointing down (pitch 0): contact below horizontal
				assert(#spearViolations(data, 0, SPEAR.gripZ, SPEAR.half) > 0, "pitch 0 must violate")
				-- butt 1.9 behind the fist instead of 0.4: through the forearm and into the torso margin
				assert(#spearViolations(data, SPEAR.pitch, 0.5, SPEAR.half) > 0, "gripPosZ 0.5 must violate")
				-- a shaft pushed 0.6 further back also leaves the frozen penetration
				assert(
					#spearViolations(data, SPEAR.pitch, SPEAR.gripZ - 0.6, SPEAR.half) > 0,
					"gripPosZ 1.4 must violate"
				)
			end
		end,
	},
	{
		name = "weaponspear model: handle roll <= 45 deg/frame and total rotation < 90 deg/frame, recovery included",
		run = function(s)
			for step = 1, 3 do
				local data = s.poses.get("spear", step)
				local roll, total = rollPerFrame(s.poses.NEUTRAL, data.keyframes, SPEAR.pitch)
				assert(roll <= 45, string.format("spear_%d roll %.1f", step, roll))
				assert(total >= roll and total < 90, string.format("spear_%d total %.1f", step, total))
			end
		end,
	},
	{
		name = "weaponspear poses: the step forward is LowerTorso z, no leg keys, the thrust moves the fist and tip forward",
		run = function(s)
			for step = 1, 3 do
				local data = s.poses.get("spear", step)
				for k, keyframe in ipairs(data.keyframes) do
					for part in pairs(keyframe.poses) do
						assert(
							not string.find(part, "Leg") and not string.find(part, "Foot"),
							string.format("spear_%d kf%d keys %s", step, k, part)
						)
					end
				end
				local hit = data.keyframes[3].poses.LowerTorso
				assert(
					(hit.z or 0) <= -0.25,
					string.format("spear_%d lunges forward with LowerTorso z", step)
				)
			end
			for step = 1, 2 do -- thrusts: fist and tip travel forward (-Z) between the draw and the contact
				local data = s.poses.get("spear", step)
				local draw = frames(data.keyframes, data.keyframes[2].time, SPEAR.pitch, SPEAR.gripZ).handle
				local hit = frames(data.keyframes, data.markers.Hit, SPEAR.pitch, SPEAR.gripZ).handle
				local fist = point(hit, { 0, 0, SPEAR.gripZ })[3] - point(draw, { 0, 0, SPEAR.gripZ })[3]
				local tip = point(hit, { 0, 0, -SPEAR.half })[3] - point(draw, { 0, 0, -SPEAR.half })[3]
				assert(
					fist <= -0.7 and tip <= -1.0,
					string.format("spear_%d fist %.2f tip %.2f", step, fist, tip)
				)
			end
		end,
	},
	{
		name = "weaponspear scope: presentation only, the server reach stays Adapter.MELEE_RANGE = 9",
		run = function(s)
			local adapter = s.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			assert(string.find(adapter, "Adapter.MELEE_RANGE = 9", 1, true), "server melee reach pinned")
			assert(SPEAR.half + SPEAR.gripZ < 9, "the assumed visual reach is far inside the server range")
		end,
	},
}
for _, spearCase in ipairs(spearCases) do
	table.insert(cases, spearCase)
end
-- ================================================================ end of the SPEAR BLOCK

-- ================================================================ BOW BLOCK (presentation data only)
-- Offline checks for WeaponGrips bow/crossbow and the RangedPose draw on the same approximate rig (both arms, neck).
-- Touches none of the frozen melee results. There is no Studio measurement for the bow: every number below comes from
-- this model. The prototype string is rigid, so "on the string" means the point the drawn string would have.
local NECK = { T(0, 0.8, 0), T(0, -0.6, 0) } -- head box centre 1.4 above the UpperTorso centre, as the dagger case
local BOW = {
	stringZ = 0.45, -- RangedWeaponParts bow String
	-- Limb boxes sampled on a 5 x 5 x 9 grid. FULL is the blocky R15 limb (1 x 1
	-- wide), which already touches the torso box while it hangs at rest; CORE is 0.7 of that width.
	coreWidth = 0.35,
	fullWidth = 0.5,
}
-- FROZEN minima over the whole draw, hold and recoil (tolerance 0.02): distance of the sampled box to the torso and head
-- boxes, negative = inside. The forearm numbers are the inner side next to the chest and are a real overlap of the model
-- boxes, not an exclusion; the hand is the part that travels to the cheek.
local BOW_MIN: { [string]: number } =
	{ leftHandFull = -0.009, leftForearmCore = -0.242, rightHandFull = 0.67, rightForearmCore = -0.087 }

-- FROZEN minima of the crossbow draw, hold and recoil (tolerance 0.02), same metric. The hands only touch the body (model
-- box noise); the forearm numbers are the inner side next to the chest and are a real overlap of the model boxes.
local CROSSBOW_MIN: { [string]: number } =
	{ leftHandFull = -0.020, leftForearmCore = -0.044, rightHandFull = -0.026, rightForearmCore = -0.111 }

-- Body scales of the Orc (EldoriaRaceSystem): width, height, depth of torso and limbs, and the head.
local ORC: Scale = { body = { 1.25, 1.1, 1.15 }, head = 0.92 }
type Scale = { body: Vec, head: number }
local function scaled(c: CF, k: Vec): CF
	return cf(c.R, { c.p[1] * k[1], c.p[2] * k[2], c.p[3] * k[3] })
end

local function bowFrames(s: any, weaponType: string, result: any, scale: Scale?): { [string]: CF }
	local k: Vec = if scale then scale.body else { 1, 1, 1 }
	local h: number = if scale then scale.head else 1
	local function limb(parent: CF, j: { CF }, transform: CF): CF
		return joint(parent, { scaled(j[1], k), scaled(j[2], k) }, transform)
	end
	local poses: { [string]: CF } = {}
	for _, sample in ipairs(result.samples) do
		local a, b = keyCF(sample.from), keyCF(sample.to)
		local p = {}
		for i = 1, 3 do
			p[i] = a.p[i] + (b.p[i] - a.p[i]) * sample.alpha
		end
		local neutral = keyCF(s.poses.NEUTRAL[sample.part])
		poses[sample.part] = cf(slerp(neutral.R, slerp(a.R, b.R, sample.alpha), result.weight), p)
	end
	local grip = s.grips.get(weaponType)
	local lower = limb(cf(), RIG.root, cf())
	local upper = limb(lower, RIG.waist, poses.UpperTorso)
	local f: { [string]: CF } = { lower = lower, upper = upper }
	f.head = joint(upper, { scaled(NECK[1], k), scaled(NECK[2], { h, h, h }) }, poses.Head)
	for _, side in ipairs({ "Right", "Left" }) do
		local shoulder = if side == "Right" then RIG.rightShoulder else LEFT_SHOULDER
		local arm = limb(upper, shoulder, poses[side .. "UpperArm"])
		f[side .. "Forearm"] = limb(arm, RIG.rightElbow, poses[side .. "LowerArm"])
		f[side .. "Hand"] = limb(f[side .. "Forearm"], RIG.rightWrist, poses[side .. "Hand"])
	end
	local gripCF = cmul(T(grip.gripPosX, grip.gripPosY, grip.gripPosZ), cf(rotX(grip.gripPitchDeg)))
	f.handle = cmul(cmul(f.RightHand, scaled(RIGHT_GRIP, k)), inv(gripCF))
	return f
end
-- Distance of the string fingers from the anchor at the left cheek (head frame, grows with the head).
local CHEEK: Vec = { -0.4, -0.4, -0.87 }
local function cheekMiss(f: { [string]: CF }, scale: Scale?): number
	local h = if scale then scale.head else 1
	local fingers = point(f.LeftHand, { 0, -0.15 * (if scale then scale.body[2] else 1), 0 })
	local gap = sub(point(f.head, { CHEEK[1] * h, CHEEK[2] * h, CHEEK[3] * h }), fingers)
	return math.sqrt(gap[1] ^ 2 + gap[2] ^ 2 + gap[3] ^ 2)
end
-- Smallest distance of a limb box (half width w, half length h) to the torso, waist and head boxes.
local function limbClearance(f: { [string]: CF }, limb: string, w: number, h: number, scale: Scale?): number
	local worst = math.huge
	local k: Vec = if scale then scale.body else { 1, 1, 1 }
	local head = 0.6 * (if scale then scale.head else 1)
	for _, x in ipairs({ -w, -w / 2, 0, w / 2, w }) do
		for _, z in ipairs({ -w, -w / 2, 0, w / 2, w }) do
			for i = 0, 8 do
				local p = point(f[limb], { x * k[1], (-h + 2 * h * i / 8) * k[2], z * k[3] })
				worst = math.min(
					worst,
					boxDistance(f.upper, { k[1], 0.8 * k[2], 0.5 * k[3] }, p),
					boxDistance(f.lower, { k[1], 0.2 * k[2], 0.5 * k[3] }, p),
					boxDistance(f.head, { head, head, head }, p)
				)
			end
		end
	end
	return worst
end
-- Left fingers (0.15 below the hand centre, as the right grip attachment) in the Handle frame.
local function fingersInHandle(f: { [string]: CF }, scale: Scale?): Vec
	return point(cmul(inv(f.handle), f.LeftHand), { 0, -0.15 * (if scale then scale.body[2] else 1), 0 })
end

local bowCases: { Case } = {
	{
		name = "weaponbow grip: exact bow and crossbow values, own entries with pitch 0",
		run = function(s)
			local bow, crossbow = s.grips.get("bow"), s.grips.get("crossbow")
			assert(bow.gripPitchDeg == 0 and bow.gripPosZ == 0.2, "bow pitch 0, gripPosZ 0.2")
			assert(crossbow.gripPitchDeg == 0 and crossbow.gripPosZ == 1, "crossbow pitch 0, gripPosZ 1")
			for _, grip in ipairs({ bow, crossbow }) do
				assert(grip.gripPosX == 0 and grip.gripPosY == 0, "centred sideways")
			end
			assert(s.grips.getForItem("bow", "Shortbow").gripRollDeg == nil, "no roll: the parts are rotated")
			assert(s.grips.getForItem("crossbow", "HuntingCrossbow").gripRollDeg == nil, "no roll")
			assert(s.parts.byType.bow[6].name == "String", "string part")
			assert(s.parts.byType.bow[6].position.z == BOW.stringZ, "string offset of this block")
		end,
	},
	{
		name = "weaponbow FK: neutral hold and full draw keep the bow upright and pointing straight ahead",
		run = function(s)
			for _, entry in ipairs({ { 0, 2.1 }, { 0.5, 0.2 }, { 0.75, 0.2 }, { 1, 0.2 } } :: { { number } }) do
				local f = bowFrames(s, "bow", s.ranged.evaluate("bow", "drawing", entry[1] * 10, 10))
				local forward = angle(apply(f.handle.R, { 0, 0, -1 }), { 0, 0, -1 })
				local up = angle(apply(f.handle.R, { 0, 1, 0 }), { 0, 1, 0 })
				assert(
					forward <= entry[2] and up <= entry[2],
					string.format("draw %.1f: aim off %.2f, upright off %.2f", entry[1], forward, up)
				)
			end
			-- between the keys the wrist and torso slerps do not cancel exactly
			for i = 0, 40 do
				local f = bowFrames(s, "bow", s.ranged.evaluate("bow", "drawing", i / 40 * 10, 10))
				local off = angle(apply(f.handle.R, { 0, 0, -1 }), { 0, 0, -1 })
				assert(off <= 12, string.format("draw %.3f aim off %.1f", i / 40, off))
			end
		end,
	},
	{
		name = "weaponbow FK: the right hand holds the bow in front, the left hand draws the string back to the cheek",
		run = function(s)
			local nock = bowFrames(s, "bow", s.ranged.evaluate("bow", "drawing", 5, 10))
			local full = bowFrames(s, "bow", s.ranged.evaluate("bow", "holding", 0, 10))
			local atNock, atFull = fingersInHandle(nock), fingersInHandle(full)
			assert(
				math.abs(atNock[1]) <= 0.1
					and math.abs(atNock[2]) <= 0.1
					and math.abs(atNock[3] - BOW.stringZ) <= 0.1,
				string.format("nock: fingers at %.3f %.3f %.3f", atNock[1], atNock[2], atNock[3])
			)
			assert(
				math.abs(atFull[1]) <= 0.15 and math.abs(atFull[2]) <= 0.15,
				string.format("full draw: fingers off the arrow line %.3f %.3f", atFull[1], atFull[2])
			)
			local length = atFull[3] - BOW.stringZ
			assert(length >= 1, string.format("draw length %.3f", length))
			assert(point(full.handle, { 0, 0, 0 })[3] <= -2, "bow arm stretched forward")
			-- cheek: in front of the head box (front face z -0.6), above its lower edge (y 1.0), on its left side
			local fingers = point(full.LeftHand, { 0, -0.15, 0 })
			assert(fingers[1] <= -0.3 and fingers[1] >= -0.6, string.format("left side %.3f", fingers[1]))
			assert(fingers[3] < -0.6 and fingers[3] > -1.2, "before the face")
			assert(fingers[2] > 1.05 and fingers[2] < 1.35, string.format("cheek height %.3f", fingers[2]))
			local miss = cheekMiss(full)
			assert(miss <= 0.15, string.format("cheek anchor missed by %.3f", miss))
			local elbow, shoulder =
				point(full.LeftForearm, { 0, 0.261, 0 }), point(full.upper, { -1, 0.563, 0 })
			assert(
				elbow[2] - shoulder[2] >= 0.2 and elbow[2] - shoulder[2] <= 0.5,
				string.format("string elbow %.3f above the shoulder", elbow[2] - shoulder[2])
			)
			-- the string hand only moves back between nock and full draw, near the arrow line
			local previous = atNock[3]
			for i = 21, 40 do
				local at =
					fingersInHandle(bowFrames(s, "bow", s.ranged.evaluate("bow", "drawing", i / 40 * 10, 10)))
				assert(at[3] > previous, "string hand moves back")
				assert(math.abs(at[1]) <= 0.5 and math.abs(at[2]) <= 0.3, "near the arrow line")
				previous = at[3]
			end
		end,
	},
	{
		name = "weaponbow FK Orc body: the shared full draw misses the cheek, the Orc one comes near; bow upright and ahead",
		run = function(s)
			local function hold(id: string): { [string]: CF }
				return bowFrames(s, "bow", s.ranged.evaluate(id, "holding", 0, 10), ORC)
			end
			local shared, own = hold("bow"), hold("bow/Orc")
			local before, after = cheekMiss(shared, ORC), cheekMiss(own, ORC)
			assert(before > 0.3, string.format("the reason for the override: %.3f", before))
			assert(after <= 0.25, string.format("Orc cheek anchor missed by %.3f", after))
			local forward = angle(apply(own.handle.R, { 0, 0, -1 }), { 0, 0, -1 })
			local up = angle(apply(own.handle.R, { 0, 1, 0 }), { 0, 1, 0 })
			assert(forward <= 0.2 and up <= 0.2, string.format("aim off %.2f, upright off %.2f", forward, up))
			local at = fingersInHandle(own, ORC)
			assert(math.abs(at[1]) <= 0.15 and math.abs(at[2]) <= 0.15, "on the arrow line")
			assert(at[3] - BOW.stringZ >= 1, string.format("draw length %.3f", at[3] - BOW.stringZ))
			local previous = -math.huge
			for i = 20, 40 do
				local f = bowFrames(s, "bow", s.ranged.evaluate("bow/Orc", "drawing", i / 40 * 10, 10), ORC)
				local z = fingersInHandle(f, ORC)[3]
				assert(z > previous, "string hand moves back")
				previous = z
			end
			-- The broad hand sinks a little into the head, as with the shared key (0.039).
			local clear = limbClearance(own, "LeftHand", BOW.fullWidth, 0.15, ORC)
			assert(clear >= -0.05, string.format("hand %.3f in the head", clear))
		end,
	},
	{
		name = "weaponbow model: hands clear torso and head, forearm overlap within the frozen numbers, draw to recoil",
		run = function(s)
			local results = {}
			for i = 0, 60 do
				table.insert(results, s.ranged.evaluate("bow", "drawing", i / 60 * 10, 10))
			end
			local from = s.ranged.snapshot(s.ranged.evaluate("bow", "holding", 0, 10))
			for i = 0, 15 do
				table.insert(results, s.ranged.evaluate("bow", "releasing", i / 60, 10, from))
			end
			local worst: { [string]: number } = {
				leftHandFull = math.huge,
				leftForearmCore = math.huge,
				rightHandFull = math.huge,
				rightForearmCore = math.huge,
			}
			for _, result in ipairs(results) do
				local f = bowFrames(s, "bow", result)
				worst.leftHandFull =
					math.min(worst.leftHandFull, limbClearance(f, "LeftHand", BOW.fullWidth, 0.15))
				worst.leftForearmCore =
					math.min(worst.leftForearmCore, limbClearance(f, "LeftForearm", BOW.coreWidth, 0.526))
				worst.rightHandFull =
					math.min(worst.rightHandFull, limbClearance(f, "RightHand", BOW.fullWidth, 0.15))
				worst.rightForearmCore =
					math.min(worst.rightForearmCore, limbClearance(f, "RightForearm", BOW.coreWidth, 0.526))
			end
			local failures = {}
			for name, value in pairs(worst) do
				if math.abs(value - BOW_MIN[name]) > 0.02 then
					table.insert(failures, string.format("%s %.4f vs %.4f", name, value, BOW_MIN[name]))
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
			assert(worst.leftHandFull >= -0.02, "the string hand at most touches the body")
			assert(worst.leftForearmCore < 0, "the frozen forearm number is a real overlap, not an exclusion")
		end,
	},
	{
		name = "weaponcrossbow FK: aim hold keeps the stock upright and pointing straight ahead; butt 0.4 behind the fist",
		run = function(s)
			local grip, stock = s.grips.get("crossbow"), s.parts.byType.crossbow[1]
			assert(
				math.abs(stock.size.z / 2 - grip.gripPosZ - 0.4) <= 1e-9,
				"butt 0.4 behind the fist (grip untouched)"
			)
			local f = bowFrames(s, "crossbow", s.ranged.evaluate("crossbow", "holding", 0, 2))
			local forward = angle(apply(f.handle.R, { 0, 0, -1 }), { 0, 0, -1 })
			local up = angle(apply(f.handle.R, { 0, 1, 0 }), { 0, 1, 0 })
			assert(
				forward <= 3 and up <= 3,
				string.format("hold: aim off %.2f, upright off %.2f", forward, up)
			)
			local start = bowFrames(s, "crossbow", s.ranged.evaluate("crossbow", "drawing", 0, 2))
			local holdFist = point(f.RightHand, { 0, -0.15, 0 })[2]
			assert(holdFist > 0.2 and holdFist < 0.8, string.format("fist at chest height: %.3f", holdFist))
			assert(point(start.RightHand, { 0, -0.15, 0 })[2] ~= holdFist, "the draw moves the fist")
		end,
	},
	{
		name = "weaponcrossbow FK: butt in front of the right shoulder (NOT on it), left fingers on the fore-end, weapon clear of head and chest",
		run = function(s)
			local f = bowFrames(s, "crossbow", s.ranged.evaluate("crossbow", "holding", 0, 2))
			local butt = point(f.handle, { 0, 0, 1.4 })
			local shoulder = point(f.upper, { 1, 0.563, 0 })
			local gap = sub(butt, shoulder)
			local distance = math.sqrt(gap[1] ^ 2 + gap[2] ^ 2 + gap[3] ^ 2)
			-- Measured 1.05: arm lengths (0.75 + 0.76) and the butt only 0.4 behind the fist keep the butt off the shoulder.
			assert(
				distance >= 0.9 and distance <= 1.2,
				string.format("butt to shoulder joint %.3f", distance)
			)
			local inTorso = point(inv(f.upper), butt)
			assert(inTorso[3] < -0.6, string.format("butt in front of the chest, z %.3f", inTorso[3]))
			assert(math.abs(inTorso[1]) < 1.1, string.format("butt over the right arm, x %.3f", inTorso[1]))
			local chest = boxDistance(f.upper, { 1, 0.8, 0.5 }, butt)
			assert(
				chest >= 0.3 and chest <= 0.6,
				string.format("butt %.3f off the chest (not shouldered)", chest)
			)
			-- left fingers on the fore-end: on the stock axis, a little below it, between fist and nose
			local at = fingersInHandle(f)
			assert(
				math.abs(at[1]) <= 0.2 and at[2] >= -0.3 and at[2] <= 0.1 and at[3] >= -0.9 and at[3] <= -0.2,
				string.format("left fingers at %.3f %.3f %.3f", at[1], at[2], at[3])
			)
			-- the stock never enters the head or chest box over the whole draw and the recoil
			local lowest = math.huge
			for i = 0, 40 do
				local g = bowFrames(s, "crossbow", s.ranged.evaluate("crossbow", "drawing", i / 40 * 2, 2))
				for _, z in ipairs({ -1.4, -0.7, 0, 0.7, 1.4 }) do
					local p = point(g.handle, { 0, 0, z })
					lowest = math.min(
						lowest,
						boxDistance(g.head, { 0.6, 0.6, 0.6 }, p),
						boxDistance(g.upper, { 1, 0.8, 0.5 }, p)
					)
				end
			end
			assert(lowest >= 0.1, string.format("stock clearance to head and chest %.3f", lowest))
		end,
	},
	{
		name = "weaponcrossbow model: hands clear torso and head, forearm overlap within the frozen numbers, draw to recoil",
		run = function(s)
			local results = {}
			for i = 0, 60 do
				table.insert(results, s.ranged.evaluate("crossbow", "drawing", i / 60 * 2, 2))
			end
			local from = s.ranged.snapshot(s.ranged.evaluate("crossbow", "holding", 0, 2))
			for i = 0, 15 do
				table.insert(results, s.ranged.evaluate("crossbow", "releasing", i / 60, 2, from))
			end
			local worst: { [string]: number } = {
				leftHandFull = math.huge,
				leftForearmCore = math.huge,
				rightHandFull = math.huge,
				rightForearmCore = math.huge,
			}
			for _, result in ipairs(results) do
				local f = bowFrames(s, "crossbow", result)
				worst.leftHandFull =
					math.min(worst.leftHandFull, limbClearance(f, "LeftHand", BOW.fullWidth, 0.15))
				worst.leftForearmCore =
					math.min(worst.leftForearmCore, limbClearance(f, "LeftForearm", BOW.coreWidth, 0.526))
				worst.rightHandFull =
					math.min(worst.rightHandFull, limbClearance(f, "RightHand", BOW.fullWidth, 0.15))
				worst.rightForearmCore =
					math.min(worst.rightForearmCore, limbClearance(f, "RightForearm", BOW.coreWidth, 0.526))
			end
			local failures = {}
			for name, value in pairs(worst) do
				if math.abs(value - CROSSBOW_MIN[name]) > 0.02 then
					table.insert(failures, string.format("%s %.4f vs %.4f", name, value, CROSSBOW_MIN[name]))
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
			assert(
				worst.leftHandFull >= -0.04 and worst.rightHandFull >= -0.04,
				"the hands at most touch the body"
			)
			assert(
				worst.rightForearmCore < 0,
				"the frozen forearm number is a real overlap, not an exclusion"
			)
		end,
	},
}
for _, bowCase in ipairs(bowCases) do
	table.insert(cases, bowCase)
end
-- ================================================================ end of the BOW BLOCK

-- ================================================================ TWO-HANDED BLOCK (presentation data only)
-- Offline checks for axe2h, hammer2h, spear2h and sword2h (#184 T10) on the same approximate rig: the left fingers stay on
-- the weapon axis (no runtime IK), the weapon clears ground and body. No Studio measurement exists.
-- Coordinates of a weapon point: u = studs along the blade direction from the right fist (negative = toward the butt),
-- y = Handle Y, x = Handle X. Each envelope covers the prototype AND the mesh of every two-handed row of the class (pinned
-- below). leftAt: where the left fingers hold the haft. from: start of the wide head, for the axes and hammers the
-- prototype head start (where the mesh heads start is not in WeaponDefs), for the halberd the front 1 stud (ASSUMED).
type Envelope = {
	base: string,
	leftAt: number,
	butt: number,
	tip: number,
	radius: number, -- haft (sword: handle)
	from: number,
	yMin: number,
	yMax: number,
	xHalf: number,
}
local TWO_HANDED: { [string]: Envelope } = {
	axe2h = {
		base = "axe",
		leftAt = 0.8,
		butt = -0.4,
		tip = 3.5,
		radius = 0.175,
		from = 1.4,
		yMin = -0.79,
		yMax = 0.56,
		xHalf = 0.225,
	},
	hammer2h = {
		base = "hammer",
		leftAt = 0.8,
		butt = -0.55,
		tip = 2.75,
		radius = 0.175,
		from = 1.4,
		yMin = -0.45,
		yMax = 0.45,
		xHalf = 0.45,
	},
	spear2h = {
		base = "spear",
		leftAt = 1.1,
		butt = -0.4,
		tip = 4.4,
		radius = 0.1,
		from = 3.4,
		yMin = -0.43,
		yMax = 0.43,
		xHalf = 0.12,
	},
	-- The wide part of the sword is the prototype guard (1.6 on Y at u 0.7 .. 1.0); the blade is inside its handle radius.
	sword2h = {
		base = "sword",
		leftAt = -0.5,
		butt = -0.81,
		tip = 4.4,
		radius = 0.2,
		from = 0.7,
		yMin = -0.8,
		yMax = 0.8,
		xHalf = 0.125,
	},
}
local LEFT_GAP_MAX = 0.25
-- Body clearance: MODEL_E (largest residual of the calibrated model), so a real gap is left after the worst known model
-- error. The one-handed cases ask 0.2 more; with both hands on the haft the arms cannot reach that far out.
local TWO_HANDED_BODY = MODEL_E
-- World direction at contact { elevation min, max, azimuth min, max } (deg; azimuth + = left) and the direction the
-- head travels: down for the overhead steps, left/right for the sweeps, forward for the thrusts.
local CONTACT: { [string]: { { number } } } = {
	axe2h = { { -25, -3, -5, 25 }, { -10, 20, 0, 30 } },
	hammer2h = { { -35, -5, -5, 25 }, { -20, 20, 0, 30 } },
	spear2h = { { 0, 12, -5, 20 }, { 0, 12, -5, 20 }, { 0, 12, 0, 30 } },
	sword2h = { { -10, 20, 0, 30 }, { -10, 20, -30, 0 }, { -20, 0, -15, 15 } },
}
local TRAVEL: { [string]: { Vec } } = {
	axe2h = { { 0, -1, 0 }, { -1, 0, 0 } },
	hammer2h = { { 0, -1, 0 }, { -1, 0, 0 } },
	spear2h = { { 0, 0, -1 }, { 0, 0, -1 }, { -1, 0, 0 } },
	sword2h = { { -1, 0, 0 }, { 1, 0, 0 }, { 0, -1, 0 } },
}

-- FROZEN (offline FK at the current data, tolerance 0.02): smallest distance of the 0.7 wide forearm core to the torso and
-- head boxes, wind-up .. TrailOff. Negative = a real overlap of the model boxes, documented and not hidden.
local LEFT_FOREARM_MIN: { [string]: { number } } = {
	axe2h = { -0.232, -0.138 },
	hammer2h = { -0.317, -0.212 },
	spear2h = { -0.144, -0.109, -0.086 },
	sword2h = { -0.295, -0.223, -0.202 },
}

local function eachTwoHanded(s: any, run: (any, string, number, Envelope, any) -> ())
	local steps = 0
	for variant, envelope in pairs(TWO_HANDED) do
		for index, data in ipairs(s.poses.animations[variant]) do
			steps += 1
			run(data, variant, index, envelope, s.grips.get(envelope.base))
		end
	end
	assert(steps == 10, "ten two-handed steps")
end
local function twoHandedFrames(keyframes: any, t: number, grip: any): { [string]: CF }
	local f = frames(keyframes, t, grip.gripPitchDeg, grip.gripPosZ)
	f.head = joint(f.upper, NECK, cf()) -- box only; the keyed head turn is not modelled
	local arm = joint(f.upper, LEFT_SHOULDER, sampleCF(keyframes, "LeftUpperArm", t))
	f.LeftForearm = joint(arm, RIG.rightElbow, sampleCF(keyframes, "LeftLowerArm", t))
	f.LeftHand = joint(f.LeftForearm, RIG.rightWrist, sampleCF(keyframes, "LeftHand", t))
	return f
end
-- Every 1/240 s from `from` to `to` plus every keyframe in between.
local function timesBetween(keyframes: any, from: number, to: number): { number }
	local times = {}
	for i = 0, math.floor((to - from) * 240) do
		table.insert(times, from + i / 240)
	end
	for _, keyframe in ipairs(keyframes) do
		if keyframe.time >= from and keyframe.time <= to then
			table.insert(times, keyframe.time)
		end
	end
	return times
end
-- Largest distance of the left fingers from their haft point, wind-up key .. TrailOff.
local function leftGap(data: any, leftAt: number, grip: any): number
	local worst = 0
	for _, t in ipairs(timesBetween(data.keyframes, data.markers.TrailOn, data.markers.TrailOff)) do
		local at = fingersInHandle(twoHandedFrames(data.keyframes, t, grip))
		worst = math.max(worst, math.sqrt(at[1] ^ 2 + at[2] ^ 2 + (at[3] - (grip.gripPosZ - leftAt)) ^ 2))
	end
	return worst
end
local function envelopeSamples(e: Envelope, gripZ: number): { { p: Vec, r: number } }
	local list = {}
	local haftEnd = if e.base == "sword" then 0.7 else e.from
	local n = math.ceil((e.tip - e.butt) / 0.15)
	for i = 0, n do
		local u = e.butt + (e.tip - e.butt) * i / n
		-- the mesh pommel (u < -0.7) is thinner than the prototype handle; the sword blade is 0.3 wide
		local thin = e.base == "sword" and (u < -0.7 or u > haftEnd)
		table.insert(list, { p = { 0, 0, gripZ - u }, r = if thin then 0.15 else e.radius })
	end
	local to = if e.base == "sword" then 1.0 else e.tip
	for i = 0, 4 do
		for _, y in ipairs({ e.yMin, e.yMax }) do
			for _, x in ipairs({ -e.xHalf, e.xHalf }) do
				table.insert(list, { p = { x, y, gripZ - (e.from + (to - e.from) * i / 4) }, r = 0 })
			end
		end
	end
	return list
end

local twoHandedCases: { Case } = {
	{
		name = "weapon2h geometry: every two-handed row has a variant and fits its envelope; the left hand has haft to hold",
		run = function(s)
			local rows = 0
			for _, row in ipairs(s.defs.rows) do
				if row.hands ~= 2 then
					continue
				end
				rows += 1
				local item = s.defs.toItem(row, s.stats)
				local variant = s.animations.typeFor(item.weaponType, row.id, item.twoHanded)
				local e = TWO_HANDED[variant or ""]
				assert(e ~= nil and e.base == row.weaponType, row.id .. " plays a two-handed variant")
				local gripZ = s.grips.getForItem(row.weaponType, row.id).gripPosZ
				-- mesh: centred on the Handle, held at (gripPosY, gripOffsetStuds)
				local butt = -(row.lengthStuds / 2 - row.gripOffsetStuds)
				local tip = row.lengthStuds / 2 + row.gripOffsetStuds
				local gripY = row.gripPosY or 0
				assert(butt >= e.butt - 1e-9 and tip <= e.tip + 1e-9, row.id .. " mesh length")
				assert(
					-row.widthStuds / 2 - gripY >= e.yMin and row.widthStuds / 2 - gripY <= e.yMax,
					row.id .. " mesh width"
				)
				assert(e.leftAt >= butt + 0.25 and e.leftAt < tip, row.id .. " left hand on the mesh")
				-- prototype: haft { butt, head start } from the fist
				local back, front = 0.7, 0.7 -- sword handle 1.4, centred (pinned in the sword_3 case)
				local parts = s.defs.prototypeParts(row)
				if parts then
					back = parts[1].size.z / 2 - gripZ
					front = gripZ - (parts[2].z + parts[2].size.z / 2)
				elseif row.weaponType == "axe" then
					back, front = AXE.handleLength / 2 - gripZ, gripZ + AXE.handleLength / 2
				end
				assert(-back >= e.butt - 1e-9, row.id .. " prototype butt")
				assert(
					e.leftAt >= -back + 0.15 and e.leftAt <= front - 0.15,
					string.format(
						"%s left hand %.2f on the prototype haft %.2f .. %.2f",
						row.id,
						e.leftAt,
						-back,
						front
					)
				)
			end
			assert(rows == 7, "seven two-handed rows, got " .. rows)
		end,
	},
	{
		name = "weapon2h FK: the left hand stays within 0.25 of its haft point from the wind-up to TrailOff",
		run = function(s)
			eachTwoHanded(s, function(data, _, index, e, grip)
				local gap = leftGap(data, e.leftAt, grip)
				assert(gap <= LEFT_GAP_MAX, string.format("%s left hand %.3f off the haft", data.name, gap))
				-- the one-handed keys of the base type fail the same metric
				local base = leftGap(s.poses.get(e.base, index), e.leftAt, grip)
				assert(base > 1, string.format("%s_%d one-handed gap %.2f", e.base, index, base))
			end)
		end,
	},
	{
		name = "weapon2h model: weapon >= 0.3 + E above ground, >= E from torso, thighs and head, start to End",
		run = function(s)
			local failures = {}
			eachTwoHanded(s, function(data, _, _, e, grip)
				local samples = envelopeSamples(e, grip.gripPosZ)
				local lowest, body, head = math.huge, math.huge, math.huge
				for _, t in ipairs(timesBetween(data.keyframes, 0, data.markers.End)) do
					local f = twoHandedFrames(data.keyframes, t, grip)
					local boxes = bodyBoxes(f)
					for _, sample in ipairs(samples) do
						local p = point(f.handle, sample.p)
						lowest = math.min(lowest, p[2] - sample.r - GROUND_Y)
						for _, box in ipairs(boxes) do
							body = math.min(body, boxDistance(box[1], box[2], p) - sample.r)
						end
						head = math.min(head, boxDistance(f.head, { 0.6, 0.6, 0.6 }, p) - sample.r)
					end
				end
				if lowest < 0.3 + MODEL_E or body < TWO_HANDED_BODY or head < TWO_HANDED_BODY then
					table.insert(
						failures,
						string.format("%s ground %.3f body %.3f head %.3f", data.name, lowest, body, head)
					)
				end
			end)
			assert(#failures == 0, table.concat(failures, "; "))
		end,
	},
	{
		name = "weapon2h model: handle roll <= 45 deg/frame and total < 90 over the whole step",
		run = function(s)
			eachTwoHanded(s, function(data, _, _, _, grip)
				local roll, total = rollPerFrame(s.poses.NEUTRAL, data.keyframes, grip.gripPitchDeg)
				assert(roll <= 45, string.format("%s roll %.1f", data.name, roll))
				assert(total < 90, string.format("%s total %.1f", data.name, total))
			end)
		end,
	},
	{
		name = "weapon2h model: blade direction at contact, travel of the strike and leading edge of axe and sword",
		run = function(s)
			local failures = {}
			eachTwoHanded(s, function(data, variant, index, e, grip)
				local hit = data.markers.Hit
				local elevation, azimuth = hammerHaft(data.keyframes, hit, grip)
				local w = CONTACT[variant][index]
				if elevation < w[1] or elevation > w[2] or azimuth < w[3] or azimuth > w[4] then
					table.insert(
						failures,
						string.format("%s contact elevation %.1f azimuth %.1f", data.name, elevation, azimuth)
					)
				end
				-- head velocity just before contact (the strike segment)
				local tipZ = grip.gripPosZ - math.min(e.tip, 3.3)
				local v, handle = tipMotion(data.keyframes, hit - DT, tipZ, grip.gripPitchDeg, grip.gripPosZ)
				local off = angle(v, TRAVEL[variant][index])
				if off > 60 then
					table.insert(failures, string.format("%s travels %.1f deg off", data.name, off))
				end
				if e.base == "axe" or e.base == "sword" then
					local edge = angle(apply(handle.R, { 0, -1, 0 }), v)
					if edge > 25 then
						table.insert(failures, string.format("%s edge %.1f deg off", data.name, edge))
					end
				end
			end)
			assert(#failures == 0, table.concat(failures, "; "))
		end,
	},
	{
		name = "weapon2h poses: every key lists every part, legs unkeyed, LowerTorso within the one-handed envelope",
		run = function(s)
			eachTwoHanded(s, function(data)
				local parts = s.poses.partsUsed(data)
				assert(table.find(parts, "LeftHand") and #parts == 9, data.name .. " nine upper-body parts")
				for k, keyframe in ipairs(data.keyframes) do
					for _, part in ipairs(parts) do
						assert(not string.find(part, "Leg") and not string.find(part, "Foot"), "no leg keys")
						assert(keyframe.poses[part], string.format("%s kf%d misses %s", data.name, k, part))
					end
					local lower = keyframe.poses.LowerTorso
					assert((lower.y or 0) >= -0.1 and (lower.z or 0) >= -0.4, data.name .. " LowerTorso")
				end
			end)
		end,
	},
	{
		name = "weapon2h model: the left forearm overlap with the torso and head boxes stays within the frozen numbers",
		run = function(s)
			local failures = {}
			eachTwoHanded(s, function(data, variant, index, _, grip)
				local worst = math.huge
				for _, t in ipairs(timesBetween(data.keyframes, data.markers.TrailOn, data.markers.TrailOff)) do
					local f = twoHandedFrames(data.keyframes, t, grip)
					worst = math.min(worst, limbClearance(f, "LeftForearm", BOW.coreWidth, 0.526))
				end
				if math.abs(worst - LEFT_FOREARM_MIN[variant][index]) > 0.02 then
					table.insert(failures, string.format("%s %.3f", data.name, worst))
				end
			end)
			assert(#failures == 0, table.concat(failures, "; "))
		end,
	},
}
for _, twoHandedCase in ipairs(twoHandedCases) do
	table.insert(cases, twoHandedCase)
end
-- ================================================================ end of the TWO-HANDED BLOCK

-- ================================================================ SWORD CUT BLOCK (sword_1..3 since POSE_REV 2)
-- Owner playtest: the old steps pointed the sword forward instead of cutting down. Offline checks of the new keys on the
-- approximate rig, standing and walking (the client skips LowerTorso while the character moves). Poses are blended over the
-- neutral hold with the driver fade-in, as on the client. No Studio measurement of these keys exists.
local CUT_DT = 1 / 60
local CUT_PARTS = {
	"LowerTorso",
	"UpperTorso",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
}
type CutSample = { p: Vec, r: number, blade: boolean, pommel: boolean }
type CutClearance = {
	ground: number,
	torso: number,
	thighs: number,
	head: number,
	rightArm: number,
	leftArm: number,
	pommel: number,
}
type CutGeometry = { tip: number, samples: { CutSample } }

-- Sword in fist coordinates (blade along -Z). blade = { from, to, half width on Y, half thickness on X }.
local function cutGeometry(
	tip: number,
	blade: { number },
	guard: { number },
	handle: { { number } }
): CutGeometry
	local samples: { CutSample } = {}
	local function add(x: number, y: number, z: number, r: number, isBlade: boolean, isPommel: boolean)
		table.insert(samples, { p = { x, y, z }, r = r, blade = isBlade, pommel = isPommel })
	end
	for i = 0, 17 do
		for _, y in ipairs({ -blade[3], blade[3] }) do
			for _, x in ipairs({ -blade[4], blade[4] }) do
				add(x, y, -(blade[1] + (blade[2] - blade[1]) * i / 17), 0, true, false)
			end
		end
	end
	add(0, 0, -tip, 0, true, false)
	for _, z in ipairs({ guard[1], guard[2] }) do
		for _, y in ipairs({ -0.8, 0.8 }) do
			for _, x in ipairs({ -guard[3], guard[3] }) do
				add(x, y, -z, 0, false, false)
			end
		end
	end
	for _, h in ipairs(handle) do
		add(0, 0, h[1], h[2], false, h[3] == 1)
	end
	return { tip = tip, samples = samples }
end
-- Prototype: the geometry of SWORD_SAMPLES (pinned against the server source in the sword_3 case above).
local CUT_PROTOTYPE = cutGeometry(
	4.4,
	{ 1.0, 4.4, 0.15, 0.06 },
	{ 0.7, 1.0, 0.125 },
	{ { 0, 0.2 }, { 0.175, 0.2 }, { 0.35, 0.2 }, { 0.525, 0.2 }, { 0.7, 0.2, 1 } }
)
-- IronSword mesh (CodeWeaponMeshes: length 4.696, gripPosZ 1.491; cross-sections from tools/gen/build_longsword_v3.py at
-- 1 / 0.28 studs per metre): tip 3.839 ahead of the fist, pommel apex 0.857 behind it.
local CUT_MESH = cutGeometry(
	3.839,
	{ 0.65, 3.5, 0.236, 0.04 },
	{ 0.46, 0.65, 0.093 },
	{ { 0, 0.0875 }, { 0.15, 0.0875 }, { 0.3, 0.0875 }, { 0.45, 0.0875 }, { 0.66, 0.16, 1 }, { 0.857, 0, 1 } }
)

local function cutFrames(neutralPoses: any, keyframes: any, t: number, walking: boolean): { [string]: CF }
	local w = math.clamp(t / FADE_IN, 0, 1)
	local pose: { [string]: CF } = {}
	for _, part in ipairs(CUT_PARTS) do
		local below, target = keyCF(neutralPoses[part]), sampleCF(keyframes, part, t)
		local p = {}
		for i = 1, 3 do
			p[i] = below.p[i] + (target.p[i] - below.p[i]) * w
		end
		pose[part] = cf(slerp(below.R, target.R, w), p)
	end
	local lower = joint(cf(), RIG.root, if walking then cf() else pose.LowerTorso)
	local upper = joint(lower, RIG.waist, pose.UpperTorso)
	local arm = joint(upper, RIG.rightShoulder, pose.RightUpperArm)
	local fore = joint(arm, RIG.rightElbow, pose.RightLowerArm)
	local hand = joint(fore, RIG.rightWrist, pose.RightHand)
	local leftArm = joint(upper, LEFT_SHOULDER, pose.LeftUpperArm)
	local flex = cf(rotX(IDLE_HIP_FLEX))
	return {
		lower = lower,
		upper = upper,
		head = joint(upper, NECK, cf()), -- box only, the keyed head turn is not modelled
		rightUpperArm = arm,
		rightLowerArm = fore,
		hand = hand,
		sword = cmul(cmul(hand, RIGHT_GRIP), cf(rotX(70))), -- fist frame of the -70 deg grip, blade along -Z
		leftUpperArm = leftArm,
		leftLowerArm = joint(leftArm, RIG.rightElbow, pose.LeftLowerArm),
		rightThigh = cmul(cmul(cmul(lower, RIG.rightHip[1]), flex), inv(RIG.rightHip[2])),
		leftThigh = cmul(cmul(cmul(lower, RIG.leftHip[1]), flex), inv(RIG.leftHip[2])),
	}
end
-- Separate from bodyBoxes on purpose (the axe, hammer, dagger and two-handed cases iterate that one). The right arm holds
-- the sword, so only the blade is tested against it.
local CUT_BOXES: { { any } } = {
	{ "lower", "torso", { 1, 0.2, 0.5 } },
	{ "upper", "torso", { 1, 0.8, 0.5 } },
	{ "rightThigh", "thighs", { 0.5, 0.61, 0.5 } },
	{ "leftThigh", "thighs", { 0.5, 0.61, 0.5 } },
	{ "head", "head", { 0.6, 0.6, 0.6 } },
	{ "rightUpperArm", "rightArm", UPPER_ARM_HALF },
	{ "rightLowerArm", "rightArm", LOWER_ARM_HALF },
	{ "leftUpperArm", "leftArm", UPPER_ARM_HALF },
	{ "leftLowerArm", "leftArm", LOWER_ARM_HALF },
}
-- Smallest distances from the start to End (every 1/120 s plus every keyframe; the neutral hold is included).
local function cutClearance(
	neutralPoses: any,
	keyframes: any,
	walking: boolean,
	geometry: CutGeometry
): CutClearance
	local worst: any = {}
	for _, name in ipairs({ "ground", "torso", "thighs", "head", "rightArm", "leftArm", "pommel" }) do
		worst[name] = math.huge
	end
	local times = {}
	local last = keyframes[#keyframes].time
	for i = 0, math.floor(last * 120) do
		table.insert(times, i / 120)
	end
	for _, keyframe in ipairs(keyframes) do
		table.insert(times, keyframe.time)
	end
	for _, t in ipairs(times) do
		local f = cutFrames(neutralPoses, keyframes, t, walking)
		for _, sample in ipairs(geometry.samples) do
			worst.ground = math.min(worst.ground, point(f.sword, sample.p)[2] - sample.r - GROUND_Y)
		end
		for _, box in ipairs(CUT_BOXES) do
			local group, h = box[2], box[3]
			local inBox = cmul(inv(f[box[1]]), f.sword)
			for _, sample in ipairs(geometry.samples) do
				if group == "rightArm" and not sample.blade then
					continue
				end
				local l = point(inBox, sample.p)
				local x, y, z = math.abs(l[1]) - h[1], math.abs(l[2]) - h[2], math.abs(l[3]) - h[3]
				local d = math.sqrt(math.max(x, 0) ^ 2 + math.max(y, 0) ^ 2 + math.max(z, 0) ^ 2)
					+ math.min(math.max(x, y, z), 0)
					- sample.r
				worst[group] = math.min(worst[group], d)
				if group == "torso" and sample.pommel then
					worst.pommel = math.min(worst.pommel, d)
				end
			end
		end
	end
	return worst
end

local function cutElevation(blade: Vec): number
	return math.deg(math.asin(math.clamp(blade[2], -1, 1)))
end
-- Elevation carried on through the vertical: 90 = straight up, more = tilted back behind the head.
local function cutSignedElevation(blade: Vec): number
	local elevation = cutElevation(blade)
	return if blade[3] <= 0 then elevation else 180 - elevation
end
local function cutAzimuth(blade: Vec): number -- from forward, + = left
	return math.deg(math.atan2(-blade[1], -blade[3]))
end
local CUT_SIDE = { -1, 1 } -- world X sign of the tip travel: sword_1 to the left, sword_2 to the right

-- Every design number of one step. `below` / `lateral` / `edge` hold the one-sided values { Hit - DT, Hit + DT }.
local function cutMetrics(neutralPoses: any, data: any, walking: boolean): any
	local keyframes, hit, off = data.keyframes, data.markers.Hit, data.markers.TrailOff
	local function state(t: number): (Vec, Vec, { [string]: CF })
		local f = cutFrames(neutralPoses, keyframes, t, walking)
		return point(f.sword, { 0, 0, SWORD_TIP_Z }), apply(f.sword.R, { 0, 0, -1 }), f
	end
	local m: any = { below = {}, lateral = {}, sagittal = {}, edge = {} }
	local tip, blade, contact = state(hit)
	local edge = apply(contact.sword.R, { 0, -1, 0 })
	local velocities = { sub(tip, (state(hit - CUT_DT))), sub((state(hit + CUT_DT)), tip) }
	for i, v in ipairs(velocities) do
		local n = math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2)
		m.below[i] = -math.deg(math.asin(v[2] / n))
		m.lateral[i] = v[1] / CUT_DT
		m.sagittal[i] = math.deg(math.asin(math.abs(v[1]) / n))
		m.edge[i] = angle(edge, v)
	end
	m.edgeAtContact = angle(edge, sub((state(hit + DT)), (state(hit - DT))))
	m.elevation, m.azimuth, m.tipAtHit = cutElevation(blade), cutAzimuth(blade), tip[2] - GROUND_Y
	m.handAtHit = contact.sword.p[2] - GROUND_Y
	local offTip, offBlade = state(off)
	m.offElevation, m.offAzimuth, m.tipAtOff =
		cutElevation(offBlade), cutAzimuth(offBlade), offTip[2] - GROUND_Y
	local _, windUp = state(data.markers.TrailOn)
	m.windUpElevation = cutSignedElevation(windUp)
	-- Hit .. TrailOff: rebound above the running minimum and the near-level-forward dwell
	m.tipRebound, m.elevationRebound, m.dwell = 0, 0, 0
	local lowTip, lowElevation = math.huge, math.huge
	local n = math.floor((off - hit) * 960 + 0.5)
	for i = 0, n do
		local p, b = state(hit + (off - hit) * i / n)
		local elevation = cutElevation(b)
		lowTip, lowElevation = math.min(lowTip, p[2]), math.min(lowElevation, elevation)
		m.tipRebound = math.max(m.tipRebound, p[2] - lowTip)
		m.elevationRebound = math.max(m.elevationRebound, elevation - lowElevation)
		if i < n and math.abs(elevation) < 15 and math.abs(cutAzimuth(b)) < 30 then
			m.dwell += (off - hit) / n
		end
	end
	-- 0 .. Hit: time with the blade raised (plain elevation, stricter than the signed one)
	m.raised = 0
	n = math.floor(hit * 960 + 0.5)
	for i = 0, n - 1 do
		local _, b = state(hit * (i + 0.5) / n)
		if cutElevation(b) >= 60 then
			m.raised += hit / n
		end
	end
	-- whole step at 60 Hz: handle roll; wrist bend at 240 Hz (hand long axis against the forearm)
	m.roll, m.total, m.bend = 0, 0, 0
	local _, _, previous = state(-CUT_DT)
	for k = 0, math.ceil(data.markers.End * 60) do
		local _, _, f = state(k * CUT_DT)
		local q = quat(mul(inv(previous.sword).R, f.sword.R))
		local w, z = math.abs(q[1]), if q[1] < 0 then -q[4] else q[4]
		m.roll = math.max(m.roll, math.abs(math.deg(2 * math.atan2(z, w))))
		m.total = math.max(m.total, math.deg(2 * math.acos(math.clamp(w, -1, 1))))
		previous = f
	end
	for k = 0, math.ceil(data.markers.End * 240) do
		local _, _, f = state(k / 240)
		m.bend = math.max(m.bend, angle(apply(f.hand.R, { 0, 1, 0 }), apply(f.rightLowerArm.R, { 0, 1, 0 })))
	end
	return m
end

-- Names of the violated direction criteria (sorted list plus set), nothing when the step cuts as designed.
local function cutViolations(m: any, index: number, walking: boolean): { [string]: string }
	local found: { [string]: string } = {}
	local function check(name: string, ok: boolean, text: string)
		if not ok and not found[name] then
			found[name] = text
		end
	end
	for i = 1, 2 do
		local text = string.format("%.1f below, lateral %.1f/s", m.below[i], m.lateral[i])
		if index == 3 then
			check("direction", m.below[i] >= 50 and m.sagittal[i] <= 20, text)
		else
			check(
				"direction",
				m.below[i] >= 30 and m.below[i] <= 60 and m.lateral[i] * CUT_SIDE[index] > 0,
				text
			)
		end
		check("edge", m.edge[i] <= 25, string.format("one-sided %.1f", m.edge[i]))
	end
	check("edge", m.edgeAtContact <= 25, string.format("%.1f", m.edgeAtContact))
	check("drop", m.tipAtHit - m.tipAtOff >= 0.3, string.format("%.2f", m.tipAtHit - m.tipAtOff))
	-- The elevation limit is 5 deg; the tip height gets a stricter 0.1 studs (5 deg of the 4.4 reach would be 0.38).
	check(
		"rebound",
		m.elevationRebound <= 5 and m.tipRebound <= 0.1,
		string.format("%.1f deg, tip %.2f", m.elevationRebound, m.tipRebound)
	)
	check("raised", m.raised >= 0.03, string.format("%.3f s", m.raised))
	check("wind-up", m.windUpElevation >= 90 and m.windUpElevation <= 150, tostring(m.windUpElevation))
	check("dwell", m.dwell <= 0.05, string.format("%.3f s", m.dwell))
	if index == 3 and not walking then
		check("contact", m.elevation >= -10 and m.elevation <= 15, string.format("%.1f", m.elevation))
		check("end", m.offElevation >= -22 and m.offElevation <= -16, string.format("%.1f", m.offElevation))
		check("end", m.tipAtOff >= 0.3 + MODEL_E, string.format("tip %.2f", m.tipAtOff))
	end
	check("roll", m.roll <= 45 and m.total < 90, string.format("%.1f / %.1f", m.roll, m.total))
	check("wrist", m.bend <= 70, string.format("%.1f", m.bend))
	return found
end
local function cutList(found: { [string]: string }): string
	local list = {}
	for name, text in pairs(found) do
		table.insert(list, name .. " " .. text)
	end
	table.sort(list)
	return table.concat(list, ", ")
end
-- Copy of a step whose keyframe `k` has the fields of `part` changed.
local function cutMutation(data: any, k: number, part: string, change: { [string]: number }): any
	local keyframes = table.clone(data.keyframes)
	keyframes[k] = table.clone(keyframes[k])
	keyframes[k].poses = table.clone(keyframes[k].poses)
	local pose = table.clone(keyframes[k].poses[part])
	for field, value in pairs(change) do
		pose[field] = value
	end
	keyframes[k].poses[part] = pose
	return { name = data.name, markers = data.markers, keyframes = keyframes }
end
-- FROZEN targets of the new keys, standing (model, tolerance 1 deg): signed wind-up elevation, contact elevation and
-- azimuth, TrailOff elevation and azimuth (azimuth + = left).
local CUT_TARGETS: { { number } } = {
	{ 113.1, 18.7, 17.6, -19.9, 62.6 },
	{ 101.2, 8.3, -11.6, -22.0, -62.1 },
	{ 138.5, 12.0, 10.3, -17.0, 14.8 },
}

table.insert(cases, {
	name = "sword cut: steps keep times, markers, easing, neutral ends and the left-arm balance keys of the old steps",
	run = function(s)
		for index = 1, 3 do
			local data, old = s.poses.get("sword", index), OLD_SWORD[index]
			assert(#data.keyframes == #old.keyframes, data.name .. " keyframe count")
			for name, time in pairs(old.markers) do
				assert(data.markers[name] == time, data.name .. " marker " .. name)
			end
			for k, keyframe in ipairs(old.keyframes) do
				local new = data.keyframes[k]
				assert(
					new.time == keyframe.time
						and new.easing == keyframe.easing
						and new.direction == keyframe.direction
						and new.neutral == keyframe.neutral,
					string.format("%s kf%d timing", data.name, k)
				)
				for _, part in ipairs({ "LeftUpperArm", "LeftLowerArm" }) do
					for _, field in ipairs(s.poses.POSE_FIELDS) do
						assert(
							(new.poses[part][field] or 0) == (keyframe.poses[part][field] or 0),
							string.format("%s kf%d %s.%s", data.name, k, part, field)
						)
					end
				end
				for part in pairs(new.poses) do
					assert(not string.find(part, "Leg") and not string.find(part, "Foot"), "no leg keys")
				end
				local lower = new.poses.LowerTorso
				assert((lower.y or 0) >= -0.1 and (lower.z or 0) >= -0.4, data.name .. " LowerTorso")
			end
		end
	end,
})
table.insert(cases, {
	name = "sword cut model: diagonal down-left, diagonal down-right and overhead, standing and walking",
	run = function(s)
		local failures = {}
		for index = 1, 3 do
			local data = s.poses.get("sword", index)
			for _, walking in ipairs({ false, true }) do
				local m = cutMetrics(s.poses.NEUTRAL, data, walking)
				local found = cutViolations(m, index, walking)
				if next(found) then
					table.insert(
						failures,
						string.format(
							"%s %s: %s",
							data.name,
							if walking then "walking" else "standing",
							cutList(found)
						)
					)
				end
				if not walking then
					local got = { m.windUpElevation, m.elevation, m.azimuth, m.offElevation, m.offAzimuth }
					for i, target in ipairs(CUT_TARGETS[index]) do
						if math.abs(got[i] - target) > 1 then
							table.insert(
								failures,
								string.format("%s target %d: %.1f vs %.1f", data.name, i, got[i], target)
							)
						end
					end
				end
			end
		end
		assert(#failures == 0, table.concat(failures, "; "))
	end,
})
table.insert(cases, {
	name = "sword cut model: the frozen old steps fail: sword_1/2 direction, sword_3 rebound",
	run = function(s)
		for index, name in ipairs({ "direction", "direction", "rebound" }) do
			local found = cutViolations(cutMetrics(s.poses.NEUTRAL, OLD_SWORD[index], false), index, false)
			assert(
				found[name] ~= nil,
				string.format("old sword_%d must fail %s: %s", index, name, cutList(found))
			)
		end
	end,
})
table.insert(cases, {
	name = "sword cut model: mutated keys are caught by the named criterion",
	run = function(s)
		local mutations: { { any } } = {
			{ 1, 5, "RightHand", { rx = -21.5 }, "rebound" }, -- blade lifted again at the settle key
			{ 1, 4, "RightUpperArm", { rx = 85 }, "direction" }, -- arm stays up after the contact
			{ 2, 5, "RightHand", { rx = -35.5 }, "rebound" },
			{ 2, 3, "RightHand", { ry = 0 }, "edge" }, -- without the twist the flat side leads
			{ 3, 5, "RightHand", { rx = -46.9 }, "rebound" },
			{ 3, 4, "RightHand", { rx = -50 }, "dwell" }, -- blade stays level and forward
		}
		for _, x in ipairs(mutations) do
			local data = cutMutation(s.poses.get("sword", x[1]), x[2], x[3], x[4])
			local found = cutViolations(cutMetrics(s.poses.NEUTRAL, data, false), x[1], false)
			assert(
				found[x[5]] ~= nil,
				string.format("sword_%d kf%d %s must fail %s: %s", x[1], x[2], x[3], x[5], cutList(found))
			)
		end
		-- the old contact, overshoot and settle keys inside the new steps
		for index = 1, 3 do
			local data = s.poses.get("sword", index)
			local keyframes = table.clone(data.keyframes)
			for k = 3, 5 do
				keyframes[k] = OLD_SWORD[index].keyframes[k]
			end
			local mixed = { name = data.name, markers = data.markers, keyframes = keyframes }
			local found = cutViolations(cutMetrics(s.poses.NEUTRAL, mixed, false), index, false)
			assert(found.rebound ~= nil, data.name .. " with the old strike keys: " .. cutList(found))
		end
	end,
})
table.insert(cases, {
	name = "sword cut model: prototype clears ground >= 0.3 + E, torso and thighs >= 0.2 + E, head and arms >= E",
	run = function(s)
		local failures = {}
		for index = 1, 3 do
			local data = s.poses.get("sword", index)
			for _, walking in ipairs({ false, true }) do
				local c = cutClearance(s.poses.NEUTRAL, data.keyframes, walking, CUT_PROTOTYPE)
				if
					c.ground < 0.3 + MODEL_E
					or c.torso < 0.2 + MODEL_E -- includes the pommel
					or c.thighs < 0.2 + MODEL_E
					or c.head < MODEL_E
					or c.rightArm < MODEL_E
					or c.leftArm < MODEL_E
				then
					table.insert(
						failures,
						string.format(
							"%s walking=%s ground %.2f torso %.2f (pommel %.2f) thighs %.2f head %.2f arms %.2f %.2f",
							data.name,
							tostring(walking),
							c.ground,
							c.torso,
							c.pommel,
							c.thighs,
							c.head,
							c.rightArm,
							c.leftArm
						)
					)
				end
			end
		end
		assert(#failures == 0, table.concat(failures, "; "))
	end,
})
table.insert(cases, {
	name = "sword cut model: the IronSword mesh keeps the nearest body part, the pommel and the arms at least as far as with the old keys",
	run = function(s)
		local size = "size = { x = 0.339, y = 1.599, z = 4.696 }"
		local source = s.read("src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau")
		assert(
			string.find(source, size, 1, true) and string.find(source, "gripPosZ = 1.491", 1, true),
			"mesh geometry matches CodeWeaponMeshes"
		)
		assert(math.abs(4.696 / 2 + 1.491 - CUT_MESH.tip) < 1e-9, "tip 3.839 ahead of the fist")
		for index = 1, 3 do
			local data = s.poses.get("sword", index)
			for _, walking in ipairs({ false, true }) do
				local new = cutClearance(s.poses.NEUTRAL, data.keyframes, walking, CUT_MESH)
				local old = cutClearance(s.poses.NEUTRAL, OLD_SWORD[index].keyframes, walking, CUT_MESH)
				local body = math.min(new.torso, new.thighs, new.head)
				local oldBody = math.min(old.torso, old.thighs, old.head)
				local label = string.format("%s walking=%s", data.name, tostring(walking))
				assert(body >= oldBody, string.format("%s body %.2f vs old %.2f", label, body, oldBody))
				assert(new.pommel >= old.pommel, label .. " pommel to the torso")
				-- The right-arm minimum is the shared neutral hold, equal in both.
				assert(
					new.rightArm >= old.rightArm - 1e-9 and new.leftArm >= old.leftArm,
					string.format("%s arms %.2f %.2f", label, new.rightArm, new.leftArm)
				)
				-- A downward cut ends lower than the old flat slash by design: absolute limit, not old vs new.
				assert(new.ground >= 0.3 + MODEL_E, string.format("%s ground %.2f", label, new.ground))
			end
		end
	end,
})
-- ================================================================ end of the SWORD CUT BLOCK

-- SWORD TEMPLATE BLOCK: approved templates authored with Grip rotation Rx(+90), blade along Handle +Y.
local function components(m: Mat): Vec
	return { m[1][1], m[1][2], m[1][3], m[2][1], m[2][2], m[2][3], m[3][1], m[3][2], m[3][3] }
end
-- Handle rotation in hand space: Rx(-90) * Grip^-1 (the inverse of a rotation is its transpose).
local function handleInHand(grip: Mat): Mat
	local inverse: Mat = {}
	for i = 1, 3 do
		inverse[i] = { grip[1][i], grip[2][i], grip[3][i] }
	end
	return mul(rotX(-90), inverse)
end
local function direction(m: Mat, v: Vec): Vec
	local r: Vec = {}
	for i = 1, 3 do
		r[i] = m[i][1] * v[1] + m[i][2] * v[2] + m[i][3] * v[3]
	end
	return r
end
local function sameDirection(a: Vec, b: Vec): boolean
	return math.abs(a[1] - b[1]) < 1e-9 and math.abs(a[2] - b[2]) < 1e-9 and math.abs(a[3] - b[3]) < 1e-9
end

table.insert(cases, {
	name = "sword template: turned Grip holds blade, flats and edge like the prototype sword",
	run = function(s)
		for _, itemId in ipairs({ "OldSword", "IronSword" }) do
			local turn = s.grips.uprightTemplateTurn("sword", itemId, components(rotX(90)))
			assert(turn, itemId .. " is turned")
			assert(turn.yawDeg == -90 and turn.pitchDeg == 20, itemId .. " angles")
			local held = handleInHand(mul(rotY(turn.yawDeg), rotX(turn.pitchDeg)))
			local prototype = handleInHand(rotX(s.grips.getForItem("sword", itemId).gripPitchDeg))
			assert(sameDirection(direction(held, { 0, 1, 0 }), direction(prototype, { 0, 0, -1 })), "blade")
			-- Template flats are Handle +-Z (thin axis), prototype flats Handle +-X: both face the hand's +-X.
			assert(sameDirection(direction(held, { 0, 0, 1 }), direction(prototype, { 1, 0, 0 })), "flats")
			assert(math.abs(math.abs(direction(held, { 0, 0, 1 })[1]) - 1) < 1e-9, "flats face +-X")
			-- Handle -Y is the prototype edge that faces forward.
			assert(
				sameDirection(direction(held, { 1, 0, 0 }), direction(prototype, { 0, -1, 0 })),
				"forward edge"
			)
			-- The reverse composition order swings the blade sideways.
			local reversed = handleInHand(mul(rotX(turn.pitchDeg), rotY(turn.yawDeg)))
			assert(
				not sameDirection(direction(reversed, { 0, 1, 0 }), direction(prototype, { 0, 0, -1 })),
				"reversed order swings the blade"
			)
		end
	end,
})
table.insert(cases, {
	name = "sword template: other items and other authored rotations keep the authored Grip",
	run = function(s)
		local upright = components(rotX(90))
		for _, itemId in ipairs({ "StoneAxe", "SteelSword", "", 5 } :: { any }) do
			assert(
				s.grips.uprightTemplateTurn("sword", itemId, upright) == nil,
				"wrong id " .. tostring(itemId)
			)
		end
		local others = { rotX(0), rotX(-70), rotX(-90), rotX(87), rotY(90), mul(rotY(90), rotX(90)) }
		for index, other in ipairs(others) do
			assert(
				s.grips.uprightTemplateTurn("sword", "IronSword", components(other)) == nil,
				"rotation " .. index
			)
		end
		assert(s.grips.uprightTemplateTurn("sword", "IronSword", components(rotX(90.5))) ~= nil, "tolerance")
		assert(s.grips.uprightTemplateTurn("sword", "IronSword", {}) == nil, "no components")
		local server = s.read("src/server/EldoriaServer.server.luau")
		assert(
			string.find(
				server,
				"tool.Grip = CFrame.new(authored.Position)\n\t\t\t\t* CFrame.Angles(0, math.rad(turn.yawDeg), 0)\n\t\t\t\t* CFrame.Angles(math.rad(turn.pitchDeg), 0, 0)",
				1,
				true
			),
			"server keeps the authored position and composes yaw before pitch"
		)
	end,
})
-- ================================================================ end of the SWORD TEMPLATE BLOCK

-- ================================================================ STAFF BLOCK (presentation data only)
-- Offline checks for weaponType "staff" (WeaponGrips.byType.staff, MeleePoseData staff_cast). Uses the file-local FK model
-- and spearFrames above; touches NONE of the frozen sword/axe results. Every number is the OFFLINE FK model, NOT
-- Studio-verified (docs/CASTING-ANIMATION.md). The pose is generic per weaponType, so it is checked against a RANGE of
-- staff geometries sharing ONE byType.staff pitch.
-- THRESHOLDS, declared before the tuning. One of them changed after its first declaration: the ground floor was
-- 0.3 + MODEL_E for every shape, which no neutral hold can meet for a butt above about 2.26. The repo owner approved "a
-- smaller ground margin for long butts"; the VALUE 0.1 and the 2.25 limit are the agent's choice. That change and the real
-- model shapes were made before the final tuning; from here on change the pose or the grip, not these numbers.
-- - Ground: every shaft sample >= 0.3 + MODEL_E above the ground for butt <= 2.25, >= 0.1 + MODEL_E for butt > 2.25.
--   Ceiling: about butt 2.45 in the neutral hold; a longer butt needs another grip or neutral pose.
-- - Torso boxes and thigh boxes: >= 0.2 + MODEL_E. Head box (generous): >= 0.5. Arm boxes: >= -0.3 (uncalibrated boxes).
-- - Grip exemption: samples whose centre is within 0.5 stud of the fist skip the rightLowerArm box ONLY; every other arm
--   box applies to them. The minimum WITHOUT the exemption is still computed ("armsRaw") and named in the failure text.
-- - Cast intent: staff head elevation >= 75 deg through the channel hold (raise key to TrailOn); at Hit elevation
--   20..45 deg and azimuth within 25 deg of forward; head tip travel from TrailOn to Hit >= 2 studs (every shape).
-- - Shapes (butt / head in studs from the fist), shaft radius 0.25. Real models, read from the spec and the generator:
--     elder 2.21 / 3.79      origin/claude/model-staff-ad0a66 da5614c
--     elf 2.03 / 3.57        origin/claude/model-staff-elf dff879c
--     dwarf 2.35 / 2.65      origin/claude/model-staff-dwarf 352ec09
--     archmage 2.43 / 4.07   origin/claude/model-staff-archmage 52aaa5d
--   Head radius = max(0.4, radial reach of the head from the grip axis) over the outermost 1.2 studs of the head end. The
--   first three reach at most 0.35 (bounding box corner), so 0.4. The archmage head reaches 0.158 m = 0.5643 studs (barb
--   tip: 0.138 + 0.040 * cos 60 in the generator; prongs and rings stay below), so 0.565 over its outer 1.6 studs.
--   Generic: total lengths 4..6 with butt 1.4..2.3. Prototype ElderStaff (only this one uses byType gripPosZ: code-mesh
--   shapes ignore it). All values hold at model scale 1; a scaled boss needs its own check.
-- - Samples every 1/60 s from t = 0 to End plus every keyframe time (the neutral first and last frames included).
-- - Timing: hitDelay == Hit == 0.15, End 0.5, TrailOn 0.06..0.09, Hit - TrailOn 0.04..0.06; every key field moves less
--   than 60 deg per 1/60 s frame; LowerTorso keys are translation only.
-- Shaft model: spheres of the given radius along the Handle Z axis; an end box face is approximated by the sphere of
-- the half width (not the box corner, which reaches 1.41 x further). Legs below the knee and the left upper arm are not
-- modelled.
local STAFF_GROUND = 0.3 + MODEL_E
local STAFF_GROUND_LONG = 0.1 + MODEL_E
local STAFF_LONG_BUTT = 2.25
local STAFF_BODY = 0.2 + MODEL_E
local STAFF_HEAD = 0.5
local STAFF_ARM_FLOOR = -0.3
local STAFF_GRIP_EXEMPT = 0.5
local STAFF_CHANNEL_ELEVATION = 75
local STAFF_HIT_ELEVATION = { 20, 45 }
local STAFF_HIT_AZIMUTH = 25
local STAFF_TIP_TRAVEL = 2
local STAFF_POP = 60
type StaffShape = {
	name: string,
	prototype: boolean, -- gripped at byType gripPosZ; every other shape at Handle z 0
	butt: number, -- studs behind the fist (selects the ground floor)
	head: number, -- Handle -z of the head tip
	samples: { { p: Vec, r: number } },
}
-- The prototype ElderStaff as built by EldoriaServer.makeToolInstance (generic branch, no isAxe): Handle 1 x 1 x 4
-- centred on the Handle origin (z -2 .. +2, half width 0.5), Blade 0.6 x 0.6 x 2 welded at z -3 (z -4 .. -2, half width
-- 0.3), head toward -Z. The hand grips Handle z = gripPosZ (read from byType.staff, prototype only).
local function prototypeStaffSamples(): { { p: Vec, r: number } }
	local list = {}
	for i = 0, 40 do
		table.insert(list, { p = { 0, 0, 2 - 4 * i / 40 }, r = 0.5 })
	end
	for i = 1, 20 do
		table.insert(list, { p = { 0, 0, -2 - 2 * i / 20 }, r = 0.3 })
	end
	return list
end
-- A code-mesh style staff: shaft from `butt` behind the fist to `head` ahead of it (gripPosZ 0 in the Handle frame);
-- the outermost headLength studs (default 1.2) of the head end have headRadius.
local function meshStaff(
	name: string,
	butt: number,
	head: number,
	headRadius: number?,
	headLength: number?
): StaffShape
	local list = {}
	local n = math.floor((butt + head) * 20 + 0.5)
	for i = 0, n do
		local z = butt - (butt + head) * i / n
		table.insert(
			list,
			{ p = { 0, 0, z }, r = if z <= (headLength or 1.2) - head then headRadius or 0.25 else 0.25 }
		)
	end
	return { name = name, prototype = false, butt = butt, head = head, samples = list }
end
local STAFF_SHAPES: { StaffShape } = {
	meshStaff("built elder 2.21/3.79", 2.21, 3.79),
	meshStaff("built elder, thick head", 2.21, 3.79, 0.4),
	meshStaff("elf spec 2.03/3.57", 2.03, 3.57),
	meshStaff("elf spec, thick head", 2.03, 3.57, 0.4),
	meshStaff("dwarf 2.35/2.65", 2.35, 2.65, 0.4),
	meshStaff("archmage 2.43/4.07", 2.43, 4.07, 0.565, 1.6),
	meshStaff("total 4 butt 1.4", 1.4, 2.6),
	meshStaff("total 4 butt 2.3", 2.3, 1.7),
	meshStaff("total 5 butt 1.85", 1.85, 3.15),
	meshStaff("total 6 butt 1.4", 1.4, 4.6),
	meshStaff("total 6 butt 2.3", 2.3, 3.7),
	{
		name = "prototype ElderStaff",
		prototype = true,
		butt = 0.5,
		head = 4,
		samples = prototypeStaffSamples(),
	},
}
local STAFF_LIMITS: { { any } } = { -- the ground floor depends on the butt: staffLimit
	{ "ground", STAFF_GROUND },
	{ "torso", STAFF_BODY },
	{ "legs", STAFF_BODY },
	{ "head", STAFF_HEAD },
	{ "arms", STAFF_ARM_FLOOR },
}
local function staffLimit(shape: StaffShape, limit: { any }): number
	if limit[1] == "ground" and shape.butt > STAFF_LONG_BUTT then
		return STAFF_GROUND_LONG
	end
	return limit[2]
end
local function staffTimes(keyframes: any): { number }
	local times = {}
	for k = 0, math.floor(keyframes[#keyframes].time * 60 + 1e-6) do
		table.insert(times, k / 60)
	end
	for _, keyframe in ipairs(keyframes) do
		table.insert(times, keyframe.time)
	end
	return times
end
-- Smallest distance per constraint; armsRaw = arms without the grip exemption (reported, no limit).
local function staffMinimum(keyframes: any, grip: any, shape: StaffShape, only: number?): { [string]: number }
	local worst = {}
	for _, name in ipairs({ "ground", "torso", "legs", "head", "arms", "armsRaw" }) do
		worst[name] = math.huge
	end
	local gripZ = if shape.prototype then grip.gripPosZ else 0
	for _, t in ipairs(if only then { only } else staffTimes(keyframes)) do
		local f = spearFrames(keyframes, t, grip.gripPitchDeg, gripZ)
		local boxes: { { any } } = {
			{ "arms", f.rightUpperArm, UPPER_ARM_HALF },
			{ "arms", f.rightLowerArm, LOWER_ARM_HALF, true },
			{ "arms", f.leftLowerArm, LOWER_ARM_HALF },
			{ "torso", f.lower, { 1, 0.2, 0.5 } },
			{ "torso", f.upper, { 1, 0.8, 0.5 } },
			{ "legs", f.rightThigh, { 0.5, 0.61, 0.5 } },
			{ "legs", f.leftThigh, { 0.5, 0.61, 0.5 } },
			{ "head", cmul(f.upper, T(0, 1.4, 0)), { 0.6, 0.6, 0.6 } },
		}
		for _, sample in ipairs(shape.samples) do
			local p = point(f.handle, sample.p)
			local inGrip = math.abs(sample.p[3] - gripZ) <= STAFF_GRIP_EXEMPT
			worst.ground = math.min(worst.ground, p[2] - sample.r - GROUND_Y)
			for _, box in ipairs(boxes) do
				local name = box[1]
				local d = boxDistance(box[2], box[3], p) - sample.r
				if name == "arms" then
					worst.armsRaw = math.min(worst.armsRaw, d)
				end
				if not (box[4] and inGrip) then
					worst[name] = math.min(worst[name], d)
				end
			end
		end
	end
	return worst
end
-- Staff direction (butt to head) at time t: elevation above horizontal, azimuth from forward (+ = left), degrees.
local function staffAim(keyframes: any, grip: any, t: number): (number, number)
	local d = apply(frames(keyframes, t, grip.gripPitchDeg, 0).handle.R, { 0, 0, -1 })
	return math.deg(math.asin(math.clamp(d[2], -1, 1))), math.deg(math.atan2(-d[1], -d[3]))
end
local function staffTipTravel(data: any, grip: any, shape: StaffShape): number
	local gripZ = if shape.prototype then grip.gripPosZ else 0
	local tip = { 0, 0, -shape.head }
	local a = point(frames(data.keyframes, data.markers.TrailOn, grip.gripPitchDeg, gripZ).handle, tip)
	local b = point(frames(data.keyframes, data.markers.Hit, grip.gripPitchDeg, gripZ).handle, tip)
	local d = sub(b, a)
	return math.sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
end
-- Lowest elevation of the channel hold: raise key (keyframe 2) to TrailOn.
local function staffChannelElevation(data: any, grip: any): number
	local from, to = data.keyframes[2].time, data.markers.TrailOn
	local lowest = math.huge
	for i = 0, 10 do
		lowest = math.min(lowest, (staffAim(data.keyframes, grip, from + (to - from) * i / 10)))
	end
	return lowest
end
-- Largest eased change of one rotation field (degrees) within one 1/60 s frame.
local function staffPop(keyframes: any): number
	local worst = 0
	for k = 2, #keyframes do
		local a, b = keyframes[k - 1], keyframes[k]
		local span = b.time - a.time
		for part, pose in pairs(b.poses) do
			local from = a.poses[part] or {}
			for _, field in ipairs({ "rx", "ry", "rz" }) do
				local delta = math.abs((pose[field] or 0) - (from[field] or 0))
				for i = 0, 40 do
					local u = i / 40
					local step = ease(a.easing, a.direction, u + 1 / 60 / span)
						- ease(a.easing, a.direction, u)
					worst = math.max(worst, delta * step)
				end
			end
		end
	end
	return worst
end
local function staffIntentViolations(data: any, grip: any): { string }
	local list = {}
	local function check(ok: boolean, text: string, value: number)
		if not ok then
			table.insert(list, string.format("%s %.3f", text, value))
		end
	end
	local channel = staffChannelElevation(data, grip)
	check(channel >= STAFF_CHANNEL_ELEVATION, "channel elevation", channel)
	local elevation, azimuth = staffAim(data.keyframes, grip, data.markers.Hit)
	check(
		elevation >= STAFF_HIT_ELEVATION[1] and elevation <= STAFF_HIT_ELEVATION[2],
		"Hit elevation",
		elevation
	)
	check(math.abs(azimuth) <= STAFF_HIT_AZIMUTH, "Hit azimuth", azimuth)
	for _, shape in ipairs(STAFF_SHAPES) do
		local travel = staffTipTravel(data, grip, shape)
		check(travel >= STAFF_TIP_TRAVEL, "tip travel " .. shape.name, travel)
	end
	return list
end
local function staffClearanceViolations(keyframes: any, grip: any): ({ string }, { [string]: number })
	local list, sum = {}, {}
	for _, shape in ipairs(STAFF_SHAPES) do
		local worst = staffMinimum(keyframes, grip, shape)
		for name, value in pairs(worst) do
			sum[name] = math.min(sum[name] or math.huge, value)
		end
		for _, limit in ipairs(STAFF_LIMITS) do
			if worst[limit[1]] < staffLimit(shape, limit) then
				table.insert(list, string.format("%s %s %.3f", shape.name, limit[1], worst[limit[1]]))
			end
		end
	end
	return list, sum
end
table.insert(cases, {
	name = "staff timing: hitDelay == Hit == 0.15, End 0.5, neutral ends, marker windows, pop guard, root translation only",
	run = function(s)
		local data = s.poses.get("staff", 1)
		local markers, keyframes = data.markers, data.keyframes
		local step = s.animations.weapons.staff.steps[1]
		assert(step.hitDelay == 0.15 and markers.Hit == 0.15, "hitDelay == Hit == 0.15")
		assert(markers.End == 0.5 and keyframes[#keyframes].time == 0.5, "End 0.5")
		assert(
			keyframes[1].time == 0 and keyframes[1].neutral and keyframes[#keyframes].neutral,
			"neutral ends"
		)
		assert(markers.TrailOn >= 0.06 and markers.TrailOn <= 0.09, "TrailOn window")
		local lead = markers.Hit - markers.TrailOn
		assert(lead >= 0.04 - 1e-9 and lead <= 0.06 + 1e-9, string.format("Hit - TrailOn %.3f", lead))
		local pop = staffPop(keyframes)
		assert(pop < STAFF_POP, string.format("largest step %.1f deg/frame", pop))
		for _, keyframe in ipairs(keyframes) do
			local root = keyframe.poses.LowerTorso or {}
			for _, field in ipairs({ "rx", "ry", "rz" }) do
				assert((root[field] or 0) == 0, "LowerTorso keys are translation only")
			end
		end
	end,
})
table.insert(cases, {
	name = "staff clearance: every shape keeps ground, torso, legs, head and arm floors over the whole cast (offline FK)",
	run = function(s)
		local grip = s.grips.get("staff")
		local keyframes = s.poses.get("staff", 1).keyframes
		local list, sum = staffClearanceViolations(keyframes, grip)
		assert(#list == 0, string.format("%s (armsRaw %.3f)", table.concat(list, "; "), sum.armsRaw))
		-- Control: the former -68 deg pitch must fail, otherwise the check measures nothing.
		local former = table.clone(grip)
		former.gripPitchDeg = -68
		assert(#staffClearanceViolations(keyframes, former) > 0, "the former pitch is rejected")
	end,
})
table.insert(cases, {
	name = "staff cast intent: head up in the channel, forward-up at Hit, visible tip travel (offline FK)",
	run = function(s)
		local list = staffIntentViolations(s.poses.get("staff", 1), s.grips.get("staff"))
		assert(#list == 0, table.concat(list, "; "))
	end,
})

-- The offline model for other case files (RaceGuardCases, DirectionalPoseCases); the runner only iterates the list part.
local exported: any = cases
exported.model = {
	T = T,
	cf = cf,
	cmul = cmul,
	inv = inv,
	point = point,
	rotX = rotX,
	handleTurn = handleTurn,
	rollPerFrame = rollPerFrame,
	frames = frames,
	cutFrames = cutFrames,
	cutClearance = cutClearance,
	cutMetrics = cutMetrics,
	CUT_PROTOTYPE = CUT_PROTOTYPE,
	SWORD_TIP_Z = SWORD_TIP_Z,
	boxDistance = boxDistance,
	envelopeSamples = envelopeSamples,
	RIG = RIG,
	LEFT_SHOULDER = LEFT_SHOULDER,
	NECK = NECK,
	RIGHT_GRIP = RIGHT_GRIP,
	TWO_HANDED = TWO_HANDED,
	GROUND_Y = GROUND_Y,
	IDLE_HIP_FLEX = IDLE_HIP_FLEX,
	MODEL_E = MODEL_E,
	LEFT_GAP_MAX = LEFT_GAP_MAX,
}

return exported
