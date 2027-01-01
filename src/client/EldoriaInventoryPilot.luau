-- Presentation over EldoriaInventoryGrid's validated model and command sender.
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local LocalizationService = game:GetService("LocalizationService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local EldoriaInput = require(script.Parent.EldoriaInput)

local Pilot = {}
local tokens = {
	frame = Color3.fromRGB(26, 37, 53),
	surface = Color3.fromRGB(37, 51, 72),
	selected = Color3.fromRGB(98, 77, 42),
	steel = Color3.fromRGB(139, 103, 58),
	gold = Color3.fromRGB(234, 185, 88),
	text = Color3.fromRGB(246, 238, 220),
	cell = 56,
	target = 48,
	gap = 6,
	pad = 10,
	wide = 740,
	openTime = 0.2,
	pressTime = 0.11,
	selectTime = 0.18,
}
local strings = {
	title = { "Backpack", "Rucksack" },
	close = { "Close", "Schließen" },
	items = { "Items", "Gegenstände" },
	compare = { "Equipment", "Ausrüstung" },
	previewLoading = { "Loading character…", "Figur lädt…" },
	previewUnavailable = { "Preview unavailable", "Vorschau nicht verfügbar" },
	previewSync = { "Updating equipment…", "Ausrüstung wird aktualisiert…" },
	blocked = { "Offhand blocked by a two-handed weapon.", "Nebenhand durch Zweihandwaffe gesperrt." },
	weaponHint = { "Attack preview applies when held.", "Angriffsvorschau gilt für die gezogene Waffe." },
	pick = { "Select an item.", "Wähle einen Gegenstand." },
	empty = { "Backpack is empty.", "Der Rucksack ist leer." },
	full = { "Full", "Voll" },
	equip = { "Equip", "Ausrüsten" },
	wait = { "Waiting…", "Bitte warten…" },
	refused = { "Cannot equip this item.", "Dieser Gegenstand kann nicht ausgerüstet werden." },
	noRoom = { "Make room for the replaced item.", "Schaffe Platz für den ausgetauschten Gegenstand." },
	retry = { "Check your inventory and try again.", "Prüfe dein Inventar und versuche es erneut." },
	stale = { "Inventory changed. Check and retry.", "Inventar geändert. Prüfe es und versuche es erneut." },
	current = { "Currently equipped", "Derzeit ausgerüstet" },
	equipped = { "Equipped", "Ausgerüstet" },
	free = { "Slot empty", "Platz frei" },
	carried = { "Carried • at risk in this run", "Mitgeführt • im Lauf gefährdet" },
	hub = { "Safe from run loss • Hub backpack", "Vor Laufverlust geschützt • Hub-Rucksack" },
	reserved = { "Reserved stack", "Reservierter Stapel" },
	backpack = { "In backpack", "Im Rucksack" },
	armor = { "Base armor", "Grundrüstung" },
	stash = { "Use the settlement chest to stash items.", "Nutze die Siedlungstruhe zum Verstauen." },
}

local function make(class, parent, props)
	local object = Instance.new(class)
	for key, value in pairs(props) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

local function textObject(class, parent, text, size)
	local object = make(class, parent, {
		BorderSizePixel = 0,
		BackgroundColor3 = tokens.surface,
		BackgroundTransparency = if class == "TextLabel" then 1 else 0,
		Text = text,
		TextWrapped = true,
		TextColor3 = tokens.text,
		Font = Enum.Font.GothamMedium,
		TextSize = size or 15,
	})
	return object
end

local function button(parent, text, width)
	local result = textObject("TextButton", parent, text)
	result.Size = UDim2.fromOffset(width, tokens.target)
	return result
end

local function scroll(parent)
	return make("ScrollingFrame", parent, {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 5,
		Selectable = false,
	})
end

function Pilot.new(opts)
	local gui, model, state = opts.gui, opts.model, opts.state
	local locale = LocalizationService.RobloxLocaleId
	local language = if opts.loc.language(locale) == "de" then 2 else 1
	local function t(key)
		return strings[key][language]
	end
	local function name(id)
		local def = opts.defs[id]
		return opts.loc.itemName(id, if def then def.Name else id, locale)
	end

	local root = make("Frame", gui, {
		Name = "InventoryPilotPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = tokens.frame,
		BorderSizePixel = 0,
		ZIndex = 15,
		Active = true,
		Visible = false,
	})
	CollectionService:AddTag(root, "EldoriaCursorPanel")
	make("UICorner", root, { CornerRadius = UDim.new(0, 9) })
	make("UIStroke", root, { Color = tokens.steel })
	local title = textObject("TextLabel", root, "", 18)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Position = UDim2.fromOffset(tokens.pad, tokens.pad)
	title.Size = UDim2.new(1, -128, 0, tokens.target)
	local close = button(root, t("close"), 96)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -tokens.pad, 0, tokens.pad)

	local tabItems = button(root, t("items"), 108)
	local tabDetails = button(root, t("compare"), 108)
	tabItems.Position = UDim2.fromOffset(tokens.pad, 64)
	tabDetails.Position = UDim2.new(0.5, 0, 0, 64)

	local grid = scroll(root)
	grid.AutomaticCanvasSize = Enum.AutomaticSize.None
	grid.ScrollingDirection = Enum.ScrollingDirection.XY
	local backing = make("Frame", grid, {
		BackgroundColor3 = tokens.frame,
		BorderSizePixel = 0,
	})
	local stackLayer = make("Frame", grid, {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 2,
	})
	local empty = textObject("TextLabel", root, t("empty"))
	local details = scroll(root)
	make("UIListLayout", details, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) })
	local function paragraph(order)
		local result = textObject("TextLabel", details, "")
		result.TextXAlignment = Enum.TextXAlignment.Left
		result.Size = UDim2.new(1, -8, 0, 0)
		result.AutomaticSize = Enum.AutomaticSize.Y
		result.LayoutOrder = order
		return result
	end
	local description = paragraph(1)
	local equipmentHost = make("Frame", root, { BackgroundTransparency = 1, Visible = false })
	local action = button(root, t("equip"), 134)
	local press = make(
		"UIStroke",
		action,
		{ ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = tokens.gold, Transparency = 1 }
	)
	local status = paragraph(3)
	status.TextColor3 = tokens.gold

	local ctl = {}
	local selectedId, pending, targetSlot, tween
	local requiredRevision = 0
	local visualResolver = opts.visualResolver
	local gearKey = visualResolver.viewKey(model.equipment)
	local tab = "items"
	local raceWatch
	local characterPanel = opts.makeEquipment({
		gui = gui,
		host = equipmentHost,
		kit = opts.kit,
		skin = opts.skin,
		locale = locale,
		frozen = function()
			return pending ~= nil
		end,
		selection = function()
			return selectedId, targetSlot
		end,
		onInspect = function(slot, itemId, blocked)
			status.Text = if blocked
				then t("blocked")
				else slot .. " · " .. (if itemId then name(itemId) else t("free"))
		end,
	})
	characterPanel.onOwnModel(model)
	local portrait = opts.makePortrait({
		gui = gui,
		kit = opts.kit,
		includeHeldVisual = true,
		unavailableText = t("previewUnavailable"),
		loadingText = t("previewLoading"),
		synchronizingText = t("previewSync"),
		canRefresh = function()
			return pending == nil and model.rev >= requiredRevision
		end,
		appearanceReady = function(character)
			local armor = character and character:FindFirstChild("EldoriaArmor")
			if not armor or armor:GetAttribute(visualResolver.KEY_ATTRIBUTE) ~= gearKey then
				return false
			end
			local tool = character:FindFirstChildOfClass("Tool")
			return not tool
				or visualResolver.matchesHand(
					model.equipment,
					tool:GetAttribute("HandSlot"),
					tool:GetAttribute("InstanceId"),
					tool:GetAttribute("ItemId")
				)
		end,
	})
	local tiles = {}
	local accents = {}
	local selectTween, pressTween, activeScale
	local function stopEffects()
		if selectTween then
			selectTween:Cancel()
			selectTween = nil
		end
		if activeScale then
			activeScale.Scale = 1
			activeScale = nil
		end
		if pressTween then
			pressTween:Cancel()
			pressTween = nil
		end
		press.Transparency = 1
	end

	local function layoutView()
		local viewport = gui.AbsoluteSize
		local landscape = viewport.X >= 500 and viewport.X > viewport.Y
		local width =
			math.max(0, math.min(viewport.X - 24, if landscape then viewport.X * 0.60 else 900, 900))
		root.AnchorPoint = Vector2.new(if landscape then 1 else 0.5, 0.5)
		root.Position = if landscape then UDim2.new(1, -12, 0.5, 0) else UDim2.fromScale(0.5, 0.5)
		local height = math.max(0, math.min(gui.AbsoluteSize.Y - 24, 540))
		local wide = width >= tokens.wide
		local header = if wide then 64 else 120
		local contentHeight = math.max(0, height - header - tokens.pad)
		local gridWidth, equipmentWidth, detailWidth, equipmentHeight, stacked =
			state.characterLayout(width, contentHeight, wide, tokens.pad, tokens.gap)
		root.Size = UDim2.fromOffset(width, height)
		grid.Position = UDim2.fromOffset(tokens.pad, header)
		grid.Size = UDim2.fromOffset(math.max(0, gridWidth), contentHeight)
		empty.Position = grid.Position
		empty.Size = UDim2.fromOffset(math.max(0, gridWidth), tokens.target)
		local equipmentX = if wide then tokens.pad + gridWidth + tokens.gap else tokens.pad
		local detailX = if stacked then equipmentX else equipmentX + equipmentWidth + tokens.gap
		local detailY = if stacked then header + equipmentHeight + tokens.gap else header
		local detailHeight = math.max(0, header + contentHeight - detailY)
		equipmentHost.Position = UDim2.fromOffset(equipmentX, header)
		equipmentHost.Size = UDim2.fromOffset(equipmentWidth, equipmentHeight)
		local showingEquipment = wide or tab == "details"
		characterPanel.fitHost(equipmentWidth, equipmentHeight)
		equipmentHost.Visible = showingEquipment
		characterPanel.setShown(showingEquipment and root.Visible)
		local host, figureW, figureH = characterPanel.figureHost()
		portrait.setTarget({ host = host, w = figureW, h = figureH })
		portrait.setActive(showingEquipment and root.Visible)
		details.Position = UDim2.fromOffset(detailX, detailY)
		local footer = if targetSlot ~= nil
				and opts.equipment.isEquippable(state.selected(model, selectedId), opts.defs)
			then tokens.target + tokens.gap
			else 0
		details.Size = UDim2.fromOffset(math.max(0, detailWidth), math.max(0, detailHeight - footer))
		action.Size = UDim2.fromOffset(math.min(134, detailWidth), tokens.target)
		action.Position = UDim2.fromOffset(detailX, header + contentHeight - tokens.target)
		action.Visible = (wide or tab == "details")
			and targetSlot ~= nil
			and opts.equipment.isEquippable(state.selected(model, selectedId), opts.defs)
		action.Selectable = action.Visible and action.Interactable
		tabItems.Visible, tabDetails.Visible = not wide, not wide
		grid.Visible = wide or tab == "items"
		details.Visible = wide or tab == "details"
		empty.Visible = grid.Visible and #model.stacks == 0
		tabItems.BackgroundColor3 = if tab == "items" then tokens.selected else tokens.surface
		tabDetails.BackgroundColor3 = if tab == "details" then tokens.selected else tokens.surface

		local focus = GuiService.SelectedObject
		if root.Visible and focus and focus:IsDescendantOf(root) then
			if
				(focus:IsDescendantOf(grid) and not grid.Visible)
				or (focus:IsDescendantOf(equipmentHost) and not equipmentHost.Visible)
				or (focus == action and (not details.Visible or not action.Selectable))
				or (wide and (focus == tabItems or focus == tabDetails))
			then
				GuiService.SelectedObject = if wide
					then close
					else (if tab == "items" then tabItems else tabDetails)
			end
		end
	end

	local function showDetail()
		local stack = state.selected(model, selectedId)
		targetSlot = nil
		description.Text = t("pick")
		if stack then
			local def = opts.defs[stack.itemId]
			local lines = {
				name(stack.itemId) .. " ×" .. tostring(stack.quantity),
				t(state.ownership(stack.secured == true, opts.role)),
			}
			if def and type(def.armor) == "number" then
				table.insert(lines, t("armor") .. " " .. tostring(def.armor))
			end
			local allowed = def and opts.core.CATEGORY_SLOTS[def.equipSlot]
			if allowed then
				local slot, worn = state.target(model, allowed)
				targetSlot = slot
				table.insert(lines, t("current") .. " · " .. (if worn then name(worn.itemId) else t("free")))
				local wornDef = worn and opts.defs[worn.itemId]
				if wornDef and type(wornDef.armor) == "number" then
					table.insert(lines, t("armor") .. " " .. tostring(wornDef.armor))
				end
			end
			if allowed and def.Type == "Tool" then
				table.insert(lines, t("weaponHint"))
			end
			if opts.role == "hub" then
				table.insert(lines, t("stash"))
			end
			description.Text = table.concat(lines, "\n")
		end
		action.Visible = targetSlot ~= nil and opts.equipment.isEquippable(stack, opts.defs)
		action.Interactable = pending == nil and model.rev >= requiredRevision
		action.Selectable = action.Visible and action.Interactable
		action.Text = if pending then t("wait") else t("equip")
		for id, tile in pairs(tiles) do
			tile.BackgroundColor3 = if id == selectedId then tokens.selected else tokens.surface
			accents[id].Transparency = if id == selectedId then 0 else 1
		end
		characterPanel.onSelection()
		layoutView()
	end

	local function drawGrid()
		local bounds = opts.footprintRect(0, 0, model.cols, model.rows, tokens.cell, tokens.gap)
		local inset = 8 -- leave room for both scrollbars
		grid.CanvasSize = UDim2.fromOffset(bounds.w + inset, bounds.h + inset)
		if backing.Size.X.Offset == bounds.w and backing.Size.Y.Offset == bounds.h then
			return
		end
		backing.Size = UDim2.fromOffset(bounds.w, bounds.h)
		stackLayer.Size = backing.Size
		backing:ClearAllChildren()
		for column = 1, model.cols - 1 do
			local cell = opts.footprintRect(column, 0, 1, 1, tokens.cell, tokens.gap)
			make("Frame", backing, {
				Position = UDim2.fromOffset(cell.x - tokens.gap / 2, 0),
				Size = UDim2.fromOffset(1, bounds.h),
				BackgroundColor3 = tokens.steel,
				BackgroundTransparency = 0.65,
				BorderSizePixel = 0,
			})
		end
		for row = 1, model.rows - 1 do
			local cell = opts.footprintRect(0, row, 1, 1, tokens.cell, tokens.gap)
			make("Frame", backing, {
				Position = UDim2.fromOffset(0, cell.y - tokens.gap / 2),
				Size = UDim2.fromOffset(bounds.w, 1),
				BackgroundColor3 = tokens.steel,
				BackgroundTransparency = 0.65,
				BorderSizePixel = 0,
			})
		end
	end

	local function render()
		stopEffects()
		local focusId
		for id, tile in pairs(tiles) do
			if GuiService.SelectedObject == tile then
				focusId = id
			end
			tile:Destroy()
		end
		table.clear(tiles)
		table.clear(accents)
		if not state.selected(model, selectedId) then
			selectedId = nil
		end
		local capacity = opts.capacity(model.stacks, model.cols, model.rows)
		title.Text = t("title") .. "  " .. capacity.used .. " / " .. capacity.total
		if capacity.level == "full" then
			title.Text ..= "  •  " .. t("full")
		end
		drawGrid()
		for _, stack in ipairs(model.stacks) do
			local id = stack.instanceId
			local rect = state.stackRect(stack, opts.footprintRect, tokens.cell, tokens.gap)
			local tile = button(stackLayer, "", rect.w)
			tile.Position = UDim2.fromOffset(rect.x, rect.y)
			tile.Size = UDim2.fromOffset(rect.w, rect.h)
			tile.ClipsDescendants = true
			make("UICorner", tile, { CornerRadius = UDim.new(0, 5) })
			tiles[id] = tile
			accents[id] = make(
				"UIStroke",
				tile,
				{ ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Color = tokens.gold, Transparency = 1 }
			)
			local side = math.min(rect.w, rect.h) - 10
			local icon = make("Frame", tile, {
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(side, side),
			})
			if not pcall(opts.kit.drawIcon, icon, stack.itemId) then
				local fallback = textObject("TextLabel", icon, name(stack.itemId), 12)
				fallback.Size = UDim2.fromScale(1, 1)
			end
			local scale = make("UIScale", icon, { Scale = 1 })
			local count = textObject("TextLabel", tile, opts.formatCount(stack.quantity), 12)
			count.AnchorPoint = Vector2.new(1, 1)
			count.Size = UDim2.fromOffset(46, 16)
			count.Position = UDim2.new(1, -2, 1, -2)
			count.TextXAlignment = Enum.TextXAlignment.Right
			count.TextScaled = true
			make("UITextSizeConstraint", count, { MaxTextSize = 12 })
			tile.Activated:Connect(function()
				if root.Visible and grid.Visible and state.selected(model, id) then
					selectedId = id
					tab = "details"
					details.CanvasPosition = Vector2.zero
					showDetail()
					stopEffects()
					if grid.Visible and not GuiService.ReducedMotionEnabled then
						activeScale = scale
						scale.Scale = 0.86
						selectTween =
							TweenService:Create(scale, TweenInfo.new(tokens.selectTime), { Scale = 1 })
						selectTween:Play()
					end
					if
						not grid.Visible
						and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
					then
						GuiService.SelectedObject = tabDetails
					end
				end
			end)
		end
		showDetail()
		if
			focusId
			and root.Visible
			and grid.Visible
			and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
		then
			GuiService.SelectedObject = tiles[focusId] or close
		end
	end

	function ctl.isVisible()
		return root.Visible
	end

	function ctl.setVisible(visible)
		if root.Visible == visible then
			return
		end
		if tween then
			tween:Cancel()
			tween = nil
		end
		if raceWatch then
			raceWatch:Disconnect()
			raceWatch = nil
		end
		if visible then
			local current = Players.LocalPlayer.Character
			if current then
				raceWatch = current:GetAttributeChangedSignal("RaceId"):Connect(function()
					ctl.setVisible(false)
				end)
			end
			tab = "items"
			render()
		end
		stopEffects()
		root.BackgroundTransparency = 0.06
		root.Visible = visible
		if not visible then
			selectedId = nil
			targetSlot = nil
			status.Text = ""
			characterPanel.onSelection()
		end
		layoutView()
		if visible and not GuiService.ReducedMotionEnabled then
			root.BackgroundTransparency = 0.35
			tween =
				TweenService:Create(root, TweenInfo.new(tokens.openTime), { BackgroundTransparency = 0.06 })
			tween:Play()
		end
	end

	function ctl.onSnapshot()
		local previousKey = gearKey
		local hadPending = pending ~= nil
		gearKey = visualResolver.viewKey(model.equipment)
		if pending and model.rev > pending.rev then
			status.Text = ""
			for _, worn in ipairs(model.equipment) do
				if worn.slot == pending.slot and worn.instanceId == pending.id then
					status.Text = t("equipped") .. " · " .. name(worn.itemId)
					break
				end
			end
			pending = nil
		end
		if root.Visible then
			render()
			if previousKey ~= gearKey or (hadPending and not pending) then
				portrait.refreshGear(previousKey ~= gearKey)
			end
		end
	end

	function ctl.onReject(message)
		if pending and message.rev >= pending.rev then
			pending = nil
			requiredRevision = math.max(requiredRevision, message.rev)
			portrait.refreshGear()
			if message.code == "stale" then
				status.Text = t("stale")
			elseif message.code == "full" then
				status.Text = t("noRoom")
			else
				status.Text = t("refused")
			end
			showDetail()
		end
	end

	action.Activated:Connect(function()
		local command = state.planEquip(
			model,
			selectedId,
			targetSlot,
			root.Visible and details.Visible and action.Visible,
			pending ~= nil,
			requiredRevision,
			opts.equipment,
			opts.defs,
			opts.core.CATEGORY_SLOTS
		)
		if not command then
			return
		end
		if not opts.send(command) then
			status.Text = t("retry")
			return
		end
		stopEffects()
		if not GuiService.ReducedMotionEnabled then
			press.Transparency = 0
			pressTween = TweenService:Create(press, TweenInfo.new(tokens.pressTime), { Transparency = 1 })
			pressTween:Play()
		end
		pending = command
		status.Text = ""
		showDetail()
		task.delay(3, function()
			if pending == command then
				pending = nil
				portrait.refreshGear()
				status.Text = t("retry")
				showDetail()
			end
		end)
	end)
	close.Activated:Connect(function()
		ctl.setVisible(false)
	end)
	tabItems.Activated:Connect(function()
		tab = "items"
		layoutView()
	end)
	tabDetails.Activated:Connect(function()
		tab = "details"
		layoutView()
	end)
	local resetPreview = Players.LocalPlayer.CharacterRemoving:Connect(function()
		ctl.setVisible(false)
	end)
	local resize = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutView)
	local motion = GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
		if GuiService.ReducedMotionEnabled then
			stopEffects()
			if tween then
				tween:Cancel()
				tween = nil
			end
			root.BackgroundTransparency = 0.06
		end
	end)
	local registration = EldoriaInput.registerPanel({
		frame = root,
		close = function()
			ctl.setVisible(false)
		end,
		first = function()
			return close
		end,
		items = true,
	})
	function ctl.destroy()
		pending = nil
		stopEffects()
		if tween then
			tween:Cancel()
		end
		if raceWatch then
			raceWatch:Disconnect()
			raceWatch = nil
		end
		resetPreview:Disconnect()
		resize:Disconnect()
		motion:Disconnect()
		portrait.destroy()
		characterPanel.destroy()
		registration.Disconnect()
		root:Destroy()
	end

	return ctl
end

return Pilot
