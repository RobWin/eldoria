--[[
	Eldoria – Main Server Script
	Handles: inventory, harvesting, crafting, item usage, combat,
	enemy AI (wolves & goblins), loot, and the starter chest.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local Remotes = ReplicatedStorage.Eldoria.Remotes

local inventories = {} -- [player] = {itemId = count}
local chestOpened = {} -- [userId] = true

-- ========================= INVENTORY =========================

local function syncInventory(player)
	local inv = inventories[player]
	if inv then
		Remotes.SyncInventory:FireClient(player, inv)
		-- Keep the persistence system's snapshot up to date
		local bridge = ServerStorage:FindFirstChild("EldoriaInventoryChanged")
		if bridge then
			bridge:Fire(player, inv)
		end
	end
end

local function addItem(player, itemId, count)
	local inv = inventories[player]
	if not inv or not ItemData.Get(itemId) then
		return
	end
	inv[itemId] = (inv[itemId] or 0) + count
	syncInventory(player)
end

local function removeItem(player, itemId, count)
	local inv = inventories[player]
	if not inv then
		return false
	end
	local have = inv[itemId] or 0
	if have < count then
		return false
	end
	inv[itemId] = have - count
	if inv[itemId] <= 0 then
		inv[itemId] = nil
	end
	syncInventory(player)
	return true
end

local function hasIngredients(player, ingredients)
	local inv = inventories[player]
	if not inv then
		return false
	end
	for itemId, count in pairs(ingredients) do
		if (inv[itemId] or 0) < count then
			return false
		end
	end
	return true
end

local function notify(player, message, color)
	Remotes.Notify:FireClient(player, message, color and tostring(color) or nil)
end

-- ========================= TOOLS / EQUIP =========================

local VisualAssets = require(game:GetService("ServerStorage").EldoriaAssets.AssetLibrary)

local function makeToolInstance(player, itemId)
	local data = ItemData.Get(itemId)
	if not data or data.Type ~= "Tool" then
		return
	end

	-- Avoid duplicates: check character and backpack
	local existing = player.Character and player.Character:FindFirstChild(data.Name)
		or player.Backpack and player.Backpack:FindFirstChild(data.Name)
	if existing then
		notify(player, data.Name .. " is already equipped or in your backpack.", "yellow")
		return
	end

	local weaponTemplate = VisualAssets.GetWeapon(itemId)
	local tool = weaponTemplate and weaponTemplate:Clone() or Instance.new("Tool")
	tool:SetAttribute("EldoriaVisualStatus", weaponTemplate and "Approved" or "Prototype")
	tool.Name = data.Name
	tool:SetAttribute("ItemId", itemId)
	tool:SetAttribute("Damage", data.Damage or 5)
	tool:SetAttribute("HarvestBonus", data.HarvestBonus or 0)
	tool.ToolTip = data.Description

	if not weaponTemplate then
		local handle = Instance.new("Part")
		handle.Name = "Handle"
		handle.Size = Vector3.new(1, 1, 4)
		handle.Color = data.Color
		handle.Material = Enum.Material.Metal
		handle.Parent = tool

		-- Blade tip so the weapon is visible in hand
		local tip = Instance.new("Part")
		tip.Name = "Blade"
		tip.Size = Vector3.new(0.6, 0.6, 2)
		tip.Color = Color3.fromRGB(220, 220, 230)
		tip.Material = Enum.Material.Metal
		tip.CanCollide = false
		local weld = Instance.new("WeldConstraint")
		tip.Parent = tool
		weld.Part0 = handle
		weld.Part1 = tip
		tip.CFrame = handle.CFrame * CFrame.new(0, 0, -3)
	else
		local handle = tool.Handle
		handle.Anchored = false
		handle.Massless = true
		handle.CanCollide = false
		handle.CanTouch = false
		handle.CanQuery = false
	end

	tool.Parent = player.Backpack
	notify(player, "Equipped " .. data.Name .. ".", "green")
end

-- ========================= HARVESTING =========================

local function setupNode(node)
	if not node:IsA("Model") then
		return
	end
	local prompt = node:FindFirstChildOfClass("ProximityPrompt", true)
	if not prompt then
		return
	end

	local function restore()
		for _, p in ipairs(node:GetDescendants()) do
			if p:IsA("BasePart") then
				p.Transparency = 0
				p.CanCollide = true
			end
		end
		node:SetAttribute("Depleted", false)
		if prompt then
			prompt.Enabled = true
		end
	end

	prompt.Triggered:Connect(function(player)
		if node:GetAttribute("Depleted") then
			return
		end
		local itemType = node:GetAttribute("ItemType")
		local amount = node:GetAttribute("YieldAmount") or 1

		-- Harvest bonus from the equipped tool and the player's race
		local char = player.Character
		local equipped = char and char:FindFirstChildOfClass("Tool")
		if equipped then
			local bonus = equipped:GetAttribute("HarvestBonus") or 0
			amount += bonus
		end
		if char then
			amount += char:GetAttribute("HarvestBonus") or 0
		end

		addItem(player, itemType, amount)
		notify(player, "+" .. amount .. " " .. ItemData.Get(itemType).Name, "green")

		node:SetAttribute("Depleted", true)
		prompt.Enabled = false
		for _, p in ipairs(node:GetDescendants()) do
			if p:IsA("BasePart") then
				p.Transparency = 1
				p.CanCollide = false
			end
		end
		task.delay(node:GetAttribute("RespawnSeconds") or 60, restore)
	end)
end

for _, node in ipairs(CollectionService:GetTagged("ResourceNode")) do
	setupNode(node)
end
CollectionService:GetInstanceAddedSignal("ResourceNode"):Connect(setupNode)

-- ========================= CRAFTING & ITEM USE =========================

Remotes.CraftRequest.OnServerEvent:Connect(function(player, recipeId)
	local recipe = ItemData.Recipes[recipeId]
	if not recipe then
		return
	end
	if not hasIngredients(player, recipe.Ingredients) then
		notify(player, "You lack the materials for that.", "red")
		return
	end
	for itemId, count in pairs(recipe.Ingredients) do
		removeItem(player, itemId, count)
	end
	addItem(player, recipeId, 1)
	notify(player, "Crafted " .. ItemData.Get(recipeId).Name .. "!", "green")
end)

Remotes.UseItemRequest.OnServerEvent:Connect(function(player, itemId)
	local data = ItemData.Get(itemId)
	if not data then
		return
	end
	local inv = inventories[player]
	if not inv or (inv[itemId] or 0) <= 0 then
		return
	end

	if data.Type == "Consumable" then
		local char = player.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + (data.HealAmount or 25))
			removeItem(player, itemId, 1)
			notify(player, "Used " .. data.Name .. ".", "green")
		end
	elseif data.Type == "Tool" then
		makeToolInstance(player, itemId)
	end
end)

-- ========================= STARTER CHEST =========================

task.spawn(function()
	local chest = workspace:FindFirstChild("GreenvalePOIs")
		and workspace.GreenvalePOIs:FindFirstChild("HomeBase")
		and workspace.GreenvalePOIs.HomeBase:FindFirstChild("StashChest")
	if not chest then
		return
	end
	local body = chest:FindFirstChild("Body")
	if not body then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Open"
	prompt.ObjectText = "Adventurer's Chest"
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = body

	prompt.Triggered:Connect(function(player)
		if chestOpened[player.UserId] then
			notify(player, "The chest is empty.", "yellow")
			return
		end
		chestOpened[player.UserId] = true
		addItem(player, "Wood", 4)
		addItem(player, "Stone", 2)
		addItem(player, "Herb", 2)
		notify(player, "You found some supplies!", "green")
	end)
end)

-- ========================= COMBAT =========================

local function onToolAdded(tool)
	tool.Activated:Connect(function()
		local now = os.clock()
		if (tool:GetAttribute("NextSwing") or 0) > now then
			return
		end
		tool:SetAttribute("NextSwing", now + 0.6)

		local char = tool.Parent
		if not char or not char:IsA("Model") then
			return
		end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if not hrp then
			return
		end
		local damage = tool:GetAttribute("Damage") or 5
		if char:GetAttribute("DamageMult") then
			damage = math.floor(damage * char:GetAttribute("DamageMult") + 0.5)
		end

		local enemies = workspace:FindFirstChild("Enemies")
		if not enemies then
			return
		end
		for _, enemy in ipairs(enemies:GetChildren()) do
			local eh = enemy:FindFirstChildOfClass("Humanoid")
			local eroot = enemy:FindFirstChild("HumanoidRootPart")
			if eh and eroot and eh.Health > 0 then
				local offset = eroot.Position - hrp.Position
				if offset.Magnitude <= 9 then
					local dot = hrp.CFrame.LookVector:Dot(offset.Unit)
					if dot > 0.25 then
						local player = Players:GetPlayerFromCharacter(char)
						if player then
							enemy:SetAttribute("LastDamagerUserId", player.UserId)
						end
						eh:TakeDamage(damage)
					end
				end
			end
		end
	end)
end

-- ========================= ENEMIES =========================

local enemiesFolder = Instance.new("Folder")
enemiesFolder.Name = "Enemies"
enemiesFolder.Parent = workspace

local function _weldAll(model, root)
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= root then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = p
			weld.Parent = p
		end
	end
end

local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)

