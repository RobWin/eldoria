--[[
	Eldoria – character sheet (K) and restyled crafting panel (C), UI slice U3.

	ModuleScript. It creates NO ScreenGui: EldoriaClient passes its existing "EldoriaUI" gui, the loaded
	UiKit and an onCraft callback in an options table, so this module itself owns no remote and never
	talks to the server. Presentation only: the server stays authoritative for inventory and crafting.

	Character sheet (action "character", key K, also a close button; EldoriaInput ignores the key while a text
	box has focus):
	- A ViewportFrame shows a sanitised clone of the player's character (Archivable switched on and
	  restored, every LuaSourceContainer, Tool, Animator, ForceField and BillboardGui destroyed BEFORE the
	  clone is parented, all parts anchored). It is built once when the panel opens and rebuilt only while
	  open, debounced, on CharacterAppearanceLoaded and changes of RaceId / EldoriaCustomBody /
	  EldoriaVisualStatus / EldoriaAppearanceRev. All connections are dropped on close and on
	  CharacterRemoving. No per-frame work.
	- Honest stats only: live Health/MaxHealth, race name, base walk speed (16 x RaceData.WalkSpeedMult;
	  the multiplier is not replicated, so the shared RaceData is read), DamageMult and HarvestBonus
	  (character attributes), Hunger/Thirst (hardcore mode only) and Energy (player attributes, '--' when missing).
	- One "Main hand" slot with the Tool currently held; a rolled weapon shows the rarity of its own record like the
	  hotbar, and "?" while that is unknown (WeaponConditionView). No wear bar. No equipment or
	  progression rows: those systems do not exist.

	Crafting panel (key C is bound by EldoriaClient): recipe rows with ingredient slots (owned/needed),
	a result slot and a Craft button that is enabled only when the counts suffice. The recipe data and
	the craft intent are the same as the old panel; onCraft(recipeId) fires the existing remote. A rolled weapon would
	show "?" in a recipe row; no recipe uses one today.

	Studio rendering is UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[CharacterSheet] ReplicatedStorage.Eldoria not found.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[CharacterSheet] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local ItemData = loadShared("ItemData")
local RaceData = loadShared("RaceData")
local UiLayout = loadShared("UiLayout")
local UiTheme = loadShared("UiTheme")
local Adapter = loadShared("SurvivorCoreAdapter")
local GameMode = loadShared("GameMode")
local Loc = loadShared("Loc")

local SURVIVAL = GameMode.rules(GameMode.CURRENT).survival -- Hunger/Thirst exist in hardcore mode only
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput", LOAD_TIMEOUT))
local palette = UiTheme.palette
local REBUILD_DELAY = 0.3
local BASE_WALK_SPEED = 16 -- RaceData.WalkSpeedMult scales this (see EldoriaRaceSystem applyRace)
local WATCHED_ATTRIBUTES = { "RaceId", "EldoriaCustomBody", "EldoriaVisualStatus", "EldoriaAppearanceRev" }
local STAT_ROW_HEIGHT = 20

local CharacterSheet = {}

local function rgb(values)
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Item id of a held Tool: the server-set ItemId attribute, else a unique match on the tool name.
local function toolItemId(tool)
	for _, attribute in ipairs({ "ItemId", "_ItemId" }) do
		local value = tool:GetAttribute(attribute)
		if type(value) == "string" and ItemData.Get(value) then
			return value
		end
	end
	for itemId, def in pairs(ItemData.Items) do
		if def.Name == tool.Name then
			return itemId
		end
	end
	return nil
end

-- Clone of the character that is safe to show in a ViewportFrame, or nil if cloning is not possible.
local function sanitisedClone(character)
	local clone = nil
	local wasArchivable = character.Archivable
	pcall(function()
		character.Archivable = true
		clone = character:Clone()
	end)
	pcall(function()
		character.Archivable = wasArchivable
	end)
	if not clone then
		return nil
	end
	local doomed = {}
	for _, descendant in ipairs(clone:GetDescendants()) do
		if
			descendant:IsA("LuaSourceContainer")
			or descendant:IsA("Tool")
			or descendant:IsA("Animator")
			or descendant:IsA("ForceField")
			or descendant:IsA("BillboardGui")
			or descendant:IsA("Sound")
		then
			table.insert(doomed, descendant)
		end
	end
	for _, item in ipairs(doomed) do
		item:Destroy()
	end
	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
		end
	end
	return clone
end

local function makeLabel(parent, props)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = props.font or Enum.Font.Gotham
	label.TextSize = props.textSize or 13
	label.TextColor3 = rgb(props.color or palette.text)
	label.TextXAlignment = props.xAlign or Enum.TextXAlignment.Left
	label.TextWrapped = props.wrapped or false
	label.Text = props.text or ""
	label.Size = props.size
	label.Position = props.position or UDim2.fromOffset(0, 0)
	label.AnchorPoint = props.anchor or Vector2.new(0, 0)
	label.Name = props.name or "Label"
	label.Parent = parent
	return label
end

local function makeCloseButton(panel)
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -4, 0, 2)
	close.Size = UDim2.fromOffset(24, 24)
	close.BackgroundColor3 = rgb(palette.danger)
	close.Text = "X"
	close.TextColor3 = rgb(palette.text)
	close.Font = Enum.Font.GothamBold
	close.TextSize = 13
	close.ZIndex = 10
	close.Parent = panel
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = close
	return close
