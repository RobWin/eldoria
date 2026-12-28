--[[
	Eldoria – loot window (slice G4b, see docs/INVENTORY-PROTOCOL.md and docs/UI-DESIGN.md).

	ModuleScript, no ScreenGui and no remote of its own. EldoriaInventoryGrid is the only consumer of the
	InventoryCommand remote: it validates every server message and forwards `loot`, `lootClosed` and the
	latest own-inventory model to this panel, and it passes `send` (the validated, throttled command path).
	Presentation only: the container contents and the own grid come from the server; clicks only send
	intents (lootTake, lootTakeAll, lootClose). Nothing is removed or added locally. A plain click takes
	the whole entry; Shift+click, right-click or the [1] button takes one unit (lootTake with n = 1).
	Mouse drag: pressing an entry and moving past a small threshold shows a ghost; releasing it over the own
	inventory (this window's mirror or the main grid) sends the same lootTake (whole entry, or n = 1 with Shift
	held at release). Only bagId, itemId and count are captured at the press, never the entry index; the
	server takes its CURRENT count. The pointer is polled (GetMouseLocation) only while a drag is pending or
	active; the connection and the ghost are removed on release, close, Escape, bag change and destroy.
	No drag-detector instance (rejected, see docs). Touch stays tap-only.
	The window closes ONLY when the server sends lootClosed; after a close request it shows "Closing..."
	and blocks takes (no take command of any kind is built while closing),
	and Close or Escape again resends the request. The "Take all" enabled state is a hint (own inventory
	holds only starter tools); the server decides.

	Rarity: a rolled weapon in the container shows "?" (its record is not sent for bags). The own inventory asks the grid
	(opts.resolveCondition); this panel neither loads nor subscribes to the weapon condition. No wear bars.

	All decisions come from pure UiLayout functions (lootApply, lootTakeCmd, lootClickCmd, lootShowTakeOne,
	lootCloseCmd, lootView, lootPack, lootTakeAllHint) that are tested in Lune. Studio rendering and
	input (Shift detection, right-click, the [1] button overlap) are UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[LootPanel] ReplicatedStorage.Eldoria not found.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[LootPanel] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local UiLayout = loadShared("UiLayout")
local UiTheme = loadShared("UiTheme")
local Loc = loadShared("Loc")

local palette = UiTheme.palette
local GAP = 3
local PAD = 10
local TITLE_H = 28
local LABEL_H = 20
local BUTTON_H = 26
local INFO_H = 20
local TOUCH_MIN_PX = 48 -- phone: footer buttons at least this tall on screen
local TOUCH_TEXT = 16
local BOX_CELL = 44 -- container entry cell
local BOX_COLS = 6
local BOX_ROWS = 6
local OWN_CELL = 28
local OWN_GAP = 2
local MID_GAP = 16
local DRAG_THRESHOLD = 6 -- px the pointer must move before a press becomes a drag
local GHOST_SIDE = 44

local Panel = {}

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- opts: gui (ScreenGui), kit (UiKit), onToast(message, colorName), send(cmd) -> boolean,
-- skin (UiRaceSkin, optional: the race art).
function Panel.init(opts)
	local gui = opts.gui
	local kit = opts.kit
	local skin = opts.skin
	local send = opts.send or function()
		return false
	end
	-- Optional hooks from EldoriaInventoryGrid (closures: its frame does not exist yet when this panel is made).
	local isOverOwnGrid = opts.isOverOwnInventory -- (x, y) in ScreenGui coordinates -> boolean
	local gridRightEdge = opts.gridRightEdge -- () -> number?, nil while the grid is hidden/absent
	-- (itemId, units held) -> WeaponConditionView.Resolved?, nil while the condition is not loaded
	local resolveCondition = opts.resolveCondition

	local model = UiLayout.lootNewModel()
	local own = { stacks = {}, cols = 10, rows = 6, hasSnapshot = false }
	local connections = {}
	local rootFrame, boxScroll, ownFrame, takeAllBtn, statusLabel
	local entryButtons = {} -- [index in model.items] = button; rebuilt by redrawBox
	local hintLabel
	local ownCells = {} -- { frame, itemId } per stack of the own inventory; rebuilt by redrawOwn
	local builtCols, builtRows = 0, 0
	local panelW = 0
	local panelH = 0
	local baseH = 0 -- panelH without the footer button row (touch layout solves the row height)
	local builtTouch = false
	local builtButtonH = BUTTON_H
	local takeOneMode = false -- touch: a tap on an entry takes one unit while on
	local takeOneBtn = nil
	local drag = nil -- { bagId, itemId, count, sx, sy, active, ghost, conn } while a press is pending/active
	local dragReleasedAt = -math.huge -- os.clock() of the last active-drag release; suppresses only the click right after it
	local CLICK_AFTER_DRAG = 0.2 -- seconds

	local controller = {}

	local function clearChildren(frame)
		for _, child in ipairs(frame:GetChildren()) do
			child:Destroy()
		end
	end

	local function addIcon(parent, itemId, side)
		local box = Instance.new("Frame")
		box.Name = "Icon"
		box.AnchorPoint = Vector2.new(0.5, 0.5)
		box.Position = UDim2.fromScale(0.5, 0.5)
		box.Size = UDim2.fromOffset(side, side)
		box.BackgroundTransparency = 1
		box.BorderSizePixel = 0
		box.Parent = parent
		if not pcall(kit.drawIcon, box, itemId) then
			box:Destroy()
		end
	end

	local function addCount(parent, n)
		local text = UiLayout.formatCount(n)
		if text == "" then
			return
		end
		local count = Instance.new("TextLabel")
		count.Name = "Count"
		count.AnchorPoint = Vector2.new(1, 1)
		count.Position = UDim2.new(1, -3, 1, -1)
		count.Size = UDim2.fromOffset(40, 14)
		count.BackgroundTransparency = 1
		count.Font = Enum.Font.GothamBold
		count.TextSize = 12
		count.TextColor3 = rgb(palette.text)
		count.TextStrokeTransparency = 0.4
		count.TextXAlignment = Enum.TextXAlignment.Right
		count.Text = text
		count.ZIndex = 3
		if skin then
			skin.text(count)
		end
		count.Parent = parent
	end

	-- Rarity border, glow and pips drawn inside the box (its size is already set). rarity as in slot.setItem:
	-- nil = the definition, false = unknown ("?"). May be called again for the same frame.
	local function styleRarity(f, itemId, rarity)
		if rarity == false then
			kit.styleMixedCell(f, "normal", { corner = 5 })
		else
			kit.styleCell(f, rarity or kit.rarityOf(itemId), "normal", { corner = 5 })
		end
		if skin and f.Name == "Entry" then -- the 28 px own grid keeps the plain cell styling
			skin.cell(f, {
				rarity = rarity or kit.rarityOf(itemId),
				mixed = rarity == false,
				width = f.Size.X.Offset,
				height = f.Size.Y.Offset,
			})
		end
	end

	-- Rarity of a held item. The resolver is guarded: an error must not stop redrawOwn before refreshControls.
	local function ownRarity(itemId)
		if resolveCondition then
			local units = 0
			for _, s in ipairs(own.stacks) do
				if s.itemId == itemId then
					units += s.quantity
				end
			end
			local ok, view = pcall(resolveCondition, itemId, units)
			if ok and view then
				return view.rarity or (if view.mixed then false else nil)
			end
		end
		return kit.shownRarity(itemId)
	end

	local function styleBox(f, itemId, rarity)
		f.BackgroundColor3 = if skin then skin.color("cell") else rgb(palette.panel)
		f.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = f
		styleRarity(f, itemId, rarity)
	end

	-- ----- positioning -----

	local baseZ = 1 -- ZIndex of the root frame outside compact mode
	local scaleObj = nil -- UIScale child, only while the view is compact (small screens)
	local curScale = 1

	-- Touch layout only for a touch-preferred device. Evaluated on open/resize (no listener of its own).
	local function touchPreferred()
		return UserInputService.PreferredInput == Enum.PreferredInput.Touch
	end

	local function localeId()
		local players = game:GetService("Players")
		local p = players and players.LocalPlayer
		return p and p.LocaleId or nil
	end

	local function padPreferred()
		local preferred = UserInputService.PreferredInput
		return preferred == Enum.PreferredInput.Gamepad or preferred == Enum.PreferredInput.MicroGamepad
	end

	-- The hint line follows the input; its place and size are the same for all.
	local function refreshHint()
		if not hintLabel then
			return
		end
		local key = if builtTouch then "loot.touchHint" elseif padPreferred() then "loot.padHint" else nil
		hintLabel.Text = key and Loc.format(key, nil, localeId()) or UiLayout.LOOT_TAKE_HINT
	end

	-- Footer button height in design pixels for the current view.
	local function wantedButtonH(touch)
		if not touch then
			return BUTTON_H
		end
		local view = gui.AbsoluteSize
		if not UiLayout.compactView(view.X, view.Y) then
			return TOUCH_MIN_PX
		end
		return UiLayout.touchButtonHeight(view.X, view.Y, panelW, baseH, TOUCH_MIN_PX) or TOUCH_MIN_PX
	end

	local cancelDrag, rebuildForInput -- set below

	-- Desktop: centred, clear of the grid. Compact view (small screens): the whole window is fitted into
	-- the view with a UIScale and centred; the grid is moved away meanwhile, so gridRightEdge is ignored.
	local function applyPosition()
		if not rootFrame then
			return
		end
		local touch = touchPreferred()
		if touch ~= builtTouch or wantedButtonH(touch) ~= builtButtonH then
			rebuildForInput() -- builds a fresh frame and calls applyPosition again with matching state
			return
		end
		refreshHint()
		local view = gui.AbsoluteSize
		if UiLayout.compactView(view.X, view.Y) then
			curScale = UiLayout.fitScale(view.X - 16, view.Y - 16, panelW, panelH)
			if not scaleObj then
				scaleObj = Instance.new("UIScale")
				scaleObj.Parent = rootFrame
			end
			scaleObj.Scale = curScale
			rootFrame.ZIndex = 10
			rootFrame.AnchorPoint = Vector2.new(0, 0)
			rootFrame.Position = UDim2.fromOffset(
				math.max(0, (view.X - panelW * curScale) / 2),
				math.max(0, (view.Y - panelH * curScale) / 2)
			)
			return
		end
		curScale = 1
		if scaleObj then
			scaleObj:Destroy()
			scaleObj = nil
		end
		rootFrame.ZIndex = baseZ
		local right = if gridRightEdge then gridRightEdge() else nil
		local x = UiLayout.lootPanelX(view.X, panelW, right or 0, right ~= nil)
		rootFrame.AnchorPoint = Vector2.new(0, 0.5)
		rootFrame.Position = UDim2.new(0, x, 0.5, 0)
	end

	-- ----- drag and drop (mouse only) -----

	local function pointer()
		local m = UserInputService:GetMouseLocation()
		local inset = GuiService:GetGuiInset()
		return m.X - inset.X, m.Y - inset.Y
	end

	function cancelDrag()
		local d = drag
		drag = nil
		if not d then
			return
		end
		if d.conn then
			d.conn:Disconnect()
		end
		if d.ghost then
			d.ghost:Destroy()
		end
	end

	local function overOwnInventory(x, y)
		if ownFrame then
			local pos, size = ownFrame.AbsolutePosition, ownFrame.AbsoluteSize
			if UiLayout.pointInRect(x, y, { x = pos.X, y = pos.Y, w = size.X, h = size.Y }) then
				return true
			end
		end
		return isOverOwnGrid ~= nil and isOverOwnGrid(x, y) == true
	end

	local function finishDrag()
		local d = drag
		if not d then
			return
		end
		local x, y = pointer()
		cancelDrag()
		if not d.active then
			return -- below the threshold: this was a click, MouseButton1Click handles it
		end
		dragReleasedAt = os.clock()
		local shift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		local cmd = UiLayout.lootDropCmd(model, d.bagId, d.itemId, d.count, overOwnInventory(x, y), shift)
		if cmd then
			send(cmd)
		end
	end

	local function beginDrag(it)
		cancelDrag()
		dragReleasedAt = -math.huge
		if not model.open or model.closing or model.bagId == nil then
			return
		end
		local sx, sy = pointer()
		local d =
			{ bagId = model.bagId, itemId = it.itemId, count = it.count, sx = sx, sy = sy, active = false }
		drag = d
		d.conn = RunService.RenderStepped:Connect(function()
			if drag ~= d then
				return
			end
			local x, y = pointer()
			if not d.active then
				if not UiLayout.dragStarted(d.sx, d.sy, x, y, DRAG_THRESHOLD) then
					return
				end
				d.active = true
				local ghost = Instance.new("Frame")
				ghost.Name = "DragGhost"
				ghost.Active = false
				ghost.ZIndex = 100
				ghost.Size = UDim2.fromOffset(GHOST_SIDE, GHOST_SIDE)
				ghost.BackgroundColor3 = rgb(palette.panel)
				ghost.BackgroundTransparency = 0.35
				ghost.BorderSizePixel = 0
				ghost.Parent = gui
				addIcon(ghost, d.itemId, GHOST_SIDE - 8)
				d.ghost = ghost
			end
			d.ghost.Position = UDim2.fromOffset(x - GHOST_SIDE / 2, y - GHOST_SIDE / 2)
		end)
	end

	-- ----- drawing -----

	local function redrawOwn()
		if not ownFrame then
			return
		end
		clearChildren(ownFrame)
		ownCells = {}
		for cy = 0, own.rows - 1 do
			for cx = 0, own.cols - 1 do
				local cell = Instance.new("Frame")
				cell.Name = "Cell"
				cell.BackgroundColor3 = if skin then skin.color("button") else rgb(palette.backgroundDeep)
				cell.BorderSizePixel = 0
				local r = UiLayout.footprintRect(cx, cy, 1, 1, OWN_CELL, OWN_GAP)
				cell.Position = UDim2.fromOffset(r.x, r.y)
				cell.Size = UDim2.fromOffset(r.w, r.h)
				cell.Parent = ownFrame
			end
		end
		for _, s in ipairs(own.stacks) do
			local f = Instance.new("Frame")
			f.Name = "Stack"
			f.ZIndex = 2
			local r = UiLayout.footprintRect(s.x, s.y, s.w, s.h, OWN_CELL, OWN_GAP)
			f.Position = UDim2.fromOffset(r.x, r.y)
			f.Size = UDim2.fromOffset(r.w, r.h)
			styleBox(f, s.itemId, ownRarity(s.itemId))
			table.insert(ownCells, { frame = f, itemId = s.itemId })
			addIcon(f, s.itemId, math.max(8, math.min(r.w, r.h) - 6))
			addCount(f, s.quantity)
			f.Parent = ownFrame
		end
	end

	-- Index of the entry selected with a gamepad, nil when the selection is elsewhere.
	local function selectedEntry()
		local object = GuiService.SelectedObject
		for index, button in pairs(entryButtons) do
			if button == object then
				return index
			end
		end
		return nil
	end

	local function redrawBox()
		if not boxScroll then
			return
		end
		local selectedIndex = if model.open then selectedEntry() else nil
		clearChildren(boxScroll)
		entryButtons = {}
		local placed, rows = UiLayout.lootPack(model.items, BOX_COLS)
		local blocked = model.closing
		for _, p in ipairs(placed) do
			local it = model.items[p.index]
			local b = Instance.new("TextButton")
			b.Name = "Entry"
			b.Text = ""
			b.AutoButtonColor = not blocked
			local r = UiLayout.footprintRect(p.x, p.y, p.w, p.h, BOX_CELL, GAP)
			b.Position = UDim2.fromOffset(r.x, r.y)
			b.Size = UDim2.fromOffset(r.w, r.h)
			styleBox(b, it.itemId, kit.shownRarity(it.itemId))
			addIcon(b, it.itemId, math.max(8, math.min(r.w, r.h) - 8))
			addCount(b, it.count)
			local index = p.index
			-- Plain click = whole entry; Shift+click or right-click = one unit. Each click sends at
			-- most one command; the throttled send path drops commands beyond its burst silently.
			b.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					beginDrag(it)
				end
			end)
			b.MouseButton1Click:Connect(function()
				if os.clock() - dragReleasedAt < CLICK_AFTER_DRAG then
					dragReleasedAt = -math.huge
					return -- the release of a drag is not also a click
				end
				local shift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
					or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
				local cmd = if takeOneMode
					then UiLayout.lootTakeCmd(model, index, 1)
					else UiLayout.lootClickCmd(model, index, shift)
				if cmd then
					send(cmd) -- the next loot push shows what really happened
				end
			end)
			b.MouseButton2Click:Connect(function()
				local cmd = UiLayout.lootTakeCmd(model, index, 1)
				if cmd then
					send(cmd)
				end
			end)
			b.Parent = boxScroll
			entryButtons[index] = b
			if UiLayout.lootShowTakeOne(it) and not builtTouch then
				-- A separate button ABOVE the entry (higher ZIndex, sibling, not a child): its click is
				-- consumed by this button and never also fires the whole-entry take.
				local one = Instance.new("TextButton")
				one.Name = "TakeOne"
				one.Text = "1"
				one.Selectable = false -- a gamepad takes one with ButtonX
				one.Font = Enum.Font.GothamBold
				one.TextSize = 11
				one.TextColor3 = rgb(palette.accent)
				one.BackgroundColor3 = rgb(palette.panelLight)
				one.BorderSizePixel = 0
				one.AutoButtonColor = not blocked
				one.Position = UDim2.fromOffset(r.x + 2, r.y + 2)
				one.Size = UDim2.fromOffset(16, 16)
				one.ZIndex = 5
				local oc = Instance.new("UICorner")
				oc.CornerRadius = UDim.new(0, 3)
				oc.Parent = one
				one.MouseButton1Click:Connect(function()
					local cmd = UiLayout.lootTakeCmd(model, index, 1)
					if cmd then
						send(cmd)
					end
				end)
				if skin then
					skin.text(one)
					one.BackgroundColor3 = skin.color("button")
				end
				one.Parent = boxScroll
			end
		end
		local canvasH = if rows > 0 then rows * BOX_CELL + (rows - 1) * GAP else 0
		boxScroll.CanvasSize = UDim2.fromOffset(0, canvasH)
		-- The entries are built anew: the selection stays at its place; a taken last entry gives it to the one before.
		-- Without entries EldoriaInput selects the first button of the window.
		local again = selectedIndex and entryButtons[math.min(selectedIndex, #model.items)]
		if again then
			GuiService.SelectedObject = again
		end
	end

	local function refreshControls()
		local view = UiLayout.lootView(model, own.stacks, own.hasSnapshot)
		if takeAllBtn then
			takeAllBtn.TextTransparency = if view.takeAllEnabled then 0 else 0.55
		end
		if statusLabel then
			statusLabel.Text = view.status
		end
	end

	local function buildFrame()
		if rootFrame then
			rootFrame:Destroy()
		end
		scaleObj = nil -- went with the old frame
		cancelDrag()
		takeOneMode = false
		takeOneBtn = nil
		local touch = touchPreferred()
		local boxW = BOX_COLS * BOX_CELL + (BOX_COLS - 1) * GAP
		local boxH = BOX_ROWS * BOX_CELL + (BOX_ROWS - 1) * GAP
		local ownW = own.cols * OWN_CELL + (own.cols - 1) * OWN_GAP
		local ownH = own.rows * OWN_CELL + (own.rows - 1) * OWN_GAP
		local bodyY = TITLE_H + PAD + LABEL_H
		local areaH = math.max(boxH, ownH)
		local buttonsY = bodyY + areaH + PAD
		panelW = PAD + boxW + MID_GAP + ownW + PAD
		baseH = buttonsY + 2 * INFO_H + PAD
		panelH = baseH + BUTTON_H
		local buttonH = BUTTON_H
		if touch then
			buttonH = wantedButtonH(true)
			panelH = baseH + buttonH
		end
		builtTouch, builtButtonH = touch, buttonH
		rootFrame = kit.panel({
			parent = gui,
			name = "LootPanel",
			title = "Loot",
			size = UDim2.fromOffset(panelW, panelH),
			position = UDim2.fromScale(0, 0.5),
			anchorPoint = Vector2.new(0, 0.5),
			visible = model.open,
		})
		CollectionService:AddTag(rootFrame, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
		baseZ = rootFrame.ZIndex

		local function label(text, x, w)
			local l = Instance.new("TextLabel")
			l.Name = "Label"
			l.BackgroundTransparency = 1
			l.Position = UDim2.fromOffset(x, TITLE_H + PAD)
			l.Size = UDim2.fromOffset(w, LABEL_H)
			l.Font = Enum.Font.GothamBold
			l.TextSize = 13
			l.TextColor3 = rgb(palette.textDim)
			l.TextXAlignment = Enum.TextXAlignment.Left
			l.Text = text
			if skin then
				skin.text(l, "textDim")
			end
			l.Parent = rootFrame
		end
		label("Container", PAD, boxW)
		label("Your inventory", PAD + boxW + MID_GAP, ownW)

		boxScroll = Instance.new("ScrollingFrame")
		boxScroll.Name = "Container"
		boxScroll.Selectable = false -- its entries are the targets of a gamepad, not the list itself
		boxScroll.BackgroundTransparency = 1
		boxScroll.BorderSizePixel = 0
		boxScroll.Position = UDim2.fromOffset(PAD, bodyY)
		boxScroll.Size = UDim2.fromOffset(boxW, boxH)
		boxScroll.ScrollBarThickness = 6
		boxScroll.CanvasSize = UDim2.fromOffset(0, 0)
		boxScroll.Parent = rootFrame

		ownFrame = Instance.new("Frame")
		ownFrame.Name = "OwnGrid"
		ownFrame.BackgroundTransparency = 1
		ownFrame.Position = UDim2.fromOffset(PAD + boxW + MID_GAP, bodyY)
		ownFrame.Size = UDim2.fromOffset(ownW, ownH)
		ownFrame.Parent = rootFrame

		local function makeButton(text, x, onClick)
			local b = Instance.new("TextButton")
			b.Name = text .. "Button"
			b.Position = UDim2.fromOffset(PAD + x, buttonsY)
			b.Size = UDim2.fromOffset(110, buttonH)
			b.BackgroundColor3 = rgb(palette.panelLight)
			b.BorderSizePixel = 0
			b.Font = Enum.Font.GothamBold
			b.TextSize = if touch then TOUCH_TEXT else 13
			b.TextColor3 = rgb(palette.accent)
			b.Text = text
			b.Parent = rootFrame
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 5)
			c.Parent = b
			if skin then
				b.ZIndex = 3 -- above the window art (its frame image goes one below)
				skin.button(b)
			end
			b.MouseButton1Click:Connect(onClick)
			return b
		end
		takeAllBtn = makeButton("Take all", 0, function()
			controller.takeAll()
		end)
		makeButton("Close [Esc]", 118, function()
			controller.close()
		end)
		if touch then
			takeOneBtn = makeButton("Take one", 236, function()
				takeOneMode = not takeOneMode
				takeOneBtn.TextTransparency = if takeOneMode then 0 else 0.45
			end)
			takeOneBtn.Text = Loc.format("loot.takeOne", nil, localeId()) or "Take one"
			takeOneBtn.TextTransparency = 0.45
		end

		statusLabel = Instance.new("TextLabel")
		statusLabel.Name = "Status"
		statusLabel.BackgroundTransparency = 1
		statusLabel.Position = UDim2.fromOffset(PAD, buttonsY + buttonH)
		statusLabel.Size = UDim2.fromOffset(boxW + MID_GAP + ownW, INFO_H)
		statusLabel.Font = Enum.Font.Gotham
		statusLabel.TextSize = 12
		statusLabel.TextColor3 = rgb(palette.textDim)
		statusLabel.TextXAlignment = Enum.TextXAlignment.Left
		statusLabel.Parent = rootFrame

		local hint = Instance.new("TextLabel")
		hint.Name = "Hint"
		hint.BackgroundTransparency = 1
		hint.Position = UDim2.fromOffset(PAD, buttonsY + buttonH + INFO_H)
		hint.Size = UDim2.fromOffset(boxW + MID_GAP + ownW, INFO_H)
		hint.Font = Enum.Font.Gotham
		hint.TextSize = 12
		hint.TextColor3 = rgb(palette.textDim)
		hint.TextXAlignment = Enum.TextXAlignment.Left
		hint.Parent = rootFrame
		hintLabel = hint
		refreshHint()
		if skin then
			skin.text(statusLabel, "textDim")
			skin.text(hint, "textDim")
			skin.panel(rootFrame, panelW, panelH)
		end

		builtCols, builtRows = own.cols, own.rows
		applyPosition()
	end

	rebuildForInput = function()
		buildFrame()
		if rootFrame then
			rootFrame.Visible = model.open
			redrawBox()
			redrawOwn()
			refreshControls()
		end
	end

	local function redraw()
		if not rootFrame or builtCols ~= own.cols or builtRows ~= own.rows then
			buildFrame()
		end
		rootFrame.Visible = model.open
		applyPosition()
		redrawBox()
		redrawOwn()
		refreshControls()
	end

	-- ----- actions -----

	function controller.takeAll()
		local view = UiLayout.lootView(model, own.stacks, own.hasSnapshot)
		if not view.takeAllEnabled then
			return -- the button is only a hint, but a disabled one sends nothing
		end
		local cmd = UiLayout.lootTakeAllCmd(model)
		if cmd then
			send(cmd)
		end
	end

	-- Gamepad: one unit of the selected entry.
	function controller.takeOneSelected()
		local cmd = UiLayout.lootTakeCmd(model, selectedEntry(), 1)
		if cmd then
			send(cmd)
		end
	end

	function controller.close()
		cancelDrag()
		takeOneMode = false
		if takeOneBtn then
			takeOneBtn.TextTransparency = 0.45
		end
		local cmd = UiLayout.lootCloseCmd(model)
		if cmd then
			send(cmd)
			redraw() -- shows "Closing..." until the server answers with lootClosed
		end
	end

	-- ----- fed by EldoriaInventoryGrid (messages are already validated there) -----

	function controller.onLoot(msg)
		local previousBag = model.bagId
		if UiLayout.lootApply(model, msg) then
			if model.bagId ~= previousBag then
				takeOneMode = false
				if takeOneBtn then
					takeOneBtn.TextTransparency = 0.45
				end
			end
			if drag and drag.bagId ~= model.bagId then
				cancelDrag() -- another bag replaced the window
			end
			redraw()
		end
	end

	function controller.onLootClosed(msg)
		if UiLayout.lootApplyClosed(model, msg) then
			cancelDrag()
			takeOneMode = false
			if takeOneBtn then
				takeOneBtn.TextTransparency = 0.45
			end
			redraw()
		end
	end

	-- invModel: the grid's view model (stacks, cols, rows, hasSnapshot).
	function controller.onOwnModel(invModel)
		own.stacks = invModel.stacks
		own.cols = invModel.cols
		own.rows = invModel.rows
		own.hasSnapshot = invModel.hasSnapshot
		if model.open then
			redraw()
		end
	end

	-- New condition data: restyle the own stacks only; the container entries (and a click or drag on them) stay.
	function controller.refreshOwnRarity()
		if not model.open then
			return -- the next redraw styles them
		end
		for _, cell in ipairs(ownCells) do
			styleRarity(cell.frame, cell.itemId, ownRarity(cell.itemId))
		end
	end

	-- The inventory grid was shown, hidden, rebuilt or moved: keep this window clear of it.
	function controller.onLayoutChanged()
		applyPosition()
	end

	-- Read-only screen rect { x, y, w, h } of the open window, nil while closed. Computed from Position,
	-- AnchorPoint and the fixed size (what applyPosition just set), never from AbsolutePosition, which can
	-- be stale right after a change. The avatar portrait uses it to keep clear of this window.
	function controller.rect()
		if not rootFrame or not model.open then
			return nil
		end
		local pos, anchor = rootFrame.Position, rootFrame.AnchorPoint
		local view = gui.AbsoluteSize
		local w, h = panelW * curScale, panelH * curScale
		return {
			x = pos.X.Scale * view.X + pos.X.Offset - anchor.X * w,
			y = pos.Y.Scale * view.Y + pos.Y.Offset - anchor.Y * h,
			w = w,
			h = h,
		}
	end

	-- True while a loot window is open or closing (reject toasts then use the loot texts).
	function controller.isOpen()
		return model.open
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or not model.open then
				return
			end
			if input.KeyCode == Enum.KeyCode.Escape then
				controller.close()
			end
		end)
	)
	table.insert(
		connections,
		UserInputService.InputEnded:Connect(function(input)
			-- not gated on gameProcessed: the release usually happens over a GUI object
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				finishDrag()
			end
		end)
	)
	table.insert(connections, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyPosition))

	function controller.destroy()
		cancelDrag()
		for _, c in ipairs(connections) do
			c:Disconnect()
		end
		connections = {}
		ownCells = {}
		if rootFrame then
			rootFrame:Destroy()
			rootFrame = nil
		end
	end

	return controller
end

return Panel
