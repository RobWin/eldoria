--!strict
--[[
	Eldoria - terrain region under a built house or tent (pure: numbers only, no Roblox Instances).
	Decoration grass (Enum.Material.Grass) grows through floors; the servers swap that material for LeafyGrass (no
	decoration) inside this region. Runtime only: nothing is restored, custom terrain slots are ignored.

	  HouseGrassRegion.region(cx, cz, yaw, halfX, halfZ, yBottom, yTop) -> { minX, minY, minZ, maxX, maxY, maxZ }
	      Axis-aligned box around the footprint turned by yaw (about Y); X/Z rounded outward to the 4-stud voxel grid.
	  HouseGrassRegion.house(cx, cz, yaw, originY, skirtBottom?, floorTop?) -> region (50.2 x 42.2 plinth)
	  HouseGrassRegion.tent(cx, cz, yaw, groundY) -> region (17 x 19 footprint)
	  HouseGrassRegion.hub(cx, cz, yaw, originY) -> region (house footprint, about origin -8 .. +8)
]]

local HouseGrassRegion = {}

HouseGrassRegion.GRID = 4
HouseGrassRegion.HOUSE_HALF_X = 25.1
HouseGrassRegion.HOUSE_HALF_Z = 21.1
HouseGrassRegion.TENT_HALF_X = 8.5
HouseGrassRegion.TENT_HALF_Z = 9.5
HouseGrassRegion.FLOOR_RISE = 1.4
HouseGrassRegion.MARGIN_Y = 4

function HouseGrassRegion.region(
	cx: number,
	cz: number,
	yaw: number,
	halfX: number,
	halfZ: number,
	yBottom: number,
	yTop: number
)
	local c, s = math.abs(math.cos(yaw)), math.abs(math.sin(yaw))
	local ex = c * halfX + s * halfZ
	local ez = s * halfX + c * halfZ
	local grid = HouseGrassRegion.GRID
	return {
		minX = math.floor((cx - ex) / grid) * grid,
		maxX = math.ceil((cx + ex) / grid) * grid,
		minZ = math.floor((cz - ez) / grid) * grid,
		maxZ = math.ceil((cz + ez) / grid) * grid,
		minY = math.floor(math.min(yBottom, yTop) / grid) * grid,
		maxY = math.ceil(math.max(yBottom, yTop) / grid) * grid,
	}
end

function HouseGrassRegion.house(
	cx: number,
	cz: number,
	yaw: number,
	originY: number,
	skirtBottom: number?,
	floorTop: number?
)
	local m = HouseGrassRegion.MARGIN_Y
	local bottom = (if skirtBottom ~= nil then math.min(skirtBottom, originY) else originY) - m
	local top = (if floorTop ~= nil then floorTop else originY + HouseGrassRegion.FLOOR_RISE) + m
	return HouseGrassRegion.region(
		cx,
		cz,
		yaw,
		HouseGrassRegion.HOUSE_HALF_X,
		HouseGrassRegion.HOUSE_HALF_Z,
		bottom,
		top
	)
end

function HouseGrassRegion.tent(cx: number, cz: number, yaw: number, groundY: number)
	local m = HouseGrassRegion.MARGIN_Y
	return HouseGrassRegion.region(
		cx,
		cz,
		yaw,
		HouseGrassRegion.TENT_HALF_X,
		HouseGrassRegion.TENT_HALF_Z,
		groundY - m,
		groundY + m
	)
end

function HouseGrassRegion.hub(cx: number, cz: number, yaw: number, originY: number)
	return HouseGrassRegion.region(
		cx,
		cz,
		yaw,
		HouseGrassRegion.HOUSE_HALF_X,
		HouseGrassRegion.HOUSE_HALF_Z,
		originY - 8,
		originY + 8
	)
end

return HouseGrassRegion
