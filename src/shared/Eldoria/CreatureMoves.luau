--!strict
--[[
	CreatureMoves - what the single moves of an enemy look like (model attribute AttackMove, set by Mobs with every
	wind-up). Pure: no Instances and no clock; the caller passes elapsed = server time - AttackStamp. Presentation only.

	Every move has three key frames on the time line of CreatureCue: `draw` at 60 % of the wind-up, `hit` at its END (the
	moment the server decides about the damage), `follow` at + Strike; then + Recover back to rest.
	  Parts  biped rigs (CreaturePose.Joints): joint angles in degrees, laid over the walk and idle pose
	  Body   rigs with one Root joint: added to the CreatureCue offset (studs, degrees), and the weapon arm
	A missing or unknown move gives false or zero: the swing of CreaturePose and CreatureCue as it is.
	There is no "feint" here: the server shows a feint as a strike, or everybody could tell.
]]

local CreatureCue = require(script.Parent.CreatureCue)

type Angles = { x: number, y: number, z: number }
type Pose = { [string]: Angles }
type Cue = CreatureCue.Cue
type Joint = { draw: Angles, hit: Angles, follow: Angles }
type Arm = { reach: number, draw: number, hit: number, follow: number }
type Look = { joints: { [string]: Joint }, draw: Cue, hit: Cue, follow: Cue, arm: Arm }

local CreatureMoves = {}

CreatureMoves.RestartSeconds = 0.12 -- a new blow takes over from the end of the last one within this time

local function at(x: number, y: number?, z: number?): Angles
	return { x = x, y = y or 0, z = z or 0 }
end

local function joint(draw: Angles, hit: Angles, follow: Angles): Joint
	return { draw = draw, hit = hit, follow = follow }
end

local function body(y: number, z: number, rx: number, ry: number): Cue
	return { x = 0, y = y, z = z, rx = rx, ry = ry, rz = 0 }
end

