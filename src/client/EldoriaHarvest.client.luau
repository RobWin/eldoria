--[[
	Eldoria - harvest feedback (client presentation only).
	1. SurvivorCore Harvesting fires HarvestResult to the harvesting player after every accepted or blocked hit.
	   Eldoria already shows "+N item" through its own Notify remote, so this listener only connects (no unhandled
	   remote event) and draws nothing.
	2. Harvest animation: when the server runs with the ServerStorage switch EldoriaHarvestAnims, it sets on the
	   character of every ACCEPTED harvest hit the attribute EldoriaHarvestType (item type of the node) and then the
	   counter EldoriaHarvestSeq (Port.announceHarvest). Every client, the harvester too, plays the procedural clip of
	   shared/Eldoria/AnimationRegistry when it sees the counter CHANGE (the value at stream-in or respawn is only
	   remembered). The clip is written as ONE layer through the character's shared CharacterJointWriter, over the
	   movement poses and under the melee swing, bow and throw layers (those win on the same joints). No prediction:
	   the own animation also waits for the server. Nothing is sent. Without the switch the attributes never appear.
	Cadence: hits come about every 0.45 s, clips are longer; a cue with another harvest id restarts at once, the same id is
	ignored until the run reached 90% of its duration. Blend in/out via AnimationRegistry.blendWeight.
	A running clip ends at its last key, on death and when the character leaves the world; a new count restarts it.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- Created by the server (vendor systems/Harvesting.luau start); absent if the server port failed.
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
	local resultRemote = remotes and remotes:WaitForChild("HarvestResult", 30)
	if resultRemote then
		resultRemote.OnClientEvent:Connect(function(_payload) end)
	else
		warn("[Eldoria] SurvivorCore HarvestResult remote not found.")
	end
end)

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local AnimationRegistry = require(Eldoria:WaitForChild("AnimationRegistry"))
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local PoseSample = require(Eldoria:WaitForChild("PoseSample"))
local SwingObserver = require(Eldoria:WaitForChild("SwingObserver"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
if not writerModule then
	warn("[Eldoria] CharacterJointWriter not found; harvest animations are not shown")
	return
end
local CharacterJointWriter = require(writerModule)

local TYPE_ATTRIBUTE = AnimationRegistry.HARVEST_TYPE_ATTRIBUTE
local SEQ_ATTRIBUTE = AnimationRegistry.HARVEST_SEQ_ATTRIBUTE

local sessions = {} -- [character] = { cue, run, connections }
local playerConnections = {} -- [player] = { RBXScriptConnection }
local characterOf = {} -- [player] = character with a session

local function toCFrame(pose)
	return CFrame.new(pose.x, pose.y, pose.z)
		* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

local function isLiving(character)
	local humanoid = character.Parent and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function inRange(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	local camera = Workspace.CurrentCamera
	return camera ~= nil
		and root ~= nil
		and SwingObserver.inRange((root.Position - camera.CFrame.Position).Magnitude)
end

local function stopRun(session)
	local run = session.run
	if run then
		session.run = nil
		run.writer:removeLayer(run.layer)
	end
end

local function jointRequests(parts)
	local requests = {}
	for _, partName in ipairs(parts) do
		for _, part in ipairs(MovementPose.PARTS) do
			if part.key == partName then
				table.insert(
					requests,
					{ key = part.key, part = part.key, joint = part.joint, optional = true }
				)
			end
		end
	end
	return requests
end

local function play(character, session)
	local id = AnimationRegistry.harvestId(character:GetAttribute(TYPE_ATTRIBUTE))
	-- hits come faster than the clips: the same clip is not restarted before 90% of it ran, another one at once
	if not AnimationRegistry.shouldRestart(session.run, id, os.clock()) then
		return
	end
	stopRun(session)
	if not isLiving(character) or not inRange(character) then
		return
	end
	local entry = AnimationRegistry.get(id)
	local clip = AnimationRegistry.clip(id)
	if not entry or not clip then
		return
	end
	local duration = AnimationRegistry.duration(clip)
	local writer = CharacterJointWriter.forCharacter(character)
	local joints = writer:resolve(jointRequests(AnimationRegistry.parts(clip)))
	if not joints or next(joints) == nil then
		return
	end
	local parts = {}
	for part in pairs(joints) do
		table.insert(parts, part)
	end
	local run =
		{ id = id, duration = duration, writer = writer, startedAt = os.clock(), samples = {}, weight = 0 }
	run.layer = writer:addLayer({
		order = entry.priority,
		tag = "harvest",
		joints = joints,
		step = function()
			if not isLiving(character) then
				stopRun(session)
				return
			end
			local elapsed = os.clock() - run.startedAt
			if elapsed >= duration then
				stopRun(session)
				return
			end
			run.weight = AnimationRegistry.blendWeight(elapsed, duration)
			table.clear(run.samples)
			for _, sample in ipairs(PoseSample.keyframes(clip.keyframes, parts, elapsed)) do
				run.samples[sample.part] = sample
			end
		end,
		skip = function(part)
			return run.samples[part] == nil
		end,
		apply = function(part, below)
			local sample = run.samples[part]
			local under = PoseSample.fromComponents(below:GetComponents())
			local from = if sample.fromNeutral then under else sample.from
			local to = if sample.toNeutral then under else sample.to
			local target = toCFrame(PoseSample.lerp(from, to, sample.alpha))
			return below:Lerp(target, run.weight) -- short blend in and out over the layer below
		end,
	})
	if run.layer then
		session.run = run
	end
end

local function endSession(player)
	local character = characterOf[player]
	characterOf[player] = nil
	local session = character and sessions[character]
	if not session then
		return
	end
	sessions[character] = nil
	stopRun(session)
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end
end

local function onCharacter(player, character)
	if characterOf[player] == character then
		return
	end
	endSession(player)
	local session = { cue = AnimationRegistry.newCue(character:GetAttribute(SEQ_ATTRIBUTE)), run = nil }
	sessions[character] = session
	characterOf[player] = character
	session.connections = {
		character:GetAttributeChangedSignal(SEQ_ATTRIBUTE):Connect(function()
			if AnimationRegistry.observeCue(session.cue, character:GetAttribute(SEQ_ATTRIBUTE)) then
				play(character, session)
			end
		end),
		character.AncestryChanged:Connect(function()
			if character.Parent == nil then
				stopRun(session) -- streamed out; the session stays until the character is removed
			end
		end),
	}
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
			if characterOf[player] == character then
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
