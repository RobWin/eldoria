--!strict
-- Studio-only TEST SHOP window and tester drawer (docs/PLAYTEST-SHOP.md). Builds Instances only; it
-- never calls the server itself. Icons are composed from Frames, so no asset ids are needed.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Open panels with this tag free the mouse cursor (EldoriaMovement).
local CURSOR_TAG = "EldoriaCursorPanel"

local UiTheme = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("UiTheme")) :: any
local UiLayout = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("UiLayout")) :: any

local WINDOW_WIDTH, WINDOW_HEIGHT = 780, 540
local CARD_WIDTH, CARD_HEIGHT = 144, 368
local BUY_GREEN = Color3.fromRGB(90, 130, 80)

local POLICY_ORDER = { "allowed", "restricted", "lookupFails" }
local POLICY_TEXT: { [string]: string } = {
	allowed = "echte Abfrage, nicht verschaerft",
	restricted = "eingeschraenkt",
	lookupFails = "Abfrage schlaegt fehl",
}
local STORE_ORDER = { "committed", "unknownLanded", "unknownLost" }
local STORE_TEXT: { [string]: string } = {
	committed = "bestaetigt",
	unknownLanded = "unbekannt, Schreiben angekommen",
	unknownLost = "unbekannt, Schreiben verloren",
}
local REASON_TEXT: { [string]: string } = {
	ok = "ok",
	["invalid entry"] = "abgelehnt: ungueltiger Eintrag",
	["entry disabled"] = "Eintrag deaktiviert",
	["sale not allowed"] = "Verkauf nicht erlaubt",
	["price unavailable"] = "kein Preis",
	["already owned"] = "bereits im Besitz",
	pending = "Kauf noch unbestaetigt",
	["no receipt"] = "noch kein Beleg",
	["rate limited"] = "zu schnell geklickt",
	["invalid request"] = "ungueltige Anfrage",
}

local View = {}

local function rgb(value: { number }): Color3
	return Color3.fromRGB(value[1], value[2], value[3])
end

local palette = UiTheme.palette
local TEXT, DIM, GOLD = rgb(palette.text), rgb(palette.textDim), rgb(palette.accent)
local DEEP, PANEL, LIGHT = rgb(palette.backgroundDeep), rgb(palette.panel), rgb(palette.panelLight)
local METAL, METAL_DARK = rgb(palette.border), rgb(palette.borderDark)

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className) :: any
	for key, value in props do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

