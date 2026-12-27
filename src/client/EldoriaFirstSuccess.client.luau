--[[
	Eldoria - starter mission "Erster Erfolg" (issue #443), client presentation only.
	Reads the player attribute EldoriaMissionStep ("guard", "chest", "done") that the server sets on the local player
	only for the mission of that player, and shows one objective line and, at "done", a short "Erfolg!" banner.
	Both sit in the free band of the run panel (UiLayout.RUN_PANEL_TOP, 52 px high); the text wraps and scales down
	inside its box, so nothing is cut off. On touch devices UiLayout.missionLayout keeps clear of the run chip at the
	right edge. Texts come from the Loc catalog. No input is needed and nothing is sent. Without the attribute nothing
	is shown and nothing runs.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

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

local function boxed(name: string): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = Color3.fromRGB(20, 18, 16)
	frame.BackgroundTransparency = 0.25
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame
	return frame
end

-- A label that wraps and scales down inside its box instead of being cut off.
local function makeLabel(parent: Instance, name: string, maxText: number, minText: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(240, 220, 160)
	label.TextWrapped = true
	label.TextScaled = true
	label.Parent = parent
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxText
	limit.MinTextSize = minText
	limit.Parent = label
	return label
end

local line = boxed("Objective")
local lineText = makeLabel(line, "Text", UiLayout.MISSION_OBJECTIVE_TEXT, 10)
lineText.Size = UDim2.new(1, -12, 1, -4)
lineText.Position = UDim2.fromOffset(6, 2)

local banner = boxed("Banner")
local bannerTitle = makeLabel(banner, "Title", UiLayout.MISSION_TITLE_TEXT, 12)
local bannerDetail = makeLabel(banner, "Detail", UiLayout.MISSION_DETAIL_TEXT, 9)
bannerDetail.Font = Enum.Font.GothamMedium

local shownFor = 0

local function text(key: string): string
	return (Loc.format(key, nil, player.LocaleId) or key)
end

-- The run chip (EldoriaExpedition, DeviceSafeInsets) sits at the right edge; this GUI uses the default insets, whose
-- right edge is never left of the device-safe one, so a zero offset only reserves more room than needed.
local function layout()
	local view = UiLayout.missionLayout(gui.AbsoluteSize.X, UserInputService.TouchEnabled, 0)
	local function place(frame: Frame, rect: UiLayout.Rect)
		frame.Position = UDim2.fromOffset(rect.x, rect.y)
		frame.Size = UDim2.fromOffset(rect.w, rect.h)
	end
	place(line, view.objective)
	place(banner, view.banner)
	bannerTitle.Position = UDim2.fromOffset(6, 2)
	bannerTitle.Size = UDim2.new(1, -12, 0, view.titleHeight)
	bannerDetail.Position = UDim2.fromOffset(6, 2 + view.titleHeight)
	bannerDetail.Size = UDim2.new(1, -12, 1, -(4 + view.titleHeight))
end

local function refreshGui()
	gui.Enabled = line.Visible or banner.Visible
end

local function render()
	local step = player:GetAttribute(STEP_ATTRIBUTE)
	local key = FirstSuccessRules.objectiveKey(step)
	line.Visible = key ~= nil
	if key then
		lineText.Text = text(key)
	end
	if step == "done" then
		shownFor += 1
		local mine = shownFor
		bannerTitle.Text = text("mission.first.success")
		bannerDetail.Text = text("mission.first.success_detail")
		banner.Visible = true
		task.delay(BANNER_SECONDS, function()
			if shownFor == mine then
				banner.Visible = false
				refreshGui()
			end
		end)
	end
	layout()
	refreshGui()
end

player:GetAttributeChangedSignal(STEP_ATTRIBUTE):Connect(render)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
render()
