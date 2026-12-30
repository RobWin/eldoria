-- Run: lune run tests/studio-tools/toydwarf-water.test.luau
-- Dry run of tools/studio/vr_toydwarf_water.luau on lune instances with a fake Terrain (cells of 4 studs, bounding boxes for
-- wedges) and a synthetic landscape that has the measured low parts of the castle. Not covered: real Terrain voxels (water
-- occupancy at the surface, the slope of the ramp), the real Baseplate properties, swimming, the FX look, Studio.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("toydwarf-water")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local storage, world = place:GetService("ServerStorage"), place:GetService("Workspace")
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

-- Fake Terrain: one material per 4 stud cell, FillBlock exact on the cells it touches, FillWedge by its bounding box.
local cells, wedges, blocks, failAfter = {}, {}, 0, nil
local function key(x: number, y: number, z: number)
	return x .. "," .. y .. "," .. z
end
local function mark(cf: any, size: any, material: any)
	local right, up, look = cf.RightVector, cf.UpVector, cf.LookVector
	local half = Vector3.new(
		(math.abs(right.X) * size.X + math.abs(up.X) * size.Y + math.abs(look.X) * size.Z) / 2,
		(math.abs(right.Y) * size.X + math.abs(up.Y) * size.Y + math.abs(look.Y) * size.Z) / 2,
		(math.abs(right.Z) * size.X + math.abs(up.Z) * size.Y + math.abs(look.Z) * size.Z) / 2
	)
	local lo, hi = cf.Position - half, cf.Position + half
	for x = math.floor((lo.X + 1e-4) / 4), math.ceil((hi.X - 1e-4) / 4) - 1 do
		for y = math.floor((lo.Y + 1e-4) / 4), math.ceil((hi.Y - 1e-4) / 4) - 1 do
			for z = math.floor((lo.Z + 1e-4) / 4), math.ceil((hi.Z - 1e-4) / 4) - 1 do
				cells[key(x, y, z)] = if material == Enum.Material.Air then nil else material
			end
		end
	end