local function corner(parent: Instance, radius: number)
	make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	return make("UIStroke", {
		Color = color,
		Thickness = thickness,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function box(parent: Instance, x: number, y: number, w: number, h: number, color: Color3): Frame
	local frame = make("Frame", {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, parent)
	corner(frame, 6)
	return frame
end

local function label(
	parent: Instance,
	x: number,
	y: number,
	w: number,
	h: number,
	size: number,
	color: Color3,
	font: Enum.Font?
): TextLabel
	return make("TextLabel", {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundTransparency = 1,
		Font = font or Enum.Font.Gotham,
		TextSize = size,
		TextColor3 = color,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
	}, parent)
end

local function button(parent: Instance, x: number, y: number, w: number, h: number, text: string): TextButton
	local b = make("TextButton", {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = LIGHT,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = TEXT,
		TextWrapped = true,
		Text = text,
	}, parent)
	corner(b, 6)
	return b
end

local function closeButton(parent: Instance): TextButton
	local close = button(parent, 0, 0, 24, 24, "X")
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -4, 0, 2)
	close.BackgroundColor3 = rgb(palette.danger)
	close.TextSize = 13
	close.ZIndex = 10
	return close
end

-- Shapes are fractions of a square: {centre x, centre y, width, height, colour, rotation, round}.
local ICONS: { [string]: { { any } } } = {
	cape = {
		{ 0.5, 0.56, 0.5, 0.66, { 150, 45, 45 }, 0, 0.12 },
		{ 0.31, 0.6, 0.2, 0.62, { 120, 35, 38 }, 14, 0.2 },
		{ 0.69, 0.6, 0.2, 0.62, { 120, 35, 38 }, -14, 0.2 },
		{ 0.5, 0.24, 0.54, 0.14, { 180, 60, 55 }, 0, 0.5 },
		{ 0.5, 0.25, 0.14, 0.14, { 200, 170, 90 }, 0, 0.5 },
	},
	potion = {
		{ 0.5, 0.64, 0.6, 0.6, { 160, 175, 180 }, 0, 0.5 },
		{ 0.5, 0.68, 0.48, 0.44, { 190, 55, 70 }, 0, 0.5 },
		{ 0.5, 0.3, 0.2, 0.26, { 160, 175, 180 }, 0, 0.1 },
		{ 0.5, 0.15, 0.26, 0.12, { 150, 105, 60 }, 0, 0.2 },
		{ 0.39, 0.56, 0.09, 0.12, { 245, 220, 220 }, 25, 0.5 },
	},
	key = {
		{ 0.32, 0.5, 0.4, 0.4, { 200, 170, 90 }, 0, 0.5 },
		{ 0.32, 0.5, 0.16, 0.16, { 45, 36, 26 }, 0, 0.5 },
		{ 0.65, 0.5, 0.42, 0.11, { 200, 170, 90 }, 0, 0.2 },
		{ 0.72, 0.62, 0.09, 0.18, { 200, 170, 90 }, 0, 0.1 },
		{ 0.84, 0.6, 0.09, 0.14, { 200, 170, 90 }, 0, 0.1 },
	},
	unknown = {
		{ 0.5, 0.5, 0.44, 0.44, { 160, 150, 135 }, 45, 0.1 },
	},
}

local function drawIcon(holder: Frame, kind: string)
	for _, child in holder:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for index, shape in ICONS[kind] or ICONS.unknown do
		local part = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(shape[1], shape[2]),
			Size = UDim2.fromScale(shape[3], shape[4]),
			BackgroundColor3 = rgb(shape[5]),
			Rotation = shape[6],
			BorderSizePixel = 0,
			ZIndex = holder.ZIndex + index,
		}, holder)
		make("UICorner", { CornerRadius = UDim.new(shape[7], 0) }, part)
	end
end

local function iconHolder(parent: Instance, x: number, y: number, side: number): Frame
	local holder = box(parent, x, y, side, side, DEEP)
	stroke(holder, METAL_DARK, 2)
	return holder
end

