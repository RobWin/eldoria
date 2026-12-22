--[[
	Eldoria – World Loot Chests
	Treasure chests scattered across Greenvale. Each grants random
	loot when opened, then locks and refills after a cooldown.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local WorldGrantRules = require(ReplicatedStorage.Eldoria.WorldGrantRules)
local WeaponDefs = require(ReplicatedStorage.Eldoria.WeaponDefs)
local WeaponLoot = require(script.Parent.WeaponLoot)
local Remotes = ReplicatedStorage.Eldoria.Remotes

-- G2b-2b-2: the world grant bridge (BindableFunction created by EldoriaServer). Until it is found a
-- chest cannot be opened (fail closed: the loot stays in the chest).
local grantBridge = nil
task.spawn(function()
	grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
	if not grantBridge then
		warn("[Eldoria] EldoriaGrantItem missing: loot chests stay closed")
	end
end)

local CHEST_COOLDOWN = 180

-- Not an item id: the one table entry that WeaponLoot.rollChestWeapon resolves to a weapon.
local WEAPON_GROUP = "@weapon"

-- Weighted loot table: {itemId, min, max, weight}
local LOOT_TABLE = {
	{ "Wood", 2, 5, 30 },
	{ "Stone", 2, 4, 25 },
	{ "Herb", 1, 3, 20 },
	{ "IronOre", 1, 2, 15 },
	{ "HealingSalve", 1, 2, 7 },
	{ "GoblinTrinket", 1, 1, 3 },
	{ "Elderwood", 1, 2, 10 },
	{ "Moonpetal", 1, 2, 8 },
	{ "Glowcap", 1, 2, 8 },
	{ "MoonSalve", 1, 1, 4 },
	{ WEAPON_GROUP, 1, 1, 4 }, -- placeholder weight (4 of 134)
}

local function rollLoot()
	local totalWeight = 0
	for _, entry in ipairs(LOOT_TABLE) do
		totalWeight += entry[4]
	end
	local roll = math.random() * totalWeight
	local acc = 0
	for _, entry in ipairs(LOOT_TABLE) do
		acc += entry[4]
		if roll <= acc then
			if entry[1] == WEAPON_GROUP then
				local weaponId = WeaponLoot.rollChestWeapon(WeaponDefs.rows, math.random())
				if weaponId == nil then
					break -- empty pool: fall back to the first entry below
				end
				return weaponId, 1
			end
			return entry[1], math.random(entry[2], entry[3])
		end
	end
	return LOOT_TABLE[1][1], LOOT_TABLE[1][2]
end

local function makeChest(position)
	local chest = Instance.new("Model")
	chest.Name = "LootChest"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(4.5, 2.5, 3)
	body.Color = Color3.fromRGB(105, 70, 45)
	body.Material = Enum.Material.WoodPlanks
	body.Anchored = true
	body.CFrame = CFrame.new(position + Vector3.new(0, 1.25, 0))
	body.Parent = chest

	local lid = Instance.new("Part")
	lid.Name = "Lid"
	lid.Size = Vector3.new(4.7, 1.1, 3.2)
	lid.Color = Color3.fromRGB(80, 52, 32)
	lid.Material = Enum.Material.WoodPlanks
	lid.Anchored = true
	lid.CFrame = body.CFrame * CFrame.new(0, 1.8, 0)
	lid.Parent = chest

	local band = Instance.new("Part")
	band.Name = "Band"
	band.Size = Vector3.new(1, 2.7, 3.2)
	band.Color = Color3.fromRGB(160, 130, 60)
	band.Material = Enum.Material.Metal
	band.Anchored = true
	band.CFrame = body.CFrame
	band.Parent = chest

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Open"
	prompt.ObjectText = "Treasure Chest"
	prompt.HoldDuration = 0.8
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = body

	-- Closure-local state (NOT an attribute: attributes replicate). pendingRoll keeps the rolled loot
	-- while no player can take it: a full inventory keeps the chest open and the roll; an invalid
	-- roll is dropped; success closes the chest until refill.
	local state = WorldGrantRules.newChest()
	prompt.Triggered:Connect(function(player)
		if not state.open then
			Remotes.Notify:FireClient(player, "The chest is empty. It may refill later...", "yellow")
			return
		end
		if not grantBridge then
			return
		end
		local roll = WorldGrantRules.chestBegin(state, rollLoot)
		if not roll then
			return
		end
		local ok, code =
			WorldGrantRules.normalize(pcall(grantBridge.Invoke, grantBridge, player, roll.itemId, roll.count))
		local outcome = WorldGrantRules.chestFinish(state, ok, code)
		if outcome == "dropped" then
			warn(
				"[Eldoria] loot chest roll dropped: " .. tostring(roll.itemId) .. " x" .. tostring(roll.count)
			)
			return
		elseif outcome ~= "granted" then
			-- "full" (the bridge sent the notice) or "unavailable": chest and roll stay.
			return
		end
		lid.CFrame = body.CFrame * CFrame.new(0, 2.4, -1.2) * CFrame.Angles(math.rad(-70), 0, 0)
		local data = ItemData.Get(roll.itemId)
		Remotes.Notify:FireClient(player, "Found " .. roll.count .. "x " .. data.Name .. "!", "green")
		task.delay(CHEST_COOLDOWN, function()
			if body.Parent then
				WorldGrantRules.chestRefill(state)
				lid.CFrame = body.CFrame * CFrame.new(0, 1.8, 0)
			end
		end)
	end)

	return chest
end

-- Chest locations across Greenvale: {x, z, yOffset}
local LOCATIONS = {
	{ 350, -245, 8 },
	{ 300, 205, 3 },
	{ 335, 218, 3 },
	{ 415, 335, 2 },
	{ -30, 30, 3 },
	{ 128, 100, 2 },
	{ 200, 100, 3 },
	{ -120, 55, 2 },
	{ -300, -300, 3 },
	{ 150, 350, 2 },
	{ -150, -750, 4 }, -- Moon Temple altar
	{ 60, -560, 6 }, -- elven settlement ground
	{ -250, -650, 3 }, -- silverwood mound
	{ 350, -580, 3 }, -- silverwood east
}

local chestFolder = Instance.new("Folder")
chestFolder.Name = "LootChests"
chestFolder.Parent = workspace

for _, loc in ipairs(LOCATIONS) do
	local ray = workspace:Raycast(Vector3.new(loc[1], 200, loc[2]), Vector3.new(0, -400, 0))
	if ray then
		local pos = ray.Position + Vector3.new(0, loc[3], 0)
		makeChest(pos).Parent = chestFolder
	end
end

print("[Eldoria] Loot chests placed.")
