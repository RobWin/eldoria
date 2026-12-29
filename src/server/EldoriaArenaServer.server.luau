--!strict
--[[
	Combat test corner, server side (docs/COMBAT-ARENA.md): a walled platform beside the map of a realm place, built at
	runtime and never saved. The guard below stays ahead of every side effect: without Studio, without
	ServerStorage.EldoriaArena == true or outside a realm place there is no remote and no part.
	The client sends only a kind and an id, both checked against ArenaRules; the existing bridges do the work:
	  race    -> ServerStorage.EldoriaSetRace, only while EldoriaLoadState is "Ready"
	  enemy   -> ServerStorage.EldoriaTestSpawnEnemy (the Studio spawner of EldoriaServer)
	  travel  -> RealmWorld hold, stream, place (the steps of RealmEntry)
	Runtime UNVERIFIED in Studio.
]]

local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ArenaRules = require(Eldoria:WaitForChild("ArenaRules"))
if ServerStorage:GetAttribute(ArenaRules.ATTRIBUTE) ~= true then
	return
end
local RealmWorld = require(script.Parent.RealmWorld)
local bounds = RealmWorld.mapBounds()
if
	not ArenaRules.isActive(RunService:IsStudio(), ServerStorage:GetAttribute(ArenaRules.ATTRIBUTE), bounds)
then
	return
end
local GroundProbe = require(script.Parent.GroundProbe)
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))

local WALL_THICKNESS = 4
local FLOOR_THICKNESS = 4

local function findSite(): ArenaRules.Site?
	local spots = {}
	for _, list in
		{
			RealmWorld.enemyCamps(),
			RealmWorld.patrolPoints(),
			RealmWorld.lootContainers(),
			RealmWorld.runStarts(),
		}
	do
		for _, marker in list do
			table.insert(spots, { x = marker.position.X, z = marker.position.Z })
		end
	end
	for _, zone in RealmWorld.spawnZones() do
		table.insert(spots, { x = zone.x, z = zone.z })
	end
	local centre = ArenaRules.pickCentre(bounds, spots)
	if centre == nil then
		return nil
	end
	local heights = {}
	local half = ArenaRules.HALF_SIZE
	for dx = -half, half, half / 2 do
		for dz = -half, half, half / 2 do
			local height = GroundProbe.surfaceAt(centre.x + dx, centre.z + dz)
			if height ~= nil then
				table.insert(heights, height)
			end
		end
	end
	return { x = centre.x, y = ArenaRules.floorY(heights), z = centre.z }
end

local function build(site: ArenaRules.Site)
	local model = Instance.new("Model")
	model.Name = "EldoriaArena"
	model.Archivable = false
	-- Always present on the client, so nobody falls through a floor that has not streamed in.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local function part(name: string, size: Vector3, position: Vector3, color: Color3)
		local block = Instance.new("Part")
		block.Name = name
		block.Anchored = true
		block.Size = size
		block.Position = position
		block.Color = color
		block.Material = Enum.Material.Slate
		block.TopSurface = Enum.SurfaceType.Smooth
		block.BottomSurface = Enum.SurfaceType.Smooth
		block.Parent = model
	end
	local side = ArenaRules.HALF_SIZE * 2
	local long = side + 2 * WALL_THICKNESS -- closes the corners
	local out = ArenaRules.HALF_SIZE + WALL_THICKNESS / 2
	local wallY = site.y + ArenaRules.WALL_HEIGHT / 2
	local stone, wall = Color3.fromRGB(150, 146, 136), Color3.fromRGB(104, 100, 94)
	part(
		"Floor",
		Vector3.new(long, FLOOR_THICKNESS, long),
		Vector3.new(site.x, site.y - FLOOR_THICKNESS / 2, site.z),
		stone
	)
	local alongX = Vector3.new(long, ArenaRules.WALL_HEIGHT, WALL_THICKNESS)
	local alongZ = Vector3.new(WALL_THICKNESS, ArenaRules.WALL_HEIGHT, side)
	part("WallNorth", alongX, Vector3.new(site.x, wallY, site.z - out), wall)
	part("WallSouth", alongX, Vector3.new(site.x, wallY, site.z + out), wall)
	part("WallWest", alongZ, Vector3.new(site.x - out, wallY, site.z), wall)
	part("WallEast", alongZ, Vector3.new(site.x + out, wallY, site.z), wall)
	model.Parent = workspace
end

