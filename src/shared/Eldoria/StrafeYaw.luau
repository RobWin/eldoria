--!strict
--[[
	StrafeYaw - turns the hips toward the direction of travel while the chest keeps facing the aim (presentation only,
	pure maths: no requires, no Instances, only the CFrame datatype). The stock Animate script only plays forward cycles,
	so without this a strafing character looks as if it walked forward and slid sideways.

	Signs: root space of MovementPose.toRootSpace (right = +x, forward = -z); a positive yaw turns to the left, like a
	positive ry of every pose table.

	step(state, x, z, dt, free, chest, reversed)  one frame. The yaw points along the travel, up to MAX_YAW. Beyond the
	                 sideways/back boundary it is mirrored onto the travel line while the cycle plays backward (reversed),
	                 else 0. BACK_ENTER and BACK_LEAVE keep a character that strafes along the boundary from flipping.
	                 free (0..1): how much the walk cycle owns the legs (crouch, combat stance, roll and air take them
	                 away). chest: yaw of the chest against the unturned hips (twist); the yaw that is aimed at leaves at
	                 most MAX_TWIST between them. The yaw moves by at most RATE, so a fast swing can pass MAX_TWIST briefly.
	backward         whether the walk cycle should play backward now.
	root, waist      the joint values: the Root is turned about its own place, the Waist takes exactly that turn out again,
	                 so the upper torso (and all it carries) keeps its position and rotation, whatever R is.
	Played by src/client/EldoriaStrafe.client.luau. See docs/MELEE-ANIMATION.md (Strafe hips).
]]

-- yaw: degrees shown now; back: travel counts as backward.
export type State = { yaw: number, back: boolean }

local StrafeYaw = {}

StrafeYaw.ORDER = 107 -- over the melee swing (100) and the race lean (105), under the leg IK (110) and the roll (200)
StrafeYaw.MAX_YAW = 55 -- degrees
StrafeYaw.MAX_TWIST = 75 -- degrees between chest and hips; a chest turned further by itself gets no hip yaw against it
StrafeYaw.RATE = 360 -- degrees per second
StrafeYaw.BACK_ENTER, StrafeYaw.BACK_LEAVE = 110, 100 -- degrees between forward and the travel
StrafeYaw.SPEED_FROM, StrafeYaw.SPEED_FULL = 1, 3 -- studs/s: no yaw below, all of it above
local MAX_STEP = 0.1 -- seconds; a hitch does not snap the hips

local function finite(value: number): boolean
	return value == value and math.abs(value) ~= math.huge
end

function StrafeYaw.new(): State
	return { yaw = 0, back = false }
end

-- Wanted yaw in degrees for a root-space velocity; remembers the side of the back boundary in `state`.
-- reversed: the walk cycle plays backward, so the hips point away from backward travel.
function StrafeYaw.target(state: State, x: number, z: number, reversed: boolean?): number
	local speed = math.sqrt(x * x + z * z)
	if not finite(speed) or speed <= StrafeYaw.SPEED_FROM then
		return 0
	end
	local angle = math.deg(math.atan2(-x, -z)) -- from straight ahead, left positive
	local off = math.abs(angle)
	state.back = off > (if state.back then StrafeYaw.BACK_LEAVE else StrafeYaw.BACK_ENTER)
	if state.back then
		if not reversed then
			return 0
		end
		angle -= if angle > 0 then 180 else -180
	end
	local share = math.min((speed - StrafeYaw.SPEED_FROM) / (StrafeYaw.SPEED_FULL - StrafeYaw.SPEED_FROM), 1)
	return math.clamp(angle, -StrafeYaw.MAX_YAW, StrafeYaw.MAX_YAW) * share
end

-- Whether the walk cycle should play backward: backward travel by the last target, moving, legs not fully taken.
function StrafeYaw.backward(state: State, x: number, z: number, free: number): boolean
	local speed = math.sqrt(x * x + z * z)
	return state.back and finite(speed) and speed > StrafeYaw.SPEED_FROM and free > 0
end

-- `yaw` made smaller, never turned over, until at most MAX_TWIST is left to a chest at `chest` degrees.
function StrafeYaw.limit(yaw: number, chest: number): number
	if not finite(chest) then
		return yaw
	elseif yaw > 0 then
		return math.clamp(chest + StrafeYaw.MAX_TWIST, 0, yaw)
	end
	return math.clamp(chest - StrafeYaw.MAX_TWIST, yaw, 0)
end

function StrafeYaw.step(
	state: State,
	x: number,
	z: number,
	dt: number,
	free: number,
	chest: number?,
	reversed: boolean?
): number
	local share = if finite(free) then math.clamp(free, 0, 1) else 0
	local wanted = StrafeYaw.limit(StrafeYaw.target(state, x, z, reversed) * share, chest or 0)
	local most = StrafeYaw.RATE * (if finite(dt) then math.clamp(dt, 0, MAX_STEP) else 0)
	state.yaw += math.clamp(wanted - state.yaw, -most, most)
	return state.yaw
end

-- Yaw (degrees, left positive) of a Waist joint value: the chest against the hips.
function StrafeYaw.twist(waist: CFrame): number
	local _, yaw = waist:ToEulerAnglesYXZ()
	return math.deg(yaw)
end

-- From the Root joint to the Waist joint at rest, in the lower torso. rootC1, waistC0: joint frames in the lower torso.
function StrafeYaw.link(rootC1: CFrame, waistC0: CFrame): CFrame
	return rootC1:Inverse() * waistC0
end

-- The Root joint value `root` with the hips turned by `yaw` degrees; its position is kept.
function StrafeYaw.root(yaw: number, root: CFrame): CFrame
	return CFrame.new(root.Position) * CFrame.fromEulerAnglesYXZ(0, math.rad(yaw), 0) * root.Rotation
end

-- The Waist joint value that keeps the chest: turned * link * result == root * link * waist.
function StrafeYaw.waist(link: CFrame, root: CFrame, turned: CFrame, waist: CFrame): CFrame
	return link:Inverse() * turned:Inverse() * root * link * waist
end

return StrafeYaw