-- Limbs: +x swings forward, Shoulder_R +z lifts it to the side. Waist and body: -x leans forward, -y turns right.
-- arm: reach = factor on how far the weapon arm draws back; draw, hit, follow = turn to the side (- = right).
local LOOKS: { [string]: Look } = {
	-- The ordinary cut from above.
	strike = {
		joints = {
			Waist = joint(at(6, -10), at(-10, 4), at(-14, 8)),
			Neck = joint(at(4), at(-8), at(-10)),
			Shoulder_R = joint(at(135), at(75), at(45)),
			Elbow_R = joint(at(35), at(8), at(8)),
			Wrist_R = joint(at(-20), at(-70), at(-60)),
			Shoulder_L = joint(at(30), at(-10), at(-20)),
			Elbow_L = joint(at(55), at(35), at(30)),
			Hip_L = joint(at(12), at(28), at(28)),
			Knee_L = joint(at(-14), at(-28), at(-28)),
			Hip_R = joint(at(-8), at(-22), at(-22)),
			Knee_R = joint(at(-10), at(-14), at(-14)),
		},
		draw = body(0, 0, 0, 0),
		hit = body(0, 0, 0, 0),
		follow = body(0, 0, 0, 0),
		arm = { reach = 1, draw = 0, hit = 0, follow = 0 },
	},
	-- A stab from the hip: elbow back, then straight ahead.
	quick = {
		joints = {
			Waist = joint(at(0, -24), at(-6, 18), at(-6, 14)),
			Neck = joint(at(0, 16), at(-4, -12), at(-4, -8)),
			Shoulder_R = joint(at(-40), at(86), at(70)),
			Elbow_R = joint(at(95), at(4), at(25)),
			Wrist_R = joint(at(-55), at(-88), at(-90)),
			Shoulder_L = joint(at(35), at(-25), at(-15)),
			Elbow_L = joint(at(70), at(50), at(40)),
			Hip_L = joint(at(10), at(34), at(24)),
			Knee_L = joint(at(-16), at(-30), at(-24)),
			Hip_R = joint(at(-10), at(-28), at(-18)),
			Knee_R = joint(at(-18), at(-6), at(-10)),
		},
		draw = body(-0.1, 0.25, -4, -22),
		hit = body(0, -0.5, -4, 18),
		follow = body(0, 0, 2, 12),
		arm = { reach = 0.4, draw = 0, hit = 0, follow = 0 },
	},
	-- Both arms high overhead, leaning back, then down with the whole body.
	heavy = {
		joints = {
			Waist = joint(at(20), at(-24), at(-34)),
			Neck = joint(at(12), at(-6), at(-4)),
			Shoulder_R = joint(at(170), at(70), at(30)),
			Elbow_R = joint(at(45), at(4), at(4)),
			Wrist_R = joint(at(0), at(-60), at(-45)),
			Shoulder_L = joint(at(165), at(70), at(30)),
			Elbow_L = joint(at(45), at(10), at(10)),
			Hip_L = joint(at(4), at(38), at(40)),
			Knee_L = joint(at(-6), at(-44), at(-50)),
			Hip_R = joint(at(-6), at(-26), at(-26)),
			Knee_R = joint(at(-6), at(-22), at(-26)),
		},
		draw = body(0.35, 0.3, 14, 0),
		hit = body(-0.1, -0.4, -12, 0),
		follow = body(-0.3, -0.3, -16, 0),
		arm = { reach = 1.2, draw = 0, hit = 0, follow = 0 },
	},
	-- A wide level swing from the right to the left; at the hit the weapon is in front.
	sweep = {
		joints = {
			Waist = joint(at(-4, -45), at(-8), at(-8, 48)),
			Neck = joint(at(0, 35), at(0), at(0, -30)),
			Shoulder_R = joint(at(80, 0, 78), at(82, 0, 8), at(78, 0, -34)),
			Elbow_R = joint(at(20), at(6), at(20)),
			Wrist_R = joint(at(-80), at(-85), at(-85)),
			Shoulder_L = joint(at(45, 0, 30), at(-10, 0, -35), at(-30, 0, -45)),
			Elbow_L = joint(at(60), at(35), at(25)),
			Hip_L = joint(at(20), at(18), at(-4)),
			Knee_L = joint(at(-26), at(-26), at(-18)),
			Hip_R = joint(at(-12), at(-8), at(16)),
			Knee_R = joint(at(-26), at(-26), at(-22)),
		},
		draw = body(-0.25, 0.1, -10, -40),
		hit = body(-0.2, -0.2, -8, 0),
		follow = body(-0.1, 0, 4, 42),
		arm = { reach = 0.55, draw = -70, hit = 0, follow = 50 },
	},
	-- Head down and both arms in front: it runs somebody over.
	charge = {
		joints = {
			Waist = joint(at(-34), at(-26), at(-14)),
			Neck = joint(at(24), at(14), at(4)),
			Shoulder_R = joint(at(-45), at(100), at(80)),
			Elbow_R = joint(at(30), at(6), at(15)),
			Wrist_R = joint(at(-35), at(-80), at(-75)),
			Shoulder_L = joint(at(-45), at(100), at(70)),
			Elbow_L = joint(at(30), at(10), at(25)),
			Hip_L = joint(at(45), at(-20), at(-10)),
			Knee_L = joint(at(-60), at(-12), at(-15)),
			Hip_R = joint(at(-30), at(45), at(35)),
			Knee_R = joint(at(-20), at(-45), at(-40)),
		},
		draw = body(-0.35, 0.2, -26, 0),
		hit = body(-0.1, -1, -24, 0),
		follow = body(0, -0.6, -4, 0),
		arm = { reach = 0.7, draw = -25, hit = 0, follow = 0 },
	},
}

CreatureMoves.Looks = LOOKS

local function smoothstep(t: number): number
	return t * t * (3 - 2 * t)
end

-- How much of each key frame counts at this time; the rest up to 1 is the pose at rest.
function CreatureMoves.Weights(elapsed: any, windup: any): (number, number, number)
	if type(elapsed) ~= "number" or not (elapsed > 0 and elapsed < CreatureCue.Duration(windup)) then
		return 0, 0, 0
	end
	local w = CreatureCue.ResolveWindup(windup)
	local drawn = w * CreatureCue.DrawFraction
	if elapsed < drawn then
		return smoothstep(elapsed / drawn), 0, 0
	elseif elapsed < w then
		local t = (elapsed - drawn) / (w - drawn)
		return 1 - t * t, t * t, 0
	elseif elapsed < w + CreatureCue.Strike then
		local left = 1 - (elapsed - w) / CreatureCue.Strike
		return 0, left * left, 1 - left * left
	end
	local t = math.min((elapsed - w - CreatureCue.Strike) / CreatureCue.Recover, 1)
	return 0, 0, 1 - smoothstep(t)
