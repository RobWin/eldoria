--!nonstrict
-- Module "Prüfung": report-only gameplay check of the open place. It never changes the world; the only thing it writes
-- is a folder Workspace.EldoriaTools/check with SelectionBox highlights (Archivable off, so they are not saved).
-- Four checks: schwebende Objekte, fehlende Kollision, nicht verankerte Teile, Spawns und Marker.
-- The decision rules are pure functions on plain fact tables (exported on the module); apply() gathers the facts
-- from services.Workspace through a probe object (services.probes overrides it for tests, the default is built on
-- first use). Terrain queries mirror src/server/GroundProbe.luau (ray from Y=2000 down 4000, Terrain only, water is
-- no ground). No Roblox globals are touched at module load.

local M = {}

M.id = "check"
M.title = "Prüfung"
M.inputs = "none"

M.params = {
	{ key = "floating", label = "Schwebende Objekte", type = "boolean", default = true },
	{ key = "collision", label = "Fehlende Kollision", type = "boolean", default = true },
	{ key = "anchoring", label = "Nicht verankerte Teile", type = "boolean", default = true },
	{ key = "spawns", label = "Spawns und Marker", type = "boolean", default = true },
	{ key = "tolerance", label = "Toleranz (Studs)", type = "number", default = 1, min = 0, max = 20 },
	{ key = "minSize", label = "Mindestgröße (Studs)", type = "number", default = 4, min = 0.5, max = 200 },
	{
		key = "maxFindings",
		label = "Max. Befunde je Art",
		type = "number",
		default = 200,
		min = 1,
		max = 5000,
	},
}

local KINDS = { "floating", "collision", "anchoring", "spawns" }
local KIND_LABEL = {
	floating = "Schwebend",
	collision = "Kollision",
	anchoring = "Verankerung",
	spawns = "Spawns",
}
local KIND_COLOR = {
	floating = { 255, 170, 40 },
	collision = { 230, 70, 70 },
	anchoring = { 90, 150, 255 },
	spawns = { 90, 220, 120 },
}

local TOOLS_NAME = "EldoriaTools"
local MARKER_TAGS =
	{ "RunStart", "SpawnZone", "ExtractionPoint", "LootContainer", "EnemyCamp", "EnemyPatrol" }
local VISIBLE_BELOW = 0.95 -- Transparency under this counts as visible
local CORE_FRACTION = 0.5 -- the collision core is the bounding box shrunk to this fraction around its centre
local YIELD_EVERY = 200
local GROUND_DEPTH = 500 -- how far below an object or pad a ground ray looks
local PAD_BURIED_TOLERANCE = 0.1
-- Spawn headroom box above a point: 4 wide, 6 high, 4 deep, starting just above the surface.
local HEADROOM = { x = 4, y = 6, z = 4, lift = 0.1 }
-- GroundProbe
local RAY_START_Y, RAY_LENGTH = 2000, 4000
-- By-design collision-free things (case-insensitive substring of the part or model name).
local BY_DESIGN =
	{ "bush", "flower", "grass", "reed", "litter", "water", "banner", "particle", "anchor", "portal" }

local function isFinite(value)
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function number(value, min, max, default)
	if not isFinite(value) then
		return default
	end
	return math.max(min, math.min(max, value))
end

-- Pure decisions ----------------------------------------------------------------------------------------------------

function M.isByDesign(partName, modelName)
	local haystack = string.lower(tostring(partName)) .. "\0" .. string.lower(tostring(modelName))
	for _, word in BY_DESIGN do
		if string.find(haystack, word, 1, true) then
			return true
		end
	end
	return false
end

-- f = { transparency, canCollide, sizeX, sizeY, sizeZ, minSize, partName, modelName }
-- Returns "skip" (not a candidate), "ignored" (by design) or "candidate" (needs the core overlap query).
function M.collisionCandidate(f)
	if f.transparency >= VISIBLE_BELOW or f.canCollide then
		return "skip"
	end
	local sizes = { f.sizeX, f.sizeY, f.sizeZ }
	table.sort(sizes, function(a, b)
		return a > b
	end)
	if sizes[2] < f.minSize then
		return "skip" -- the two largest extents must both reach minSize
	end
	if M.isByDesign(f.partName, f.modelName) then
		return "ignored"
	end
	return "candidate"
end

