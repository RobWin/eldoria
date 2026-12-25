--!strict
--[[
	Puts usable containers and a few plain furnishings into the wooden houses when the server starts. Nothing is saved
	in the place. A house is a Model with the attributes House, Footprint and ChestSpot (tools/studio/vr_woodhouses.luau);
	it is found through its doors (tag EldoriaOpenable), so the workspace is never scanned. HouseLayout decides where
	things stand, HousePieces what they look like. Every container is an EldoriaOpenable itself (docs/OPENABLES.md):
	EldoriaDoors owns lid, doors and drawer, LootContainerService owns the loot. Search works only while it is open.
	UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HouseLayout = require(ReplicatedStorage.Eldoria.HouseLayout)
local HousePieces = require(ReplicatedStorage.Eldoria.HousePieces)
local ContainerAccess = require(script.Parent.ContainerAccess)
local LootContainerService = require(script.Parent.LootContainerService)
local RealmLayout = require(script.Parent.RealmLayout)

local TAG = "EldoriaOpenable"
local RANGE = 6
local HOUSES_PER_FRAME = 2
-- Body of a treasure chest with its lid (EldoriaLootChests), half sizes.
local CHEST_HX, CHEST_HZ = 2.35, 1.6

export type Options = {
	chests: { Vector3 }, -- floor points of the treasure chests that stand already
	plan: () -> any, -- RealmLayout.get; asked only when there is a house
	roll: () -> { any }, -- one fill of a container
	seed: number,
}

local HouseContainers = {}

local function findHouses(): { Model }
	local seen: { [Instance]: boolean } = {}
	local out: { Model } = {}
	for _, openable in ipairs(CollectionService:GetTagged(TAG)) do
		local folder = openable.Parent
		local house = folder and folder.Parent
		if
			folder
			and house
			and folder.Name == "Openables"
			and house:IsA("Model")
			and not seen[house]
			and house:IsDescendantOf(workspace)
			and type(house:GetAttribute("House")) == "string"
		then
			seen[house] = true
			table.insert(out, house)
		end
	end
	return out
end

local function boxOf(frame: CFrame, name: string, cframe: CFrame, size: Vector3): HouseLayout.Box
	local at = frame:ToObjectSpace(cframe)
	local x, y, z = at.XVector * size.X, at.YVector * size.Y, at.ZVector * size.Z
	local function half(axis: string): number
		local a, b, c = (x :: any)[axis], (y :: any)[axis], (z :: any)[axis]
		return (math.abs(a) + math.abs(b) + math.abs(c)) / 2
	end
	local p = at.Position
	return {
		name = name,
		x = p.X,
		z = p.Z,
		hx = half("X"),
		hz = half("Z"),
		y0 = p.Y - half("Y"),
		y1 = p.Y + half("Y"),
	}
end

-- The open position of a door leaf, as EldoriaDoors.client.luau turns it.
local function openLeaf(model: Instance, leaf: BasePart): CFrame
	local hinge = leaf:FindFirstChild("Hinge")
	local pivot = if hinge and hinge:IsA("Attachment") then hinge.CFrame else CFrame.identity
	local angle = tonumber(model:GetAttribute("OpenAngle")) or 90
	local sign = if leaf:GetAttribute("HingeSign") == -1 then -1 else 1
	return leaf.CFrame * pivot * CFrame.Angles(0, math.rad(angle * sign), 0) * pivot:Inverse()
end

-- What HouseLayout has to know about one house, or nil when the house has no usable data.
local function readHouse(house: Model, frame: CFrame, chests: { Vector3 }): HouseLayout.Input?
	local footprint, spot = house:GetAttribute("Footprint"), house:GetAttribute("ChestSpot")
	local collision = house:FindFirstChild("Collision")
	local openables = house:FindFirstChild("Openables")
	if typeof(footprint) ~= "Vector3" or typeof(spot) ~= "Vector3" or not collision or not openables then
		return nil
	end
	if frame.UpVector.Y < 0.999 then
		return nil
	end
	-- Treasure chests are parallel to the world axes, not to the house.
	local axis = frame:VectorToObjectSpace(Vector3.xAxis)
	local turn = math.atan2(-axis.Z, axis.X)
	local input: HouseLayout.Input = {
		spot = { x = spot.X, y = spot.Y, z = spot.Z },
		footprint = { w = footprint.X, d = footprint.Z },
		boxes = {},
		doors = {},
		windows = {},
		leaves = {},
		reserved = { { x = spot.X, z = spot.Z, hx = CHEST_HX, hz = CHEST_HZ, turn = turn } },
	}
	for _, chest in ipairs(chests) do
		local at = frame:PointToObjectSpace(chest)
		if
			math.abs(at.X) < footprint.X / 2 + CHEST_HX
			and math.abs(at.Z) < footprint.Z / 2 + CHEST_HX
			and math.abs(at.Y - spot.Y) < 5
		then
			table.insert(input.reserved, { x = at.X, z = at.Z, hx = CHEST_HX, hz = CHEST_HZ, turn = turn })
		end
	end
	for _, part in ipairs(collision:GetChildren()) do
		if part:IsA("BasePart") then
			table.insert(input.boxes, boxOf(frame, part.Name, part.CFrame, part.Size))
		end
	end
	for _, model in ipairs(openables:GetChildren()) do
		local collider = model:FindFirstChild("Collider")
		if collider and collider:IsA("BasePart") then
			local isDoor = string.sub(model.Name, 1, 4) == "door"
			local box = boxOf(frame, model.Name, collider.CFrame, collider.Size)
			table.insert(if isDoor then input.doors else input.windows, box)
			for _, leaf in ipairs(if isDoor then model:GetChildren() else {}) do
				if leaf:IsA("BasePart") and string.sub(leaf.Name, 1, 4) == "Leaf" then
					table.insert(input.leaves, boxOf(frame, "leaf", openLeaf(model, leaf), leaf.Size))
				end
			end
		end
	end
	return input
end

-- Something solid that the house data does not know, for example a prop placed by hand.
local function occupied(cframe: CFrame, size: Vector3): boolean
	local params = OverlapParams.new()
	params.RespectCanCollide = true
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { workspace.Terrain }
	return #workspace:GetPartBoundsInBox(cframe, size - Vector3.new(0.2, 0.4, 0.2), params) > 0
end

local function vec(list: { number }): Vector3
	return Vector3.new(list[1], list[2], list[3])
end

-- frame: floor point of the piece, front = +Z.
local function build(kind: string, piece: HousePieces.Piece, frame: CFrame, solid: boolean): Model
	local model = Instance.new("Model")
	model.Name = kind
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.WorldPivot = frame
	for _, spec in ipairs(piece.parts) do
		local part = Instance.new("Part")
		part.Name = spec.name
		local at = frame * CFrame.new(vec(spec.at))
		if spec.cylinder then
			part.Shape = Enum.PartType.Cylinder -- lies along X
			part.Size = Vector3.new(spec.size[2], spec.size[1], spec.size[3])
			part.CFrame = at * CFrame.Angles(0, 0, math.rad(90))
		else
			part.Size = vec(spec.size)
			part.CFrame = at
		end
		local look = HousePieces.LOOKS[spec.look]
		part.Color = Color3.fromRGB(look[1], look[2], look[3])
		part.Material = (Enum.Material :: any)[look[4]]
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Anchored = true
		part.CanTouch = false
		local leaf = string.sub(spec.name, 1, 4) == "Leaf"
		part.CanCollide = solid and not leaf
		part.CanQuery = solid and not leaf
		part.CastShadow = solid
		if leaf then
			-- Turning: the attachment's Y is the axis. Sliding: its Z is the direction.
			local hinge = frame * CFrame.new(vec(spec.hinge or spec.at))
			if spec.axis == "x" then
				hinge *= CFrame.fromMatrix(Vector3.zero, Vector3.yAxis, Vector3.xAxis)
			end
			local attachment = Instance.new("Attachment")
			attachment.Name = "Hinge"
			attachment.CFrame = part.CFrame:ToObjectSpace(hinge)
			attachment.Parent = part
			part:SetAttribute("HingeSign", spec.sign or 1)
			if spec.slide then
				part:SetAttribute("SlideDistance", spec.slide)
			end
		end
		part.Parent = model
	end
	return model
end

local function makeUsable(model: Model, piece: HousePieces.Piece, guard: string?, roll: () -> { any })
	model:SetAttribute("Open", false)
	model:SetAttribute("OpenAngle", piece.openAngle or 0)
	model:SetAttribute("OpenSeconds", piece.openSeconds or 0.4)
	model:SetAttribute("Range", RANGE)
	model:SetAttribute("Label", piece.label)
	model:SetAttribute("Doorway", false)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SearchPrompt"
	prompt.ActionText = "Search"
	prompt.ObjectText = piece.label
	prompt.KeyboardKeyCode = (Enum.KeyCode :: any)[HousePieces.SEARCH_KEY_NAME] -- E opens and closes, G heals
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.HoldDuration = 0.8
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = RANGE
	prompt.UIOffset = Vector2.new(0, 76) -- below the open/close prompt
	prompt.Enabled = false
	prompt.Parent = model:FindFirstChildWhichIsA("BasePart")
	local function isOpen(): boolean
		return model:GetAttribute("Open") == true
	end
	model:GetAttributeChangedSignal("Open"):Connect(function()
		prompt.Enabled = isOpen()
	end)
	LootContainerService.attach({
		prompt = prompt,
		container = model,
		guard = guard,
		roll = roll,
		label = string.lower(piece.label),
		isOpen = isOpen,
	})
end

function HouseContainers.place(options: Options)
	local houses = findHouses()
	if #houses == 0 then
		return
	end
	local plan = options.plan()
	-- Random order, so the server cap does not always hit the same houses.
	local rng = HouseLayout.random(options.seed)
	for i = #houses, 2, -1 do
		local j = math.floor(rng() * i) + 1
		houses[i], houses[j] = houses[j], houses[i]
	end
	local folder = Instance.new("Folder")
	folder.Name = "HouseContainers"
	folder.Parent = workspace
	local containers, furnishings, guarded, unread = 0, 0, 0, 0
	for number, house in ipairs(houses) do
		if number % HOUSES_PER_FRAME == 0 then
			task.wait()
		end
		local frame = house:GetPivot()
		local input = readHouse(house, frame, options.chests)
		local room = if input then HouseLayout.room(input) else nil
		if input == nil or room == nil then
			unread += 1
			continue
		end
		local footprint = input.footprint
		local guard = RealmLayout.guardOfHouse(plan, house, function(marker: any): boolean
			local at = frame:PointToObjectSpace(marker:GetPivot().Position)
			return math.abs(at.X) <= footprint.w / 2
				and math.abs(at.Z) <= footprint.d / 2
				and math.abs(at.Y) < 30
		end)
		guarded += if guard ~= nil then 1 else 0
		local seed = math.floor(rng() * 2147483000)
		for _, placed in ipairs(HouseLayout.plan(input, seed, HouseLayout.allowance(containers))) do
			local piece = (if placed.container then HousePieces.CONTAINERS else HousePieces.FURNISHINGS)[placed.kind]
			local at = frame
				* CFrame.new(placed.x, placed.y, placed.z)
				* CFrame.Angles(0, math.rad(placed.yaw), 0)
			local size = Vector3.new(piece.w, piece.h, piece.d)
			if occupied(at * CFrame.new(0, piece.h / 2, 0), size) then
				continue
			end
			local model = build(placed.kind, piece, at, placed.container)
			if placed.container then
				containers += 1
				ContainerAccess.register(model, {
					frame = at * CFrame.new(0, piece.h / 2, 0),
					size = size,
					house = { frame = frame, room = room },
				})
				makeUsable(model, piece, guard, options.roll)
				model:AddTag(TAG)
			else
				furnishings += 1
			end
			model.Parent = folder
		end
	end
	print(
		string.format(
			"[Eldoria] House containers: %d in %d houses (%d guarded, %d unreadable), %d furnishings, seed %d.",
			containers,
			#houses,
			guarded,
			unread,
			furnishings,
			options.seed
		)
	)
end

return HouseContainers
