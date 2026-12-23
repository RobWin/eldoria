-- Eldoria tools module: Dorf (houses and props around a point)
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

local function heightAt(sampleHeight, x, z)
	local ok, h = pcall(sampleHeight, x, z)
	if ok and finite(h) then
		return h
	end
	return nil
end

-- Slope in degrees from central differences; nil when any sample is not finite.
local function slopeDeg(sampleHeight, x, z, step)
	local x1 = heightAt(sampleHeight, x - step, z)
	local x2 = heightAt(sampleHeight, x + step, z)
	local z1 = heightAt(sampleHeight, x, z - step)
	local z2 = heightAt(sampleHeight, x, z + step)
	if x1 == nil or x2 == nil or z1 == nil or z2 == nil then
		return nil
	end
	local gx = (x2 - x1) / (2 * step)
	local gz = (z2 - z1) / (2 * step)
	return math.deg(math.atan(math.sqrt(gx * gx + gz * gz)))
end

local ID = "village"

-- Houses. footprint = bounding box W x D (studs) of the model, height H; sink = how far the bounding-box
-- bottom lies below the floor line (the walkable house has a 2 stud foundation). frontYaw = rotation that
-- turns the imported front towards -Z. Measured in Studio on the walkable house: frontYaw = 0 puts the door
-- towards the village centre (pi faced away), so that entry sets 0. For the other houses the default pi
-- (imports arrive turned 180 degrees) is ASSUMED (not uploaded, not checked in Studio). It applies to loaded
-- and in-place models only: the procedural placeholder houses have their door at -Z already (see frontYawFor).
-- doorOffset = studs the door lies to the model's local right of the front centre line (measured, walkable
-- house, scale 1); only the entry steps move by it. The fallback asset pair 91473144723213 was NOT measured.
-- env-hum-* have NO asset ids on purpose: an in-place model of that name is used, else a placeholder.
local HOUSES = {
	{
		id = "env-hum-log-house",
		assetIds = {},
		width = 29.5,
		depth = 25,
		height = 28.44,
		sink = 0.1,
		builder = "log",
	},
	{
		id = "env-greenvale-house-walkable",
		assetIds = { 127772163755935, 91473144723213 },
		collisionIds = { 76776467839418, 73418810091816 },
		-- Visual and collision belong together: the newest pair first, the fallback pair only as a whole.
		pairs = {
			{ visual = 127772163755935, collision = 76776467839418 },
			{ visual = 91473144723213, collision = 73418810091816 },
		},
		width = 50,
		depth = 38,
		height = 27,
		sink = 2,
		frontYaw = 0,
		doorOffset = 12,
		builder = "log",
	},
	{
		id = "env-hum-log-house-burnt",
		assetIds = {},
		width = 29.2,
		depth = 25,
		height = 28,
		sink = 0.1,
		builder = "burnt",
	},
	{
		id = "env-hum-ruin-burnt-house",
		assetIds = {},
		width = 31.21,
		depth = 28.97,
		height = 27.54,
		sink = 0.1,
		builder = "ruin",
	},
	{
		id = "env-hum-ruin-stone-shell",
		assetIds = {},
		width = 35.2,
		depth = 30.37,
		height = 27.2,
		sink = 0.1,
		builder = "shell",
	},
}

-- Props (ids and sizes as in the vegetation guide / specs).
local PROPS = {
	{
		id = "env-veg-war-burnt-hedge",
		assetIds = { 140098684378759 },
		width = 18.86,
		depth = 18.12,
		height = 4.27,
		kind = "prop",
		sink = 0.1,
	},
	{
		id = "env-veg-war-fallen-log-a",
		assetIds = { 123963808483452 },
		width = 17.03,
		depth = 11.08,
		height = 3.3,
		kind = "prop",
		sink = 0.1,
	},
	{
		id = "env-veg-war-ash-patch",
		assetIds = { 72498574454093 },
		width = 11.98,
		depth = 11.38,
		height = 0.51,
		kind = "prop",
		sink = 0.1,
	},
	{
		id = "env-veg-war-snapped-tree-a",
		assetIds = { 73138591712569 },
		width = 14.59,
		depth = 12.02,
		height = 22.47,
		kind = "prop",
		sink = 0.1,
	},
	{
		id = "env-greenvale-wall-ruin",
		assetIds = { 126178886567925 },
		width = 15.91,
		depth = 3.74,
		height = 4.41,
		kind = "prop",
		sink = 0.2,
	},
}

