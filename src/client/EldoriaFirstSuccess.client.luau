--[[
	Eldoria - starter mission "Erster Erfolg" (issue #443), client presentation only.
	Reads the player attribute EldoriaMissionStep ("guard", "chest", "exit", "exit_far") that the server sets on the local
	player only for the mission of that player, and shows an objective card (objective, a sub-line, a hint for the input
	device in use) and, right after the loot, a short "Erfolg!" banner before the exit objective. The attribute
	EldoriaMissionResult (an item id, set by the server only for a real extraction) shows the result card for a while.
	Only one of the three is visible at a time; all sit in the free band of the run panel (UiLayout.RUN_PANEL_TOP, 52 px high); the text wraps and scales down
	inside its box, so nothing is cut off. On touch devices UiLayout.missionLayout keeps clear of the run chip at the
	right edge. Texts come from the Loc catalog. No input is needed and nothing is sent. Without the attribute nothing
	is shown and nothing runs.

	Also here: the sample mood (SampleMood). While the character is near the hand-built start area
	workspace.VierReiche.StartSample (only in the place; centre = its SampleSpot_Start part) and the run has begun and
		the atmosphere controller is ready (attribute EldoriaAtmosphereReady), a sunny look is written at the last
	render priority and the sky applier shows "Morning" (attribute EldoriaSampleMood on the local player); the
	original values come back when the character leaves. Without that area nothing is done.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local FirstSuccessRules = require(Eldoria:WaitForChild("FirstSuccessRules"))
local FirstSuccessConfig = require(Eldoria:WaitForChild("FirstSuccessConfig"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local UiLayout = require(Eldoria:WaitForChild("UiLayout"))
local SampleMood = require(script.Parent:WaitForChild("SampleMood"))

local STEP_ATTRIBUTE = "EldoriaMissionStep"
local RESULT_ATTRIBUTE = "EldoriaMissionResult"
local BANNER_SECONDS = 6
local RESULT_SECONDS = 20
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

-- A card fills the band: a title and two smaller lines (UiLayout.missionCard).
type Card = { frame: Frame, title: TextLabel, sub: TextLabel, last: TextLabel }

local function makeCard(name: string): Card
	local frame = boxed(name)
	local card = {
		frame = frame,
		title = makeLabel(frame, "Title", UiLayout.MISSION_OBJECTIVE_TEXT, 9),
		sub = makeLabel(frame, "Sub", UiLayout.MISSION_DETAIL_TEXT, 8),
		last = makeLabel(frame, "Last", UiLayout.MISSION_DETAIL_TEXT, 8),
	}
	card.sub.Font = Enum.Font.GothamMedium
	card.last.Font = Enum.Font.GothamMedium
	card.last.TextColor3 = Color3.fromRGB(215, 210, 200)
	return card
end

local objective = makeCard("Objective")
local result = makeCard("Result")

local banner = boxed("Banner")
local bannerTitle = makeLabel(banner, "Title", UiLayout.MISSION_TITLE_TEXT, 12)
local bannerDetail = makeLabel(banner, "Detail", UiLayout.MISSION_DETAIL_TEXT, 9)
bannerDetail.Font = Enum.Font.GothamMedium

local bannerUp = false
local bannerTurn = 0
local resultUp = false
local resultTurn = 0
-- The step found at the start is no news: a script that runs again (respawn) shows the objective, not the banner again.
local lastStep: any = player:GetAttribute(STEP_ATTRIBUTE)

local function text(key: string, args: any?): string
	return (Loc.format(key, args, player.LocaleId) or key)
end

local function device(): string
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Touch then
		return "touch"
	elseif preferred == Enum.PreferredInput.Gamepad then
		return "gamepad"
	end
	return "mouse"
end

-- The run chip (EldoriaExpedition, DeviceSafeInsets) sits at the right edge; this GUI uses the default insets, whose
-- right edge is never right of the device-safe one, so a zero offset only reserves more room than needed.
local function layout()
	local view = UiLayout.missionLayout(gui.AbsoluteSize.X, UserInputService.TouchEnabled, 0)
	local band = view.banner
	local rows = UiLayout.missionCard(band.w)
	for _, frame in ipairs({ objective.frame, result.frame, banner }) do
		frame.Position = UDim2.fromOffset(band.x, band.y)
		frame.Size = UDim2.fromOffset(band.w, band.h)
	end
	local function place(label: TextLabel, row: { y: number, h: number }?)
		label.Visible = row ~= nil
		if row then
			label.Position = UDim2.fromOffset(6, row.y)
			label.Size = UDim2.new(1, -12, 0, row.h)
		end
	end
	for _, card in ipairs({ objective, result }) do
		place(card.title, rows.title)
		place(card.sub, rows.sub)
		place(card.last, rows.last)
	end
	bannerTitle.Position = UDim2.fromOffset(6, 2)
	bannerTitle.Size = UDim2.new(1, -12, 0, view.titleHeight)
	bannerDetail.Position = UDim2.fromOffset(6, 2 + view.titleHeight)
	bannerDetail.Size = UDim2.new(1, -12, 1, -(4 + view.titleHeight))
end

-- Texts and visibility from the current state; starts no timer.
local function refresh()
	local step = player:GetAttribute(STEP_ATTRIBUTE)
	local key = FirstSuccessRules.objectiveKey(step)
	if key then
		local subKey = FirstSuccessRules.subKey(step)
		local hintKey = FirstSuccessRules.hintKey(step, device())
		objective.title.Text = text(key)
		objective.sub.Text = if subKey then text(subKey) else ""
		objective.last.Text = if hintKey then text(hintKey) else ""
	end
	result.frame.Visible = resultUp
	banner.Visible = bannerUp and not resultUp
	objective.frame.Visible = key ~= nil and not bannerUp and not resultUp
	gui.Enabled = resultUp or bannerUp or key ~= nil
	layout()
end

local function stepChanged()
	local step = player:GetAttribute(STEP_ATTRIBUTE)
	local afterLoot = step == "exit" or step == "exit_far"
	if afterLoot and lastStep ~= step then
		bannerTurn += 1
		local mine = bannerTurn
		bannerTitle.Text = text("mission.first.success")
		bannerDetail.Text = text("mission.first.success_detail")
		bannerUp = true
		task.delay(BANNER_SECONDS, function()
			if bannerTurn == mine then
				bannerUp = false
				refresh()
			end
		end)
	elseif not afterLoot then
		bannerTurn += 1
		bannerUp = false -- the run ended: nothing is claimed any more
	end
	lastStep = step
	refresh()
end

local function resultChanged()
	local itemId = player:GetAttribute(RESULT_ATTRIBUTE)
	resultTurn += 1
	resultUp = type(itemId) == "string"
	if resultUp then
		local mine = resultTurn
		result.title.Text =
			text("mission.first.result", { item = Loc.itemName(itemId :: string, nil, player.LocaleId) })
		result.sub.Text = text("mission.first.result_pending")
		result.last.Text = text("mission.first.result_next")
		task.delay(RESULT_SECONDS, function()
			if resultTurn == mine then
				resultUp = false
				refresh()
			end
		end)
	end
	refresh()
end

player:GetAttributeChangedSignal(STEP_ATTRIBUTE):Connect(stepChanged)
player:GetAttributeChangedSignal(RESULT_ATTRIBUTE):Connect(resultChanged)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
stepChanged()
resultChanged()

-- Sample mood: lazy lookup of the start area (content streams), cached by SampleMood once found.
local SAMPLE_ATTRIBUTE = "EldoriaSampleMood"
local mood = SampleMood.new({
	runBegun = function(): boolean
		-- The run has begun and RegionAtmosphere captured its light base (so it never captures sample values).
		return type(player:GetAttribute("ExpeditionState")) == "string"
			and player:GetAttribute("EldoriaAtmosphereReady") == true
	end,
	position = function(): Vector3?
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	end,
	lookup = function(): Vector3?
		-- The centre is the Start marker part (the bounding-box centre of the model is far away from it).
		local realm = workspace:FindFirstChild("VierReiche")
		local area = realm and realm:FindFirstChild(FirstSuccessConfig.SAMPLE_MODEL)
		local start = area and area:FindFirstChild(FirstSuccessConfig.SAMPLE_START)
		return if start and start:IsA("BasePart") then start.Position else nil
	end,
	now = os.clock,
	find = function(class: string): Instance?
		if class == "Atmosphere" then
			return Lighting:FindFirstChildOfClass("Atmosphere")
		elseif class == "Clouds" then
			return workspace.Terrain:FindFirstChildOfClass("Clouds")
		end
		return Lighting
	end,
	color = function(r: number, g: number, b: number): Color3
		return Color3.fromRGB(r, g, b)
	end,
	createGrade = function()
		local effect = Instance.new("ColorCorrectionEffect")
		effect.Name = "EldoriaSampleGrade"
		effect.Saturation = 0.05
		effect.Contrast = 0.03
		effect.TintColor = Color3.new(1, 1, 1)
		effect.Parent = Lighting
		return {
			destroy = function()
				effect:Destroy()
			end,
		}
	end,
	bind = function(step: () -> ()): () -> ()
		RunService:BindToRenderStep("EldoriaSampleMood", Enum.RenderPriority.Last.Value, step)
		return function()
			RunService:UnbindFromRenderStep("EldoriaSampleMood")
		end
	end,
	onActive = function(active: boolean)
		player:SetAttribute(SAMPLE_ATTRIBUTE, if active then true else nil)
	end,
})
RunService.Heartbeat:Connect(mood.poll)
script.Destroying:Once(mood.stop)
