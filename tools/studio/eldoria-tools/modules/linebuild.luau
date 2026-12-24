-- Eldoria tools module: Zäune und Mauern (fences and walls along a path)
-- plan() is pure and deterministic per seed (plain Luau, no Roblox datatypes); apply()/remove() write into the
-- place. Self-contained on purpose: helpers are duplicated across the modules, no requires.

-- Seeded xorshift32 on plain arithmetic: identical numbers in Lune and in Studio.
local function newRng(seed)
	local state = bit32.bxor(math.floor(seed) % 4294967296, 0x9E3779B9)
	if state == 0 then
		state = 0x2545F491
	end
	local function raw()
		state = bit32.bxor(state, bit32.lshift(state, 13))
		state = bit32.bxor(state, bit32.rshift(state, 17))
		state = bit32.bxor(state, bit32.lshift(state, 5))
		return state
	end
	for _ = 1, 16 do
		raw()
	end
	local rng = {}
	function rng.float()
		return raw() / 4294967296
	end
	function rng.range(a, b)
		return a + (b - a) * raw() / 4294967296
	end
	function rng.int(n)
		return math.floor(raw() / 4294967296 * n) + 1
	end
	return rng
end

local function finite(n)
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- Missing or invalid values fall back to the default, numbers are clamped.
local function resolveParams(defs, params)
	local source = if type(params) == "table" then params else {}
	local out = {}
	for _, def in defs do
		local value = source[def.key]
		if def.type == "number" then
			if not finite(value) then
				value = def.default
			end
			if def.min ~= nil then
				value = math.max(value, def.min)
			end
			if def.max ~= nil then
				value = math.min(value, def.max)
			end
		elseif def.type == "boolean" then
			if type(value) ~= "boolean" then
				value = def.default
			end
		elseif def.options == nil or not table.find(def.options, value) then
			value = def.default
		end
		out[def.key] = value
	end
	return out
end

local function checkPoints(input, key, minCount, label)
	if type(input) ~= "table" or type(input[key]) ~= "table" then
		error("Eingabe fehlt: " .. label, 0)
	end
	local list = input[key]
	if #list < minCount then
		error("Zu wenige Punkte: " .. label, 0)
	end
	for i, pt in list do
		if type(pt) ~= "table" or not finite(pt.x) or not finite(pt.z) then
			error("Ungültiger Punkt Nr. " .. i .. " (x und z müssen endliche Zahlen sein).", 0)
		end
	end
	return list
end

local function heightAt(sampleHeight, x, z)
	local ok, h = pcall(sampleHeight, x, z)
	if ok and finite(h) then
		return h
	end
	return nil
end

local ID = "linebuild"

-- Catalog: current Model ids from assets/catalog/models/<id>.json, sizes (W, D, H studs) from assets/specs.
-- The long axis of every piece is its width (16 studs for the fences, about 16 for the ruin wall).
local CATALOG = {
	{
		id = "env-greenvale-fence-wood",
		assetIds = { 113484080560627 },
		width = 16,
		depth = 1.01,
		height = 4.93,
		kind = "fence",
		sink = 0.2,
	},
	{
		id = "env-greenvale-fence-rail",
		assetIds = { 74552763285318 },
		width = 16,
		depth = 0.8,
		height = 3.93,
		kind = "fence",
		sink = 0.2,
	},
	{
		id = "env-greenvale-wall-ruin",
		assetIds = { 126178886567925 },
		width = 15.91,
		depth = 3.74,
		height = 4.41,
		kind = "fence",
		sink = 0.2,
	},
	{
		id = "env-ashlands-bone-spike-fence",
		assetIds = { 80862018296224 },
		width = 16.05,
		depth = 3.95,
		height = 8.76,
		kind = "fence",
		sink = 0.2,
	},
	{
		id = "env-greenvale-fence-broken",
		assetIds = { 80415783360713 },
		width = 15.79,
		depth = 2.32,
		height = 4.38,
		kind = "fence",
		sink = 0.2,
	},
}

local BY_ID = {}
for _, entry in CATALOG do
	BY_ID[entry.id] = entry
end

local STYLE_IDS = {
	["Holzzaun"] = "env-greenvale-fence-wood",
	["Geländerzaun"] = "env-greenvale-fence-rail",
	["Zerfallene Mauer"] = "env-greenvale-wall-ruin",
	["Knochenzaun"] = "env-ashlands-bone-spike-fence",
}
local BROKEN_ID = "env-greenvale-fence-broken"
local STEEP_DEGREES = 35

