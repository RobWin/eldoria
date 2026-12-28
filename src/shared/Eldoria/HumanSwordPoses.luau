--!strict
--[[
	HumanSwordPoses - the Human's blocks WITHOUT a shield for the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md).
	Pure data, client presentation only; the only require is PoseSample. EldoriaMovementPose shows them while a one-handed
	sword is held without a shield and a guard direction is raised (RaceSwordPoses.blockChoice).

	blocks   the four blocks by guard direction (the defender's own sides): solo_r = right, solo_l = left, solo_o = overhead,
	         solo_t = thrust (an attack from the attacker's left is stopped by the guard "right", DirectionalMeleeRules.mirror).
	guard    the stance they were drawn with (solo_guard); no block uses it.
	Format of MeleePoseData: JOINT rotations in degrees, studs, Euler order YXZ. The forearms are the twist-free "plain"
	values of the approved data; nothing else was redrawn.

	The poses were authored with the sword held at pitch -50 (the Orc's grip); the game holds a Human's one-handed sword at
	-70 (WeaponGrips) and a Human has no grip override. So the RightHand of every pose carries the wrist correction
	Rx(WRIST_CORRECTION_DEG), composed numerically from AUTHORED_HAND (PoseSample.compose) and rounded to 0.1 degree: the
	blade then stands as authored. Check: hand * Rx(70) at -70 equals authored hand * Rx(50) at -50 (the grip enters the
	handle inversely). Not yet seen in Studio.
]]

local PoseSample = require(script.Parent.PoseSample)

type Poses = { [string]: { [string]: number } }

local HumanSwordPoses = {}

-- Bump with every edit of the poses (pinned with a checksum in RaceSwordPoseCases).
HumanSwordPoses.POSE_REV = 1
HumanSwordPoses.AUTHORED_PITCH_DEG = -50
HumanSwordPoses.WRIST_CORRECTION_DEG = -20

-- The RightHand of the approved data per pose, before the wrist correction (the baked ones are in `guard` and `blocks`).
HumanSwordPoses.AUTHORED_HAND = {
	solo_guard = { rx = 24.4, ry = 3.1, rz = 14.2 },
	solo_r = { rx = -17.8, ry = -6.7, rz = 40.9 },
	solo_l = { rx = -13.5, ry = 29.1, rz = 15.7 },
	solo_o = { rx = -10.4, ry = 11.1, rz = 41.5 },
	solo_t = { rx = -22.4, ry = 7, rz = -34.3 },
} :: Poses

-- Largest absolute value per field of a pose; a missing field must be 0. The Orc's bounds (OrcSwordPoses.BOUNDS) except
-- for five values of the approved data: RightUpperArm ry (solo_t 124.3) and rz (solo_l 93.5), RightFoot rx 60.9 and
-- rz 32.6 (solo_t), Head ry 62.1 (solo_r).
HumanSwordPoses.BOUNDS = {
	LowerTorso = { rx = 20, ry = 35, x = 0.2, y = 1, z = 1 },
	UpperTorso = { rx = 40, ry = 55, rz = 15 },
	Head = { rx = 45, ry = 63, rz = 35 },
	RightUpperArm = { rx = 200, ry = 125, rz = 94 },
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
	RightFoot = { rx = 61, ry = 35, rz = 33 },
} :: Poses

HumanSwordPoses.guard = {
	LowerTorso = { ry = -20, y = -0.25 },
	UpperTorso = { rx = -5, ry = -12 },
	Head = { rx = 4.2, ry = 32.1, rz = 2.7 },
	RightUpperArm = { rx = -25.9, ry = 33.9, rz = 21.9 },
	RightLowerArm = { rx = 67.9, ry = -98.1, rz = -98.8 },
	RightHand = { rx = 4.9, ry = -1.7, rz = 13 },
	LeftUpperArm = { rx = 15, rz = -14 },
	LeftLowerArm = { rx = 65 },
	LeftHand = {},
	LeftUpperLeg = { rx = 42.6, ry = 23.6, rz = -6.5 },
	LeftLowerLeg = { rx = -41.3 },
	LeftFoot = { rx = -1.5, rz = 4.7 },
	RightUpperLeg = { rx = 13.3, ry = -10.4, rz = 19.2 },
	RightLowerLeg = { rx = -47.8 },
	RightFoot = { rx = 33.7, rz = -18.7 },
} :: Poses

HumanSwordPoses.blocks = {
	right = { -- solo_r
		LowerTorso = { ry = -30, y = -0.35 },
		UpperTorso = { rx = -6, ry = -32 },
		Head = { rx = 2.8, ry = 62.1, rz = 5.3 },
		RightUpperArm = { rx = 67.7, ry = 115.9, rz = 64.5 },
		RightLowerArm = { rx = 18.1, ry = 34, rz = 11.8 },
		RightHand = { rx = -32.2, ry = -22.1, rz = 47.5 },
		LeftUpperArm = { rx = 15, rz = -14 },
		LeftLowerArm = { rx = 65 },
		LeftHand = {},
		LeftUpperLeg = { rx = 49, ry = 30.2, rz = -10.3 },
		LeftLowerLeg = { rx = -58.7 },
		LeftFoot = { rx = 9.2, rz = 6.7 },
		RightUpperLeg = { rx = 21.1, ry = 2.9, rz = 21 },
		RightLowerLeg = { rx = -63.1 },
		RightFoot = { rx = 40.6, rz = -19.6 },
	},
	left = { -- solo_l
		LowerTorso = { ry = 14, y = -0.35 },
		UpperTorso = { rx = -6, ry = 33 },
		Head = { rx = 5.1, ry = -32.1, rz = -3.2 },
		RightUpperArm = { rx = 40.2, ry = -54.9, rz = -93.5 },
		RightLowerArm = { rx = 4.9, ry = 35.1, rz = 3.4 },
		RightHand = { rx = -32.7, ry = 22.8, rz = 18.2 },
		LeftUpperArm = { rx = 15, rz = -14 },
		LeftLowerArm = { rx = 65 },
		LeftHand = {},
		LeftUpperLeg = { rx = 50.9, ry = -10, rz = -5.1 },
		LeftLowerLeg = { rx = -39.2 },
		LeftFoot = { rx = -11.8, rz = 3.2 },
		RightUpperLeg = { rx = 6.5, ry = -46, rz = 24.7 },
		RightLowerLeg = { rx = -49.5 },
		RightFoot = { rx = 42.3, rz = -24.5 },
	},
	overhead = { -- solo_o
		LowerTorso = { ry = -12, y = -0.45 },
		UpperTorso = { rx = -4, ry = -10 },
		Head = { rx = 3.7, ry = 22, rz = 1.5 },
		RightUpperArm = { rx = 150.8, ry = -77.5, rz = -62.1 },
		RightLowerArm = { rx = 33.7, ry = 43.6, rz = 27.8 },
		RightHand = { rx = -24.9, ry = -3.4, rz = 45.9 },
		LeftUpperArm = { rx = 15, rz = -14 },
		LeftLowerArm = { rx = 65 },
		LeftHand = {},
		LeftUpperLeg = { rx = 58, ry = 11.3, rz = -12.5 },
		LeftLowerLeg = { rx = -52.6 },
		LeftFoot = { rx = -6, rz = 6.6 },
		RightUpperLeg = { rx = 26.5, ry = -15.6, rz = 35.2 },
		RightLowerLeg = { rx = -79.9 },
		RightFoot = { rx = 39.7, ry = 6.7, rz = -26.4 },
	},
	thrust = { -- solo_t
		LowerTorso = { ry = -22, y = -0.85 },
		UpperTorso = { rx = -18, ry = -12 },
		Head = { rx = 20.7, ry = 36.5, rz = 10.6 },
		RightUpperArm = { rx = 51.8, ry = 124.3, rz = 65.4 },
		RightLowerArm = { rx = 24.4, ry = -13, rz = -5.4 },
		RightHand = { rx = -38.3, ry = 21.2, rz = -41.6 },
		LeftUpperArm = { rx = 15, rz = -14 },
		LeftLowerArm = { rx = 65 },
		LeftHand = {},
		LeftUpperLeg = { rx = 77.8, ry = -30.5, rz = -63 },
		LeftLowerLeg = { rx = -85.8 },
		LeftFoot = { rx = 1.4, rz = 10.9 },
		RightUpperLeg = { rx = 25.9, ry = 7.3, rz = 53.2 },
		RightLowerLeg = { rx = -107.7 },
		RightFoot = { rx = 60.9, ry = 14.9, rz = -32.6 },
	},
} :: { [string]: Poses }

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Problems of a set of poses (`blocks`, or { guard = ... }), sorted; empty = valid.
function HumanSwordPoses.validatePoses(set: { [string]: any }): { string }
	local errors: { string } = {}
	for name, poses in pairs(set) do
		for part, bounds in pairs(HumanSwordPoses.BOUNDS) do
			if type(poses[part]) ~= "table" then
				table.insert(errors, name .. "." .. part .. " is missing")
				continue
			end
			for field, value in pairs(poses[part]) do
				if not table.find(PoseSample.FIELDS, field) then
					table.insert(errors, name .. "." .. part .. " has the unknown field " .. tostring(field))
				elseif not finite(value) or math.abs(value) > (bounds[field] or 0) then
					table.insert(errors, name .. "." .. part .. "." .. field .. " is out of bounds")
				end
			end
		end
		for part in pairs(poses) do
			if not HumanSwordPoses.BOUNDS[part] then
				table.insert(errors, name .. " has the unknown part " .. tostring(part))
			end
		end
	end
	table.sort(errors)
	return errors
end

-- Problems of everything in this module; empty = valid.
function HumanSwordPoses.validate(): { string }
	local errors = HumanSwordPoses.validatePoses(HumanSwordPoses.blocks)
	local found = HumanSwordPoses.validatePoses({ guard = HumanSwordPoses.guard })
	table.move(found, 1, #found, #errors + 1, errors)
	return errors
end

return HumanSwordPoses
