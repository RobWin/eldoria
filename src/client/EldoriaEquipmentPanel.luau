--[[
	Eldoria – equipment panel (slice S4b, see docs/INVENTORY-DESIGN.md "Equipment panel" and UI-DESIGN.md).

	ModuleScript, no ScreenGui and no remote of its own. EldoriaInventoryGrid is the only consumer of the
	InventoryCommand remote: it passes `send` (the validated, throttled command path), feeds the latest
	own-inventory model after every applied snapshot (model.equipment is the server's worn list) and shows
	or hides this panel together with the grid. The panel is its OWN frame under the gui (the grid frame is
	destroyed and rebuilt on a size change, so nothing may live inside it) and is placed next to the grid.

	Presentation only: cells, names, the dimmed offhand and the armor line come from the pure
	EquipmentView functions (slotsView, slotClick, armorSummary); a click sends an equip or unequip
	intent and nothing changes locally until the next server snapshot. Click a doll slot with an
	equippable item selected in the grid to equip it there, or click a worn slot to take it off.
	The armor line is an ESTIMATE (base numbers only, wear and rarity are not replicated).

	Held weapon: the same rule as the server (the Tool in the character and its ItemId attribute) drives the
	two-handed hint that dims the offhand cell. The hooks are dropped when the character is removed.

	Studio rendering and input are UNVERIFIED.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[EquipmentPanel] ReplicatedStorage.Eldoria not found.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[EquipmentPanel] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local EquipmentView = loadShared("EquipmentView")
local EquipmentCore = loadShared("EquipmentCore")
local ItemData = loadShared("ItemData")
local UiLayout = loadShared("UiLayout")
local UiTheme = loadShared("UiTheme")

local palette = UiTheme.palette
local CELL = 56
local GAP = 6
local PAD = 10
local TITLE_H = 28
local ARMOR_H = 22
local SIDE_GAP = 12 -- space between the grid frame and this panel
local DOLL_W, DOLL_H = 180, 304 -- 3 x 5 cells of CELL with GAP
local PANEL_W = UiLayout.equipPanelWidth(DOLL_W, PAD) -- the one width used by build() and place()
local PANEL_H = TITLE_H + PAD + DOLL_H + ARMOR_H + PAD

local Panel = {}

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- opts: gui (ScreenGui), kit (UiKit), send(cmd) -> boolean, onToast(message, colorName).
function Panel.init(opts)
	local gui = opts.gui
	local kit = opts.kit
	local send = opts.send or function()
		return false
	end
	local onToast = opts.onToast or function() end

	local core = EquipmentCore.create(nil)
	local connections = {} -- init-time connections (CharacterAdded, CharacterRemoving)
	local charConnections = {} -- per character (ChildAdded, ChildRemoved)
	local ownModel = nil -- the grid's view model (a live table; read at click time)
	local heldItemId = nil
	local shown = false
	local rootFrame, cellLayer, armorLabel

	local controller = {}

	local function clearChildren(frame)
		for _, child in ipairs(frame:GetChildren()) do
			child:Destroy()
		end
	end

	local function equipmentList()
		if ownModel and type(ownModel.equipment) == "table" then
			return ownModel.equipment
		end
		return {}
	end

	-- ----- drawing (event-driven: snapshot, held item change; at most nine cells) -----

	local function redraw()
		if not rootFrame then
			return
		end
		clearChildren(cellLayer)
		local equipment = equipmentList()
		local views = EquipmentView.slotsView(equipment, core, ItemData.Items, heldItemId)
		local cells = EquipmentView.slotLayout(core)
		local byslot = {}
		for _, c in ipairs(cells) do
			byslot[c.slot] = c
		end
		for _, v in ipairs(views) do
			local c = byslot[v.slot]
			if c then
				local x, y = EquipmentView.cellOrigin(c, CELL, GAP)
				local dim = v.disabled ~= nil
				local b = Instance.new("TextButton")
				b.Name = "Slot_" .. v.slot
				b.Position = UDim2.fromOffset(x, y)
				b.Size = UDim2.fromOffset(CELL, CELL)
				b.BackgroundColor3 = rgb(if v.empty then palette.backgroundDeep else palette.panel)
				b.BackgroundTransparency = if dim then 0.5 else 0
				b.BorderSizePixel = 0
				b.AutoButtonColor = not dim
				b.Font = Enum.Font.GothamBold
				b.TextSize = 11
				b.TextWrapped = true
				b.TextXAlignment = Enum.TextXAlignment.Center
				b.TextYAlignment = Enum.TextYAlignment.Center
				b.TextColor3 = rgb(if v.empty then palette.textDim else palette.text)
				b.TextTransparency = if dim then 0.6 else 0
				b.Text = if v.empty then v.label else (v.name or v.itemId or v.label)
				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0, 5)
				corner.Parent = b
				-- Empty cells use 'normal' (white, plain); only the blocked offhand is 'locked' (faint, thin).
				local rarity = if v.empty or v.itemId == nil then "Common" else kit.rarityOf(v.itemId)
				kit.styleCell(b, rarity, if dim then "locked" else "normal", { corner = 5 })
				local slot = v.slot
				b.MouseButton1Click:Connect(function()
					controller.clickSlot(slot)
				end)
				b.Parent = cellLayer
			end
		end
		local summary = EquipmentView.armorSummary(equipment, core, ItemData.Items)
		local pct = math.floor(summary.reduction * 100 + 0.5)
		armorLabel.Text = string.format("Armor %d (-%d%% est.)", math.floor(summary.total + 0.5), pct)
	end

	local function build()
		rootFrame = kit.panel({
			parent = gui,
			name = "EquipmentPanel",
			title = "Equipment",
			size = UDim2.fromOffset(PANEL_W, PANEL_H),
			position = UDim2.fromOffset(16 + 560, 100),
			anchorPoint = Vector2.new(0, 0),
			visible = shown,
		})
		-- kit.panel returns the panel and its content frame; only the panel is used, children sit in it.
		cellLayer = Instance.new("Frame")
		cellLayer.Name = "Doll"
		cellLayer.BackgroundTransparency = 1
		cellLayer.Position = UDim2.fromOffset(PAD, TITLE_H + PAD)
		cellLayer.Size = UDim2.fromOffset(DOLL_W, DOLL_H)
		cellLayer.Parent = rootFrame

		armorLabel = Instance.new("TextLabel")
		armorLabel.Name = "Armor"
		armorLabel.BackgroundTransparency = 1
		armorLabel.Position = UDim2.fromOffset(PAD, TITLE_H + PAD + DOLL_H + 2)
		armorLabel.Size = UDim2.fromOffset(DOLL_W, ARMOR_H)
		armorLabel.Font = Enum.Font.Gotham
		armorLabel.TextSize = 12
		armorLabel.TextColor3 = rgb(palette.textDim)
		armorLabel.TextXAlignment = Enum.TextXAlignment.Left
		armorLabel.Text = ""
		armorLabel.Parent = rootFrame
	end

	build()
	redraw()

	-- ----- held item (same rule as the server: the Tool in the character, its ItemId attribute) -----

	local function heldOf(character)
		local tool = character and character:FindFirstChildOfClass("Tool")
		if not tool then
			return nil
		end
		local id = tool:GetAttribute("ItemId")
		if type(id) == "string" then
			return id
		end
		return nil
	end

	local function unhookCharacter()
		for _, c in ipairs(charConnections) do
			c:Disconnect()
		end
		charConnections = {}
	end

	local function hookCharacter(character)
		unhookCharacter()
		local function recompute()
			heldItemId = heldOf(character)
			redraw()
		end
		table.insert(charConnections, character.ChildAdded:Connect(recompute))
		table.insert(charConnections, character.ChildRemoved:Connect(recompute))
		recompute()
	end

	local player = Players.LocalPlayer
	if player then
		table.insert(connections, player.CharacterAdded:Connect(hookCharacter))
		table.insert(
			connections,
			player.CharacterRemoving:Connect(function()
				unhookCharacter()
				heldItemId = nil
				redraw()
			end)
		)
		if player.Character then
			hookCharacter(player.Character)
		end
	end

	-- ----- actions -----

	-- A click on a doll slot. A slot blocked by a two-handed weapon only shows a toast.
	function controller.clickSlot(slot)
		local views = EquipmentView.slotsView(equipmentList(), core, ItemData.Items, heldItemId)
		for _, v in ipairs(views) do
			if v.slot == slot and v.disabled == "two_handed" then
				onToast("Offhand is blocked by a two-handed weapon", "red")
				return
			end
		end
		if not ownModel then
			return
		end
		local cmd = EquipmentView.slotClick(ownModel, slot, core, ItemData.Items)
		if cmd then
			send(cmd) -- the next snapshot shows what really happened
		end
	end

	-- ----- fed by EldoriaInventoryGrid -----

	-- invModel: the grid's view model (a live table: selection and equipment are read from it).
	function controller.onOwnModel(invModel)
		ownModel = invModel
		redraw()
	end

	function controller.setShown(v)
		shown = v == true
		if rootFrame then
			rootFrame.Visible = shown
		end
	end

	-- Puts the panel right of the grid frame, top-aligned, clamped into the gui.
	function controller.place(gridRoot)
		if not rootFrame or not gridRoot then
			return
		end
		local view = gui.AbsoluteSize
		local pos, size = gridRoot.Position, gridRoot.Size
		local top = pos.Y.Scale * view.Y + pos.Y.Offset - gridRoot.AnchorPoint.Y * size.Y.Offset
		local left = pos.X.Scale * view.X + pos.X.Offset - gridRoot.AnchorPoint.X * size.X.Offset
		local x = left + size.X.Offset + SIDE_GAP
		x = math.max(0, math.min(x, view.X - PANEL_W))
		local y = math.max(0, math.min(top, view.Y - PANEL_H))
		rootFrame.Position = UDim2.fromOffset(x, y)
	end

	-- Read-only screen rect { x, y, w, h } while shown, else nil. Built from Position (set in pixels by
	-- place()) and the fixed size, never from AbsolutePosition, which can be stale right after a change.
	function controller.rect()
		if not rootFrame or not shown then
			return nil
		end
		local pos = rootFrame.Position
		return { x = pos.X.Offset, y = pos.Y.Offset, w = PANEL_W, h = PANEL_H }
	end

	function controller.destroy()
		for _, c in ipairs(connections) do
			c:Disconnect()
		end
		connections = {}
		unhookCharacter()
		if rootFrame then
			rootFrame:Destroy()
			rootFrame = nil
		end
	end

	return controller
end

return Panel