local PROP_LOOK = {
	["env-veg-war-burnt-hedge"] = { mode = "bush", shape = "hedge" },
	["env-veg-war-fallen-log-a"] = { mode = "solid", shape = "log" },
	["env-veg-war-ash-patch"] = { mode = "none", shape = "flat" },
	["env-veg-war-snapped-tree-a"] = { mode = "solid", shape = "snapped" },
	["env-greenvale-wall-ruin"] = { mode = "solid", shape = "wall" },
}

local CATALOG = {}
local BY_ID = {}
for _, entry in HOUSES do
	entry.frontYaw = entry.frontYaw or math.pi
	entry.mode = "solid"
	entry.isHouse = true
	table.insert(CATALOG, entry)
end
for _, entry in PROPS do
	entry.frontYaw = 0
	entry.mode = PROP_LOOK[entry.id].mode
	entry.shape = PROP_LOOK[entry.id].shape
	table.insert(CATALOG, entry)
end
for _, entry in CATALOG do
	BY_ID[entry.id] = entry
end

local POOLS = {
	log = { { "env-hum-log-house", 4 }, { "env-greenvale-house-walkable", 1 } },
	war = {
		{ "env-hum-log-house-burnt", 1 },
		{ "env-hum-ruin-burnt-house", 1 },
		{ "env-hum-ruin-stone-shell", 1 },
	},
}
POOLS.mixed = {
	{ "env-hum-log-house", 3 },
	{ "env-greenvale-house-walkable", 1 },
	{ "env-hum-log-house-burnt", 1 },
	{ "env-hum-ruin-burnt-house", 1 },
	{ "env-hum-ruin-stone-shell", 1 },
}
local STYLE_POOL = { ["Blockhäuser"] = "log", ["Kriegsruinen"] = "war", ["Gemischt"] = "mixed" }
local PROP_IDS = {
	"env-veg-war-burnt-hedge",
	"env-veg-war-fallen-log-a",
	"env-veg-war-ash-patch",
	"env-veg-war-snapped-tree-a",
	"env-greenvale-wall-ruin",
}

local PARAMS = {
	{ key = "seed", label = "Zufallswert (Seed)", type = "number", default = 1, min = 0, max = 2147483647 },
	{
		key = "style",
		label = "Stil",
		type = "choice",
		default = "Blockhäuser",
		options = { "Blockhäuser", "Kriegsruinen", "Gemischt" },
	},
	{ key = "houses", label = "Anzahl Häuser", type = "number", default = 5, min = 1, max = 10 },
	{ key = "radius", label = "Radius (Studs)", type = "number", default = 70, min = 30, max = 300 },
	{
		key = "maxHeightDiff",
		label = "Max. Höhenunterschied (Studs)",
		type = "number",
		default = 3,
		min = 0,
		max = 20,
	},
}

-- Props of these shapes are low and flat: a footprint that rises more than half their height is rejected.
local RISE_SHAPES = { flat = true, log = true, wall = true }
local MAX_SLOPE = 8
local PLINTH = 0.3
local HOUSE_GAP = 8
local PROP_GAP = 3
local MAX_GROWTHS = 3
local GROWTH_FACTOR = 1.3

-- Oriented rectangles: local X along (cos, -sin), local Z along (sin, cos) for CFrame.Angles(0, yaw, 0).
local function newRect(x, z, yaw, width, depth)
	local c, s = math.cos(yaw), math.sin(yaw)
	return { x = x, z = z, yaw = yaw, hw = width / 2, hd = depth / 2, e1x = c, e1z = -s, e2x = s, e2z = c }
end

