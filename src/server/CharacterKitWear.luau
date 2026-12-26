--!strict
--[[
	Puts a CharacterKit plan on an R15 character and takes it off again (docs/CHARACTER-VARIANTS.md "Runtime kit").
	EldoriaRaceSystem wears the figure plans of FigureLibrary.wearPlan and kitPlan on player characters; CharacterKit plans (dressNpc)
	are still not wired. Server only, display only. Studio UNVERIFIED (ApplyMesh, joints, welds, HipHeight).

	wear(model, plan, libraryFolder, deps?)      -> ok, reason, warnings (list, when ok)
	restore(model, deps?)                        -> ok, reason
	release(model)                               forgets the model as it is (no restore possible afterwards)
	dressNpc(model, race, filter, seed, deps?)   -> ok, reason, warnings   filter: CharacterKit.enemy; never the hero

	libraryFolder: ServerStorage.EldoriaAssets.KitMeshes.<Race>, MeshParts named by plan key, attribute
	ReviewStatus = "Approved". Its child Looks holds one StringValue per look id, the value is the TextureID
	("rbxassetid://<number>"). A layer with a look shows that texture alone: a SurfaceAppearance of the library part is
	removed from the layer. A missing or malformed look gives an untextured layer and a warning. Every part and mesh is resolved before the first change; a failure during the change puts
	back the state before the call. When that fails too, the snapshot stays, so restore can be tried again. Reapplying keeps
	the snapshot of the original body, so restore always returns to it.
	A clone of a dressed model has kit layers but no snapshot: its look counts as the original, but the first successful
	wear() destroys those layers for good and restore does not bring them back.
	The Humanoid's automatic scaling is off while a kit is worn; body scale values are not touched. Joints: attachments
	are moved directly, a Motor6D that uses them gets the same C0/C1, the rig is never rebuilt. An AnimationConstraint
	joint follows its attachments. A kit plan keeps the avatar's attachment and joint rotations. A figure plan
	(plan.hideBody) takes the full CFrames of the library's body parts (libraryFolder.<Part>.<Attachment>), so held
	weapons sit as on the figure; the root joint (HumanoidRootPart RootRigAttachment and Root C0) takes the library's
	rotation at the avatar's position. A missing library attachment refuses the wear before any change.
	Accessories, Shirt and Pants are the caller's business, and tools must be equipped after dressing (grip welds).
	Optional plan fields: plan.hideBody = true makes the body parts invisible instead of replacing them (parts[name].key
	is not needed, no ApplyMesh, look or SurfaceAppearance change); layer.frame (CFrame) replaces CFrame.new(offset);
	layer.color (Color3) is the MeshPart.Color of that layer, else the library part's colour stays.
	buildLayer(host, source, layer, textures) -> part, lookTexture(libraryFolder, look) -> string?: the helpers of wear(),
	for a caller that welds a few layers itself (EquipmentVisuals, worn helmets). The part has no Parent.
	deps replaces engine calls in tests: applyMesh, onDestroying, kit, libraryFor.
]]

local CharacterKitWear = {}

local FOLDER_NAME = "CharacterKitLayers"
local TAG = "EldoriaKitLayers"

export type Deps = {
	applyMesh: ((target: any, source: any) -> ())?,
	onDestroying: ((model: any, callback: () -> ()) -> any)?,
	kit: any?,
	libraryFor: ((folderName: string) -> any)?,
}

-- [model] = { state = snapshot of the original body, connection? }. Strong keys, cleared by Destroying or release():
-- the connection's callback holds the model, so weak keys would never be collected.
local worn: { [any]: any } = {}

local function applyMesh(deps: Deps?, target: any, source: any)
	if deps and deps.applyMesh then
		deps.applyMesh(target, source)
	else
		target:ApplyMesh(source)
	end
end

local function onDestroying(deps: Deps?, model: any, callback: () -> ()): any
	if deps and deps.onDestroying then
		return deps.onDestroying(model, callback)
	end
	return model.Destroying:Connect(callback)
