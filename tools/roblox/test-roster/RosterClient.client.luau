--!strict
-- Test place only: list of all roster presets by race, a click asks the server for that character. R hides the list.
-- Studio: LocalScript StarterPlayer.StarterPlayerScripts.RosterClient.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local TOGGLE_KEY = Enum.KeyCode.R
local ROW_HEIGHT = 30
local COLOUR_PANEL = Color3.fromRGB(24, 26, 30)
local COLOUR_ROW = Color3.fromRGB(48, 52, 60)
local COLOUR_ACTIVE = Color3.fromRGB(70, 110, 70)
local COLOUR_TEXT = Color3.fromRGB(235, 235, 235)

local player = Players.LocalPlayer
local folder = ReplicatedStorage:WaitForChild("RosterTest")
local manifest = require(folder:WaitForChild("RosterManifest")) :: any
local remote = folder:WaitForChild("RosterSelect") :: RemoteEvent

local gui = Instance.new("ScreenGui")
gui.Name = "RosterGui"
gui.ResetOnSpawn = false

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0, 0.5)
panel.Position = UDim2.new(0, 12, 0.5, 0)
panel.Size = UDim2.new(0, 230, 0.7, 0)
panel.BackgroundColor3 = COLOUR_PANEL
panel.BackgroundTransparency = 0.15
panel.BorderSizePixel = 0
panel.Parent = gui

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -12, 0, ROW_HEIGHT)
status.Position = UDim2.fromOffset(6, 0)
status.BackgroundTransparency = 1
status.Font = Enum.Font.GothamBold
status.TextSize = 14
status.TextColor3 = COLOUR_TEXT
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextTruncate = Enum.TextTruncate.AtEnd
status.Text = `Characters ({TOGGLE_KEY.Name} hides)`
status.Parent = panel

local list = Instance.new("ScrollingFrame")
list.Position = UDim2.fromOffset(6, ROW_HEIGHT)
list.Size = UDim2.new(1, -12, 1, -ROW_HEIGHT - 6)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 8
list.CanvasSize = UDim2.new()
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.ScrollingDirection = Enum.ScrollingDirection.Y
list.Parent = panel

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local order = 0
local function place(item: GuiObject, height: number)
	order += 1
	item.LayoutOrder = order
	item.Size = UDim2.new(1, -12, 0, height)
	item.BorderSizePixel = 0
	item.Parent = list
end

local buttons: { [string]: TextButton } = {}
local names: { [string]: string } = {}
for _, race in manifest.races do
	local header = Instance.new("TextLabel")
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.GothamBold
	header.TextSize = 15
	header.TextColor3 = COLOUR_TEXT
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Text = race.label
	place(header, ROW_HEIGHT)
	for _, preset in race.presets do
		local button = Instance.new("TextButton")
		button.BackgroundColor3 = COLOUR_ROW
		button.Font = Enum.Font.Gotham
		button.TextSize = 14
		button.TextColor3 = COLOUR_TEXT
		button.Text = preset.name
		place(button, ROW_HEIGHT)
		buttons[preset.id] = button
		names[preset.id] = preset.name
		button.Activated:Connect(function()
			status.Text = `{preset.name} ...`
			remote:FireServer(preset.id)
		end)
	end
end

remote.OnClientEvent:Connect(function(current: string?, reason: string?)
	for id, button in buttons do
		button.BackgroundColor3 = if id == current then COLOUR_ACTIVE else COLOUR_ROW
	end
	if reason then
		status.Text = `Not changed: {reason}`
	elseif current then
		status.Text = names[current] or current
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if not processed and input.KeyCode == TOGGLE_KEY then
		panel.Visible = not panel.Visible
	end
end)

-- The engine points the camera at characters it spawns, not at one the server swaps in.
local function follow(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local camera = workspace.CurrentCamera
	if humanoid and camera and player.Character == character then
		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = humanoid :: Humanoid
	end
end
player.CharacterAdded:Connect(follow)
if player.Character then
	task.spawn(follow, player.Character)
end

gui.Parent = player:WaitForChild("PlayerGui")
