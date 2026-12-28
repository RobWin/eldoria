--!strict
--[[
	MovementPose - pure pose maths for the client-side crouch, dodge roll, shield block and sword guard (presentation only). No requires,
	no Instances, no services: only the CFrame datatype. EldoriaMovementPose measures the body and puts the
	results on the CharacterJointWriter as layers.

	Conventions (R15, joint frames unrotated): the character looks along -Z; a positive X rotation swings a limb
	forward, so a bent knee is negative and a forward torso lean is negative. Keys are the driven part names.

	rig(entries)     entries[key] = { c0, c1 = joint frames in the parent / driven part, height, width, depth }.
	                 Every length comes from these measured frames because body scales vary. nil when a leg or
	                 the pelvis is missing or a bone has no length.
	solveCrouch(rig, w, gait) one frame of the deep crouch for weight w (0..1): two-bone IK from the lowered, upright
	                 pelvis to foot targets on the floor (staggered while standing, the walk cycle of `gait` while
	                 moving). w interpolates the joint rotations; the root drop is computed from the SAME rotations.
	                 stance, stanceWeight: the race's combat legs (RaceGuard.legs) under the crouch, solved by the same IK: the
	                 foot targets and the pelvis height are blended, never two solved poses.
	applyCrouch(crouch, key, below) the solved crouch over the value below. The legs BLEND toward the crouch (the default
	                 idle already bends them; adding the angles made the feet float), the root height blends with
	                 them, the root's rotation and X/Z below (melee twist and lunge) are kept. Upper body: offset * below.
	stepGait, stepRaise advance the walk cycle by the distance travelled / make the crouch shallower during a swing
	                 whose blade would reach the floor.
	roll(rig, t, dir, crouch) one full turn about up x dir around the tucked-ball centre above the pelvis. The centre
	                 is lowered so that the lowest body point (forward kinematics of the part boxes) stays at the
	                 standing sole height. Identity at t = 0 and t = 1.
	applyBlock(w, key, below) the left arm raised in front of the chest, blended over the value below. The target is
	                 relative to the upper torso, so it follows a crouched torso. With a worn shield the race's block
	                 (RaceGuard.blocks) takes its place through shieldBlock, which keeps the disc forward in root space.
	fromRoot(torso, turn) joint value of an arm whose orientation is given in root space (shield arm, sword guard; the
	                 guard poses come from the caller). slide, ease: blends of a fixed duration.
	The feet are exact over an unanimated body and at w = 1 (a melee root pitch or lunge still moves them with the
	pelvis); at partial weight one foot floats a little.
]]

local MovementPose = {}

export type Rig = {
	entries: { [string]: any },
	thigh: number,
	shin: number,
	legs: { Leg }, -- left, right
	unit: number, -- leg length relative to the reference body (1 at scale 1): scales every foot offset
	drop: number, -- root drop of the full crouch
	floorY: number, -- standing sole of the feet, relative to the root part
	centre: number, -- tucked-ball centre above the root joint
	soleY: number, -- lowest point of the standing body, relative to the root part
}
export type Direction = { x: number, z: number }
-- One measured leg; the bones may lean at rest (thighRest, shinRest = rest pitch).
type Leg = {
	side: string,
	sign: number, -- -1 left, 1 right
	hip: { x: number, y: number, z: number }, -- hip joint of the standing body, root space
	ankle: { x: number, z: number }, -- ankle of the standing body, root space
	shiftX: number, -- sideways part of both bones
	thigh: number,
	shin: number,
	thighRest: number,
	shinRest: number,
	sole: number, -- sole below the ankle
	toe: number, -- front edge of the sole ahead of the ankle
}
-- Moving state of one crouched character. x, z: smoothed root-space velocity (studs/s); air: seconds left airborne;
-- raise: studs the crouch is shallower during a swing (raiseFrom -> raiseTo since raiseTime, raiseHold after the swing).
export type Gait = {
	phase: number,
	x: number,
	z: number,
	air: number,
	raise: number,
	raiseFrom: number,
	raiseTo: number,
	raiseTime: number,
	raiseHold: number,
}
-- Running melee swing as MeleeAnimator publishes it on the joint writer. moving: its root pose is left out.
export type Swing = { weaponType: string, moving: boolean }
-- Combat legs of one race: root drop and per foot (left, right) the offset from its standing place (x outward, z
-- backward), turn-out and heel pitch. Studs of the reference leg and radians.
export type StanceFoot = { x: number, z: number, turn: number, heel: number }
export type Stance = { drop: number, feet: { StanceFoot } }
-- One solved frame of the legs: what the layers put over the pose below. legs = full-weight joint targets; weight = legs
-- and root (crouch and stance together), upper = the crouch alone (torso, head, arms).
export type Crouch = { rig: Rig, weight: number, upper: number, drop: number, legs: { [string]: CFrame } }

