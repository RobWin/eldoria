--[[
	Eldoria – quest log window (client presentation only, READ-ONLY). The action "quests" (L, see InputMap) toggles.
	Reads the session-only "QuestLog" player attribute written by the server (vendor Quests,
	Layer 4B) and the Eldoria defs in QuestDefs. Quests auto-start and complete on the server; this
	script sends nothing to the server and only displays. A missing or malformed attribute shows every quest
	as not started.
	Look (issue #2): ornate window and parchment cards (UiFrames nine-slice art), progress bars and reward icons.
	QuestDefs.view returns finished English strings, so it only supplies status and progress; names, descriptions,
	objective verbs and item names are looked up by quest id in Loc (en and de) and fall back to the defs text.
	Rendering: seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen.
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local QuestDefs = require(Eldoria:WaitForChild("QuestDefs"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local UiKit = require(script.Parent:WaitForChild("UiKit"))
local UiFrames = require(script.Parent:WaitForChild("UiFrames"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))

local player = Players.LocalPlayer

local WIDTH, HEIGHT = 520, 600 -- design size; the UIScale fits it to the screen
local GOLD = Color3.fromRGB(230, 196, 106)
local INK = Color3.fromRGB(58, 38, 20) -- text on parchment
local GOOD = Color3.fromRGB(52, 120, 40)
local BUTTON_TEXT = Color3.fromRGB(255, 243, 212)
local CARD_INSET = 22 -- the parchment margins at card size
local VERBS = { kill = true, craft = true, gather = true, use = true, build = true, clear = true }

local function L(key, args)
	return Loc.format(key, args, player.LocaleId)
end

-- Text of a Loc key in the player's language, or `fallback` when the key does not exist.
local function localised(key, fallback, args)
	return L(key, args) or fallback
end

local function itemName(itemId)
	local data = ItemData.Get(itemId)
	return Loc.itemName(itemId, data and data.Name, player.LocaleId)
end

-- Name of an objective target: an item name, else the quest target text, else the id with spaces.
local function targetName(target)
	if ItemData.Get(target) then
		return itemName(target)
	end
	return L("quests.target." .. target) or QuestDefs.displayName(target)
end

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaQuests"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.Name = "QuestPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(WIDTH, HEIGHT)
panel.BackgroundTransparency = 1
panel.BorderSizePixel = 0
panel.Active = true -- clicks on the window do not reach the world
panel.Visible = false
panel.Parent = gui
CollectionService:AddTag(panel, "EldoriaCursorPanel") -- frees the cursor (EldoriaMovement)

local scale = Instance.new("UIScale")
scale.Parent = panel
local function fit()
	local camera = Workspace.CurrentCamera
	local view = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local topLeft, bottomRight = GuiService:GetGuiInset()
	local height = view.Y - topLeft.Y - bottomRight.Y
	scale.Scale = math.clamp(math.min(view.X * 0.96 / WIDTH, height * 0.9 / HEIGHT), 0.4, 1)
end

local function text(parent, name, position, size, value, textSize, rgb, zIndex)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = textSize
	label.TextColor3 = rgb
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextWrapped = true
	label.Text = value
	label.ZIndex = zIndex
	label.Parent = parent
	return label
end

-- Window art below the banner, then the banner with the title.
local windowFrame = UiFrames.image({
	parent = panel,
	name = "WindowFrame",
	kind = "window",
	size = UDim2.fromOffset(WIDTH, HEIGHT - 50),
	position = UDim2.fromOffset(0, 50),
	zIndex = 1,
})
if windowFrame == nil then
	panel.BackgroundTransparency = 0
	panel.BackgroundColor3 = Color3.fromRGB(28, 24, 22)
end
UiFrames.image({
	parent = panel,
	name = "TitleBanner",
	kind = "banner",
	size = UDim2.fromOffset(400, 70),
	position = UDim2.fromOffset((WIDTH - 400) / 2, 0),
	zIndex = 4,
})
local title = text(panel, "Title", UDim2.fromOffset(110, 8), UDim2.fromOffset(300, 44), "", 26, GOLD, 5)
title.Font = Enum.Font.Fondamento
title.TextXAlignment = Enum.TextXAlignment.Center
title.TextYAlignment = Enum.TextYAlignment.Center
title.TextWrapped = false
title.TextStrokeTransparency = 0.5

local list = Instance.new("ScrollingFrame")
list.Name = "QuestList"
list.Position = UDim2.fromOffset(52, 108)
list.Size = UDim2.fromOffset(WIDTH - 104, HEIGHT - 108 - 98)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 6
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.new()
list.ZIndex = 2
list.Parent = panel
local layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 8)
layout.Parent = list

local empty =
	text(panel, "Empty", UDim2.fromOffset(60, 120), UDim2.fromOffset(WIDTH - 120, 30), "", 15, GOLD, 3)
empty.Visible = false

local closeButton = Instance.new("TextButton")
closeButton.Name = "Close"
closeButton.Size = UDim2.fromOffset(150, 42)
closeButton.Position = UDim2.fromOffset((WIDTH - 150) / 2, HEIGHT - 86)
closeButton.BackgroundColor3 = Color3.fromRGB(58, 50, 41)
closeButton.BorderSizePixel = 0
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 15
closeButton.TextColor3 = BUTTON_TEXT
closeButton.ZIndex = 5
closeButton.Parent = panel
UiFrames.behind(closeButton, "button")

local function decodeLog()
	local raw = player:GetAttribute(QuestDefs.LOG_ATTR)
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
	return if ok then decoded else nil
end

-- Removes every card of the previous render (each card holds all of its own instances).
local function clearCards()
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function objectiveLabel(objective)
	local verb = if VERBS[objective.type] then objective.type else "other"
	return localised(
		"quests.verb." .. verb,
		(objective.type or "") .. " " .. objective.target,
		{ target = targetName(objective.target) }
	)
end

-- One parchment card. def = the QuestDefs entry, row = the QuestDefs.view row (status and progress).
local function card(index, def, row, width)
	local name = localised("quests." .. def.id .. ".name", row.name)
	local description = localised("quests." .. def.id .. ".desc", row.description)
	local descLines = math.max(1, math.ceil(#description * 7.2 / (width - 2 * CARD_INSET - 8)))
	local descHeight = descLines * 17
	local objectiveCount = #row.objectives
	local rewards = if type(def.rewards) == "table" then def.rewards else {}
	local height = CARD_INSET
		+ 28
		+ descHeight
		+ 6
		+ objectiveCount * 34
		+ (if #rewards > 0 then 46 else 0)
		+ CARD_INSET
		- 4
	local frame = Instance.new("Frame")
	frame.Name = "Card_" .. def.id
	frame.LayoutOrder = index
	frame.Size = UDim2.fromOffset(width, height)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = 2
	frame.Parent = list
	local paper = UiFrames.image({
		parent = frame,
		name = "Paper",
		kind = "parchment",
		size = UDim2.fromScale(1, 1),
		pixelSize = Vector2.new(width, height),
		zIndex = 1,
	})
	if paper == nil then
		frame.BackgroundTransparency = 0
		frame.BackgroundColor3 = Color3.fromRGB(226, 205, 160)
	end
	local done = row.status == "done"
	local heading = text(
		frame,
		"QuestName",
		UDim2.fromOffset(CARD_INSET, CARD_INSET - 6),
		UDim2.fromOffset(width - 2 * CARD_INSET - 100, 26),
		(if done then "✓ " else "") .. name,
		19,
		if done then GOOD else INK,
		3
	)
	heading.Font = Enum.Font.Fondamento
	heading.TextWrapped = false
	local status = text(
		frame,
		"Status",
		UDim2.new(1, -CARD_INSET - 100, 0, CARD_INSET - 3),
		UDim2.fromOffset(100, 18),
		L("quests.status." .. row.status) or row.status,
		12,
		if done then GOOD else INK,
		3
	)
	status.TextXAlignment = Enum.TextXAlignment.Right
	status.TextWrapped = false
	text(
		frame,
		"Description",
		UDim2.fromOffset(CARD_INSET, CARD_INSET + 22),
		UDim2.fromOffset(width - 2 * CARD_INSET, descHeight),
		description,
		14,
		INK,
		3
	)
	-- Objectives: label, progress bar, count. Objectives come from the def; progress from the view row.
	local y = CARD_INSET + 28 + descHeight + 6
	local shown = 0
	for _, objective in ipairs(def.objectives) do
		if type(objective) == "table" and type(objective.target) == "string" then
			shown += 1
			local progress = row.objectives[shown]
			if progress then
				local label = text(
					frame,
					"Objective" .. shown,
					UDim2.fromOffset(CARD_INSET, y),
					UDim2.fromOffset(width - 2 * CARD_INSET, 16),
					objectiveLabel(objective),
					13,
					INK,
					3
				)
				label.TextWrapped = false
				local barWidth = width - 2 * CARD_INSET - 56
				local fraction = math.clamp(progress.progress / math.max(progress.count, 1), 0, 1)
				local track = Instance.new("Frame")
				track.Name = "Track" .. shown
				track.Position = UDim2.fromOffset(CARD_INSET, y + 18)
				track.Size = UDim2.fromOffset(barWidth, 10)
				track.BackgroundColor3 = Color3.fromRGB(222, 200, 150)
				track.BorderSizePixel = 0
				track.ZIndex = 3
				track.Parent = frame
				local trackStroke = Instance.new("UIStroke")
				trackStroke.Color = Color3.fromRGB(70, 50, 30)
				trackStroke.Thickness = 1
				trackStroke.Parent = track
				local fill = Instance.new("Frame")
				fill.Name = "Fill"
				fill.Size = UDim2.fromScale(fraction, 1)
				fill.BackgroundColor3 = if fraction >= 1 then GOOD else Color3.fromRGB(150, 36, 32)
				fill.BorderSizePixel = 0
				fill.ZIndex = 4
				fill.Parent = track
				local count = text(
					frame,
					"Count" .. shown,
					UDim2.fromOffset(CARD_INSET + barWidth + 8, y + 14),
					UDim2.fromOffset(44, 16),
					string.format("%d/%d", progress.progress, progress.count),
					13,
					INK,
					3
				)
				count.TextXAlignment = Enum.TextXAlignment.Right
				count.TextWrapped = false
				y += 34
			end
		end
	end
	-- Reward row under the objectives: label, then slot art with the item icon and the amount.
	if #rewards > 0 then
		local rewardLabel = text(
			frame,
			"RewardTitle",
			UDim2.fromOffset(CARD_INSET, y + 12),
			UDim2.fromOffset(90, 16),
			L("quests.reward") or "Reward",
			13,
			INK,
			3
		)
		rewardLabel.TextWrapped = false
	end
	for k, reward in ipairs(rewards) do
		if type(reward) == "table" and type(reward.item) == "string" then
			local x = CARD_INSET + 96 + (k - 1) * 48
			local plate = UiFrames.image({
				parent = frame,
				name = "RewardSlot" .. k,
				kind = "slot",
				size = UDim2.fromOffset(40, 40),
				position = UDim2.fromOffset(x, y + 2),
				zIndex = 3,
			})
			local icon = Instance.new("Frame")
			icon.Name = "RewardIcon" .. k
			icon.BackgroundTransparency = 1
			icon.Size = UDim2.fromOffset(28, 28)
			icon.Position = UDim2.fromOffset(x + 6, y + 8)
			icon.ZIndex = 4
			icon.Parent = frame
			if not pcall(UiKit.drawIcon, icon, reward.item) then
				icon:Destroy()
			end
			local amount = text(
				frame,
				"RewardAmount" .. k,
				UDim2.fromOffset(x, y + 28),
				UDim2.fromOffset(40, 14),
				"x" .. tostring(reward.count),
				11,
				Color3.fromRGB(255, 243, 212),
				5
			)
			amount.TextXAlignment = Enum.TextXAlignment.Right
			amount.TextWrapped = false
			amount.TextStrokeTransparency = 0.4
			amount.TextColor3 = if plate == nil then INK else Color3.fromRGB(255, 243, 212)
		end
	end
	return frame
end

local function render()
	clearCards()
	local rows = QuestDefs.view(QuestDefs.Defs, decodeLog(), nil)
	local done = 0
	local cardWidth = WIDTH - 104 - 12
	for i, row in ipairs(rows) do
		if row.status == "done" then
			done += 1
		end
		local def = QuestDefs.get(QuestDefs.Defs, row.id)
		if def then
			card(i, def, row, cardWidth)
		end
	end
	empty.Text = L("quests.empty") or ""
	empty.Visible = #rows == 0
	title.Text = L("quests.count", { done = done, total = #rows }) or "Quests"
	closeButton.Text = L("quests.close") or "Close"
end

-- The settlement chest window sets this attribute while it is open; the log must not overlap it.
local function chestOpen()
	return player:GetAttribute(LoadReadiness.CHEST_PANEL_ATTRIBUTE) == true
end

local function setOpen(open)
	if open and chestOpen() then
		return
	end
	panel.Visible = open
	if open then
		fit()
		render()
	end
end

local function close()
	setOpen(false)
end

closeButton.Activated:Connect(close)
EldoriaInput.registerPanel({ frame = panel, close = close })

player:GetAttributeChangedSignal(QuestDefs.LOG_ATTR):Connect(function()
	if panel.Visible then
		render()
	end
end)

player:GetAttributeChangedSignal(LoadReadiness.CHEST_PANEL_ATTRIBUTE):Connect(function()
	if chestOpen() then
		setOpen(false)
	end
end)

EldoriaInput.on("quests", function()
	setOpen(not panel.Visible)
end)
