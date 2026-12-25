--!strict
-- Tests for the uploaded hideout models: the generated data against the specs (drift), the Blender-to-Roblox rotation
-- conversion of the collision boxes, the pure rules (sizes, alignment, stale swap) and the server library on Lune's
-- Roblox Instances with a fake asset loader. No Studio run: InsertService, the look of Neon/Glass, camera collision and
-- walking through the house are NOT covered.
-- Subject: { data, rules, loadLibrary(), roblox, json(path) -> table, read(path) -> string }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = name, run = run })
end

local STAGES = { "campfire", "tent", "house" }

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

local function spec(ctx: any, stage: string): any
	return ctx.json(`assets/specs/hideout-{stage}.json`)
end

add("the generated data matches the specs and sidecars (drift)", function(ctx)
	for _, stage in STAGES do
		local data, source = ctx.data.stages[stage], spec(ctx, stage)
		local sidecar = ctx.json(`assets/catalog/models/hideout-{stage}.json`)
		local current = 0
		for _, id in sidecar.ids do
			if id.type == "Model" and id.state == "current" then
				current += 1
				eq(tostring(data.assetId), id.id, stage .. " asset id")
			end
		end
		eq(current, 1, stage .. " current ids")
		eq(data.prefix, `Hideout {stage} | MOD `, stage .. " prefix")
		eq(#data.modules, #source.modules, stage .. " modules")
		for i, module in source.modules do
			local row = data.modules[i]
			eq(row.name, module.name, stage .. " module " .. i)
			local ext = module.extentStuds
			assert(
				near(row.extent[1], ext[1], 1e-6)
					and near(row.extent[2], ext[3], 1e-6)
					and near(row.extent[3], ext[2], 1e-6),
				stage .. " extent of " .. module.name
			)
			local noSheet = source.textures.sheetPerModule[module.name] == nil
			eq(row.flat ~= nil, noSheet, stage .. " flat module " .. module.name)
		end
		eq(#data.proxies, #source.collisionSpec.proxies, stage .. " proxies")
		eq(#data.lights, #source.runtimeContract.lights, stage .. " lights")
		for i, light in source.runtimeContract.lights do
			eq(data.lights[i].module, light.module, stage .. " light module")
			eq(data.lights[i].range, light.range, stage .. " light range")
		end
	end
end)

add("flat modules carry the colours of the generators", function(ctx)
	local flame = ctx.data.stages.campfire.modules[6]
	eq(flame.name, "flame", "campfire flame")
	eq(flame.flat.material, "Neon", "flame is Neon")
	eq(flame.flat.color[1], 255, "flame red")
	eq(flame.flat.color[2], 100, "flame #FF6410 green")
	local glass
	for _, module in ctx.data.stages.house.modules do
		if module.name == "glass" then
			glass = module
		end
	end
	eq(glass.flat.material, "Glass", "glass material")
	assert(near(glass.flat.transparency, 0.6, 1e-6), "glass transparency is 1 - alpha 0.4")
	local sheet = ctx.read("tools/gen/hideout_lib.py")
	assert(sheet:find("#AACDE1", 1, true) and sheet:find("0.4", 1, true), "glass colour source still there")
end)

-- Blender rotation of a vector: Rx, then Ry, then Rz (= Rz * Ry * Rx), degrees.
local function blenderTurn(v: { number }, deg: { number }): { number }
	local x, y, z = v[1], v[2], v[3]
	local a = math.rad(deg[1])
	y, z = y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a)
	local b = math.rad(deg[2])
	x, z = x * math.cos(b) + z * math.sin(b), -x * math.sin(b) + z * math.cos(b)
	local c = math.rad(deg[3])
	x, y = x * math.cos(c) - y * math.sin(c), x * math.sin(c) + y * math.cos(c)
	return { x, y, z }
end

add("collision boxes: the corners of every proxy equal the Blender corners in game axes", function(ctx)
	local worst = 0
	for _, stage in STAGES do
		local data, source = ctx.data.stages[stage], spec(ctx, stage)
		for i, proxy in source.collisionSpec.proxies do
			local row = data.proxies[i]
			eq(row.name, proxy.name, stage .. " proxy order")
			-- Blender corners, mapped x = x, y = z, z = -y.
			local want = {}
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local local3 = {
							sx * proxy.sizeStuds[1] / 2,
							sy * proxy.sizeStuds[2] / 2,
							sz * proxy.sizeStuds[3] / 2,
						}
						local r = blenderTurn(local3, proxy.rotationDeg)
						local b = {
							proxy.centerStuds[1] + r[1],
							proxy.centerStuds[2] + r[2],
							proxy.centerStuds[3] + r[3],
						}
						table.insert(want, { b[1], b[3], -b[2] })
					end
				end
			end
			-- Corners of the converted part: pos + R * (size / 2 * signs), R row-major.
			local rot, size, used = row.rot, row.size, {}
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local l = { sx * size[1] / 2, sy * size[2] / 2, sz * size[3] / 2 }
						local got = {
							row.pos[1] + rot[1] * l[1] + rot[2] * l[2] + rot[3] * l[3],
							row.pos[2] + rot[4] * l[1] + rot[5] * l[2] + rot[6] * l[3],
							row.pos[3] + rot[7] * l[1] + rot[8] * l[2] + rot[9] * l[3],
						}
						local found = false
						for k, w in want do
							if not used[k] then
								local d = math.max(
									math.abs(w[1] - got[1]),
									math.abs(w[2] - got[2]),
									math.abs(w[3] - got[3])
								)
								if d < 0.02 then
									used[k] = true
									worst = math.max(worst, d)
									found = true
									break
								end
							end
						end
						assert(found, `{stage} {proxy.name}: a corner has no Blender counterpart`)
					end
				end
			end
		end
	end
	assert(worst < 0.02, "corner error " .. worst)
end)

add("collision boxes: rotation matrices are proper and the size is the unrotated size", function(ctx)
	for _, stage in STAGES do
		for _, proxy in ctx.data.stages[stage].proxies do
			local r = proxy.rot
			local det = r[1] * (r[5] * r[9] - r[6] * r[8])
				- r[2] * (r[4] * r[9] - r[6] * r[7])
				+ r[3] * (r[4] * r[8] - r[5] * r[7])
			assert(near(det, 1, 2e-3), `{stage} {proxy.name} determinant {det}`)
			local rowLength = math.sqrt(r[1] ^ 2 + r[2] ^ 2 + r[3] ^ 2)
			assert(near(rowLength, 1, 2e-3), `{stage} {proxy.name} row length`)
			assert(proxy.size[1] > 0 and proxy.size[2] > 0 and proxy.size[3] > 0, "positive size")
		end
	end
	-- A seat turned 68 degrees about Blender z is turned 68 degrees about the game y axis.
	local seat = ctx.data.stages.campfire.proxies[3]
	eq(seat.name, "COL seat 1", "seat 1")
	assert(near(seat.rot[1], math.cos(math.rad(68)), 1e-3), "seat cos")
	assert(near(math.abs(seat.rot[3]), math.sin(math.rad(68)), 1e-3), "seat yaw")
end)

add("which proxies also stop the camera", function(ctx)
	local count: { [string]: number } = {}
	for _, stage in STAGES do
		for _, proxy in ctx.data.stages[stage].proxies do
			local isShell = proxy.module:match("^wall%-") ~= nil
				or proxy.module:match("^gable%-") ~= nil
				or proxy.module:match("^roof%-") ~= nil
				or proxy.module == "canvas"
			eq(proxy.camera, isShell, `{stage} {proxy.name} camera flag`)
			if proxy.camera then
				count[stage] = (count[stage] or 0) + 1
			end
		end
	end
	eq(count.campfire, nil, "no camera shell at the campfire")
	assert((count.tent or 0) >= 3 and (count.house or 0) >= 20, "tent and house have camera shells")
	local look = ctx.rules.proxyLook({ camera = true })
	assert(look.transparency == 0 and look.hideMesh, "camera shell: visible to the camera, draws nothing")
	look = ctx.rules.proxyLook({ camera = false })
	assert(look.transparency == 1 and not look.hideMesh, "other proxies are invisible")
end)

add("sizes: tolerant, axis order does not matter, garbage fails", function(ctx)
	local rules = ctx.rules
	assert(rules.sizeMatches({ 4.08, 2.49, 2.53 }, { 4.08, 2.53, 2.49 }), "same sizes in another order")
	assert(rules.sizeMatches({ 4.2, 2.6, 2.5 }, { 4.08, 2.53, 2.49 }), "within tolerance")
	assert(not rules.sizeMatches({ 8, 2.6, 2.5 }, { 4.08, 2.53, 2.49 }), "twice as long")
	assert(not rules.sizeMatches({ 0, 2.5, 2.5 }, { 4, 2.5, 2.5 }), "zero")
	assert(not rules.sizeMatches({ 0 / 0, 2.5, 2.5 }, { 4, 2.5, 2.5 }), "nan")
	assert(not rules.sizeMatches("x" :: any, { 4, 2.5, 2.5 }), "not a table")
end)

local function loadedFound(ctx: any, stage: string): { [string]: any }
	local data, found = ctx.data.stages[stage], {}
	for _, module in data.modules do
		found[ctx.rules.moduleName(data, module.name)] = { size = module.extent, count = 1 }
	end
	return found
end

add("verify reports missing, doubled and wrong-sized modules", function(ctx)
	for _, stage in STAGES do
		eq(#ctx.rules.verify(ctx.data.stages[stage], loadedFound(ctx, stage)), 0, stage .. " exact")
	end
	local data = ctx.data.stages.house
	local found = loadedFound(ctx, "house")
	found["Hideout house | MOD chest"] = nil
	found["Hideout house | MOD table"].count = 2
	found["Hideout house | MOD bed"].size = { 1, 1, 1 }
	local problems = ctx.rules.verify(data, found)
	eq(#problems, 3, "three problems")
	local names = table.concat(problems, " | ")
	assert(names:find("MOD chest is missing", 1, true), "names the missing chest")
end)

-- Where the loaded model keeps a point: the asset faces -Z, i.e. it is turned by pi about Y and shifted.
local function loadedPoint(p: { number }, shift: { number }): { number }
	return { -(p[1] - shift[1]), p[2] - shift[2], -(p[3] - shift[3]) }
end

local function centresFor(data: any, shift: { number }): { [string]: { number } }
	local centres: { [string]: { number } } = {}
	for _, module in data.modules do
		centres[module.name] = { 0, 0, 0 }
	end
	centres[data.chest.module] = loadedPoint(data.chest.centre, shift)
	for _, light in data.lights do
		centres[light.module] = loadedPoint(light.position, shift)
	end
	return centres
end

add("align: turns the loaded model by 180 degrees and lands the chest on its contract place", function(ctx)
	for _, stage in STAGES do
		local data = ctx.data.stages[stage]
		local placement, reason = ctx.rules.align(data, centresFor(data, { 10, -2, 4 }))
		assert(placement, stage .. ": " .. tostring(reason))
		assert(near(placement.yaw, math.pi, 1e-9), stage .. " yaw")
		assert(near(placement.offset[1], 10, 1e-6) and near(placement.offset[3], 4, 1e-6), stage .. " offset")
	end
end)

add("align: rejects a model whose lights are far from their points, and a missing module", function(ctx)
	local data = ctx.data.stages.house
	local centres = centresFor(data, { 0, 0, 0 })
	centres.ember[1] += 12
	local placement, reason = ctx.rules.align(data, centres)
	assert(placement == nil and reason and reason:find("light"), "a light 12 studs off fails")
	centres.ember = nil :: any
	placement, reason = ctx.rules.align(data, centres)
	assert(placement == nil and reason and reason:find("ember"), "a missing light module fails")
	centres = centresFor(data, { 0, 0, 0 })
	centres.chest = nil :: any
	placement = ctx.rules.align(data, centres)
	assert(placement == nil, "no chest position fails")
end)

add("align: a model that is not turned is accepted with yaw 0 only when it fits", function(ctx)
	local data = ctx.data.stages.house
	local centres: { [string]: { number } } = {}
	for _, module in data.modules do
		centres[module.name] = { 0, 0, 0 }
	end
	centres.chest = { data.chest.centre[1] - 3, data.chest.centre[2], data.chest.centre[3] + 1 }
	for _, light in data.lights do
		centres[light.module] = { light.position[1] - 3, light.position[2], light.position[3] + 1 }
	end
	local placement = ctx.rules.align(data, centres)
	assert(placement and placement.yaw == 0, "yaw 0 fits an unturned model")
	assert(near(placement.offset[1], 3, 1e-9) and near(placement.offset[3], -1, 1e-9), "offset")
end)

add("canSwap: a late prefab never touches a stale building", function(ctx)
	local ok =
		{ alreadyApplied = false, standing = true, parented = true, ownerPresent = true, stageMatches = true }
	assert(ctx.rules.canSwap(ok), "a standing building takes the models")
	for key, value in
		{
			alreadyApplied = true,
			standing = false,
			parented = false,
			ownerPresent = false,
			stageMatches = false,
		}
	do
		local ctxCopy = table.clone(ok)
		ctxCopy[key] = value
		local allowed, reason = ctx.rules.canSwap(ctxCopy)
		assert(allowed == false and type(reason) == "string", tostring(key) .. " blocks the swap")
	end
end)

add("warnOnce warns once per key", function(ctx)
	local seen = {}
	local warnOnce = ctx.rules.warnOnce(function(text: string)
		table.insert(seen, text)
	end)
	warnOnce("a", "first")
	warnOnce("a", "second")
	warnOnce("b", "third")
	eq(#seen, 2, "two warnings")
	eq(seen[1], "first", "the first text stays")
end)

-- A loaded asset as InsertService returns it: a Model with one MeshPart per module (named as in the asset), the chest
-- and the lights where the contract wants them after a turn of 180 degrees about Y, and a script that must go.
local function fakeAsset(ctx: any, stage: string, options: any?): any
	local Instance, Vector3, CFrame = ctx.roblox.Instance, ctx.roblox.Vector3, ctx.roblox.CFrame
	local data = ctx.data.stages[stage]
	local centres = centresFor(data, { 10, 0, -4 })
	local asset = Instance.new("Model")
	local holder = Instance.new("Model")
	holder.Parent = asset
	Instance.new("Script").Parent = holder
	for _, module in data.modules do
		if options and options.without == module.name then
			continue
		end
		local mesh = Instance.new("MeshPart")
		mesh.Name = ctx.rules.moduleName(data, module.name)
		local scale = if options and options.stretch == module.name then 3 else 1
		mesh.Size = Vector3.new(module.extent[1] * scale, module.extent[2], module.extent[3])
		local at = centres[module.name]
		mesh.CFrame = CFrame.new(at[1], at[2], at[3])
		mesh.Anchored = false
		mesh.CanCollide = true
		mesh.Parent = holder
		if module.flat == nil then
			Instance.new("SurfaceAppearance").Parent = mesh
		end
	end
	return asset
end

local function newLibrary(ctx: any, fetch: (number) -> any): (any, { string })
	local warnings: { string } = {}
	local library = ctx.loadLibrary().new({
		data = ctx.data,
		rules = ctx.rules,
		fetch = fetch,
		spawn = function(fn: any, ...: any)
			fn(...)
		end,
		warn = function(text: string)
			table.insert(warnings, text)
		end,
	})
	return library, warnings
end

add("library: a good asset becomes ready, listeners hear it, scripts are stripped", function(ctx)
	local library, warnings = newLibrary(ctx, function(assetId: number): any
		for stage, data in ctx.data.stages do
			if data.assetId == assetId then
				return fakeAsset(ctx, stage)
			end
		end
		return nil
	end)
	local heard: { string } = {}
	library.onReady(function(stage: string)
		table.insert(heard, stage)
	end)
	eq(library.ready("house"), false, "not ready before start")
	local none, reason = library.instantiate("house", ctx.roblox.Vector3.new(0, 0, 0))
	assert(none == nil and reason == "not ready", "instantiate refuses before it is ready")
	library.start()
	library.start()
	eq(#heard, 3, "each stage once: " .. table.concat(warnings, " | "))
	for _, stage in STAGES do
		eq(library.status(stage), "ready", stage)
	end
end)

add("library: a placed copy is anchored, visual meshes never collide, boxes do", function(ctx)
	local library, warnings = newLibrary(ctx, function(assetId: number): any
		for stage, data in ctx.data.stages do
			if data.assetId == assetId then
				return fakeAsset(ctx, stage)
			end
		end
		return nil
	end)
	library.start()
	assert(library.ready("house"), table.concat(warnings, " | "))
	local origin = ctx.roblox.Vector3.new(100, 5, -40)
	local placed = library.instantiate("house", origin, { skipProxies = { ["COL chest"] = true } })
	assert(placed, "house placed")
	local data = ctx.data.stages.house
	local meshes, boxes, hidden, lights, chest = 0, 0, 0, 0, nil
	for _, instance in placed.instances do
		assert(instance.Parent == nil, "nothing is parented")
		assert(instance:IsA("BasePart"), "parts only")
		assert(instance.Anchored, instance.Name .. " anchored")
		assert(
			#instance:GetDescendants() == 0
				or instance:IsA("MeshPart")
				or instance:FindFirstChildWhichIsA("BlockMesh")
				or instance:FindFirstChildWhichIsA("PointLight"),
			"children"
		)
		if instance:IsA("MeshPart") then
			meshes += 1
			assert(
				not instance.CanCollide and not instance.CanQuery and not instance.CanTouch,
				instance.Name .. " visual only"
			)
			if instance.Name == "Hideout house | MOD chest" then
				chest = instance
			end
			if instance.Name == "Hideout house | MOD glass" then
				assert(instance.Transparency > 0.5, "glass is see-through")
				eq(instance.Material, ctx.roblox.Enum.Material.Glass, "glass material")
			elseif instance.Name == "Hideout house | MOD ember" then
				eq(instance.Material, ctx.roblox.Enum.Material.Neon, "ember is Neon")
			else
				assert(
					instance:FindFirstChildWhichIsA("SurfaceAppearance") ~= nil or instance.Transparency == 0,
					"textures kept"
				)
			end
		elseif instance.Name:find("^Hideout collision ") then
			boxes += 1
			assert(instance.CanCollide and not instance.CastShadow, instance.Name .. " collides")
			if instance:FindFirstChildWhichIsA("BlockMesh") then
				hidden += 1
				eq(instance.Transparency, 0, "camera shell stays visible to the camera")
			else
				eq(instance.Transparency, 1, instance.Name .. " is invisible")
			end
			assert(instance.Name ~= "Hideout collision COL chest", "the chest box is left out")
		else
			lights += 1
			assert(instance:FindFirstChildWhichIsA("PointLight") ~= nil, "light host")
		end
	end
	eq(meshes, #data.modules, "every module placed once")
	eq(boxes, #data.proxies - 1, "every box but the chest")
	eq(#placed.solids, boxes, "solids list")
	assert(hidden > 20, "camera shells carry a BlockMesh")
	eq(lights, #data.lights, "light hosts")
	assert(chest, "chest module placed")
	local want = origin
		+ ctx.roblox.Vector3.new(data.chest.centre[1], data.chest.centre[2], data.chest.centre[3])
	assert((chest.CFrame.Position - want).Magnitude < 0.01, "the chest module lands on its contract place")
	for _, descendant in placed.instances do
		assert(not descendant:IsA("LuaSourceContainer"), "no scripts")
	end
end)

local function readyLibrary(ctx: any): any
	local library, warnings = newLibrary(ctx, function(assetId: number): any
		for stage, data in ctx.data.stages do
			if data.assetId == assetId then
				return fakeAsset(ctx, stage)
			end
		end
		return nil
	end)
	library.start()
	assert(library.ready("house") and library.ready("tent"), table.concat(warnings, " | "))
	return library
end

add("library: yaw turns meshes, boxes and lights about the origin; no yaw is the old placement", function(ctx)
	local Vector3, CFrame = ctx.roblox.Vector3, ctx.roblox.CFrame
	local library = readyLibrary(ctx)
	local origin = Vector3.new(100, 5, -40)
	local plain = library.instantiate("house", origin)
	local zero = library.instantiate("house", origin, { yaw = 0 })
	local turned = library.instantiate("house", origin, { yaw = math.pi / 2 })
	eq(#plain.instances, #zero.instances, "same count")
	eq(#turned.instances, #plain.instances, "same count when turned")
	local turnAbout = CFrame.new(origin) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.new(origin):Inverse()
	for i, instance in plain.instances do
		assert(
			(zero.instances[i].CFrame.Position - instance.CFrame.Position).Magnitude < 1e-4,
			instance.Name .. " is where it was without yaw"
		)
		local want = turnAbout * instance.CFrame
		local got = turned.instances[i].CFrame
		assert((got.Position - want.Position).Magnitude < 1e-3, instance.Name .. " turned about the origin")
		assert((got.LookVector - want.LookVector).Magnitude < 1e-4, instance.Name .. " turned in place")
	end
	local want = origin + Vector3.new(15, 2.65, -15.5)
	local chest
	for _, instance in turned.instances do
		if instance.Name == "Hideout house | MOD chest" then
			chest = instance
		end
	end
	local rx = 15 * math.cos(math.pi / 2) + -15.5 * math.sin(math.pi / 2)
	local rz = -15 * math.sin(math.pi / 2) + -15.5 * math.cos(math.pi / 2)
	assert(
		(chest.CFrame.Position - Vector3.new(origin.X + rx, want.Y, origin.Z + rz)).Magnitude < 1e-3,
		"the chest module turns with the house"
	)
end)

add("library: skipModules leaves a module and its boxes out, everything else stays", function(ctx)
	local library = readyLibrary(ctx)
	local origin = ctx.roblox.Vector3.new(0, 0, 0)
	for _, stage in STAGES do
		local data = ctx.data.stages[stage]
		local all = library.instantiate(stage, origin)
		local scenery = library.instantiate(stage, origin, {
			skipModules = { chest = true },
			skipProxies = { ["COL chest"] = true },
		})
		local boxesOfChest = 0
		for _, proxy in data.proxies do
			if proxy.module == "chest" then
				boxesOfChest += 1
			end
		end
		eq(
			#scenery.instances,
			#all.instances - 1 - boxesOfChest,
			stage .. ": the chest mesh and its box are gone"
		)
		eq(#scenery.solids, #all.solids - boxesOfChest, stage .. " solids")
		for _, instance in scenery.instances do
			assert(not instance.Name:find("MOD chest$"), "no chest mesh")
			assert(instance.Name ~= "Hideout collision COL chest", "no chest box")
		end
		-- only the module option, without the box name: the boxes of that module still go
		local byModule = library.instantiate(stage, origin, { skipModules = { chest = true } })
		eq(#byModule.solids, #scenery.solids, stage .. ": boxes of a skipped module are left out")
		eq(
			#library.instantiate(stage, origin, { skipModules = {} }).instances,
			#all.instances,
			"empty option"
		)
	end
end)

add("library: load failure, missing module and wrong size keep the Parts and warn once", function(ctx)
	local mode = "nil"
	local library, warnings = newLibrary(ctx, function(assetId: number): any
		if mode == "nil" then
			return nil
		end
		for stage, data in ctx.data.stages do
			if data.assetId == assetId then
				return fakeAsset(
					ctx,
					stage,
					if mode == "missing" then { without = "chest" } else { stretch = "table" }
				)
			end
		end
		return nil
	end)
	library.start()
	for _, stage in STAGES do
		eq(library.status(stage), "failed", stage .. " failed")
		eq(library.ready(stage), false, stage .. " not ready")
	end
	eq(#warnings, 3, "one warning per stage")
	assert(library.instantiate("tent", ctx.roblox.Vector3.new(0, 0, 0)) == nil, "no copy of a failed stage")

	for _, bad in { "missing", "stretched" } do
		mode = bad
		local second, seen = newLibrary(ctx, function(assetId: number): any
			for stage, data in ctx.data.stages do
				if data.assetId == assetId then
					return fakeAsset(
						ctx,
						stage,
						if bad == "missing" then { without = "chest" } else { stretch = "chest" }
					)
				end
			end
			return nil
		end)
		second.start()
		for _, stage in STAGES do
			eq(second.status(stage), "failed", `{stage} {bad}`)
		end
		eq(#seen, 3, bad .. " warnings")
		assert(seen[1]:find("Parts stay", 1, true), "the warning says what happens")
	end
end)

add("library: an asset that raises or arrives after stop() changes nothing", function(ctx)
	local library, warnings = newLibrary(ctx, function(): any
		error("boom")
	end)
	library.start()
	eq(library.status("campfire"), "failed", "raised")
	eq(#warnings, 3, "one warning each")
	local destroyed = 0
	local lateLibrary
	lateLibrary = newLibrary(ctx, function(): any
		lateLibrary.stop()
		local asset = fakeAsset(ctx, "campfire")
		asset.Destroying:Connect(function()
			destroyed += 1
		end)
		return asset
	end)
	lateLibrary.start()
	eq(lateLibrary.ready("campfire"), false, "a result after stop() is not used")
end)

add("the builder swaps only a building that still stands (wiring is checked in the source)", function(ctx)
	local source = ctx.read("src/server/HideoutBuilder.luau")
	for _, needle in
		{
			"canSwap",
			"building.recipeParts",
			"GetPartBoundsInBox",
			"part.Transparency = 1",
			"disconnectModels",
			"if prefab ~= nil and not def.stash then",
		}
	do
		assert(source:find(needle, 1, true), "HideoutBuilder lacks: " .. needle)
	end
	local settlement = ctx.read("src/server/EldoriaSettlement.server.luau")
	local gate = settlement:find("settlementChest", 1, true)
	local start = settlement:find("hideoutModels.start()", 1, true)
	assert(gate and start and gate < start, "models start after the realm early return")
	assert(settlement:find("models = hideoutModels", 1, true), "the builder gets the library")
	local figure = ctx.read("src/server/FigureLibrary.luau")
	assert(figure:find("FigureLibrary.loadAsset = loadAsset", 1, true), "loadAsset is shared")
end)

return cases
