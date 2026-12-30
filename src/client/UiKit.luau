--[[
	UiKit: plain helper functions that build Eldoria's UI pieces (panel, item slot, item
	icons, tooltip, bar). No framework, no state owner, no per-frame work, no network access and no
	asset ids in this file: item icons are the uploaded images from the shared ItemIconImages module, and
	items without an image fall back to icons composed from Frames sized with Scale so every slot size works.

	ModuleScript (not a LocalScript). It loads the shared data modules by waiting for them with a
	timeout, like the MeleeAnimator load-order fix. Rarity is display-only.

	Every builder returns an object with a destroy function (or the Frame itself, which :Destroy()s).
	Icon containers must be square; rotated parts are kept inside the container bounds because
	ClipsDescendants does not clip rotated children.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[UiKit] ReplicatedStorage.Eldoria not found; UI cannot be built.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[UiKit] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local UiTheme = loadShared("UiTheme")
local ItemIcons = loadShared("ItemIcons")
local ItemIconImages = loadShared("ItemIconImages")
local UiLayout = loadShared("UiLayout")
local ItemData = loadShared("ItemData")
local HealingUse = loadShared("HealingUse")
local ShieldDefs = loadShared("ShieldDefs")

local UiKit = {}

local palette = UiTheme.palette
local sizes = UiTheme.sizes

---------------------------------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------------------------------

function UiKit.color(rgb)
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local color = UiKit.color

local function mix(rgb, target, amount)
	return {
		math.floor(rgb[1] + (target[1] - rgb[1]) * amount + 0.5),
		math.floor(rgb[2] + (target[2] - rgb[2]) * amount + 0.5),
		math.floor(rgb[3] + (target[3] - rgb[3]) * amount + 0.5),
	}
end

local WHITE = { 255, 255, 255 }
local BLACK = { 0, 0, 0 }

local function lighten(rgb, amount)
	return mix(rgb, WHITE, amount)
end

local function darken(rgb, amount)
	return mix(rgb, BLACK, amount)
end

local function make(className, props, parent)
	local inst = Instance.new(className)
	for key, value in pairs(props) do
		inst[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function font(name)
	local ok, value = pcall(function()
		return Enum.Font[name]
	end)
	if ok and value then
		return value
	end
	return Enum.Font.Gotham
end

local function addCorner(parent, scale, offset)
	return make("UICorner", { CornerRadius = UDim.new(scale or 0, offset or 0) }, parent)
end

local function addStroke(parent, rgb, thickness, transparency)
	return make("UIStroke", {
		Color = color(rgb),
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function addGradient(parent, topRgb, bottomRgb, rotation)
	return make("UIGradient", {
		Color = ColorSequence.new(color(topRgb), color(bottomRgb)),
		Rotation = rotation or 90,
	}, parent)
end

local function label(parent, props)
	return make("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = font(props.font or UiTheme.fonts.regular),
		TextSize = props.textSize or 14,
		TextColor3 = color(props.color or palette.text),
		TextXAlignment = props.xAlign or Enum.TextXAlignment.Left,
		TextYAlignment = props.yAlign or Enum.TextYAlignment.Center,
		TextWrapped = props.wrapped or false,
		RichText = false,
		Text = props.text or "",
		Size = props.size or UDim2.fromScale(1, 1),
		Position = props.position or UDim2.fromScale(0, 0),
		AnchorPoint = props.anchor or Vector2.new(0, 0),
		AutomaticSize = props.autoSize or Enum.AutomaticSize.None,
		ZIndex = props.zIndex or 1,
		Name = props.name or "Label",
	}, parent)
end

---------------------------------------------------------------------------------------------------
-- Rarity cell styling (the single applier of UiTheme.cellStyle / cellRings / pipLayout)
---------------------------------------------------------------------------------------------------

-- Rarity name of an item id from ItemData (Common when unknown). Display only.
function UiKit.rarityOf(itemId)
	local def = ItemData.Get(itemId)
	if def and type(def.rarity) == "string" then
		return def.rarity
	end
	return "Common"
end

-- Rarity argument of slot.setItem for an item without a condition record: false (unknown, the mixed look) for a rolled
-- weapon or shield, whose definition's rarity would be a guess, and nil (the definition) for every other item.
function UiKit.shownRarity(itemId)
	return if ShieldDefs.isConditioned(itemId) then false else nil
end

-- ZIndex layers inside a cell: above an opaque Inner (2), below the hotbar Hit layer (9).
local Z_BORDER, Z_GLOW, Z_SELECTED, Z_PIP = 3, 4, 5, 6
local Z_WEAR = 7

local function ensureChild(parent, className, name, props)
	local child = parent:FindFirstChild(name)
	if child and child.ClassName ~= className then
		child:Destroy()
		child = nil
	end
	if not child then
		child = make(className, props, parent)
		child.Name = name
	end
	return child
end

local function styleRing(frame, name, zIndex, ring, rgb, transparency, corner)
	local f = ensureChild(frame, "Frame", name, {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
	})
	f.ZIndex = zIndex
	f.Position = UDim2.fromOffset(ring.inset, ring.inset)
	f.Size = UDim2.new(1, -2 * ring.inset, 1, -2 * ring.inset)
	f.Visible = transparency < 1
	local c = ensureChild(f, "UICorner", "Corner", {})
	c.CornerRadius = UDim.new(0, math.max(0, corner - ring.inset))
	local stroke = ensureChild(f, "UIStroke", "Stroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
	stroke.Color = color(rgb)
	stroke.Thickness = ring.thickness
	stroke.Transparency = transparency
end

-- Draws the rarity border, glow, selected ring and pips INSIDE frame's footprint (see UiTheme.cellRings).
-- state: normal | hover | selected | locked. Idempotent: it reuses the named children RarityBorder,
-- RarityGlow, RaritySelected and Pip1..Pip4. No tweens, no connections.
-- opts: corner (px, default the slot corner), width and height (px; default the frame's offset size).
function UiKit.styleCell(frame, rarity, state, opts)
	opts = opts or {}
	local style = UiTheme.cellStyle(rarity, state)
	local corner = opts.corner or sizes.cornerSlot
	local w = opts.width or frame.Size.X.Offset
	local h = opts.height or frame.Size.Y.Offset
	if w <= 0 or h <= 0 then
		w, h = frame.AbsoluteSize.X, frame.AbsoluteSize.Y
	end
	local rings = UiTheme.cellRings(style.state)
	local byName = {}
	for _, ring in ipairs(rings) do
		byName[ring.name] = ring
	end
	styleRing(
		frame,
		"RarityBorder",
		Z_BORDER,
		byName.RarityBorder,
		style.borderColor,
		style.borderTransparency,
		corner
	)
	styleRing(frame, "RarityGlow", Z_GLOW, byName.RarityGlow, style.glowColor, style.glowTransparency, corner)
	if byName.RaritySelected then
		styleRing(frame, "RaritySelected", Z_SELECTED, byName.RaritySelected, style.innerColor, 0, corner)
	else
		local old = frame:FindFirstChild("RaritySelected")
		if old then
			old.Visible = false
		end
	end
	local pips = UiTheme.pipLayout(math.min(w, h), style.pips, w)
	for i = 1, 4 do
		local pip = frame:FindFirstChild("Pip" .. i)
		local layout = pips[i]
		if layout then
			if not pip then
				pip = make("Frame", { Name = "Pip" .. i, BorderSizePixel = 0, Active = false }, frame)
			end
			pip.ZIndex = Z_PIP
			pip.BackgroundColor3 = color(style.borderColor)
			pip.BackgroundTransparency = style.borderTransparency
			pip.Position = UDim2.fromOffset(layout.x, layout.y)
			pip.Size = UDim2.fromOffset(layout.size, layout.size)
			pip.Visible = true
		elseif pip then
			pip.Visible = false
		end
	end
	local mixedCue = frame:FindFirstChild("MixedCue")
	if mixedCue then
		mixedCue.Visible = false -- a named rarity replaces the mixed look (styleMixedCell shows it again)
	end
	return style
end

-- Cell of an item whose rarity cannot be named (units of different rarity, or a rolled weapon without a known record):
-- neutral metal rings and a "?" in the pip corner, so it reads as neither Common nor any other rarity. Same states and
-- opts as styleCell; a later styleCell call removes the look completely.
function UiKit.styleMixedCell(frame, state, opts)
	UiKit.styleCell(frame, "Common", state, opts) -- ring geometry and state only; the colours follow
	for _, name in ipairs({ "RarityBorder", "RarityGlow" }) do
		frame[name].Stroke.Color = color(palette.border)
	end
	local cue = frame:FindFirstChild("MixedCue")
	if not cue then
		cue = label(frame, {
			name = "MixedCue",
			text = "?",
			font = UiTheme.fonts.bold,
			textSize = 13,
			color = palette.text,
			xAlign = Enum.TextXAlignment.Center,
			size = UDim2.fromOffset(12, 14),
			position = UDim2.new(1, -4, 0, 3),
			anchor = Vector2.new(1, 0),
			zIndex = Z_PIP,
		})
		cue.TextStrokeTransparency = 0.4
	end
	cue.Visible = true
end

-- Fill colour per wear tier (WeaponConditionView). The length carries the wear too; broken is an empty red track.
local WEAR_RGB = {
	new = palette.success,
	used = palette.energy,
	worn = palette.hunger,
	broken = palette.danger,
}

-- Thin durability bar along the bottom of a cell, inside its rings. Replaces the bar drawn before (child "WearBar");
-- fraction nil only removes it. No connections.
function UiKit.wearBar(parent, fraction, tier)
	local old = parent:FindFirstChild("WearBar")
	if old then
		old:Destroy()
	end
	if fraction == nil then
		return nil
	end
	local track = make("Frame", {
		Name = "WearBar",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 7, 1, -7),
		Size = UDim2.new(1, -14, 0, 4),
		BackgroundColor3 = color(if tier == "broken" then darken(palette.danger, 0.35) else BLACK),
		BorderSizePixel = 0,
		Active = false,
		ZIndex = Z_WEAR,
	}, parent)
	make("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(UiLayout.clampFraction(fraction), 1),
		BackgroundColor3 = color(WEAR_RGB[tier] or WEAR_RGB.used),
		BorderSizePixel = 0,
		Active = false,
		ZIndex = Z_WEAR,
	}, track)
	return track
end

---------------------------------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------------------------------

-- props: parent, name, size, position, anchorPoint, title, visible, zIndex.
-- Returns the panel Frame and its content Frame (the area below the optional title bar).
function UiKit.panel(props)
	props = props or {}
	local frame = make("Frame", {
		Name = props.name or "Panel",
		Size = props.size or UDim2.fromOffset(320, 240),
		Position = props.position or UDim2.fromScale(0, 0),
		AnchorPoint = props.anchorPoint or Vector2.new(0, 0),
		BackgroundColor3 = color(palette.background),
		BorderSizePixel = 0,
		Visible = props.visible ~= false,
		ZIndex = props.zIndex or 1,
	}, props.parent)
	addGradient(frame, palette.panelLight, palette.background, 90)
	addCorner(frame, 0, sizes.cornerPanel)
	addStroke(frame, palette.bronze, sizes.strokePanel, 0)
	-- Inset bronze line (its stroke is drawn outside this transparent frame, 4-5 px from the edge).
	local innerLine = make("Frame", {
		Name = "InnerFrame",
		Position = UDim2.fromOffset(5, 5),
		Size = UDim2.new(1, -10, 1, -10),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = (props.zIndex or 1) + 1,
	}, frame)
	addCorner(innerLine, 0, math.max(0, sizes.cornerPanel - 5))
	addStroke(innerLine, palette.bronzeDark, 1, 0.1)
	for i, corner in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
		make("Frame", {
			Name = "Ornament" .. i,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(
				corner[1],
				if corner[1] == 0 then 6 else -6,
				corner[2],
				if corner[2] == 0 then 6 else -6
			),
			Size = UDim2.fromOffset(6, 6),
			Rotation = 45,
			BackgroundColor3 = color(palette.bronzeLight),
			BorderSizePixel = 0,
			Active = false,
			ZIndex = (props.zIndex or 1) + 4,
		}, frame)
	end

	local topInset = 0
	if props.title then
		topInset = sizes.titleBarHeight
		local bar = make("Frame", {
			Name = "TitleBar",
			Size = UDim2.new(1, 0, 0, sizes.titleBarHeight),
			BackgroundColor3 = color(palette.panelLight),
			BorderSizePixel = 0,
			ZIndex = (props.zIndex or 1) + 1,
		}, frame)
		addGradient(bar, lighten(palette.panelLight, 0.12), palette.backgroundDeep, 90)
		addCorner(bar, 0, sizes.cornerPanel)
		make("Frame", {
			Name = "TitleRule",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = color(palette.accent),
			BackgroundTransparency = 0.45,
			BorderSizePixel = 0,
			ZIndex = (props.zIndex or 1) + 2,
		}, bar)
		label(bar, {
			name = "Title",
			text = props.title,
			font = UiTheme.fonts.bold,
			textSize = 15,
			color = palette.accent,
			size = UDim2.new(1, -16, 1, 0),
			position = UDim2.fromOffset(10, 0),
			zIndex = (props.zIndex or 1) + 3,
		})
	end

	local content = make("Frame", {
		Name = "Content",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, topInset),
		Size = UDim2.new(1, 0, 1, -topInset),
		ZIndex = (props.zIndex or 1) + 1,
	}, frame)
	return frame, content
end

---------------------------------------------------------------------------------------------------
-- Code-drawn icons
---------------------------------------------------------------------------------------------------

-- ctx = { container, z }. Positions and sizes are fractions (0-1) of the square container.
local function part(ctx, cx, cy, w, h, rgb, opts)
	opts = opts or {}
	ctx.z += 1
	local f = make("Frame", {
		Name = opts.name or "Part",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(cx, cy),
		Size = UDim2.fromScale(w, h),
		BackgroundColor3 = color(rgb),
		BackgroundTransparency = opts.alpha or 0,
		BorderSizePixel = 0,
		Rotation = opts.rot or 0,
		ZIndex = ctx.z,
	}, ctx.container)
	if opts.corner then
		addCorner(f, opts.corner, 0)
	end
	if opts.shade then
		addGradient(f, lighten(rgb, 0.28), darken(rgb, 0.22), 90)
	end
	if opts.stroke then
		addStroke(f, opts.stroke[1], opts.stroke[2] or 1, opts.stroke[3] or 0)
	end
	return f
end

-- Point at distance d along the axis of a part rotated by rot degrees (0 = up), p to its right side.
local function axis(cx, cy, rot, d, p)
	local r = math.rad(rot)
	return cx + math.sin(r) * d + math.cos(r) * (p or 0), cy - math.cos(r) * d + math.sin(r) * (p or 0)
end

local function outline(rgb)
	return { darken(rgb, 0.55), 1, 0.25 }
end

local drawers = {}

function drawers.blade(ctx, tint, accent)
	local rot = 45
	local x, y = axis(0.5, 0.5, rot, 0.17)
	part(ctx, x, y, 0.1, 0.5, tint, { rot = rot, shade = true, stroke = outline(tint), name = "Blade" })
	x, y = axis(0.5, 0.5, rot, 0.17, -0.02)
	part(ctx, x, y, 0.03, 0.44, lighten(tint, 0.5), { rot = rot, alpha = 0.3, name = "Edge" })
	x, y = axis(0.5, 0.5, rot, 0.42)
	part(ctx, x, y, 0.07, 0.07, tint, { rot = rot + 45, name = "Tip" })
	x, y = axis(0.5, 0.5, rot, -0.08)
	part(ctx, x, y, 0.3, 0.07, darken(accent, 0.1), { rot = rot, corner = 0.3, shade = true, name = "Guard" })
	x, y = axis(0.5, 0.5, rot, -0.19)
	part(ctx, x, y, 0.07, 0.22, accent, { rot = rot, name = "Grip" })
	x, y = axis(0.5, 0.5, rot, -0.32)
	part(ctx, x, y, 0.1, 0.1, darken(accent, 0.1), { corner = 0.5, name = "Pommel" })
end

function drawers.axe(ctx, tint, accent)
	local rot = 45
	local x, y = axis(0.5, 0.5, rot, 0, 0)
	part(ctx, x, y, 0.07, 0.7, accent, { rot = rot, shade = true, name = "Handle" })
	x, y = axis(0.5, 0.5, rot, 0.27, -0.1)
	part(
		ctx,
		x,
		y,
		0.22,
		0.22,
		tint,
		{ rot = rot, corner = 0.12, shade = true, stroke = outline(tint), name = "Head" }
	)
	x, y = axis(0.5, 0.5, rot, 0.27, -0.22)
	part(ctx, x, y, 0.05, 0.28, lighten(tint, 0.45), { rot = rot, corner = 0.4, name = "Edge" })
	x, y = axis(0.5, 0.5, rot, 0.17, 0)
	part(ctx, x, y, 0.1, 0.05, darken(accent, 0.35), { rot = rot, name = "Binding" })
	x, y = axis(0.5, 0.5, rot, -0.36, 0)
	part(ctx, x, y, 0.09, 0.07, darken(accent, 0.2), { rot = rot, corner = 0.4, name = "Butt" })
end

function drawers.pickaxe(ctx, tint, accent)
	local rot = 45
	local x, y = axis(0.5, 0.5, rot, 0, 0)
	part(ctx, x, y, 0.07, 0.7, accent, { rot = rot, shade = true, name = "Handle" })
	x, y = axis(0.5, 0.5, rot, 0.27, 0)
	part(
		ctx,
		x,
		y,
		0.5,
		0.09,
		tint,
		{ rot = rot, corner = 0.4, shade = true, stroke = outline(tint), name = "Head" }
	)
	x, y = axis(0.5, 0.5, rot, 0.27, -0.27)
	part(ctx, x, y, 0.09, 0.07, lighten(tint, 0.35), { rot = rot, corner = 0.5, name = "TipA" })
	x, y = axis(0.5, 0.5, rot, 0.27, 0.27)
	part(ctx, x, y, 0.09, 0.07, lighten(tint, 0.35), { rot = rot, corner = 0.5, name = "TipB" })
	x, y = axis(0.5, 0.5, rot, 0.27, 0)
	part(ctx, x, y, 0.12, 0.12, darken(tint, 0.3), { rot = rot, corner = 0.3, name = "Socket" })
	x, y = axis(0.5, 0.5, rot, -0.36, 0)
	part(ctx, x, y, 0.09, 0.07, darken(accent, 0.2), { rot = rot, corner = 0.4, name = "Butt" })
end

function drawers.staff(ctx, tint, accent)
	local rot = 15
	local x, y = axis(0.46, 0.62, rot, 0, 0)
	part(ctx, x, y, 0.07, 0.72, darken(tint, 0.3), { rot = rot, corner = 0.3, shade = true, name = "Shaft" })
	x, y = axis(0.46, 0.62, rot, 0.14, 0)
	part(ctx, x, y, 0.1, 0.05, accent, { rot = rot, corner = 0.4, name = "Band" })
	x, y = axis(0.46, 0.62, rot, 0.38, 0)
	part(ctx, x, y, 0.34, 0.34, accent, { corner = 0.5, alpha = 0.72, name = "Glow" })
	part(
		ctx,
		x,
		y,
		0.2,
		0.2,
		tint,
		{ corner = 0.5, shade = true, stroke = { lighten(accent, 0.3), 1, 0.2 }, name = "Orb" }
	)
	part(ctx, x - 0.035, y - 0.04, 0.07, 0.07, WHITE, { corner = 0.5, alpha = 0.3, name = "Glint" })
	x, y = axis(0.46, 0.62, rot, -0.34, 0)
	part(ctx, x, y, 0.08, 0.06, accent, { rot = rot, corner = 0.4, name = "Ferrule" })
end

function drawers.flask(ctx, tint, accent)
	part(
		ctx,
		0.5,
		0.27,
		0.17,
		0.24,
		{ 190, 205, 215 },
		{ alpha = 0.55, corner = 0.15, stroke = { { 210, 225, 235 }, 1, 0.4 }, name = "Neck" }
	)
	part(
		ctx,
		0.5,
		0.64,
		0.56,
		0.56,
		{ 190, 205, 215 },
		{ alpha = 0.55, corner = 0.5, stroke = { { 210, 225, 235 }, 1, 0.35 }, name = "Glass" }
	)
	part(ctx, 0.5, 0.69, 0.46, 0.44, tint, { corner = 0.5, shade = true, name = "Liquid" })
	part(ctx, 0.5, 0.49, 0.38, 0.05, lighten(tint, 0.4), { corner = 0.5, alpha = 0.3, name = "Surface" })
	part(ctx, 0.5, 0.14, 0.2, 0.1, accent, { corner = 0.25, shade = true, name = "Cork" })
	part(ctx, 0.36, 0.6, 0.07, 0.15, WHITE, { rot = 15, corner = 0.5, alpha = 0.55, name = "Glint" })
end

function drawers.bread(ctx, tint, accent)
	part(ctx, 0.5, 0.68, 0.7, 0.1, BLACK, { corner = 0.5, alpha = 0.7, name = "Shadow" })
	part(
		ctx,
		0.5,
		0.56,
		0.74,
		0.46,
		tint,
		{ corner = 0.5, shade = true, stroke = outline(tint), name = "Loaf" }
	)
	part(ctx, 0.5, 0.45, 0.56, 0.17, accent, { corner = 0.5, alpha = 0.45, name = "Crust" })
	for i = -1, 1 do
		part(
			ctx,
			0.5 + i * 0.15,
			0.5 - math.abs(i) * 0.02,
			0.05,
			0.17,
			darken(tint, 0.35),
			{ rot = 28, corner = 0.5, name = "Slash" }
		)
	end
end

function drawers.berries(ctx, tint, accent)
	part(ctx, 0.5, 0.23, 0.04, 0.2, darken(accent, 0.35), { rot = 10, name = "Stem" })
	part(ctx, 0.66, 0.2, 0.3, 0.16, accent, { rot = -30, corner = 0.5, shade = true, name = "Leaf" })
	local spots = { { 0.34, 0.64 }, { 0.66, 0.64 }, { 0.5, 0.42 } }
	for _, p in ipairs(spots) do
		part(
			ctx,
			p[1],
			p[2],
			0.3,
			0.3,
			tint,
			{ corner = 0.5, shade = true, stroke = outline(tint), name = "Berry" }
		)
		part(ctx, p[1] - 0.05, p[2] - 0.06, 0.07, 0.07, WHITE, { corner = 0.5, alpha = 0.55, name = "Glint" })
	end
end

function drawers.salve(ctx, tint, accent)
	part(
		ctx,
		0.5,
		0.62,
		0.6,
		0.46,
		{ 200, 210, 215 },
		{ alpha = 0.5, corner = 0.22, stroke = { { 215, 225, 230 }, 1, 0.4 }, name = "Jar" }
	)
	part(ctx, 0.5, 0.65, 0.5, 0.34, tint, { corner = 0.2, shade = true, name = "Contents" })
	part(ctx, 0.5, 0.65, 0.3, 0.16, { 235, 225, 200 }, { corner = 0.2, alpha = 0.15, name = "Label" })
	part(ctx, 0.5, 0.34, 0.66, 0.13, accent, { corner = 0.3, shade = true, name = "Lid" })
	part(ctx, 0.32, 0.6, 0.06, 0.2, WHITE, { corner = 0.5, alpha = 0.55, name = "Glint" })
end

-- A rolled strip of cloth with a loose end and a cross.
function drawers.bandage(ctx, tint, accent)
	part(ctx, 0.66, 0.74, 0.44, 0.16, tint, { corner = 0.2, stroke = outline(tint), name = "Strip" })
	part(
		ctx,
		0.45,
		0.48,
		0.58,
		0.58,
		tint,
		{ corner = 0.5, shade = true, stroke = outline(tint), name = "Roll" }
	)
	part(ctx, 0.45, 0.48, 0.34, 0.1, accent, { corner = 0.2, name = "CrossH" })
	part(ctx, 0.45, 0.48, 0.1, 0.34, accent, { corner = 0.2, name = "CrossV" })
end

function drawers.hide(ctx, tint, accent)
	local legs = { { 0.24, 0.28 }, { 0.76, 0.28 }, { 0.24, 0.74 }, { 0.76, 0.74 } }
	for _, p in ipairs(legs) do
		part(ctx, p[1], p[2], 0.22, 0.22, tint, { corner = 0.4, name = "Leg" })
	end
	part(
		ctx,
		0.5,
		0.5,
		0.64,
		0.56,
		tint,
		{ corner = 0.25, shade = true, stroke = outline(tint), name = "Pelt" }
	)
	part(ctx, 0.5, 0.5, 0.36, 0.3, accent, { corner = 0.5, alpha = 0.45, name = "Patch" })
	part(
		ctx,
		0.42,
		0.44,
		0.1,
		0.05,
		lighten(tint, 0.3),
		{ rot = -20, corner = 0.5, alpha = 0.4, name = "Tuft" }
	)
end

function drawers.ore(ctx, tint, accent)
	part(
		ctx,
		0.5,
		0.66,
		0.68,
		0.42,
		tint,
		{ rot = -5, corner = 0.28, shade = true, stroke = outline(tint), name = "Base" }
	)
	part(
		ctx,
		0.4,
		0.46,
		0.42,
		0.38,
		lighten(tint, 0.08),
		{ rot = 10, corner = 0.28, shade = true, stroke = outline(tint), name = "Left" }
	)
	part(
		ctx,
		0.64,
		0.5,
		0.34,
		0.32,
		darken(tint, 0.08),
		{ rot = -14, corner = 0.28, shade = true, stroke = outline(tint), name = "Right" }
	)
	part(ctx, 0.36, 0.44, 0.09, 0.09, accent, { rot = 45, name = "VeinA" })
	part(ctx, 0.64, 0.56, 0.08, 0.08, accent, { rot = 45, name = "VeinB" })
	part(ctx, 0.5, 0.7, 0.07, 0.07, accent, { rot = 45, name = "VeinC" })
	part(ctx, 0.46, 0.38, 0.12, 0.04, WHITE, { rot = 10, corner = 0.5, alpha = 0.7, name = "Glint" })
end

function drawers.wood(ctx, tint, accent)
	part(ctx, 0.46, 0.66, 0.7, 0.08, BLACK, { corner = 0.5, alpha = 0.7, name = "Shadow" })
	part(
		ctx,
		0.44,
		0.52,
		0.6,
		0.34,
		tint,
		{ corner = 0.18, shade = true, stroke = outline(tint), name = "Log" }
	)
	part(ctx, 0.42, 0.46, 0.46, 0.025, darken(tint, 0.35), { name = "BarkA" })
	part(ctx, 0.46, 0.58, 0.4, 0.025, darken(tint, 0.35), { name = "BarkB" })
	part(
		ctx,
		0.74,
		0.52,
		0.26,
		0.36,
		lighten(accent, 0.2),
		{ corner = 0.5, stroke = outline(tint), name = "Face" }
	)
	part(
		ctx,
		0.74,
		0.52,
		0.15,
		0.22,
		accent,
		{ corner = 0.5, alpha = 1, stroke = { darken(accent, 0.3), 1, 0 }, name = "Ring" }
	)
	part(ctx, 0.74, 0.52, 0.05, 0.07, darken(accent, 0.35), { corner = 0.5, name = "Core" })
end

function drawers.herb(ctx, tint, accent)
	part(ctx, 0.5, 0.44, 0.7, 0.7, accent, { corner = 0.5, alpha = 0.82, name = "Glow" })
	part(ctx, 0.5, 0.66, 0.05, 0.5, darken(tint, 0.35), { rot = 4, corner = 0.5, name = "Stem" })
	part(
		ctx,
		0.35,
		0.5,
		0.2,
		0.4,
		tint,
		{ rot = -40, corner = 0.5, shade = true, stroke = outline(tint), name = "LeafL" }
	)
	part(
		ctx,
		0.65,
		0.5,
		0.2,
		0.4,
		tint,
		{ rot = 40, corner = 0.5, shade = true, stroke = outline(tint), name = "LeafR" }
	)
	part(
		ctx,
		0.5,
		0.3,
		0.22,
		0.42,
		lighten(tint, 0.1),
		{ corner = 0.5, shade = true, stroke = outline(tint), name = "LeafTop" }
	)
	part(ctx, 0.5, 0.3, 0.025, 0.32, accent, { alpha = 0.3, name = "RibTop" })
	part(ctx, 0.37, 0.5, 0.02, 0.28, accent, { rot = -40, alpha = 0.3, name = "RibL" })
	part(ctx, 0.63, 0.5, 0.02, 0.28, accent, { rot = 40, alpha = 0.3, name = "RibR" })
end

function drawers.shard(ctx, tint, accent)
	part(ctx, 0.5, 0.82, 0.5, 0.07, BLACK, { corner = 0.5, alpha = 0.7, name = "Shadow" })
	part(
		ctx,
		0.62,
		0.55,
		0.22,
		0.5,
		darken(tint, 0.2),
		{ rot = 22, corner = 0.12, shade = true, stroke = outline(tint), name = "Back" }
	)
	part(
		ctx,
		0.42,
		0.5,
		0.26,
		0.62,
		tint,
		{ rot = -16, corner = 0.12, shade = true, stroke = outline(tint), name = "Front" }
	)
	part(ctx, 0.31, 0.3, 0.06, 0.2, accent, { rot = -16, corner = 0.5, alpha = 0.35, name = "Glint" })
	part(ctx, 0.5, 0.28, 0.05, 0.05, accent, { rot = 45, alpha = 0.2, name = "Spark" })
end

function drawers.coin(ctx, tint, accent)
	part(
		ctx,
		0.6,
		0.44,
		0.5,
		0.5,
		darken(tint, 0.25),
		{ corner = 0.5, stroke = outline(tint), name = "Back" }
	)
	part(
		ctx,
		0.46,
		0.58,
		0.58,
		0.58,
		tint,
		{ corner = 0.5, shade = true, stroke = { accent, 2, 0 }, name = "Coin" }
	)
	part(
		ctx,
		0.46,
		0.58,
		0.42,
		0.42,
		tint,
		{ corner = 0.5, alpha = 1, stroke = { accent, 1, 0.3 }, name = "Ring" }
	)
	part(ctx, 0.46, 0.58, 0.16, 0.16, accent, { rot = 45, corner = 0.1, name = "Mark" })
	part(ctx, 0.3, 0.44, 0.1, 0.05, WHITE, { rot = -40, corner = 0.5, alpha = 0.55, name = "Glint" })
end

function drawers.dust(ctx, tint, accent)
	part(ctx, 0.5, 0.72, 0.72, 0.3, tint, { corner = 0.5, shade = true, name = "Mound" })
	part(ctx, 0.5, 0.58, 0.46, 0.3, tint, { corner = 0.5, shade = true, name = "Peak" })
	part(ctx, 0.5, 0.46, 0.24, 0.2, tint, { corner = 0.5, name = "Top" })
	local grains = {
		{ 0.32, 0.7, 0.07 },
		{ 0.62, 0.66, 0.06 },
		{ 0.5, 0.56, 0.08 },
		{ 0.44, 0.34, 0.06 },
		{ 0.6, 0.26, 0.05 },
		{ 0.36, 0.22, 0.04 },
	}
	for _, g in ipairs(grains) do
		part(ctx, g[1], g[2], g[3], g[3], accent, { corner = 0.5, alpha = 0.15, name = "Grain" })
	end
end

function drawers.gel(ctx, tint, accent)
	part(ctx, 0.5, 0.82, 0.6, 0.07, BLACK, { corner = 0.5, alpha = 0.7, name = "Shadow" })
	part(
		ctx,
		0.5,
		0.64,
		0.7,
		0.4,
		tint,
		{ corner = 0.45, alpha = 0.15, shade = true, stroke = outline(tint), name = "Body" }
	)
	part(ctx, 0.5, 0.46, 0.4, 0.4, tint, { corner = 0.5, alpha = 0.15, shade = true, name = "Bump" })
	part(ctx, 0.38, 0.4, 0.14, 0.08, accent, { rot = -35, corner = 0.5, alpha = 0.3, name = "Glint" })
	part(ctx, 0.62, 0.66, 0.06, 0.06, accent, { corner = 0.5, alpha = 0.5, name = "Bubble" })
end

function drawers.scale(ctx, tint, accent)
	part(
		ctx,
		0.5,
		0.5,
		0.52,
		0.52,
		tint,
		{ rot = 45, corner = 0.3, shade = true, stroke = outline(tint), name = "Plate" }
	)
	part(
		ctx,
		0.5,
		0.5,
		0.36,
		0.36,
		tint,
		{ rot = 45, corner = 0.3, alpha = 1, stroke = { accent, 1, 0.3 }, name = "Inner" }
	)
	part(ctx, 0.5, 0.5, 0.03, 0.4, accent, { rot = 45, alpha = 0.35, name = "Ridge" })
	part(ctx, 0.4, 0.38, 0.1, 0.05, WHITE, { rot = -45, corner = 0.5, alpha = 0.6, name = "Glint" })
end

function drawers.generic(ctx, tint, accent)
	part(
		ctx,
		0.5,
		0.52,
		0.5,
		0.5,
		tint,
		{ rot = 45, corner = 0.12, shade = true, stroke = outline(tint), name = "Gem" }
	)
	part(ctx, 0.5, 0.46, 0.26, 0.26, accent, { rot = 45, corner = 0.1, alpha = 0.55, name = "Facet" })
	part(ctx, 0.38, 0.4, 0.1, 0.05, WHITE, { rot = -45, corner = 0.5, alpha = 0.6, name = "Glint" })
end

-- Draws itemId's icon into a square container (replacing earlier content): the uploaded Blender image when
-- ItemIconImages maps the id, else the code-drawn icon. Returns a clear function.
function UiKit.drawIcon(container, itemId)
	container.ClipsDescendants = true
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local image = ItemIconImages.imageFor(itemId)
	if image then
		make("ImageLabel", {
			Name = "IconImage",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1),
			Image = image,
			ScaleType = Enum.ScaleType.Fit,
			Active = false,
			ZIndex = 1,
		}, container)
		return function()
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
		end
	end
	local spec = ItemIcons.get(itemId)
	local draw = drawers[spec.archetype] or drawers.generic
	draw({ container = container, z = 1 }, spec.tint, spec.accent)
	return function()
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Slot
---------------------------------------------------------------------------------------------------

-- props: parent, name, size, position, layoutOrder, keyLabel.
-- Returns { frame, setItem(itemId, rarity), setCount, setSelected, setCooldown, setKeyLabel, destroy }.
-- setItem rarity: nil = the rarity of the definition, a rarity name = that one, false = unknown (the mixed look).
function UiKit.slot(props)
	props = props or {}
	local frame = make("Frame", {
		Name = props.name or "Slot",
		Size = props.size or UDim2.fromOffset(sizes.slot, sizes.slot),
		Position = props.position or UDim2.fromScale(0, 0),
		LayoutOrder = props.layoutOrder or 0,
		BackgroundColor3 = color(palette.backgroundDeep),
		BorderSizePixel = 0,
	}, props.parent)
	addCorner(frame, 0, sizes.cornerSlot)

	local inner = make("Frame", {
		Name = "Inner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -6, 1, -6),
		BackgroundColor3 = color(palette.panel),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 2,
	}, frame)
	addCorner(inner, 0, sizes.cornerSlot - 2)
	addGradient(inner, palette.panelLight, palette.backgroundDeep, 90)

	local icon = make("Frame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 3,
	}, inner)
	make("UIAspectRatioConstraint", { AspectRatio = 1 }, icon)

	local cooldown = make("Frame", {
		Name = "Cooldown",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = color(BLACK),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	}, inner)

	local selected = make("Frame", {
		Name = "Selected",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color(palette.accent),
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 7,
	}, frame)
	addCorner(selected, 0, sizes.cornerSlot)

	local countLabel = label(inner, {
		name = "Count",
		text = "",
		font = UiTheme.fonts.bold,
		textSize = 13,
		xAlign = Enum.TextXAlignment.Right,
		yAlign = Enum.TextYAlignment.Bottom,
		size = UDim2.new(1, -4, 0, 16),
		position = UDim2.new(0, 0, 1, -2),
		anchor = Vector2.new(0, 1),
		zIndex = 8,
	})
	countLabel.TextStrokeTransparency = 0.4
	countLabel.Visible = false

	local keyLabel = label(inner, {
		name = "Key",
		text = props.keyLabel or "",
		font = UiTheme.fonts.bold,
		textSize = 11,
		color = palette.textDim,
		size = UDim2.fromOffset(12, 14), -- content is 1-9 or 0 only; keeps the rarity pips clear
		position = UDim2.fromOffset(3, 1),
		zIndex = 8,
	})
	keyLabel.TextStrokeTransparency = 0.4

	local slot = { frame = frame }

	-- Rarity rings and pips: state comes from selection and whether the slot holds an item.
	local slotRarity, isMixed, hasItem, isSelected = "Common", false, false, false
	local function restyle()
		local state = if isSelected then "selected" elseif hasItem then "normal" else "locked"
		if isMixed then
			UiKit.styleMixedCell(frame, state, { corner = sizes.cornerSlot })
		else
			UiKit.styleCell(frame, slotRarity, state, { corner = sizes.cornerSlot })
		end
	end
	restyle()

	function slot.setItem(itemId, rarity)
		if itemId == nil then
			for _, child in ipairs(icon:GetChildren()) do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			hasItem, slotRarity, isMixed = false, "Common", false
			restyle()
			countLabel.Visible = false
			return
		end
		UiKit.drawIcon(icon, itemId)
		if rarity == nil then
			local def = ItemData.Get(itemId)
			rarity = def and def.rarity
		end
		hasItem, slotRarity, isMixed = true, rarity or "Common", rarity == false
		restyle()
	end

	function slot.setCount(n)
		local text = UiLayout.formatCount(n)
		countLabel.Text = text
		countLabel.Visible = text ~= ""
	end

	function slot.setSelected(on)
		isSelected = on == true
		selected.Visible = isSelected
		restyle()
	end

	-- fraction of the slot still on cooldown (0 = ready, 1 = just started); fills from the bottom.
	function slot.setCooldown(fraction)
		local f = UiLayout.clampFraction(fraction)
		cooldown.Visible = f > 0
		cooldown.Size = UDim2.fromScale(1, f)
	end

	function slot.setKeyLabel(text)
		keyLabel.Text = text or ""
	end

	function slot.destroy()
		frame:Destroy()
	end

	return slot