-- Axis-aligned box shrunk to CORE_FRACTION around its centre.
function M.coreBox(minX, minY, minZ, maxX, maxY, maxZ)
	return {
		cx = (minX + maxX) / 2,
		cy = (minY + maxY) / 2,
		cz = (minZ + maxZ) / 2,
		sx = (maxX - minX) * CORE_FRACTION,
		sy = (maxY - minY) * CORE_FRACTION,
		sz = (maxZ - minZ) * CORE_FRACTION,
	}
end

-- Gap below one bottom sample: hitY = first collidable hit below the object (or nil), terrainY = dry terrain surface
-- (or nil). Without a hit, a terrain surface at or above the bottom means the object is embedded: gap 0.
function M.sampleGap(bottom, hitY, terrainY)
	if hitY ~= nil then
		return bottom - hitY
	end
	if terrainY ~= nil and terrainY >= bottom then
		return 0
	end
	return math.huge
end

-- Floating only when no sample is within tolerance and nothing touches the bottom slab.
-- Returns (verdict "ok" | "floating", smallest gap; math.huge = no ground at all).
function M.floatingVerdict(gaps, slabSupported, tolerance)
	local minGap = math.huge
	for _, gap in gaps do
		minGap = math.min(minGap, gap)
	end
	if slabSupported or minGap <= tolerance then
		return "ok", minGap
	end
	return "floating", minGap
end

-- SpawnLocation pad. f = { terrainY?, groundY?, padTop, padBottom, tolerance, blocked }
-- Returns a list of issue ids: "buried", "floating", "noGround", "blocked".
function M.padVerdict(f)
	local issues = {}
	if f.terrainY ~= nil and f.padTop < f.terrainY - PAD_BURIED_TOLERANCE then
		table.insert(issues, "buried")
	elseif f.groundY ~= nil then
		if f.padBottom - f.groundY > f.tolerance then
			table.insert(issues, "floating")
		end
	elseif f.terrainY == nil then
		table.insert(issues, "noGround")
	end
	if f.blocked then
		table.insert(issues, "blocked")
	end
	return issues
end

-- RunStart / SpawnZone marker. f = { terrainY?, covered, blocked }; without terrain nothing else is judged.
function M.markerVerdict(f)
	if f.terrainY == nil then
		return { "noTerrain" }
	end
	local issues = {}
	if f.covered then
		table.insert(issues, "covered")
	end
	if f.blocked then
		table.insert(issues, "blocked")
	end
	return issues
end

-- Findings with a budget per kind: the totals count everything, only maxFindings per kind are kept.
function M.collector(maxFindings)
	local self = { findings = {}, totals = {}, total = 0, maxFindings = maxFindings }
	for _, kind in KINDS do
		self.findings[kind] = {}
		self.totals[kind] = 0
	end
	function self.add(kind, finding)
		self.totals[kind] += 1
		self.total += 1
		if #self.findings[kind] < maxFindings then
			table.insert(self.findings[kind], finding)
			return true
		end
		return false
	end
	return self
end

function M.plan(params)
	local p = params or {}
	local out = {}
	for _, kind in KINDS do
		out[kind] = p[kind] ~= false
	end
	out.tolerance = number(p.tolerance, 0, 20, 1)
	out.minSize = number(p.minSize, 0.5, 200, 4)
	out.maxFindings = math.floor(number(p.maxFindings, 1, 5000, 200))
	return out
end

-- World access ------------------------------------------------------------------------------------------------------

