--!nocheck
-- Dwarf kit library (VR test): one folder ServerStorage.ZwergenBaukasten with every dwarf module, sorted into sub-folders,
-- each module a Model at the origin with its pivot at the floor centre and its front at +Z. Run in Edit mode:
--   local L = loadstring(<this file>)() ; print(L.build())      -- later: L.remove()
-- Sources in the place: ServerStorage.VR_ToyDwarfLib (bundle 1, tools/studio/vr_toydwarf.luau) and
-- Workspace.ToyDwarfLandscape.Wave3 (bundle 2, placed by hand; the first copy of each module is taken). Loaded by id: bundle 3,
-- the env-toypeak-* modules and the snow ridges ENV-706..709, which are cached in ServerStorage.RidgeLib. The ridge ids come
-- from the rock session (robelior-ridge-c2-asset-ids.md in the shared upload folder, branch fix/rock-colour-snow) and are
-- recorded there, not in this branch.
-- The new library is built aside and swapped in only when nothing failed. Options of build():
--   partial = true   build although a source or a module is missing (listed in `missing`)
--   replace = true   replace an existing ZwergenBaukasten that this tool did not create
-- Modules loaded by id have NO collision and are not walk-tested. Look, orientation and the offsets of the bundle 3 meshes were
-- checked by eye only, for a library made by hand in a local scratch place; this script itself has not run in Studio.
-- The still flame mesh of the brazier is invisible (Transparency 1): fire has to move, add particles where it is placed.
local M = {}

local ServerStorage = game:GetService("ServerStorage")
local InsertService = game:GetService("InsertService")

local NAME, OWNER, OWNER_VALUE = "ZwergenBaukasten", "BuiltBy", "vr_dwarf_kit_library"
local LIB1, RIDGES = "VR_ToyDwarfLib", "RidgeLib"

local ROCK, WALLS, GATES = "01 Fels und Berge", "02 Mauern und Tuerme", "03 Tore"
local LAMPS, HALLS = "05 Lampen und Feuer", "07 Hallen Saeulen Statuen"

-- eldoria-kit-toydwarf3-1. offset = center - pivot of the mesh in tools/studio/vr_kit_manifest_toydwarf3.luau: every mesh,
-- neon and trim too, lies in its own grid cell of the bundle. The test compares these numbers with the manifest.
local BUNDLE3 = {
	id = 93305345857058,
	markerStep = Vector3.new(69.87, 0.8, 1.2), -- marker_2 minus marker_1
	categories = {
		["env-toydwarf-brazier"] = LAMPS,
		["env-toydwarf-face-relief"] = HALLS,
		["env-toydwarf-lamp-post"] = LAMPS,
		["env-toydwarf-parapet-corner"] = WALLS,
		["env-toydwarf-parapet-straight"] = WALLS,
	},
	-- stylua: ignore
	meshes = {
		{ name = "toydwarf_brazier__body", module = "env-toydwarf-brazier", offset = Vector3.new(0, 3.0194, 0) },
		{ name = "toydwarf_brazier__neon", module = "env-toydwarf-brazier", offset = Vector3.new(0.0003, 7.4625, 0.1014) },
		{ name = "toydwarf_face_relief__body", module = "env-toydwarf-face-relief", offset = Vector3.new(0, 16, 0) },
		{ name = "toydwarf_face_relief__neon", module = "env-toydwarf-face-relief", offset = Vector3.new(0, 24.6, 7.05) },
		{ name = "toydwarf_face_relief__trim", module = "env-toydwarf-face-relief", offset = Vector3.new(0, 17.11, 2.4) },
		{ name = "toydwarf_lamp_post__body", module = "env-toydwarf-lamp-post", offset = Vector3.new(0, 5.7075, 0) },
		{ name = "toydwarf_lamp_post__neon", module = "env-toydwarf-lamp-post", offset = Vector3.new(0, 8.985, 0) },
		{ name = "toydwarf_parapet_corner__body", module = "env-toydwarf-parapet-corner", offset = Vector3.new(-0.625, 2.4807, -0.625) },
		{ name = "toydwarf_parapet_straight__body", module = "env-toydwarf-parapet-straight", offset = Vector3.new(0, 1.75, 5.42) },
	},
}

-- Single uploads. offset = centre of the main mesh (named like the module) seen from the module origin; without an offset the
-- pivot is the floor centre of the main mesh. Ids: assets/catalog/roblox-model-ids-toypeak-castle.md.
local SINGLES = {
	{
		id = 72263900052106,
		name = "env-toypeak-castle-wall-a",
		category = WALLS,
		offset = Vector3.new(0, 16, -0.001),
	},
	{
		id = 84945935328810,
		name = "env-toypeak-castle-tower-a",
		category = WALLS,
		offset = Vector3.new(0, 24, 0),
	},
	{
		id = 140514538336432,
		name = "env-toypeak-gate-slot-a",
		category = GATES,
		offset = Vector3.new(0, 24, 0),
	},
	{
		id = 134432342523762,
		name = "env-toypeak-hall-bay-a",
		category = HALLS,
		offset = Vector3.new(0, 11.5, 0),
	},
	{ id = 102078184208353, name = "env-toypeak-turret-a", category = WALLS },
	{ id = 71337465691389, name = "env-toypeak-battlement-ledge-a", category = WALLS },
}

