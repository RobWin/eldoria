--[[
	Eldoria – achievements panel (client presentation only). Press J to toggle.
	Reads the session-only "AchievementState" player attribute written by the server
	(SurvivorCore Achievements, Layer 3c) and the Eldoria defs in AchievementDefs. Unlocking is
	server-authoritative; this script only displays. A missing or malformed attribute shows every
	achievement as locked with no progress. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local AchievementDefs = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("AchievementDefs"))

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaAchievements"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(340, 400)
panel.BackgroundColor3 = Color3.fromRGB(28, 24, 22)
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui
game:GetService("CollectionService"):AddTag(panel, "EldoriaCursorPanel") -- frees the cursor (EldoriaMovement)
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 36)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.fromRGB(230, 200, 110)
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.Text = "Achievements"
title.Parent = panel

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(10, 40)
list.Size = UDim2.new(1, -20, 1, -50)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 6
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.new()
list.Parent = panel
local layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 4)
layout.Parent = list

local function decodeState()
	local raw = player:GetAttribute(AchievementDefs.STATE_ATTR)
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
	return if ok then decoded else nil
end

local function render()
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local rows, unlocked = AchievementDefs.view(AchievementDefs.Defs, decodeState())
	title.Text = string.format("Achievements (%d/%d)", unlocked, #rows)
	for i, row in ipairs(rows) do
		local label = Instance.new("TextLabel")
		label.LayoutOrder = i
		label.Size = UDim2.new(1, -8, 0, 40)
		label.BackgroundColor3 = Color3.fromRGB(44, 38, 34)
		label.BorderSizePixel = 0
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextWrapped = true
		label.Font = Enum.Font.Gotham
		label.TextSize = 13
		label.TextColor3 = if row.unlocked
			then Color3.fromRGB(120, 200, 110)
			else Color3.fromRGB(200, 195, 185)
		label.Text = string.format(
			"%s %s (%d/%d)\n%s",
			if row.unlocked then "[x]" else "[ ]",
			row.name,
			row.progress,
			row.threshold,
			row.description
		)
		label.Parent = list
	end
end

player:GetAttributeChangedSignal(AchievementDefs.STATE_ATTR):Connect(function()
	if panel.Visible then
		render()
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.J then
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
		end
	end
end)
