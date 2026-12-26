--[[
	Eldoria - Settlement chest panel (client presentation, issue #2). Session-only test slice.
	Opened by the server when the SettlementChest prompt is used. Sends intents only; every number
	shown comes from the server state, and every request is checked again on the server.
	Rarity: a rolled weapon in the chest shows "?" (its record is not sent); the inventory list names a rarity only when
	the records of all carried stacks agree (WeaponConditionView.resolveStacks; without stack ids resolve). No wear bars.
	Buttons use Activated, so mouse, touch and gamepad selection all work.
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
local remotes = Eldoria:WaitForChild("SettlementRemotes")
local requestRemote = remotes:WaitForChild("SettlementRequest")
local updateRemote = remotes:WaitForChild("SettlementUpdate")
local gotoRemote = remotes:WaitForChild("HideoutGoto")

local WIDTH, HEIGHT = 600, 580
local CELL = 26 -- pixels per grid cell of the hideout stash
local ROW_HEIGHT = 48
local MAX_PER_REQUEST = 99
local REPLY_TIMEOUT = 5
local WATCH_INTERVAL = 0.2 -- seconds; the watch loop runs only while the panel is open
local AMOUNTS =
	{ { label = "1", value = 1 }, { label = "10", value = 10 }, { label = "All", value = MAX_PER_REQUEST } }

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local palette = UiTheme.palette
local color = UiKit.color

local state = nil -- latest server state
local amount = 1
local pendingId = nil -- opId (or refresh token) of the request in flight

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaSettlement"
gui.ResetOnSpawn = false
gui.DisplayOrder = 20
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local panel, content = UiKit.panel({
	parent = gui,
	name = "SettlementPanel",
	title = "Settlement Chest",
	size = UDim2.fromOffset(WIDTH, HEIGHT),
	position = UDim2.fromScale(0.5, 0.5),
	anchorPoint = Vector2.new(0.5, 0.5),
	visible = false,
})
panel.Active = true -- clicks on the panel do not reach the world
CollectionService:AddTag(panel, "EldoriaCursorPanel") -- panels that need a free cursor while visible

local scale = Instance.new("UIScale")
scale.Parent = panel
local function fit()
	local camera = Workspace.CurrentCamera
	local view = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local topLeft, bottomRight = GuiService:GetGuiInset()
	local height = view.Y - topLeft.Y - bottomRight.Y -- the ScreenGui starts below the top bar
	scale.Scale = math.clamp(math.min(view.X * 0.96 / WIDTH, height * 0.9 / HEIGHT), 0.4, 1)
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
	label.Parent = parent
	return label
end

local function button(parent, name, position, size, value, onClick)
	local b = Instance.new("TextButton")
	b.Name = name
	b.Position = position
	b.Size = size
	b.BackgroundColor3 = color(palette.panelLight)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.TextColor3 = color(palette.text)
	b.Text = value
	b.ZIndex = 5
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = b
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

local function list(name, x)
	local frame = Instance.new("ScrollingFrame")
	frame.Name = name
	frame.Position = UDim2.fromOffset(x, 104)
	frame.Size = UDim2.fromOffset(284, 212)
	frame.BackgroundColor3 = color(palette.backgroundDeep)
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

text(
	content,
	"TestNotice",
	UDim2.fromOffset(12, 4),
	UDim2.fromOffset(390, 28),
	"Testmodus: wird nicht gespeichert (test mode: not saved)",
	14,
	palette.accent
)
text(
	content,
	"AmountTitle",
	UDim2.fromOffset(12, 38),
	UDim2.fromOffset(60, 36),
	"Amount",
	14,
	palette.textDim
)
local stashTitle = text(content, "StashTitle", UDim2.fromOffset(12, 80), UDim2.fromOffset(280, 22), "", 14)
local bagTitle = text(content, "BagTitle", UDim2.fromOffset(304, 80), UDim2.fromOffset(280, 22), "", 14)
local stashList = list("Stash", 12)
local bagList = list("Depositable", 304)
local levelLabel = text(content, "Level", UDim2.fromOffset(12, 322), UDim2.fromOffset(400, 22), "", 15)
local costLabel = text(content, "Cost", UDim2.fromOffset(12, 344), UDim2.fromOffset(400, 22), "", 13)
local messageLabel = text(content, "Message", UDim2.fromOffset(12, 374), UDim2.fromOffset(576, 50), "", 14)

local hideoutLabel =
	text(content, "HideoutStage", UDim2.fromOffset(12, 430), UDim2.fromOffset(330, 40), "", 14)
local hideoutCostLabel =
	text(content, "HideoutCost", UDim2.fromOffset(12, 472), UDim2.fromOffset(576, 36), "", 13)
local stashGridFrame = list("StashGrid", 12)
stashGridFrame.Visible = false
stashGridFrame.AutomaticCanvasSize = Enum.AutomaticSize.None
for _, child in ipairs(stashGridFrame:GetChildren()) do
	if child:IsA("UIListLayout") then
		child:Destroy() -- the cells are placed by position
	end
end
local hideoutButton = nil

local actionButtons = {} -- every button that sends a request; disabled while one is in flight
local upgradeButton = nil
local amountButtons = {}

local function applyEnabled()
	local free = pendingId == nil
	for _, b in ipairs(actionButtons) do
		b.Active = free
		b.AutoButtonColor = free
		b.TextTransparency = if free then 0 else 0.5
	end
	if hideoutButton then
		local usable = free
			and hideoutButton:GetAttribute("Next") ~= nil
			and state ~= nil
			and state.hideout ~= nil
			and SettlementSession.canAfford(state.hideout.cost)
		hideoutButton.Active = usable
		hideoutButton.AutoButtonColor = usable
		hideoutButton.TextTransparency = if usable then 0 else 0.5
	end
	if upgradeButton then
		local usable = free and state ~= nil and SettlementSession.canAfford(state.cost)
		upgradeButton.Active = usable
		upgradeButton.AutoButtonColor = usable
		upgradeButton.TextTransparency = if usable then 0 else 0.5
	end
end

local function showMessage(message, good)
	messageLabel.Text = message or ""
	messageLabel.TextColor3 = color(if good then palette.success else palette.danger)
end

local function L(key, args)
	return Loc.format(key, args, player.LocaleId) or key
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
			showMessage("No answer from the server. Please reopen the chest.", false)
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

-- New condition data: restyle the existing slots. Never render(): it would destroy a button during a click.
local function refreshHeld()
	if not panel.Visible then
		return -- the next open renders
	end
	for _, held in ipairs(heldSlots) do
		held.slot.setItem(held.itemId, heldRarity(held.itemId, held.count, held.stackIds))
	end
end

local function fill(frame, entries, actionLabel, kind, emptyText)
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
			slot.setItem(entry.itemId, heldRarity(entry.itemId, entry.count, entry.stackIds))
			table.insert(
				heldSlots,
				{ slot = slot, itemId = entry.itemId, count = entry.count, stackIds = entry.stackIds }
			)
		else
			slot.setItem(entry.itemId, UiKit.shownRarity(entry.itemId))
		end
		local def = ItemData.Get(entry.itemId)
		text(
			row,
			"Name",
			UDim2.fromOffset(54, 0),
			UDim2.new(1, -134, 1, 0),
			(def and def.Name or entry.itemId) .. "  x" .. entry.count,
			14
		)
		local b = button(
			row,
			actionLabel,
			UDim2.new(1, -76, 0, 4),
			UDim2.fromOffset(74, 40),
			actionLabel,
			function()
				send(kind, entry.itemId, math.min(amount, entry.count, MAX_PER_REQUEST))
			end
		)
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
		local def = ItemData.Get(entry.itemId)
		local label = if named then (def and def.Name or entry.itemId) .. "  x" .. entry.quantity else ""
		local b = button(stashGridFrame, entry.itemId, position, size, label, function()
			send("withdraw", entry.itemId, math.min(entry.quantity, MAX_PER_REQUEST))
		end)
		b.ZIndex = 4
		b.TextSize = 12
		table.insert(actionButtons, b)
		if named then
			return
		end
		-- The icon goes into its own square child: drawIcon deletes the GuiObject children of its container.
		local edge = math.max(math.min(size.X.Offset, size.Y.Offset) - 6, 8)
		local iconBox = Instance.new("Frame")
		iconBox.Name = "Icon"
		iconBox.BackgroundTransparency = 1
		iconBox.Size = UDim2.fromOffset(edge, edge)
		iconBox.Position = UDim2.fromOffset(3, 3)
		iconBox.ZIndex = 4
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

-- "Kosten: Wood 3/6, Stone 3/3" (have/needed) and, when something is short, "Es fehlt: Wood 3".
local function costText(cost)
	local parts, missing = {}, {}
	for _, entry in ipairs(cost) do
		local def = ItemData.Get(entry.itemId)
		local name = def and def.Name or entry.itemId
		table.insert(parts, string.format("%s %d/%d", name, entry.have, entry.count))
		if entry.have < entry.count then
			table.insert(missing, string.format("%s %d", name, entry.count - entry.have))
		end
	end
	local line = L("hideout.cost", { items = table.concat(parts, ", ") })
	if #missing > 0 then
		line ..= "\n" .. L("hideout.missing", { items = table.concat(missing, ", ") })
	end
	return line
end

local function renderHideout()
	local hideout = state and state.hideout
	hideoutButton:SetAttribute("Next", nil)
	hideoutCostLabel.Text = ""
	if hideout == nil then
		hideoutLabel.Text = L("hideout.no_stage")
		hideoutButton.Text = L("hideout.unavailable")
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
	if nextStage and hideout.canPurchase == false then
		hideoutButton.Text = L("hideout.unavailable") -- the server said purchases are off here: no button to press
	elseif nextStage then
		hideoutButton.Text = L("hideout.buy", { stage = L("hideout.stage." .. nextStage) })
		hideoutButton:SetAttribute("Next", nextStage)
		if hideout.cost then
			hideoutCostLabel.Text = costText(hideout.cost)
			hideoutCostLabel.TextColor3 =
				color(if SettlementSession.canAfford(hideout.cost) then palette.textDim else palette.danger)
		end
	else
		hideoutButton.Text = L("hideout.maxed")
	end
end

local function render()
	table.clear(actionButtons)
	if state == nil then
		fill(stashList, {}, "Take", "withdraw", "Not available")
		fill(bagList, {}, "Store", "deposit", "Not available")
		levelLabel.Text, costLabel.Text = "", ""
		stashGridFrame.Visible = false
		stashList.Visible = true
		renderHideout()
		applyEnabled()
		return
	end
	bagTitle.Text = "Inventory (can be stored)"
	if state.stashGrid then
		stashTitle.Text = L("hideout.grid_title", { stacks = state.stacks })
		stashList.Visible = false
		stashGridFrame.Visible = true
		fillGrid(state.stashGrid)
	else
		stashTitle.Text = string.format("Chest (%d/%d stacks)", state.stacks, state.capacity)
		stashGridFrame.Visible = false
		stashList.Visible = true
		fill(stashList, state.stash, "Take", "withdraw", "The chest is empty.")
	end
	renderHideout()
	fill(
		bagList,
		state.depositable,
		"Store",
		"deposit",
		if state.depositEnabled then "Nothing to store." else "Storing is disabled outside Studio."
	)
	levelLabel.Text = string.format("Workbench level %d/%d", state.workbenchLevel, state.maxLevel)
	if state.cost then
		local parts = {}
		for _, entry in ipairs(state.cost) do
			local def = ItemData.Get(entry.itemId)
			table.insert(
				parts,
				string.format("%s %d/%d", def and def.Name or entry.itemId, entry.have, entry.count)
			)
		end
		costLabel.Text = "Upgrade cost (from inventory): " .. table.concat(parts, ", ")
	else
		costLabel.Text = "Highest level reached."
	end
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

button(content, "Close", UDim2.new(1, -92, 0, 6), UDim2.fromOffset(80, 36), "Close", close)
upgradeButton = button(
	content,
	"Upgrade",
	UDim2.new(1, -152, 0, 324),
	UDim2.fromOffset(140, 42),
	"Upgrade",
	function()
		if state and SettlementSession.canAfford(state.cost) then
			send("upgrade")
		end
	end
)
hideoutButton = button(
	content,
	"HideoutBuy",
	UDim2.new(1, -252, 0, 432),
	UDim2.fromOffset(240, 36),
	"",
	function()
		local nextStage = hideoutButton:GetAttribute("Next")
		if state and nextStage then
			send("purchase", nil, nil, nextStage)
		end
	end
)
hideoutButton.TextSize = 12
for index, option in ipairs(AMOUNTS) do
	local b = button(
		content,
		"Amount" .. option.label,
		UDim2.fromOffset(76 + (index - 1) * 62, 38),
		UDim2.fromOffset(56, 36),
		option.label,
		function()
			amount = option.value
			for i, other in ipairs(amountButtons) do
				other.TextColor3 = color(if AMOUNTS[i].value == amount then palette.accent else palette.text)
			end
		end
	)
	b.TextColor3 = color(if option.value == amount then palette.accent else palette.text)
	amountButtons[index] = b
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
		showMessage(if state then "" else "Your inventory is not loaded yet.", false)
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
				else update.message,
			update.ok == true and update.code ~= "partial"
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
	UDim2.fromOffset(170, 34),
	L("hideout.go"),
	function()
		if os.clock() < gotoReadyAt then
			return
		end
		gotoReadyAt = os.clock() + GOTO_COOLDOWN
		gotoRemote:FireServer()
	end
)
gotoButton.TextSize = 13
gotoButton.BackgroundTransparency = 0.1
local function showGoto()
	gotoButton.Visible = player:GetAttribute(GOTO_ATTRIBUTE) ~= nil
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