local function makeEnemy(config, position)
	-- Visuals come from the CreatureFactory (Art Direction compliant);
	-- stats and behavior stay here, fully separate from appearance.
	local template = VisualAssets.GetCreature(config.Template, config.Variant)
	local model
	if template then
		model = template:Clone()
		local root = model.HumanoidRootPart
		local spawnHeight = model:GetAttribute("SpawnHeight")
			or model:FindFirstChildOfClass("Humanoid").HipHeight + root.Size.Y / 2
		model:PivotTo(
			CFrame.new(position + Vector3.new(0, spawnHeight, 0))
				* root.CFrame:ToObjectSpace(model:GetPivot())
		)
		model:SetAttribute("EnemyType", config.Template)
		model:SetAttribute("Variant", config.Variant)
	else
		model = CreatureFactory.BuildEnemy(config.Template, config.Variant, position)
	end
	if model then
		model:SetAttribute("EldoriaVisualStatus", template and "Approved" or "Prototype")
	end
	if not model then
		warn("[Eldoria] Missing creature template: " .. tostring(config.Template))
		return nil
	end
	model.Name = config.Name

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then
		warn("[Eldoria] Malformed creature template: " .. tostring(config.Template))
		model:Destroy()
		return nil
	end

	humanoid.MaxHealth = config.Health
	humanoid.Health = config.Health
	humanoid.WalkSpeed = config.WalkSpeed

	model:SetAttribute("Damage", config.Damage)
	model:SetAttribute("AggroRange", config.AggroRange)
	model:SetAttribute("AttackRange", 5)
	model:SetAttribute("Loot", config.Loot)
	model:SetAttribute("LootMin", config.LootMin)
	model:SetAttribute("LootMax", config.LootMax)
	model:SetAttribute("SpawnPos", position)

	-- Floating health bar
	local bar = Instance.new("BillboardGui")
	bar.Name = "HealthBar"
	bar.Size = UDim2.fromOffset(90, 12)
	bar.StudsOffset = Vector3.new(0, config.RootSize.Y + config.HeadSize.Y + 2, 0)
	bar.AlwaysOnTop = true
	bar.MaxDistance = 120
	bar.Parent = root
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(30, 25, 25)
	back.BorderSizePixel = 0
	back.Parent = bar
	local backCorner = Instance.new("UICorner")
	backCorner.CornerRadius = UDim.new(1, 0)
	backCorner.Parent = back
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(200, 60, 50)
	fill.BorderSizePixel = 0
	fill.Parent = back
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill
	local nameLabel = Instance.new("TextLabel")
	nameLabel.AnchorPoint = Vector2.new(0.5, 1)
	nameLabel.Position = UDim2.new(0.5, 0, 0, -4)
	nameLabel.Size = UDim2.fromOffset(120, 14)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = config.Name
	nameLabel.TextColor3 = Color3.fromRGB(235, 228, 215)
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 12
	nameLabel.TextStrokeTransparency = 0.5
	nameLabel.Parent = bar

	humanoid.HealthChanged:Connect(function(health)
		fill.Size = UDim2.fromScale(math.max(health / humanoid.MaxHealth, 0), 1)
		-- color shifts from red to green as health drops... green when healthy
		local ratio = health / humanoid.MaxHealth
		fill.BackgroundColor3 = Color3.fromRGB(200 * (1 - ratio) + 60, 60 + 140 * ratio, 50)
	end)
	bar.Enabled = false
	-- show the bar only when the enemy is damaged
	humanoid.HealthChanged:Connect(function(health)
		if health < humanoid.MaxHealth then
			bar.Enabled = true
		end
	end)

	humanoid.Died:Connect(function()
		-- Grant loot to the last damager
		local killerId = model:GetAttribute("LastDamagerUserId")
		local killer = killerId and Players:GetPlayerByUserId(killerId)
		if killer then
			local lootId = model:GetAttribute("Loot")
			local min = model:GetAttribute("LootMin") or 1
			local max = model:GetAttribute("LootMax") or 1
			local count = math.random(min, max)
			addItem(killer, lootId, count)
			notify(killer, "Looted " .. count .. "x " .. ItemData.Get(lootId).Name, "green")
		end
		model:SetAttribute("Dead", true)
		task.delay(3, function()
			model:Destroy()
		end)
	end)

	model.Parent = enemiesFolder
	root:SetNetworkOwner(nil) -- must be parented to Workspace first
	return model