end

-- The TextureID of a look, nil when the library has none that can be used.
local function lookTexture(libraryFolder: any, look: string): string?
	local looks = libraryFolder:FindFirstChild("Looks")
	local value = looks and looks:FindFirstChild(look)
	if value and value:IsA("StringValue") and string.match(value.Value, "^rbxassetid://[1-9]%d*$") then
		return value.Value
	end
	return nil
end

local function toVector(v: { number }): Vector3
	return Vector3.new(v[1], v[2], v[3])
end

local function layerFolders(model: any): { any }
	local found = {}
	for _, child in model:GetChildren() do
		if child.Name == FOLDER_NAME and child:HasTag(TAG) then
			table.insert(found, child)
		end
	end
	return found
end

local function surfacesOf(part: any): { any }
	local found = {}
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			table.insert(found, child)
		end
	end
	return found
end

-- Copies what ApplyMesh and the kit change besides Size, attachments, joints and SurfaceAppearance.
local function copyLook(deps: Deps?, target: any, source: any)
	applyMesh(deps, target, source)
	target.TextureID = source.TextureID
	target.Color = source.Color
	target.Material = source.Material
end

-- Everything wear() changes, as it is now. The clones only serve ApplyMesh, so they need no children.
local function snapshot(model: any, humanoid: any, targets: { [string]: any }): any
	local state = {
		humanoid = humanoid,
		automaticScaling = humanoid.AutomaticScalingEnabled,
		hipHeight = humanoid.HipHeight,
		parts = {},
		attachments = {},
		motors = {},
		decals = {},
		surfaces = {}, -- the clones below lose their children
		folders = layerFolders(model),
		hideBody = false, -- set by wear(): the meshes and looks were never touched
	}
	for name, part in targets do
		local clone = part:Clone()
		assert(clone ~= nil, "cannot clone " .. name)
		clone:ClearAllChildren()
		table.insert(
			state.parts,
			{ part = part, original = clone, size = part.Size, transparency = part.Transparency }
		)
		for _, surface in surfacesOf(part) do
			table.insert(state.surfaces, { surface = surface, parent = part })
		end
		for _, child in part:GetChildren() do
			if child:IsA("Attachment") then
				table.insert(state.attachments, { attachment = child, cframe = child.CFrame })
			end
		end
	end
	local rootJoint = model:FindFirstChild("HumanoidRootPart"):FindFirstChild("RootRigAttachment")
	if rootJoint ~= nil then
		table.insert(state.attachments, { attachment = rootJoint, cframe = rootJoint.CFrame })
	end
	for _, motor in model:GetDescendants() do
		if motor:IsA("Motor6D") then
			table.insert(state.motors, { motor = motor, c0 = motor.C0, c1 = motor.C1 })
		end
	end
	for _, child in targets.Head:GetChildren() do
		if child:IsA("Decal") then
			table.insert(state.decals, { decal = child, parent = targets.Head })
		end
	end
	return state
end

