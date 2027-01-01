--[[
	Eldoria – grid inventory panel (slice G4a, see docs/INVENTORY-PROTOCOL.md and INVENTORY-DESIGN.md).

	ModuleScript. EldoriaClient passes its existing "EldoriaUI" gui, the loaded UiKit and an onToast callback;
	the module creates no ScreenGui. Presentation only: the server owns the layout. The client sends
	protocol commands (InventoryProtocol.validateCommand is applied to every command before it is sent)
	through the RemoteEvent `InventoryCommand` and redraws only from server snapshots; nothing is moved
	optimistically. All decisions about WHAT to ask are pure functions in UiLayout (invPlan, invClick,
	invApplySnapshot, invBuildDrop) and are tested in Lune.

	The remote does not exist yet (G3 creates it). It is located with FindFirstChild plus DescendantAdded
	(never an unbounded WaitForChild). Until the first valid snapshot arrives hasSnapshot() is false and
	EldoriaClient keeps showing the old count list.

	Loot (G4b): `loot` and `lootClosed` messages and the own-inventory model are forwarded to
EldoriaLootPanel (loaded here, sharing `send`); this module stays the only OnClientEvent consumer.

Equipment (S4b): the own-inventory model goes to EldoriaEquipmentPanel (its own frame next to this one,
shown with the grid unless the loot window is open). Right-click or double-click an equippable stack to
equip it; the pending equip/unequip mark only picks the reject text (EquipmentView.rejectText).

Use: right-click a usable (Consumable) stack of the own grid, or select it and press the Use button (touch).
This goes through opts.onUse(itemId), not through `send`; the server decides. Not for bag or chest stacks.

Weapons and tools are equipped like armor (right-click, double-click or the first button, "Equip"): exactly the clicked
copy goes into a hand slot. It is drawn with the hotbar, never from the grid.

Weapon condition: each stack shows the rarity and wear of its own record from WeaponConditionClient.getStack (without
stack data from the server: the statement per itemId, see WeaponConditionView). The data arrives on its own remote and
can lag the snapshot by 0.5 s or more; refreshConditions redraws only the decoration. A rolled weapon
(ShieldDefs.isConditioned) without a known record shows the neutral "?" look, also before or without the load.

Controls: Close button or Escape hides the panel. Click a stack to select it, T (or the Rotate button) previews a rotation, click an empty
	cell to move there (green = fits, red = blocked), click a stack of the same item to merge, click the
	selected stack again to deselect (with a rotate preview on: rotate in place), Q (or the Drop button)
	drops the whole selected stack. The key R belongs to the hotbar and is not used.

	Gamepad: one transparent button per cell (below the hit layer, so a pointer never reaches it) takes the selection;
	ButtonA is a click on that cell, and the selection shows the same preview as the mouse. ButtonX and ButtonY come
	from EldoriaInput through padUse and padRotate; they go to an open loot window unless the selection is in the grid.

	Studio rendering and input coordinates are UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[InventoryGrid] ReplicatedStorage.Eldoria not found.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[InventoryGrid] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local Protocol = loadShared("InventoryProtocol")
local UiLayout = loadShared("UiLayout")
local UiTheme = loadShared("UiTheme")
local Loc = loadShared("Loc")

-- Equipment helpers (S4b) are optional: if they fail to load the grid works as before.
local EquipmentView, ItemDefs = nil, nil
do
	local ok, view = pcall(loadShared, "EquipmentView")
	local okData, data = pcall(loadShared, "ItemData")
	if ok and okData then
		EquipmentView, ItemDefs = view, data.Items
	else
		warn("[InventoryGrid] equipment helpers unavailable: " .. tostring(view) .. " / " .. tostring(data))
	end
end

-- Tells the rolled weapons and shields apart. Loaded here, not with the condition modules (Grid.init), so that the first redraw
-- already names no guessed rarity.
local ShieldDefs = nil
do
	local ok, defs = pcall(loadShared, "ShieldDefs")
	if ok then
		ShieldDefs = defs
	else
		warn("[InventoryGrid] weapon definitions unavailable: " .. tostring(defs))
	end
end

local function isRolled(itemId)
	return ShieldDefs ~= nil and ShieldDefs.isConditioned(itemId)
end

local palette = UiTheme.palette
local REMOTE_NAME = "InventoryCommand"
local GAP = 3
local CELL_MIN = 32
local CELL_MAX = 52
local PAD = 10
local TITLE_H = 28
local BUTTON_ROW_H = 30
local INFO_H = 20
local CAP_BAR_W = 130
local CAP_BAR_H = 16
local TOUCH_PAD = 6
local TOUCH_BUTTON_H = 48 -- phone: action buttons this high (finger target)
local TOUCH_TEXT = 16

-- Touch layout only for a touch-preferred device (not for small views). Read on open and on resize; there is
-- no listener, so it can be stale until the next open if the input type changes.
local function touchPreferred(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

-- Which layout the frame needs now: "touch", "pad" (desktop plus one hint row) or "desktop".
local function layoutKind(): string
	local preferred = UserInputService.PreferredInput
	if touchPreferred() then
		return "touch"
	elseif preferred == Enum.PreferredInput.Gamepad or preferred == Enum.PreferredInput.MicroGamepad then
		return "pad"
	end
	return "desktop"
end

local THROTTLE_RATE = 8 -- commands per second the client allows itself (the server allows about 10)
local THROTTLE_BURST = 4
local HOVER_OK = Color3.fromRGB(110, 190, 100)
local HOVER_BAD = Color3.fromRGB(200, 70, 60)
local HOVER_MERGE = Color3.fromRGB(230, 200, 70)

local Grid = {}

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- opts: gui (ScreenGui), kit (UiKit), onToast(message, colorName), onUse(itemId).
-- Returns the controller.
function Grid.init(opts)
	local gui = opts.gui
	local kit = opts.kit
	local onToast = opts.onToast or function() end
	local onUse = opts.onUse or function() end

	local model = UiLayout.invNewModel()
	local bucket = UiLayout.throttleNew(THROTTLE_BURST)
	local remote = nil
	local connections = {}
	local cellSize = CELL_MAX
	local builtCols, builtRows = 0, 0
	local builtKind = "desktop"
	local hoverCx, hoverCy = nil, nil
	local padCell = nil -- { cx, cy } of the cell selected with a gamepad
	local padButtons = {} -- everything a gamepad can select in the grid frame
	local padSelectable = true -- Selectable of padButtons
	local rootFrame, content, gridFrame, hitLayer, hoverFrame, stackLayer, infoLabel, capBar, useBtn, rotateBtn, dropBtn
	local gridBaseZ = 1 -- ZIndex of the grid frame outside compact mode (small screens)
	local savedDisplayOrder = nil -- DisplayOrder of the gui while it is raised for a small screen

	local controller = {}
	local destroyed = false -- set by controller.destroy(); stops a condition load that is still waiting
	local ConditionView, ConditionClient = nil, nil -- optional; nil until loaded (see the end of init)
	local lootPanel = nil -- EldoriaLootPanel controller (G4b); nil when it failed to load
	local equipPanel = nil -- EldoriaEquipmentPanel controller (S4b); nil when it failed to load
	local pending = if EquipmentView then EquipmentView.newPending() else nil -- last sent op, for reject texts
	local clickState = { id = nil, at = 0 } -- double-click tracker (EquipmentView.isDoubleClick)

	-- The remote is connected at the very end of init (see there): queued server events are delivered as soon as
	-- OnClientEvent is connected, so controller.onServerMessage and everything it uses must exist by then.

	-- ----- sending -----

	local function send(cmd)
		if not remote then
			return false
		end
		local clean = Protocol.validateCommand(cmd) -- only protocol-valid commands leave the client
		if not clean then
			return false
		end
		if not UiLayout.throttleTake(bucket, os.clock(), THROTTLE_RATE, THROTTLE_BURST) then
			return false
		end
		remote:FireServer(clean)
		if EquipmentView then
			EquipmentView.pendingMark(pending, clean.op, os.clock()) -- every op: a loot op clears an older mark
		end
		return true
	end

	-- What is certain about `count` held units of itemId (WeaponConditionView.Resolved); nil until the condition is loaded.
	function controller.resolveCondition(itemId, count)
		if not (ConditionView and ConditionClient) then
			return nil
		end
		return ConditionView.resolve(ConditionClient.get(itemId), count, isRolled(itemId))
	end

	-- Optional sibling modules: WaitForChild against ONE shared deadline (not LOAD_TIMEOUT per module); a module
	-- that is still absent at the deadline is skipped with a warning.
	local siblingDeadline = os.clock() + LOAD_TIMEOUT
	local function waitSibling(name)
		local found = script.Parent:FindFirstChild(name)
		if not found then
			found = script.Parent:WaitForChild(name, math.max(0, siblingDeadline - os.clock()))
		end
		if not found then
			warn("[InventoryGrid] optional module " .. name .. " not found; its panel is disabled.")
		end
		return found
	end

	-- Race art (navy and gold), optional: without it the windows keep their code-drawn look.
	local skin = nil -- UiRaceSkin
	local skinModule = waitSibling("UiRaceSkin")
	if skinModule then
		local ok, result = pcall(require, skinModule)
		if ok then
			skin = result
		else
			warn("[InventoryGrid] race art unavailable: " .. tostring(result))
		end
	end

	local pilot = nil
	if opts.pilotRole and EquipmentView and ItemDefs then
		local ok, result = pcall(function()
			local equip = require(waitSibling("EldoriaEquipmentPanel"))
			local avatar = require(waitSibling("EldoriaAvatarPortrait"))
			return require(script.Parent.EldoriaInventoryPilot).new({
				gui = gui,
				kit = kit,
				loc = Loc,
				model = model,
				send = send,
				defs = ItemDefs,
				equipment = EquipmentView,
				core = loadShared("EquipmentCore"),
				state = loadShared("InventoryPilotState"),
				visualResolver = loadShared("EquipmentVisualResolver"),
				capacity = UiLayout.capacitySummary,
				footprintRect = UiLayout.footprintRect,
				formatCount = UiLayout.formatCount,
				role = opts.pilotRole,
				makeEquipment = equip.init,
				makePortrait = avatar.init,
				skin = skin,
			})
		end)
		if ok then
			pilot = result
		else
			warn("[InventoryGrid] pilot unavailable: " .. tostring(result))
		end
	end

	-- The loot window shares this module's single OnClientEvent consumer and send path (G4b).
	local lootModule = waitSibling("EldoriaLootPanel")
	if lootModule then
		local ok, result = pcall(function()
			return require(lootModule).init({
				gui = gui,
				kit = kit,
				skin = skin,
				onToast = onToast,
				send = send,
				resolveCondition = controller.resolveCondition,
				-- closures: rootFrame does not exist yet and is rebuilt when the grid size changes
				isOverOwnInventory = function(x, y)
					if not (rootFrame and rootFrame.Visible) then
						return false
					end
					local pos, size = rootFrame.AbsolutePosition, rootFrame.AbsoluteSize
					return UiLayout.pointInRect(x, y, { x = pos.X, y = pos.Y, w = size.X, h = size.Y })
				end,
				gridRightEdge = function()
					if not (rootFrame and rootFrame.Visible) then
						return nil
					end
					return rootFrame.AbsolutePosition.X + rootFrame.AbsoluteSize.X
				end,
			})
		end)
		if ok then
			lootPanel = result
		else
			warn("[InventoryGrid] loot panel unavailable: " .. tostring(result))
		end
	end

	-- The equipment panel is its own frame next to the grid; it shares `send` (S4b).
	local equipModule = waitSibling("EldoriaEquipmentPanel")
	if equipModule then
		local ok, result = pcall(function()
			return require(equipModule).init({
				gui = gui,
				kit = kit,
				skin = skin,
				onToast = onToast,
				send = send,
			})
		end)
		if ok then
			equipPanel = result
		else
			warn("[InventoryGrid] equipment panel unavailable: " .. tostring(result))
		end
	end

	-- The avatar portrait (client presentation only) is its own small frame; it is optional like the panels.
	local portrait = nil -- EldoriaAvatarPortrait controller; nil when it failed to load
	local portraitModule = waitSibling("EldoriaAvatarPortrait")
	if portraitModule then
		local ok, result = pcall(function()
			return require(portraitModule).init({ gui = gui, kit = kit })
		end)
		if ok then
			portrait = result
		else
			warn("[InventoryGrid] avatar portrait unavailable: " .. tostring(result))
		end
	end

	-- Screen rect of the grid frame from Position, AnchorPoint and the gui size (not AbsolutePosition,
	-- which can be stale right after Position was set); same formula as EldoriaEquipmentPanel.place().
	local function gridScreenRect()
		if not (rootFrame and rootFrame.Visible) then
			return nil
		end
		local view = gui.AbsoluteSize
		local pos, size, anchor = rootFrame.Position, rootFrame.Size, rootFrame.AnchorPoint
		local w = size.X.Scale * view.X + size.X.Offset
		local h = size.Y.Scale * view.Y + size.Y.Offset
		return {
			x = pos.X.Scale * view.X + pos.X.Offset - anchor.X * w,
			y = pos.Y.Scale * view.Y + pos.Y.Offset - anchor.Y * h,
			w = w,
			h = h,
		}
	end

	local function syncPortraitUnsafe()
		if not portrait then
			return
		end
		local gridRect = gridScreenRect()
		local lootRect = if lootPanel then lootPanel.rect() else nil
		local equipRect = if equipPanel then equipPanel.rect() else nil
		local view = gui.AbsoluteSize
		-- Docked iff the character window exists AND is shown (grid visible, loot closed); never into a hidden
		-- panel. Otherwise standalone beside the windows (equipRect is nil while the panel is hidden).
		local host, figureW, figureH = nil, 0, 0
		if equipPanel and equipRect then
			host, figureW, figureH = equipPanel.figureHost()
		end
		if host then
			portrait.setTarget({ host = host, w = figureW, h = figureH })
		elseif UiLayout.compactView(view.X, view.Y) then
			portrait.setActive(false) -- small screens: no standalone portrait, only the docked one
			return
		else
			portrait.setTarget({
				rect = UiLayout.portraitRect(
					view.X,
					view.Y,
					UiLayout.PORTRAIT_ASPECT,
					UiLayout.PORTRAIT_PREF_H,
					UiLayout.PORTRAIT_MIN_H,
					gridRect,
					equipRect,
					lootRect
				),
			})
		end
		portrait.setActive(gridRect ~= nil or lootRect ~= nil)
	end

	-- The portrait is cosmetic: an error in it must never reach the grid or loot handlers.
	local function syncPortrait()
		local ok, err = pcall(syncPortraitUnsafe)
		if not ok then
			warn("[InventoryGrid] avatar portrait sync failed: " .. tostring(err))
		end
	end

	-- The equipment panel follows the grid frame, but yields to an open loot window.
	-- Small screens (UiLayout.compactView): while the loot window is open the grid frame stays Visible (the state
	-- logic reads it) but sits right of the view; the gui is raised above other screens while the grid or loot is
	-- up; the grid is drawn above the sibling buttons. Everything is restored when the view is not compact.
	local rebuildForInput -- set after buildFrame
	local function syncEquip()
		local view = gui.AbsoluteSize
		if rootFrame and builtKind ~= layoutKind() then
			rebuildForInput() -- touch/gamepad/desktop layout changed: the old frame and its buttons are destroyed
		end
		local compact = UiLayout.compactView(view.X, view.Y)
		if rootFrame then
			rootFrame.Position = UDim2.new(0, 16, 0.5, 0) -- the real spot first: place() and the loot window read it
			rootFrame.ZIndex = if compact then 10 else gridBaseZ
		end
		if lootPanel then
			lootPanel.onLayoutChanged() -- the loot window keeps clear of the visible grid
		end
		local gridVisible = rootFrame ~= nil and rootFrame.Visible
		local lootOpen = lootPanel ~= nil and lootPanel.isOpen()
		if equipPanel then
			if rootFrame then
				equipPanel.place(rootFrame) -- re-clamp into the (possibly resized) view; place() is pure maths
			end
			equipPanel.setShown(gridVisible and not lootOpen)
		end
		if rootFrame and compact and lootOpen then
			rootFrame.Position = UDim2.new(0, view.X + 16, 0.5, 0)
		end
		local selectable = not (compact and lootOpen) -- nothing off the screen can be selected
		if selectable ~= padSelectable then
			padSelectable = selectable
			for _, button in ipairs(padButtons) do
				button.Selectable = selectable
			end
		end
		if compact and (gridVisible or lootOpen) then
			if savedDisplayOrder == nil then
				savedDisplayOrder = gui.DisplayOrder
			end
			gui.DisplayOrder = 27
		elseif savedDisplayOrder ~= nil then
			gui.DisplayOrder = savedDisplayOrder
			savedDisplayOrder = nil
		end
		syncPortrait()
	end

	-- ----- drawing -----

	local function clearChildren(frame)
		for _, child in ipairs(frame:GetChildren()) do
			child:Destroy()
		end
	end

	local function setInfo(text)
		if infoLabel then
			infoLabel.Text = text
		end
	end

	local function usable(stack)
		return stack ~= nil and EquipmentView ~= nil and EquipmentView.isUsable(stack.itemId, ItemDefs)
	end

	local function wearable(stack)
		return stack ~= nil and EquipmentView ~= nil and EquipmentView.isEquippable(stack, ItemDefs)
	end

	-- " - Rare, Condition 20/100 (worn)" for a weapon stack with known records, otherwise "". Never throws.
	local function conditionText(stack)
		if not (ConditionView and ConditionClient) then
			return ""
		end
		local ok, text = pcall(function()
			local units = ConditionView.stackCount(model.stacks, stack.itemId)
			local own, perStack = ConditionClient.getStack(stack.instanceId)
			local records = ConditionClient.get(stack.itemId)
			return table.concat(ConditionView.tooltipLines(records, units, perStack, own), ", ")
		end)
		return if ok and text ~= "" then " - " .. text else ""
	end

	local function infoForSelection()
		local sel = UiLayout.invSelected(model)
		if not sel then
			return "Click an item to select it."
		end
		local suffix = if model.pendingRot then " (rotated preview)" else ""
		local hint = if usable(sel)
			then " - right-click or Use"
			elseif wearable(sel) then " - right-click or Equip"
			else ""
		-- The condition comes before the hint: the line is cut at its end.
		return sel.itemId .. " x" .. tostring(sel.quantity) .. suffix .. conditionText(sel) .. hint
	end

	local function placeRect(frame, rect)
		local r = UiLayout.footprintRect(rect.x, rect.y, rect.w, rect.h, cellSize, GAP)
		frame.Position = UDim2.fromOffset(r.x, r.y)
		frame.Size = UDim2.fromOffset(r.w, r.h)
	end

	local function showHover(plan)
		if not plan or not plan.rect or plan.kind == "none" then
			hoverFrame.Visible = false
			return
		end
		placeRect(hoverFrame, plan.rect)
		local c = HOVER_OK
		if plan.kind == "blocked" then
			c = HOVER_BAD
		elseif plan.kind == "merge" then
			c = HOVER_MERGE
		end
		hoverFrame.BackgroundColor3 = c
		hoverFrame.Visible = true
	end

	-- Rarity look per stack: instanceId -> { frame, itemId, baseRarity, rarity, mixed }. Rebuilt on every redraw (frames
	-- are destroyed). rarity and mixed live here because every hover change styles the stack again.
	local stackFrames = {}
	local hoveredStackId = nil

	local function stackState(id)
		if id == model.selectedId then
			return "selected"
		elseif id == hoveredStackId then
			return "hover"
		end
		return "normal"
	end

	local function styleStack(id)
		local entry = stackFrames[id]
		if not entry then
			return
		end
		if entry.mixed then
			kit.styleMixedCell(entry.frame, stackState(id), { corner = 5 })
		else
			kit.styleCell(entry.frame, entry.rarity, stackState(id), { corner = 5 }) -- also clears the mixed cue
		end
		if skin then -- after every restyle: the rings above are adjusted to the art
			skin.cell(entry.frame, {
				rarity = entry.rarity,
				mixed = entry.mixed,
				state = stackState(id),
				width = entry.frame.Size.X.Offset,
				height = entry.frame.Size.Y.Offset,
				zIndex = 1,
			})
		end
	end

	local function setHoveredStack(id)
		if id == hoveredStackId then
			return
		end
		local old = hoveredStackId
		hoveredStackId = id
		if old then
			styleStack(old)
		end
		if id then
			styleStack(id)
		end
	end

	-- What a click on this cell would do, for the mouse and for the gamepad selection.
	local function previewCell(cx, cy)
		hoverCx, hoverCy = cx, cy
		if cx == nil then
			setHoveredStack(nil)
			showHover(nil)
			return
		end
		local under = UiLayout.stackAt(model.stacks, cx, cy)
		setHoveredStack(if under then under.instanceId else nil)
		showHover(UiLayout.invPlan(model, cx, cy))
	end

	-- Rarity override, mixed cue and wear bar for the frames that exist now.
	local function decorateConditionsUnsafe()
		if not (ConditionView and ConditionClient) then
			return
		end
		for id, entry in pairs(stackFrames) do
			local own, perStack = ConditionClient.getStack(id)
			local units = ConditionView.stackCount(model.stacks, entry.itemId)
			local records = ConditionClient.get(entry.itemId)
			local view = ConditionView.resolve(records, units, isRolled(entry.itemId), perStack, own)
			entry.rarity = view.rarity or entry.baseRarity
			entry.mixed = view.mixed
			styleStack(id)
			local wear = view.wear
			kit.wearBar(entry.frame, if wear then wear.fraction else nil, if wear then wear.tier else nil)
		end
	end

	-- Cosmetic: an error in it must never skip the loot and equipment updates that follow a redraw.
	local function decorateConditions()
		local ok, err = pcall(decorateConditionsUnsafe)
		if not ok then
			warn("[InventoryGrid] weapon condition display failed: " .. tostring(err))
		end
	end

	-- New condition data: decorate the existing frames only, so hover and selection stay as they are. The loot window
	-- shows the same stacks in "Your inventory".
	local function refreshConditions()
		if not (model.hasSnapshot and rootFrame and stackLayer) then
			return
		end
		decorateConditions()
		setInfo(infoForSelection())
		if lootPanel then
			lootPanel.refreshOwnRarity()
		end
	end

	local function redrawStacks()
		clearChildren(stackLayer)
		stackFrames = {}
		hoveredStackId = nil
		hoverCx, hoverCy = nil, nil -- stacks changed under the cursor; recompute on the next move
		for _, s in ipairs(model.stacks) do
			local f = Instance.new("Frame")
			f.Name = "Stack"
			f.BackgroundColor3 = rgb(palette.panel)
			f.BorderSizePixel = 0
			placeRect(f, { x = s.x, y = s.y, w = s.w, h = s.h })
			f.Parent = stackLayer
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 5)
			corner.Parent = f
			local rarity = kit.rarityOf(s.itemId)
			stackFrames[s.instanceId] = {
				frame = f,
				itemId = s.itemId,
				baseRarity = rarity,
				rarity = rarity,
				mixed = isRolled(s.itemId), -- until decorateConditions knows better
			}
			styleStack(s.instanceId)

			-- A square icon area centred in the footprint; drawIcon needs a square container.
			local side = math.min(s.w, s.h) * cellSize + (math.min(s.w, s.h) - 1) * GAP - 8
			local iconBox = Instance.new("Frame")
			iconBox.Name = "Icon"
			iconBox.AnchorPoint = Vector2.new(0.5, 0.5)
			iconBox.Position = UDim2.fromScale(0.5, 0.5)
			iconBox.Size = UDim2.fromOffset(side, side)
			iconBox.BackgroundTransparency = 1
			iconBox.BorderSizePixel = 0
			iconBox.Parent = f
			local ok = pcall(kit.drawIcon, iconBox, s.itemId)
			if not ok then
				iconBox:Destroy()
			end

			local text = UiLayout.formatCount(s.quantity)
			if text ~= "" then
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
				count.Parent = f
			end
		end
		showHover(nil)
		setInfo(infoForSelection())
		if equipPanel then
			equipPanel.onSelection()
		end
		if capBar then
			local cap = UiLayout.capacitySummary(model.stacks, model.cols, model.rows)
			capBar.setColor(UiTheme.capacityColor(cap.level))
			capBar.setFraction(cap.fraction, cap.text)
		end
		if rotateBtn then
			rotateBtn.TextTransparency = if UiLayout.invSelected(model) then 0 else 0.55
			dropBtn.TextTransparency = rotateBtn.TextTransparency
			local sel = UiLayout.invSelected(model)
			local equips = wearable(sel)
			useBtn.Text = if equips then "Equip" else "Use"
			useBtn.TextTransparency = if usable(sel) or equips then 0 else 0.55
		end
		if padCell then
			previewCell(padCell.cx, padCell.cy) -- no pointer moves to bring the preview back
		end
		decorateConditions()
	end

	-- (Re)builds the panel frame and the empty cells when the grid size from the snapshot changes.
	local function buildFrame()
		local layout = layoutKind()
		local touch = layout == "touch"
		local pad = if touch then TOUCH_PAD else PAD
		local visible = rootFrame ~= nil and rootFrame.Visible
		stackFrames = {}
		hoveredStackId = nil
		padCell = nil
		padButtons = {}
		if rootFrame then
			rootFrame:Destroy()
		end
		local view = gui.AbsoluteSize
		local availW = math.min(540, view.X - 40)
		local availH = math.max(0, view.Y - 260)
		cellSize = UiLayout.cellSizeFor(availW, availH, model.cols, model.rows, GAP, CELL_MIN, CELL_MAX)
		local gridW = model.cols * cellSize + (model.cols - 1) * GAP
		local gridH = model.rows * cellSize + (model.rows - 1) * GAP

		rootFrame, content = kit.panel({
			parent = gui,
			name = "InventoryGridPanel",
			title = "Inventory",
			size = UDim2.fromOffset(
				gridW + 2 * pad,
				if touch
					then TITLE_H + pad + gridH + pad + TOUCH_BUTTON_H + pad
					else TITLE_H + pad + gridH + pad + BUTTON_ROW_H + INFO_H + (if layout == "pad"
						then INFO_H
						else 0) + pad
			),
			position = UDim2.new(0, 16, 0.5, 0),
			anchorPoint = Vector2.new(0, 0.5),
			visible = visible,
		})
		CollectionService:AddTag(rootFrame, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
		gridBaseZ = rootFrame.ZIndex

		gridFrame = Instance.new("Frame")
		gridFrame.Name = "Grid"
		gridFrame.BackgroundTransparency = 1
		gridFrame.Position = UDim2.fromOffset(pad, pad)
		gridFrame.Size = UDim2.fromOffset(gridW, gridH)
		gridFrame.Parent = content

		for cy = 0, model.rows - 1 do
			for cx = 0, model.cols - 1 do
				local cell = Instance.new("Frame")
				cell.Name = "Cell"
				cell.BackgroundColor3 = rgb(palette.backgroundDeep)
				cell.BorderSizePixel = 0
				placeRect(cell, { x = cx, y = cy, w = 1, h = 1 })
				if skin then
					skin.cell(cell, { empty = true, width = cellSize, height = cellSize })
				end
				cell.Parent = gridFrame
			end
		end

		stackLayer = Instance.new("Frame")
		stackLayer.Name = "Stacks"
		stackLayer.BackgroundTransparency = 1
		stackLayer.Size = UDim2.fromScale(1, 1)
		stackLayer.ZIndex = 2
		stackLayer.Parent = gridFrame

		hoverFrame = Instance.new("Frame")
		hoverFrame.Name = "Hover"
		hoverFrame.BackgroundTransparency = 0.65
		hoverFrame.BorderSizePixel = 0
		hoverFrame.Visible = false
		hoverFrame.ZIndex = 4
		hoverFrame.Parent = gridFrame

		-- One transparent button on top reads every click; the stack frames below are plain Frames.
		hitLayer = Instance.new("TextButton")
		hitLayer.Name = "Hit"
		hitLayer.BackgroundTransparency = 1
		hitLayer.Text = ""
		hitLayer.AutoButtonColor = false
		hitLayer.Size = UDim2.fromScale(1, 1)
		hitLayer.ZIndex = 6
		hitLayer.Selectable = false -- a gamepad selects single cells (below)
		hitLayer.Parent = gridFrame

		local function cellAt(input)
			local origin = hitLayer.AbsolutePosition
			local px = input.Position.X - origin.X
			local py = input.Position.Y - origin.Y
			local cx, cy = UiLayout.cellFromPoint(0, 0, cellSize, GAP, px, py, model.cols, model.rows)
			if cx ~= nil then
				return cx, cy
			end
			-- A gap inside a multi-cell stack still belongs to that stack.
			return UiLayout.stackCellFromGapPoint(model.stacks, cellSize, GAP, px, py)
		end

		hitLayer.InputChanged:Connect(function(input)
			if input.UserInputType.Name ~= "MouseMovement" then
				return
			end
			local cx, cy = cellAt(input)
			if cx == hoverCx and cy == hoverCy then
				return
			end
			previewCell(cx, cy)
		end)
		hitLayer.MouseLeave:Connect(function()
			previewCell(nil, nil)
		end)

		-- A left click, a tap or ButtonA on a cell.
		local function clickCell(cx, cy)
			if EquipmentView then
				-- Double-click an equippable stack: equip it and skip the select/deselect click.
				local stack = UiLayout.stackAt(model.stacks, cx, cy)
				if
					stack
					and EquipmentView.isDoubleClick(clickState, stack.instanceId, os.clock())
					and wearable(stack)
				then
					local cmd = EquipmentView.equipCmd(model, stack, nil)
					if cmd then
						send(cmd)
					end
					return
				end
			end
			local plan = UiLayout.invClick(model, cx, cy)
			if plan.cmd then
				send(plan.cmd) -- the snapshot that follows redraws; selection stays meanwhile
			end
			redrawStacks()
		end

		-- Gamepad targets: one per cell, so the selection moves cell by cell. They hold no state of their own.
		for cy = 0, model.rows - 1 do
			for cx = 0, model.cols - 1 do
				local target = Instance.new("TextButton")
				target.Name = "PadCell"
				target.BackgroundTransparency = 1
				target.Text = ""
				target.AutoButtonColor = false
				target.Selectable = padSelectable
				target.ZIndex = 5 -- below the hit layer, which takes every pointer
				placeRect(target, { x = cx, y = cy, w = 1, h = 1 })
				target.Activated:Connect(function(input)
					if input and string.find(input.UserInputType.Name, "Gamepad", 1, true) then
						clickCell(cx, cy)
					end
				end)
				target.SelectionGained:Connect(function()
					padCell = { cx = cx, cy = cy }
					previewCell(cx, cy)
				end)
				target.SelectionLost:Connect(function()
					if padCell and padCell.cx == cx and padCell.cy == cy then -- the next cell may have it already
						padCell = nil
						previewCell(nil, nil)
					end
				end)
				target.Parent = gridFrame
				table.insert(padButtons, target)
			end
		end

		hitLayer.InputBegan:Connect(function(input)
			local kind = input.UserInputType.Name
			if kind == "MouseButton2" then
				-- Right-click a usable stack: use it. An equippable one: equip it (the server picks the slot).
				-- EldoriaBlock ignores the button while this tagged panel is open, so no shield is raised.
				local cx, cy = cellAt(input)
				if cx ~= nil and EquipmentView then
					local stack = UiLayout.stackAt(model.stacks, cx, cy)
					if usable(stack) then
						onUse(stack.itemId)
					elseif wearable(stack) then
						local cmd = EquipmentView.equipCmd(model, stack, nil)
						if cmd then
							send(cmd)
						end
					end
				end
				return
			end
			if kind ~= "MouseButton1" and kind ~= "Touch" then
				return
			end
			local cx, cy = cellAt(input)
			if cx ~= nil then
				clickCell(cx, cy)
			end
		end)

		-- Buttons row: four equal buttons across the grid width.
		local buttonGap = 8
		local buttonW = (gridW - 3 * buttonGap) // 4
		local function makeButton(text, index, onClick, touchText)
			local b = Instance.new("TextButton")
			b.Name = text .. "Button"
			b.Position = UDim2.fromOffset(pad + index * (buttonW + buttonGap), TITLE_H + pad + gridH + pad)
			b.Size = UDim2.fromOffset(buttonW, if touch then TOUCH_BUTTON_H else BUTTON_ROW_H - 4)
			b.BackgroundColor3 = rgb(palette.panelLight)
			b.BorderSizePixel = 0
			b.Font = Enum.Font.GothamBold
			b.TextSize = if touch then TOUCH_TEXT else 13
			b.TextColor3 = rgb(palette.accent)
			b.Text = if touch and touchText then touchText else text -- the Name keeps the desktop text
			b.Selectable = padSelectable
			table.insert(padButtons, b)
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
		useBtn = makeButton("Use", 0, function()
			controller.use()
		end)
		rotateBtn = makeButton("Rotate [T]", 1, function()
			controller.rotate()
		end, "Rotate")
		dropBtn = makeButton("Drop [Q]", 2, function()
			controller.drop()
		end, "Drop")
		makeButton("Close [Esc]", 3, function()
			controller.setVisible(false)
		end, "Close")

		infoLabel = Instance.new("TextLabel")
		infoLabel.Name = "Info"
		infoLabel.BackgroundTransparency = 1
		infoLabel.Position = UDim2.fromOffset(pad, TITLE_H + pad + gridH + pad + BUTTON_ROW_H)
		infoLabel.Size = UDim2.fromOffset(gridW - CAP_BAR_W - 8, INFO_H) -- hint left, capacity bar right
		infoLabel.Font = Enum.Font.Gotham
		infoLabel.TextSize = 12
		infoLabel.TextColor3 = rgb(palette.textDim)
		infoLabel.TextXAlignment = Enum.TextXAlignment.Left
		infoLabel.TextWrapped = false -- one line; a long hint ends in "..." before the capacity bar
		infoLabel.TextTruncate = Enum.TextTruncate.AtEnd
		if skin then
			skin.text(infoLabel, "textDim")
		end
		infoLabel.Visible = not touch -- phone: the title row holds title and capacity bar, no selection hint
		infoLabel.Parent = rootFrame

		if layout == "pad" then
			local hint = Instance.new("TextLabel")
			hint.Name = "PadHint"
			hint.BackgroundTransparency = 1
			hint.Position = UDim2.fromOffset(pad, TITLE_H + pad + gridH + pad + BUTTON_ROW_H + INFO_H)
			hint.Size = UDim2.fromOffset(gridW, INFO_H)
			hint.Font = Enum.Font.Gotham
			hint.TextSize = 12
			hint.TextColor3 = rgb(palette.textDim)
			hint.TextXAlignment = Enum.TextXAlignment.Left
			local player = Players.LocalPlayer
			hint.Text = Loc.format("grid.padHint", nil, player and player.LocaleId) or ""
			if skin then
				skin.text(hint, "textDim")
			end
			hint.Parent = rootFrame
		end

		-- Capacity bar (used / total cells) in the same info row, right-aligned; redrawStacks updates it.
		capBar = kit.bar({
			parent = rootFrame,
			name = "CapacityBar",
			size = UDim2.fromOffset(CAP_BAR_W, CAP_BAR_H),
			position = if touch
				then UDim2.fromOffset(pad + gridW, (TITLE_H - CAP_BAR_H) // 2)
				else UDim2.fromOffset(
					pad + gridW,
					TITLE_H + pad + gridH + pad + BUTTON_ROW_H + (INFO_H - CAP_BAR_H) // 2
				),
			anchorPoint = Vector2.new(1, 0),
			color = UiTheme.capacityColor("normal"),
			textSize = 11,
			valueScale = 1,
		})

		if skin then
			local size = rootFrame.Size
			skin.panel(rootFrame, size.X.Offset, size.Y.Offset)
		end

		builtCols, builtRows = model.cols, model.rows
		builtKind = layout
	end

	rebuildForInput = function()
		buildFrame()
		redrawStacks()
	end

	-- ----- actions (the keys and buttons call these) -----

	function controller.rotate()
		if UiLayout.invToggleRotate(model) then
			redrawStacks()
		end
	end

	function controller.use()
		local sel = UiLayout.invSelected(model)
		if usable(sel) then
			onUse(sel.itemId)
		elseif wearable(sel) then
			local cmd = EquipmentView.equipCmd(model, sel, nil)
			if cmd then
				send(cmd)
			end
		end
	end

	function controller.drop()
		local cmd = UiLayout.invBuildDrop(model)
		if cmd then
			send(cmd)
		end
	end

	-- ButtonX and ButtonY belong to the open loot window, unless the selection is in the grid beside it.
	local function padOnLoot()
		if not (lootPanel and lootPanel.isOpen()) then
			return false
		end
		local object = GuiService.SelectedObject
		return not (object and rootFrame and object:IsDescendantOf(rootFrame))
	end

	-- ButtonX: use or equip the selected stack; in the loot window take one of the selected entry.
	function controller.padUse()
		if pilot and pilot.isVisible() then
			return
		end
		if padOnLoot() then
			lootPanel.takeOneSelected()
		else
			controller.use()
		end
	end

	-- ButtonY: rotate the selected stack; in the loot window take all.
	function controller.padRotate()
		if pilot and pilot.isVisible() then
			return
		end
		if padOnLoot() then
			lootPanel.takeAll()
		else
			controller.rotate()
		end
	end

	-- The loot window closes when the server answers.
	function controller.closeLoot()
		if lootPanel then
			lootPanel.close()
		end
	end

	-- ----- server messages: validated, malformed ones ignored -----

	function controller.onServerMessage(raw)
		local msg = Protocol.validateServerMessage(raw)
		if not msg then
			return
		end
		if msg.t == "snapshot" then
			if not UiLayout.invApplySnapshot(model, msg) then
				return
			end
			if EquipmentView then
				EquipmentView.pendingClear(pending) -- an answer arrived; the snapshot is the truth
			end
			if builtCols ~= model.cols or builtRows ~= model.rows or not rootFrame then
				buildFrame()
				if equipPanel then
					equipPanel.place(rootFrame)
				end
			end
			redrawStacks()
			if pilot then
				pilot.onSnapshot()
			end
			if lootPanel then
				lootPanel.onOwnModel(model)
			end
			if equipPanel then
				equipPanel.onOwnModel(model)
			end
			syncEquip()
			if controller.onFirstSnapshot then
				local cb = controller.onFirstSnapshot
				controller.onFirstSnapshot = nil
				cb()
			end
		elseif msg.t == "reject" then
			if pilot then
				pilot.onReject(msg)
			end
			if msg.code == "stale" then
				return -- a fresh snapshot follows
			end
			local text = nil
			if EquipmentView then
				text = EquipmentView.rejectText(msg.code, pending, os.clock(), {
					lootOpen = lootPanel ~= nil and lootPanel.isOpen(),
					lootText = UiLayout.lootRejectText,
					genericText = UiLayout.rejectText,
				})
			else
				if lootPanel and lootPanel.isOpen() then
					text = UiLayout.lootRejectText(msg.code)
				end
				text = text or UiLayout.rejectText(msg.code)
			end
			if text then
				onToast(text, "red")
			end
		elseif msg.t == "loot" then
			if pilot then
				pilot.setVisible(false)
			end
			if lootPanel then
				lootPanel.onLoot(msg)
			end
			syncEquip()
		elseif msg.t == "lootClosed" then
			if lootPanel then
				lootPanel.onLootClosed(msg)
			end
			syncEquip()
		end
	end

	function controller.hasSnapshot()
		return model.hasSnapshot and rootFrame ~= nil
	end

	function controller.isVisible()
		if pilot and pilot.isVisible() then
			return true
		end
		return rootFrame ~= nil and rootFrame.Visible
	end

	function controller.setVisible(v)
		if pilot then
			if not v or not (lootPanel and lootPanel.isOpen()) then
				pilot.setVisible(v)
				v = false
			end
		end
		if rootFrame then
			rootFrame.Visible = v
		end
		syncEquip()
	end

	function controller.toggle()
		controller.setVisible(not controller.isVisible())
	end

	table.insert(connections, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncEquip))

	-- Weapon condition: optional, in its own thread because WaitForChild and require may yield.
	task.spawn(function()
		local ok, err = pcall(function()
			local view = loadShared("WeaponConditionView")
			local clientModule = script.Parent:WaitForChild("WeaponConditionClient", LOAD_TIMEOUT)
			if not clientModule then
				error("WeaponConditionClient not found within " .. LOAD_TIMEOUT .. "s")
			end
			local client = require(clientModule)
			if destroyed then
				return -- checked after the last yield: a late load must not leave a listener behind
			end
			ConditionView, ConditionClient = view, client
			-- Same shape as an RBXScriptConnection, so destroy() treats it like the others.
			table.insert(connections, { Disconnect = client.onChanged(refreshConditions) })
			refreshConditions()
		end)
		if not ok then
			warn("[InventoryGrid] weapon condition unavailable: " .. tostring(err))
		end
	end)

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or (pilot and pilot.isVisible()) or not controller.isVisible() then
				return
			end
			if input.KeyCode == Enum.KeyCode.T then
				controller.rotate()
			elseif input.KeyCode == Enum.KeyCode.Q then
				controller.drop()
			elseif input.KeyCode == Enum.KeyCode.Escape then
				controller.setVisible(false)
			end
		end)
	)

	-- ----- remote lookup: FindFirstChild now, DescendantAdded later, never a blocking wait -----
	-- Last on purpose: connecting may flush queued events synchronously into controller.onServerMessage.

	local function connectRemote(r)
		if remote or not r:IsA("RemoteEvent") then
			return
		end
		remote = r
		table.insert(
			connections,
			r.OnClientEvent:Connect(function(raw)
				controller.onServerMessage(raw)
			end)
		)
	end

	local existing = ReplicatedStorage:FindFirstChild(REMOTE_NAME, true)
	if existing then
		connectRemote(existing)
	else
		local added
		added = ReplicatedStorage.DescendantAdded:Connect(function(inst)
			if inst.Name == REMOTE_NAME and inst:IsA("RemoteEvent") then
				connectRemote(inst)
				if remote then
					added:Disconnect()
				end
			end
		end)
		table.insert(connections, added)
	end

	function controller.destroy()
		destroyed = true
		if pilot then
			pilot.destroy()
			pilot = nil
		end
		if savedDisplayOrder ~= nil then
			gui.DisplayOrder = savedDisplayOrder
			savedDisplayOrder = nil
		end
		for _, c in ipairs(connections) do
			c:Disconnect()
		end
		connections = {}
		if lootPanel then
			lootPanel.destroy()
			lootPanel = nil
		end
		-- The portrait first: it may be docked inside the equipment panel's figure host.
		if portrait then
			portrait.destroy()
			portrait = nil
		end
		if equipPanel then
			equipPanel.destroy()
			equipPanel = nil
		end
		if rootFrame then
			rootFrame:Destroy()
			rootFrame = nil
		end
	end

	return controller
end

return Grid
