--!strict
--[[
	Makes hand-placed models searchable: every Model in the workspace with the tag EldoriaPlacedContainer (contract:
	docs/OPENABLES.md). With the tag EldoriaOpenable and Leaf parts it has to be opened first (EldoriaDoors owns that),
	without both it can always be searched. Loot, guards, access and the cap are the ones of the house containers.
	Fail closed: a model that breaks the contract or exceeds the cap is named in a warning and holds nothing.
	A container must not move after it is placed: ContainerAccess keeps its frame. UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local OpenableRules = require(ReplicatedStorage.Eldoria.OpenableRules)
local ContainerAccess = require(script.Parent.ContainerAccess)
local ContainerUse = require(script.Parent.ContainerUse)
local RealmLayout = require(script.Parent.RealmLayout)

local OPENABLE_TAG = "EldoriaOpenable"
local MAX_TILT = 0.7 -- a front that points more up or down than this comes from a turned pivot

export type Options = {
	plan: () -> any, -- RealmLayout.get; asked only when there is a container
	roll: (kind: any) -> { any }, -- one fill, by the attribute ContainerKind
}

local PlacedContainers = {}

local started = false
local options: Options
local tracked: { [Instance]: RBXScriptConnection } = {}
local bound: { [Instance]: () -> () } = {}

local function isLeaf(part: BasePart): boolean
	return string.sub(part.Name, 1, 4) == "Leaf"
end

-- Middle and size of all parts in the frame of the pivot. GetBoundingBox may use other axes.
local function bounds(pivot: CFrame, parts: { BasePart }): (Vector3, Vector3)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, part in ipairs(parts) do
		local at, half = pivot:ToObjectSpace(part.CFrame), part.Size / 2
		for _, x in ipairs({ -1, 1 }) do
			for _, y in ipairs({ -1, 1 }) do
				for _, z in ipairs({ -1, 1 }) do
					local corner = at * Vector3.new(half.X * x, half.Y * y, half.Z * z)
					low = low:Min(corner)
					high = high:Max(corner)
				end
			end
		end
	end
	return (low + high) / 2, high - low
end

-- The attribute ContainerFront (direction in the frame of the pivot), without it -Z; nil = not usable.
local function frontOf(model: Model, pivot: CFrame): Vector3?
	local front: any = model:GetAttribute("ContainerFront")
	if front == nil then
		front = Vector3.new(0, 0, -1)
	end
	if typeof(front) ~= "Vector3" or not (front.Magnitude > 0.001 and front.Magnitude < math.huge) then
		return nil
	end
	local unit = front.Unit
	return if math.abs(pivot:VectorToWorldSpace(unit).Y) <= MAX_TILT then unit else nil
end

-- The solid part nearest to the middle carries the prompt; a leaf only when there is nothing else.
local function hostOf(parts: { BasePart }, middle: Vector3): BasePart
	local best, bestDistance = parts[1], math.huge
	for _, part in ipairs(parts) do
		local distance = (part.CFrame.Position - middle).Magnitude + if isLeaf(part) then 1e6 else 0
		if distance < bestDistance then
			best, bestDistance = part, distance
		end
	end
	return best
end

-- Like a house container: the own GuardSite or the guarded site around it, else the guard of the house it stands in.
local function guardOf(model: Model): string?
	local plan = options.plan()
	local guard = RealmLayout.guardOfHouse(plan, model)
	local at = model.Parent
	while guard == nil and at ~= nil do
		if at:IsA("Model") and type(at:GetAttribute("House")) == "string" then
			local house, footprint = at, at:GetAttribute("Footprint")
			return RealmLayout.guardOfHouse(
				plan,
				house,
				if typeof(footprint) == "Vector3"
					then function(marker: any): boolean
						return RealmLayout.inHouse(house:GetPivot(), footprint, marker)
					end
					else nil
			)
		end
		at = at.Parent
	end
	return guard
end

-- Returns the release, or nil and what is wrong with the model.
local function bind(instance: Instance): ((() -> ())?, string?)
	if not instance:IsA("Model") then
		return nil, "is not a Model"
	end
	local model = instance
	local parts: { BasePart } = {}
	local leaves = 0
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
			leaves += if isLeaf(descendant) then 1 else 0
		end
	end
	if #parts == 0 then
		return nil, "has no parts"
	end
	local opens = CollectionService:HasTag(model, OPENABLE_TAG)
	if opens then
		ContainerUse.prepareLid(model) -- even when it is refused below: then it stays shut
	end
	if opens ~= (leaves > 0) then
		return nil, "needs both Leaf parts and the tag EldoriaOpenable, or neither"
	end
	local pivot = model:GetPivot()
	local front = frontOf(model, pivot)
	if front == nil then
		return nil, "has no level front: set the Vector3 attribute ContainerFront"
	end
	if ContainerUse.full() then
		return nil, "is over the cap of containers per server"
	end
	local middle, size = bounds(pivot, parts)
	local frame = pivot * CFrame.new(middle)
	local range: any = model:GetAttribute("Range")
	ContainerAccess.register(model, { frame = frame, size = size, front = front })
	local release = ContainerUse.makeUsable({
		model = model,
		host = hostOf(parts, frame.Position),
		label = ContainerUse.placedLabel(model),
		range = OpenableRules.config(if range == nil then ContainerUse.RANGE else range, nil).range,
		guard = guardOf(model),
		roll = function()
			return options.roll(model:GetAttribute("ContainerKind"))
		end,
		opens = opens,
	})
	return function()
		ContainerAccess.unregister(model)
		release()
	end, nil
end

-- A template outside the workspace is no container; one that is moved there or back changes its state.
local function refresh(instance: Instance)
	local inWorld = instance:IsDescendantOf(workspace)
	local release = bound[instance]
	if release and not inWorld then
		bound[instance] = nil
		release()
	elseif inWorld and not release then
		local made, problem = bind(instance)
		if made then
			bound[instance] = made
		else
			warn(
				string.format("[Eldoria] Placed container %s %s.", instance:GetFullName(), tostring(problem))
			)
		end
	end
end

local function track(instance: Instance)
	if tracked[instance] then
		return
	end
	tracked[instance] = instance.AncestryChanged:Connect(function()
		refresh(instance)
	end)
	refresh(instance)
end

-- The tag or the model is gone.
local function untrack(instance: Instance)
	local connection = tracked[instance]
	if connection then
		tracked[instance] = nil
		connection:Disconnect()
	end
	local release = bound[instance]
	if release then
		bound[instance] = nil
		release()
	end
end

-- Call it before HouseContainers.place: placed containers come first under the cap.
function PlacedContainers.start(given: Options)
	if started then
		return
	end
	started = true
	options = given
	CollectionService:GetInstanceAddedSignal(ContainerUse.PLACED_TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(ContainerUse.PLACED_TAG):Connect(untrack)
	for _, instance in ipairs(CollectionService:GetTagged(ContainerUse.PLACED_TAG)) do
		track(instance)
	end
	print(string.format("[Eldoria] Placed containers: %d.", ContainerUse.used()))
end

return PlacedContainers
