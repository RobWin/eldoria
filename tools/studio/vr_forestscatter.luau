--[[
	Eldoria - plant templates and keep-out masks for the client-only forest floor of the combined place "Vier Reiche"
	(Studio tool, NOT shipped, not mapped in any project file). Edit mode only.

	A temporary Rojo project mounts it as ServerStorage._VR_Tools.ForestScatter; the code sync has to be done first,
	because rectangles, species and the mask format come from ReplicatedStorage.Eldoria.ForestScatterRules.

	  local F = require(game.ServerStorage._VR_Tools.ForestScatter)
	  F.plan()          -> { ok, rects = { human = { blocked, boden, .. }, elf = .. } }   writes nothing, loads nothing
	  F.bake()          -> the same, plus templates, bytes (serialized size of everything that was written)
	  F.boden(id, hide) -> { ok, moved }   id = "human" | "elf"
	  F.clear()         -> { ok, removed }
	RESULT  { ok = true, .. } or { ok = false, error = text }. A failed bake leaves the earlier one in place.

	OUTPUT  ReplicatedStorage.EldoriaForestScatter: one MeshPart per species (with its SurfaceAppearance) and one
	StringValue "Maske_<id>" per rectangle. That is all the map file has to carry; the plants exist on the clients only.
	bake() loads the current catalog uploads itself (AssetService, else InsertService), so it needs the Studio login of
	the asset owner. An upload that is not exactly one MeshPart is refused.

	MASK  1 bit per 8 x 8 studs, blocked by: buildings and everything else that is built (all parts below workspace that
	are near the ground, but not the planted nature), doors, starts, extraction points, camps, loot, footpaths.
	blocked = share of the rectangle. BAKE AGAIN after buildings, doors, markers or footpaths in a rectangle changed.
	wide = parts that block more than a tenth of a rectangle; look at them when blocked is surprisingly high.

	OLD GROUND COVER  vr_landscape.decorate() may have left workspace.VierReiche_Natur.<region>_Boden. plan() counts its
	pieces inside each rectangle (boden). boden(id, true) moves only those to ServerStorage.EldoriaForestScatter_Boden,
	boden(id, false) puts them back. Nothing is deleted, so the map file does not shrink by that.
	Lune test: tests/studio-tools/forestscatter.test.luau
]]

local M = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local NATURE = "VierReiche_Natur"
local SKIP = { [NATURE] = true, ["Ambiente_VierReiche"] = true, ["EldoriaForestFloor"] = true }
local HIDDEN = "EldoriaForestScatter_Boden"
local PATH_HALF = 2.5 + 2
local ABOVE, BELOW = 40, 6 -- parts higher above or deeper below the ground do not touch the forest floor
local MAX_BYTES = 200000 -- the map file is close to its 100 MB limit

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function fail(message)
	return { ok = false, error = message }
end

local function loadRules()
	if game:GetService("RunService"):IsRunning() then
		return nil, "run this in Edit mode, not during a playtest"
	end
	if workspace:FindFirstChild("VierReiche") == nil then
		return nil, "workspace.VierReiche is missing: buildings and places could not be avoided"
	end
	local shared = ReplicatedStorage:FindFirstChild("Eldoria")
	local module = if shared then shared:FindFirstChild("ForestScatterRules") else nil
	if module == nil then
		return nil, "ReplicatedStorage.Eldoria.ForestScatterRules is missing: sync the code first"
	end
	return require(module), nil
end

local function regionFolder(name)
	local nature = workspace:FindFirstChild(NATURE)
	return if nature then nature:FindFirstChild(name) else nil
end

-- ---------------------------------------------------------------------------------------------- mask

