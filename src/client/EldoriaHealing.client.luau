--[[
	Eldoria - healing item HUD (client presentation only, read-only).
	A progress bar while the server runs a healing use, and a key hint right of the health bar that counts the
	shared cooldown down. Everything comes from attributes the server sets (HealingUse): item, end time and
	duration on the character, cooldown end on the player, in server time. The key itself is handled in
	EldoriaClient, which holds the inventory mirror. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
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

	local hud = UiLayout.hud(1280, 1, false, GameMode.rules(GameMode.CURRENT).survival)
	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0, 1)
	hint.Position = UDim2.new(
		0,
		UiLayout.HUD_LEFT + UiLayout.ICON_COL + UiLayout.NEEDS_BAR_WIDTH + 8,
		1,
		-hud.healthBottom
	)
	hint.Size = UDim2.fromOffset(90, UiLayout.HEALTH_BAR_HEIGHT)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamBold
	hint.TextSize = 12
	hint.TextStrokeTransparency = 0.5
	hint.TextXAlignment = Enum.TextXAlignment.Left
	hint.Parent = gui

	local bar = UiKit.bar({
		parent = gui,
		name = "HealingUse",
		anchorPoint = Vector2.new(0.5, 1),
		position = UDim2.new(0.5, 0, 1, -130), -- above the hotbar and its name label
		size = UDim2.fromOffset(240, 18),
		color = palette.success,
		textSize = 12,
		valueScale = 1,
	})
	bar.frame.Visible = false

	-- Touch: the heal button (EldoriaTouchHud) replaces the key hint, the bar stands above the vitals.
	local function place()
		local touch = EldoriaInput.mode() == "touch"
		hint.Visible = not touch
		if touch then
			local rect = UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).healingUse
			bar.frame.AnchorPoint = Vector2.zero
			bar.frame.Position = UDim2.fromOffset(rect.x, rect.y)
			bar.frame.Size = UDim2.fromOffset(rect.w, rect.h)
		else
			bar.frame.AnchorPoint = Vector2.new(0.5, 1)
			bar.frame.Position = UDim2.new(0.5, 0, 1, -130)
			bar.frame.Size = UDim2.fromOffset(240, 18)
		end
	end
	place()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(place)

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
			bar.setFraction(
				1 - left / seconds,
				string.format("%s  %.1f s", if def then def.Name else itemId, left)
			)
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
