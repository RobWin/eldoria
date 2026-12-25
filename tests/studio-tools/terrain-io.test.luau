-- Run: lune run tests/studio-tools/terrain-io.test.luau
local Support = require("./support")
local IO = Support.load("core/TerrainIO.luau")
local check, finish = Support.runner("terrain-io")

local function setup()
	local t = Support.fakeTerrain()
	t:fillGround(0, 0, 160, 80, function(x)
		return 20 + x / 20
	end, 7)
	return t, Support.services(t)
end

local box = { minX = 0, minY = -16, minZ = 0, nx = 40, ny = 20, nz = 20 }

-- fills a 3x3 stack of voxels at column (i, k) and writes material 42
local function writeSome(h: any)
	for i = 1, h.nx do
		for k = 1, h.nz do
			if (i + k) % 7 == 0 then
				h.set(i, 6, k, 1, 42)
				h.set(i, 7, k, 0.5, 42)
			end
		end
	end
end

local t, services = setup()
local before = t:dump()
local rec = IO.paint(services, box, writeSome)
check("paint records the changed voxels", rec.changed > 0)
check("paint split the 40 columns into two chunks of 20", #rec.chunks == 2 and t.writes == 2)
local after = t:dump()
check("terrain really changed", after ~= before)

local res = IO.restore(services, rec)
local restoredDump = t:dump()
local same = true
for k, v in before do
	if restoredDump[k] ~= v then
		same = false
	end
end
for k in restoredDump do
	if before[k] == nil then
		same = false
	end
end
check(
	"restore brings the terrain back exactly",
	same and res.restored == rec.changed and res.kept == 0,
	res.kept
)

-- edits made after painting are kept
t, services = setup()
rec = IO.paint(services, box, writeSome)
local firstKey = rec.chunks[1].key[1]
local per = rec.chunks[1].ny * rec.chunks[1].nz
local i0 = (firstKey - 1) // per
local rest = (firstKey - 1) - i0 * per
local j0 = rest // rec.chunks[1].nz
local k0 = rest - j0 * rec.chunks[1].nz
t.voxels[(rec.chunks[1].minX // 4 + i0) .. "," .. (rec.chunks[1].minY // 4 + j0) .. "," .. (rec.chunks[1].minZ // 4 + k0)] =
	{ 0.25, 9 }
res = IO.restore(services, rec)
check(
	"a voxel edited after painting is kept, the rest is restored",
	res.kept == 1 and res.restored == rec.changed - 1,
	res.kept
)

-- no-op writes and repeated writes
t, services = setup()
rec = IO.paint(services, box, function(h)
	if h.i0 > 0 then
		return
	end
	local o, m = h.get(1, 1, 1)
	h.set(1, 1, 1, o, m) -- unchanged: not recorded
	h.set(2, 2, 2, 0.3, 11)
	h.set(2, 2, 2, 0.9, 12) -- same voxel twice: one record, newest value
end)
check(
	"unchanged writes are not recorded and repeated writes are merged",
	rec.changed == 1 and rec.chunks[1].newMat[1] == 12
)
IO.restore(services, rec)
do
	local o, m = t:voxel(4, -12, 4)
	check("restore of a merged write returns the first old value", o == 1 and m == 7, o .. "/" .. m)
end

-- failure in the second chunk restores the first and re-raises
t, services = setup()
before = t:dump()
local calls = 0
local ok, err = pcall(IO.paint, services, box, function(h)
	calls += 1
	writeSome(h)
	if calls == 2 then
		error("boom")
	end
end)
local back = t:dump()
local identical = true
for k, v in before do
	if back[k] ~= v then
		identical = false
	end
end
for k in back do
	if before[k] == nil then
		identical = false
	end
end
check(
	"a failing paint restores what was already written and re-raises",
	not ok and tostring(err):find("boom") ~= nil and identical
)

-- precision: occupancy is quantised by the store, restore must still recognise its own voxels
t, services = setup()
rec = IO.paint(services, box, function(h)
	if h.i0 > 0 then
		return
	end
	h.set(3, 3, 3, 0.333333, 5)
end)
res = IO.restore(services, rec)
check("restore tolerates the quantisation of occupancy", res.restored == 1 and res.kept == 0)

-- ground sampler: exact voxel heights, cached per 25 x 25 column block, negative coordinates, empty columns
t = Support.fakeTerrain()
local function ground(x: number, z: number): number
	return 30 + (x // 4 % 5) * 3 + (z // 4 % 3) * 2
end
t:fillGround(-120, -120, 120, 120, ground, 7)
services = Support.services(t)
local sample = IO.groundSampler(services, -64, 200)
local exact = true
for _, p in { { -118, -118 }, { -2, 5 }, { 0, 0 }, { 57, 33 }, { 117, 117 }, { -61, 90 } } do
	local want = ground(p[1] // 4 * 4 + 2, p[2] // 4 * 4 + 2)
	local g = sample(p[1], p[2])
	if math.abs(g - want) > 4.5 then
		exact = false
	end
end
check("sampler returns the voxel ground height (also for negative coordinates)", exact)
local readsBefore = t.reads
sample(1, 1)
sample(3, 3)
sample(40, 40)
check("sampler caches blocks of 25 columns", t.reads == readsBefore)
check("sampler returns 0 for an empty column", sample(900, 900) == 0)
local flatT = Support.fakeTerrain()
flatT:fillGround(0, 0, 100, 100, function()
	return 40
end, 7)
check(
	"a flat ground of 40 studs is measured as 40",
	IO.groundSampler(Support.services(flatT), -64, 200)(10, 10) == 40
)

finish()
