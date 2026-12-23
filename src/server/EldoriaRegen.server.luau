--[[
	Eldoria – health regeneration (Layer 5A, server, Eldoria-owned).

	Health refills by itself only in the hub (PlaceConfig healthRegen). In a realm and in the sandbox only
	items heal (HealingService), and hunger and thirst have no effect on health there. The Roblox default
	script is removed in every place.

	Replaces the Roblox default character "Health" script (1% of MaxHealth per second): on every
	spawn the default script is disabled and destroyed (also if it is inserted after the
	character), and in the hub this script heals each living character once per second by
	Adapter.regenStep(Health, MaxHealth, dt, Adapter.regenFactor(Hunger, Thirst)).
	regenFactor is always between Adapter.REGEN_MIN_FACTOR (both needs empty) and 1.0 (both needs
	at or above Adapter.REGEN_COMFORT), so hunger and thirst only slow healing; they never stop it
	and never cause damage (owner decision "start gently").

	Reads the Hunger / Thirst player attributes published by the vendor survival-stat system
	(booted by Port.startSurvival in EldoriaServer); missing attributes count as fed. Writes
	only Humanoid.Health, up to the current maximum; the race system owns the maximum. Dead
	humanoids are skipped. Connections are dropped when a player leaves. No remotes.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Adapter = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("SurvivorCoreAdapter"))

local placeBoot =
	require(ReplicatedStorage.Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId)

local TICK_SECONDS = 1
local HUNGER = Adapter.SURVIVAL_STATS[1].name
local THIRST = Adapter.SURVIVAL_STATS[2].name

local watched = {} -- [player] = { characterAdded, childAdded? }

local function stripDefaultHealth(child)
	if child.Name == "Health" and child:IsA("BaseScript") then
		child.Enabled = false
		child:Destroy()
	end
end

local function onCharacter(player, character)
	local entry = watched[player]
	if not entry then
		return
	end
	if entry.childAdded then
		entry.childAdded:Disconnect()
	end
	for _, child in ipairs(character:GetChildren()) do
		stripDefaultHealth(child)
	end
	entry.childAdded = character.ChildAdded:Connect(stripDefaultHealth)
end

local function onPlayer(player)
	if watched[player] then
		return
	end
	local entry = {}
	watched[player] = entry
	entry.characterAdded = player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	if player.Character then
		onCharacter(player, player.Character)
	end
end

Players.PlayerRemoving:Connect(function(player)
	local entry = watched[player]
	watched[player] = nil
	if entry then
		entry.characterAdded:Disconnect()
		if entry.childAdded then
			entry.childAdded:Disconnect()
		end
	end
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
Players.PlayerAdded:Connect(onPlayer)

if not placeBoot.healthRegen then
	return -- the strip above stays connected
end

local function regenerate(player, dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid:GetState() == Enum.HumanoidStateType.Dead then
		return
	end
	local health = humanoid.Health
	local factor = Adapter.regenFactor(player:GetAttribute(HUNGER), player:GetAttribute(THIRST))
	local nextHealth = Adapter.regenStep(health, humanoid.MaxHealth, dt, factor)
	if type(nextHealth) == "number" and nextHealth > health then
		humanoid.Health = nextHealth
	end
end

local last = os.clock()
while true do
	task.wait(TICK_SECONDS)
	local now = os.clock()
	local dt = now - last
	last = now
	for player in pairs(watched) do
		if player.Parent then
			local ok, err = pcall(regenerate, player, dt)
			if not ok then
				warn("[Eldoria] regeneration failed for " .. player.Name .. ": " .. tostring(err))
			end
		end
	end
end
