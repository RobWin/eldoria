--!strict
--[[
	BowIK - fits the keyed bow draw (RangedPoseData) to the arms of one measured body. Presentation only, pure maths: no
	Instances, no services, only the CFrame and Vector3 datatypes. The keys are tuned on the default block body; other
	avatars have other joint offsets, so the same angles put the string hand beside the cheek and the arrow off the aim.

	rig(measured)   the lengths of one body and the way it holds the bow, or nil when they cannot be used (missing joint,
	                turned joint frame, bone without length). nil = the caller plays the keys unchanged.
	fit(...)        replaces the arm samples of one RangedPose result. Torso and head stay as keyed.
	followPitch()   the pitch for fit(): the camera's, clamped and smoothed. Only for the character of this client.

	Space: axes of the HumanoidRootPart (-Z = straight ahead), origin in the middle of the upper torso. Only differences
	of positions matter, so where the body stands does not. `pelvis` is the turn of the LowerTorso, which the bow does not
	key: the arms undo it, up to MAX_PELVIS.

	The AIM is straight ahead, raised by `pitch`. The arrow lies on a line along it, over the bow hand: arrowHeight() above the
	Handle centre. Fingers and arrow are on that line, the bow stands square to it, that much lower.

	Targets, by draw fraction (`solve` and `nock` are fields of the draw data):
	- solve .. nock  the weight of the solve rises 0 -> 1; the fingers are at the string at rest
	- nock .. 1      the fingers go from there to the cheek anchor and the bow to the line through it.
	The bow is as far out as the right arm reaches (ARM_REACH), at the nock not farther than the left hand reaches too.
	A wide string hand is drawn to a point beside the anchor, away from the head, as far as MIN_DRAW allows.

	Elbows are hinges (X axis only) and bend toward a named direction, BOW_ELBOW and STRING_ELBOW. The string wrist has a
	fixed turn, the bow wrist takes the rest. An unreachable target gives a stretched arm that points at it, never NaN.
]]

local PoseSample = require(script.Parent.PoseSample)

export type Bone = { c0: CFrame, c1: CFrame }
export type Measured = {
	joints: { [string]: Bone }, -- by driven part: Head and the six arm parts; joint frames in parent and part
	headSize: Vector3,
	leftGrip: CFrame, -- LeftGripAttachment in the LeftHand
	rightGrip: CFrame, -- RightGrip weld: C0, in the RightHand ...
	toolGrip: CFrame, -- ... and C1 = Tool.Grip, in the Handle
	stringZ: number, -- the string at rest behind the Handle centre
	leftHand: Vector3, -- sizes of the hands
	rightHand: Vector3,
}
type Arm = {
	shoulder: Vector3, -- joint in the upper torso
	upper: Vector3, -- shoulder to elbow in the upper arm
	lower: Vector3, -- elbow to wrist in the lower arm
	wrist: Vector3, -- joint in the hand
	reach: number, -- of the stretched arm
}
export type Rig = {
	left: Arm,
	right: Arm,
	neck: Bone,
	cheek: Vector3, -- anchor of the string fingers in the head
	fingers: Vector3, -- in the left hand
	handOfBow: CFrame, -- right hand in the Handle
	bowOfHand: CFrame,
	stringZ: number,
	arrow: number, -- arrow and nock above the Handle centre (arrowHeight)
	outward: number, -- wanted way of the string hand from the cheek anchor to the left
}

local BowIK = {}

BowIK.PARTS = {
	"Head",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
}
BowIK.CHEEK = Vector3.new(-0.4, -0.4, -0.87) -- on a head of HEAD_SIZE: left of the mouth, before the face
BowIK.HEAD_SIZE = 1.2
BowIK.ARM_REACH = 0.985 -- a fully stretched arm would snap in and out of the straight line
BowIK.MAX_PELVIS = 30 -- degrees; a roll or a fall is not aimed against
BowIK.NOCK_LINE = 0.4 -- part of the way from the keyed place of the bow to the line of the cheek, already at the nock
-- Bend directions and the turn of the string wrist at full draw (degrees, Euler YXZ; none at the nock): found offline as the
-- least overlap of the string hand and forearm with head and chest over five measured bodies.
BowIK.BOW_ELBOW = Vector3.new(0, -1, 0) -- down, away from the string
BowIK.STRING_ELBOW = Vector3.new(-1, -0.45, 0) -- out to the left, a little down
BowIK.STRING_WRIST = { rx = 45, ry = 20, rz = 20 }
BowIK.BOW_ELBOW_LOW = 1 -- added to BOW_ELBOW to the right at the lowest pitch: straight down would push the arm into the chest
BowIK.ARROW_GAP = 0.06 -- studs between the bow hand and the middle of the arrow
BowIK.MAX_PITCH = 30 -- degrees up and down
BowIK.PITCH_TIME = 0.08 -- seconds; time constant of followPitch
BowIK.MIN_DRAW = 1.2 -- studs from the fingers to the bow along the aim that the way outward leaves at full draw
BowIK.HAND_WIDTH = 0.7 -- a hand up to this width goes to the anchor itself (real avatars: 0.55, Orc 0.69) ...
BowIK.MAX_OUTWARD = 0.14 -- ... a wider one to the left of it, by half of what it is wider, at most this
local MIN_BONE = 0.05
local MAX_FLEX = math.rad(150)

