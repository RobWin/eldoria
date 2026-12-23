--!strict
--[[
	MovementPose - pure pose maths for the client-side crouch, dodge roll and shield block (presentation only). No requires,
	no Instances, no services: only the CFrame datatype. EldoriaMovementPose measures the body and puts the
	results on the CharacterJointWriter as layers.

	Conventions (R15, joint frames unrotated): the character looks along -Z; a positive X rotation swings a limb
	forward, so a bent knee is negative and a forward torso lean is negative. Keys are the driven part names.

	rig(entries)     entries[key] = { c0, c1 = joint frames in the parent / driven part, height, width, depth }.
	                 Every length comes from these measured frames because body scales vary. nil when a leg or
	                 the pelvis is missing.
	crouch(rig, w)   the pose over a neutral body for weight w (0..1). Leg angles are linear in w, hip + knee +
	                 ankle = 0 (flat feet), root drop computed from the SAME angles: feet stay on the ground at
	                 every w. At w = 1 the foot is exactly below the hip, in between within about 0.03 studs.
	applyCrouch      the same pose over the value below. The legs BLEND toward the full crouch (the default idle
	                 already bends them; adding the angles made the feet float), the root height blends with them,
	                 the root's rotation and X/Z below (melee twist and lunge) are kept. Upper body: offset * below.
	roll(rig, t, dir, w) one full turn about up x dir around the tucked-ball centre above the pelvis. The centre
	                 is lowered so that the lowest body point (forward kinematics of the part boxes) stays at the
	                 standing sole height. Identity at t = 0 and t = 1.
	applyBlock(w, key, below) the left arm holding the shield in front of the chest, blended over the value below. The
	                 target is relative to the upper torso, so it follows a crouched torso.
	Legs are exact over an unanimated body and at w = 1 (a melee root pitch still tilts them a little); at partial weight an animated pose below leaves a small error.
]]

local MovementPose = {}

export type Rig = {
	entries: { [string]: any },
	thigh: number,
	shin: number,
	pelvis: number,
	hipAngle: number, -- full-crouch hip pitch, radians
	shinPitch: number, -- full-crouch shin (= ankle) pitch, radians
	crouchLegs: { [string]: CFrame }, -- full-crouch hip, knee and ankle targets
	centre: number, -- tucked-ball centre above the root joint
	soleY: number, -- lowest point of the standing body, relative to the root part
}
export type Direction = { x: number, z: number }

MovementPose.ROOT = "LowerTorso"
MovementPose.UPPER_ORDER = 50 -- below the melee swing (100)
MovementPose.LOWER_ORDER = 110 -- over the melee swing: legs blend to the crouch, root keeps twist and lunge
MovementPose.BLOCK_ORDER = 150 -- over the melee swing and the crouch, under the roll
MovementPose.ROLL_ORDER = 200
MovementPose.MAX_DROP = 0.65 -- studs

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

local MAX_HIP = math.rad(55)
local STILL_SPEED, WALK_SPEED, WALK_WEIGHT = 1, 6, 0.55
local REMOTE_MIN_SPEED = 2
local ROLL_EASE = 1.485 -- 70 % of the turn after 1/1.8 of the duration (the published dash)
local TUCK_IN, TUCK_OUT = 0.2, 0.62

local function pitch(degrees: number): CFrame
	return CFrame.fromEulerAnglesYXZ(math.rad(degrees), 0, 0)
end

local CROUCH_UPPER: { [string]: number } = {
	UpperTorso = -18,
	Head = 14,
	LeftUpperArm = 14,
	RightUpperArm = 14,
	LeftLowerArm = 24,
	RightLowerArm = 24,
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

local function distance(a: CFrame, b: CFrame): number
	return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2)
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
			local _, y, _, _, _, _, yx, yy, yz = frame:GetComponents()
			local extent = math.abs(yx) * entry.width
				+ math.abs(yy) * entry.height
				+ math.abs(yz) * entry.depth
			low = math.min(low, y - extent / 2)
		end
	end
	return low
end

-- Knee pitch below the horizontal balance (foot under the hip) and the drop, both from the hip pitch.
local function legs(thigh: number, shin: number, hip: number): (number, number)
	local shinPitch = math.asin(math.clamp(thigh * math.sin(hip) / shin, 0, 0.95))
	return shinPitch, thigh * (1 - math.cos(hip)) + shin * (1 - math.cos(shinPitch))
end

