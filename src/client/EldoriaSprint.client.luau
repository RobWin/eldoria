--[[
	Eldoria – sprint input and stamina bar (Layer 6, client presentation and intent only).
	Hold the action "sprint" (LeftShift, gamepad left-stick click, see InputMap) to ask the server to sprint. The
	only thing sent is a boolean on the vendor SprintIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement); the server decides speed, Energy drain and regen.
	No speed value ever leaves the client. The vendor client scripts are not used.
	The stamina bar (a UiKit bar, UI slice U2) reads the replicated "Energy" player attribute
	(0..Adapter.ENERGY_MAX) and sits above the Hunger/Thirst bars (hardcore mode) or at their place (normal mode); both HUD scripts take their
	offsets from the shared UiLayout module. The touch button (EldoriaTouchHud) is a toggle: a latch of the same action.
	Opening a panel or losing the window focus ends the sprint (EldoriaInput); the key has to be pressed again.
	Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))

local player = Players.LocalPlayer

-- ========================= Sprint intent =========================

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local sprintRemote = remotes and remotes:WaitForChild("SprintIntent", 30)
if not (sprintRemote and sprintRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] SprintIntent remote not found – sprinting is unavailable.")
	sprintRemote = nil
end

local sprinting = false

local function request(wants: boolean)
	if wants ~= sprinting and sprintRemote then
		sprinting = wants
		sprintRemote:FireServer(wants)
	end
end

EldoriaInput.on("sprint", function()
	request(true)
end, function()
	request(false)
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
	local HudIconAtlas = require(Eldoria:WaitForChild("HudIconAtlas", 10))
	local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness", 10))
	local hudConfig = HudRules.resolve(nil)
	local icon = HudIcons.foot(gui, 14, palette.energy)
	icon.AnchorPoint = Vector2.new(0, 1)
	icon.Position = UDim2.new(0, UiLayout.HUD_LEFT + 1, 1, -hud.staminaBottom)
	local bolt = HudIcons.bolt(gui, 11, palette.thirst) -- its marker with touch
	bolt.Visible = false
	local skin = HudIcons.skin(bolt, { -- the bolt of the icon atlas over the drawn one
		atlas = HudIconAtlas,
		owner = player,
		raceAttribute = LoadReadiness.RACE_ATTRIBUTE,
		icon = "icon-stamina",
		scale = 1.35, -- the glyph has a margin in its tile
		onShown = function(shown)
			HudIcons.setTransparency(bolt, if shown then 1 else 0)
		end,
	})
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

	-- Bottom left with mouse and gamepad; with touch in the vitals panel (EldoriaHealth) under the health bar, blue and
	-- always shown.
	local function isTouch()
		return EldoriaInput.mode() == "touch"
	end
	local fillColor = palette.energy
	local function place()
		local touch = isTouch()
		skin.enable(touch)
		fillColor = if touch then palette.thirst else palette.energy
		bar.setValueOnly(if touch then 9 else nil)
		if touch then
			local rect = UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).stamina
			local column = UiLayout.TOUCH_ICON_COL
			bar.frame.AnchorPoint = Vector2.zero
			bolt.Position = UDim2.fromOffset(rect.x, rect.y)
			bar.frame.Position = UDim2.fromOffset(rect.x + column, rect.y)
			bar.frame.Size = UDim2.fromOffset(rect.w - column, rect.h)
		else
			bar.frame.AnchorPoint = Vector2.new(0, 1)
			bar.frame.Position = UDim2.new(0, UiLayout.HUD_LEFT + UiLayout.ICON_COL, 1, -hud.staminaBottom)
			bar.frame.Size = UDim2.fromOffset(UiLayout.NEEDS_BAR_WIDTH, UiLayout.STAMINA_BAR_HEIGHT)
		end
	end

	-- Auto-hide when full (HudRules.staminaVisible): visible while not full and for a short while after the last
	-- change. At most one pending delayed re-check at a time.
	local lastChange: number? = nil
	local lastFraction: number? = nil
	local pending = false
	local function applyVisibility()
		local visible = isTouch() or HudRules.staminaVisible(lastFraction, lastChange, os.clock(), hudConfig)
		bar.frame.Visible = visible
		icon.Visible = visible and not isTouch()
		bolt.Visible = isTouch()
		if visible and not isTouch() and lastFraction ~= nil and lastFraction >= 0.995 and not pending then
			pending = true
			task.delay(hudConfig.staminaAutoHideSeconds + 0.1, function()
				pending = false
				applyVisibility()
			end)
		end
	end

	local lastPercent: number? = nil
	local function paint()
		if lastPercent ~= nil and lastFraction ~= nil then
			local max = tostring(Adapter.ENERGY_MAX)
			local amount = tostring(math.floor(lastFraction * Adapter.ENERGY_MAX + 0.5))
			bar.setFraction(lastFraction, if isTouch() then amount .. "/" .. max else lastPercent .. "%")
		end
		bar.setColor(if lastPercent ~= nil and lastPercent <= LOW_PERCENT then palette.danger else fillColor)
	end

	local function render()
		local value = player:GetAttribute("Energy")
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
			bar.setMissing(true)
			bar.setFraction(0, "--")
			lastFraction = nil
			lastPercent = nil
			applyVisibility()
			return
		end
		local fraction = math.clamp(value / Adapter.ENERGY_MAX, 0, 1)
		lastFraction = fraction
		lastChange = os.clock()
		local percent = math.floor(fraction * 100 + 0.5)
		lastPercent = percent
		bar.setMissing(false)
		paint()
		applyVisibility()
	end

	player:GetAttributeChangedSignal("Energy"):Connect(render)
	-- An input mode or window change only re-places, re-colours and re-checks the visibility of what is already
	-- known: it is not an energy change, so it must not restart the auto-hide timer (a full bar stays hidden).
	local function refresh()
		place()
		paint()
		applyVisibility()
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(refresh)
	place()
	render()
end

local built, buildError = pcall(buildStaminaBar)
if not built then
	warn("[Eldoria] Stamina bar unavailable (sprinting still works): " .. tostring(buildError))
end
