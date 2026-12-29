--!strict
-- Reads the Studio-authored markers of a realm place (CollectionService tags) and moves characters.
-- No Parts are created and no marker is changed; the only instance added is one Attachment per
-- extraction point, because a prompt must sit at the ground and not at the marker's own height.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FallDamage = require(script.Parent.FallDamage)
local GroundProbe = require(script.Parent.GroundProbe)
local RealmRules = require(script.Parent.RealmRules)
local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local NavRealmData = require(Eldoria:WaitForChild("NavRealmData"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))

local SPAWN_TAG = "SpawnZone"
local EXTRACTION_TAG = "ExtractionPoint"
local CONTAINER_TAG = "LootContainer"
local START_TAG = "RunStart"
local CAMP_TAG = "EnemyCamp" -- attribute Boss
local PATROL_TAG = "EnemyPatrol" -- attributes Route, Order
local PROMPT_HEIGHT = 3
local STREAM_TIMEOUT_SECONDS = 5
local ROOT_TIMEOUT_SECONDS = 10

export type Marker = { instance: Instance, position: Vector3 }
-- host is nil for a computed point of the run layout.
export type ExtractionPoint = { x: number, z: number, position: Vector3, host: BasePart? }

local RealmWorld = {}

local function markers(tag: string): { Marker }
	local out: { Marker } = {}
	for _, instance in ipairs(CollectionService:GetTagged(tag)) do
		if instance:IsDescendantOf(workspace) then
			if instance:IsA("BasePart") then
				table.insert(out, { instance = instance, position = instance.Position })
			elseif instance:IsA("Model") then
				table.insert(out, { instance = instance, position = instance:GetPivot().Position })
			end
		end
	end
	return out
end

-- Extents of the 2D map in a realm place. Nil elsewhere: the sandbox map is smaller than its content.
function RealmWorld.mapBounds(): any
	if PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm" then
		return nil
	end
	local data = NavRealmData.forPlace("realm", PlaceConfig.realmOf(game.PlaceId))
	return data and data.extents
end

function RealmWorld.lootContainers(): { Marker }
	return markers(CONTAINER_TAG)
end

function RealmWorld.runStarts(): { Marker }
	return markers(START_TAG)
end

function RealmWorld.enemyCamps(): { Marker }
	return markers(CAMP_TAG)
end

function RealmWorld.patrolPoints(): { Marker }
	return markers(PATROL_TAG)
end

function RealmWorld.spawnZones(): { RealmRules.Zone }
	local zones = {}
	for _, marker in ipairs(markers(SPAWN_TAG)) do
		local radius = marker.instance:GetAttribute("Radius")
		table.insert(zones, {
			x = marker.position.X,
			z = marker.position.Z,
			radius = if type(radius) == "number" then radius else 0,
		})
	end
	return zones
end

function RealmWorld.freeExtractionPoints(): { ExtractionPoint }
	local points = {}
	for _, marker in ipairs(markers(EXTRACTION_TAG)) do
		local instance = marker.instance
		if RealmRules.isFreeExtraction(instance:GetAttribute("Kind")) then
			local host = if instance:IsA("BasePart")
				then instance
				else instance:FindFirstChildWhichIsA("BasePart", true)
			if host then
				local x, z = marker.position.X, marker.position.Z
				-- Without terrain (for example a pier over water) the marker is the only height known.
				local y = GroundProbe.terrainAt(x, z) or marker.position.Y
				table.insert(points, { x = x, z = z, position = Vector3.new(x, y, z), host = host })
			end
		end
	end
	return points
end

-- The extraction points of a run layout (RealmPlan): their height is already the ground.
function RealmWorld.planExtractionPoints(list: { any }): { ExtractionPoint }
	local points = {}
	for _, point in ipairs(list) do
		local position = Vector3.new(point.x, point.y, point.z)
		table.insert(points, { x = point.x, z = point.z, position = position, host = point.instance })
	end
	return points
end

-- Prompt holder at the ground of an extraction point. The caller destroys it.
function RealmWorld.promptHolder(point: ExtractionPoint): Attachment
	local holder = Instance.new("Attachment")
	holder.Name = "ExtractionPrompt"
	holder.Parent = point.host or workspace.Terrain
	holder.WorldPosition = point.position + Vector3.new(0, PROMPT_HEIGHT, 0)
	return holder
end

function RealmWorld.pickSpawn(zones: { RealmRules.Zone }): RealmRules.Point?
	return RealmRules.pickSpawn(zones, math.random, GroundProbe)
end

local function rootOf(character: any): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Terrain surface at the character's current X and Z, seen from high above; nil without terrain.
function RealmWorld.groundBelow(character: any): RealmRules.Point?
	local root = rootOf(character)
	if root == nil then
		return nil
	end
	local x, z = root.Position.X, root.Position.Z
	local y = GroundProbe.terrainAt(x, z)
	return if y ~= nil then { x = x, y = y, z = z } else nil
end

-- Anchors the root while the target area streams in, so the character cannot fall out of the world.
function RealmWorld.hold(character: any): boolean
	character:WaitForChild("HumanoidRootPart", ROOT_TIMEOUT_SECONDS)
	local root = rootOf(character)
	if root == nil then
		return false
	end
	root.Anchored = true
	task.wait() -- the engine's own spawn placement comes first
	return true
end

function RealmWorld.release(character: any)
	local root = rootOf(character)
	if root then
		root.Anchored = false
	end
end

function RealmWorld.stream(player: Player, point: RealmRules.Point)
	player:RequestStreamAroundAsync(Vector3.new(point.x, point.y, point.z), STREAM_TIMEOUT_SECONDS)
end

function RealmWorld.place(character: any, point: RealmRules.Point)
	local root = rootOf(character)
	if root == nil then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local standing = if humanoid then humanoid.HipHeight + root.Size.Y / 2 else 0
	FallDamage.moved(character)
	character:PivotTo(CFrame.new(point.x, point.y + math.max(standing, 3) + 1, point.z))
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = false
end

return RealmWorld
