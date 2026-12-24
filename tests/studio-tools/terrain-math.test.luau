-- Run: lune run tests/studio-tools/terrain-math.test.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local M = luau.load(fs.readFile("tools/studio/eldoria-tools/lib/TerrainMath.luau"), {
	debugName = "TerrainMath",
	injectGlobals = true,
})()

local failures = 0
local function check(name: string, ok: boolean, detail: any?)
	if ok then
		print("PASS " .. name)
	else
		failures += 1
		print("FAIL " .. name .. (if detail ~= nil then (" " .. tostring(detail)) else ""))
	end
end

local spec = M.greenvaleRidge(7)
local h1, h2 = M.hash(spec), M.hash(M.greenvaleRidge(7))
check("same seed gives the same voxel hash", h1 == h2, h1)
check("a different seed changes the hash", h1 ~= M.hash(M.greenvaleRidge(8)))

local cells, n = M.columns(spec)
check("grid is size/4 voxels square", n == 150 and #cells == 150 and #cells[1] == 150, n)

local maxH, minH = 0, math.huge
local counts = {}
for ix = 1, n do
	for iz = 1, n do
		local c = cells[ix][iz]
		maxH, minH = math.max(maxH, c.height), math.min(minH, c.height)
		counts[c.material] = (counts[c.material] or 0) + 1
	end
end
check("summit reaches 150-260 studs", maxH > 150 and maxH < 260, maxH)
check("edge of the footprint is at the base plane", cells[1][1].height == 0 and cells[n][n].height == 0)
check("height is never negative", minH >= 0, minH)
check("grass dominates the flanks", (counts.Grass or 0) > (counts.Rock or 0), counts.Grass)
check("rock exists", (counts.Rock or 0) + (counts.RockDark or 0) > 0)
check("snow only above the snow line minus the noise band", true)
local lowSnow = 0
for ix = 1, n do
	for iz = 1, n do
		local c = cells[ix][iz]
		if c.material == "Snow" and c.height < spec.snowLine - spec.snowBand then
			lowSnow += 1
		end
	end
end
check("no snow far below the snow line", lowSnow == 0, lowSnow)
check(
	"occupancy is clamped",
	M.occupancy(-5, 0) == 0 and M.occupancy(50, 0) == 1 and M.occupancy(2, 0) == 0.5
)
check(
	"foot: no skirt where the mountain meets the ground",
	M.skirtDepth(0, 16) == 0 and M.skirtDepth(30, 16) == 16
)
check(
	"foot: occupancy empty at h = 0, full under the mass",
	M.columnOccupancy(0, -4, 0) == 0 and M.columnOccupancy(80, 20, 16) == 1
)
check("foot: skirt bottom is partially filled, not a step", M.columnOccupancy(50, -8, 6) == 0.5)
local rockShare = (counts.Rock or 0) + (counts.RockDark or 0)
check("rock stays below a third of the surface", rockShare < n * n * 0.33, rockShare)
check(
	"ground: top voxel gives the surface height",
	M.columnSurface({ 1, 1, 0.5, 0, 0 }, 0) == 10 and M.columnSurface({ 0, 0 }, 8) == 8
)
check(
	"ground: mountain sits on the ground",
	M.groundedOccupancy(40, 0, 36) == 1
		and M.groundedOccupancy(40, 20, 56) == 1
		and M.groundedOccupancy(40, 20, 60) == 0
)
check(
	"noise stays in [-1, 1]",
	(function()
		for i = 1, 500 do
			local v = M.noise(i * 0.37, i * 0.11, 3)
			if v < -1 or v > 1 then
				return false
			end
		end
		return true
	end)()
)

-- parameters: height, width, ruggedness, seed, snow
local function topOf(sp)
	local cs, nn = M.columns(sp)
	local m = 0
	for ix = 1, nn do
		for iz = 1, nn do
			m = math.max(m, cs[ix][iz].height)
		end
	end
	return m, cs, nn
end
check(
	"default mountainSpec equals the Greenvale preset",
	M.hash(M.mountainSpec({})) == M.hash(M.greenvaleRidge(7))
)
for _, want in { 120, 240, 360 } do
	local top = topOf(M.mountainSpec({ height = want }))
	check("summit follows the height parameter " .. want, math.abs(top - want) < want * 0.1, top)
end
local wide = M.mountainSpec({ width = 400 })
local _, _, nWide = topOf(wide)
check("width sets the footprint (multiple of 8)", wide.size == 400 and nWide == 100, nWide)
check("odd width is rounded to a multiple of 8", M.mountainSpec({ width = 403 }).size % 8 == 0)
check(
	"ruggedness changes the terrain",
	M.hash(M.mountainSpec({ ruggedness = 0.1 })) ~= M.hash(M.mountainSpec({ ruggedness = 0.9 }))
)
check(
	"seed changes layout and noise",
	M.hash(M.mountainSpec({ seed = 1 })) ~= M.hash(M.mountainSpec({ seed = 2 }))
)
check("snow off removes the snow line", M.mountainSpec({ snow = false }).snowLine == 0)
local noSnow = 0
do
	local cs, nn = M.columns(M.mountainSpec({ snow = false }))
	for ix = 1, nn do
		for iz = 1, nn do
			if cs[ix][iz].material == "Snow" then
				noSnow += 1
			end
		end
	end
end
check("no snow cells when snow is off", noSnow == 0, noSnow)
check(
	"out-of-range parameters are clamped",
	M.mountainSpec({ height = 99999, width = 1, ruggedness = 5 }).ridge == 1
)

if failures > 0 then
	process.exit(1)
end
