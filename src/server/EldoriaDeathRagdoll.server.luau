--[[
	Eldoria - player death ragdoll, server part: on Humanoid.Died the AnimationConstraints of the R15 body are
	disabled and the body parts collide, which replicates to everyone. Presentation only: loot, death drop
	and respawn stay in EldoriaServer (hookDeath) and do not depend on the order of the Died handlers.
	Rules and whitelist: shared/Eldoria/DeathRagdoll. See docs/MELEE-ANIMATION.md (Death ragdoll).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DeathRagdoll = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("DeathRagdoll"))

local playerConnections = {} -- [player] = { RBXScriptConnection }
local deaths = {} -- [player] = { character, connection? } of the current character

local function unhook(player)
	local death = deaths[player]
	deaths[player] = nil
	if death and death.connection then
		death.connection:Disconnect()
	end
end

local function ragdoll(character)
	local ok, err = pcall(DeathRagdoll.apply, character)
	if not ok then
		warn("[Eldoria] Death ragdoll: " .. tostring(err))
	end
end

local function hook(player, character)
	local current = deaths[player]
	if current and current.character == character then
		return
	end
	unhook(player)
	local death = { character = character, connection = nil }
	deaths[player] = death
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not humanoid or deaths[player] ~= death then
		return -- left or respawned during the wait
	end
	humanoid.BreakJointsOnDeath = false
	if humanoid.Health <= 0 then
		ragdoll(character)
		return
	end
	death.connection = humanoid.Died:Once(function()
		death.connection = nil
		ragdoll(character)
	end)
end

local function onPlayer(player)
	if playerConnections[player] then
		return
	end
	playerConnections[player] = {
		player.CharacterAdded:Connect(function(character)
			hook(player, character)
		end),
		player.CharacterRemoving:Connect(function(character)
			if deaths[player] and deaths[player].character == character then
				unhook(player)
			end
		end),
	}
	if player.Character then
		task.spawn(hook, player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(player)
	for _, connection in ipairs(playerConnections[player] or {}) do
		connection:Disconnect()
	end
	playerConnections[player] = nil
	unhook(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
