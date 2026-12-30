--[[
	Eldoria - mana bar (client presentation only). A drop icon and a blue UiKit bar under the stamina bar in the vitals
	panel (UiLayout.bottomStack), shown only while a staff is held (ManaHud). PLACEHOLDER: there are no mana mechanics, so
	the bar is always full, shows no number and nothing drains it. Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
local player = Players.LocalPlayer

local function build()
	local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
	local HudIcons = require(script.Parent:WaitForChild("HudIcons", 10))
	local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout", 10))
	local SlotKinds = require(Eldoria:WaitForChild("SlotKinds", 10))
	local GameMode = require(Eldoria:WaitForChild("GameMode", 10))
	local palette = UiTheme.palette
	local survival = GameMode.rules(GameMode.CURRENT).survival

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaMana"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the other vitals scripts
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")

	local icon = HudIcons.fromParts(gui, 12, SlotKinds.get("mana").parts, palette.mana)
	local bar = UiKit.bar({
		parent = gui,
		name = "Mana",
		color = palette.mana,
		textSize = 10,
		kit = true,
	})

	local function place()
		gui.Enabled = ManaHud.visible()
		if not gui.Enabled then
			return
		end
		local viewW = gui.AbsoluteSize.X
		local touch = EldoriaInput.mode() == "touch"
		local stack = UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, survival, nil, true)
		local block = stack.blocks.mana
		local height = block.top - block.bottom
		icon.Position = UDim2.new(0.5, block.left - viewW / 2, 1, -block.top)
		icon.Size = UDim2.fromOffset(height, height)
		bar.frame.Position = UDim2.new(0.5, block.left + stack.iconCol - viewW / 2, 1, -block.top)
		bar.frame.Size = UDim2.fromOffset(block.right - block.left - stack.iconCol, height)
		bar.setValueOnly(if touch then 9 else 10)
		bar.setFraction(1, "") -- placeholder: full, no invented number
	end

	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(place)
	ManaHud.onChanged(place)
	place()
end

local ok, err = pcall(build)
if not ok then
	warn("[Eldoria] Mana HUD unavailable: " .. tostring(err))
end
