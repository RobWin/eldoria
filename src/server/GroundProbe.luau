--!strict
-- Downward world queries shared by loot chests and realm runs. No state, no import side effects beyond
-- the raycast filters. The height of a spot is always the Terrain surface, never a marker's own Y.

local RAY_START_Y = 2000
local RAY_LENGTH = 4000

local terrainParams = RaycastParams.new()
terrainParams.FilterType = Enum.RaycastFilterType.Include
terrainParams.FilterDescendantsInstances = { workspace.Terrain }
terrainParams.IgnoreWater = false

-- Unfiltered: the first collidable thing from above (canopy, roof, another chest) must be terrain.
local coverParams = RaycastParams.new()
coverParams.RespectCanCollide = true

local GroundProbe = {}

function GroundProbe.terrainAt(x: number, z: number): number?
	local hit =
		workspace:Raycast(Vector3.new(x, RAY_START_Y, z), Vector3.new(0, -RAY_LENGTH, 0), terrainParams)
	if not hit or hit.Material == Enum.Material.Water then
		return nil
	end
	return hit.Position.Y
end

-- Map survey: the terrain surface with water included, as height and material name; nil without terrain.
function GroundProbe.surfaceAt(x: number, z: number): (number?, string?)
	local hit =
		workspace:Raycast(Vector3.new(x, RAY_START_Y, z), Vector3.new(0, -RAY_LENGTH, 0), terrainParams)
	if not hit then
		return nil, nil
	end
	return hit.Position.Y, hit.Material.Name
end

function GroundProbe.firstSolidIsTerrain(x: number, z: number): boolean
	local hit = workspace:Raycast(Vector3.new(x, RAY_START_Y, z), Vector3.new(0, -RAY_LENGTH, 0), coverParams)
	return hit ~= nil and hit.Instance == workspace.Terrain
end

-- First collidable surface at most `depth` below (x, y, z), parts and Terrain alike, for places authored by hand.
-- Water is no floor. `ignored` (characters, enemies, the marker) is never a floor either.
function GroundProbe.floorBelow(x: number, y: number, z: number, depth: number, ignored: { any }): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local hit = workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -depth, 0), params)
	return if hit then hit.Position.Y else nil
end

return GroundProbe
