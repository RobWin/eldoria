--[[
	Eldoria - visible crouch, dodge roll, shield block and sword guard (client presentation only, every player's
	character).
	Reads the server-published character attributes: EldoriaSneaking (crouch as long as it is set), EldoriaBlocking (left
	arm raised as long as it is set; with a worn shield, ShieldWatch, in the block of the race) and EldoriaDodgeSeq (one
	roll per increase; Until/Duration gate freshness and length like the dash in EldoriaDodge). EldoriaGuardDir (the sword
	guard of the directional prototype, docs/DIRECTIONAL-MELEE.md) moves the SWORD arm into the guard of that direction
	(DirectionalPoseData.guards) and leaves the left arm in the stance. EldoriaBlockDir (display only) gives the shield
	block of an Orc with a one-handed sword a whole-body pose per direction (OrcSwordPoses.blocks); a Human with a one-handed
	sword and no shield gets one from the raised guard (EldoriaGuardDir, set only while the directional prototype runs;
	HumanSwordPoses.blocks, RaceSwordPoses.blockChoice). Nothing is sent to the server and no gameplay
	value is changed. Joint Transforms do not replicate, so each client poses all characters itself through the one CharacterJointWriter per character (forCharacter).

	The combat stance: while a race guard shows (EldoriaRaceGuard, writer:stance()) and the character stands still on the
	ground, its legs take the race's foot placement. Crouch and stance share ONE leg solve and one pair of layers: a
	stance below the melee swing would lose its pelvis height to the swing's root key and the feet would float.

	Layers: crouch upper body (order 50, under the melee swing), crouch root and legs (110, over it; solved once per
	frame in the step of the upper layer, sneak walk from the replicated root velocity, shallower during a deep swing),
	block: shield arm or sword arm (150), the Orc's directional shield block (160), roll (200). The pose maths is in shared/Eldoria/MovementPose; bodies are measured
	each time a layer starts.
	The roll is VISUAL ONLY: it lasts 0.4 - 0.6 s, longer than the 0.35 s i-frames and the 0.25 s dash.
	Death stops the layers without restoring the upright pose (writer rule); EldoriaDeathRagdoll takes over.
	Non-R15 bodies (missing joints) are skipped. Studio-checked on one local avatar only; the deeper crouch and the sword guard are not Studio-checked. See docs/MELEE-ANIMATION.md.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local DodgeDash = require(Eldoria:WaitForChild("DodgeDash"))
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local DirectionalPoseData = require(Eldoria:WaitForChild("DirectionalPoseData"))
local RaceSwordPoses = require(Eldoria:WaitForChild("RaceSwordPoses"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local RaceGuard = require(Eldoria:WaitForChild("RaceGuard"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
local shieldModule = script.Parent:WaitForChild("ShieldWatch", 10)
if not (writerModule and shieldModule) then
	warn("[Eldoria] CharacterJointWriter or ShieldWatch not found; crouch, block and roll poses disabled")
	return
end
local CharacterJointWriter = require(writerModule)
local ShieldWatch = require(shieldModule)

local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local BLOCK_ATTRIBUTE = "EldoriaBlocking"
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir"
local BLOCK_DIRECTION_ATTRIBUTE = "EldoriaBlockDir"
local RACE_ATTRIBUTE = "RaceId"
local SEQ_ATTRIBUTE = "EldoriaDodgeSeq"
local UNTIL_ATTRIBUTE = "EldoriaDodgeUntil"
local DURATION_ATTRIBUTE = "EldoriaDodgeDuration"
local ITEM_ATTRIBUTE = "_ItemId"
local GRIP_TURN_ATTRIBUTE = "EldoriaGripTurn" -- of the Tool: extra grip pitch of the race, degrees (RaceToolGrip)
local WEIGHT_TIME = 0.07 -- smoothing time constants, seconds
local TURN_TIME = 0.12 -- whole way between two guard directions and between shield and sword arm, seconds (fixed durations)
local DROP_TIME = 0.1 -- the same for the sword arm of a guard whose sword has left the hand
local RETRY_DELAY = 0.25
-- Humanoid states without standing legs. The state and FloorMaterial of other players' characters are not relied on for
-- the ground: their jumps show in the vertical speed (MovementPose.stanceStill).
local NO_STANCE = {
	Climbing = true,
	Swimming = true,
	Seated = true,
	PlatformStanding = true,
	Physics = true,
	Ragdoll = true,
	FallingDown = true,
}
local AIRBORNE = { Jumping = true, Freefall = true } -- own character only

local requests = {}
for _, part in ipairs(MovementPose.PARTS) do
	table.insert(requests, { key = part.key, part = part.key, joint = part.joint, optional = part.optional })
end

local GUARDS = {} -- [direction][part] = CFrame, the upper arm in root space
for direction, poses in pairs(DirectionalPoseData.guards) do
	GUARDS[direction] = {}
	for key, pose in pairs(poses) do
		GUARDS[direction][key] = MovementPose.limb(pose)
	end
end

-- [raceId][kind][direction][part] = CFrame of the race's whole-body blocks, kind "shield" or "sword" (no shield): joint
-- values, the UpperTorso in root space
local BLOCKS = {}
for raceId, entry in pairs(RaceSwordPoses.byRace) do
	for kind, set in pairs({ shield = entry.shieldBlocks, sword = entry.swordBlocks }) do
		BLOCKS[raceId] = BLOCKS[raceId] or {}
		BLOCKS[raceId][kind] = {}
		for direction, poses in pairs(set) do
			local block = {}
			BLOCKS[raceId][kind][direction] = block
			for key, pose in pairs(poses) do
				block[key] = CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0) * MovementPose.limb(pose)
			end
			block.UpperTorso = block.LowerTorso.Rotation * block.UpperTorso
		end
	end
end

local sessions = {} -- [player] = session of the current character
local playerConnections = {} -- [player] = { RBXScriptConnection }

-- ========================= Body =========================

local function living(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if character.Parent and humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
		return humanoid, root
	end
	return nil, nil
end

local function measure(character, joints)
	local measured = {}
	for key, joint in pairs(joints) do
		local part = character:FindFirstChild(key)
		local c0, c1
		if joint:IsA("Motor6D") then
			c0, c1 = joint.C0, joint.C1
		elseif joint.Attachment0 and joint.Attachment1 then
			c0, c1 = joint.Attachment0.CFrame, joint.Attachment1.CFrame
		end
		if part and c0 and c1 then
			local size = part.Size
			measured[key] = { c0 = c0, c1 = c1, width = size.X, height = size.Y, depth = size.Z }
		end
	end
	return MovementPose.rig(measured)
end

-- Writer, joints and measured rig, or nil while the body is incomplete (streaming, non-R15).
local function resolveBody(character)
	local writer = CharacterJointWriter.forCharacter(character)
	local joints = writer:resolve(requests)
	local rig = joints and measure(character, joints)
	if not rig then
		return nil
	end
	-- rev: a new appearance (race, figure) changes sizes and joint offsets without replacing the joints.
	return {
		writer = writer,
		joints = joints,
		rig = rig,
		rev = character:GetAttribute("EldoriaAppearanceRev"),
	}
end

-- False once a joint was replaced (ApplyDescriptionResetAsync) or streamed out, or the appearance changed.
local function intact(character, body)
	if character:GetAttribute("EldoriaAppearanceRev") ~= body.rev then
		return false
	end
	for _, joint in pairs(body.joints) do
		if not joint:IsDescendantOf(character) then
			return false
		end
	end
	return true
end

local function subset(joints, lower)
	local out = {}
	for _, part in ipairs(MovementPose.PARTS) do
		if part.lower == lower then
			out[part.key] = joints[part.key]
		end
	end
	return out
end

-- ========================= Crouch =========================

local function stopCrouch(session)
	local crouch = session.crouch
	session.crouch = nil
	if crouch then
		crouch.body.writer:removeLayer(crouch.upper)
		crouch.body.writer:removeLayer(crouch.lower)
	end
end

local function stopRoll(session)
	local roll = session.roll
	session.roll = nil
	if roll then
		roll.body.writer:removeLayer(roll.layer)
	end
end

local function stopBlock(session)
	local block = session.block
	session.block = nil
	if block then
		block.body.writer:removeLayer(block.layer)
		if block.full then
			block.body.writer:removeLayer(block.full.layer)
		end
	end
end

local function stopRetry(session)
	if session.retryConnection then
		session.retryConnection:Disconnect()
		session.retryConnection = nil
	end
	if session.retryTask then
		task.cancel(session.retryTask)
		session.retryTask = nil
	end
end

local startCrouch
local startBlock

-- A crouch or a weapon guard needs the leg layers.
local function legsWanted(character)
	return character:GetAttribute(SNEAK_ATTRIBUTE) == true or (CharacterJointWriter.stanceOf(character))
end

local function holdsOneHandedSword(character)
	local tool = character:FindFirstChildOfClass("Tool")
	local itemId = tool and tool:GetAttribute(ITEM_ATTRIBUTE)
	return DirectionalMeleeRules.isOneHandedSword(itemId and ItemData.Get(itemId))
end

-- The pose key of a direction attribute ("middle" and the guard "front" show the overhead pose of a sword), or nil.
local function poseKeyOf(character, attribute)
	return DirectionalMeleeRules.guardClipFor(character:GetAttribute(attribute), "sword")
end

-- The guard pose to show, or nil: only with a one-handed sword in the hand (the attribute can outlive the Tool shortly).
local function guardOf(character)
	local direction = poseKeyOf(character, GUARD_DIRECTION_ATTRIBUTE)
	if direction == nil or not GUARDS[direction] then
		return nil
	end
	return if holdsOneHandedSword(character) then direction else nil
end

local function isShielding(character)
	return character:GetAttribute(BLOCK_ATTRIBUTE) == true
end

-- The direction, race and kind ("shield", or "sword" without a shield) of the whole-body block, or nil: today's block (a
-- race without own blocks, no one-handed sword, sneaking). The choice is RaceSwordPoses.blockChoice.
local function fullBlockOf(session)
	local character = session.character
	local raceId = character:GetAttribute(RACE_ATTRIBUTE)
	local kind, direction = RaceSwordPoses.blockChoice(raceId, {
		blockDirection = poseKeyOf(character, BLOCK_DIRECTION_ATTRIBUTE),
		shielding = isShielding(character),
		shieldEquipped = session.shield.equipped,
		guardDirection = poseKeyOf(character, GUARD_DIRECTION_ATTRIBUTE),
		oneHandedSword = holdsOneHandedSword(character),
		sneaking = character:GetAttribute(SNEAK_ATTRIBUTE) == true,
	})
	if kind and BLOCKS[raceId] and BLOCKS[raceId][kind] and BLOCKS[raceId][kind][direction] then
		return direction, raceId, kind
	end
	return nil
end

local function isBlocking(character)
	return isShielding(character) or guardOf(character) ~= nil
end

-- Ends the wait for a complete body unless a crouch, a stance or a block still needs one.
local function releaseRetry(session)
	local character = session.character
	local crouchWaits = not session.crouch and legsWanted(character)
	local blockWaits = not session.block and isBlocking(character)
	if not (character.Parent and (crouchWaits or blockWaits)) then
		stopRetry(session)
	end
end

-- The body is incomplete while sneaking or blocking: try again after new descendants arrived (debounced, no polling).
local function awaitBody(session)
	if session.retryConnection then
		return
	end
	session.retryConnection = session.character.DescendantAdded:Connect(function()
		if session.retryTask then
			return
		end
		session.retryTask = task.delay(RETRY_DELAY, function()
			session.retryTask = nil
			startCrouch(session, 0)
			startBlock(session, 0)
		end)
	end)
end

-- The combat stance may show (crouch: anything with body and gait): standing still on the ground, no roll, no swing that began while walking (its raise does
-- not keep the weapon off the ground for a lower pelvis).
local function standing(session, crouch, humanoid, velocity)
	local swing = crouch.body.writer:swing()
	if session.roll or humanoid.Sit or (swing and swing.moving) then
		return false
	end
	local state = humanoid:GetState().Name
	if NO_STANCE[state] then
		return false
	end
	if
		session.player == Players.LocalPlayer and (AIRBORNE[state] or humanoid.FloorMaterial.Name == "Air")
	then
		return false
	end
	return MovementPose.stanceStill(crouch.gait, velocity.X, velocity.Y, velocity.Z)
end

-- Weight and foot targets of the stance for this frame; false once neither guard nor stance is left.
local function stanceFrame(session, crouch, humanoid, velocity, sneaking, dt)
	local guarded, wanted = crouch.body.writer:stance()
	if not guarded and crouch.stanceWeight <= 0 then
		crouch.stance = nil
		return false
	end
	local still = standing(session, crouch, humanoid, velocity)
	local target = if wanted and still then 1 else 0
	if wanted then
		local former = if crouch.stanceWeight > 0 then crouch.stance else nil
		crouch.stance = MovementPose.approachStance(former, wanted, dt, WEIGHT_TIME)
	end
	if crouch.weight >= 1 then
		crouch.stanceWeight = target -- hidden under the full crouch: no fade, so standing up ends in the stance
	elseif not (sneaking and still) then -- on the way down it stays, the crouch blends out of it
		crouch.stanceWeight = MovementPose.approach(crouch.stanceWeight, target, dt, WEIGHT_TIME)
	end
	return true
end

local function crouchFrame(session, crouch, writing)
	if session.crouch ~= crouch then
		return
	end
	local character = session.character
	local humanoid, root = living(character)
	if not root then
		stopCrouch(session)
		stopRoll(session)
		return
	end
	if not intact(character, crouch.body) then
		stopCrouch(session)
		startCrouch(session, crouch.weight, crouch)
		return
	end
	local now = os.clock()
	local dt = now - crouch.clock
	crouch.clock = now
	local sneaking = character:GetAttribute(SNEAK_ATTRIBUTE) == true
	local velocity, look = root.AssemblyLinearVelocity, root.CFrame.LookVector
	local move = MovementPose.toRootSpace({ x = velocity.X, z = velocity.Z }, { x = look.X, z = look.Z })
	local rig, gait = crouch.body.rig, crouch.gait
	MovementPose.stepRaise(gait, crouch.body.writer:swing(), dt)
	MovementPose.stepGait(rig, gait, move.x, velocity.Y, move.z, dt, session.roll ~= nil)
	local stanceLeft = stanceFrame(session, crouch, humanoid, velocity, sneaking, dt) -- reads the former crouch weight
	crouch.weight = MovementPose.approach(crouch.weight, if sneaking then 1 else 0, dt, WEIGHT_TIME)
	if not sneaking and crouch.weight <= 0 and not stanceLeft then
		stopCrouch(session)
		return
	end
	if writing then
		crouch.pose = MovementPose.solveCrouch(rig, crouch.weight, gait, crouch.stance, crouch.stanceWeight)
	end
end

-- former: the crouch this one continues on replaced joints.
function startCrouch(session, weight, former)
	local character = session.character
	if session.crouch or not character.Parent or not legsWanted(character) then
		releaseRetry(session)
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		stopRetry(session) -- the server clears the attribute only on the next spawn
		return
	end
	local _, root = living(character)
	local body = root and resolveBody(character)
	if not body then
		awaitBody(session)
		return
	end
	local crouch = {
		body = body,
		weight = weight,
		gait = if former then former.gait else MovementPose.newGait(),
		stance = if former then former.stance else nil,
		stanceWeight = if former then former.stanceWeight else 0,
		clock = os.clock(),
	}
	crouch.pose = MovementPose.solveCrouch(body.rig, weight, crouch.gait, crouch.stance, crouch.stanceWeight)
	session.crouch = crouch
	releaseRetry(session)
	local function apply(key, below)
		return MovementPose.applyCrouch(crouch.pose, key, below)
	end
	crouch.upper = body.writer:addLayer({
		order = MovementPose.UPPER_ORDER,
		joints = subset(body.joints, false),
		step = function(writing)
			crouchFrame(session, crouch, writing)
		end,
		skip = function()
			return crouch.pose.upper <= 0
		end,
		apply = apply,
	})
	crouch.lower = body.writer:addLayer({
		order = MovementPose.LOWER_ORDER,
		joints = subset(body.joints, true),
		skip = function()
			return crouch.pose.weight <= 0
		end,
		legs = function()
			return crouch.pose.weight
		end,
		apply = function(key, below)
			local shown = apply(key, below)
			local swing = body.writer:swing()
			if swing and swing.ownsBody and swing.ownLegs > 0 and swing.targets[key] then
				return shown:Lerp(swing.targets[key], swing.ownLegs) -- a clip with legs of its own over the stance
			end
			return shown
		end,
	})
end

-- ========================= Shield block and sword guard =========================

local function shieldShare(session)
	return if session.shield.equipped then 1 else 0
end

-- Orientation of the LowerTorso in root space as the writer composes it in this frame. Without the turn of a roll: chest
-- and arm roll with the body instead of turning against it.
local function pelvisOf(session, body)
	local pelvis = body.writer:composed(body.joints.LowerTorso).Rotation
	return if session.roll then session.roll.frame.root.Rotation:Inverse() * pelvis else pelvis
end

-- The same for the UpperTorso.
local function torsoOf(session, body)
	local torso = pelvisOf(session, body)
	local waist = body.joints.UpperTorso
	return if waist then torso * body.writer:composed(waist).Rotation else torso
end

-- Shown guard pose of the sword arm for a part, on its way from the former one.
local function guardPose(block, key)
	local target = GUARDS[block.direction][key]
	if key == "RightHand" and block.gripTurn then
		target *= CFrame.Angles(math.rad(block.gripTurn), 0, 0) -- the blade stays where the guard was made for
	end
	return if block.former then block.former[key]:Lerp(target, MovementPose.ease(block.turn)) else target
end

-- Turns to another direction from the pose shown now. The last direction stays while the guard fades out.
local function turnGuard(block, direction, dt)
	if direction and block.direction ~= direction then
		if block.direction then
			local shown = {}
			for key in pairs(GUARDS[direction]) do
				shown[key] = guardPose(block, key)
			end
			block.former, block.turn = shown, 0
		end
		block.direction = direction
	end
	if block.former then
		block.turn = MovementPose.slide(block.turn, 1, dt, TURN_TIME)
		if block.turn >= 1 then
			block.former = nil
		end
	end
end

-- A guard belongs to the Tool it was raised with. Another one in the hand takes the arm down first (block.hold), so it does
-- not hold over a bow; if the guard is still up with a new sword it comes back.
local function holdGuard(session, block, guard, dt)
	local tool = session.character:FindFirstChildOfClass("Tool")
	if guard and (block.tool == nil or block.hold <= 0) then
		block.tool = tool
	end
	if tool and tool == block.tool then
		block.gripTurn = tool:GetAttribute(GRIP_TURN_ATTRIBUTE)
	end
	block.hold = MovementPose.slide(block.hold, if tool == block.tool then 1 else 0, dt, DROP_TIME)
end

-- How far the block layer takes a part: the arms share the weight, `side` moves it between them.
local function blockWeight(block, key)
	local side = MovementPose.ease(block.side)
	if MovementPose.isSwordArm(key) then
		return if block.direction then block.weight * side * MovementPose.ease(block.hold) else 0
	end
	return block.weight * (1 - side)
end

-- ----- The Orc's shield block per direction: the whole body, over the plain block -----

local LEG_PARTS = {}
for _, part in ipairs(MovementPose.PARTS) do
	LEG_PARTS[part.key] = part.lower or nil -- the pelvis too
end

-- Shown pose of a part (the UpperTorso in root space), on its way from the former direction.
local function fullPose(full, key)
	local target = BLOCKS[full.race][full.kind][full.direction][key]
	return if full.former then full.former[key]:Lerp(target, MovementPose.ease(full.turn)) else target
end

-- How far the layer as a whole is shown. The shield block fades by its own weight. The sword block (no shield) follows
-- the sword arm of the block layer (guard weight, shield/sword side, Tool hold) and the eligibility `gate`, so it can
-- not outlast or outrun the arm it was raised with.
local function fullShare(block, full)
	if full.kind == "sword" then
		return blockWeight(block, "RightUpperArm") * MovementPose.ease(full.gate)
	end
	return full.weight
end

-- How far the layer takes a part: legs and pelvis only while standing.
local function fullWeight(block, full, key)
	local share = fullShare(block, full)
	return if LEG_PARTS[key] then share * full.legs else share
end

local function addFullLayer(session, block)
	local full, body = block.full, block.body
	full.layer = body.writer:addLayer({
		order = MovementPose.FULL_BLOCK_ORDER,
		joints = body.joints,
		skip = function(key)
			if fullWeight(block, full, key) > 0 then
				return false
			end
			full.ways[key] = nil
			return true
		end,
		legs = function()
			return fullShare(block, full) * full.legs
		end,
		apply = function(key, below)
			local target = fullPose(full, key)
			-- The chest stays on the aim whatever the hips do. The pelvis must never ask for the chest: a cycle.
			if key == "UpperTorso" then
				target = MovementPose.fromRoot(pelvisOf(session, body), target)
			end
			local shown
			shown, full.ways[key] =
				MovementPose.steadyLerp(below, target, fullWeight(block, full, key), full.ways[key])
			return shown
		end,
	})
end

-- Runs in the step of the block, so every reason to start or end the pose (attributes, Tool, shield, race) is seen without
-- an event of its own. The last direction stays while it fades out.
local function fullBlockFrame(session, block, dt)
	local direction, race, kind = fullBlockOf(session)
	local full = block.full
	if not full then
		if not direction then
			return
		end
		full = {
			weight = 0,
			legs = 0,
			gait = MovementPose.newGait(),
			direction = direction,
			race = race,
			kind = kind,
			gate = 0, -- eligibility of the sword block: slides to 1 while it is wanted
			former = nil,
			turn = 1,
			ways = {}, -- [part] = the way round it fades (MovementPose.steadyLerp)
		}
		block.full = full
		addFullLayer(session, block)
	end
	local humanoid, root = living(session.character)
	local velocity, look = root.AssemblyLinearVelocity, root.CFrame.LookVector
	local move = MovementPose.toRootSpace({ x = velocity.X, z = velocity.Z }, { x = look.X, z = look.Z })
	full.gait.air = MovementPose.stepAir(full.gait.air, move.x, velocity.Y, move.z, dt)
	local still = standing(session, { body = block.body, gait = full.gait }, humanoid, velocity)
	local legs = if still then 1 else 0
	full.legs = if full.weight <= 0 then legs else MovementPose.approach(full.legs, legs, dt, WEIGHT_TIME)
	if direction and (direction ~= full.direction or race ~= full.race or kind ~= full.kind) then
		local shown = {}
		for key in pairs(BLOCKS[race][kind][direction]) do
			shown[key] = fullPose(full, key)
		end
		full.former, full.turn, full.direction, full.race, full.kind = shown, 0, direction, race, kind
	end
	if full.former then
		full.turn = MovementPose.slide(full.turn, 1, dt, TURN_TIME)
		if full.turn >= 1 then
			full.former = nil
		end
	end
	full.weight = MovementPose.approach(full.weight, if direction then 1 else 0, dt, WEIGHT_TIME)
	full.gate = MovementPose.slide(full.gate, if direction then 1 else 0, dt, TURN_TIME)
end

local function blockFrame(session, block)
	if session.block ~= block then
		return
	end
	local character = session.character
	if not living(character) then
		stopBlock(session)
		return
	end
	if not intact(character, block.body) then
		stopBlock(session)
		startBlock(session, block.weight, block)
		return
	end
	local now = os.clock()
	local dt = now - block.clock
	block.clock = now
	local shielding, guard = isShielding(character), guardOf(character)
	local blocking = shielding or guard ~= nil
	block.weight = MovementPose.approach(block.weight, if blocking then 1 else 0, dt, WEIGHT_TIME)
	block.share = MovementPose.approach(block.share, shieldShare(session), dt, WEIGHT_TIME)
	if blocking then
		block.side = MovementPose.slide(block.side, if shielding then 0 else 1, dt, TURN_TIME)
	end
	holdGuard(session, block, guard, dt)
	turnGuard(block, guard, dt)
	fullBlockFrame(session, block, dt)
	if not blocking and block.weight <= 0 then
		stopBlock(session)
	end
end

-- former: the block this one continues on replaced joints.
function startBlock(session, weight, former)
	local character = session.character
	if session.block or not character.Parent or not isBlocking(character) then
		releaseRetry(session)
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		stopRetry(session)
		return
	end
	local body = living(character) and resolveBody(character)
	local joined = body and body.joints
	if
		not (
			joined
			and joined.LeftUpperArm
			and joined.LeftLowerArm
			and joined.RightUpperArm
			and joined.RightLowerArm
			and joined.RightHand
		)
	then
		awaitBody(session)
		return
	end
	local joints = {}
	for key, joint in pairs(body.joints) do
		if MovementPose.isBlockPart(key) then
			joints[key] = joint
		end
	end
	local arm = {} -- the race is latched for one block
	for key, pose in pairs(RaceGuard.block(character:GetAttribute(RACE_ATTRIBUTE))) do
		arm[key] = MovementPose.limb(pose)
	end
	local block = {
		body = body,
		weight = weight,
		share = shieldShare(session), -- shield pose (1) or plain raised arm (0) of the left arm
		side = if former then former.side elseif isShielding(character) then 0 else 1, -- shield arm 0, sword arm 1
		direction = if former then former.direction else guardOf(character), -- last guard direction
		former = former and former.former, -- pose the sword arm turns from
		turn = if former then former.turn else 1,
		tool = if former then former.tool else character:FindFirstChildOfClass("Tool"),
		hold = if former then former.hold else 1,
		full = former and former.full, -- the Orc's directional shield block: { weight, legs, gait, direction, former, turn, ways, layer }
		clock = os.clock(),
	}
	session.block = block
	releaseRetry(session)
	block.layer = body.writer:addLayer({
		order = MovementPose.BLOCK_ORDER,
		joints = joints,
		step = function()
			blockFrame(session, block)
		end,
		skip = function(key)
			return blockWeight(block, key) <= 0 -- the sword arm is free behind a shield, the left arm in a sword guard
		end,
		apply = function(key, below)
			local shown = blockWeight(block, key)
			if MovementPose.isSwordArm(key) then
				local target = guardPose(block, key)
				if key == "RightUpperArm" then
					target = MovementPose.fromRoot(torsoOf(session, body), target)
				end
				return below:Lerp(target, shown)
			end
			if block.share <= 0 then
				return MovementPose.applyBlock(shown, key, below)
			end
			local torso = if key == "LeftUpperArm" then torsoOf(session, body) else CFrame.identity
			local target = MovementPose.shieldBlock(arm, torso, key)
			return MovementPose.applyBlock(shown, key, below, target, block.share)
		end,
	})
	if block.full then
		addFullLayer(session, block)
	end
end

-- ========================= Roll =========================

local function rollFrame(session, roll)
	if session.roll ~= roll then
		return
	end
	local t = (os.clock() - roll.startedAt) / roll.duration
	if t >= 1 or not living(session.character) or not intact(session.character, roll.body) then
		stopRoll(session)
		return
	end
	-- The crouch layer steps first (lower order), so this is the pose it puts below the roll in this frame.
	local below = if session.crouch then session.crouch.pose else nil -- the crouch or the combat stance
	roll.frame = MovementPose.roll(roll.body.rig, t, roll.direction, below)
end

-- World direction of the dash: the same inputs as EldoriaDodge for the own character, velocity for the others.
local function latchDirection(session, humanoid, root)
	local look = root.CFrame.LookVector
	local lookXZ = { x = look.X, z = look.Z }
	local move
	if session.player == Players.LocalPlayer then
		local input = humanoid.MoveDirection
		move = { x = input.X, z = input.Z }
	else
		local velocity = root.AssemblyLinearVelocity
		move = MovementPose.remoteMove(velocity.X, velocity.Z)
	end
	return MovementPose.toRootSpace(DodgeDash.dashDirection(move, lookXZ), lookXZ)
end

local function startRoll(session)
	local character = session.character
	local published = DodgeDash.dashDuration(
		character:GetAttribute(UNTIL_ATTRIBUTE),
		workspace:GetServerTimeNow(),
		character:GetAttribute(DURATION_ATTRIBUTE),
		DodgeDash.DEFAULTS.maxDuration,
		DodgeDash.DEFAULTS.staleWindow
	)
	local humanoid, root = living(character)
	if published <= 0 or not humanoid then
		return
	end
	stopRoll(session) -- a newer accepted dodge replaces the old roll
	local body = resolveBody(character)
	if not body then
		return
	end
	local roll = {
		body = body,
		startedAt = os.clock(),
		duration = MovementPose.rollDuration(published),
		direction = latchDirection(session, humanoid, root), -- once per dodge
		frame = MovementPose.roll(body.rig, 0, { x = 0, z = -1 }, nil),
	}
	session.roll = roll
	roll.layer = body.writer:addLayer({
		order = MovementPose.ROLL_ORDER,
		joints = body.joints,
		legs = function()
			return 1
		end,
		step = function()
			rollFrame(session, roll)
		end,
		apply = function(key, below)
			return MovementPose.applyRoll(roll.frame, key, below)
		end,
	})
end

-- ========================= Lifecycle =========================

local function stopPoses(session)
	stopRetry(session)
	stopRoll(session)
	stopBlock(session)
	stopCrouch(session)
end

local function endSession(player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end
	table.clear(session.connections)
	session.shield.disconnect()
	stopPoses(session)
end

local function sequenceOf(character)
	local seq = character:GetAttribute(SEQ_ATTRIBUTE)
	return if type(seq) == "number" and seq == seq then seq else 0
end

local function onCharacter(player, character)
	local previous = sessions[player]
	if previous and previous.character == character then
		return
	end
	endSession(player)
	local session = {
		player = player,
		character = character,
		lastSeq = sequenceOf(character), -- first sight never plays
		connections = {},
		shield = ShieldWatch.watch(character, function() end), -- a running block reads it every frame
	}
	sessions[player] = session
	table.insert(
		session.connections,
		character:GetAttributeChangedSignal(SNEAK_ATTRIBUTE):Connect(function()
			startCrouch(session, 0) -- no-op when not wanted; a running crouch fades by itself
		end)
	)
	table.insert(
		session.connections,
		character.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				startBlock(session, 0) -- the sword can arrive after its guard direction
			end
		end)
	)
	for _, attribute in ipairs({ BLOCK_ATTRIBUTE, GUARD_DIRECTION_ATTRIBUTE }) do
		table.insert(
			session.connections,
			character:GetAttributeChangedSignal(attribute):Connect(function()
				startBlock(session, 0) -- no-op when not blocking; a raised arm lowers by itself
			end)
		)
	end
	table.insert(
		session.connections,
		character:GetAttributeChangedSignal(SEQ_ATTRIBUTE):Connect(function()
			local seq = sequenceOf(character)
			local increased = seq > session.lastSeq
			session.lastSeq = seq -- also follows the server reset
			if increased then
				startRoll(session)
			end
		end)
	)
	-- Streaming can take the model out and bring the same one back; the session lives until the character changes.
	table.insert(
		session.connections,
		character.AncestryChanged:Connect(function()
			if character.Parent == nil then
				stopPoses(session)
			else
				startCrouch(session, 0)
				startBlock(session, 0)
			end
		end)
	)
	startCrouch(session, 0)
	startBlock(session, 0)
end

local function onPlayer(player)
	if playerConnections[player] then
		return
	end
	playerConnections[player] = {
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end),
		player.CharacterRemoving:Connect(function(character)
			local session = sessions[player]
			if session and session.character == character then
				endSession(player)
			end
		end),
	}
	if player.Character then
		onCharacter(player, player.Character)
	end
end

CharacterJointWriter.onStance(function(character)
	for _, session in pairs(sessions) do
		if session.character == character then
			startCrouch(session, 0) -- a weapon guard started
			return
		end
	end
end)
Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(player)
	for _, connection in ipairs(playerConnections[player] or {}) do
		connection:Disconnect()
	end
	playerConnections[player] = nil
	endSession(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
