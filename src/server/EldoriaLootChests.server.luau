--[[
	Eldoria – World Loot Chests
	Treasure chests scattered across Greenvale. Each grants random
	loot when opened, then locks and refills after a cooldown.
	Realm places use the Studio parts tagged LootContainer instead of the Greenvale list: all
	containers that a camp of the run layout guards, plus a random sample of the others. A container
	of a guarded site stays locked until the guards are dead (CampGuards). The hub has no chests
	(PlaceConfig).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local placeBoot = require(ReplicatedStorage.Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId)
if placeBoot.lootChests == "none" then
	return
end

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local WorldGrantRules = require(ReplicatedStorage.Eldoria.WorldGrantRules)
local WeaponDefs = require(ReplicatedStorage.Eldoria.WeaponDefs)
local WeaponLoot = require(script.Parent.WeaponLoot)
local ArmorLoot = require(script.Parent.ArmorLoot)
local ChestPlacement = require(ReplicatedStorage.Eldoria.ChestPlacement)
local CampGuards = require(script.Parent.CampGuards)
local GroundProbe = require(script.Parent.GroundProbe)
local RealmLayout = require(script.Parent.RealmLayout)
local RealmRules = require(script.Parent.RealmRules)
local RealmWorld = require(script.Parent.RealmWorld)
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
-- Likewise for ArmorLoot.rollChest.
local ARMOR_GROUP = "@armor"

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
	{ "Bandage", 1, 2, 14 },
	{ WEAPON_GROUP, 1, 1, 14 }, -- placeholder weight (14 of 166)
	{ ARMOR_GROUP, 1, 1, 8 }, -- placeholder weight (8 of 166)
}

-- People whose weapons the chests of this realm favour; nil outside the four realms. Fixed for the server.
local realmPeople = require(ReplicatedStorage.Eldoria.PlaceConfig).weaponPeopleOf(game.PlaceId)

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
				local weaponId = WeaponLoot.rollChestWeapon(WeaponDefs.rows, math.random(), realmPeople)
				if weaponId == nil then
					break -- empty pool: fall back to the first entry below
				end
				return weaponId, 1
			elseif entry[1] == ARMOR_GROUP then
				local armorId = ArmorLoot.rollChest(math.random())
				if armorId == nil then
					break
				end
				return armorId, 1
			end
			return entry[1], math.random(entry[2], entry[3])
		end
	end
	return LOOT_TABLE[1][1], LOOT_TABLE[1][2]
end

-- The personal state of every chest; one PlayerRemoving prunes open entries (closed ones wait for their refill).
local allStates = {}
Players.PlayerRemoving:Connect(function(player)
	for _, state in ipairs(allStates) do
		WorldGrantRules.personalLeave(state, player.UserId)
	end
end)

-- guard: id of the guarded site the chest belongs to, or nil.
local function makeChest(position, guard: string?)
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
	-- Personal loot: open/busy/cooldown state per UserId (WorldGrantRules.personal*), one refill clock per player.
	local state = WorldGrantRules.newPersonalChest()
	table.insert(allStates, state)
	local lidGeneration = 0
	prompt.Triggered:Connect(function(player)
		if not WorldGrantRules.personalIsOpen(state, player.UserId, os.clock()) then
			Remotes.Notify:FireClient(player, "The chest is empty. It may refill later...", "yellow")
			return
		end
		if CampGuards.locked(guard) then
			Remotes.Notify:FireClient(player, "Die Wachen leben noch. Besiege sie zuerst!", "red")
			return
		end
		if not grantBridge then
			return
		end
		local userId = player.UserId
		local roll = WorldGrantRules.personalBegin(state, userId, os.clock(), rollLoot)
		if not roll then
			return
		end
		local ok, code =
			WorldGrantRules.normalize(pcall(grantBridge.Invoke, grantBridge, player, roll.itemId, roll.count))
		local outcome = WorldGrantRules.personalFinish(state, userId, os.clock(), ok, code, CHEST_COOLDOWN)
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
		-- The lid is shared: it follows the last opener and closes CHEST_COOLDOWN after that opening.
		lidGeneration += 1
		local generation = lidGeneration
		task.delay(CHEST_COOLDOWN, function()
			if body.Parent and generation == lidGeneration then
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

-- Everything but terrain counts as an obstacle; the LootChests folder is NOT excluded, so two chests
-- never share a spot.
local clearParams = OverlapParams.new()
clearParams.FilterType = Enum.RaycastFilterType.Exclude
clearParams.FilterDescendantsInstances = { workspace.Terrain }

local probes = {
	terrainAt = GroundProbe.terrainAt,
	firstSolidIsTerrain = GroundProbe.firstSolidIsTerrain,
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

-- Signal for WorldCamps (hideout models as scenery): every chest of this place is placed. The value covers a
-- listener that arrives late (a BoolValue: read it, or wait for Changed); WorldCamps places no house without the signal.
local chestsDone = Instance.new("BoolValue")
chestsDone.Name = "EldoriaChestsDone"
chestsDone.Parent = ServerStorage
local function announceChestsDone()
	chestsDone.Value = true
end

-- Realm: chests at every LootContainer marker a loot camp guards, plus a random sample of the others. A
-- marker inside a building keeps its floor; a marker with an unusable height (below the terrain, floating)
-- falls back to open terrain near its XZ.
local function placeRealmChest(marker, guard: string?): boolean
	local floorParams = RaycastParams.new()
	floorParams.RespectCanCollide = true
	floorParams.FilterDescendantsInstances = { marker.instance }
	local at = marker.position
	local pos = ChestPlacement.selectOnFloor({ x = at.X, y = at.Y, z = at.Z }, {
		terrainAt = GroundProbe.terrainAt,
		floorBelow = function(x: number, y: number, z: number, depth: number): number?
			local hit = workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -depth, 0), floorParams)
			if not hit or hit.Material == Enum.Material.Water then
				return nil
			end
			return hit.Position.Y
		end,
		isClear = function(centre): boolean
			-- Same top as the terrain check, but lifted off the floor part the chest stands on.
			local box = CFrame.new(centre.x, centre.y + 0.7, centre.z)
			for _, part in ipairs(workspace:GetPartBoundsInBox(box, Vector3.new(4.7, 3.3, 3.2), clearParams)) do
				if part.CanCollide then
					return false
				end
			end
			return true
		end,
	}) or ChestPlacement.select(at.X, at.Z, probes)
	if pos then
		makeChest(Vector3.new(pos.x, pos.y, pos.z), guard).Parent = chestFolder
		return true
	end
	return false
end

local function placeRealmChests()
	local containers = RealmWorld.lootContainers()
	local guarded, others = RealmRules.splitGuarded(containers, RealmLayout.get().camps)
	local plan = RealmLayout.get()
	local tried, placed = 0, 0
	local function try(marker): number
		tried += 1
		if tried % 8 == 0 then
			task.wait() -- spread the raycasts over several frames
		end
		return if placeRealmChest(marker, RealmLayout.guardOf(plan, marker.instance)) then 1 else 0
	end
	for _, marker in ipairs(guarded) do
		placed += try(marker)
	end
	local atCamps = placed
	-- Twice the target, so markers without a free spot can be skipped with bounded work.
	for _, marker in ipairs(RealmRules.sample(others, 2 * RealmRules.CHEST_COUNT, math.random)) do
		if placed - atCamps >= RealmRules.CHEST_COUNT then
			break
		end
		placed += try(marker)
	end
	print(
		string.format(
			"[Eldoria] Realm loot chests: %d placed (%d at camps), %d markers.",
			placed,
			atCamps,
			#containers
		)
	)
	announceChestsDone()
end

if placeBoot.lootChests == "realm" then
	placeRealmChests()
	return
end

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
announceChestsDone()
