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
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local SettlementSession = require(Eldoria:WaitForChild("SettlementSession"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local ShieldDefs = require(Eldoria:WaitForChild("ShieldDefs"))
local UiKit = require(script.Parent:WaitForChild("UiKit"))
local remotes = Eldoria:WaitForChild("SettlementRemotes")
local requestRemote = remotes:WaitForChild("SettlementRequest")
local updateRemote = remotes:WaitForChild("SettlementUpdate")

local WIDTH, HEIGHT = 600, 460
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

local function send(kind, itemId, quantity)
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
		expectedRevision = state and state.revision or 0,
		itemId = itemId,
		quantity = quantity,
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

local function render()
	table.clear(actionButtons)
	if state == nil then
		fill(stashList, {}, "Take", "withdraw", "Not available")
		fill(bagList, {}, "Store", "deposit", "Not available")
		levelLabel.Text, costLabel.Text = "", ""
		applyEnabled()
		return
	end
	stashTitle.Text = string.format("Chest (%d/%d stacks)", state.stacks, state.capacity)
	bagTitle.Text = "Inventory (can be stored)"
	fill(stashList, state.stash, "Take", "withdraw", "The chest is empty.")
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
		showMessage(update.message, update.ok == true and update.code ~= "partial")
	end
end)

player.CharacterRemoving:Connect(close)
render()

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