local found = findSite()
if found == nil then
	warn("[EldoriaArena] no free place beside the map: no test corner")
	return
end
local site: ArenaRules.Site = found
build(site)

local lastRequest: { [Player]: number } = {}
local moving: { [Player]: boolean } = {}
local returnPoints: { [Player]: any } = {} -- where the player stood before the last way in

local function tell(player: Player, text: string, color: string)
	local remotes = Eldoria:FindFirstChild("Remotes")
	local notify = remotes and remotes:FindFirstChild("Notify")
	if notify and notify:IsA("RemoteEvent") then
		notify:FireClient(player, text, color)
	end
end

local function setRace(player: Player, raceId: string)
	if not LoadReadiness.isReady(player:GetAttribute(LoadReadiness.ATTRIBUTE)) then
		tell(player, "Testecke: Profil lädt noch, gleich nochmal versuchen", "yellow")
		return
	end
	local bridge = ServerStorage:FindFirstChild("EldoriaSetRace")
	if not (bridge and bridge:IsA("BindableEvent")) then
		tell(player, "Testecke: Volk-System nicht bereit", "red")
		return
	end
	-- The same flag a saved race sets: the race selection screen then never opens (LoadReadiness.raceSelector).
	player:SetAttribute("HasSavedRace", true)
	bridge:Fire(player, raceId)
end

local function enemyAction(player: Player, action: string)
	local spawner = ServerStorage:FindFirstChild("EldoriaTestSpawnEnemy")
	if not (spawner and spawner:IsA("BindableFunction")) then
		tell(player, "Testecke: Gegner-Spawner nicht bereit", "red")
		return
	end
	local ok, err = pcall(function()
		spawner:Invoke(player, action)
	end)
	if not ok then
		warn("[EldoriaArena] spawn failed: " .. tostring(err))
	end
end

local function travel(player: Player, action: string)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and humanoid and root and root:IsA("BasePart")) or humanoid.Health <= 0 then
		return
	end
	if root.Anchored or humanoid.SeatPart ~= nil then
		-- Somebody else holds the character (realm entry, hub, seat); its owner releases it.
		tell(player, "Testecke: gerade nicht möglich, gleich nochmal versuchen", "yellow")
		return
	end
	local at = root.Position
	local inArena = ArenaRules.inside(site, at.X, at.Y, at.Z)
	local entering = action == "enter"
	if entering == inArena then
		tell(
			player,
			if entering then "Du bist schon in der Testecke" else "Du bist nicht in der Testecke",
			"yellow"
		)
		return
	end
	local point: any = site
	if not entering then
		point = returnPoints[player] or RealmWorld.pickSpawn(RealmWorld.spawnZones())
		if point == nil then
			tell(player, "Testecke: kein Rückweg gefunden", "red")
			return
		end
	end
	local feet = at.Y - humanoid.HipHeight - root.Size.Y / 2

	moving[player] = true
	local ok, err = pcall(function()
		assert(RealmWorld.hold(character), "no root part")
		RealmWorld.stream(player, point)
	end)
	moving[player] = nil
	local current = player.Parent == Players and player.Character == character and humanoid.Health > 0
	if not ok or not current then
		RealmWorld.release(character)
		if not ok then
			warn("[EldoriaArena] teleport failed: " .. tostring(err))
			tell(player, "Testecke: Teleport fehlgeschlagen", "red")
		end
		return
	end
	if entering then
		returnPoints[player] = { x = at.X, y = feet, z = at.Z }
	end
	RealmWorld.place(character, point) -- also releases the root and tells FallDamage
end

local remote = Instance.new("RemoteEvent")
remote.Name = ArenaRules.REMOTE
remote.OnServerEvent:Connect(function(player: Player, kind: any, id: any)
	local handler = if kind == "race" and ArenaRules.isRace(id)
		then setRace
		elseif kind == "enemy" and ArenaRules.isEnemyAction(id) then enemyAction
		elseif kind == "travel" and ArenaRules.isTravel(id) then travel
		else nil
	local now = os.clock()
	if handler == nil or moving[player] or not ArenaRules.allowed(lastRequest[player], now) then
		return
	end
	lastRequest[player] = now
	handler(player, id)
end)
Players.PlayerRemoving:Connect(function(player)
	lastRequest[player] = nil
	returnPoints[player] = nil
end)
remote.Parent = ReplicatedStorage
print(string.format("[EldoriaArena] test corner at (%.0f, %.0f, %.0f)", site.x, site.y, site.z))
