--[[
	Eldoria - health HUD (client presentation only, read-only).
	A heart icon and a UiKit bar with the numbers, in the vitals panel at the bottom centre that this script draws, the
	same on every device (UiLayout.bottomStack). Reads Humanoid.Health/MaxHealth of the local character (the race system owns
	the maximum, EldoriaRegen the regeneration in the hub); rebinds on every CharacterAdded and disconnects the old
	humanoid signals. Low health (<= HudRules lowPercent) turns the bar red AND prefixes "!" so colour is
	not the only signal. The heart is the one of the icon atlas once that has loaded. Disables the engine health bar (SetCoreGuiEnabled, retried because the call can
	fail early in startup). Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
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
	gui.DisplayOrder = -1 -- the panel stays behind the bars of the other vitals GUIs
	gui.Parent = player:WaitForChild("PlayerGui")

	local survival = GameMode.rules(GameMode.CURRENT).survival
	local row = Instance.new("Frame")
	row.Name = "HealthRow"
	row.BackgroundTransparency = 1
	row.Parent = gui

	-- The panel behind all vitals bars (EldoriaSprint, EldoriaSurvival): navy with a gold border.
	local panel = Instance.new("Frame")
	panel.Name = "VitalsPanel"
	panel.BackgroundColor3 = Color3.fromRGB(table.unpack(UiTheme.kitPalette.window))
	panel.BackgroundTransparency = 0.25
	panel.BorderSizePixel = 0
	panel.ZIndex = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(table.unpack(UiTheme.kitPalette.gold))
	stroke.Thickness = 1.5
	stroke.Parent = panel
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
		color = palette.health,
		textSize = 12,
		kit = true,
	})
	skin.enable(true)

	local function place()
		local viewW = gui.AbsoluteSize.X
		local touch = EldoriaInput.mode() == "touch"
		local stack = UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, survival, nil, ManaHud.visible())
		local function set(frame, block)
			frame.Position = UDim2.new(0.5, block.left - viewW / 2, 1, -block.top)
			frame.Size = UDim2.fromOffset(block.right - block.left, block.top - block.bottom)
		end
		local health = stack.blocks.health
		set(panel, stack.blocks.vitals)
		set(row, health)
		local height = health.top - health.bottom
		icon.Size = UDim2.fromOffset(height, height)
		bar.setValueOnly(if touch then 10 else 12)
		bar.frame.Position = UDim2.fromOffset(stack.iconCol, 0)
		bar.frame.Size = UDim2.fromOffset(health.right - health.left - stack.iconCol, height)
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
		local text = (if low then "! " else "")
			.. tostring(math.ceil((h :: Humanoid).Health))
			.. "/"
			.. tostring(math.ceil((h :: Humanoid).MaxHealth))
		bar.setFraction(fraction, text)
	end
	EldoriaInput.onChanged(place)
	ManaHud.onChanged(place)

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
