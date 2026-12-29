--[[
	Eldoria - dense forest around the camera (client presentation only, combined place "four"). Three layers: the
	floor (litter, ferns, shrubs, fallen trunks, bluebell carpet), with a longer range trees between the saved ones, and
	with the longest range the giant trees of the elf forest, also between the trees of the elf city. All of it exists on this client only, so neither the server nor enemies know it. Plants and crowns have no collision; a fallen log
	and the invisible trunk of a tree stop this player's own character. Trees keep out of the reach of every enemy camp, since
	enemies would walk through them. Plants and triangles are capped per layer; a low frame rate lowers the caps. What grows where is ForestScatterRules, the work per frame and the pool are
	ForestScatter.

	Needs ReplicatedStorage.EldoriaForestScatter (templates, keep-out masks, enemy zones), written in edit mode by
	tools/studio/vr_forestscatter.luau. Without that folder nothing happens. Writes no lighting.
	Look and frame rate are UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local Rules = require(Eldoria:WaitForChild("ForestScatterRules"))

if
	PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm"
	or PlaceConfig.realmOf(game.PlaceId) ~= Rules.PLACE
then
	return
end

local baked = ReplicatedStorage:FindFirstChild(Rules.FOLDER)
	or ReplicatedStorage:WaitForChild(Rules.FOLDER, 30)
if baked == nil then
	warn("[Eldoria] No baked forest floor (tools/studio/vr_forestscatter.luau), nothing is scattered")
	return
end

local ForestScatter = require(script.Parent:WaitForChild("ForestScatter"))

-- Only the baked tiles are listed; everywhere else the client forest does not exist.
local rects, masks = {}, {}
local ids = baked:GetAttribute("Tiles")
for _, rect in Rules.RECTS do
	if type(ids) == "string" and table.find(string.split(ids, ","), rect.id) then
		local value = baked:WaitForChild("Maske_" .. rect.id, 10)
		if value ~= nil and value:IsA("StringValue") and value:GetAttribute("Key") == Rules.maskKey(rect) then
			masks[rect.id] = Rules.decodeMask(rect, value.Value)
		end
		if masks[rect.id] ~= nil then
			table.insert(rects, rect)
		else
			warn("[Eldoria] Forest: no valid keep-out mask, bake again for " .. rect.id)
		end
	end
end
if #rects == 0 then
	warn("[Eldoria] Forest not started, no valid bake (tools/studio/vr_forestscatter.luau)")
	return
end

local templates = {}
for id in Rules.speciesOf(rects) do
	local template = baked:WaitForChild(id, 10)
	if template == nil or not template:IsA("MeshPart") then
		warn("[Eldoria] Forest not started, plant template missing: " .. id)
		return
	end
	templates[id] = template
end

-- Tree templates (also those of the giants) carry their measures. The list has to be the same on every client, so an incomplete one means no trees.
local function readTrees()
	local function discs(name)
		local value = baked:WaitForChild(name, 10)
		return if value ~= nil and value:IsA("StringValue") then Rules.decodeZones(value.Value) else nil
	end
	local list, sites = discs("Zonen"), discs("Haine")
	local count = baked:GetAttribute("Trees")
	if list == nil or sites == nil or type(count) ~= "number" then
		return nil
	end
	local kinds, found = {}, {}
	for i = 1, count do
		local template = baked:WaitForChild("Baum_" .. i, 10)
		local tree = if template ~= nil and template:IsA("MeshPart") then Rules.readTree(template) else nil
		if tree == nil then
			return nil
		end
		found[tree.id] = template
		kinds[tree.realm] = kinds[tree.realm] or {}
		table.insert(kinds[tree.realm], tree)
	end
	return kinds, list, sites, found
end

local treeKinds, zones, sites, treeTemplates = readTrees()
if treeKinds == nil then
	warn("[Eldoria] Forest: tree templates, enemy zones or elf sites missing, only the floor is shown")
else
	for id, template in treeTemplates do
		templates[id] = template
	end
end
local field = Rules.field(masks, { trees = treeKinds, zones = zones, sites = sites })

local folder = Instance.new("Folder")
folder.Name = "EldoriaForestFloor"
folder.Parent = workspace

local treeFolder = Instance.new("Folder")
treeFolder.Name = "EldoriaForestTrees"
treeFolder.Parent = workspace

local terrain = workspace.Terrain
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include
groundParams.FilterDescendantsInstances = { terrain }
groundParams.IgnoreWater = false

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude
overlapParams.FilterDescendantsInstances = { terrain, folder, treeFolder }

local function positionOf(instance)
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function markerRadius(instance, tag)
	return Rules.markerRadius(tag, instance:GetAttribute("Radius"), instance:GetAttribute("GuardSite"))
end

local function isCharacter(part)
	local model = part:FindFirstAncestorWhichIsA("Model")
	while model ~= nil do
		if model:FindFirstChildOfClass("Humanoid") ~= nil then
			return true
		end
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return false
end

-- What stands on this client now: buildings that were changed after the bake, runtime chests, tree trunks.
local function obstacles(x, z, half, low, high)
	local out = { boxes = {}, discs = {}, trunks = {} }
	local size = Vector3.new(half * 2, high - low + 40, half * 2)
	for _, part in workspace:GetPartBoundsInBox(CFrame.new(x, (low + high) / 2 + 8, z), size, overlapParams) do
		local at, s = part.CFrame, part.Size
		if part.Name == "TrunkCollider" then
			-- A cylinder with its X axis up.
			table.insert(out.trunks, { x = at.X, z = at.Z, r = s.Z / 2 })
		elseif (part.Transparency < 1 or part.CanCollide) and not isCharacter(part) then
			local r, u, l = at.RightVector, at.UpVector, at.LookVector
			local hx = (math.abs(r.X) * s.X + math.abs(u.X) * s.Y + math.abs(l.X) * s.Z) / 2 + Rules.PART_PAD
			local hz = (math.abs(r.Z) * s.X + math.abs(u.Z) * s.Y + math.abs(l.Z) * s.Z) / 2 + Rules.PART_PAD
			table.insert(out.boxes, { x0 = at.X - hx, x1 = at.X + hx, z0 = at.Z - hz, z1 = at.Z + hz })
		end
	end
	for tag in Rules.MARKERS do
		for _, instance in CollectionService:GetTagged(tag) do
			local at = positionOf(instance)
			if at ~= nil and at.Y < high + Rules.MARKER_ABOVE and instance:IsDescendantOf(workspace) then
				local r = markerRadius(instance, tag)
				if math.abs(at.X - x) < half + r and math.abs(at.Z - z) < half + r then
					table.insert(out.discs, { x = at.X, z = at.Z, r = r })
				end
			end
		end
	end
	return out
end

local function frameOf(id, placement)
	local up = Vector3.new(placement.nx, placement.ny, placement.nz)
	local right = up:Cross(Vector3.zAxis).Unit
	return CFrame.fromMatrix(Vector3.new(placement.x, placement.y, placement.z), right, up, right:Cross(up))
		* CFrame.Angles(0, placement.yaw, 0)
		-- The template stands with the middle of its bottom on the origin.
		* CFrame.new(templates[id].Position * placement.scale)
		* templates[id].CFrame.Rotation
end

local function cameraXZ()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return nil, nil
	end
	return camera.CFrame.X, camera.CFrame.Z
end

local function ground(x, z)
	local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), groundParams)
	if hit == nil then
		return nil
	end
	local normal = hit.Normal
	return { y = hit.Position.Y, nx = normal.X, ny = normal.Y, nz = normal.Z, material = hit.Material.Name }
