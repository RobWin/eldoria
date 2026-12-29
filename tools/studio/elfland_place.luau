--[[
	Eldoria - places the elf landscape kit pack and the test city baum2 (Studio tool for Edit mode, NOT shipped, not mapped
	in any project file). tools/gen/elfland_pack.py turns it into snippets that install it as
	ServerStorage.ElflandPack_Tool with its data in ServerStorage.ElflandPack_Data. Every step is one separate call:

	  local E = require(game.ServerStorage.ElflandPack_Tool:Clone())
	  return E.probe()             read only: what stands in the area, ground heights, ground under every pad
	  return E.prepare(ASSET_ID)   loads the pack -> ServerStorage.ElflandPack_Templates, checks sizes, offsets and the yaw
	  return E.test()              workspace.ElflandPack_Test: three lopsided modules with visible colliders, ray verdict
	  return E.place()             workspace.ElflandPack_City: one model with PrimaryPart
	  return E.remove()            deletes city, test and templates; E.remove({ data = true }) also tool and data

	prepare also takes a Model that is already loaded. Options (table, last argument): x, z (area centre), half, step,
	yaw (degrees, see IMPORT_YAW), anchorY (instead of the highest measured ground), ground = "stage" (flat stage at anchorY, which is then required),
		ground = "all" (parts count as ground;
	default: terrain, parts only where there is no terrain). Every step returns its report as text.
	Only instances with the attribute ElflandPack are ever deleted. Comments must stand on their own line (pack script).
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local CENTRE_X, CENTRE_Z, HALF, STEP = -6000, 1500, 300, 10
-- Loaded meshes stand turned by 180 degrees about Y (assets/catalog/roblox-model-ids-toyorc.md).
local IMPORT_YAW = 180
local SIZE_TOLERANCE, OFFSET_TOLERANCE = 0.1, 0.1
local MARK = "ElflandPack"
local CITY, TEST, TEMPLATES = "ElflandPack_City", "ElflandPack_Test", "ElflandPack_Templates"
local DATA, TOOL = "ElflandPack_Data", "ElflandPack_Tool"
local SUFFIX = { [0] = "", "_Neon", "_Water" }
local TOP, DEPTH = 4000, 8000

-- data ----------------------------------------------------------------------------------------------------------------
function M.decode(text)
	local head, stream = text:match("^ELF1|([^|]*)|(.*)$")
	assert(head, "data does not start with ELF1")
	local value, digits = {}, 0
	for c = 33, 126 do
		if not string.find("\"'\\[]`", string.char(c), 1, true) then
			value[c] = digits
			digits += 1
		end
	end
	local at = 1
	local function u()
		local n, scale = 0, 1
		while true do
			local d = assert(value[stream:byte(at)], "data ends early or holds a foreign character")
			at += 1
			if d < 44 then
				return n + d * scale
			end
			n += (d - 44) * scale
			scale *= 44
		end
	end
	local function s()
		local n = u()
		return if n % 2 == 0 then n / 2 else -(n + 1) / 2
	end
	local function v3(f)
		local x, y, z = f(), f(), f()
		return Vector3.new(x / 1000, y / 1000, z / 1000)
	end
	local data = { modules = {}, meshes = {}, pads = {}, items = {} }
	for name in head:gmatch("[^,]+") do
		table.insert(data.modules, { name = name, meshes = {}, colliders = {} })
	end
	for _ = 1, u() do
		local module = data.modules[u() + 1]
		local suffix = SUFFIX[u()]
		local mesh = { name = "elfland_" .. module.name:gsub("%-", "_") .. suffix, suffix = suffix, offset = v3(s), size = v3(u), triangles = u() }
		table.insert(module.meshes, mesh)
		table.insert(data.meshes, mesh)
	end
	for _ = 1, u() do
		local module = data.modules[u() + 1]
		table.insert(module.colliders, { kind = u(), center = v3(s), size = v3(u), yaw = s() / 1000, rotX = s() / 1000, walkable = u() == 1 })
	end
	for _ = 1, u() do
		table.insert(data.pads, { x = s() / 1000, y = s() / 1000, radius = u() / 1000, z = s() / 1000 })
	end
	data.rect = { x0 = s() / 1000, y0 = s() / 1000, x1 = s() / 1000, y1 = s() / 1000 }
	for _ = 1, u() do
		local module, flag = data.modules[u() + 1], u()
		local scale, turn = if u() == 1 then 1000 else 1, if u() == 1 then 90 else 1 / 1000
		local x, y, z = 0, 0, 0
		for _ = 1, u() do
			x += s()
			y += s()
			z += s()
			table.insert(data.items, { module = module, flag = flag, x = x / scale, y = y / scale, z = z / scale, yaw = u() * turn })
		end
	end
	assert(at == #stream + 1, "data is longer than expected")
	return data
end

local function loadData()
	local folder = assert(ServerStorage:FindFirstChild(DATA), DATA .. " is missing: run the snippets first")
	return M.decode(assert(folder:FindFirstChild("data"), "the install snippet did not run").Value)
end

-- helpers -------------------------------------------------------------------------------------------------------------
local function options(opts)
	opts = opts or {}
	return {
		x = opts.x or CENTRE_X,
		z = opts.z or CENTRE_Z,
		half = opts.half or HALF,
		step = opts.step or STEP,
		yaw = opts.yaw or IMPORT_YAW,
		anchorY = opts.anchorY,
		ground = opts.ground or "terrain",
	}
end

local function mine(parent, name)
	for _, child in parent:GetChildren() do
		if child.Name == name and child:GetAttribute(MARK) then
			return child
		end
	end
	return nil
end

local function make(class, name, parent)
	local inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end

-- Height of the ground at world x, z (or nil) and what was hit. Our own models never count.
local function groundReader(o)
	local terrain, other = RaycastParams.new(), RaycastParams.new()
	terrain.FilterType = Enum.RaycastFilterType.Include
	terrain.FilterDescendantsInstances = { workspace.Terrain }
	terrain.IgnoreWater = true
	other.FilterType = Enum.RaycastFilterType.Exclude
	local own = {}
	for _, name in { CITY, TEST } do
		local model = mine(workspace, name)
		if model then
			table.insert(own, model)
		end
	end
	other.FilterDescendantsInstances = own
	other.IgnoreWater = true
	return function(x, z)
		local from, along = Vector3.new(x, TOP, z), Vector3.new(0, -DEPTH, 0)
		-- "stage": a flat test stage at anchorY (for hilly terrain); the stage floor Part is added by hand
		if o.ground == "stage" then
			return o.anchorY, "part"
		end
		local hit = o.ground ~= "all" and workspace:Raycast(from, along, terrain)
		if hit then
			return hit.Position.Y, "terrain"
		end
		hit = workspace:Raycast(from, along, other)
		if hit then
			return hit.Position.Y, if hit.Instance == workspace.Terrain then "terrain" else "part"
		end
		return nil, "none"
	end
end

local function scan(ground, x0, z0, x1, z1, step)
	local r = { low = math.huge, high = -math.huge, sum = 0, terrain = 0, part = 0, none = 0 }
	local nx, nz = math.max(1, math.ceil((x1 - x0) / step)), math.max(1, math.ceil((z1 - z0) / step))
	for i = 0, nx do
		for k = 0, nz do
			local x, z = x0 + (x1 - x0) * i / nx, z0 + (z1 - z0) * k / nz
			local y, kind = ground(x, z)
			r[kind] += 1
			if y then
				r.sum += y
				if y < r.low then
					r.low, r.lowX, r.lowZ = y, x, z
				end
				if y > r.high then
					r.high, r.highX, r.highZ = y, x, z
				end
			end
		end
	end
	r.hits = r.terrain + r.part
	return r
end

-- Lowest and highest ground below a round pad: centre and rings every 5 studs or less, the rim included.
local function padGround(ground, x, z, radius)
	local low, high = math.huge, -math.huge
	local rings = math.ceil(radius / 5)
	for ring = 0, rings do
		local r = radius * ring / rings
		local count = math.max(1, math.ceil(2 * math.pi * r / 5))
		for k = 1, count do
			local a = 2 * math.pi * k / count
			local y = ground(x + r * math.cos(a), z + r * math.sin(a))
			if y then
				low, high = math.min(low, y), math.max(high, y)
			end
		end
	end
	return low, high
end

local function cityScan(data, o, ground)
	local r = data.rect
	return scan(ground, o.x + r.x0, o.z - r.y1, o.x + r.x1, o.z - r.y0, o.step)
end

local function describe(label, r)
	if r.hits == 0 then
		return label .. ": NO GROUND"
	end
	return string.format(
		"%s: low %.2f at %.0f/%.0f, high %.2f at %.0f/%.0f, mean %.2f; samples on terrain %d, on parts %d, without ground %d",
		label,
		r.low,
		r.lowX,
		r.lowZ,
		r.high,
		r.highX,
		r.highZ,
		r.sum / r.hits,
		r.terrain,
		r.part,
		r.none
	)
end

local function itemFrame(root, x, y, z, yaw)
	return root * CFrame.new(x, z, -y) * CFrame.Angles(0, math.rad(yaw), 0)
end

local function solid(class, name, size, cframe, parent)
	local part = Instance.new(class)
	part.Name = name
	part.Anchored = true
	part.CanCollide = true
	part.Size = size
	part.CFrame = cframe
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- A Roblox cylinder lies along X, so an upright one is turned about Z.
local function cylinder(name, height, diameter, cframe, parent)
	local part = solid("Part", name, Vector3.new(height, diameter, diameter), cframe * CFrame.Angles(0, 0, math.pi / 2), parent)
	part.Shape = Enum.PartType.Cylinder
	return part
end

local function addColliders(module, frame, parent, transparency)
	for _, c in module.colliders do
		local cf = frame * CFrame.new(c.center) * CFrame.Angles(0, math.rad(c.yaw), 0) * CFrame.Angles(math.rad(c.rotX), 0, 0)
		local name = "COL " .. module.name
		local part
		if c.kind == 2 then
			part = cylinder(name, c.size.Y, c.size.X, cf, parent)
		elseif c.kind == 1 then
			-- WedgePart is high at +Z, the module at -Z.
			part = solid("WedgePart", name, c.size, cf * CFrame.Angles(0, math.pi, 0), parent)
		else
			part = solid("Part", name, c.size, cf, parent)
		end
		part.Transparency = transparency
		part.CastShadow = false
	end
	return #module.colliders
end

local function addMeshes(module, frame, parent, templates)
	local parts = {}
	for _, mesh in module.meshes do
		local part = templates[mesh.name]:Clone()
		part.CFrame = frame * CFrame.new(mesh.offset) * templates[mesh.name].CFrame.Rotation
		part.Parent = parent
		table.insert(parts, part)
	end
	return parts
end

local function findTemplates(data)
	local folder = assert(mine(ServerStorage, TEMPLATES), "run prepare first")
	local templates = {}
	for _, mesh in data.meshes do
		templates[mesh.name] = assert(folder:FindFirstChild(mesh.name), "template missing: " .. mesh.name)
	end
	return templates
end

local function newModel(name, cframe)
	local model = Instance.new("Model")
	model.Name = name
	model:SetAttribute(MARK, true)
	local root = solid("Part", "Root", Vector3.new(1, 1, 1), cframe, model)
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	model.PrimaryPart = root
	return model
end

-- a) probe ------------------------------------------------------------------------------------------------------------
function M.probe(opts)
	local o, data = options(opts), loadData()
	local ground = groundReader(o)
	local out = { string.format("area centre %.0f/%.0f, half size %.0f", o.x, o.z, o.half) }
	local params = OverlapParams.new()
	params.MaxParts = 20000
	local size = Vector3.new(2 * o.half, DEPTH, 2 * o.half)
	local parts = workspace:GetPartBoundsInBox(CFrame.new(o.x, 0, o.z), size, params)
	local owners, order = {}, {}
	for _, part in parts do
		local top = part
		while top.Parent and top.Parent ~= workspace do
			top = top.Parent
		end
		if top ~= workspace.Terrain then
			if not owners[top] then
				owners[top] = 0
				table.insert(order, top)
			end
			owners[top] += 1
		end
	end
	table.sort(order, function(a, b)
		return owners[a] > owners[b]
	end)
	table.insert(out, string.format("parts in the area: %d below %d children of workspace", #parts, #order))
	for k = 1, math.min(#order, 25) do
		table.insert(out, string.format("  %s (%s): %d", order[k].Name, order[k].ClassName, owners[order[k]]))
	end
	table.insert(out, describe("ground, whole area", scan(ground, o.x - o.half, o.z - o.half, o.x + o.half, o.z + o.half, o.step)))
	local city = cityScan(data, o, ground)
	table.insert(out, describe("ground, city and row", city))
	if city.hits > 0 then
		local base = o.anchorY or city.high
		table.insert(out, string.format("layout z = 0 would be at Y %.2f; pads (top, ground low / high):", base))
		for k, pad in data.pads do
			local low, high = padGround(ground, o.x + pad.x, o.z - pad.y, pad.radius)
			table.insert(out, string.format("  %d: %.2f, %.2f / %.2f", k, base + pad.z, low, high))
		end
	end
	return table.concat(out, "\n")
end

-- b) templates --------------------------------------------------------------------------------------------------------
local function fetch(id)
	local errors = {}
	for _, way in { { "AssetService", "LoadAssetAsync" }, { "InsertService", "LoadAsset" } } do
		local ok, result = pcall(function()
			local service = game:GetService(way[1])
			return service[way[2]](service, id)
		end)
		if ok and result then
			return result
		end
		table.insert(errors, way[1] .. ": " .. tostring(result))
	end
	error("the pack did not load. " .. table.concat(errors, " | "))
end

local function plain(name)
	return (name:lower():gsub("[^%w]+", "_"))
end

function M.prepare(pack, opts)
	local o, data = options(opts), loadData()
	assert(not ServerStorage:FindFirstChild(TEMPLATES), TEMPLATES .. " exists: run remove first")
	local loaded = if typeof(pack) == "Instance" then pack else fetch(assert(tonumber(pack), "asset id or Model expected"))
	local found, extra, meshCount = {}, {}, 0
	local wanted = {}
	for _, mesh in data.meshes do
		wanted[plain(mesh.name)] = mesh.name
	end
	for _, part in loaded:GetDescendants() do
		if part:IsA("BasePart") then
			meshCount += 1
			local name = wanted[plain(part.Name)] or wanted[plain(part.Parent.Name)]
			if name and not found[name] then
				found[name] = part
			else
				table.insert(extra, part.Name)
			end
		end
	end
	-- A loaded asset is a container Model around the pack: the turn is measured from the inner model.
	local inner = loaded
	while #inner:GetChildren() == 1 and inner:GetChildren()[1]:IsA("Model") do
		inner = inner:GetChildren()[1]
	end
	local toPack = if inner:IsA("Model") then inner:GetPivot().Rotation:Inverse() else CFrame.new()
	local fix = CFrame.Angles(0, math.rad(o.yaw), 0)
	local out, bad = { string.format("%d parts loaded, %d meshes expected", meshCount, #data.meshes) }, 0
	local folder = Instance.new("Folder")
	folder.Name = TEMPLATES
	folder:SetAttribute(MARK, true)
	for _, mesh in data.meshes do
		local part = found[mesh.name]
		if not part then
			bad += 1
			table.insert(out, "MISSING " .. mesh.name)
			continue
		end
		local rotation = fix * toPack * part.CFrame.Rotation
		local x, y, z = rotation.XVector, rotation.YVector, rotation.ZVector
		local s = part.Size
		local size = Vector3.new(
			math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z,
			math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z,
			math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z
		)
		local d = size - mesh.size
		if math.max(math.abs(d.X), math.abs(d.Y), math.abs(d.Z)) > SIZE_TOLERANCE then
			bad += 1
			table.insert(out, string.format("SIZE %s: %s, manifest %s", mesh.name, tostring(size), tostring(mesh.size)))
		end
		local template = part:Clone()
		template:ClearAllChildren()
		template.Name = mesh.name
		template.CFrame = rotation
		template.Color = Color3.new(1, 1, 1)
		template.Anchored = true
		template.CanCollide = false
		template.CanTouch = false
		template.CanQuery = false
		if mesh.suffix == "_Neon" then
			template.Material = Enum.Material.Neon
		elseif mesh.suffix == "_Water" then
			template.Transparency = 0.4
		end
		template.Parent = folder
	end
	for _, name in extra do
		table.insert(out, "UNEXPECTED " .. name)
	end
	-- Where the meshes stand relative to each other shows which turn the import made.
	local best, bestYaw, atYaw = math.huge, 0, math.huge
	for _, yaw in { 0, 90, 180, 270, o.yaw } do
		local turn, sum, n = CFrame.Angles(0, math.rad(yaw), 0), Vector3.zero, 0
		local shifts = {}
		for _, mesh in data.meshes do
			if found[mesh.name] then
				local shift = turn * (toPack * found[mesh.name].CFrame.Position) - mesh.offset
				table.insert(shifts, shift)
				sum += shift
				n += 1
			end
		end
		local worst = if n == 0 then math.huge else 0
		for _, shift in shifts do
			worst = math.max(worst, (shift - sum / n).Magnitude)
		end
		if worst < best then
			best, bestYaw = worst, yaw
		end
		if yaw == o.yaw then
			atYaw = worst
		end
	end
	table.insert(out, string.format("offsets: yaw %g leaves %.3f studs, best is yaw %g with %.3f", o.yaw, atYaw, bestYaw, best))
	if atYaw > OFFSET_TOLERANCE then
		bad += 1
		table.insert(out, if best <= OFFSET_TOLERANCE then "YAW: run remove, then prepare(id, { yaw = " .. bestYaw .. " })" else "OFFSETS do not match the manifest")
	end
	folder.Parent = ServerStorage
	if typeof(pack) ~= "Instance" then
		loaded:Destroy()
	end
	table.insert(out, if bad == 0 then "OK: templates ready" else bad .. " MISMATCHES, templates kept for inspection")
	return table.concat(out, "\n")
end

-- test placement ------------------------------------------------------------------------------------------------------
-- One set per pack; the first module is ray checked: it must be higher at module +y = far than at y = near.
local TESTS = {
	{ "stair-straight", "platform-ring-quarter", "bridge-portal", what = "stair", x = 0, near = 2, far = 14 },
	{ "waterfall-rim", "bridge-wood-arched-32", "path-curve-90", what = "waterfall rim", x = 1.6, near = -8.6, far = 7.2 },
}
function M.test(opts)
	local o, data = options(opts), loadData()
	local templates = findTemplates(data)
	assert(not workspace:FindFirstChild(TEST), TEST .. " exists: run remove first")
	local area = scan(groundReader(o), o.x - 50, o.z - 30, o.x + 50, o.z + 30, o.step)
	assert(o.anchorY or area.hits > 0, "no ground at the test spot")
	local root = CFrame.new(o.x, (o.anchorY or area.high) + 1, o.z)
	local model = newModel(TEST, root)
	local stair, set
	for _, candidate in TESTS do
		for _, module in data.modules do
			if module.name == candidate[1] then
				set = candidate
			end
		end
	end
	assert(set, "this pack holds no module to test")
	for k, name in ipairs(set) do
		for _, module in data.modules do
			if module.name == name then
				local frame = root * CFrame.new((k - 2) * 40, 2, 0)
				local parts = addMeshes(module, frame, model, templates)
				addColliders(module, frame, model, 0.6)
				if k == 1 then
					stair = { part = parts[1], frame = frame }
				end
			end
		end
	end
	model.Parent = workspace
	stair.part.CanQuery = true
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { stair.part }
	local function height(along)
		local from = stair.frame * Vector3.new(set.x, 30, -along)
		local hit = workspace:Raycast(from, Vector3.new(0, -60, 0), params)
		return hit and hit.Position.Y - stair.frame.Position.Y or nil
	end
	local low, high = height(set.near), height(set.far)
	local verdict = "NO RAY HIT, look at it: the " .. set.what .. " must rise like its transparent colliders"
	if low and high then
		verdict = if high > low + 3 then "OK: the " .. set.what .. " rises the right way" else "WRONG WAY: change the yaw"
	end
	return string.format("%s placed at Y %.2f; %s height %s near the low end, %s near the high end. %s", TEST, root.Position.Y, set.what, tostring(low), tostring(high), verdict)
end

-- c) place ------------------------------------------------------------------------------------------------------------
function M.place(opts)
	local o, data = options(opts), loadData()
	local templates = findTemplates(data)
	assert(not workspace:FindFirstChild(CITY), CITY .. " exists: run remove first")
	local ground = groundReader(o)
	local area = cityScan(data, o, ground)
	assert(area.hits > 0, "no ground below the city")
	local base = o.anchorY or area.high
	-- The scan is a grid: a pad may hide a higher spot between its points.
	local pads = {}
	for k, pad in data.pads do
		local low, high = padGround(ground, o.x + pad.x, o.z - pad.y, pad.radius)
		assert(low < math.huge, "no ground below pad " .. k)
		pads[k] = { low = low, high = high }
		if not o.anchorY then
			base = math.max(base, high)
		end
	end
	local root = CFrame.new(o.x, base, o.z)
	local model = newModel(CITY, root)
	local visuals, colliders = make("Folder", "Visuals", model), make("Folder", "Colliders", model)
	local plinths, row = make("Folder", "Plinths", model), make("Folder", "UnusedModules", model)
	local out = { describe("ground", area), string.format("layout z = 0 at Y %.2f", base) }
	for k, pad in data.pads do
		local top, low = base + pad.z, pads[k].low
		if top - low > 0.05 then
			local centre = CFrame.new(o.x + pad.x, (top + low) / 2, o.z - pad.y)
			local part = cylinder("Plinth " .. k, top - low, 2 * pad.radius, centre, plinths)
			part.Color = Color3.fromRGB(96, 78, 58)
			part.Material = Enum.Material.Ground
		end
		table.insert(out, string.format("pad %d: top %.2f, ground %.2f to %.2f", k, top, low, pads[k].high))
	end
	-- Height above layout zero of ground or plinth top at a layout point.
	local function seat(x, y)
		local height = ground(o.x + x, o.z - y)
		local z = height and height - base
		for _, pad in data.pads do
			if (x - pad.x) ^ 2 + (y - pad.y) ^ 2 <= pad.radius ^ 2 then
				z = math.max(z or -math.huge, pad.z)
			end
		end
		return z
	end
	local meshes, shapes, floating = 0, 0, 0
	for _, item in data.items do
		local z, parent, solids = item.z, visuals, colliders
		if item.flag == 1 then
			z = seat(item.x, item.y)
		elseif item.flag == 2 then
			parent, solids = row, row
			local bottom, x0, x1, z0, z1 = math.huge, math.huge, -math.huge, math.huge, -math.huge
			for _, mesh in item.module.meshes do
				local a, b = mesh.offset - mesh.size / 2, mesh.offset + mesh.size / 2
				bottom = math.min(bottom, a.Y)
				x0, x1, z0, z1 = math.min(x0, a.X), math.max(x1, b.X), math.min(z0, a.Z), math.max(z1, b.Z)
			end
			z = nil
			for _, at in { { x0, z0 }, { x0, z1 }, { x1, z0 }, { x1, z1 }, { (x0 + x1) / 2, (z0 + z1) / 2 } } do
				local height = seat(item.x + at[1], item.y - at[2])
				if height then
					z = math.max(z or -math.huge, height - bottom)
				end
			end
		end
		if not z then
			floating += 1
			z = item.z
		end
		local frame = itemFrame(root, item.x, item.y, z, item.yaw)
		meshes += #addMeshes(item.module, frame, parent, templates)
		shapes += addColliders(item.module, frame, solids, 1)
	end
	model.Parent = workspace
	table.insert(out, string.format("%d modules: %d meshes, %d colliders, %d plinths", #data.items, meshes, shapes, #plinths:GetChildren()))
	if floating > 0 then
		table.insert(out, floating .. " loose modules found NO GROUND and stand at their planned height")
	end
	return table.concat(out, "\n")
end

-- d) remove -----------------------------------------------------------------------------------------------------------
function M.remove(opts)
	local out = {}
	local list = { { workspace, CITY }, { workspace, TEST }, { ServerStorage, TEMPLATES } }
	if opts and opts.data then
		table.insert(list, { ServerStorage, DATA })
		table.insert(list, { ServerStorage, TOOL })
	end
	for _, entry in list do
		local inst = mine(entry[1], entry[2])
		while inst do
			inst:Destroy()
			table.insert(out, entry[2])
			inst = mine(entry[1], entry[2])
		end
	end
	return "removed: " .. (if #out > 0 then table.concat(out, ", ") else "nothing")
end

return M
