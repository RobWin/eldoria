-- Run: lune run tests/studio-tools/kitplace.test.luau
-- Dry run of tools/studio/vr_kitplace.luau against the geometry that vr_strongholds.luau really builds, with a flat
-- terrain stub and kit bundles made from the manifest. No Studio: meshes, textures and streaming are not covered.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("kitplace")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local GROUND = -6

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	return { Position = Vector3.new(from.X, GROUND, from.Z), Material = Enum.Material.Grass }
end)
roblox.implementMethod("RunService", "IsRunning", function()
	return false
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local function load(path: string, patch: ((string) -> string)?): any
	local source = fs.readFile(path)
	return luau.load(if patch then patch(source) else source, {
		debugName = path,
		environment = {
			game = place,
			workspace = workspace,
			Instance = Instance,
			CFrame = CFrame,
			Vector3 = Vector3,
			Color3 = roblox.Color3,
			Enum = Enum,
			RaycastParams = {
				new = function()
					return {}
				end,
			},
			task = { wait = function() end },
		},
		injectGlobals = true,
	})()
end

local manifest = load("tools/studio/vr_kit_manifest.luau")
local strongholds = load("tools/studio/vr_strongholds.luau", function(source)
	source = string.gsub(source, 'game:GetService%("CollectionService"%):AddTag%(part, tag%)', "")
	source = string.gsub(
		source,
		"return M%s*$",
		"M.sink, M.construct, M.encode = newSink, construct, encodeSite\nreturn M"
	)
	return source
end)
local kit = load("tools/studio/vr_kitplace.luau")

-- The real strongholds: one main settlement, one small one and the fortress, all with odd yaws.
local elves = Instance.new("Folder")
elves.Name = "VierReiche_Baumhaeuser"
elves.Parent = workspace
local dwarves = Instance.new("Folder")
dwarves.Name = "VierReiche_Festung"
dwarves.Parent = workspace
local sites = {
	{
		root = elves,
		id = "Goldlaubkron",
		centre = { main = true },
		site = { x = -5920, y = 3, z = -1960, yaw = 135 },
	},
	{ root = elves, id = "Silberrast", centre = {}, site = { x = -4360, y = 1, z = 740, yaw = 100 } },
	{ root = dwarves, id = "Nachtstollen", site = { x = 1300, y = 8, z = -4400, yaw = 315 } },
}
for _, entry in sites do
	entry.root:SetAttribute("Site_" .. entry.id, strongholds.encode(entry.site))
	strongholds.construct(strongholds.sink(entry.root, false), entry)
end

local function bundles(yaw: number, scale: number)
	for _, bundle in manifest.bundles do
		if bundle.kit ~= "test" then
			local name = ({ elf = "KitElf1", dwarf = "KitDwarf1", peak = "KitPeak1" })[bundle.kit]
			local old = storage:FindFirstChild(name)
			if old then
				old.Parent = nil
			end
			local model = Instance.new("Model")
			model.Name = name
			local spin = CFrame.new(310, 22, -95) * CFrame.Angles(0, math.rad(yaw), 0)
			for _, list in { bundle.markers, bundle.meshes } do
				for _, mesh in list do
					local node = Instance.new("Model")
					node.Name = mesh.name .. "_Node"
					node.Parent = model
					local part = Instance.new("MeshPart")
					part.Name = mesh.name
					part.Size = Vector3.new(table.unpack(mesh.size)) * scale
					part.CFrame = spin * CFrame.new(Vector3.new(table.unpack(mesh.center)) * scale)
					part.Parent = node
				end
			end
			model.Parent = storage
		end
	end
end

check("prepare needs the bundles", kit.prepare(manifest).ok == false)
bundles(156.8, 1.1)
check("prepare refuses another scale", kit.prepare(manifest).ok == false)
bundles(156.8, 1)
local prepared = kit.prepare(manifest)
check("prepare", prepared.ok, prepared.error)
for _, bundle in prepared.bundles do
	check("residual " .. bundle.name, bundle.residual < 0.05, bundle.residual)
end

local before = {}
for _, root in { elves, dwarves } do
	for _, part in root:GetDescendants() do
		if part:IsA("BasePart") then
			before[part] = part.Transparency
		end
	end
end

local result = kit.build()
check("build", result.ok, result.error)
check("second build is refused", kit.build("elves").ok == false)

-- Hidden parts only in allow-listed groups, and they keep their collision flag.
local allowed = { "_Stamm$", "_Treppe$", "_Plattform$", "_Krone$", "_Bruecke_%d$", "_Haeuser$" }
local dwarfAllowed =
	{ Fassade = true, Vorplatz = true, Waechter_links = true, Waechter_rechts = true, Schluchtbruecke = true }
local bad, hidden = nil, 0
for part, old in before do
	if part.Transparency ~= old then
		hidden += 1
		local group = part.Parent.Name
		local fine = dwarfAllowed[group] == true
		for _, pattern in allowed do
			fine = fine or string.find(group, pattern) ~= nil
		end
		if group:find("_Haeuser$") and part.ClassName ~= "WedgePart" and part.Size.Y ~= 4 then
			fine = false
		end
		if not fine or part.Transparency ~= 1 then
			bad = group
		end
	end
end
check("only allow-listed parts are hidden", bad == nil and hidden > 500, bad or hidden)

-- Every hidden walkable part has a new mesh box near it; centre against world boxes.
local out = workspace:FindFirstChild("VierReiche_KitVisuals")
local boxes = {}
for _, part in out:GetDescendants() do
	if part:IsA("BasePart") then
		table.insert(boxes, { inverse = part.CFrame:Inverse(), half = part.Size / 2, name = part.Name })
		if part.CanCollide or part.CanQuery or part.CanTouch or not part.Anchored then
			bad = part.Name
		end
	end
end
check("visuals are anchored and without collision", bad == nil, bad)
local function covered(at: any, pad: number, word: string): boolean
	for _, box in boxes do
		if string.find(box.name, word) then
			local p = box.inverse * at
			if
				math.abs(p.X) <= box.half.X + pad
				and math.abs(p.Y) <= box.half.Y + pad
				and math.abs(p.Z) <= box.half.Z + pad
			then
				return true
			end
		end
	end
	return false
end
local function allCovered(root: any, group: string, word: string, pad: number, filter: (any) -> boolean)
	local seen, miss = 0, nil
	for _, part in root:FindFirstChild(group):GetChildren() do
		if part:IsA("BasePart") and filter(part) then
			seen += 1
			if not covered(part.CFrame.Position, pad, word) then
				miss = tostring(part.CFrame.Position)
			end
		end
	end
	check(group .. " covered by " .. word, seen > 0 and miss == nil, miss or seen)
end
for _, id in { "Goldlaubkron", "Silberrast" } do
	allCovered(elves, id .. "_Treppe", "elfkit_stair", 0.6, function(part)
		return part.Size.Y > 1.1 and part.Size.Y < 1.3
	end)
	allCovered(elves, id .. "_Plattform", "elfkit_platform", 0.6, function(part)
		return math.abs(part.Size.Y - 1.5) < 0.01
	end)
	allCovered(elves, id .. "_Haeuser", "elfkit_house", 0.6, function(part)
		return part.Size.Y > 13
	end)
	allCovered(elves, id .. "_Bruecke_1", "elfkit_", 0.6, function(part)
		return part.Size.X == 9
	end)
end
allCovered(dwarves, "Vorplatz", "dwarfkit_", 0.6, function(part)
	return part.Size.X == 20 and part.Size.Y == 6
end)
allCovered(dwarves, "Vorplatz", "dwarfkit_lamp_post", 1, function(part)
	return part.Material == Enum.Material.Neon and part.Size.Y < 1.9 and part.Size.X < 2
end)
allCovered(dwarves, "Waechter_links", "dwarfkit_statue", 1, function(part)
	return part.Size.Y > 5
end)

-- The side passage stays free: no facade bay may stand in it.
local F = CFrame.new(1300, 8, -4400) * CFrame.Angles(0, math.rad(315), 0)
check("side door is not walled up", not covered(F * Vector3.new(-95, 6, -1), 0, "wall_panel"))
check("gate is not closed by the leaves", not covered(F * Vector3.new(0, 6, -11), 4, "door_leaf"))

-- Peaks: a ring of wedges and a volcano.
local ring = Instance.new("Model")
ring.Name = "VierReiche_Kulisse"
ring.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
ring.Parent = workspace
local function mountain(x: number, z: number, name: string)
	local part = Instance.new("WedgePart")
	part.Name = name
	part.Size = Vector3.new(900, 500, 900)
	part.CFrame = CFrame.new(x, 200, z)
	part.Parent = ring
end
for step = -8400, 8400, 700 do
	mountain(step, 8900, "Part")
	mountain(step, -8900, "Part")
	mountain(8900, step, "Part")
	mountain(-8900, step, "Part")
end
check("peaks are refused without a volcano", kit.build("peaks").ok == false)
mountain(6000, 9500, "Vulkan")
local preview = kit.preview("peaks")
check("peak preview", preview.ok and preview.volcanoFoundBy == "name", preview.error)
local peaks = kit.build("peaks")
check("peak build", peaks.ok, peaks.error)
if peaks.ok then
	local row = peaks.regions.peaks
	check("peak count", row.placements > 25 and row.placements < 100, row.placements)
	check("peaks leave no gap away from the volcano", row.details.widestGap < 2500, row.details.widestGap)
	local group = workspace:FindFirstChild("VierReiche_KitVisuals"):FindFirstChild("Gipfel")
	check("streaming mode is copied", group.ModelStreamingMode == Enum.ModelStreamingMode.Persistent)
	local inside, big = 0, 0
	for _, part in group:GetChildren() do
		local at = part.CFrame.Position
		if math.max(math.abs(at.X), math.abs(at.Z)) < 8000 then
			inside += 1
		end
		big = math.max(big, part.Size.X, part.Size.Y, part.Size.Z)
	end
	check("no peak centre inside the map", inside == 0, inside)
	check("mesh size limit", big <= 2048, big)
	check("volcano stays visible", ring:FindFirstChild("Vulkan").Transparency == 0)
end

local cleared = kit.clear()
check("clear", cleared.ok and workspace:FindFirstChild("VierReiche_KitVisuals") == nil, cleared.error)
local wrong = 0
for part, old in before do
	if part.Transparency ~= old or part:GetAttribute("KitPrevTransparency") ~= nil then
		wrong += 1
	end
end
check("clear restores every transparency", wrong == 0, wrong)

for region, row in result.regions do
	print(
		string.format(
			"%s: %d placements, %d meshes, %d hidden parts, %d instances",
			region,
			row.placements,
			row.meshes,
			row.hiddenParts,
			row.instances
		)
	)
end
finish()
