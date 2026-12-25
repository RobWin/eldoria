--[[
	Eldoria - dense forest floor around the camera (client presentation only, trial in the combined place "four").
	Litter, ferns, shrubs, fallen trunks and the bluebell carpet of the elf wood exist on this client only: anchored,
	without collision, query, touch and shadow, so neither the server nor enemies know them. What grows where is
	ForestScatterRules, the work per frame and the pool are ForestScatter.

	Needs ReplicatedStorage.EldoriaForestScatter (plant templates and keep-out masks), written in edit mode by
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

local templates = {}
for id in Rules.SPECIES do
	local template = baked:WaitForChild(id, 10)
	if template == nil or not template:IsA("MeshPart") then
		warn("[Eldoria] Forest floor not started, plant template missing: " .. id)
		return
	end
	templates[id] = template
end

local masks = {}
for _, rect in Rules.RECTS do
	local value = baked:WaitForChild("Maske_" .. rect.id, 10)
	if value ~= nil and value:IsA("StringValue") and value:GetAttribute("Key") == Rules.maskKey(rect) then
		masks[rect.id] = Rules.decodeMask(rect, value.Value)
	end
	if masks[rect.id] == nil then
		warn("[Eldoria] Forest floor: no valid keep-out mask, bake again for " .. rect.id)
	end
end

local folder = Instance.new("Folder")
folder.Name = "EldoriaForestFloor"
folder.Parent = workspace

local terrain = workspace.Terrain
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include
groundParams.FilterDescendantsInstances = { terrain }
groundParams.IgnoreWater = false

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude
overlapParams.FilterDescendantsInstances = { terrain, folder }

local function positionOf(instance)
	if instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function markerRadius(instance, smallest)
	local radius = instance:GetAttribute("Radius")
	return if type(radius) == "number" then math.max(radius, smallest) else smallest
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
	for tag, smallest in Rules.MARKERS do
		for _, instance in CollectionService:GetTagged(tag) do
			local at = positionOf(instance)
			if at ~= nil and instance:IsDescendantOf(workspace) then
				local r = markerRadius(instance, smallest)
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

local scatter = ForestScatter.start({
	rules = Rules,
	masks = masks,
	now = os.clock,
	cameraXZ = function()
		local camera = workspace.CurrentCamera
		if camera == nil then
			return nil, nil
		end
		return camera.CFrame.X, camera.CFrame.Z
	end,
	ground = function(x, z)
		local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), groundParams)
		if hit == nil then
			return nil
		end
		local normal = hit.Normal
		return {
			y = hit.Position.Y,
			nx = normal.X,
			ny = normal.Y,
			nz = normal.Z,
			material = hit.Material.Name,
		}
	end,
	obstacles = obstacles,
	create = function(id)
		local part = templates[id]:Clone()
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		return part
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
	connectStep = function(step)
		local connection = RunService.Heartbeat:Connect(step)
		return function()
			connection:Disconnect()
		end
	end,
})

local connections = {}
for tag, smallest in Rules.MARKERS do
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
			local at = if instance:IsDescendantOf(workspace) then positionOf(instance) else nil
			if at ~= nil then
				scatter.dropAround(at.X, at.Z, markerRadius(instance, smallest))
			end
		end)
	)
end

script.Destroying:Once(function()
	for _, connection in connections do
		connection:Disconnect()
	end
	scatter.stop()
	folder:Destroy()
end)
