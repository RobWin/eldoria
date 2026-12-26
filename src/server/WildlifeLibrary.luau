--!strict
--[[
	Eldoria - animal models (ModuleScript, server only). Loads the uploaded assets of WildlifeManifest, assembles one
	rigid rig per species (rigKind "Quad" or "Bird"; MeshParts "<meshPrefix>__<Part>" with their SurfaceAppearance,
	jointed by Motor6Ds named like the manifest's motors, for Quad the CreaturePose.QuadJoints names) and publishes it
	as ServerStorage.EldoriaAssets.Creatures."<Species>_Default".

	  WildlifeLibrary.start()             -- once, right after FigureLibrary.start(); returns at once
	  WildlifeLibrary.isBuilt(species)
	  WildlifeLibrary.spawnModel(species) -- unparented peaceful clone (blocks and catches nothing), nil while not built

	The wolf stays the hostile enemy: its template is found by AssetLibrary.GetCreature("Wolf") and it is
	registered in FigureLibrary.settled("Wolf") until it has loaded or failed. assetId 0 (not uploaded yet, silent) or
	a failed load leaves the species out. Studio behaviour is UNVERIFIED.
]]

local WildlifeLibrary = {}

WildlifeLibrary.SOURCE = "WildlifeLibrary"
WildlifeLibrary.SPECIES = {
	"Deer",
	"RoeDeer",
	"Rabbit",
	"Wolf",
	"Pig",
	"Sheep",
	"Goat",
	"Cow",
	"Horse",
	"Hen",
	"Rooster",
	"Goose",
}
local FIT_TOLERANCE = 0.03 -- allowed rms error of the imported part layout, relative to the largest offset

local built: { [string]: any } = {}
local started = false

-- How the imported parts map onto the manifest: a quarter turn and a uniform scale, from the part centres
-- relative to the root part (the importer decides scale and facing).
local function fit(entry: any, found: { [string]: any }, rootPart: any): (CFrame, number)
	local torso, origin = found[rootPart.name], rootPart.center
	local bestError, bestTurn, bestScale = math.huge, CFrame.new(), 0
	local largest = 0
	for quarter = 0, 3 do
		local turn = CFrame.Angles(0, quarter * math.pi / 2, 0)
		local pairs_ = {}
		local dot, square = 0, 0
		for _, part in entry.parts do
			local want = part.center - origin
			local have =
				turn:PointToWorldSpace(torso.CFrame:PointToObjectSpace(found[part.name].CFrame.Position))
			table.insert(pairs_, { want = want, have = have })
			dot += want:Dot(have)
			square += have:Dot(have)
			largest = math.max(largest, want.Magnitude)
		end
		local scale = if square > 0 then dot / square else 0
		local sum = 0
		for _, pair in pairs_ do
			sum += (pair.want - pair.have * scale).Magnitude ^ 2
		end
		local rms = math.sqrt(sum / #pairs_)
		if scale > 0 and rms < bestError then
			bestError, bestTurn, bestScale = rms, turn, scale
		end
	end
	assert(bestError <= FIT_TOLERANCE * largest, "the imported parts do not keep their layout (stale asset?)")
	return bestTurn, bestScale
end

-- The part that hangs on the HumanoidRootPart: Torso of a Quad, Body of a Bird.
local function rootPartOf(entry: any): any
	for _, part in entry.parts do
		if part.parent == "HumanoidRootPart" then
			return part
		end
	end
	error("no part is joined to the HumanoidRootPart")
end

-- `hostile`: the parts must be hit by arrows and blades. Ambient animals block nothing.
local function assemble(species: string, entry: any, meshes: { [string]: any }): any
	local hostile = species == "Wolf"
	local found: { [string]: any } = {}
	for _, part in entry.parts do
		local name = `{entry.meshPrefix}__{part.name}`
		assert(meshes[name], `{name}: mesh not found (or twice) in the asset`)
		found[part.name] = meshes[name]
	end
	local rootPart = rootPartOf(entry)
	local turn, scale = fit(entry, found, rootPart)
	local torsoFrame = found[rootPart.name].CFrame.Rotation

	local model = Instance.new("Model")
	model.Name = species .. "_Default"
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = entry.rootSize
	root.CFrame = CFrame.new(0, entry.hipHeight, 0) -- manifest hipHeight: height of the root part's centre
	root.Transparency = 1
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = hostile
	root.Anchored = false
	root.Parent = model
	local parts: { [string]: any } = { HumanoidRootPart = root }
	for _, part in entry.parts do
		local source = found[part.name]
		local mesh = source:Clone()
		for _, child in mesh:GetChildren() do
			if not child:IsA("SurfaceAppearance") then -- the imported fur maps
				child:Destroy()
			end
		end
		-- not the bare part name: the animators look the motors up by name ("Tail1")
		mesh.Name = "Mesh_" .. part.name
		mesh.Size = source.Size * scale
		mesh.CFrame = CFrame.new(part.center) * turn * torsoFrame:Inverse() * source.CFrame.Rotation
		mesh.Color = Color3.new(1, 1, 1) -- vertex colours are multiplied by it
		mesh.Material = Enum.Material.SmoothPlastic
		mesh.Transparency = 0
		mesh.Anchored = false
		mesh.Massless = true
		mesh.CanCollide = hostile and part == rootPart
		mesh.CanTouch = false
		mesh.CanQuery = hostile
		mesh.Parent = model
		parts[part.name] = mesh
	end
	for _, part in entry.parts do
		local parent, child = parts[part.parent], parts[part.name]
		assert(parent, `{part.name}: unknown parent {part.parent}`)
		local pivot = CFrame.new(part.pivot)
		local motor = Instance.new("Motor6D")
		motor.Name = part.motor
		motor.Part0 = parent
		motor.Part1 = child
		motor.C0 = parent.CFrame:ToObjectSpace(pivot)
		motor.C1 = child.CFrame:ToObjectSpace(pivot)
		motor.Parent = child
	end
	model.PrimaryPart = root

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.AutomaticScalingEnabled = false
	humanoid.HipHeight = entry.hipHeight - entry.rootSize.Y / 2
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	local animator = Instance.new("Animator")
	animator.Parent = humanoid
	humanoid.Parent = model

	model:SetAttribute("RigStyle", "Parts")
	model:SetAttribute("RigKind", entry.rigKind)
	model:SetAttribute("ReviewStatus", "Approved")
	return model
end

local function meshesOf(asset: any): { [string]: any }
	local meshes: { [string]: any } = {}
	local twice: { [string]: boolean } = {}
	for _, item in asset:GetDescendants() do
		if item:IsA("MeshPart") then
			twice[item.Name] = meshes[item.Name] ~= nil or twice[item.Name]
			meshes[item.Name] = item
		end
	end
	for name, double in twice do
		if double then
			meshes[name] = nil
		end
	end
	return meshes
end

local function publish(species: string, entry: any, asset: any, creatures: any)
	-- The wolf counts as a figure enemy (EldoriaServer: no factory weapon, corpse toppled by the server).
	local source = if species == "Wolf" then "FigureLibrary" else WildlifeLibrary.SOURCE
	local existing = creatures:FindFirstChild(species .. "_Default")
	if existing and existing:GetAttribute("Source") ~= source then
		return -- a hand-authored template stays
	end
	local model = assemble(species, entry, meshesOf(asset))
	model:SetAttribute("Source", source)
	if existing then
		existing:Destroy()
	end
	model.Parent = creatures
	built[species] = model
end

local function defaultDeps(): any
	local eldoria = game:GetService("ReplicatedStorage"):FindFirstChild("Eldoria")
	local manifest = eldoria and eldoria:FindFirstChild("WildlifeManifest")
	return {
		manifest = if manifest then require(manifest) else nil,
		figures = require((script :: any).Parent.FigureLibrary),
		loadAsset = function(assetId: number): any
			return game:GetService("InsertService"):LoadAsset(assetId)
		end,
		assets = game:GetService("ServerStorage"):FindFirstChild("EldoriaAssets"),
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
end

function WildlifeLibrary.isBuilt(species: any): boolean
	return built[species] ~= nil
end

function WildlifeLibrary.spawnModel(species: any): any
	local template = built[species]
	if not template then
		return nil
	end
	local model = template:Clone()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then -- the wolf template can be hit, a tame wolf cannot
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
		end
	end
	return model
end

-- `overrides` replaces the engine calls in tests: { manifest, figures, loadAsset, assets, spawn, wait, warn }.
function WildlifeLibrary.start(overrides: any?)
	if started then
		return
	end
	started = true
	local deps: any = overrides or defaultDeps()
	local figures = deps.figures
	figures.reserve("Wolf")
	local creatures = deps.assets and deps.assets:FindFirstChild("Creatures")
	if deps.assets and not creatures then
		creatures = Instance.new("Folder")
		creatures.Name = "Creatures"
		creatures.Parent = deps.assets
	end
	if not creatures or not deps.manifest then
		deps.warn("[Eldoria] no wildlife: WildlifeManifest or ServerStorage.EldoriaAssets is missing")
		figures.release("Wolf")
		return
	end
	for _, species in WildlifeLibrary.SPECIES do
		local entry = deps.manifest[species]
		if not entry or type(entry.assetId) ~= "number" or entry.assetId <= 0 then
			if not entry or entry.assetId ~= 0 then
				deps.warn(`[Eldoria] wildlife {species}: no valid manifest entry`)
			end
			if species == "Wolf" then
				figures.release("Wolf")
			end
			continue
		end
		deps.spawn(function()
			local ok, err = pcall(function()
				local asset = figures.loadAsset(entry.assetId, deps)
				if not asset then
					deps.warn(`[Eldoria] wildlife {species}: asset not loaded`)
					return
				end
				local complete, problem = pcall(publish, species, entry, asset, creatures)
				asset:Destroy()
				if not complete then
					error(problem, 0)
				end
			end)
			if not ok then
				deps.warn(`[Eldoria] wildlife {species} not built: {err}`)
			end
			if species == "Wolf" then
				figures.release("Wolf")
			end
		end)
	end
end

return WildlifeLibrary
