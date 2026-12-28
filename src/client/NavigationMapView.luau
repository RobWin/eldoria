--[[
	Eldoria navigation - map screen (client presentation, ModuleScript).
	create(parent, deps) builds a full-screen backdrop (an Active TextButton, so map clicks never reach
	the Tool.Activated combat path, tagged "EldoriaCursorPanel" so EldoriaMovement frees the mouse) and a
	map panel. The terrain image is drawn once (again by redraw() when the server survey arrives) into an
	EditableImage (WritePixelsBuffer); if AssetService:CreateEditableImage is unavailable pooled Frames
	are used: up to 128 x 128 cells, merged into horizontal runs of equal colour (height in 8 shades,
	isolated class specks removed; at most 4096 Frames, else a 64 x 64 raster), see NavigationRealm.fallbackRuns. Markers (own arrow, waypoint, POI pins) are pooled
	and repositioned at most every REFRESH_SECONDS while the map is open; nothing runs while it is closed.
	Hardcore: the rules say mapShowsPlayer = false, so the arrow is never created and the player position
	is never passed into this view. Exits of a run (state.exits) are shown in both modes and a click within
	SNAP_PIXELS of one takes its exact position. Left click sets the waypoint, right click or the button clears it.
	deps: { NavigationMath, NavigationRealm, NavigationParty, NavigationShapes, onPing(x, z), onClearPing(), UiTheme, realm, rules, getEffective(), onSetWaypoint(x, z),
	        onClearWaypoint(), onRequestClose(), getState() -> state, debug }
	state: { x, z (nil in hardcore), heading (nil in hardcore), waypoint = { x, z } | nil,
	         team = { [slot] = { x, z } } (empty in hardcore), pings = { [slot] = { x, z } },
	         pois = { poi... }, poiCount, exits = { { x, y, z }... } }
	Runtime behaviour is UNVERIFIED in Studio.
]]

local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")

local PARTY_SLOTS = 4
local REFRESH_SECONDS = 0.1
local IMAGE_SIZE = 512 -- smooth sampling (bilinear + relief), drawn in bands of BAND_ROWS rows
local BAND_ROWS = 64
local MAX_POI_PINS = 64
local MAX_PANEL = 600
local SNAP_PIXELS = 10 -- a left click this close to an exit marks the exit itself

local MapView = {}

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

