-- Run: lune run tests/studio-tools/human_village_scene.test.luau
-- Pure parts of tools/studio/vr_human_village_scene.luau: the PlaceId guard on every entry point, terrain shape, layout sanity,
-- asset ids known to the catalog, the crownswap exports. Not covered: Studio itself (LoadAsset, terrain writes, looks).
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local Support = require("./support")
local check, finish = Support.runner("human_village_scene")

local touched = {}
local function load(placeId: number): any
	local fakeGame = {
		PlaceId = placeId,
		GetService = function(_, name: string)
			table.insert(touched, name)
			error("service touched: " .. name)
		end,
	}
	local fakeWorkspace = setmetatable({}, {
		__index = function(_, key)
			table.insert(touched, "workspace." .. tostring(key))
			error("workspace touched: " .. tostring(key))
		end,
	})
	return luau.load(fs.readFile("tools/studio/vr_human_village_scene.luau"), {
		debugName = "vr_human_village_scene",
		environment = { game = fakeGame, workspace = fakeWorkspace },
		injectGlobals = true,
	})()
end

local V = load(12345)
for _, entry in { "build", "clear", "mood", "unmood", "camera" } do
	touched = {}
	local ok, message = pcall(V[entry])
	check(
		entry .. " refuses in a published place",
		not ok and string.find(tostring(message), "PlaceId", 1, true) ~= nil,
		message
	)
	check(entry .. " touches nothing before the guard", #touched == 0, table.concat(touched, ","))
end
local local0 = load(0)
check("guard passes for PlaceId 0", pcall(local0.guard))

-- terrain shape (ranges and heights derive from T.box)
local D = local0.data
local box = D.tunables.box
local function clampable(v: number): boolean
	return v == v and v > box[2] and v < box[5]
end
local allFinite, flatPath, deepStream, dryPads = true, true, false, true
for x = box[1] + 2, box[4], 10 do
	for z = box[3] + 2, box[6], 10 do
		local h = local0.shape(x, z)
		allFinite = allFinite and clampable(h)
	end
end
check("heights finite and inside the box", allFinite)
for _, p in D.path do
	flatPath = flatPath and math.abs(local0.shape(p[1], p[2]) - 0) < 40
end
check("path points have sane height", flatPath)
local wheel = D.tunables.wheel
local h, level = local0.shape(wheel.x, wheel.z)
deepStream = level ~= nil and h < level
check("stream bed lies below its water level at the wheel", deepStream, `{h} {level}`)
for _, pad in D.pads do
	local ph, wet = local0.shape(pad.x, pad.z)
	dryPads = dryPads and wet == nil and ph > -1
end
check("building pads are dry", dryPads)
local spawnH, spawnWet = local0.shape(0, 30)
check("spawn is dry land", spawnWet == nil and spawnH > -1)

-- hills: none on path, pads, spawn and sight lines, present towards the edge, and the stream leaves the box
local masked = true
for _, p in D.path do
	masked = masked and local0.hill(p[1], p[2]) == 0
end
for _, pad in D.pads do
	masked = masked and local0.hill(pad.x, pad.z) == 0
end
for _, line in D.view do
	for t = 0, 1, 0.1 do
		local x, z = line[1][1] + (line[2][1] - line[1][1]) * t, line[1][2] + (line[2][2] - line[1][2]) * t
		masked = masked and local0.hill(x, z) == 0
	end
end
check("hills are masked around path, pads, spawn and sight lines", masked and local0.hill(0, 34) == 0)
local ridge = 0
for x = box[1], box[4], 10 do
	ridge = math.max(ridge, local0.hill(x, box[3] + 60), local0.hill(x, box[6] - 60))
end
check("hills rise towards the box edge", ridge > 15, ridge)
local lastStream = D.stream[#D.stream]
check("stream reaches the box edge", lastStream[1] >= box[4] - 8 and lastStream[1] <= box[4])

-- composition: near and large from the spawn camera
local mill
for _, house in D.houses do
	if house.name == "MillHouse" then
		mill = house
	end
end
check(
	"mill house about x 50, z -55",
	mill ~= nil and math.abs(mill.x - 50) <= 8 and math.abs(mill.z + 55) <= 8
)
check(
	"wheel sits on the stream beside the mill",
	mill ~= nil and mill.x - wheel.x >= 14 and mill.x - wheel.x <= 30
)
local bridge = D.tunables.bridge
local midX, midZ = (bridge.from[1] + bridge.to[1]) / 2, (bridge.from[2] + bridge.to[2]) / 2
local _, midWet = local0.shape(midX, midZ)
check("bridge spans the stream near z -35", midWet ~= nil and math.abs(midZ + 35) <= 6, midZ)
local left
for _, house in D.houses do
	if house.name == "CottageLeft" then
		left = house
	end
end
check(
	"left cottage near the camera",
	left ~= nil and math.abs(left.x + 28) <= 6 and math.abs(left.z + 40) <= 6
)
check("boulders are small", D.tunables.rockScale[2] * 13.5 <= 9.5 and D.tunables.rockScale[1] * 13.5 >= 3.5)
check(
	"wheat is foreground left, thin and about 3.5 high",
	D.tunables.wheat.z1 >= 18 and D.tunables.wheat.height == 3.5
)

-- layout
check(
	"box on the 4 stud grid",
	box[1] % 4 == 0
		and box[2] % 4 == 0
		and box[3] % 4 == 0
		and box[4] % 4 == 0
		and box[5] % 4 == 0
		and box[6] % 4 == 0
)
local inside = true
for _, house in D.houses do
	inside = inside
		and house.x > box[1] + 20
		and house.x < box[4] - 20
		and house.z > box[3] + 20
		and house.z < box[6] - 20
end
check("houses inside the terrain box", inside)
local w = D.tunables.wheat
local stalks = math.ceil((w.x1 - w.x0) / w.spacing + 1) * math.ceil((w.z1 - w.z0) / w.spacing + 1)
check("wheat count sane (stalks x2 parts)", stalks <= w.maxStalks and w.maxStalks <= 1200, stalks)
check(
	"box size is checked next to the corner",
	string.find(fs.readFile("tools/studio/vr_human_village_scene.luau"), 'GetAttribute("size")', 1, true)
		~= nil
)

-- house kinds exist in the house data
local houseData = fs.readFile("tools/studio/crown_house_data.luau")
for _, house in D.houses do
	check(
		"house kind " .. house.kind .. " exists",
		string.find(houseData, "\n\t\t" .. house.kind .. " = {", 1, true) ~= nil
	)
end

-- every asset id is known to the catalog or the crown house kit
local known = ""
local function scan(dir: string)
	for _, name in fs.readDir(dir) do
		local path = dir .. "/" .. name
		if fs.isDir(path) then
			scan(path)
		elseif string.match(name, "%.md$") or string.match(name, "%.json$") then
			known ..= fs.readFile(path)
		end
	end
end
scan("assets/catalog")
known ..= fs.readFile("tools/studio/vr_crownswap.luau")
local ids = { [local0.waterwheelId] = "waterwheel" }
for key, spec in D.assets do
	ids[spec.id] = key
end
for id, key in ids do
	check(
		"asset id of " .. key .. " is in the repo catalog",
		string.find(known, tostring(id), 1, true) ~= nil,
		id
	)
end

-- crownswap exports what the scene needs
local swap = fs.readFile("tools/studio/vr_crownswap.luau")
check("crownswap exports readModule", string.find(swap, "M.readModule = readModule", 1, true) ~= nil)
check("crownswap exports assemble", string.find(swap, "M.assemble = assemble", 1, true) ~= nil)

-- the scene is one named model and guards before any change
local src = fs.readFile("tools/studio/vr_human_village_scene.luau")
check("scene model name", string.find(src, '"HumanVillageScene"', 1, true) ~= nil)
check("no top level service access", string.find(src, "\nlocal [%w_]+ = game:GetService") == nil)
finish()