-- Puts a snapshot back. Each step is tried even when another one fails. Returns the first error.
local function revert(model: any, state: any, deps: Deps?): string?
	local firstError: string? = nil
	local function try(step: () -> ())
		local ok, err = pcall(step)
		if not ok and firstError == nil then
			firstError = tostring(err)
		end
	end
	for _, folder in layerFolders(model) do
		if table.find(state.folders, folder) == nil then
			try(function()
				folder:Destroy()
			end)
		end
	end
	if not state.hideBody then
		local own = {}
		for _, saved in state.surfaces do
			own[saved.surface] = true
		end
		for _, saved in state.parts do
			for _, surface in surfacesOf(saved.part) do
				if not own[surface] then
					try(function()
						surface:Destroy()
					end)
				end
			end
		end
		for _, saved in state.surfaces do
			try(function()
				saved.surface.Parent = saved.parent
			end)
		end
	end
	for _, saved in state.parts do
		if not state.hideBody then
			try(function()
				copyLook(deps, saved.part, saved.original)
			end)
		end
		try(function()
			saved.part.Size = saved.size
		end)
		try(function()
			saved.part.Transparency = saved.transparency
		end)
	end
	for _, saved in state.attachments do
		try(function()
			saved.attachment.CFrame = saved.cframe
		end)
	end
	for _, saved in state.motors do
		try(function()
			saved.motor.C0 = saved.c0
			saved.motor.C1 = saved.c1
		end)
	end
	for _, saved in state.decals do
		try(function()
			saved.decal.Parent = saved.parent
		end)
	end
	for _, folder in state.folders do
		try(function()
			folder.Parent = model
		end)
	end
	try(function()
		state.humanoid.AutomaticScalingEnabled = state.automaticScaling
		state.humanoid.HipHeight = state.hipHeight -- last: switching the scaling may change it
	end)
	return firstError
end

local function buildLayer(host: any, source: any, layer: any, textures: { [string]: string }): any
	local part = source:Clone()
	assert(part ~= nil, "cannot clone " .. layer.key)
	-- A cloned weld of the source would still point at the part it was welded to in the library.
	for _, child in part:GetChildren() do
		if child:IsA("JointInstance") then
			child:Destroy()
		end
	end
	local offset = layer.frame or CFrame.new(toVector(layer.offset))
	if layer.look ~= nil then
		for _, surface in surfacesOf(part) do
			surface:Destroy() -- it would hide the TextureID
		end
		part.TextureID = textures[layer.look] or ""
	end
	if layer.color then
		part.Color = layer.color
	end
	part.Size = toVector(layer.size)
	part.Anchored = false
	part.Massless = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CFrame = host.CFrame * offset
	part:SetAttribute("Slot", layer.slot)
	local weld = Instance.new("Weld")
	weld.Name = "KitWeld"
	weld.Part0 = host
	weld.Part1 = part
	weld.C0 = offset
	weld.Parent = part
	return part
end

-- Shared with EquipmentVisuals (worn helmets): one layer part welded to host, and the texture of a look.
CharacterKitWear.buildLayer = buildLayer
CharacterKitWear.lookTexture = lookTexture

local function dress(
	model: any,
	humanoid: any,
	targets: any,
	sources: any,
	textures: { [string]: string },
	plan: any,
	frames: { [string]: { [string]: CFrame } }?, -- the library's attachments, figure plans only
	state: any,
	deps: Deps?
)
	humanoid.AutomaticScalingEnabled = false -- otherwise the engine rescales the sizes set below
	if not plan.hideBody then
		for _, saved in state.surfaces do
			saved.surface.Parent = nil -- never destroyed: a rollback or restore needs it
		end
	end
	for name, part in plan.parts do
		local target = targets[name]
		if plan.hideBody then
			target.Transparency = 1
		else
			copyLook(deps, target, sources[part.key])
			for _, surface in surfacesOf(sources[part.key]) do
				surface:Clone().Parent = target
			end
		end
		target.Size = toVector(part.size)
		for attachmentName, at in part.attachments do
			local attachment = target:FindFirstChild(attachmentName)
			if attachment ~= nil and attachment:IsA("Attachment") then
				attachment.CFrame = if frames
					then frames[name][attachmentName]
					else CFrame.new(toVector(at)) * attachment.CFrame.Rotation
			end
		end
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootAttachment = root:FindFirstChild("RootRigAttachment")
	local rootTurn = frames and frames.HumanoidRootPart.RootRigAttachment.Rotation
	if rootTurn and rootAttachment ~= nil then
		rootAttachment.CFrame = CFrame.new(rootAttachment.CFrame.Position) * rootTurn
	end
	for _, saved in state.motors do
		local motor = saved.motor
		local joint = motor.Name .. "RigAttachment"
		local function at(part: any): any
			local planned = part ~= nil and targets[part.Name] == part and plan.parts[part.Name]
			local position = planned and planned.attachments[joint]
			if not position then
				return nil
			end
			return if frames then frames[part.Name][joint] else position
		end
		local at0, at1 = at(motor.Part0), at(motor.Part1)
		if at0 then
			motor.C0 = if frames then at0 else CFrame.new(toVector(at0)) * motor.C0.Rotation
		end
		if at1 then
			motor.C1 = if frames then at1 else CFrame.new(toVector(at1)) * motor.C1.Rotation
		end
		if rootTurn and motor.Name == "Root" and motor.Part0 == root then
			motor.C0 = CFrame.new(motor.C0.Position) * rootTurn
		end
	end
	for _, saved in state.decals do
		saved.decal.Parent = nil -- the kit head carries its own face
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder:AddTag(TAG)
	for _, layer in plan.layers do
		buildLayer(targets[layer.part], sources[layer.key], layer, textures).Parent = folder
	end
	for _, old in state.folders do
		old.Parent = nil -- destroyed once everything worked
	end
	folder.Parent = model
	-- The plan measures from the root joint, HipHeight from the bottom of the HumanoidRootPart.
	local below = if rootAttachment ~= nil then rootAttachment.CFrame.Position.Y + root.Size.Y / 2 else 0
	humanoid.HipHeight = plan.hipHeight - below
