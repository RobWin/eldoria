--[[
	Eldoria - air bar (client presentation only, read-only). Shows the character attribute the server publishes
	(BreathRules.AIR_ATTRIBUTE) beside the healing bar above the vitals panel. Hidden while the air is full.
	The sinking itself is in EldoriaClimbGuard. Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
local UiKit = require(script.Parent:WaitForChild("UiKit"))
local BreathRules = require(Eldoria:WaitForChild("BreathRules"))
local GameMode = require(Eldoria:WaitForChild("GameMode"))
local HudRules = require(Eldoria:WaitForChild("HudRules"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local UiLayout = require(Eldoria:WaitForChild("UiLayout"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))

local player = Players.LocalPlayer
local palette = UiTheme.palette
local config = HudRules.resolve(nil)

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaBreath"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the other vitals scripts
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local bar = UiKit.bar({
	parent = gui,
	name = "Air",
	label = Loc.format("hud.air", nil, player.LocaleId) or "Air",
	color = palette.thirst,
	textSize = 12,
	kit = true,
})
local survival = GameMode.rules(GameMode.CURRENT).survival

-- Beside the healing bar (UiLayout.bottomStack), the same on every device.
local function place()
	local viewW = gui.AbsoluteSize.X
	local touch = EldoriaInput.mode() == "touch"
	local air =
		UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, survival, nil, ManaHud.visible()).transients.air
	local width = air.right - air.left
	bar.frame.Position = UDim2.new(0.5, air.left - viewW / 2, 1, -air.top)
	bar.frame.Size = UDim2.fromOffset(width, air.top - air.bottom)
	bar.setValueOnly(if width < 120 then 10 else nil) -- a narrow cell has no room for the word
end

local function render()
	local character = player.Character
	local air = character and character:GetAttribute(BreathRules.AIR_ATTRIBUTE)
	gui.Enabled = type(air) == "number"
	if gui.Enabled then
		local percent = HudRules.percent(air)
		local low = HudRules.isLow(percent, config)
		bar.setColor(if low then palette.danger else palette.thirst)
		bar.setFraction(air, (if low then "! " else "") .. percent .. "%")
	end
end

local changed = nil
local function bind(character)
	if changed then
		changed:Disconnect()
	end
	changed = character:GetAttributeChangedSignal(BreathRules.AIR_ATTRIBUTE):Connect(render)
	render()
end

player.CharacterAdded:Connect(bind)
player.CharacterRemoving:Connect(function()
	gui.Enabled = false
end)
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
EldoriaInput.onChanged(place)
ManaHud.onChanged(place)
place()
if player.Character then
	bind(player.Character)
end