local function readMask(rules, rect)
	local grid = rules.MASK_GRID
	local columns, rows = (rect.x1 - rect.x0) / grid, (rect.z1 - rect.z0) / grid
	local blocked, count, wide = {}, 0, {}
	local function block(ix, iz)
		if blocked[iz * columns + ix] == nil then
			blocked[iz * columns + ix] = true
			count += 1
		end
	end
	-- Blocks every field in the box whose middle passes test(x, z).
	local function each(x0, x1, z0, z1, test)
		local touched = 0
		for ix = math.max(0, (x0 - rect.x0) // grid), math.min(columns - 1, (x1 - rect.x0) // grid) do
			for iz = math.max(0, (z0 - rect.z0) // grid), math.min(rows - 1, (z1 - rect.z0) // grid) do
				if test(rect.x0 + (ix + 0.5) * grid, rect.z0 + (iz + 0.5) * grid) then
					block(ix, iz)
					touched += 1
				end
			end
		end
		return touched
	end
	local fieldPad = grid * 0.71 -- half diagonal: a field counts as soon as its corner may be touched
	local function disc(x, z, radius)
		local r = radius + fieldPad
		each(x - r, x + r, z - r, z + r, function(px, pz)
			return (px - x) ^ 2 + (pz - z) ^ 2 < r * r
		end)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain }
	params.IgnoreWater = true
	local function readPart(part)
		if part.Transparency >= 1 and not part.CanCollide then
			return -- markers and zones; the tags below decide about them
		end
		local cf, size = part.CFrame, part.Size
		local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
		local hx = (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2
		local hy = (math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2
		local hz = (math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
		local at = cf.Position
		if at.X + hx < rect.x0 or at.X - hx > rect.x1 or at.Z + hz < rect.z0 or at.Z - hz > rect.z1 then
			return
		end
		local hit = workspace:Raycast(Vector3.new(at.X, 2000, at.Z), Vector3.new(0, -4000, 0), params)
		if hit and (at.Y - hy > hit.Position.Y + ABOVE or at.Y + hy < hit.Position.Y - BELOW) then
			return
		end
		local pad = rules.PART_PAD + fieldPad
		local upright = math.abs(u.Y) > 0.99
		local touched = each(
			at.X - hx - pad,
			at.X + hx + pad,
			at.Z - hz - pad,
			at.Z + hz + pad,
			function(x, z)
				if not upright then
					return true
				end
				-- The turned footprint, so a long diagonal wall does not block its whole bounding box.
				local dx, dz = x - at.X, z - at.Z
				return math.abs(dx * r.X + dz * r.Z) < size.X / 2 + pad
					and math.abs(dx * l.X + dz * l.Z) < size.Z / 2 + pad
			end
		)
		if touched > columns * rows / 10 then
			table.insert(wide, part:GetFullName())
		end
	end
	for _, root in workspace:GetChildren() do
		if not SKIP[root.Name] and not root:IsA("Terrain") and not root:IsA("Camera") then
			if root:IsA("BasePart") then
				readPart(root)
			end
			for _, part in root:GetDescendants() do
				if part:IsA("BasePart") then
					readPart(part)
				end
				breathe()
			end
		end
	end

	for tag, smallest in rules.MARKERS do
		for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
			local isPlaced = inst:IsA("BasePart") or inst:IsA("Model")
			if isPlaced and inst:IsDescendantOf(workspace) then
				local at = inst:GetPivot().Position
				local radius = inst:GetAttribute("Radius")
				disc(at.X, at.Z, if type(radius) == "number" then math.max(radius, smallest) else smallest)
			end
		end
	end

	local paths = regionFolder(rect.region .. "_Pfade")
	for _, value in if paths then paths:GetChildren() else {} do
		local numbers = {}
		for number in string.gmatch(value.Value, "[^,]+") do
			table.insert(numbers, tonumber(number))
		end
		for i = 1, #numbers - 3, 2 do
			local dx, dz = numbers[i + 2] - numbers[i], numbers[i + 3] - numbers[i + 1]
			local steps = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 4))
			for k = 0, steps do
				disc(numbers[i] + dx * k / steps, numbers[i + 1] + dz * k / steps, PATH_HALF)
			end
		end
		breathe()
	end

	local text = rules.encodeMask(rect, function(ix, iz)
		return blocked[iz * columns + ix] == true
	end)
	return text, count / (columns * rows), wide
end

-- ---------------------------------------------------------------------------------------------- old ground cover

local function inRect(rect, at)
	return at.X >= rect.x0 and at.X <= rect.x1 and at.Z >= rect.z0 and at.Z <= rect.z1
end

local function bodenParts(root, rect)
	local list = {}
	for _, part in if root then root:GetDescendants() else {} do
		if part:IsA("BasePart") and inRect(rect, part.CFrame.Position) then
			table.insert(list, part)
		end
	end
	return list
end

function M.boden(id, hide)
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local rect = nil
	for _, entry in rules.RECTS do
		if entry.id == id then
			rect = entry
		end
	end
	if rect == nil or type(hide) ~= "boolean" then
		return fail('use boden("human" | "elf", true | false)')
	end
	local name = rect.region .. "_Boden"
	local shownRoot = regionFolder(name)
	if shownRoot == nil then
		return { ok = true, moved = 0, note = "there is no " .. name }
	end
	local store = ServerStorage:FindFirstChild(HIDDEN)
	if store == nil then
		store = Instance.new("Folder")
		store.Name = HIDDEN
		store.Parent = ServerStorage
	end
	local hiddenRoot = store:FindFirstChild(name)
	if hiddenRoot == nil then
		hiddenRoot = Instance.new("Folder")
		hiddenRoot.Name = name
		hiddenRoot.Parent = store
	end
	local from, to = if hide then shownRoot else hiddenRoot, if hide then hiddenRoot else shownRoot
	local moved = bodenParts(from, rect)
	for _, part in moved do
		part.Parent = to
	end
	if #store:GetDescendants() <= #store:GetChildren() then
		store:Destroy()
	end
	return { ok = true, moved = #moved }
end

-- ---------------------------------------------------------------------------------------------- templates

local function loadAsset(id)
	local reason = "no loader"
	for _, way in { { "AssetService", "LoadAssetAsync" }, { "InsertService", "LoadAsset" } } do
		local ok, result = pcall(function()
			local service: any = game:GetService(way[1])
			return service[way[2]](service, id)
		end)
		if ok and result ~= nil then
			return result
		end
		reason = string.sub(tostring(result), 1, 120)
	end
	return nil, reason
end

-- One anchored MeshPart that stands with the middle of its bottom on the origin, or nil and a reason.
local function makeTemplate(name, spec)
	local source, reason = loadAsset(spec.assetId)
	if source == nil then
		return nil, reason
	end
	local found = {}
	for _, part in source:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(found, part)
		end
	end
	if #found ~= 1 or not found[1]:IsA("MeshPart") then
		source:Destroy()
		return nil, string.format("the upload has %d parts, exactly one MeshPart is needed", #found)
	end
	local part = found[1]:Clone()
	source:Destroy()
	for _, child in part:GetChildren() do
		if not child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	pcall(function()
		part.RenderFidelity = Enum.RenderFidelity.Automatic
	end)
	local cf, size = part.CFrame, part.Size
	local half = (
		math.abs(cf.RightVector.Y) * size.X
		+ math.abs(cf.UpVector.Y) * size.Y
		+ math.abs(cf.LookVector.Y) * size.Z
	) / 2
	part.CFrame = cf - cf.Position + Vector3.new(0, half, 0)
	return part, nil
end

local function readAll(rules)
	local out, masks = { ok = true, rects = {} }, {}
	for _, rect in rules.RECTS do
		local text, share, wide = readMask(rules, rect)
		masks[rect.id] = text
		out.rects[rect.id] = {
			x0 = rect.x0,
			z0 = rect.z0,
			x1 = rect.x1,
			z1 = rect.z1,
			blocked = share,
			wide = wide,
			boden = #bodenParts(regionFolder(rect.region .. "_Boden"), rect),
		}
	end
	return out, masks
end

function M.plan()
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	return (readAll(rules))
end

function M.bake()
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local folder = Instance.new("Folder")
	folder.Name = rules.FOLDER
	local out, masks = readAll(rules)
	out.templates = 0
	for name, spec in rules.SPECIES do
		local part, reason = makeTemplate(name, spec)
		if part == nil then
			folder:Destroy()
			return fail(string.format("%s (%s, %d): %s", name, spec.source, spec.assetId, tostring(reason)))
		end
		part.Parent = folder
		out.templates += 1
		breathe()
	end
	for _, rect in rules.RECTS do
		local value = Instance.new("StringValue")
		value.Name = "Maske_" .. rect.id
		value.Value = masks[rect.id]
		value:SetAttribute("Key", rules.maskKey(rect))
		value.Parent = folder
	end
	local ok, bytes = pcall(function()
		return buffer.len(game:GetService("SerializationService"):SerializeInstancesAsync({ folder }))
	end)
	if not ok or bytes > MAX_BYTES then
		folder:Destroy()
		return fail(
			if ok
				then string.format("refused: %d bytes, the limit is %d", bytes, MAX_BYTES)
				else "size could not be measured: " .. tostring(bytes)
		)
	end
	out.bytes = bytes
	local old = ReplicatedStorage:FindFirstChild(rules.FOLDER)
	if old ~= nil then
		old:Destroy()
	end
	folder.Parent = ReplicatedStorage
	return out
end

function M.clear()
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local old = ReplicatedStorage:FindFirstChild(rules.FOLDER)
	if old ~= nil then
		old:Destroy()
	end
	return { ok = true, removed = old ~= nil }
end

return M
