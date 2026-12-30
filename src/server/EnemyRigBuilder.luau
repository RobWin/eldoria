--!strict
--[[
	Eldoria - jointed enemy models (ModuleScript, server only). Loads the static Models of EnemyRigData (vertex-coloured
	MeshParts named slot__option__R15Part__kind), builds one rigid R15 rig per preset with the standard joint names (Waist,
	LeftShoulder, ...) and publishes it as ServerStorage.EldoriaAssets.Creatures."<Template>_<presetId>", where
	AssetLibrary.GetCreature finds it.

	  EnemyRigBuilder.start()                 -- once, right after FigureLibrary.start(); returns at once
	  EnemyRigBuilder.variantFor(template, u) -- built preset id of one spawn, u in [0, 1); nil: none is built
	  EnemyRigBuilder.lookOf(template)        -- the type whose model a spawn shows: itself, or its stand-in
	  EnemyRigBuilder.settled(template)       -- false while a preset of that enemy type is still loading
	  EnemyRigBuilder.awaitSettled()          -- yields until all are settled, bounded
	  EnemyRigBuilder.isBuilt(presetId)

	The loading state is separate from FigureLibrary's: players in orc figures wait for that one. A preset that does not
	load or has another layout than expected is reported and left out. Studio behaviour is UNVERIFIED.
]]

local EnemyRigData = require((script :: any).Parent.EnemyRigData) :: any

local EnemyRigBuilder = {}

EnemyRigBuilder.SOURCE = "EnemyRig" -- attribute "Source" of a published template
EnemyRigBuilder.SETTLE_TIMEOUT = 50 -- seconds; longer than both attempts of FigureLibrary.loadAsset
-- Enemy types without a CreatureFactory model -> the type whose model they show while none of their presets is built.
-- They keep their own stats, loot and EnemyType. Without it a camp could not spawn them and its loot would lose its guard.
EnemyRigBuilder.STAND_IN = {
	Zombie = "Skeleton",
	SkeletonArcher = "Skeleton",
	ShadowCultist = "Skeleton",
	Necromancer = "Skeleton",
	OrcShaman = "OrcRaider",
	AxeKnight = "Bandit",
} :: { [string]: string }
local POLL = 0.1
local ROOT_SIZE = Vector3.new(2, 2, 1)
-- How far a body mesh may lie from the centre of its part, relative to the hip height. The uploaded files reach 0.3.
local LAYOUT_TOLERANCE = 0.35
local SOLID: { [string]: boolean } = { Head = true, UpperTorso = true, LowerTorso = true }

-- Motor6D name, parent part, child part: the R15 standard. The joint sits at the pivot of the child.
EnemyRigBuilder.JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso" },
	{ "Waist", "LowerTorso", "UpperTorso" },
	{ "Neck", "UpperTorso", "Head" },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm" },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm" },
	{ "LeftWrist", "LeftLowerArm", "LeftHand" },
	{ "RightShoulder", "UpperTorso", "RightUpperArm" },
	{ "RightElbow", "RightUpperArm", "RightLowerArm" },
	{ "RightWrist", "RightLowerArm", "RightHand" },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg" },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg" },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot" },
	{ "RightHip", "LowerTorso", "RightUpperLeg" },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg" },
	{ "RightAnkle", "RightLowerLeg", "RightFoot" },
}

local built: { [string]: any } = {} -- [presetId] = published template
local pending: { [string]: number } = {} -- [template] = presets that have neither loaded nor failed
local started = false

