--[[
	Eldoria – equipment panel (slice S4b, see docs/INVENTORY-DESIGN.md "Equipment panel" and UI-DESIGN.md).

	ModuleScript, no ScreenGui and no remote of its own. EldoriaInventoryGrid is the only consumer of the
	InventoryCommand remote: it passes `send` (the validated, throttled command path), feeds the latest
	own-inventory model after every applied snapshot (model.equipment is the server's worn list) and shows
	or hides this panel together with the grid. The panel is its OWN frame under the gui (the grid frame is
	destroyed and rebuilt on a size change, so nothing may live inside it) and is placed next to the grid.

	Character window (slice 3a): an empty figure backdrop in the middle (gradient plus vignette frames) with a
	transparent host frame on top of them for the avatar preview (slice 3b; the grid docks the preview into
	figureHost() while this panel is shown) with the equipment cells in a left and a
	right column. EquipmentView owns which slot sits in which column and row; UiLayout.characterWindowLayout
	turns that into pixels and the panel size (one layout for build, redraw, place and rect).

	Presentation only: cells, names and the dimmed offhand come from the pure EquipmentView functions
	(slotsView, slotClick), the values in the footer from CharacterStats; a click sends an equip or unequip
	intent and nothing changes locally until the next server snapshot. Click a slot with an
	equippable item selected in the grid to equip it there, or click a worn slot to take it off.
	Footer: attack, defense, health, stamina and speed. An armor piece or weapon selected in the grid shows
	what it would change (green / red). Weapon damage arrives with WeaponConditionClient, and so do the rarity and wear
	of the worn weapons and shield (by instance id); without its record the cell shows the neutral "?".

	Slot kinds: the weapon cells and the tool cell carry their kind (SlotKinds): a colour bar, a small icon drawn from Frames
	(no font glyph) and the colour, also while empty. Selecting a weapon or tool in the grid lights the cells it can be
	worn in (only these panel cells: tapping there equips); armor and consumables light nothing.

	Held weapon: the same rule as the server (the Tool in the character and its ItemId attribute) drives the
	two-handed hint that dims the offhand cell. The hooks are dropped when the character is removed.

	Studio rendering and input are UNVERIFIED.
]]

local GuiService = game:GetService("GuiService")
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
local EquipmentVisualResolver = loadShared("EquipmentVisualResolver")
local EquipmentCore = loadShared("EquipmentCore")
local ItemData = loadShared("ItemData")
local Loc = loadShared("Loc")
local UiLayout = loadShared("UiLayout")
local UiTheme = loadShared("UiTheme")
local CharacterStats = loadShared("CharacterStats")
local Adapter = loadShared("SurvivorCoreAdapter")
local RaceData = loadShared("RaceData")
local ShieldDefs = loadShared("ShieldDefs")
local ConditionView = loadShared("WeaponConditionView")
local SlotKinds = loadShared("SlotKinds")
local CollectionService = game:GetService("CollectionService")

local palette = UiTheme.palette
local HOST_Z = 2 -- above the gradient and the vignette edges, below the cells (a later sibling)
local CELL = 56
local GAP = 6
local PAD = 10
local TITLE_H = 28
local ARMOR_H = 80 -- footer: five value lines
local RAIL_W = 54 -- 48 px interactive slot plus scroll gutter
local HOST_STATS_H = 76
local SIDE_GAP = 12 -- space between the grid frame and this panel
local FIGURE_W, FIGURE_H = 190, 300 -- central figure area (an empty backdrop in slice 3a)
local FIGURE_GAP = 8 -- space between a cell column and the figure
local VIGNETTE = 36 -- depth in px of the dark edge fade inside the figure area
local VIGNETTE_ALPHA = 0.35 -- edge opacity at the very border (0 = opaque, 1 = invisible)

local Panel = {}

local SLOT_DE = {
	head = "Kopf",
	neck = "Hals",
	chest = "Brust",
	hands = "Hände",
	legs = "Beine",
	feet = "Füße",
	offhand = "Nebenhand",
	ring1 = "Ring 1",
	ring2 = "Ring 2",
	weapon1 = "Waffe 1",
	weapon2 = "Waffe 2",
	tool = "Werkzeug",
}

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- opts: gui (ScreenGui), kit (UiKit), send(cmd) -> boolean, onToast(message, colorName),
-- skin (UiRaceSkin, optional: the race art; it draws every image, this panel creates none).
function Panel.init(opts)
	local gui = opts.gui
	local kit = opts.kit
	local send = opts.send or function()
		return false
	end
	local onToast = opts.onToast or function() end
	local skin = opts.skin
	local hosted = opts.host ~= nil
	local de = hosted and Loc.language(opts.locale) == "de"
	local function language(en, german)
		return if de then german else en
	end

	-- The kit colour of the race art, else the theme colour.
	local function tone(kitName, fallback)
		return if skin then skin.color(kitName) else rgb(fallback)
	end

	local core = EquipmentCore.create(nil)
	-- The ONE layout used by build(), redraw(), place() and rect(): EquipmentView decides which slot sits in
	-- which column and row, UiLayout turns that into pixels around the figure area (no slot name here).
	local layout = UiLayout.characterWindowLayout(
		EquipmentView.slotLayout(core),
		FIGURE_W,
		FIGURE_H,
		CELL,
		GAP,
		PAD,
		{ headerH = TITLE_H, footerH = ARMOR_H, figureGap = FIGURE_GAP }
	)
	local cellRects = {}
	for _, r in ipairs(layout.cells) do
		cellRects[r.slot] = r
	end
	local connections = {} -- init-time connections (CharacterAdded, CharacterRemoving)
	local charConnections = {} -- per character (ChildAdded, ChildRemoved)
	local ownModel = nil -- the grid's view model (a live table; read at click time)
	local heldItemId, heldInstanceId, heldSlot = nil, nil, nil
	local shown = false
	local rootFrame, cellLayer, statsLabel, figureHostFrame, figureBackdrop
	local rails = {}
	local figureWidth, figureHeight = FIGURE_W, FIGURE_H
	local scaleObj = nil -- UIScale child, only while the view is compact (small screens)
	local curScale = 1
	local baseZ = 1 -- ZIndex of the root frame outside compact mode
	local currentCharacter = nil

	local conditionClient = nil -- WeaponConditionClient; without it attack uses the plain definition
	local conditionModule = script.Parent:FindFirstChild("WeaponConditionClient")
		or script.Parent:WaitForChild("WeaponConditionClient", LOAD_TIMEOUT)
	if conditionModule then
		local ok, result = pcall(require, conditionModule)
		if ok then
			conditionClient = result
		else
			warn("[EquipmentPanel] weapon condition unavailable: " .. tostring(result))
		end
	else
		warn("[EquipmentPanel] WeaponConditionClient not found; attack uses the plain definition.")
	end

	local HudIcons = nil -- optional: without it the kind marking has the bar and the highlight, no icon
	local iconModule = script.Parent:FindFirstChild("HudIcons")
	if iconModule then
		local ok, result = pcall(require, iconModule)
		if ok then
			HudIcons = result
		end
	end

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

	-- ----- values -----

	local function currentHeld()
		if
			not hosted
			or EquipmentVisualResolver.matchesHand(equipmentList(), heldSlot, heldInstanceId, heldItemId)
		then
			return heldItemId, heldInstanceId
		end
		return nil, nil
	end

	local function statsContext()
		local humanoid = currentCharacter and currentCharacter:FindFirstChildOfClass("Humanoid")
		local raceId = currentCharacter and currentCharacter:GetAttribute("RaceId")
		local race = if type(raceId) == "string" then RaceData.Get(raceId) else nil
		local displayedItem, displayedInstance = currentHeld()
		return {
			core = core,
			adapter = Adapter,
			defs = ItemData.Items,
			equipment = equipmentList(),
			heldItemId = displayedItem,
			heldInstanceId = displayedInstance,
			requiresCondition = if hosted then ShieldDefs.isConditioned else nil,
			condition = conditionClient and function(instanceId)
				return (conditionClient.getStack(instanceId))
			end,
			damageMult = currentCharacter and currentCharacter:GetAttribute("DamageMult"),
			maxHealth = humanoid and humanoid.MaxHealth,
			walkSpeedMult = if race then race.WalkSpeedMult elseif hosted and not humanoid then nil else 1,
		}
	end

	-- Hosted view owns only selection. The accepted snapshot is still the grid's live table.
	local function selectedId()
		if hosted and opts.selection then
			return opts.selection()
		end
		return ownModel and ownModel.selectedId, nil
	end

	local function selectedStack()
		local id, slot = selectedId()
		if ownModel and id then
			for _, stack in ipairs(ownModel.stacks) do
				if
					stack.instanceId == id
					and (not hosted or EquipmentView.isEquippable(stack, ItemData.Items))
				then
					return stack.itemId, id, slot
				end
			end
		end
		return nil, nil, nil
	end

	-- Panel slots (with a kind) the item selected in the grid can be worn in; the same test as the slot click.
	local function fittingSlots()
		local set = {}
		local id = selectedId()
		if not ownModel or not id or type(ownModel.stacks) ~= "table" then
			return set
		end
		for _, stack in ipairs(ownModel.stacks) do
			if stack.instanceId == id then
				if EquipmentView.isEquippable(stack, ItemData.Items) then
					for _, slot in ipairs(SlotKinds.panelSlotsFor(ItemData.Items[stack.itemId], core)) do
						set[slot] = true
					end
				end
				break
			end
		end
		return set
	end

	-- Kind marking of one cell: bottom colour bar, small icon, and the highlight when the selected item fits.
	local function markKind(b, slot, empty, fits)
		local kind = SlotKinds.ofEquipSlot(slot)
		local def = SlotKinds.get(kind)
		if not def then
			return
		end
		local color = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
		local bar = Instance.new("Frame")
		bar.Name = "KindBar"
		bar.AnchorPoint = Vector2.new(0.5, 1)
		bar.Position = UDim2.new(0.5, 0, 1, -3)
		bar.Size = UDim2.new(1, -12, 0, 3)
		bar.BackgroundColor3 = color
		bar.BorderSizePixel = 0
		bar.ZIndex = 3
		bar.Parent = b
		if HudIcons then
			local holder = Instance.new("Frame")
			holder.Name = "KindIconHolder"
			holder.AnchorPoint = Vector2.new(1, 0)
			holder.Position = UDim2.new(1, -3, 0, 3)
			holder.Size = UDim2.fromOffset(18, 18)
			holder.BackgroundTransparency = 1
			holder.ZIndex = 3
			holder.Parent = b
			local drawn = HudIcons.fromParts(holder, nil, def.parts, def.color)
			if not empty then
				HudIcons.setTransparency(drawn, 0.45) -- the parts only, never the container
			end
		end
		if fits then
			local glow = Instance.new("Frame")
			glow.Name = "Fits"
			glow.Size = UDim2.fromScale(1, 1)
			glow.BackgroundColor3 = color
			glow.BackgroundTransparency = 0.8
			glow.BorderSizePixel = 0
			glow.Active = false
			glow.ZIndex = 4
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 5)
			corner.Parent = glow
			glow.Parent = b
			-- A 2 px frame border of the kind colour (four edge frames; the cell rings belong to kit.styleCell).
			local edges = {
				{ UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, 2) },
				{ UDim2.new(0, 0, 1, -2), UDim2.new(1, 0, 0, 2) },
				{ UDim2.fromOffset(0, 0), UDim2.new(0, 2, 1, 0) },
				{ UDim2.new(1, -2, 0, 0), UDim2.new(0, 2, 1, 0) },
			}
			for _, e in ipairs(edges) do
				local edge = Instance.new("Frame")
				edge.Name = "FitsEdge"
				edge.Position = e[1]
				edge.Size = e[2]
				edge.BackgroundColor3 = color
				edge.BorderSizePixel = 0
				edge.Active = false
				edge.ZIndex = 4
				edge.Parent = b
			end
		end
	end

	local function number(value)
		if not value then
			return "-"
		end
		return tostring(math.floor(value * 10 + 0.5) / 10)
	end

	local function change(delta)
		if not delta or delta == 0 then
			return ""
		end
		local color = (if delta > 0 then tone("good", palette.success) else tone("bad", palette.danger)):ToHex()
		return string.format(
			' <font color="#%s">%s%s</font>',
			color,
			if delta > 0 then "+" else "",
			number(delta)
		)
	end

	local function statsText()
		local ctx = statsContext()
		local stats = CharacterStats.compute(ctx)
		local delta = CharacterStats.compare(ctx, selectedStack()) or {}
		return table.concat({
			language("Attack ", "Angriff ") .. number(stats.attack) .. change(delta.attack),
			string.format(
				language("Defense %s (-%d%%)", "Abwehr %s (-%d%%)"),
				number(stats.defense),
				math.floor(stats.reduction * 100 + 0.5)
			) .. change(delta.defense),
			language("Health ", "Leben ") .. number(stats.health),
			language("Stamina ", "Ausdauer ") .. number(stats.stamina),
			language("Speed ", "Tempo ") .. number(stats.speed),
		}, "\n")
	end

	-- ----- drawing (event-driven: snapshot, held item change; at most twelve cells) -----

	local function redraw()
		if not rootFrame or (opts.frozen and opts.frozen()) then
			return
		end
		-- The cells are built anew: a gamepad selection on one goes to the new cell of the same slot.
		local object = GuiService.SelectedObject
		local selectedParent = object and object.Parent
		local selectedName = if shown
				and object
				and (selectedParent == cellLayer or selectedParent == rails[1] or selectedParent == rails[2])
			then object.Name
			else nil
		if hosted then
			for _, rail in ipairs(rails) do
				clearChildren(rail)
			end
		else
			clearChildren(cellLayer)
		end
		local equipment = equipmentList()
		local views = EquipmentView.slotsView(equipment, core, ItemData.Items, currentHeld())
		local fits = fittingSlots()
		for _, v in ipairs(views) do
			local c = cellRects[v.slot]
			if c then
				local dim = v.disabled ~= nil
				local b = Instance.new("TextButton")
				b.Name = "Slot_" .. v.slot
				b.Position = if hosted
					then UDim2.fromOffset(0, (c.row - 1) * RAIL_W)
					else UDim2.fromOffset(c.x, c.y)
				b.Size = if hosted then UDim2.fromOffset(48, 48) else UDim2.fromOffset(c.w, c.h)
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
				-- Empty cells keep their slot label as text; an item is drawn like in the inventory grid (icon plus a
				-- small name label), so the button text stays empty.
				local slotLabel = (de and SLOT_DE[v.slot]) or v.label
				b.Text = if dim and hosted
					then language("Blocked", "Gesperrt")
					elseif v.empty or v.itemId == nil then slotLabel
					else ""
				b.ZIndex = 1
				if skin then
					skin.text(b, if v.empty then "textDim" else "text")
				end
				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0, 5)
				corner.Parent = b
				-- Empty cells use 'normal' (white, plain); only the blocked offhand is 'locked' (faint, thin).
				local cellState = if dim then "locked" else "normal"
				local art = {
					behind = true, -- the art sits behind the button, so the slot label stays readable
					state = cellState,
					empty = v.empty or v.itemId == nil,
					dim = dim,
					width = b.Size.X.Offset,
					height = b.Size.Y.Offset,
				}
				if v.empty or v.itemId == nil then
					kit.styleCell(b, "Common", cellState, { corner = 5 })
				else
					local own, perStack = nil, false
					if conditionClient then
						own, perStack = conditionClient.getStack(v.instanceId)
					end
					local view =
						ConditionView.resolve({}, 1, ShieldDefs.isConditioned(v.itemId), perStack, own)
					art.mixed = view.mixed
					art.rarity = view.rarity or kit.rarityOf(v.itemId)
					if view.mixed then
						kit.styleMixedCell(b, cellState, { corner = 5 })
					else
						kit.styleCell(b, view.rarity or kit.rarityOf(v.itemId), cellState, { corner = 5 })
					end
					if view.wear then
						kit.wearBar(b, view.wear.fraction, view.wear.tier)
					end
				end
				if v.itemId ~= nil and not v.empty then
					-- Same icon as the inventory grid. Z 2 (below kind bar, kind icon, rings and wear bar); a square box
					-- under the name line and above the wear bar; neither object takes clicks (Active false).
					local side = math.max(b.Size.Y.Offset - 24, 16)
					local iconBox = Instance.new("Frame")
					iconBox.Name = "Icon"
					iconBox.AnchorPoint = Vector2.new(0.5, 0)
					iconBox.Position = UDim2.new(0.5, 0, 0, 11)
					iconBox.Size = UDim2.fromOffset(side, side)
					iconBox.BackgroundTransparency = 1
					iconBox.BorderSizePixel = 0
					iconBox.Active = false
					iconBox.ZIndex = 2
					iconBox.Parent = b
					if not pcall(kit.drawIcon, iconBox, v.itemId) then
						iconBox:Destroy()
					end
					local nameLabel = Instance.new("TextLabel")
					nameLabel.Name = "ItemName"
					nameLabel.Position = UDim2.fromOffset(4, 1)
					nameLabel.Size = UDim2.new(1, -26, 0, 11)
					nameLabel.BackgroundTransparency = 1
					nameLabel.Active = false
					nameLabel.Font = Enum.Font.GothamBold
					nameLabel.TextSize = 9
					nameLabel.TextXAlignment = Enum.TextXAlignment.Left
					nameLabel.TextWrapped = false
					nameLabel.ClipsDescendants = true
					nameLabel.TextColor3 = rgb(palette.text)
					nameLabel.TextStrokeTransparency = 0.5
					nameLabel.TextTransparency = if dim then 0.6 else 0
					nameLabel.Text = if hosted
						then Loc.itemName(v.itemId, v.name or v.itemId, opts.locale)
						else v.name or v.itemId
					nameLabel.ZIndex = 5
					if skin then
						skin.text(nameLabel)
					end
					nameLabel.Parent = b
				end
				local slot = v.slot
				markKind(b, slot, v.empty or v.itemId == nil, fits[slot] == true and not dim)
				if hosted then
					b.Activated:Connect(function()
						if shown and opts.onInspect then
							opts.onInspect(slotLabel, v.itemId, dim)
						end
					end)
				else
					b.MouseButton1Click:Connect(function()
						controller.clickSlot(slot)
					end)
				end
				b.Parent = if hosted then rails[c.col] else cellLayer
				if skin then
					skin.cell(b, art)
				end
			end
		end
		local again = selectedName and selectedParent:FindFirstChild(selectedName)
		if again then
			GuiService.SelectedObject = again
		end
		statsLabel.Text = statsText()
	end

	-- Figure backdrop (slice 3a) plus the transparent preview host (slice 3b): a top-to-bottom gradient and a vignette
	-- of four edge frames that fade from dark to transparent. Frames only, no stroke, no image, no per-frame work.
	local function buildFigure(parent)
		local fig = layout.figure
		local backdrop = Instance.new("Frame")
		backdrop.Name = "Figure"
		backdrop.Position = UDim2.fromOffset(fig.x, fig.y)
		backdrop.Size = UDim2.fromOffset(fig.w, fig.h)
		backdrop.BackgroundColor3 = Color3.new(1, 1, 1) -- the gradient below sets the real colours
		backdrop.BorderSizePixel = 0
		backdrop.ClipsDescendants = true
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = backdrop
		local fill = Instance.new("UIGradient")
		fill.Name = "Fill"
		fill.Color =
			ColorSequence.new(tone("button", palette.panelLight), tone("window", palette.backgroundDeep))
		fill.Rotation = 90 -- top to bottom
		fill.Parent = backdrop
		-- name, position, size, gradient rotation (0 = left to right, 90 = top to bottom; the edge is the dark end)
		local edges = {
			{ "VignetteTop", UDim2.fromOffset(0, 0), UDim2.new(1, 0, 0, VIGNETTE), 90 },
			{ "VignetteBottom", UDim2.new(0, 0, 1, -VIGNETTE), UDim2.new(1, 0, 0, VIGNETTE), 270 },
			{ "VignetteLeft", UDim2.fromOffset(0, 0), UDim2.new(0, VIGNETTE, 1, 0), 0 },
			{ "VignetteRight", UDim2.new(1, -VIGNETTE, 0, 0), UDim2.new(0, VIGNETTE, 1, 0), 180 },
		}
		for _, e in ipairs(edges) do
			local edge = Instance.new("Frame")
			edge.Name = e[1]
			edge.Position = e[2]
			edge.Size = e[3]
			edge.BackgroundColor3 = tone("window", palette.backgroundDeep)
			edge.BorderSizePixel = 0
			local fade = Instance.new("UIGradient")
			fade.Transparency = NumberSequence.new(VIGNETTE_ALPHA, 1)
			fade.Rotation = e[4]
			fade.Parent = edge
			edge.Parent = backdrop
		end
		-- Transparent host for the avatar preview: drawn above the gradient and the vignette, never takes input.
		local host = Instance.new("Frame")
		host.Name = "FigureHost"
		host.BackgroundTransparency = 1
		host.BorderSizePixel = 0
		host.Active = false
		host.Position = UDim2.fromOffset(0, 0)
		host.Size = UDim2.fromScale(1, 1)
		host.ZIndex = HOST_Z
		host.Parent = backdrop
		figureHostFrame = host
		backdrop.Parent = parent
		figureBackdrop = backdrop
	end

	local function build()
		rootFrame = kit.panel({
			parent = opts.host or gui,
			name = if hosted then "InventoryPilotEquipment" else "EquipmentPanel",
			title = if hosted then nil else "Equipment",
			size = UDim2.fromOffset(layout.w, layout.h),
			position = UDim2.fromOffset(16 + 560, 100),
			anchorPoint = Vector2.new(0, 0),
			visible = shown,
		})
		if hosted then
			rootFrame.Size = UDim2.fromScale(1, 1)
			rootFrame.Position = UDim2.fromOffset(0, 0)
			rootFrame.ClipsDescendants = true
		else
			CollectionService:AddTag(rootFrame, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
		end
		-- kit.panel returns the panel and its content frame; only the panel is used, children sit in it.
		buildFigure(rootFrame) -- created first: the cells above it are drawn later and sit on top
		cellLayer = Instance.new("Frame")
		cellLayer.Name = "Doll"
		cellLayer.BackgroundTransparency = 1
		cellLayer.Position = UDim2.fromOffset(0, 0)
		cellLayer.Size = UDim2.fromOffset(layout.w, layout.h)
		cellLayer.Parent = rootFrame
		if hosted then
			for side = 1, 2 do
				local rail = Instance.new("ScrollingFrame")
				rail.Name = if side == 1 then "LeftSlots" else "RightSlots"
				rail.BackgroundTransparency = 1
				rail.BorderSizePixel = 0
				rail.ScrollBarThickness = 4
				rail.ScrollingDirection = Enum.ScrollingDirection.Y
				rail.Selectable = false
				rail.Size = UDim2.new(0, RAIL_W, 1, 0)
				rail.Position = if side == 1 then UDim2.fromOffset(0, 0) else UDim2.new(1, -RAIL_W, 0, 0)
				local rows = 0
				for _, cell in ipairs(layout.cells) do
					if cell.col == side then
						rows = math.max(rows, cell.row)
					end
				end
				rail.CanvasSize = UDim2.fromOffset(0, rows * RAIL_W)
				rail.Parent = rootFrame
				rails[side] = rail
			end
		end

		statsLabel = Instance.new("TextLabel")
		statsLabel.Name = "Stats"
		statsLabel.BackgroundTransparency = 1
		statsLabel.Position = UDim2.fromOffset(layout.footer.x, layout.footer.y)
		statsLabel.Size = UDim2.fromOffset(layout.footer.w, layout.footer.h)
		statsLabel.Font = Enum.Font.Gotham
		statsLabel.TextSize = 12
		statsLabel.TextColor3 = rgb(palette.textDim)
		statsLabel.TextXAlignment = Enum.TextXAlignment.Center
		statsLabel.Text = ""
		statsLabel.RichText = true
		if skin then
			skin.text(statsLabel, "textDim")
		end
		statsLabel.Parent = rootFrame
		if skin and not hosted then
			skin.panel(rootFrame, layout.w, layout.h)
		end
	end

	build()
	baseZ = rootFrame.ZIndex
	redraw()

	-- ----- held item (same rule as the server: the Tool in the character, its ItemId attribute) -----

	local function heldOf(character)
		local tool = character and character:FindFirstChildOfClass("Tool")
		local id = tool and tool:GetAttribute("ItemId")
		if type(id) == "string" then
			return id, tool:GetAttribute("InstanceId"), tool:GetAttribute("HandSlot")
		end
		return nil, nil
	end

	local function unhookCharacter()
		for _, c in ipairs(charConnections) do
			c:Disconnect()
		end
		charConnections = {}
		currentCharacter = nil
	end

	local function hookCharacter(character)
		unhookCharacter()
		currentCharacter = character
		local watched = nil -- the Humanoid whose MaxHealth is connected
		local function recompute()
			heldItemId, heldInstanceId, heldSlot = heldOf(character)
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid ~= watched then
				watched = humanoid
				table.insert(charConnections, humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(redraw))
			end
			redraw()
		end
		for _, attribute in ipairs({ "RaceId", "DamageMult" }) do
			table.insert(charConnections, character:GetAttributeChangedSignal(attribute):Connect(redraw))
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
				heldItemId, heldInstanceId, heldSlot = nil, nil, nil
				redraw()
			end)
		)
		if player.Character then
			hookCharacter(player.Character)
		end
	end

	if conditionClient then
		-- onChanged returns a disconnect function; wrapped so destroy() treats it like the other connections.
		table.insert(connections, { Disconnect = conditionClient.onChanged(redraw) })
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

	-- The grid selection changed (select or deselect): redraw the preview of the change.
	function controller.onSelection()
		redraw()
	end

	function controller.setShown(v)
		shown = v == true
		if rootFrame then
			rootFrame.Visible = shown
		end
	end

	-- Puts the panel right of the grid frame, top-aligned, clamped into the gui. On a small screen
	-- (UiLayout.compactView) it is fitted into the space beside the grid with a UIScale and raised
	-- above the sibling buttons; on desktop nothing of that applies (scale 1, no UIScale).
	function controller.place(gridRoot)
		if not rootFrame or not gridRoot then
			return
		end
		local view = gui.AbsoluteSize
		local pos, size = gridRoot.Position, gridRoot.Size
		local top = pos.Y.Scale * view.Y + pos.Y.Offset - gridRoot.AnchorPoint.Y * size.Y.Offset
		local left = pos.X.Scale * view.X + pos.X.Offset - gridRoot.AnchorPoint.X * size.X.Offset
		if UiLayout.compactView(view.X, view.Y) then
			curScale = UiLayout.fitScale(
				view.X - left - size.X.Offset - SIDE_GAP - 8,
				view.Y - 16,
				layout.w,
				layout.h
			)
			if not scaleObj then
				scaleObj = Instance.new("UIScale")
				scaleObj.Parent = rootFrame
			end
			scaleObj.Scale = curScale
			rootFrame.ZIndex = 10
		else
			curScale = 1
			if scaleObj then
				scaleObj:Destroy()
				scaleObj = nil
			end
			rootFrame.ZIndex = baseZ
		end
		local w, h = layout.w * curScale, layout.h * curScale
		local x = left + size.X.Offset + SIDE_GAP
		x = math.max(0, math.min(x, view.X - w))
		local y = math.max(0, math.min(top, view.Y - h))
		rootFrame.Position = UDim2.fromOffset(x, y)
	end

	-- Read-only screen rect { x, y, w, h } while shown, else nil. Built from Position (set in pixels by
	-- place()) and the fixed size times the compact scale, never from AbsolutePosition, which can be stale
	-- right after a change.
	function controller.rect()
		if not rootFrame or not shown then
			return nil
		end
		local pos = rootFrame.Position
		return { x = pos.X.Offset, y = pos.Y.Offset, w = layout.w * curScale, h = layout.h * curScale }
	end

	-- Read-only: the preview host Frame inside the figure area and the figure size (layout pixels), or nil
	-- once destroyed. The caller must undock before destroy().
	function controller.fitHost(width, height)
		if not hosted then
			return
		end
		figureWidth = math.max(1, width - 2 * RAIL_W)
		figureHeight = math.max(1, height - HOST_STATS_H)
		figureBackdrop.Position = UDim2.fromOffset(RAIL_W, 0)
		figureBackdrop.Size = UDim2.fromOffset(figureWidth, figureHeight)
		for _, rail in ipairs(rails) do
			rail.Size = UDim2.fromOffset(RAIL_W, figureHeight)
		end
		statsLabel.Position = UDim2.fromOffset(0, figureHeight)
		statsLabel.Size = UDim2.fromOffset(width, HOST_STATS_H)
	end

	function controller.figureHost()
		if not (rootFrame and figureHostFrame) then
			return nil
		end
		return figureHostFrame, figureWidth, figureHeight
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
			figureHostFrame = nil
		end
	end

	return controller
end

return Panel
