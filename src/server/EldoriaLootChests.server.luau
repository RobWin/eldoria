--[[
	Eldoria – World Loot Chests
	Treasure chests scattered across Greenvale. Each grants random
	loot when opened, then locks and refills after a cooldown.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local WorldGrantRules = require(ReplicatedStorage.Eldoria.WorldGrantRules)
local ChestPlacement = require(ReplicatedStorage.Eldoria.ChestPlacement)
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

-- Chest locations across Greenvale: {x, z}. ChestPlacement moves a spot to open terrain when needed.
local LOCATIONS = {
	{ 350, -245 },
	{ 300, 205 },
	{ 335, 218 },
	{ 415, 335 },
	{ -30, 30 },
	{ 128, 100 },
	{ 200, 100 },
	{ -120, 55 },
	{ -300, -300 },
	{ 150, 350 },
	{ -150, -750 }, -- Moon Temple (ground near the altar)
	{ 60, -560 }, -- elven settlement ground
	{ -250, -650 }, -- silverwood mound
	{ 350, -580 }, -- silverwood east
}

local RAY_START_Y = 2000
local RAY_LENGTH = 4000

local terrainParams = RaycastParams.new()
terrainParams.FilterType = Enum.RaycastFilterType.Include
terrainParams.FilterDescendantsInstances = { workspace.Terrain }
terrainParams.IgnoreWater = false

-- Unfiltered: the first collidable thing from above (canopy, roof, another chest) must be terrain.
local coverParams = RaycastParams.new()
coverParams.RespectCanCollide = true

-- Everything but terrain counts as an obstacle; the LootChests folder is NOT excluded, so two chests
-- never share a spot.
local clearParams = OverlapParams.new()
clearParams.FilterType = Enum.RaycastFilterType.Exclude
clearParams.FilterDescendantsInstances = { workspace.Terrain }

local probes = {
	terrainAt = function(x: number, z: number): number?
		local hit =
			workspace:Raycast(Vector3.new(x, RAY_START_Y, z), Vector3.new(0, -RAY_LENGTH, 0), terrainParams)
		if not hit or hit.Material == Enum.Material.Water then
			return nil
		end
		return hit.Position.Y
	end,
	firstSolidIsTerrain = function(x: number, z: number): boolean
		local hit =
			workspace:Raycast(Vector3.new(x, RAY_START_Y, z), Vector3.new(0, -RAY_LENGTH, 0), coverParams)
		return hit ~= nil and hit.Instance == workspace.Terrain
	end,
	isClear = function(centre): boolean
		-- Body (centre) plus lid (1.8 above, 4.7 x 1.1 x 3.2) as one box.
		local boxCentre = CFrame.new(centre.x, centre.y + 0.55, centre.z)
		local boxSize = Vector3.new(4.7, 3.6, 3.2)
		for _, part in ipairs(workspace:GetPartBoundsInBox(boxCentre, boxSize, clearParams)) do
			if part.CanCollide then
				return false
			end
		end
		return true
	end,
}

local chestFolder = Instance.new("Folder")
chestFolder.Name = "LootChests"
chestFolder.Parent = workspace

for _, loc in ipairs(LOCATIONS) do
	local pos = ChestPlacement.select(loc[1], loc[2], probes)
	if pos then
		local bottom = Vector3.new(pos.x, pos.y, pos.z)
		makeChest(bottom).Parent = chestFolder
		print(string.format("[Eldoria] Loot chest at %.1f, %.1f, %.1f", pos.x, pos.y, pos.z))
	else
		warn(string.format("[Eldoria] Loot chest skipped, no free ground near %d, %d", loc[1], loc[2]))
	end
end

print("[Eldoria] Loot chests placed.")
