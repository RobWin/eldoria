--!nonstrict
-- Module "Marker": places the Studio-authored run markers the game reads (CollectionService tags RunStart, SpawnZone,
-- ExtractionPoint, LootContainer, EnemyCamp, EnemyPatrol, plus SpawnLocation) at a clicked point. Conventions are copied from
-- tools/studio/realm-layout-bake.luau (invisible 4x1x4 Parts, centre 1 stud above the surface) and from the readers
-- src/server/RealmWorld.luau, RealmPlan.luau, RealmRules.luau, GroundProbe.luau and src/shared/Eldoria/ChestPlacement.luau.
-- plan() is pure; apply() writes into Workspace.EldoriaTools/markers and warns where the game would treat the spot
-- differently from the clicked surface. No Roblox globals are touched at module load.

local M = {}

M.id = "markers"
M.title = "Marker"
M.inputs = "point"

local KIND_OPTIONS =
	{ "Expeditionsstart", "Spawnzone", "Spawnpunkt", "Extraktion", "Beute", "Gegnerlager", "Patrouille" }

M.params = {
	{
		key = "kind",
		label = "Art",
		type = "choice",
		default = "Expeditionsstart",
		options = KIND_OPTIONS,
	},
	{
		key = "radius",
		label = "Radius der Spawnzone (Studs)",
		type = "number",
		default = 40,
		min = 4,
		max = 200,
	},
	{ key = "boss", label = "Mit Boss (Lager, Patrouille)", type = "boolean", default = false },
	{
		key = "guardRadius",
		label = "Verteidigter Umkreis des Lagers (Studs)",
		type = "number",
		default = 90,
		min = 25,
		max = 250,
	},
	{ key = "route", label = "Nummer der Patrouille", type = "number", default = 1, min = 1, max = 99 },
	{ key = "loop", label = "Patrouille läuft im Kreis", type = "boolean", default = false },
}

-- Per kind: class, tag and name of the instance, editor colour. SpawnLocation has no tag.
local SPEC = {
	Expeditionsstart = {
		className = "Part",
		tag = "RunStart",
		baseName = "RunStart",
		color = { 80, 200, 120 },
	},
	Spawnzone = { className = "Part", tag = "SpawnZone", baseName = "SpawnZone", color = { 80, 160, 230 } },
	Spawnpunkt = { className = "SpawnLocation", tag = nil, baseName = "SpawnPoint", color = { 240, 220, 80 } },
	Extraktion = {
		className = "Part",
		tag = "ExtractionPoint",
		baseName = "ExtractionPoint",
		color = { 60, 220, 220 },
	},
	Beute = {
		className = "Part",
		tag = "LootContainer",
		baseName = "LootContainer",
		color = { 240, 170, 50 },
	},
	Gegnerlager = { className = "Part", tag = "EnemyCamp", baseName = "EnemyCamp", color = { 220, 70, 70 } },
	Patrouille = {
		className = "Part",
		tag = "EnemyPatrol",
		baseName = "EnemyPatrol",
		color = { 235, 120, 40 },
	},
}

local MARKER_SIZE = { x = 4, y = 1, z = 4 }
local TAGGED_LIFT = 1 -- tagged Parts: centre 1 stud above the surface (bake convention)
local SPAWN_LIFT = 0.5 -- SpawnLocation: pad bottom on the surface
local RADIUS_DEFAULT, RADIUS_MIN, RADIUS_MAX = 40, 4, 200
local GUARD_DEFAULT, GUARD_MIN, GUARD_MAX = 90, 25, 250 -- RealmPlan.GUARD_RADIUS and its limits
-- RealmRules.spawnRadius: only a quarter of the SpawnZone Radius is used, at most 30 studs.
local SPAWN_RADIUS_FRACTION, SPAWN_RADIUS_MAX = 0.25, 30
-- A terrain surface further than this from the clicked surface is reported.
local BASE_TOLERANCE = 4
-- GroundProbe: ray from Y=2000 downward 4000.
local RAY_START_Y, RAY_LENGTH = 2000, 4000
-- ChestPlacement.selectOnFloor and its chest footprint samples.
local FLOOR_START, FLOOR_DEPTH, FLOOR_SPREAD = 2, 14, 0.25
local BODY_SIZE_X, BODY_SIZE_Z = 4.5, 3
local FLOOR_RADIUS = 6

local function isFinite(value)
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function clampNumber(value, min, max, default)
	if not isFinite(value) then
		return default
	end
	return math.max(min, math.min(max, value))
end

-- Pure ------------------------------------------------------------------------------------------------------------

function M.spawnRadius(radius)
	return math.min(radius * SPAWN_RADIUS_FRACTION, SPAWN_RADIUS_MAX)
end

