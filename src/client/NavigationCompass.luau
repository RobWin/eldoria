--[[
	Eldoria navigation - compass bar (client presentation, ModuleScript).
	A fixed pool of tick/label frames is created once; update() only repositions them (no Instance or
	table creation per call). The waypoint dot is clamped to the bar edge and dimmed when it lies
	outside the +-HALF_FOV window. There is never distance text on the bar.
	API: create(parent, NavigationMath, UiTheme, { NavigationParty, NavigationShapes }) ->
	{ setVisible, update(heading, bearingOrNil, showDot), setPings(heading, bearingsBySlot), setDistance, destroy }
]]

local HALF_FOV = 90
local TICK_STEP = 15
local SLOTS = 360 // TICK_STEP -- one fixed tick + label per 15 degrees: nothing is reassigned while turning
local FADE_FROM = 0.65 -- labels and ticks fade out over the outer third of the bar
local BAR_WIDTH = 520
local BAR_HEIGHT = 34

local Compass = {}

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

function Compass.create(parent: Instance, NavigationMath, UiTheme, deps)
	local palette = UiTheme.palette

	local root = Instance.new("Frame")
	root.Name = "Compass"
	root.AnchorPoint = Vector2.new(0.5, 0)
	root.Position = UDim2.new(0.5, 0, 0, 14)
	root.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
	root.BackgroundColor3 = rgb(palette.backgroundDeep)
	root.BackgroundTransparency = 0.45
	root.BorderSizePixel = 0
	root.ClipsDescendants = true
	root.Active = false
	root.Parent = parent

	local stroke = Instance.new("UIStroke")
	stroke.Color = rgb(palette.borderDark)
	stroke.Transparency = 0.3
	stroke.Parent = root

	local ticks, labels = {}, {}
	for i = 1, SLOTS do
		local deg = (i - 1) * TICK_STEP
		local text = NavigationMath.cardinalLabel(deg)
		if text == nil and deg % 30 == 0 then
			text = tostring(deg)
		end
		local major = deg % 45 == 0
		local tick = Instance.new("Frame")
		tick.Name = "Tick" .. i
		tick.AnchorPoint = Vector2.new(0.5, 1)
		tick.BorderSizePixel = 0
		tick.BackgroundColor3 = rgb(palette.textDim)
		tick.Size = UDim2.fromOffset(if major then 2 else 1, if major then 12 else 7)
		tick.Visible = false
		tick.Parent = root
		ticks[i] = tick

		local label = Instance.new("TextLabel")
		label.Name = "Label" .. i
		label.AnchorPoint = Vector2.new(0.5, 0)
		label.Size = UDim2.fromOffset(40, 16)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = 13
		label.TextColor3 = if text ~= nil and #text == 1 then rgb(palette.accent) else rgb(palette.text)
		label.Text = text or ""
		label.Visible = false
		label.Parent = root
		labels[i] = if text ~= nil then label else false
	end

	-- Centre marker with the heading readout.
	local centre = Instance.new("TextLabel")
	centre.Name = "Heading"
	centre.AnchorPoint = Vector2.new(0.5, 0)
	centre.Size = UDim2.fromOffset(56, 18)
	centre.BackgroundColor3 = rgb(palette.backgroundDeep)
	centre.BackgroundTransparency = 0.3
	centre.BorderSizePixel = 0
	centre.Font = Enum.Font.GothamBold
	centre.TextSize = 14
	centre.TextColor3 = rgb(palette.accent)
	centre.Text = "0"
	centre.Parent = parent
	centre.Position = UDim2.new(0.5, 0, 0, 14 + BAR_HEIGHT + 2)

	-- Waypoint distance readout next to the heading box (owner: distance in every mode). Not on the bar itself.
	local distanceLabel = Instance.new("TextLabel")
	distanceLabel.Name = "WaypointDistance"
	distanceLabel.AnchorPoint = Vector2.new(0, 0)
	distanceLabel.Position = UDim2.new(0.5, 34, 0, 14 + BAR_HEIGHT + 2)
	distanceLabel.Size = UDim2.fromOffset(110, 18)
	distanceLabel.BackgroundTransparency = 1
	distanceLabel.Font = Enum.Font.GothamMedium
	distanceLabel.TextSize = 13
	distanceLabel.TextXAlignment = Enum.TextXAlignment.Left
	distanceLabel.TextColor3 = rgb(palette.danger)
	distanceLabel.Text = ""
	distanceLabel.Visible = false
	distanceLabel.Parent = parent
	local lastDistance = -1

	local needle = Instance.new("Frame")
	needle.Name = "Needle"
	needle.AnchorPoint = Vector2.new(0.5, 0)
	needle.Position = UDim2.fromScale(0.5, 0)
	needle.Size = UDim2.fromOffset(2, BAR_HEIGHT)
	needle.BackgroundColor3 = rgb(palette.accent)
	needle.BorderSizePixel = 0
	needle.Parent = root

	local dot = Instance.new("Frame")
	dot.Name = "WaypointDot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(10, 10)
	dot.BackgroundColor3 = rgb(palette.danger)
	dot.BorderSizePixel = 0
	dot.Visible = false
	dot.Parent = root
	-- Race icon replaces the dot when an image id is set (setIcon); same position and dimming rules.
	local icon = Instance.new("ImageLabel")
	icon.Name = "WaypointIcon"
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Size = UDim2.fromOffset(20, 20)
	icon.BackgroundTransparency = 1
	icon.ZIndex = 3
	icon.Visible = false
	icon.Parent = root
	local iconId: string? = nil
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot

	-- Party ping dots (pooled, one per slot, same shape/colour as the sender's identity).
	local pingDots = {}
	for slot = 1, 4 do
		local dotShape = deps.NavigationShapes.create(root, deps.NavigationParty.APPEARANCES[slot], 9)
		dotShape.ZIndex = 3
		pingDots[slot] = dotShape
	end
	local lastPings = { -1, -1, -1, -1 }

	local self = {}
	local lastHeading = -1
	local lastBearing = -1
	local lastShowDot = false
	local lastIconId: string? = nil
	local lastLoaded = false

	-- studs to the waypoint, or nil to hide; text is rebuilt only when the rounded value changes.
	function self.setDistance(studs: number?)
		if studs == nil then
			if lastDistance ~= -1 then
				lastDistance = -1
				distanceLabel.Visible = false
			end
			return
		end
		local rounded = math.floor(studs / 5 + 0.5) * 5
		if rounded ~= lastDistance then
			lastDistance = rounded
			distanceLabel.Text = rounded .. " studs"
			distanceLabel.Visible = true
		end
	end

	-- bearings[slot] = degrees or nil. Cheap: 4 slots, positions only, no allocation.
	function self.setPings(heading: number, bearings)
		for slot = 1, 4 do
			local b = bearings[slot]
			local key = if b == nil then -1 else b + heading * 1000
			if key ~= lastPings[slot] then
				lastPings[slot] = key
				if b == nil then
					pingDots[slot].Visible = false
				else
					local _, offset = NavigationMath.compassOffset(heading, b, HALF_FOV)
					pingDots[slot].Position = UDim2.fromScale(0.5 + offset * 0.5, 0.5)
					pingDots[slot].Visible = true
				end
			end
		end
	end

	function self.setIcon(id: string?)
		if id ~= iconId then
			iconId = id
			icon.Image = id or ""
		end
	end

	function self.setVisible(visible: boolean)
		root.Visible = visible
		centre.Visible = visible
		distanceLabel.Visible = visible and lastDistance ~= -1
	end

	-- heading: degrees; bearing: degrees or nil (no waypoint); showDot: rules and waypoint present.
	-- Every tick keeps its own pooled frame (slot = degrees / 15); a turn only moves and fades them, so no
	-- label changes text or appears twice. Positions are whole pixels so the text does not shimmer.
	function self.update(heading: number, bearing: number?, showDot: boolean)
		local b = if bearing ~= nil and showDot then bearing else -1
		if
			math.abs(heading - lastHeading) < 0.02
			and b == lastBearing
			and showDot == lastShowDot
			and iconId == lastIconId
			and icon.IsLoaded == lastLoaded
		then
			return
		end
		lastHeading, lastBearing, lastShowDot, lastIconId, lastLoaded =
			heading, b, showDot, iconId, icon.IsLoaded

		for i = 1, SLOTS do
			local tick, label = ticks[i], labels[i]
			local visible, offset = NavigationMath.compassOffset(heading, (i - 1) * TICK_STEP, HALF_FOV)
			if visible then
				local px = math.floor(BAR_WIDTH * (0.5 + offset * 0.5) + 0.5)
				local fade = math.clamp((math.abs(offset) - FADE_FROM) / (1 - FADE_FROM), 0, 1)
				tick.Position = UDim2.new(0, px, 1, 0)
				tick.BackgroundTransparency = fade
				tick.Visible = true
				if label then
					label.Position = UDim2.fromOffset(px, 1)
					label.TextTransparency = fade
					label.Visible = true
				end
			else
				tick.Visible = false
				if label then
					label.Visible = false
				end
			end
		end
		centre.Text = tostring(math.floor(heading + 0.5) % 360)

		if showDot and bearing ~= nil then
			local visible, offset = NavigationMath.compassOffset(heading, bearing, HALF_FOV)
			local px = math.floor(BAR_WIDTH * (0.5 + offset * 0.5) + 0.5)
			local transparency = if visible then 0 else 0.6
			-- The coloured dot is always drawn (also at the bar edge for an off-screen waypoint); the race icon
			-- sits on top of it when its image id is set.
			dot.Position = UDim2.new(0, px, 0.5, 0)
			dot.BackgroundTransparency = transparency
			-- The dot is the fallback: hidden once the race icon has actually loaded.
			dot.Visible = iconId == nil or not icon.IsLoaded
			icon.Position = UDim2.new(0, px, 0.5, 0)
			icon.ImageTransparency = transparency
			icon.Visible = iconId ~= nil
		else
			dot.Visible = false
			icon.Visible = false
		end
	end

	function self.destroy()
		root:Destroy()
		centre:Destroy()
		distanceLabel:Destroy()
	end

	return self
end

return Compass
