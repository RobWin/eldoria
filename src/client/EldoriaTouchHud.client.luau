--[[
	Eldoria - touch HUD (docs/HUD-DESIGN.md section 7, docs/CONTROLS.md): action buttons around the default jump button, the
	heal button beside the vitals, the small quest panel, and the button "Menü" with its list (also for the gamepad).
	Client presentation and intent only: every button is an action of EldoriaInput, the listeners of the keys do the rest.

	Shown only while EldoriaInput.mode() is "touch" and gameplay is allowed (no window, text box or Roblox menu); the menu
	button in touch and gamepad mode while no window is open. Thumbstick and jump button are the default ones of Roblox.
	  attack   melee and tools: Tool:Activate(), so the listeners of Tool.Activated run as for a click. With a ranged Tool
	           another button takes its place: a tap draws the bow, the next tap shoots (latch of bowDraw). A tap on the
	           world still activates the Tool through the engine.
	  sprint   tap on, tap off (latch). block: as long as the finger is on it.
	  special  only with a staff (cast; with the button for the next spell) or a throwable spear (throw)
	Changing the Tool ends the bow draw; death and respawn end every held button.
	Texts are German for every player (LOCALE). Smoke-run in Studio's device emulator (iPhone 14, landscape: HUD shown, a tap latches sprint, the menu opens); not run on a real phone.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local HealingUse = require(Eldoria:WaitForChild("HealingUse"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local QuestDefs = require(Eldoria:WaitForChild("QuestDefs"))
local RangedWeapon = require(Eldoria:WaitForChild("RangedWeapon"))
local SlotKinds = require(Eldoria:WaitForChild("SlotKinds"))
local SpearThrow = require(Eldoria:WaitForChild("SpearThrow"))
local SpellCastRules = require(Eldoria:WaitForChild("SpellCastRules"))
local UiLayout = require(Eldoria:WaitForChild("UiLayout"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local HudIcons = require(script.Parent:WaitForChild("HudIcons"))
local QuickHeal = require(script.Parent:WaitForChild("QuickHeal"))

local LOCALE = "de-de"
local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local HELD = { "attack", "bowDraw", "block", "sprint" } -- ended by death and respawn
local MENU = { "inventory", "crafting", "map", "quests", "character", "achievements", "realmExit" }

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
-- Phones and tablets only; there is no portrait layout.
playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

local function rgb(name)
	return Color3.fromRGB(table.unpack(UiTheme.kitPalette[name]))
end
local WINDOW, BUTTON, GOLD, TEXT, TEXT_DIM =
	rgb("window"), rgb("button"), rgb("gold"), rgb("text"), rgb("textDim")

local function words(key)
	return Loc.format(key, nil, LOCALE) or key
end

local function newGui(name, order)
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the hotbar and the vitals
	gui.DisplayOrder = order
	return gui
end

local function decorate(object, radius, thickness)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = object
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = GOLD
	stroke.Thickness = thickness
	stroke.Parent = object
end

local function newLabel(parent, name, size, color)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = size
	label.TextColor3 = color
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = parent
	return label
end

local function newButton(parent, name, text, radius)
	local button = Instance.new("TextButton")
	button.Name = name
	button.Selectable = false
	button.BackgroundColor3 = BUTTON
	button.BackgroundTransparency = 0.15
	button.Font = Enum.Font.GothamBold
	button.TextSize = 11
	button.TextColor3 = TEXT
	button.Text = text
	decorate(button, radius, 2)
	button.Parent = parent
	return button
end

local function setRect(object, rect)
	object.Position = UDim2.fromOffset(rect.x, rect.y)
	object.Size = UDim2.fromOffset(rect.w, rect.h)
end

-- ========================= Action buttons =========================

local hud = newGui("EldoriaTouchHud", 1)
local ROUND = UDim.new(0.5, 0)

local buttons = {} -- [name of the rectangle in UiLayout.touchHud] = button
for name, key in pairs({
	block = "touch.block",
	sprint = "touch.sprint",
	dodge = "touch.dodge",
	sneak = "touch.sneak",
	special = "touch.cast",
	nextSpell = "touch.nextSpell",
	heal = "touch.heal",
	attack = "touch.attack",
}) do
	buttons[name] = newButton(hud, name, words(key), ROUND)
end
local bowButton = newButton(hud, "bow", words("touch.draw"), ROUND)
bowButton.Visible = false
for _, button in ipairs({ buttons.attack, bowButton }) do
	button.BackgroundColor3 = GOLD
	button.TextColor3 = WINDOW
	button.TextSize = 13
	button.TextYAlignment = Enum.TextYAlignment.Bottom
	local holder = Instance.new("Frame")
	holder.Name = "Icon"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.42)
	holder.Size = UDim2.fromScale(0.5, 0.5)
	holder.BackgroundTransparency = 1
	holder.Parent = button
	local inset = Instance.new("UIPadding")
	inset.PaddingBottom = UDim.new(0, 8)
	inset.Parent = button
	HudIcons.fromParts(holder, nil, SlotKinds.get("weapon").parts, UiTheme.kitPalette.window)
end

local heldTool = nil

EldoriaInput.on("attack", function()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if heldTool and heldTool.Parent == character and humanoid and humanoid.Health > 0 then
		heldTool:Activate()
	end
end)

for name, action in pairs({
	attack = "attack",
	block = "block",
	dodge = "dodge",
	sneak = "stance",
	special = "special",
	nextSpell = "nextSpell",
}) do
	EldoriaInput.bindButton(action, buttons[name])
end
EldoriaInput.latch("sprint", buttons.sprint)
EldoriaInput.latch("bowDraw", bowButton)
buttons.heal.Activated:Connect(function()
	EldoriaInput.trigger("quickHeal")
end)
-- The latch would keep asking for a sprint the server refuses while sneaking.
EldoriaInput.on("stance", function()
	if EldoriaInput.mode() == "touch" then
		EldoriaInput.interrupt("sprint")
	end
end)

local function setOn(button, on)
	button.BackgroundColor3 = if on then GOLD else BUTTON
	button.TextColor3 = if on then WINDOW else TEXT
end

local function showStates()
	local character = player.Character
	setOn(buttons.sprint, EldoriaInput.isHeld("sprint"))
	setOn(buttons.block, EldoriaInput.isHeld("block"))
	setOn(buttons.sneak, character ~= nil and character:GetAttribute(SNEAK_ATTRIBUTE) == true)
	bowButton.Text = words(if EldoriaInput.isHeld("bowDraw") then "touch.shoot" else "touch.draw")
end
for _, name in ipairs({ "sprint", "block", "bowDraw" }) do
	EldoriaInput.on(name, showStates, showStates)
end

-- ========================= Held Tool and character =========================

local function refreshTool()
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool ~= heldTool then
		heldTool = tool
		EldoriaInput.interrupt("bowDraw")
	end
	local itemId = tool and tool:GetAttribute("_ItemId")
	local item = itemId and ItemData.Get(itemId)
	local ranged = item ~= nil and RangedWeapon.isRanged(item.weaponType)
	buttons.attack.Visible = not ranged
	bowButton.Visible = ranged
	-- Without a listener the server does not run that prototype.
	local casts = itemId ~= nil and SpellCastRules.isStaff(itemId) and EldoriaInput.listened("castSpell")
	local throws = item ~= nil and SpearThrow.canThrow(item) and EldoriaInput.listened("throwSpear")
	buttons.special.Visible = casts or throws
	buttons.special.Text = words(if casts then "touch.cast" else "touch.throw")
	buttons.nextSpell.Visible = casts
end

local function interruptAll()
	for _, name in ipairs(HELD) do
		EldoriaInput.interrupt(name)
	end
end

local characterConnections = {}
local function onCharacter(character)
	for _, connection in ipairs(characterConnections) do
		connection:Disconnect()
	end
	characterConnections = {
		character.ChildAdded:Connect(refreshTool),
		character.ChildRemoved:Connect(refreshTool),
		character:GetAttributeChangedSignal(SNEAK_ATTRIBUTE):Connect(showStates),
	}
	interruptAll()
	refreshTool()
	showStates()
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and player.Character == character then
		table.insert(characterConnections, humanoid.Died:Connect(interruptAll))
	end
end

-- ========================= Heal button =========================

local cooldownShown = false
local function showHeal()
	local readyAt = player:GetAttribute(HealingUse.READY_ATTRIBUTE)
	local wait = if type(readyAt) == "number" then readyAt - workspace:GetServerTimeNow() else 0
	local count = QuickHeal.count()
	buttons.heal.Text = if wait > 0
		then math.ceil(wait) .. " s"
		else words("touch.heal") .. "\n" .. tostring(count)
	buttons.heal.TextColor3 = if wait > 0 or count == 0 then TEXT_DIM else TEXT
	if wait > 0 and not cooldownShown then
		cooldownShown = true
		task.delay(math.min(wait, 0.25) + 0.02, function()
			cooldownShown = false
			showHeal()
		end)
	end
end
QuickHeal.onChanged(showHeal)
player:GetAttributeChangedSignal(HealingUse.READY_ATTRIBUTE):Connect(showHeal)

-- ========================= Quest panel =========================

local objective = Instance.new("Frame")
objective.Name = "Objective"
objective.BackgroundColor3 = WINDOW
objective.BackgroundTransparency = 0.2
decorate(objective, UDim.new(0, 8), 1.5)
objective.Parent = hud
local questName = newLabel(objective, "QuestName", 14, GOLD)
local questGoal = newLabel(objective, "Goal", 12, TEXT)
for index, label in ipairs({ questName, questGoal }) do
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Position = UDim2.fromOffset(10, 4 + (index - 1) * 20)
	label.Size = UDim2.new(1, -20, 0, 18)
end

local function showQuest()
	local raw = player:GetAttribute(QuestDefs.LOG_ATTR)
	local log = nil
	if type(raw) == "string" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		log = if ok then decoded else nil
	end
	local row, index = QuestDefs.focus(QuestDefs.view(QuestDefs.Defs, log))
	objective.Visible = row ~= nil
	if row then
		local goal = row.objectives[index]
		questName.Text = words("quest." .. row.id .. ".name")
		questGoal.Text = string.format(
			"%s (%d/%d)",
			words("quest." .. row.id .. ".goal" .. index),
			goal.progress,
			goal.count
		)
	end
end
player:GetAttributeChangedSignal(QuestDefs.LOG_ATTR):Connect(showQuest)

-- ========================= Menu =========================

local menuGui = newGui("EldoriaMenu", 6) -- above the compass
local menuButton = newButton(menuGui, "Menu", words("touch.menu"), UDim.new(0, 10))
menuButton.Selectable = true
menuButton.TextSize = 15
menuButton.TextColor3 = GOLD

local list = Instance.new("Frame")
list.Name = "MenuList"
list.Visible = false
list.Active = true
list.BackgroundColor3 = WINDOW
decorate(list, UDim.new(0, 12), 2)
local title = newLabel(list, "Title", 20, GOLD)
title.Text = words("touch.menu")
title.Position = UDim2.fromOffset(0, 8)
title.Size = UDim2.new(1, 0, 0, UiLayout.TOUCH_MENU_TITLE - 4)
CollectionService:AddTag(list, "EldoriaCursorPanel")
list.Parent = menuGui

local function closeMenu()
	list.Visible = false
end

local entries = {} -- { button, action? }, in the order of the list
for _, action in ipairs(MENU) do
	local button = newButton(list, action, words("touch." .. action), UDim.new(0, 10))
	button.Activated:Connect(function()
		closeMenu()
		EldoriaInput.trigger(action)
	end)
	table.insert(entries, { button = button, action = action })
end
local closeButton = newButton(list, "Close", words("touch.close"), UDim.new(0, 10))
closeButton.Activated:Connect(closeMenu)
table.insert(entries, { button = closeButton })
for _, entry in ipairs(entries) do
	entry.button.Selectable = true
	entry.button.TextSize = 16
end

-- Only what exists in this place: the map, for example, has no listener in the hub.
local function layoutMenu()
	local shown = {}
	for _, entry in ipairs(entries) do
		entry.button.Visible = entry.action == nil or EldoriaInput.listened(entry.action)
		if entry.button.Visible then
			table.insert(shown, entry.button)
		end
	end
	local view = UiLayout.touchMenu(menuGui.AbsoluteSize.X, menuGui.AbsoluteSize.Y, #shown)
	setRect(list, view.panel)
	for index, button in ipairs(shown) do
		setRect(button, view.cells[index])
	end
end
menuButton.Activated:Connect(function()
	layoutMenu()
	list.Visible = true
end)
EldoriaInput.registerPanel({ frame = list, close = closeMenu })

-- ========================= Visibility and layout =========================

local function layout()
	local view = UiLayout.touchHud(hud.AbsoluteSize.X, hud.AbsoluteSize.Y)
	for name, button in pairs(buttons) do
		setRect(button, view[name])
	end
	setRect(bowButton, view.attack)
	setRect(objective, view.objective)
	setRect(menuButton, UiLayout.touchHud(menuGui.AbsoluteSize.X, menuGui.AbsoluteSize.Y).menu)
	if list.Visible then
		layoutMenu()
	end
end

local function show()
	local mode = EldoriaInput.mode()
	hud.Enabled = mode == "touch" and EldoriaInput.gameplayAllowed()
	menuButton.Visible = mode ~= "mouse" and not EldoriaInput.windowOpen()
	if mode == "mouse" then
		closeMenu()
	end
	if hud.Enabled then
		refreshTool() -- a prototype may have started to listen since
	end
end

hud.Parent = playerGui
menuGui.Parent = playerGui
for _, gui in ipairs({ hud, menuGui }) do
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
end
EldoriaInput.onChanged(show)
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
showHeal()
showQuest()
layout()
show()
