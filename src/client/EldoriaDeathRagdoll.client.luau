--[[
	Eldoria - player death ragdoll, client part (presentation only, sends nothing). The server disables the
	joints for everyone (EldoriaDeathRagdoll.server); two things can only happen here:
	- own character: this client simulates it, so it releases the joints and caps the speed at once, and hands
	  the crouch / roll offset of the Root joint over to HumanoidRootPart (the pelvis stays where it was);
	- other characters: this client's own crouch / roll offset on their Root joint is cleared, because the
	  replicated root part already contains it.
	Joint Transforms go through the CharacterJointWriter. See docs/MELEE-ANIMATION.md (Death ragdoll).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DeathRagdoll = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("DeathRagdoll"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
if not writerModule then
	warn("[Eldoria] CharacterJointWriter not found; client part of the death ragdoll disabled")
	return
end
local CharacterJointWriter = require(writerModule)

local playerConnections = {} -- [player] = { RBXScriptConnection }
local sessions = {} -- [player] = { character, humanoid?, dead, connections, humanoidConnections }

local function disconnectAll(connections)
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
end

local function endSession(player)
	local session = sessions[player]
	sessions[player] = nil
	if session then
		disconnectAll(session.connections)
		disconnectAll(session.humanoidConnections)
	end
end

local function onDeath(player, session)
	if session.dead then
		return
	end
	session.dead = true
	disconnectAll(session.humanoidConnections)
	local character = session.character
	local function settleRoot(joint)
		CharacterJointWriter.forCharacter(character):settle(joint, CFrame.identity)
	end
	if player == Players.LocalPlayer then
		DeathRagdoll.applyOwned(character, settleRoot)
	else
		local rig = DeathRagdoll.resolve(character)
		if rig then
			settleRoot(rig.rootJoint)
		end
	end
end

-- The Humanoid can arrive after the model (streaming): called again for every new child.
local function hookHumanoid(player, session)
	local humanoid = session.character:FindFirstChildOfClass("Humanoid")
	if session.dead or not humanoid or session.humanoid == humanoid then
		return
	end
	disconnectAll(session.humanoidConnections)
	session.humanoid = humanoid
	if humanoid.Health <= 0 then
		onDeath(player, session)
		return
	end
	-- Whichever comes first, so no Animator frame falls between the death and the hand-over.
	table.insert(
		session.humanoidConnections,
		humanoid.HealthChanged:Connect(function(health)
			if health <= 0 then
				onDeath(player, session)
			end
		end)
	)
	table.insert(
		session.humanoidConnections,
		humanoid.Died:Connect(function()
			onDeath(player, session)
		end)
	)
end

local function onCharacter(player, character)
	if sessions[player] and sessions[player].character == character then
		return
	end
	endSession(player)
	local session = {
		character = character,
		humanoid = nil,
		dead = false,
		connections = {},
		humanoidConnections = {},
	}
	sessions[player] = session
	table.insert(
		session.connections,
		character.ChildAdded:Connect(function()
			hookHumanoid(player, session)
		end)
	)
	hookHumanoid(player, session)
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
			if sessions[player] and sessions[player].character == character then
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
	disconnectAll(playerConnections[player] or {})
	playerConnections[player] = nil
	endSession(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
