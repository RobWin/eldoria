--!strict
--[[
	Eldoria - ambient animals (deer, roe deer, rabbit) around players in sandbox and realm places. Standalone: no
	loot, no damage, no SurvivorCore mob. Models: WildlifeLibrary; behaviour: WildlifeBrain; spawn rules:
	WildlifeRules. Animals live in workspace.Wildlife (never workspace.Enemies), the server owns their physics and
	replicates "Species" and "WildlifeState" for EldoriaWildlifeAnim. Studio behaviour is UNVERIFIED.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WildlifeLibrary = require(script.Parent.WildlifeLibrary) :: any
WildlifeLibrary.start() -- idempotent; the composition root starts it first

local Rules = require(script.Parent.WildlifeRules) :: any
local placeBoot = require(ReplicatedStorage.Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId)
if not Rules.allowedRole(placeBoot.role) then
	return
end

local Brain = require(script.Parent.WildlifeBrain) :: any
local GroundProbe = require(script.Parent.GroundProbe)

local THINK_SECONDS = 0.2
local SPAWN_SECONDS = 2
local MOVE_REFRESH = 2 -- Humanoid:MoveTo gives up after 8 s

local random = Random.new()
local function roll(): number
	return random:NextNumber()
end
local probes = { surfaceAt = GroundProbe.surfaceAt, open = GroundProbe.firstSolidIsTerrain }

local folder = Instance.new("Folder")
folder.Name = "Wildlife"
folder.Parent = workspace

local animals: { any } = {}

local function playerPoints(): { any }
	local points = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			table.insert(points, { x = root.Position.X, z = root.Position.Z })
		end
	end
	return points
end

local function pointOf(animal: any): any
	local position = animal.root.Position
	return { x = position.X, z = position.Z }
end

local function spawnAnimal(species: string, spot: any, herd: any)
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
	local animal = {
		model = model,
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
			return Rules.walkable(probes, from, to)
		end,
	})
	table.insert(animals, animal)
	table.insert(herd, animal)
end

local function think(animal: any, players: { any })
	local position = pointOf(animal)
	local _, threat = Rules.nearest(position, players)
	local before = animal.brain.state
	local state, goal, speed = animal.brain:step(position, threat)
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
	animal.model:Destroy()
end

local function populate(players: { any })
	for index = #animals, 1, -1 do
		local animal = animals[index]
		local gone = animal.model.Parent ~= folder or animal.root.Parent ~= animal.model
		if gone or Rules.nearest(pointOf(animal), players) > Rules.DESPAWN then
			remove(index)
		end
	end
	local species = {}
	for _, name in Rules.SPECIES do
		if WildlifeLibrary.isBuilt(name) then
			table.insert(species, name)
		end
	end
	for _, player in players do
		local positions = {}
		for _, animal in animals do
			table.insert(positions, pointOf(animal))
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
				populate(players)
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