end

-- Enemy archetypes: stats + behavior only. Visuals come from CreatureFactory
-- templates (config.Template), per the Art Direction doc.
local GOBLIN = {
	Template = "Goblin",
	Name = "Goblin",
	Health = 40,
	Damage = 8,
	WalkSpeed = 12,
	AggroRange = 45,
	HipHeight = 1.4,
	RootSize = Vector3.new(1.9, 2.0, 1.3),
	HeadSize = Vector3.new(1.35, 1.25, 1.3),
	Loot = "GoblinTrinket",
	LootMin = 1,
	LootMax = 2,
}
local WOLF = {
	Template = "Wolf",
	Name = "Greenvale Wolf",
	Health = 30,
	Damage = 6,
	WalkSpeed = 16,
	AggroRange = 50,
	HipHeight = 1.3,
	RootSize = Vector3.new(2.2, 2.0, 4.6),
	HeadSize = Vector3.new(1.3, 1.2, 1.3),
	Loot = "WolfPelt",
	LootMin = 1,
	LootMax = 1,
}
local FORESTGUARDIAN = {
	Template = "ForestGuardian",
	Name = "Forest Guardian",
	Health = 140,
	Damage = 16,
	WalkSpeed = 9,
	AggroRange = 40,
	HipHeight = 2.8,
	RootSize = Vector3.new(3.6, 7.2, 2.6),
	HeadSize = Vector3.new(2.0, 2.2, 2.0),
	Loot = "Elderwood",
	LootMin = 2,
	LootMax = 4,
}
local WILDBOAR = {
	Template = "WildBoar",
	Name = "Wild Boar",
	Health = 45,
	Damage = 9,
	WalkSpeed = 14,
	AggroRange = 35,
	HipHeight = 1.0,
	RootSize = Vector3.new(2.4, 1.9, 4.0),
	HeadSize = Vector3.new(1.3, 1.2, 1.3),
	Loot = "BoarHide",
	LootMin = 1,
	LootMax = 2,
}
local BANDIT = {
	Template = "Bandit",
	Name = "Bandit",
	Health = 60,
	Damage = 12,
	WalkSpeed = 14,
	AggroRange = 45,
	HipHeight = 2.0,
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HeadSize = Vector3.new(1.3, 1.3, 1.3),
	Loot = "BanditCoin",
	LootMin = 1,
	LootMax = 3,
}
local SKELETON = {
	Template = "Skeleton",
	Name = "Skeleton",
	Health = 55,
	Damage = 11,
	WalkSpeed = 12,
	AggroRange = 40,
	HipHeight = 2.0,
	RootSize = Vector3.new(1.6, 2.4, 1.0),
	HeadSize = Vector3.new(1.25, 1.25, 1.25),
	Loot = "BoneShard",
	LootMin = 1,
	LootMax = 2,
}
local CAVESPIDER = {
	Template = "CaveSpider",
	Name = "Cave Spider",
	Health = 35,
	Damage = 7,
	WalkSpeed = 15,
	AggroRange = 40,
	HipHeight = 1.1,
	RootSize = Vector3.new(2.6, 1.6, 3.4),
	HeadSize = Vector3.new(1.1, 0.9, 1.0),
	Loot = "SpiderSilk",
	LootMin = 1,
	LootMax = 2,
}
local GIANTRAT = {
	Template = "GiantRat",
	Name = "Giant Rat",
	Health = 20,
	Damage = 4,
	WalkSpeed = 13,
	AggroRange = 30,
	HipHeight = 0.8,
	RootSize = Vector3.new(1.8, 1.4, 3.0),
	HeadSize = Vector3.new(1.1, 1.0, 1.1),
	Loot = "RatTail",
	LootMin = 1,
	LootMax = 1,
}
local SLIME = {
	Template = "Slime",
	Name = "Forest Slime",
	Health = 25,
	Damage = 5,
	WalkSpeed = 8,
	AggroRange = 30,
	HipHeight = 0.4,
	RootSize = Vector3.new(2.0, 1.8, 2.0),
	HeadSize = Vector3.new(1.0, 1.0, 1.0),
	Loot = "SlimeGel",
	LootMin = 1,
	LootMax = 2,
}
local MUSHROOMCREATURE = {
	Template = "Mushroom",
	Name = "Glowcap Walker",
	Health = 30,
	Damage = 6,
	WalkSpeed = 6,
	AggroRange = 25,
	HipHeight = 0.7,
	RootSize = Vector3.new(1.4, 1.6, 1.4),
	HeadSize = Vector3.new(2.0, 1.5, 2.0),
	Loot = "Glowcap",
	LootMin = 1,
	LootMax = 2,
}
local STONECREATURE = {
	Template = "StoneCreature",
	Name = "Stone Creature",
	Health = 90,
	Damage = 14,
	WalkSpeed = 7,
	AggroRange = 35,
	HipHeight = 0.9,
	RootSize = Vector3.new(1.8, 1.9, 1.5),
	HeadSize = Vector3.new(1.4, 1.2, 1.3),
	Loot = "StoneShard",
	LootMin = 1,
	LootMax = 2,
}
local KOBOLD = {
	Template = "Kobold",
	Name = "Kobold",
	Health = 30,
	Damage = 6,
	WalkSpeed = 13,
	AggroRange = 40,
	HipHeight = 1.3,
	RootSize = Vector3.new(1.7, 1.8, 1.2),
	HeadSize = Vector3.new(1.2, 1.1, 1.3),
	Loot = "IronOre",
	LootMin = 1,
	LootMax = 1,
}
local FIREIMP = {
	Template = "FireImp",
	Name = "Fire Imp",
	Health = 40,
	Damage = 10,
	WalkSpeed = 15,
	AggroRange = 45,
	HipHeight = 1.1,
	RootSize = Vector3.new(1.5, 1.6, 1.1),
	HeadSize = Vector3.new(1.15, 1.1, 1.15),
	Loot = "ImpAsh",
	LootMin = 1,
	LootMax = 2,
}
local YOUNGWYVERN = {
	Template = "YoungWyvern",
	Name = "Young Wyvern",
	Health = 120,
	Damage = 18,
	WalkSpeed = 18,
	AggroRange = 60,
	HipHeight = 1.2,
	RootSize = Vector3.new(2.0, 1.8, 4.2),
	HeadSize = Vector3.new(1.3, 1.2, 1.3),
	Loot = "WyvernScale",
	LootMin = 1,
	LootMax = 2,
}

