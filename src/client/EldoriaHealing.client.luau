--[[
	Eldoria - healing item HUD (client presentation only, read-only).
	A progress bar while the server runs a healing use, and a key hint right of the vitals panel that counts the
	shared cooldown down. Everything comes from attributes the server sets (HealingUse): item, end time and
	duration on the character, cooldown end on the player, in server time. The key itself is handled in
	EldoriaClient, which holds the inventory mirror. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
local player = Players.LocalPlayer

local function build()
	local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
	local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout", 10))
	local GameMode = require(Eldoria:WaitForChild("GameMode", 10))
	local HealingUse = require(Eldoria:WaitForChild("HealingUse", 10))
	local ItemData = require(Eldoria:WaitForChild("ItemData", 10))
	local palette = UiTheme.palette

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaHealing"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the other vitals scripts
	gui.Parent = player:WaitForChild("PlayerGui")

	local survival = GameMode.rules(GameMode.CURRENT).survival
	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamBold
	hint.TextSize = 12
	hint.TextStrokeTransparency = 0.5
	hint.TextXAlignment = Enum.TextXAlignment.Left
	hint.Parent = gui

	local bar = UiKit.bar({
		parent = gui,
		name = "HealingUse",
		color = palette.success,
		textSize = 12,
		valueScale = 1,
		kit = true,
	})
	bar.frame.Visible = false

	-- Touch: the heal button (EldoriaTouchHud) replaces the key hint.
	local function place()
		local viewW = gui.AbsoluteSize.X
		local touch = EldoriaInput.mode() == "touch"
		local stack = UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, survival, nil, ManaHud.visible())
		local function set(frame, block)
			frame.Position = UDim2.new(0.5, block.left - viewW / 2, 1, -block.top)
			frame.Size = UDim2.fromOffset(block.right - block.left, block.top - block.bottom)
		end
		hint.Visible = not touch
		if stack.blocks.hint then
			set(hint, stack.blocks.hint)
		end
		set(bar.frame, stack.transients.healing)
	end
	place()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(place)
	ManaHud.onChanged(place)

	local frameConnection = nil

	-- Returns true while something still counts down.
	local function render()
		local now = workspace:GetServerTimeNow()
		local readyAt = player:GetAttribute(HealingUse.READY_ATTRIBUTE)
		local wait = if type(readyAt) == "number" then readyAt - now else 0
		hint.Text = "["
			.. HealingUse.KEY_NAME
			.. "] "
			.. (if wait > 0 then math.ceil(wait) .. " s" else "Heal")
		hint.TextColor3 = UiKit.color(if wait > 0 then palette.textDim else palette.text)

		local character = player.Character
		local itemId = character and character:GetAttribute(HealingUse.ITEM_ATTRIBUTE)
		local endsAt = character and character:GetAttribute(HealingUse.ENDS_ATTRIBUTE)
		local seconds = character and character:GetAttribute(HealingUse.DURATION_ATTRIBUTE)
		local using = type(itemId) == "string"
			and type(endsAt) == "number"
			and type(seconds) == "number"
			and seconds > 0
		bar.frame.Visible = using
		if using then
			local left = math.clamp(endsAt - now, 0, seconds)
			local def = ItemData.Get(itemId)
			local text = string.format("%.1f s", left)
			if bar.frame.Size.X.Offset >= 120 then -- a narrow bar (short screens) has no room for the name
				text = (if def then def.Name else itemId) .. "  " .. text
			end
			bar.setFraction(1 - left / seconds, text)
		end
		return using or wait > 0
	end

	-- Per-frame work only while a use or the cooldown runs.
	local function refresh()
		if render() and not frameConnection then
			frameConnection = RunService.Heartbeat:Connect(function()
				if not render() and frameConnection then
					frameConnection:Disconnect()
					frameConnection = nil
				end
			end)
		end
	end

	local characterConnections = {}
	local function onCharacter(character)
		for _, connection in ipairs(characterConnections) do
			connection:Disconnect()
		end
		table.clear(characterConnections)
		for _, name in ipairs({
			HealingUse.ITEM_ATTRIBUTE,
			HealingUse.ENDS_ATTRIBUTE,
			HealingUse.DURATION_ATTRIBUTE,
		}) do
			table.insert(characterConnections, character:GetAttributeChangedSignal(name):Connect(refresh))
		end
		refresh()
	end
	player.CharacterAdded:Connect(onCharacter)
	player:GetAttributeChangedSignal(HealingUse.READY_ATTRIBUTE):Connect(refresh)
	if player.Character then
		onCharacter(player.Character)
	else
		refresh()
	end
end

local ok, err = pcall(build)
if not ok then
	warn("[Eldoria] Healing HUD unavailable: " .. tostring(err))
end