local function rectsOverlap(a, b, gap)
	local dx, dz = b.x - a.x, b.z - a.z
	for _, axis in { { a.e1x, a.e1z }, { a.e2x, a.e2z }, { b.e1x, b.e1z }, { b.e2x, b.e2z } } do
		local ux, uz = axis[1], axis[2]
		local ra = a.hw * math.abs(a.e1x * ux + a.e1z * uz) + a.hd * math.abs(a.e2x * ux + a.e2z * uz)
		local rb = b.hw * math.abs(b.e1x * ux + b.e1z * uz) + b.hd * math.abs(b.e2x * ux + b.e2z * uz)
		if math.abs(dx * ux + dz * uz) >= ra + rb + gap then
			return false
		end
	end
	return true
end

local function hitsAny(rect, list, gap)
	for _, other in list do
		if rectsOverlap(rect, other, gap) then
			return true
		end
	end
	return false
end

-- 5 x 5 samples over the rectangle; nil if any sample is not finite.
local function footprintHeights(sampleHeight, rect)
	local low, high = math.huge, -math.huge
	for i = -2, 2 do
		for j = -2, 2 do
			local lx, lz = i / 2 * rect.hw, j / 2 * rect.hd
			local h = heightAt(
				sampleHeight,
				rect.x + rect.e1x * lx + rect.e2x * lz,
				rect.z + rect.e1z * lx + rect.e2z * lz
			)
			if h == nil then
				return nil
			end
			low, high = math.min(low, h), math.max(high, h)
		end
	end
	return low, high
end

