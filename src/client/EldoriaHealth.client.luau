--[[
	Eldoria - health HUD (client presentation only, read-only).
	A heart icon and a UiKit bar with the number, directly above the stamina bar at the bottom left, with touch in
	the slim vitals panel at the bottom centre that this script draws (offsets from UiLayout). Reads Humanoid.Health/MaxHealth of the local character (the race system owns
	the maximum, EldoriaRegen the regeneration in the hub); rebinds on every CharacterAdded and disconnects the old
	humanoid signals. Low health (<= HudRules lowPercent) turns the bar red AND prefixes "!" so colour is
	not the only signal. With touch the heart is the one of the icon atlas once that has loaded. Disables the engine health bar (SetCoreGuiEnabled, retried because the call can
	fail early in startup). Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local player = Players.LocalPlayer

-- Engine health bar off (Eldoria owns the vitals HUD). Retried a few times in the background.
task.spawn(function()
	for _ = 1, 8 do
		if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Health, false) then
			return
		end
		task.wait(1)
	end
end)

local function build()
	local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
	local HudIcons = require(script.Parent:WaitForChild("HudIcons", 10))
	local HudIconAtlas = require(Eldoria:WaitForChild("HudIconAtlas", 10))
	local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness", 10))
	local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout", 10))
	local HudRules = require(Eldoria:WaitForChild("HudRules", 10))
	local GameMode = require(Eldoria:WaitForChild("GameMode", 10))
	local palette = UiTheme.palette
	local config = HudRules.resolve(nil)

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaHealth"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the other vitals scripts
	gui.Parent = player:WaitForChild("PlayerGui")

	local hud = UiLayout.hud(1280, 1, false, GameMode.rules(GameMode.CURRENT).survival)
	local row = Instance.new("Frame")
	row.Name = "HealthRow"
	row.BackgroundTransparency = 1
	row.Parent = gui

	-- Touch only: the panel behind the health and the stamina bar (EldoriaSprint).
	local panel = Instance.new("Frame")
	panel.Name = "VitalsPanel"
	panel.BackgroundColor3 = Color3.fromRGB(table.unpack(UiTheme.kitPalette.window))
	panel.BackgroundTransparency = 0.25
	panel.BorderSizePixel = 0
	panel.ZIndex = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel
	panel.Parent = gui

	local icon = HudIcons.heart(row, 16, palette.health)
	icon.Position = UDim2.fromOffset(0, 0)
	local skin = HudIcons.skin(icon, {
		atlas = HudIconAtlas,
		owner = player,
		raceAttribute = LoadReadiness.RACE_ATTRIBUTE,
		icon = "icon-heart",
		scale = 1.35, -- the glyph has a margin in its tile
		onShown = function(shown)
			HudIcons.setTransparency(icon, if shown then 1 else 0)
		end,
	})
	local bar = UiKit.bar({
		parent = row,
		name = "Health",
		position = UDim2.fromOffset(UiLayout.ICON_COL, 0),
		size = UDim2.fromOffset(UiLayout.NEEDS_BAR_WIDTH, UiLayout.HEALTH_BAR_HEIGHT),
		label = "",
		color = palette.health,
		textSize = 12,
	})

	-- Bottom left with mouse and gamepad, bottom centre with touch (UiLayout.touchHud).
	local function place()
		local touch = EldoriaInput.mode() == "touch"
		local column = if touch then UiLayout.TOUCH_ICON_COL else UiLayout.ICON_COL
		gui.DisplayOrder = if touch then -1 else 0 -- the panel stays behind the stamina bar of the other GUI
		panel.Visible = touch
		skin.enable(touch)
		icon.Size = if touch then UDim2.fromOffset(12, 12) else UDim2.fromOffset(16, 16)
		bar.setValueOnly(if touch then 10 else nil)
		if touch then
			local view = UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).vitals
			panel.Position = UDim2.fromOffset(view.x, view.y)
			panel.Size = UDim2.fromOffset(view.w, view.h)
			local rect = UiLayout.touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).health
			row.AnchorPoint = Vector2.zero
			row.Position = UDim2.fromOffset(rect.x, rect.y)
			row.Size = UDim2.fromOffset(rect.w, rect.h)
		else
			row.AnchorPoint = Vector2.new(0, 1)
			row.Position = UDim2.new(0, UiLayout.HUD_LEFT, 1, -hud.healthBottom)
			row.Size =
				UDim2.fromOffset(UiLayout.ICON_COL + UiLayout.NEEDS_BAR_WIDTH, UiLayout.HEALTH_BAR_HEIGHT)
		end
		bar.frame.Position = UDim2.fromOffset(column, 0)
		bar.frame.Size = UDim2.fromOffset(row.Size.X.Offset - column, row.Size.Y.Offset)
	end
	place()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)

	local humanoidConnections = {}
	local humanoid: Humanoid? = nil

	local function render()
		local h = humanoid
		local fraction = if h then HudRules.fraction(h.Health, h.MaxHealth) else nil
		if fraction == nil then
			bar.setMissing(true)
			bar.setFraction(0, "--")
			return
		end
		bar.setMissing(false)
		local percent = HudRules.percent(fraction)
		local low = HudRules.isLow(percent, config)
		bar.setColor(if low then palette.danger else palette.health)
		local text = (if low then "! " else "") .. tostring(math.ceil((h :: Humanoid).Health))
		if EldoriaInput.mode() == "touch" then
			text ..= "/" .. tostring(math.ceil((h :: Humanoid).MaxHealth))
		end
		bar.setFraction(fraction, text)
	end
	EldoriaInput.onChanged(function()
		place()
		render()
	end)

	local function unbind()
		for _, c in ipairs(humanoidConnections) do
			c:Disconnect()
		end
		table.clear(humanoidConnections)
		humanoid = nil
	end

	local function bind(character: Model)
		unbind()
		local h = character:WaitForChild("Humanoid", 10)
		if h == nil or not h:IsA("Humanoid") then
			render()
			return
		end
		humanoid = h
		table.insert(humanoidConnections, h.HealthChanged:Connect(render))
		table.insert(humanoidConnections, h:GetPropertyChangedSignal("MaxHealth"):Connect(render))
		render()
	end

	player.CharacterAdded:Connect(bind)
	player.CharacterRemoving:Connect(function()
		unbind()
		render()
	end)
	if player.Character then
		task.spawn(bind, player.Character)
	else
		render()
	end
end

local ok, err = pcall(build)
if not ok then
	warn("[Eldoria] Health HUD unavailable: " .. tostring(err))
end
