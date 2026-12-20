--[[
	Eldoria – SurvivorCore Layer 2 melee input (client presentation only).
	Always active: SurvivorCore Combat is the permanent melee path (no feature flags).
	The client only REQUESTS a swing: on Tool.Activated of an equipped Eldoria
	Tool (one that carries the server-set _ItemId attribute) it fires SurvivorCore's CombatSwing
	remote. The server (vendor systems/Combat.luau) validates the weapon, cooldown, range and line
	of sight and decides the hit. Hit feedback (flash, numbers, vignette, hitstop) lives in
EldoriaHitFeedback.client.luau.
	Vendor client modules (CombatInput, ToolEquip) stay unmapped. Runtime behaviour is UNVERIFIED.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Created by the server (vendor shared/Remotes.luau); absent if the server port failed to start.
local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local swingRemote = remotes and remotes:WaitForChild("CombatSwing", 30)
local resultRemote = remotes and remotes:WaitForChild("CombatResult", 30)
if not swingRemote or not resultRemote then
	warn("[Eldoria] SurvivorCore combat remotes not found – melee input disabled.")
	return
end

local player = Players.LocalPlayer
local wired = setmetatable({}, { __mode = "k" }) -- [tool] = true

local function wireTool(tool)
	if wired[tool] or not tool:IsA("Tool") then
		return
	end
	wired[tool] = true
	tool.Activated:Connect(function()
		if tool:GetAttribute("_ItemId") == nil then
			return
		end
		-- Swing animation: the default Animate script plays "toolslash" when a toolanim
		-- StringValue appears on the Tool (client-local presentation only).
		local anim = Instance.new("StringValue")
		anim.Name = "toolanim"
		anim.Value = "Slash"
		anim.Parent = tool
		swingRemote:FireServer()
	end)
end

local function onCharacter(character)
	for _, child in ipairs(character:GetChildren()) do
		wireTool(child)
	end
	character.ChildAdded:Connect(wireTool)
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	onCharacter(player.Character)
end