local RIDGE_IDS =
	{ ENV706 = 72058334050157, ENV707 = 87289802036224, ENV708 = 91997393184823, ENV709 = 139353437960604 }

local WAVE3 = {
	"env-toydwarf-statue-guardian",
	"env-toydwarf-pillar-base",
	"env-toydwarf-pillar-shaft",
	"env-toydwarf-pillar-capital",
	"env-toydwarf-rockwall-a",
	"env-toydwarf-rockwall-b",
	"env-toydwarf-rock-door-frame",
}

M.data = { bundle3 = BUNDLE3, singles = SINGLES, ridges = RIDGE_IDS, wave3 = WAVE3 }

-- Folder of a bundle 1 or 2 module, by name.
local function category(name: string): string
	local function has(...): boolean
		for _, word in { ... } do
			if string.find(name, word, 1, true) then
				return true
			end
		end
		return false
	end
	if has("viaduct", "bridge", "stairs", "rail") then
		return "04 Bruecken Treppen Schienen"
	elseif has("gate", "door") then
		return GATES
	elseif has("cliff", "rock", "snow-mound") then
		return ROCK
	elseif has("tile") then
		return "06 Boden"
	elseif has("pillar", "statue") then
		return HALLS
	end
	return "08 Minen Requisiten"
end

local function style(part: any)
	part.Anchored = true
	part.CanCollide = false -- these modules have no collision yet
	part.Color = Color3.new(1, 1, 1) -- the look is in the vertex colours, LoadAsset sets a grey part colour
	local name = string.lower(part.Name)
	if string.find(name, "neon", 1, true) then
		if string.find(name, "toypeak", 1, true) then -- castle windows: see-through glass, never glowing yellow
			part.Material = Enum.Material.Glass
			part.Color = Color3.fromRGB(140, 180, 215)
			part.Transparency = 0.35
		else
			part.Material = Enum.Material.Neon
		end
	end
end

local function partsOf(root: any): { any }
	local list = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(list, d)
		end
	end
	return list
end

-- Moves the model so that `pivot` (front +Z, floor centre) lies at the origin.
local function normalise(model: any, pivot: CFrame)
	local back = pivot:Inverse()
	for _, part in partsOf(model) do
		part.CFrame = back * part.CFrame
	end
	model.WorldPivot = CFrame.identity
end

