--[[
	Eldoria – expedition HUD for the gated extraction-run TEST slice (EXPEDITION-DESIGN 5a, interim,
	non-durable). Client presentation only and READ-ONLY: it reads the player attributes the server
	publishes (ExpeditionState, ExpeditionEndsAt, ExpeditionChannelEndsAt, ExpeditionExtractPoints;
	deadlines are server time) and fires no remote. The nearest extraction point, or the one under the
	map waypoint, gets an arrow and a local beam with a disc of the zone's size (client parts, so streaming cannot remove them). No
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
local marker = nil -- { disc, beam }

local function markerPart(name, size, transparency)
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Cylinder
	part.Size = size
	part.Color = Color3.fromRGB(110, 220, 255)
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

-- point == nil removes the marker.
local function showMarker(point)
	if point == nil then
		if marker then
			marker.disc:Destroy()
			marker.beam:Destroy()
			marker = nil
		end
		return
	end
	if marker == nil then
		local diameter = Config.EXTRACT_RADIUS_STUDS * 2
		marker = {
			disc = markerPart("ExtractionDisc", Vector3.new(0.4, diameter, diameter), 0.6),
			beam = markerPart("ExtractionBeam", Vector3.new(BEAM_HEIGHT, 2, 2), 0.5),
		}
		marker.disc.Parent = workspace
		marker.beam.Parent = workspace
	end
	-- A cylinder lies along X; stand it up.
	local upright = CFrame.Angles(0, 0, math.rad(90))
	marker.disc.CFrame = CFrame.new(point.x, point.y + 0.2, point.z) * upright
	marker.beam.CFrame = CFrame.new(point.x, point.y + BEAM_HEIGHT / 2, point.z) * upright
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
panel.Size = UDim2.fromOffset(250, 40)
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
		first = "Extracting " .. channelLeft .. "s - stay in the zone"
	else
		first = if point then arrow .. " Exit " .. distance .. " studs" else "Reach an exit"
	end
	local second = if runLeft ~= nil then clockText(runLeft) .. " left" else ""
	label.Text = first .. "\n" .. second .. "  |  test stash, not saved"
	gui.Enabled = true
end

for _, name in ipairs({
	"ExpeditionState",
	"ExpeditionEndsAt",
	"ExpeditionChannelEndsAt",
	"ExpeditionExtractPoints",
	"EldoriaNavWaypoint",
}) do
	player:GetAttributeChangedSignal(name):Connect(render)
end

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
