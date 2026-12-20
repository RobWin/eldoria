--[[
	Eldoria – Quick-select hotbar (client presentation)
	INTERIM slice toward issue #33. Keys 1-N select a slot, R / F cycle backwards / forwards
	(E is the inventory, the mouse wheel zooms the camera), tap a slot on touch.
	The server owns the state; this script only sends intents and renders what the server syncs.
	The default CoreGui Backpack is disabled because this hotbar replaces it and the server
	auto-assigns every owned Tool; it is re-enabled if the server reports more tools than slots.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local remotes = ReplicatedStorage.Eldoria:WaitForChild("HotbarRemotes")
local selectRemote = remotes:WaitForChild("SelectSlot")
local cycleRemote = remotes:WaitForChild("CycleSlot")
local requestRemote = remotes:WaitForChild("RequestState")
local stateRemote = remotes:WaitForChild("HotbarState")

local player = Players.LocalPlayer

local BG = Color3.fromRGB(35, 30, 25)
local BG_LIGHT = Color3.fromRGB(50, 44, 36)
local ACCENT = Color3.fromRGB(200, 170, 90)
local TEXT = Color3.fromRGB(235, 228, 215)
local TEXT_DIM = Color3.fromRGB(160, 150, 135)

local KEY_CODES = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
	Enum.KeyCode.Nine,
}

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaHotbar"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.Parent = player:WaitForChild("PlayerGui")

local bar = Instance.new("Frame")
bar.Name = "Bar"
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.BackgroundTransparency = 1
bar.Parent = gui
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.Padding = UDim.new(0, 6)
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = bar

local nameLabel = Instance.new("TextLabel")
nameLabel.Name = "SelectedName"
nameLabel.AnchorPoint = Vector2.new(0.5, 1)
nameLabel.BackgroundTransparency = 1
nameLabel.TextColor3 = ACCENT
nameLabel.Font = Enum.Font.GothamBold
nameLabel.Text = ""
nameLabel.Parent = gui

local slotButtons = {}
local current = { size = 0, slots = {}, selected = 0, overflow = false }

local function layoutBar()
	local viewport = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize
		or Vector2.new(1280, 720)
	local base = UserInputService.TouchEnabled and 64 or 54
	local gap = 6
	local count = math.max(current.size, 1)
	-- Shrink so the whole bar fits within 94% of the screen width (small phones).
	local fit = math.floor((viewport.X * 0.94 - gap * (count - 1)) / count)
	local slotSize = math.max(32, math.min(base, fit))
	bar.Size = UDim2.fromOffset(count * slotSize + (count - 1) * gap, slotSize)
	bar.Position = UDim2.new(0.5, 0, 1, -12)
	nameLabel.Size = UDim2.fromOffset(300, 20)
	nameLabel.TextSize = UserInputService.TouchEnabled and 18 or 15
	nameLabel.Position = UDim2.new(0.5, 0, 1, -(slotSize + 18))
	for _, button in ipairs(slotButtons) do
		button.Size = UDim2.fromOffset(slotSize, slotSize)
	end
end

local function render()
	for i, button in ipairs(slotButtons) do
		local itemId = current.slots[i]
		local selected = current.selected == i
		local stroke = button:FindFirstChildOfClass("UIStroke") :: UIStroke
		stroke.Color = selected and ACCENT or TEXT_DIM
		stroke.Thickness = selected and 3 or 1
		button.BackgroundColor3 = selected and BG_LIGHT or BG
		local data = itemId and itemId ~= "" and ItemData.Get(itemId) or nil
		local icon = button:FindFirstChild("Icon") :: Frame
		local label = button:FindFirstChild("Label") :: TextLabel
		icon.Visible = data ~= nil
		label.Visible = data ~= nil
		if data then
			icon.BackgroundColor3 = data.Color
			label.Text = data.Name
		end
	end
	local selectedId = current.slots[current.selected]
	local selectedData = selectedId and selectedId ~= "" and ItemData.Get(selectedId) or nil
	nameLabel.Text = selectedData and selectedData.Name or ""
end

local function rebuild()
	for _, button in ipairs(slotButtons) do
		button:Destroy()
	end
	table.clear(slotButtons)
	for i = 1, current.size do
		local button = Instance.new("TextButton")
		button.Name = "Slot" .. i
		button.LayoutOrder = i
		button.AutoButtonColor = false
		button.BackgroundColor3 = BG
		button.BackgroundTransparency = 0.15
		button.Text = ""
		button.Parent = bar
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = button
		local stroke = Instance.new("UIStroke")
		stroke.Parent = button

		local number = Instance.new("TextLabel")
		number.Name = "Number"
		number.BackgroundTransparency = 1
		number.Position = UDim2.fromOffset(4, 1)
		number.Size = UDim2.fromOffset(16, 14)
		number.Font = Enum.Font.GothamBold
		number.TextSize = 12
		number.TextColor3 = TEXT_DIM
		number.Text = tostring(i)
		number.TextXAlignment = Enum.TextXAlignment.Left
		number.Parent = button

		local icon = Instance.new("Frame")
		icon.Name = "Icon"
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.45)
		icon.Size = UDim2.fromScale(0.4, 0.4)
		icon.BorderSizePixel = 0
		icon.Parent = button

		local label = Instance.new("TextLabel")
		label.Name = "Label"
		label.BackgroundTransparency = 1
		label.AnchorPoint = Vector2.new(0.5, 1)
		label.Position = UDim2.new(0.5, 0, 1, -2)
		label.Size = UDim2.new(1, -4, 0, 12)
		label.Font = Enum.Font.Gotham
		label.TextSize = 10
		label.TextScaled = false
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.TextColor3 = TEXT
		label.Parent = button

		button.Activated:Connect(function()
			selectRemote:FireServer(i)
		end)
		slotButtons[i] = button
	end
	layoutBar()
end

stateRemote.OnClientEvent:Connect(function(newState)
	if type(newState) ~= "table" or type(newState.slots) ~= "table" or type(newState.size) ~= "number" then
		return
	end
	local resized = newState.size ~= current.size
	current = newState
	if resized then
		rebuild()
	end
	-- Hide the default Backpack only while every tool fits on the hotbar.
	pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, newState.overflow == true)
	render()
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	for slot, keyCode in ipairs(KEY_CODES) do
		if input.KeyCode == keyCode and slot <= current.size then
			selectRemote:FireServer(slot)
			return
		end
	end
	-- R/F on keyboard, shoulder buttons on gamepad (replaces the CoreGui Backpack gamepad switching).
	if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonL1 then
		cycleRemote:FireServer(-1)
	elseif input.KeyCode == Enum.KeyCode.F or input.KeyCode == Enum.KeyCode.ButtonR1 then
		cycleRemote:FireServer(1)
	end
end)

local function watchCamera()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutBar)
	end
end
watchCamera()
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	watchCamera()
	layoutBar()
end)

-- The default Backpack stays hidden until the server confirms there is no overflow.
pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, false)
requestRemote:FireServer()