end

---------------------------------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------------------------------

-- props: parent (a ScreenGui or Frame), width. Returns
-- { frame, setItem(itemId, extraLines, rarity), moveTo(x, y, viewW, viewH), show, hide, destroy }.
-- setItem rarity: nil = the rarity of the definition, a rarity name = that one, false = unknown or mixed (none is named).
-- moveTo coordinates are in the parent's space (the caller accounts for the GUI inset).
function UiKit.tooltip(props)
	props = props or {}
	local width = props.width or sizes.tooltipWidth
	local frame = make("Frame", {
		Name = "Tooltip",
		Size = UDim2.fromOffset(width, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = color(palette.backgroundDeep),
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 100,
	}, props.parent)
	addCorner(frame, 0, sizes.cornerSlot)
	local stroke = addStroke(frame, palette.border, sizes.strokeSlot, 0)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, frame)
	make("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 3),
	}, frame)

	local function line(order, text, rgb, fontName, textSize)
		return label(frame, {
			name = "Line" .. order,
			text = text,
			font = fontName,
			textSize = textSize,
			color = rgb,
			wrapped = true,
			size = UDim2.fromScale(1, 0),
			autoSize = Enum.AutomaticSize.Y,
			zIndex = 101,
		})
	end

	local nameLine = line(1, "", palette.text, UiTheme.fonts.bold, 16)
	nameLine.LayoutOrder = 1
	local typeLine = line(2, "", palette.textDim, UiTheme.fonts.medium, 12)
	typeLine.LayoutOrder = 2
	local descLine = line(3, "", palette.text, UiTheme.fonts.regular, 13)
	descLine.LayoutOrder = 3
	local statsLine = line(4, "", palette.accent, UiTheme.fonts.medium, 13)
	statsLine.LayoutOrder = 4

	local tip = { frame = frame }

	function tip.setItem(itemId, extraLines, rarity)
		local def = ItemData.Get(itemId)
		if not def then
			nameLine.Text = tostring(itemId)
			nameLine.TextColor3 = color(palette.text)
			typeLine.Text = ""
			descLine.Text = ""
			statsLine.Text = ""
			statsLine.Visible = false
			stroke.Color = color(palette.border)
			return
		end
		if rarity == nil then
			rarity = def.rarity or "Common"
		end
		nameLine.Text = def.Name or tostring(itemId)
		nameLine.TextColor3 = color(if rarity then UiTheme.rarityTextColor(rarity) else palette.text)
		typeLine.Text = (if rarity then rarity .. " " else "") .. (def.Type or "")
		descLine.Text = def.Description or ""
		local stats = {}
		-- Definition damage, not the rolled one: the stats view shows that (docs/WEAPON-ITEMS.md).
		if def.Damage then
			table.insert(stats, "Damage: " .. def.Damage)
		end
		if def.HarvestBonus then
			table.insert(stats, "+" .. def.HarvestBonus .. " per harvest")
		end
		if def.HealAmount and def.HealAmount > 1 then
			table.insert(stats, "Restores " .. def.HealAmount .. " health")
		end
		local healing = HealingUse.describe(def)
		if healing then
			table.insert(stats, healing)
		end
		if extraLines then
			for _, extra in ipairs(extraLines) do
				table.insert(stats, tostring(extra))
			end
		end
		statsLine.Text = table.concat(stats, "\n")
		statsLine.Visible = #stats > 0
		stroke.Color = color(if rarity then UiTheme.rarityColor(rarity) else palette.border)
	end

	function tip.moveTo(x, y, viewW, viewH)
		local size = frame.AbsoluteSize
		local w = if size.X > 0 then size.X else width
		local h = if size.Y > 0 then size.Y else 120
		local pos = UiLayout.tooltipPosition(x, y, w, h, viewW, viewH, sizes.tooltipMargin)
		frame.Position = UDim2.fromOffset(pos.x, pos.y)
	end

	function tip.show()
		frame.Visible = true
	end

	function tip.hide()
		frame.Visible = false
	end

	function tip.destroy()
		frame:Destroy()
	end

	return tip
