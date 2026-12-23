--[[
	Eldoria – survival HUD (Layer 5A, client presentation only, READ-ONLY).
	Two small bars (Hunger, Thirst) at the bottom left, just above the Inventory/Crafting buttons.
	They read the player attributes the server's survival-stat system publishes (names from
	Adapter.SURVIVAL_STATS; 100 = fed, falling toward 0). A missing or invalid attribute shows an
	empty grey bar with "--". Hunger and thirst never kill; low values only slow the regeneration in the hub. Fires no
	remote. The fill divides by Adapter.SURVIVAL_MAX (via survivalFraction) because the vendor stat
	system publishes only the value attribute, no max attribute (Layer 5B check); the server
	registers max = SURVIVAL_MAX. Runtime behaviour and layout are UNVERIFIED in Studio.

	Restyle (UI slice U2): the bars are UiKit bars placed with the shared UiLayout offsets. The whole
	UI build runs in a pcall; if UiKit cannot load the HUD is simply absent (warn), nothing else breaks.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local GameMode = require(Eldoria:WaitForChild("GameMode"))

local player = Players.LocalPlayer

-- Normal mode has no Hunger/Thirst (hardcore mode only, ADR 0020): no ScreenGui at all.
if not GameMode.rules(GameMode.CURRENT).survival then
	return
end

local function build()
	local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
	local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout", 10))
	local palette = UiTheme.palette

	local FILL = {
		Hunger = palette.hunger,
		Thirst = palette.thirst,
	}

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaSurvival"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same setting as the Hotbar and Sprint HUD
	gui.Parent = player:WaitForChild("PlayerGui")

	-- Bottom left, above the Inventory/Crafting toggle buttons (owned by EldoriaClient, see UiLayout),
	-- clear of the centred hotbar and the top-centre notifications.
	local holder = Instance.new("Frame")
	holder.Name = "Needs"
	holder.AnchorPoint = Vector2.new(0, 1)
	holder.Position = UDim2.new(0, UiLayout.HUD_LEFT, 1, -UiLayout.NEEDS_BOTTOM)
	holder.Size = UDim2.fromOffset(
		UiLayout.ICON_COL + UiLayout.NEEDS_BAR_WIDTH,
		#Adapter.SURVIVAL_STATS * (UiLayout.NEEDS_BAR_HEIGHT + UiLayout.NEEDS_GAP) - UiLayout.NEEDS_GAP
	)
	holder.BackgroundTransparency = 1
	holder.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, UiLayout.NEEDS_GAP)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = holder

	local function makeBar(stat, order)
		local row = Instance.new("Frame")
		row.Name = stat.name .. "Row"
		row.BackgroundTransparency = 1
		row.Size = UDim2.fromOffset(UiLayout.ICON_COL + UiLayout.NEEDS_BAR_WIDTH, UiLayout.NEEDS_BAR_HEIGHT)
		row.LayoutOrder = order
		row.Parent = holder
		-- Item-style icons from the existing UiKit drawers (food and water flask), no new assets.
		local icon = Instance.new("Frame")
		icon.Name = "Icon"
		icon.BackgroundTransparency = 1
		icon.Size = UDim2.fromOffset(UiLayout.NEEDS_BAR_HEIGHT, UiLayout.NEEDS_BAR_HEIGHT)
		icon.Parent = row
		UiKit.drawIcon(icon, if stat.name == "Thirst" then "WaterFlask" else "Bread")
		local bar = UiKit.bar({
			parent = row,
			name = stat.name,
			position = UDim2.fromOffset(UiLayout.ICON_COL, 0),
			size = UDim2.fromOffset(UiLayout.NEEDS_BAR_WIDTH, UiLayout.NEEDS_BAR_HEIGHT),
			label = stat.name,
			color = FILL[stat.name] or palette.text,
		})

		local function render()
			local fraction = Adapter.survivalFraction(player:GetAttribute(stat.name))
			if fraction == nil then
				bar.setMissing(true)
				bar.setFraction(0, "--")
				return
			end
			bar.setMissing(false)
			local percent = math.floor(fraction * 100 + 0.5)
			bar.setColor(if percent <= stat.warnAt then palette.danger else FILL[stat.name] or palette.text)
			bar.setFraction(fraction, percent .. "%")
		end

		player:GetAttributeChangedSignal(stat.name):Connect(render)
		render()
	end

	for order, stat in ipairs(Adapter.SURVIVAL_STATS) do
		makeBar(stat, order)
	end
end

local ok, err = pcall(build)
if not ok then
	warn("[Eldoria] Survival HUD unavailable: " .. tostring(err))
end
