--!strict
-- Tests for the hideout building recipes (slice C): footprint, door, part budget, landing point.
-- Subject: { build = HideoutBuild module }.
type Case = { name: string, run: (any) -> () }

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function overlaps(
	build: any,
	part: any,
	minX: number,
	maxX: number,
	minY: number,
	maxY: number,
	minZ: number,
	maxZ: number
): boolean
	local hx, hy, hz = build.extent(part)
	local o = part.offset
	return o[1] + hx > minX
		and o[1] - hx < maxX
		and o[2] + hy > minY
		and o[2] - hy < maxY
		and o[3] + hz > minZ
		and o[3] - hz < maxZ
end

local cases: { Case } = {}

local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "HideoutBuild: " .. name, run = run })
end

add("every stage has a recipe, others none", function(ctx)
	for _, stage in ipairs(ctx.build.STAGES) do
		assert(ctx.build.recipe(stage) ~= nil, stage)
	end
	eq(ctx.build.recipe("none"), nil, "none")
	eq(ctx.build.recipe(nil), nil, "nil")
	eq(select("#", ctx.build.footprint("castle")), 2, "two results")
end)

add("parts are well formed and inside the budget", function(ctx)
	local build = ctx.build
	for _, stage in ipairs(build.STAGES) do
		local recipe = build.recipe(stage)
		local budget = build.BUDGET[stage]
		assert(#recipe.parts <= budget.parts, stage .. " part budget: " .. #recipe.parts)
		assert(#recipe.parts >= 8, stage .. " has something to show")
		assert(#recipe.lights >= 1 and #recipe.lights <= budget.lights, stage .. " lights")
		local names, stashes = {}, 0
		for _, part in ipairs(recipe.parts) do
			assert(not names[part.name], stage .. " duplicate name " .. part.name)
			names[part.name] = true
			assert(
				part.shape == "Block"
					or part.shape == "Cylinder"
					or part.shape == "Ball"
					or part.shape == "Wedge",
				part.name .. " shape"
			)
			assert(build.MATERIALS[part.material], part.name .. " material " .. tostring(part.material))
			for i = 1, 3 do
				assert(part.size[i] > 0 and part.size[i] <= 60, part.name .. " size")
				assert(part.color[i] >= 0 and part.color[i] <= 255, part.name .. " colour")
				assert(part.offset[i] == part.offset[i], part.name .. " offset")
			end
			assert(part.offset[2] - part.size[2] / 2 >= -0.01 or part.tilt ~= 0, part.name .. " below ground")
			if part.stash then
				stashes += 1
			end
		end
		eq(stashes, 1, stage .. " has one stash chest")
		for _, light in ipairs(recipe.lights) do
			assert(names[light.part], stage .. " light part " .. tostring(light.part))
		end
		assert(recipe.stash ~= nil, stage .. " stash position")
	end
end)

add("the footprint covers every part and fits the plot", function(ctx)
	local build = ctx.build
	for _, stage in ipairs(build.STAGES) do
		local recipe = build.recipe(stage)
		local halfX, halfZ = build.footprint(stage)
		for _, part in ipairs(recipe.parts) do
			local hx, _, hz = build.extent(part)
			assert(math.abs(part.offset[1]) + hx <= halfX, stage .. " x " .. part.name)
			assert(math.abs(part.offset[3]) + hz <= halfZ, stage .. " z " .. part.name)
		end
		assert(
			halfX * 2 <= build.PLOT_SIZE - 8 and halfZ * 2 <= build.PLOT_SIZE - 8,
			stage .. " fits the plot"
		)
		assert(build.contains(stage, 0, 0, 0), "centre")
		assert(not build.contains(stage, halfX + 1, 0, 0), "outside")
		assert(build.contains(stage, halfX + 1, 0, 2), "margin")
	end
	local campX, campZ = build.footprint("campfire")
	local houseX, houseZ = build.footprint("house")
	assert(houseX > campX and houseZ > campZ, "the house is the largest")
end)

add("the house is about 48 x 40 studs with a walkable door", function(ctx)
	local build = ctx.build
	local recipe = build.recipe("house")
	eq(build.HOUSE_SIZE[1], 48, "width")
	eq(build.HOUSE_SIZE[2], 40, "depth")
	-- Outer walls: the front wall pieces span x -24..24 at z = 19 +- 1, the side walls z -18..18.
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, part in ipairs(recipe.parts) do
		if string.find(part.name, "Wall%d") then
			local hx, _, hz = build.extent(part)
			minX = math.min(minX, part.offset[1] - hx)
			maxX = math.max(maxX, part.offset[1] + hx)
			minZ = math.min(minZ, part.offset[3] - hz)
			maxZ = math.max(maxZ, part.offset[3] + hz)
		end
	end
	eq(maxX - minX, 48, "wall width")
	eq(maxZ - minZ, 40, "wall depth")
	assert(build.DOOR.width >= 6 and build.DOOR.height >= 8, "door size")
	-- A corridor from the landing point to the middle of the room, as wide and tall as a character with margin, must
	-- touch no solid part (floor and plinth are below it).
	local _, _, landingZ = build.landing()
	for _, part in ipairs(recipe.parts) do
		if part.collide ~= false and part.name ~= "Plinth" and part.name ~= "Floor" then
			assert(
				not overlaps(build, part, -3, 3, 2.2, 7.5, -8, landingZ),
				"blocks the door path: " .. part.name
			)
		end
	end
	-- The door gap itself: nothing solid inside the opening (jambs stand beside it).
	local half = build.DOOR.width / 2
	for _, part in ipairs(recipe.parts) do
		if part.collide ~= false and part.name ~= "Plinth" and part.name ~= "Floor" then
			assert(
				not overlaps(build, part, -half + 0.05, half - 0.05, 2.2, build.DOOR.height + 0.5, 17, 21),
				"door gap: " .. part.name
			)
		end
	end
	-- Interior floor and windows exist.
	local floor, glass = false, 0
	for _, part in ipairs(recipe.parts) do
		floor = floor or part.name == "Floor"
		if string.find(part.name, "Glass$") then
			glass += 1
		end
	end
	assert(floor, "interior floor")
	assert(glass >= 4, "windows")
end)

add("the house gable wedges follow the roof slope and stay inside the roof slab", function(ctx)
	local recipe = ctx.build.recipe("house")
	local roof = nil
	for _, part in ipairs(recipe.parts) do
		if part.name == "RoofFront" then
			roof = part
		end
	end
	assert(roof ~= nil, "front roof slab")
	local wedges = 0
	for _, part in ipairs(recipe.parts) do
		if string.find(part.name, "^Gable") then
			wedges += 1
			eq(part.shape, "Wedge", part.name .. " shape")
			-- The tall face is local +Z; turned by pi it faces -z. It must stand at z = 0 (the ridge).
			local tallZ = part.offset[3] + (if math.abs(part.rotY) > 1 then -1 else 1) * part.size[3] / 2
			assert(math.abs(tallZ) < 0.01, part.name .. " tall face at the ridge: " .. tallZ)
			local baseY = part.offset[2] - part.size[2] / 2
			-- The slab centre line falls with |z| at tan(|tilt|); its vertical half thickness is t / 2 / cos.
			local fall = math.tan(math.abs(roof.tilt))
			local halfV = roof.size[2] / 2 / math.cos(roof.tilt)
			for step = 0, 9 do
				local d = step * 2 -- distance from the ridge, 0..18
				local height = baseY + part.size[2] * (1 - d / part.size[3])
				local centre = roof.offset[2] - fall * (d - roof.offset[3])
				assert(height <= centre + halfV + 0.01, part.name .. " pokes out of the roof at " .. d)
				assert(height >= centre - halfV - 0.5, part.name .. " leaves a gap under the roof at " .. d)
			end
		end
	end
	eq(wedges, 4, "two wedges per gable end")
end)

add("the landing point is outside every footprint, inside the plot, and away from the stash", function(ctx)
	local build = ctx.build
	local x, y, z = build.landing()
	eq(y, 0, "ground level")
	assert(
		math.abs(x) <= build.PLOT_SIZE / 2 - 4 and math.abs(z) <= build.PLOT_SIZE / 2 - 4,
		"inside the plot"
	)
	for _, stage in ipairs(build.STAGES) do
		assert(not build.contains(stage, x, z, 4), stage .. " landing is clear of the footprint")
		local recipe = build.recipe(stage)
		local dx, dz = recipe.stash[1] - x, recipe.stash[3] - z
		assert(math.sqrt(dx * dx + dz * dz) > 10, stage .. " landing is not on the stash")
		for _, part in ipairs(recipe.parts) do
			assert(
				not overlaps(build, part, x - 2, x + 2, 0, 8, z - 2, z + 2),
				stage .. " landing blocked by " .. part.name
			)
		end
	end
end)

add("the tent entrance faces the landing side", function(ctx)
	local recipe = ctx.build.recipe("tent")
	local halfX, halfZ = ctx.build.footprint("tent")
	assert(halfZ >= halfX, "the long axis points at the landing side")
	for _, part in ipairs(recipe.parts) do
		if part.name == "FlapRight" or part.name == "FlapLeft" then
			assert(part.offset[3] > 5, "flap towards +z: " .. part.name)
		end
	end
end)

return cases