local STRING_WRIST = CFrame.fromEulerAnglesYXZ(
	math.rad(BowIK.STRING_WRIST.rx),
	math.rad(BowIK.STRING_WRIST.ry),
	math.rad(BowIK.STRING_WRIST.rz)
)

local function finite(value: number): boolean
	return value == value and math.abs(value) ~= math.huge
end

-- Size of the turn in radians, 0 .. pi.
local function rotationAngle(frame: CFrame): number
	local _, _, _, r00, _, _, _, r11, _, _, _, r22 = frame:GetComponents()
	return math.acos(math.clamp((r00 + r11 + r22 - 1) / 2, -1, 1))
end

-- A joint frame of an R15 body has no rotation. Anything else is not the body the keys and this solve know.
local function straight(bone: any): boolean
	if not (bone and bone.c0 and bone.c1) then
		return false
	end
	for _, frame in ipairs({ bone.c0, bone.c1 }) do
		if not finite(frame.X + frame.Y + frame.Z) or not (rotationAngle(frame) < 0.02) then
			return false
		end
	end
	return true
end

local function flat(bone: Vector3): number
	return math.sqrt(bone.Y * bone.Y + bone.Z * bone.Z)
end

local function reachOf(upper: Vector3, lower: Vector3): number
	return math.sqrt((flat(upper) + flat(lower)) ^ 2 + (upper.X + lower.X) ^ 2)
end

local function arm(joints: { [string]: Bone }, side: string): Arm?
	local shoulder, elbow, wrist =
		joints[side .. "UpperArm"], joints[side .. "LowerArm"], joints[side .. "Hand"]
	local upper = elbow.c0.Position - shoulder.c1.Position
	local lower = wrist.c0.Position - elbow.c1.Position
	if flat(upper) < MIN_BONE or flat(lower) < MIN_BONE then
		return nil
	end
	return {
		shoulder = shoulder.c0.Position,
		upper = upper,
		lower = lower,
		wrist = wrist.c1.Position,
		reach = reachOf(upper, lower),
	}
end

-- How far above the Handle centre the arrow lies: over the bow hand, whose depth stands upright when it holds the bow. The one
-- source for the solve and for the arrow on the string (Rig.arrow). A body without a rig keeps the keys, whose fingers are at
-- the height of the Handle: there the height is 0.
function BowIK.arrowHeight(rightHand: Vector3): number
	return rightHand.Z / 2 + BowIK.ARROW_GAP
end

-- The next pitch in degrees (up is positive) after `dt` seconds, from the one shown and the look direction of the camera.
function BowIK.followPitch(shown: number, look: Vector3, dt: number): number
	local wanted = math.deg(math.atan2(look.Y, math.sqrt(look.X * look.X + look.Z * look.Z)))
	if not finite(wanted) then
		return shown
	end
	local target = math.clamp(wanted, -BowIK.MAX_PITCH, BowIK.MAX_PITCH)
	return shown + (target - shown) * (1 - math.exp(-math.max(dt, 0) / BowIK.PITCH_TIME))
end

function BowIK.rig(measured: Measured): Rig?
	for _, part in ipairs(BowIK.PARTS) do
		if not straight(measured.joints[part]) then
			return nil
		end
	end
	local left, right = arm(measured.joints, "Left"), arm(measured.joints, "Right")
	local size = measured.headSize
	local held = measured.toolGrip * measured.rightGrip:Inverse()
	local arrow, width = BowIK.arrowHeight(measured.rightHand), measured.leftHand.X
	if
		not left
		or not right
		or not finite(held.X + held.Y + held.Z + size.X + size.Y + size.Z + arrow + width)
	then
		return nil
	end
	local cheek = BowIK.CHEEK / BowIK.HEAD_SIZE
	return {
		left = left,
		right = right,
		neck = measured.joints.Head,
		cheek = Vector3.new(cheek.X * size.X, cheek.Y * size.Y, cheek.Z * size.Z),
		fingers = measured.leftGrip.Position,
		handOfBow = held,
		bowOfHand = held:Inverse(),
		stringZ = measured.stringZ,
		arrow = arrow,
		outward = math.clamp((width - BowIK.HAND_WIDTH) / 2, 0, BowIK.MAX_OUTWARD),
	}