-- options: parent (PlayerGui), kit (UiKit), presentation (DevShopPresentation), send(request), input (optional,
-- EldoriaInput: mode() and onChanged(); with mode "touch" the buttons take their rectangles from UiLayout.touchHud).
function View.new(options: any): any
	local presentation = options.presentation
	local send: ({ [string]: string }) -> () = options.send

	local current: any = nil
	local category = "all"
	local selected: string? = nil
	local confirming: string? = nil
	local busy = false

	local gui = make("ScreenGui", {
		Name = "DevShopGui",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		-- Same insets as the realm button (EldoriaRealmExit), so the right-hand column lines up with it.
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		DisplayOrder = 25,
	}, options.parent)

	-- Shop window -----------------------------------------------------------------------------------
	local window, content = options.kit.panel({
		parent = gui,
		name = "Merchant",
		title = "Merchant",
		size = UDim2.fromOffset(WINDOW_WIDTH, WINDOW_HEIGHT),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		visible = false,
	})
	-- UiKit's UIGradient multiplies BackgroundColor3; white keeps the theme's wood colours as they are.
	window.BackgroundColor3 = Color3.new(1, 1, 1)
	local titleBar = window:FindFirstChild("TitleBar") :: Frame
	titleBar.BackgroundColor3 = Color3.new(1, 1, 1)
	CollectionService:AddTag(window, CURSOR_TAG)
	local windowScale = make("UIScale", {}, window)
	local close = closeButton(window)

	local subtitle = label(content, 14, 6, 740, 18, 13, GOLD, Enum.Font.GothamBold)
	subtitle.Text = "TEST SHOP - simulated approval, no Robux is spent, nothing is saved"

	local tabs: { [string]: { button: TextButton, stroke: UIStroke, marker: Frame } } = {}
	for index, entry in presentation.categories do
		local tab = button(content, 14 + (index - 1) * 115, 30, 107, 32, entry.label)
		local marker = box(tab, 10, 27, 87, 3, GOLD)
		tabs[entry.id] = { button = tab, stroke = stroke(tab, METAL_DARK, 1), marker = marker }
	end

	local grid = make("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 72),
		Size = UDim2.fromOffset(464, 386),
		BackgroundColor3 = DEEP,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = METAL,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, content)
	corner(grid, 8)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(CARD_WIDTH, CARD_HEIGHT),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)
	make("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6) }, grid)
	local emptyHint = label(content, 60, 220, 372, 60, 15, DIM)
	emptyHint.TextXAlignment = Enum.TextXAlignment.Center

	local detail = box(content, 490, 30, 276, 428, PANEL)
	stroke(detail, METAL_DARK, 2)
	local bigIcon = iconHolder(detail, 98, 10, 80)
	local nameLabel = label(detail, 12, 96, 252, 22, 18, GOLD, Enum.Font.GothamBold)
	local categoryLabel = label(detail, 12, 120, 252, 16, 13, DIM, Enum.Font.GothamMedium)
	local flavour = label(detail, 12, 140, 252, 46, 13, TEXT)
	local function term(y: number, height: number, title: string): TextLabel
		label(detail, 12, y, 96, height, 13, DIM, Enum.Font.GothamBold).Text = title
		return label(detail, 112, y, 154, height, 13, TEXT)
	end
	local benefitValue = term(192, 34, "You get")
	local durationValue = term(230, 18, "Duration")
	local usesValue = term(252, 18, "Uses")
	local alternativeValue = term(274, 34, "Also earnable in game")
	local priceLabel = label(detail, 12, 318, 252, 20, 17, GOLD, Enum.Font.GothamBold)
	local explanation = label(detail, 12, 342, 252, 34, 13, DIM)
	local buyButton = button(detail, 12, 382, 252, 36, "Buy")

	local banner = box(content, 14, 466, 752, 38, LIGHT)
	banner.Visible = false
	local bannerStroke = stroke(banner, METAL, 2)
	local bannerText = label(banner, 12, 0, 728, 38, 15, TEXT, Enum.Font.GothamBold)
	bannerText.TextYAlignment = Enum.TextYAlignment.Center

	-- Simulated purchase prompt ---------------------------------------------------------------------
	-- A TextButton as shade swallows clicks on the shop behind the prompt.
	local shade = make("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		AutoButtonColor = false,
		Text = "",
		Visible = false,
		ZIndex = 20,
	}, window)
	corner(shade, 8)
	local prompt = box(shade, 0, 0, 400, 300, Color3.fromRGB(45, 46, 50))
	prompt.AnchorPoint = Vector2.new(0.5, 0.5)
	prompt.Position = UDim2.fromScale(0.5, 0.5)
	stroke(prompt, Color3.fromRGB(190, 192, 198), 2)
	local promptTitle = label(prompt, 16, 12, 368, 36, 14, TEXT, Enum.Font.GothamBold)
	promptTitle.Text = "Simulated Roblox purchase prompt (TEST - no Robux)"
	local promptName = label(prompt, 16, 56, 368, 22, 18, TEXT, Enum.Font.GothamBold)
	local promptTerms = label(prompt, 16, 86, 368, 150, 14, TEXT)
	local cancel = button(prompt, 16, 248, 178, 38, "Cancel")
	local confirm = button(prompt, 206, 248, 178, 38, "Buy")
	cancel.BackgroundColor3 = Color3.fromRGB(80, 82, 88)
	confirm.BackgroundColor3 = BUY_GREEN

	-- HUD button, same style as the game's Inventory / Crafting buttons -----------------------------
	-- Right-hand column above the realm button (bottom right, 170 x 36, EldoriaRealmExit); the
	-- bottom-left row (Inventory, Crafting) and the centred hotbar stay free.
	local openButton = make("TextButton", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -58),
		Size = UDim2.fromOffset(120, 36),
		BackgroundColor3 = rgb(palette.background),
		BackgroundTransparency = 0.1,
		Text = "Shop [P]",
		TextColor3 = GOLD,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
	}, gui)
	corner(openButton, 8)
	make("UIStroke", { Color = GOLD, Transparency = 0.6 }, openButton)

	-- Tester drawer: deliberately flat, blue-grey and orange so nobody mistakes it for the game. ----
	local ORANGE = Color3.fromRGB(255, 150, 40)
	local SLATE = Color3.fromRGB(28, 36, 52)
	local toolsButton = button(gui, 0, 0, 160, 32, "Tester-Werkzeuge")
	toolsButton.AnchorPoint = Vector2.new(1, 1)
	toolsButton.Position = UDim2.new(1, -14, 1, -102)
	toolsButton.BackgroundColor3 = SLATE
	toolsButton.TextColor3 = ORANGE
	toolsButton.Font = Enum.Font.Code
	stroke(toolsButton, ORANGE, 2)
	local drawer = box(gui, 0, 0, 340, 460, SLATE)
	drawer.AnchorPoint = Vector2.new(1, 1)
	drawer.Position = UDim2.new(1, -14, 1, -142)
	drawer.Visible = false
	drawer.ZIndex = 30
	CollectionService:AddTag(drawer, CURSOR_TAG)
	stroke(drawer, ORANGE, 2)
	local drawerScale = make("UIScale", {}, drawer)
	local function toolButton(y: number): TextButton
		local b = button(drawer, 10, y, 320, 34, "")
		b.BackgroundColor3 = Color3.fromRGB(46, 58, 82)
		b.Font = Enum.Font.Code
		return b
	end
	local policyButton = toolButton(10)
	local storeButton = toolButton(50)
	local replayButton = toolButton(90)
	replayButton.Text = "Offenen/letzten Kauf erneut zustellen"
	local toolText = make("ScrollingFrame", {
		Position = UDim2.fromOffset(10, 132),
		Size = UDim2.fromOffset(320, 318),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, drawer)
	local report = label(toolText, 0, 0, 308, 0, 13, TEXT, Enum.Font.Code)
	report.AutomaticSize = Enum.AutomaticSize.Y

	local lastReason = "-"

	-- Rendering -------------------------------------------------------------------------------------
	local function findEntry(key: string?): any
		for _, entry in (if current then current.entries else {}) do
			if entry.key == key then
				return entry
			end
		end
		return nil
	end

	local function showBanner(data: any)
		banner.Visible = data ~= nil
		if data == nil then
			return
		end
		local color = if data.kind == "success"
			then rgb(palette.success)
			elseif data.kind == "pending" then GOLD
			else rgb(palette.danger)
		bannerStroke.Color = color
		bannerText.Text = data.text
	end

	local function setEnabled(b: TextButton, enabled: boolean)
		b.AutoButtonColor = enabled
		b.BackgroundColor3 = if enabled then BUY_GREEN else METAL_DARK
		b.TextColor3 = if enabled then TEXT else DIM
	end

	local function renderDetail()
		local entry = findEntry(selected)
		for _, child in detail:GetChildren() do
			if child:IsA("GuiObject") then
				(child :: GuiObject).Visible = entry ~= nil
			end
		end
		if entry == nil then
			return
		end
		local info, card = presentation.info(entry), presentation.card(entry)
		drawIcon(bigIcon, info.icon)
		nameLabel.Text = info.name
		categoryLabel.Text = presentation.categoryLabel(entry.contents)
		flavour.Text = info.description
		benefitValue.Text = entry.benefit
		durationValue.Text = entry.duration
		usesValue.Text = presentation.usesText(entry)
		alternativeValue.Text = presentation.alternativeText(entry)
		priceLabel.Text = card.priceLine
		explanation.Text = card.explanation
		buyButton.Text = card.buttonLabel
		setEnabled(buyButton, card.enabled and not busy)
	end

	local renderGrid: () -> ()

	local function choose(key: string)
		if key ~= selected then
			showBanner(nil)
		end
		selected = key
		renderGrid()
	end

	function renderGrid()
		for id, tab in tabs do
			local active = id == category
			tab.marker.Visible = active
			tab.stroke.Thickness = if active then 3 else 1
			tab.stroke.Color = if active then GOLD else METAL_DARK
		end
		for _, child in grid:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		local shown = if current then presentation.filter(current.entries, category) else {}
		emptyHint.Text = if current == nil
			then "The merchant is setting up the stall..."
			else "Nothing here yet. Have a look under All."
		emptyHint.Visible = #shown == 0

		local stillShown = false
		for _, entry in shown do
			stillShown = stillShown or entry.key == selected
		end
		if not stillShown then
			selected = if shown[1] then shown[1].key else nil
		end

		for index, entry in shown do
			local info, card = presentation.info(entry), presentation.card(entry)
			local active = entry.key == selected
			local tile = button(grid, 0, 0, CARD_WIDTH, CARD_HEIGHT, "")
			tile.LayoutOrder = index
			tile.BackgroundColor3 = if active then LIGHT else PANEL
			stroke(tile, if active then GOLD else METAL_DARK, if active then 3 else 1)
			if active then
				box(tile, 42, 3, 60, 4, GOLD)
			end
			drawIcon(iconHolder(tile, 16, 24, 112), info.icon)
			local title = label(tile, 8, 156, 128, 44, 16, TEXT, Enum.Font.GothamBold)
			title.Text = info.name
			title.TextXAlignment = Enum.TextXAlignment.Center
			local benefit = label(tile, 10, 208, 124, 110, 14, DIM)
			benefit.Text = entry.benefit
			benefit.TextXAlignment = Enum.TextXAlignment.Center
			local badge = label(tile, 6, 336, 132, 18, 14, DIM, Enum.Font.GothamBold)
			badge.Text = card.badge
			badge.TextXAlignment = Enum.TextXAlignment.Center
			if card.state == "available" then
				badge.TextColor3 = GOLD
			elseif card.state == "owned" then
				badge.TextColor3 = rgb(palette.success)
			end
			tile.Activated:Connect(function()
				choose(entry.key)
			end)
		end
		renderDetail()
	end

	local function closePrompt()
		confirming = nil
		shade.Visible = false
	end

	local function renderTools()
		if current == nil then
			return
		end
		policyButton.Text = "Policy: " .. POLICY_TEXT[current.policyMode]
		storeButton.Text = "Store: " .. STORE_TEXT[current.storeMode]
		local lines = { "Abgelehnte Eintraege:" }
		for _, entry in presentation.rejected(current.entries) do
			table.insert(lines, string.format("- %s: %s", entry.benefit, entry.problems))
		end
		table.insert(lines, "")
		table.insert(lines, "Letzte Antwort: " .. (REASON_TEXT[lastReason] or lastReason))
		table.insert(
			lines,
			string.format(
				"Beleg: %s\nStore: %s | Ledger: %s\nGutschriften: %d | verarbeitete Belege: %d",
				current.lastPurchaseId,
				current.lastStore,
				current.lastLedger,
				current.grantCount,
				current.processedCount
			)
		)
		table.insert(lines, "\nProtokoll:\n" .. table.concat(current.log, "\n"))
		report.Text = table.concat(lines, "\n")
	end

	local function render(view: any)
		-- A purchase that was pending and no longer is has been delivered.
		for _, entry in view.entries do
			local before = findEntry(entry.key)
			if before and before.pending and not entry.pending then
				showBanner(presentation.success(presentation.info(entry).name))
			end
		end
		current = view
		local asked = findEntry(confirming)
		if asked and not presentation.card(asked).enabled then
			closePrompt()
		end
		renderGrid()
		renderTools()
	end

	local function toggle()
		window.Visible = not window.Visible
		closePrompt()
		-- Cleared on close, so a delivery resolved while the shop was shut is still announced.
		if not window.Visible then
			showBanner(nil)
		else
			renderGrid()
			send({ action = "view" })
		end
	end

	-- Input -----------------------------------------------------------------------------------------
	openButton.Activated:Connect(toggle)
	close.Activated:Connect(toggle)
	for id, tab in tabs do
		tab.button.Activated:Connect(function()
			if id ~= category then
				showBanner(nil)
			end
			category = id
			renderGrid()
		end)
	end
	buyButton.Activated:Connect(function()
		local entry = findEntry(selected)
		if busy or entry == nil or not presentation.card(entry).enabled then
			return
		end
		confirming = entry.key
		showBanner(nil)
		promptName.Text = presentation.info(entry).name
		promptTerms.Text = string.format(
			"You get: %s\nDuration: %s\nUses: %s\nAlso earnable in game: %s\nPrice: %s",
			entry.benefit,
			entry.duration,
			presentation.usesText(entry),
			presentation.alternativeText(entry),
			presentation.priceText(entry.price)
		)
		shade.Visible = true
	end)
	cancel.Activated:Connect(closePrompt)
	confirm.Activated:Connect(function()
		local key = confirming
		closePrompt()
		if key and not busy then
			send({ action = "buy", key = key })
		end
	end)
	toolsButton.Activated:Connect(function()
		drawer.Visible = not drawer.Visible
		if drawer.Visible and current == nil then
			send({ action = "view" })
		end
	end)
	local function nextMode(order: { string }, mode: string): string
		return order[(table.find(order, mode) or 0) % #order + 1]
	end
	policyButton.Text = "Policy"
	storeButton.Text = "Store"
	policyButton.Activated:Connect(function()
		if current then
			send({ action = "setPolicy", mode = nextMode(POLICY_ORDER, current.policyMode) })
		end
	end)
	storeButton.Activated:Connect(function()
		if current then
			send({ action = "setStore", mode = nextMode(STORE_ORDER, current.storeMode) })
		end
	end)
	replayButton.Activated:Connect(function()
		send({ action = "replay" })
	end)

	-- Mouse and gamepad: the buttons and the drawer sit bottom right, the drawer grows upwards from them. Touch: the
	-- buttons are the UiLayout.touchHud rectangles (top right, clear of the action buttons) and the drawer opens to
	-- their left, anchored at the top, so a phone's 390 px height is used instead of what is left above the buttons.
	local toolsTextSize = toolsButton.TextSize
	local function fit()
		local size = gui.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			return
		end
		windowScale.Scale = math.min(1, (size.X - 16) / WINDOW_WIDTH, (size.Y - 16) / WINDOW_HEIGHT)
		local input = options.input
		if input and input.mode() == "touch" then
			local rects = UiLayout.touchHud(size.X, size.Y)
			local shop, tools = rects.devShop, rects.devTools
			openButton.AnchorPoint, toolsButton.AnchorPoint = Vector2.zero, Vector2.zero
			openButton.Position = UDim2.fromOffset(shop.x, shop.y)
			openButton.Size = UDim2.fromOffset(shop.w, shop.h)
			toolsButton.Position = UDim2.fromOffset(tools.x, tools.y)
			toolsButton.Size = UDim2.fromOffset(tools.w, tools.h)
			openButton.Text, toolsButton.Text = "Shop", "Tester"
			openButton.TextSize, toolsButton.TextSize = 13, 13
			local edge = shop.x - 8
			drawer.AnchorPoint = Vector2.new(1, 0)
			drawer.Position = UDim2.fromOffset(edge, 8)
			drawerScale.Scale = math.max(0.1, math.min(1, (edge - 8) / 340, (size.Y - 16) / 460))
		else
			openButton.AnchorPoint, toolsButton.AnchorPoint = Vector2.new(1, 1), Vector2.new(1, 1)
			openButton.Position = UDim2.new(1, -14, 1, -58)
			openButton.Size = UDim2.fromOffset(120, 36)
			toolsButton.Position = UDim2.new(1, -14, 1, -102)
			toolsButton.Size = UDim2.fromOffset(160, 32)
			openButton.Text, toolsButton.Text = "Shop [P]", "Tester-Werkzeuge"
			openButton.TextSize, toolsButton.TextSize = 15, toolsTextSize
			drawer.AnchorPoint = Vector2.new(1, 1)
			drawer.Position = UDim2.new(1, -14, 1, -142)
			drawerScale.Scale = math.min(1, (size.X - 28) / 340, (size.Y - 160) / 460)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	if options.input then
		options.input.onChanged(fit)
	end
	fit()
	renderGrid()

	return {
		toggle = toggle,
		render = render,
		setBusy = function(value: boolean)
			busy = value
			renderDetail()
		end,
		replied = function(request: { [string]: string }, reply: any)
			lastReason = reply.reason
			if reply.view then
				render(reply.view)
			else
				renderTools()
			end
			if request.action == "buy" then
				local entry = findEntry(request.key)
				local name = if entry then presentation.info(entry).name else "Your item"
				showBanner(presentation.outcome(reply.reason, name))
			end
		end,
		failed = function(request: { [string]: string }, message: string)
			lastReason = "Serverfehler: " .. message
			renderTools()
			if request.action == "buy" then
				showBanner(presentation.outcome("NotProcessedYet", ""))
			else
				showBanner({ kind = "error", text = presentation.explain("invalid request") })
			end
		end,
	}
end

return View
