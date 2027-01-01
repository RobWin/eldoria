--[[
	Eldoria - starter mission "Erster Erfolg" (issue #443), client presentation only.
	Reads the player attribute EldoriaMissionStep ("guard", "chest", "exit", "exit_far") that the server sets on the local
	player only for the mission of that player, and shows an objective card (objective, a sub-line or the tutorial hint,
	the tutorial switch) and, right after the loot, a short "Erfolg!" banner before the exit objective. The attribute
	EldoriaMissionResult (an item id, set by the server only for a real extraction) shows the result card for a while.
	Only one of the three is visible at a time; all sit in the free band of the run panel (UiLayout.RUN_PANEL_TOP, 52 px high); the text wraps and scales down
	inside its box, so nothing is cut off. On touch devices UiLayout.missionLayout keeps clear of the run chip at the
	right edge. Texts come from the Loc catalog. Without the attribute nothing is shown and nothing runs.

	Mini tutorial: while the server-owned attribute EldoriaTutorial is true, TutorialRules picks a hint (with the real
	keys of the device in use) and TutorialGuide points at the guard or the chest (a small ground arrow, highlight, edge arrow). The button
	on the card (on a gamepad: Select, then A) and the key of the InputMap action "tutorial" (Y) ask the server for the other setting (one boolean, the only thing sent); the attribute
	alone decides what is shown. Off, the end of the mission or a lost character removes every aid.

	Also here: the sample mood (SampleMood). While the character is near the hand-built start area
	workspace.VierReiche.StartSample (only in the place; centre = its SampleSpot_Start part) and the run has begun and
		the atmosphere controller is ready (attribute EldoriaAtmosphereReady), a sunny look is written at the last
	render priority and the sky applier shows "Morning" (attribute EldoriaSampleMood on the local player); the
	original values come back when the character leaves. Without that area nothing is done.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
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
local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local InputMap = require(Eldoria:WaitForChild("InputMap"))
local HealingUse = require(Eldoria:WaitForChild("HealingUse"))
local TutorialRules = require(Eldoria:WaitForChild("TutorialRules"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local QuickHeal = require(script.Parent:WaitForChild("QuickHeal"))
local SampleMood = require(script.Parent:WaitForChild("SampleMood"))
local TutorialGuide = require(script.Parent:WaitForChild("TutorialGuide"))

local STEP_ATTRIBUTE = "EldoriaMissionStep"
local RESULT_ATTRIBUTE = "EldoriaMissionResult"
local BANNER_SECONDS = 6
local RESULT_SECONDS = 20
local TUTORIAL_ATTRIBUTE = FirstSuccessConfig.TUTORIAL_ATTRIBUTE
local TARGET_ATTRIBUTE = FirstSuccessConfig.TARGET_ATTRIBUTE
local TICK_SECONDS = 0.25 -- between two looks at distance, health and streamed-in models while the tutorial shows
local MOVED_STUDS = 4
local HINT_COLOR = Color3.fromRGB(215, 210, 200)
local HINT_COLOR_EMPHASISED = Color3.fromRGB(255, 170, 80)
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
	card.last.TextColor3 = HINT_COLOR
	return card
end

local objective = makeCard("Objective")
local result = makeCard("Result")

-- The tutorial switch: part of the objective card, so it stays reachable while the tutorial is off.
local switch = Instance.new("TextButton")
switch.Name = "TutorialSwitch"
switch.BackgroundColor3 = Color3.fromRGB(58, 50, 38)
switch.BorderSizePixel = 0
switch.Selectable = true
switch.Font = Enum.Font.GothamBold
switch.TextColor3 = Color3.fromRGB(240, 220, 160)
switch.TextScaled = true
switch.TextWrapped = true
switch.Parent = objective.frame
local switchCorner = Instance.new("UICorner")
switchCorner.CornerRadius = UDim.new(0, 6)
switchCorner.Parent = switch
local switchText = Instance.new("UITextSizeConstraint")
switchText.MaxTextSize = 13
switchText.MinTextSize = 7
switchText.Parent = switch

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

local function tutorialOn(): boolean
	return player:GetAttribute(TUTORIAL_ATTRIBUTE) == true
end

-- The run chip (EldoriaExpedition, DeviceSafeInsets) sits at the right edge; this GUI uses the default insets, whose
-- right edge is never right of the device-safe one, so a zero offset only reserves more room than needed.
local function layout()
	local view = UiLayout.missionLayout(gui.AbsoluteSize.X, device() == "touch", 0)
	local band = view.banner
	local rows = UiLayout.missionCard(band.w)
	for _, frame in ipairs({ objective.frame, result.frame, banner }) do
		frame.Position = UDim2.fromOffset(band.x, band.y)
		frame.Size = UDim2.fromOffset(band.w, band.h)
	end
	local function place(label: TextLabel, row: { y: number, h: number }?, width: number)
		label.Visible = row ~= nil
		if row then
			label.Position = UDim2.fromOffset(6, row.y)
			label.Size = UDim2.fromOffset(width, row.h)
		end
	end
	local function placeCard(card: Card, cardRows: UiLayout.MissionCard, width: number)
		place(card.title, cardRows.title, width)
		place(card.sub, cardRows.sub, width)
		place(card.last, cardRows.last, width)
	end
	placeCard(result, rows, band.w - 12)
	local card = UiLayout.missionObjective(band.w, tutorialOn())
	placeCard(objective, card.rows, card.textWidth)
	switch.Position = UDim2.fromOffset(card.switch.x, card.switch.y)
	switch.Size = UDim2.fromOffset(card.switch.w, card.switch.h)
	bannerTitle.Position = UDim2.fromOffset(6, 2)
	bannerTitle.Size = UDim2.new(1, -12, 0, view.titleHeight)
	bannerDetail.Position = UDim2.fromOffset(6, 2 + view.titleHeight)
	bannerDetail.Size = UDim2.new(1, -12, 1, -(4 + view.titleHeight))
end

-- ===== mini tutorial =====

local function keyLabel(key: Enum.KeyCode): string
	return TutorialRules.keyLabel(UserInputService:GetStringForKeyCode(key), key.Name)
end

-- The key of an InputMap action for the device in use (the controls are defined there, docs/CONTROLS.md); an action without
-- a key on that device falls back to the other one.
local function mapKey(name: string, gamepad: boolean): string
	local action = InputMap.get(name)
	local key = if action
		then (if gamepad then action.gamepad or action.keyboard else action.keyboard or action.gamepad)
		else nil
	return keyLabel((Enum.KeyCode :: any)[key or "Unknown"])
end

-- Not in InputMap: walking (Roblox's PlayerModule), the attack (Tool.Activated: the left mouse button, R2 on a gamepad, a
-- tap on touch; the starter weapon is a Tool) and both prompts of the mission (E; on a gamepad ButtonY, set by EldoriaInput).
-- Everything else comes from InputMap: the weapon is hotbar slot 1 (gamepad: hotbarNext cycles to it), healing is the
-- action quickHeal, the inventory the action inventory. The D-pad shortcuts do nothing while a button is selected.
local function hintArgs(where: string): { [string]: string }
	local gamepad = where == "gamepad"
	return {
		keys = keyLabel(Enum.KeyCode.W) .. keyLabel(Enum.KeyCode.A) .. keyLabel(Enum.KeyCode.S) .. keyLabel(
			Enum.KeyCode.D
		),
		weapon = mapKey(if gamepad then "hotbarNext" else "hotbar1", gamepad),
		attack = keyLabel(Enum.KeyCode.ButtonR2),
		heal = mapKey("quickHeal", gamepad),
		slot = tostring(HealingUse.HOTBAR_SLOT),
		use = keyLabel(if gamepad then Enum.KeyCode.ButtonY else Enum.KeyCode.E),
		inventory = mapKey("inventory", gamepad),
		select = keyLabel(Enum.KeyCode.ButtonSelect),
	}
end

local guide = TutorialGuide.new(player)
local exits: { ExpeditionNav.Point } = {}
local stepSince = os.clock()
local walkedFrom: Vector3? = nil
local moved = false
local inventoryOpened = false
local found: Model? = nil -- the streamed-in guard or chest of the current target

local function readExits()
	exits = ExpeditionNav.parse(player:GetAttribute("ExpeditionExtractPoints"), function(json: string): any
		return HttpService:JSONDecode(json)
	end)
end

local function findGuard(): Model?
	local enemies = workspace:FindFirstChild("Enemies")
	for _, model in ipairs(if enemies then enemies:GetChildren() else {}) do
		if
			model:IsA("Model")
			and model:GetAttribute(FirstSuccessConfig.GUARD_OWNER_ATTRIBUTE) == player.UserId
			and model:FindFirstChild("HumanoidRootPart")
		then
			return model
		end
	end
	return nil
end

-- The chest at the server's target: the static sample chest or a built one in the own mission folder.
local function findChest(target: Vector3): Model?
	local models: { Model } = {}
	local candidates: { TutorialRules.Candidate } = {}
	local function consider(model: Instance?, sample: boolean)
		if model == nil or not model:IsA("Model") then
			return
		end
		local visible = false
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") and part.Transparency < 1 then
				visible = true
				break
			end
		end
		local at = model:GetBoundingBox().Position
		table.insert(models, model)
		table.insert(candidates, { x = at.X, y = at.Y, z = at.Z, sample = sample, visible = visible })
	end
	local realm = workspace:FindFirstChild("VierReiche")
	local area = realm and realm:FindFirstChild(FirstSuccessConfig.SAMPLE_MODEL)
	consider(area and area:FindFirstChild(FirstSuccessConfig.SAMPLE_CHEST_MODEL), true)
	local root = workspace:FindFirstChild("FirstSuccess")
	local own = root and root:FindFirstChild("FirstSuccess_" .. player.UserId)
	for _, child in ipairs(if own then own:GetChildren() else {}) do
		if child.Name == "FirstSuccessChest" then
			consider(child, false)
		end
	end
	local index = TutorialRules.pickChest(candidates, target.X, target.Y, target.Z)
	return if index then models[index] else nil
end

local function inventoryVisible(): boolean
	for _, panel in ipairs(CollectionService:GetTagged("EldoriaCursorPanel")) do
		if
			(
				panel.Name == "InventoryGridPanel"
				or panel.Name == "InventoryListPanel"
				or panel.Name == "InventoryPilotPanel"
			)
			and panel:IsA("GuiObject")
			and panel.Visible
		then
			return true
		end
	end
	return false
end

-- One look at the world: the hint on the card and what the guide points at.
local function advise()
	local step = player:GetAttribute(STEP_ATTRIBUTE)
	local target = player:GetAttribute(TARGET_ATTRIBUTE)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local position = if root and root:IsA("BasePart") then root.Position else nil

	if position and not moved then
		walkedFrom = walkedFrom or position
		moved = (position - (walkedFrom :: Vector3)).Magnitude > MOVED_STUDS
	end
	local atExit = step == "exit" or step == "exit_far"
	if atExit and not inventoryOpened then
		inventoryOpened = inventoryVisible()
	end

	local place: Vector3? = nil
	local moving: BasePart? = nil
	if typeof(target) == "Vector3" then
		place = target
		if found == nil or found.Parent == nil then
			found = if step == "guard" then findGuard() elseif step == "chest" then findChest(target) else nil
		end
		local guardRoot = if step == "guard" and found then found:FindFirstChild("HumanoidRootPart") else nil
		if guardRoot and guardRoot:IsA("BasePart") then
			moving = guardRoot
			place = guardRoot.Position
		end
	end
	local distance: number? = nil
	if position and atExit then
		local _, studs = ExpeditionNav.nearest(exits, position.X, position.Z)
		distance = studs
	elseif position and place then
		-- Ground distance: the hint and the ground arrow of TutorialGuide use the same ranges on the same distance.
		local dx, dz = place.X - position.X, place.Z - position.Z
		distance = math.sqrt(dx * dx + dz * dz)
	end

	local advice = TutorialRules.decide({
		enabled = tutorialOn(),
		step = step,
		moved = moved,
		distance = distance,
		healthFraction = if humanoid and humanoid.MaxHealth > 0
			then humanoid.Health / humanoid.MaxHealth
			else nil,
		canHeal = QuickHeal.count() > 0
			and QuickHeal.cooldownFraction() == 0
			and character ~= nil
			and character:GetAttribute(HealingUse.ITEM_ATTRIBUTE) == nil,
		inventoryOpened = inventoryOpened,
		extracting = player:GetAttribute("ExpeditionChannelEndsAt") ~= nil,
		seconds = os.clock() - stepSince,
	})
	if advice.hint then
		local where = device()
		objective.last.Text = text(TutorialRules.locKey(advice.hint, where), hintArgs(where))
	end
	objective.last.TextColor3 = if advice.emphasised then HINT_COLOR_EMPHASISED else HINT_COLOR
	if advice.target and place then
		guide.show({
			position = place,
			model = found,
			moving = moving,
			kind = advice.target,
			name = text("mission.tutorial.target_" .. advice.target),
			emphasised = advice.emphasised,
		})
	else
		guide.clear()
	end
end

-- Runs only while the tutorial is on and a mission step is set; otherwise nothing of it exists.
local frameConnection: RBXScriptConnection? = nil
local sinceTick = 0
local function runTutorial(active: boolean)
	if active then
		sinceTick = 0
		advise()
		if frameConnection == nil then
			frameConnection = RunService.RenderStepped:Connect(function(dt: number)
				sinceTick += dt
				if sinceTick >= TICK_SECONDS then
					sinceTick = 0
					advise()
				else
					guide.step()
				end
			end)
		end
		return
	end
	if frameConnection then
		frameConnection:Disconnect()
		frameConnection = nil
	end
	found = nil
	guide.clear()
end

-- Intent only; the attribute that the server sets decides.
local function askSwitch()
	local remote = Eldoria:FindFirstChild(FirstSuccessConfig.TUTORIAL_REMOTE)
	if remote and remote:IsA("RemoteEvent") and player:GetAttribute(STEP_ATTRIBUTE) ~= nil then
		remote:FireServer(not tutorialOn())
	end
end
switch.Activated:Connect(askSwitch)

-- The key Y is the InputMap action "tutorial" (context Menus: always on, off for a text box and the Roblox menu), so the
-- handler keeps the guard for the mission step (askSwitch). It has no gamepad button: there the card button does it.
local switchListener = EldoriaInput.on("tutorial", function()
	askSwitch()
end)

-- ===== card =====

-- Texts and visibility from the current state; starts no timer.
local function refresh()
	local step = player:GetAttribute(STEP_ATTRIBUTE)
	local key = FirstSuccessRules.objectiveKey(step)
	local on = tutorialOn()
	if key then
		local subKey = FirstSuccessRules.subKey(step)
		local sub = if subKey then text(subKey) else ""
		objective.title.Text = text(key)
		objective.sub.Text = sub
		-- With the tutorial off there is no hint: the sub-line stands alone (in the last row of a narrow card).
		local narrow = UiLayout.missionObjective(objective.frame.Size.X.Offset, false).rows.sub == nil
		objective.last.Text = if not on and narrow then sub else ""
		objective.last.TextColor3 = HINT_COLOR
		local where = device()
		local shown = text(if on then "mission.tutorial.switch_on" else "mission.tutorial.switch_off")
		switch.Text = if where == "touch"
			then shown
			elseif where == "gamepad" then shown .. "\n" .. text(
				"mission.tutorial.switch_gamepad",
				hintArgs(where)
			)
			else shown .. "\n[" .. mapKey("tutorial", false) .. "]"
	end
	result.frame.Visible = resultUp
	banner.Visible = bannerUp and not resultUp
	objective.frame.Visible = key ~= nil and not bannerUp and not resultUp
	gui.Enabled = resultUp or bannerUp or key ~= nil
	layout()
	runTutorial(on and key ~= nil)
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
	if step ~= lastStep then
		stepSince = os.clock()
		found = nil
		if step == "guard" then
			moved, walkedFrom = false, nil
		end
		if not afterLoot then
			inventoryOpened = false
		end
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
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	layout() -- first: refresh reads the width of the card
	refresh()
end)
player:GetAttributeChangedSignal(TUTORIAL_ATTRIBUTE):Connect(refresh)
player:GetAttributeChangedSignal(TARGET_ATTRIBUTE):Connect(function()
	found = nil
	refresh()
end)
player:GetAttributeChangedSignal("ExpeditionExtractPoints"):Connect(readExits)
player.CharacterRemoving:Connect(guide.clear)
script.Destroying:Once(function()
	runTutorial(false)
	switchListener.Disconnect()
end)
readExits()
layout()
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