end

function CharacterKitWear.wear(
	model: any,
	plan: any,
	libraryFolder: any,
	deps: Deps?
): (boolean, string?, { string }?)
	if model == nil or type(plan) ~= "table" then
		return false, "model and plan required"
	end
	if libraryFolder == nil or libraryFolder:GetAttribute("ReviewStatus") ~= "Approved" then
		return false, "mesh library is missing or not approved"
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or model:FindFirstChild("HumanoidRootPart") == nil then
		return false, "no Humanoid or HumanoidRootPart"
	end
	local targets, sources = {}, {}
	local function resolve(key: string): string?
		local source = libraryFolder:FindFirstChild(key)
		if source == nil or not source:IsA("MeshPart") then
			return "mesh " .. key .. " is not in the library"
		end
		sources[key] = source
		return nil
	end
	for name, part in plan.parts do
		local target = model:FindFirstChild(name)
		if target == nil or not target:IsA("MeshPart") then
			return false, name .. " is not a MeshPart of the character"
		end
		targets[name] = target
		-- Without its joints a part would keep the old pivot under the new mesh.
		for attachmentName in part.attachments do
			if
				string.sub(attachmentName, -13) == "RigAttachment"
				and target:FindFirstChild(attachmentName) == nil
			then
				return false, name .. " has no " .. attachmentName
			end
		end
		if not plan.hideBody then
			local missing = resolve(part.key)
			if missing then
				return false, missing
			end
		end
	end
	if targets.Head == nil then
		return false, "plan has no Head"
	end
	local frames: { [string]: { [string]: CFrame } }? = nil
	if plan.hideBody then
		local found: { [string]: { [string]: CFrame } } = {}
		local wanted: { [string]: { [string]: any } } = { HumanoidRootPart = { RootRigAttachment = true } }
		for name, part in plan.parts do
			wanted[name] = part.attachments
		end
		for name, attachments in wanted do
			local source = libraryFolder:FindFirstChild(name)
			found[name] = {}
			for attachmentName in attachments do
				local attachment = source and source:FindFirstChild(attachmentName)
				if attachment == nil or not attachment:IsA("Attachment") then
					return false, "the library has no " .. name .. "." .. attachmentName
				end
				found[name][attachmentName] = attachment.CFrame
			end
		end
		frames = found
	end
	local textures: { [string]: string } = {}
	local checked: { [string]: boolean } = {}
	local warnings: { string } = {}
	for _, layer in plan.layers do
		if targets[layer.part] == nil then
			return false, "no part " .. tostring(layer.part) .. " for " .. layer.key
		end
		local missing = resolve(layer.key)
		if missing then
			return false, missing
		end
		local look = layer.look
		if look ~= nil and not checked[look] then
			checked[look] = true
			local texture = lookTexture(libraryFolder, look)
			if texture ~= nil then
				textures[look] = texture
			else
				table.insert(warnings, "look " .. look .. " has no usable texture in the library")
			end
		end
	end

	local saved, state = pcall(snapshot, model, humanoid, targets)
	if not saved then
		return false, "snapshot failed: " .. tostring(state)
	end
	state.hideBody = plan.hideBody == true
	local entry = worn[model] or { state = state, connection = nil :: any }
	local function connect()
		if entry.connection == nil then
			entry.connection = onDestroying(deps, model, function()
				worn[model] = nil
			end)
		end
	end
	local ok, err = pcall(function()
		dress(model, humanoid, targets, sources, textures, plan, frames, state, deps)
		connect()
	end)
	if not ok then
		local reason = "kit not applied: " .. tostring(err)
		local revertError = revert(model, state, deps)
		if revertError ~= nil then
			reason ..= " (rollback incomplete: " .. revertError .. ")"
			entry.state.hideBody = entry.state.hideBody and state.hideBody
			worn[model] = entry -- the only way back to the original
			pcall(connect)
		end
		return false, reason
	end
	worn[model] = entry
	-- A plan that replaced meshes over a hidden body: the restore has to put the original meshes back too.
	entry.state.hideBody = entry.state.hideBody and state.hideBody
	-- Older layer folders are gone from here on, so the snapshot must not list them.
	for _, folders in { state.folders, entry.state.folders } do
		for _, old in folders do
			old:Destroy()
		end
	end
	entry.state.folders = {}
	return true, nil, warnings