-- Spawn definitions: {config, position}, anchored to landmark POIs
local spawnDefs = {}
-- Goblin Camp (419, 325): goblins and their kobold cousins
for _, offset in ipairs({ { 0, 0, 0 }, { 10, 0, 6 }, { -8, 0, 10 }, { 5, 0, -9 } }) do
	table.insert(spawnDefs, { GOBLIN, Vector3.new(420 + offset[1], 1, 338 + offset[3]) })
end
for _, pos in ipairs({ { 400, 345 }, { 435, 315 } }) do
	table.insert(spawnDefs, { KOBOLD, Vector3.new(pos[1], 1, pos[2]) })
end
-- Greenvale meadows: wolf packs and wild boars
for _, pos in ipairs({ { 80, 280 }, { 140, 320 }, { 40, 340 }, { -60, 250 }, { 180, 260 } }) do
	table.insert(spawnDefs, { WOLF, Vector3.new(pos[1], 1, pos[2]) })
end
for _, pos in ipairs({ { 110, 300 }, { 160, 280 }, { 60, 360 } }) do
	table.insert(spawnDefs, { WILDBOAR, Vector3.new(pos[1], 1, pos[2]) })
end
-- Old Watchtower (348, -258): bandits nest in the ruins, rats scavenge below
for _, pos in ipairs({ { 330, -230 }, { 370, -270 }, { 310, -290 } }) do
	table.insert(spawnDefs, { BANDIT, Vector3.new(pos[1], 1, pos[2]) })
