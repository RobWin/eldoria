--[[
	Eldoria - touch HUD (docs/HUD-DESIGN.md section 7, docs/CONTROLS.md): action buttons around the default jump button, the
	heal button beside the vitals, the small quest panel, and the button "Menü" with its list (also for the gamepad).
	Client presentation and intent only: every button is an action of EldoriaInput, the listeners of the keys do the rest.

	Shown only while EldoriaInput.mode() is "touch" and gameplay is allowed (no window, text box or Roblox menu); the menu
	button in touch and gamepad mode while no window is open. Thumbstick and jump button are the default ones of Roblox.
	  attack   melee and tools: Tool:Activate(), so the listeners of Tool.Activated run as for a click. With the Studio-only
	           directional melee prototype (MeleeIntent remote exists) and a one-handed sword the attack fires on release,
	           or after 120 ms of holding, with the direction of a swipe on the button (20 px, else middle); an interrupted
	           release does not swing. A swipe on the block button chooses the guard side while it is held. With a ranged Tool
	           another button takes its place: a tap draws the bow, the next tap shoots (latch of bowDraw). A tap on the
	           world still activates the Tool through the engine.
	  sprint   tap on, tap off (latch). block: as long as the finger is on it.
	  special  only with a staff (cast; with the button for the next spell) or a throwable spear (throw)
	With touch the buttons, the menu button and the quest panel wear the icon atlas of the player's race (HudIconAtlas,
	HudIcons.skin); until it has loaded, and with the gamepad, they keep the drawn look with its texts.
	Changing the Tool ends the bow draw; death and respawn end every held button.
	Texts are German for every player (LOCALE). Smoke-run in Studio's device emulator (iPhone 14, landscape: HUD shown, a tap latches sprint, the menu opens); not run on a real phone.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local DirectionIntent = require(Eldoria:WaitForChild("DirectionIntent"))
local HealingUse = require(Eldoria:WaitForChild("HealingUse"))
local HudIconAtlas = require(Eldoria:WaitForChild("HudIconAtlas"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local QuestDefs = require(Eldoria:WaitForChild("QuestDefs"))
local RangedWeapon = require(Eldoria:WaitForChild("RangedWeapon"))
local SlotKinds = require(Eldoria:WaitForChild("SlotKinds"))
local SpearThrow = require(Eldoria:WaitForChild("SpearThrow"))
local SpellCastRules = require(Eldoria:WaitForChild("SpellCastRules"))
local UiLayout = require(Eldoria:WaitForChild("UiLayout"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local GameMode = require(Eldoria:WaitForChild("GameMode"))
local SURVIVAL = GameMode.rules(GameMode.CURRENT).survival
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local HudIcons = require(script.Parent:WaitForChild("HudIcons"))
local QuickHeal = require(script.Parent:WaitForChild("QuickHeal"))

local LOCALE = "de-de"
local BUTTON_TRANSPARENCY = 0.15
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
	button.BackgroundTransparency = BUTTON_TRANSPARENCY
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

-- ========================= Icon atlas =========================

local skins = {} -- every skin of this script; show() switches them with the input mode

local function newSkin(host, ring, icon, onShown, padBottom, press)
	local skin = HudIcons.skin(host, {
		atlas = HudIconAtlas,
		owner = player,
		raceAttribute = LoadReadiness.RACE_ATTRIBUTE,
		ring = ring,
		icon = icon,
		onShown = onShown,
		padBottom = padBottom,
		press = press,
	})
	table.insert(skins, skin)
	return skin
end

-- Ring and icon instead of the text, the background and the drawn icon of a button.
-- press: dim ring and icon while pressed, for the buttons without a ring-active state of their own.
local function skinButton(button, ring, icon, padBottom, press)
	return newSkin(button, ring, icon, function(shown)
		button.TextTransparency = if shown then 1 else 0
		HudIcons.setFrame(button, not shown, BUTTON_TRANSPARENCY)
		local drawn = button:FindFirstChild("Icon")
		if drawn then
			drawn.Visible = not shown
		end
	end, padBottom, press)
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
local ATTACK_PADDING = 8 -- lifts the word of the attack and the bow button off the edge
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
	inset.PaddingBottom = UDim.new(0, ATTACK_PADDING)
	inset.Parent = button
	HudIcons.fromParts(holder, nil, SlotKinds.get("weapon").parts, UiTheme.kitPalette.window)
end

local buttonSkins = {
	block = skinButton(buttons.block, "ring-normal", "icon-block"),
	sprint = skinButton(buttons.sprint, "ring-normal", "icon-sprint"),
	sneak = skinButton(buttons.sneak, "ring-normal", "icon-sneak"),
	special = skinButton(buttons.special, "ring-normal", "icon-cast", nil, true),
	bow = skinButton(bowButton, "ring-attack", "icon-draw", ATTACK_PADDING),
}
skinButton(buttons.dodge, "ring-normal", "icon-dodge", nil, true)
skinButton(buttons.nextSpell, "ring-normal", "icon-next-spell", nil, true)
skinButton(buttons.attack, "ring-attack", "icon-attack", ATTACK_PADDING, true)

local heldTool = nil

local function activateTool()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if heldTool and heldTool.Parent == character and humanoid and humanoid.Health > 0 then
		heldTool:Activate()
	end
end

-- ===== Directional melee (Studio-only prototype, docs/DIRECTIONAL-MELEE.md): swipe on the attack and block buttons =====
-- Only while the server created the MeleeIntent remote (the switch EldoriaDirectionalMelee), in touch mode, with a
-- weapon that swings through it. Everything else keeps fire-on-press.

local SWIPE_HOLD = 0.12 -- seconds: an attack that is held this long fires without waiting for the release

local function directionInput()
	local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
	local module = remotes
		and remotes:FindFirstChild("MeleeIntent")
		and script.Parent:FindFirstChild("DirectionInput")
	if not module then
		return nil
	end
	local input = require(module)
	input.start()
	return input
end

local function swipeMode()
	if EldoriaInput.mode() ~= "touch" or not heldTool then
		return false
	end
	local itemId = heldTool:GetAttribute("_ItemId")
	return itemId ~= nil
		and DirectionalMeleeRules.isOneHandedSword(ItemData.Get(itemId))
		and directionInput() ~= nil
end

-- The finger on a swipe button: where it started and the InputObject, whose Position follows it.
local fingers = {} -- [button] = { input, x, y = where it started }

-- Direction of the swipe on the button so far; nil when the finger stayed within the threshold.
local function swiped(button)
	local finger = fingers[button]
	if not finger then
		return nil
	end
	local position = finger.input.Position
	return DirectionIntent.swipe(position.X - finger.x, position.Y - finger.y)
end

-- The guard follows the finger while the block button is held: a swipe chooses the side, back inside the threshold is front.
local function followGuard()
	local input = directionInput()
	if input and EldoriaInput.isHeld("block") and swipeMode() then
		local direction = swiped(buttons.block)
		if direction then
			input.set(direction, math.huge)
		else
			input.clear()
		end
	end
end

for _, button in ipairs({ buttons.attack, buttons.block }) do
	button.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local position = input.Position
		if not position then
			return
		end
		local finger = { input = input, x = position.X, y = position.Y }
		fingers[button] = finger
		if button == buttons.block then
			local connection
			connection = input:GetPropertyChangedSignal("Position"):Connect(function()
				if fingers[button] == finger and EldoriaInput.isHeld("block") then
					followGuard()
				else
					connection:Disconnect()
				end
			end)
		end
	end)
end

local pendingAttack = nil -- { fired }: the press of a swipe attack, until its release
local function fireAttack(entry)
	if entry.fired then
		return
	end
	entry.fired = true
	local input = directionInput()
	if input then
		input.set(swiped(buttons.attack) or DirectionIntent.PAD_DEFAULT)
	end
	fingers[buttons.attack] = nil
	activateTool()
end

EldoriaInput.on("attack", function()
	if not swipeMode() then
		activateTool()
		return
	end
	local entry = { fired = false }
	pendingAttack = entry
	task.delay(SWIPE_HOLD, function()
		if pendingAttack == entry then
			fireAttack(entry)
		end
	end)
end, function(interrupted)
	local entry = pendingAttack
	pendingAttack = nil
	if entry and not interrupted then
		fireAttack(entry)
	end
end)

EldoriaInput.on("block", followGuard, function()
	fingers[buttons.block] = nil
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

local function setOn(name, on)
	local button = buttons[name]
	button.BackgroundColor3 = if on then GOLD else BUTTON
	button.TextColor3 = if on then WINDOW else TEXT
	local icon = "icon-" .. name
	buttonSkins[name].set(if on then "ring-active" else "ring-normal", if on then icon .. "-dark" else icon)
end

local function showStates()
	local character = player.Character
	setOn("sprint", EldoriaInput.isHeld("sprint"))
	setOn("block", EldoriaInput.isHeld("block"))
	setOn("sneak", character ~= nil and character:GetAttribute(SNEAK_ATTRIBUTE) == true)
	local drawn = EldoriaInput.isHeld("bowDraw")
	bowButton.Text = words(if drawn then "touch.shoot" else "touch.draw")
	buttonSkins.bow.set(
		if drawn then "ring-active" else "ring-attack",
		if drawn then "icon-shoot-dark" else "icon-draw"
	)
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
		-- A swipe attack that still waits belongs to the old Tool.
		pendingAttack = nil
		fingers[buttons.attack] = nil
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
	buttonSkins.special.set("ring-normal", if casts then "icon-cast" else "icon-throw")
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

-- Over the atlas icon: the number of healing items at the bottom right, or the seconds left in the middle.
local healCount = newLabel(buttons.heal, "Count", 13, TEXT)
healCount.Size = UDim2.fromScale(1, 1)
healCount.TextStrokeTransparency = 0.2
healCount.ZIndex = 3
healCount.Visible = false
local healSkin = newSkin(buttons.heal, "ring-normal", "icon-heal", function(shown)
	buttons.heal.TextTransparency = if shown then 1 else 0
	HudIcons.setFrame(buttons.heal, not shown, BUTTON_TRANSPARENCY)
	healCount.Visible = shown
end, nil, true)

local cooldownShown = false
local function showHeal()
	local readyAt = player:GetAttribute(HealingUse.READY_ATTRIBUTE)
	local wait = if type(readyAt) == "number" then readyAt - workspace:GetServerTimeNow() else 0
	local count = QuickHeal.count()
	buttons.heal.Text = if wait > 0
		then math.ceil(wait) .. " s"
		else words("touch.heal") .. "\n" .. tostring(count)
	local ready = wait <= 0 and count > 0
	buttons.heal.TextColor3 = if ready then TEXT else TEXT_DIM
	healCount.Text = if wait > 0 then math.ceil(wait) .. " s" else tostring(count)
	healCount.TextXAlignment = if wait > 0 then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
	healCount.TextYAlignment = if wait > 0 then Enum.TextYAlignment.Center else Enum.TextYAlignment.Bottom
	healSkin.dim(if ready then 0 else 0.6)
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
local questName = newLabel(objective, "QuestName", 11, GOLD)
local questGoal = newLabel(objective, "Goal", 10, TEXT)
local function placeQuestTexts(left)
	for index, label in ipairs({ questName, questGoal }) do
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Position = UDim2.fromOffset(left, 3 + (index - 1) * 15)
		label.Size = UDim2.new(1, -left - 8, 0, 15)
	end
end
placeQuestTexts(8)
local questIcon = Instance.new("Frame")
questIcon.Name = "QuestIcon"
questIcon.BackgroundTransparency = 1
questIcon.Position = UDim2.fromOffset(5, 8)
questIcon.Size = UDim2.fromOffset(20, 20)
questIcon.Parent = objective
newSkin(questIcon, nil, "icon-quest", function(shown)
	placeQuestTexts(if shown then 29 else 8)
end)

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
skinButton(menuButton, "ring-normal", "icon-menu", nil, true)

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
	local view = UiLayout.touchHud(hud.AbsoluteSize.X, hud.AbsoluteSize.Y, SURVIVAL)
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
	for _, skin in ipairs(skins) do
		skin.enable(mode == "touch")
	end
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
