--!strict
--[[
	Where a character may walk, jump, climb and swim up. Pure rules, no Instances; EldoriaClimbGuard.client feeds them.

	  local footing = ClimbRules.newFooting()                 one per character
	  ClimbRules.mayJump(footing, sample)                     call it before every physics step
	  ClimbRules.riseLimit(takeoff, time, gravity, dt)        highest upward speed `time` seconds after a jump, nil = any
	  ClimbRules.stand(footing, feet)                         swimming, on a ladder, in a seat: the climb starts anew here
	  ClimbRules.fallingWater(columns, y)  is the water at height y falling (waterfall, rapid) and not calm?

	sample = { dt = seconds, standing = the Humanoid stands or walks, feet = height of the feet, centre, ring }
	centre, ring = what a ray down finds under the middle of the body and in 8 directions around it, false = nothing:
	  { up = Normal.Y, height = height of the hit }
	Only broad ground on which the character has stood for a moment is a new start for jumps. From anything else a jump
	is allowed only a little above the last start: MAX_GAIN from a narrow flat spot, WALL_GAIN from a contact beside the
	body that no ray finds. Otherwise a rough rock is a ladder.

	columns = { own = column, around = { column } }, each column a list of 4 stud terrain cells from the bottom up:
	  { low = height of the cell's underside, water = 0..1, solid = 0..1 }
	All values are start values, not tuned in play. Reasons: docs/GAME-DESIGN.md, "Steep ground and falling water".
]]

local ClimbRules = {}

-- Degrees. Intended ways are at most 44.3 (round tower stair, docs/CROWN-KIT.md).
ClimbRules.MAX_SLOPE = 50
ClimbRules.MAX_GAIN = 3 -- studs above the last broad ground from which a jump off poor footing still works
ClimbRules.WALL_GAIN = 1
ClimbRules.START_SLOPE = 45 -- degrees; steeper ground still carries a character, but is no new start
ClimbRules.STAND_SECONDS = 0.1 -- on the ground before it is a new start; longer, and quick taps get lost on stairs
-- The engine keeps a character in the Jumping state, rising at full speed, as long as it touches something: up to 28
-- studs along a wall (Studio, 2026-12-30). On flat ground that state is shorter than this.
ClimbRules.TAKEOFF_SECONDS = 0.05
ClimbRules.CARRY_SPEED = 14 -- studs per second falling water moves a swimmer down

local CELL = 4
-- Calm water differs by less than one cell between neighbours; a fall drops at least one.
local WATER_DROP = 4
-- Water beside open air falls, but a pool with a rim of parts looks the same in the voxels. Such rims are low.
local AIR_DROP = 8

-- A ledge on a wall has a miss on both sides, the edge of a platform or a stair along a wall only on one.
local BROAD = 5 -- of 8 directions
local MAX_SPREAD = 2 -- studs between the lowest and highest hit: 45 degrees across the ring, or two stairs
local PUSH_SLACK = 0.01 -- seconds
local ON_GROUND = 1.2 -- studs between feet and ground that still count as standing on it

export type Probe = { up: number, height: number }
export type Footing = { base: number?, stood: number }
export type Sample = {
	dt: number,
	standing: boolean,
	feet: number,
	centre: Probe | false,
	ring: { Probe | false },
}
export type Cell = { low: number, water: number, solid: number }
export type Columns = { own: { Cell }, around: { { Cell } } }

local FLAT_ENOUGH = math.cos(math.rad(ClimbRules.MAX_SLOPE))
local START_ENOUGH = math.cos(math.rad(ClimbRules.START_SLOPE))

function ClimbRules.newFooting(): Footing
	return { base = nil, stood = 0 }
end

function ClimbRules.stand(footing: Footing, feet: number)
	footing.base = feet
	footing.stood = 0
end

function ClimbRules.mayJump(footing: Footing, sample: Sample): boolean
	local feet, centre = sample.feet, sample.centre
	local flat, broad, found = 0, 0, centre ~= false
	local low, high = math.huge, -math.huge
	for _, probe in ipairs(sample.ring) do
		if probe then
			found = true
			if probe.up >= FLAT_ENOUGH then
				flat += 1
			end
			if probe.up >= START_ENOUGH then
				broad += 1
				low, high = math.min(low, probe.height), math.max(high, probe.height)
			end
		end
	end
	local onFlat = centre ~= false and (centre :: Probe).up >= FLAT_ENOUGH
	local ground = if centre and centre.up >= START_ENOUGH then centre.height else nil
	-- A stair is not broad in every step, so only leaving the ground starts the time anew.
	if ground ~= nil and sample.standing and feet - ground <= ON_GROUND then
		footing.stood += sample.dt
	else
		footing.stood = 0
	end
	if footing.stood >= ClimbRules.STAND_SECONDS and broad >= BROAD and high - low <= MAX_SPREAD then
		footing.base = ground
	elseif footing.base == nil or feet < footing.base :: number then
		footing.base = feet
	end
	if found and not onFlat and flat == 0 then
		return false -- only steep ground
	end
	return feet - (footing.base :: number) <= (if onFlat then ClimbRules.MAX_GAIN else ClimbRules.WALL_GAIN)
end

-- takeoff = the highest upward speed seen so far in this jump: afterwards it rises like a thrown stone. In the open the
-- engine also pushes for one more frame (dt), so without that slack every normal jump would be lower (Studio: 6.5
-- instead of 7.3 studs).
function ClimbRules.riseLimit(takeoff: number, time: number, gravity: number, dt: number): number?
	return if time <= ClimbRules.TAKEOFF_SECONDS
		then nil
		else math.max(0, takeoff - gravity * (time - dt - PUSH_SLACK))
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
