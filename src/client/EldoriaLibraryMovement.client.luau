--[[
	Eldoria - library movement animations (client presentation only, every player's character, not enemies). Plays the
	registered movement.* clips (shared/Eldoria/AnimationRegistry) in place of the stock Animate pose. Off unless the Workspace
	attribute EldoriaLibraryMovement is true (mirrored by the server from ServerStorage); off, no layer exists.
	Joint Transforms do not replicate, so each client poses all characters itself from the root velocity.

	One layer (MovementClips.ORDER 35, the lowest) per character, for as long as it lives and the switch is on. The Animator
	still plays Animate below it: that keeps the walk cycle EldoriaStrafe turns around, and it is what shows as soon as this
	layer fades out. It fades out for a track that is not Animate's movement, sneaking, block and guard, a melee swing,
	bow, crossbow, staff and throwable spear, states without a walk cycle, and beyond the view distance.
	The right arm is left to Animate and the weapon guard while any Tool is held.

	Tracks, Tool and joints are looked at again every SCAN_INTERVAL and after AnimationPlayed or a Tool change, not in every
	frame. Clip choice, speed and weights: shared/Eldoria/MovementClips. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local AnimationRegistry = require(Eldoria:WaitForChild("AnimationRegistry"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local MovementClips = require(Eldoria:WaitForChild("MovementClips"))
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local PoseSample = require(Eldoria:WaitForChild("PoseSample"))
local RaceData = require(Eldoria:WaitForChild("RaceData"))
local RangedWeapon = require(Eldoria:WaitForChild("RangedWeapon"))
local SpearThrow = require(Eldoria:WaitForChild("SpearThrow"))
local SwingObserver = require(Eldoria:WaitForChild("SwingObserver"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
local cycleModule = script.Parent:WaitForChild("WalkCycle", 10)
if not (writerModule and cycleModule) then
	warn("[Eldoria] CharacterJointWriter or WalkCycle not found; library movement disabled")
	return
end
local CharacterJointWriter = require(writerModule)
local WalkCycle = require(cycleModule)

local SWITCH = MovementClips.SWITCH_ATTRIBUTE
local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local BLOCK_ATTRIBUTE = "EldoriaBlocking"
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir"
local RACE_ATTRIBUTE = "RaceId"
local ITEM_ATTRIBUTE = "_ItemId"
local REVISION_ATTRIBUTE = "EldoriaAppearanceRev"
local SCAN_INTERVAL = 0.1 -- seconds
local RETRY_DELAY = 0.25
-- Humanoid states without a walk cycle, as in EldoriaMovementPose.
local NO_STANCE = {
	Climbing = true,
	Swimming = true,
	Seated = true,
	PlatformStanding = true,
	Physics = true,
	Ragdoll = true,
	FallingDown = true,
}

local requests = {}
for _, part in ipairs(MovementPose.PARTS) do
	table.insert(requests, { key = part.key, part = part.key, joint = part.joint, optional = part.optional })
end

local sessions = {} -- [player] = session of the current character
local playerConnections = {} -- [player] = { RBXScriptConnection }

-- ========================= Clips =========================

local clips = nil -- [id] = { duration, speed }
local tracks = nil -- [id][part] = { times, keys, frames }; shared by all characters

-- Loads the clips once, on the first use. False when one is missing.
local function loadClips()
	if clips then
		return true
	end
	local info, byId = {}, {}
	for _, id in ipairs(MovementClips.IDS) do
		local entry, clip = AnimationRegistry.get(id), AnimationRegistry.clip(id)
		local duration = if clip then AnimationRegistry.duration(clip) else 0
		if not (entry and duration > 0) then
			warn("[Eldoria] movement clip " .. id .. " not found; library movement disabled")
			return false
		end
		info[id] = { duration = duration, speed = entry.speed }
		local parts = {}
		for _, keyframe in ipairs(clip.keyframes) do
			for part, pose in pairs(keyframe.poses) do
				local track = parts[part]
				if not track then
					track = { times = {}, keys = {}, frames = {} }
					parts[part] = track
				end
				table.insert(track.times, keyframe.time)
				table.insert(track.keys, keyframe)
				table.insert(
					track.frames,
					CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0) * MovementPose.limb(pose)
				)
			end
		end
		byId[id] = parts
	end
	clips, tracks = info, byId
	return true
end

local function sample(track, time)
	local index, way = MovementClips.locate(track.times, time)
	if way <= 0 then
		return track.frames[index]
	end
	local key = track.keys[index]
	return track.frames[index]:Lerp(track.frames[index + 1], PoseSample.ease(key.easing, key.direction, way))
end

-- The clips of a motion blended by their weights, or nil when none keys the part.
local function posed(motion, part)
	local value, total = nil, 0
	for _, id in ipairs(MovementClips.IDS) do
		local weight = motion.weights[id]
		local track = if weight > 0 then tracks[id][part] else nil
		if track then
			total += weight
			local frame = sample(track, MovementClips.time(motion, id))
			value = if value then value:Lerp(frame, weight / total) else frame
		end
	end
	return value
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

local function visible(session, root)
	if session.player == Players.LocalPlayer then
		return true
	end
	local camera = Workspace.CurrentCamera
	return camera ~= nil and SwingObserver.inRange((root.Position - camera.CFrame.Position).Magnitude)
end

local function isRanged(tool)
	local itemId = tool:GetAttribute(ITEM_ATTRIBUTE)
	local item = itemId and ItemData.Get(itemId)
	return item ~= nil
		and (
			RangedWeapon.isRanged(item.weaponType)
			or item.weaponType == "staff"
			or SpearThrow.canThrow(item)
		)
end

local function stopLayer(session)
	local run = session.run
	session.run = nil
	if run then
		for _, connection in ipairs(run.connections) do
			connection:Disconnect()
		end
		run.writer:removeLayer(run.layer)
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

local startLayer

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
			startLayer(session)
		end)
	end)
end

-- False once joints were replaced (ApplyDescriptionResetAsync), streamed out or got a new appearance.
local function intact(character, run)
	if character:GetAttribute(REVISION_ATTRIBUTE) ~= run.rev then
		return false
	end
	for _, joint in pairs(run.joints) do
		if not joint:IsDescendantOf(character) then
			return false
		end
	end
	return true
end

local function scan(character, humanoid, run)
	local tool = character:FindFirstChildOfClass("Tool")
	run.tool = tool ~= nil
	run.ranged = tool ~= nil and isRanged(tool)
	run.foreign = WalkCycle.foreign(character, humanoid)
	run.reversed = WalkCycle.reversed(character, humanoid)
	local race = RaceData.Get(character:GetAttribute(RACE_ATTRIBUTE) or "")
	run.base = MovementClips.baseSpeed(race and race.WalkSpeedMult)
end

local function yields(character, humanoid, run)
	return run.foreign
		or run.ranged
		or humanoid.Sit
		or NO_STANCE[humanoid:GetState().Name] == true
		or character:GetAttribute(SNEAK_ATTRIBUTE) == true
		or character:GetAttribute(BLOCK_ATTRIBUTE) == true
		or character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= nil
		or run.writer:swing() ~= nil
end

local function layerFrame(session, run)
	if session.run ~= run then
		return
	end
	local character = session.character
	local humanoid, root = living(character)
	if not root then
		stopLayer(session)
		startLayer(session) -- waits when only the root part is gone; does nothing for a dead or removed character
		return
	end
	local now = os.clock()
	local dt = now - run.clock
	run.clock = now
	local motion = session.motion
	local shown = visible(session, root)
	if not shown and motion.weight <= 0 then
		return
	end
	if now >= run.scanAt then
		run.scanAt = now + SCAN_INTERVAL
		if not intact(character, run) then
			stopLayer(session)
			startLayer(session)
			return
		end
		scan(character, humanoid, run)
	end
	local velocity = root.AssemblyLinearVelocity
	run.air = MovementPose.stepAir(run.air, velocity.X, velocity.Y, velocity.Z, dt)
	MovementClips.step(motion, {
		dt = dt,
		speed = math.sqrt(velocity.X * velocity.X + velocity.Z * velocity.Z),
		vertical = velocity.Y,
		base = run.base,
		airborne = run.air > 0,
		reversed = run.reversed,
		yield = not shown or yields(character, humanoid, run),
		tool = run.tool,
	})
end

function startLayer(session)
	local character = session.character
	if session.run or not character.Parent or Workspace:GetAttribute(SWITCH) ~= true or not loadClips() then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		stopRetry(session)
		return
	end
	local _, root = living(character)
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local writer = CharacterJointWriter.forCharacter(character)
	local joints = root and animator and writer:resolve(requests)
	if not joints then
		awaitBody(session)
		return
	end
	stopRetry(session)
	session.motion = session.motion or MovementClips.new(clips) -- replaced joints continue the motion
	local motion = session.motion
	local run = {
		writer = writer,
		joints = joints,
		rev = character:GetAttribute(REVISION_ATTRIBUTE),
		air = 0,
		clock = os.clock(),
		scanAt = 0, -- 0: look in the next frame
	}
	local function rescan()
		run.scanAt = 0
	end
	run.connections = {
		animator.AnimationPlayed:Connect(rescan),
		character.ChildAdded:Connect(rescan),
		character.ChildRemoved:Connect(rescan),
	}
	session.run = run
	run.layer = writer:addLayer({
		order = MovementClips.ORDER,
		joints = joints,
		step = function()
			layerFrame(session, run)
		end,
		skip = function(part)
			return MovementClips.share(motion, part) <= 0
		end,
		apply = function(part, below)
			local target = posed(motion, part)
			return if target then below:Lerp(target, MovementClips.share(motion, part)) else below
		end,
	})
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
	stopLayer(session)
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
			stopLayer(session)
		else
			startLayer(session)
		end
	end)
	startLayer(session)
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

local function onSwitch()
	local on = Workspace:GetAttribute(SWITCH) == true
	for _, session in pairs(sessions) do
		if on then
			startLayer(session)
		else
			stopRetry(session)
			stopLayer(session)
			session.motion = nil
		end
	end
end

local switchConnection = Workspace:GetAttributeChangedSignal(SWITCH):Connect(onSwitch)
Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(offPlayer)
script.Destroying:Connect(function()
	switchConnection:Disconnect()
	for player in pairs(table.clone(playerConnections)) do
		offPlayer(player)
	end
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