local PARAMS = {
	{ key = "seed", label = "Zufallswert (Seed)", type = "number", default = 1, min = 0, max = 2147483647 },
	{
		key = "style",
		label = "Stil",
		type = "choice",
		default = "Holzzaun",
		options = { "Holzzaun", "Geländerzaun", "Zerfallene Mauer", "Knochenzaun" },
	},
	{
		key = "brokenShare",
		label = "Anteil kaputt (nur Holzzaun)",
		type = "number",
		default = 0.15,
		min = 0,
		max = 1,
	},
	{ key = "budget", label = "Budget (max. Segmente)", type = "number", default = 300, min = 1, max = 2000 },
}

local function planFor(params, input, sampleHeight)
	local p = resolveParams(PARAMS, params)
	local path = checkPoints(input, "path", 2, "ein Pfad mit mindestens 2 Punkten wird erwartet.")
	if type(sampleHeight) ~= "function" then
		error("Höhenfunktion fehlt.", 0)
	end
	local rng = newRng(p.seed)
	local main = BY_ID[STYLE_IDS[p.style]]
	local items = {}
	local stats = {
		segments = 0,
		legs = #path - 1,
		skippedShort = 0,
		skippedHeight = 0,
		steep = 0,
		budgetCapped = false,
	}

	for i = 1, #path - 1 do
		local a, b = path[i], path[i + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local legLen = math.sqrt(dx * dx + dz * dz)
		if legLen < 2 then
			stats.skippedShort += 1
			continue
		end
		local n = math.max(1, math.floor(legLen / main.width + 0.5))
		for k = 0, n - 1 do
			if #items >= p.budget then
				stats.budgetCapped = true
				break
			end
			local x0, z0 = a.x + dx * k / n, a.z + dz * k / n
			local x1 = if k + 1 == n then b.x else a.x + dx * (k + 1) / n
			local z1 = if k + 1 == n then b.z else a.z + dz * (k + 1) / n
			local y0, y1 = heightAt(sampleHeight, x0, z0), heightAt(sampleHeight, x1, z1)
			local id = main.id
			if p.style == "Holzzaun" and rng.float() < p.brokenShare then
				id = BROKEN_ID
			end
			if y0 == nil or y1 == nil then
				stats.skippedHeight += 1
			else
				local segLen = legLen / n
				if math.deg(math.atan2(math.abs(y1 - y0), segLen)) > STEEP_DEGREES then
					stats.steep += 1
				end
				table.insert(
					items,
					{ id = id, a = { x = x0, y = y0, z = z0 }, b = { x = x1, y = y1, z = z1 } }
				)
			end
		end
	end
	stats.segments = #items
	return { seed = p.seed, style = p.style, items = items, stats = stats }
end

-- ---------------------------------------------------------------------------------------------------------
-- Studio side (apply/remove). Only the code below touches Instances.
-- ---------------------------------------------------------------------------------------------------------

local function service(services, name)
	local direct = if type(services) == "table" then services[name] else nil
	if direct ~= nil then
		return direct
	end
	local ok, found = pcall(function()
		return game:GetService(name)
	end)
	if ok then
		return found
	end
	return nil
end

local function safeDestroy(inst)
	if inst ~= nil then
		pcall(function()
			inst:Destroy()
		end)
	end
end

local function isEmpty(inst)
	local ok, count = pcall(function()
		return #inst:GetChildren()
	end)
	return ok and count == 0
end

local function eachPart(root, fn)
	if root:IsA("BasePart") then
		fn(root)
	end
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			fn(d)
		end
	end
end

-- Never keep scripts from loaded assets: only meshes and textures are wanted.
local function stripScripts(root)
	for _, d in root:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
end

local function asModel(inst)
	if inst:IsA("Model") then
		return inst
	end
	local wrapper = Instance.new("Model")
	wrapper.Name = inst.Name
	inst.Parent = wrapper
	return wrapper
end

local function newLoader(services, workspace)
	local assetService = service(services, "AssetService")
	local insertService = service(services, "InsertService")
	local storage = service(services, "ServerStorage")
	local cache, owned, seen = {}, {}, {}
	local loader = { notes = {} }

	function loader.note(message)
		if not seen[message] then
			seen[message] = true
			table.insert(loader.notes, message)
		end
	end

	-- Searches only the landscape folder and ServerStorage, never the tools' own output.
	local function findInPlace(name)
		local roots = {}
		local ok, land = pcall(function()
			return workspace:FindFirstChild("_Landscape")
		end)
		if ok and land ~= nil then
			table.insert(roots, land)
		end
		if storage ~= nil then
			table.insert(roots, storage)
		end
		for _, root in roots do
			local okFind, found = pcall(function()
				return root:FindFirstChild(name, true)
			end)
			if okFind and found ~= nil and found:IsA("Model") then
				return found
			end
		end
		return nil
	end

	local function fromAsset(assetIds)
		local reason = "keine Asset-ID"
		for _, assetId in assetIds or {} do
			if assetService ~= nil then
				local ok, res = pcall(function()
					return assetService:LoadAssetAsync(assetId)
				end)
				if ok and res ~= nil then
					return res
				end
				reason = tostring(res)
			end
			if insertService ~= nil then
				local ok, res = pcall(function()
					return insertService:LoadAsset(assetId)
				end)
				if ok and res ~= nil then
					return res
				end
				reason = tostring(res)
			end
		end
		return nil, string.sub(reason, 1, 80)
	end

	local function template(key, inPlaceName, assetIds)
		local hit = cache[key]
		if hit ~= nil then
			return hit
		end
		local result = {}
		local found = if inPlaceName ~= nil then findInPlace(inPlaceName) else nil
		if found ~= nil then
			result.model = found
			result.source = "inplace"
		else
			local loaded, reason = fromAsset(assetIds)
			if loaded ~= nil then
				local kids = loaded:GetChildren()
				local inner = loaded
				if #kids == 1 and kids[1]:IsA("Model") then
					inner = kids[1]
					inner.Parent = nil
					safeDestroy(loaded)
				end
				stripScripts(inner)
				result.model = asModel(inner)
				result.source = "asset"
				table.insert(owned, result.model)
			else
				result.reason = reason
			end
		end
		cache[key] = result
		return result
	end

	-- Returns a fresh clone and its source ("inplace" or "asset"), or nil and a reason.
	function loader.acquire(key, assetIds, inPlaceName)
		local entry = template(key, inPlaceName, assetIds)
		if entry.model == nil then
			return nil, entry.reason
		end
		local ok, clone = pcall(function()
			return entry.model:Clone()
		end)
		if not ok or clone == nil then
			return nil, "Clone fehlgeschlagen"
		end
		stripScripts(clone)
		return asModel(clone), entry.source
	end

	function loader.cleanup()
		for _, model in owned do
			safeDestroy(model)
		end
		table.clear(owned)
	end

	return loader
end

-- Folders the tools create carry this attribute, so a later removal (in any order) can still clean them up.
local CREATED_TAG = "CreatedByEldoriaScatter"
-- Foundation parts carry this attribute: other runs treat them as obstacles whatever their height.
local FOUNDATION_TAG = "EldoriaScatterFoundation"

local function isTagged(inst, tag)
	local ok, value = pcall(function()
		return inst:GetAttribute(tag)
	end)
	return ok and value == true
end

local function openRun(services, moduleId, seed)
	local workspace = service(services, "Workspace")
	if workspace == nil then
		error("Workspace ist nicht verfügbar.", 0)
	end
	local created = {}
	local root = workspace:FindFirstChild("EldoriaTools")
	if root == nil then
		root = Instance.new("Folder")
		root.Name = "EldoriaTools"
		root:SetAttribute(CREATED_TAG, true)
		root.Parent = workspace
		table.insert(created, root)
	end
	local folder = root:FindFirstChild(moduleId)
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = moduleId
		folder:SetAttribute(CREATED_TAG, true)
		folder.Parent = root
		table.insert(created, folder)
	end
	local container = Instance.new("Folder")
	container.Name = string.format("%s-%d-%d", moduleId, math.floor(seed), #folder:GetChildren() + 1)
	container.Parent = folder
	local loader = newLoader(services, workspace)
	return {
		workspace = workspace,
		container = container,
		created = created,
		loader = loader,
		notes = loader.notes,
		placed = 0,
		placeholders = 0,
		skipped = 0,
	}
end

-- Destroys the run container, then the (at most two) parent folders that are empty now and were created by a run:
-- either by this one (`created`) or by another one (tagged). Parent refs are captured before the destroy.
local function undoRun(container, created)
	local candidates, seen, own = {}, {}, {}
	local function add(inst)
		if inst ~= nil and not seen[inst] then
			seen[inst] = true
			table.insert(candidates, inst)
		end
	end
	local ok, parent = pcall(function()
		return container.Parent
	end)
	local levels = 0
	while ok and parent ~= nil and levels < 2 do
		add(parent)
		levels += 1
		local current = parent
		ok, parent = pcall(function()
			return current.Parent
		end)
	end
	if type(created) == "table" then
		for _, inst in created do
			own[inst] = true
		end
		for i = #created, 1, -1 do
			add(created[i])
		end
	end
	safeDestroy(container)
	for _, inst in candidates do
		if (own[inst] or isTagged(inst, CREATED_TAG)) and isEmpty(inst) then
			safeDestroy(inst)
		end
	end
end

local function makeRecord(run, summary)
	return {
		container = run.container,
		created = run.created,
		placed = run.placed,
		placeholders = run.placeholders,
		skipped = run.skipped,
		notes = run.notes,
		summary = summary,
	}
end

local function removeRecord(record)
	if type(record) ~= "table" then
		return { summary = "Nichts zu entfernen." }
	end
	undoRun(record.container, record.created)
	return { summary = string.format("Entfernt: %d Objekte.", record.placed or 0) }
end

local function applyFlags(model, mode, keep)
	eachPart(model, function(part)
		part.Anchored = true
		part.CanTouch = false
		if keep then
			return
		end
		if mode == "solid" then
			part.CanCollide = true
		elseif mode == "collision" then
			part.CanCollide = true
			part.Transparency = 1
			part.CastShadow = false
		else
			part.CanCollide = false
			if mode == "bush" then
				part.CastShadow = false
			end
		end
	end)
end

-- Pivot independent: the bounding-box bottom centre lands on target (after the yaw), then sinks by `sink`.
-- Returns the applied transform so a paired model can follow with the same one.
-- True when a collidable part (not terrain, not this run, not a ground plate) stands in the footprint.
local function overlapsWorld(run, cf, size, baseY)
	local ok, hit = pcall(function()
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { run.workspace.Terrain, run.container }
		for _, part in run.workspace:GetPartBoundsInBox(cf, size, params) do
			if part.CanCollide and not part:IsA("Terrain") then
				local c, s = part.CFrame, part.Size
				local half = (
					math.abs(c.RightVector.Y) * s.X
					+ math.abs(c.UpVector.Y) * s.Y
					+ math.abs(c.LookVector.Y) * s.Z
				) / 2
				-- Foundations of other runs always block; other parts only when they rise above the ground.
				if isTagged(part, FOUNDATION_TAG) or c.Position.Y + half > baseY + 1 then
					return true
				end
			end
		end
		return false
	end)
	return ok and hit == true
end

-- Footprint box slightly shrunk and lifted above the ground.
local function newPart(parent, name, size, cf, color, material, shape)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanTouch = false
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	if shape ~= nil then
		part.Shape = shape
	end
	if math.max(size.X, size.Y, size.Z) < 2 then
		part.CastShadow = false
	end
	part.Parent = parent
	return part
end

-- Placeholder along X: rails and posts, or one block for the ruin wall.
local function buildPlaceholder(entry)
	local model = Instance.new("Model")
	model.Name = entry.id
	local w, d, h = entry.width, entry.depth, entry.height
	if string.find(entry.id, "wall", 1, true) then
		newPart(
			model,
			"Wall",
			Vector3.new(w, h, d),
			CFrame.new(0, h / 2, 0),
			Color3.fromRGB(120, 118, 112),
			Enum.Material.Slate
		)
		return model
	end
	local color = if string.find(entry.id, "bone", 1, true)
		then Color3.fromRGB(205, 196, 170)
		else Color3.fromRGB(110, 78, 50)
	local material = if string.find(entry.id, "bone", 1, true)
		then Enum.Material.Slate
		else Enum.Material.Wood
	local post = math.max(d, 0.6)
	for _, x in { -w / 2 + post / 2, 0, w / 2 - post / 2 } do
		newPart(model, "Post", Vector3.new(post, h, post), CFrame.new(x, h / 2, 0), color, material)
	end
	for _, y in { h * 0.45, h * 0.8 } do
		newPart(model, "Rail", Vector3.new(w, h * 0.1, post * 0.6), CFrame.new(0, y, 0), color, material)
	end
	return model
end

-- In-place templates keep their yaw from the map. Remove ONLY that yaw (rotation about the world Y axis, applied
-- last) from the pivot; position and any pitch/roll of the rest pose stay. Done before any bounding box is read.
local function stripYaw(model)
	local pivot = model:GetPivot()
	local _, yaw = pivot:ToEulerAnglesYXZ()
	if math.abs(yaw) < 1e-6 then
		return
	end
	local origin = pivot.Position
	local rotation = CFrame.Angles(0, -yaw, 0)
	model:PivotTo(CFrame.new(origin) * rotation * (CFrame.new(-origin) * pivot))
end

-- Finds the long horizontal axis, stretches ONLY that axis to the segment length (part sizes and offsets),
-- then aligns it with a -> b (pitched between the two heights) and puts the bottom centre on the midpoint.
local function stretchAndPlace(model, a, b, sink)
	local boxCf, size = model:GetBoundingBox()
	local useX = size.X >= size.Z
	local axis = if useX then Vector3.xAxis else Vector3.zAxis
	local length = if useX then size.X else size.Z
	local k = (b - a).Magnitude / math.max(length, 0.01)
	local centre = boxCf.Position
	eachPart(model, function(part)
		local cf, s = part.CFrame, part.Size
		local best, bestDot = 1, -1
		for i, dir in { cf.RightVector, cf.UpVector, cf.LookVector } do
			local dot = math.abs(dir:Dot(axis))
			if dot > bestDot then
				best, bestDot = i, dot
			end
		end
		local sx, sy, sz = s.X, s.Y, s.Z
		if best == 1 then
			sx *= k
		elseif best == 2 then
			sy *= k
		else
			sz *= k
		end
		local shift = axis * ((cf.Position - centre):Dot(axis) * (k - 1))
		part.Size = Vector3.new(sx, sy, sz)
		part.CFrame = cf + shift
	end)
	local newCf, newSize = model:GetBoundingBox()
	local bottom = Vector3.new(newCf.Position.X, newCf.Position.Y - newSize.Y / 2, newCf.Position.Z)
	local mid = (a + b) / 2
	local turn = CFrame.lookAt(Vector3.zero, (b - a).Unit)
		* CFrame.Angles(0, if useX then math.pi / 2 else math.pi, 0)
	local transform = CFrame.new(mid.X, mid.Y - sink, mid.Z) * turn * CFrame.new(-bottom)
	model:PivotTo(transform * model:GetPivot())
end

local function apply(plan, services)
	local run = openRun(services, ID, plan.seed)
	local overlapped = 0
	local ok, err = pcall(function()
		local processed = 0
		for _, item in plan.items do
			processed += 1
			if processed % 50 == 0 and task ~= nil then
				task.wait()
			end
			local entry = BY_ID[item.id]
			if entry == nil then
				run.skipped += 1
				run.loader.note("Unbekannter Katalogeintrag übersprungen: " .. tostring(item.id))
				continue
			end
			local a = Vector3.new(item.a.x, item.a.y, item.a.z)
			local b = Vector3.new(item.b.x, item.b.y, item.b.z)
			local mid = (a + b) / 2
			local baseY = mid.Y - entry.sink
			local horizontal = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude
			-- Query box from one stud below the base up to 5.6 above it.
			local lookAt = Vector3.new(b.X, baseY + 2.3, b.Z)
			local boxCf = CFrame.lookAt(Vector3.new(mid.X, baseY + 2.3, mid.Z), lookAt)
			local boxSize = Vector3.new(math.max(entry.depth, 1) * 0.9, 6.6, horizontal * 0.9)
			if overlapsWorld(run, boxCf, boxSize, baseY) then
				run.skipped += 1
				overlapped += 1
				continue
			end
			local model, source = run.loader.acquire(entry.id, entry.assetIds, entry.id)
			if model == nil then
				run.loader.note(string.format("Platzhalter: %s (%s)", entry.id, tostring(source)))
				model = buildPlaceholder(entry)
				source = "placeholder"
				run.placeholders += 1
			end
			if source == "inplace" then
				stripYaw(model)
			end
			stretchAndPlace(model, a, b, entry.sink)
			applyFlags(model, "solid", source == "inplace")
			model.Parent = run.container
			run.placed += 1
		end
		if plan.stats.steep > 0 then
			run.loader.note(
				string.format("%d Segmente sind steiler als %d Grad.", plan.stats.steep, STEEP_DEGREES)
			)
		end
		run.loader.note("Ausrichtung/Streckung der Segmente ist in Studio ungeprüft.")
	end)
	run.loader.cleanup()
	if not ok then
		undoRun(run.container, run.created)
		error(err, 0)
	end
	local summary = string.format(
		"Zäune und Mauern (%s): %d Segmente gesetzt, davon %d Platzhalter; %d übersprungen (Überlappung: %d); "
			.. "%d steiler als %d Grad%s.",
		tostring(plan.style),
		run.placed,
		run.placeholders,
		run.skipped,
		overlapped,
		plan.stats.steep,
		STEEP_DEGREES,
		if plan.stats.budgetCapped then ", Budget begrenzt" else ""
	)
	return makeRecord(run, summary)
end

local function remove(record)
	return removeRecord(record)
end

return {
	id = ID,
	title = "Zäune und Mauern",
	inputs = "path",
	params = PARAMS,
	plan = planFor,
	apply = apply,
	remove = remove,
	catalog = CATALOG,
}