end
for _, pos in ipairs({ { 340, -240 }, { 362, -248 } }) do
	table.insert(spawnDefs, { GIANTRAT, Vector3.new(pos[1], 1, pos[2]) })
end
-- Moon Temple ruins (-150, -750): undead and constructs guard the hollow
for _, pos in ipairs({ { -140, -730 }, { -170, -770 }, { -120, -760 } }) do
	table.insert(spawnDefs, { SKELETON, Vector3.new(pos[1], 1, pos[2]) })
end
for _, pos in ipairs({ { -180, -780 }, { -110, -740 } }) do
	table.insert(spawnDefs, { STONECREATURE, Vector3.new(pos[1], 1, pos[2]) })
end
for _, pos in ipairs({ { -100, -700 }, { -160, -720 } }) do
	table.insert(spawnDefs, { CAVESPIDER, Vector3.new(pos[1], 1, pos[2]) })
end
for _, pos in ipairs({ { -190, -800 }, { -130, -790 } }) do
	table.insert(spawnDefs, { FIREIMP, Vector3.new(pos[1], 1, pos[2]) })
end
for _, pos in ipairs({ { -60, -870 }, { -20, -890 } }) do
	table.insert(spawnDefs, { YOUNGWYVERN, Vector3.new(pos[1], 1, pos[2]) })
