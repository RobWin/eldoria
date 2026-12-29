--!strict
--[[
	Where a character may walk, jump, climb and swim up. Pure rules, no Instances; EldoriaClimbGuard.client feeds them.

	  ClimbRules.mayJump(normals)          normals = upward part (Normal.Y) of every surface found under the feet
	  ClimbRules.fallingWater(columns, y)  is the water at height y falling (waterfall, rapid) and not calm?

	columns = { own = column, around = { column } }, each column a list of 4 stud terrain cells from the bottom up:
	  { low = height of the cell's underside, water = 0..1, solid = 0..1 }
	All values are start values, not tuned in play. Reasons: docs/GAME-DESIGN.md, "Steep ground and falling water".
]]

local ClimbRules = {}

-- Degrees. Intended ways are at most 44.3 (round tower stair, docs/CROWN-KIT.md).
ClimbRules.MAX_SLOPE = 50
ClimbRules.CARRY_SPEED = 14 -- studs per second falling water moves a swimmer down

local CELL = 4
-- Calm water differs by less than one cell between neighbours; a fall drops at least one.
local WATER_DROP = 4
-- Water beside open air falls, but a pool with a rim of parts looks the same in the voxels. Such rims are low.
local AIR_DROP = 8

export type Cell = { low: number, water: number, solid: number }
export type Columns = { own: { Cell }, around: { { Cell } } }

local FLAT_ENOUGH = math.cos(math.rad(ClimbRules.MAX_SLOPE))

-- One walkable surface is enough. No surface at all is air: nothing to forbid there.
function ClimbRules.mayJump(normals: { number }): boolean
	for _, up in ipairs(normals) do
		if up >= FLAT_ENOUGH then
			return true
		end
	end
	return #normals == 0
end

local function isWater(cell: Cell): boolean
	return cell.water > 0 and cell.solid <= 0
end

-- Index and height of the surface of the water that contains height y.
local function surfaceOf(column: { Cell }, y: number): (number?, number)
	local at: number? = nil
	for index, cell in ipairs(column) do
		if y >= cell.low and y < cell.low + CELL then
			at = index
			break
		end
	end
	if at == nil or not isWater(column[at]) then
		return nil, 0
	end
	local top = at :: number
	while column[top + 1] ~= nil and isWater(column[top + 1]) do
		top += 1
	end
	return top, column[top].low + column[top].water * CELL
end

function ClimbRules.fallingWater(columns: Columns, y: number): boolean
	local top, surface = surfaceOf(columns.own, y)
	if top == nil then
		return false
	end
	for _, column in ipairs(columns.around) do
		local height, needed = if column[1] then column[1].low else surface, AIR_DROP
		for index = top :: number, 1, -1 do
			local cell = column[index]
			if cell == nil then
				continue
			elseif cell.solid > 0 then
				height = cell.low + cell.solid * CELL
				break
			elseif cell.water > 0 then
				height, needed = cell.low + cell.water * CELL, WATER_DROP
				break
			end
		end
		if surface - height >= needed then
			return true
		end
	end
	return false
end

return ClimbRules
