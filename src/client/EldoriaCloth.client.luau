--!strict
--[[
	Eldoria - swinging cloaks (client presentation only). Every skinned MeshPart with the tag EldoriaCloth (built by
	src/server/FigureLibrary.luau) is moved by its bones, for players and enemies alike; the angles come from ClothSim.
	Bone.Transform does not replicate, so every client does this for itself. One PreRender connection, after the joints;
	cloth outside Workspace or without its bones is left alone, and only the MAX_ACTIVE nearest within CULL_DISTANCE move.
	Seen swinging in Play on 2026-12-29 (one player, loaded at runtime); boot through a synced place and many
	cloaks at once are UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ClothSim = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("ClothSim")) :: any

local TAG = "EldoriaCloth"
local CULL_DISTANCE = 120 -- studs from the camera
local MAX_ACTIVE = 24
local SELECT_SECONDS = 0.25 -- how often the nearest are chosen, and missing bones looked for

-- [part] = { host, bones, sim, active }; host and bones are nil until all of them have replicated.
local entries: { [any]: any } = {}

local function watch(part: any)
	if part:IsA("MeshPart") and not entries[part] then
		entries[part] = { host = nil, bones = nil, sim = ClothSim.new(), active = false }
	end
end

-- The body part the cloth is welded to and its bones in the order of ClothSim.BONES.
local function resolve(part: any, entry: any): boolean
	if entry.bones and entry.host.Parent then
		return true
	end
	entry.bones = nil
	local weld = part:FindFirstChildWhichIsA("Weld")
	local host = weld and weld.Part0
	if not host then
		return false
	end
	local bones = {}
	for index, name in ClothSim.BONES do
		local bone = part:FindFirstChild(name, true)
		if not bone or not bone:IsA("Bone") then
			return false
		end
		bones[index] = bone
	end
	entry.host, entry.bones = host, bones
	return true
end

local function rest(entry: any)
	entry.active = false
	ClothSim.reset(entry.sim)
	for _, bone in entry.bones or {} do
		bone.Transform = CFrame.new()
	end
end

local function chooseActive()
	local camera = workspace.CurrentCamera
	local distances: { [any]: number } = {}
	if camera then
		local from = camera.CFrame.Position
		for part, entry in entries do
			if part:IsDescendantOf(workspace) and resolve(part, entry) then
				distances[part] = (part.CFrame.Position - from).Magnitude
			end
		end
	end
	local chosen = ClothSim.nearest(distances, CULL_DISTANCE, MAX_ACTIVE)
	for part, entry in entries do
		if chosen[part] then
			entry.active = true
		elseif entry.active then
			rest(entry)
		end
	end
end

local function axis(v: Vector3): { number }
	return { v.X, v.Y, v.Z }
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(watch)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(part)
	entries[part] = nil
end)
for _, part in CollectionService:GetTagged(TAG) do
	watch(part)
end

local clock, selectIn = 0, 0
RunService.PreRender:Connect(function(dt: number)
	clock += dt
	selectIn -= dt
	if selectIn <= 0 then
		selectIn = SELECT_SECONDS
		chooseActive()
	end
	for _, entry in entries do
		if not entry.active then
			continue
		end
		local frame: CFrame = entry.host.CFrame
		local at = frame.Position
		local sim = ClothSim.step(entry.sim, {
			dt = dt,
			time = clock,
			x = at.X,
			y = at.Y,
			z = at.Z,
			right = axis(frame.RightVector),
			up = axis(frame.UpVector),
			back = axis(-frame.LookVector),
		})
		for index, bone in entry.bones do
			bone.Transform = CFrame.Angles(sim.swing[index], 0, -sim.side[index])
		end
	end
end)
