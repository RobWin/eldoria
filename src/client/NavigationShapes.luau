--[[
	Eldoria navigation - party identity shapes (client presentation, ModuleScript).
	create(parent, appearance, size) -> GuiObject drawn as the appearance's symbol in its colour:
	circle, square, diamond are Frames; triangle is a text glyph. Anchored at its centre, hidden at start.
]]

local Shapes = {}

function Shapes.create(parent: Instance, appearance, size: number): GuiObject
	local c = appearance.color
	local color = Color3.fromRGB(c[1], c[2], c[3])
	local object: GuiObject
	if appearance.symbol == "triangle" then
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = size + 4
		label.TextColor3 = color
		label.Text = "▲"
		object = label
	else
		local frame = Instance.new("Frame")
		frame.BackgroundColor3 = color
		frame.BorderSizePixel = 0
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.new(0, 0, 0)
		stroke.Thickness = 1
		stroke.Parent = frame
		if appearance.symbol == "circle" then
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(1, 0)
			corner.Parent = frame
		elseif appearance.symbol == "diamond" then
			frame.Rotation = 45
		end
		object = frame
	end
	object.Name = "Party" .. appearance.slot
	object.AnchorPoint = Vector2.new(0.5, 0.5)
	object.Size = UDim2.fromOffset(size, size)
	object.Visible = false
	object.ZIndex = 4
	object.Parent = parent
	return object
end

return Shapes
