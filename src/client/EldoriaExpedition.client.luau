--[[
	Eldoria – expedition HUD for the gated extraction-run TEST slice (EXPEDITION-DESIGN 5a, interim,
	not persisted). Client presentation only and READ-ONLY: it reads the player attributes the server
	publishes (ExpeditionState, ExpeditionEndsAt, ExpeditionChannelEndsAt, ExpeditionExtractPoints;
	deadlines are server time) and fires no remote. The nearest extraction point, or the one under the
	map waypoint, gets an arrow and a local marker of the zone's size: a ring of neon segments on the terrain, four
	posts with pennants, a thin beam and an "Extraction" label (client parts, so streaming cannot remove them). No
	attribute means no run, and then nothing is shown. The result of a run reaches the player through
	the existing notifications. Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local Config = require(Eldoria:WaitForChild("ExpeditionConfig"))
local flag = Config.ENABLED

-- Slice off (the shipped default outside a realm place): no ScreenGui, no connection, no loop.
if not PlaceConfig.runSliceEnabled(PlaceConfig.role(game.PlaceId, game.GameId), flag) then
	return
end

local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local player = Players.LocalPlayer
local Loc = require(Eldoria:WaitForChild("Loc"))
local function t(key: string, args: any?): string
	return Loc.format(key, args, player.LocaleId) or key
end

local function secondsLeft(deadline)
	if type(deadline) ~= "number" then
		return nil
	end
	return math.max(0, math.ceil(deadline - workspace:GetServerTimeNow()))
end

local function clockText(totalSeconds)
	return string.format("%d:%02d", math.floor(totalSeconds / 60), totalSeconds % 60)
end

local function decode(json)
	return HttpService:JSONDecode(json)
end

-- The exit under the map waypoint (handed over by EldoriaNavigation as a client-only attribute), else the
-- nearest published extraction point; with its horizontal studs and the arrow towards it, or nil.
local function waypoint()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if root == nil then
		return nil
	end
	local points = ExpeditionNav.parse(player:GetAttribute("ExpeditionExtractPoints"), decode)
	local marked = player:GetAttribute("EldoriaNavWaypoint") -- Vector2(x, z) or nil
	local onMap = typeof(marked) == "Vector2"
	local point, distance = ExpeditionNav.target(
		points,
		root.Position.X,
		root.Position.Z,
		if onMap then marked.X else nil,
		if onMap then marked.Y else nil,
		Config.EXTRACT_RADIUS_STUDS
	)
	if point == nil then
		return nil
	end
	local camera = workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else root.CFrame.LookVector
	local arrow = ExpeditionNav.arrow(point.x - root.Position.X, point.z - root.Position.Z, look.X, look.Z)
	return point, math.floor(distance + 0.5), arrow
end

local BEAM_HEIGHT = 400
local RING_SEGMENTS = 32
local POST_COUNT = 4
local POST_HEIGHT = 7
local GROUND_WINDOW = 8 -- a terrain hit counts only within this many studs of the published point.y
local CYAN = Color3.fromRGB(110, 220, 255)
local marker = nil -- { point, folder, grounded = { { x, z, place(y), done } } }

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include
groundParams.FilterDescendantsInstances = { workspace.Terrain }
groundParams.IgnoreWater = true

-- Terrain surface height under (x, z) within the window around nearY, else nil (terrain not streamed
-- in yet, or a hit far from the published point such as a cliff above or a lake bed below a pier).
local function terrainY(x, z, nearY)
	local hit = workspace:Raycast(
		Vector3.new(x, nearY + GROUND_WINDOW * 4, z),
		Vector3.new(0, -GROUND_WINDOW * 8, 0),
		groundParams
	)
	if hit and math.abs(hit.Position.Y - nearY) <= GROUND_WINDOW then
		return hit.Position.Y
	end
	return nil
end

local function markerPart(name, size, color, material, transparency)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.Transparency = transparency
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

local function clearMarker()
	if marker then
		marker.folder:Destroy()
		marker = nil
	end
end

-- Builds the marker once for a point: a ring of neon segments on the ground, four wooden posts with a
-- cyan pennant, a thin beam and a label. Heights are fixed up later by retryGround.
local function buildMarker(point)
	local folder = Instance.new("Folder")
	folder.Name = "ExtractionMarker"
	local grounded = {}
	local function track(x, z, place)
		local entry = { x = x, z = z, place = place, done = false }
		place(point.y, false) -- until the terrain answers: the published height
		table.insert(grounded, entry)
	end

	-- Each segment runs from one ring vertex to the next. A vertex is raycast once and serves the two
	-- segments that meet there; a segment follows the slope as its vertices answer.
	local ring = ExpeditionNav.ringLayout(Config.EXTRACT_RADIUS_STUDS, RING_SEGMENTS)
	local segments, heights = {}, {}
	local function orient(i)
		local station = ring[i]
		-- A vertex that has not answered sits at the published height, so the ring stays closed.
		local ay, by = heights[i] or point.y, heights[i % #ring + 1] or point.y
		local a = Vector3.new(point.x + station.dx, ay + 0.25, point.z + station.dz)
		local b = Vector3.new(point.x + station.ex, by + 0.25, point.z + station.ez)
		segments[i].Size = Vector3.new(0.7, 0.3, (b - a).Magnitude + 0.15)
		segments[i].CFrame = CFrame.lookAt((a + b) / 2, b)
	end
	for i in ring do
		segments[i] =
			markerPart("ExtractionRing" .. i, Vector3.new(0.7, 0.3, 1), CYAN, Enum.Material.Neon, 0.35)
		segments[i].Parent = folder
	end
	for i, station in ring do
		track(point.x + station.dx, point.z + station.dz, function(y, answered)
			if answered then
				heights[i] = y
			end
			orient(i)
			orient((i - 2) % #ring + 1)
		end)
	end

	for i, station in ExpeditionNav.ringLayout(Config.EXTRACT_RADIUS_STUDS, POST_COUNT) do
		local post = markerPart(
			"ExtractionPost" .. i,
			Vector3.new(0.7, POST_HEIGHT, 0.7),
			Color3.fromRGB(110, 78, 48),
			Enum.Material.Wood,
			0
		)
		local pennant =
			markerPart("ExtractionPennant" .. i, Vector3.new(2.6, 1.4, 0.1), CYAN, Enum.Material.Neon, 0.2)
		post.Parent = folder
		pennant.Parent = folder
		local x, z = point.x + station.dx, point.z + station.dz
		track(x, z, function(y)
			post.CFrame = CFrame.new(x, y + POST_HEIGHT / 2, z)
			pennant.CFrame = CFrame.new(x, y + POST_HEIGHT - 0.9, z)
				* CFrame.Angles(0, station.yaw, 0)
				* CFrame.new(1.5, 0, 0)
		end)
	end

	-- A cylinder lies along X; stand it up.
	local beam = markerPart("ExtractionBeam", Vector3.new(BEAM_HEIGHT, 1, 1), CYAN, Enum.Material.Neon, 0.8)
	beam.Shape = Enum.PartType.Cylinder
	beam.CFrame = CFrame.new(point.x, point.y + BEAM_HEIGHT / 2, point.z) * CFrame.Angles(0, 0, math.rad(90))
	beam.Parent = folder

	local anchor = markerPart("ExtractionLabel", Vector3.new(1, 1, 1), CYAN, Enum.Material.Plastic, 1)
	anchor.Position = Vector3.new(point.x, point.y + POST_HEIGHT + 4, point.z)
	anchor.Parent = folder
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(140, 30)
	billboard.AlwaysOnTop = false -- hidden behind terrain and walls
	billboard.StudsOffset = Vector3.new(0, 0, 1.5) -- toward the camera, in front of the beam
	billboard.MaxDistance = 600
	billboard.Adornee = anchor
	billboard.Parent = anchor
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = t("hud.extraction")
	text.TextColor3 = CYAN
	text.TextStrokeTransparency = 0.4
	text.Font = Enum.Font.GothamBold
	text.TextSize = 18
	text.Parent = billboard

	folder.Parent = workspace
	marker = { point = point, folder = folder, grounded = grounded }
end

-- Re-raycasts the stations whose terrain has not answered yet (it may stream in late); no attempt limit.
local function retryGround()
	for _, entry in marker.grounded do
		if not entry.done then
			local y = terrainY(entry.x, entry.z, marker.point.y)
			if y ~= nil then
				entry.done = true
				entry.place(y, true)
			end
		end
	end
end

-- point == nil removes the marker; the same point keeps it (only the ground retry runs).
local function showMarker(point)
	if point == nil then
		clearMarker()
		return
	end
	if marker and (marker.point.x ~= point.x or marker.point.y ~= point.y or marker.point.z ~= point.z) then
		clearMarker()
	end
	if marker == nil then
		buildMarker(point)
	end
	retryGround()
end

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaExpedition"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.Name = "Panel"
-- Small chip at the right screen edge: it must not cover the compass or the centre of the view.
panel.AnchorPoint = Vector2.new(1, 0)
panel.Position = UDim2.new(1, -16, 0, 96)
panel.Size = UDim2.fromOffset(190, 70)
panel.BackgroundColor3 = Color3.fromRGB(24, 22, 20)
panel.BackgroundTransparency = 0.55
panel.BorderSizePixel = 0
panel.Parent = gui
local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 6)
panelCorner.Parent = panel

local label = Instance.new("TextLabel")
label.Name = "Text"
label.Position = UDim2.fromOffset(8, 0)
label.Size = UDim2.new(1, -16, 1, 0)
label.BackgroundTransparency = 1
label.TextColor3 = Color3.fromRGB(235, 228, 214)
label.TextTransparency = 0.1
label.TextXAlignment = Enum.TextXAlignment.Right
label.Font = Enum.Font.GothamMedium
label.TextSize = 13
label.TextWrapped = true
label.Text = ""
label.Parent = panel

-- Touch: shorter and under (on a very low screen left of) the Studio shop buttons, so it stays off the sneak and spell
-- buttons (UiLayout.touchHud.runChip).
-- Mouse and gamepad keep the position above.
do
	local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput", 10)) :: any
	local UiLayout = require(Eldoria:WaitForChild("UiLayout"))
	local function place()
		if EldoriaInput.mode() == "touch" then
			local rect = UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).runChip
			panel.AnchorPoint = Vector2.zero
			panel.Position = UDim2.fromOffset(rect.x, rect.y)
			panel.Size = UDim2.fromOffset(rect.w, rect.h)
			label.TextSize = 12
		else
			panel.AnchorPoint = Vector2.new(1, 0)
			panel.Position = UDim2.new(1, -16, 0, 96)
			panel.Size = UDim2.fromOffset(190, 70)
			label.TextSize = 13
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(place)
	place()
end

local function render()
	local state = player:GetAttribute("ExpeditionState")
	if type(state) ~= "string" then
		showMarker(nil)
		gui.Enabled = false
		return
	end
	local runLeft = secondsLeft(player:GetAttribute("ExpeditionEndsAt"))
	local channelLeft = secondsLeft(player:GetAttribute("ExpeditionChannelEndsAt"))
	local point, distance, arrow = waypoint()
	showMarker(point)
	local first
	if channelLeft ~= nil then
		first = t("hud.extracting", { seconds = channelLeft })
	else
		first = if point
			then t("hud.extraction_point", { arrow = arrow, distance = distance })
			else t("hud.reach_zone")
	end
	local second = if runLeft ~= nil then t("hud.time_left", { time = clockText(runLeft) }) else ""
	label.Text = first .. "\n" .. second .. "\n" .. t("hud.objective")
	gui.Enabled = true
end

local connections = {}
for _, name in ipairs({
	"ExpeditionState",
	"ExpeditionEndsAt",
	"ExpeditionChannelEndsAt",
	"ExpeditionExtractPoints",
	"EldoriaNavWaypoint",
}) do
	table.insert(connections, player:GetAttributeChangedSignal(name):Connect(render))
end

-- The world parts belong to this script's GUI: they go with it.
gui.Destroying:Connect(function()
	for _, connection in connections do
		connection:Disconnect()
	end
	clearMarker()
end)

-- One lightweight tick for the visible countdown; nothing runs while no run is active.
task.spawn(function()
	while gui.Parent ~= nil do
		if gui.Enabled then
			render()
		end
		task.wait(0.5)
	end
end)

render()
