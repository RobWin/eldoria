--[[
	Eldoria - strafe hips (client presentation only, every player's character). EldoriaMovement turns the character to the
	camera and the stock Animate script only plays forward cycles, so walking sideways looked like walking forward. This
	script turns the hips and legs toward the travel and leaves the chest on the aim. No gameplay value is changed. Joint
	Transforms do not replicate, so each client poses all characters itself from the root velocity, through the one
	CharacterJointWriter per character.

	One layer (StrafeYaw.ORDER 107) on Root and Waist, both or neither: they share one skip condition, and a body without a
	Waist joint gets no yaw. The Waist takes out what THIS layer added to the Root, not the finished Root: the pelvis height
	of the leg IK above (110) must still reach the chest. Arms, head, bow and blade hang on the chest and do not notice.
	The yaw fades out in the air, while seated, climbing or swimming and as far as crouch, combat stance or roll hold the
	legs (writer:legs()). The layer stays while the character lives, because the velocity has no event; standing it writes nothing.

	Backward: the cycle stays Animate's, but on the OWN character its walk and run tracks get a negative speed before each
	animation step (Animate sets a positive one again whenever the walking speed changes), and the positive one back as soon
	as the backpedal, the layer or this script ends. The engine replicates the speed of the own tracks. So on every character the hips are mirrored
	toward backward travel only while its cycle really plays backward; until then they stay straight.
	The chest twist that limits the yaw is read below this layer in every written frame, also while standing (watch).
	The rules are in shared/Eldoria/StrafeYaw. Lune-tested with fakes; what was seen in Studio: docs/MELEE-ANIMATION.md
	(Strafe hips).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local StrafeYaw = require(Eldoria:WaitForChild("StrafeYaw"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
if not writerModule then
	warn("[Eldoria] CharacterJointWriter not found; strafe hips disabled")
	return
end
local CharacterJointWriter = require(writerModule)

local RETRY_DELAY = 0.25
local REQUESTS = {
	{ key = "Root", part = "LowerTorso", joint = "Root" },
	{ key = "Waist", part = "UpperTorso", joint = "Waist" },
}
-- Humanoid states without a walk cycle. As in EldoriaMovementPose, the air is read from the vertical speed; state and floor
-- are trusted for it on the own character only.
local NO_WALK = {
	Climbing = true,
	Swimming = true,
	Seated = true,
	PlatformStanding = true,
	Physics = true,
	Ragdoll = true,
	FallingDown = true,
}
local AIRBORNE = { Jumping = true, Freefall = true }
local CYCLES = { walk = "WalkAnim", run = "RunAnim" } -- the animations of the walk cycle in the stock Animate script

local sessions = {} -- [player] = session of the current character
local playerConnections = {} -- [player] = { RBXScriptConnection }

-- ========================= Walk cycle =========================

local function assetId(animation)
	return string.match(animation.AnimationId, "%d+$")
end

-- The playing walk and run tracks. By the asset too: a replicated track need not keep the name of its Animation.
local function cycleTracks(character, humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return {}
	end
	local animate = character:FindFirstChild("Animate")
	local wanted = {}
	for set, name in pairs(CYCLES) do
		wanted[name] = true
		local folder = animate and animate:FindFirstChild(set)
		local animation = folder and folder:FindFirstChild(name)
		local id = animation and assetId(animation)
		if id then
			wanted[id] = true
		end
	end
	local tracks = {}
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		local animation = track.Animation
		if animation and (wanted[animation.Name] or wanted[assetId(animation) or ""]) then
			table.insert(tracks, track)
		end
	end
	return tracks
end

local function cycleReversed(character, humanoid)
	for _, track in ipairs(cycleTracks(character, humanoid)) do
		if track.Speed < 0 then
			return true
		end
	end
	return false
end

-- Every track this script turned plays forward again: Animate reuses its tracks and only sets their speed when the walking
-- speed changes.
local function restoreCycle(hips)
	for track in pairs(hips.reversed) do
		if track.Speed < 0 then
			track:AdjustSpeed(math.abs(track.Speed))
		end
	end
	table.clear(hips.reversed)
end

-- Own character, before each animation step. Writes only a wrong sign, because every AdjustSpeed replicates.
local function driveCycle(session, hips)
	local humanoid = session.character:FindFirstChildOfClass("Humanoid")
	if not (hips.back and humanoid and humanoid.Health > 0) then
		restoreCycle(hips)
		return
	end
	for _, track in ipairs(cycleTracks(session.character, humanoid)) do
		if track.Speed > 0 then
			hips.reversed[track] = true
			track:AdjustSpeed(-math.abs(track.Speed))
		end
	end
end

-- ========================= Layer =========================

local function living(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if character.Parent and humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
		return humanoid, root
	end
	return nil, nil
end

-- Joint frames in the parent and in the driven part, or nil.
local function jointFrames(joint)
	if joint:IsA("Motor6D") then
		return joint.C0, joint.C1
	elseif joint.Attachment0 and joint.Attachment1 then
		return joint.Attachment0.CFrame, joint.Attachment1.CFrame
	end
	return nil, nil
end

local function stopHips(session)
	local hips = session.hips
	session.hips = nil
	if hips then
		if hips.cycleConnection then
			hips.cycleConnection:Disconnect()
		end
		restoreCycle(hips)
		hips.writer:removeLayer(hips.layer)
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

local startHips

-- The body is incomplete (spawning, streaming): try again after new descendants arrived (debounced, no polling).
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
			startHips(session)
		end)
	end)
end

local function walking(session, humanoid, air)
	local state = humanoid:GetState().Name
	if air > 0 or humanoid.Sit or NO_WALK[state] then
		return false
	end
	local own = session.player == Players.LocalPlayer
	return not (own and (AIRBORNE[state] or humanoid.FloorMaterial.Name == "Air"))
end

local function hipsFrame(session, hips)
	if session.hips ~= hips then
		return
	end
	local character = session.character
	local humanoid, root = living(character)
	if not root then
		stopHips(session)
		startHips(session) -- waits when only the root part is gone; does nothing for a dead or removed character
		return
	end
	if
		character:GetAttribute("EldoriaAppearanceRev") ~= hips.rev -- new joint offsets (race, figure)
		or not (hips.root:IsDescendantOf(character) and hips.waist:IsDescendantOf(character))
	then
		stopHips(session) -- joints replaced (ApplyDescriptionResetAsync) or streamed out
		startHips(session, hips.state)
		return
	end
	local now = os.clock()
	local dt = now - hips.clock
	hips.clock = now
	local velocity, look = root.AssemblyLinearVelocity, root.CFrame.LookVector
	local move = MovementPose.toRootSpace({ x = velocity.X, z = velocity.Z }, { x = look.X, z = look.Z })
	hips.air = MovementPose.stepAir(hips.air, move.x, velocity.Y, move.z, dt)
	local free = if walking(session, humanoid, hips.air) then 1 - hips.writer:legs() else 0
	local reversed = StrafeYaw.backward(hips.state, move.x, move.z, free)
		and cycleReversed(character, humanoid)
	StrafeYaw.step(hips.state, move.x, move.z, dt, free, hips.chest, reversed)
	hips.back = StrafeYaw.backward(hips.state, move.x, move.z, free)
end

-- state: the yaw this layer continues with on replaced joints.
function startHips(session, state)
	local character = session.character
	if session.hips or not character.Parent then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		stopRetry(session)
		return
	end
	local _, root = living(character)
	local writer = CharacterJointWriter.forCharacter(character)
	local joints = root and writer:resolve(REQUESTS)
	local rootC1, waistC0
	if joints then
		local _
		_, rootC1 = jointFrames(joints.Root)
		waistC0 = jointFrames(joints.Waist)
	end
	if not (rootC1 and waistC0) then
		awaitBody(session)
		return
	end
	stopRetry(session)
	local link = StrafeYaw.link(rootC1, waistC0)
	local hips = {
		writer = writer,
		root = joints.Root,
		waist = joints.Waist,
		rev = character:GetAttribute("EldoriaAppearanceRev"),
		state = state or StrafeYaw.new(),
		air = 0,
		clock = os.clock(),
		chest = 0, -- yaw of the chest against the unturned hips, degrees
		back = false, -- the walk cycle should play backward
		reversed = {}, -- [AnimationTrack] = true: got a negative speed here
		cycleConnection = nil,
		below = nil, -- Root below this layer and ...
		turned = nil, -- ... out of it, in this frame
	}
	session.hips = hips
	hips.layer = writer:addLayer({
		order = StrafeYaw.ORDER,
		joints = joints,
		step = function()
			hipsFrame(session, hips)
		end,
		skip = function()
			return hips.state.yaw == 0
		end,
		watch = function(key, below)
			if key == "Waist" then
				hips.chest = StrafeYaw.twist(below)
			end
		end,
		apply = function(key, below)
			if key == "Root" then
				hips.below, hips.turned = below, StrafeYaw.root(hips.state.yaw, below)
				return hips.turned
			end
			writer:composed(joints.Root) -- the joints come in no fixed order: now the Root of this frame is known
			return StrafeYaw.waist(link, hips.below, hips.turned, below)
		end,
	})
	if session.player == Players.LocalPlayer then
		hips.cycleConnection = RunService.PreAnimation:Connect(function()
			driveCycle(session, hips)
		end)
	end
end

-- ========================= Lifecycle =========================

local function endSession(player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	session.connection:Disconnect()
	stopRetry(session)
	stopHips(session)
end

local function onCharacter(player, character)
	local previous = sessions[player]
	if previous and previous.character == character then
		return
	end
	endSession(player)
	local session = { player = player, character = character }
	sessions[player] = session
	-- Streaming can take the model out and bring the same one back; the session lives until the character changes.
	session.connection = character.AncestryChanged:Connect(function()
		if character.Parent == nil then
			stopRetry(session)
			stopHips(session)
		else
			startHips(session)
		end
	end)
	startHips(session)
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

local function offPlayer(player)
	for _, connection in ipairs(playerConnections[player] or {}) do
		connection:Disconnect()
	end
	playerConnections[player] = nil
	endSession(player)
end

Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(offPlayer)
script.Destroying:Connect(function()
	for player in pairs(table.clone(playerConnections)) do
		offPlayer(player)
	end
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
