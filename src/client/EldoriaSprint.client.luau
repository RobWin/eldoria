--[[
	Eldoria – sprint input and stamina bar (Layer 6, client presentation and intent only).
	Hold LeftShift (or the gamepad left-stick click, ButtonL3) to ask the server to sprint. The
	only thing sent is a boolean on the vendor SprintIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement); the server decides speed, Energy drain and regen.
	No speed value ever leaves the client. The vendor client scripts are not used.
	The stamina bar (a UiKit bar, UI slice U2) reads the replicated "Energy" player attribute
	(0..Adapter.ENERGY_MAX) and sits above the Hunger/Thirst bars (hardcore mode) or at their place (normal mode); both HUD scripts take their
	offsets from the shared UiLayout module. Touch has no sprint button yet.
	Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))

local player = Players.LocalPlayer

local SPRINT_KEYS = {
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.ButtonL3] = true,
}

-- ========================= Sprint intent =========================

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local sprintRemote = remotes and remotes:WaitForChild("SprintIntent", 30)
if not (sprintRemote and sprintRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] SprintIntent remote not found – sprinting is unavailable.")
	sprintRemote = nil
end

local held = {} -- [KeyCode] = true while pressed
local sprinting = false

local function update()
	local wants = next(held) ~= nil
	if wants ~= sprinting and sprintRemote then
		sprinting = wants
		sprintRemote:FireServer(wants)
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not SPRINT_KEYS[input.KeyCode] then
		return
	end
	held[input.KeyCode] = true
	update()
end)

-- Releases always count (also when a text box took focus meanwhile).
UserInputService.InputEnded:Connect(function(input)
	if SPRINT_KEYS[input.KeyCode] then
		held[input.KeyCode] = nil
		update()
	end
end)

-- Losing window focus would swallow the release: stop sprinting.
UserInputService.WindowFocusReleased:Connect(function()
	table.clear(held)
	update()
end)

-- ========================= Stamina bar =========================
-- Everything below is presentation. It is built in a pcall AFTER the intent and input section, so a UI
-- failure (missing UiKit, a typo) can never remove sprinting.

local LOW_PERCENT = 25 -- same threshold as HudRules.lowPercent

local function buildStaminaBar()
	local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
	local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout", 10))
	local palette = UiTheme.palette

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaSprint"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same setting as the Hotbar and Survival HUD
	gui.Parent = player:WaitForChild("PlayerGui")

	-- Directly above the Hunger/Thirst block (hardcore mode) or at NEEDS_BOTTOM (normal mode); the
	-- offsets come from UiLayout.
	local GameMode = require(Eldoria:WaitForChild("GameMode", 10))
	local hud = UiLayout.hud(1280, 1, false, GameMode.rules(GameMode.CURRENT).survival)
	local HudRules = require(Eldoria:WaitForChild("HudRules", 10))
	local HudIcons = require(script.Parent:WaitForChild("HudIcons", 10))
	local hudConfig = HudRules.resolve(nil)
	local icon = HudIcons.foot(gui, 14, palette.energy)
	icon.AnchorPoint = Vector2.new(0, 1)
	icon.Position = UDim2.new(0, UiLayout.HUD_LEFT + 1, 1, -hud.staminaBottom)
	local bar = UiKit.bar({
		parent = gui,
		name = "Energy",
		anchorPoint = Vector2.new(0, 1),
		position = UDim2.new(0, UiLayout.HUD_LEFT + UiLayout.ICON_COL, 1, -hud.staminaBottom),
		size = UDim2.fromOffset(UiLayout.NEEDS_BAR_WIDTH, UiLayout.STAMINA_BAR_HEIGHT),
		label = "Stamina",
		color = palette.energy,
		textSize = 10,
	})

	-- Auto-hide when full (HudRules.staminaVisible): visible while not full and for a short while after the last
	-- change. At most one pending delayed re-check at a time.
	local lastChange: number? = nil
	local lastFraction: number? = nil
	local pending = false
	local function applyVisibility()
		local visible = HudRules.staminaVisible(lastFraction, lastChange, os.clock(), hudConfig)
		bar.frame.Visible = visible
		icon.Visible = visible
		if visible and lastFraction ~= nil and lastFraction >= 0.995 and not pending then
			pending = true
			task.delay(hudConfig.staminaAutoHideSeconds + 0.1, function()
				pending = false
				applyVisibility()
			end)
		end
	end

	local function render()
		local value = player:GetAttribute("Energy")
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
			bar.setMissing(true)
			bar.setFraction(0, "--")
			lastFraction = nil
			applyVisibility()
			return
		end
		local fraction = math.clamp(value / Adapter.ENERGY_MAX, 0, 1)
		lastFraction = fraction
		lastChange = os.clock()
		local percent = math.floor(fraction * 100 + 0.5)
		bar.setMissing(false)
		bar.setColor(if percent <= LOW_PERCENT then palette.danger else palette.energy)
		bar.setFraction(fraction, percent .. "%")
		applyVisibility()
	end

	player:GetAttributeChangedSignal("Energy"):Connect(render)
	render()
end

local built, buildError = pcall(buildStaminaBar)
if not built then
	warn("[Eldoria] Stamina bar unavailable (sprinting still works): " .. tostring(buildError))
end
