--!strict
-- Pure procedural pose sampler for part-rigged creatures (Goblin v1 joint names). No Instances and no
-- clock: the caller integrates walkPhase and idleTime. Angles are Motor6D.Transform XYZ DEGREES in
-- Roblox axes (+X swings a hanging limb forward); zero is the rest pose. Amplitudes come from the
-- Goblin spec previewPosesDegrees (walk: hip +32/-26, knee -35/-12, shoulder -28/+28, elbow 12/40,
-- wrist -35; attack: shoulder_R 78, wrist_R -70, ...). Presentation only; never read by the server.

export type Angles = { x: number, y: number, z: number }
export type Pose = { [string]: Angles }

local CreaturePose = {}

CreaturePose.Joints = {
	"Root",
	"Neck",
	"Shoulder_L",
	"Shoulder_R",
	"Hip_L",
	"Hip_R",
	"Waist",
	"Elbow_L",
	"Elbow_R",
	"Knee_L",
	"Knee_R",
	"Wrist_R",
	"Forearm_L",
}

CreaturePose.AttackPeak = 0.4

-- Walk amplitudes (symmetric magnitudes derived from the spec's asymmetric keyframe).
local HIP = 29
local KNEE_BASE = 12
local KNEE_EXTRA = 23
local SHOULDER = 28
local ELBOW_L_BASE = 12
local ELBOW_L_EXTRA = 8
local ELBOW_R_BASE = 40
local ELBOW_R_SWING = 5
local WRIST_R = -35

-- Attack keyframe (spec previewPosesDegrees.attack), blended over the walk/idle pose.
local ATTACK = {
	Neck = -10,
	Shoulder_R = 78,
	Elbow_R = 8,
	Wrist_R = -70,
	Shoulder_L = 35,
	Elbow_L = 55,
	Hip_L = 28,
	Knee_L = -28,
	Hip_R = -22,
	Knee_R = -14,
}

local function smooth(s: number): number
	return s * s * (3 - 2 * s)
end

local function attackEnvelope(attackPhase: number): number
	if attackPhase ~= attackPhase or attackPhase <= 0 or attackPhase >= 1 then
		return 0
	end
	local peak = CreaturePose.AttackPeak
	if attackPhase <= peak then
		return smooth(attackPhase / peak)
	end
	return smooth((1 - attackPhase) / (1 - peak))
end

local function slot(out: Pose, name: string, x: number): ()
	local entry = out[name]
	if not entry then
		entry = { x = 0, y = 0, z = 0 }
		out[name] = entry
	end
	entry.x = x
	entry.y = 0
	entry.z = 0
end

-- Fills `out` (joint name -> degrees) and returns the root body-bob offset in studs.
function CreaturePose.Sample(
	walkPhase: number,
	moveBlend: number,
	attackPhase: number,
	idleTime: number,
	out: Pose
): number
	local mb = math.clamp(moveBlend, 0, 1)
	local idle = 1 - mb

	local pL = walkPhase
	local pR = walkPhase + math.pi
	local sinL, sinR = math.sin(pL), math.sin(pR)
	local cosL, cosR = math.cos(pL), math.cos(pR)

	-- Idle breathing (small, within 3 degrees).
	local breathe = math.sin(idleTime * 2)
	local sway = math.sin(idleTime * 1.3 + 1)

	local hipL = HIP * sinL * mb
	local hipR = HIP * sinR * mb
	local kneeL = -(KNEE_BASE + KNEE_EXTRA * math.max(0, cosL)) * mb
	local kneeR = -(KNEE_BASE + KNEE_EXTRA * math.max(0, cosR)) * mb
	-- Arms swing opposite to the leg on the same side.
	local shoulderL = -SHOULDER * sinL * mb + 1.2 * breathe * idle
	local shoulderR = -SHOULDER * sinR * mb + 1.2 * breathe * idle
	local elbowL = (ELBOW_L_BASE + ELBOW_L_EXTRA * math.max(0, -sinL)) * mb
		+ 1.5 * (breathe * 0.5 + 0.5) * idle
	local elbowR = (ELBOW_R_BASE + ELBOW_R_SWING * sinR) * mb + 1.5 * (breathe * 0.5 + 0.5) * idle
	local wristR = WRIST_R * mb
	local neck = 1.0 * sway * idle
	local waist = 1.5 * breathe * idle

	local e = attackEnvelope(attackPhase)
	if e > 0 then
		hipL += (ATTACK.Hip_L - hipL) * e
		hipR += (ATTACK.Hip_R - hipR) * e
		kneeL += (ATTACK.Knee_L - kneeL) * e
		kneeR += (ATTACK.Knee_R - kneeR) * e
		shoulderL += (ATTACK.Shoulder_L - shoulderL) * e
		shoulderR += (ATTACK.Shoulder_R - shoulderR) * e
		elbowL += (ATTACK.Elbow_L - elbowL) * e
		elbowR += (ATTACK.Elbow_R - elbowR) * e
		wristR += (ATTACK.Wrist_R - wristR) * e
		neck += (ATTACK.Neck - neck) * e
	end

	slot(out, "Root", 0)
	slot(out, "Neck", neck)
	slot(out, "Shoulder_L", shoulderL)
	slot(out, "Shoulder_R", shoulderR)
	slot(out, "Hip_L", hipL)
	slot(out, "Hip_R", hipR)
	slot(out, "Waist", waist)
	slot(out, "Elbow_L", elbowL)
	slot(out, "Elbow_R", elbowR)
	slot(out, "Knee_L", kneeL)
	slot(out, "Knee_R", kneeR)
	slot(out, "Wrist_R", wristR)
	slot(out, "Forearm_L", 0)

	return 0.06 * math.sin(2 * walkPhase) * mb + 0.02 * breathe * idle
end

return CreaturePose
