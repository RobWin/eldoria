--[[
	Eldoria – Quick-select hotbar (client presentation)
	Slice of issue #33. Keys 1-N select a slot, R / F (gamepad L1 / R1) cycle backwards / forwards (InputMap)
	(B is the inventory, E a world prompt, the mouse wheel zooms the camera). Touch (EldoriaInput.mode) shows one
	button with the short name of the held item instead of the slots; a tap draws the next one.
	Slots 1-3 show the worn weapons and the worn tool. Slot 4 is healing: it shows how many healing items are held and a
	key or tap uses the best one through QuickHeal, the same path as the G key (no server rule of its own). Slot 5 is a
	mana placeholder, visibly disabled, it does nothing. Keys and taps on 4 and 5 never reach SelectSlot (the server
	refuses them anyway). With the UI kit failed (kitFailed) the number keys are not bound here, so key 4 does not heal.
	Every slot kind (weapon, tool, healing, mana) has its own icon drawn from Frames, colour and short label (SlotKinds),
	also when the slot is empty.
	The server owns the state; this script only sends intents and renders what the server syncs.
	The default CoreGui Backpack is disabled because this hotbar replaces it.

	Restyle (UI slice U2): slots are UiKit slots (code-drawn icon, rarity border, key label, selected
	highlight) with a transparent TextButton on top for clicks and a hover tooltip. The payload has
	no counts, so only the healing slot shows one (from QuickHeal). Its cooldown overlay comes from
	QuickHeal.cooldownFraction (shared healing cooldown, server time): a Heartbeat connection calls only
	slot.setCooldown while it runs and disconnects at 0; render() restarts it after a rebuild or a change.

	Load order: inputs, the state handler and the Backpack tail run synchronously as before. UiKit is
	loaded afterwards in a task.spawn; the latest payload is stored and drawn once UiKit is ready.
	Fallback: if UiKit cannot load (kitFailed) the CoreGui Backpack is re-enabled, the state handler and
	the tail never hide it again, and the 1-9 keys do nothing here, so the Backpack keeps its own
	keys and they are not doubled. R/F cycling still works.

	Weapon condition: a slot shows rarity and wear of exactly the worn piece in it, the record combat uses
	(WeaponConditionView.heldView). It is optional and loaded last in its own thread. A rolled weapon without a known
	record (also before or without that load) shows the neutral "?" look; other items keep the rarity of their definition.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local Loc = require(ReplicatedStorage.Eldoria.Loc)
local UiLayout = require(ReplicatedStorage.Eldoria.UiLayout)
local ShieldDefs = require(ReplicatedStorage.Eldoria.ShieldDefs)
local GameMode = require(ReplicatedStorage.Eldoria.GameMode)
local SlotKinds = require(ReplicatedStorage.Eldoria.SlotKinds)
local UiTheme = require(ReplicatedStorage.Eldoria.UiTheme)
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
local SURVIVAL = GameMode.rules(GameMode.CURRENT).survival
local remotes = ReplicatedStorage.Eldoria:WaitForChild("HotbarRemotes")
local selectRemote = remotes:WaitForChild("SelectSlot")
local cycleRemote = remotes:WaitForChild("CycleSlot")
local requestRemote = remotes:WaitForChild("RequestState")
local stateRemote = remotes:WaitForChild("HotbarState")

local player = Players.LocalPlayer

local ACCENT = Color3.fromRGB(200, 170, 90)

local WEAPON_BUTTON_TRANSPARENCY = 0.15
local WEAPON_BUTTON_PADDING = 3 -- left and right of the item name

local KEYS = 9 -- the actions hotbar1 to hotbar9

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaHotbar"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same setting as the Survival and Sprint HUD
gui.Parent = player:WaitForChild("PlayerGui")

local bar = Instance.new("Frame")
bar.Name = "Bar"
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.BackgroundTransparency = 1
bar.Parent = gui
local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.Padding = UDim.new(0, UiLayout.HOTBAR_GAP)
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = bar

local nameLabel = Instance.new("TextLabel")
nameLabel.Name = "SelectedName"
nameLabel.AnchorPoint = Vector2.new(0.5, 1)
nameLabel.BackgroundTransparency = 1
nameLabel.TextColor3 = ACCENT
nameLabel.TextStrokeTransparency = 0.5
nameLabel.Font = Enum.Font.GothamBold
nameLabel.Text = ""
nameLabel.Parent = gui

-- UiKit state. Nothing below may index UiKit unless kitReady is true.
local UiKit = nil
local kitReady = false
local kitFailed = false
local tooltip = nil
local HudIcons = nil -- loaded with UiKit; the kind icons are skipped without it
local QuickHeal = nil -- loaded in its own thread; without it slot 4 shows 0 and does nothing

-- Weapon condition modules; nil until loaded (or for good when they fail).
local conditionClient = nil
local conditionView = nil

local slots = {} -- UiKit slot objects, [index] = slot
local kindIcons = {} -- [index] = the kind icon holder Frame of that slot (nil when HudIcons is missing)
local shownItem = {} -- [index] = slotKey currently drawn in that slot (nil = empty)
local current = { size = 0, slots = {}, ids = {}, selected = 0 }
local hovered = 0 -- slot index under the mouse, 0 = none

local function viewportSize()
	local camera = Workspace.CurrentCamera
	return camera and camera.ViewportSize or Vector2.new(1280, 720)
end

local function isTouch()
	return EldoriaInput.mode() == "touch"
end

-- Touch: one button instead of the slots. It shows the item in the hand; a tap is hotbarNext, for which the server draws
-- the next worn piece and skips empty slots and the slots 4 and 5 (QuickSelect).
local weaponButton = Instance.new("TextButton")
local weaponLabel = Instance.new("TextLabel")
do
	local colors = UiTheme.kitPalette
	weaponButton.Name = "WeaponButton"
	weaponButton.Visible = false
	weaponButton.Selectable = false
	weaponButton.BackgroundColor3 = Color3.fromRGB(table.unpack(colors.button))
	weaponButton.BackgroundTransparency = WEAPON_BUTTON_TRANSPARENCY
	weaponButton.TextColor3 = Color3.fromRGB(table.unpack(colors.gold))
	weaponButton.Font = Enum.Font.GothamBold
	weaponButton.Text = "" -- the name is the child label: a child ImageLabel (the ring) would draw over the button's own text
	weaponLabel.Name = "ItemName"
	weaponLabel.BackgroundTransparency = 1
	weaponLabel.Size = UDim2.fromScale(1, 1)
	weaponLabel.ZIndex = 3 -- above the ring and its icon
	weaponLabel.TextColor3 = Color3.fromRGB(table.unpack(colors.gold))
	weaponLabel.Font = Enum.Font.GothamBold
	weaponLabel.TextScaled = true
	weaponLabel.Text = ""
	local limit = Instance.new("UITextSizeConstraint")
	limit.MinTextSize = 7
	limit.MaxTextSize = 11
	limit.Parent = weaponLabel
	local inset = Instance.new("UIPadding")
	inset.PaddingLeft = UDim.new(0, WEAPON_BUTTON_PADDING)
	inset.PaddingRight = UDim.new(0, WEAPON_BUTTON_PADDING)
	inset.Parent = weaponLabel
	weaponLabel.Parent = weaponButton
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = weaponButton
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(table.unpack(colors.gold))
	stroke.Thickness = 1.5
	stroke.Parent = weaponButton
	weaponButton.Parent = gui
	EldoriaInput.bindButton("hotbarNext", weaponButton)
end

-- Slots and item name, or with touch the weapon button.
local function showSlots()
	local touch = isTouch()
	bar.Visible = not touch
	nameLabel.Visible = not touch
	weaponButton.Visible = touch and EldoriaInput.gameplayAllowed()
	local itemId = current.slots[current.selected]
	local item = if type(itemId) == "string" then ItemData.Get(itemId) else nil
	weaponLabel.Text = if item
		then UiLayout.shortItemName(item.Name)
		else Loc.format("touch.weapon", nil, "de-de")
	if touch then
		hovered = 0 -- a hidden slot gets no MouseLeave
		if tooltip then
			tooltip.hide()
		end
	end
end

local function layoutBar()
	showSlots()
	if isTouch() then
		local rect =
			UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y, SURVIVAL, ManaHud.visible()).weapon
		weaponButton.Position = UDim2.fromOffset(rect.x, rect.y)
		weaponButton.Size = UDim2.fromOffset(rect.w, rect.h)
		return
	end
	local hud = UiLayout.hud(viewportSize().X, math.max(current.size, 1), false, SURVIVAL, viewportSize().Y)
	bar.Size = UDim2.fromOffset(hud.hotbarWidth, hud.slotSize)
	bar.Position = UDim2.new(0.5, 0, 1, -hud.hotbarBottom)
	nameLabel.Size = UDim2.fromOffset(UiLayout.NAME_LABEL_WIDTH, UiLayout.NAME_LABEL_HEIGHT)
	nameLabel.TextSize = 15
	nameLabel.Position = UDim2.new(0.5, 0, 1, -hud.nameBottom)
	for _, slot in ipairs(slots) do
		slot.frame.Size = UDim2.fromOffset(hud.slotSize, hud.slotSize)
	end
end

-- Item id for a payload slot value, or nil for an empty ("") / unknown entry.
local function itemAt(index)
	local itemId = current.slots[index]
	if type(itemId) == "string" and itemId ~= "" and ItemData.Get(itemId) then
		return itemId
	end
	return nil
end

-- Rarity and wear of the worn piece in a slot, or nil when unknown. Never throws: input and state do not depend on it.
local function heldOf(index)
	if not (itemAt(index) and conditionClient and conditionView) then
		return nil
	end
	local ok, held = pcall(function()
		return conditionView.heldView((conditionClient.getStack(current.ids[index])))
	end)
	return if ok then held else nil
end

-- Rarity argument of slot.setItem and tooltip.setItem: the one of its record; without it false (name none) for a
-- rolled weapon, whose definition's rarity would be a guess, and nil (the definition) for every other item.
local function shownRarity(itemId, held)
	if held and held.rarity then
		return held.rarity
	end
	return if ShieldDefs.isConditioned(itemId) then false else nil
end

-- What the drawing of a slot depends on: item, rarity and wear.
local function slotKey(itemId, held)
	if not itemId or not held then
		return itemId
	end
	local wear = held.wear
	return table.concat({
		itemId,
		tostring(held.rarity),
		if wear then wear.tier .. " " .. tostring(wear.fraction) else "-",
	}, "|")
end

local function updateTooltip()
	if not tooltip then
		return
	end
	local itemId = hovered > 0 and itemAt(hovered) or nil
	if itemId then
		local held = heldOf(hovered)
		tooltip.setItem(itemId, held and held.lines, shownRarity(itemId, held))
		tooltip.show()
	else
		tooltip.hide()
	end
end

local function kindRgb(kind)
	local def = SlotKinds.get(kind)
	return def and Color3.fromRGB(def.color[1], def.color[2], def.color[3]) or ACCENT
end

-- Kind marking of one slot: a colour bar and short label along the bottom, and the kind icon (shown while the slot
-- holds no item, always on the healing slot). It is NOT inside the slot's own icon frame, which setItem(nil) clears.
local function decorate(slot, index)
	local kind = SlotKinds.ofHotbarSlot(index)
	local def = SlotKinds.get(kind)
	if not def then
		return
	end
	local kindBar = Instance.new("Frame")
	kindBar.Name = "KindBar"
	kindBar.AnchorPoint = Vector2.new(0.5, 1)
	kindBar.Position = UDim2.new(0.5, 0, 1, -3)
	kindBar.Size = UDim2.new(1, -10, 0, 3)
	kindBar.BackgroundColor3 = kindRgb(kind)
	kindBar.BorderSizePixel = 0
	kindBar.ZIndex = 5
	kindBar.Parent = slot.frame
	local text = Instance.new("TextLabel")
	text.Name = "KindLabel"
	text.AnchorPoint = Vector2.new(0, 1)
	text.Position = UDim2.new(0, 5, 1, -13)
	text.Size = UDim2.new(0.7, 0, 0, 11)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBold
	text.TextSize = 9
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextColor3 = kindRgb(kind)
	text.TextStrokeTransparency = 0.5
	text.Text = def.label
	text.ZIndex = 5
	text.Parent = slot.frame
	if HudIcons then
		local holder = Instance.new("Frame")
		holder.Name = "KindIconHolder"
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(0.5, 0.42)
		holder.Size = UDim2.fromScale(0.5, 0.5)
		holder.BackgroundTransparency = 1
		holder.ZIndex = 4
		holder.Parent = slot.frame
		local ratio = Instance.new("UIAspectRatioConstraint")
		ratio.AspectRatio = 1
		ratio.Parent = holder
		HudIcons.fromParts(holder, nil, def.parts, def.color)
		kindIcons[index] = holder
	end
	if index == SlotKinds.MANA_SLOT then
		-- Disabled look: a dark veil over the slot; the Hit button above it does nothing for this slot.
		local veil = Instance.new("Frame")
		veil.Name = "Disabled"
		veil.Size = UDim2.fromScale(1, 1)
		veil.BackgroundColor3 = Color3.new(0, 0, 0)
		veil.BackgroundTransparency = 0.5
		veil.BorderSizePixel = 0
		veil.ZIndex = 6
		veil.Parent = slot.frame
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = veil
	end
end

local function healingCount()
	return if QuickHeal then QuickHeal.count() else 0
end

-- Count label of slot 4 (the UiKit count label hides 1, here 1 and 0 matter).
local function drawHealing(slot)
	local count = healingCount()
	local label = slot.frame:FindFirstChild("Count", true)
	if label then
		label.Text = tostring(count)
		label.Visible = true
		label.TextTransparency = if count > 0 then 0 else 0.5
	end
	local icon = kindIcons[SlotKinds.HEAL_SLOT]
	local drawn = icon and icon:FindFirstChild("KindIcon")
	if drawn and HudIcons then
		HudIcons.setTransparency(drawn, if count > 0 then 0 else 0.6) -- the parts only, never the container
	end
end

-- Cooldown overlay of the healing slot. Per frame only setCooldown runs, never render().
local cooldownConnection = nil

local function stopCooldown()
	if cooldownConnection then
		cooldownConnection:Disconnect()
		cooldownConnection = nil
	end
end

-- Draws the current fraction on the slot that exists now (rebuild replaces the slots); true while it is running.
local function applyCooldown(): boolean
	local fraction = if QuickHeal then QuickHeal.cooldownFraction() else 0
	local slot = slots[SlotKinds.HEAL_SLOT]
	if slot then
		slot.setCooldown(fraction)
	end
	return slot ~= nil and fraction > 0
end

local function watchCooldown()
	if not applyCooldown() then
		stopCooldown()
	elseif not cooldownConnection then
		cooldownConnection = RunService.Heartbeat:Connect(function()
			if not applyCooldown() then
				stopCooldown()
			end
		end)
	end
end

local function render()
	if not kitReady then
		return
	end
	for i, slot in ipairs(slots) do
		local itemId = itemAt(i)
		local held = heldOf(i)
		local key = slotKey(itemId, held)
		if shownItem[i] ~= key then
			shownItem[i] = key
			local wear = held and held.wear
			slot.setItem(itemId, shownRarity(itemId, held))
			UiKit.wearBar(slot.frame, wear and wear.fraction, wear and wear.tier) -- nil removes the old bar
		end
		slot.setSelected(current.selected == i)
		local icon = kindIcons[i]
		if icon then
			icon.Visible = itemId == nil -- an item draws its own icon; the kind stays in the bar and label
		end
	end
	if slots[SlotKinds.HEAL_SLOT] then
		drawHealing(slots[SlotKinds.HEAL_SLOT])
	end
	watchCooldown()
	local selectedId = itemAt(current.selected)
	local selectedData = selectedId and ItemData.Get(selectedId) or nil
	nameLabel.Text = selectedData and selectedData.Name or ""
	updateTooltip()
end

local function moveTooltip()
	if not tooltip then
		return
	end
	local origin = gui.AbsolutePosition
	local view = gui.AbsoluteSize
	if view.X <= 0 or view.Y <= 0 then
		view = viewportSize()
	end
	-- GetMouseLocation is in full-screen pixels; the GUI origin sits below the top bar (DeviceSafeInsets
	-- makes AbsolutePosition negative by the inset), so remove the inset before subtracting the origin.
	local mouse = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
	tooltip.moveTo(mouse.X - origin.X, mouse.Y - origin.Y, view.X, view.Y)
end

-- A key or tap on slot `index`: SlotKinds decides (select intent, shared quick heal, or nothing for slot 5 and a failed kit).
local function pressSlot(index)
	local action = SlotKinds.hotbarPress(index, kitFailed)
	if action == "select" then
		selectRemote:FireServer(index)
	elseif action == "heal" and QuickHeal then
		QuickHeal.use()
	end
end

local function rebuild()
	for _, slot in ipairs(slots) do
		slot.destroy()
	end
	table.clear(slots)
	table.clear(kindIcons)
	table.clear(shownItem)
	hovered = 0
	for i = 1, current.size do
		local slot = UiKit.slot({
			parent = bar,
			name = "Slot" .. i,
			layoutOrder = i,
			keyLabel = UiLayout.slotKeyLabel(i),
		})
		-- Transparent click/hover surface above the slot's own children (their ZIndex is at most 8).
		local button = Instance.new("TextButton")
		button.Name = "Hit"
		button.Size = UDim2.fromScale(1, 1)
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.AutoButtonColor = false
		button.Text = ""
		button.ZIndex = 9
		button.Parent = slot.frame
		button.Activated:Connect(function()
			pressSlot(i)
		end)
		button.MouseEnter:Connect(function()
			hovered = i
			updateTooltip()
			moveTooltip()
		end)
		button.MouseMoved:Connect(function()
			if hovered == i then
				moveTooltip()
			end
		end)
		button.MouseLeave:Connect(function()
			if hovered == i then
				hovered = 0
				updateTooltip()
			end
		end)
		slots[i] = slot
		decorate(slot, i)
	end
	layoutBar()
end

stateRemote.OnClientEvent:Connect(function(newState)
	if
		type(newState) ~= "table"
		or type(newState.slots) ~= "table"
		or type(newState.ids) ~= "table"
		or type(newState.size) ~= "number"
	then
		return
	end
	local resized = newState.size ~= current.size
	current = newState
	if resized and kitReady then
		local ok, err = pcall(rebuild)
		if not ok then
			warn("[EldoriaHotbar] rebuild failed: " .. tostring(err))
		end
	end
	showSlots()
	render()
end)

for slot = 1, KEYS do
	EldoriaInput.on("hotbar" .. slot, function()
		-- In fallback mode the re-enabled Backpack owns the 1-9 keys; do not double them.
		if not kitFailed and slot <= current.size then
			pressSlot(slot)
		end
	end)
end
-- Replaces the gamepad switching of the CoreGui Backpack too.
EldoriaInput.on("hotbarPrevious", function()
	cycleRemote:FireServer(-1)
end)
EldoriaInput.on("hotbarNext", function()
	cycleRemote:FireServer(1)
end)

local function watchCamera()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutBar)
	end