function MapView.create(parent: Instance, deps)
	local NavigationMath = deps.NavigationMath
	local palette = deps.UiTheme.palette
	local realm = deps.realm
	local rules = deps.rules
	local extents = realm.extents
	local connections = {}
	local isOpen = false
	local loop: thread? = nil

	local backdrop = Instance.new("TextButton") -- sinks mouse input while the map is open
	backdrop.Name = "NavigationMap"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	backdrop.BackgroundTransparency = 0.45
	backdrop.BorderSizePixel = 0
	backdrop.AutoButtonColor = false
	backdrop.Text = ""
	backdrop.Active = true
	backdrop.Modal = true -- frees the mouse in first person / mouse-lock while the map is open
	backdrop.Visible = false
	backdrop.Parent = parent
	-- EldoriaMovement owns the mouse lock and releases it while a tagged GuiObject is visible.
	CollectionService:AddTag(backdrop, "EldoriaCursorPanel")

	local width = MAX_PANEL
	local height = MAX_PANEL
	local aspect = (extents.maxZ - extents.minZ) / (extents.maxX - extents.minX)
	if aspect > 1 then
		width = math.floor(MAX_PANEL / aspect)
	else
		height = math.floor(MAX_PANEL * aspect)
	end

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(width + 20, height + 70)
	frame.BackgroundColor3 = rgb(palette.panel)
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Parent = backdrop
	-- The panel shrinks to fit small viewports (clicks are read from AbsoluteSize, so they follow).
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local function fit()
		local camera = workspace.CurrentCamera
		local view = camera and camera.ViewportSize or Vector2.new(1280, 720)
		local size = frame.Size
		scale.Scale =
			math.clamp(math.min(view.X * 0.96 / size.X.Offset, view.Y * 0.9 / size.Y.Offset), 0.4, 1)
	end
	local stroke = Instance.new("UIStroke")
	stroke.Color = rgb(palette.border)
	stroke.Thickness = 2
	stroke.Parent = frame

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(10, 6)
	title.Size = UDim2.new(1, -120, 0, 24)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 16
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = rgb(palette.accent)
	title.Text = (realm.title or realm.id) .. (if rules.mapStyle == "paper" then "  (paper map)" else "")
	title.Parent = frame

	local clearButton = Instance.new("TextButton")
	clearButton.Name = "Clear"
	clearButton.AnchorPoint = Vector2.new(1, 0)
	clearButton.Position = UDim2.new(1, -10, 0, 6)
	clearButton.Size = UDim2.fromOffset(100, 24)
	clearButton.BackgroundColor3 = rgb(palette.panelLight)
	clearButton.BorderSizePixel = 0
	clearButton.Font = Enum.Font.GothamMedium
	clearButton.TextSize = 13
	clearButton.TextColor3 = rgb(palette.text)
	clearButton.Text = "Clear waypoint"
	clearButton.Parent = frame

	local mapImage = Instance.new("ImageLabel")
	mapImage.Name = "Image"
	mapImage.Position = UDim2.fromOffset(10, 36)
	mapImage.Size = UDim2.fromOffset(width, height)
	mapImage.BackgroundColor3 = rgb({ 222, 205, 165 })
	mapImage.BorderSizePixel = 0
	mapImage.Active = true
	mapImage.Parent = frame

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -116, 0, 6)
	closeButton.Size = UDim2.fromOffset(24, 24)
	closeButton.BackgroundColor3 = rgb(palette.panelLight)
	closeButton.BorderSizePixel = 0
	closeButton.Font = Enum.Font.GothamBold
	closeButton.TextSize = 13
	closeButton.TextColor3 = rgb(palette.text)
	closeButton.Text = "X"
	closeButton.Parent = frame

	local info = Instance.new("TextLabel")
	info.Name = "Info"
	info.BackgroundTransparency = 1
	info.Position = UDim2.fromOffset(10, 40 + height)
	info.Size = UDim2.new(1, -20, 0, 20)
	info.Font = Enum.Font.Gotham
	info.TextSize = 13
	info.TextXAlignment = Enum.TextXAlignment.Left
	info.TextColor3 = rgb(palette.textDim)
	info.Text =
		"Click: waypoint (shared with your party). Right click: clear. Ctrl+click: ping only. M, Tab or Esc: close."
	info.Parent = frame

	-- Not Active: clicks on the map still reach the image below.
	local noData = Instance.new("TextLabel")
	noData.Name = "NoTerrain"
	noData.AnchorPoint = Vector2.new(0.5, 0.5)
	noData.Position = UDim2.fromScale(0.5, 0.5)
	noData.Size = UDim2.fromOffset(220, 28)
	noData.BackgroundColor3 = rgb(palette.backgroundDeep)
	noData.BackgroundTransparency = 0.2
	noData.BorderSizePixel = 0
	noData.Font = Enum.Font.GothamBold
	noData.TextSize = 14
	noData.TextColor3 = rgb(palette.text)
	noData.Text = "No terrain data yet"
	noData.ZIndex = 4
	noData.Visible = false
	noData.Parent = mapImage
	local function showNoData()
		noData.Visible = not deps.NavigationRealm.hasTerrainData(realm)
	end

	-- ===== terrain image (drawn once, again only when the survey arrives) =====
	local editable = nil
	local cells = {} -- fallback: pooled Frames, one per merged run
	local useFallback = false
	local drawToken = 0 -- a newer draw (redraw) cancels an older one that is still running
	local function drawBand(image, pixels, rowFrom: number, rowTo: number)
		deps.NavigationRealm.fillPixels(
			realm,
			rules.mapStyle,
			pixels,
			IMAGE_SIZE,
			IMAGE_SIZE,
			buffer.writeu8,
			rowFrom,
			rowTo
		)
		local rows = rowTo - rowFrom + 1
		local band = buffer.create(IMAGE_SIZE * rows * 4)
		buffer.copy(band, 0, pixels, rowFrom * IMAGE_SIZE * 4, IMAGE_SIZE * rows * 4)
		image:WritePixelsBuffer(Vector2.new(0, rowFrom), Vector2.new(IMAGE_SIZE, rows), band)
	end
	-- First band at once, the rest one band per frame so opening the game never hitches.
	local function drawImage(image, immediate: boolean?)
		drawToken += 1
		local token = drawToken
		local pixels = buffer.create(IMAGE_SIZE * IMAGE_SIZE * 4)
		drawBand(image, pixels, 0, math.min(BAND_ROWS, IMAGE_SIZE) - 1)
		task.spawn(function()
			for rowFrom = BAND_ROWS, IMAGE_SIZE - 1, BAND_ROWS do
				if not immediate then
					task.wait()
				end
				if token ~= drawToken or editable ~= image then
					return
				end
				drawBand(image, pixels, rowFrom, math.min(rowFrom + BAND_ROWS, IMAGE_SIZE) - 1)
			end
		end)
	end
	-- Fallback: merged runs of equal colour (at most FALLBACK_MAX_RUNS Frames), pooled and reused.
	local function colourCells()
		local runs, size = deps.NavigationRealm.fallbackRuns(realm, rules.mapStyle)
		for i, run in ipairs(runs) do
			local cell = cells[i]
			if cell == nil then
				cell = Instance.new("Frame")
				cell.BorderSizePixel = 0
				cell.Parent = mapImage
				cells[i] = cell
			end
			cell.Position = UDim2.fromScale(run.x / size, run.y / size)
			cell.Size = UDim2.fromScale(run.len / size + 0.001, 1 / size + 0.001)
			cell.BackgroundColor3 = Color3.fromRGB(run.r, run.g, run.b)
			cell.Visible = true
		end
		for i = #runs + 1, #cells do
			cells[i].Visible = false
		end
	end
	local okEditable = pcall(function()
		local image = AssetService:CreateEditableImage({ Size = Vector2.new(IMAGE_SIZE, IMAGE_SIZE) })
		if image == nil then
			error("no editable image")
		end
		editable = image
		drawImage(image)
		mapImage.ImageContent = Content.fromObject(image)
	end)
	if not okEditable then
		if editable ~= nil then
			editable:Destroy()
			editable = nil
		end
		useFallback = true
		colourCells()
	end
	showNoData()

	-- ===== pooled markers =====
	local function marker(text: string, size: number, color): TextLabel
		local m = Instance.new("TextLabel")
		m.AnchorPoint = Vector2.new(0.5, 0.5)
		m.BackgroundTransparency = 1
		m.Size = UDim2.fromOffset(size, size)
		m.Font = Enum.Font.GothamBold
		m.TextSize = size
		m.TextColor3 = color
		m.Text = text
		m.Visible = false
		m.ZIndex = 3
		m.Parent = mapImage
		return m
	end

	local playerArrow = nil
	if rules.mapShowsPlayer then -- never created in Hardcore
		playerArrow = marker("^", 22, rgb(palette.success))
	end
	-- Party identity markers (pooled): teammate position (small) and ping (larger) per slot.
	local teamMarkers, pingMarkers = {}, {}
	for slot = 1, PARTY_SLOTS do
		local appearance = deps.NavigationParty.APPEARANCES[slot]
		teamMarkers[slot] = deps.NavigationShapes.create(mapImage, appearance, 12)
		pingMarkers[slot] = deps.NavigationShapes.create(mapImage, appearance, 18)
		pingMarkers[slot].ZIndex = 5
	end
	local waypointPin = marker(if rules.waypointKind == "note" then "x" else "*", 22, rgb(palette.danger))
	-- Own waypoint: the race icon (NavigationIcons) when an image id exists, else the text pin above.
	local waypointIcon = Instance.new("ImageLabel")
	waypointIcon.Name = "WaypointIcon"
	waypointIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	waypointIcon.BackgroundTransparency = 1
	waypointIcon.Size = UDim2.fromOffset(40, 40)
	waypointIcon.ZIndex = 4
	waypointIcon.Visible = false
	waypointIcon.Parent = mapImage
	local waypointIconId = ""
	local poiPins = {}
	for i = 1, MAX_POI_PINS do
		local pin = marker(".", 18, rgb(palette.accent))
		local name = Instance.new("TextLabel")
		name.BackgroundTransparency = 1
		name.AnchorPoint = Vector2.new(0, 0.5)
		name.Position = UDim2.new(1, 2, 0.5, 0)
		name.Size = UDim2.fromOffset(120, 14)
		name.Font = Enum.Font.GothamMedium
		name.TextSize = 12
		name.TextXAlignment = Enum.TextXAlignment.Left
		name.TextColor3 = rgb(palette.text)
		name.Parent = pin
		poiPins[i] = { pin = pin, name = name }
	end

	-- Extraction points of the run: non-button ring plus label, one per published point (pool grows).
	local exitPins = {}
	local function exitPin(): Frame
		local pin = Instance.new("Frame")
		pin.AnchorPoint = Vector2.new(0.5, 0.5)
		pin.Size = UDim2.fromOffset(14, 14)
		pin.BackgroundTransparency = 1
		pin.ZIndex = 2
		pin.Parent = mapImage
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = pin
		local ring = Instance.new("UIStroke")
		ring.Color = rgb({ 20, 110, 140 })
		ring.Thickness = 3
		ring.Parent = pin
		local name = Instance.new("TextLabel")
		name.AnchorPoint = Vector2.new(0.5, 0)
		name.Position = UDim2.new(0.5, 0, 1, 3)
		name.Size = UDim2.fromOffset(34, 14)
		name.BackgroundColor3 = rgb(palette.backgroundDeep)
		name.BackgroundTransparency = 0.3
		name.BorderSizePixel = 0
		name.Font = Enum.Font.GothamBold
		name.TextSize = 12
		name.TextColor3 = rgb(palette.text)
		name.Text = "Exit"
		name.Parent = pin
		return pin
	end

	if deps.debug then
		local function dbg(text, u, v)
			local l = marker(text, 12, rgb(palette.danger))
			l.Size = UDim2.fromOffset(90, 12)
			l.Position = UDim2.fromScale(u, v)
			l.Visible = true
		end
		dbg(string.format("%d,%d", extents.minX, extents.minZ), 0.08, 0.02)
		dbg(string.format("%d,%d", extents.maxX, extents.maxZ), 0.92, 0.98)
		local ou, ov = NavigationMath.worldToMap(extents, 0, 0)
		dbg("(0,0)", ou, ov)
	end

	-- ===== refresh =====
	local function place(m: GuiObject, x: number, z: number)
		local u, v = NavigationMath.worldToMap(extents, x, z)
		m.Position = UDim2.fromScale(u, v)
	end

	local function refresh()
		local state = deps.getState()
		if playerArrow ~= nil and state.x ~= nil and state.z ~= nil and state.heading ~= nil then
			place(playerArrow, state.x, state.z)
			playerArrow.Rotation = state.heading
			playerArrow.Visible = true
		end
		for slot = 1, PARTY_SLOTS do
			local team = state.team[slot]
			if team ~= nil and rules.mapShowsTeammates then
				place(teamMarkers[slot], team.x, team.z)
				teamMarkers[slot].Visible = true
			else
				teamMarkers[slot].Visible = false
			end
			local ping = state.pings[slot]
			if ping ~= nil then
				place(pingMarkers[slot], ping.x, ping.z)
				pingMarkers[slot].Visible = true
			else
				pingMarkers[slot].Visible = false
			end
		end
		local wp = state.waypoint
		if wp ~= nil then
			local iconId = if deps.getWaypointIcon then deps.getWaypointIcon() else nil
			if iconId ~= nil then
				if iconId ~= waypointIconId then
					waypointIconId = iconId
					waypointIcon.Image = iconId
				end
				place(waypointIcon, wp.x, wp.z)
				waypointIcon.Visible = true
				-- The text pin stays until the image has really loaded, so a waypoint is never invisible.
				place(waypointPin, wp.x, wp.z)
				waypointPin.Visible = not waypointIcon.IsLoaded
			else
				place(waypointPin, wp.x, wp.z)
				waypointPin.Visible = true
				waypointIcon.Visible = false
			end
		else
			waypointPin.Visible = false
			waypointIcon.Visible = false
		end
		for i, point in ipairs(state.exits) do
			local pin = exitPins[i] or exitPin()
			exitPins[i] = pin
			place(pin, point.x, point.z)
			pin.Visible = true
		end
		for i = #state.exits + 1, #exitPins do
			exitPins[i].Visible = false
		end
		for i = 1, MAX_POI_PINS do
			local entry = poiPins[i]
			local poi = if i <= state.poiCount then state.pois[i] else nil
			if poi ~= nil then
				place(entry.pin, poi.x, poi.z)
				entry.name.Text = poi.name
				entry.pin.Visible = true
			else
				entry.pin.Visible = false
			end
		end
		local text =
			"Click: waypoint (shared with your party). Right click: clear. Ctrl+click: ping only. M, Tab or Esc: close."
		if deps.getEffective().showDistance and wp ~= nil and state.x ~= nil and state.z ~= nil then
			text = string.format(
				"Waypoint: %d studs.   %s",
				math.floor(NavigationMath.distance(state.x, state.z, wp.x, wp.z) + 0.5),
				text
			)
		end
		info.Text = text
	end

	table.insert(connections, waypointIcon:GetPropertyChangedSignal("IsLoaded"):Connect(refresh))

	local function mapPointFromInput(input: InputObject): (number, number)
		local abs, size = mapImage.AbsolutePosition, mapImage.AbsoluteSize
		local u = (input.Position.X - abs.X) / size.X
		local v = (input.Position.Y - abs.Y) / size.Y
		local exit =
			NavigationMath.snapToPoint(extents, deps.getState().exits, u, v, size.X, size.Y, SNAP_PIXELS)
		if exit ~= nil then
			return exit.x, exit.z
		end
		return NavigationMath.mapToWorld(extents, u, v)
	end

	table.insert(
		connections,
		mapImage.InputBegan:Connect(function(input: InputObject)
			local ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				local x, z = mapPointFromInput(input)
				if ctrl then
					deps.onPing(x, z) -- Ctrl+click: party ping (Shift would trigger sprint)
				else
					deps.onSetWaypoint(x, z)
				end
				refresh()
			elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
				if ctrl then
					deps.onClearPing()
				else
					deps.onClearWaypoint()
				end
				refresh()
			end
		end)
	)
	table.insert(
		connections,
		clearButton.Activated:Connect(function()
			deps.onClearWaypoint()
			refresh()
		end)
	)

	table.insert(
		connections,
		closeButton.Activated:Connect(function()
			deps.onRequestClose()
		end)
	)

	local self = {}

	-- The realm's grid changed: write the existing image or recolour the existing cells.
	function self.redraw()
		if editable ~= nil then
			pcall(drawImage, editable)
		elseif useFallback then
			colourCells()
		end
		showNoData()
	end

	self.frame = backdrop -- for EldoriaInput.registerPanel

	function self.isOpen(): boolean
		return isOpen
	end

	function self.open()
		if isOpen then
			return
		end
		isOpen = true
		fit()
		backdrop.Visible = true
		refresh()
		loop = task.spawn(function()
			while isOpen do
				task.wait(REFRESH_SECONDS)
				if isOpen then
					refresh()
				end
			end
		end)
	end

	function self.close()
		if not isOpen then
			return
		end
		isOpen = false
		backdrop.Visible = false
		if loop ~= nil and coroutine.status(loop) == "suspended" then
			task.cancel(loop)
		end
		loop = nil
	end

	function self.destroy()
		self.close()
		for _, c in ipairs(connections) do
			c:Disconnect()
		end
		table.clear(connections)
		if editable ~= nil then
			editable:Destroy()
			editable = nil
		end
		backdrop:Destroy()
	end

	return self
end

return MapView
