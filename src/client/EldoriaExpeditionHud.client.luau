--[[
	Eldoria - expedition prototype HUD (client presentation only, READ-ONLY).
	Shows the player attributes published by EldoriaExpeditionPrototype.server.luau: state, time left,
	loot count and distance to the extraction point. That script runs in Studio only, so without the
	ExpeditionState attribute this HUD stays hidden and does no work. Fires no remote.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")

-- The gated run slice has its own HUD (EldoriaExpedition.client.luau, same ScreenGui name).
if require(Eldoria:WaitForChild("ExpeditionConfig")).ENABLED == true then
	return
end
if not require(Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId).prototype then
	return
end

local ExpeditionLoot = require(Eldoria:WaitForChild("ExpeditionLoot"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))

local player = Players.LocalPlayer
local palette = UiTheme.palette

local UiLayout =
	require(game:GetService("ReplicatedStorage"):WaitForChild("Eldoria"):WaitForChild("UiLayout"))
local REFRESH_SECONDS = 0.5
local TITLES = {
	Deployed = "Expedition",
	Extracting = "Extracting...",
	Extracted = "Loot secured",
	Dead = "Expedition over",
}

local function rgb(color)
	return Color3.fromRGB(color[1], color[2], color[3])
end

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaExpedition"
gui.ResetOnSpawn = false
gui.DisplayOrder = -1 -- notifications and windows stay on top
gui.Enabled = false

-- Top centre; the notifications of EldoriaClient start below it (UiLayout.notificationTop).
local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0.5, 0)
panel.Position = UDim2.new(0.5, 0, 0, UiLayout.RUN_PANEL_TOP)
panel.Size = UDim2.fromOffset(320, UiLayout.RUN_PANEL_HEIGHT)
panel.BackgroundColor3 = rgb(palette.background)
panel.BackgroundTransparency = 0.15
panel.BorderSizePixel = 0
panel.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 6)
corner.Parent = panel

local function makeLabel(name, y, size, color)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = UDim2.fromOffset(0, y)
	label.Size = UDim2.new(1, 0, 0, 22)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = size
	label.TextColor3 = rgb(color)
	label.Text = ""
	label.Parent = panel
	return label
end

local title = makeLabel("Title", 4, 16, palette.accent)
local details = makeLabel("Details", 26, 14, palette.text)
gui.Parent = player:WaitForChild("PlayerGui")

local function render()
	local state = player:GetAttribute("ExpeditionState")
	gui.Enabled = state ~= nil
	if state == nil then
		return
	end
	title.Text = TITLES[state] or tostring(state)

	local parts = {}
	local running = state == "Deployed" or state == "Extracting"
	local endsAt = player:GetAttribute("ExpeditionEndsAt")
	if running and endsAt then
		table.insert(parts, ExpeditionLoot.formatTime(endsAt - workspace:GetServerTimeNow()))
	end
	-- A failed run shows no loot count: it would read like a loss, and the run itself takes nothing.
	if state ~= "Dead" then
		table.insert(parts, "Loot: " .. tostring(player:GetAttribute("ExpeditionLoot") or 0))
	end
	local target = player:GetAttribute("ExpeditionExtractPos")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if running and target and root then
		table.insert(parts, string.format("Extraction: %d studs", (root.Position - target).Magnitude))
	end
	details.Text = table.concat(parts, "   |   ")
end

local refreshThread = nil
local function onChanged()
	render()
	if gui.Enabled and refreshThread == nil then
		refreshThread = task.spawn(function()
			while gui.Enabled do
				task.wait(REFRESH_SECONDS)
				render()
			end
			refreshThread = nil
		end)
	end
end

for _, name in ipairs({ "ExpeditionState", "ExpeditionEndsAt", "ExpeditionLoot", "ExpeditionExtractPos" }) do
	player:GetAttributeChangedSignal(name):Connect(onChanged)
end
onChanged()