end
watchCamera()
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutBar)
EldoriaInput.onChanged(layoutBar)
ManaHud.onChanged(layoutBar)
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	watchCamera()
	layoutBar()
end)

-- The hotbar replaces the default Backpack; only a failed UiKit brings it back.
if not kitFailed then
	pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, false)
end
requestRemote:FireServer()

-- UiKit loads last and asynchronously, so a slow or failed UI module can never delay input or the
-- state handler. On any failure the hotbar falls back to the default Backpack.
task.spawn(function()
	local ok, err = pcall(function()
		local module = script.Parent:WaitForChild("UiKit", 10)
		if not module then
			error("UiKit not found within 10s")
		end
		UiKit = require(module)
		local iconModule = script.Parent:WaitForChild("HudIcons", 10)
		if iconModule then
			local okIcons, icons = pcall(require, iconModule)
			HudIcons = if okIcons then icons else nil
		end
		tooltip = UiKit.tooltip({ parent = gui })
		rebuild()
		kitReady = true
		render()
	end)
	if not ok then
		kitFailed = true
		kitReady = false
		stopCooldown()
		for _, slot in ipairs(slots) do
			slot.destroy()
		end
		table.clear(slots)
		table.clear(kindIcons)
		if tooltip then
			tooltip.destroy()
			tooltip = nil
		end
		nameLabel.Text = ""
		warn("[Eldoria] Hotbar UI kit unavailable, using the default Backpack: " .. tostring(err))
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, true)
	end
