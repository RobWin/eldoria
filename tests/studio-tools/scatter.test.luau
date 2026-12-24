-- Standalone tests for the Studio tool modules vegetation, linebuild and village (pure plan(), remove() with fakes).
-- Run: lune run tests/studio-tools/scatter.test.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local serde = require("@lune/serde")

local vegetation = require("../../tools/studio/eldoria-tools/modules/vegetation")
local linebuild = require("../../tools/studio/eldoria-tools/modules/linebuild")
local village = require("../../tools/studio/eldoria-tools/modules/village")

-- The repo-relative registry is preferred; the absolute path of another worktree is only an optional fallback.
local REGISTRY_PATHS = {
	"tools/studio/eldoria-tools/core/Registry.luau",
	"C:/Users/Anwender/projects/eldoria/.claude/worktrees/loving-mclaren-574fd2/tools/studio/eldoria-tools/core/Registry.luau",
}
local function findRegistry(): string?
	for _, path in REGISTRY_PATHS do
		if fs.isFile(path) then
			return path
		end
	end
	return nil
end

local failures = 0
local function case(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		print("PASS " .. name)
	else
		failures += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function stable(value: any): string
	if type(value) == "table" then
		local keys = {}
		for k in value do
			table.insert(keys, k)
		end
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		local parts = {}
		for _, k in keys do
			table.insert(parts, tostring(k) .. "=" .. stable(value[k]))
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return tostring(value)
end

local function expectError(fn: () -> any, label: string)
	local ok, err = pcall(fn)
	check(not ok, label .. ": expected an error")
	check(type(err) == "string" and #err > 0, label .. ": expected a message")
	check(
		not string.find(err, "attempt to") and not string.find(err, ".luau:"),
		label .. ": raw Luau error: " .. err
	)
end

local function flat(): number
	return 10
end

local function square(x0: number, z0: number, x1: number, z1: number)
	return {
		{ x = x0, y = 0, z = z0 },
		{ x = x1, y = 0, z = z0 },
		{ x = x1, y = 0, z = z1 },
		{ x = x0, y = 0, z = z1 },
	}
end

local modules = { vegetation = vegetation, linebuild = linebuild, village = village }
local AREA = { area = square(0, 0, 300, 300) }

-- Registry (owned by the shell, optional here)
case("registry validate", function()
	local registryPath = findRegistry()
	if registryPath == nil then
		print("SKIP registry validate: Registry.luau not found in " .. table.concat(REGISTRY_PATHS, " or "))
		return
	end
	local Registry = luau.load(fs.readFile(registryPath), { debugName = "Registry" })()
	for name, module in modules do
		local problems = Registry.validate(module)
		check(#problems == 0, name .. ": " .. table.concat(problems, "; "))
		local defaults = Registry.defaults(module)
		check(next(defaults) ~= nil, name .. ": no defaults")
		local ok = pcall(
			module.plan,
			defaults,
			if module.inputs == "area"
				then AREA
				elseif module.inputs == "path" then {
					path = { { x = 0, y = 0, z = 0 }, { x = 50, y = 0, z = 0 } },
				}
				else { point = { x = 0, y = 0, z = 0 } },
			flat
		)
		check(ok, name .. ": plan with defaults failed")
	end
end)

case("contract shape", function()
	local expected = { vegetation = "area", linebuild = "path", village = "point" }
	for name, module in modules do
		check(module.id == name, name .. ": id")
		check(type(module.title) == "string" and module.title ~= "", name .. ": title")
		check(module.inputs == expected[name], name .. ": inputs")
		check(type(module.plan) == "function" and type(module.apply) == "function", name .. ": functions")
		check(
			type(module.remove) == "function" and type(module.catalog) == "table",
			name .. ": remove/catalog"
		)
		check(#module.params > 0 and module.params[1].key == "seed", name .. ": params start with seed")
		for _, p in module.params do
			check(type(p.label) == "string" and p.label ~= "", name .. "." .. p.key .. ": label")
			check(
				p.type == "number" or p.type == "boolean" or p.type == "choice",
				name .. "." .. p.key .. ": type"
			)
			if p.type == "choice" then
				check(table.find(p.options, p.default) ~= nil, name .. "." .. p.key .. ": default in options")
			elseif p.type == "number" then
				check(p.default >= p.min and p.default <= p.max, name .. "." .. p.key .. ": default in range")
			end
		end
	end
	check(
		vegetation.title == "Vegetation"
			and linebuild.title == "Zäune und Mauern"
			and village.title == "Dorf",
		"titles"
	)
end)

-- Vegetation
case("vegetation: determinism and seed variation", function()
	local a = vegetation.plan({ seed = 5 }, AREA, flat)
	local b = vegetation.plan({ seed = 5 }, AREA, flat)
	local c = vegetation.plan({ seed = 6 }, AREA, flat)
	check(#a.items > 20, "expected items, got " .. #a.items)
	check(stable(a) == stable(b), "same seed must give the same plan")
	check(stable(a.items) ~= stable(c.items), "other seed must change the plan")
end)

case("vegetation: realms use their own 2-4 entries per category", function()
	for realm, lists in vegetation.realms do
		for _, category in { "tree", "bush", "rock" } do
			check(#lists[category] >= 2 and #lists[category] <= 4, realm .. "/" .. category .. " count")
		end
		local plan = vegetation.plan({ realm = realm, seed = 3 }, AREA, flat)
		check(#plan.items > 0, realm .. ": no items")
		local allowed = {}
		for _, category in { "tree", "bush", "rock" } do
			for _, entry in lists[category] do
				allowed[entry.id] = true
			end
		end
		for _, item in plan.items do
			check(allowed[item.id], realm .. ": foreign id " .. item.id)
		end
	end
end)

case("vegetation: budget and clamping", function()
	local capped =
		vegetation.plan({ budget = 20, treeDensity = 40, bushDensity = 60, rockDensity = 20 }, AREA, flat)
	check(#capped.items <= 20, "budget exceeded: " .. #capped.items)
	check(capped.stats.budgetCapped == true and capped.stats.requested > 20, "budgetCapped/requested")
	local huge = { area = square(0, 0, 3000, 3000) }
	local big = vegetation.plan({ budget = 1e9, treeDensity = 1e9, bushDensity = 40 }, huge, flat)
	check(#big.items <= 1500, "budget must clamp to 1500, got " .. #big.items)
	local tiny = vegetation.plan({ budget = -5 }, AREA, flat)
	check(#tiny.items <= 1, "budget must clamp to 1")
	local defaulted = vegetation.plan({ realm = "Nirgendwo", treeDensity = "x" }, AREA, flat)
	check(defaulted.realm == "Menschen", "invalid choice falls back to the default")
end)

case("vegetation: slope limit", function()
	local function ramp(x: number): number
		return if x > 0 then x else 0
	end
	local height = function(x: number, _z: number): number
		return ramp(x)
	end
	local plan = vegetation.plan({ maxSlope = 20, seed = 2 }, { area = square(-150, 0, 150, 300) }, height)
	check(plan.stats.rejectedSlope > 0, "expected slope rejections")
	local onFlat = 0
	for _, item in plan.items do
		check(item.x < 2.01, "item on 45 degree ground at x=" .. item.x)
		onFlat += 1
	end
	check(onFlat > 0, "flat half should receive items")
end)

case("vegetation: spacing, inside polygon, lowest sample, non-finite", function()
	local poly = {
		{ x = 0, y = 0, z = 0 },
		{ x = 200, y = 0, z = 0 },
		{ x = 200, y = 0, z = 100 },
		{ x = 100, y = 0, z = 100 },
		{ x = 100, y = 0, z = 300 },
		{ x = 0, y = 0, z = 300 },
	}
	local function inside(x: number, z: number): boolean
		return (x >= 0 and x <= 200 and z >= 0 and z <= 100) or (x >= 0 and x <= 100 and z >= 0 and z <= 300)
	end
	local height = function(x: number, z: number): number
		return 5 + math.sin(x / 20) * 2 + z / 50
	end
	local plan = vegetation.plan({ seed = 9, clearance = 4, treeDensity = 20 }, { area = poly }, height)
	check(#plan.items > 10, "expected items")
	local byId = {}
	for _, entry in vegetation.catalog do
		byId[entry.id] = entry
	end
	for i, a in plan.items do
		check(inside(a.x, a.z), "item outside polygon")
		check(a.y <= height(a.x, a.z) + 1e-9, "y must be the lowest sample")
		check(a.radius >= 0.35 * byId[a.id].spacing * a.scale - 1e-9, "radius below the guide spacing")
		check(a.scale >= byId[a.id].scaleMin and a.scale <= byId[a.id].scaleMax, "scale range")
		for j = i + 1, #plan.items do
			local b = plan.items[j]
			local d = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
			check(d >= a.radius + b.radius + 4 - 1e-6, "spacing violated: " .. d)
		end
	end
	local holes = vegetation.plan({ seed = 9 }, AREA, function(x: number)
		return if x < 150 then 0 / 0 else 10
	end)
	for _, item in holes.items do
		check(item.x >= 140, "item placed on non-finite height")
	end
	check(holes.stats.rejectedHeight > 0, "non-finite heights should be counted")
end)

-- Linebuild
local function lineItems(plan)
	return plan.items
end

case("linebuild: follows heights and segments connect", function()
	local height = function(x: number, z: number): number
		return x * 0.1 + z * 0.05
	end
	local path = { { x = 0, y = 0, z = 0 }, { x = 100, y = 0, z = 0 }, { x = 100, y = 0, z = 60 } }
	local plan = linebuild.plan({ seed = 1, brokenShare = 0 }, { path = path }, height)
	local items = lineItems(plan)
	check(#items == 6 + 4, "expected 6 + 4 segments, got " .. #items)
	for i, item in items do
		check(math.abs(item.a.y - height(item.a.x, item.a.z)) < 1e-9, "a height")
		check(math.abs(item.b.y - height(item.b.x, item.b.z)) < 1e-9, "b height")
		check(item.id == "env-greenvale-fence-wood", "style id")
		if items[i + 1] then
			local nxt = items[i + 1]
			check(
				item.b.x == nxt.a.x and item.b.y == nxt.a.y and item.b.z == nxt.a.z,
				"segments must connect at " .. i
			)
		end
	end
	check(items[1].a.x == 0 and items[#items].b.z == 60, "path ends")
	check(items[1].b.y - items[1].a.y > 0, "segment is pitched between its heights")
end)

case("linebuild: styles, broken share, short legs, steep note", function()
	local path = { { x = 0, y = 0, z = 0 }, { x = 64, y = 0, z = 0 }, { x = 64.5, y = 0, z = 0.5 } }
	local expected = {
		["Holzzaun"] = "env-greenvale-fence-wood",
		["Geländerzaun"] = "env-greenvale-fence-rail",
		["Zerfallene Mauer"] = "env-greenvale-wall-ruin",
		["Knochenzaun"] = "env-ashlands-bone-spike-fence",
	}
	for style, id in expected do
		local plan = linebuild.plan({ style = style, brokenShare = 1 }, { path = path }, flat)
		check(plan.stats.skippedShort == 1, "short leg must be skipped")
		for _, item in plan.items do
			check(
				item.id == (if style == "Holzzaun" then "env-greenvale-fence-broken" else id),
				style .. ": id"
			)
		end
	end
	local steep = linebuild.plan({ brokenShare = 0 }, { path = path }, function(x: number)
		return x * 2
	end)
	check(steep.stats.steep == #steep.items and steep.stats.steep > 0, "steep segments counted")
	local capped = linebuild.plan(
		{ budget = 3 },
		{ path = { { x = 0, y = 0, z = 0 }, { x = 500, y = 0, z = 0 } } },
		flat
	)
	check(#capped.items == 3 and capped.stats.budgetCapped, "budget")
	local a = linebuild.plan(
		{ seed = 4, brokenShare = 0.5 },
		{ path = { { x = 0, y = 0, z = 0 }, { x = 300, y = 0, z = 0 } } },
		flat
	)
	local b = linebuild.plan(
		{ seed = 4, brokenShare = 0.5 },
		{ path = { { x = 0, y = 0, z = 0 }, { x = 300, y = 0, z = 0 } } },
		flat
	)
	check(stable(a) == stable(b), "deterministic")
end)

-- Village
local function rectOf(item, entry)
	local c, s = math.cos(item.yaw), math.sin(item.yaw)
	return {
		x = item.x,
		z = item.z,
		hw = entry.width / 2,
		hd = entry.depth / 2,
		e1 = { c, -s },
		e2 = { s, c },
	}
end

local function separated(a, b): boolean
	local dx, dz = b.x - a.x, b.z - a.z
	for _, axis in { a.e1, a.e2, b.e1, b.e2 } do
		local function radius(r)
			return r.hw * math.abs(r.e1[1] * axis[1] + r.e1[2] * axis[2])
				+ r.hd * math.abs(r.e2[1] * axis[1] + r.e2[2] * axis[2])
		end
		if math.abs(dx * axis[1] + dz * axis[2]) >= radius(a) + radius(b) then
			return true
		end
	end
	return false
end

local function villageEntries()
	local byId = {}
	for _, entry in village.catalog do
		byId[entry.id] = entry
	end
	return byId
end

case("village: houses do not overlap and face the centre", function()
	local byId = villageEntries()
	for _, style in { "Blockhäuser", "Kriegsruinen", "Gemischt" } do
		local plan = village.plan(
			{ style = style, houses = 6, seed = 7 },
			{ point = { x = 50, y = 0, z = -20 } },
			flat
		)
		check(plan.stats.placed == 6 and plan.stats.unplaced == 0, style .. ": expected 6 houses")
		local rects = {}
		for _, item in plan.items do
			local entry = byId[item.id]
			check(entry ~= nil, "unknown id " .. item.id)
			local rect = rectOf(item, entry)
			for _, other in rects do
				check(separated(rect, other), style .. ": overlapping footprints")
			end
			table.insert(rects, rect)
			if item.category == "house" then
				local dx, dz = 50 - item.x, -20 - item.z
				local len = math.sqrt(dx * dx + dz * dz)
				local lookX, lookZ = -math.sin(item.yaw), -math.cos(item.yaw)
				check((lookX * dx + lookZ * dz) / len > 0.999, "front must face the centre")
				check(math.abs(item.y - (item.lowY + 0.3)) < 1e-9, "flat ground: y = highest + plinth")
			end
		end
		if style == "Blockhäuser" then
			check(plan.stats.props == 0, "log houses need no war props")
		else
			check(plan.stats.props >= 2, style .. ": war props expected")
		end
	end
end)

case("village: slope and height-spread rules", function()
	local tilted = village.plan({ houses = 3 }, { point = { x = 0, y = 0, z = 0 } }, function(x: number)
		return x * 0.364
	end)
	check(tilted.stats.placed == 0 and tilted.stats.unplaced == 3, "20 degree slope must reject every plot")
	check(tilted.stats.rejectedSlope > 0, "slope rejections counted")

	local stepped = function(x: number): number
		return if x < 0 then 0 else 10
	end
	local plan = village.plan(
		{ houses = 4, maxHeightDiff = 3, radius = 120, seed = 3 },
		{ point = { x = 0, y = 0, z = 0 } },
		stepped
	)
	local byId = villageEntries()
	for _, item in plan.items do
		if item.category == "house" then
			local rect = rectOf(item, byId[item.id])
			local low, high = math.huge, -math.huge
			for _, sx in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local x = rect.x + rect.e1[1] * sx * rect.hw + rect.e2[1] * sz * rect.hd
					local h = stepped(x)
					low, high = math.min(low, h), math.max(high, h)
				end
			end
			check(high - low <= 3, "footprint straddles the step")
			check(item.y >= high, "house y must be the highest sample")
			check(item.lowY <= item.y, "lowY recorded")
		end
	end
	check(
		plan.stats.rejectedHeight > 0 or plan.stats.rejectedSlope > 0,
		"step terrain should reject some plots"
	)
end)

case("village: determinism, seed variation, clamping, growth", function()
	local input = { point = { x = 10, y = 0, z = 10 } }
	local a = village.plan({ seed = 11 }, input, flat)
	local b = village.plan({ seed = 11 }, input, flat)
	local c = village.plan({ seed = 12 }, input, flat)
	check(stable(a) == stable(b), "same seed must give the same plan")
	check(stable(a.items) ~= stable(c.items), "other seed must change the plan")
	local many = village.plan({ houses = 99, radius = 1 }, input, flat)
	check(many.stats.requested == 10, "houses clamp to 10")
	check(many.stats.finalRadius >= 30, "radius clamps to 30 at least")
	local crowded = village.plan({ houses = 10, radius = 30, style = "Gemischt" }, input, flat)
	check(
		crowded.stats.radiusGrowths >= 1 and crowded.stats.placed > 0,
		"radius must grow when there is no room"
	)
end)

-- Invalid input
case("invalid input gives German errors", function()
	local path = { path = { { x = 0, y = 0, z = 0 }, { x = 5, y = 0, z = 0 } } }
	expectError(function()
		return vegetation.plan({}, nil, flat)
	end, "vegetation nil")
	expectError(function()
		return vegetation.plan({}, { area = { { x = 0, y = 0, z = 0 }, { x = 1, y = 0, z = 1 } } }, flat)
	end, "vegetation 2 points")
	expectError(function()
		return vegetation.plan({}, { area = square(0, 0, 0, 0) }, flat)
	end, "vegetation zero area")
	expectError(function()
		return vegetation.plan(
			{},
			{ area = { { x = 0, z = 0 }, { x = 1, z = 0 / 0 }, { x = 2, z = 2 } } },
			flat
		)
	end, "vegetation nan")
	expectError(function()
		return vegetation.plan({}, AREA, nil)
	end, "vegetation no sampler")
	expectError(function()
		return linebuild.plan({}, { path = { { x = 0, y = 0, z = 0 } } }, flat)
	end, "linebuild one point")
	expectError(function()
		return linebuild.plan({}, { point = { x = 0, z = 0 } }, flat)
	end, "linebuild wrong key")
	expectError(function()
		return linebuild.plan({}, { path = { { x = 0, z = 0 }, { x = math.huge, z = 0 } } }, flat)
	end, "linebuild inf")
	expectError(function()
		return village.plan({}, { point = { x = "a", z = 1 } }, flat)
	end, "village bad point")
	expectError(function()
		return village.plan({}, path, flat)
	end, "village wrong key")
	local ok = pcall(village.plan, nil, { point = { x = 0, z = 0 } }, flat)
	check(ok, "nil params use the defaults")
end)

-- remove() with fakes
local function fakeNode(name: string, parent: any?, tagged: boolean?)
	local node: any = { Name = name, children = {}, destroyed = false, Parent = parent, attributes = {} }
	function node:GetAttribute(key: string)
		return self.attributes[key]
	end
	function node:SetAttribute(key: string, value: any)
		self.attributes[key] = value
	end
	if tagged then
		node.attributes.CreatedByEldoriaScatter = true
	end
	function node:GetChildren()
		return table.clone(self.children)
	end
	function node:Destroy()
		if self.Parent ~= nil then
			local at = table.find(self.Parent.children, self)
			if at then
				table.remove(self.Parent.children, at)
			end
		end
		self.destroyed = true
		self.Parent = nil
		self.children = {}
	end
	if parent ~= nil then
		table.insert(parent.children, node)
	end
	return node
end

case("remove: idempotent, keeps foreign children, drops only own empty parents", function()
	for name, module in modules do
		local workspace = fakeNode("Workspace")
		local root = fakeNode("EldoriaTools", workspace)
		local folder = fakeNode(name, root)
		local mine = fakeNode(name .. "-1-1", folder)
		fakeNode("piece", mine)
		local foreign = fakeNode("other-run", folder)
		local record = { container = mine, created = { root, folder }, placed = 1 }
		local result = module.remove(record, {})
		check(type(result) == "table" and type(result.summary) == "string", name .. ": summary")
		check(mine.destroyed and not foreign.destroyed, name .. ": only the own container goes")
		check(not folder.destroyed and not root.destroyed, name .. ": parents with foreign content stay")
		module.remove(record, {})
		check(not foreign.destroyed and #folder.children == 1, name .. ": second call changes nothing")
		foreign:Destroy()
		module.remove(record, {})
		check(folder.destroyed and root.destroyed, name .. ": empty parents created by the run are removed")
		module.remove(record, {})

		local ws2 = fakeNode("Workspace")
		local existing = fakeNode("EldoriaTools", ws2)
		local own = fakeNode(name .. "-1-1", existing)
		local second = { container = own, created = {}, placed = 0 }
		module.remove(second, {})
		check(own.destroyed and not existing.destroyed, name .. ": pre-existing parents stay")
		own:Destroy()
		module.remove(second, {})
		check(type(module.remove(nil, {}).summary) == "string", name .. ": nil record tolerated")
	end
end)

case("remove: tagged folders are cleaned up whatever the removal order", function()
	for name, module in modules do
		for _, firstA in { true, false } do
			local workspace = fakeNode("Workspace")
			local root = fakeNode("EldoriaTools", workspace, true)
			local folder = fakeNode(name, root, true)
			local runA = fakeNode(name .. "-1-1", folder)
			local runB = fakeNode(name .. "-1-2", folder)
			-- run A created the folders, run B reused them (created = {})
			local recordA = { container = runA, created = { root, folder }, placed = 1 }
			local recordB = { container = runB, created = {}, placed = 1 }
			local first, second = if firstA then recordA else recordB, if firstA then recordB else recordA
			module.remove(first, {})
			check(
				not folder.destroyed and not root.destroyed,
				name .. ": folders stay while another run lives"
			)
			module.remove(second, {})
			check(
				folder.destroyed and root.destroyed,
				name .. ": empty tagged folders must be removed (A first: " .. tostring(firstA) .. ")"
			)
		end
		-- untagged parents that nobody created stay
		local ws = fakeNode("Workspace")
		local root = fakeNode("EldoriaTools", ws)
		local folder = fakeNode(name, root)
		local run = fakeNode(name .. "-1-1", folder)
		module.remove({ container = run, created = {}, placed = 1 }, {})
		check(not folder.destroyed and not root.destroyed, name .. ": foreign folders stay")
	end
end)

case("village: placeholder houses get no front offset, loaded ones do", function()
	local byId = villageEntries()
	for _, entry in village.catalog do
		check(village.frontYawFor(entry, "placeholder") == 0, entry.id .. ": placeholder offset")
	end
	local house = byId["env-hum-log-house"]
	check(village.frontYawFor(house, "asset") == math.pi, "asset house keeps the 180 degree offset")
	check(village.frontYawFor(house, "inplace") == math.pi, "in-place house keeps the 180 degree offset")
	check(village.frontYawFor(byId["env-greenvale-wall-ruin"], "asset") == 0, "props have no offset")
	-- Measured in Studio on the walkable house; the fallback pair 91473144723213 was not measured.
	local walkable = byId["env-greenvale-house-walkable"]
	check(village.frontYawFor(walkable, "asset") == 0, "walkable house: measured front yaw 0")
	check(village.frontYawFor(walkable, "inplace") == 0, "walkable house in place: front yaw 0")
	check(village.frontYawFor(walkable, "placeholder") == 0, "walkable house placeholder: no offset")
end)

case("village: entry steps shift along the local right, only for loaded walkable houses", function()
	local byId = villageEntries()
	local walkable = byId["env-greenvale-house-walkable"]
	local function near(a, b)
		return math.abs(a - b) < 1e-9
	end
	local x, z = village.stepOffset(walkable, { yaw = 0, scale = 1 }, "asset")
	check(near(x, 12) and near(z, 0), "yaw 0: 12 studs along +X")
	x, z = village.stepOffset(walkable, { yaw = math.pi / 2, scale = 1 }, "asset")
	check(near(x, 0) and near(z, -12), "yaw pi/2: right = (0, 0, -1)")
	x, z = village.stepOffset(walkable, { yaw = 0, scale = 2 }, "inplace")
	check(near(x, 24), "offset scales")
	x, z = village.stepOffset(walkable, { yaw = 0, scale = 1 }, "placeholder")
	check(near(x, 0) and near(z, 0), "placeholder door is centred")
	x, z = village.stepOffset(byId["env-hum-log-house"], { yaw = 0, scale = 1 }, "asset")
	check(near(x, 0) and near(z, 0), "other houses have no offset")
end)

case("village: foundation top never above the walkable floor", function()
	local byId = villageEntries()
	for _, id in { "env-hum-log-house", "env-greenvale-house-walkable", "env-hum-ruin-stone-shell" } do
		local entry = byId[id]
		local spec = village.foundationSpec(entry, { y = 20.3, lowY = 17, x = 0, z = 0, yaw = 0 })
		check(math.abs(spec.top - (20.3 - entry.sink + 0.05)) < 1e-9, id .. ": top = y - sink + 0.05")
		check(spec.top <= 20.3 + 0.05 and spec.height >= 1, id .. ": sane height")
		check(math.abs(spec.centreY + spec.height / 2 - spec.top) < 1e-9, id .. ": centre matches the top")
	end
end)

case("village: walkable house loads asset pairs as a whole", function()
	local entry = villageEntries()["env-greenvale-house-walkable"]
	check(entry.pairs ~= nil and #entry.pairs == 2, "two pairs")
	check(
		entry.pairs[1].visual == 127772163755935 and entry.pairs[1].collision == 76776467839418,
		"newest pair first"
	)
	check(
		entry.pairs[2].visual == 91473144723213 and entry.pairs[2].collision == 73418810091816,
		"fallback pair second"
	)
end)

-- Slopes: small items must not end up underground
local function plane(angleDeg: number)
	local t = math.tan(math.rad(angleDeg))
	return function(x: number): number
		return 50 + x * t
	end, t
end

case("vegetation: rocks stay visible on slopes, steep footprints are rejected", function()
	local byId = {}
	for _, entry in vegetation.catalog do
		byId[entry.id] = entry
	end
	for _, angle in { 5, 12, 20, 30 } do
		local height, t = plane(angle)
		local plan = vegetation.plan(
			{ seed = 4, treeDensity = 0, bushDensity = 0, rockDensity = 20, maxSlope = 60, budget = 400 },
			AREA,
			height
		)
		for _, item in plan.items do
			local entry = byId[item.id]
			local h = entry.height * item.scale
			local fr = vegetation.footprintRadius(entry, item.scale)
			check(2 * fr * t <= 0.5 * h + 1e-6, angle .. " degrees: footprint rise above half the height")
			local top = item.y - vegetation.sinkFor(entry, item.scale) + h
			check(top - height(item.x) >= 0.5 * h - 1e-6, angle .. " degrees: rock mostly buried")
			check(vegetation.sinkFor(entry, item.scale) <= 0.15 * h + 1e-9, "sink too large")
		end
		if angle >= 20 then
			check(plan.stats.rejectedRise > 0, angle .. " degrees: expected rise rejections")
		end
	end
end)

case("vegetation: bushes on a steep allowed slope do not float", function()
	local checked = 0
	for _, angle in { 20, 29 } do
		local height, t = plane(angle)
		local plan = vegetation.plan(
			{ seed = 8, treeDensity = 0, bushDensity = 60, rockDensity = 0, maxSlope = 60, budget = 400 },
			AREA,
			height
		)
		local byId = {}
		for _, entry in vegetation.catalog do
			byId[entry.id] = entry
		end
		for _, item in plan.items do
			local entry = byId[item.id]
			local h = entry.height * item.scale
			local edge = 0.5 * math.min(entry.width, entry.depth) * item.scale
			-- downhill edge of the narrower half extent: bottom of the model above the ground there
			local floating = (item.y - vegetation.sinkFor(entry, item.scale)) - (height(item.x) - t * edge)
			check(
				floating <= 0.08 * h + 0.1,
				string.format("%s floats %.2f (height %.2f)", item.id, floating, h)
			)
			checked += 1
		end
	end
	check(checked > 20, "too few bushes checked: " .. checked)
end)

case("village: props follow the centre on slopes and reject steep flat ones", function()
	local byId = villageEntries()
	local height, t = plane(6)
	local plan = village.plan(
		{ style = "Kriegsruinen", houses = 2, seed = 5, maxHeightDiff = 20, radius = 120 },
		{ point = { x = 0, y = 0, z = 0 } },
		height
	)
	for _, item in plan.items do
		if item.category == "prop" then
			local entry = byId[item.id]
			check(item.y >= height(item.x) - 0.3 * entry.height - 1e-9, "prop too deep below the centre")
			local sink = village.sinkFor(entry)
			check(sink <= 0.15 * entry.height + 1e-9, "prop sink too large")
			if entry.shape == "flat" or entry.shape == "log" or entry.shape == "wall" then
				local reach = math.abs(math.cos(item.yaw)) * entry.width / 2
					+ math.abs(math.sin(item.yaw)) * entry.depth / 2
				check(2 * reach * t <= 0.5 * entry.height + 1e-6, entry.id .. ": rise above half the height")
			end
		end
	end
	local steep = village.plan(
		{ style = "Kriegsruinen", houses = 1, seed = 5, maxHeightDiff = 20, radius = 120 },
		{ point = { x = 0, y = 0, z = 0 } },
		function(x: number)
			return x * 0.3
		end
	)
	check(steep.stats.propsRejectedRise >= 0, "stat present")
end)

-- Drift guard: the catalog ids must match the sidecars
case("catalog ids match assets/catalog/models sidecars", function()
	local checked = 0
	for name, module in modules do
		for _, entry in module.catalog do
			local path = "assets/catalog/models/" .. entry.id .. ".json"
			if fs.isFile(path) then
				local sidecar = serde.decode("json", fs.readFile(path))
				local mine = {}
				for _, list in { entry.assetIds or {}, entry.collisionIds or {} } do
					for _, id in list do
						mine[tostring(id)] = true
					end
				end
				local known = {}
				for _, row in sidecar.ids or {} do
					known[tostring(row.id)] = true
					if row.type == "Model" and row.state == "current" then
						checked += 1
						check(
							mine[tostring(row.id)],
							name .. ": " .. entry.id .. " lacks current id " .. tostring(row.id)
						)
					end
				end
				if entry.id ~= "env-greenvale-house-walkable" then
					for id in mine do
						check(known[id], name .. ": " .. entry.id .. " lists unknown id " .. id)
					end
				end
			end
		end
	end
	check(checked > 20, "drift guard compared too few ids: " .. checked)
end)

print(if failures == 0 then "All scatter tests passed." else failures .. " scatter test case(s) failed.")
if failures > 0 then
	process.exit(1)
end