MovementPose.ROOT = "LowerTorso"
MovementPose.UPPER_ORDER = 50 -- below the melee swing (100)
MovementPose.LOWER_ORDER = 110 -- over the melee swing: legs blend to the crouch, root keeps twist and lunge
MovementPose.BLOCK_ORDER = 150 -- over the melee swing and the crouch, under the roll
MovementPose.FULL_BLOCK_ORDER = 160 -- the Orc's shield block per direction, over the plain one
MovementPose.ROLL_ORDER = 200
MovementPose.DROP_FRACTION = 0.446 -- root drop of the full crouch / leg length: 0.78 studs at scale 1
MovementPose.MAX_DROP = 0.9 -- studs, hard cap for long legs

-- Parent before child. parent = nil: the HumanoidRootPart.
local PARTS: { { key: string, joint: string, parent: string?, optional: boolean, lower: boolean } } = {
	{ key = "LowerTorso", joint = "Root", parent = nil, optional = false, lower = true },
	{ key = "UpperTorso", joint = "Waist", parent = "LowerTorso", optional = true, lower = false },
	{ key = "Head", joint = "Neck", parent = "UpperTorso", optional = true, lower = false },
}
for _, side in ipairs({ "Left", "Right" }) do
	for _, limb in
		ipairs({
			{ "UpperArm", "Shoulder", "UpperTorso", false },
			{ "LowerArm", "Elbow", side .. "UpperArm", false },
			{ "Hand", "Wrist", side .. "LowerArm", false },
			{ "UpperLeg", "Hip", "LowerTorso", true },
			{ "LowerLeg", "Knee", side .. "UpperLeg", true },
			{ "Foot", "Ankle", side .. "LowerLeg", true },
		} :: { any })
	do
		table.insert(PARTS, {
			key = side .. limb[1],
			joint = side .. limb[2],
			parent = limb[3],
			optional = not limb[4],
			lower = limb[4],
		})
	end
end
MovementPose.PARTS = PARTS

local REFERENCE_LEG = 1.748 -- thigh + shin of the classic block body, studs; offsets below are for this leg
-- Foot offsets for walking straight (or standing) and sideways, blended by the sideways part of the direction.
local STRAIGHT = { width = 0.12, turn = math.rad(14) }
local SIDEWAYS = { width = 0.38, turn = math.rad(42), ahead = 0.2 }
local FRONT_FOOT, REAR_FOOT = -0.3, 0.35 -- standing stagger (z): left foot ahead, right foot behind
local HEEL_LIFT, HEEL_FROM, HEEL_TO = math.rad(40), -0.3, 0.7 -- the heel rises while the foot is behind the hip
local HEEL_ASIDE = 0.8 -- ... or far to the side; without it the block shin would dip into the floor
local STRIDE_Z, STRIDE_X = 3.1, 2.4 -- studs per full cycle (two steps) forward/backward and sideways
local STAND_REACH, WALK_REACH = 0.38, 1.07 -- largest foot offset standing and walking
local STANCE = 0.55 -- part of the cycle a foot is planted
local SWING_LIFT = 0.22
local WALK_FROM, WALK_FULL = 0.4, 1 -- studs/s: standing pose below, pure walk cycle above
local SHORT_STRIDE, STRIDE_SPEED = 0.45, 5 -- stride factor at WALK_FULL, speed of the full stride
local VELOCITY_TIME = 0.1
-- Deepest swings: studs less drop that keep the longest weapon of the type off the floor. still: with the root pitch
-- of the swing, moving: without. One value per type, so a combo does not bob. Types not listed clear the floor at full
-- depth (tests/shared/MovementPoseCases.luau).
local SWING_RAISE: { [string]: { still: number, moving: number } } = {
	sword = { still = 0.3, moving = 0.2 },
	swordDirectional = { still = 0.3, moving = 0.2 },
	axe = { still = 0.6, moving = 0 },
}
local RAISE_UP, RAISE_DOWN, RAISE_HOLD = 0.08, 0.25, 0.4 -- seconds; up before the earliest contact (0.10)
local AIR_SPEED, AIR_SLOPE, AIR_HOLD = 4, 1.2, 0.15
local REMOTE_MIN_SPEED = 2
local STANCE_SPEED, STANCE_VERTICAL = 0.6, 1.5 -- studs/s: above these the combat stance gives the legs back
local ROLL_EASE = 1.485 -- 70 % of the turn after 1/1.8 of the duration (the published dash)
local TUCK_IN, TUCK_OUT = 0.2, 0.62

local function pitch(degrees: number): CFrame
	return CFrame.fromEulerAnglesYXZ(math.rad(degrees), 0, 0)
end

-- Joint rotation of a RaceGuard pose: Euler YXZ in degrees, then the twist about the limb's own length.
function MovementPose.limb(pose: any): CFrame
	local turn =
		CFrame.fromEulerAnglesYXZ(math.rad(pose.rx or 0), math.rad(pose.ry or 0), math.rad(pose.rz or 0))
	return if pose.twist then turn * CFrame.fromEulerAnglesYXZ(0, math.rad(pose.twist), 0) else turn
end

