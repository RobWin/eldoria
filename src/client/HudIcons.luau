--[[
	Eldoria HUD icons (client presentation, ModuleScript). Small vector-style icons drawn from Frames, no font glyphs
	(glyph coverage of Roblox fonts is unconfirmed), and HudIcons.skin, which lays the uploaded icon atlas of the phone
	HUD over such a drawn look. No asset ids here: the caller passes the atlas (HudIconAtlas).
	heart, foot and bolt (parent, size, rgb) return the square container (anchored top-left,
	caller positions it). Item-style icons (food, flask) come from UiKit.drawIcon.
]]

local HudIcons = {}

local PRESS_ON = Color3.fromRGB(140, 140, 140) -- multiplies the atlas colours: ring and icon go darker while pressed
local PRESS_OFF = Color3.fromRGB(255, 255, 255)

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

-- Background and gold border of a code-drawn round button: the fallback of its atlas ring.
function HudIcons.setFrame(button: any, shown: boolean, transparency: number)
	button.BackgroundTransparency = if shown then transparency else 1
	local stroke = button:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Enabled = shown
	end
end

--[[
	Atlas art on `host`: a ring, an icon or both, off until enable(true). The code-drawn look of the host is the fallback:
	onShown(true) hides it once the images are loaded; onShown(false) brings it back (art switched off, or the image of
	another race still loading). An image that never loads therefore replaces nothing.
	options: atlas = HudIconAtlas; owner, raceAttribute = whose race picks the image (followed on change);
	  ring, icon = tile names or nil; onShown = function(shown);
	  scale = extra size factor; press = true dims ring and icon (ImageColor3) while a finger is on the host;
	  padX, padBottom = pixels of the host's UIPadding (left + right, bottom), which would shrink the images.
	Returns { enable(on), set(ring, icon), dim(transparency of the icon) }.
]]
function HudIcons.skin(host: any, options: any): any
	local atlas = options.atlas
	local padX, padBottom = options.padX or 0, options.padBottom or 0
	local enabled, shown = false, false
	local images: { [string]: any } = {}

	local function refresh()
		local loaded = enabled
		for _, image in pairs(images) do
			loaded = loaded and image.IsLoaded == true
		end
		if loaded ~= shown then
			shown = loaded
			options.onShown(shown)
		end
	end

	local function newImage(name: string, zIndex: number)
		local image = Instance.new("ImageLabel")
		image.Name = name
		image.BackgroundTransparency = 1
		image.AnchorPoint = Vector2.new(0.5, 0.5)
		image.Position = UDim2.new(0.5, 0, 0.5, padBottom / 2)
		image.ZIndex = zIndex
		image.Visible = false
		local square = Instance.new("UIAspectRatioConstraint")
		square.AspectRatio = 1
		square.Parent = image
		image:GetPropertyChangedSignal("IsLoaded"):Connect(refresh)
		image.Parent = host
		return image
	end

	local function setTile(image: any, name: string, scale: number)
		local rect = atlas.RECTS[name]
		image.ImageRectOffset = Vector2.new(rect.x, rect.y)
		image.ImageRectSize = Vector2.new(rect.w, rect.h)
		scale *= options.scale or 1
		image.Size = UDim2.new(scale, scale * padX, scale, scale * padBottom)
	end

	local skin = {}

	function skin.set(ring: string?, icon: string?)
		if images.ring and ring then
			setTile(images.ring, ring, atlas.ringScale(ring))
		end
		if images.icon and icon then
			setTile(images.icon, icon, atlas.iconScale(ring))
		end
	end

	local releasePress = function() end

	function skin.enable(on: boolean)
		enabled = on
		if not on then
			releasePress()
		end
		for _, image in pairs(images) do
			image.Visible = on
		end
		refresh()
	end

	function skin.dim(transparency: number)
		images.icon.ImageTransparency = transparency
	end

	-- Press feedback: the finger that went down on the host dims the images until that very InputObject ends or is
	-- cancelled (a finger that slid off sends no InputEnded to the host), or the host is hidden or the skin switched off.
	if options.press then
		local pressed: any, watching: { RBXScriptConnection } = nil, {}
		local function tint(color: Color3)
			for _, image in pairs(images) do
				image.ImageColor3 = color
			end
		end
		releasePress = function()
			for _, connection in watching do
				connection:Disconnect()
			end
			watching, pressed = {}, nil
			tint(PRESS_OFF)
		end
		local function ended(input: any)
			return input.UserInputState == Enum.UserInputState.End
				or input.UserInputState == Enum.UserInputState.Cancel
		end
		host.InputBegan:Connect(function(input: any)
			local kind = input.UserInputType
			if
				not enabled or (kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1)
			then
				return
			end
			releasePress()
			pressed = input
			tint(PRESS_ON)
			table.insert(
				watching,
				input:GetPropertyChangedSignal("UserInputState"):Connect(function()
					if pressed == input and ended(input) then
						releasePress()
					end
				end)
			)
		end)
		host.InputEnded:Connect(function(input: any)
			if input == pressed then
				releasePress()
			end
		end)
		host:GetPropertyChangedSignal("Visible"):Connect(function()
			if not host.Visible then
				releasePress()
			end
		end)
	end

	local function setRace()
		local id = atlas.imageFor(options.owner:GetAttribute(options.raceAttribute))
		for _, image in pairs(images) do
			image.Image = id
		end
		refresh()
	end

	if options.ring then
		images.ring = newImage("AtlasRing", 1)
	end
	if options.icon then
		images.icon = newImage("AtlasIcon", 2)
	end
	skin.set(options.ring, options.icon)
	setRace()
	options.owner:GetAttributeChangedSignal(options.raceAttribute):Connect(setRace)
	return skin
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
