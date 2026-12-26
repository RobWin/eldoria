--[[
	Eldoria - dresses the strongholds of the combined place "Vier Reiche" with the uploaded Blender kits (Studio tool,
	NOT shipped, not mapped in any project file). Run in Edit mode after vr_strongholds has built its output.

	  local K = require(game.ServerStorage._VR_Tools.KitPlace)
	  K.prepare()          source: ServerStorage.KitElf1 / KitDwarf1 / KitPeak1  ->  ServerStorage.VR_KitLib
	  K.build("elves")     K.build("dwarves")     K.build() = both
	  K.preview("peaks")   K.build("peaks")       workspace.VierReiche_Kulisse, see PEAKS
	  K.clear("elves")     K.clear() = everything

	MANIFEST  prepare(manifest) takes the table of vr_kit_manifest.luau; without an argument it requires the ModuleScript
	ServerStorage._VR_Tools.KitManifest. The "test" bundle is skipped.
	RESULT  { ok = true, ... } or { ok = false, error = text }. Deterministic, no random numbers. Every check runs before
	the first change, so a refused call leaves the place as it was.

	OUTPUT  workspace.VierReiche_KitVisuals.<Elfen.Elfen_<id> | Zwerge | Gipfel>. Visual only: no collision, query, touch.
	HIDING  Only parts of the folders in the allow-lists below get Transparency 1; their collision and lights stay. The old
	value is kept in the attribute KitPrevTransparency and restored by clear.
	Kept visible although their folder is listed, because no module replaces them: the furniture and lamp of the root room,
	two wall blocks around the side door, and the chasm (floors, lava, ramp, boulders) below the entrance bridge.

	PEAKS  The volcano is every part of the backdrop with vulkan / volcano / krater / crater / lava in its own name or in
	that of an ancestor below VierReiche_Kulisse; without such a name the parts of lava or neon material. Parts that stand
	over those are kept too. Without any hint build refuses: pass { volcano = { x =, z =, r = } } or { noVolcano = true }.
	Other options: spacing (1100), mapHalf (8000), baseY (default: lowest terrain at the map edge minus 18).
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local LIB, OUT, KEEP = "VR_KitLib", "VierReiche_KitVisuals", "KitPrevTransparency"
local ELF_ROOT, DWARF_ROOT, PEAK_ROOT = "VierReiche_Baumhaeuser", "VierReiche_Festung", "VierReiche_Kulisse"
local MAX_RESIDUAL = 0.5

-- Copy of assets/studio/trim-sheet-ids.json (only the sheets that the manifest uses).
local SHEETS = {
	["Ironpeak | trim sheet"] = { "75113428166577", "115035732617073", "101943364208111" },
	["Ironpeak | interior trim sheet"] = { "97686266708488", "84713881357593", "120509505807452" },
	["Silverwood | trim sheet"] = { "105998992407337", "133444980976056", "71790502506940" },
}

-- Canopy snap points of assets/specs/env-elfkit-*.json: "x,y,z,scale,use" in Blender axes; use g = gold, s = silver.
-- stylua: ignore
local CANOPIES = {
	["env-elfkit-trunk-s"] = {
		"-32.33,-34.62,97.88,1,s",
		"-12.57,-40.42,87.56,0.76,s",
		"-44.11,-27.81,93.58,0.72,s",
		"-40.32,30.15,103.24,1,s",
		"-43.95,6.66,94.71,0.89,s",
		"-36.5,42.42,100.27,0.86,s",
		"24.44,46.58,101.52,0.95,g",
		"8.53,42.55,88.72,0.7,g",
		"40.69,37.79,95.87,0.69,g",
		"46.65,-20.77,106.84,1,s",
		"40.64,-2.7,96.34,0.79,s",
		"36.08,-38.13,103.84,0.82,s",
		"-5.3,-42.46,130.32,1,g",
		"14.43,-36.18,117.36,0.72,g",
		"-20.95,-43.61,126.28,0.74,g",
		"-37.2,-13.94,139.4,1.05,s",
		"-26.69,-21.17,123.67,0.88,s",
		"-44.19,3.65,131.82,0.94,s",
		"-13.44,40.43,133.96,1.05,s",
		"-22.85,27.24,120.14,0.94,s",
		"0.52,51.96,129.11,0.94,s",
		"42.7,10.35,143.04,1.05,s",
		"29.4,23.55,125.42,0.94,s",
		"48.38,-1.67,134.97,0.76,s",
		"23.22,-35.93,139.44,1.05,s",
		"33.85,-23.4,122.67,0.91,s",
		"12.22,-42.88,129.79,0.8,s",
		"-12.65,-17,155.84,1.1,s",
		"-17.2,-4.17,126.3,0.82,s",
		"-10.91,-20.83,137.15,0.82,s",
		"2.93,21.42,154,1,g",
		"-6.37,16.9,125.83,0.83,g",
		"9.53,20.75,135.9,0.83,g",
		"21.39,-10.32,154.92,1.1,s",
		"20.64,-0.36,126.16,0.81,s",
		"20.86,-15.43,136.04,0.89,s",
		"-10,-17.32,144,1,s",
		"-11,19.05,147.6,1,s",
		"21,0,144,1,s",
		"-0,-4,181.8,1,s",
		"-8.43,7.07,174.6,1,s",
		"11.28,4.1,172.8,1,s",
		"2.43,13.79,167.4,1,s",
		"-16,-0,165.6,1,s",
		"17.21,24.57,129.6,1,s",
		"-29.54,5.21,131.4,1,s",
		"4.69,-26.59,133.2,1,s",
	},
	["env-elfkit-trunk-l"] = {
		"-32.33,-41.33,109.48,1.25,s",
		"-13.08,-40.47,97.74,1.03,s",
		"-48.08,-27.48,104.91,0.92,s",
		"-44.53,33.55,115.7,1.25,s",
		"-46,8.65,106.23,1.04,s",
		"-39,47.1,112.26,0.97,s",
		"28.98,50.68,113.5,1.19,g",
		"15.51,47.68,99.76,0.86,g",
		"49.08,42.21,109.01,1.03,g",
		"50.8,-25.09,119.8,1.25,s",
		"50.53,-6.04,109.32,1.07,s",
		"41.91,-40.8,116.07,0.92,s",
		"-6.76,-47.3,146.3,1.25,g",
		"12.91,-36.57,132.2,1.02,g",
		"-25.19,-43.07,141,1.11,g",
		"-43.81,-6.01,156.41,1.31,s",
		"-32.4,-25.88,139.34,0.95,s",
		"-46.24,7.55,148.76,1.18,s",
		"-10.26,45.63,150.33,1.31,s",
		"-28.84,29.44,137.29,1.12,s",
		"3.9,55.43,145.45,1.03,s",
		"42.46,19.82,160.44,1.31,s",
		"27.54,28.24,141.57,1.17,s",
		"47.27,0.31,150.73,0.97,s",
		"27.23,-38.74,156.34,1.31,s",
		"35.32,-23.8,138.92,1,s",
		"10.86,-51.93,148.28,1.05,s",
		"-20.56,-11.86,174.43,1.38,s",
		"-18.71,-5.63,143.08,1.16,s",
		"-14.76,-22.28,154.15,1.2,s",
		"-1.79,23.57,172.45,1.25,g",
		"-6.19,19.13,142.47,1.07,g",
		"9.81,24.11,153.57,1.09,g",
		"23.27,-11.37,173.44,1.38,s",
		"23.63,1.51,142.67,1.2,s",
		"23.33,-18.09,154.32,1.01,s",
		"-12.5,-21.65,164,1.25,s",
		"-13.75,23.82,168.1,1.25,s",
		"26.25,0,164,1.25,s",
		"-0,-5,207.05,1.25,s",
		"-10.53,8.84,198.85,1.25,s",
		"14.1,5.13,196.8,1.25,s",
		"3.04,17.23,190.65,1.25,s",
		"-20,-0,188.6,1.25,s",
		"21.51,30.72,147.6,1.25,s",
		"-36.93,6.51,149.65,1.25,s",
		"5.86,-33.24,151.7,1.25,s",
	},
	["env-elfkit-slimtree"] = {
		"-6.13,-23.46,56.08,0.8,s",
		"1.72,-22.39,47.09,0.59,s",
		"-17.38,-1.83,79.6,0.85,s",
		"-11.05,-8.3,64.29,0.71,s",
		"-13.28,23.73,58.24,0.8,g",
		"-20.38,14.27,51.11,0.6,g",
		"10.09,21.31,82.44,0.85,s",
		"1.88,17.88,66.07,0.66,s",
		"27.96,4.36,59.92,0.8,s",
		"19.92,15.31,48.61,0.6,s",
		"15.53,-10.96,86.96,0.85,s",
		"17.73,-4.09,65.81,0.72,s",
		"0,0,92,0.95,s",
	},
}

-- ---------------------------------------------------------------------------------------------- helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function fail(message)
	return { ok = false, error = message }
end

local function guardRun()
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	return nil
end

local function vec(list)
	return Vector3.new(list[1], list[2], list[3])
end

local function abs(v)
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

local function turnY(degrees)
	return CFrame.Angles(0, math.rad(degrees), 0)
end

-- Half extents of the world box of a part.
local function worldHalf(part)
	local cf, size = part.CFrame, part.Size
	return (abs(cf.RightVector) * size.X + abs(cf.UpVector) * size.Y + abs(cf.LookVector) * size.Z) / 2
end

-- ---------------------------------------------------------------------------------------------- library

-- Rigid transform from bundle space to the place, from the marker centres.
local function solve(markers, parts)
	local from, to = {}, {}
	for index, marker in markers do
		from[index] = vec(marker.center)
		to[index] = parts[marker.name].CFrame.Position
	end
	local function basis(p)
		local x = (p[2] - p[1]).Unit
		local z = x:Cross(p[3] - p[1]).Unit
		return CFrame.fromMatrix(Vector3.zero, x, z:Cross(x), z)
	end
	local turn = basis(to) * basis(from):Inverse()
	local shift = Vector3.zero
	for index in from do
		shift += (to[index] - turn * from[index]) / #from
	end
	return CFrame.new(shift) * turn
end

-- Rotation snapped to whole quarter turns, or nil when it is anything else.
local function snapped(cf)
	local axes = {}
	for index, axis in { cf.XVector, cf.YVector, cf.ZVector } do
		local round = Vector3.new(math.round(axis.X), math.round(axis.Y), math.round(axis.Z))
		if (axis - round).Magnitude > 0.02 then
			return nil
		end
		axes[index] = round
	end
	return CFrame.fromMatrix(Vector3.zero, axes[1], axes[2], axes[3])
end

local function readBundle(bundle)
	local kit, number = string.match(bundle.name, "^eldoria%-kit%-(%a+)%-(%d+)$")
	if kit == nil then
		return nil, "unexpected bundle name " .. tostring(bundle.name)
	end
	local name = "Kit" .. string.upper(string.sub(kit, 1, 1)) .. string.sub(kit, 2) .. number
	local source = ServerStorage:FindFirstChild(name)
	if source == nil then
		return nil, "ServerStorage." .. name .. " is missing"
	end
	local parts = {}
	for _, inst in source:GetDescendants() do
		if inst:IsA("MeshPart") then
			if parts[inst.Name] then
				return nil, name .. ": two meshes are called " .. inst.Name
			end
			parts[inst.Name] = inst
		end
	end
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			if parts[mesh.name] == nil then
				return nil, name .. ": mesh " .. mesh.name .. " is missing"
			end
		end
	end
	local toBundle = solve(bundle.markers, parts):Inverse()
	local worst, found = 0, {}
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			local part = parts[mesh.name]
			local at = toBundle * part.CFrame
			local residual = (at.Position - vec(mesh.center)).Magnitude
			worst = math.max(worst, residual)
			if residual > MAX_RESIDUAL then
				return nil,
					string.format("%s: %s is %.2f studs off (scale or mirroring?)", name, mesh.name, residual)
			end
			local turn = snapped(at)
			if turn == nil then
				return nil, name .. ": " .. mesh.name .. " is turned against its bundle"
			end
			local size = abs(turn:VectorToWorldSpace(part.Size))
			if (size - vec(mesh.size)).Magnitude > MAX_RESIDUAL then
				return nil, string.format("%s: %s has size %s", name, mesh.name, tostring(size))
			end
			if mesh.module then
				if mesh.sheet and SHEETS[mesh.sheet] == nil then
					return nil, "no texture ids for the sheet " .. mesh.sheet
				end
				table.insert(found, { mesh = mesh, part = part, turn = turn })
			end
		end
	end
	return { name = name, residual = worst, found = found }, nil
end

function M.prepare(manifest)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	if manifest == nil then
		local tools = ServerStorage:FindFirstChild("_VR_Tools")
		local module = tools and tools:FindFirstChild("KitManifest")
		if module == nil then
			return fail("pass the manifest table or mount it as ServerStorage._VR_Tools.KitManifest")
		end
		manifest = (require :: any)(module)
	end
	local bundles, report = {}, {}
	for _, bundle in manifest.bundles do
		if bundle.kit ~= "test" then
			local result, reason = readBundle(bundle)
			if result == nil then
				return fail(reason)
			end
			table.insert(bundles, result)
			table.insert(report, { name = result.name, meshes = #result.found, residual = result.residual })
		end
	end
	local lib, models, modules = Instance.new("Folder"), {}, 0
	lib.Name = LIB
	for _, bundle in bundles do
		for _, entry in bundle.found do
			local mesh = entry.mesh
			local model = models[mesh.module]
			if model == nil then
				model = Instance.new("Model")
				model.Name = mesh.module
				model.WorldPivot = CFrame.identity
				model.Parent = lib
				models[mesh.module] = model
				modules += 1
			end
			local part = entry.part:Clone()
			part:ClearAllChildren()
			part.CFrame = CFrame.new(vec(mesh.center) - vec(mesh.pivot)) * entry.turn
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Transparency = 0
			part.Color = Color3.new(mesh.color[1], mesh.color[2], mesh.color[3])
			part.Material = if mesh.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
			part.DoubleSided = mesh.doubleSided
			part.CastShadow = not mesh.doubleSided and string.sub(mesh.module, 1, 9) ~= "env-peak-"
			if mesh.sheet then
				local ids = SHEETS[mesh.sheet]
				local look = Instance.new("SurfaceAppearance")
				look.ColorMap = "rbxassetid://" .. ids[1]
				look.NormalMap = "rbxassetid://" .. ids[2]
				look.RoughnessMap = "rbxassetid://" .. ids[3]
				look.Parent = part
			end
			part.Parent = model
			breathe()
		end
	end
	local old = ServerStorage:FindFirstChild(LIB)
	if old then
		old:Destroy()
	end
	lib.Parent = ServerStorage
	return { ok = true, modules = modules, bundles = report }
end

-- ---------------------------------------------------------------------------------------------- placing and hiding

-- Collects clones in a detached container; nothing reaches the workspace before commit().
local function newStage(container)
	local lib = ServerStorage:FindFirstChild(LIB)
	local stage = { container = container, modules = {}, placements = 0, meshes = 0, hide = {} }
	-- scale is given in module axes (x along, y up, z towards the front).
	function stage.put(id, frame, scale)
		local model = lib and lib:FindFirstChild(id)
		if model == nil then
			error("module " .. id .. " is not in ServerStorage." .. LIB .. ": run prepare()", 0)
		end
		local by = scale or Vector3.one
		for _, source in model:GetChildren() do
			local part = source:Clone()
			local cf = source.CFrame
			local turn = cf - cf.Position
			part.Size = source.Size * abs(turn:VectorToObjectSpace(by))
			part.CFrame = frame * CFrame.new(cf.Position * by) * turn
			part.Parent = container
			stage.meshes += 1
		end
		stage.modules[id] = (stage.modules[id] or 0) + 1
		stage.placements += 1
		breathe()
	end
	return stage
end

local function hideParts(list)
	for _, part in list do
		if part:GetAttribute(KEEP) == nil then
			part:SetAttribute(KEEP, part.Transparency)
		end
		part.Transparency = 1
		breathe()
	end
	return #list
end

local function restore(root)
	local count = 0
	for _, part in if root then root:GetDescendants() else {} do
		local value = part:GetAttribute(KEEP)
		if value ~= nil and part:IsA("BasePart") then
			part.Transparency = value
			part:SetAttribute(KEEP, nil)
			count += 1
		end
		breathe()
	end
	return count
end

-- All parts of one allow-listed group; keep(part) -> true leaves a part visible.
local function collect(stage, root, name, keep)
	local folder = root:FindFirstChild(name)
	if folder == nil then
		error("group " .. root.Name .. "." .. name .. " is missing: rebuild the stronghold first", 0)
	end
	for _, part in folder:GetDescendants() do
		if part:IsA("BasePart") and not (keep and keep(part)) then
			table.insert(stage.hide, part)
		end
	end
	return folder
end

local function readSite(root, id)
	local text = root:GetAttribute("Site_" .. id)
	if type(text) ~= "string" then
		return nil
	end
	local n = string.split(text, ",")
	local x, y, z, yaw = tonumber(n[1]), tonumber(n[2]), tonumber(n[3]), tonumber(n[4])
	return if x and y and z and yaw then { at = Vector3.new(x, y, z), yaw = yaw } else nil
end

-- The attribute must still describe the built geometry: some part of the group has to sit exactly at `point`.
local function checkOrigin(folder, point, flat)
	for _, part in folder:GetChildren() do
		if part:IsA("BasePart") then
			local off = part.CFrame.Position - point
			if (if flat then off * Vector3.new(1, 0, 1) else off).Magnitude < 0.1 then
				return
			end
		end
	end
	error(folder.Name .. " does not stand at its stored site: rebuild the stronghold first", 0)
end

-- ---------------------------------------------------------------------------------------------- elf settlements
-- Same numbers as SMALL / LARGE / NEIGHBOUR in vr_strongholds.luau and layout() in tools/gen/elf_kit_preview.py.

local SMALL = { key = "s", R = 16, P = 30, inner = 29, outer = 48, house = 39, bridges = { 250 } }
local LARGE = { key = "l", R = 20, P = 36, inner = 33, outer = 54, house = 45, bridges = { 230, 290 } }
local GAP, SLIM_INNER = 58, 24
local ELF_SITES = { "Goldlaubkron", "Silberrast", "Lichtwipfel", "Hainstern", "Wisperkron", "Taublick" }
local MAIN = "Goldlaubkron"

-- Ring frame in tree space (door at +Z): -Z points away from the trunk.
local function ring(angle, radius, y)
	local a = math.rad(angle)
	return CFrame.new(-radius * math.sin(a), y or 0, radius * math.cos(a)) * turnY(180 - angle)
end

local function treeFrame(site)
	local a = math.rad(site.yaw)
	local x, z = Vector3.new(math.sin(a), 0, -math.cos(a)), Vector3.new(math.cos(a), 0, math.sin(a))
	return CFrame.fromMatrix(site.at, x, Vector3.yAxis, z)
end

local function placeTree(stage, root, id, site)
	local s = if id == MAIN then LARGE else SMALL
	local key, R, P, inner, outer = s.key, s.R, s.P, s.inner, s.outer
	local tree = treeFrame(site)
	local function put(name, frame, scale)
		stage.put("env-elfkit-" .. name, tree * frame, scale)
	end
	local function canopies(name, base)
		local silver = 0
		for index, text in CANOPIES["env-elfkit-" .. name] do
			local n = string.split(text, ",")
			local kind = "canopy-gold-a"
			if n[5] ~= "g" then
				kind = if silver % 2 == 0 then "canopy-silver-a" else "canopy-silver-b"
				silver += 1
			end
			local at =
				CFrame.new(tonumber(n[1]) :: number, tonumber(n[3]) :: number, -(tonumber(n[2]) :: number))
			local tilt = CFrame.Angles(0.16 * math.sin(index * 2.4), 0, 0)
			put(kind, base * at * turnY(index * 137.5 % 360) * tilt, Vector3.one * (tonumber(n[4]) :: number))
		end
	end

	-- Trunk, foot, stair.
	put("trunk-" .. key, CFrame.identity)
	put("root-door-" .. key, ring(0, R))
	for index = 0, 3 do
		put("mound-" .. key, turnY(-90 * index))
	end
	local count = P - 1
	local turn, flights = 290 / count, count // 3
	for index = 0, flights - 1 do
		put("stair-" .. key, ring(35 + 3 * index * turn, R, 3 * index))
	end
	put("stair-end-" .. key, ring(35 + 3 * flights * turn, R, 3 * flights))

	-- Deck with railings; the stair opening runs from 200 to 325 degrees.
	local c10, s10 = math.cos(math.rad(10)), math.sin(math.rad(10))
	for index = 0, 17 do
		local angle = 20 * index + 10
		put("platform-" .. key, ring(angle, (inner + outer) / 2, P))
		local open = false
		for _, bridge in s.bridges do
			open = open or math.abs(angle - bridge) < 10
		end
		if not open then
			put("railing-" .. key, ring(angle, (outer - 1) * c10, P))
		end
	end
	for index = 0, 11 do
		put("platform-inner-" .. key, ring(335 + 20 * index, (R + inner) / 2, P))
	end
	local q = inner + 0.6
	for index = 0, 5 do
		put("railing-slim", ring(210 + 20 * index, q * c10, P), Vector3.new(2 * q * s10 / 11.9, 1, 1))
	end
	put("railing-slim", ring(200, (R + q) / 2, P) * turnY(90), Vector3.new((q - R) / 11.9, 1, 1))

	local big = Vector3.one * (if key == "s" then 1 else 1.07)
	for _, angle in { 26, 50, 74, 98 } do
		put("bracket", ring(angle, R - 1, P), big)
	end
	for _, angle in { 215, 240, 265, 290, 315, 340 } do
		put("bracket-low", ring(angle, R - 1, P), big)
	end
	for _, angle in { 120, 200 } do
		put("hanger", ring(angle, R - 2, P), big)
	end
	for index, angle in { 0, 80, 160 } do
		put(if index == 2 then "house-spire" else "house-gable", ring(angle, s.house, P))
	end
	for _, angle in { 30, 120, 220, 280, 340 } do
		put("lantern-post", ring(angle, outer - 2.2, P) * turnY(180))
	end
	for _, side in { -1, 1 } do
		put("lantern-post", ring(side * 32, inner + 7, -0.8) * turnY(-90 * side))
	end
	for index = 0, 8 do
		put(if index % 3 == 0 then "lantern-hanging" else "vine", ring(40 * index + 20, outer - 0.8, P - 1.4))
	end
	for _, angle in { 20, 60, 110, 250, 300 } do
		put("vine", ring(angle, outer - 0.6, P - 1.3))
	end
	canopies("trunk-" .. key, CFrame.identity)

	-- Hidden groups. The root room keeps its lamp (ball 2), table (drum 2.4 high) and shelf (6 x 6 x 1.4).
	local stem = collect(stage, root, id .. "_Stamm", function(part)
		local size = part.Size
		return (size - Vector3.new(2, 2, 2)).Magnitude < 0.01
			or (size - Vector3.new(2.4, 4.5, 4.5)).Magnitude < 0.01
			or (size - Vector3.new(6, 6, 1.4)).Magnitude < 0.01
	end)
	checkOrigin(stem, site.at, true)
	collect(stage, root, id .. "_Treppe")
	collect(stage, root, id .. "_Plattform")
	collect(stage, root, id .. "_Krone")
	collect(stage, root, id .. "_Haeuser", function(part)
		return not part:IsA("WedgePart") and (part.Size - Vector3.new(0.7, 4, 0.7)).Magnitude > 0.01
	end)

	-- Bridges and neighbour trees.
	for number, bridge in s.bridges do
		local folder = collect(stage, root, id .. "_Bruecke_" .. number)
		local head, far = ring(bridge, outer - 1, P), ring(bridge, outer + 59, P)
		put("bridge-half", head)
		put("bridge-half", far * turnY(180))
		put("bridge-portal", head)
		put("bridge-portal", far)
		local slim = ring(bridge, outer + GAP + SLIM_INNER, P)
		-- The old trunk is a standing cylinder of radius 9 that begins 4 studs below the ground.
		local centre, ground = (tree * slim).Position, nil
		for _, part in folder:GetChildren() do
			if
				part:IsA("BasePart")
				and math.abs(part.Size.Y - 18) < 0.01
				and math.abs(part.Size.Z - 18) < 0.01
			then
				local off = part.CFrame.Position - centre
				if (off * Vector3.new(1, 0, 1)).Magnitude < 0.1 then
					ground = part.CFrame.Position.Y - part.Size.X / 2 + 4
				end
			end
		end
		if ground == nil then
			error(folder.Name .. ": the trunk of the neighbour tree was not found", 0)
		end
		put("slimtree", slim)
		put("slimtree-foot", slim * CFrame.new(0, ground - centre.Y - 0.5, 0))
		for index = 0, 11 do
			put("platform-slim", slim * ring(30 * index, 16))
			if index > 0 then
				put("railing-slim", slim * ring(30 * index, 23 * math.cos(math.rad(15))))
			end
			if index % 2 == 1 then
				put("bracket-slim", slim * ring(30 * index, 8))
			end
		end
		put("lantern-post", slim * ring(180, 20))
		canopies("slimtree", slim)
	end
end

-- ---------------------------------------------------------------------------------------------- dwarf fortress
-- Same numbers as fortress() in tools/gen/dwarf_assembly_preview.py: x along the facade, d into the mountain, z up.

local function placeFortress(stage, root, site)
	local F = CFrame.new(site.at) * turnY(site.yaw)
	local function put(name, x, d, z, yaw, sx, sd, sz)
		local scale = Vector3.new(sx or 1, sz or 1, sd or 1)
		stage.put("env-dwarfkit-" .. name, F * CFrame.new(x, z or 0, -d) * turnY(yaw or 0), scale)
	end
	-- Parapet pieces (10.35 long) stretched to fill a straight run.
	local function parapet(xa, da, xb, db)
		local length = math.max(math.abs(xb - xa), math.abs(db - da))
		local count = math.max(1, math.round(length / 10.35))
		for index = 1, count do
			local t = (index - 0.5) / count
			local yaw = if xa == xb then 90 else 0
			put("parapet", xa + (xb - xa) * t, da + (db - da) * t, 0, yaw, length / count / 10.35)
		end
	end

	-- First tier. Left of the postern only a narrow panel: a full bay would close the side door behind it.
	put("gate-portal", 0, 0)
	-- Leaves stand open against the inner wall, where the old ones collide (the previews show them ajar).
	put("door-leaf", -12.2, 11.3, 0, 180)
	put("door-leaf", 12.2, 11.3, 0, 0)
	put("wall-panel", 89, 0, 0, 0, 28 / 22)
	put("wall-panel", -80.5, 0, 0, 0, 11 / 22)
	put("wall-panel", -90, 4.5, 0, -90, 9 / 22, 0.15) -- right jamb of the side passage
	for _, side in { -1, 1 } do
		put("niche", side * 34, 0)
		put("wall-panel", side * 58, 0)
		put("buttress", side * 46.5, 0)
		put("buttress", side * 72, 0)
		put("statue-warrior", side * 34, -14)
		put("turret", side * 60, 2.5, 56)
		put("window-tier", side * 39, 4, 100, 0, 26 / 24, 1, 40 / 44)
		put("battlement-ledge", side * 40, 4, 137)
		put("brazier", side * 20, -46)
		put("terrace-corner", side * 52, -60)
		for _, x in { 36, 60, 84 } do
			put("battlement-ledge", side * x, 0, 53.8)
		end
		for _, x in { 24, 48, 72 } do
			put("window-tier", side * x, 2, 56)
		end
		for _, x in { 36, 76 } do
			put("battlement-ledge", side * x, 2, 96.8)
		end
		for _, d in { -52.5, -37.5, -22.5, -7.5 } do
			put("terrace-wall", side * 52, d, 0, 90 * side, 15 / 26)
		end
		put("terrace-wall", side * 65, 1)
		put("terrace-wall", side * 91, 1)
		put("terrace-wall", side * 111, 1, 0, 0, 15 / 26)
		for index = 0, 3 do
			put("parapet", side * (15.775 + 10.35 * index), -59)
		end
		for _, d in { -128, -95, -62 } do
			put("lamp-post", side * 9.4, d)
		end
	end
	put("face-relief", 0, 2, 56)
	put("crown-gable", 0, 3, 100)

	-- Forecourt; the left side stays open near the wall (way to the side door).
	for index = 0, 3 do
		put("terrace-wall", -39 + 26 * index, -60)
		for row = 0, 2 do
			put("floor-slab", -39 + 26 * index, -10 - 20 * row)
		end
	end
	for index = 0, 4 do
		put("parapet", 51.2, -53.5 + 10.35 * index, 0, 90)
		if index < 3 then
			put("parapet", -51.2, -53.5 + 10.35 * index, 0, 90)
		end
	end
	put("bridge-segment", 0, -104.5)
	put("bridge-segment", 0, -85.5)
	put("bridge-segment", 0, -68, 0, 0, 1, 16 / 19)
	put("bridge-segment", 0, -122, 0, 0, 1, 16 / 19)

	-- Rock around the facade.
	put("rock-postern", -95, 0, -0.4)
	put("rock-flank-a", -150, 4, -7)
	put("rock-flank-a", 196, 20, -10, -14)
	put("rock-flank-a", 270, 34, -14, -18, 1.2, 1, 1.1)
	put("rock-flank-a", -272, 40, -14, 16, 1.2, 1, 0.95)
	put("rock-flank-b", 134, 6, -7)
	put("rock-flank-b", -206, 26, -10, 16, 1.15, 1, 1.1)
	put("rock-shoulder", -108, 4, 52)
	put("rock-shoulder", 110, 6, 48)
	put("rock-shoulder", -84, 14, 98, 0, 1.05, 1, 0.85)
	put("rock-shoulder", 84, 14, 98, 8, 1.05, 1, 0.8)
	put("rock-brow", -8, 16, 138)
	put("rock-brow", -96, 60, 128, 6, 1.1, 1.1)
	put("rock-brow", 92, 62, 124, -8, 1.1, 1.1)
	put("rock-talus", -78, -40, -9, 20)
	put("rock-talus", 82, -38, -16, 200)
	put("rock-talus", 66, -74, -24, 80)
	put("rock-talus", -60, -84, -26, 150)
	put("rock-talus", 34, -120, -26, 40)
	put("rock-talus", -28, -112, -28, 250)

	-- Entrance chasm, not part of the preview: the 10 wide bridge from d 20 to 68 is the bridge segment at half width,
	-- 1.2 times as high so that its piers reach the lava.
	for _, d in { 28, 44, 60 } do
		put("bridge-segment", 0, d, 0, 0, 0.5, 16 / 19, 1.2)
	end
	for _, side in { -1, 1 } do
		put("lamp-post", side * 5, 18.5)
		put("lamp-post", side * 5, 69.5)
		parapet(side * 5.6, 67.4, side * 43.4, 67.4)
	end
	parapet(5.6, 20.6, 43.4, 20.6)
	parapet(-34.6, 20.6, -5.6, 20.6)

	-- Hidden groups.
	local face = collect(stage, root, "Fassade", function(part)
		-- The two blocks left of and above the side passage (x -110 to -90, d 0 to 8).
		local p = F:PointToObjectSpace(part.CFrame.Position)
		return part.Size.Y > 40 and part.Size.Z == 8 and p.X < -94 and p.X > -106
	end)
	checkOrigin(face, F * Vector3.new(0, 45, -4), false) -- the block above the gate
	local court = collect(stage, root, "Vorplatz")
	collect(stage, root, "Waechter_links")
	collect(stage, root, "Waechter_rechts")
	collect(stage, root, "Schluchtbruecke", function(part)
		return F:PointToObjectSpace(part.CFrame.Position).Y < -14 -- floors, lava, ramp, boulders
	end)

	-- One flight per eight of the old one-stud steps (20 x 6 x 2) in front of the bridge.
	local steps = 0
	for _, part in court:GetChildren() do
		if part:IsA("BasePart") and (part.Size - Vector3.new(20, 6, 2)).Magnitude < 0.01 then
			steps += 1
		end
	end
	for index = 0, math.ceil(steps / 8) - 1 do
		put("stairs", 0, -130 - 16 * index, -8 * index)
	end
end

-- ---------------------------------------------------------------------------------------------- backdrop peaks

local VOLCANO = { "vulkan", "volcan", "krater", "crater", "lava" }
local NO_MOUNTAIN =
	{ "wasser", "water", "meer", "ocean", "nebel", "mist", "fog", "wolke", "cloud", "rauch", "smoke" }
local PEAK_ORDER = "abcadbacbdcab"
local PEAK_WIDTH = { a = 1501, b = 1343, c = 1243, d = 1398 }
local PEAK_DEPTH = { a = 1003, b = 861, c = 864, d = 703 }

local function named(part, root, words)
	local inst = part
	while inst ~= nil and inst ~= root do
		local name = string.lower(inst.Name)
		for _, word in words do
			if string.find(name, word, 1, true) then
				return true
			end
		end
		inst = inst.Parent
	end
	return false
end

local function flatDistance(a, b)
	return math.sqrt((a.X - b.X) ^ 2 + (a.Z - b.Z) ^ 2)
end

-- Sorts the backdrop into volcano, mountains and the rest. Returns nil and a reason when the volcano is unclear.
local function readBackdrop(options)
	local root = workspace:FindFirstChild(PEAK_ROOT)
	if root == nil then
		return nil, "workspace." .. PEAK_ROOT .. " is missing"
	end
	local all, seeds, glowing = {}, {}, {}
	for _, part in root:GetDescendants() do
		if part:IsA("BasePart") then
			local entry = { part = part, at = part.CFrame.Position, half = worldHalf(part) }
			table.insert(all, entry)
			if named(part, root, VOLCANO) then
				table.insert(seeds, entry)
			elseif part.Material == Enum.Material.CrackedLava or part.Material == Enum.Material.Neon then
				table.insert(glowing, entry)
			end
		end
		breathe()
	end
	local how, volcano = "name", {}
	if options.volcano then
		how, seeds = "option", {}
		for _, entry in all do
			local spot = Vector3.new(options.volcano.x, 0, options.volcano.z)
			if flatDistance(entry.at, spot) <= options.volcano.r then
				table.insert(seeds, entry)
			end
		end
	elseif options.noVolcano then
		how, seeds = "none", {}
	elseif #seeds == 0 then
		how, seeds = "material", glowing
	end
	if #seeds == 0 and not options.noVolcano then
		return nil,
			"no volcano found in " .. PEAK_ROOT .. ": pass { volcano = { x, z, r } } or { noVolcano = true }"
	end
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, seed in seeds do
		volcano[seed.part] = true
		low, high = low:Min(seed.at - seed.half), high:Max(seed.at + seed.half)
	end
	if #seeds > 0 and math.max(high.X - low.X, high.Z - low.Z) > 5000 then
		return nil,
			"the volcano hints (" .. how .. ") are spread over the map: pass { volcano = { x, z, r } }"
	end
	if how ~= "option" then
		for _, entry in all do -- a cone below its crater, also when it is made of quarters
			for _, seed in seeds do
				if
					math.abs(entry.at.X - seed.at.X) <= entry.half.X * 1.05
					and math.abs(entry.at.Z - seed.at.Z) <= entry.half.Z * 1.05
				then
					volcano[entry.part] = true
				end
			end
			breathe()
		end
	end
	local out = { root = root, how = how, mountains = {}, volcanoParts = 0, hidden = {}, left = {} }
	low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, entry in all do
		local part = entry.part
		if volcano[part] then
			out.volcanoParts += 1
			low, high = low:Min(entry.at - entry.half), high:Max(entry.at + entry.half)
		elseif entry.half.Y >= 30 and not named(part, root, NO_MOUNTAIN) then
			table.insert(out.mountains, entry)
			out.hidden[part.Name] = (out.hidden[part.Name] or 0) + 1
		else
			out.left[part.Name] = (out.left[part.Name] or 0) + 1
		end
	end
	if out.volcanoParts > 0 then
		out.volcanoAt = (low + high) / 2
		out.volcanoHalf = math.max(high.X - low.X, high.Z - low.Z) / 2
	end
	if #out.mountains == 0 then
		return nil, "no mountain parts found in " .. PEAK_ROOT
	end
	return out, nil
end

-- Lowest terrain below the inner side of a peak, or nil.
local function edgeGround(centre, at, along, mapHalf)
	local lowest = nil
	for _, off in { -500, 0, 500 } do
		local spot = at + along * off
		local x = math.clamp(spot.X, centre.X - mapHalf + 40, centre.X + mapHalf - 40)
		local z = math.clamp(spot.Z, centre.Z - mapHalf + 40, centre.Z + mapHalf - 40)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { workspace.Terrain }
		local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), params)
		if hit then
			lowest = math.min(lowest or math.huge, hit.Position.Y)
		end
	end
	return lowest
end

-- Peaks at the old positions, thinned to the spacing: { { kind, frame, scale, at } }.
local function planPeaks(info, options)
	local spacing, mapHalf = options.spacing or 1100, options.mapHalf or 8000
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, entry in info.mountains do
		low, high = low:Min(entry.at), high:Max(entry.at)
	end
	local centre = (low + high) / 2 * Vector3.new(1, 0, 1)
	if math.max(math.abs(centre.X), math.abs(centre.Z)) < 1500 then
		centre = Vector3.zero -- the map is centred on the origin; a one-sided ring only shifts the mean a little
	end
	local nearest = math.huge
	for _, entry in info.mountains do
		local off = entry.at - centre
		entry.angle = math.atan2(off.Z, off.X)
		entry.reach = math.max(math.abs(off.X), math.abs(off.Z))
		nearest = math.min(nearest, entry.reach)
	end
	table.sort(info.mountains, function(a, b)
		if a.angle ~= b.angle then
			return a.angle < b.angle
		elseif a.reach ~= b.reach then
			return a.reach < b.reach
		end
		return a.at.Y < b.at.Y
	end)
	local plan, skipped = {}, 0
	for _, entry in info.mountains do
		local free = true
		if info.volcanoAt and flatDistance(entry.at, info.volcanoAt) < info.volcanoHalf + 500 then
			free = false
			skipped += 1
		end
		for _, other in plan do
			free = free and flatDistance(entry.at, other.old) >= spacing
		end
		if free then
			local n = #plan + 1
			local kind = string.sub(PEAK_ORDER, (n - 1) % #PEAK_ORDER + 1, (n - 1) % #PEAK_ORDER + 1)
			local f = 0.95 + 0.35 * (n * 7919 % 101) / 100
			if entry.reach > nearest + 800 then
				f *= 1.45
			end
			local off = entry.at - centre
			local ax, az = math.abs(off.X), math.abs(off.Z)
			local out = off * Vector3.new(1, 0, 1)
			if ax > az * 1.2 then
				out = Vector3.new(off.X, 0, 0)
			elseif az > ax * 1.2 then
				out = Vector3.new(0, 0, off.Z)
			end
			out = out.Unit
			-- The front of the new peak must not come further in than the old mountain did.
			local depth, oldDepth = PEAK_DEPTH[kind] * f / 2, math.max(entry.half.X, entry.half.Z)
			local at = entry.at * Vector3.new(1, 0, 1) + out * math.max(0, depth - oldDepth)
			local ground = edgeGround(centre, at, Vector3.new(-out.Z, 0, out.X), mapHalf)
			local y = options.baseY or (if ground then ground - 18 else entry.at.Y - entry.half.Y)
			local frame = CFrame.lookAt(Vector3.zero, out) * turnY((n * 37 % 41) - 20)
				+ at
				+ Vector3.new(0, y, 0)
			local wide = if n % 2 == 0 then 1.12 else 1
			table.insert(plan, {
				kind = kind,
				frame = frame,
				scale = Vector3.new(f * wide, f * (0.92 + 0.2 * (n * 53 % 11) / 10), f),
				width = PEAK_WIDTH[kind] * f * wide,
				old = entry.at,
			})
		end
		breathe()
	end
	local gap = 0 -- widest free space between neighbours on the ring, negative = all overlap
	for index, peak in plan do
		local after = plan[index % #plan + 1]
		local space = flatDistance(peak.frame.Position, after.frame.Position) - (peak.width + after.width) / 2
		gap = if index == 1 then space else math.max(gap, space)
	end
	return plan, skipped, gap
end

local function streamingMode(root)
	if root:IsA("Model") then
		return root.ModelStreamingMode
	end
	for _, inst in root:GetDescendants() do
		if inst:IsA("Model") then
			return inst.ModelStreamingMode
		end
	end
	return Enum.ModelStreamingMode.Persistent
end

-- ---------------------------------------------------------------------------------------------- public functions

local GROUPS = { elves = "Elfen", dwarves = "Zwerge", peaks = "Gipfel" }
local SOURCES = { elves = ELF_ROOT, dwarves = DWARF_ROOT, peaks = PEAK_ROOT }

local function peakReport(info, skipped, gap)
	return {
		volcanoFoundBy = info.how,
		volcanoParts = info.volcanoParts,
		volcanoAt = info.volcanoAt
			and { x = info.volcanoAt.X, z = info.volcanoAt.Z, half = info.volcanoHalf },
		hiddenNames = info.hidden,
		leftNames = info.left,
		oldPartsBesideVolcano = skipped,
		widestGap = gap,
	}
end

local function stageRegion(region, options)
	local source = workspace:FindFirstChild(SOURCES[region])
	if source == nil then
		error("workspace." .. SOURCES[region] .. " is missing", 0)
	end
	local container = Instance.new(if region == "peaks" then "Model" else "Folder")
	container.Name = GROUPS[region]
	local stage = newStage(container)
	stage.region = region
	if region == "elves" then
		local skipped = {}
		for _, id in ELF_SITES do
			local site = readSite(source, id)
			if site and source:FindFirstChild(id .. "_Stamm") then
				local folder = Instance.new("Folder")
				folder.Name = "Elfen_" .. id
				folder.Parent = container
				local tree = newStage(folder)
				tree.hide = stage.hide
				placeTree(tree, source, id, site)
				for name, count in tree.modules do
					stage.modules[name] = (stage.modules[name] or 0) + count
				end
				stage.placements += tree.placements
				stage.meshes += tree.meshes
			else
				table.insert(skipped, id)
			end
		end
		if stage.placements == 0 then
			error("no built elf settlement found", 0)
		end
		stage.extra = { skippedSites = skipped }
	elseif region == "dwarves" then
		local site = readSite(source, "Nachtstollen")
		if site == nil then
			error("the attribute Site_Nachtstollen is missing", 0)
		end
		placeFortress(stage, source, site)
	else
		local info, reason = readBackdrop(options)
		if info == nil then
			error(reason, 0)
		end
		local plan, skipped, gap = planPeaks(info, options)
		for _, peak in plan do
			stage.put("env-peak-" .. peak.kind, peak.frame, peak.scale)
		end
		for _, entry in info.mountains do
			table.insert(stage.hide, entry.part)
		end
		container.ModelStreamingMode = streamingMode(source)
		stage.extra = peakReport(info, skipped, gap)
	end
	return stage
end

local function regionList(region, withPeaks)
	if region == nil then
		return if withPeaks then { "elves", "dwarves", "peaks" } else { "elves", "dwarves" }
	end
	return if GROUPS[region] then { region } else nil
end

-- What build("peaks") would do; writes nothing.
function M.preview(region, options)
	if region ~= "peaks" then
		return fail('preview knows only "peaks"')
	end
	local info, reason = readBackdrop(options or {})
	if info == nil then
		return fail(reason)
	end
	local plan, skipped, gap = planPeaks(info, options or {})
	local out: any = peakReport(info, skipped, gap)
	out.ok = true
	out.peaks = #plan
	out.hiddenParts = #info.mountains
	return out
end

function M.build(region, options)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local regions = regionList(region, false)
	if regions == nil then
		return fail('unknown region (use "elves", "dwarves", "peaks" or nothing for the first two)')
	end
	local root = workspace:FindFirstChild(OUT)
	for _, name in regions do
		if root and root:FindFirstChild(GROUPS[name]) then
			return fail(
				OUT .. "." .. GROUPS[name] .. " exists: clear(" .. string.format("%q", name) .. ") first"
			)
		end
	end
	local stages = {}
	for _, name in regions do
		local ok, result = pcall(stageRegion, name, options or {})
		if not ok then
			for _, stage in stages do
				stage.container:Destroy()
			end
			return fail(name .. ": " .. tostring(result))
		end
		table.insert(stages, result)
	end
	if root == nil then
		root = Instance.new("Folder")
		root.Name = OUT
		root.Parent = workspace
	end
	local out = { ok = true, regions = {} }
	for _, stage in stages do
		stage.container.Parent = root
		out.regions[stage.region] = {
			modules = stage.modules,
			placements = stage.placements,
			meshes = stage.meshes,
			hiddenParts = hideParts(stage.hide),
			instances = #stage.container:GetDescendants() + 1,
			details = stage.extra,
		}
	end
	return out
end

function M.clear(region)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local regions = regionList(region, true)
	if regions == nil then
		return fail("unknown region " .. tostring(region))
	end
	local root = workspace:FindFirstChild(OUT)
	local restored = 0
	for _, name in regions do
		restored += restore(workspace:FindFirstChild(SOURCES[name]))
		local group = root and root:FindFirstChild(GROUPS[name])
		if group then
			group:Destroy()
		end
	end
	if root and #root:GetChildren() == 0 then
		root:Destroy()
	end
	return { ok = true, restoredParts = restored }
end

return M