-- Hip, knee and ankle rotations with pitch sum 0 (flat feet).
local function legPose(hip: number, shinPitch: number): { [string]: CFrame }
	local pose: { [string]: CFrame } = {}
	for _, side in ipairs({ "Left", "Right" }) do
		pose[side .. "UpperLeg"] = CFrame.fromEulerAnglesYXZ(hip, 0, 0)
		pose[side .. "LowerLeg"] = CFrame.fromEulerAnglesYXZ(-(hip + shinPitch), 0, 0)
		pose[side .. "Foot"] = CFrame.fromEulerAnglesYXZ(shinPitch, 0, 0)
	end
	return pose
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
	local root, hip = entries.LowerTorso, entries.LeftUpperLeg
	local knee, ankle = entries.LeftLowerLeg, entries.LeftFoot
	local thigh = distance(hip.c1, knee.c0)
	local shin = distance(knee.c1, ankle.c0)
	if not (finite(thigh) and finite(shin)) or thigh < 0.05 or shin < 0.05 then
		return nil
	end
	-- Largest hip pitch whose drop stays within MAX_DROP (the drop grows with the pitch).
	local hipAngle = MAX_HIP
	if select(2, legs(thigh, shin, hipAngle)) > MovementPose.MAX_DROP then
		local lower, upper = 0, MAX_HIP
		for _ = 1, 24 do
			local middle = (lower + upper) / 2
			if select(2, legs(thigh, shin, middle)) > MovementPose.MAX_DROP then
				upper = middle
			else
				lower = middle
			end
		end
		hipAngle = lower
	end
	local shinPitch = legs(thigh, shin, hipAngle)
	local centre = thigh
	local waist, neck = entries.UpperTorso, entries.Head
	if waist and neck then
		centre = 0.4 * (distance(root.c1, waist.c0) + distance(waist.c1, neck.c0))
	end
	return {
		entries = entries,
		thigh = thigh,
		shin = shin,
		pelvis = math.abs(root.c1.Y - hip.c0.Y),
		hipAngle = hipAngle,
		shinPitch = shinPitch,
		crouchLegs = legPose(hipAngle, shinPitch),
		centre = centre,
		soleY = MovementPose.lowest(entries, {}),
	}
end

-- ===== crouch =====

-- Hip, knee and ankle pitch (radians, sum 0, linear in the weight like a Lerp from the neutral leg) and the root
-- drop (studs) of exactly these angles.
function MovementPose.crouchAngles(rig: Rig, weight: number): (number, number, number, number)
	local w = clamp01(weight)
	local hip, shinPitch = rig.hipAngle * w, rig.shinPitch * w
	local drop = rig.thigh * (1 - math.cos(hip)) + rig.shin * (1 - math.cos(shinPitch))
	return hip, -(hip + shinPitch), shinPitch, drop
end

function MovementPose.crouch(rig: Rig, weight: number): { [string]: CFrame }
	local w = clamp01(weight)
	local hip, _, shinPitch, drop = MovementPose.crouchAngles(rig, w)
	local pose = legPose(hip, shinPitch)
	pose[MovementPose.ROOT] = CFrame.new(0, -drop, 0)
	for key, degrees in pairs(CROUCH_UPPER) do
		pose[key] = pitch(degrees * w)
	end
	return pose
end

-- Over the value below (the melee pose or the Animator baseline); equals crouch(rig, weight) over a neutral body.
function MovementPose.applyCrouch(rig: Rig, weight: number, key: string, below: CFrame): CFrame
	local w = clamp01(weight)
	local leg = rig.crouchLegs[key]
	if leg then
		return below:Lerp(leg, w)
	end
	if key == MovementPose.ROOT then
		local _, _, _, drop = MovementPose.crouchAngles(rig, w)
		return CFrame.new(0, -w * below.Y - drop, 0) * below -- height (1 - w) * below.Y - drop, the rest kept
	end
	local degrees = CROUCH_UPPER[key]
	return if degrees then pitch(degrees * w) * below else below
end

-- Crouch weight target: full while standing, reduced while walking so the walk cycle keeps clearance.
function MovementPose.crouchTarget(sneaking: boolean, speed: number): number
	if not sneaking then
		return 0
	end
	return 1 - (1 - WALK_WEIGHT) * smooth((speed - STILL_SPEED) / (WALK_SPEED - STILL_SPEED))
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

-- dir: unit { x, z } in ROOT space (forward = { 0, -1 }). crouchWeight: the crouch layer's weight below.
function MovementPose.roll(
	rig: Rig,
	t: number,
	dir: Direction,
	crouchWeight: number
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
	local pose = MovementPose.crouch(rig, crouchWeight)
	-- On wide block legs a tilted shin corner already reaches slightly below the sole while crouching: start and
	-- end at that height, otherwise the root would jump at the ends of the roll.
	local crouchLow = MovementPose.lowest(rig.entries, pose)
	local ground = crouchLow + (rig.soleY - crouchLow) * weight
	for key, tuck in pairs(TUCK) do
		pose[key] = (pose[key] or CFrame.identity):Lerp(tuck, weight)
	end
	pose[MovementPose.ROOT] = CFrame.new(0, rig.centre, 0) * about * pose[MovementPose.ROOT]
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

function MovementPose.isBlockPart(key: string): boolean
	return BLOCK[key] ~= nil
end

function MovementPose.applyBlock(weight: number, key: string, below: CFrame): CFrame
	local target = BLOCK[key]
	return if target then below:Lerp(target, clamp01(weight)) else below
end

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
