-- Standalone tests for the Eldoria tools gameplay modules (markers, check). Run from the repository root:
--   lune run tests/studio-tools/gameplay.test.luau
-- The modules are loaded as source; the world is a small fake (instances, terrain, geometry queries).
-- The shell (core/Registry, core/Controller, core/InputState) is exercised only when it exists at
-- tools/studio/eldoria-tools/core or at the directory in the environment variable ELDORIA_TOOLS_SHELL.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local v3 = roblox.Vector3.new

local MODULE_DIR = "tools/studio/eldoria-tools/modules"

local function load(path: string, environment: any?): any
	return luau.load(fs.readFile(path), {
		debugName = path,
		environment = environment or { Vector3 = roblox.Vector3, Color3 = roblox.Color3 },
		injectGlobals = true,
	})()
end

local markers = load(MODULE_DIR .. "/markers.luau")
local check = load(MODULE_DIR .. "/check.luau")

-- Harness -------------------------------------------------------------------------------------------------------------

local passed, failed = 0, 0
local function case(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local function eq(actual: any, expected: any, label: string?)
	if actual ~= expected then
		error(
			string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)),
			2
		)
	end
end

local function truthy(value: any, label: string?)
	if not value then
		error((label or "value") .. " is not truthy", 2)
	end
end

local function near(actual: number, expected: number, label: string?)
	if math.abs(actual - expected) > 1e-6 then
		error(
			string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)),
			2
		)
	end
end

local function contains(list: { string }, needle: string): boolean
	for _, text in list do
		if string.find(text, needle, 1, true) then
			return true
		end
	end
	return false
end

local function throws(fn: () -> (), needle: string?, label: string?)
	local ok, err = pcall(fn)
	if ok then
		error((label or "call") .. " did not raise an error", 2)
	end
	if needle and not string.find(tostring(err), needle, 1, true) then
		error(
			string.format("%s: error '%s' does not contain '%s'", label or "call", tostring(err), needle),
			2
		)
	end
end

-- Fake instances -------------------------------------------------------------------------------------------------------

local CLASSES = {
	Part = { Part = true, BasePart = true },
	SpawnLocation = { SpawnLocation = true, Part = true, BasePart = true },
	MeshPart = { MeshPart = true, BasePart = true },
	Terrain = { Terrain = true, BasePart = true },
	Folder = { Folder = true },
	Model = { Model = true },
	Camera = { Camera = true },
	Tool = { Tool = true },
	Humanoid = { Humanoid = true },
	Workspace = { Workspace = true, Model = true },
	BoxHandleAdornment = { BoxHandleAdornment = true },
	SelectionBox = { SelectionBox = true },
}

local methods: any = {}
local meta: any = {}

local function setParent(node: any, parent: any)
	local old = rawget(node, "_parent")
	if old then
		local at = table.find(rawget(old, "_children"), node)
		if at then
			table.remove(rawget(old, "_children"), at)
		end
	end
	rawset(node, "_parent", parent)
	if parent then
		table.insert(rawget(parent, "_children"), node)
	end
end

meta.__index = function(self: any, key: string): any
	if key == "Parent" then
		return rawget(self, "_parent")
	end
	return methods[key]
end
meta.__newindex = function(self: any, key: string, value: any)
	if key == "Parent" then
		setParent(self, value)
	else
		rawset(self, key, value)
	end
end

function methods.GetChildren(self: any): { any }
	return table.clone(rawget(self, "_children"))
end
function methods.GetDescendants(self: any): { any }
	local out = {}
	local function walk(node: any)
		for _, child in rawget(node, "_children") do
			table.insert(out, child)
			walk(child)
		end
	end
	walk(self)
	return out
end
function methods.IsA(self: any, className: string): boolean
	return CLASSES[rawget(self, "ClassName")][className] == true
end
function methods.FindFirstChild(self: any, name: string): any
	for _, child in rawget(self, "_children") do
		if rawget(child, "Name") == name then
			return child
		end
	end
	return nil
end
function methods.FindFirstChildOfClass(self: any, className: string): any
	for _, child in rawget(self, "_children") do
		if rawget(child, "ClassName") == className then
			return child
		end
	end
	return nil
end
function methods.FindFirstChildWhichIsA(self: any, className: string, recursive: boolean?): any
	for _, child in rawget(self, "_children") do
		if child:IsA(className) then
			return child
		end
		if recursive then
			local found = child:FindFirstChildWhichIsA(className, true)
			if found then
				return found
			end
		end
	end
	return nil
end
-- Models: the explicit _pivot (test setup) or the position of the first part below, like a real bounding-box pivot.
function methods.GetPivot(self: any): any
	local pivot = rawget(self, "_pivot")
	if pivot then
		return { Position = pivot }
	end
	local first = methods.FindFirstChildWhichIsA(self, "BasePart", true)
	return { Position = if first then first.Position else v3(0, 0, 0) }
end
function methods.GetFullName(self: any): string
	local names = {}
	local node = self
	while node do
		table.insert(names, 1, rawget(node, "Name"))
		node = rawget(node, "_parent")
	end
	return table.concat(names, ".")
end
function methods.Destroy(self: any)
	setParent(self, nil)
	rawset(self, "_destroyed", true)
end
function methods.AddTag(self: any, tag: string)
	rawget(self, "_tags")[tag] = true
end
function methods.HasTag(self: any, tag: string): boolean
	return rawget(self, "_tags")[tag] == true
end
function methods.SetAttribute(self: any, key: string, value: any)
	rawget(self, "_attrs")[key] = value
end
function methods.GetAttribute(self: any, key: string): any
	return rawget(self, "_attrs")[key]
end
function methods.IsGrounded(self: any): boolean
	return rawget(self, "Anchored") == true or rawget(self, "_grounded") == true
end

local function newNode(className: string, name: string?): any
	assert(CLASSES[className] ~= nil, "unknown fake class " .. className)
	local node = setmetatable({}, meta)
	rawset(node, "ClassName", className)
	rawset(node, "Name", name or className)
	rawset(node, "_children", {})
	rawset(node, "_tags", {})
	rawset(node, "_attrs", {})
	if CLASSES[className].BasePart then
		rawset(node, "Anchored", false)
		rawset(node, "CanCollide", true)
		rawset(node, "Transparency", 0)
		rawset(node, "Size", v3(4, 1, 4))
		rawset(node, "Position", v3(0, 0, 0))
	end
	if className == "SpawnLocation" then
		rawset(node, "Enabled", true)
	end
	return node
end

-- Part helper: centre position and size, anchored, collidable, visible unless props say otherwise.
local function part(
	parent: any,
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	props: any?
): any
	local node = newNode((props and props.ClassName) or "Part", name)
	node.Position = v3(x, y, z)
	node.Size = v3(sx, sy, sz)
	node.Anchored = true
	for key, value in props or {} do
		if key == "tag" then
			node:AddTag(value)
		elseif key == "attr" then
			for k, v in value do
				node:SetAttribute(k, v)
			end
		elseif key ~= "ClassName" then
			rawset(node, key, value)
		end
	end
	node.Parent = parent
	return node
end

local function model(parent: any, name: string): any
	local node = newNode("Model", name)
	node.Parent = parent
	return node
end

-- A Model carrying a marker tag (and attributes) with an explicit pivot.
local function taggedModel(
	parent: any,
	name: string,
	tag: string,
	x: number,
	y: number,
	z: number,
	attr: any?
): any
	local node = model(parent, name)
	node:AddTag(tag)
	rawset(node, "_pivot", v3(x, y, z))
	for k, v in attr or {} do
		node:SetAttribute(k, v)
	end
	return node
end