local function defaultProbes(services)
	local workspace = services.Workspace
	local terrain = services.Terrain
	local terrainParams = RaycastParams.new()
	terrainParams.FilterType = Enum.RaycastFilterType.Include
	terrainParams.FilterDescendantsInstances = { terrain }
	terrainParams.IgnoreWater = false
	local coverParams = RaycastParams.new()
	coverParams.RespectCanCollide = true
	local function fromAbove(x, z, params)
		return workspace:Raycast(Vector3.new(x, RAY_START_Y, z), Vector3.new(0, -RAY_LENGTH, 0), params)
	end
	return {
		terrainAt = function(x, z)
			local hit = fromAbove(x, z, terrainParams)
			if not hit or hit.Material == Enum.Material.Water then
				return nil
			end
			return hit.Position.Y
		end,
		firstSolidIsTerrain = function(x, z)
			local hit = fromAbove(x, z, coverParams)
			return hit ~= nil and hit.Instance == terrain
		end,
		-- First collidable thing below (x, y, z), not counting `ignore`; height or nil.
		raycastDown = function(x, y, z, depth, ignore)
			local params = RaycastParams.new()
			params.RespectCanCollide = true
			params.FilterDescendantsInstances = ignore
			local hit = workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -depth, 0), params)
			return if hit then hit.Position.Y else nil
		end,
		-- Parts overlapping an axis-aligned box, not counting `ignore`.
		partsInBox = function(cx, cy, cz, sx, sy, sz, ignore)
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = ignore
			return workspace:GetPartBoundsInBox(CFrame.new(cx, cy, cz), Vector3.new(sx, sy, sz), params)
		end,
		-- World axis-aligned bounds of a part: minX, minY, minZ, maxX, maxY, maxZ.
		aabb = function(part)
			local size = part.Size
			local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = part.CFrame:GetComponents()
			local ex = (math.abs(r00) * size.X + math.abs(r01) * size.Y + math.abs(r02) * size.Z) / 2
			local ey = (math.abs(r10) * size.X + math.abs(r11) * size.Y + math.abs(r12) * size.Z) / 2
			local ez = (math.abs(r20) * size.X + math.abs(r21) * size.Y + math.abs(r22) * size.Z) / 2
			return x - ex, y - ey, z - ez, x + ex, y + ey, z + ez
		end,
	}
end

local function ensureFolder(services, id)
	local workspace = services.Workspace
	local root = workspace and workspace:FindFirstChild(TOOLS_NAME)
	local existing = root and root:FindFirstChild(id)
	if services.folderFor then
		return services.folderFor(id), existing == nil
	end
	local new = services.newInstance or Instance.new
	if root == nil then
		root = new("Folder")
		root.Name = TOOLS_NAME
		root.Parent = workspace
	end
	if existing then
		return existing, false
	end
	local folder = new("Folder")
	folder.Name = id
	folder.Parent = root
	return folder, true
end

-- Top-level objects: children of Workspace or of a Folder that are Models or loose parts. Terrain, Camera, Tools,
-- Workspace.EldoriaTools.check (the own highlights) and models with a Humanoid are skipped; other objects below
-- Workspace.EldoriaTools (markers and the like) are checked.
local function collectObjects(services, tick)
	local objects = {}
	local function walk(container, level)
		for _, child in container:GetChildren() do
			tick()
			if level == 1 and child.Name == M.id then
				continue
			end
			if child:IsA("Terrain") or child:IsA("Camera") or child:IsA("Tool") then
				continue
			end
			if child:IsA("Folder") then
				walk(child, if level == 0 and child.Name == TOOLS_NAME then 1 else 2)
			elseif child:IsA("Model") then
				if child:FindFirstChildOfClass("Humanoid") == nil then
					local parts = {}
					for _, descendant in child:GetDescendants() do
						tick()
						if descendant:IsA("BasePart") then
							table.insert(parts, descendant)
						end
					end
					table.insert(objects, { instance = child, parts = parts, isModel = true })
				end
			elseif child:IsA("BasePart") then
				table.insert(objects, { instance = child, parts = { child }, isModel = false })
			end
		end
	end
	walk(services.Workspace, 0)
	return objects
end

-- Every spawn-relevant marker at any depth of Workspace, each once: SpawnLocations and BaseParts or Models tagged
-- RunStart, SpawnZone or ExtractionPoint (like RealmWorld.markers). Workspace.EldoriaTools.check is skipped.
local function collectMarkers(services, tick)
	local found = {}
	local function walk(container, level)
		for _, child in container:GetChildren() do
			tick()
			if level == 1 and child.Name == M.id then
				continue
			end
			local isPart = child:IsA("BasePart")
			local tag = nil
			if child:IsA("SpawnLocation") then
				tag = "SpawnLocation"
			elseif isPart or child:IsA("Model") then
				if child:HasTag("RunStart") then
					tag = "RunStart"
				elseif child:HasTag("SpawnZone") then
					tag = "SpawnZone"
				elseif child:HasTag("ExtractionPoint") then
					tag = "ExtractionPoint"
				end
			end
			if tag ~= nil then
				local at = if isPart then child.Position else child:GetPivot().Position
				table.insert(found, {
					instance = child,
					tag = tag,
					at = { x = at.X, y = at.Y, z = at.Z },
				})
			end
			walk(child, if level == 0 and child.Name == TOOLS_NAME and child:IsA("Folder") then 1 else 2)
		end
	end
	walk(services.Workspace, 0)
	return found
end

local function markerTag(part)
	for _, tag in MARKER_TAGS do
		if part:HasTag(tag) then
			return tag
		end
	end
	return nil