end

-- Forgets the model without changing it: for a caller that keeps the look, or drops the model without destroying it.
function CharacterKitWear.release(model: any)
	local entry = worn[model]
	if entry == nil then
		return
	end
	worn[model] = nil
	if entry.connection ~= nil then
		entry.connection:Disconnect()
	end
end

-- Back to the body before the first wear(). After an error the snapshot is kept, so restore can be tried again.
function CharacterKitWear.restore(model: any, deps: Deps?): (boolean, string?)
	local entry = worn[model]
	if entry == nil then
		return false, "no kit worn"
	end
	local err = revert(model, entry.state, deps)
	if err ~= nil then
		return false, "restore incomplete: " .. err
	end
	CharacterKitWear.release(model)
	return true, nil
end

-- race is a RaceData id ("Human", "Orc"); filter and seed pick an enemy preset. Not for player characters: no playerSafe plan.
function CharacterKitWear.dressNpc(
	model: any,
	race: string,
	filter: { role: string?, weaponClass: string?, faction: string? }?,
	seed: number,
	deps: Deps?
): (boolean, string?, { string }?)
	local kit = deps and deps.kit or require(game:GetService("ReplicatedStorage").Eldoria.CharacterKit) :: any
	local recipe, noRecipe = kit.enemy(string.lower(race), seed, filter)
	if recipe == nil then
		return false, noRecipe
	end
	local plan, noPlan = kit.plan(recipe)
	if plan == nil then
		return false, noPlan
	end
	local folderName = string.upper(string.sub(recipe.race, 1, 1)) .. string.sub(recipe.race, 2)
	local library
	if deps and deps.libraryFor then
		library = deps.libraryFor(folderName)
	else
		local assets = game:GetService("ServerStorage"):FindFirstChild("EldoriaAssets")
		local meshes = assets and assets:FindFirstChild("KitMeshes")
		library = meshes and meshes:FindFirstChild(folderName)
	end
	return CharacterKitWear.wear(model, plan, library, deps)
end

return CharacterKitWear
