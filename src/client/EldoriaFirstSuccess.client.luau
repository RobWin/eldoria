--[[
	Eldoria - starter mission "Erster Erfolg" (issue #443), client presentation only.
	Reads the player attribute EldoriaMissionStep ("guard", "chest", "done") that the server sets on the local player
	only for the mission of that player, and shows one objective line and, at "done", a short "Erfolg!" banner.
	Texts come from the Loc catalog. No input is needed and nothing is sent: it reads the same with mouse, gamepad
	and touch (large text, no button). Without the attribute nothing is shown and nothing runs.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local FirstSuccessRules = require(Eldoria:WaitForChild("FirstSuccessRules"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local UiLayout = require(Eldoria:WaitForChild("UiLayout"))

local STEP_ATTRIBUTE = "EldoriaMissionStep"
local BANNER_SECONDS = 6
local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaFirstSuccess"
gui.ResetOnSpawn = false
gui.DisplayOrder = -1
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local function makeLabel(name: string, position: UDim2, size: UDim2, textSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = position
	label.Size = size
	label.BackgroundColor3 = Color3.fromRGB(20, 18, 16)
	label.BackgroundTransparency = 0.25
	label.BorderSizePixel = 0
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(240, 220, 160)
	label.TextSize = textSize
	label.TextWrapped = true
	label.Visible = false
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = label
	return label
end

-- Below the run panel and the exit progress at the top centre.
local line = makeLabel(
	"Objective",
	UDim2.new(0.5, 0, 0, UiLayout.EXIT_PROGRESS_TOP + UiLayout.EXIT_PROGRESS_HEIGHT + 8),
	UDim2.fromOffset(340, 34),
	18
)
local banner = makeLabel("Banner", UDim2.fromScale(0.5, 0.28), UDim2.fromOffset(420, 96), 30)

local shownFor = 0

local function text(key: string): string
	return (Loc.format(key, nil, player.LocaleId) or key)
end

local function refreshGui()
	gui.Enabled = line.Visible or banner.Visible
end

local function render()
	local step = player:GetAttribute(STEP_ATTRIBUTE)
	local key = FirstSuccessRules.objectiveKey(step)
	line.Visible = key ~= nil
	if key then
		line.Text = text(key)
	end
	if step == "done" then
		shownFor += 1
		local mine = shownFor
		banner.Text = text("mission.first.success") .. "\n" .. text("mission.first.success_detail")
		banner.Visible = true
		task.delay(BANNER_SECONDS, function()
			if shownFor == mine then
				banner.Visible = false
				refreshGui()
			end
		end)
	end
	refreshGui()
end

player:GetAttributeChangedSignal(STEP_ATTRIBUTE):Connect(render)
render()