function M.plan(params, input, sampleHeight)
	local kind = params and params.kind
	local spec = SPEC[kind]
	if spec == nil then
		error("Unbekannte Markerart: " .. tostring(kind))
	end
	local point = if type(input) == "table" then input.point else nil
	if type(point) ~= "table" then
		error("Kein Punkt gewählt: bitte zuerst einen Punkt auf der Karte anklicken.")
	end
	if not isFinite(point.x) or not isFinite(point.z) then
		error("Ungültiger Punkt: X und Z müssen endliche Zahlen sein.")
	end
	-- The clicked surface is the base; the sampler only fills in when the click carries no height.
	local base = point.y
	if base == nil then
		base = if sampleHeight then sampleHeight(point.x, point.z) else nil
	end
	if not isFinite(base) then
		error("Ungültiger Punkt: keine endliche Höhe (Y).")
	end

	local lift = if spec.className == "SpawnLocation" then SPAWN_LIFT else TAGGED_LIFT
	local attributes = {}
	local warnings = {}
	if kind == "Expeditionsstart" then
		table.insert(
			warnings,
			"Expeditionsstart: Ein einziger Expeditionsstart-Marker ersetzt ALLE berechneten Startpunkte des Laufs. Wer einen setzt, sollte alle gewünschten Starts selbst setzen."
		)
	elseif kind == "Spawnzone" then
		local radius = clampNumber(params.radius, RADIUS_MIN, RADIUS_MAX, RADIUS_DEFAULT)
		attributes.Radius = radius
		table.insert(
			warnings,
			string.format(
				"Spawnzone: Nur Ausweich- und Beitrittspunkt. Sie wird nur benutzt, wenn der Lauf keine Startpunkte hat (weder Expeditionsstart-Marker noch berechnete). Spieler erscheinen zufällig im Umkreis von %g Studs (min(Radius × 0.25, 30)).",
				M.spawnRadius(radius)
			)
		)
	elseif kind == "Spawnpunkt" then
		table.insert(
			warnings,
			"Spawnpunkt: Andere Skripte nehmen den ersten gefundenen SpawnLocation im Workspace, auch wenn er deaktiviert (Enabled aus) ist. Mehrere Spawnpunkte können sich daher verdrängen."
		)
	elseif kind == "Extraktion" then
		attributes.Kind = "Free"
		table.insert(
			warnings,
			'Extraktion: Nur Kind = "Free" wird benutzt. Der Interaktionspunkt liegt auf der Geländehöhe unter dem Marker.'
		)
	elseif kind == "Beute" then
		table.insert(
			warnings,
			"Beute: Die Truhe steht auf dem Boden unter dem Marker (zum Beispiel ein Gebäudeboden). Liegt der Marker unter dem Gelände, wird seine Höhe ignoriert und sie steht auf offenem Gelände."
		)
	elseif kind == "Gegnerlager" then
		attributes.Boss = params.boss == true
		attributes.GuardRadius = clampNumber(params.guardRadius, GUARD_MIN, GUARD_MAX, GUARD_DEFAULT)
		table.insert(
			warnings,
			"Gegnerlager: Ein einziger Gegnerlager-Marker ersetzt ALLE berechneten Lager. Wer einen setzt, sollte alle gewünschten Lager selbst setzen."
		)
	elseif kind == "Patrouille" then
		attributes.Route = string.format("Weg %d", math.floor(clampNumber(params.route, 1, 99, 1)))
		attributes.Boss = params.boss == true
		attributes.Loop = params.loop == true
		table.insert(
			warnings,
			"Patrouille: Alle Marker mit derselben Nummer bilden einen Weg, in der Reihenfolge, in der sie gesetzt werden (Attribut Order). Ein einzelner Marker ist eine Wegwache. Kein Punkt darf weiter als 250 Studs von der Mitte des Wegs liegen."
		)
	end

	return {
		kind = kind,
		className = spec.className,
		tag = spec.tag,
		baseName = spec.baseName,
		color = spec.color,
		base = base,
		position = { x = point.x, y = base + lift, z = point.z },
		size = { x = MARKER_SIZE.x, y = MARKER_SIZE.y, z = MARKER_SIZE.z },
		attributes = attributes,
		warnings = warnings,
	}
end

-- Samples of a chest body footprint around (x, z): the centre and the four corners (ChestPlacement.samples).
local function footprint(x, z)
	local hx, hz = BODY_SIZE_X / 2, BODY_SIZE_Z / 2
	return {
		{ x, z },
		{ x - hx, z - hz },
		{ x + hx, z - hz },
		{ x - hx, z + hz },
		{ x + hx, z + hz },
	}
end