end

local function lookOf(move: any): Look?
	return if type(move) == "string" then LOOKS[move] else nil
end

-- Whether a Parts biped has a pose of its own for this move.
function CreatureMoves.Has(move: any): boolean
	return lookOf(move) ~= nil
end

-- Lays the move over the walk and idle pose in `pose` (CreaturePose.Sample without an attack).
function CreatureMoves.ApplyPose(move: any, elapsed: any, windup: any, pose: Pose)
	local look = lookOf(move)
	if not look then
		return
	end
	local d, h, f = CreatureMoves.Weights(elapsed, windup)
	local rest = 1 - d - h - f
	for name, frames in pairs(look.joints) do
		local angles = pose[name]
		if angles then
			local a, b, c = frames.draw, frames.hit, frames.follow
			angles.x = angles.x * rest + a.x * d + b.x * h + c.x * f
			angles.y = angles.y * rest + a.y * d + b.y * h + c.y * f
			angles.z = angles.z * rest + a.z * d + b.z * h + c.z * f
		end
	end
end

-- Adds the move to a sampled CreatureCue.
function CreatureMoves.AdjustCue(move: any, elapsed: any, windup: any, cue: Cue)
	local look = lookOf(move)
	if not look then
		return
	end
	local d, h, f = CreatureMoves.Weights(elapsed, windup)
	local a, b, c = look.draw, look.hit, look.follow
	cue.x += a.x * d + b.x * h + c.x * f
	cue.y += a.y * d + b.y * h + c.y * f
	cue.z += a.z * d + b.z * h + c.z * f
	cue.rx += a.rx * d + b.rx * h + c.rx * f
	cue.ry += a.ry * d + b.ry * h + c.ry * f
	cue.rz += a.rz * d + b.rz * h + c.rz * f
end

-- Changes the angles of CreatureCue.SampleArm; the third one turns the raised arm to the side. At the hit the weapon is
-- where SampleArm has it, whatever the move.
function CreatureMoves.AdjustArm(
	move: any,
	elapsed: any,
	windup: any,
	shoulder: number,
	wrist: number
): (number, number, number)
	local look = lookOf(move)
	if not look then
		return shoulder, wrist, 0
	end
	local d, h, f = CreatureMoves.Weights(elapsed, windup)
	local arm = look.arm
	local reach = 1 + (arm.reach - 1) * d
	return shoulder * reach, wrist * reach, arm.draw * d + arm.hit * h + arm.follow * f
end

-- ===== a blow that begins while the last one still swings out =====

-- Share of the new blow, `seconds` after the client saw it begin.
function CreatureMoves.RestartWeight(seconds: number): number
	return smoothstep(math.clamp(seconds / CreatureMoves.RestartSeconds, 0, 1))
end

-- Moves every number of `out` back towards `from`: weight 0 = from, 1 = out as it is.
function CreatureMoves.Mix(out: { [string]: number }, from: { [string]: number }, weight: number)
	for key, value in pairs(out) do
		local old = from[key] or 0
		out[key] = old + (value - old) * weight
	end
end

function CreatureMoves.MixPose(out: Pose, from: Pose, weight: number)
	for name, angles in pairs(out) do
		local old = from[name]
		if old then
			angles.x = old.x + (angles.x - old.x) * weight
			angles.y = old.y + (angles.y - old.y) * weight
			angles.z = old.z + (angles.z - old.z) * weight
		end
	end
end

function CreatureMoves.CopyPose(from: Pose, out: Pose)
	for name, angles in pairs(from) do
		local entry = out[name]
		if entry then
			entry.x, entry.y, entry.z = angles.x, angles.y, angles.z
		else
			out[name] = { x = angles.x, y = angles.y, z = angles.z }
		end
	end
end

return CreatureMoves
