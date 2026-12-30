--!strict
--[[
	Eldoria - peaceful animals. Ambient deer, roe deer and rabbits around players (sandbox, realm), one tame animal of
	every species around the spawn (hub, sandbox) and tame farm animals in the villages (realm). Standalone: no loot, no
	damage, no SurvivorCore mob. Models: WildlifeLibrary; behaviour: WildlifeBrain; ambient spawn rules: WildlifeRules;
	places of the tame animals: WildlifeTame. Tame farm animals run a few strides when a player sprints past (speed measured
	from the character's velocity; presentation only, nothing is gained by faking it). Animals live in workspace.Wildlife (never workspace.Enemies), the server owns their physics and
	replicates "Species" and "WildlifeState" for EldoriaWildlifeAnim. Studio behaviour is UNVERIFIED.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WildlifeLibrary = require(script.Parent.WildlifeLibrary) :: any
WildlifeLibrary.start() -- idempotent; the composition root starts it first

local Rules = require(script.Parent.WildlifeRules) :: any
local PlaceConfig = require(ReplicatedStorage.Eldoria.PlaceConfig)
local MovementClips = require(ReplicatedStorage.Eldoria.MovementClips) :: any
local RaceData = require(ReplicatedStorage.Eldoria.RaceData) :: any
local placeBoot = PlaceConfig.boot(game.PlaceId, game.GameId)
local modes = Rules.modes(placeBoot.role)
if not modes then
	return
end

local Brain = require(script.Parent.WildlifeBrain) :: any
local Tame = require(script.Parent.WildlifeTame) :: any
local FloorProbe = require(script.Parent.FloorProbe)
local GroundProbe = require(script.Parent.GroundProbe)

local THINK_SECONDS = 0.2
local SPAWN_SECONDS = 2
local MOVE_REFRESH = 2 -- Humanoid:MoveTo gives up after 8 s
local SPOT_ROUNDS = 30 -- spawn rounds a place for a tame animal or group is searched
local MAX_LOSSES = 5 -- a tame animal that vanishes this often (fell out of the world) stays away

local random = Random.new()
local function roll(): number
	return random:NextNumber()
end
local probes = { surfaceAt = GroundProbe.surfaceAt, open = GroundProbe.firstSolidIsTerrain }

local folder = Instance.new("Folder")
folder.Name = "Wildlife"
folder.Parent = workspace

local animals: { any } = {}
local groups: { any } = {} -- farm groups (WildlifeTame)
local showcase: { any } = {} -- slots { species, index, spot, animal, tries, losses }
if modes.farm then
	local NavRealmData = require(ReplicatedStorage.Eldoria.NavRealmData)
	groups = Tame.farmGroups(NavRealmData.forPlace(placeBoot.role, PlaceConfig.realmOf(game.PlaceId)))
end
if modes.showcase then
	for index, species in Tame.SHOWCASE do
		table.insert(showcase, { species = species, index = index, tries = 0, losses = 0 })
	end
end

local floor = FloorProbe.new(function(): { Instance }
	local ignored: { Instance } = { folder }
	local enemies = workspace:FindFirstChild("Enemies")
	if enemies then
		table.insert(ignored, enemies)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignored, player.Character)
		end
	end
	return ignored
end)

local function playerPoints(): { any }
	local points = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			local race = RaceData.Get(character:GetAttribute("RaceId") or "")
			local base = MovementClips.baseSpeed(race and race.WalkSpeedMult)
			local velocity = root.AssemblyLinearVelocity
			table.insert(points, {
				x = root.Position.X,
				z = root.Position.Z,
				fast = Rules.sprinting(velocity.X, velocity.Z, base, MovementClips.SPRINT_ENTER),
			})
		end
	end
	return points
end

local function pointOf(animal: any): any
	local position = animal.root.Position
	return { x = position.X, z = position.Z }
end

-- Standing room of a farm animal: clear of the other animals of its kind of place.
local function farmFree(animal: any, to: any): boolean
	local others = {}
	for _, other in animals do
		if other ~= animal and other.slot then
			table.insert(others, pointOf(other))
		end
	end
	return Tame.free(to, others, Tame.spacing(animal.species))
end

-- `slot` makes the animal tame: { species, spot, group? }, a group only for farm animals.
local function spawnAnimal(species: string, spot: any, herd: any, slot: any?)
	local model = WildlifeLibrary.spawnModel(species)
	if not model then
		return
	end
	local root = model.PrimaryPart
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	model.Name = species
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:SetAttribute("Species", species)
	model:SetAttribute("WildlifeState", "idle")
	-- cannot be damaged: every loss is restored, and the Dead state is off
	humanoid.HealthChanged:Connect(function(health)
		if health < humanoid.MaxHealth then
			humanoid.Health = humanoid.MaxHealth
		end
	end)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	local height = root.Size.Y / 2 + humanoid.HipHeight
	model:PivotTo(CFrame.new(spot.x, spot.y + height, spot.z) * CFrame.Angles(0, roll() * 2 * math.pi, 0))
	model.Parent = folder
	pcall(root.SetNetworkOwner, root, nil)
	local animal: any = {
		model = model,
		species = species,
		slot = slot,
		root = root,
		humanoid = humanoid,
		herd = herd,
		goal = nil,
		movedAt = 0,
	}
	animal.brain = Brain.new(species, { x = spot.x, z = spot.z }, {
		now = os.clock,
		random = roll,
		valid = function(from: any, to: any): boolean
			if not slot then
				return Rules.walkable(probes, from, to)
			elseif slot.group then
				return farmFree(animal, to) and Tame.groundWalkable(Rules.standable, probes, from, to)
			end
			local at = { x = from.x, y = root.Position.Y - height, z = from.z }
			return Tame.floorWalkable(floor, at, to, Tame.headroom(species))
		end,
	}, if slot then (if slot.group then Tame.FARM_WANDER else Tame.SHOWCASE_WANDER) else nil)
	table.insert(animals, animal)
	table.insert(herd, animal)
	if slot then
		slot.animal = animal
	end
end

local function think(animal: any, players: { any })
	local position = pointOf(animal)
	local threat = nil
	if not animal.slot then
		threat = select(2, Rules.nearest(position, players))
	end
	local before = animal.brain.state
	local state, goal, speed = animal.brain:step(position, threat, players)
	if state == "flee" and before ~= "flee" and threat then
		for _, other in animal.herd do
			other.brain:alarm(threat)
		end
	end
	if animal.model:GetAttribute("WildlifeState") ~= state then
		animal.model:SetAttribute("WildlifeState", state)
	end
	animal.humanoid.WalkSpeed = speed
	local now = os.clock()
	if goal then
		if goal ~= animal.goal or now - animal.movedAt >= MOVE_REFRESH then
			animal.movedAt = now
			animal.humanoid:MoveTo(Vector3.new(goal.x, animal.root.Position.Y, goal.z))
		end
	elseif animal.goal then
		animal.humanoid:MoveTo(animal.root.Position)
	end
	animal.goal = goal
end

local function remove(index: number)
	local animal = table.remove(animals, index)
	local herdIndex = table.find(animal.herd, animal)
	if herdIndex then
		table.remove(animal.herd, herdIndex)
	end
	if animal.slot then
		animal.slot.animal = nil
	end
	animal.model:Destroy()
end

-- Spawns the tame animal of a slot when it has a place, a built model and no living animal.
local function fill(slot: any)
	if
		slot.spot
		and not slot.animal
		and slot.losses < MAX_LOSSES
		and WildlifeLibrary.isBuilt(slot.species)
	then
		spawnAnimal(slot.species, slot.spot, {}, slot)
	end
end

local function updateShowcase()
	local spawnPart: BasePart? = nil
	for _, slot in showcase do
		if not slot.spot and slot.tries < SPOT_ROUNDS and WildlifeLibrary.isBuilt(slot.species) then
			spawnPart = spawnPart or workspace:FindFirstChildWhichIsA("SpawnLocation", true)
			slot.tries += 1
			if spawnPart then
				local taken = {}
				for _, other in showcase do
					if other.spot then
						table.insert(taken, other.spot)
					end
				end
				local position = spawnPart.Position
				local spawnFloor = { x = position.X, y = position.Y + spawnPart.Size.Y / 2, z = position.Z }
				slot.spot = Tame.showcaseSpot(slot.index, spawnFloor, taken, floor)
			end
			if not slot.spot and slot.tries == SPOT_ROUNDS then
				warn(`[Eldoria] wildlife showcase: no place for {slot.species} around the spawn`)
			end
		end
		fill(slot)
	end
end

local function updateFarms(players: { any })
	for _, group in groups do
		if not group.spots and group.tries < SPOT_ROUNDS and Tame.wanted(group, players) then
			group.tries += 1
			group.spots = Tame.groupSpots(group, groups, Rules.standable, probes, roll)
			if group.spots then
				group.slots = {}
				for index, spot in group.spots do
					table.insert(
						group.slots,
						{ species = group.members[index], spot = spot, group = group, losses = 0 }
					)
				end
			end
		end
	end
	Tame.updateActive(groups, players)
	for index = #animals, 1, -1 do
		local slot = animals[index].slot
		if slot and slot.group and not slot.group.active then
			remove(index)
		end
	end
	for _, group in groups do
		if group.active then
			for _, slot in group.slots do
				fill(slot)
			end
		end
	end
end

local function removeGone(players: { any })
	for index = #animals, 1, -1 do
		local animal = animals[index]
		local gone = animal.model.Parent ~= folder or animal.root.Parent ~= animal.model
		if gone and animal.slot then
			animal.slot.losses += 1
		end
		-- tame animals only leave with their group
		if gone or (not animal.slot and Rules.nearest(pointOf(animal), players) > Rules.DESPAWN) then
			remove(index)
		end
	end
end

local function spawnAmbient(players: { any })
	local species = {}
	for _, name in Rules.SPECIES do
		if WildlifeLibrary.isBuilt(name) then
			table.insert(species, name)
		end
	end
	for _, player in players do
		local positions = {}
		for _, animal in animals do
			if not animal.slot then
				table.insert(positions, pointOf(animal))
			end
		end
		local plan = Rules.plan(player, players, positions, species, roll, probes)
		if plan then
			local herd = {}
			for _, spot in plan.spots do
				spawnAnimal(plan.species, spot, herd)
			end
		end
	end
end

local running = true
script.Destroying:Connect(function()
	running = false
	table.clear(animals)
	folder:Destroy()
end)

task.spawn(function()
	local untilSpawn = 0
	while running do
		local ok, err = pcall(function()
			local players = playerPoints()
			untilSpawn -= THINK_SECONDS
			if untilSpawn <= 0 then
				untilSpawn = SPAWN_SECONDS
				removeGone(players)
				if modes.ambient then
					spawnAmbient(players)
				end
				updateShowcase()
				updateFarms(players)
			end
			for _, animal in animals do
				if animal.model.Parent == folder then
					think(animal, players)
				end
			end
		end)
		if not ok then
			warn("[Eldoria] wildlife: " .. tostring(err))
			task.wait(5)
		end
		task.wait(THINK_SECONDS)
	end
end)
