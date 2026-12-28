--[[
	Eldoria - Settlement window (client presentation, issue #2). Session-only test slice.
	Opened by the server when the SettlementChest prompt is used. Sends intents only; every number
	shown comes from the server state, and every request is checked again on the server.
	Rarity: a rolled weapon in the chest shows "?" (its record is not sent); the inventory list names a rarity only when
	the records of all carried stacks agree (WeaponConditionView.resolveStacks; without stack ids resolve). No wear bars.
	Buttons use Activated, so mouse, touch and gamepad selection all work.
	Look: navy and gold race window (UiRaceSkin, optional), else the ornate fantasy window (nine-slice art through
	UiFrames); title plate and tabs Lager / Werkbank / Versteck.
	Texts are German first through Loc. Buttons stay TextButtons; their frame image is a sibling behind them (UiFrames.behind).
	Content.Stash, Content.Depositable and Content.StashGrid are direct children of Content and hold only rows (fill and
	fillGrid destroy every GuiObject child), so their backdrops are siblings. Tabs only toggle Visible of those siblings.
	Cost chips show have/need only where the server state supplies "have" (next workbench level, next hideout stage).
	Rendering: seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen.
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
-- A realm server creates no SettlementRemotes; waiting for them would never end.
if not require(Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId).settlementChest then
	return
end
local Hideout = require(Eldoria:WaitForChild("Hideout"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local Settlement = require(Eldoria:WaitForChild("Settlement"))
local SettlementSession = require(Eldoria:WaitForChild("SettlementSession"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local ShieldDefs = require(Eldoria:WaitForChild("ShieldDefs"))
local UiKit = require(script.Parent:WaitForChild("UiKit"))
local UiFrames = require(script.Parent:WaitForChild("UiFrames"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local skin = nil -- UiRaceSkin, optional: without it the window keeps the older frame art
do
	local ok, result = pcall(function()
		return require(script.Parent:WaitForChild("UiRaceSkin", 10))
	end)
	if ok then
		skin = result
	else
		warn("[EldoriaSettlement] race art unavailable: " .. tostring(result))
	end
end
local remotes = Eldoria:WaitForChild("SettlementRemotes")
local requestRemote = remotes:WaitForChild("SettlementRequest")
local updateRemote = remotes:WaitForChild("SettlementUpdate")
local gotoRemote = remotes:WaitForChild("HideoutGoto")

local WIDTH, HEIGHT = 920, 640 -- design size; the UIScale fits it to the screen
local WINDOW_TOP = 110 -- the window art starts below banner and tabs
local CELL = 26 -- pixels per grid cell of the hideout stash
local ROW_HEIGHT = 48
local MAX_PER_REQUEST = 99
local REPLY_TIMEOUT = 5
local WATCH_INTERVAL = 0.2 -- seconds; the watch loop runs only while the panel is open
local AMOUNTS =
	{ { name = "1", value = 1 }, { name = "10", value = 10 }, { name = "All", value = MAX_PER_REQUEST } }
local GOLD = { 230, 196, 106 }
local BUTTON_TEXT = { 255, 243, 212 }
local GOOD = { 185, 220, 140 }
local BAD = { 235, 110, 100 }
local TAB_ORDER = { "stash", "bench", "hideout" }

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local palette = UiTheme.palette
local color = UiKit.color

local state = nil -- latest server state
local amount = 1
local pendingId = nil -- opId (or refresh token) of the request in flight
local tab = "stash"

local function make(className, props, parent)
	local inst = Instance.new(className)
	for key, value in pairs(props) do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

local gui = make("ScreenGui", {
	Name = "EldoriaSettlement",
	ResetOnSpawn = false,
	DisplayOrder = 20,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local panel = make("Frame", {
	Name = "SettlementPanel",
	Size = UDim2.fromOffset(WIDTH, HEIGHT),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 1,
}, gui)
panel.Active = true -- clicks on the panel do not reach the world
CollectionService:AddTag(panel, "EldoriaCursorPanel") -- panels that need a free cursor while visible

-- A frame image in the race art (on its opaque navy backing), else in the older art under props.kind.
local function frameImage(props, raceKind, backing)
	if skin then
		local raceProps = table.clone(props)
		raceProps.kind = raceKind or props.kind
		local image = skin.frame(raceProps, backing)
		if image then
			return image
		end
	end
	return UiFrames.image(props)
end

local windowFrame = frameImage({
	parent = panel,
	name = "WindowFrame",
	kind = "window",
	size = UDim2.fromOffset(WIDTH, HEIGHT - WINDOW_TOP),
	position = UDim2.fromOffset(0, WINDOW_TOP),
	zIndex = 1,
})
if windowFrame == nil then
	panel.BackgroundTransparency = 0 -- no art: a plain dark window
	panel.BackgroundColor3 = if skin then skin.color("window") else color(palette.background)
end
local content = make("Frame", {
	Name = "Content",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 2,
}, panel)

local scale = Instance.new("UIScale")
scale.Parent = panel
local function fit()
	local size = gui.AbsoluteSize -- the ScreenGui already starts below the top bar
	local width, height = size.X, size.Y
	if not (width > 0 and height > 0) then
		local camera = Workspace.CurrentCamera
		local view = camera and camera.ViewportSize or Vector2.new(1280, 720)
		local topLeft, bottomRight = GuiService:GetGuiInset()
		width, height = view.X, view.Y - topLeft.Y - bottomRight.Y
	end
	scale.Scale = math.clamp(math.min(width * 0.96 / WIDTH, height * 0.9 / HEIGHT), 0.4, 1)
end
-- Refit when the screen changes (rotation, window resize), not only on open.
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)

local function L(key, args)
	return Loc.format(key, args, player.LocaleId) or key
end

local function itemLabel(itemId)
	local def = ItemData.Get(itemId)
	return Loc.itemName(itemId, def and def.Name, player.LocaleId)
end

local function text(parent, name, position, size, value, textSize, rgb)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = textSize
	label.TextColor3 = color(rgb or palette.text)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextWrapped = true
	label.Text = value
	label.ZIndex = 3
	if skin then
		local role = if rgb == nil or rgb == palette.text
			then "text"
			elseif rgb == palette.textDim then "textDim"
			elseif rgb == palette.accent or rgb == GOLD then "gold"
			elseif rgb == GOOD then "good"
			elseif rgb == BAD then "bad"
			else nil
		if role then
			skin.text(label, role)
		end
	end
	label.Parent = parent
	return label
end

local function heading(label, rgb)
	label.Font = if skin then Enum.Font.BuilderSansExtraBold else Enum.Font.Fondamento
	label.TextColor3 = color(rgb or GOLD)
	return label
end

local frames = setmetatable({}, { __mode = "k" }) -- button -> its frame image (dimmed while disabled)
local primaryButtons = setmetatable({}, { __mode = "k" }) -- buttons on the orange-gold race art

-- Cream on orange-gold has too little contrast by itself: a solid dark outline carries the text, also when disabled.
local function outline(b)
	if primaryButtons[b] then
		b.TextColor3 = skin.color("text")
		b.TextStrokeColor3 = skin.color("window")
		b.TextStrokeTransparency = 0
	end
end

-- A TextButton. frameKind = "button" puts the ornate frame behind it (a sibling image; see UiFrames.behind).
local function button(parent, name, position, size, value, onClick, frameKind, raceKind)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Position = position
	b.Size = size
	b.BackgroundColor3 = color(palette.panelLight)
	b.BorderSizePixel = 0
	b.Font = if skin then Enum.Font.BuilderSansExtraBold else Enum.Font.GothamBold
	b.TextSize = 14
	b.TextColor3 = color(if frameKind then BUTTON_TEXT else palette.text)
	if skin then
		b.BackgroundColor3 = skin.color("button")
		b.TextStrokeTransparency = 0.6
		if raceKind == "button-primary" then
			primaryButtons[b] = true
			outline(b)
		end
	end
	b.Text = value
	b.ZIndex = 5
	b.Parent = parent
	if frameKind then
		frames[b] = (skin and skin.behind(b, raceKind or frameKind)) or UiFrames.behind(b, frameKind)
	end
	if frames[b] == nil then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = b
	end
	b.Activated:Connect(onClick)
	return b
end

local function setUsable(b, usable)
	b.Active = usable
	b.AutoButtonColor = usable
	b.TextTransparency = if usable then 0 else 0.5
	UiFrames.setDim(frames[b], not usable)
	outline(b)
end

-- A scrolling list that holds only rows. Its backdrop is a separate sibling in Content (never a child).
local function list(name, x)
	local frame = Instance.new("ScrollingFrame")
	frame.Name = name
	frame.Position = UDim2.fromOffset(x, 212)
	frame.Size = UDim2.fromOffset(360, 292)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ScrollBarThickness = 8
	frame.CanvasSize = UDim2.new()
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ZIndex = 2
	frame.Parent = content
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = frame
	return frame
end

-- Dark framed backdrop (panel art) in Content; nil without art.
local function backdrop(name, x, y, w, h)
	return frameImage({
		parent = content,
		name = name,
		kind = "panel",
		size = UDim2.fromOffset(w, h),
		position = UDim2.fromOffset(x, y),
		zIndex = 1,
	})
end

-- Banner title and tabs (above the window art).
frameImage({
	parent = content,
	name = "TitleBanner",
	kind = "banner",
	size = UDim2.fromOffset(460, 60),
	position = UDim2.fromOffset((WIDTH - 460) / 2, 0),
	zIndex = 6,
}, "header", "button")
local titleLabel =
	heading(text(content, "Title", UDim2.fromOffset(300, 6), UDim2.fromOffset(320, 48), "", 28))
titleLabel.TextXAlignment = Enum.TextXAlignment.Center
titleLabel.TextWrapped = false
titleLabel.TextStrokeTransparency = 0.5
titleLabel.ZIndex = 7

text(
	content,
	"TestNotice",
	UDim2.fromOffset(60, 564),
	UDim2.fromOffset(500, 20),
	"Testmodus: wird nicht gespeichert (test mode: not saved)",
	13,
	palette.accent
)
local amountTitle = text(
	content,
	"AmountTitle",
	UDim2.fromOffset(664, 166),
	UDim2.fromOffset(44, 30),
	"",
	13,
	palette.textDim
)
local stashTitle =
	heading(text(content, "StashTitle", UDim2.fromOffset(64, 166), UDim2.fromOffset(380, 26), "", 17))
local bagTitle =
	heading(text(content, "BagTitle", UDim2.fromOffset(468, 166), UDim2.fromOffset(190, 26), "", 17))
local stashBackdrop = backdrop("StashBackdrop", 60, 194, 396, 328)
local bagBackdrop = backdrop("DepositableBackdrop", 464, 194, 396, 328)
local stashList = list("Stash", 78)
local bagList = list("Depositable", 482)
local levelLabel =
	heading(text(content, "Level", UDim2.fromOffset(64, 166), UDim2.fromOffset(500, 26), "", 20))
local costLabel = heading(text(content, "Cost", UDim2.fromOffset(84, 424), UDim2.fromOffset(580, 26), "", 18))
local messageLabel = text(content, "Message", UDim2.fromOffset(60, 526), UDim2.fromOffset(800, 36), "", 14)

local hideoutLabel =
	heading(text(content, "HideoutStage", UDim2.fromOffset(64, 166), UDim2.fromOffset(780, 26), "", 18))
local hideoutCostLabel =
	text(content, "HideoutCost", UDim2.fromOffset(250, 0), UDim2.fromOffset(400, 20), "", 13, BAD)
hideoutCostLabel.ZIndex = 4
local hideoutHint = text(
	content,
	"HideoutHint",
	UDim2.fromOffset(64, 508),
	UDim2.fromOffset(790, 18),
	"",
	12,
	palette.textDim
)
local stashGridFrame = list("StashGrid", 78)
stashGridFrame.Visible = false
stashGridFrame.AutomaticCanvasSize = Enum.AutomaticSize.None
for _, child in ipairs(stashGridFrame:GetChildren()) do
	if child:IsA("UIListLayout") then
		child:Destroy() -- the cells are placed by position
	end
end
local hideoutButton = nil

-- Card hosts: everything rebuilt by renderBench / renderHideout lives in these; they are cleared on every render.
local function host(name)
	return make("Frame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 3,
		Visible = false,
	}, content)
end
local benchHost = host("BenchCards")
local hideoutHost = host("HideoutCards")
local benchBackdrop = backdrop("UpgradeBackdrop", 60, 414, 800, 104)
if benchBackdrop then
	benchBackdrop.Visible = false
end

local actionButtons = {} -- every button that sends a request; disabled while one is in flight
local upgradeButton = nil
local amountButtons = {}

local function applyEnabled()
	local free = pendingId == nil
	for _, b in ipairs(actionButtons) do
		setUsable(b, free)
	end
	if hideoutButton then
		setUsable(
			hideoutButton,
			free
				and hideoutButton:GetAttribute("Next") ~= nil
				and state ~= nil
				and state.hideout ~= nil
				and SettlementSession.canAfford(state.hideout.cost)
		)
	end
	if upgradeButton then
		setUsable(upgradeButton, free and state ~= nil and SettlementSession.canAfford(state.cost))
	end
end

local function showMessage(message, good)
	messageLabel.Text = message or ""
	messageLabel.TextColor3 = if skin
		then skin.color(if good then "good" else "bad")
		else color(if good then palette.success else palette.danger)
end

local function send(kind, itemId, quantity, toStage)
	if pendingId ~= nil then
		return
	end
	if kind ~= "refresh" and state == nil then
		return
	end
	local opId = HttpService:GenerateGUID(false)
	pendingId = opId
	applyEnabled()
	requestRemote:FireServer({
		kind = kind,
		opId = opId,
		-- A purchase is checked against the revision of the hideout state, everything else against the chest's.
		expectedRevision = if kind == "purchase"
				and state
				and state.hideout
			then state.hideout.revision
			else (state and state.revision or 0),
		itemId = itemId,
		quantity = quantity,
		toStage = toStage,
	})
	task.delay(REPLY_TIMEOUT, function()
		if pendingId == opId then
			-- Never repeat an operation whose result is unknown; the next open or action shows the state.
			pendingId = nil
			applyEnabled()
			showMessage(L("settle.no_answer"), false)
		end
	end)
end

-- Weapon condition modules; nil until loaded (or for good when they fail).
local conditionClient = nil
local conditionView = nil
local heldSlots = {} -- { slot, itemId, count, stackIds } per row of the inventory list; rebuilt by fill

-- Rarity argument of slot.setItem for `count` held units. Never throws: the panel works without the condition.
local function heldRarity(itemId, count, stackIds)
	if conditionClient and conditionView then
		local ok, view = pcall(function()
			local isRolled = ShieldDefs.isConditioned(itemId)
			return conditionView.resolveStacks(stackIds, count, isRolled, conditionClient.getStack)
				or conditionView.resolve(conditionClient.get(itemId), count, isRolled)
		end)
		if ok then
			return view.rarity or (if view.mixed then false else nil)
		end
	end
	return UiKit.shownRarity(itemId)
end

-- slot.setItem restyles the rings, so the race art is applied again after every call.
local function showHeld(slot, itemId, rarity)
	slot.setItem(itemId, rarity)
	if skin then
		if rarity == nil then
			rarity = UiKit.rarityOf(itemId)
		end
		skin.kitSlot(slot.frame, rarity)
	end
end

-- New condition data: restyle the existing slots. Never render(): it would destroy a button during a click.
local function refreshHeld()
	if not panel.Visible then
		return -- the next open renders
	end
	for _, held in ipairs(heldSlots) do
		showHeld(held.slot, held.itemId, heldRarity(held.itemId, held.count, held.stackIds))
	end
end

-- actionName is the instance name of the row button ("Take" / "Store"); its text is localised.
local function fill(frame, entries, actionName, kind, emptyText)
	for _, child in ipairs(frame:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local isHeld = kind == "deposit" -- the inventory list; the other one is the chest
	if isHeld then
		heldSlots = {}
	end
	if #entries == 0 then
		text(frame, "Empty", UDim2.new(), UDim2.new(1, -12, 0, 40), emptyText, 13, palette.textDim)
	end
	for index, entry in ipairs(entries) do
		local row = Instance.new("Frame")
		row.Name = entry.itemId
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -10, 0, ROW_HEIGHT)
		row.BackgroundTransparency = 1
		row.Parent = frame
		local slot =
			UiKit.slot({ parent = row, size = UDim2.fromOffset(44, 44), position = UDim2.fromOffset(2, 2) })
		if isHeld then
			showHeld(slot, entry.itemId, heldRarity(entry.itemId, entry.count, entry.stackIds))
			table.insert(
				heldSlots,
				{ slot = slot, itemId = entry.itemId, count = entry.count, stackIds = entry.stackIds }
			)
		else
			showHeld(slot, entry.itemId, UiKit.shownRarity(entry.itemId))
		end
		text(
			row,
			"Name",
			UDim2.fromOffset(54, 0),
			UDim2.new(1, -144, 1, 0),
			itemLabel(entry.itemId) .. "  x" .. entry.count,
			14
		)
		local b = button(
			row,
			actionName,
			UDim2.new(1, -86, 0, 4),
			UDim2.fromOffset(84, 40),
			L(if kind == "deposit" then "settle.store" else "settle.take"),
			function()
				send(kind, entry.itemId, math.min(amount, entry.count, MAX_PER_REQUEST))
			end,
			"button"
		)
		b.TextSize = 13
		table.insert(actionButtons, b)
	end
end

-- The stash as a grid (positions come from the server view, one layout per revision). A click takes the stack.
local function fillGrid(grid)
	for _, child in ipairs(stashGridFrame:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	-- Cell lines (at most 11 + 37 thin frames), drawn first so the items lie above them.
	local gridWidth, gridHeight = math.clamp(grid.width or 0, 0, 10), math.clamp(grid.height or 0, 0, 36)
	local function line(name, position, size)
		local f = Instance.new("Frame")
		f.Name = name
		f.Position = position
		f.Size = size
		f.BackgroundColor3 = color(palette.textDim)
		f.BackgroundTransparency = 0.7
		f.BorderSizePixel = 0
		f.ZIndex = 3
		f.Parent = stashGridFrame
	end
	for i = 0, gridWidth do
		line("LineV" .. i, UDim2.fromOffset(i * CELL, 0), UDim2.fromOffset(1, gridHeight * CELL + 1))
	end
	for i = 0, gridHeight do
		line("LineH" .. i, UDim2.fromOffset(0, i * CELL), UDim2.fromOffset(gridWidth * CELL + 1, 1))
	end
	-- A placed cell shows the item icon and the quantity; an unplaced row keeps the item name.
	local function cellButton(entry, position, size, named)
		local label = if named then itemLabel(entry.itemId) .. "  x" .. entry.quantity else ""
		local b = button(stashGridFrame, entry.itemId, position, size, label, function()
			send("withdraw", entry.itemId, math.min(entry.quantity, MAX_PER_REQUEST))
		end)
		b.ZIndex = 4
		b.TextSize = 12
		table.insert(actionButtons, b)
		if named then
			return
		end
		-- The slot art is a child under the icon: the button has no text of its own here.
		local plate = frameImage({
			parent = b,
			name = "SlotFrame",
			kind = "slot",
			size = UDim2.fromScale(1, 1),
			pixelSize = Vector2.new(size.X.Offset, size.Y.Offset),
			zIndex = 4,
		}, "slot", "cell")
		if plate then
			b.BackgroundTransparency = 1
		end
		-- The icon goes into its own square child: drawIcon deletes the GuiObject children of its container.
		local edge = math.max(math.min(size.X.Offset, size.Y.Offset) - 6, 8)
		local iconBox = Instance.new("Frame")
		iconBox.Name = "Icon"
		iconBox.BackgroundTransparency = 1
		iconBox.Size = UDim2.fromOffset(edge, edge)
		iconBox.Position = UDim2.fromOffset(3, 3)
		iconBox.ZIndex = 5
		iconBox.Parent = b
		if not pcall(UiKit.drawIcon, iconBox, entry.itemId) then
			iconBox:Destroy()
		end
		local quantity =
			text(b, "Quantity", UDim2.new(0, 0, 1, -13), UDim2.new(1, -3, 0, 12), "x" .. entry.quantity, 10)
		quantity.TextXAlignment = Enum.TextXAlignment.Right
		quantity.TextWrapped = false
		quantity.ZIndex = 6
	end
	for _, cell in ipairs(grid.cells) do
		cellButton(
			cell,
			UDim2.fromOffset((cell.x - 1) * CELL + 1, (cell.y - 1) * CELL + 1),
			UDim2.fromOffset(cell.w * CELL - 1, cell.h * CELL - 1),
			false
		)
	end
	local y = grid.height * CELL + 4
	if #grid.unplaced > 0 then
		local label = text(
			stashGridFrame,
			"Unplaced",
			UDim2.fromOffset(0, y),
			UDim2.fromOffset(250, 18),
			L("hideout.unplaced"),
			12,
			palette.textDim
		)
		label.ZIndex = 4
		y += 20
		for _, entry in ipairs(grid.unplaced) do
			cellButton(entry, UDim2.fromOffset(0, y), UDim2.fromOffset(250, 24), true)
			y += 26
		end
	end
	stashGridFrame.CanvasSize = UDim2.fromOffset(0, y)
end

-- "Es fehlt: Holz 3" for the entries of a priced list that are short, or "".
local function missingText(cost)
	local missing = {}
	for _, entry in ipairs(cost) do
		if entry.have < entry.count then
			table.insert(missing, string.format("%s %d", itemLabel(entry.itemId), entry.count - entry.have))
		end
	end
	if #missing == 0 then
		return ""
	end
	return L("settle.missing", { items = table.concat(missing, ", ") })
end

-- Items of { [itemId] = count } as a sorted list without "have" (later stages: costs are shown without counts).
local function plainCost(cost)
	local out = {}
	for itemId, count in pairs(cost or {}) do
		table.insert(out, { itemId = itemId, count = count })
	end
	table.sort(out, function(a, b)
		return a.itemId < b.itemId
	end)
	return out
end

local function clearHost(frame)
	for _, child in ipairs(frame:GetChildren()) do
		child:Destroy()
	end
end

-- One cost chip: slot art with the item icon, the name and the amount. have == nil shows "x3" only; otherwise
-- a check or cross with have / need (green when enough, red when short).
local function chip(parent, name, x, y, width, itemId, count, have)
	frameImage({
		parent = parent,
		name = name .. "Slot",
		kind = "slot",
		size = UDim2.fromOffset(40, 40),
		position = UDim2.fromOffset(x, y),
		zIndex = 3,
	}, "slot", "cell")
	local icon = make("Frame", {
		Name = name .. "Icon",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.fromOffset(x + 6, y + 6),
		ZIndex = 4,
	}, parent)
	if not pcall(UiKit.drawIcon, icon, itemId) then
		icon:Destroy()
	end
	local nameLabel = text(
		parent,
		name .. "Name",
		UDim2.fromOffset(x + 46, y),
		UDim2.fromOffset(width - 46, 20),
		itemLabel(itemId),
		13
	)
	nameLabel.ZIndex = 4
	nameLabel.TextWrapped = false
	local value, rgb = "x" .. count, palette.textDim
	if have ~= nil then
		local enough = have >= count
		value = string.format("%s %d / %d", if enough then "✓" else "×", have, count)
		rgb = if enough then GOOD else BAD
	end
	local countLabel = text(
		parent,
		name .. "Count",
		UDim2.fromOffset(x + 46, y + 20),
		UDim2.fromOffset(width - 46, 20),
		value,
		13,
		rgb
	)
	countLabel.ZIndex = 4
	countLabel.TextWrapped = false
	countLabel.Font = if skin then Enum.Font.BuilderSansExtraBold else Enum.Font.GothamBold
end

local function renderBench()
	clearHost(benchHost)
	if state == nil then
		levelLabel.Text, costLabel.Text = "", ""
		return
	end
	local maxLevel = math.clamp(state.maxLevel or 1, 1, 5)
	levelLabel.Text = L("settle.level_line", { level = state.workbenchLevel, max = state.maxLevel })
	local gap = 16
	local cardWidth = math.floor((800 - (maxLevel - 1) * gap) / maxLevel)
	for level = 1, maxLevel do
		local x = 60 + (level - 1) * (cardWidth + gap)
		local name = "Level" .. level
		frameImage({
			parent = benchHost,
			name = name .. "Card",
			kind = "panel",
			size = UDim2.fromOffset(cardWidth, 204),
			position = UDim2.fromOffset(x, 198),
			zIndex = 1,
		})
		local title = heading(
			text(
				benchHost,
				name .. "Title",
				UDim2.fromOffset(x + 22, 214),
				UDim2.fromOffset(cardWidth - 44, 26),
				L("settle.level_card", { level = level }),
				20
			)
		)
		title.ZIndex = 4
		local statusKey, statusColor, statusMark = "settle.level_locked", palette.textDim, ""
		if level <= state.workbenchLevel then
			statusKey, statusColor, statusMark = "settle.level_done", GOOD, "✓ "
		elseif level == state.workbenchLevel + 1 then
			statusKey, statusColor = "settle.level_next", GOLD
		end
		local status = text(
			benchHost,
			name .. "Status",
			UDim2.fromOffset(x + 22, 242),
			UDim2.fromOffset(cardWidth - 44, 20),
			statusMark .. L(statusKey),
			13,
			statusColor
		)
		status.ZIndex = 4
		-- Recipe unlocks from the shared recipe data: level 1 = the recipes without a workbench level.
		local names = {}
		for product, recipe in pairs(ItemData.Recipes or {}) do
			if (recipe.workbenchLevel or 1) == level and level > 1 then
				table.insert(names, { id = product, label = itemLabel(product) })
			end
		end
		table.sort(names, function(a, b)
			return a.label < b.label
		end)
		if level == 1 then
			local basic = text(
				benchHost,
				name .. "Basic",
				UDim2.fromOffset(x + 22, 276),
				UDim2.fromOffset(cardWidth - 44, 22),
				L("settle.basic_recipes"),
				14
			)
			basic.ZIndex = 4
		end
		for index, entry in ipairs(names) do
			if index > 5 then
				break
			end
			local y = 270 + (index - 1) * 28
			local icon = make("Frame", {
				Name = name .. "Icon" .. index,
				BackgroundTransparency = 1,
				Size = UDim2.fromOffset(24, 24),
				Position = UDim2.fromOffset(x + 22, y),
				ZIndex = 4,
			}, benchHost)
			if not pcall(UiKit.drawIcon, icon, entry.id) then
				icon:Destroy()
			end
			local label = text(
				benchHost,
				name .. "Recipe" .. index,
				UDim2.fromOffset(x + 52, y + 2),
				UDim2.fromOffset(cardWidth - 74, 20),
				entry.label,
				14
			)
			label.ZIndex = 4
			label.TextWrapped = false
		end
	end
	if state.cost then
		costLabel.Text = L("settle.upgrade_title", { level = state.workbenchLevel + 1 })
		for index, entry in ipairs(state.cost) do
			chip(
				benchHost,
				"Cost" .. index,
				84 + (index - 1) * 200,
				458,
				190,
				entry.itemId,
				entry.count,
				entry.have
			)
		end
	else
		costLabel.Text = L("settle.bench_max")
	end
end

local function renderHideout()
	local hideout = state and state.hideout
	hideoutButton:SetAttribute("Next", nil)
	hideoutCostLabel.Text = ""
	clearHost(hideoutHost)
	if hideout == nil then
		hideoutLabel.Text = L("hideout.no_stage")
		hideoutButton.Text = L("hideout.unavailable")
		hideoutButton.Position = UDim2.fromOffset(672, 225)
		return
	end
	local rank = table.find(Hideout.STAGES, hideout.stage) or 1
	local w, h = Hideout.grid(hideout.stage)
	hideoutLabel.Text = if w
		then L("hideout.title") .. ": " .. L("hideout.stage_line", {
			stage = L("hideout.stage." .. hideout.stage),
			width = w,
			height = h,
		})
		else L("hideout.title") .. ": " .. L("hideout.no_stage")
	local nextStage = Hideout.STAGES[rank + 1]
	local buttonRow = if nextStage then rank else 3 -- row of the next stage (rows are campfire, tent, house)
	for index = 1, 3 do
		local stage = Hideout.STAGES[index + 1]
		local rowY = 198 + (index - 1) * 104
		local name = "Stage" .. index
		frameImage({
			parent = hideoutHost,
			name = name .. "Card",
			kind = "panel",
			size = UDim2.fromOffset(800, 98),
			position = UDim2.fromOffset(60, rowY),
			zIndex = 1,
		})
		local title = heading(
			text(
				hideoutHost,
				name .. "Title",
				UDim2.fromOffset(84, rowY + 20),
				UDim2.fromOffset(160, 28),
				L("hideout.stage." .. stage),
				20
			)
		)
		title.ZIndex = 4
		local gw, gh = Hideout.grid(stage)
		local cells = text(
			hideoutHost,
			name .. "Cells",
			UDim2.fromOffset(84, rowY + 52),
			UDim2.fromOffset(160, 20),
			L("settle.cells", { count = (gw or 0) * (gh or 0) }),
			13,
			palette.textDim
		)
		cells.ZIndex = 4
		if rank >= index + 1 then
			local built = text(
				hideoutHost,
				name .. "Built",
				UDim2.fromOffset(250, rowY + 36),
				UDim2.fromOffset(400, 24),
				"✓ " .. L("settle.stage_built"),
				15,
				GOOD
			)
			built.ZIndex = 4
		else
			local isNext = nextStage == stage
			local entries = if isNext then hideout.cost else plainCost(Hideout.cost(stage))
			for k, entry in ipairs(entries or {}) do
				chip(
					hideoutHost,
					name .. "Chip" .. k,
					250 + (k - 1) * 134,
					rowY + 14,
					128,
					entry.itemId,
					entry.count,
					if isNext then entry.have else nil
				)
			end
			if isNext and hideout.cost and hideout.canPurchase ~= false then
				hideoutCostLabel.Text = missingText(hideout.cost)
				hideoutCostLabel.Position = UDim2.fromOffset(250, rowY + 56)
			end
		end
	end
	hideoutButton.Position = UDim2.fromOffset(672, 198 + (buttonRow - 1) * 104 + 27)
	if nextStage and hideout.canPurchase == false then
		hideoutButton.Text = L("hideout.unavailable") -- the server said purchases are off here: no button to press
	elseif nextStage then
		hideoutButton.Text = L("hideout.buy", { stage = L("hideout.stage." .. nextStage) })
		hideoutButton:SetAttribute("Next", nextStage)
	else
		hideoutButton.Text = L("hideout.maxed")
	end
end

-- Shows the page of the selected tab: only Visible flags of Content's children change.
local tabButtons = {}
local function applyTab()
	local stash, bench, hideout = tab == "stash", tab == "bench", tab == "hideout"
	local grid = state ~= nil and state.stashGrid ~= nil
	local function show(items, visible)
		for i = 1, 8 do
			if items[i] ~= nil then
				items[i].Visible = visible
			end
		end
	end
	stashList.Visible = stash and not grid
	stashGridFrame.Visible = stash and grid
	bagList.Visible = stash
	show({ stashTitle, bagTitle, amountTitle, stashBackdrop, bagBackdrop }, stash)
	show(amountButtons, stash)
	show({ levelLabel, costLabel, upgradeButton, benchHost, benchBackdrop }, bench)
	show({ hideoutLabel, hideoutCostLabel, hideoutHint, hideoutButton, hideoutHost }, hideout)
	for id, b in pairs(tabButtons) do
		local selected = id == tab
		b.TextColor3 = if skin and not selected
			then skin.color("textDim")
			else color(if selected then GOLD else palette.textDim)
		local image = frames[b]
		-- The race art swaps the tab image; the older art only dims the one it has.
		if image and not (skin and skin.tab(image, selected, b.Size.X.Offset, b.Size.Y.Offset)) then
			image.ImageColor3 = if selected
				then Color3.fromRGB(255, 255, 255)
				else Color3.fromRGB(150, 150, 150)
		end
	end
end

local function render()
	table.clear(actionButtons)
	titleLabel.Text = L("settle.title")
	amountTitle.Text = L("settle.amount")
	hideoutHint.Text = L("settle.hideout_hint")
	if state == nil then
		fill(stashList, {}, "Take", "withdraw", L("settle.unavailable"))
		fill(bagList, {}, "Store", "deposit", L("settle.unavailable"))
		stashTitle.Text, bagTitle.Text = "", ""
		renderBench()
		renderHideout()
		applyTab()
		applyEnabled()
		return
	end
	bagTitle.Text = L("settle.bag_title")
	if state.stashGrid then
		stashTitle.Text = L("hideout.grid_title", { stacks = state.stacks })
		fillGrid(state.stashGrid)
	else
		stashTitle.Text = L("settle.chest_title", { stacks = state.stacks, capacity = state.capacity })
		fill(stashList, state.stash, "Take", "withdraw", L("settle.chest_empty"))
	end
	fill(
		bagList,
		state.depositable,
		"Store",
		"deposit",
		L(if state.depositEnabled then "settle.bag_empty" else "settle.store_disabled")
	)
	renderBench()
	renderHideout()
	applyTab()
	applyEnabled()
end

-- The one place that shows or hides the panel; the hub race overlay reads the attribute.
local function setOpen(open)
	panel.Visible = open
	player:SetAttribute(LoadReadiness.CHEST_PANEL_ATTRIBUTE, open)
end

local function close()
	setOpen(false)
end
EldoriaInput.registerPanel({ frame = panel, close = close })

-- The grid destroys and recreates its frame on a resize, so it is looked up by name every time.
local function inventoryOpen()
	local frame = playerGui:FindFirstChild("InventoryGridPanel", true)
	return frame ~= nil and frame:IsA("GuiObject") and frame.Visible
end

local chestPosition, chestRange = nil, nil
local inventoryWasOpen = false
local watching = false

-- Closes the panel when the player leaves the chest or opens the inventory.
local function watch()
	inventoryWasOpen = inventoryOpen()
	if watching then
		return
	end
	watching = true
	task.spawn(function()
		while panel.Visible do
			local open = inventoryOpen()
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local away = chestPosition ~= nil
				and (root == nil or (root.Position - chestPosition).Magnitude > chestRange)
			if away or (open and not inventoryWasOpen) then
				close()
				break
			end
			inventoryWasOpen = open
			task.wait(WATCH_INTERVAL)
		end
		watching = false
	end)
end

button(
	content,
	"Close",
	UDim2.fromOffset(WIDTH - 60 - 112, 64),
	UDim2.fromOffset(112, 40),
	L("settle.close"),
	close,
	"button"
)
upgradeButton = button(
	content,
	"Upgrade",
	UDim2.fromOffset(676, 454),
	UDim2.fromOffset(170, 46),
	L("settle.upgrade"),
	function()
		if state and SettlementSession.canAfford(state.cost) then
			send("upgrade")
		end
	end,
	"button",
	"button-primary"
)
hideoutButton = button(
	content,
	"HideoutBuy",
	UDim2.fromOffset(672, 225),
	UDim2.fromOffset(170, 44),
	"",
	function()
		local nextStage = hideoutButton:GetAttribute("Next")
		if state and nextStage then
			send("purchase", nil, nil, nextStage)
		end
	end,
	"button",
	"button-primary"
)
hideoutButton.TextSize = 13
for index, option in ipairs(AMOUNTS) do
	local b = button(
		content,
		"Amount" .. option.name,
		UDim2.fromOffset(706 + (index - 1) * 48, 164),
		UDim2.fromOffset(44, 30),
		if option.value == MAX_PER_REQUEST then L("settle.amount_all") else option.name,
		function()
			amount = option.value
			for i, other in ipairs(amountButtons) do
				other.TextColor3 = color(if AMOUNTS[i].value == amount then GOLD else BUTTON_TEXT)
			end
		end,
		"button"
	)
	b.TextColor3 = color(if option.value == amount then GOLD else BUTTON_TEXT)
	amountButtons[index] = b
end
-- Tabs sit on top of the window art; the selected one is brighter.
for index, id in ipairs(TAB_ORDER) do
	local b = button(
		content,
		"Tab" .. id,
		UDim2.fromOffset(64 + (index - 1) * 154, 62),
		UDim2.fromOffset(150, 48),
		L("settle.tab." .. id),
		function()
			tab = id
			applyTab()
		end,
		"tab"
	)
	b.TextSize = 16
	b.Font = if skin then Enum.Font.BuilderSansExtraBold else Enum.Font.Fondamento
	tabButtons[id] = b
end

updateRemote.OnClientEvent:Connect(function(update)
	if type(update) ~= "table" then
		return
	end
	if update.kind == "open" then
		pendingId = nil
		state = update.state
		fit()
		render()
		showMessage(if state then "" else L("settle.not_loaded"), false)
		setOpen(true)
		chestPosition, chestRange = update.position, update.range
		watch()
	elseif update.kind == "state" then
		-- The inventory changed. The request in flight and the message stay as they are.
		if panel.Visible and update.state then
			state = update.state
			render()
		end
	elseif update.kind == "result" then
		if update.opId == pendingId then
			pendingId = nil
		end
		if update.state then
			state = update.state
		end
		render()
		showMessage(
			if update.code == "purchases-unavailable"
				then L("hideout.unavailable")
				elseif update.code == "purchased" then L("hideout.purchased")
				elseif update.code == "stash-weapon-cap" then L(
					"hideout.stash_weapon_cap",
					{ count = Settlement.STASH_WEAPON_CAP }
				)
				elseif update.code == "stash-shield-cap" then L(
					"hideout.stash_shield_cap",
					{ count = Settlement.STASH_SHIELD_CAP }
				)
				elseif type(update.code) == "string" and Loc.format(
					"settle.msg." .. update.code,
					nil,
					player.LocaleId
				) then L("settle.msg." .. update.code)
				else update.message,
			update.ok == true
		)
	end
end)

player.CharacterRemoving:Connect(close)

-- "Go to my hideout": shown while the server has built a hideout for this player (attribute set by the builder).
-- Only a request; the server checks plot, life and travel and moves the player.
local GOTO_ATTRIBUTE = "EldoriaHideoutPlot"
local GOTO_COOLDOWN = 3
local gotoReadyAt = 0
local gotoButton = button(
	gui,
	"HideoutGo",
	UDim2.new(0, 12, 0.62, 0),
	UDim2.fromOffset(190, 40),
	L("hideout.go"),
	function()
		if os.clock() < gotoReadyAt then
			return
		end
		gotoReadyAt = os.clock() + GOTO_COOLDOWN
		gotoRemote:FireServer()
	end,
	"button"
)
gotoButton.TextSize = 13
local function showGoto()
	gotoButton.Visible = player:GetAttribute(GOTO_ATTRIBUTE) ~= nil -- the frame image behind it follows Visible
end
player:GetAttributeChangedSignal(GOTO_ATTRIBUTE):Connect(showGoto)
showGoto()
render()

-- Hideout stash prompts are created by the server and replicate to everybody: hide the ones of other players here
-- (local Enabled only). Presentation only; the server's Triggered check decides who may open a stash.
local STASH_PROMPT_TAG = "EldoriaHideoutStashPrompt"
local STASH_OWNER_ATTRIBUTE = "OwnerUserId"
local function ownStashPrompt(prompt)
	if prompt:IsA("ProximityPrompt") then
		prompt.Enabled = prompt:GetAttribute(STASH_OWNER_ATTRIBUTE) == player.UserId
	end
end
CollectionService:GetInstanceAddedSignal(STASH_PROMPT_TAG):Connect(ownStashPrompt)
for _, prompt in ipairs(CollectionService:GetTagged(STASH_PROMPT_TAG)) do
	ownStashPrompt(prompt)
end

-- Weapon condition: optional, in its own thread because WaitForChild and require may yield. The panel has no teardown,
-- so the one listener lives as long as the script.
task.spawn(function()
	local ok, err = pcall(function()
		local clientModule = script.Parent:WaitForChild("WeaponConditionClient", 10)
		local viewModule = Eldoria:WaitForChild("WeaponConditionView", 10)
		if not (clientModule and viewModule) then
			error("modules not found within 10s")
		end
		conditionView = require(viewModule)
		conditionClient = require(clientModule)
		conditionClient.onChanged(refreshHeld)
		refreshHeld()
	end)
	if not ok then
		warn("[EldoriaSettlement] weapon condition unavailable: " .. tostring(err))
	end
end)