end
-- Forest Guardians protect the Silverwood depths
for _, pos in ipairs({ { -120, -720 }, { 140, -700 }, { -40, -860 }, { 260, -820 } }) do
	table.insert(spawnDefs, { FORESTGUARDIAN, Vector3.new(pos[1], 1, pos[2]) })
end
-- Glowcap Walkers bloom in the deep forest
for _, pos in ipairs({ { -100, -690 }, { 150, -680 } }) do
	table.insert(spawnDefs, { MUSHROOMCREATURE, Vector3.new(pos[1], 1, pos[2]) })
end
-- Gentle slimes near HomeBase for early adventurers
for _, pos in ipairs({ { 60, 100 }, { 100, -40 }, { 40, 120 } }) do
	table.insert(spawnDefs, { SLIME, Vector3.new(pos[1], 1, pos[2]) })
end

-- Spawner keeps the population topped up
local spawned = {}
task.spawn(function()
	while true do
		for i, def in ipairs(spawnDefs) do
			local existing = spawned[i]
			if not existing or not existing.Parent or existing:GetAttribute("Dead") then
				spawned[i] = makeEnemy(def[1], def[2])
			end
		end
		task.wait(15)
	end
end)

-- Simple AI: aggro, chase, attack, wander
local wanderTargets = {}
task.spawn(function()
	while true do
		for _, enemy in ipairs(enemiesFolder:GetChildren()) do
			local humanoid = enemy:FindFirstChildOfClass("Humanoid")
			local root = enemy:FindFirstChild("HumanoidRootPart")
			if humanoid and root and humanoid.Health > 0 then
				local spawnPos = enemy:GetAttribute("SpawnPos")
				local aggro = enemy:GetAttribute("AggroRange") or 40

				-- Find nearest player character
				local nearest, nearestDist = nil, aggro
				for _, player in ipairs(Players:GetPlayers()) do
					local char = player.Character
					local charRoot = char and char:FindFirstChild("HumanoidRootPart")
					local charHum = char and char:FindFirstChildOfClass("Humanoid")
					if charRoot and charHum and charHum.Health > 0 then
						local dist = (charRoot.Position - root.Position).Magnitude
						if dist < nearestDist then
							nearest, nearestDist = charRoot, dist
						end
					end
				end

				if nearest then
					humanoid:MoveTo(nearest.Position)
					if nearestDist <= (enemy:GetAttribute("AttackRange") or 5) then
						local now = os.clock()
						if (enemy:GetAttribute("NextAttack") or 0) <= now then
							enemy:SetAttribute("NextAttack", now + 1.2)
							local victimHum = nearest.Parent
								and nearest.Parent:FindFirstChildOfClass("Humanoid")
							if victimHum then
								victimHum:TakeDamage(enemy:GetAttribute("Damage") or 5)
							end
						end
					end
				else
					-- Wander near spawn
					local target = wanderTargets[enemy]
					if not target or (root.Position - target).Magnitude < 4 then
						local angle = math.random() * math.pi * 2
						local radius = math.random(5, 20)
						target = spawnPos + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
						wanderTargets[enemy] = target
					end
					humanoid:MoveTo(target)
				end
			end
		end
		task.wait(0.3)
	end
end)

