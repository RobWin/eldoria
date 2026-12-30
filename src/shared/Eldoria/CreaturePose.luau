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

-- Quadruped joint list (RigKind "Quad"). Front is Roblox -Z, _L/Left is -X (FL = front/left).
CreaturePose.QuadJoints = {
	"Root",
	"Neck",
	"Tail1",
	"Tail2",
	"Shoulder_FL",
	"Shoulder_FR",
	"Hip_BL",
	"Hip_BR",
	"Knee_FL",
	"Knee_FR",
	"Knee_BL",
	"Knee_BR",
	"Jaw", -- wolf only; rigs without the motor ignore it
}

-- Joint lists per RigKind. A missing or unknown kind means Biped (the original Goblin template).
CreaturePose.Rigs = { Biped = CreaturePose.Joints, Quad = CreaturePose.QuadJoints }
CreaturePose.QuadAttackPeak = 0.5

local BIPED_ATTACK_MIN = 0.45
local BIPED_ATTACK_AFTER_WINDUP = 0.42
local QUAD_ATTACK_MIN = 0.5
local QUAD_ATTACK_AFTER_WINDUP = 0.35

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

-- Quad amplitudes (degrees). Shoulders and hips stay <= 34.
local Q_SHOULDER = 28
local Q_HIP = 30
local Q_KNEE = 38
local Q_NECK_NOD = 5
local Q_TAIL1 = 14
local Q_TAIL2 = 10
local Q_TAIL_LAG = 0.9
local Q_BOB = 0.05
local Q_ATTACK_SHOULDER = 34
local Q_ATTACK_HIP = -12
local Q_ATTACK_KNEE_FRONT = -10
local Q_ATTACK_NECK = -22
local Q_ATTACK_BOB = -0.04
local PHASE_LIMIT = 1e7

local function finite(v: any, fallback: number): number
	if type(v) ~= "number" or v ~= v then
		return fallback
	end
	return math.clamp(v, -PHASE_LIMIT, PHASE_LIMIT)
end

local function slotXYZ(out: Pose, name: string, x: number, y: number, z: number): ()
	local entry = out[name]
	if not entry then
		entry = { x = 0, y = 0, z = 0 }
		out[name] = entry
	end
	entry.x = x
	entry.y = y
	entry.z = z
end

local function quadEnvelope(attackPhase: number): number
	if attackPhase <= 0 or attackPhase >= 1 then
		return 0
	end
	local peak = CreaturePose.QuadAttackPeak
	if attackPhase <= peak then
		return smooth(attackPhase / peak)
	end
	return smooth((1 - attackPhase) / (1 - peak))
end

function CreaturePose.JointsFor(kind: any): { string }
	if type(kind) == "string" and kind == "Quad" then
		return CreaturePose.QuadJoints
	end
	return CreaturePose.Joints
end

-- Quadruped gait: diagonal pairs (FL with BR, FR with BL), half a cycle apart. Fills exactly the 13
-- QuadJoints and returns the root body-bob offset in studs. All inputs are sanitised.
function CreaturePose.SampleQuad(
	walkPhase: number,
	moveBlend: number,
	attackPhase: number,
	idleTime: number,
	out: Pose
): number
	local mb = math.clamp(finite(moveBlend, 0), 0, 1)
	local idle = 1 - mb
	local p = math.fmod(finite(walkPhase, 0), 2 * math.pi)
	local t = math.fmod(finite(idleTime, 0), 1000 * math.pi)
	local ap = finite(attackPhase, 0)

	local pA = p -- FL and BR
	local pB = p + math.pi -- FR and BL
	local breathe = math.sin(t * 2)
	local sway = math.sin(t * 1.3 + 1)

	local shFL = Q_SHOULDER * math.sin(pA) * mb + 1.2 * breathe * idle
	local shFR = Q_SHOULDER * math.sin(pB) * mb + 1.2 * breathe * idle
	local hipBL = Q_HIP * math.sin(pB) * mb
	local hipBR = Q_HIP * math.sin(pA) * mb
	local kneeFL = -Q_KNEE * math.max(0, math.cos(pA)) * mb
	local kneeFR = -Q_KNEE * math.max(0, math.cos(pB)) * mb
	local kneeBL = -Q_KNEE * math.max(0, math.cos(pB)) * mb
	local kneeBR = -Q_KNEE * math.max(0, math.cos(pA)) * mb
	local neck = Q_NECK_NOD * math.sin(2 * p + 0.6) * mb + 1.0 * sway * idle
	local tailPhase = t * 1.6
	local tail1 = Q_TAIL1 * (math.sin(p) * mb + math.sin(tailPhase) * idle)
	local tail2 = Q_TAIL2 * (math.sin(p - Q_TAIL_LAG) * mb + math.sin(tailPhase - Q_TAIL_LAG) * idle)
	local bob = Q_BOB * math.sin(2 * p) * mb + 0.02 * breathe * idle

	local e = quadEnvelope(ap)
	if e > 0 then
		shFL += (Q_ATTACK_SHOULDER - shFL) * e
		shFR += (Q_ATTACK_SHOULDER - shFR) * e
		hipBL += (Q_ATTACK_HIP - hipBL) * e
		hipBR += (Q_ATTACK_HIP - hipBR) * e
		kneeFL += (Q_ATTACK_KNEE_FRONT - kneeFL) * e
		kneeFR += (Q_ATTACK_KNEE_FRONT - kneeFR) * e
		neck += (Q_ATTACK_NECK - neck) * e
		bob += (Q_ATTACK_BOB - bob) * e
	end

	slotXYZ(out, "Root", 0, 0, 0)
	slotXYZ(out, "Neck", neck, 0, 0)
	slotXYZ(out, "Tail1", 0, tail1, 0)
	slotXYZ(out, "Tail2", 0, tail2, 0)
	slotXYZ(out, "Shoulder_FL", shFL, 0, 0)
	slotXYZ(out, "Shoulder_FR", shFR, 0, 0)
	slotXYZ(out, "Hip_BL", hipBL, 0, 0)
	slotXYZ(out, "Hip_BR", hipBR, 0, 0)
	slotXYZ(out, "Knee_FL", kneeFL, 0, 0)
	slotXYZ(out, "Knee_FR", kneeFR, 0, 0)
	slotXYZ(out, "Knee_BL", kneeBL, 0, 0)
	slotXYZ(out, "Knee_BR", kneeBR, 0, 0)
	slotXYZ(out, "Jaw", 0, 0, 0)
	return bob
end

-- Dispatch by RigKind; nil or unknown kind -> Biped.
function CreaturePose.SampleKind(
	kind: any,
	walkPhase: number,
	moveBlend: number,
	attackPhase: number,
	idleTime: number,
	out: Pose
): number
	if type(kind) == "string" and kind == "Quad" then
		return CreaturePose.SampleQuad(walkPhase, moveBlend, attackPhase, idleTime, out)
	end
	return CreaturePose.Sample(walkPhase, moveBlend, attackPhase, idleTime, out)
end

-- Swing length in seconds: max(kind minimum, windup + kind tail). Bad windups count as 0.
function CreaturePose.AttackDuration(kind: any, windup: any): number
	local w = 0
	if type(windup) == "number" and windup == windup and windup > 0 then
		w = math.min(windup, 60)
	end
	if type(kind) == "string" and kind == "Quad" then
		return math.max(QUAD_ATTACK_MIN, w + QUAD_ATTACK_AFTER_WINDUP)
	end
	return math.max(BIPED_ATTACK_MIN, w + BIPED_ATTACK_AFTER_WINDUP)
end

return CreaturePose