local function pickWeighted(rng, pool)
	local total = 0
	for _, row in pool do
		total += row[2]
	end
	local roll = rng.float() * total
	for _, row in pool do
		roll -= row[2]
		if roll < 0 then
			return row[1]
		end
	end
	return pool[#pool][1]
end

local function planFor(params, input, sampleHeight)
	local p = resolveParams(PARAMS, params)
	if type(input) ~= "table" or type(input.point) ~= "table" then
		error("Eingabe fehlt: ein Punkt wird erwartet.", 0)
	end
	local cx, cz = input.point.x, input.point.z
	if not finite(cx) or not finite(cz) then
		error("Ungültiger Punkt (x und z müssen endliche Zahlen sein).", 0)
	end
	if type(sampleHeight) ~= "function" then
		error("Höhenfunktion fehlt.", 0)
	end
	local rng = newRng(p.seed)
	local count = math.floor(p.houses + 0.5)
	local pool = POOLS[STYLE_POOL[p.style]]

	local pending = {}
	for _ = 1, count do
		table.insert(pending, BY_ID[pickWeighted(rng, pool)])
	end
	table.sort(pending, function(a, b)
		return a.width * a.depth > b.width * b.depth
	end)

	local stats = {
		requested = count,
		placed = 0,
		unplaced = 0,
		rejectedOverlap = 0,
		rejectedSlope = 0,
		rejectedHeight = 0,
		rejectedNoData = 0,
		radiusGrowths = 0,
		finalRadius = p.radius,
		props = 0,
		propsRejected = 0,
		propsRejectedRise = 0,
	}
	local items, houseRects = {}, {}
	local radius = p.radius

	for pass = 0, MAX_GROWTHS do
		if #pending == 0 then
			break
		end
		if pass > 0 then
			radius *= GROWTH_FACTOR
			stats.radiusGrowths += 1
		end
		local remaining = {}
		for _, entry in pending do
			local placed = false
			for attempt = 1, 24 do
				local slot = (#houseRects + rng.float() * 0.7) / count
				local angle = if attempt <= 4 then slot * 2 * math.pi else rng.range(0, 2 * math.pi)
				local ring = radius * rng.range(0.45, 1)
				local x, z = cx + math.cos(angle) * ring, cz + math.sin(angle) * ring
				local yaw = math.atan2(-(cx - x), -(cz - z))
				local rect = newRect(x, z, yaw, entry.width, entry.depth)
				if hitsAny(rect, houseRects, HOUSE_GAP) then
					stats.rejectedOverlap += 1
				else
					local slope = slopeDeg(sampleHeight, x, z, 0.4 * math.min(entry.width, entry.depth))
					local low, high = footprintHeights(sampleHeight, rect)
					if slope == nil or low == nil then
						stats.rejectedNoData += 1
					elseif slope > MAX_SLOPE then
						stats.rejectedSlope += 1
					elseif high - low > p.maxHeightDiff then
						stats.rejectedHeight += 1
					else
						table.insert(houseRects, rect)
						table.insert(items, {
							category = "house",
							id = entry.id,
							x = x,
							y = high + PLINTH,
							z = z,
							lowY = low,
							yaw = yaw,
							scale = 1,
							variant = rng.int(1000000),
						})
						placed = true
						break
					end
				end
			end
			if not placed then
				table.insert(remaining, entry)
			end
		end
		pending = remaining
	end
	stats.placed = #items
	stats.unplaced = #pending
	stats.finalRadius = radius

	if p.style ~= "Blockhäuser" then
		local propRects = {}
		local wanted = math.max(2, math.ceil(count / 2))
		for _ = 1, wanted do
			local entry = BY_ID[PROP_IDS[rng.int(#PROP_IDS)]]
			local done = false
			for _ = 1, 20 do
				local angle = rng.range(0, 2 * math.pi)
				local dist = radius * rng.range(0.2, 1.1)
				local x, z = cx + math.cos(angle) * dist, cz + math.sin(angle) * dist
				local yaw = rng.range(0, 2 * math.pi)
				local rect = newRect(x, z, yaw, entry.width, entry.depth)
				if not (hitsAny(rect, houseRects, PROP_GAP) or hitsAny(rect, propRects, PROP_GAP)) then
					local slope = slopeDeg(sampleHeight, x, z, 3)
					local low, high = footprintHeights(sampleHeight, rect)
					local centre = heightAt(sampleHeight, x, z)
					if slope ~= nil and low ~= nil and centre ~= nil and slope <= 25 then
						if RISE_SHAPES[entry.shape] and high - low > 0.5 * entry.height then
							stats.propsRejectedRise += 1
							continue
						end
						table.insert(propRects, rect)
						table.insert(items, {
							category = "prop",
							id = entry.id,
							x = x,
							y = math.max(low, centre - 0.3 * entry.height),
							z = z,
							yaw = yaw,
							scale = 1,
							variant = rng.int(1000000),
						})
						stats.props += 1
						done = true
						break
					end
				end
			end
			if not done then
				stats.propsRejected += 1
			end
		end
	end
	return { seed = p.seed, style = p.style, centre = { x = cx, z = cz }, items = items, stats = stats }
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

	-- Loads BOTH halves of an asset pair before accepting it; returns visual clone, collision clone, pair index,
	-- or nil, nil and a reason. A visual is never combined with the collision of another pair.
	function loader.acquirePair(key, assetPairs)
		local reason = "kein Asset-Paar"
		for i, pair in assetPairs or {} do
			local visual = template(key .. "#pair" .. i .. "v", nil, { pair.visual })
			local hull = template(key .. "#pair" .. i .. "c", nil, { pair.collision })
			if visual.model ~= nil and hull.model ~= nil then
				local okV, visualClone = pcall(function()
					return visual.model:Clone()
				end)
				local okC, hullClone = pcall(function()
					return hull.model:Clone()
				end)
				if okV and okC and visualClone ~= nil and hullClone ~= nil then
					stripScripts(visualClone)
					stripScripts(hullClone)
					return asModel(visualClone), asModel(hullClone), i
				end
				if okV then
					safeDestroy(visualClone)
				end
				if okC then
					safeDestroy(hullClone)
				end
				reason = "Clone fehlgeschlagen"
			else
				reason = visual.reason or hull.reason or reason
			end
		end
		return nil, nil, reason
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

-- Rotation offset of the front: loaded and in-place models arrive turned by entry.frontYaw, the procedural
-- placeholders are built with their door at -Z and need none.
local function frontYawFor(entry, source)
	if source == "placeholder" then
		return 0
	end
	return entry.frontYaw
end

-- Props sink less than houses: never more than 15 percent of their height.
local function sinkFor(entry)
	if entry.isHouse then
		return entry.sink
	end
	return math.min(entry.sink, 0.15 * entry.height)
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

-- Pivot independent: the bounding-box bottom centre lands on target (after the yaw), then sinks by `sink`.
-- Returns the applied transform so a paired model can follow with the same one.
local function placeModel(model, target, yaw, sink)
	local boxCf, size = model:GetBoundingBox()
	local bottom = Vector3.new(boxCf.Position.X, boxCf.Position.Y - size.Y / 2, boxCf.Position.Z)
	local transform = CFrame.new(target.X, target.Y - sink, target.Z)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.new(-bottom)
	model:PivotTo(transform * model:GetPivot())
	return transform
end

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

-- Footprint box slightly shrunk, from one stud below the base up to 5.6 above it.
local function footprintBox(x, baseY, z, w, d, yaw)
	local cf = CFrame.new(x, baseY + 2.3, z) * CFrame.Angles(0, yaw, 0)
	return cf, Vector3.new(math.max(w * 0.9, 0.5), 6.6, math.max(d * 0.9, 0.5))
end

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

local COURSES = 7
local WALL_TOP = COURSES * 2

local function tint(base, rng, spread)
	local f = 1 + (rng.float() - 0.5) * spread
	return Color3.fromRGB(
		math.clamp(base[1] * f, 0, 255),
		math.clamp(base[2] * f, 0, 255),
		math.clamp(base[3] * f, 0, 255)
	)
end

-- Log house from stacked horizontal log cylinders (2 stud pitch, corners overhang on alternating courses),
-- door gap 6 x 10 in front (-Z), window gaps, stepped log gables, slab roof, stone chimney.
-- style: "log" intact, "burnt" charred with lowered courses and a partly missing roof,
-- "ruin" ragged low walls without roof and fallen beams.
local function buildLogHouse(model, width, depth, style, rng)
	local overhang = 1.2
	local hx = math.max(width / 2 - 1 - overhang, 4)
	local hz = math.max(depth / 2 - 1 - overhang, 4)
	local charred = style ~= "log"
	local logColor = if charred then { 46, 40, 36 } else { 124, 86, 54 }
	local count = 0
	local function add(name, size, cf, color, material, shape)
		if count >= 140 then
			return
		end
		count += 1
		newPart(model, name, size, cf, color, material, shape)
	end
	local function log(x, y, z, length, alongX)
		local turn = if alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0)
		add(
			"Log",
			Vector3.new(length, 2, 2),
			CFrame.new(x, y, z) * turn,
			tint(logColor, rng, 0.25),
			Enum.Material.Wood,
			Enum.PartType.Cylinder
		)
	end

	add(
		"Floor",
		Vector3.new(2 * (hx + 1 + overhang) - 1, 0.5, 2 * (hz + 1 + overhang) - 1),
		CFrame.new(0, 0.25, 0),
		if charred then Color3.fromRGB(40, 36, 33) else Color3.fromRGB(105, 78, 52),
		Enum.Material.Wood
	)

	-- gaps: { u0, u1, v0, v1 } in the wall's own coordinate (x for front/back walls, z for side walls).
	local function wall(alongX, fixed, gaps, courses, extended, inset)
		for c = 0, COURSES - 1 do
			local vy = 2 * c + 1
			local cuts = {}
			for _, gap in gaps do
				if vy > gap[3] and vy < gap[4] then
					table.insert(cuts, gap)
				end
			end
			table.sort(cuts, function(a, b)
				return a[1] < b[1]
			end)
			local half = if (c % 2 == 0) == alongX then extended else inset
			local function emit(u0, u1)
				if u1 - u0 < 0.8 then
					return
				end
				local third = (2 * half) / 3
				for t = 0, 2 do
					local lo = math.max(u0, -half + t * third)
					local hi = math.min(u1, -half + (t + 1) * third)
					if hi - lo >= 0.8 and c < courses[t + 1] then
						local mid = (lo + hi) / 2
						if alongX then
							log(mid, vy, fixed, hi - lo, true)
						else
							log(fixed, vy, mid, hi - lo, false)
						end
					end
				end
			end
			local cursor = -half
			for _, cut in cuts do
				emit(cursor, cut[1])
				cursor = math.max(cursor, cut[2])
			end
			emit(cursor, half)
		end
	end
	local function heights()
		local out = {}
		for t = 1, 3 do
			out[t] = if style == "log" then COURSES elseif style == "burnt" then rng.int(4) + 3 else rng.int(7)
		end
		return out
	end
	local win = math.min(hx * 0.6, 12)
	local ext, inx = hx + 1 + overhang, hx - 1
	local extZ, inZ = hz + 1 + overhang, hz - 1
	wall(
		true,
		-hz,
		{ { -3, 3, 0, 10 }, { -win - 2, -win + 2, 4, 8 }, { win - 2, win + 2, 4, 8 } },
		heights(),
		ext,
		inx
	)
	wall(true, hz, { { -2, 2, 4, 8 } }, heights(), ext, inx)
	wall(false, -hx, { { -2, 2, 4, 8 } }, heights(), extZ, inZ)
	wall(false, hx, { { -2, 2, 4, 8 } }, heights(), extZ, inZ)

	if style ~= "ruin" then
		for k = 0, 2 do
			local length = 2 * (hz + 1) * (1 - (k + 1) / 4.2)
			for _, sx in { -hx, hx } do
				if style == "log" or rng.float() > 0.4 then
					log(sx, WALL_TOP + 1 + 2 * k, 0, length, false)
				end
			end
		end
		local run = hz + 1 + overhang
		local rise = run * 0.55
		local slope = math.atan(rise / run)
		local slab = Vector3.new((hx + 1 + overhang) * 2 / 3, 0.8, math.sqrt(run * run + rise * rise))
		local roofColor = if charred then { 38, 34, 32 } else { 96, 62, 44 }
		for _, side in { -1, 1 } do
			for piece = -1, 1 do
				if style == "log" or rng.float() > 0.35 then
					local cf = CFrame.new(piece * slab.X, WALL_TOP + rise / 2 + 0.4, side * run / 2)
						* CFrame.Angles(side * slope, 0, 0)
					add("Roof", slab, cf, tint(roofColor, rng, 0.2), Enum.Material.Wood)
				end
			end
		end
	else
		for _ = 1, 2 do
			local angle = rng.range(0, math.pi)
			local cf = CFrame.new(rng.range(-hx, hx) * 0.6, 1.5, rng.range(-hz, hz) * 0.6)
				* CFrame.Angles(0, angle, 0)
			add(
				"Beam",
				Vector3.new(rng.range(8, 14), 1.4, 1.4),
				cf,
				tint(logColor, rng, 0.2),
				Enum.Material.Wood,
				Enum.PartType.Cylinder
			)
		end
	end

	local stack = if style == "ruin" then 2 else 4
	for i = 0, stack - 1 do
		local size = Vector3.new(3.6 - 0.2 * i, 5, 3.2)
		local cf = CFrame.new(hx - 2.8, 2.5 + 5 * i, hz * 0.2)
		add("Chimney", size, cf, tint({ 112, 108, 102 }, rng, 0.2), Enum.Material.Cobblestone)
	end
end

-- Broken stone shell: wall blocks of varying height (door gap in front), soot-dark upper masonry, rubble.
local function buildShell(model, width, depth, rng)
	local hx, hz = width / 2 - 1.5, depth / 2 - 1.5
	local count = 0
	local function add(name, size, cf, color)
		if count >= 140 then
			return
		end
		count += 1
		newPart(model, name, size, cf, color, Enum.Material.Cobblestone)
	end
	local function run(alongX, fixed, from, to, blocks)
		local step = (to - from) / blocks
		for i = 0, blocks - 1 do
			local h = rng.range(5, 19)
			local mid = from + (i + 0.5) * step
			local color = if h > 12 then Color3.fromRGB(62, 60, 58) else tint({ 118, 114, 108 }, rng, 0.2)
			local size = if alongX then Vector3.new(step, h, 2.4) else Vector3.new(2.4, h, step)
			local cf = if alongX then CFrame.new(mid, h / 2, fixed) else CFrame.new(fixed, h / 2, mid)
			add("Wall", size, cf, color)
		end
	end
	run(true, -hz, -hx, -3, 2)
	run(true, -hz, 3, hx, 2)
	run(true, hz, -hx, hx, 5)
	run(false, -hx, -hz, hz, 5)
	run(false, hx, -hz, hz, 5)
	for _ = 1, 6 do
		local s = rng.range(1.5, 3.2)
		local cf = CFrame.new(rng.range(-hx, hx), s / 2, rng.range(-hz, hz))
			* CFrame.Angles(0, rng.range(0, 3), 0)
		add("Rubble", Vector3.new(s, s, s), cf, tint({ 96, 92, 88 }, rng, 0.2))
	end
	add("Chimney", Vector3.new(3.6, 24, 3.2), CFrame.new(-hx + 2, 12, hz - 2), Color3.fromRGB(58, 56, 54))
end

local function buildHouse(entry, variant)
	local model = Instance.new("Model")
	model.Name = entry.id
	local rng = newRng(variant)
	if entry.builder == "shell" then
		buildShell(model, entry.width, entry.depth, rng)
	else
		buildLogHouse(model, entry.width, entry.depth, entry.builder, rng)
	end
	return model
end

local function buildProp(entry)
	local model = Instance.new("Model")
	model.Name = entry.id
	local w, d, h = entry.width, entry.depth, entry.height
	if entry.shape == "log" then
		local cf = CFrame.new(0, h / 2, 0)
		newPart(
			model,
			"Log",
			Vector3.new(w, h, h),
			cf,
			Color3.fromRGB(44, 38, 34),
			Enum.Material.Wood,
			Enum.PartType.Cylinder
		)
	elseif entry.shape == "flat" then
		local cf = CFrame.new(0, h / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
		newPart(
			model,
			"Ash",
			Vector3.new(h, w, d),
			cf,
			Color3.fromRGB(60, 58, 56),
			Enum.Material.Ground,
			Enum.PartType.Cylinder
		)
	elseif entry.shape == "snapped" then
		local cf = CFrame.new(0, h / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
		newPart(
			model,
			"Trunk",
			Vector3.new(h, 2.4, 2.4),
			cf,
			Color3.fromRGB(46, 40, 36),
			Enum.Material.Wood,
			Enum.PartType.Cylinder
		)
	elseif entry.shape == "hedge" then
		newPart(
			model,
			"Hedge",
			Vector3.new(w, h, d * 0.4),
			CFrame.new(0, h / 2, 0),
			Color3.fromRGB(40, 48, 34),
			Enum.Material.Grass
		)
	else
		newPart(
			model,
			"Wall",
			Vector3.new(w, h, d),
			CFrame.new(0, h / 2, 0),
			Color3.fromRGB(118, 114, 108),
			Enum.Material.Cobblestone
		)
	end
	return model
end

-- Foundation down to the lowest footprint sample, plus steps from the door threshold down to the ground.
-- The top lies 0.05 above the model's bottom (y - sink), i.e. under the walkable floor, never above it.
local function foundationSpec(entry, item)
	local top = item.y - entry.sink + 0.05
	local height = math.max(top - (item.lowY - 1.5), 1)
	return { top = top, height = height, centreY = top - height / 2 }
end

-- Sideways shift dx, dz (along the model's local right) of the entry steps; placeholder doors are centred.
local function stepOffset(entry, item, source)
	if source == "placeholder" or type(entry.doorOffset) ~= "number" then
		return 0, 0
	end
	local amount = entry.doorOffset * (item.scale or 1)
	return math.cos(item.yaw) * amount, -math.sin(item.yaw) * amount
end

local function addFoundation(run, services, entry, item, source)
	local spec = foundationSpec(entry, item)
	local height = spec.height
	local base = CFrame.new(item.x, spec.centreY, item.z) * CFrame.Angles(0, item.yaw, 0)
	local size = Vector3.new(math.max(entry.width - 2, 2), height, math.max(entry.depth - 2, 2))
	local foundation = newPart(
		run.container,
		"Foundation",
		size,
		base,
		Color3.fromRGB(112, 108, 102),
		Enum.Material.Cobblestone
	)
	foundation.CanCollide = true
	foundation:SetAttribute(FOUNDATION_TAG, true)

	local front = Vector3.new(-math.sin(item.yaw), 0, -math.cos(item.yaw))
	local sample = if type(services) == "table" then services.sampleHeight else nil
	local reach = entry.depth / 2 + 3
	local ground = item.lowY
	local shiftX, shiftZ = stepOffset(entry, item, source)
	local stepX, stepZ = item.x + shiftX, item.z + shiftZ
	if type(sample) == "function" then
		local ok, h = pcall(sample, stepX + front.X * reach, stepZ + front.Z * reach)
		if ok and finite(h) then
			ground = h
		end
	end
	local drop = item.y - ground
	if drop <= 0.25 then
		return
	end
	local steps = math.clamp(math.ceil(drop / 0.9), 1, 6)
	local rise = drop / steps
	local runLength = 2.5
	local bottom = math.min(ground, item.lowY) - 1.5
	for i = 1, steps - 1 do
		local top = item.y - i * rise
		local dist = entry.depth / 2 + (i - 0.5) * runLength
		local cf = CFrame.new(stepX + front.X * dist, (top + bottom) / 2, stepZ + front.Z * dist)
			* CFrame.Angles(0, item.yaw, 0)
		local step = newPart(
			run.container,
			"Step",
			Vector3.new(6.5, top - bottom, runLength),
			cf,
			Color3.fromRGB(112, 108, 102),
			Enum.Material.Cobblestone
		)
		step.CanCollide = true
		step:SetAttribute(FOUNDATION_TAG, true)
	end
end

local function apply(plan, services)
	local run = openRun(services, ID, plan.seed)
	local overlapped = 0
	local houses, props = 0, 0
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
			local sink = sinkFor(entry)
			local baseY = if entry.isHouse then item.lowY else item.y - sink
			local boxCf, boxSize = footprintBox(item.x, baseY, item.z, entry.width, entry.depth, item.yaw)
			if overlapsWorld(run, boxCf, boxSize, baseY) then
				run.skipped += 1
				overlapped += 1
				continue
			end
			local model, source, collision
			if entry.pairs ~= nil then
				-- The asset pair (visual + collision) wins over an in-place clone; never mix halves.
				local info
				model, collision, info = run.loader.acquirePair(entry.id, entry.pairs)
				if model ~= nil then
					source = "asset"
				else
					run.loader.note(
						string.format(
							"Asset-Paar nicht vollständig ladbar: %s (%s)",
							entry.id,
							tostring(info)
						)
					)
					model, source = run.loader.acquire(entry.id, {}, entry.id)
				end
			else
				model, source = run.loader.acquire(entry.id, entry.assetIds, entry.id)
			end
			if model == nil then
				run.loader.note(string.format("Platzhalter: %s (%s)", entry.id, tostring(source)))
				model = if entry.isHouse then buildHouse(entry, item.variant) else buildProp(entry)
				source = "placeholder"
				run.placeholders += 1
			end
			local target = Vector3.new(item.x, item.y, item.z)
			if source == "inplace" then
				stripYaw(model)
			end
			local transform = placeModel(model, target, item.yaw + frontYawFor(entry, source), sink)
			if collision ~= nil then
				collision:PivotTo(transform * collision:GetPivot())
				applyFlags(model, "visual", false)
				applyFlags(collision, "collision", false)
				collision.Parent = run.container
			else
				applyFlags(
					model,
					entry.mode,
					source == "inplace" or (source == "placeholder" and entry.isHouse)
				)
			end
			model.Parent = run.container
			if entry.isHouse then
				addFoundation(run, services, entry, item, source)
				houses += 1
			else
				props += 1
			end
			run.placed += 1
		end
		run.loader.note("Ausrichtung (Front/Tür) und Pivot der Hausmodelle sind in Studio ungeprüft.")
	end)
	run.loader.cleanup()
	if not ok then
		undoRun(run.container, run.created)
		error(err, 0)
	end
	local stats = plan.stats
	local summary = string.format(
		"Dorf (%s): %d Häuser und %d Props gesetzt, davon %d Platzhalter; %d übersprungen (Überlappung: %d); "
			.. "im Plan nicht untergebracht: %d von %d Häusern.",
		tostring(plan.style),
		houses,
		props,
		run.placeholders,
		run.skipped,
		overlapped,
		stats.unplaced,
		stats.requested
	)
	return makeRecord(run, summary)
end

local function remove(record)
	return removeRecord(record)
end

return {
	id = ID,
	title = "Dorf",
	inputs = "point",
	params = PARAMS,
	plan = planFor,
	apply = apply,
	remove = remove,
	catalog = CATALOG,
	frontYawFor = frontYawFor,
	foundationSpec = foundationSpec,
	stepOffset = stepOffset,
	sinkFor = sinkFor,
}
