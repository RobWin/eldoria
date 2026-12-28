--!strict
--[[
	HaftHand - the left hand of a two-handed weapon follows the haft. Presentation only, pure maths: no Instances, no
	services, only the CFrame and Vector3 datatypes. RaceGuard and MeleePoseData key the left arm for the default block body;
	players wear other bodies (FigureLibrary kits, avatars), so the same angles leave the left hand up to 1.3 studs beside
	the haft. EldoriaRaceGuard.client puts solve() on the CharacterJointWriter above the swing, from the finished right arm.

	rig(measured)          the lengths of one body and the way the right hand holds the Tool, or nil (see BowIK.rig).
	solve(rig, type, pose) the three left arm joint values that put the fingers on the haft, or nil for a weapon without one.

	Space: the frame of the UpperTorso part, as BowIK (only differences of positions matter, so torso, Root and the pelvis
	need not be known). pose = the joint values of RightUpperArm, RightLowerArm and RightHand this frame.

	The grip point is a point on the haft axis (the Handle's Z axis through its origin), `at` studs from the right fist toward
	the blade (negative = toward the butt). Where the arm cannot reach `at` it slides along the haft within [min, max]: the
	nearest reachable point, so the grip changes continuously with the pose. Beyond that the arm stretches toward the point
	and the gap is reported. The hand turns so that the haft passes through the fist as it does in the right hand (mirrored),
	at most MAX_WRIST degrees off the forearm. spear2h has no entry: its left hand is a free guide hand (separate slice).
]]

local BowIK = require(script.Parent.BowIK)

export type Measured = BowIK.Measured
export type Rig = {
	bow: BowIK.Rig, -- both arms of BowIK, the grip frames of both hands
	gripZ: number, -- Handle Z of the right fist (Tool.Grip position)
	axis: Vector3, -- blade direction (Handle -Z) in the frame of the right hand
}
export type Pose = { RightUpperArm: CFrame, RightLowerArm: CFrame, RightHand: CFrame }
export type Result = {
	LeftUpperArm: CFrame,
	LeftLowerArm: CFrame,
	LeftHand: CFrame,
	gap: number, -- studs from the fingers to the grip point after the solve; > 0 only when the arm cannot reach
	at: number, -- the grip point used, studs from the right fist
}
type Haft = { at: number, min: number, max: number }

local HaftHand = {}

-- at: the nominal left grip of the two-handed envelopes of tests/shared/WeaponGripCases (leftAt). min .. max: the part of the
-- haft the left hand may slide over, 0.15 inside the mesh and prototype hafts of every two-handed row and clear of the head
-- (axe, hammer: head from 1.4) and of the sword guard (0.7); pinned by tests/shared/HaftHandCases.
HaftHand.HAFTS = {
	axe2h = { at = 0.8, min = 0.35, max = 1.2 },
	hammer2h = { at = 0.8, min = 0.35, max = 1.2 },
	sword2h = { at = -0.5, min = -0.55, max = 0.45 },
} :: { [string]: Haft }

HaftHand.ORDER = 125 -- over the melee swing (100), the race lean (105), the combat legs (110) and the shield arm (120); under the block (150)
HaftHand.MAX_WRIST = 75 -- degrees the hand may turn off the forearm to meet the haft (RaceGuard.BOUNDS: rx 85, ry 70, rz 50)
HaftHand.ELBOW = Vector3.new(-0.55, -1, 0.15) -- the elbow bends down and a little out to the left (UpperTorso axes)
HaftHand.SLIDE_RATE = 6 -- studs per second the wanted grip may move along the haft (0.1 per frame at 60 fps)
local ITERATIONS = 3 -- the hand turn and the forearm depend on each other; it converges within a few steps

function HaftHand.applies(weaponType: any): boolean
	return type(weaponType) == "string" and HaftHand.HAFTS[weaponType] ~= nil
end

local function finite(value: number): boolean
	return value == value and math.abs(value) ~= math.huge
end

local function flat(bone: Vector3): number
	return math.sqrt(bone.Y * bone.Y + bone.Z * bone.Z)
end

-- The same as the reach of BowIK (private there): the length of the stretched arm.
local function reachOf(upper: Vector3, lower: Vector3): number
	return math.sqrt((flat(upper) + flat(lower)) ^ 2 + (upper.X + lower.X) ^ 2)
end

-- Rig of one body: BowIK.rig, with the head optional (the left arm does not need it). nil when the body cannot be used.
function HaftHand.rig(measured: Measured): Rig?
	local joints = table.clone(measured.joints)
	if joints.Head == nil then
		joints.Head = { c0 = CFrame.new(), c1 = CFrame.new() }
	end
	local input = table.clone(measured)
	input.joints = joints
	local bow = BowIK.rig(input)
	local gripZ = measured.toolGrip.Position.Z
	if not bow or not finite(gripZ) then
		return nil
	end
	local axis = bow.bowOfHand:VectorToWorldSpace(Vector3.new(0, 0, -1))
	return { bow = bow, gripZ = gripZ, axis = axis }
end

-- Shortest turn from direction a to direction b, at most `limit` radians.
local function arc(a: Vector3, b: Vector3, limit: number): CFrame
	local axis = a:Cross(b)
	local sine = axis.Magnitude
	local cosine = math.clamp(a:Dot(b), -1, 1)
	if sine < 1e-6 then
		return CFrame.identity -- parallel (an exactly opposite haft has no best turn: keep the hand)
	end
	return CFrame.fromAxisAngle(axis / sine, math.min(math.atan2(sine, cosine), limit))
end

-- The part of the haft the arm reaches: low, high (equal when none is reachable: then the nearest point of the haft).
-- The point is origin + look * u; the shoulder is at `shoulder`, the arm reaches `reach`.
local function reachable(
	haft: Haft,
	origin: Vector3,
	look: Vector3,
	shoulder: Vector3,
	reach: number
): (number, number)
	local offset = origin - shoulder
	local middle = -offset:Dot(look)
	local room = reach * reach - offset:Dot(offset) + middle * middle
	if room < 0 then
		local near = math.clamp(middle, haft.min, haft.max) -- never reached: as near as the haft goes
		return near, near
	end
	local half = math.sqrt(room)
	local low, high = middle - half, middle + half
	if high < haft.min then
		return haft.min, haft.min
	elseif low > haft.max then
		return haft.max, haft.max
	end
	return math.max(low, haft.min), math.min(high, haft.max)
end

-- previousAt, dt (both optional, only together): the grip of the last frame and the seconds since. The wanted grip moves at
-- most SLIDE_RATE studs per second from it (once, before the arm's reach is looked at: the reach still wins, so a pose that
-- carries the hand away moves the grip faster). Without them (first frame, new weapon, hidden guard) it starts at `at`.
function HaftHand.solve(rig: Rig, weaponType: string, pose: Pose, previousAt: number?, dt: number?): Result?
	local haft = HaftHand.HAFTS[weaponType]
	if not haft then
		return nil
	end
	local wanted = math.clamp(haft.at, haft.min, haft.max)
	if previousAt ~= nil and dt ~= nil and finite(previousAt) and finite(dt) and dt >= 0 then
		local step = HaftHand.SLIDE_RATE * dt
		wanted = math.clamp(wanted, previousAt - step, previousAt + step)
	end
	local bow = rig.bow
	local right, left = bow.right, bow.left
	local upper = CFrame.new(right.shoulder) * pose.RightUpperArm
	local lower = upper * CFrame.new(right.upper) * pose.RightLowerArm
	local hand = lower * CFrame.new(right.lower) * pose.RightHand * CFrame.new(-right.wrist)
	local handle = hand * bow.bowOfHand
	local origin, look = handle * Vector3.new(0, 0, rig.gripZ), handle.LookVector
	-- Fingers of the left hand: where the haft passes through the fist, mirrored from the right hand.
	local fist = Vector3.new(-rig.axis.X, rig.axis.Y, rig.axis.Z)
	local offset = bow.fingers - left.wrist

	local turn = CFrame.identity
	local limb = left
	local shoulderTurn, elbowTurn, forearm, at = CFrame.identity, CFrame.identity, CFrame.identity, haft.at
	for _ = 1, ITERATIONS do
		limb = table.clone(left)
		limb.lower += turn * offset
		limb.reach = reachOf(limb.upper, limb.lower)
		local low, high = reachable(haft, origin, look, left.shoulder, limb.reach * BowIK.ARM_REACH)
		at = math.clamp(wanted, low, high)
		shoulderTurn, elbowTurn, forearm =
			BowIK.solveArm(limb, CFrame.identity, origin + look * at, HaftHand.ELBOW.Unit)
		turn = arc(fist, forearm:VectorToObjectSpace(look), math.rad(HaftHand.MAX_WRIST))
	end
	-- The fingers where the finished arm puts them (the last turn changed the offset after the last solve).
	local fingers = CFrame.new(left.shoulder) * shoulderTurn * CFrame.new(left.upper) * elbowTurn
	local gap = (fingers * CFrame.new(left.lower) * turn * offset - (origin + look * at)).Magnitude
	return {
		LeftUpperArm = shoulderTurn,
		LeftLowerArm = elbowTurn,
		LeftHand = turn,
		gap = gap,
		at = at,
	}
end

return HaftHand
