--[[
	Eldoria HUD icons (client presentation, ModuleScript). Small vector-style icons drawn from Frames,
	no uploaded assets and no font glyphs (glyph coverage of Roblox fonts is unconfirmed).
	heart, foot and bolt (parent, size, rgb) return the square container (anchored top-left,
	caller positions it). Item-style icons (food, flask) come from UiKit.drawIcon.
]]

local HudIcons = {}

local function part(
	parent: Instance,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	round: boolean,
	rot: number?
)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(x, y)
	f.Size = UDim2.fromScale(w, h)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Rotation = rot or 0
	if round then
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.5, 0)
		c.Parent = f
	end
	f.Parent = parent
	return f
end

local function container(parent: Instance, size: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromOffset(size, size)
	f.Parent = parent
	return f
end

function HudIcons.heart(parent: Instance, size: number, rgb: { number }): Frame
	local c = container(parent, size)
	c.Name = "HeartIcon"
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	part(c, 0.3, 0.34, 0.46, 0.46, color, true)
	part(c, 0.7, 0.34, 0.46, 0.46, color, true)
	part(c, 0.5, 0.56, 0.5, 0.5, color, false, 45)
	return c
end

function HudIcons.foot(parent: Instance, size: number, rgb: { number }): Frame
	local c = container(parent, size)
	c.Name = "FootIcon"
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	part(c, 0.5, 0.64, 0.42, 0.62, color, true) -- sole
	part(c, 0.28, 0.2, 0.17, 0.17, color, true) -- toes
	part(c, 0.5, 0.12, 0.17, 0.17, color, true)
	part(c, 0.72, 0.2, 0.17, 0.17, color, true)
	return c
end

function HudIcons.bolt(parent: Instance, size: number, rgb: { number }): Frame
	local c = container(parent, size)
	c.Name = "BoltIcon"
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	part(c, 0.57, 0.28, 0.22, 0.56, color, false, 28)
	part(c, 0.5, 0.5, 0.6, 0.18, color, false, 12)
	part(c, 0.43, 0.72, 0.22, 0.56, color, false, 28)
	return c
end

-- Icon from a data list of parts (SlotKinds.get(kind).parts: { x, y, w, h, round, rot } as fractions of the square).
-- size nil = fills its parent (scale), else a square in pixels. The caller positions it. Frames only, no text.
function HudIcons.fromParts(parent: Instance, size: number?, parts: { any }, rgb: { number }): Frame
	local c = Instance.new("Frame")
	c.Name = "KindIcon"
	c.BackgroundTransparency = 1
	c.BorderSizePixel = 0
	c.Size = if size then UDim2.fromOffset(size, size) else UDim2.fromScale(1, 1)
	c.Parent = parent
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	for _, p in parts do
		part(c, p.x, p.y, p.w, p.h, color, p.round, p.rot)
	end
	return c
end

-- Sets the transparency of the drawn parts of a fromParts icon (0 = solid). Only the parts: the container stays clear.
function HudIcons.setTransparency(icon: Instance, transparency: number)
	for _, child in icon:GetChildren() do
		if child:IsA("Frame") then
			child.BackgroundTransparency = transparency
		end
	end
end

return HudIcons
