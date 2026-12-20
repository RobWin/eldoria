--[[
	Eldoria – Race Selection Screen
	Shown once when the player joins. Choose Elf, Human, Dwarf, or Orc.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceData = require(ReplicatedStorage.Eldoria.RaceData)
local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)
local Remotes = ReplicatedStorage.Eldoria.Remotes

local player = Players.LocalPlayer

local BG = Color3.fromRGB(25, 22, 18)
local PANEL = Color3.fromRGB(40, 35, 28)
local ACCENT = Color3.fromRGB(200, 170, 90)
local TEXT = Color3.fromRGB(235, 228, 215)
local TEXT_DIM = Color3.fromRGB(160, 150, 135)

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaRaceSelect"
gui.ResetOnSpawn = false
gui.DisplayOrder = 10
gui.Parent = player:WaitForChild("PlayerGui")

local overlay = Instance.new("Frame")
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = BG
overlay.BackgroundTransparency = 0.25
overlay.Visible = false
overlay.Parent = gui

-- Returning players with a saved race skip the selection screen.
-- Wait briefly for the server to report whether a saved race exists.
task.spawn(function()
	local deadline = os.clock() + 8
	while player:GetAttribute("HasSavedRace") == nil and os.clock() < deadline do
		task.wait(0.1)
	end
	if player:GetAttribute("HasSavedRace") then
		gui:Destroy()
	else
		overlay.Visible = true
	end
end)

local title = Instance.new("TextLabel")
title.AnchorPoint = Vector2.new(0.5, 0)
title.Position = UDim2.new(0.5, 0, 0, 40)
title.Size = UDim2.fromOffset(600, 50)
title.BackgroundTransparency = 1
title.Text = "Choose Your Path"
title.TextColor3 = ACCENT
title.Font = Enum.Font.GothamBold
title.TextSize = 36
title.Parent = overlay

local subtitle = Instance.new("TextLabel")
subtitle.AnchorPoint = Vector2.new(0.5, 0)
subtitle.Position = UDim2.new(0.5, 0, 0, 92)
subtitle.Size = UDim2.fromOffset(600, 24)
subtitle.BackgroundTransparency = 1
subtitle.Text = "Who walks the realms of Eldoria?"
subtitle.TextColor3 = TEXT_DIM
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 16
subtitle.Parent = overlay

local chosen = false

local raceColors = {
	Elf = Color3.fromRGB(120, 200, 140),
	Human = Color3.fromRGB(110, 140, 190),
	Dwarf = Color3.fromRGB(140, 105, 70),
	Orc = Color3.fromRGB(110, 140, 85),
}

local order = { "Elf", "Human", "Dwarf", "Orc" }
local buttonWidth = 200
local spacing = 30

for i, raceId in ipairs(order) do
	local race = RaceData.Get(raceId)
	local card = Instance.new("TextButton")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	-- center the cards around the middle of the screen using pixel offsets
	local offset = (i - (#order + 1) / 2) * (buttonWidth + spacing)
	card.Position = UDim2.new(0.5, offset, 0.5, 20)
	card.Size = UDim2.fromOffset(buttonWidth, 330)
	card.BackgroundColor3 = PANEL
	card.Text = ""
	card.AutoButtonColor = true
	card.Parent = overlay
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card
	local stroke = Instance.new("UIStroke")
	stroke.Color = raceColors[raceId]
	stroke.Thickness = 2
	stroke.Transparency = 0.4
	stroke.Parent = card

	-- Live 3D preview of the dressed race rig
	local preview = Instance.new("ViewportFrame")
	preview.Name = "Preview"
	preview.AnchorPoint = Vector2.new(0.5, 0)
	preview.Position = UDim2.new(0.5, 0, 0, 14)
	preview.Size = UDim2.fromOffset(172, 200)
	preview.BackgroundColor3 = Color3.fromRGB(30, 27, 22)
	preview.BackgroundTransparency = 0.2
	preview.Parent = card
	local previewCorner = Instance.new("UICorner")
	previewCorner.CornerRadius = UDim.new(0, 10)
	previewCorner.Parent = preview
	local previewStroke = Instance.new("UIStroke")
	previewStroke.Color = raceColors[raceId]
	previewStroke.Thickness = 2
	previewStroke.Transparency = 0.5
	previewStroke.Parent = preview

	local cam = Instance.new("Camera")
	cam.FieldOfView = 40

	cam.Parent = preview
	preview.CurrentCamera = cam

	task.spawn(function()
		local ok, rig = pcall(function()
			local desc = Instance.new("HumanoidDescription")
			local r = Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
			CreatureFactory.ApplyRaceAppearance(r, raceId)
			return r
		end)
		if ok and rig and preview.Parent then
			rig:PivotTo(CFrame.new(0, 0, 0))
			local bounds, size = rig:GetBoundingBox()
			local center = bounds.Position
			local distance = math.max(size.Y, size.X * 1.18)
				/ (2 * math.tan(math.rad(cam.FieldOfView / 2)))
				* 1.16
			cam.CFrame =
				CFrame.lookAt(center + Vector3.new(distance * 0.18, distance * 0.05, -distance), center)
			rig.Parent = preview
		end
	end)

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Position = UDim2.fromOffset(10, 224)
	nameLabel.Size = UDim2.new(1, -20, 0, 26)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = race.Name
	nameLabel.TextColor3 = TEXT
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 18
	nameLabel.Parent = card

	local descLabel = Instance.new("TextLabel")
	descLabel.Position = UDim2.fromOffset(12, 252)
	descLabel.Size = UDim2.new(1, -24, 0, 41)
	descLabel.BackgroundTransparency = 1
	descLabel.Text = race.Description
	descLabel.TextColor3 = TEXT_DIM
	descLabel.Font = Enum.Font.Gotham
	descLabel.TextSize = 13
	descLabel.TextWrapped = true
	descLabel.Parent = card

	local pickLabel = Instance.new("TextLabel")
	pickLabel.AnchorPoint = Vector2.new(0.5, 1)
	pickLabel.Position = UDim2.new(0.5, 0, 1, -14)
	pickLabel.Size = UDim2.new(1, -20, 0, 20)
	pickLabel.BackgroundTransparency = 1
	pickLabel.Text = "Choose"
	pickLabel.TextColor3 = ACCENT
	pickLabel.Font = Enum.Font.GothamBold
	pickLabel.TextSize = 13
	pickLabel.Parent = card

	card.MouseButton1Click:Connect(function()
		if chosen then
			return
		end
		chosen = true
		Remotes.SelectRace:FireServer(raceId)
		for _i2 = 1, 8 do
			overlay.BackgroundTransparency += 0.1
			task.wait(0.03)
		end
		gui:Destroy()
	end)
end
