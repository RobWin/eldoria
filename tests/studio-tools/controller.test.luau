-- Run: lune run tests/studio-tools/controller.test.luau
local Support = require("./support")
local S = Support.stack()
local check, finish = Support.runner("controller")

local applied, removed = {}, {}
local function fake(id: string, inputs: string, failPlan: boolean?): any
	return {
		id = id,
		title = id:upper(),
		inputs = inputs,
		params = {
			{ key = "n", label = "N", type = "number", default = 5, min = 1, max = 9 },
			{ key = "flag", label = "F", type = "boolean", default = false },
		},
		plan = function(p: any, input: any, sampleHeight: any)
			if failPlan then
				error("plan kaputt")
			end
			return { n = p.n, flag = p.flag, input = input, ground = sampleHeight(1, 2) }
		end,
		apply = function(plan: any, services: any)
			table.insert(applied, { id = id, plan = plan })
			return { summary = "ok " .. plan.n, id = id }
		end,
		remove = function(record: any)
			table.insert(removed, record.id)
			return { summary = "weg" }
		end,
	}
end

local services = Support.services(Support.fakeTerrain(), function()
	return 33
end)
local c = S.Controller.new(
	{ fake("a", "point"), fake("b", "path"), fake("c", "none"), fake("x", "point", true) },
	services
)

local changes = 0
c:onChange(function()
	changes += 1
end)

check("first module is selected", c.current.id == "a")
check(
	"generate without input is refused with a reason",
	not select(1, c:generate()) and #applied == 0 and c.status ~= ""
)
check("canGenerate explains what is missing", select(2, c:canGenerate()):find("Punkt") ~= nil)

check(
	"setParam clamps and returns the stored value",
	c:setParam("n", "99") == 9 and c:setParam("n", "abc") == 9 and c:setParam("n", "3") == 3
)
c:setParam("flag", true)
check("addPoint accepts a pick", c:addPoint({ x = 10, y = 0, z = 20 }) and select(1, c:canGenerate()))

local ok, msg = c:generate()
check(
	"generate plans and applies",
	ok and #applied == 1 and applied[1].plan.n == 3 and applied[1].plan.flag == true,
	msg
)
check(
	"plan receives the input and the sampler",
	applied[1].plan.input.point.x == 10 and applied[1].plan.ground == 33
)
check(
	"generate wraps the work in one history step",
	services.log[1] == "begin A" and services.log[2] == "commit"
)
check("history stack has the entry", c:canRemove() and c.stack[1].summary == "ok 3")
check("status shows the summary", c.status:find("ok 3") ~= nil)

c:select("b")
check("inputs are kept per module", c:input().kind == "path" and not select(1, c:canGenerate()))
c:addPoint({ x = 0, y = 0, z = 0 })
c:addPoint({ x = 50, y = 0, z = 0 })
check("path with two points can be generated", select(1, c:canGenerate()))
c:generate()
check("a second entry is stacked", #c.stack == 2 and applied[2].id == "b")
c:select("c")
check("a module without input is ready at once", select(1, c:canGenerate()))
c:select("a")
check("the point of module a is still there", c:input():count() == 1)

local ok2 = c:removeLast()
check("removeLast removes the newest entry of any module", ok2 and removed[1] == "b" and #c.stack == 1)
check(
	"remove runs in a history step",
	services.log[#services.log] == "commit" and services.log[#services.log - 1]:find("entfernen") ~= nil
)
c:removeLast()
check("removeLast again removes the first", removed[2] == "a" and not c:canRemove())
check("removeLast on an empty stack is refused", not select(1, c:removeLast()))

c:select("x")
c:addPoint({ x = 1, y = 1, z = 1 })
local before = #c.stack
local okx, msgx = c:generate()
check(
	"a failing plan is reported, nothing is stacked, the history step is cancelled",
	not okx
		and #c.stack == before
		and msgx:find("plan kaputt") ~= nil
		and services.log[#services.log] == "cancel",
	msgx
)

c:undoPoint()
check("undoPoint removes the pick", c:input():count() == 0)
c:addPoint({ x = 2, y = 2, z = 2 })
c:clearInput()
check("clearInput empties the module's input", c:input():count() == 0)
check("onChange listeners were called", changes > 10, changes)
check("unknown module id is refused", not c:select("nope") and c.current.id == "x")
check("invalid picks are refused", not c:addPoint({ x = 0 / 0, y = 0, z = 0 }))

-- end to end with the real mountain module on a fake terrain
local terrain = Support.fakeTerrain()
local ground = function(x: number, z: number): number
	return 24 + 6 * math.sin(x / 30)
end
terrain:fillGround(0, 0, 252, 252, ground, 7)
local real = Support.services(terrain, ground)
local rc = S.Controller.new({ S.mountain }, real)
local snapshot = terrain:dump()
rc:setParam("width", "240")
rc:setParam("height", "120")
rc:addPoint({ x = 124, y = 24, z = 124 })
local gok, gmsg = rc:generate()
check("real mountain generates through the controller", gok and gmsg:find("Voxel") ~= nil, gmsg)
local rok = rc:removeLast()
local back = terrain:dump()
local identical = true
for k, v in snapshot do
	if back[k] ~= v then
		identical = false
	end
end
for k in back do
	if snapshot[k] == nil then
		identical = false
	end
end
check("and removes cleanly again", rok and identical)

-- a fresh sampler is requested for every generate when the services offer newSampler
local samplers = 0
local services2 = Support.services(Support.fakeTerrain(), function()
	return 1
end)
services2.newSampler = function()
	samplers += 1
	return function()
		return 77
	end
end
local c2 = S.Controller.new({ fake("a", "none") }, services2)
c2:generate()
c2:generate()
check(
	"generate asks for a new ground sampler each time and passes it to plan",
	samplers == 2 and applied[#applied].plan.ground == 77
)

-- busy guard, services.sampleHeight during apply, record.notes in the status
local seenInApply, busyInApply, secondOk, removeBlocked = nil, nil, nil, nil
local c3
local def3 = fake("busy", "none")
def3.apply = function(plan: any, services: any)
	seenInApply = services.sampleHeight and services.sampleHeight(0, 0)
	busyInApply = c3.busy
	secondOk = c3:generate()
	removeBlocked = not c3:removeLast()
	return { summary = "fertig", notes = { "a", "b" } }
end
local services3 = Support.services(Support.fakeTerrain(), function()
	return 5
end)
c3 = S.Controller.new({ def3 }, services3)
local okBusy = c3:generate()
check("generate works", okBusy)
check("sampleHeight is available to apply during a run", seenInApply == 5)
check("controller is busy during apply", busyInApply == true)
check("a second generate during a run is refused", secondOk == false)
check("remove during a run is refused", removeBlocked == true)
check(
	"busy is cleared afterwards and sampleHeight restored",
	c3.busy == false and services3.sampleHeight ~= nil
)
check(
	"notes appear under the summary",
	string.find(c3.status, "- a", 1, true) ~= nil and string.find(c3.status, "- b", 1, true) ~= nil
)
check("only one entry on the stack", #c3.stack == 1)

finish()
