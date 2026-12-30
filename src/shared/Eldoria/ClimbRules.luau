--!strict
--[[
	Where a character may walk, jump, climb and swim up. Pure rules, no Instances; EldoriaClimbGuard.client feeds them.

	  local footing = ClimbRules.newFooting()                 one per character
	  ClimbRules.mayJump(footing, feet, centre, ring)         call it before every physics step; feet = height of the feet
	  ClimbRules.stand(footing, feet)                         swimming, on a ladder, in a seat: the climb starts anew here
	  ClimbRules.fallingWater(columns, y)  is the water at height y falling (waterfall, rapid) and not calm?

	centre, ring = what a ray down finds under the middle of the body and in 8 directions around it, false = nothing:
	  { up = Normal.Y, height = height of the hit }
	Only broad walkable ground is a new start for jumps. From anything else (a narrow ledge, a contact beside the body
	that no ray finds) a jump is allowed only MAX_GAIN above the last start: otherwise a rough rock is a ladder.

	columns = { own = column, around = { column } }, each column a list of 4 stud terrain cells from the bottom up:
	  { low = height of the cell's underside, water = 0..1, solid = 0..1 }
	All values are start values, not tuned in play. Reasons: docs/GAME-DESIGN.md, "Steep ground and falling water".
]]

local ClimbRules = {}

-- Degrees. Intended ways are at most 44.3 (round tower stair, docs/CROWN-KIT.md).
ClimbRules.MAX_SLOPE = 50
ClimbRules.MAX_GAIN = 3 -- studs above the last broad ground from which a jump off poor footing still works
ClimbRules.CARRY_SPEED = 14 -- studs per second falling water moves a swimmer down

local CELL = 4
-- Calm water differs by less than one cell between neighbours; a fall drops at least one.
local WATER_DROP = 4
-- Water beside open air falls, but a pool with a rim of parts looks the same in the voxels. Such rims are low.
local AIR_DROP = 8

-- A ledge on a wall has a miss on both sides, the edge of a platform or a stair along a wall only on one.
local BROAD = 5 -- of 8 directions
local MAX_SPREAD = 2.2 -- studs between the lowest and highest hit: 50 degrees across the ring

export type Probe = { up: number, height: number }
export type Footing = { base: number? }
export type Cell = { low: number, water: number, solid: number }
export type Columns = { own: { Cell }, around: { { Cell } } }

local FLAT_ENOUGH = math.cos(math.rad(ClimbRules.MAX_SLOPE))

function ClimbRules.newFooting(): Footing
	return { base = nil }
end

function ClimbRules.stand(footing: Footing, feet: number)
	footing.base = feet
end

function ClimbRules.mayJump(
	footing: Footing,
	feet: number,
	centre: Probe | false,
	ring: { Probe | false }
): boolean
	local flat, found = 0, centre ~= false
	local low, high = math.huge, -math.huge
	for _, probe in ipairs(ring) do
		if probe then
			found = true
			if probe.up >= FLAT_ENOUGH then
				flat += 1
				low, high = math.min(low, probe.height), math.max(high, probe.height)
			end
		end
	end
	local onFlat = centre ~= false and (centre :: Probe).up >= FLAT_ENOUGH
	if onFlat and flat >= BROAD and high - low <= MAX_SPREAD then
		footing.base = (centre :: Probe).height
	elseif footing.base == nil or feet < footing.base :: number then
		footing.base = feet
	end
	if found and not onFlat and flat == 0 then
		return false -- only steep ground
	end
	return feet - (footing.base :: number) <= ClimbRules.MAX_GAIN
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
