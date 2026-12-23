--[[
	Eldoria HUD icons (client presentation, ModuleScript). Small vector-style icons drawn from Frames,
	no uploaded assets and no font glyphs (glyph coverage of Roblox fonts is unconfirmed).
	heart(parent, size, rgb) and foot(parent, size, rgb) return the square container (anchored top-left,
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

return HudIcons