-- ========================= STARTER KIT =========================
-- Granted once per session when the player commits to a race:
-- a weapon, an axe for wood, and a pickaxe for stone/ore.

local starterKitGranted = {}

task.spawn(function()
	local raceChanged = ServerStorage:WaitForChild("EldoriaRaceChanged", 30)
	if not raceChanged then
		return
	end
	raceChanged.Event:Connect(function(player, _raceId)
		if starterKitGranted[player.UserId] then
			return
		end
		starterKitGranted[player.UserId] = true

		addItem(player, "OldSword", 1)
		addItem(player, "StoneAxe", 1)
		addItem(player, "StonePickaxe", 1)
		makeToolInstance(player, "OldSword")
		makeToolInstance(player, "StoneAxe")
		makeToolInstance(player, "StonePickaxe")
		Remotes.Notify:FireClient(
			player,
			"You set out with an Old Sword, a Stone Axe and a Stone Pickaxe.",
			"green"
		)
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	starterKitGranted[player.UserId] = nil
end)

-- ========================= PLAYERS =========================

-- Loot chests hand their rewards through this bridge
local lootBridge = ServerStorage:FindFirstChild("EldoriaLootBridge")
if lootBridge then
	lootBridge.Event:Connect(function(player, itemId, count)
		if inventories[player] then
			addItem(player, itemId, count)
			syncInventory(player)
		end
	end)
end

-- World pickups hand their items through this bridge
task.spawn(function()
	local pickupBridge = ServerStorage:WaitForChild("EldoriaPickupCollected", 30)
	if not pickupBridge then
		return
	end
	pickupBridge.Event:Connect(function(player, itemId, count)
		if inventories[player] then
			addItem(player, itemId, count)
		end
	end)
end)

-- ========================= PERSISTENCE BRIDGES =========================
-- Used by EldoriaPersistence to load and save player data.

local getInvFunc = Instance.new("BindableFunction")
getInvFunc.Name = "EldoriaGetInventory"
getInvFunc.Parent = ServerStorage

local setInvEvent = Instance.new("BindableEvent")
setInvEvent.Name = "EldoriaSetInventory"
setInvEvent.Parent = ServerStorage

local invChangedEvent = Instance.new("BindableEvent")
invChangedEvent.Name = "EldoriaInventoryChanged"
invChangedEvent.Parent = ServerStorage

local equipToolEvent = Instance.new("BindableEvent")
equipToolEvent.Name = "EldoriaEquipTool"
equipToolEvent.Parent = ServerStorage

getInvFunc.OnInvoke = function(player)
	return inventories[player]
end

setInvEvent.Event:Connect(function(player, inv)
	if typeof(player) == "Instance" and player:IsA("Player") then
		inventories[player] = inv or {}
		syncInventory(player)
	end
end)

equipToolEvent.Event:Connect(function(player, itemId)
	if typeof(player) == "Instance" and player:IsA("Player") then
		makeToolInstance(player, itemId)
	end
end)

local function onCharacterAdded(_player, character)
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			child:SetAttribute("NextSwing", 0)
			onToolAdded(child)
		end
	end)
end

local function onPlayerAdded(player)
	inventories[player] = {
		OldSword = 1,
		Wood = 3,
		Herb = 1,
		HealingSalve = 1,
	}
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(player, char)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
	syncInventory(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoving:Connect(function(player)
	inventories[player] = nil
	chestOpened[player.UserId] = nil
end)

print("[Eldoria] Server systems online.")
