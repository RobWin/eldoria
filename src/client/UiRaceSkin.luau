--[[
	UiRaceSkin: draws the navy and gold race art (UiRaceFrameImages) onto the inventory, equipment, loot and hideout
	windows. Presentation only: no state owner, no asset ids here, no per-frame work. Its only connections are an
	IsLoaded and a Destroying listener per cell image (slot and ring), made with the image; Destroying frees the entry.

	The panels load it optionally and keep their code-drawn look without it. Every function keeps an opaque navy
	background under the art, so an image that fails to load (or is moderated) leaves a readable window. A missing or
	malformed id changes no ring and no frame.

	Cells: Skin.cell is called AFTER kit.styleCell / kit.styleMixedCell, after every restyle, and reuses one slot image
	("KitSlot") and one rarity ring image ("KitRing") per cell. While the ring shows the rarity the code pips are hidden;
	a thin code border in the rarity colour stays. A selected cell shows the glowing slot instead of the ring (pips
	back); a mixed ("?") or empty cell has no ring. An image that has not loaded replaces nothing: the pips wait for
	the ring image, the code selection ring for the slot image, the thin border and hidden glow for both.

	ModuleScript. Studio rendering is UNVERIFIED.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[UiRaceSkin] ReplicatedStorage.Eldoria not found.")
end

local function loadShared(name)
	local module = sharedFolder:WaitForChild(name, LOAD_TIMEOUT)
	if not module then
		error("[UiRaceSkin] shared module " .. name .. " not found within " .. LOAD_TIMEOUT .. "s.")
	end
	return require(module)
end

local UiFrameImages = loadShared("UiFrameImages")
local UiTheme = loadShared("UiTheme")

local framesModule = script.Parent:WaitForChild("UiFrames", LOAD_TIMEOUT)
if not framesModule then
	error("[UiRaceSkin] UiFrames not found within " .. LOAD_TIMEOUT .. "s.")
end
local UiFrames = require(framesModule)

local TITLE_X = 26 -- the window title starts right of the gold corner bracket
local Z_WINDOW, Z_SLOT, Z_RING = 0, 0, 2 -- ring above the item icon (1), below the stack count (3)

local Skin = {}

Skin.art = loadShared("UiRaceFrameImages")

function Skin.color(name)
	local rgb = UiTheme.kitPalette[name]
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

function Skin.has(kind)
	return UiFrameImages.imageFor(kind, Skin.art.IMAGES) ~= nil
end

-- Cream (or role coloured) heavy text for a label or button.
function Skin.text(label, role)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextColor3 = Skin.color(role or "text")
end

-- The opaque navy rectangle of a frame image itself.
local function backing(image, name)
	image.BackgroundColor3 = Skin.color(name)
	image.BackgroundTransparency = 0
	if not image:FindFirstChildOfClass("UICorner") then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = image
	end
end

-- props as UiFrames.image (kind = a race part). Returns the image or nil.
function Skin.frame(props, backingName)
	props.art = Skin.art
	local image = UiFrames.image(props)
	if image then
		backing(image, backingName or "window")
	end
	return image
end

-- The frame image behind a TextButton (see UiFrames.behind). Returns the image or nil (the button keeps its colour).
function Skin.behind(button, kind, pixelSize)
	if not Skin.has(kind) then
		return nil
	end
	local image = UiFrames.behind(button, kind, { art = Skin.art, pixelSize = pixelSize })
	if image then
		backing(image, "button")
	end
	return image
end

function Skin.button(button, kind)
	Skin.text(button)
	button.BackgroundColor3 = Skin.color("button")
	return Skin.behind(button, kind or "button")
end

-- Swaps a tab's frame image. false without the art (the caller keeps its own look).
function Skin.tab(image, selected, width, height)
	local kind = if selected then "tab-active" else "tab"
	return Skin.has(kind) and UiFrames.applySlice(image, kind, width, height, Skin.art)
end

local function hide(parent, name)
	local child = parent:FindFirstChild(name)
	if child then
		child.Visible = false
	end
end

local function disable(parent, className)
	local child = parent:FindFirstChildOfClass(className)
	if child then
		child.Enabled = false
	end
end

-- A UiKit.panel window of width x height pixels: its wood look (this instance only) makes way for the window art.
function Skin.panel(frame, width, height)
	frame.BackgroundColor3 = Skin.color("window")
	disable(frame, "UIGradient")
	local bar = frame:FindFirstChild("TitleBar")
	local title = bar and bar:FindFirstChild("Title")
	if title then
		Skin.text(title, "gold")
	end
	if not Skin.has("window") then
		return false
	end
	disable(frame, "UIStroke")
	hide(frame, "InnerFrame")
	for i = 1, 4 do
		hide(frame, "Ornament" .. i)
	end
	if bar then
		bar.BackgroundTransparency = 1
		disable(bar, "UIGradient")
		hide(bar, "TitleRule")
	end
	if title then
		title.Position = UDim2.fromOffset(TITLE_X, 2)
		title.Size = UDim2.new(1, -TITLE_X - 10, 1, 0)
	end
	if not frame:FindFirstChild("KitWindow") then
		UiFrames.image({
			parent = frame,
			name = "KitWindow",
			kind = "window",
			art = Skin.art,
			pixelSize = Vector2.new(width, height),
			zIndex = Z_WINDOW,
		})
	end
	return true
end

-- The code-drawn rings and pips of kit.styleCell, adjusted to the art that has loaded (else the code look stays).
-- cell: the latest Skin.cell call for these images. Safe to repeat: it also restores what it took away.
local function adjustRings(cell)
	local frame, info, ring = cell.frame, cell.info, cell.ring
	local selected = info.state == "selected"
	local slotLoaded = cell.slot.IsLoaded
	local ringLoaded = cell.ringShown and ring.IsLoaded
	local ready = slotLoaded and (not cell.ringShown or ringLoaded)
	local border = frame:FindFirstChild("RarityBorder")
	if border then
		border.Visible = not info.empty
		border.Stroke.Thickness = if not ready
			then UiTheme.cellRings(info.state)[1].thickness
			elseif selected then 2
			else 1
	end
	local glow = frame:FindFirstChild("RarityGlow")
	if glow then
		local codeGlow = glow.Stroke.Transparency < 1
		glow.Visible = not info.empty and (if ready then info.state == "hover" else codeGlow)
	end
	local mark = frame:FindFirstChild("RaritySelected")
	if mark then
		mark.Visible = selected and not slotLoaded -- the glowing slot shows the selection
	end
	if info.rarity and not info.mixed and not info.empty then
		for i = 1, UiTheme.rarityPips[info.rarity] or 0 do
			local pip = frame:FindFirstChild("Pip" .. i)
			if pip then
				pip.Visible = not ringLoaded
			end
		end
	end
end

-- Kit image -> the latest Skin.cell call that used it. A plain table: the cell refers back to its images, so a weak key
-- would never be collected; the entry is removed when the image is destroyed (see watch).
local cells = {}

-- Two listeners per kit image, connected when the image is created: IsLoaded redraws the cell, Destroying drops the
-- entry. Both use only the captured image (Destroying also fires for descendants).
local function watch(image)
	image:GetPropertyChangedSignal("IsLoaded"):Connect(function()
		local cell = cells[image]
		if cell then
			adjustRings(cell)
		end
	end)
	image.Destroying:Connect(function()
		cells[image] = nil
	end)
end

-- The slot image of a cell: a child, or (behind) a sibling behind a button that shows text of its own.
local function slotImage(frame, info, kind)
	local name = if info.behind then frame.Name .. "KitSlot" else "KitSlot"
	local image
	if info.behind then
		image = frame.Parent:FindFirstChild(name .. "Frame")
	else
		image = frame:FindFirstChild(name)
	end
	if image then
		return image
	end
	if info.behind then
		image = UiFrames.behind(frame, kind, {
			art = Skin.art,
			name = name,
			pixelSize = Vector2.new(info.width, info.height),
		})
	else
		image = UiFrames.image({ parent = frame, name = name, kind = kind, art = Skin.art, zIndex = Z_SLOT })
	end
	if image then
		watch(image)
	end
	return image
end

-- info: width, height (px), state (normal | hover | selected | locked), rarity (name), mixed, empty, dim,
-- zIndex (of the cell itself; a selected cell is raised one above it), behind (see slotImage), ringZIndex.
function Skin.cell(frame, info)
	local selected = info.state == "selected"
	local kind = if selected then "slot-selected" else "slot"
	frame.BackgroundColor3 = Skin.color("cell")
	if not Skin.has(kind) then
		return false
	end
	if info.zIndex then
		frame.ZIndex = info.zIndex + (if selected then 1 else 0)
	end
	local image = slotImage(frame, info, kind)
	if not image then
		return false
	end
	local scale = UiFrameImages.sliceScale("slot", info.width, info.height, Skin.art.SLICES)
	UiFrames.applySlice(image, kind, info.width, info.height, Skin.art)
	image.SliceScale = scale
	image.ImageTransparency = if info.dim then UiFrames.DIM_TRANSPARENCY else 0
	if info.behind then
		backing(image, "cell")
	else
		local pad = if selected then Skin.art.GLOW_PAD * scale else 0
		image.Position = UDim2.fromOffset(-pad, -pad)
		image.Size = UDim2.new(1, 2 * pad, 1, 2 * pad)
	end

	local ringKind = nil
	if info.rarity and not info.mixed and not info.empty then
		ringKind = "ring-" .. string.lower(info.rarity)
	end
	local ringShown = ringKind ~= nil and not selected and Skin.has(ringKind)
	local ring = frame:FindFirstChild("KitRing")
	if ringShown then
		if not ring then
			ring = UiFrames.image({
				parent = frame,
				name = "KitRing",
				kind = ringKind,
				art = Skin.art,
				pixelSize = Vector2.new(info.width, info.height),
				zIndex = info.ringZIndex or Z_RING,
			})
			watch(ring)
		end
		UiFrames.applySlice(ring, ringKind, info.width, info.height, Skin.art)
		ring.ImageTransparency = if info.dim then UiFrames.DIM_TRANSPARENCY else 0
		ring.Visible = true
	elseif ring then
		ring.Visible = false
	end
	local cell = { frame = frame, info = info, slot = image, ring = ring, ringShown = ringShown }
	cells[image] = cell
	if ring then
		cells[ring] = cell
	end
	adjustRings(cell)
	return true
end

-- A UiKit.slot frame (pixel sized) after slot.setItem. rarity: a rarity name, or false for the mixed look.
function Skin.kitSlot(frame, rarity)
	local applied = Skin.cell(frame, {
		rarity = rarity or nil,
		mixed = rarity == false,
		width = frame.Size.X.Offset,
		height = frame.Size.Y.Offset,
		ringZIndex = 3, -- above the slot's Inner (2), which holds the icon
	})
	local inner = frame:FindFirstChild("Inner")
	if applied and inner then
		inner.BackgroundTransparency = 1
		disable(inner, "UIGradient")
	end
end

return Skin
