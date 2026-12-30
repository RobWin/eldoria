--!strict
-- Terrain water at a point, read from the voxels on the server. The Humanoid state of a client-owned character is not
-- reliable there. Used by EldoriaFallDamage and EldoriaBreath.

local WaterProbe = {}

local CELL = 4 -- studs, terrain voxel

function WaterProbe.submerged(position: Vector3): boolean
	local low = Vector3.new(position.X // CELL * CELL, position.Y // CELL * CELL, position.Z // CELL * CELL)
	local region = Region3.new(low, low + Vector3.new(CELL, CELL, CELL))
	local channels = (workspace :: any).Terrain:ReadVoxelChannels(region, CELL, { "LiquidOccupancy" })
	local filled = channels.LiquidOccupancy[1][1][1]
	return filled > 0 and position.Y <= low.Y + filled * CELL
end

return WaterProbe