end

---------------------------------------------------------------------------------------------------
-- Bar
---------------------------------------------------------------------------------------------------

-- Grey used for a bar whose value is missing (matches the old HUD's missing-value grey).
local MISSING_RGB = { 110, 104, 96 }

-- props: parent, name, size, position, anchorPoint, label, color (rgb table), textSize, valueScale
-- (width share of the value text, 0.4 by default; 1 gives it the whole bar and hides the label), kit (true: the navy
-- look of the vitals HUD, UiTheme.kitPalette; fill colour and everything else unchanged).
-- Returns { frame, setFraction(f, text), setColor(rgb), setMissing(isMissing), destroy }.
-- The fill's UIGradient multiplies BackgroundColor3, so the gradient is neutral (white to light grey):
-- the fill colour stays the colour the caller asked for.
function UiKit.bar(props)
	props = props or {}
	local fillRgb = props.color or palette.health
	local valueScale = UiLayout.clampFraction(props.valueScale or 0.4)
	local backRgb = if props.kit then UiTheme.kitPalette.cell else palette.backgroundDeep
	local frame = make("Frame", {
		Name = props.name or "Bar",
		Size = props.size or UDim2.fromOffset(180, sizes.barHeight + 4),
		Position = props.position or UDim2.fromScale(0, 0),
		AnchorPoint = props.anchorPoint or Vector2.new(0, 0),
		BackgroundColor3 = color(backRgb),
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, props.parent)
	addCorner(frame, 0, sizes.cornerBar)
	addStroke(frame, if props.kit then UiTheme.kitPalette.button else palette.borderDark, sizes.strokeThin, 0)

	local fill = make("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color(fillRgb),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, frame)
	addGradient(fill, WHITE, { 190, 190, 190 }, 90)
	addCorner(fill, 0, sizes.cornerBar)

	local name = label(frame, {
		name = "Label",
		text = props.label or "",
		font = UiTheme.fonts.bold,
		textSize = props.textSize or 11,
		size = UDim2.new(1 - valueScale, -6, 1, 0),
		position = UDim2.fromOffset(6, 0),
		zIndex = 3,
	})
	name.TextStrokeTransparency = 0.5
	name.Visible = valueScale < 1
	local value = label(frame, {
		name = "Value",
		text = "",
		font = UiTheme.fonts.medium,
		textSize = props.textSize or 11,
		xAlign = Enum.TextXAlignment.Right,
		size = UDim2.new(valueScale, -6, 1, 0),
		position = UDim2.fromScale(1 - valueScale, 0),
		zIndex = 3,
	})
	value.TextStrokeTransparency = 0.5

	local bar = { frame = frame }

	function bar.setFraction(fraction, text)
		fill.Size = UDim2.fromScale(UiLayout.clampFraction(fraction), 1)
		value.Text = text or ""
	end

	function bar.setColor(rgb)
		fill.BackgroundColor3 = color(rgb)
	end

	-- For a thin bar: only the value, centred over the whole width in this text size; nil = back to label and value.
	function bar.setValueOnly(textSize)
		local only = textSize ~= nil
		name.Visible = not only and valueScale < 1
		value.TextSize = textSize or props.textSize or 11
		value.TextXAlignment = if only then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
		value.Size = if only then UDim2.fromScale(1, 1) else UDim2.new(valueScale, -6, 1, 0)
		value.Position = UDim2.fromScale(if only then 0 else 1 - valueScale, 0)
	end

	-- A missing value greys the whole bar and empties the fill (the caller sets the "--" text).
	function bar.setMissing(isMissing)
		if isMissing == true then
			frame.BackgroundColor3 = color(MISSING_RGB)
			fill.Size = UDim2.fromScale(0, 1)
		else
			frame.BackgroundColor3 = color(backRgb)
		end
	end

	function bar.destroy()
		frame:Destroy()
	end

	return bar
end

return UiKit
