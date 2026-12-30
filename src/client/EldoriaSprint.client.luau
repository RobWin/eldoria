--[[
	Eldoria – sprint input and stamina bar (Layer 6, client presentation and intent only).
	Hold the action "sprint" (LeftShift, gamepad left-stick click, see InputMap) to ask the server to sprint. The
	only thing sent is a boolean on the vendor SprintIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement); the server decides speed, Energy drain and regen.
	No speed value ever leaves the client. The vendor client scripts are not used.
	The stamina bar (a UiKit bar, UI slice U2) reads the replicated "Energy" player attribute
	(0..Adapter.ENERGY_MAX) and sits in the vitals panel at the bottom centre (UiLayout.bottomStack), always shown. The touch button (EldoriaTouchHud) is a toggle: a latch of the same action.
	Opening a panel or losing the window focus ends the sprint (EldoriaInput); the key has to be pressed again.
	Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))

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

	-- In the vitals panel (EldoriaHealth) at the bottom centre, always shown, the same on every device.
	local GameMode = require(Eldoria:WaitForChild("GameMode", 10))
	local survival = GameMode.rules(GameMode.CURRENT).survival
	local HudIcons = require(script.Parent:WaitForChild("HudIcons", 10))
	local HudIconAtlas = require(Eldoria:WaitForChild("HudIconAtlas", 10))
	local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness", 10))
	local bolt = HudIcons.bolt(gui, 12, palette.energy)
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
		color = palette.energy,
		textSize = 10,
		kit = true,
	})
	skin.enable(true)

	local function place()
		local viewW = gui.AbsoluteSize.X
		local touch = EldoriaInput.mode() == "touch"
		local stack = UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, survival, nil, ManaHud.visible())
		local block = stack.blocks.stamina
		local height = block.top - block.bottom
		bolt.Position = UDim2.new(0.5, block.left - viewW / 2, 1, -block.top)
		bolt.Size = UDim2.fromOffset(height, height)
		bar.frame.Position = UDim2.new(0.5, block.left + stack.iconCol - viewW / 2, 1, -block.top)
		bar.frame.Size = UDim2.fromOffset(block.right - block.left - stack.iconCol, height)
		bar.setValueOnly(if touch then 9 else 10)
	end

	local function render()
		local value = player:GetAttribute("Energy")
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
			bar.setMissing(true)
			bar.setFraction(0, "--")
			return
		end
		local fraction = math.clamp(value / Adapter.ENERGY_MAX, 0, 1)
		local max = tostring(Adapter.ENERGY_MAX)
		bar.setMissing(false)
		bar.setColor(
			if math.floor(fraction * 100 + 0.5) <= LOW_PERCENT then palette.danger else palette.energy
		)
		bar.setFraction(fraction, tostring(math.floor(fraction * Adapter.ENERGY_MAX + 0.5)) .. "/" .. max)
	end

	player:GetAttributeChangedSignal("Energy"):Connect(render)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	EldoriaInput.onChanged(place)
	ManaHud.onChanged(place)
	place()
	render()
end

local built, buildError = pcall(buildStaminaBar)
if not built then
	warn("[Eldoria] Stamina bar unavailable (sprinting still works): " .. tostring(buildError))
end