local function build(report: any): any
	local folder = Instance.new("Folder")
	folder.Name = NAME
	folder:SetAttribute(OWNER, OWNER_VALUE)

	local function fail(name: string, err: any)
		report.errors[name] = string.sub(tostring(err), 1, 160)
	end
	local function put(model: any, name: string, group: string)
		local parent = folder:FindFirstChild(group)
		if parent == nil then
			parent = Instance.new("Folder")
			parent.Name = group
			parent.Parent = folder
		end
		model.Name = name
		model.Parent = parent
		report.modules += 1
	end
	local function load(name: string, id: number): any
		local ok, result = pcall(function()
			return InsertService:LoadAsset(id)
		end)
		if ok and result then
			return result
		end
		fail(name, if ok then "LoadAsset returned nothing" else result)
		return nil
	end
	-- One module; an error is recorded under its name and does not stop the others.
	local function module(name: string, group: string, make: () -> any)
		local ok, result = pcall(make)
		if ok then
			put(result, name, group)
		else
			fail(name, result)
		end
	end

	-- bundle 3 first: its markers tell whether LoadAsset turned the geometry by 180 degrees against the glTF axes
	local raw = load("bundle3", BUNDLE3.id)
	if raw == nil then
		return folder
	end
	local meshes = {}
	for _, part in partsOf(raw) do
		meshes[part.Name] = part
	end
	if meshes.marker_1 == nil or meshes.marker_2 == nil then
		fail("bundle3", "markers missing: orientation unknown")
		return folder
	end
	local step = meshes.marker_2.CFrame.Position - meshes.marker_1.CFrame.Position
	local flip = step.X < 0
	local turn = CFrame.Angles(0, if flip then math.pi else 0, 0)
	report.flipped = flip
	if (turn * step - BUNDLE3.markerStep).Magnitude > 0.5 then
		fail("bundle3", "markers do not match the manifest (scale or mirroring): " .. tostring(step))
		return folder
	end
	local models = {}
	for _, mesh in BUNDLE3.meshes do
		local source = meshes[mesh.name]
		if source == nil then
			fail(mesh.module, "mesh missing in the bundle: " .. mesh.name)
			continue
		end
		local part = source:Clone()
		style(part)
		if mesh.name == "toydwarf_brazier__neon" then
			part.Transparency = 1 -- still flame: whoever places the brazier adds moving particle fire
		end
		-- same rotation as loaded, but at its place in the module; normalise() then turns the front to +Z
		part.CFrame = CFrame.new(turn * mesh.offset) * source.CFrame.Rotation
		models[mesh.module] = models[mesh.module] or Instance.new("Model")
		part.Parent = models[mesh.module]
	end
	for name, group in BUNDLE3.categories do
		if models[name] and report.errors[name] == nil then
			normalise(models[name], turn)
			put(models[name], name, group)
		end
	end
	raw:Destroy()

	for _, single in SINGLES do
		local asset = load(single.name, single.id)
		if asset then
			module(single.name, single.category, function()
				local model, main = Instance.new("Model"), nil
				for _, part in partsOf(asset) do
					local copy = part:Clone()
					style(copy)
					copy.Parent = model
					main = if copy.Name == single.name then copy else main
				end
				assert(main, "main mesh missing")
				local offset = single.offset or Vector3.new(0, main.Size.Y / 2, 0)
				normalise(model, CFrame.new(main.CFrame.Position - turn * offset) * turn)
				return model
			end)
			asset:Destroy()
		end
	end

	-- ridges: from RidgeLib, missing ones are loaded into it (it is never deleted)
	for name, id in RIDGE_IDS do
		local cache = ServerStorage:FindFirstChild(RIDGES)
		local source = cache and cache:FindFirstChild(name)
		if source == nil then
			source = load(name, id)
			if source then
				if cache == nil then
					cache = Instance.new("Folder")
					cache.Name = RIDGES
					cache.Parent = ServerStorage
				end
				source.Name = name
				source.Parent = cache
			end
		end
		if source then
			module(name, ROCK, function()
				local model = Instance.new("Model")
				for _, part in partsOf(source) do
					local copy = part:Clone()
					style(copy)
					copy.Parent = model
				end
				local main = assert(model:FindFirstChildWhichIsA("BasePart"), "no mesh")
				normalise(
					model,
					CFrame.new(main.CFrame.Position - Vector3.new(0, main.Size.Y / 2, 0))
						* main.CFrame.Rotation
						* turn
				)
				return model
			end)
		end
	end

	-- bundle 1: finished modules at the origin already; they keep their parts and colliders
	local lib1 = ServerStorage:FindFirstChild(LIB1)
	if lib1 then
		for _, source in lib1:GetChildren() do
			if source:IsA("Model") then
				module(source.Name, category(source.Name), function()
					return source:Clone()
				end)
			end
		end
	else
		table.insert(report.missing, "ServerStorage." .. LIB1)
	end

	-- bundle 2: copies standing in the landscape; floor centre and turn come from the body mesh
	local landscape = workspace:FindFirstChild("ToyDwarfLandscape")
	local wave3 = landscape and landscape:FindFirstChild("Wave3")
	if wave3 then
		for _, name in WAVE3 do
			local source = wave3:FindFirstChild(name)
			if source then
				module(name, category(name), function()
					local model = source:Clone()
					local body
					for _, part in partsOf(model) do
						body = if string.find(part.Name, "__body", 1, true) then part else body
					end
					assert(body, "body mesh missing")
					normalise(
						model,
						CFrame.new(body.CFrame.Position - Vector3.new(0, body.Size.Y / 2, 0))
							* body.CFrame.Rotation
							* turn
					)
					return model
				end)
			else
				table.insert(report.missing, "Wave3." .. name)
			end
		end
	else
		table.insert(report.missing, "Workspace.ToyDwarfLandscape.Wave3")
	end
	return folder
end

function M.build(options: any?)
	options = options or {}
	local report: any = { ok = false, modules = 0, missing = {}, errors = {}, replaced = false }
	local old = ServerStorage:FindFirstChild(NAME)
	if old and old:GetAttribute(OWNER) ~= OWNER_VALUE and not options.replace then
		report.error = "ServerStorage."
			.. NAME
			.. " was not made by this tool: nothing changed, pass replace = true to replace it"
		return report
	end
	local ok, folder = pcall(build, report)
	if not ok then
		report.error = tostring(folder)
	elseif next(report.errors) ~= nil then
		report.error = "some modules failed: the library was not changed"
	elseif #report.missing > 0 and not options.partial then
		report.error =
			"sources missing: the library was not changed, pass partial = true to build without them"
	else
		if old then
			old:Destroy()
			report.replaced = true
		end
		folder.Parent = ServerStorage
		report.ok = true
		return report
	end
	if ok then
		folder:Destroy()
	end
	return report
end

-- Deletes only a library made by this tool; RidgeLib and the sources stay.
function M.remove()
	local old = ServerStorage:FindFirstChild(NAME)
	if old == nil or old:GetAttribute(OWNER) ~= OWNER_VALUE then
		return { ok = true, removed = false }
	end
	old:Destroy()
	return { ok = true, removed = true }
end

return M