local CROUCH_UPPER: { [string]: number } = {
	UpperTorso = -27,
	Head = 20,
	LeftUpperArm = 32, -- against the lean: a hanging arm ends slightly in front of the body
	RightUpperArm = 32,
	LeftLowerArm = 16,
	RightLowerArm = 16,
}
local TUCK: { [string]: CFrame } = {
	UpperTorso = pitch(-32),
	Head = pitch(-28),
	LeftUpperArm = pitch(50),
	RightUpperArm = pitch(50),
	LeftLowerArm = pitch(85),
	RightLowerArm = pitch(85),
	LeftHand = pitch(15), -- small: a long blade in the hand must not swing far
	RightHand = pitch(15),
	LeftUpperLeg = pitch(110),
	RightUpperLeg = pitch(110),
	LeftLowerLeg = pitch(-125),
	RightLowerLeg = pitch(-125),
	LeftFoot = pitch(-15),
	RightFoot = pitch(-15),
}

local function clamp01(value: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(value, 0, 1)
end

local function smooth(value: number): number
	local x = clamp01(value)
	return x * x * (3 - 2 * x)
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

-- Half height of a part's box in its current orientation.
local function boxExtent(frame: CFrame, entry: any): number
	local _, _, _, _, _, _, yx, yy, yz = frame:GetComponents()
	return (math.abs(yx) * entry.width + math.abs(yy) * entry.height + math.abs(yz) * entry.depth) / 2
end

-- Lowest point of the body relative to the root part, for joint offsets pose[key] (missing = identity).
function MovementPose.lowest(entries: { [string]: any }, pose: { [string]: CFrame }): number
	local world: { [string]: CFrame } = {}
	local low = math.huge
	for _, part in ipairs(PARTS) do
		local entry = entries[part.key]
		local base = if part.parent then world[part.parent] else CFrame.identity
		if entry and base then
			local offset = pose[part.key]
			local frame = base * entry.c0
			if offset then
				frame *= offset
			end
			frame *= entry.inverse
			world[part.key] = frame
			low = math.min(low, frame.Y - boxExtent(frame, entry))
		end
	end
	return low
end

-- Bone from joint frame a to joint frame b of one part: sideways part, length and rest pitch in the YZ plane.
local function bone(a: CFrame, b: CFrame): (number, number, number)
	local y, z = b.Y - a.Y, b.Z - a.Z
	return b.X - a.X, math.sqrt(y * y + z * z), math.atan2(-z, -y)
end

local function measureLeg(entries: { [string]: any }, side: string): Leg?
	local root, upper = entries.LowerTorso, entries[side .. "UpperLeg"]
	local lower, foot = entries[side .. "LowerLeg"], entries[side .. "Foot"]
	local thighX, thigh, thighRest = bone(upper.c1, lower.c0)
	local shinX, shin, shinRest = bone(lower.c1, foot.c0)
	local hip = {
		x = root.c0.X - root.c1.X + upper.c0.X,
		y = root.c0.Y - root.c1.Y + upper.c0.Y,
		z = root.c0.Z - root.c1.Z + upper.c0.Z,
	}
	if
		not (finite(hip.x + hip.y + hip.z) and finite(thigh) and finite(shin))
		or thigh < 0.05
		or shin < 0.05
	then
		return nil
	end
	if not finite(foot.c1.Y + foot.c1.Z) then
		return nil
	end
	return {
		side = side,
		sign = if side == "Left" then -1 else 1,
		hip = hip,
		ankle = {
			x = hip.x + thighX + shinX,
			z = hip.z - thigh * math.sin(thighRest) - shin * math.sin(shinRest),
		},
		shiftX = thighX + shinX,
		thigh = thigh,
		shin = shin,
		thighRest = thighRest,
		shinRest = shinRest,
		sole = foot.c1.Y + foot.height / 2,
		toe = foot.c1.Z + foot.depth / 2,
	}
end

function MovementPose.rig(measured: { [string]: any }): Rig?
	local entries: { [string]: any } = {}
	for _, part in ipairs(PARTS) do
		local m = measured[part.key]
		if m then
			if not (finite(m.width) and finite(m.height) and finite(m.depth)) then
				return nil
			end
			entries[part.key] = {
				c0 = m.c0,
				c1 = m.c1,
				inverse = m.c1:Inverse(),
				width = m.width,
				height = m.height,
				depth = m.depth,
			}
		elseif not part.optional then
			return nil
		end
	end
	local left, right = measureLeg(entries, "Left"), measureLeg(entries, "Right")
	if not (left and right) then
		return nil
	end
	local floorY = math.huge
	for _, leg in ipairs({ left, right }) do
		local reach = leg.thigh * math.cos(leg.thighRest) + leg.shin * math.cos(leg.shinRest)
		floorY = math.min(floorY, leg.hip.y - reach - leg.sole)
	end
	local thigh, shin = left.thigh, left.shin
	local root = entries.LowerTorso
	local centre = thigh
	local waist, neck = entries.UpperTorso, entries.Head
	if waist and neck then
		centre = 0.4
			* (
				(root.c1.Position - waist.c0.Position).Magnitude
				+ (waist.c1.Position - neck.c0.Position).Magnitude
			)
	end
	return {
		entries = entries,
		thigh = thigh,
		shin = shin,
		legs = { left, right },
		unit = (thigh + shin) / REFERENCE_LEG,
		drop = math.min(MovementPose.DROP_FRACTION * (thigh + shin), MovementPose.MAX_DROP),
		floorY = floorY,
		centre = centre,
		soleY = MovementPose.lowest(entries, {}),
	}
end

-- ===== crouch =====

-- Hip, knee and ankle rotations that put the flat foot (dx, dz) from its standing place and `lift` above the floor,
-- pitched `heel` over the front edge of the sole, with the pelvis `drop` lower and upright. Knee and foot point `turn`
-- outward. The reach is clamped, so an unreachable target gives a stretched leg, never NaN.
local function solveLeg(
	rig: Rig,
	leg: Leg,
	drop: number,
	dx: number,
	dz: number,
	turn: number,
	lift: number,
	heel: number
): (CFrame, CFrame, CFrame)
	local cos, sin = math.cos(heel), math.sin(heel)
	local turned = CFrame.fromEulerAnglesYXZ(0, -leg.sign * turn, 0)
	local cosTurn, sinTurn = math.cos(turn), -leg.sign * math.sin(turn)
	-- Hip to ankle in the turned frame of the leg.
	local flatX, flatZ = leg.ankle.x + dx - leg.hip.x, leg.ankle.z + dz - leg.hip.z
	local x = flatX * cosTurn - flatZ * sinTurn - leg.shiftX
	local z = flatX * sinTurn + flatZ * cosTurn - leg.toe + leg.toe * cos - leg.sole * sin
	local y = rig.floorY + lift + leg.sole * cos + leg.toe * sin - (leg.hip.y - drop)
	local thigh, shin = leg.thigh, leg.shin
	local roll = math.atan2(x, math.max(-y, 0.05))
	local down = math.sqrt(x * x + y * y)
	local reach =
		math.clamp(math.sqrt(down * down + z * z), math.abs(thigh - shin) + 0.05, (thigh + shin) * 0.9999)
	local line = math.atan2(-z, down)
	local atHip = math.acos(math.clamp((thigh ^ 2 + reach ^ 2 - shin ^ 2) / (2 * thigh * reach), -1, 1))
	local atAnkle = math.acos(math.clamp((shin ^ 2 + reach ^ 2 - thigh ^ 2) / (2 * shin * reach), -1, 1))
	local hip = line + atHip - leg.thighRest
	local shinPitch = line - atAnkle - leg.shinRest
	local side = turned * CFrame.fromEulerAnglesYXZ(0, 0, roll)
	return side * CFrame.fromEulerAnglesYXZ(hip, 0, 0),
		CFrame.fromEulerAnglesYXZ(shinPitch - hip, 0, 0),
		(side * CFrame.fromEulerAnglesYXZ(shinPitch, 0, 0)):Inverse() * turned * CFrame.fromEulerAnglesYXZ(
			-heel,
			0,
			0
		)
end

function MovementPose.newGait(): Gait
	return {
		phase = 0,
		x = 0,
		z = 0,
		air = 0,
		raise = 0,
		raiseFrom = 0,
		raiseTo = 0,
		raiseTime = 0,
		raiseHold = 0,
	}
end

-- Makes the crouch shallower while a deep swing runs: smoothly up at its start, held through the combo, down once.
function MovementPose.stepRaise(gait: Gait, swing: Swing?, dt: number)
	local step = if finite(dt) then math.max(dt, 0) else 0
	local target = gait.raiseTo
	if swing then
		local entry = SWING_RAISE[swing.weaponType]
		target = if not entry then 0 elseif swing.moving then entry.moving else entry.still
		gait.raiseHold = RAISE_HOLD
	else
		gait.raiseHold = math.max(gait.raiseHold - step, 0)
		if gait.raiseHold <= 0 then
			target = 0
		end
	end
	if target ~= gait.raiseTo then
		gait.raiseFrom, gait.raiseTo, gait.raiseTime = gait.raise, target, 0
	end
	gait.raiseTime += step
	local time = if gait.raiseTo > gait.raiseFrom then RAISE_UP else RAISE_DOWN
	gait.raise = gait.raiseFrom + (gait.raiseTo - gait.raiseFrom) * smooth(gait.raiseTime / time)
end

-- Root drop at full weight.
local function depth(rig: Rig, gait: Gait?): number
	return math.max(rig.drop - (if gait then gait.raise else 0), 0)
end

-- Factor for a foot offset (reference studs) so that the ankle stays in reach of a pelvis `drop` lower.
local function dropScale(rig: Rig, drop: number, offset: number): number
	local leg = rig.thigh + rig.shin
	local height = leg - drop
	local radius = math.sqrt(math.max((0.985 * leg) ^ 2 - height * height, 0))
	return math.clamp(radius / math.max(offset * rig.unit, 1e-6), 0, 1)
end

-- The same for all foot offsets of the crouch (offset = the largest one): below 1 only while a swing raises the pelvis.
local function reachScale(rig: Rig, gait: Gait, offset: number): number
	return dropScale(rig, depth(rig, gait), offset)
end

-- Studs per full cycle for a smoothed root-space velocity: shorter sideways (the feet must not cross) and slower.
function MovementPose.stride(rig: Rig, gait: Gait): number
	local x, z = gait.x, gait.z
	local speed = math.sqrt(x * x + z * z)
	if not (speed > 1e-6) then
		return STRIDE_Z * SHORT_STRIDE * rig.unit
	end
	local full = 1 / math.sqrt((x / speed / STRIDE_X) ^ 2 + (z / speed / STRIDE_Z) ^ 2)
	local grow = smooth((speed - WALK_FULL) / (STRIDE_SPEED - WALK_FULL))
	local reach = math.max(reachScale(rig, gait, WALK_REACH), 0.3) -- bounds the step rate
	return full * (SHORT_STRIDE + (1 - SHORT_STRIDE) * grow) * reach * rig.unit
end

-- Seconds a character still counts as airborne: AIR_HOLD while the vertical speed is above what a walkable slope gives, then
-- counting down (bridges the top of a jump).
function MovementPose.stepAir(air: number, vx: number, vy: number, vz: number, dt: number): number
	local speed = math.sqrt(vx * vx + vz * vz)
	return if math.abs(vy) > math.max(AIR_SPEED, AIR_SLOPE * speed) then AIR_HOLD else math.max(air - dt, 0)
end

-- Advances the walk cycle by the distance travelled. vx, vz: root-space velocity, vy: vertical velocity.
-- hold (roll) and airborne (stepAir) freeze the phase. At a standstill the phase restarts at 0.
function MovementPose.stepGait(
	rig: Rig,
	gait: Gait,
	vx: number,
	vy: number,
	vz: number,
	dt: number,
	hold: boolean?
)
	if not (finite(vx) and finite(vy) and finite(vz) and finite(dt)) then
		return
	end
	local step = math.clamp(dt, 0, 0.1)
	local speed = math.sqrt(vx * vx + vz * vz)
	gait.x = MovementPose.approach(gait.x, vx, step, VELOCITY_TIME)
	gait.z = MovementPose.approach(gait.z, vz, step, VELOCITY_TIME)
	gait.air = MovementPose.stepAir(gait.air, vx, vy, vz, step)
	if hold or gait.air > 0 then
		return
	end
	if gait.x * gait.x + gait.z * gait.z <= WALK_FROM ^ 2 then
		gait.phase = 0
		return
	end
	gait.phase = (gait.phase + speed * step / MovementPose.stride(rig, gait)) % 1
end

-- Foot target of one leg: offset from its standing place, turn-out, height and heel pitch.
local function footTarget(rig: Rig, leg: Leg, gait: Gait?): (number, number, number, number, number)
	local x = leg.sign * STRAIGHT.width
	local z = if leg.sign < 0 then FRONT_FOOT else REAR_FOOT
	local near = if gait then reachScale(rig, gait, STAND_REACH) else 1
	x *= near
	z *= near
	local lift, turn = 0, STRAIGHT.turn
	local speed = if gait then math.sqrt(gait.x * gait.x + gait.z * gait.z) else 0
	if gait and speed > WALK_FROM then
		local walk = smooth((speed - WALK_FROM) / (WALK_FULL - WALK_FROM))
		local dirX, dirZ = gait.x / speed, gait.z / speed
		local travel = STANCE * MovementPose.stride(rig, gait) / rig.unit
		local phase = (gait.phase + (if leg.sign < 0 then 0 else 0.5)) % 1
		local along -- 0.5 = ahead (touchdown), -0.5 = behind (lift-off)
		if phase < STANCE then
			along = 0.5 - phase / STANCE -- backward exactly as fast as the body moves forward
		else
			local u = (phase - STANCE) / (1 - STANCE)
			along = smooth(u) - 0.5
			lift = walk * SWING_LIFT * math.sin(math.pi * u) ^ 2
		end
		local sideways = math.abs(dirX)
		local reach = reachScale(rig, gait, WALK_REACH)
		local width = (STRAIGHT.width + (SIDEWAYS.width - STRAIGHT.width) * sideways) * reach
		local ahead = SIDEWAYS.ahead * sideways * reach
		turn += (SIDEWAYS.turn - STRAIGHT.turn) * sideways * walk
		x += (leg.sign * width + dirX * along * travel - x) * walk
		z += (dirZ * along * travel - ahead - z) * walk
	end
	local behind = z * math.cos(turn) - leg.sign * x * math.sin(turn)
	local aside = math.abs(leg.sign * x * math.cos(turn) + z * math.sin(turn))
	local heel = HEEL_LIFT
		* math.clamp((behind + HEEL_ASIDE * aside - HEEL_FROM) / (HEEL_TO - HEEL_FROM), 0, 1)
	return x * rig.unit, z * rig.unit, turn, lift * rig.unit, heel
end

-- ===== combat stance =====

-- True while the combat legs may show: standing still on the ground. The vertical speed catches jumps of remote players,
-- gait.air bridges the top of a jump.
function MovementPose.stanceStill(gait: Gait, vx: number, vy: number, vz: number): boolean
	return gait.air <= 0
		and math.abs(vy) <= STANCE_VERTICAL -- `<=` also rejects NaN
		and vx * vx + vz * vz <= STANCE_SPEED ^ 2
end

-- Moves the shown stance toward another one (new weapon or race), so the feet slide instead of jumping.
function MovementPose.approachStance(
	current: Stance?,
	target: Stance,
	dt: number,
	timeConstant: number
): Stance
	if not current then
		return target
	end
	local feet = {}
	for index, foot in ipairs(target.feet) do
		local from = current.feet[index]
		feet[index] = {
			x = MovementPose.approach(from.x, foot.x, dt, timeConstant),
			z = MovementPose.approach(from.z, foot.z, dt, timeConstant),
			turn = MovementPose.approach(from.turn, foot.turn, dt, timeConstant),
			heel = MovementPose.approach(from.heel, foot.heel, dt, timeConstant),
		}
	end
	return { drop = MovementPose.approach(current.drop, target.drop, dt, timeConstant), feet = feet }
end

-- Root drop of the stance. Never deeper than the crouch of this moment, so the raise of a deep swing holds here too; on
-- long legs neither than the crouch of the reference body (0.18 studs in an axe swing).
local function stanceDrop(rig: Rig, stance: Stance, gait: Gait?): number
	local raise = if gait then gait.raise else 0
	local reference = math.max(MovementPose.DROP_FRACTION * REFERENCE_LEG - raise, 0)
	return math.min(stance.drop * rig.unit, depth(rig, gait), reference)
end

-- Lowest sole point for the leg joints from:Lerp(legs, weight) and an unmoved root. from nil = neutral legs.
local function lowestSole(
	rig: Rig,
	legs: { [string]: CFrame },
	weight: number,
	from: { [string]: CFrame }?
): number
	local low = math.huge
	for _, leg in ipairs(rig.legs) do
		local frame = CFrame.new(leg.hip.x, leg.hip.y, leg.hip.z)
		for _, limb in ipairs({ "UpperLeg", "LowerLeg", "Foot" }) do
			local entry = rig.entries[leg.side .. limb]
			if limb ~= "UpperLeg" then
				frame *= entry.c0
			end
			local start = if from then from[leg.side .. limb] else CFrame.identity
			frame = frame * start:Lerp(legs[leg.side .. limb], weight) * entry.inverse
		end
		local foot = rig.entries[leg.side .. "Foot"]
		low = math.min(low, frame.Y - boxExtent(frame, foot))
	end
	return low
end

-- Solves one frame of the crouch: once per frame in the layer's step, never per joint, because the writer applies the
-- joints in no fixed order. The pelvis is taken upright and without the melee root offset; that offset reaches the
-- body only through `below` of the Root in applyCrouch. gait nil = standing.
-- The heel rises with the weight (a full heel lift on nearly straight legs would push the pelvis up).
-- Partial weight interpolates the joint rotations; the drop comes from exactly those, so the lower foot is on the floor.
-- The stance lies under the crouch: w = both together, mix = the crouch's share of it. Blending the targets keeps both
-- feet on the floor from the full stance to the full crouch, where w stays 1.
function MovementPose.solveCrouch(
	rig: Rig,
	weight: number,
	gait: Gait?,
	stance: Stance?,
	stanceWeight: number?
): Crouch
	local upper = clamp01(weight)
	local below = if stance then clamp01(stanceWeight or 0) else 0
	local w, mix = upper, 1
	if below > 0 then
		w = 1 - (1 - upper) * (1 - below)
		mix = upper / w
	end
	local drop = depth(rig, gait)
	local low = if stance then stanceDrop(rig, stance, gait) else drop
	local legs: { [string]: CFrame } = {}
	for index, leg in ipairs(rig.legs) do
		local x, z, turn, lift, heel = footTarget(rig, leg, gait)
		heel *= w * w
		if stance and mix < 1 then
			local foot = stance.feet[index]
			local near = dropScale(rig, low, math.sqrt(foot.x * foot.x + foot.z * foot.z)) * rig.unit
			local function blend(from: number, to: number): number
				return from + (to - from) * mix
			end
			x, z = blend(leg.sign * foot.x * near, x), blend(foot.z * near, z)
			turn, lift, heel = blend(foot.turn, turn), blend(0, lift), blend(foot.heel * w * w, heel)
		end
		local hip, knee, ankle = solveLeg(rig, leg, low + (drop - low) * mix, x, z, turn, lift, heel)
		legs[leg.side .. "UpperLeg"], legs[leg.side .. "LowerLeg"], legs[leg.side .. "Foot"] =
			hip, knee, ankle
	end
	return {
		rig = rig,
		weight = w,
		upper = upper,
		drop = lowestSole(rig, legs, w) - rig.floorY,
		legs = legs,
	}
end

-- Root height over the height below. An animated pose that lowers the root by b has its legs bent by about that much,
-- so at partial weight the drop is taken from legs blended from such a bend; from straight legs the feet would float.
-- Weight 0 gives the height below, weight 1 -drop, a neutral body -drop at every weight.
local function rootHeight(crouch: Crouch, below: number): number
	local w = crouch.weight
	local rig = crouch.rig
	local bend = math.clamp(-below, 0, rig.drop)
	if w <= 0 or w >= 1 or bend < 1e-3 then
		return (1 - w) * below - crouch.drop
	end
	local bent: { [string]: CFrame } = {}
	for _, leg in ipairs(rig.legs) do
		local hip, knee, ankle = solveLeg(rig, leg, bend, 0, 0, 0, 0, 0)
		bent[leg.side .. "UpperLeg"], bent[leg.side .. "LowerLeg"], bent[leg.side .. "Foot"] =
			hip, knee, ankle
	end
	return (1 - w) * (below + bend) - (lowestSole(rig, crouch.legs, w, bent) - rig.floorY)
end

-- The solved crouch over the value below (the melee pose or the Animator baseline).
function MovementPose.applyCrouch(crouch: Crouch, key: string, below: CFrame): CFrame
	local w = crouch.weight
	local leg = crouch.legs[key]
	if leg then
		return below:Lerp(leg, w)
	end
	if key == MovementPose.ROOT then
		return CFrame.new(0, rootHeight(crouch, below.Y) - below.Y, 0) * below -- rotation, X and Z are kept
	end
	local degrees = CROUCH_UPPER[key]
	return if degrees then pitch(degrees * crouch.upper) * below else below
end

-- The crouch over a neutral body.
function MovementPose.crouchPose(crouch: Crouch): { [string]: CFrame }
	local pose: { [string]: CFrame } = {}
	for _, part in ipairs(PARTS) do
		pose[part.key] = MovementPose.applyCrouch(crouch, part.key, CFrame.identity)
	end
	return pose
end

-- Frame-rate independent smoothing; snaps when close, so a fade-out really ends.
function MovementPose.approach(current: number, target: number, dt: number, timeConstant: number): number
	if not finite(target) then
		return current
	end
	local value = current + (target - current) * (1 - math.exp(-math.max(dt, 0) / timeConstant))
	return if math.abs(target - value) < 0.005 then target else value
end

-- ===== roll =====

function MovementPose.rollDuration(published: number): number
	if not finite(published) then
		return 0.4
	end
	return math.clamp(1.8 * published, 0.4, 0.6)
end

-- Turned angle in radians, 0 .. 2 pi, monotonic.
function MovementPose.rollAngle(t: number): number
	return 2 * math.pi * (1 - (1 - clamp01(t)) ^ ROLL_EASE)
end

function MovementPose.tuckWeight(t: number): number
	return smooth(t / TUCK_IN) * (1 - smooth((t - TUCK_OUT) / (1 - TUCK_OUT)))
end

-- dir: unit { x, z } in ROOT space (forward = { 0, -1 }). crouch: this frame's solved crouch layer below, nil = none.
function MovementPose.roll(
	rig: Rig,
	t: number,
	dir: Direction,
	crouch: Crouch?
): { root: CFrame, weight: number }
	if not (t > 0 and t < 1) then
		return { root = CFrame.identity, weight = 0 }
	end
	local weight = MovementPose.tuckWeight(t)
	-- up x dir = (dir.z, 0, -dir.x): the same formula for every direction. A turn about that horizontal axis is
	-- a yaw onto it, an X rotation and the yaw back.
	local yaw = CFrame.fromEulerAnglesYXZ(0, math.atan2(dir.x, dir.z), 0)
	local turn = yaw * CFrame.fromEulerAnglesYXZ(MovementPose.rollAngle(t), 0, 0) * yaw:Inverse()
	local about = turn * CFrame.new(0, -rig.centre, 0)
	local pose: { [string]: CFrame } = if crouch then MovementPose.crouchPose(crouch) else {}
	-- On wide block legs a tilted shin corner already reaches slightly below the sole while crouching: start and
	-- end at that height, otherwise the root would jump at the ends of the roll.
	local crouchLow = MovementPose.lowest(rig.entries, pose)
	local ground = crouchLow + (rig.soleY - crouchLow) * weight
	for key, tuck in pairs(TUCK) do
		pose[key] = (pose[key] or CFrame.identity):Lerp(tuck, weight)
	end
	pose[MovementPose.ROOT] = CFrame.new(0, rig.centre, 0)
		* about
		* (pose[MovementPose.ROOT] or CFrame.identity)
	local lowering = MovementPose.lowest(rig.entries, pose) - ground
	return { root = CFrame.new(0, rig.centre - lowering, 0) * about, weight = weight }
end

-- The root is driven by the angle only (never faded: a Lerp would take the short way round).
function MovementPose.applyRoll(frame: { root: CFrame, weight: number }, key: string, below: CFrame): CFrame
	if key == MovementPose.ROOT then
		return frame.root * below
	end
	local tuck = TUCK[key]
	return if tuck then below:Lerp(tuck, frame.weight) else below
end

-- ===== shield block =====

-- The forearm lies across the chest (elbow left, hand toward the right hip) with its Z axis, the normal of the worn
-- shield disc (EquipmentVisualDefs.WoodenShield on LeftLowerArm, turned 90 degrees about Y so the disc faces the limb's
-- -Z), pointing along the look direction: the limb keeps its rest facing and only rolls 75 degrees about Z.
local BLOCK_UPPER = CFrame.fromEulerAnglesYXZ(math.rad(55), math.rad(-60), 0)
local BLOCK_FOREARM = CFrame.fromEulerAnglesYXZ(0, 0, math.rad(75))
local BLOCK: { [string]: CFrame } = {
	LeftUpperArm = BLOCK_UPPER,
	LeftLowerArm = BLOCK_UPPER:Inverse() * BLOCK_FOREARM,
	LeftHand = CFrame.identity,
}

local SWORD_ARM: { [string]: boolean } = { RightUpperArm = true, RightLowerArm = true, RightHand = true }

-- The parts the block layer holds: the shield arm and the sword arm.
function MovementPose.isBlockPart(key: string): boolean
	return BLOCK[key] ~= nil or SWORD_ARM[key] == true
end

function MovementPose.isSwordArm(key: string): boolean
	return SWORD_ARM[key] == true
end

-- Shoulder value that gives the upper arm the orientation `turn` in ROOT space, whatever way the race's stance, a crouch
-- or a strafe turns the chest. torso: orientation of the UpperTorso in root space in this frame (Root and Waist composed).
function MovementPose.fromRoot(torso: CFrame, turn: CFrame): CFrame
	return torso.Rotation:Inverse() * turn
end

-- Joint target of a shield block. arm: the race's block (RaceGuard.block) as joint rotations, its upper arm in root space;
-- torso as in fromRoot.
function MovementPose.shieldBlock(arm: { [string]: CFrame }, torso: CFrame, key: string): CFrame
	local turn = arm[key]
	return if key == "LeftUpperArm" then MovementPose.fromRoot(torso, turn) else turn
end

-- shield: the target with a worn shield (shieldBlock), nil = none; share: how far it replaces the plain raised arm.
function MovementPose.applyBlock(
	weight: number,
	key: string,
	below: CFrame,
	shield: CFrame?,
	share: number?
): CFrame
	local target = BLOCK[key]
	if not target then
		return below
	end
	if shield then
		target = target:Lerp(shield, clamp01(share or 1))
	end
	return below:Lerp(target, clamp01(weight))
end

-- below:Lerp(target, weight) that keeps its way round. Lerp takes the shorter one, so near 180 degrees it jumps to the other
-- side when `below` moves. former: the second result of the last frame (axis * angle), nil = start with the shorter way.
function MovementPose.steadyLerp(
	below: CFrame,
	target: CFrame,
	weight: number,
	former: Vector3?
): (CFrame, Vector3?)
	local axis, turn = (below.Rotation:Inverse() * target.Rotation):ToAxisAngle()
	if not (math.abs(turn) > 1e-3) then
		return below:Lerp(target, weight), nil
	end
	local other = if turn > 0 then turn - 2 * math.pi else turn + 2 * math.pi
	local swap = if former
			and weight < 1 -- at full weight both ways end in the target: take the shorter one again
		then (axis * other - former).Magnitude < (axis * turn - former).Magnitude
		else math.abs(other) < math.abs(turn)
	local chosen = if swap then other else turn
	local position = below.Position:Lerp(target.Position, weight)
	return CFrame.new(position) * below.Rotation * CFrame.fromAxisAngle(axis, chosen * weight), axis * chosen
end

-- ===== blends of a fixed duration =====

-- Moves a share (0..1) toward 0 or 1 at a constant rate: the whole way takes `duration` seconds.
function MovementPose.slide(current: number, target: number, dt: number, duration: number): number
	local step = if finite(dt) then math.max(dt, 0) / duration else 0
	return if target > current then math.min(current + step, target) else math.max(current - step, target)
end

-- Smooth start and end for a share that slide moves.
MovementPose.ease = smooth

-- ===== direction =====

-- Remote characters: the horizontal velocity stands in for the move input; slow = no input.
function MovementPose.remoteMove(velocityX: number, velocityZ: number): Direction
	if velocityX * velocityX + velocityZ * velocityZ > REMOTE_MIN_SPEED ^ 2 then
		return { x = velocityX, z = velocityZ }
	end
	return { x = 0, z = 0 }
end

-- World XZ direction -> root space (right = +x, forward = -z).
function MovementPose.toRootSpace(dir: Direction, look: Direction): Direction
	local length = math.sqrt(look.x * look.x + look.z * look.z)
	if not (length > 1e-4) then
		return { x = dir.x, z = dir.z }
	end
	local lx, lz = look.x / length, look.z / length
	return { x = dir.z * lx - dir.x * lz, z = -(dir.x * lx + dir.z * lz) }
end

return MovementPose
