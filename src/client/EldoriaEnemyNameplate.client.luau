--[[
	Eldoria - enemy nameplate and boss bar (#224 slice 3; client presentation only, read-only).
	About 10 times a second a ray along the camera finds the enemy under the screen centre; the rules module
	decides what to show from the model attributes Rank, DisplayName and Traits (set by the server). The
	nameplate is a BillboardGui above the health bar (the engine keeps it in place); the boss bar sits at the
	bottom centre. No remotes, no per-frame work. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local player = Players.LocalPlayer

local TICK = 0.1

local function build()
	local UiKit = require(script.Parent:WaitForChild("UiKit", 10))
	local UiTheme = require(Eldoria:WaitForChild("UiTheme", 10))
	local Rules = require(Eldoria:WaitForChild("EnemyNameplateRules", 10))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout", 10))
	local GameMode = require(Eldoria:WaitForChild("GameMode", 10))
	local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput", 10))
	local ManaHud = require(script.Parent:WaitForChild("ManaHud", 10))
	local survival = GameMode.rules(GameMode.CURRENT).survival
	local palette = UiTheme.palette
	local colors = {
		veteran = palette.text,
		elite = palette.energy, -- yellow
		boss = UiTheme.rarityTextColors.Legendary, -- orange
	}

	local enemies = workspace:WaitForChild("Enemies", 60)
	if not enemies then
		warn("[Eldoria] Workspace.Enemies not found - enemy nameplates disabled.")
		return
	end

	local playerGui = player:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaEnemyNameplate"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the vitals scripts
	gui.DisplayOrder = -1 -- panels draw above the boss bar
	gui.Parent = playerGui

	local function textLabel(parent, y, height, textSize)
		local label = Instance.new("TextLabel")
		label.Position = UDim2.fromOffset(0, y)
		label.Size = UDim2.new(1, 0, 0, height)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = textSize
		label.TextStrokeTransparency = 0.5
		label.Parent = parent
		return label
	end

	local function show(nameLabel, traitLabel, info)
		nameLabel.Text = info.name
		nameLabel.TextColor3 = UiKit.color(colors[info.style])
		traitLabel.Text = info.traitLine or ""
		traitLabel.TextColor3 = UiKit.color(palette.textDim)
	end

	local plate = Instance.new("BillboardGui")
	plate.Name = "EldoriaNameplate"
	plate.ResetOnSpawn = false
	plate.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	plate.Size = UDim2.fromOffset(220, 30)
	plate.SizeOffset = Vector2.new(0, 0.5) -- bottom edge at the offset point
	plate.AlwaysOnTop = true
	plate.Enabled = false
	plate.Parent = playerGui
	local plateName = textLabel(plate, 0, 16, 13)
	local plateTraits = textLabel(plate, 16, 14, 11)

	local boss = Instance.new("Frame")
	boss.Name = "BossBar"
	boss.AnchorPoint = Vector2.new(0.5, 1)
	boss.BackgroundTransparency = 1
	boss.Visible = false
	boss.Parent = gui
	local bossName = textLabel(boss, 0, Rules.BOSS_NAME_HEIGHT, 16)
	local bossTraits = textLabel(boss, Rules.BOSS_NAME_HEIGHT, Rules.BOSS_TRAIT_HEIGHT, 12)
	local bossHealth = UiKit.bar({
		parent = boss,
		name = "Health",
		position = UDim2.fromOffset(0, Rules.BOSS_NAME_HEIGHT + Rules.BOSS_TRAIT_HEIGHT),
		size = UDim2.new(1, 0, 0, Rules.BOSS_BAR_HEIGHT),
		color = palette.health,
		textSize = 12,
		valueScale = 1,
	})

	-- What was last seen of each boss's health (to notice a hit).
	local bosses: { [Instance]: { health: number?, hitAt: number? } } = {}

	local function hide()
		plate.Enabled = false
		plate.Adornee = nil
		boss.Visible = false
	end

	enemies.ChildRemoved:Connect(function(model)
		bosses[model] = nil
		local adornee = plate.Adornee
		if adornee and (adornee == model or adornee:IsDescendantOf(model)) then
			plate.Enabled = false
			plate.Adornee = nil
		end
	end)
	player.CharacterRemoving:Connect(function()
		hide()
		for _, seen in bosses do
			seen.health, seen.hitAt = nil, nil
		end
	end)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	-- Root and humanoid of a living enemy.
	local function alive(model: Instance): (BasePart?, Humanoid?)
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local root = model:FindFirstChild("HumanoidRootPart")
		if not humanoid or humanoid.Health <= 0 or model:GetAttribute("Dead") then
			return nil, nil
		end
		if not root or not root:IsA("BasePart") then
			return nil, nil
		end
		return root, humanoid
	end

	local function updatePlate(character: Model, origin: Vector3)
		local camera = workspace.CurrentCamera
		if not camera then
			return false
		end
		local eye = camera.CFrame.Position
		params.FilterDescendantsInstances = { character }
		local reach = (eye - origin).Magnitude + Rules.RANGE + 5
		local result = workspace:Raycast(eye, camera.CFrame.LookVector * reach, params)
		local model: Instance? = result and result.Instance
		while model and model.Parent ~= enemies do
			model = model.Parent
		end
		if not model then
			return false
		end
		local root = alive(model)
		if not root then
			return false
		end
		local info = Rules.plate(
			model:GetAttribute("Rank"),
			model:GetAttribute("DisplayName"),
			model:GetAttribute("Traits"),
			(root.Position - origin).Magnitude
		)
		if not info then
			return false
		end
		show(plateName, plateTraits, info)
		local healthBar = root:FindFirstChild("HealthBar")
		local height = if healthBar and healthBar:IsA("BillboardGui") then healthBar.StudsOffset.Y else 4
		plate.StudsOffset = Vector3.new(0, height + 0.7, 0)
		plate.Adornee = root
		return true
	end

	-- Shows the nearest engaged boss.
	local function updateBoss(origin: Vector3)
		local now = os.clock()
		local best, bestDistance, bestHumanoid = nil, math.huge, nil
		for _, model in enemies:GetChildren() do
			if model:GetAttribute("Rank") ~= "Boss" then
				continue
			end
			local root, humanoid = alive(model)
			if not root or not humanoid then
				continue
			end
			local seen = bosses[model] or {}
			bosses[model] = seen
			local health = humanoid.Health
			if seen.health and health < seen.health then
				seen.hitAt = now
			end
			seen.health = health
			local distance = (root.Position - origin).Magnitude
			local since = seen.hitAt and now - seen.hitAt
			local engaged =
				Rules.bossEngaged(model:GetAttribute("Rank"), health, humanoid.MaxHealth, distance, since)
			if engaged and distance < bestDistance then
				best, bestDistance, bestHumanoid = model, distance, humanoid
			end
		end
		local info = best
			and Rules.describe("Boss", best:GetAttribute("DisplayName"), best:GetAttribute("Traits"))
		boss.Visible = info ~= nil
		if not info or not bestHumanoid then
			return
		end
		show(bossName, bossTraits, info)
		local touch = EldoriaInput.mode() == "touch"
		local mana = ManaHud.visible()
		local rect =
			UiLayout.bottomStack(gui.AbsoluteSize.X, gui.AbsoluteSize.Y, touch, survival, nil, mana).transients.boss
		boss.Position = UDim2.new(0.5, 0, 1, -rect.bottom)
		boss.Size = UDim2.fromOffset(rect.right - rect.left, rect.top - rect.bottom)
		bossHealth.setFraction(
			bestHumanoid.Health / bestHumanoid.MaxHealth,
			string.format("%d / %d", math.ceil(bestHumanoid.Health), math.ceil(bestHumanoid.MaxHealth))
		)
	end

	local function update()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and root and humanoid and humanoid.Health > 0 then
			if not updatePlate(character, root.Position) then
				plate.Enabled = false
				plate.Adornee = nil
			else
				plate.Enabled = true
			end
			updateBoss(root.Position)
		else
			hide()
		end
	end

	-- One failed pass must not end the loop or leave stale UI on screen.
	local warned = false
	while true do
		local passed, problem = pcall(update)
		if not passed then
			pcall(hide)
			if not warned then
				warned = true
				warn("[Eldoria] Enemy nameplate update failed: " .. tostring(problem))
			end
		end
		task.wait(TICK)
	end
end

local ok, err = pcall(build)
if not ok then
	warn("[Eldoria] Enemy nameplate disabled: " .. tostring(err))
end