-- True when a flat floor lies below the marker spot: rays from FLOOR_START above the marker, FLOOR_DEPTH deep, all five
-- samples hit and differ by at most FLOOR_SPREAD. Only the exact spot; the game also tries nearby spots.
function M.floorOk(marker, floorBelow)
	local startY = marker.y + FLOOR_START
	local lowest, highest = math.huge, -math.huge
	for _, sample in footprint(marker.x, marker.z) do
		local y = floorBelow(sample[1], startY, sample[2], FLOOR_DEPTH)
		if y == nil then
			return false
		end
		lowest, highest = math.min(lowest, y), math.max(highest, y)
	end
	return highest - lowest <= FLOOR_SPREAD
end

local NO_TERRAIN = {
	Expeditionsstart = "Expeditionsstart: Unter dem Marker liegt kein trockenes Gelände (nichts oder nur Wasser). Das Spiel setzt Spieler immer auf die Geländehöhe, daher entsteht für diesen Start im Lauf kein Spawn.",
	Spawnzone = "Spawnzone: In der Mitte der Zone liegt kein trockenes Gelände. Das Spiel setzt Spieler auf Gelände; die Mitte liefert keinen Spawn, Punkte im Umkreis können noch Gelände finden.",
	Extraktion = "Extraktion: Unter dem Marker liegt kein trockenes Gelände. Das Spiel nimmt dann die Höhe des Markers (zum Beispiel für einen Steg).",
	Gegnerlager = "Gegnerlager: Unter dem Marker liegt kein trockenes Gelände. Die Gegnerplätze rund um das Lager brauchen trockenes, ebenes, offenes Gelände; ohne Gelände entstehen keine.",
	Patrouille = "Patrouille: Unter dem Marker liegt kein trockenes Gelände. Das Spiel nimmt dann die Höhe des Markers (zum Beispiel für eine Brücke).",
}

local OFF_BASE = {
	Expeditionsstart = "Das Spiel setzt Spieler auf das Gelände, nicht auf die angeklickte Fläche (zum Beispiel einen Gebäudeboden).",
	Spawnzone = "Das Spiel setzt Spieler auf das Gelände, nicht auf die angeklickte Fläche (zum Beispiel einen Gebäudeboden).",
	Extraktion = "Der Interaktionspunkt liegt am Gelände, nicht auf der angeklickten Fläche.",
	Gegnerlager = "Gegnerplätze entstehen auf dem Gelände, nicht auf der angeklickten Fläche.",
	Patrouille = "Der Weg läuft über das Gelände, nicht über die angeklickte Fläche.",
}

-- Pure: warnings from what the terrain probe saw. facts = { terrainY = number?, floorOk = boolean? }.
function M.assess(plan, facts)
	local out = {}
	local kind = plan.kind
	if kind == "Beute" then
		local markerY = plan.position.y
		if facts.terrainY ~= nil and facts.terrainY > markerY + FLOOR_START then
			table.insert(
				out,
				string.format(
					"Beute: Der Marker liegt unter dem Gelände (Gelände Y=%.1f, Marker Y=%.1f). Seine Höhe wird ignoriert, die Truhe steht auf offenem Gelände in der Nähe.",
					facts.terrainY,
					markerY
				)
			)
		elseif facts.floorOk == false then
			table.insert(
				out,
				string.format(
					"Beute: An dieser Stelle findet die Bodenprüfung (Strahl ab %g Studs über dem Marker, %g Studs tief) keinen ebenen Boden. Das Spiel probiert noch Stellen im Umkreis von %g Studs und weicht sonst auf offenes Gelände in der Nähe aus.",
					FLOOR_START,
					FLOOR_DEPTH,
					FLOOR_RADIUS
				)
			)
		end
		return out
	end
	local noTerrain = NO_TERRAIN[kind]
	if noTerrain == nil then
		return out -- Spawnpunkt: the game uses the SpawnLocation as it stands
	end
	if facts.terrainY == nil then
		table.insert(out, noTerrain)
	elseif math.abs(facts.terrainY - plan.base) > BASE_TOLERANCE then
		table.insert(
			out,
			string.format(
				"%s: Das Gelände liegt bei Y=%.1f, die angeklickte Fläche bei Y=%.1f (Unterschied %.1f Studs). %s",
				kind,
				facts.terrainY,
				plan.base,
				math.abs(facts.terrainY - plan.base),
				OFF_BASE[kind]
			)
		)
	end
	return out
end

-- World access -----------------------------------------------------------------------------------------------------