-- A fake place: Workspace with Terrain. heights(x, z) is the dry terrain height (nil = no terrain).
local function newWorld(heights: ((number, number) -> number?)?)
	local ws = newNode("Workspace", "Workspace")
	local terrain = newNode("Terrain", "Terrain")
	terrain.Parent = ws
	local world: any = { ws = ws, terrain = terrain, logs = {}, yields = 0 }
	world.heights = heights or function()
		return 0
	end

	local function aabb(p: any): (number, number, number, number, number, number)
		local pos, size = p.Position, p.Size
		return pos.X - size.X / 2,
			pos.Y - size.Y / 2,
			pos.Z - size.Z / 2,
			pos.X + size.X / 2,
			pos.Y + size.Y / 2,
			pos.Z + size.Z / 2
	end
	local function ignored(p: any, ignore: { any }): boolean
		for _, node in ignore do
			local walk = p
			while walk do
				if walk == node then
					return true
				end
				walk = rawget(walk, "_parent")
			end
		end
		return false
	end
	local function parts(): { any }
		local out = {}
		for _, d in ws:GetDescendants() do
			if d:IsA("BasePart") and not d:IsA("Terrain") then
				table.insert(out, d)
			end
		end
		return out
	end
	world.probes = {
		terrainAt = function(x: number, z: number): number?
			return world.heights(x, z)
		end,
		-- First collidable thing from above must be terrain: any collidable part over (x, z) covers it.
		firstSolidIsTerrain = function(x: number, z: number): boolean
			for _, p in parts() do
				local x0, _, z0, x1, _, z1 = aabb(p)
				if p.CanCollide and x >= x0 and x <= x1 and z >= z0 and z <= z1 then
					return false
				end
			end
			return true
		end,
		raycastDown = function(x: number, y: number, z: number, depth: number, ignore: { any }): number?
			local best: number? = nil
			local t = world.heights(x, z)
			if t ~= nil and t <= y and t >= y - depth then
				best = t
			end
			for _, p in parts() do
				if p.CanCollide and not ignored(p, ignore) then
					local x0, _, z0, x1, y1, z1 = aabb(p)
					if x >= x0 and x <= x1 and z >= z0 and z <= z1 and y1 <= y and y1 >= y - depth then
						best = math.max(best or -math.huge, y1)
					end
				end
			end
			return best
		end,
		partsInBox = function(
			cx: number,
			cy: number,
			cz: number,
			sx: number,
			sy: number,
			sz: number,
			ignore: { any }
		): { any }
			local out = {}
			for _, p in parts() do
				if not ignored(p, ignore) then
					local x0, y0, z0, x1, y1, z1 = aabb(p)
					local eps = 1e-6
					if
						x0 < cx + sx / 2 - eps
						and x1 > cx - sx / 2 + eps
						and y0 < cy + sy / 2 - eps
						and y1 > cy - sy / 2 + eps
						and z0 < cz + sz / 2 - eps
						and z1 > cz - sz / 2 + eps
					then
						table.insert(out, p)
					end
				end
			end
			return out
		end,
		aabb = aabb,
		floorBelow = function(x: number, y: number, z: number, depth: number, ignore: any): number?
			return world.probes.raycastDown(x, y, z, depth, { ignore })
		end,
	}
	world.services = {
		Terrain = terrain,
		Workspace = ws,
		newInstance = newNode,
		probes = world.probes,
		yield = function()
			world.yields += 1
		end,
		log = function(message: string)
			table.insert(world.logs, message)
		end,
		sampleHeight = function(x: number, z: number): number
			return world.heights(x, z) or 0
		end,
		folderFor = function(id: string): any
			local root = ws:FindFirstChild("EldoriaTools")
			if not root then
				root = newNode("Folder", "EldoriaTools")
				root.Parent = ws
			end
			local folder = root:FindFirstChild(id)
			if not folder then
				folder = newNode("Folder", id)
				folder.Parent = root
			end
			return folder
		end,
	}
	return world
end

-- Contract shape (mirrors core/Registry.validate, which is also run when the shell is present) -----------------------

local function shapeErrors(def: any): { string }
	local errors = {}
	local function bad(message: string)
		table.insert(errors, message)
	end
	if type(def.id) ~= "string" or not string.match(def.id, "^[a-z0-9][a-z0-9_%-]*$") then
		bad("id")
	end
	if type(def.title) ~= "string" or def.title == "" then
		bad("title")
	end
	if not ({ point = true, path = true, area = true, none = true })[def.inputs] then
		bad("inputs")
	end
	local seen = {}
	for _, p in def.params do
		if type(p.key) ~= "string" or seen[p.key] or type(p.label) ~= "string" then
			bad("param " .. tostring(p.key))
		end
		seen[p.key] = true
		if p.type == "number" then
			if
				type(p.default) ~= "number"
				or (p.min ~= nil and p.default < p.min)
				or (p.max ~= nil and p.default > p.max)
			then
				bad("number default " .. p.key)
			end
		elseif p.type == "boolean" then
			if type(p.default) ~= "boolean" then
				bad("boolean default " .. p.key)
			end
		elseif p.type == "choice" then
			if type(p.options) ~= "table" or #p.options == 0 or not table.find(p.options, p.default) then
				bad("choice " .. p.key)
			end
		else
			bad("type " .. p.key)
		end
	end
	for _, fn in { "plan", "apply", "remove" } do
		if type(def[fn]) ~= "function" then
			bad(fn)
		end
	end
	return errors
end

local function defaultsOf(def: any): any
	local out = {}
	for _, p in def.params do
		out[p.key] = p.default
	end
	return out
end

-- markers: plan -------------------------------------------------------------------------------------------------------

local function flat(_x: number, _z: number): number
	return 0
end

local function planKind(kind: string, extra: any?, point: any?): any
	local params = defaultsOf(markers)
	params.kind = kind
	for key, value in extra or {} do
		params[key] = value
	end
	return markers.plan(params, { point = point or { x = 10, y = 5, z = -20 } }, flat)
end

