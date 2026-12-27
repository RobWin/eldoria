--!strict
--[[
	Eldoria - publishes the uploaded race-selection figures (ModuleScript, server only).
	start() creates ReplicatedStorage.EldoriaPreviewFigures at once and returns; in the background each figure asset is
	loaded (bounded wait, one retry through FigureLibrary.loadAsset), checked against PreviewFigures and rebuilt as a clean
	Model that holds only the 15 MeshParts as direct children, scaled to the target height. The Model is parented to the
	folder only when complete. Any problem warns and publishes nothing; the client keeps its generated rig. Studio
	behaviour (InsertService, replication) is UNVERIFIED.

	  PreviewFigurePublisher.start(deps?) -> folder   deps = { rules, loadAsset(assetId), spawn, warn, parent } in tests
]]

local PreviewFigurePublisher = {}

local function defaultDeps(): any
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local FigureLibrary = require(script.Parent.FigureLibrary) :: any
	local loadDeps = {
		loadAsset = function(assetId: number): any
			return game:GetService("InsertService"):LoadAsset(assetId)
		end,
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
	return {
		rules = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("PreviewFigures")),
		loadAsset = function(assetId: number): any
			return FigureLibrary.loadAsset(assetId, loadDeps)
		end,
		spawn = task.spawn,
		warn = warn,
		parent = ReplicatedStorage,
	}
end

-- Half extent of a part along world Y, from its rotation and size.
local function halfHeight(part: any): number
	local cf, size = part.CFrame, part.Size
	return (
		math.abs(cf.RightVector.Y) * size.X
		+ math.abs(cf.UpVector.Y) * size.Y
		+ math.abs(cf.LookVector.Y) * size.Z
	) / 2
end

local function halfWidth(part: any, axis: string): number
	local cf, size = part.CFrame, part.Size
	return (
		math.abs(cf.RightVector[axis]) * size.X
		+ math.abs(cf.UpVector[axis]) * size.Y
		+ math.abs(cf.LookVector[axis]) * size.Z
	) / 2
end

-- Builds the clean Model from the loaded asset, or returns nil, problem. Destroys the raw asset on success.
local function build(raceId: string, row: any, asset: any, rules: any): (any, string?)
	local found: { any } = {}
	local entries: { any } = {}
	for _, item in asset:GetDescendants() do
		if item:IsA("BasePart") then
			table.insert(found, item)
			table.insert(entries, { name = item.Name, isMeshPart = item:IsA("MeshPart") })
		end
	end
	local ok, problem = rules.validateParts(entries)
	if not ok then
		return nil, problem
	end
	local minX, maxX, minY, maxY, minZ, maxZ =
		math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
	for _, part in found do
		local p = part.CFrame.Position
		local hx, hy, hz = halfWidth(part, "X"), halfHeight(part), halfWidth(part, "Z")
		minX, maxX = math.min(minX, p.X - hx), math.max(maxX, p.X + hx)
		minY, maxY = math.min(minY, p.Y - hy), math.max(maxY, p.Y + hy)
		minZ, maxZ = math.min(minZ, p.Z - hz), math.max(maxZ, p.Z + hz)
	end
	local scale, scaleProblem = rules.scaleFor(row.heightStuds, maxY - minY)
	if not scale then
		return nil, scaleProblem
	end
	-- One origin for sizes and positions: feet on y = 0, centred on x and z.
	local ox, oz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local model = Instance.new("Model")
	model.Name = raceId
	for _, part in found do
		part:ClearAllChildren()
		local cf = part.CFrame
		local p = cf.Position
		local rotation = cf - p
		part.Size = part.Size * scale
		part.CFrame = CFrame.new((p.X - ox) * scale, (p.Y - minY) * scale, (p.Z - oz) * scale) * rotation
		part.Color = Color3.new(1, 1, 1)
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Parent = model
	end
	model.WorldPivot = CFrame.new(0, row.heightStuds / 2, 0)
	model:SetAttribute("Race", raceId)
	asset:Destroy()
	return model, nil
end

function PreviewFigurePublisher.start(overrides: any?): any
	local deps: any = overrides or defaultDeps()
	local rules = deps.rules
	local folder = deps.parent:FindFirstChild(rules.FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = rules.FOLDER_NAME
		folder.Parent = deps.parent
	end
	for raceId, row in rules.figures do
		deps.spawn(function()
			local ok, problem = pcall(function()
				local asset = deps.loadAsset(row.assetId)
				if not asset then
					error("asset " .. tostring(row.assetId) .. " not loaded")
				end
				local model, why = build(raceId, row, asset, rules)
				if not model then
					asset:Destroy()
					error(why)
				end
				local old = folder:FindFirstChild(raceId)
				if old then
					old:Destroy()
				end
				model.Parent = folder -- complete before it is parented
			end)
			if not ok then
				deps.warn(`[Eldoria] preview figure {raceId} not published: {problem}`)
			end
		end)
	end
	return folder
end

return PreviewFigurePublisher