end

local function connectStep(step)
	local connection = RunService.Heartbeat:Connect(step)
	return function()
		connection:Disconnect()
	end
end

local function newPlant(id, castShadow)
	local part = templates[id]:Clone()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = castShadow
	return part
end

local governor, share = ForestScatter.governor(), 1
local function load()
	return share
end

local scatter = ForestScatter.start({
	rules = Rules.floorLayer(field),
	load = load,
	now = os.clock,
	cameraXZ = cameraXZ,
	ground = ground,
	obstacles = obstacles,
	create = function(id)
		local plant = newPlant(id, false)
		plant.CanCollide = Rules.SPECIES[id].lie == "log"
		return plant
	end,
	place = function(part, id, placement)
		part.Size = templates[id].Size * placement.scale
		part.CFrame = frameOf(id, placement)
		part.Parent = folder
	end,
	hide = function(part)
		part.Parent = nil
	end,
	destroy = function(part)
		part:Destroy()
	end,
	connectStep = connectStep,
})

-- Trees only follow the baked masks: what happens to be streamed in on this client must not change where they stand.
local NOTHING = { boxes = {}, discs = {}, trunks = {} }
local function startTrees(rules)
	return ForestScatter.start({
		rules = rules,
		load = load,
		now = os.clock,
		cameraXZ = cameraXZ,
		ground = ground,
		obstacles = function()
			return NOTHING
		end,
		create = function(id)
			local crown = newPlant(id, true)
			-- An upright cylinder (its axis is X) that only this client's physics knows. No query: aiming and other
			-- raycasts must not stop at something the server does not have.
			local trunk = Instance.new("Part")
			trunk.Name = "ClientTrunk"
			trunk.Shape = Enum.PartType.Cylinder
			trunk.Anchored = true
			trunk.CanCollide = true
			trunk.CanQuery = false
			trunk.CanTouch = false
			trunk.CastShadow = false
			trunk.Transparency = 1
			return { crown = crown, trunk = trunk }
		end,
		place = function(tree, id, placement, item)
			local template = templates[id]
			tree.crown.Size = template.Size * placement.scale
			tree.crown.CFrame = frameOf(id, placement)
			if template:GetAttribute("Paint") == true then
				tree.crown.Color = Color3.fromRGB(Rules.leafColor(item.x, item.z, item.tint))
			end
			local height = template:GetAttribute("TrunkHeight") * placement.scale
			tree.trunk.Size = Vector3.new(height, item.trunk, item.trunk)
			tree.trunk.CFrame = CFrame.new(placement.x, placement.y + height / 2, placement.z)
				* CFrame.Angles(0, 0, math.pi / 2)
			tree.crown.Parent = treeFolder
			tree.trunk.Parent = treeFolder
		end,
		hide = function(tree)
			tree.crown.Parent = nil
			tree.trunk.Parent = nil
		end,
		destroy = function(tree)
			tree.crown:Destroy()
			tree.trunk:Destroy()
		end,
		connectStep = connectStep,
	})
end
local trees = if treeKinds == nil then nil else startTrees(Rules.treeLayer(field))
local giants = if treeKinds == nil then nil else startTrees(Rules.giantLayer(field))

local connections = {
	RunService.Heartbeat:Connect(function(dt)
		share = governor(dt)
	end),
}
for tag in Rules.MARKERS do
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
			local at = if instance:IsDescendantOf(workspace) then positionOf(instance) else nil
			if at ~= nil then
				scatter.dropAround(at.X, at.Z, markerRadius(instance, tag))
			end
		end)
	)
end

script.Destroying:Once(function()
	for _, connection in connections do
		connection:Disconnect()
	end
	scatter.stop()
	if trees ~= nil then
		trees.stop()
		giants.stop()
	end
	folder:Destroy()
	treeFolder:Destroy()
end)
