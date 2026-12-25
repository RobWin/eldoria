--[[
	Eldoria - hideout models as scenery on the normal maps (ServerScriptService). Camps (tent + campfire) on a ring around the
	enemy camps and up to four houses at loot chests that no enemy guards. Decorative and enterable: no loot, no prompt; the
	chest module and the chest collision of every placed model are left out. The hub is excluded (PlaceConfig role).

	Realm places read RealmLayout.get() (camps, spawns, patrol segments); sandbox places (also "Vier Reiche") read the
	authored list SandboxSpawns and cluster it into camps. Both use the real workspace.LootChests instances, so the places
	wait for EldoriaLootChests ("EldoriaChestsDone", with a timeout: no house without it). Site selection is the pure
	WorldCampRules; this script reads the world, checks terrain, obstacles and players, and parents the copies.
	Everything from the last obstacle check to the parenting runs in one frame (no yield). Studio behaviour is UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local placeBoot = require(ReplicatedStorage.Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId)
if placeBoot.role == "hub" or placeBoot.lootChests == "none" then
	return
end

local Rules = require(ReplicatedStorage.Eldoria.WorldCampRules)
local HideoutModels = require(ReplicatedStorage.Eldoria.HideoutModels)
local GroundProbe = require(script.Parent.GroundProbe)
local HideoutModelLibrary = require(script.Parent.HideoutModelLibrary)

local LOAD_TIMEOUT = 60 -- seconds the models may take to load
local CHESTS_TIMEOUT = 90 -- seconds EldoriaLootChests may take
local PLOT_TIMEOUT = 20 -- fallback HomePlot creation of EldoriaSettlement (sandbox only)
local YIELD_EVERY = 6 -- candidates between two task.wait()

-- Tags of marker parts: never an obstacle.
local MARKER_TAGS = {
	"RunStart",
	"EnemyCamp",
	"LootContainer",
	"EnemyPatrol",
	"ExtractionPoint",
	"SpawnZone",
	"HomePlot",
	"SettlementChestAnchor",
}
local NO_CHEST_MODULE = { chest = true }
local NO_CHEST_BOX = { ["COL chest"] = true }

local folder = Instance.new("Folder")
folder.Name = "WorldCamps"
folder.Parent = workspace

local function positionOf(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function waitSettled(library: any): boolean
	local began = os.clock()
	while os.clock() - began < LOAD_TIMEOUT do
		local loading = false
		for _, stage in ipairs({ "campfire", "tent", "house" }) do
			loading = loading or library.status(stage) == "loading"
		end
		if not loading then
			return true
		end
		task.wait(0.5)
	end
	return false
end

-- The sandbox creates fallback HomePlots (EldoriaSettlement) at its start; wait for any plot, bounded.
local function waitPlots()
	if not placeBoot.settlementChest or #CollectionService:GetTagged("HomePlot") > 0 then
		return
	end
	local thread = coroutine.running()
	local resumed = false
	local function resume()
		if not resumed then
			resumed = true
			task.spawn(thread)
		end
	end
	local connection = CollectionService:GetInstanceAddedSignal("HomePlot"):Connect(resume)
	task.delay(PLOT_TIMEOUT, resume)
	coroutine.yield()
	connection:Disconnect()
end

-- True once EldoriaLootChests has announced its chests; false on a timeout.
local function waitChests(): boolean
	local began = os.clock()
	local done = ServerStorage:WaitForChild("EldoriaChestsDone", CHESTS_TIMEOUT)
	if done == nil then
		return false
	end
	if done.Value == true then
		return true
	end
	local thread = coroutine.running()
	local resumed = false
	local function resume()
		if not resumed then
			resumed = true
			task.spawn(thread)
		end
	end
	local connection = done.Changed:Connect(resume)
	task.delay(math.max(CHESTS_TIMEOUT - (os.clock() - began), 0), resume)
	coroutine.yield()
	connection:Disconnect()
	return done.Value == true
end

-- ===== reading the world =====

local function segmentsOf(points: { any }, loop: boolean, r: number, kind: string, into: { any })
	for i, point in ipairs(points) do
		table.insert(into, { x = point.x, z = point.z, r = r, kind = kind })
		local nextPoint = points[i + 1] or (if loop and #points > 2 then points[1] else nil)
		if nextPoint ~= nil then
			table.insert(
				into,
				{ ax = point.x, az = point.z, bx = nextPoint.x, bz = nextPoint.z, r = r, kind = kind }
			)
		end
	end
end

-- { anchors = { {x,z} }, spawns = { {x,z} }, exclusions = { ... } } of the world that does not depend on the chests.
local function readWorld(): any
	local anchors, spawns, exclusions = {}, {}, {}
	if placeBoot.role == "realm" then
		local plan = require(script.Parent.RealmLayout).get()
		for _, camp in ipairs(plan.camps) do
			if camp.route == nil then
				table.insert(anchors, { x = camp.x, z = camp.z })
			end
			table.insert(spawns, { x = camp.x, z = camp.z })
			table.insert(exclusions, { x = camp.x, z = camp.z, r = camp.radius or 0, kind = "camp area" })
			for _, spot in ipairs(camp.spawns) do
				table.insert(spawns, { x = spot.x, z = spot.z })
				table.insert(exclusions, { x = spot.x, z = spot.z, r = 6, kind = "spawn" })
			end
			segmentsOf(camp.round, camp.loop, 5, "patrol", exclusions)
		end
		for _, start in ipairs(plan.starts) do
			table.insert(exclusions, { x = start.x, z = start.z, r = 12, kind = "start" })
		end
		for _, point in ipairs(plan.extraction) do
			table.insert(exclusions, { x = point.x, z = point.z, r = 14, kind = "extraction" })
		end
	else
		local SandboxSpawns = require(script.Parent.SandboxSpawns)
		for _, entry in ipairs(SandboxSpawns.list) do
			table.insert(spawns, { x = entry.x, z = entry.z })
			table.insert(exclusions, { x = entry.x, z = entry.z, r = 6, kind = "spawn" })
		end
		for _, camp in ipairs(Rules.clusterCamps(spawns, Rules.CLUSTER_LINK)) do
			table.insert(anchors, { x = camp.x, z = camp.z })
		end
	end
	-- Markers of any place (realm markers, plots, anchors): a circle each.
	for _, tag in ipairs(MARKER_TAGS) do
		for _, instance in ipairs(CollectionService:GetTagged(tag)) do
			if instance:IsDescendantOf(workspace) then
				local at = positionOf(instance)
				if at ~= nil then
					local r = 6
					if tag == "HomePlot" and instance:IsA("BasePart") then
						r = 0.71 * math.max(instance.Size.X, instance.Size.Z) -- the plot square and its corners
					elseif tag == "ExtractionPoint" or tag == "SettlementChestAnchor" then
						r = 14
					end
					table.insert(exclusions, { x = at.X, z = at.Z, r = r, kind = "marker" })
				end
			end
		end
	end
	for _, spawn in ipairs(workspace:GetDescendants()) do
		if spawn:IsA("SpawnLocation") then
			table.insert(exclusions, { x = spawn.Position.X, z = spawn.Position.Z, r = 14, kind = "marker" })
		end
	end
	local settlementChest = workspace:FindFirstChild("SettlementChest")
	if settlementChest and settlementChest:IsA("BasePart") then
		table.insert(
			exclusions,
			{ x = settlementChest.Position.X, z = settlementChest.Position.Z, r = 14, kind = "marker" }
		)
	end
	local pickups = workspace:FindFirstChild("Pickups")
	if pickups then
		for _, child in ipairs(pickups:GetChildren()) do
			local at = positionOf(child)
			if at ~= nil then
				table.insert(exclusions, { x = at.X, z = at.Z, r = 6, kind = "pickup" })
			end
		end
	end
	return { anchors = anchors, spawns = spawns, exclusions = exclusions }
end

-- The real chests (workspace.LootChests): { { x, z, id, instance } } and one exclusion each.
local function readChests(): ({ any }, { any })
	local chests, exclusions = {}, {}
	local chestFolder = workspace:FindFirstChild("LootChests")
	if chestFolder then
		for _, chest in ipairs(chestFolder:GetChildren()) do
			local at = positionOf(chest)
			if at ~= nil and chest:IsA("Model") and chest:FindFirstChild("Body") then
				table.insert(chests, { x = at.X, z = at.Z, id = chest, instance = chest })
				table.insert(exclusions, { x = at.X, z = at.Z, r = 6, kind = "chest", id = chest })
			end
		end
	end
	return chests, exclusions
end

-- ===== checks at the site =====

local function heightsOf(samples: { any }): ({ number? }, number)
	local heights = {}
	for i, sample in ipairs(samples) do
		heights[i] = GroundProbe.terrainAt(sample.x, sample.z)
	end
	return heights, #samples
end

local function obstacleParams(ignore: { Instance }): OverlapParams
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local list: { Instance } = { workspace.Terrain }
	for _, instance in ipairs(ignore) do
		table.insert(list, instance)
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	params.FilterDescendantsInstances = list
	return params
end

local function isMarker(part: BasePart): boolean
	for _, tag in ipairs(MARKER_TAGS) do
		if CollectionService:HasTag(part, tag) then
			return true
		end
	end
	return false
end

-- Does anything in the box block a placement? Any collidable part, or a large visible one (canopy); markers do not.
local function blocked(cframe: CFrame, size: Vector3, ignore: { Instance }): boolean
	for _, part in ipairs(workspace:GetPartBoundsInBox(cframe, size, obstacleParams(ignore))) do
		if
			Rules.blocks({
				marker = isMarker(part),
				canCollide = part.CanCollide,
				transparency = part.Transparency,
				size = { part.Size.X, part.Size.Y, part.Size.Z },
			})
		then
			return true
		end
	end
	return false
end

local function playerWithin(x: number, z: number, radius: number): boolean
	for _, player in ipairs(Players:GetPlayers()) do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if
			root
			and root:IsA("BasePart")
			and Rules.distance(root.Position.X, root.Position.Z, x, z) <= radius
		then
			return true
		end
	end
	return false
end

local function newModel(name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	return model
end

local function adopt(model: Model, placed: any)
	for _, instance in ipairs(placed.instances) do
		instance.Parent = model
	end
end

-- ===== placing =====

local attempts = 0
local function breathe()
	attempts += 1
	if attempts % YIELD_EVERY == 0 then
		task.wait() -- spread the raycasts over frames; nothing is held across this yield
	end
end

local function placeCamp(library: any, c: any, index: number): (boolean, string?)
	breathe()
	-- from here to the parenting: no yield
	local fireHeights, fireN = heightsOf(Rules.circleSamples(c.fx, c.fz, 6))
	local fireY, fireWhy = Rules.campLevel(fireHeights, fireN)
	if fireY == nil then
		return false, fireWhy
	end
	local tentHeights, tentN = heightsOf(Rules.circleSamples(c.tx, c.tz, 7))
	local tentY, tentWhy = Rules.campLevel(tentHeights, tentN)
	if tentY == nil then
		return false, tentWhy
	end
	if
		blocked(CFrame.new(c.fx, fireY + 5.5, c.fz), Vector3.new(15, 10, 15), {})
		or blocked(
			CFrame.new(c.tx, tentY + 5.5, c.tz) * CFrame.Angles(0, c.tentYaw, 0),
			Vector3.new(17, 10, 19),
			{}
		)
	then
		return false, "obstacle"
	end
	if playerWithin(c.fx, c.fz, Rules.FIRE_RADIUS + 3) or playerWithin(c.tx, c.tz, Rules.TENT_RADIUS + 3) then
		return false, "player"
	end
	local fire = library.instantiate(
		"campfire",
		Vector3.new(c.fx, fireY, c.fz),
		{ skipModules = NO_CHEST_MODULE, skipProxies = NO_CHEST_BOX }
	)
	local tent = library.instantiate(
		"tent",
		Vector3.new(c.tx, tentY, c.tz),
		{ skipModules = NO_CHEST_MODULE, skipProxies = NO_CHEST_BOX, yaw = c.tentYaw }
	)
	if fire == nil or tent == nil then
		for _, placed in ipairs({ fire, tent }) do
			for _, instance in ipairs(placed and placed.instances or {}) do
				instance:Destroy()
			end
		end
		return false, "model"
	end
	local model = newModel("WorldCamp " .. index)
	adopt(model, fire)
	adopt(model, tent)
	model.Parent = folder
	return true, nil
end

local function placeHouse(library: any, opt: any, chest: any): (boolean, string?)
	breathe()
	local instance: Model = chest.instance
	local body = instance:FindFirstChild("Body")
	if instance.Parent == nil or body == nil or not body:IsA("BasePart") then
		return false, "chest gone"
	end
	-- from here to the parenting: no yield
	local footSamples, doorSamples = Rules.houseSamples(opt)
	local footHeights, footN = heightsOf(footSamples)
	local doorHeights, doorN = heightsOf(doorSamples)
	local level, why = Rules.houseLevel(footHeights, footN, doorHeights, doorN)
	if level == nil then
		return false, why
	end
	local h = Rules.HOUSE
	local frame = CFrame.new(opt.ox, level.originY, opt.oz) * CFrame.Angles(0, opt.yaw, 0)
	local depth = h.halfZ + 2 + h.frontZ
	local box = frame * CFrame.new(0, 11, (h.frontZ - h.halfZ - 2) / 2)
	if blocked(box, Vector3.new(2 * h.halfX + 4, 22, depth), { instance }) then
		return false, "obstacle"
	end
	if playerWithin(opt.ox, opt.oz, 36) then
		return false, "player"
	end
	local placed = library.instantiate(
		"house",
		Vector3.new(opt.ox, level.originY, opt.oz),
		{ skipModules = NO_CHEST_MODULE, skipProxies = NO_CHEST_BOX, yaw = opt.yaw }
	)
	if placed == nil then
		return false, "model"
	end
	local model = newModel("WorldHouse")
	adopt(model, placed)
	-- Foundation skirt: from the plinth down to the lowest ground under it.
	local top = level.originY + 0.3
	if top - level.skirtBottom > 0.4 then
		local skirt = Instance.new("Part")
		skirt.Name = "Hideout skirt"
		skirt.Size = Vector3.new(2 * h.halfX - 0.4, top - level.skirtBottom, 2 * h.halfZ - 0.4)
		skirt.CFrame = CFrame.new(opt.ox, (top + level.skirtBottom) / 2, opt.oz)
			* CFrame.Angles(0, opt.yaw, 0)
		skirt.Anchored = true
		skirt.Material = Enum.Material.Slate
		skirt.Color = Color3.fromRGB(96, 90, 82)
		skirt.CastShadow = false
		skirt.Parent = model
	end
	model.Parent = folder
	-- The chest stands on the new floor, turned with the house; its prompt and loot are untouched.
	local target = CFrame.new(chest.x, level.floorTop + h.chestHalf, chest.z) * CFrame.Angles(0, opt.yaw, 0)
	instance:PivotTo(target * body.CFrame:Inverse() * instance:GetPivot())
	return true, nil
end

-- ===== run =====

local function run()
	local library = HideoutModelLibrary.new()
	library.start()
	local settled = waitSettled(library)
	waitPlots()
	local chestsDone = waitChests()

	local skipped: { [string]: number } = {}
	local campsPlaced, housesPlaced = 0, 0
	local world = readWorld()
	local chests, chestExclusions = readChests()
	local exclusions = table.clone(world.exclusions)
	for _, e in ipairs(chestExclusions) do
		table.insert(exclusions, e)
	end

	if settled and library.ready("campfire") and library.ready("tent") then
		local result = Rules.selectCamps(world.anchors, exclusions, function(c, index)
			return placeCamp(library, c, index)
		end)
		campsPlaced = result.placed
		Rules.merge(skipped, result.skipped)
	else
		skipped["camps: model not loaded"] = #world.anchors
	end

	if not chestsDone then
		skipped["houses: chests signal timeout"] = 1
	elseif not (settled and library.ready("house")) then
		skipped["houses: model not loaded"] = 1
	else
		local result = Rules.selectHouses(
			chests,
			world.spawns,
			exclusions,
			HideoutModels.stages.house.chest.centre,
			function(opt, chest)
				return placeHouse(library, opt, chest)
			end
		)
		housesPlaced = result.placed
		Rules.merge(skipped, result.skipped)
	end
	library.stop()
	print(
		string.format(
			"[Eldoria] WorldCamps: %d/%d camps, %d/%d houses placed (%d camp anchors, %d chests); skipped: %s",
			campsPlaced,
			Rules.MAX_CAMPS,
			housesPlaced,
			Rules.MAX_HOUSES,
			#world.anchors,
			#chests,
			Rules.describe(skipped)
		)
	)
end

task.spawn(function()
	local ok, err = pcall(run)
	if not ok then
		warn("[Eldoria] WorldCamps failed, no more scenery: " .. tostring(err))
	end
end)
