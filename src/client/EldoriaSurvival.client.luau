--[[
	Eldoria – survival HUD (Layer 5A, client presentation only, READ-ONLY).
	Two small bars (Hunger, Thirst) at the bottom left, just above the Inventory/Crafting buttons.
	They read the player attributes the server's survival-stat system publishes (names from
	Adapter.SURVIVAL_STATS; 100 = fed, falling toward 0). A missing or invalid attribute shows an
	empty grey bar with "--". Hunger and thirst never kill; low values only slow healing. Fires no
	remote. The fill divides by Adapter.SURVIVAL_MAX (via survivalFraction) because the vendor stat
	system publishes only the value attribute, no max attribute (Layer 5B check); the server
	registers max = SURVIVAL_MAX. Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))

local player = Players.LocalPlayer

local BG = Color3.fromRGB(35, 30, 25)
local TEXT = Color3.fromRGB(235, 228, 215)
local MISSING = Color3.fromRGB(110, 104, 96)
local WARN = Color3.fromRGB(220, 90, 80)
local FILL = {
	Hunger = Color3.fromRGB(214, 150, 70),
	Thirst = Color3.fromRGB(90, 160, 220),
}

local BAR_WIDTH = 180
local BAR_HEIGHT = 16
local GAP = 4

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaSurvival"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

-- Bottom left, above the Inventory/Crafting toggle buttons (EldoriaClient: 36 px high, 14 px from
-- the bottom), clear of the centred hotbar and the top-centre notifications.
local holder = Instance.new("Frame")
holder.Name = "Needs"
holder.AnchorPoint = Vector2.new(0, 1)
holder.Position = UDim2.new(0, 14, 1, -58)
holder.Size = UDim2.fromOffset(BAR_WIDTH, #Adapter.SURVIVAL_STATS * (BAR_HEIGHT + GAP) - GAP)
holder.BackgroundTransparency = 1
holder.Parent = gui
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, GAP)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = holder

local function makeBar(stat, order)
	local back = Instance.new("Frame")
	back.Name = stat.name
	back.LayoutOrder = order
	back.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
	back.BackgroundColor3 = BG
	back.BackgroundTransparency = 0.2
	back.BorderSizePixel = 0
	back.Parent = holder
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = back

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BorderSizePixel = 0
	fill.Parent = back
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 4)
	fillCorner.Parent = fill

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextColor3 = TEXT
	label.TextStrokeTransparency = 0.5
	label.Font = Enum.Font.GothamBold
	label.TextSize = 12
	label.ZIndex = 2
	label.Parent = back

	local function render()
		local fraction = Adapter.survivalFraction(player:GetAttribute(stat.name))
		if fraction == nil then
			fill.Size = UDim2.fromScale(0, 1)
			label.Text = stat.name .. "  --"
			back.BackgroundColor3 = MISSING
			return
		end
		back.BackgroundColor3 = BG
		fill.Size = UDim2.fromScale(fraction, 1)
		local percent = math.floor(fraction * 100 + 0.5)
		fill.BackgroundColor3 = if percent <= stat.warnAt then WARN else FILL[stat.name] or TEXT
		label.Text = stat.name .. "  " .. percent .. "%"
	end

	player:GetAttributeChangedSignal(stat.name):Connect(render)
	render()
end

for order, stat in ipairs(Adapter.SURVIVAL_STATS) do
	makeBar(stat, order)
end
