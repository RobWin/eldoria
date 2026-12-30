--[[
	Eldoria – survival HUD (Layer 5A, client presentation only, READ-ONLY).
	Two small bars (Hunger, Thirst) in the vitals panel at the bottom centre (UiLayout.bottomStack).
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
	local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput", 10))
	local ManaHud = require(script.Parent:WaitForChild("ManaHud", 10))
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

	local rows = {} -- [stat name] = { row, icon, bar }

	local function makeBar(stat)
		local row = Instance.new("Frame")
		row.Name = stat.name .. "Row"
		row.BackgroundTransparency = 1
		row.Parent = gui
		-- Item-style icons from the existing UiKit drawers (food and water flask), no new assets.
		local icon = Instance.new("Frame")
		icon.Name = "Icon"
		icon.BackgroundTransparency = 1
		icon.Parent = row
		UiKit.drawIcon(icon, if stat.name == "Thirst" then "WaterFlask" else "Bread")
		local bar = UiKit.bar({
			parent = row,
			name = stat.name,
			color = FILL[stat.name] or palette.text,
			textSize = 10,
			kit = true,
		})
		rows[stat.name] = { row = row, icon = icon, bar = bar }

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

	for _, stat in ipairs(Adapter.SURVIVAL_STATS) do
		makeBar(stat)
	end

	local function place()
		local viewW = gui.AbsoluteSize.X
		local touch = EldoriaInput.mode() == "touch"
		local stack = UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, true, nil, ManaHud.visible())
		for name, entry in rows do
			local block = stack.blocks[string.lower(name)]
			local width, height = block.right - block.left, block.top - block.bottom
			entry.row.Position = UDim2.new(0.5, block.left - viewW / 2, 1, -block.top)
			entry.row.Size = UDim2.fromOffset(width, height)
			entry.icon.Size = UDim2.fromOffset(height, height)
			entry.bar.frame.Position = UDim2.fromOffset(stack.iconCol, 0)
			entry.bar.frame.Size = UDim2.fromOffset(width - stack.iconCol, height)
			entry.bar.setValueOnly(if touch then 9 else 10)
		end
	end
	place()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(place)
	ManaHud.onChanged(place)
end

local ok, err = pcall(build)
if not ok then
	warn("[Eldoria] Survival HUD unavailable: " .. tostring(err))
end