end

local function rotation(frame: CFrame): CFrame
	return frame - frame.Position
end

-- `axis` made perpendicular to the unit vector `along`; any perpendicular one when they are parallel.
local function across(axis: Vector3, along: Vector3): Vector3
	local out = axis - along * axis:Dot(along)
	if out.Magnitude < 1e-4 then
		local other = if math.abs(along.Y) < 0.9 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
		out = other - along * other:Dot(along)
	end
	return out.Unit
end

--[[
	Two-bone solve in root axes. torso: frame of the upper torso; target: where the end of limb.lower shall be; elbow:
	direction the elbow bends toward. Returns the joint rotations of shoulder and elbow and the rotation of the forearm.
]]
function BowIK.solveArm(limb: Arm, torso: CFrame, target: Vector3, elbow: Vector3): (CFrame, CFrame, CFrame)
	local span = target - torso * limb.shoulder
	local direction = if span.Magnitude > 1e-4 then span.Unit else Vector3.new(0, -1, 0)
	-- The bones may lie beside each other (X); that part does not change with the elbow, the rest is a triangle.
	local a, b, side = flat(limb.upper), flat(limb.lower), limb.upper.X + limb.lower.X
	local square = span:Dot(span) - side * side
	local flex = math.min(math.acos(math.clamp((square - a * a - b * b) / (2 * a * b), -1, 1)), MAX_FLEX)
	local bend = flex + math.atan2(limb.upper.Z, limb.upper.Y) - math.atan2(limb.lower.Z, limb.lower.Y)
	local joint = CFrame.fromEulerAnglesYXZ(bend, 0, 0)
	local reached = (limb.upper + joint * limb.lower).Unit
	-- Turn the arm so that `reached` lies on `direction` and the elbow on the wanted side of that line.
	local ownX, wantedX = across(Vector3.new(1, 0, 0), reached), across(elbow:Cross(direction), direction)
	local own = CFrame.fromMatrix(Vector3.zero, ownX, reached, ownX:Cross(reached))
	local wanted = CFrame.fromMatrix(Vector3.zero, wantedX, direction, wantedX:Cross(direction))
	local upper = wanted * own:Inverse()
	return rotation(torso):Inverse() * upper, joint, upper * joint
end

local function toFrame(pose: PoseSample.Pose): CFrame
	return CFrame.new(pose.x, pose.y, pose.z)
		* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

local function toSample(part: string, frame: CFrame): PoseSample.Sample
	local pose = PoseSample.fromComponents(frame:GetComponents())
	return PoseSample.make(part, pose, pose, 0)
end

-- The turn of the pelvis that the arms undo: `turn` without its position, at most MAX_PELVIS.
local function limited(turn: CFrame): CFrame
	local angle, limit = rotationAngle(turn), math.rad(BowIK.MAX_PELVIS)
	return if angle > limit then CFrame.new():Lerp(rotation(turn), limit / angle) else rotation(turn)
end

-- Farthest way along the unit vector `aim` from `from` at which an arm still reaches: where the ray leaves the sphere of its
-- reach. A line that misses the sphere gives the point nearest to the shoulder.
local function reachAlong(limb: Arm, torso: CFrame, from: Vector3, aim: Vector3): number
	local offset = torso * limb.shoulder - from
	local reach, middle = limb.reach * BowIK.ARM_REACH, offset:Dot(aim)
	return middle + math.sqrt(math.max(reach * reach - offset:Dot(offset) + middle * middle, 0))
end

-- How far left of `anchor` the string hand may go: rig.outward, less where the bow would come nearer than MIN_DRAW. At that
-- distance the wrist has to stay in the sphere of the right arm. 0 where even the anchor itself is too near.
local function outwardAt(rig: Rig, torso: CFrame, anchor: Vector3, tilt: CFrame, toWrist: Vector3): number
	if rig.outward <= 0 then
		return 0
	end
	local shoulder = tilt:Inverse() * (torso * rig.right.shoulder - anchor - toWrist)
	local reach, short = rig.right.reach * BowIK.ARM_REACH, math.max(BowIK.MIN_DRAW + shoulder.Z, 0)
	local wide = math.sqrt(math.max(reach * reach - shoulder.Y * shoulder.Y - short * short, 0))
	return math.clamp(wide - shoulder.X, 0, rig.outward)
