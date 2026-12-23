--!strict
--[[
	DeathRagdoll - turns a dead R15 player character into a physics ragdoll. No services, no requires, no
	animation assets: the character's own BallSocketConstraints hold the limbs once the AnimationConstraints
	are off. Used by the server (EldoriaDeathRagdoll.server) and by the client that simulates its own body
	(EldoriaDeathRagdoll.client).

	WHITELIST: only the 15 R15 body parts and their joints are changed. Race outfit pieces, armor and any other
	part under the character are never touched; HumanoidRootPart and held Tool parts only stop colliding.
	The Root joint has no BallSocketConstraint and stays enabled.
	resolve returns nil (nothing is changed) for R6, Motor6D rigs, missing parts and missing ball sockets.
]]

local DeathRagdoll = {}

export type Rig = {
	character: any,
	root: any, -- HumanoidRootPart
	pelvis: any, -- LowerTorso
	rootJoint: any,
	parts: { any }, -- the 15 body parts
	joints: { any }, -- the 14 AnimationConstraints to disable (without Root)
}

DeathRagdoll.MAX_SPEED = 40 -- studs/s per body part: a dash or a fall must not fling the body
DeathRagdoll.ROOT_JOINT = "Root"

-- R15 part name -> the joint that drives it.
DeathRagdoll.JOINT_OF = {
	LowerTorso = "Root",
	UpperTorso = "Waist",
	Head = "Neck",
	LeftUpperArm = "LeftShoulder",
	LeftLowerArm = "LeftElbow",
	LeftHand = "LeftWrist",
	RightUpperArm = "RightShoulder",
	RightLowerArm = "RightElbow",
	RightHand = "RightWrist",
	LeftUpperLeg = "LeftHip",
	LeftLowerLeg = "LeftKnee",
	LeftFoot = "LeftAnkle",
	RightUpperLeg = "RightHip",
	RightLowerLeg = "RightKnee",
	RightFoot = "RightAnkle",
} :: { [string]: string }

-- The two parts a constraint connects, or nil.
local function ends(constraint: any): (any, any)
	local a, b = constraint.Attachment0, constraint.Attachment1
	if a and b then
		return a.Parent, b.Parent
	end
	return nil, nil
end

function DeathRagdoll.resolve(character: any): Rig?
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local constraints, sockets = {}, {}
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("AnimationConstraint") then
			table.insert(constraints, descendant)
		elseif descendant:IsA("BallSocketConstraint") and descendant.Enabled then
			table.insert(sockets, descendant)
		end
	end
	local rig: Rig =
		{ character = character, root = root, pelvis = nil, rootJoint = nil, parts = {}, joints = {} }
	for partName, jointName in pairs(DeathRagdoll.JOINT_OF) do
		local part = character:FindFirstChild(partName)
		if not part or not part:IsA("BasePart") then
			return nil
		end
		local joint, parent = nil, nil
		for _, candidate in ipairs(constraints) do
			local from, to = ends(candidate)
			if candidate.Name == jointName and to == part and from ~= nil then
				joint, parent = candidate, from
				break
			end
		end
		if not joint then
			return nil
		end
		table.insert(rig.parts, part)
		if jointName == DeathRagdoll.ROOT_JOINT then
			if parent ~= root then
				return nil
			end
			rig.pelvis, rig.rootJoint = part, joint
		else
			local held = false
			for _, socket in ipairs(sockets) do
				local a, b = ends(socket)
				if (a == parent and b == part) or (a == part and b == parent) then
					held = true
					break
				end
			end
			if not held then
				return nil -- without the socket the limb would fall off
			end
			table.insert(rig.joints, joint)
		end
	end
	return rig
end

-- Limits the length of a velocity; a non-finite one becomes zero.
function DeathRagdoll.capVelocity(velocity: any, limit: number): any
	local speed = velocity.Magnitude
	if speed ~= speed or speed == math.huge then
		return Vector3.zero
	end
	return if speed > limit then velocity * (limit / speed) else velocity
end

-- HumanoidRootPart frame that leaves the pelvis where it is once Root.Transform is identity.
-- pelvis = root * c0 * Transform * c1^-1, c0 / c1 = the joint's attachment frames.
function DeathRagdoll.rootFrame(pelvis: any, c0: any, c1: any): any
	return pelvis * c1 * c0:Inverse()
end

function DeathRagdoll.release(rig: Rig)
	for _, joint in ipairs(rig.joints) do
		joint.Enabled = false
	end
	for _, part in ipairs(rig.parts) do
		part.CanCollide = true
	end
	rig.root.CanCollide = false
	for _, child in ipairs(rig.character:GetChildren()) do
		if child:IsA("Tool") then
			for _, descendant in ipairs(child:GetDescendants()) do
				if descendant:IsA("BasePart") then
					descendant.CanCollide = false
				end
			end
		end
	end
end

function DeathRagdoll.limitSpeed(rig: Rig)
	local function limit(part: any)
		local velocity = part.AssemblyLinearVelocity
		local capped = DeathRagdoll.capVelocity(velocity, DeathRagdoll.MAX_SPEED)
		if capped ~= velocity then
			part.AssemblyLinearVelocity = capped
		end
	end
	limit(rig.root)
	for _, part in ipairs(rig.parts) do
		limit(part)
	end
end

-- Server side: joints, collisions and speed. Returns false when the body cannot ragdoll.
function DeathRagdoll.apply(character: any): boolean
	local rig = DeathRagdoll.resolve(character)
	if not rig then
		return false
	end
	DeathRagdoll.release(rig)
	DeathRagdoll.limitSpeed(rig)
	return true
end

-- Owner side (the client simulates its own body). settleRoot(joint) must set Root.Transform to identity: a
-- crouch or roll drives it, so the root part takes over that offset and the pelvis is not yanked upright.
function DeathRagdoll.applyOwned(character: any, settleRoot: (any) -> ()): boolean
	local rig = DeathRagdoll.resolve(character)
	if not rig then
		return false
	end
	local joint = rig.rootJoint
	local frame =
		DeathRagdoll.rootFrame(rig.pelvis.CFrame, joint.Attachment0.CFrame, joint.Attachment1.CFrame)
	DeathRagdoll.release(rig) -- first: the limbs must not follow the root part
	settleRoot(joint)
	rig.root.CFrame = frame
	DeathRagdoll.limitSpeed(rig)
	return true
end

return DeathRagdoll