end)

-- Weapon condition: optional, in its own thread because WaitForChild may yield. The hotbar has no teardown, so the
-- listener lives as long as the script.
task.spawn(function()
	local ok, err = pcall(function()
		local clientModule = script.Parent:WaitForChild("WeaponConditionClient", 10)
		local viewModule = ReplicatedStorage.Eldoria:WaitForChild("WeaponConditionView", 10)
		if not (clientModule and viewModule) then
			error("modules not found within 10s")
		end
		conditionView = require(viewModule)
		conditionClient = require(clientModule)
		conditionClient.onChanged(render)
		render()
	end)
	if not ok then
		warn("[EldoriaHotbar] weapon condition unavailable: " .. tostring(err))
	end
end)

-- Touch: the ring of the icon atlas under the item name of the weapon button. Optional, the drawn button stays without it.
task.spawn(function()
	local ok, err = pcall(function()
		local iconModule = script.Parent:WaitForChild("HudIcons", 10)
		local atlasModule = ReplicatedStorage.Eldoria:WaitForChild("HudIconAtlas", 10)
		local readinessModule = ReplicatedStorage.Eldoria:WaitForChild("LoadReadiness", 10)
		if not (iconModule and atlasModule and readinessModule) then
			error("modules not found within 10s")
		end
		local icons = require(iconModule)
		local skin = icons.skin(weaponButton, {
			atlas = require(atlasModule),
			owner = player,
			raceAttribute = require(readinessModule).RACE_ATTRIBUTE,
			ring = "ring-normal",
			onShown = function(shown)
				icons.setFrame(weaponButton, not shown, WEAPON_BUTTON_TRANSPARENCY)
			end,
		})
		local function follow()
			skin.enable(isTouch())
		end
		EldoriaInput.onChanged(follow)
		follow()
	end)
	if not ok then
		warn("[EldoriaHotbar] weapon button ring unavailable: " .. tostring(err))
	end
end)

-- Quick heal: the shared path of the G key (EldoriaClient installs it). Own thread: WaitForChild may yield.
task.spawn(function()
	local ok, err = pcall(function()
		local module = script.Parent:WaitForChild("QuickHeal", 10)
		if not module then
			error("QuickHeal not found within 10s")
		end
		QuickHeal = require(module)
		QuickHeal.onChanged(render)
		render()
	end)
	if not ok then
		QuickHeal = nil
		warn("[EldoriaHotbar] quick heal unavailable: " .. tostring(err))
	end
end)
