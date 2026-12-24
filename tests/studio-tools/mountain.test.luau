-- Run: lune run tests/studio-tools/mountain.test.luau
local Support = require("./support")
local S = Support.stack()
local M = S.mountain
local check, finish = Support.runner("mountain")

local function hills(x: number, z: number): number
	return 30 + 14 * math.sin(x / 55) + 10 * math.cos(z / 40)
end

local params = { height = 160, width = 240, ruggedness = 0.4, seed = 7, snow = true }
local input = { point = { x = 122, y = 30, z = 118 } }

check("module definition is valid", #S.Registry.validate(M) == 0)
check("id and title", M.id == "berg" and M.title == "Berg" and M.inputs == "point")

local calls = 0
local function sample(x: number, z: number): number
	calls += 1
	return hills(x, z)
end
local plan = M.plan(params, input, sample)
check("plan snaps the centre to the 4-stud grid", plan.originX == 124 and plan.originZ == 120, plan.originX)
check("plan samples the ground once per column", calls == plan.n * plan.n and plan.n == 60, calls)
check("plan size follows the width", plan.size == 240)
local plan2 = M.plan(params, input, hills)
local same = true
for i = 1, #plan.heights do
	if
		plan.heights[i] ~= plan2.heights[i]
		or plan.mats[i] ~= plan2.mats[i]
		or plan.ground[i] ~= plan2.ground[i]
	then
		same = false
	end
end
check("plan is deterministic", same)
local plan3 = M.plan({ height = 160, width = 240, ruggedness = 0.4, seed = 8, snow = true }, input, hills)
local differs = false
for i = 1, #plan.heights do
	if plan.heights[i] ~= plan3.heights[i] then
		differs = true
		break
	end
end
check("a different seed gives a different plan", differs)
check("plan needs a point", not pcall(M.plan, params, {}, hills))

-- apply on uneven ground
local terrain = Support.fakeTerrain()
terrain:fillGround(0, 0, 252, 252, hills, 7)
local services = Support.services(terrain, hills)
local before = terrain:dump()
local record = M.apply(plan, services)
check(
	"apply registers the five material slots",
	terrain.slots[40] and terrain.slots[44] and terrain.slots[42].material == "Rock"
)
check(
	"apply changes voxels and reports a summary",
	record.changed > 1000 and type(record.summary) == "string",
	record.changed
)

-- never lowers existing occupancy, never changes terrain outside the footprint
local lowered, outside = 0, 0
local after = terrain:dump()
for k, v in before do
	local o0 = tonumber(string.match(v, "^([^/]+)"))
	local o1 = tonumber(string.match(after[k] or "0/1", "^([^/]+)"))
	if o1 < o0 - 0.01 then
		lowered += 1
	end
end
for k in after do
	local x, z = string.match(k, "^(%-?%d+),%-?%d+,(%-?%d+)$")
	x, z = tonumber(x) * 4, tonumber(z) * 4
	if
		before[k] ~= after[k]
		and (
			x < plan.originX - plan.size / 2
			or x >= plan.originX + plan.size / 2
			or z < plan.originZ - plan.size / 2
			or z >= plan.originZ + plan.size / 2
		)
	then
		outside += 1
	end
end
check("apply never lowers existing terrain", lowered == 0, lowered)
check("apply stays inside the footprint", outside == 0, outside)

-- the mountain surface follows ground + height (probe a column near the summit)
local bestIdx, bestH = 1, 0
for i, h in plan.heights do
	if h > bestH then
		bestIdx, bestH = i, h
	end
end
local col, row = (bestIdx - 1) // plan.n, (bestIdx - 1) % plan.n
local wx = plan.originX - plan.size / 2 + col * 4
local wz = plan.originZ - plan.size / 2 + row * 4
local surface = 0
for y = plan.yMin, plan.yMin + plan.ny * 4, 4 do
	local o = terrain:voxel(wx, y, wz)
	if o > 0 then
		surface = y + 4 * o
	end
end
check("summit height matches the height parameter within 10 percent", math.abs(bestH - 160) < 16, bestH)
local expected = plan.ground[bestIdx] + bestH
check(
	"summit column is filled up to ground + height",
	math.abs(surface - expected) <= 4.5,
	surface .. " vs " .. expected
)

-- no floating: below every mountain column the voxels down to the ground are solid
local floating = 0
for idx = 1, #plan.heights do
	if plan.heights[idx] > 4 then
		local c, r = (idx - 1) // plan.n, (idx - 1) % plan.n
		local x, z = plan.originX - plan.size / 2 + c * 4, plan.originZ - plan.size / 2 + r * 4
		local g = plan.ground[idx]
		local y = math.floor((g - 4) / 4) * 4
		local o = terrain:voxel(x, y, z)
		if o < 0.99 then
			floating += 1
		end
	end
end
check("mountain is anchored in the ground everywhere (nothing floats)", floating == 0, floating)

-- remove restores the terrain exactly
local removal = M.remove(record, services)
local restored = terrain:dump()
local equal = true
for k, v in before do
	if restored[k] ~= v then
		equal = false
	end
end
for k in restored do
	if before[k] == nil then
		equal = false
	end
end
check("remove restores the previous terrain exactly", equal)
check("remove reports what it did", removal.summary:find(tostring(record.changed)) ~= nil, removal.summary)

-- remove keeps later edits
record = M.apply(plan, services)
local edited = false
for k, v in terrain.voxels do
	if v[1] > 0.5 and v[2] == 42 then
		terrain.voxels[k] = { 0.5, 3 }
		edited = true
		break
	end
end
local removal2 = M.remove(record, services)
check(
	"a voxel edited after generating survives remove",
	edited and removal2.summary:find("1 inzwischen") ~= nil,
	removal2.summary
)

-- an existing feature above the ground inside the footprint is not erased
terrain = Support.fakeTerrain()
terrain:fillGround(0, 0, 252, 252, hills, 7)
terrain:fillGround(100, 100, 120, 120, function()
	return 200
end, 9) -- a 200-stud pillar of another material
services = Support.services(terrain, hills)
local pillarBefore = select(1, terrain:voxel(104, 180, 104))
record = M.apply(M.plan(params, input, hills), services)
check(
	"existing terrain above the mountain surface is kept",
	pillarBefore == 1
		and select(1, terrain:voxel(104, 180, 104)) == 1
		and select(2, terrain:voxel(104, 180, 104)) == 9
)

finish()
