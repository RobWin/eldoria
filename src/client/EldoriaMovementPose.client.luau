--[[
	Eldoria - visible crouch, dodge roll and shield block (client presentation only, every player's character).
	Reads the server-published character attributes: EldoriaSneaking (crouch as long as it is set), EldoriaBlocking (left
	arm with the shield raised as long as it is set) and EldoriaDodgeSeq (one
	roll per increase; Until/Duration gate freshness and length like the dash in EldoriaDodge). Nothing is sent
	to the server and no gameplay value is changed. Joint Transforms do not replicate, so each client poses all
	characters itself through the one CharacterJointWriter per character (forCharacter).

	Layers: crouch upper body (order 50, under the melee swing), crouch root and legs (110, over it; solved once per
	frame in the step of the upper layer, sneak walk from the replicated root velocity, shallower during a deep swing),
	block arm (150), roll (200). The pose maths is in shared/Eldoria/MovementPose; bodies are measured each time a layer starts.
	The roll is VISUAL ONLY: it lasts 0.4 - 0.6 s, longer than the 0.35 s i-frames and the 0.25 s dash.
	Death stops the layers without restoring the upright pose (writer rule); EldoriaDeathRagdoll takes over.
	Non-R15 bodies (missing joints) are skipped. Studio-checked on one local avatar only; the deeper crouch is not Studio-checked. See docs/MELEE-ANIMATION.md.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local DodgeDash = require(Eldoria:WaitForChild("DodgeDash"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
if not writerModule then
	warn("[Eldoria] CharacterJointWriter not found; crouch and roll poses disabled")
	return
end
local CharacterJointWriter = require(writerModule)

local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local BLOCK_ATTRIBUTE = "EldoriaBlocking"
local SEQ_ATTRIBUTE = "EldoriaDodgeSeq"
local UNTIL_ATTRIBUTE = "EldoriaDodgeUntil"
local DURATION_ATTRIBUTE = "EldoriaDodgeDuration"
local WEIGHT_TIME = 0.07 -- smoothing time constants, seconds
local RETRY_DELAY = 0.25

local requests = {}
for _, part in ipairs(MovementPose.PARTS) do
	table.insert(requests, { key = part.key, part = part.key, joint = part.joint, optional = part.optional })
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
	return { writer = writer, joints = joints, rig = rig }
end

-- False once a joint was replaced (ApplyDescriptionResetAsync) or streamed out.
local function intact(character, body)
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

-- Ends the wait for a complete body unless a crouch or a block still needs one.
local function releaseRetry(session)
	local character = session.character
	local crouchWaits = not session.crouch and character:GetAttribute(SNEAK_ATTRIBUTE) == true
	local blockWaits = not session.block and character:GetAttribute(BLOCK_ATTRIBUTE) == true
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

local function crouchFrame(session, crouch, writing)
	if session.crouch ~= crouch then
		return
	end
	local character = session.character
	local _, root = living(character)
	if not root then
		stopCrouch(session)
		stopRoll(session)
		return
	end
	if not intact(character, crouch.body) then
		stopCrouch(session)
		startCrouch(session, crouch.weight, crouch.gait)
		return
	end
	local now = os.clock()
	local dt = now - crouch.clock
	crouch.clock = now
	local sneaking = character:GetAttribute(SNEAK_ATTRIBUTE) == true
	crouch.weight = MovementPose.approach(crouch.weight, if sneaking then 1 else 0, dt, WEIGHT_TIME)
	if not sneaking and crouch.weight <= 0 then
		stopCrouch(session)
		return
	end
	local velocity, look = root.AssemblyLinearVelocity, root.CFrame.LookVector
	local move = MovementPose.toRootSpace({ x = velocity.X, z = velocity.Z }, { x = look.X, z = look.Z })
	local rig, gait = crouch.body.rig, crouch.gait
	MovementPose.stepRaise(gait, crouch.body.writer:swing(), dt)
	MovementPose.stepGait(rig, gait, move.x, velocity.Y, move.z, dt, session.roll ~= nil)
	if writing then
		crouch.pose = MovementPose.solveCrouch(rig, crouch.weight, gait)
	end
end

function startCrouch(session, weight, gait)
	local character = session.character
	if session.crouch or not character.Parent or character:GetAttribute(SNEAK_ATTRIBUTE) ~= true then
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
	local crouch = { body = body, weight = weight, gait = gait or MovementPose.newGait(), clock = os.clock() }
	crouch.pose = MovementPose.solveCrouch(body.rig, weight, crouch.gait)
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
		apply = apply,
	})
	crouch.lower = body.writer:addLayer({
		order = MovementPose.LOWER_ORDER,
		joints = subset(body.joints, true),
		apply = apply,
	})
end

-- ========================= Shield block =========================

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
		startBlock(session, block.weight)
		return
	end
	local now = os.clock()
	local blocking = character:GetAttribute(BLOCK_ATTRIBUTE) == true
	block.weight =
		MovementPose.approach(block.weight, if blocking then 1 else 0, now - block.clock, WEIGHT_TIME)
	block.clock = now
	if not blocking and block.weight <= 0 then
		stopBlock(session)
	end
end

function startBlock(session, weight)
	local character = session.character
	if session.block or not character.Parent or character:GetAttribute(BLOCK_ATTRIBUTE) ~= true then
		releaseRetry(session)
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		stopRetry(session)
		return
	end
	local body = living(character) and resolveBody(character)
	if not (body and body.joints.LeftUpperArm and body.joints.LeftLowerArm) then
		awaitBody(session)
		return
	end
	local joints = {}
	for key, joint in pairs(body.joints) do
		if MovementPose.isBlockPart(key) then
			joints[key] = joint
		end
	end
	local block = { body = body, weight = weight, clock = os.clock() }
	session.block = block
	releaseRetry(session)
	block.layer = body.writer:addLayer({
		order = MovementPose.BLOCK_ORDER,
		joints = joints,
		step = function()
			blockFrame(session, block)
		end,
		apply = function(key, below)
			return MovementPose.applyBlock(block.weight, key, below)
		end,
	})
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
	local below = if session.crouch then session.crouch.pose else nil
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
	}
	sessions[player] = session
	table.insert(
		session.connections,
		character:GetAttributeChangedSignal(SNEAK_ATTRIBUTE):Connect(function()
			startCrouch(session, 0) -- no-op when not sneaking; a running crouch fades by itself
		end)
	)
	table.insert(
		session.connections,
		character:GetAttributeChangedSignal(BLOCK_ATTRIBUTE):Connect(function()
			startBlock(session, 0) -- no-op when not blocking; a raised arm lowers by itself
		end)
	)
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
