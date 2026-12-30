--[[
	Eldoria - air bar (client presentation only, read-only). Shows the character attribute the server publishes
	(BreathRules.AIR_ATTRIBUTE) above the health bar, with touch above the vitals panel. Hidden while the air is full.
	The sinking itself is in EldoriaClimbGuard. Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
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
	textSize = 10,
})

local function place()
	if EldoriaInput.mode() == "touch" then
		local rect = UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).air
		bar.frame.AnchorPoint = Vector2.zero
		bar.frame.Position = UDim2.fromOffset(rect.x, rect.y)
		bar.frame.Size = UDim2.fromOffset(rect.w, rect.h)
	else
		local hud = UiLayout.hud(1280, 1, false, GameMode.rules(GameMode.CURRENT).survival)
		bar.frame.AnchorPoint = Vector2.new(0, 1)
		bar.frame.Position = UDim2.new(0, UiLayout.HUD_LEFT + UiLayout.ICON_COL, 1, -hud.airBottom)
		bar.frame.Size = UDim2.fromOffset(UiLayout.NEEDS_BAR_WIDTH, UiLayout.AIR_BAR_HEIGHT)
	end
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
place()
if player.Character then
	bind(player.Character)
end