end

local function isVisible(part)
	return part.Transparency < VISIBLE_BELOW
end

local function position(part)
	local at = part.Position
	return { x = at.X, y = at.Y, z = at.Z }
end

-- First part of `parts` that blocks the headroom box above (x, surfaceY, z): collidable, not ignored.
local function blockerAbove(probes, x, surfaceY, z, ignore)
	local parts = probes.partsInBox(
		x,
		surfaceY + HEADROOM.lift + HEADROOM.y / 2,
		z,
		HEADROOM.x,
		HEADROOM.y,
		HEADROOM.z,
		ignore
	)
	for _, part in parts do
		if part.CanCollide then
			return part
		end
	end
	return nil
end

-- The four checks ---------------------------------------------------------------------------------------------------

local function checkAnchoring(objects, add)
	for _, object in objects do
		for _, part in object.parts do
			if not part.Anchored and not part:IsGrounded() then
				add(
					"anchoring",
					part,
					position(part),
					"Teil ist nicht verankert und hängt an keinem verankerten Teil: es fällt oder rutscht weg."
				)
			end
		end
	end
end

local function checkCollision(objects, plan, probes, terrain, add, count)
	for _, object in objects do
		local found = nil
		for _, part in object.parts do
			if part:IsA("SpawnLocation") or markerTag(part) then
				continue
			end
			local size = part.Size
			local verdict = M.collisionCandidate({
				transparency = part.Transparency,
				canCollide = part.CanCollide,
				sizeX = size.X,
				sizeY = size.Y,
				sizeZ = size.Z,
				minSize = plan.minSize,
				partName = part.Name,
				modelName = object.instance.Name,
			})
			if verdict == "ignored" then
				count.ignored += 1
			elseif verdict == "candidate" then
				local minX, minY, minZ, maxX, maxY, maxZ = probes.aabb(part)
				local core = M.coreBox(minX, minY, minZ, maxX, maxY, maxZ)
				local hits =
					probes.partsInBox(core.cx, core.cy, core.cz, core.sx, core.sy, core.sz, { part, terrain })
				local solid = false
				for _, hit in hits do
					if hit.CanCollide then
						solid = true
						break
					end
				end
				if not solid then
					found = part
					break
				end
			end
		end
		if found then
			local size = found.Size
			add(
				"collision",
				object.instance,
				position(found),
				string.format(
					"Sichtbares Teil '%s' (%.1f × %.1f × %.1f) hat keine Kollision (CanCollide aus) und im Kern liegt kein kollidierendes Teil: Spieler laufen hindurch.",
					found.Name,
					size.X,
					size.Y,
					size.Z
				)
			)
		end
	end
end

local function checkFloating(objects, plan, probes, terrain, add)
	for _, object in objects do
		local minX, minY, minZ, maxX, maxY, maxZ =
			math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
		local any = false
		for _, part in object.parts do
			if isVisible(part) and not part:IsA("SpawnLocation") and not markerTag(part) then
				local x0, y0, z0, x1, y1, z1 = probes.aabb(part)
				minX, minY, minZ = math.min(minX, x0), math.min(minY, y0), math.min(minZ, z0)
				maxX, maxY, maxZ = math.max(maxX, x1), math.max(maxY, y1), math.max(maxZ, z1)
				any = true
			end
		end
		if not any then
			continue
		end
		local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
		local samples = { { cx, cz }, { minX, minZ }, { maxX, minZ }, { minX, maxZ }, { maxX, maxZ } }
		local ignore = { object.instance, terrain }
		local ignoreObject = { object.instance }
		local gaps = {}
		for _, sample in samples do
			local hitY =
				probes.raycastDown(sample[1], minY + plan.tolerance, sample[2], GROUND_DEPTH, ignoreObject)
			local terrainY = if hitY == nil then probes.terrainAt(sample[1], sample[2]) else nil
			table.insert(gaps, M.sampleGap(minY, hitY, terrainY))
		end
		local verdict, gap = M.floatingVerdict(gaps, false, plan.tolerance)
		if verdict == "floating" then
			-- A thin slab at the bottom: anything solid touching it supports the object (a wall on a floor slab).
			local thickness = plan.tolerance + 0.1
			local hits = probes.partsInBox(
				cx,
				minY + 0.1 - thickness / 2,
				cz,
				math.max(maxX - minX - 0.2, 0.1),
				thickness,
				math.max(maxZ - minZ - 0.2, 0.1),
				ignore
			)
			local supported = false
			for _, hit in hits do
				if hit.CanCollide then
					supported = true
					break
				end
			end
			verdict, gap = M.floatingVerdict(gaps, supported, plan.tolerance)
		end
		if verdict == "floating" then
			add(
				"floating",
				object.instance,
				{ x = cx, y = minY, z = cz },
				if gap == math.huge
					then string.format(
						"Objekt schwebt: unter keinem der fünf Bodenpunkte liegt Boden (Suche %d Studs tief).",
						GROUND_DEPTH
					)
					else string.format(
						"Objekt schwebt %.1f Studs über dem Boden (Toleranz %g) und nichts stützt seine Unterseite.",
						gap,
						plan.tolerance
					)
			)
		end
	end