end

--[[
	Replaces the arm samples of `result` (RangedPose.evaluate, drawing or holding, before any other use) by the solved ones.
	draw: RangedPoseData draw block; fraction: RangedPose.drawFraction; pelvis: joint value of the LowerTorso; pitch: of the
	aim in degrees, up is positive (followPitch), nil = level.
	Inside a blend the key sample sits in sample.target: that one is replaced, so the blend runs to the solved pose.
]]
function BowIK.fit(rig: Rig, result: any, draw: any, fraction: number, pelvis: CFrame?, pitch: number?)
	local weight = math.clamp((fraction - draw.solve) / (draw.nock - draw.solve), 0, 1)
	if weight <= 0 then
		return
	end
	local poses: { [string]: PoseSample.Pose } = {}
	local keys: { [string]: CFrame } = {}
	for _, sample in ipairs(result.samples) do
		local key = sample.target or sample
		poses[sample.part] = PoseSample.lerp(key.from, key.to, key.alpha)
		keys[sample.part] = toFrame(poses[sample.part])
	end
	local torso = (if pelvis then limited(pelvis) else CFrame.identity) * rotation(keys.UpperTorso)
	local head = torso * rig.neck.c0 * keys.Head * rig.neck.c1:Inverse()
	local cheek = head * rig.cheek

	-- Where the keys hold the bow on this body.
	local upper = torso * CFrame.new(rig.right.shoulder) * keys.RightUpperArm
	local lower = upper * CFrame.new(rig.right.upper) * keys.RightLowerArm
	local hand = lower * CFrame.new(rig.right.lower) * keys.RightHand * CFrame.new(-rig.right.wrist)
	local keyed = (hand * rig.bowOfHand).Position

	local pulled = math.clamp((fraction - draw.nock) / (1 - draw.nock), 0, 1)
	-- The string hand is one piece with the forearm: the arm is solved for the fingers, not for the wrist.
	local stringWrist = CFrame.new():Lerp(STRING_WRIST, pulled)
	local left = table.clone(rig.left)
	left.lower += stringWrist * (rig.fingers - left.wrist)
	left.reach = reachOf(left.upper, left.lower)
	local tilt = CFrame.fromEulerAnglesYXZ(math.rad(pitch or 0), 0, 0)
	local aim = tilt * Vector3.new(0, 0, -1)
	-- From the arrow line to the right wrist, the Handle below the arrow.
	local toWrist = tilt * (rig.handOfBow * rig.right.wrist - Vector3.new(0, rig.arrow, 0))
	-- The arrow line, at the height of the cheek along it: first where the keys hold the bow, at full draw through the anchor.
	local free = (1 - BowIK.NOCK_LINE) * (1 - pulled)
	local outward = outwardAt(rig, torso, cheek, tilt, toWrist) * pulled
	local line = cheek
		+ tilt
			* Vector3.new((keyed.X - cheek.X) * free - outward, (keyed.Y + rig.arrow - cheek.Y) * free, 0)
	-- Ways along the aim from there.
	local far = reachAlong(rig.right, torso, line + toWrist, aim)
	local nocked = math.min(far, reachAlong(left, torso, line, aim) + rig.stringZ)
	-- Out quickly, so the bow arm does not stay bent while the torso turns.
	local bow = nocked + (far - nocked) * (1 - (1 - pulled) ^ 2)
	local fingers = (nocked - rig.stringZ) * (1 - pulled)

	local low = math.clamp(-(pitch or 0) / BowIK.MAX_PITCH, 0, 1)
	local bowElbow = BowIK.BOW_ELBOW + Vector3.new(BowIK.BOW_ELBOW_LOW * low, 0, 0)
	local solved: { [string]: CFrame } = { LeftHand = stringWrist }
	local forearm
	solved.LeftUpperArm, solved.LeftLowerArm =
		BowIK.solveArm(left, torso, line + aim * fingers, tilt * BowIK.STRING_ELBOW)
	solved.RightUpperArm, solved.RightLowerArm, forearm =
		BowIK.solveArm(rig.right, torso, line + aim * bow + toWrist, tilt * bowElbow)
	solved.RightHand = forearm:Inverse() * tilt * rotation(rig.handOfBow)
	for index, sample in ipairs(result.samples) do
		local frame = solved[sample.part]
		if frame then
			local new = toSample(sample.part, frame)
			new.from, new.alpha = poses[sample.part], weight
			if sample.target then
				sample.target = new
			else
				result.samples[index] = new
			end
		end
	end
end

return BowIK