end
roblox.implementMethod("Terrain", "FillBlock", function(_, cf, size, material)
	blocks += 1
	if failAfter and blocks > failAfter then
		failAfter = nil -- the rollback must work
		error("terrain exploded")
	end
	assert(math.abs(size.X) > 0 and math.abs(size.Y) > 0 and math.abs(size.Z) > 0, "empty block")
	mark(cf, size, material)
end)
roblox.implementMethod("Terrain", "FillWedge", function(_, cf, size, material)
	table.insert(wedges, { cf = cf, size = size, material = material })
	mark(cf, size, material)
end)
roblox.implementMethod("Terrain", "ReadVoxels", function(_, region)
	local lo, hi = region.min, region.max
	assert(
		lo.X % 4 == 0
			and lo.Y % 4 == 0
			and lo.Z % 4 == 0
			and hi.X % 4 == 0
			and hi.Y % 4 == 0
			and hi.Z % 4 == 0,
		"region is not aligned to the 4 stud grid"
	)
	-- like the real engine: the outer array also carries its Size
	local out = {
		Size = Vector3.new((hi.X - lo.X) // 4, (hi.Y - lo.Y) // 4, (hi.Z - lo.Z) // 4),
	}
	for ix = 1, (hi.X - lo.X) // 4 do
		out[ix] = {}
		for iy = 1, (hi.Y - lo.Y) // 4 do
			out[ix][iy] = {}
			for iz = 1, (hi.Z - lo.Z) // 4 do
				out[ix][iy][iz] = cells[key(lo.X // 4 + ix - 1, lo.Y // 4 + iy - 1, lo.Z // 4 + iz - 1)]
					or Enum.Material.Air
			end
		end
	end
	return out
end)
local function count(material: any?): number
	local n = 0
	for _, value in cells do
		n += if material == nil or value == material then 1 else 0
	end
	return n
end
local function at(x: number, y: number, z: number): any
	return cells[key(math.floor(x / 4), math.floor(y / 4), math.floor(z / 4))]
end

local W = luau.load(fs.readFile("tools/studio/vr_toydwarf_water.luau"), {
	debugName = "vr_toydwarf_water",
	environment = {
		game = place,
		workspace = world,
		Instance = Instance,
		CFrame = CFrame,
		Vector3 = Vector3,
		Enum = Enum,
		Region3 = {
			new = function(a, b)
				return { min = a, max = b }
			end,
		},
	},
	injectGlobals = true,
})()
check("no side effect on require", count() == 0 and world:FindFirstChild("ToyDwarfWater") == nil)

local function box(parent: any, name: string, x0, x1, y0, y1, z0, z1): any
	local model = Instance.new("Model")
	model.Name = name
	local part = Instance.new("Part")
	part.Name = "Visual"
	part.Anchored = true
	part.Size = Vector3.new(x1 - x0, y1 - y0, z1 - z0)
	part.CFrame = CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
	part.Parent = model
	model.Parent = parent
	return model
end

local function baseplate(): any
	local part = Instance.new("Part")
	part.Name = "Baseplate"
	part.Anchored = true
	part.Size = Vector3.new(2048, 16, 2048)
	part.CFrame = CFrame.new(0, -8, 0)
	part.Parent = world
	return part
end

local function landscape()
	local root = Instance.new("Folder")
	root.Name = "ToyDwarfLandscape"
	local modules, fills, wave = Instance.new("Folder"), Instance.new("Folder"), Instance.new("Folder")
	modules.Name, fills.Name, wave.Name = "Modules", "Fills", "Wave3"
	modules.Parent, fills.Parent, wave.Parent = root, root, root
	-- measured low parts (the saved test place), plus a viaduct arch that dips into the water and a high part
	box(modules, "env-toydwarf-rock-snow-large", 87, 105.1, -0.1, 11.9, -89.6, -74.3)
	box(modules, "env-toydwarf-rock-snow-large", 15.2, 24.7, -0.1, 10.7, -88.9, -75)
	box(modules, "env-toydwarf-rock-snow-small", 62.5, 73.4, -0.1, 6.3, -89.9, -81.4)
	box(modules, "env-toydwarf-tile-paving", 20, 28, 0, 0.5, -50, -42)
	box(modules, "env-toydwarf-viaduct-span", 40, 56, 0, 20, -62, -58)
	box(modules, "env-toydwarf-statue-high", 40, 44, 20, 30, -50, -46)
	box(modules, "env-toydwarf-viaduct-span", 16, 48, 0.5, 21.9, -32.5, -15.5)
	box(modules, "env-toydwarf-cliff-wall-a", 16, 48, 0.5, 16.5, -104, -88)
	box(modules, "env-toydwarf-cliff-wall-b", 16, 48, 16.5, 32.5, -104, -88)
	box(modules, "env-toydwarf-cliff-cap-snow", 15, 33, 29.8, 35.4, -104, -88.1)
	box(modules, "env-toydwarf-cliff-cap-snow", 31, 49, 29.8, 35.4, -104, -88.1)
	box(fills, "Foundation cliff-wall-a", 16, 48, -2.5, 0.5, -104, -88.6)
	for _, z in { { 54, 66 }, { 94, 106 }, { 134, 146 } } do
		box(wave, "env-toydwarf-pillar-base", 22, 34, 0.5, 4.5, z[1], z[2])
		box(wave, "env-toydwarf-pillar-shaft", 23.6, 32.4, 4.5, 12.5, z[1] + 1.6, z[2] - 1.6)
	end
	root.Parent = world
	return root
end

local function snapshot(): string
	local names = {}
	for _, child in world:GetChildren() do
		if child.Name ~= "Terrain" then -- Lune creates it on first access
			table.insert(names, child.Name)
		end
	end
	table.sort(names)
	return table.concat(names, ",") .. "|" .. #storage:GetChildren() .. "|" .. count()
end

local function refused(label: string, options: any, text: string)
	local before = snapshot()
	local result = W.build(options)
	check(
		label,
		result.ok == false and string.find(result.error, text, 1, true) ~= nil and snapshot() == before,
		result.error
	)
end

-- ------------------------------------------------------------------------------------------------ refusals

refused("no ground part (Terrain ground such as Vier Reiche)", nil, "Vier Reiche")
local ground = baseplate()
landscape()
refused("an unknown option", { nope = 1 }, "unknown option")
refused("a basin off the 4 stud grid", {
	basins = { { name = "a", x0 = 17, x1 = 92, z0 = -88, z1 = -36 } },
	waterfalls = {},
}, "multiple of 4")
refused("a ramp that does not fit", {
	basins = {
		{
			name = "a",
			x0 = 16,
			x1 = 92,
			z0 = -88,
			z1 = -36,
			ramp = { side = "east", at = -40, width = 16, run = 24 },
		},
	},
	waterfalls = {},
}, "ramp does not fit")
refused(
	"a waterfall outside its basin",
	{ waterfalls = { { x = 10, width = 8, basin = "north" } } },
	"outside the x range"
)
running = true
refused("a playtest", nil, "Edit mode")
running = false

ground.Size = Vector3.new(60, 16, 60)
refused("a ground part that is too small", nil, "no single anchored")
ground.Size = Vector3.new(2048, 16, 2048)
local second = baseplate()
second.Name = "Baseplate2"
refused("two ground parts", nil, "more than one ground part")
second:Destroy()
ground.CFrame = CFrame.new(0, -8, 0) * CFrame.Angles(0, math.rad(30), 0)
refused("a turned ground part", nil, "no single anchored")
ground.CFrame = CFrame.new(0, -8, 0)
ground.Anchored = false
refused("an unanchored ground part", nil, "no single anchored")
ground.Anchored = true
local rock = box(world, "OtherRock", 40, 50, -6, 6, -60, -50)
refused("another part in the basin", nil, "reach into the basin region")
rock:Destroy()

cells[key(10, -2, -15)] = Enum.Material.Grass
refused("terrain already in the basin", nil, "not empty")
cells[key(10, -2, -15)] = nil
check("refusals touched nothing", count() == 0 and world:FindFirstChild("Baseplate") == ground)

-- ------------------------------------------------------------------------------------------------ build

local first = W.build()
check("build", first.ok, first.error)
local folder = world:FindFirstChild("ToyDwarfWater")
check("one folder", folder ~= nil and #folder:GetChildren() == 3, folder and #folder:GetChildren())
check("the original ground is kept in ServerStorage", ground.Parent == storage.ToyDwarfWaterOriginal)
check("the ground is cut into 7 pieces", first.groundPieces == 7 and #folder.Ground:GetChildren() == 7)

local area, overlap = 0, false
local rects = {}
for _, piece in folder.Ground:GetChildren() do
	local p, s = piece.CFrame.Position, piece.Size
	area += s.X * s.Z
	local r = { p.X - s.X / 2, p.X + s.X / 2, p.Z - s.Z / 2, p.Z + s.Z / 2 }
	for _, other in rects do
		if r[1] < other[2] and other[1] < r[2] and r[3] < other[4] and other[3] < r[4] then
			overlap = true
		end
	end
	table.insert(rects, r)
	if
		piece.Size.Y ~= 16
		or piece.CFrame.Position.Y ~= -8
		or not piece.Anchored
		or piece.Name == "Baseplate"
	then
		overlap = true
	end
end
check(
	"the pieces are the ground minus both holes, without overlap",
	area == 2048 * 2048 - 84 * 52 - 84 * 152 and not overlap,
	area
)
local strip = false
for _, r in rects do
	strip = strip or (r[1] == -1024 and r[2] == 1024 and r[3] == -36 and r[4] == -12)
end
check("the strip z -36..-12 stays solid", strip)
local holeHit = false
for _, r in rects do
	for _, spot in { { 40, -60 }, { 40, 20 }, { 94, 20 }, { 13, -60 } } do
		holeHit = holeHit or (spot[1] > r[1] and spot[1] < r[2] and spot[2] > r[3] and spot[2] < r[4])
	end
end
check("no piece in the basins or their rims", not holeHit)

check(
	"water in both basins",
	at(40, -6, -60) == Enum.Material.Water and at(40, -6, 60) == Enum.Material.Water
)
check(
	"water stops at the surface, the rest is air",
	at(40, 2, -60) == nil and at(40, -2, 60) == Enum.Material.Water
)
check("rock bed and floor", at(40, -10, -60) == Enum.Material.Rock and at(40, -14, 60) == Enum.Material.Rock)
check("no terrain under the strip", at(40, -4, -24) == nil and at(40, -10, -24) == nil)
check(
	"no terrain outside the holes",
	at(8, -4, -60) == nil and at(100, -4, 60) == nil and at(40, -4, 144) == nil
)
check(
	"rims stand on the open sides, none against the strip or the cliff",
	at(13, -2, -60) == Enum.Material.Rock
		and at(93, -2, 60) == Enum.Material.Rock
		and at(40, -2, 138) == Enum.Material.Rock
		and at(40, -2, -90) == nil
		and at(40, -2, -34) == nil,
	tostring(at(40, -2, 138))
)

local want = {
	"north 12 -88 28 -72 env-toydwarf-rock-snow-large",
	"north 60 -88 76 -80 env-toydwarf-rock-snow-small",
	"north 84 -88 92 -72 env-toydwarf-rock-snow-large",
	"north 20 -52 28 -40 env-toydwarf-tile-paving",
	"south 20 52 36 68 env-toydwarf-pillar-base",
	"south 20 92 36 108 env-toydwarf-pillar-base",
	"south 20 132 36 136 env-toydwarf-pillar-base",
}
local got = {}
for _, ledge in first.ledgeList do
	table.insert(
		got,
		string.format("%s %d %d %d %d %s", ledge.basin, ledge.x0, ledge.z0, ledge.x1, ledge.z1, ledge.name)
	)
end
-- the first one is clipped to the basin: x 16 instead of 12
want[1] = "north 16 -88 28 -72 env-toydwarf-rock-snow-large"
table.sort(want)
table.sort(got)
check(
	"7 ledges at the low parts, none for the viaduct arch or the high part",
	table.concat(got, "\n") == table.concat(want, "\n"),
	table.concat(got, " | ")
)
check(
	"ledges are solid to the ground, also where a pillar crosses z 136",
	at(30, -2, 70 - 4) == Enum.Material.Rock
		and at(30, -2, 134) == Enum.Material.Rock
		and at(30, -2, 128) == Enum.Material.Water
		and at(88, -2, -80) == Enum.Material.Rock
		and at(24, -2, -46) == Enum.Material.Rock
		and at(50, -2, -60) == Enum.Material.Water
		and at(50, -6, -60) == Enum.Material.Water,
	tostring(at(30, -2, 128))
)

check("a ramp per basin", first.ramps == 2 and #wedges == 2)
local ramp = wedges[1]
check(
	"the ramp rises to the east edge, 8 high",
	ramp.cf.ZVector.X > 0.99
		and ramp.cf.UpVector.Y > 0.99
		and ramp.size == Vector3.new(16, 8, 24)
		and math.abs(ramp.cf.Position.X - 80) < 1e-6
		and math.abs(ramp.cf.Position.Y + 4) < 1e-6
		and math.abs(ramp.cf.Position.Z + 60) < 1e-6
		and ramp.material == Enum.Material.Rock
		and math.abs(wedges[2].cf.Position.Z - 48) < 1e-6
)

local markers = {}
for _, child in folder:GetChildren() do
	if child:IsA("BasePart") then
		table.insert(markers, child)
	end
end
table.sort(markers, function(a, b)
	return a.Name < b.Name
end)
check("two waterfall markers", #markers == 2 and first.waterfalls == 2)
local bad = nil
for index, marker in markers do
	local width = if index == 1 then 8 else 6
	local x = if index == 1 then 34 else 44
	if
		marker.Name ~= "WaterfallAnchor_north_" .. index
		or not marker:HasTag("EldoriaFx")
		or not marker.Anchored
		or marker.CanCollide
		or marker.CanTouch
		or marker.CanQuery
		or marker.Transparency ~= 1
		or marker.CastShadow
		or marker.Size.X ~= width
		-- the top comes from the cliff wall (32.5), not from the snow cap (35.4); the base is the water surface
		or math.abs(marker.Size.Y - 33.5) > 1e-3
		or math.abs(marker.CFrame.Position.Y - 15.75) > 1e-3
		or math.abs(marker.CFrame.Position.X - x) > 1e-3
		or math.abs(marker.CFrame.Position.Z + 87.6) > 1e-3
		-- falls into the basin: the sheet faces +Z, away from the cliff at z -88
		or marker.CFrame.LookVector.Z < 0.99
	then
		bad = marker.Name
	end
end
check("markers: name, tag, flags, size, place and facing", bad == nil, bad)
check("no warning with the defaults", #first.warnings == 0, table.concat(first.warnings, "; "))
bad = nil
for _, inst in folder:GetDescendants() do
	if inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("Trail") then
		bad = inst.Name
	end
end
check(
	"no own particle or beam, only ground pieces and markers",
	bad == nil and #folder:GetDescendants() == 1 + 7 + 2,
	#folder:GetDescendants()
)
check(
	"no collidable waterfall part",
	(function()
		for _, marker in markers do
			if marker.CanCollide then
				return false
			end
		end
		return true
	end)()
)

-- ------------------------------------------------------------------------------------------------ idempotence

local afterFirst, filled = count(), count(Enum.Material.Water)
local function detail(): string
	local names = {}
	for _, inst in world.ToyDwarfWater:GetDescendants() do
		local where = if inst:IsA("BasePart")
			then tostring(inst.CFrame.Position) .. tostring(inst.Size)
			else ""
		table.insert(names, inst.Name .. "@" .. where)
	end
	table.sort(names)
	return table.concat(names, ";")
end
local function intact(): boolean
	local folders = 0
	for _, child in world:GetChildren() do
		folders += if child.Name == "ToyDwarfWater" then 1 else 0
	end
	return folders == 1
		and #storage:GetChildren() == 1
		and count() == afterFirst
		and count(Enum.Material.Water) == filled
		and storage.ToyDwarfWaterOriginal:FindFirstChild("Baseplate") == ground
		and #world.ToyDwarfWater.Ground:GetChildren() == 7
		and world.ToyDwarfWater:FindFirstChild("WaterfallAnchor_north_1") ~= nil
		and world.ToyDwarfWater:FindFirstChild("WaterfallAnchor_north_2") ~= nil
end
local detailBefore = detail()
local again = W.build()
check(
	"a second build is refused: run W.remove() first",
	again.ok == false and string.find(again.error, "run W.remove() first", 1, true) ~= nil,
	again.error
)
check("the earlier build is intact after the refused second build", intact() and detail() == detailBefore)
local moved = W.build({
	basins = { { name = "other", x0 = 100, x1 = 140, z0 = 200, z1 = 240 } },
	waterfalls = {},
})
check(
	"a second build with a changed rect is refused too",
	moved.ok == false and string.find(moved.error, "run W.remove() first", 1, true) ~= nil,
	moved.error
)
check(
	"still intact, nothing dug at the changed rect",
	intact() and detail() == detailBefore and at(120, -4, 220) == nil
)
-- foreign terrain and a foreign part where the changed rect would be: both stay as they are
cells[key(30, -2, 55)] = Enum.Material.Grass
local foreign = box(world, "ForeignRock", 100, 110, -6, 6, 200, 210)
local foreignRect = {
	basins = { { name = "other", x0 = 100, x1 = 140, z0 = 200, z1 = 240 } },
	waterfalls = {},
}
local foreignBefore = count()
local third = W.build(foreignRect)
check(
	"refused with foreign terrain and a foreign part there, both untouched",
	third.ok == false
		and string.find(third.error, "run W.remove() first", 1, true) ~= nil
		and cells[key(30, -2, 55)] == Enum.Material.Grass
		and foreign.Parent == world
		and count() == foreignBefore
		and detail() == detailBefore,
	third.error
)
cells[key(30, -2, 55)] = nil
foreign:Destroy()
afterFirst = count()
check("intact after the foreign cleanup", intact())
local cleared = W.remove()
check("remove after the refusals", cleared.ok and cleared.removed and cleared.restored and count() == 0)
local rebuilt = W.build()
check(
	"build after remove is ok again",
	rebuilt.ok and rebuilt.groundPieces == 7 and count() == afterFirst,
	rebuilt.error
)

-- ------------------------------------------------------------------------------------------------ options

W.remove()
local custom = W.build({ waterfalls = { { x = 22, width = 6, basin = "north" } } })
check(
	"a fall on a ledge is warned about",
	custom.ok
		and #custom.warnings == 1
		and string.find(custom.warnings[1], "lands on the ledge", 1, true) ~= nil,
	custom.error
)
W.remove()
local deeper = W.build({ bedY = -12, rockDepth = 4, surfaceY = -2 })
check(
	"another depth",
	deeper.ok and at(40, -10, -60) == Enum.Material.Water and at(40, -14, -60) == Enum.Material.Rock,
	deeper.error
)
W.remove()
check("remove after another depth leaves no terrain", count() == 0)

-- ------------------------------------------------------------------------------------------------ a failing build is rolled back

blocks, failAfter = 0, 5
local before = snapshot()
local broken = W.build()
failAfter = nil
check(
	"a failing build is refused and rolled back",
	broken.ok == false
		and string.find(broken.error, "terrain exploded", 1, true) ~= nil
		and snapshot() == before
		and world:FindFirstChild("Baseplate") == ground,
	broken.error
)

-- ------------------------------------------------------------------------------------------------ no landscape

local castle = world.ToyDwarfLandscape
castle.Parent = nil
local bare = W.build()
check(
	"without the landscape: no ledges, falls at cliffTop, a warning",
	bare.ok
		and bare.ledges == 0
		and bare.waterfalls == 2
		and #bare.warnings == 1
		and math.abs(bare.fallList[1].top - 32.5) < 1e-6,
	bare.error
)
W.remove()
castle.Parent = world

-- ------------------------------------------------------------------------------------------------ leftovers

W.build()
folder = world.ToyDwarfWater
storage.ToyDwarfWaterOriginal:Destroy()
local lost = W.remove()
check(
	"remove refuses when the original ground is lost",
	lost.ok == false and world:FindFirstChild("ToyDwarfWater") == folder and count() > 0,
	lost.error
)
refused("build refuses when the original ground is lost", nil, "has lost the original ground")
folder:Destroy()
cells = {}
local stray = Instance.new("Folder")
stray.Name = "ToyDwarfWaterOriginal"
stray.Parent = storage
refused("a stored ground without a build", nil, "run W.remove() first")
stray:Destroy()
refused("no ground left", nil, "Vier Reiche") -- the lost original is gone from the place
ground = baseplate()

-- ------------------------------------------------------------------------------------------------ remove

local built = W.build()
check("build before remove", built.ok, built.error)
local removed = W.remove()
check(
	"remove clears the terrain, the folder and puts the ground back",
	removed.ok
		and removed.removed
		and removed.restored
		and count() == 0
		and world:FindFirstChild("ToyDwarfWater") == nil
		and storage:FindFirstChild("ToyDwarfWaterOriginal") == nil
		and ground.Parent == world
		and ground.Size == Vector3.new(2048, 16, 2048)
		and ground.CFrame.Position == Vector3.new(0, -8, 0),
	removed.error
)
local twice = W.remove()
check("remove twice does nothing", twice.ok and twice.removed == false and twice.restored == false)
local landscapeKept = world:FindFirstChild("ToyDwarfLandscape")
check("the landscape is untouched", landscapeKept ~= nil and #landscapeKept.Modules:GetChildren() == 11)
-- terrain next to our build survives a remove
cells[key(200, -2, 200)] = Enum.Material.Grass
W.build()
W.remove()
check(
	"remove clears only the filled regions",
	count() == 1 and cells[key(200, -2, 200)] == Enum.Material.Grass
)

print(string.format("%d ledges, %d ground pieces", first.ledges, first.groundPieces))
finish()