local function vec(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function reserve(template: string)
	pending[template] = (pending[template] or 0) + 1
end

local function release(template: string)
	local left = (pending[template] or 0) - 1
	pending[template] = if left > 0 then left else nil
end

local function newPart(name: string, size: Vector3, position: Vector3, solid: boolean): any
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = CFrame.new(position)
	part.Transparency = 1
	part.CanCollide = solid
	part.Anchored = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- Lowest world point of a part, whatever quarter turn the importer left on it.
local function lowest(part: any): number
	local size, frame = part.Size, part.CFrame
	local half = math.abs(frame.RightVector.Y) * size.X
		+ math.abs(frame.UpVector.Y) * size.Y
		+ math.abs(frame.LookVector.Y) * size.Z
	return frame.Position.Y - half / 2
end

-- The meshes of a loaded asset as { source, part, glow, frame }, frame in rig space (feet at 0, over the LowerTorso body
-- mesh). Raises when the asset is not the expected one.
local function layoutOf(rig: any, preset: any, asset: any): { any }
	local layers: { any } = {}
	local names: { [string]: boolean } = {}
	local bodies: { [string]: any } = {}
	local floor = math.huge
	for _, item in asset:GetDescendants() do
		if not item:IsA("MeshPart") then
			continue
		end
		local slot, option, part = string.match(item.Name, "^(.-)__(.-)__(%a+)__%a+$")
		assert(part and rig.parts[part], `{item.Name}: no name of an R15 mesh`)
		assert(not names[item.Name], `{item.Name}: twice in the asset`)
		names[item.Name] = true
		if slot == "body" then
			assert(not bodies[part], `{part}: two body meshes`)
			bodies[part] = item
		end
		floor = math.min(floor, lowest(item))
		table.insert(layers, {
			source = item,
			part = part,
			glow = string.match(option :: string, "_glow$") ~= nil,
		})
	end
	assert(#layers == preset.meshCount, `{#layers} meshes instead of {preset.meshCount}`)
	local torso = bodies.LowerTorso
	assert(torso, "LowerTorso: no body mesh")
	local origin = CFrame.new(torso.CFrame.Position.X, floor, torso.CFrame.Position.Z):Inverse()
	for part, spec in rig.parts do
		local body = bodies[part]
		if part == "Head" and not body then
			continue -- the head is its face mesh
		end
		assert(body, `{part}: no body mesh`)
		local off = ((origin * body.CFrame).Position - vec(spec.centre)).Magnitude
		assert(off <= LAYOUT_TOLERANCE * rig.hipHeight, `{part}: {off} studs off its place`)
	end
	for _, layer in layers do
		layer.frame = origin * layer.source.CFrame
	end
	return layers
end

local function addMesh(layer: any, body: any)
	local mesh = layer.source:Clone()
	mesh:ClearAllChildren()
	mesh.Name = "Skin_" .. layer.source.Name -- must not be a limb name, the Animator finds limbs by name
	mesh.CFrame = layer.frame
	mesh.Color = Color3.new(1, 1, 1) -- vertex colours are multiplied by it
	mesh.Material = if layer.glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
	mesh.Transparency = 0
	mesh.Anchored = false
	mesh.Massless = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
	mesh.Parent = body.Parent
	local weld = Instance.new("Weld")
	weld.Name = "SkinWeld"
	weld.Part0 = body
	weld.Part1 = mesh
	weld.C0 = body.CFrame:Inverse() * layer.frame
	weld.Parent = mesh
end

-- The rig of one loaded asset, unparented. Raises when the asset is not the expected one.
function EnemyRigBuilder.build(rig: any, preset: any, asset: any): any
	local layers = layoutOf(rig, preset, asset)
	local model = Instance.new("Model")
	model.Name = `{rig.template}_{preset.id}`
	local root =
		newPart("HumanoidRootPart", ROOT_SIZE, Vector3.new(0, rig.hipHeight + ROOT_SIZE.Y / 2, 0), false)
	root.Parent = model
	model.PrimaryPart = root
	local parts: { [string]: any } = { HumanoidRootPart = root }
	for name, spec in rig.parts do
		local part = newPart(name, vec(spec.size), vec(spec.centre), SOLID[name] == true)
		if spec.grip then
			local grip = Instance.new("Attachment")
			grip.Name = string.gsub(name, "Hand$", "GripAttachment")
			-- Points down the hand, as on the default R15 body (assets/specs/r15-reference-rig.json).
			grip.CFrame = CFrame.new(vec(spec.grip)) * CFrame.Angles(-math.pi / 2, 0, 0)
			grip.Parent = part
		end
		part.Parent = model
		parts[name] = part
	end
	for _, joint in EnemyRigBuilder.JOINTS do
		local parent, child = parts[joint[2]], parts[joint[3]]
		local pivot = CFrame.new(vec(rig.parts[joint[3]].pivot))
		local motor = Instance.new("Motor6D")
		motor.Name = joint[1]
		motor.Part0 = parent
		motor.Part1 = child
		motor.C0 = parent.CFrame:Inverse() * pivot
		motor.C1 = child.CFrame:Inverse() * pivot
		motor.Parent = child
	end
	for _, layer in layers do
		addMesh(layer, parts[layer.part])
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.AutomaticScalingEnabled = false -- otherwise the engine rescales the parts and overwrites HipHeight
	humanoid.HipHeight = rig.hipHeight
	humanoid.DisplayName = rig.label
	humanoid.BreakJointsOnDeath = false -- the corpse topples as one piece
	Instance.new("Animator").Parent = humanoid
	humanoid.Parent = model

	model:SetAttribute("RigStyle", "Clips")
	model:SetAttribute("RigKind", "Biped")
	model:SetAttribute("ReviewStatus", "Approved")
	model:SetAttribute("Source", EnemyRigBuilder.SOURCE)
	return model
end

local function publish(rig: any, preset: any, asset: any, creatures: any)
	local existing = creatures:FindFirstChild(`{rig.template}_{preset.id}`)
	if existing and existing:GetAttribute("Source") ~= EnemyRigBuilder.SOURCE then
		return -- a hand-authored template stays
	end
	local model = EnemyRigBuilder.build(rig, preset, asset)
	if existing then
		existing:Destroy()
	end
	model.Parent = creatures -- complete before it is visible
	built[preset.id] = model
end

function EnemyRigBuilder.isBuilt(id: any): boolean
	return built[id] ~= nil
end

function EnemyRigBuilder.variantFor(template: any, u: number): string?
	local pool: { string } = {}
	for _, rig in EnemyRigData do
		if rig.template == template then
			for _, preset in rig.presets do
				if built[preset.id] then
					table.insert(pool, preset.id)
				end
			end
		end
	end
	return pool[math.min(#pool, math.floor(u * #pool) + 1)]
end

-- The type whose model a spawn of `template` shows.
function EnemyRigBuilder.lookOf(template: any): any
	local standIn = EnemyRigBuilder.STAND_IN[template]
	return if standIn and EnemyRigBuilder.variantFor(template, 0) == nil then standIn else template
end

-- True when nothing more will be loaded for this enemy type, whether it worked or not. Also for other types.
function EnemyRigBuilder.settled(template: any): boolean
	return pending[template] == nil
end

-- Waits until every type is settled, at most SETTLE_TIMEOUT. false after the timeout. Yields.
function EnemyRigBuilder.awaitSettled(wait: ((number) -> ())?): boolean
	local pause: (number) -> () = wait or task.wait
	local waited = 0
	while next(pending) ~= nil and waited < EnemyRigBuilder.SETTLE_TIMEOUT do
		pause(POLL)
		waited += POLL
	end
	return next(pending) == nil
end

local function defaultDeps(): any
	return {
		load = require((script :: any).Parent.FigureLibrary).loadAsset, -- bounded wait, one retry
		loadAsset = function(assetId: number): any
			return game:GetService("InsertService"):LoadAsset(assetId)
		end,
		assets = game:GetService("ServerStorage"):FindFirstChild("EldoriaAssets"),
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
end

-- `overrides` replaces the engine calls in tests: { load, loadAsset, assets, spawn, wait, warn }.
function EnemyRigBuilder.start(overrides: any?)
	if started then
		return
	end
	started = true
	local deps: any = overrides or defaultDeps()
	if not deps.assets then
		deps.warn("[Eldoria] ServerStorage.EldoriaAssets is missing; no enemy rigs")
		return
	end
	local creatures = deps.assets:FindFirstChild("Creatures")
	if not creatures then
		creatures = Instance.new("Folder")
		creatures.Name = "Creatures"
		creatures.Parent = deps.assets
	end
	for _, rig in EnemyRigData do
		for _ in rig.presets do
			reserve(rig.template)
		end
	end
	for _, rig in EnemyRigData do
		for _, preset in rig.presets do
			deps.spawn(function()
				local ok, err = pcall(function()
					local asset = deps.load(preset.assetId, deps)
					if not asset then
						return -- load has warned
					end
					local complete, problem = pcall(publish, rig, preset, asset, creatures)
					asset:Destroy()
					assert(complete, problem)
				end)
				if not ok then
					deps.warn(`[Eldoria] enemy rig {preset.id} not built: {err}`)
				end
				release(rig.template) -- also after a timeout: the spawner must not wait forever
			end)
		end
	end
end

return EnemyRigBuilder