-- Same queries as src/server/GroundProbe.luau and the chest floor ray of EldoriaLootChests. Built on first use.
local function defaultProbes(services)
	local workspace = services.Workspace
	local terrainParams = RaycastParams.new()
	terrainParams.FilterType = Enum.RaycastFilterType.Include
	terrainParams.FilterDescendantsInstances = { services.Terrain }
	terrainParams.IgnoreWater = false
	return {
		terrainAt = function(x, z)
			local hit = workspace:Raycast(
				Vector3.new(x, RAY_START_Y, z),
				Vector3.new(0, -RAY_LENGTH, 0),
				terrainParams
			)
			if not hit or hit.Material == Enum.Material.Water then
				return nil
			end
			return hit.Position.Y
		end,
		floorBelow = function(x, y, z, depth, ignore)
			local params = RaycastParams.new()
			params.RespectCanCollide = true
			params.FilterDescendantsInstances = { ignore }
			local hit = workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -depth, 0), params)
			if not hit or hit.Material == Enum.Material.Water then
				return nil
			end
			return hit.Position.Y
		end,
	}
end

-- Workspace.EldoriaTools/<id>; returns (folder, createdByUs).
local function ensureFolder(services, id)
	local workspace = services.Workspace
	local root = workspace and workspace:FindFirstChild("EldoriaTools")
	local existing = root and root:FindFirstChild(id)
	if services.folderFor then
		return services.folderFor(id), existing == nil
	end
	local new = services.newInstance or Instance.new
	if root == nil then
		root = new("Folder")
		root.Name = "EldoriaTools"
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

local function uniqueName(folder, baseName)
	local index = 1
	while folder:FindFirstChild(baseName .. "_" .. index) do
		index += 1
	end
	return baseName .. "_" .. index
end

-- The next place in a way: one behind the last marker of the same Route in the folder.
local function nextOrder(folder, route)
	local last = 0
	for _, child in folder:GetChildren() do
		local order = child:GetAttribute("Order")
		if child:GetAttribute("Route") == route and type(order) == "number" then
			last = math.max(last, order)
		end
	end
	return last + 1
end

function M.apply(plan, services)
	local new = services.newInstance or Instance.new
	local log = services.log or function() end
	local folder, created = ensureFolder(services, M.id)
	local name = uniqueName(folder, plan.baseName)
	local pos, size = plan.position, plan.size

	local part = new(plan.className)
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.Size = Vector3.new(size.x, size.y, size.z)
	part.Position = Vector3.new(pos.x, pos.y, pos.z)
	if plan.className == "SpawnLocation" then
		part.Neutral = true
		part.Duration = 0
	end
	if plan.tag then
		part:AddTag(plan.tag)
	end
	for key, value in plan.attributes do
		part:SetAttribute(key, value)
	end
	if plan.kind == "Patrouille" then
		part:SetAttribute("Order", nextOrder(folder, plan.attributes.Route))
	end
	-- Editor-only visual; not saved with the place.
	local box = new("BoxHandleAdornment")
	box.Name = "Editoranzeige"
	box.Adornee = part
	box.Size = Vector3.new(size.x, size.y, size.z)
	box.Color3 = Color3.fromRGB(plan.color[1], plan.color[2], plan.color[3])
	box.Transparency = 0.5
	box.AlwaysOnTop = true
	box.Archivable = false
	box.Parent = part
	part.Parent = folder

	local warnings = table.clone(plan.warnings)
	local ok, result = pcall(function()
		local probes = services.probes or defaultProbes(services)
		local facts = { terrainY = probes.terrainAt(pos.x, pos.z) }
		if plan.kind == "Beute" and not (facts.terrainY ~= nil and facts.terrainY > pos.y + FLOOR_START) then
			facts.floorOk = M.floorOk(pos, function(x, y, z, depth)
				return probes.floorBelow(x, y, z, depth, part)
			end)
		end
		return M.assess(plan, facts)
	end)
	if ok then
		for _, warning in result do
			table.insert(warnings, warning)
		end
	else
		table.insert(warnings, "Geländeprüfung fehlgeschlagen: " .. tostring(result))
	end
	for _, warning in warnings do
		log("[Marker] " .. warning)
	end

	local summary = string.format("%s %s gesetzt (%.1f, %.1f, %.1f)", plan.kind, name, pos.x, pos.y, pos.z)
	if #warnings > 0 then
		summary ..= string.format("; %d Hinweis(e) in der Ausgabe", #warnings)
	end
	return {
		summary = summary,
		instance = part,
		folder = folder,
		folderCreated = created,
		name = name,
		warnings = warnings,
	}
end

function M.remove(record, _services)
	local removed = false
	if record.instance and record.instance.Parent ~= nil then
		record.instance:Destroy()
		removed = true
	end
	local folder = record.folder
	if record.folderCreated and folder and folder.Parent ~= nil and #folder:GetChildren() == 0 then
		folder:Destroy()
	end
	return { summary = if removed then record.name else "bereits entfernt" }
end

return M
