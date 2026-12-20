--[[
	Eldoria – SurvivorCore Layer 2 melee input (client presentation only).
	Always active: SurvivorCore Combat is the permanent melee path (no feature flags).
	The client only REQUESTS a swing: on Tool.Activated of an equipped Eldoria
	Tool (one that carries the server-set _ItemId attribute) it fires SurvivorCore's CombatSwing
	remote. The server (vendor systems/Combat.luau) validates the weapon, cooldown, range and line
	of sight and decides the hit. CombatResult only drives a minimal hit marker.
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

-- Minimal feedback: a short "Hit" marker near the screen centre.
local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaCombatFeedback"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local marker = Instance.new("TextLabel")
marker.AnchorPoint = Vector2.new(0.5, 0.5)
marker.Position = UDim2.fromScale(0.5, 0.45)
marker.Size = UDim2.fromOffset(80, 24)
marker.BackgroundTransparency = 1
marker.Font = Enum.Font.GothamBold
marker.TextSize = 18
marker.TextColor3 = Color3.fromRGB(235, 200, 120)
marker.TextStrokeTransparency = 0.4
marker.Text = "Hit"
marker.Visible = false
marker.Parent = gui

local shownAt = 0
resultRemote.OnClientEvent:Connect(function(payload)
	if type(payload) ~= "table" or payload.source ~= "melee" or payload.hit ~= true then
		return
	end
	local stamp = os.clock()
	shownAt = stamp
	marker.Visible = true
	task.delay(0.3, function()
		if shownAt == stamp then
			marker.Visible = false
		end
	end)
end)