case("contract: markers and check have a valid shape", function()
	eq(#shapeErrors(markers), 0, "markers")
	eq(#shapeErrors(check), 0, "check")
	eq(markers.id, "markers")
	eq(markers.inputs, "point")
	eq(check.id, "check")
	eq(check.inputs, "none")
	eq(markers.params[1].key, "kind")
	eq(#markers.params[1].options, 7)
end)

case("markers plan: Expeditionsstart", function()
	local plan = planKind("Expeditionsstart")
	eq(plan.className, "Part")
	eq(plan.tag, "RunStart")
	eq(plan.baseName, "RunStart")
	eq(plan.position.x, 10)
	eq(plan.position.y, 6, "centre = base + 1")
	eq(plan.position.z, -20)
	eq(plan.size.x, 4)
	eq(plan.size.y, 1)
	eq(plan.size.z, 4)
	eq(next(plan.attributes), nil, "no attributes")
	truthy(contains(plan.warnings, "ALLE berechneten Startpunkte"), "replaces all computed starts")
end)

case("markers plan: Spawnzone radius, fallback wording and spawn radius", function()
	local plan = planKind("Spawnzone", { radius = 40 })
	eq(plan.tag, "SpawnZone")
	eq(plan.attributes.Radius, 40)
	truthy(contains(plan.warnings, "Ausweich"), "fallback")
	truthy(contains(plan.warnings, "10 Studs"), "40 * 0.25 = 10")
	local big = planKind("Spawnzone", { radius = 200 })
	truthy(contains(big.warnings, "30 Studs"), "capped at 30")
	local huge = planKind("Spawnzone", { radius = 99999 })
	eq(huge.attributes.Radius, 200, "radius clamped")
	local bad = planKind("Spawnzone", { radius = 0 / 0 })
	eq(bad.attributes.Radius, 40, "NaN radius falls back to the default")
end)

case("markers plan: Spawnpunkt is a SpawnLocation with the pad bottom on the surface", function()
	local plan = planKind("Spawnpunkt")
	eq(plan.className, "SpawnLocation")
	eq(plan.tag, nil)
	near(plan.position.y, 5.5)
	truthy(contains(plan.warnings, "ersten"), "first SpawnLocation warning")
	truthy(contains(plan.warnings, "Enabled"), "regardless of Enabled")
end)

case("markers plan: Extraktion, Beute and Gegnerlager attributes", function()
	local extraction = planKind("Extraktion")
	eq(extraction.tag, "ExtractionPoint")
	eq(extraction.attributes.Kind, "Free")
	local loot = planKind("Beute")
	eq(loot.tag, "LootContainer")
	eq(next(loot.attributes), nil)
	local camp = planKind("Gegnerlager", { boss = false })
	eq(camp.tag, "EnemyCamp")
	eq(camp.attributes.Boss, false)
	truthy(contains(camp.warnings, "ALLE berechneten Lager"))
	eq(planKind("Gegnerlager", { boss = true }).attributes.Boss, true)
	eq(camp.attributes.GuardRadius, 90)
	eq(planKind("Gegnerlager", { guardRadius = 9999 }).attributes.GuardRadius, 250, "the game's limit")
end)

case("markers: the points of a patrol are numbered in the order they are placed, per way", function()
	local world = newWorld()
	local function place(route: number): any
		local plan = planKind("Patrouille", { route = route, loop = true })
		eq(plan.tag, "EnemyPatrol")
		return markers.apply(plan, world.services).instance
	end
	local first, second, other = place(1), place(1), place(2)
	eq(first:GetAttribute("Route"), "Weg 1")
	eq(first:GetAttribute("Loop"), true)
	eq(first:GetAttribute("Order"), 1)
	eq(second:GetAttribute("Order"), 2)
	eq(other:GetAttribute("Route"), "Weg 2")
	eq(other:GetAttribute("Order"), 1, "every way counts for itself")
end)

case("markers plan: the clicked surface is the base, not the terrain sampler", function()
	-- building floor 40 studs above the terrain: the marker stands on the floor that was clicked
	local params = defaultsOf(markers)
	local plan = markers.plan(params, { point = { x = 0, y = 120, z = 0 } }, function()
		return 80
	end)
	eq(plan.position.y, 121)
	eq(plan.base, 120)
	-- without a clicked height the sampler fills in
	local sampled = markers.plan(params, { point = { x = 0, z = 0 } }, function()
		return 80
	end)
	eq(sampled.position.y, 81)
	params.kind = "Spawnpunkt"
	near(markers.plan(params, { point = { x = 0, y = 120, z = 0 } }, flat).position.y, 120.5)
end)

case("markers plan: invalid input is rejected with an error", function()
	local params = defaultsOf(markers)
	throws(function()
		markers.plan(params, nil, flat)
	end, "Punkt", "nil input")
	throws(function()
		markers.plan(params, {}, flat)
	end, "Punkt", "no point")
	throws(function()
		markers.plan(params, { point = { x = 0 / 0, y = 0, z = 0 } }, flat)
	end, "endlich", "NaN x")
	throws(function()
		markers.plan(params, { point = { x = 0, y = 0, z = math.huge } }, flat)
	end, "endlich", "inf z")
	throws(function()
		markers.plan(params, { point = { x = 0, y = 0 / 0, z = 0 } }, flat)
	end, "Höhe", "NaN y")
	throws(function()
		markers.plan(params, { point = { x = 0, z = 0 } }, function()
			return 0 / 0
		end)
	end, "Höhe", "NaN sampler")
	throws(function()
		markers.plan({ kind = "Unsinn" }, { point = { x = 0, y = 0, z = 0 } }, flat)
	end, "Markerart", "unknown kind")
end)

-- markers: apply and remove ----------------------------------------------------------------------------------------------

local function markerTools(world: any): any
	return world.ws:FindFirstChild("EldoriaTools")
end

case("markers apply: part properties, tag, attributes and editor adornment", function()
	local world = newWorld()
	local plan = planKind("Extraktion", nil, { x = 3, y = 0, z = 4 })
	local record = markers.apply(plan, world.services)
	local folder = markerTools(world):FindFirstChild("markers")
	local marker = folder:FindFirstChild("ExtractionPoint_1")
	truthy(marker, "marker exists")
	eq(marker.Anchored, true)
	eq(marker.CanCollide, false)
	eq(marker.CanTouch, false)
	eq(marker.CanQuery, false)
	eq(marker.Transparency, 1)
	eq(marker.Position.Y, 1)
	eq(marker.Size.X, 4)
	truthy(marker:HasTag("ExtractionPoint"), "tag")
	eq(marker:GetAttribute("Kind"), "Free")
	local adornment = marker:FindFirstChild("Editoranzeige")
	truthy(adornment, "adornment child")
	eq(adornment.Adornee, marker)
	eq(adornment.AlwaysOnTop, true)
	eq(adornment.Archivable, false)
	truthy(string.find(record.summary, "Extraktion"), "German summary")
	truthy(contains(world.logs, "[Marker]"), "warnings are logged")
end)

case("markers apply: SpawnLocation is neutral, has no duration and no tag", function()
	local world = newWorld()
	markers.apply(planKind("Spawnpunkt"), world.services)
	local spawn = markerTools(world):FindFirstChild("markers"):FindFirstChild("SpawnPoint_1")
	eq(spawn.ClassName, "SpawnLocation")
	eq(spawn.Neutral, true)
	eq(spawn.Duration, 0)
	eq(spawn.CanCollide, false)
	for _, tag in { "RunStart", "SpawnZone", "ExtractionPoint", "LootContainer", "EnemyCamp" } do
		eq(spawn:HasTag(tag), false, tag)
	end
end)

case("markers apply: names are unique and counted", function()
	local world = newWorld()
	local folder = world.services.folderFor("markers")
	part(folder, "RunStart_1", 0, 0, 0, 4, 1, 4) -- the designer's own marker
	local a = markers.apply(planKind("Expeditionsstart"), world.services)
	local b = markers.apply(planKind("Expeditionsstart"), world.services)
	eq(a.name, "RunStart_2")
	eq(b.name, "RunStart_3")
	eq(markers.apply(planKind("Gegnerlager"), world.services).name, "EnemyCamp_1")
end)

case("markers remove: only the own instance goes, siblings and existing folders stay", function()
	local world = newWorld()
	local folder = world.services.folderFor("markers")
	local sibling = part(folder, "RunStart_1", 0, 0, 0, 4, 1, 4)
	local record = markers.apply(planKind("Expeditionsstart"), world.services)
	eq(record.folderCreated, false)
	local summary = markers.remove(record, world.services)
	truthy(summary.summary ~= nil)
	eq(record.instance.Parent, nil, "own marker destroyed")
	eq(sibling.Parent, folder, "sibling kept")
	eq(folder.Parent ~= nil, true, "pre-existing folder kept")
end)

case("markers remove: a folder created by apply goes only when empty", function()
	local world = newWorld()
	local record = markers.apply(planKind("Beute"), world.services)
	eq(record.folderCreated, true)
	local folder = record.folder
	markers.remove(record, world.services)
	eq(folder.Parent, nil, "created and empty folder destroyed")
	truthy(markerTools(world), "root folder kept")

	-- the designer put something into the created folder: it stays
	local second = markers.apply(planKind("Beute"), world.services)
	local keeper = part(second.folder, "Mine", 0, 0, 0, 1, 1, 1)
	markers.remove(second, world.services)
	eq(keeper.Parent, second.folder)
	eq(second.folder.Parent ~= nil, true, "non-empty folder kept")
	-- removing twice is harmless
	markers.remove(second, world.services)
end)

case("markers apply without folderFor builds its own folders", function()
	local world = newWorld()
	local services = {
		Terrain = world.terrain,
		Workspace = world.ws,
		newInstance = newNode,
		probes = world.probes,
	}
	local record = markers.apply(planKind("Spawnzone"), services)
	truthy(world.ws:FindFirstChild("EldoriaTools"):FindFirstChild("markers"):FindFirstChild("SpawnZone_1"))
	eq(record.folderCreated, true)
end)

-- markers: apply-time terrain warnings -----------------------------------------------------------------------------------

local function applyWarnings(kind: string, base: number, probes: any, extra: any?): { string }
	local world = newWorld()
	world.services.probes = probes
	local plan = planKind(kind, extra, { x = 0, y = base, z = 0 })
	return markers.apply(plan, world.services).warnings
end

local function terrainProbe(height: number?, floor: number?): any
	return {
		terrainAt = function()
			return height
		end,
		floorBelow = function()
			return floor
		end,
	}
end

case("markers warnings: no dry terrain, per kind", function()
	local none = terrainProbe(nil, nil)
	truthy(contains(applyWarnings("Expeditionsstart", 10, none), "kein Spawn"), "RunStart gets no spawn")
	truthy(
		contains(applyWarnings("Spawnzone", 10, none), "In der Mitte der Zone liegt kein trockenes Gelände")
	)
	truthy(contains(applyWarnings("Extraktion", 10, none), "Höhe des Markers"))
	truthy(
		contains(applyWarnings("Gegnerlager", 10, none), "keine Gegnerplätze")
			or contains(applyWarnings("Gegnerlager", 10, none), "entstehen keine")
	)
end)

case("markers warnings: terrain more than 4 studs from the clicked surface", function()
	local function count(kind: string, base: number, terrain: number): number
		local n = 0
		for _, w in applyWarnings(kind, base, terrainProbe(terrain, 0)) do
			if string.find(w, "angeklickte Fläche", 1, true) and string.find(w, "Unterschied", 1, true) then
				n += 1
			end
		end
		return n
	end
	eq(count("Expeditionsstart", 20, 0), 1, "20 apart")
	eq(count("Spawnzone", 20, 0), 1)
	eq(count("Extraktion", 20, 0), 1)
	eq(count("Gegnerlager", 20, 0), 1)
	eq(count("Expeditionsstart", 4, 0), 0, "exactly 4 is fine")
	eq(count("Expeditionsstart", 3, 0), 0)
	eq(count("Expeditionsstart", -4.5, 0), 1, "terrain above the clicked surface")
	-- Spawnpunkt is used as it stands: never a terrain warning
	eq(count("Spawnpunkt", 50, 0), 0)
end)

case("markers warnings: Beute floor rule (ChestPlacement.selectOnFloor)", function()
	-- marker centre = base + 1 = 21; floor at the clicked surface 20: nothing to warn about
	local ok = applyWarnings("Beute", 20, terrainProbe(0, 20))
	eq(#ok, 1, "only the plan note")
	-- terrain above markerY + 2: the marker height is ignored
	local buried = applyWarnings("Beute", 20, terrainProbe(30, 20))
	truthy(contains(buried, "unter dem Gelände"), "marker below terrain")
	truthy(contains(buried, "ignoriert"))
	-- terrain exactly markerY + 2 still counts as usable
	eq(#applyWarnings("Beute", 20, terrainProbe(23, 20)), 1, "terrain = markerY + 2 is not above")
	-- no floor: only a fallback to nearby spots
	local noFloor = applyWarnings("Beute", 20, terrainProbe(0, nil))
	truthy(contains(noFloor, "weicht sonst auf offenes Gelände"), "fallback wording")
	truthy(contains(noFloor, "Umkreis von 6 Studs"))
	eq(
		markers.floorOk({ x = 0, y = 21, z = 0 }, function()
			return 20
		end),
		true
	)
	local calls = 0
	eq(
		markers.floorOk({ x = 0, y = 21, z = 0 }, function(_x, y, _z, depth)
			calls += 1
			eq(y, 23, "ray starts 2 above the marker")
			eq(depth, 14, "depth 14")
			return if calls == 2 then 20.5 else 20
		end),
		false,
		"spread 0.5 > 0.25"
	)
	eq(calls, 5, "five footprint samples")
end)

case("markers apply: a failing probe becomes a warning, the marker stays", function()
	local world = newWorld()
	world.services.probes = {
		terrainAt = function()
			error("boom")
		end,
	}
	local record = markers.apply(planKind("Expeditionsstart"), world.services)
	truthy(contains(record.warnings, "fehlgeschlagen"))
	eq(record.instance.Parent ~= nil, true)
end)

-- check: pure decisions ------------------------------------------------------------------------------------------------------

case("check pure: by-design names", function()
	truthy(check.isByDesign("LeafBush", "Tree"))
	truthy(check.isByDesign("Part", "Flower_Patch"))
	truthy(check.isByDesign("PORTAL_Frame", "x"))
	truthy(check.isByDesign("a", "Waterfall"))
	for _, word in { "banner", "grass", "reed", "litter", "particle", "anchor" } do
		truthy(check.isByDesign("X" .. word, "Y"), word)
	end
	eq(check.isByDesign("Wall", "House"), false)
end)

case("check pure: collision candidate rules", function()
	local base = {
		transparency = 0,
		canCollide = false,
		sizeX = 10,
		sizeY = 10,
		sizeZ = 10,
		minSize = 4,
		partName = "Rock",
		modelName = "Cliff",
	}
	local function with(change: any): any
		local f = table.clone(base)
		for key, value in change do
			f[key] = value
		end
		return check.collisionCandidate(f)
	end
	eq(with({}), "candidate")
	eq(with({ transparency = 0.95 }), "skip", "invisible")
	eq(with({ transparency = 0.94 }), "candidate", "just visible")
	eq(with({ canCollide = true }), "skip")
	eq(with({ sizeX = 100, sizeY = 3, sizeZ = 3 }), "skip", "only one large extent")
	eq(with({ sizeX = 100, sizeY = 4, sizeZ = 3 }), "candidate", "two extents >= minSize")
	eq(with({ partName = "SmallBush" }), "ignored")
	eq(with({ modelName = "FLOWERBED" }), "ignored", "case-insensitive model name")
	eq(with({ transparency = 1, partName = "Bush" }), "skip", "skip beats ignored")
end)

case("check pure: core box is half the box around the centre", function()
	local core = check.coreBox(0, 0, 0, 10, 20, 30)
	eq(core.cx, 5)
	eq(core.cy, 10)
	eq(core.cz, 15)
	eq(core.sx, 5)
	eq(core.sy, 10)
	eq(core.sz, 15)
end)

case("check pure: sample gap and floating verdict", function()
	eq(check.sampleGap(10, 8, nil), 2, "hit below")
	eq(check.sampleGap(10, nil, 12), 0, "embedded: terrain above the bottom")
	eq(check.sampleGap(10, nil, 10), 0, "terrain at the bottom")
	eq(check.sampleGap(10, nil, 9.9), math.huge, "terrain below, no hit")
	eq(check.sampleGap(10, nil, nil), math.huge, "no ground")
	local verdict, gap = check.floatingVerdict({ 5, 3, 7, 4, 6 }, false, 1)
	eq(verdict, "floating")
	eq(gap, 3)
	eq((check.floatingVerdict({ 5, 0.5, 7 }, false, 1)), "ok", "one sample within tolerance")
	eq((check.floatingVerdict({ 5, 5 }, true, 1)), "ok", "slab support")
	eq((check.floatingVerdict({ 1, 1 }, false, 1)), "ok", "gap equal to tolerance")
	eq((check.floatingVerdict({ math.huge }, false, 1)), "floating")
end)

case("check pure: pad and marker verdicts", function()
	local function pad(change: any): { string }
		local f = { terrainY = 0, groundY = 0, padTop = 1, padBottom = 0, tolerance = 1, blocked = false }
		for key, value in change do
			f[key] = value
		end
		return check.padVerdict(f)
	end
	eq(#pad({}), 0)
	eq(pad({ padTop = -0.5, padBottom = -1.5 })[1], "buried")
	eq(#pad({ padTop = -0.05 }), 0, "buried only beyond 0.1")
	eq(pad({ padTop = 6, padBottom = 5, groundY = 0 })[1], "floating")
	eq(
		check.padVerdict({ padTop = 1, padBottom = 0, tolerance = 1, blocked = false })[1],
		"noGround",
		"neither terrain nor ground ray"
	)
	eq(#pad({ groundY = nil }), 0, "terrain but ray started inside it")
	eq(pad({ blocked = true })[1], "blocked")
	eq(check.markerVerdict({ terrainY = nil, covered = true, blocked = true })[1], "noTerrain")
	eq(
		#check.markerVerdict({ terrainY = nil, covered = true, blocked = true }),
		1,
		"no headroom without terrain"
	)
	local both = check.markerVerdict({ terrainY = 0, covered = true, blocked = true })
	eq(both[1], "covered")
	eq(both[2], "blocked")
	eq(#check.markerVerdict({ terrainY = 0, covered = false, blocked = false }), 0)
end)

case("check pure: collector keeps a budget per kind but counts everything", function()
	local c = check.collector(2)
	for i = 1, 5 do
		c.add("anchoring", { i = i })
	end
	c.add("collision", { i = 1 })
	eq(c.totals.anchoring, 5)
	eq(#c.findings.anchoring, 2)
	eq(c.totals.collision, 1)
	eq(#c.findings.collision, 1, "other kinds are not starved")
	eq(c.total, 6)
end)

case("check plan: config only and sanitised", function()
	local plan = check.plan({ floating = false, tolerance = -5, minSize = 0 / 0, maxFindings = 99999.7 })
	eq(plan.floating, false)
	eq(plan.collision, true)
	eq(plan.tolerance, 0)
	eq(plan.minSize, 4)
	eq(plan.maxFindings, 5000)
	eq(check.plan(defaultsOf(check)).maxFindings, 200)
end)

-- check: apply on a fake world -------------------------------------------------------------------------------------------------

local function kindsOf(record: any, kind: string): { any }
	local out = {}
	for _, finding in record.findings do
		if finding.kind == kind then
			table.insert(out, finding)
		end
	end
	return out
end

local function hasFor(record: any, kind: string, name: string): boolean
	for _, finding in kindsOf(record, kind) do
		if finding.instance.Name == name then
			return true
		end
	end
	return false
end

local function runCheck(world: any, change: any?): any
	local params = defaultsOf(check)
	for key, value in change or {} do
		params[key] = value
	end
	return check.apply(check.plan(params), world.services)
end

-- Collision rules.
case(
	"check collision: rock without collision is reported, proxy colliders and ignored names are not",
	function()
		local world = newWorld()
		-- tree: visible leaves without collision, an invisible TrunkCollider inside the core, a visible trunk
		local tree = model(world.ws, "Tree")
		part(tree, "Trunk", 0, 5, 0, 2, 10, 2)
		part(tree, "Leaves", 0, 12, 0, 10, 6, 10, { CanCollide = false })
		part(tree, "TrunkCollider", 0, 12, 0, 2, 10, 2, { Transparency = 1 })
		-- rock: visible, big, no collision, nothing inside
		local rock = model(world.ws, "Rock")
		part(rock, "Stone", 50, 4, 0, 8, 8, 8, { CanCollide = false })
		-- by design
		local shrub = model(world.ws, "BushModel")
		part(shrub, "Leaves", 100, 3, 0, 6, 6, 6, { CanCollide = false })
		local patch = model(world.ws, "Meadow")
		part(patch, "FlowerBed", 150, 3, 0, 6, 6, 6, { CanCollide = false })
		-- small decoration below minSize
		local pebble = model(world.ws, "Pebbles")
		part(pebble, "Pebble", 200, 1, 0, 2, 2, 2, { CanCollide = false })
		local record = runCheck(world, { floating = false, anchoring = false, spawns = false })
		local findings = kindsOf(record, "collision")
		eq(#findings, 1, "only the rock")
		eq(findings[1].instance, rock)
		eq(findings[1].path, "Workspace.Rock")
		truthy(string.find(findings[1].message, "Stone", 1, true), "German message names the part")
		eq(record.ignored, 2, "bush leaves and flower bed counted as ignored")
		eq(record.totals.collision, 1)
	end
)

case("check collision: one finding per top-level model, loose parts and folders", function()
	local world = newWorld()
	local house = model(world.ws, "House")
	part(house, "WallA", 0, 5, 0, 10, 10, 1, { CanCollide = false })
	part(house, "WallB", 20, 5, 0, 10, 10, 1, { CanCollide = false })
	local folder = newNode("Folder", "Props")
	folder.Parent = world.ws
	local nested = model(folder, "Statue")
	part(nested, "Base", 100, 5, 0, 8, 8, 8, { CanCollide = false })
	part(folder, "LooseBlock", 200, 5, 0, 8, 8, 8, { CanCollide = false })
	local record = runCheck(world, { floating = false, anchoring = false, spawns = false })
	eq(#kindsOf(record, "collision"), 3, "House, Statue, LooseBlock")
	truthy(hasFor(record, "collision", "House"))
	truthy(hasFor(record, "collision", "Statue"))
	truthy(hasFor(record, "collision", "LooseBlock"))
end)

case(
	"check skips: Humanoid models, Tools, Camera, EldoriaTools/check, tagged markers and SpawnLocations",
	function()
		local world = newWorld()
		local npc = model(world.ws, "Npc")
		newNode("Humanoid").Parent = npc
		part(npc, "Body", 0, 10, 0, 8, 8, 8, { CanCollide = false, Anchored = false })
		local tool = newNode("Tool", "Sword")
		tool.Parent = world.ws
		part(tool, "Handle", 0, 30, 0, 8, 8, 8, { CanCollide = false, Anchored = false })
		newNode("Camera").Parent = world.ws
		local tools = world.services.folderFor("check")
		part(tools, "Leftover", 0, 40, 0, 8, 8, 8, { CanCollide = false, Anchored = false })
		-- a visible tagged marker: not a collision or floating candidate
		part(world.ws, "RunStart_1", 300, 80, 0, 6, 6, 6, { CanCollide = false, tag = "RunStart" })
		part(world.ws, "Pad", 400, 80, 0, 6, 6, 6, { ClassName = "SpawnLocation", CanCollide = false })
		local record = runCheck(world, { spawns = false, anchoring = false })
		eq(#record.findings, 0, "nothing reported")
		local anchoring = runCheck(world, { floating = false, collision = false, spawns = false })
		eq(#anchoring.findings, 0, "anchoring skips the Humanoid model, Tool and EldoriaTools/check too")
	end
)

-- Floating rules.
case("check floating: embedded, proxy, wall on a beam, hovering and airborne objects", function()
	local world = newWorld()
	-- embedded boulder: bottom 3 below the terrain surface
	part(world.ws, "Boulder", 0, 0, 0, 6, 6, 6)
	-- resting on terrain
	part(world.ws, "Crate", 20, 1, 0, 2, 2, 2)
	-- a wall whose five sample rays all miss the beam that carries it: slab support
	part(world.ws, "Pillar", 100, 10, 0, 40, 20, 40, { CanCollide = false, Transparency = 1 }) -- invisible, not support
	part(world.ws, "Beam", 104, 10, 0, 2, 40, 2) -- tall beam from y -10 to 30
	part(world.ws, "Wall", 100, 35, 0, 20, 10, 1) -- bottom 30
	-- hovering 3.5 above terrain
	part(world.ws, "Hover", 300, 5.5, 0, 4, 4, 4)
	-- high in the air
	part(world.ws, "Balloon", 400, 80, 0, 4, 4, 4)
	-- within tolerance
	part(world.ws, "Almost", 500, 1.5, 0, 2, 2, 2)
	local record = runCheck(world, { collision = false, anchoring = false, spawns = false })
	local floating = kindsOf(record, "floating")
	truthy(hasFor(record, "floating", "Hover"), "hovering")
	truthy(hasFor(record, "floating", "Balloon"), "airborne")
	eq(hasFor(record, "floating", "Boulder"), false, "embedded is grounded")
	eq(hasFor(record, "floating", "Crate"), false)
	eq(hasFor(record, "floating", "Wall"), false, "wall supported by the beam under its slab")
	eq(hasFor(record, "floating", "Almost"), false, "within tolerance")
	eq(hasFor(record, "floating", "Beam"), false, "beam reaches the terrain")
	for _, finding in floating do
		if finding.instance.Name == "Hover" then
			truthy(string.find(finding.message, "3.5", 1, true), "gap in the message")
			near(finding.position.y, 3.5)
		end
	end
end)

case("check floating: a model is judged as one object, invisible parts do not count", function()
	local world = newWorld()
	local hut = model(world.ws, "Hut")
	part(hut, "Floor", 0, 0.5, 0, 10, 1, 10)
	part(hut, "Roof", 0, 10, 0, 12, 1, 12)
	part(hut, "Ghost", 0, -50, 0, 2, 2, 2, { Transparency = 1, CanCollide = false })
	local floaty = model(world.ws, "Raft")
	part(floaty, "Planks", 200, 30, 0, 10, 1, 10)
	part(floaty, "Mast", 200, 36, 0, 1, 10, 1)
	local record = runCheck(world, { collision = false, anchoring = false, spawns = false })
	eq(hasFor(record, "floating", "Hut"), false)
	truthy(hasFor(record, "floating", "Raft"))
	eq(#kindsOf(record, "floating"), 1)
end)

-- Anchoring.
case("check anchoring: unanchored and ungrounded parts only", function()
	local world = newWorld()
	part(world.ws, "Loose", 0, 0.5, 0, 1, 1, 1, { Anchored = false })
	part(world.ws, "Welded", 10, 0.5, 0, 1, 1, 1, { Anchored = false, _grounded = true })
	part(world.ws, "Fixed", 20, 0.5, 0, 1, 1, 1)
	local record = runCheck(world, { collision = false, floating = false, spawns = false })
	local findings = kindsOf(record, "anchoring")
	eq(#findings, 1)
	eq(findings[1].instance.Name, "Loose")
end)

-- Spawns.
case("check spawns: RunStart and SpawnZone (dry terrain, covered, headroom, centre only)", function()
	local function ground(x: number, _z: number): number?
		if x >= 400 then
			return nil
		end
		return 0
	end
	local world = newWorld(ground)
	-- the marker height does not matter: this one floats 50 above the terrain
	part(world.ws, "OkStart", 0, 50, 0, 4, 1, 4, { CanCollide = false, Transparency = 1, tag = "RunStart" })
	part(world.ws, "WetStart", 500, 1, 0, 4, 1, 4, { CanCollide = false, Transparency = 1, tag = "RunStart" })
	-- roof over the zone centre: covered and blocked
	part(
		world.ws,
		"RoofedZone",
		100,
		1,
		0,
		4,
		1,
		4,
		{ CanCollide = false, Transparency = 1, tag = "SpawnZone" }
	)
	part(world.ws, "Roof", 100, 4, 0, 10, 1, 10)
	-- blocked sideways but open above the centre
	part(
		world.ws,
		"SideBlocked",
		200,
		1,
		0,
		4,
		1,
		4,
		{ CanCollide = false, Transparency = 1, tag = "RunStart" }
	)
	part(world.ws, "Post", 201.5, 3, 0, 1, 6, 1)
	local record = runCheck(world, { collision = false, floating = false, anchoring = false })
	local function messagesFor(name: string): { string }
		local out = {}
		for _, f in kindsOf(record, "spawns") do
			if f.instance.Name == name then
				table.insert(out, f.message)
			end
		end
		return out
	end
	eq(#messagesFor("OkStart"), 0, "marker Y is ignored, terrain decides")
	local wet = messagesFor("WetStart")
	eq(#wet, 1, "no dry terrain: error finding, headroom skipped")
	truthy(string.find(wet[1], "kein trockenes Gelände", 1, true))
	local roofed = messagesFor("RoofedZone")
	eq(#roofed, 2, "covered and blocked are independent")
	truthy(contains(roofed, "überdacht"))
	truthy(contains(roofed, "Kopfraum"))
	truthy(contains(roofed, "nur die Mitte geprüft"), "SpawnZone is centre-only")
	local side = messagesFor("SideBlocked")
	eq(#side, 1, "only the headroom box is hit")
	truthy(string.find(side[1], "Kopfraum", 1, true))
	truthy(string.find(record.summary, "Spawnzonen nur in der Mitte", 1, true), "summary says centre-only")
end)

case(
	"check spawns: SpawnLocation buried, hovering, disabled, grounded on a part, no ground, headroom",
	function()
		local function ground(x: number, _z: number): number?
			if x >= 900 then
				return nil
			end
			return 0
		end
		local world = newWorld(ground)
		local function pad(name: string, x: number, y: number, props: any?): any
			local p = { ClassName = "SpawnLocation" }
			for key, value in props or {} do
				p[key] = value
			end
			return part(world.ws, name, x, y, 0, 4, 1, 4, p)
		end
		pad("Good", 0, 0.5)
		pad("Buried", 100, -1)
		pad("Hover", 200, 5.5)
		pad("HoverNoCollide", 300, 5.5, { CanCollide = false })
		pad("Disabled", 400, 5.5, { Enabled = false })
		part(world.ws, "Platform", 500, 10, 0, 10, 20, 10) -- top at 20
		pad("OnPlatform", 500, 20.5)
		pad("Void", 900, 5)
		pad("Covered", 600, 0.5)
		part(world.ws, "Beam", 600, 5, 0, 10, 1, 10)
		local record = runCheck(world, { collision = false, floating = false, anchoring = false })
		local function msg(name: string): string?
			for _, f in kindsOf(record, "spawns") do
				if f.instance.Name == name then
					return f.message
				end
			end
			return nil
		end
		eq(msg("Good"), nil)
		truthy(msg("Buried") and string.find(msg("Buried") :: string, "steckt im Boden", 1, true), "buried")
		truthy(msg("Hover") and string.find(msg("Hover") :: string, "schwebt 5.0", 1, true), "hovering")
		truthy(
			msg("HoverNoCollide") and string.find(msg("HoverNoCollide") :: string, "schwebt", 1, true),
			"CanCollide ignored"
		)
		truthy(
			msg("Disabled") and string.find(msg("Disabled") :: string, "deaktiviert", 1, true),
			"disabled mentioned"
		)
		eq(msg("OnPlatform"), nil, "pad standing on a collidable part has ground")
		truthy(msg("Void") and string.find(msg("Void") :: string, "kein Boden", 1, true), "no ground")
		truthy(
			msg("Covered") and string.find(msg("Covered") :: string, "Kopfraum", 1, true),
			"headroom above the pad top"
		)
	end
)

case("check spawns: ExtractionPoint needs Kind Free", function()
	local world = newWorld()
	part(
		world.ws,
		"Free",
		0,
		1,
		0,
		4,
		1,
		4,
		{ Transparency = 1, CanCollide = false, tag = "ExtractionPoint", attr = { Kind = "Free" } }
	)
	part(
		world.ws,
		"Key",
		10,
		1,
		0,
		4,
		1,
		4,
		{ Transparency = 1, CanCollide = false, tag = "ExtractionPoint", attr = { Kind = "Key" } }
	)
	part(
		world.ws,
		"Unset",
		20,
		1,
		0,
		4,
		1,
		4,
		{ Transparency = 1, CanCollide = false, tag = "ExtractionPoint" }
	)
	local record = runCheck(world, { collision = false, floating = false, anchoring = false })
	eq(#kindsOf(record, "spawns"), 2)
	eq(hasFor(record, "spawns", "Free"), false)
	truthy(hasFor(record, "spawns", "Key"))
	truthy(hasFor(record, "spawns", "Unset"))
	truthy(string.find(kindsOf(record, "spawns")[1].message, "ignoriert", 1, true))
end)

case("check: objects under EldoriaTools/markers are checked, EldoriaTools/check is not", function()
	local function ground(x: number, _z: number): number?
		if x >= 400 then
			return nil
		end
		return 0
	end
	local world = newWorld(ground)
	local markersFolder = world.services.folderFor("markers")
	-- a marker placed by the markers tool, over water
	part(
		markersFolder,
		"RunStart_1",
		500,
		1,
		0,
		4,
		1,
		4,
		{ CanCollide = false, Transparency = 1, tag = "RunStart" }
	)
	-- an unanchored part next to it: also checked
	part(markersFolder, "Stray", 10, 0.5, 0, 1, 1, 1, { Anchored = false })
	-- faulty things in the own folder: ignored
	local own = world.services.folderFor("check")
	part(own, "Leftover", 0, 40, 0, 8, 8, 8, { CanCollide = false, Anchored = false })
	part(own, "WetStart", 500, 1, 0, 4, 1, 4, { CanCollide = false, tag = "RunStart" })
	part(own, "BadPad", 600, 5, 0, 4, 1, 4, { ClassName = "SpawnLocation" })
	local record = runCheck(world)
	eq(#kindsOf(record, "spawns"), 1, "only the marker under EldoriaTools/markers")
	truthy(hasFor(record, "spawns", "RunStart_1"))
	truthy(hasFor(record, "anchoring", "Stray"), "loose part under markers is checked")
	eq(hasFor(record, "anchoring", "Leftover"), false)
	eq(#kindsOf(record, "anchoring"), 1)
	eq(#kindsOf(record, "collision"), 0)
	eq(#kindsOf(record, "floating"), 0, "Stray rests on the terrain")
end)

case("check spawns: tagged Models are checked at any depth, once each", function()
	local function ground(x: number, _z: number): number?
		if x >= 400 then
			return nil
		end
		return 0
	end
	local world = newWorld(ground)
	-- top-level Model over water
	local wet = taggedModel(world.ws, "WetModel", "RunStart", 500, 3, 0)
	part(wet, "Marker", 500, 3, 0, 4, 1, 4, { CanCollide = false, Transparency = 1 })
	-- Model nested in another Model and in a Folder, also over water
	local outer = model(world.ws, "Outer")
	part(outer, "Floor", 0, 0.5, 0, 10, 1, 10)
	local inner = taggedModel(outer, "InnerZone", "SpawnZone", 520, 3, 0)
	part(inner, "Marker", 520, 3, 0, 4, 1, 4, { CanCollide = false, Transparency = 1 })
	local props = newNode("Folder", "Props")
	props.Parent = world.ws
	local deep = taggedModel(model(props, "Holder"), "DeepStart", "RunStart", 540, 3, 0)
	part(deep, "Marker", 540, 3, 0, 4, 1, 4, { CanCollide = false, Transparency = 1 })
	-- a tagged Model on dry land with a non-collidable part: fine
	local dry = taggedModel(world.ws, "DryModel", "RunStart", 100, 3, 0)
	part(dry, "Marker", 100, 3, 0, 4, 1, 4, { CanCollide = false, Transparency = 1 })
	local record = runCheck(world, { collision = false, floating = false, anchoring = false })
	local findings = kindsOf(record, "spawns")
	eq(#findings, 3, "WetModel, InnerZone, DeepStart: one finding each")
	truthy(hasFor(record, "spawns", "WetModel"))
	truthy(hasFor(record, "spawns", "InnerZone"))
	truthy(hasFor(record, "spawns", "DeepStart"))
	eq(hasFor(record, "spawns", "DryModel"), false)
	for _, finding in findings do
		truthy(string.find(finding.message, "kein trockenes Gelände", 1, true), finding.path)
	end
	eq(findings[1].position.x, 500, "position is the pivot")
end)

case("check spawns: a collidable tagged Model over its own pivot counts as covered", function()
	local world = newWorld()
	-- like the game: the cover probe is unfiltered, so the Model's own collidable part covers the marker;
	-- the headroom box ignores the Model itself
	local solid = taggedModel(world.ws, "SolidStart", "RunStart", 0, 3, 0)
	part(solid, "Body", 0, 3, 0, 4, 4, 4)
	local record = runCheck(world, { collision = false, floating = false, anchoring = false })
	local findings = kindsOf(record, "spawns")
	eq(#findings, 1, "covered only, no headroom finding from itself")
	truthy(string.find(findings[1].message, "überdacht", 1, true))
	eq(findings[1].instance, solid)
end)

case("check spawns: a Free ExtractionPoint Model without any BasePart is reported", function()
	local world = newWorld()
	local empty = taggedModel(world.ws, "EmptyExit", "ExtractionPoint", 0, 1, 0, { Kind = "Free" })
	newNode("Folder", "Nothing").Parent = empty
	local withPart = taggedModel(world.ws, "GoodExit", "ExtractionPoint", 50, 1, 0, { Kind = "Free" })
	local holder = model(withPart, "Holder")
	part(holder, "Pad", 50, 1, 0, 4, 1, 4, { CanCollide = false })
	local wrongKind = taggedModel(world.ws, "KeyExit", "ExtractionPoint", 100, 1, 0, { Kind = "Key" })
	part(wrongKind, "Pad", 100, 1, 0, 4, 1, 4, { CanCollide = false })
	local record = runCheck(world, { collision = false, floating = false, anchoring = false })
	local findings = kindsOf(record, "spawns")
	eq(#findings, 2, "EmptyExit and KeyExit")
	truthy(hasFor(record, "spawns", "EmptyExit"))
	truthy(hasFor(record, "spawns", "KeyExit"))
	eq(hasFor(record, "spawns", "GoodExit"), false)
	for _, finding in findings do
		if finding.instance == empty then
			truthy(string.find(finding.message, "kein Teil", 1, true), "no BasePart wording")
		end
	end
end)

-- Budget, yielding, no-change guarantee, highlights.
case("check budget is per kind and the log says what was left out", function()
	local world = newWorld()
	for i = 1, 5 do
		part(world.ws, "Loose" .. i, i * 10, 0.5, 0, 1, 1, 1, { Anchored = false })
	end
	local rock = model(world.ws, "Rock")
	part(rock, "Stone", 500, 4, 0, 8, 8, 8, { CanCollide = false })
	local record = runCheck(world, { maxFindings = 2, floating = false, spawns = false })
	eq(record.totals.anchoring, 5)
	eq(#kindsOf(record, "anchoring"), 2, "anchoring cut at the budget")
	eq(record.totals.collision, 1)
	eq(#kindsOf(record, "collision"), 1, "collision not starved by anchoring")
	eq(record.total, 6)
	eq(#record.boxes, 3, "highlights only for shown findings")
	truthy(contains(world.logs, "3 weitere Befunde nicht angezeigt"))
end)

case("check yields about every 200 objects", function()
	local world = newWorld()
	for i = 1, 450 do
		part(world.ws, "P" .. i, i * 5, 0.5, 0, 1, 1, 1)
	end
	runCheck(world, { collision = false, floating = false, spawns = false })
	truthy(world.yields >= 2, "yielded " .. world.yields)
	local quiet = newWorld()
	part(quiet.ws, "Only", 0, 0.5, 0, 1, 1, 1)
	runCheck(quiet, {})
	eq(quiet.yields, 0)
end)

local function snapshot(world: any): { string }
	local out = {}
	local function walk(node: any, depth: number)
		for _, child in node:GetChildren() do
			if not (depth == 0 and child.Name == "EldoriaTools") then
				local line = string.format(
					"%s|%s|%s",
					child:GetFullName(),
					child.ClassName,
					tostring(#child:GetChildren())
				)
				if child:IsA("BasePart") then
					line ..= string.format(
						"|%s|%s|%s|%s|%s|%s",
						tostring(child.Position),
						tostring(child.Size),
						tostring(child.Anchored),
						tostring(child.CanCollide),
						tostring(child.Transparency),
						tostring(child.Parent == nil)
					)
				end
				table.insert(out, line)
				walk(child, depth + 1)
			end
		end
	end
	walk(world.ws, 0)
	return out
end

local function sceneWorld(): any
	local world = newWorld()
	local tree = model(world.ws, "Tree")
	part(tree, "Trunk", 0, 5, 0, 2, 10, 2)
	part(tree, "Leaves", 0, 12, 0, 10, 6, 10, { CanCollide = false })
	part(world.ws, "Balloon", 400, 80, 0, 4, 4, 4)
	part(world.ws, "Loose", 0, 0.5, 40, 1, 1, 1, { Anchored = false })
	part(world.ws, "Start", 0, 1, 0, 4, 1, 4, { Transparency = 1, CanCollide = false, tag = "RunStart" })
	part(world.ws, "Pad", 50, 5, 0, 4, 1, 4, { ClassName = "SpawnLocation" })
	return world
end

case("check apply changes nothing but its own highlight folder", function()
	local world = sceneWorld()
	local before = snapshot(world)
	local record = runCheck(world)
	local after = snapshot(world)
	eq(#after, #before)
	for i, line in before do
		eq(after[i], line, "scene line " .. i)
	end
	truthy(record.total >= 4, "findings exist: " .. record.total)
	local folder = markerTools(world):FindFirstChild("check")
	truthy(folder, "highlight folder")
	eq(#folder:GetChildren(), #record.boxes)
	for _, box in folder:GetChildren() do
		eq(box.ClassName, "SelectionBox", "no Highlight, only SelectionBox")
		eq(box.Archivable, false, "not saved")
		truthy(box.Adornee, "adornee")
	end
	for _, finding in record.findings do
		truthy(string.find(finding.path, "Workspace.", 1, true), "path " .. finding.path)
		eq(type(finding.position.x), "number")
		eq(type(finding.message), "string")
		truthy(
			finding.kind == "floating"
				or finding.kind == "collision"
				or finding.kind == "anchoring"
				or finding.kind == "spawns"
		)
	end
	truthy(contains(world.logs, "[Prüfung]"), "findings are logged")
	truthy(string.find(record.summary, "Befunde", 1, true), "German summary")
end)

case("check rerun replaces highlights; removing twice stays correct", function()
	local world = sceneWorld()
	local first = runCheck(world)
	local second = runCheck(world)
	local folder = markerTools(world):FindFirstChild("check")
	eq(#folder:GetChildren(), #second.boxes, "old highlights cleared on rerun")
	for _, box in first.boxes do
		eq(box.Parent, nil, "first run's boxes are gone")
	end
	eq(first.folderCreated, true)
	eq(second.folderCreated, false)

	-- removeLast on the second run: its boxes go, the folder stays for the first run
	check.remove(second, world.services)
	eq(#folder:GetChildren(), 0)
	eq(folder.Parent ~= nil, true, "folder not created by the second run stays")
	-- removeLast on the first run: nothing of its own is left, the folder it created goes
	check.remove(first, world.services)
	eq(folder.Parent, nil, "folder created by the first run goes when empty")
	truthy(markerTools(world), "EldoriaTools root is not ours")
	-- scene untouched by all of it
	eq(#snapshot(world), #snapshot(sceneWorld()))
end)

case("check remove keeps a folder with foreign content", function()
	local world = sceneWorld()
	local record = runCheck(world)
	local foreign = newNode("Folder", "Notiz")
	foreign.Parent = record.folder
	check.remove(record, world.services)
	eq(foreign.Parent, record.folder)
	eq(record.folder.Parent ~= nil, true)
end)

-- Shell integration (only where the shell exists) ----------------------------------------------------------------------------------

local shellDir = process.env.ELDORIA_TOOLS_SHELL or "tools/studio/eldoria-tools"
local coreDir = shellDir .. "/core"
if
	fs.isFile(coreDir .. "/Registry.luau")
	and fs.isFile(coreDir .. "/Controller.luau")
	and fs.isFile(coreDir .. "/InputState.luau")
then
	local registry = load(coreDir .. "/Registry.luau", {})
	local inputState = load(coreDir .. "/InputState.luau", {})
	local controllerEnvironment = {
		script = { Parent = { Registry = registry, InputState = inputState } },
		require = function(target: any): any
			return target
		end,
	}
	local controller = load(coreDir .. "/Controller.luau", controllerEnvironment)

	case("shell: Registry.validate accepts both modules and coerce keeps their defaults", function()
		for _, def in { markers, check } do
			local errors = registry.validate(def)
			eq(#errors, 0, def.id .. ": " .. table.concat(errors, "; "))
			local coerced = registry.coerce(def, {}, nil)
			for _, p in def.params do
				eq(coerced[p.key], p.default, def.id .. "." .. p.key)
			end
		end
		eq(registry.coerce(markers, { kind = "Beute" }, nil).kind, "Beute")
		eq(registry.coerce(markers, { kind = "Unsinn" }, nil).kind, "Expeditionsstart")
	end)

	case("shell: Controller.generate and removeLast with markers and check", function()
		local world = newWorld()
		local ctl = controller.new({ markers, check }, world.services)
		truthy(ctl:select("markers"))
		ctl:setParam("kind", "Gegnerlager")
		ctl:setParam("boss", true)
		local ok0 = ctl:generate()
		eq(ok0, false, "no point yet")
		ctl:addPoint({ x = 5, y = 0, z = 5 })
		local ok, message = ctl:generate()
		truthy(ok, message)
		local camp = markerTools(world):FindFirstChild("markers"):FindFirstChild("EnemyCamp_1")
		truthy(camp, "camp created")
		eq(camp:GetAttribute("Boss"), true)
		truthy(string.find(ctl.status, "Gegnerlager", 1, true), "status shows the German summary")

		truthy(ctl:select("check"))
		local okCheck, checkMessage = ctl:generate()
		truthy(okCheck, checkMessage)
		truthy(markerTools(world):FindFirstChild("check"))
		eq(#ctl.stack, 2)

		local removedCheck = ctl:removeLast()
		truthy(removedCheck)
		eq(markerTools(world):FindFirstChild("check"), nil, "check folder gone")
		truthy(ctl:removeLast())
		eq(camp.Parent, nil, "marker removed")
		eq(markerTools(world):FindFirstChild("markers"), nil, "marker folder gone")
		eq(#ctl.stack, 0)
	end)

	case("shell: Controller.generate surfaces a plan error as a failed step", function()
		local world = newWorld()
		local ctl = controller.new({ markers }, world.services)
		ctl.inputs.markers.points = { { x = 0, y = 0, z = 0 } }
		-- InputState rejects non-finite points itself, so the error path is exercised with a hand-made one
		ctl.inputs.markers.points = { { x = 0 / 0, y = 0, z = 0 } }
		local ok, message = ctl:generate()
		eq(ok, false)
		truthy(string.find(message, "endlich", 1, true), message)
		eq(#ctl.stack, 0)
	end)
else
	print("SKIP shell cases: no shell at " .. coreDir .. " (set ELDORIA_TOOLS_SHELL to run them)")
end

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 or passed == 0 then
	process.exit(1)
end
