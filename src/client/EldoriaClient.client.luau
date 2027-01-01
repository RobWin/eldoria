--[[
	Eldoria – Client UI
	Inventory panel, crafting menu, and notifications.
	Toggle with the on-screen buttons or the actions "inventory" (B; E belongs to world prompts) and "crafting" (C), see InputMap; K opens the character sheet
	(EldoriaCharacterSheet, which also provides the restyled crafting panel, see UI-DESIGN.md U3).
	The action "quickHeal" (G) uses the best fitting healing item (HealingUse.pick) through QuickHeal, the same path as hotbar slot 4; the server decides.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local HealingUse = require(ReplicatedStorage.Eldoria.HealingUse)
local Loc = require(ReplicatedStorage.Eldoria.Loc)
local PlaceConfig = require(ReplicatedStorage.Eldoria.PlaceConfig)
local UiLayout = require(ReplicatedStorage.Eldoria.UiLayout)
local QuickHeal = require(script.Parent:WaitForChild("QuickHeal", 10))
local BowAmmo = require(script.Parent:WaitForChild("BowAmmo", 10))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput", 10))
local Remotes = ReplicatedStorage.Eldoria.Remotes

local player = Players.LocalPlayer
local inventory = {} -- local mirror of the server inventory
local charSheet = nil -- EldoriaCharacterSheet controller once UiKit has loaded (U3)
local kitFailed = false -- true: keep the old crafting panel, no character sheet

-- Palette
local BG = Color3.fromRGB(35, 30, 25)
local BG_LIGHT = Color3.fromRGB(50, 44, 36)
local ACCENT = Color3.fromRGB(200, 170, 90)
local TEXT = Color3.fromRGB(235, 228, 215)
local TEXT_DIM = Color3.fromRGB(160, 150, 135)

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaUI"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

-- ========================= NOTIFICATIONS =========================

local notifyFrame = Instance.new("Frame")
notifyFrame.Name = "Notifications"
notifyFrame.AnchorPoint = Vector2.new(0.5, 0)
notifyFrame.Position = UDim2.new(0.5, 0, 0, 12)
notifyFrame.Size = UDim2.fromOffset(600, 200)
notifyFrame.BackgroundTransparency = 1
notifyFrame.ZIndex = 20 -- above the inventory windows (ZIndex 10 on small screens)
notifyFrame.Parent = gui
local notifyLayout = Instance.new("UIListLayout")
notifyLayout.SortOrder = Enum.SortOrder.LayoutOrder
notifyLayout.Padding = UDim.new(0, 6)
notifyLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
notifyLayout.Parent = notifyFrame

-- Below the run panel or the abort progress while one of them shows.
local function placeNotifications()
	local runActive = type(player:GetAttribute("ExpeditionState")) == "string"
	local aborting = type(player:GetAttribute("ExpeditionAbortEndsAt")) == "number"
	notifyFrame.Position = UDim2.new(0.5, 0, 0, UiLayout.notificationTop(runActive, aborting))
end
player:GetAttributeChangedSignal("ExpeditionState"):Connect(placeNotifications)
player:GetAttributeChangedSignal("ExpeditionAbortEndsAt"):Connect(placeNotifications)
placeNotifications()

local COLOR_MAP = {
	green = Color3.fromRGB(120, 200, 110),
	red = Color3.fromRGB(220, 90, 80),
	yellow = Color3.fromRGB(230, 200, 110),
}

local function pushNotification(message, colorName)
	local label = Instance.new("TextLabel")
	-- One line keeps the 28 px minimum; a longer text (about 110 characters) wraps and the label grows.
	label.Size = UDim2.fromOffset(600, 28)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.TextWrapped = true
	label.BackgroundColor3 = BG
	label.BackgroundTransparency = 0.15
	label.TextColor3 = COLOR_MAP[colorName] or TEXT
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.Text = message
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 5)
	padding.Parent = label
	label.Parent = notifyFrame
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = label
	task.delay(3, function()
		for _i = 1, 10 do
			label.BackgroundTransparency += 0.085
			label.TextTransparency += 0.1
			task.wait(0.05)
		end
		label:Destroy()
	end)
end

local unknownKeys: { [string]: boolean } = {}
Remotes.Notify.OnClientEvent:Connect(function(message, colorName)
	local shown, unknown = Loc.resolve(message, player.LocaleId)
	if unknown and not unknownKeys[unknown] then
		unknownKeys[unknown] = true
		warn("[Loc] unknown message key: " .. unknown)
	end
	pushNotification(shown, colorName)
end)
BowAmmo.install(function(key)
	local shown = Loc.resolve({ key = key }, player.LocaleId)
	pushNotification(shown, "red")
end)

-- ========================= PANEL HELPERS =========================

local function makePanel(title, anchor, position)
	local panel = Instance.new("Frame")
	panel.AnchorPoint = anchor
	panel.Position = position
	panel.Size = UDim2.fromOffset(300, 380)
	panel.BackgroundColor3 = BG
	panel.BackgroundTransparency = 0.05
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = gui
	CollectionService:AddTag(panel, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = ACCENT
	stroke.Transparency = 0.5
	stroke.Thickness = 1.5
	stroke.Parent = panel

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Size = UDim2.new(1, 0, 0, 36)
	titleLabel.BackgroundColor3 = BG_LIGHT
	titleLabel.Text = title
	titleLabel.TextColor3 = ACCENT
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 18
	titleLabel.Parent = panel
	local tcorner = Instance.new("UICorner")
	tcorner.CornerRadius = UDim.new(0, 10)
	tcorner.Parent = titleLabel

	local close = Instance.new("TextButton")
	close.Size = UDim2.fromOffset(28, 28)
	close.Position = UDim2.new(1, -32, 0, 4)
	close.BackgroundColor3 = Color3.fromRGB(120, 60, 50)
	close.Text = "X"
	close.TextColor3 = TEXT
	close.Font = Enum.Font.GothamBold
	close.TextSize = 14
	close.Parent = panel
	local ccorner = Instance.new("UICorner")
	ccorner.CornerRadius = UDim.new(0, 6)
	ccorner.Parent = close

	return panel, close
end

-- ========================= INVENTORY PANEL =========================

local invPanel, invClose = makePanel("Inventory", Vector2.new(0, 0.5), UDim2.new(0, 16, 0.5, -150))
invPanel.Name = "InventoryListPanel" -- read by the tutorial (EldoriaFirstSuccess), like InventoryGridPanel

local invGrid = Instance.new("Frame")
invGrid.Position = UDim2.fromOffset(8, 44)
invGrid.Size = UDim2.new(1, -16, 1, -100)
invGrid.BackgroundTransparency = 1
invGrid.Parent = invPanel
local gridLayout = Instance.new("UIGridLayout")
gridLayout.CellSize = UDim2.fromOffset(62, 62)
gridLayout.CellPadding = UDim2.fromOffset(6, 6)
gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
gridLayout.Parent = invGrid

local invInfo = Instance.new("TextLabel")
invInfo.Name = "InfoLabel"
invInfo.Position = UDim2.new(0, 8, 1, -56)
invInfo.Size = UDim2.new(1, -16, 0, 48)
invInfo.BackgroundTransparency = 1
invInfo.TextColor3 = TEXT_DIM
invInfo.TextWrapped = true
invInfo.Font = Enum.Font.Gotham
invInfo.TextSize = 12
invInfo.TextXAlignment = Enum.TextXAlignment.Left
invInfo.Text = "Click an item: tools equip, consumables are used. ["
	.. HealingUse.KEY_NAME
	.. "] uses a healing item."
invInfo.Parent = invPanel

local function refreshInventory()
	for _, child in ipairs(invGrid:GetChildren()) do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	local order = {}
	for itemId in pairs(inventory) do
		table.insert(order, itemId)
	end
	table.sort(order, function(a, b)
		return (ItemData.Get(a) and ItemData.Get(a).Name or a)
			< (ItemData.Get(b) and ItemData.Get(b).Name or b)
	end)
	for _, itemId in ipairs(order) do
		local count = inventory[itemId]
		local data = ItemData.Get(itemId)
		if data and count > 0 then
			local slot = Instance.new("TextButton")
			slot.Size = UDim2.fromOffset(62, 62)
			slot.BackgroundColor3 = BG_LIGHT
			slot.Text = ""
			slot.LayoutOrder = table.find(order, itemId)
			slot.Parent = invGrid
			local scorner = Instance.new("UICorner")
			scorner.CornerRadius = UDim.new(0, 8)
			scorner.Parent = slot

			local icon = Instance.new("Frame")
			icon.AnchorPoint = Vector2.new(0.5, 0.5)
			icon.Position = UDim2.fromScale(0.35, 0.5)
			icon.Size = UDim2.fromOffset(26, 34)
			icon.BackgroundColor3 = data.Color
			icon.Parent = slot
			local icorner = Instance.new("UICorner")
			icorner.CornerRadius = UDim.new(0, 5)
			icorner.Parent = icon

			local countLabel = Instance.new("TextLabel")
			countLabel.AnchorPoint = Vector2.new(1, 1)
			countLabel.Position = UDim2.new(1, -4, 1, -4)
			countLabel.Size = UDim2.fromOffset(30, 16)
			countLabel.BackgroundTransparency = 1
			countLabel.Text = tostring(count)
			countLabel.TextColor3 = TEXT
			countLabel.Font = Enum.Font.GothamBold
			countLabel.TextSize = 13
			countLabel.TextXAlignment = Enum.TextXAlignment.Right
			countLabel.Parent = slot

			slot.MouseButton1Click:Connect(function()
				invInfo.Text = data.Name .. ": " .. data.Description
				Remotes.UseItemRequest:FireServer(itemId)
			end)
		end
	end
end

Remotes.SyncInventory.OnClientEvent:Connect(function(inv)
	BowAmmo.set(inv) -- the bow's ammo count; the bow connects no listener of its own (it could swallow this one's queue)
	inventory = inv
	QuickHeal.setInventory(inv)
	refreshInventory()
end)

-- ========================= CRAFTING PANEL =========================

local craftPanel, craftClose = makePanel("Crafting", Vector2.new(1, 0.5), UDim2.new(1, -16, 0.5, -150))

local craftList = Instance.new("ScrollingFrame")
craftList.Position = UDim2.fromOffset(8, 44)
craftList.Size = UDim2.new(1, -16, 1, -56)
craftList.BackgroundTransparency = 1
craftList.BorderSizePixel = 0
craftList.ScrollBarThickness = 4
craftList.CanvasSize = UDim2.new(0, 0, 0, 0)
craftList.AutomaticCanvasSize = Enum.AutomaticSize.Y
craftList.Parent = craftPanel
local craftLayout = Instance.new("UIListLayout")
craftLayout.SortOrder = Enum.SortOrder.LayoutOrder
craftLayout.Padding = UDim.new(0, 6)
craftLayout.Parent = craftList

local function ingredientText(ingredients)
	local parts = {}
	for itemId, count in pairs(ingredients) do
		local d = ItemData.Get(itemId)
		table.insert(parts, count .. "x " .. (d and d.Name or itemId))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

-- Text of a recipe the workbench does not allow yet, else nil. The level comes from the server as an attribute; a realm
-- has no settlement, so its gated recipes are shown as hub-only. The server refuses such a craft by itself.
local WORKBENCH_ATTRIBUTE = "EldoriaWorkbenchLevel"
local hasSettlement = PlaceConfig.boot(game.PlaceId, game.GameId).settlementChest
local function recipeLock(recipe)
	local key, level = UiLayout.recipeLock(recipe, player:GetAttribute(WORKBENCH_ATTRIBUTE), hasSettlement)
	return if key then Loc.format(key, { level = level }, player.LocaleId) or key else nil
end

local function refreshCrafting()
	for _, child in ipairs(craftList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local idx = 0
	for recipeId, recipe in pairs(ItemData.Recipes) do
		idx += 1
		local data = ItemData.Get(recipeId)
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -8, 0, 64)
		row.BackgroundColor3 = BG_LIGHT
		row.LayoutOrder = idx
		row.Parent = craftList
		local rcorner = Instance.new("UICorner")
		rcorner.CornerRadius = UDim.new(0, 8)
		rcorner.Parent = row

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Position = UDim2.fromOffset(10, 6)
		nameLabel.Size = UDim2.new(1, -20, 0, 20)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Text = data.Name
		nameLabel.TextColor3 = TEXT
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextSize = 15
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.Parent = row

		local ingLabel = Instance.new("TextLabel")
		ingLabel.Position = UDim2.fromOffset(10, 28)
		ingLabel.Size = UDim2.new(1, -90, 0, 30)
		ingLabel.BackgroundTransparency = 1
		local lock = recipeLock(recipe)
		ingLabel.Text = ingredientText(recipe.Ingredients) .. (if lock then "\n" .. lock else "")
		ingLabel.TextColor3 = TEXT_DIM
		ingLabel.Font = Enum.Font.Gotham
		ingLabel.TextSize = 12
		ingLabel.TextWrapped = true
		ingLabel.TextXAlignment = Enum.TextXAlignment.Left
		ingLabel.Parent = row

		local canCraft = lock == nil
		for itemId, count in pairs(recipe.Ingredients) do
			if (inventory[itemId] or 0) < count then
				canCraft = false
			end
		end

		local craftBtn = Instance.new("TextButton")
		craftBtn.AnchorPoint = Vector2.new(1, 0.5)
		craftBtn.Position = UDim2.new(1, -8, 0.5, 0)
		craftBtn.Size = UDim2.fromOffset(64, 30)
		craftBtn.BackgroundColor3 = canCraft and Color3.fromRGB(90, 130, 80) or Color3.fromRGB(70, 60, 55)
		craftBtn.Text = "Craft"
		craftBtn.TextColor3 = TEXT
		craftBtn.Font = Enum.Font.GothamBold
		craftBtn.TextSize = 13
		craftBtn.AutoButtonColor = canCraft
		craftBtn.Parent = row
		local bcorner = Instance.new("UICorner")
		bcorner.CornerRadius = UDim.new(0, 6)
		bcorner.Parent = craftBtn

		craftBtn.MouseButton1Click:Connect(function()
			Remotes.CraftRequest:FireServer(recipeId)
		end)
	end
end

Remotes.SyncInventory.OnClientEvent:Connect(function(inv)
	-- Listener order is not guaranteed: take the payload from the event, never from the other listener's variable.
	inventory = inv
	QuickHeal.setInventory(inv)
	if craftPanel.Visible then
		refreshCrafting()
	end
	if charSheet then
		charSheet.setInventory(inv)
	end
end)
player:GetAttributeChangedSignal(WORKBENCH_ATTRIBUTE):Connect(function()
	if craftPanel.Visible then
		refreshCrafting()
	end
	if charSheet then
		charSheet.setInventory(inventory) -- redraws the open crafting panel
	end
end)

-- ========================= TOGGLE BUTTONS & KEYS =========================

local function makeToggleButton(text, posX)
	local btn = Instance.new("TextButton")
	btn.AnchorPoint = Vector2.new(0, 1)
	btn.Position = UDim2.new(0, posX, 1, -14)
	btn.Size = UDim2.fromOffset(120, 36)
	local navy = require(ReplicatedStorage.Eldoria.UiTheme).kitPalette
	local gold = Color3.fromRGB(table.unpack(navy.gold))
	btn.BackgroundColor3 = Color3.fromRGB(table.unpack(navy.button))
	btn.BackgroundTransparency = 0.1
	btn.Text = text
	btn.TextColor3 = gold
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 15
	btn.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = btn
	local stroke = Instance.new("UIStroke")
	stroke.Color = gold
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = btn
	return btn
end

local invButton = makeToggleButton("Inventory [B]", 14)
local craftButton = makeToggleButton("Crafting [C]", 142)
-- Touch has the button "Menü" (EldoriaTouchHud) for both; the thumbstick is where these stand.
local function showToggleButtons()
	local shown = EldoriaInput.mode() ~= "touch"
	invButton.Visible, craftButton.Visible = shown, shown
end
showToggleButtons()
EldoriaInput.onChanged(showToggleButtons)

local invGridCtl = nil -- EldoriaInventoryGrid controller (G4a); nil until loaded

local function togglePanel(panel)
	if panel == invPanel and invGridCtl and invGridCtl.hasSnapshot() then
		invPanel.Visible = false
		invGridCtl.toggle() -- grid panel once a server snapshot exists; the count list stays the fallback
		return
	end
	if panel == craftPanel and charSheet and not kitFailed then
		charSheet.toggleCraft() -- restyled crafting panel (U3); the old one is the kitFailed fallback
		return
	end
	panel.Visible = not panel.Visible
	if panel == craftPanel and panel.Visible then
		refreshCrafting()
	end
end

invButton.MouseButton1Click:Connect(function()
	togglePanel(invPanel)
end)
craftButton.MouseButton1Click:Connect(function()
	togglePanel(craftPanel)
end)
for _, entry in ipairs({ { invPanel, invClose }, { craftPanel, craftClose } }) do
	local panel = entry[1]
	local function close()
		panel.Visible = false
	end
	entry[2].MouseButton1Click:Connect(close)
	EldoriaInput.registerPanel({ frame = panel, close = close })
end
-- The windows of EldoriaInventoryGrid. It replaces the grid and the loot frame when their size or layout changes; a
-- destroyed one unregisters itself. The equipment panel is shown with the grid, so Back closes both.
gui.ChildAdded:Connect(function(child)
	if child.Name == "InventoryGridPanel" or child.Name == "EquipmentPanel" then
		EldoriaInput.registerPanel({
			frame = child,
			items = true,
			close = function()
				if invGridCtl then
					invGridCtl.setVisible(false)
				end
			end,
		})
	elseif child.Name == "LootPanel" then
		EldoriaInput.registerPanel({
			frame = child,
			items = true,
			close = function()
				if invGridCtl then
					invGridCtl.closeLoot()
				end
			end,
		})
	end
end)

-- Intent only, through the same remote as a click in the inventory. The path itself lives in QuickHeal, so the G key
-- here and hotbar slot 4 (EldoriaHotbar) share it.
QuickHeal.install({
	healing = HealingUse,
	items = ItemData.Items,
	humanoid = function()
		local character = player.Character
		return character and character:FindFirstChildOfClass("Humanoid")
	end,
	fire = function(itemId)
		Remotes.UseItemRequest:FireServer(itemId)
	end,
	notify = pushNotification,
	-- Cooldown display only (server time, like EldoriaHealing); the server enforces the cooldown.
	readyAt = function()
		return player:GetAttribute(HealingUse.READY_ATTRIBUTE)
	end,
	now = function()
		return workspace:GetServerTimeNow()
	end,
})
QuickHeal.setInventory(inventory)
player:GetAttributeChangedSignal(HealingUse.READY_ATTRIBUTE):Connect(QuickHeal.refreshCooldown)

EldoriaInput.on("inventory", function()
	togglePanel(invPanel)
end)
EldoriaInput.on("itemsUse", function()
	if invGridCtl then
		invGridCtl.padUse()
	end
end)
EldoriaInput.on("itemsRotate", function()
	if invGridCtl then
		invGridCtl.padRotate()
	end
end)
EldoriaInput.on("crafting", function()
	togglePanel(craftPanel)
end)
EldoriaInput.on("quickHeal", function()
	QuickHeal.use()
end)

local lookPanel = nil -- EldoriaLookPanel controller, built on the first click
local function onLook(sheet)
	local ok, err = pcall(function()
		if not lookPanel then
			local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
			local Panel = require(script.Parent:WaitForChild("EldoriaLookPanel", 10))
			lookPanel = Panel.init({
				gui = gui,
				kit = UiKit,
				onSelect = function(raceId, slot, optionId)
					local folder = ReplicatedStorage.Eldoria:WaitForChild("LookRemotes", 10)
					local remote = folder and folder:WaitForChild("SelectLook", 10)
					if remote then
						remote:FireServer(raceId, slot, optionId)
					end
				end,
			})
		end
		lookPanel.toggle(sheet)
	end)
	if not ok then
		warn("[Eldoria] Look panel unavailable: " .. tostring(err))
	end
end

-- U3: the character sheet (K) and the restyled crafting panel live in EldoriaCharacterSheet. Everything
-- above is already live and synchronous; this loads afterwards. If UiKit or the module cannot load
-- (kitFailed) the old crafting panel above simply stays in use and K does nothing.
task.spawn(function()
	local ok, result = pcall(function()
		local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
		local Sheet = require(script.Parent:WaitForChild("EldoriaCharacterSheet", 10))
		return Sheet.init({
			gui = gui,
			kit = UiKit,
			onCraft = function(recipeId)
				Remotes.CraftRequest:FireServer(recipeId)
			end,
			recipeLock = recipeLock,
			onLook = onLook,
		})
	end)
	if ok and result then
		charSheet = result
		charSheet.setInventory(inventory)
		if craftPanel.Visible then
			craftPanel.Visible = false
			charSheet.toggleCraft()
		end
	else
		kitFailed = true
		warn("[Eldoria] Character sheet and new crafting panel unavailable: " .. tostring(result))
	end
end)

-- G4a: the grid inventory panel. It listens for the InventoryCommand remote (not created yet) and
-- reports hasSnapshot() = false until the first valid snapshot, so B keeps the count list until then.
task.spawn(function()
	local ok, result = pcall(function()
		local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
		local Grid = require(script.Parent:WaitForChild("EldoriaInventoryGrid", 10))
		return Grid.init({
			gui = gui,
			kit = UiKit,
			onToast = pushNotification,
			pilotRole = if RunService:IsStudio()
					and workspace:GetAttribute("EldoriaInventoryPilot") == true
				then PlaceConfig.role(game.PlaceId, game.GameId)
				else nil,
			onUse = function(itemId)
				Remotes.UseItemRequest:FireServer(itemId)
			end,
		})
	end)
	if ok and result then
		invGridCtl = result
		result.onFirstSnapshot = function()
			if invPanel.Visible then
				invPanel.Visible = false
				result.setVisible(true)
			end
		end
		-- A queued snapshot can already have been applied during init, before the callback existed.
		if result.hasSnapshot() then
			local cb = result.onFirstSnapshot
			result.onFirstSnapshot = nil
			cb()
		end
	else
		warn("[Eldoria] Grid inventory unavailable, keeping the count list: " .. tostring(result))
	end
end)

-- Weapon condition data (shown by the inventory grid and the hotbar). start() waits for its remote in its own thread.
task.spawn(function()
	local ok, err = pcall(function()
		require(script.Parent:WaitForChild("WeaponConditionClient", 10)).start()
	end)
	if not ok then
		warn("[Eldoria] weapon condition client unavailable: " .. tostring(err))
	end
end)

pushNotification("Welcome to Eldoria! Harvest resources, craft gear, and explore.", "yellow")
