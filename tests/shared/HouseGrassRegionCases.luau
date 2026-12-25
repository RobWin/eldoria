--!strict
-- Tests for the grass-free terrain region under houses and tents. Subject: { region = HouseGrassRegion, read(path) }.
type Case = { name: string, run: (any) -> () }

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local cases: { Case } = {}

local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "HouseGrassRegion: " .. name, run = run })
end

add("house region covers the footprint and snaps outward to the 4-grid", function(ctx)
	local r = ctx.region.house(0, 0, 0, 10)
	eq(r.minX, -28, "minX")
	eq(r.maxX, 28, "maxX")
	eq(r.minZ, -24, "minZ")
	eq(r.maxZ, 24, "maxZ")
	for _, v in { r.minX, r.maxX, r.minY, r.maxY, r.minZ, r.maxZ } do
		eq(v % 4, 0, "grid")
	end
end)

add("a quarter turn swaps the extents", function(ctx)
	local r = ctx.region.house(100, 50, math.pi / 2, 0)
	assert(r.minX <= 100 - 21.1 and r.maxX >= 100 + 21.1, "x uses halfZ")
	assert(r.minZ <= 50 - 25.1 and r.maxZ >= 50 + 25.1, "z uses halfX")
	assert(r.maxX - r.minX <= 48, "x not widened")
end)

add("any yaw still contains the rotated corners", function(ctx)
	local yaw = 0.7
	local r = ctx.region.house(-30, 12, yaw, 5)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local lx, lz = sx * 25.1, sz * 21.1
			local x = -30 + lx * math.cos(yaw) + lz * math.sin(yaw)
			local z = 12 - lx * math.sin(yaw) + lz * math.cos(yaw)
			assert(x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ, "corner inside")
		end
	end
end)

add("house Y band runs from skirt bottom -4 to floor top +4", function(ctx)
	local r = ctx.region.house(0, 0, 0, 10, 2, 11.4)
	assert(r.minY <= -2 and r.minY > -6, "bottom")
	assert(r.maxY >= 15.4 and r.maxY < 20, "top")
	local plain = ctx.region.house(0, 0, 0, 10)
	assert(plain.minY <= 6 and plain.maxY >= 15.4, "default band")
end)

add("tent and hub regions", function(ctx)
	local t = ctx.region.tent(0, 0, 0, 20)
	eq(t.minX, -12, "tent minX")
	eq(t.maxZ, 12, "tent maxZ")
	assert(t.minY <= 16 and t.maxY >= 24, "tent band")
	local h = ctx.region.hub(0, 0, 0, 100)
	eq(h.minY, 92, "hub minY")
	eq(h.maxY, 108, "hub maxY")
end)

add("servers call ReplaceMaterial in their own pcall (wiring is checked in the source)", function(ctx)
	local builder = ctx.read("src/server/HideoutBuilder.luau")
	local camps = ctx.read("src/server/WorldCamps.server.luau")
	local sources: { [string]: string } = { HideoutBuilder = builder, WorldCamps = camps }
	for name, source in sources do
		for _, needle in
			{
				"HouseGrassRegion",
				"ReplaceMaterial",
				"Enum.Material.Grass",
				"Enum.Material.LeafyGrass",
				"pcall(",
			}
		do
			assert(source:find(needle, 1, true), name .. " lacks: " .. needle)
		end
	end
	assert(camps:find("HouseGrassRegion.tent", 1, true), "tent region")
	assert(camps:find("HouseGrassRegion.house", 1, true), "house region")
	assert(builder:find("HouseGrassRegion.hub", 1, true), "hub region")
end)

return cases