end

local function checkSpawns(markerList, plan, probes, terrain, add, count)
	do
		for _, entry in markerList do
			local part = entry.instance
			local at = entry.at
			if entry.tag == "SpawnLocation" then
				local minX, minY, minZ, maxX, maxY, maxZ = probes.aabb(part)
				local padTop, padBottom = maxY, minY
				local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
				local terrainY = probes.terrainAt(cx, cz)
				local ignore = { part, terrain }
				local groundY = probes.raycastDown(cx, padTop, cz, GROUND_DEPTH, { part })
				local blocker = blockerAbove(probes, cx, padTop, cz, ignore)
				local issues = M.padVerdict({
					terrainY = terrainY,
					groundY = groundY,
					padTop = padTop,
					padBottom = padBottom,
					tolerance = plan.tolerance,
					blocked = blocker ~= nil,
				})
				local label = if part.Enabled == false then "SpawnLocation (deaktiviert)" else "SpawnLocation"
				for _, issue in issues do
					local message
					if issue == "buried" then
						message = string.format(
							"%s: steckt im Boden, die Oberseite liegt %.1f Studs unter dem Gelände (Y=%.1f).",
							label,
							terrainY - padTop,
							terrainY
						)
					elseif issue == "floating" then
						message = string.format(
							"%s: schwebt %.1f Studs über dem Boden (Toleranz %g), unabhängig von CanCollide.",
							label,
							padBottom - groundY,
							plan.tolerance
						)
					elseif issue == "noGround" then
						message = label
							.. ": kein Boden darunter (weder Gelände noch ein kollidierendes Teil)."
					else
						message = string.format(
							"%s: Kopfraum über dem Pad blockiert durch '%s' (Box 4 × 6 × 4).",
							label,
							blocker.Name
						)
					end
					add("spawns", part, at, message)
				end
			else
				local tag = entry.tag
				if tag == "ExtractionPoint" then
					local kind = part:GetAttribute("Kind")
					if kind ~= "Free" then
						add(
							"spawns",
							part,
							at,
							string.format(
								'ExtractionPoint: Kind ist %s statt "Free": das Spiel ignoriert diesen Punkt.',
								if kind == nil then "nicht gesetzt" else '"' .. tostring(kind) .. '"'
							)
						)
					elseif
						not part:IsA("BasePart") and part:FindFirstChildWhichIsA("BasePart", true) == nil
					then
						add(
							"spawns",
							part,
							at,
							"ExtractionPoint: Das Modell enthält kein Teil (BasePart): das Spiel ignoriert diesen Punkt."
						)
					end
				elseif tag ~= nil then
					local label = if tag == "RunStart"
						then "Expeditionsstart (RunStart)"
						else "Spawnzone (SpawnZone, nur die Mitte geprüft)"
					if tag == "SpawnZone" then
						count.zones += 1
					end
					-- The marker's own height is ignored: the game takes the terrain surface at its X and Z.
					local terrainY = probes.terrainAt(at.x, at.z)
					local covered = false
					local blocker = nil
					if terrainY ~= nil then
						covered = not probes.firstSolidIsTerrain(at.x, at.z)
						blocker = blockerAbove(probes, at.x, terrainY, at.z, { part, terrain })
					end
					for _, issue in
						M.markerVerdict({ terrainY = terrainY, covered = covered, blocked = blocker ~= nil })
					do
						if issue == "noTerrain" then
							add(
								"spawns",
								part,
								at,
								label
									.. ": Unter dem Marker liegt kein trockenes Gelände (Y des Markers wird ignoriert): hier entsteht kein Spawn."
							)
						elseif issue == "covered" then
							add(
								"spawns",
								part,
								at,
								label
									.. ": überdacht, das erste Feste über dem Gelände ist kein Gelände (Dach, Baumkrone): der Punkt wird nur genutzt, wenn kein offener gefunden wird."
							)
						else
							add(
								"spawns",
								part,
								at,
								string.format(
									"%s: Kopfraum über dem Gelände blockiert durch '%s' (Box 4 × 6 × 4).",
									label,
									blocker.Name
								)
							)
						end
					end
				end
			end
		end
	end
