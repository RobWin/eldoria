--[[
	Eldoria – expedition HUD for the gated extraction-run TEST slice (EXPEDITION-DESIGN 5a, interim,
	non-durable). Client presentation only and READ-ONLY: it reads the player attributes the server
	publishes (ExpeditionState, ExpeditionEndsAt, ExpeditionChannelEndsAt, ExpeditionExtractPos;
	deadlines are server time) and fires no remote. No attribute means no run, and then nothing is
	shown. The result of a run reaches the player through the existing notifications. Runtime
	behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local flag = require(Eldoria:WaitForChild("ExpeditionConfig")).ENABLED

-- Slice off (the shipped default outside a realm place): no ScreenGui, no connection, no loop.
if not PlaceConfig.runSliceEnabled(PlaceConfig.role(game.PlaceId, game.GameId), flag) then
	return
end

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

-- Horizontal studs to the published extraction point, or nil.
local function extractionDistance()
	local target = player:GetAttribute("ExpeditionExtractPos")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if typeof(target) ~= "Vector3" or root == nil then
		return nil
	end
	local offset = root.Position - target
	return math.floor(Vector2.new(offset.X, offset.Z).Magnitude + 0.5)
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
panel.AnchorPoint = Vector2.new(0.5, 0)
panel.Position = UDim2.new(0.5, 0, 0, 120)
panel.Size = UDim2.fromOffset(260, 44)
panel.BackgroundColor3 = Color3.fromRGB(24, 22, 20)
panel.BackgroundTransparency = 0.25
panel.BorderSizePixel = 0
panel.Parent = gui

local label = Instance.new("TextLabel")
label.Name = "Text"
label.Size = UDim2.fromScale(1, 1)
label.BackgroundTransparency = 1
label.TextColor3 = Color3.fromRGB(235, 228, 214)
label.Font = Enum.Font.GothamMedium
label.TextSize = 15
label.TextWrapped = true
label.Text = ""
label.Parent = panel

local function render()
	local state = player:GetAttribute("ExpeditionState")
	if type(state) ~= "string" then
		gui.Enabled = false
		return
	end
	local runLeft = secondsLeft(player:GetAttribute("ExpeditionEndsAt"))
	local channelLeft = secondsLeft(player:GetAttribute("ExpeditionChannelEndsAt"))
	local first
	if channelLeft ~= nil then
		first = "Extracting: stay in the zone (" .. channelLeft .. "s)"
	else
		local distance = extractionDistance()
		first = if distance
			then "Extraction zone: " .. distance .. " studs"
			else "Run active: reach the extraction zone"
	end
	local second = if runLeft ~= nil then "Run time left " .. clockText(runLeft) else ""
	label.Text = first .. "\n" .. second .. "  |  test stash, not saved"
	gui.Enabled = true
end

for _, name in ipairs({
	"ExpeditionState",
	"ExpeditionEndsAt",
	"ExpeditionChannelEndsAt",
	"ExpeditionExtractPos",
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
