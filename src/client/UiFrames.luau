--[[
	UiFrames: opt-in helper for the ornate nine-slice frame art (window, panel, parchment, button, slot, tab, banner).
	Plain functions, no state owner, no per-frame work, no asset ids in this file (they live in the shared UiFrameImages
	module). UiKit.panel is NOT affected; a panel opts in by calling this module.

	Every frame is an ImageLabel with ScaleType.Slice. SliceCenter comes from the art's margins; SliceScale is derived
	from the pixel size of the control (UiFrameImages.sliceScale), so the margins never exceed a small control.

	Buttons stay TextButtons (their Text, TextColor3 and TextTransparency keep working, and Activated is the one input
	path). With ZIndexBehavior.Sibling a child draws ABOVE its parent, so a child image would cover the button text:
	UiFrames.behind puts the image next to the button as a sibling with a lower ZIndex and keeps Position, Size and
	Visible in step (property signals). The caller keeps the button in its own parent (no wrapper frame). The image is
	destroyed with the parent, not with the button alone.

	ModuleScript (not a LocalScript). Rendering: seen in Studio on desktop size (local test build, 2026-12-26); hover/press, small screens, and the later track-colour and cost-label fixes not yet seen.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LOAD_TIMEOUT = 10

local sharedFolder = ReplicatedStorage:WaitForChild("Eldoria", LOAD_TIMEOUT)
if not sharedFolder then
	error("[UiFrames] ReplicatedStorage.Eldoria not found; UI cannot be built.")
end
local imagesModule = sharedFolder:WaitForChild("UiFrameImages", LOAD_TIMEOUT)
if not imagesModule then
	error("[UiFrames] shared module UiFrameImages not found within " .. LOAD_TIMEOUT .. "s.")
end
local UiFrameImages = require(imagesModule)

local UiFrames = {}

UiFrames.DIM_TRANSPARENCY = 0.5 -- ImageTransparency of a disabled frame

-- Pixel size of a UDim2 whose scale parts are zero; `hint` (Vector2) is used for the axes that have a scale.
local function pixels(size, hint)
	local x = size.X.Offset
	local y = size.Y.Offset
	if size.X.Scale ~= 0 and hint then
		x = hint.X
	end
	if size.Y.Scale ~= 0 and hint then
		y = hint.Y
	end
	return x, y
end

-- Applies the image, the slice rectangle and the scale for a control of w x h pixels. Returns false without an image.
-- art: another art source { IMAGES, SLICES } (UiRaceFrameImages); default the frames of UiFrameImages.
function UiFrames.applySlice(image, kind, width, height, art)
	local slices = art and art.SLICES
	local id = UiFrameImages.imageFor(kind, art and art.IMAGES)
	local x0, y0, x1, y1 = UiFrameImages.centerRect(kind, slices)
	if id == nil or x0 == nil then
		return false
	end
	image.Image = id
	image.ScaleType = Enum.ScaleType.Slice
	image.SliceCenter = Rect.new(x0, y0, x1, y1)
	image.SliceScale = UiFrameImages.sliceScale(kind, width, height, slices)
	return true
end

-- A frame image. props: parent, name, kind, size (UDim2), position, anchorPoint, zIndex, visible, pixelSize (Vector2,
-- for sizes with a scale part), color (Color3), transparency, art (see applySlice). Returns the ImageLabel, or nil for an unknown kind.
function UiFrames.image(props)
	if UiFrameImages.imageFor(props.kind, props.art and props.art.IMAGES) == nil then
		return nil
	end
	local image = Instance.new("ImageLabel")
	image.Name = props.name or ("Frame_" .. props.kind)
	image.BackgroundTransparency = 1
	image.BorderSizePixel = 0
	image.Active = false
	image.Size = props.size or UDim2.fromScale(1, 1)
	image.Position = props.position or UDim2.new()
	image.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	image.ZIndex = props.zIndex or 1
	image.Visible = props.visible ~= false
	if props.color then
		image.ImageColor3 = props.color
	end
	image.ImageTransparency = props.transparency or 0
	local width, height = pixels(image.Size, props.pixelSize)
	UiFrames.applySlice(image, props.kind, width, height, props.art)
	image.Parent = props.parent
	return image
end

-- A frame image directly behind `object` (a TextButton or TextLabel): same parent, Position, Size and AnchorPoint,
-- ZIndex one lower. The object loses its own background. Visible, Position and Size follow the object.
-- Returns the ImageLabel or nil (no image: the object keeps its look).
function UiFrames.behind(object, kind, opts)
	opts = opts or {}
	local parent = object.Parent
	if parent == nil then
		return nil
	end
	local image = UiFrames.image({
		parent = parent,
		name = (opts.name or object.Name) .. "Frame",
		kind = kind,
		size = object.Size,
		position = object.Position,
		anchorPoint = object.AnchorPoint,
		zIndex = object.ZIndex - 1,
		visible = object.Visible ~= false,
		pixelSize = opts.pixelSize,
		art = opts.art,
	})
	if image == nil then
		return nil
	end
	object.BackgroundTransparency = 1
	local function sync()
		image.Position = object.Position
		image.Size = object.Size
		image.Visible = object.Visible ~= false
		local width, height = pixels(object.Size, opts.pixelSize)
		image.SliceScale = UiFrameImages.sliceScale(kind, width, height, opts.art and opts.art.SLICES)
	end
	object:GetPropertyChangedSignal("Visible"):Connect(sync)
	object:GetPropertyChangedSignal("Position"):Connect(sync)
	object:GetPropertyChangedSignal("Size"):Connect(sync)
	return image
end

-- Dims or restores a frame image (a disabled button). Safe on nil.
function UiFrames.setDim(image, dim)
	if image then
		image.ImageTransparency = if dim then UiFrames.DIM_TRANSPARENCY else 0
	end
end

return UiFrames