end

-- Highlights --------------------------------------------------------------------------------------------------------

local function highlight(services, collected)
	local new = services.newInstance or Instance.new
	local folder, created = ensureFolder(services, M.id)
	-- A new run replaces the highlights of the earlier one.
	for _, child in folder:GetChildren() do
		if child:IsA("SelectionBox") then
			child:Destroy()
		end
	end
	local boxes = {}
	for _, kind in KINDS do
		local color = KIND_COLOR[kind]
		for index, finding in collected.findings[kind] do
			if finding.instance ~= nil then
				local box = new("SelectionBox")
				box.Name = string.format("Befund_%s_%d", kind, index)
				box.Adornee = finding.instance
				box.Color3 = Color3.fromRGB(color[1], color[2], color[3])
				box.LineThickness = 0.05
				box.Archivable = false
				box.Parent = folder
				table.insert(boxes, box)
			end
		end
	end
	return folder, created, boxes
end

function M.apply(plan, services)
	local probes = services.probes or defaultProbes(services)
	local terrain = services.Terrain
	local visited = 0
	local function tick()
		visited += 1
		if visited % YIELD_EVERY == 0 and services.yield then
			services.yield()
		end
	end

	local collected = M.collector(plan.maxFindings)
	local count = { ignored = 0, zones = 0 }
	local function add(kind, instance, at, message)
		local finding = {
			kind = kind,
			path = instance:GetFullName(),
			position = at,
			message = message,
			instance = instance,
		}
		collected.add(kind, finding)
	end

	local objects = collectObjects(services, tick)
	local function run(kind, fn)
		if plan[kind] then
			fn()
			tick()
		end
	end
	run("anchoring", function()
		checkAnchoring(objects, add)
	end)
	run("collision", function()
		checkCollision(objects, plan, probes, terrain, add, count)
	end)
	run("floating", function()
		checkFloating(objects, plan, probes, terrain, add)
	end)
	run("spawns", function()
		checkSpawns(collectMarkers(services, tick), plan, probes, terrain, add, count)
	end)

	local findings = {}
	for _, kind in KINDS do
		for _, finding in collected.findings[kind] do
			table.insert(findings, finding)
		end
	end
	local folder, created, boxes = highlight(services, collected)

	local parts = {}
	for _, kind in KINDS do
		if plan[kind] then
			table.insert(parts, string.format("%s %d", KIND_LABEL[kind], collected.totals[kind]))
		end
	end
	local summary = string.format(
		"%d Befunde (%s); %d als gewollt ignoriert (Kollision); angezeigt höchstens %d je Art",
		collected.total,
		table.concat(parts, ", "),
		count.ignored,
		plan.maxFindings
	)
	if plan.spawns and count.zones > 0 then
		summary ..= "; Spawnzonen nur in der Mitte geprüft"
	end

	local log = services.log or function() end
	log("[Prüfung] " .. summary)
	for _, finding in findings do
		log(string.format("[Prüfung] %s: %s: %s", KIND_LABEL[finding.kind], finding.path, finding.message))
	end
	for _, kind in KINDS do
		local hidden = collected.totals[kind] - #collected.findings[kind]
		if hidden > 0 then
			log(
				string.format(
					"[Prüfung] %s: %d weitere Befunde nicht angezeigt (Budget %d).",
					KIND_LABEL[kind],
					hidden,
					plan.maxFindings
				)
			)
		end
	end

	return {
		summary = summary,
		findings = findings,
		total = collected.total,
		totals = collected.totals,
		ignored = count.ignored,
		boxes = boxes,
		folder = folder,
		folderCreated = created,
	}
end

function M.remove(record, _services)
	local removed = 0
	for _, box in record.boxes or {} do
		if box.Parent ~= nil then
			box:Destroy()
			removed += 1
		end
	end
	local folder = record.folder
	if record.folderCreated and folder and folder.Parent ~= nil and #folder:GetChildren() == 0 then
		folder:Destroy()
	end
	return { summary = string.format("%d Hervorhebungen", removed) }
end

return M