end

-- options: gui (the existing ScreenGui), kit (UiKit), onCraft(recipeId) (fires the existing remote),
-- recipeLock(recipe) -> text or nil (optional; a locked recipe shows the text and cannot be crafted),
-- onLook(sheetFrame) (opens the look panel, which closes with the sheet).
-- Returns { toggleSheet, toggleCraft, setInventory, isSheetOpen, isCraftOpen }.
function CharacterSheet.init(options)
	local gui = options.gui
	local kit = options.kit
	local onCraft = options.onCraft
	local recipeLock = options.recipeLock
	local onLook = options.onLook
	local player = Players.LocalPlayer

	local inventory = {}

	---------------------------------------------------------------------------------------------
	-- Character sheet
	---------------------------------------------------------------------------------------------

	local sheet, sheetContent = kit.panel({
		parent = gui,
		name = "CharacterSheet",
		title = "Character",
		visible = false,
		size = UDim2.fromOffset(UiLayout.SHEET_WIDTH, UiLayout.SHEET_HEIGHT),
		zIndex = 5,
	})
	CollectionService:AddTag(sheet, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
	local sheetClose = makeCloseButton(sheet)

	-- Title bar, left of Close. Shown only once the character has a race (renderStats).
	local lookButton = Instance.new("TextButton")
	lookButton.Name = "Look"
	lookButton.AnchorPoint = Vector2.new(1, 0)
	lookButton.Position = UDim2.new(1, -32, 0, 2)
	lookButton.Size = UDim2.fromOffset(84, 24)
	lookButton.BackgroundColor3 = rgb(palette.borderDark)
	lookButton.Text = Loc.format("look.button", nil, player.LocaleId)
	lookButton.TextColor3 = rgb(palette.text)
	lookButton.Font = Enum.Font.GothamBold
	lookButton.TextSize = 13
	lookButton.ZIndex = 10
	lookButton.Visible = false
	lookButton.Parent = sheet
	local lookCorner = Instance.new("UICorner")
	lookCorner.CornerRadius = UDim.new(0, 5)
	lookCorner.Parent = lookButton
	lookButton.MouseButton1Click:Connect(function()
		if onLook then
			onLook(sheet)
		end
	end)

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Preview"
	viewport.Position = UDim2.fromOffset(10, 10)
	viewport.Size = UDim2.new(0, 190, 1, -20)
	viewport.BackgroundColor3 = rgb(palette.backgroundDeep)
	viewport.BorderSizePixel = 0
	viewport.Ambient = Color3.fromRGB(150, 150, 150)
	viewport.LightColor = Color3.fromRGB(255, 240, 220)
	viewport.ZIndex = 6
	viewport.Parent = sheetContent
	local viewportCorner = Instance.new("UICorner")
	viewportCorner.CornerRadius = UDim.new(0, 6)
	viewportCorner.Parent = viewport
	local placeholder = makeLabel(sheetContent, {
		name = "PreviewPlaceholder",
		text = "Preview unavailable",
		color = palette.textDim,
		xAlign = Enum.TextXAlignment.Center,
		size = UDim2.fromOffset(190, 40),
		position = UDim2.fromOffset(10, 20),
		wrapped = true,
	})
	placeholder.ZIndex = 7
	placeholder.Visible = false

	local statsBox = Instance.new("Frame")
	statsBox.Name = "Stats"
	statsBox.Position = UDim2.fromOffset(212, 10)
	statsBox.Size = UDim2.new(1, -222, 0, 8 * STAT_ROW_HEIGHT + 12)
	statsBox.BackgroundColor3 = rgb(palette.backgroundDeep)
	statsBox.BorderSizePixel = 0
	statsBox.ZIndex = 6
	statsBox.Parent = sheetContent
	local statsCorner = Instance.new("UICorner")
	statsCorner.CornerRadius = UDim.new(0, 6)
	statsCorner.Parent = statsBox

	local statRows = {} -- [index] = { label, value }

	local handCaption = makeLabel(sheetContent, {
		name = "HandCaption",
		text = "Main hand",
		font = Enum.Font.GothamBold,
		color = palette.accent,
		size = UDim2.fromOffset(120, 18),
		position = UDim2.fromOffset(212, 10 + 8 * STAT_ROW_HEIGHT + 22),
	})
	handCaption.ZIndex = 7
	local handSlot = kit.slot({
		parent = sheetContent,
		name = "MainHand",
		position = UDim2.fromOffset(212, 10 + 8 * STAT_ROW_HEIGHT + 44),
	})
	handSlot.frame.ZIndex = 7
	local handName = makeLabel(sheetContent, {
		name = "HandName",
		text = "Empty",
		color = palette.textDim,
		size = UDim2.new(1, -290, 0, 56),
		position = UDim2.fromOffset(212 + 64, 10 + 8 * STAT_ROW_HEIGHT + 44),
		wrapped = true,
	})
	handName.ZIndex = 7

	local function gatherFields()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local raceId = character and character:GetAttribute("RaceId")
		local race = if type(raceId) == "string" then RaceData.Get(raceId) else nil
		local function percent(value)
			local fraction = Adapter.survivalFraction(value)
			return fraction and fraction * 100 or nil
		end
		local fields = {
			health = humanoid and humanoid.Health or nil,
			maxHealth = humanoid and humanoid.MaxHealth or nil,
			race = race and race.Name or nil,
			walkSpeed = race and BASE_WALK_SPEED * race.WalkSpeedMult or nil,
			damageMult = character and character:GetAttribute("DamageMult") or nil,
			harvestBonus = character and character:GetAttribute("HarvestBonus") or nil,
			energy = percent(player:GetAttribute("Energy")),
		}
		if SURVIVAL then
			for _, stat in ipairs(Adapter.SURVIVAL_STATS) do
				fields[string.lower(stat.name)] = percent(player:GetAttribute(stat.name))
			end
		end
		return fields
	end

	local function renderStats()
		local body = player.Character
		lookButton.Visible = onLook ~= nil and body ~= nil and type(body:GetAttribute("RaceId")) == "string"
		local lines = UiLayout.statLines(gatherFields(), SURVIVAL)
		for index, line in ipairs(lines) do
			local row = statRows[index]
			if not row then
				local y = 6 + (index - 1) * STAT_ROW_HEIGHT
				row = {
					label = makeLabel(statsBox, {
						name = "StatLabel" .. index,
						color = palette.textDim,
						size = UDim2.new(0.55, -8, 0, STAT_ROW_HEIGHT),
						position = UDim2.fromOffset(8, y),
					}),
					value = makeLabel(statsBox, {
						name = "StatValue" .. index,
						font = Enum.Font.GothamMedium,
						xAlign = Enum.TextXAlignment.Right,
						size = UDim2.new(0.45, -8, 0, STAT_ROW_HEIGHT),
						position = UDim2.new(0.55, 0, 0, y),
					}),
				}
				row.label.ZIndex = 7
				row.value.ZIndex = 7
				statRows[index] = row
			end
			row.label.Text = line.label
			row.value.Text = line.value
			row.value.TextColor3 = rgb(if line.value == "--" then palette.textDim else palette.text)
		end
	end

	-- Weapon condition modules; nil until loaded (or for good when they fail).
	local conditionClient = nil
	local conditionView = nil

	-- Rarity argument of handSlot.setItem. Never throws: the rest of the sheet does not depend on it.
	local function handRarity(itemId, instanceId)
		if conditionClient and conditionView and instanceId then
			local ok, held = pcall(function()
				return conditionView.heldView((conditionClient.getStack(instanceId)))
			end)
			if ok and held and held.rarity then
				return held.rarity
			end
		end
		return kit.shownRarity(itemId)
	end

	local function renderHand()
		local character = player.Character
		local tool = character and character:FindFirstChildOfClass("Tool")
		local itemId = tool and toolItemId(tool) or nil
		local def = itemId and ItemData.Get(itemId) or nil
		if def then
			handSlot.setItem(itemId, handRarity(itemId, tool:GetAttribute("InstanceId")))
			handName.Text = def.Name
		else
			handSlot.setItem(nil)
			handName.Text = tool and tool.Name or "Empty"
		end
	end

	local function clearPreview()
		for _, child in ipairs(viewport:GetChildren()) do
			if not child:IsA("UICorner") then
				child:Destroy()
			end
		end
		viewport.CurrentCamera = nil
	end

	local function buildPreview()
		clearPreview()
		local character = player.Character
		local clone = character and sanitisedClone(character) or nil
		placeholder.Visible = clone == nil
		if not clone then
			return
		end
		local okFrame = pcall(function()
			clone:PivotTo(CFrame.new(0, 0, 0))
			local boxCFrame, boxSize = clone:GetBoundingBox()
			clone.Parent = viewport
			local camera = Instance.new("Camera")
			camera.FieldOfView = 35
			local distance = UiLayout.viewportCameraDistance(boxSize.X, boxSize.Y, camera.FieldOfView)
			local target = boxCFrame.Position
			-- The character looks toward -Z, so the camera sits in front, slightly to the side.
			camera.CFrame = CFrame.lookAt(target + Vector3.new(distance * 0.3, 0, -distance), target)
			camera.Parent = viewport
			viewport.CurrentCamera = camera
		end)
		if not okFrame then
			clearPreview()
			placeholder.Visible = true
		end
	end

	-- Connections that exist only while the sheet is open.
	local connections = {}
	local rebuildToken = 0
	local sheetOpen = false

	local function disconnectAll()
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		connections = {}
		rebuildToken += 1 -- cancels a pending debounced rebuild
	end

	local function scheduleRebuild()
		rebuildToken += 1
		local token = rebuildToken
		task.delay(REBUILD_DELAY, function()
			if sheetOpen and token == rebuildToken then
				buildPreview()
				renderStats()
				renderHand()
			end
		end)
	end

	local function connect(signal, handler)
		table.insert(connections, signal:Connect(handler))
	end

	local function closeSheet()
		if not sheetOpen then
			return
		end
		sheetOpen = false
		disconnectAll()
		clearPreview()
		sheet.Visible = false
	end

	local function openSheet()
		sheetOpen = true
		local size = gui.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			local camera = Workspace.CurrentCamera
			size = camera and camera.ViewportSize or Vector2.new(1280, 720)
		end
		local camera = Workspace.CurrentCamera
		local screenH = camera and camera.ViewportSize.Y -- the HUD covers the top bar too
		local rect = UiLayout.sheetRect(size.X, size.Y, SURVIVAL, screenH)
		sheet.Position = UDim2.fromOffset(rect.x, rect.y)
		sheet.Size = UDim2.fromOffset(rect.w, rect.h)
		sheet.Visible = true
		buildPreview()
		renderStats()
		renderHand()

		connect(player.CharacterAppearanceLoaded, scheduleRebuild)
		connect(player.CharacterRemoving, closeSheet)
		if SURVIVAL then
			for _, stat in ipairs(Adapter.SURVIVAL_STATS) do
				connect(player:GetAttributeChangedSignal(stat.name), renderStats)
			end
		end
		connect(player:GetAttributeChangedSignal("Energy"), renderStats)
		local character = player.Character
		if character then
			for _, attribute in ipairs(WATCHED_ATTRIBUTES) do
				connect(character:GetAttributeChangedSignal(attribute), scheduleRebuild)
			end
			connect(character:GetAttributeChangedSignal("RaceId"), renderStats)
			connect(character:GetAttributeChangedSignal("DamageMult"), renderStats)
			connect(character:GetAttributeChangedSignal("HarvestBonus"), renderStats)
			connect(character.ChildAdded, renderHand)
			connect(character.ChildRemoved, renderHand)
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				connect(humanoid:GetPropertyChangedSignal("Health"), renderStats)
				connect(humanoid:GetPropertyChangedSignal("MaxHealth"), renderStats)
			end
		end
	end

	local function toggleSheet()
		if sheetOpen then
			closeSheet()
		else
			openSheet()
		end
	end

	-- Weapon condition: optional, in its own thread because WaitForChild and require may yield. One listener for the life
	-- of the module (the sheet has no teardown); it is not in `connections`, so opening the sheet again adds none.
	task.spawn(function()
		local ok, err = pcall(function()
			local view = loadShared("WeaponConditionView")
			local clientModule = script.Parent:WaitForChild("WeaponConditionClient", LOAD_TIMEOUT)
			if not clientModule then
				error("WeaponConditionClient not found within " .. LOAD_TIMEOUT .. "s")
			end
			conditionClient = require(clientModule)
			conditionView = view
			local function refreshHand()
				if sheetOpen then
					renderHand()
				end
			end
			conditionClient.onChanged(refreshHand)
			refreshHand()
		end)
		if not ok then
			warn("[CharacterSheet] weapon condition unavailable: " .. tostring(err))
		end
	end)

	sheetClose.MouseButton1Click:Connect(closeSheet)

	EldoriaInput.registerPanel({ frame = sheet, close = closeSheet })
	EldoriaInput.on("character", toggleSheet)

	---------------------------------------------------------------------------------------------
	-- Crafting panel
	---------------------------------------------------------------------------------------------

	local craft, craftContent = kit.panel({
		parent = gui,
		name = "CraftingPanel",
		title = "Crafting",
		visible = false,
		size = UDim2.fromOffset(360, 400),
		anchorPoint = Vector2.new(1, 0.5),
		position = UDim2.new(1, -16, 0.5, -150),
		zIndex = 5,
	})
	CollectionService:AddTag(craft, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
	local craftClose = makeCloseButton(craft)

	local craftList = Instance.new("ScrollingFrame")
	craftList.Name = "Recipes"
	craftList.Position = UDim2.fromOffset(8, 8)
	craftList.Size = UDim2.new(1, -16, 1, -16)
	craftList.BackgroundTransparency = 1
	craftList.BorderSizePixel = 0
	craftList.ScrollBarThickness = 4
	craftList.CanvasSize = UDim2.new(0, 0, 0, 0)
	craftList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	craftList.ZIndex = 6
	craftList.Parent = craftContent
	local craftLayout = Instance.new("UIListLayout")
	craftLayout.SortOrder = Enum.SortOrder.LayoutOrder
	craftLayout.Padding = UDim.new(0, 6)
	craftLayout.Parent = craftList

	local SLOT = 40
	local SLOT_STEP = 46

	local function itemName(itemId)
		local def = ItemData.Get(itemId)
		return def and def.Name or itemId
	end

	local function ingredientOrder(recipe)
		local ids = {}
		for itemId in pairs(recipe.Ingredients) do
			table.insert(ids, itemId)
		end
		table.sort(ids, function(a, b)
			return itemName(a) < itemName(b)
		end)
		return ids
	end

	local function refreshCrafting()
		for _, child in ipairs(craftList:GetChildren()) do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		for order, recipeId in ipairs(UiLayout.recipeOrder(ItemData.Recipes, itemName)) do
			local recipe = ItemData.Recipes[recipeId]
			local row = Instance.new("Frame")
			row.Name = "Recipe_" .. recipeId
			row.Size = UDim2.new(1, -8, 0, 84)
			row.BackgroundColor3 = rgb(palette.panel)
			row.BorderSizePixel = 0
			row.LayoutOrder = order
			row.ZIndex = 7
			row.Parent = craftList
			local rowCorner = Instance.new("UICorner")
			rowCorner.CornerRadius = UDim.new(0, 6)
			rowCorner.Parent = row
			local rowStroke = Instance.new("UIStroke")
			rowStroke.Color = rgb(palette.borderDark)
			rowStroke.Thickness = 1
			rowStroke.Parent = row

			local nameLabel = makeLabel(row, {
				name = "Name",
				text = itemName(recipeId),
				font = Enum.Font.GothamBold,
				textSize = 14,
				size = UDim2.new(1, -90, 0, 18),
				position = UDim2.fromOffset(8, 4),
			})
			nameLabel.ZIndex = 8
			local lock = if recipeLock then recipeLock(recipe) else nil
			if lock then
				local lockLabel = makeLabel(row, {
					name = "Lock",
					text = lock,
					textSize = 12,
					color = palette.danger,
					xAlign = Enum.TextXAlignment.Right,
					size = UDim2.new(1, -16, 0, 18),
					position = UDim2.fromOffset(8, 4),
				})
				lockLabel.ZIndex = 8
			end

			local ids = ingredientOrder(recipe)
			for index, itemId in ipairs(ids) do
				local need = recipe.Ingredients[itemId]
				local owned = inventory[itemId] or 0
				local x = 8 + (index - 1) * SLOT_STEP
				local slot = kit.slot({
					parent = row,
					name = "Ingredient" .. index,
					size = UDim2.fromOffset(SLOT, SLOT),
					position = UDim2.fromOffset(x, 24),
				})
				slot.frame.ZIndex = 8
				slot.setItem(itemId, kit.shownRarity(itemId))
				local countLabel = makeLabel(row, {
					name = "Count" .. index,
					text = owned .. "/" .. need,
					textSize = 12,
					color = if owned >= need then palette.success else palette.danger,
					xAlign = Enum.TextXAlignment.Center,
					size = UDim2.fromOffset(SLOT, 14),
					position = UDim2.fromOffset(x, 24 + SLOT + 1),
				})
				countLabel.ZIndex = 8
			end

			local resultX = 8 + #ids * SLOT_STEP + 14
			local arrow = makeLabel(row, {
				name = "Arrow",
				text = ">",
				font = Enum.Font.GothamBold,
				textSize = 18,
				color = palette.accent,
				xAlign = Enum.TextXAlignment.Center,
				size = UDim2.fromOffset(14, SLOT),
				position = UDim2.fromOffset(resultX - 16, 24),
			})
			arrow.ZIndex = 8
			local resultSlot = kit.slot({
				parent = row,
				name = "Result",
				size = UDim2.fromOffset(SLOT, SLOT),
				position = UDim2.fromOffset(resultX, 24),
			})
			resultSlot.frame.ZIndex = 8
			resultSlot.setItem(recipeId, kit.shownRarity(recipeId))

			local can = lock == nil and UiLayout.canCraft(recipe, inventory)
			local craftBtn = Instance.new("TextButton")
			craftBtn.Name = "Craft"
			craftBtn.AnchorPoint = Vector2.new(1, 0.5)
			craftBtn.Position = UDim2.new(1, -8, 0.5, 0)
			craftBtn.Size = UDim2.fromOffset(64, 30)
			craftBtn.BackgroundColor3 = if can then Color3.fromRGB(90, 130, 80) else rgb(palette.borderDark)
			craftBtn.Text = "Craft"
			craftBtn.TextColor3 = if can then rgb(palette.text) else rgb(palette.textDim)
			craftBtn.Font = Enum.Font.GothamBold
			craftBtn.TextSize = 13
			craftBtn.AutoButtonColor = can
			craftBtn.ZIndex = 9
			craftBtn.Parent = row
			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 6)
			btnCorner.Parent = craftBtn
			craftBtn.MouseButton1Click:Connect(function()
				if lock == nil and UiLayout.canCraft(recipe, inventory) and onCraft then
					onCraft(recipeId)
				end
			end)
		end
	end

	local function closeCraft()
		craft.Visible = false
	end
	craftClose.MouseButton1Click:Connect(closeCraft)
	EldoriaInput.registerPanel({ frame = craft, close = closeCraft })

	local function toggleCraft()
		craft.Visible = not craft.Visible
		if craft.Visible then
			refreshCrafting()
		end
	end

	local controller = {}
	controller.toggleSheet = toggleSheet
	controller.toggleCraft = toggleCraft
	controller.isSheetOpen = function()
		return sheetOpen
	end
	controller.isCraftOpen = function()
		return craft.Visible
	end
	function controller.setInventory(inv)
		inventory = if type(inv) == "table" then inv else {}
		if craft.Visible then
			refreshCrafting()
		end
	end
	return controller
end

return CharacterSheet
