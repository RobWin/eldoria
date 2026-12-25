-- Run: lune run tests/studio-tools/input-state.test.luau
local Support = require("./support")
local I = Support.load("core/InputState.luau")
local check, finish = Support.runner("input")

local function p(x: number, z: number): any
	return { x = x, y = 5, z = z }
end

local point = I.new("point")
check("point is not ready when empty", not point:isReady())
check("point accepts a pick", point:add(p(1, 2)))
check("point is ready after one pick", point:isReady())
point:add(p(3, 4))
check("a second pick replaces the point", point:count() == 1 and point:value().point.x == 3)

local path = I.new("path")
path:add(p(0, 0))
check("path needs two points", not path:isReady())
path:add(p(30, 40))
check("path is ready with two points", path:isReady() and #path:value().path == 2)
check("path length is measured in the x/z plane", math.abs(I.pathLength(path.points) - 50) < 1e-6)

local area = I.new("area")
for _, q in { p(0, 0), p(10, 0), p(10, 10) } do
	area:add(q)
end
check("area is ready with three corners", area:isReady())
area:add(p(0, 10))
check("polygon area of a 10 x 10 square", I.polygonArea(area.points) == 100)

check("undo removes the last point", area:undo() and area:count() == 3)
area:clear()
check("clear empties the input", area:count() == 0 and not area:undo())

local none = I.new("none")
check(
	"none input is always ready and ignores picks",
	none:isReady() and not none:add(p(1, 1)) and next(none:value()) == nil
)

check(
	"NaN, strings and missing fields are rejected",
	not path:add({ x = 0 / 0, y = 0, z = 0 })
		and not path:add({ x = "1", y = 0, z = 0 })
		and not path:add({ x = 1 })
		and not path:add(5)
)
check("absurd coordinates are rejected", not path:add({ x = 1e12, y = 0, z = 0 }))

local value = path:value()
value.path[1].x = 999
check("value() returns copies", path.points[1].x == 0)
check("unknown kinds are an error", not pcall(I.new, "line"))
check(
	"describe works for every kind",
	#I.new("point"):describe() > 0 and #path:describe() > 0 and #area:describe() > 0 and #none:describe() > 0
)

finish()
