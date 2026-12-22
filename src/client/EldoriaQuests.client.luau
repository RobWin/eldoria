--[[
	Eldoria – quest log panel (client presentation only, READ-ONLY). Press L to toggle.
	Reads the session-only "QuestLog" player attribute written by the server (vendor Quests,
	Layer 4B) and the Eldoria defs in QuestDefs. Quests auto-start and complete on the server; this
	script fires no remote and only displays. A missing or malformed attribute shows every quest
	as not started. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local QuestDefs = require(Eldoria:WaitForChild("QuestDefs"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))

local player = Players.LocalPlayer

local STATUS_TEXT = { active = "[ ]", ready = "[~]", done = "[x]", pending = "[-]" }

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaQuests"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(360, 420)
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
title.Text = "Quests"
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

local function itemName(itemId)
	local data = ItemData.Get(itemId)
	return data and data.Name
end

local function decodeLog()
	local raw = player:GetAttribute(QuestDefs.LOG_ATTR)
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
	local rows = QuestDefs.view(QuestDefs.Defs, decodeLog(), itemName)
	local done = 0
	for i, row in ipairs(rows) do
		if row.status == "done" then
			done += 1
		end
		local lines = { string.format("%s %s", STATUS_TEXT[row.status] or "[ ]", row.name), row.description }
		for _, objective in ipairs(row.objectives) do
			table.insert(
				lines,
				string.format("  %s (%d/%d)", objective.label, objective.progress, objective.count)
			)
		end
		if row.rewards ~= "" then
			table.insert(lines, "  Reward: " .. row.rewards)
		end
		local label = Instance.new("TextLabel")
		label.LayoutOrder = i
		label.Size = UDim2.new(1, -8, 0, 18 * #lines + 6)
		label.BackgroundColor3 = Color3.fromRGB(44, 38, 34)
		label.BorderSizePixel = 0
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		label.TextWrapped = true
		label.Font = Enum.Font.Gotham
		label.TextSize = 13
		label.TextColor3 = if row.status == "done"
			then Color3.fromRGB(120, 200, 110)
			else Color3.fromRGB(200, 195, 185)
		label.Text = table.concat(lines, "\n")
		label.Parent = list
	end
	title.Text = string.format("Quests (%d/%d)", done, #rows)
end

player:GetAttributeChangedSignal(QuestDefs.LOG_ATTR):Connect(function()
	if panel.Visible then
		render()
	end
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.L then
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
		end
	end
end)
