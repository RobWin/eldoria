--[[
	Eldoria - FX anchor placement (Studio command bar tool, NOT shipped, not mapped by Rojo).
	Creates or tags FX marker parts for the client FX kit (docs/FX-KIT.md). Edit mode only; nothing is saved,
	uploaded or published by this script.

	MODE "place": for the SELECTED placed model and a list of anchors from a village spec
	  (village.effectAnchors = { id, sizeClass S|M|L, pos { x, y, z } }, asset-local Blender Z-up studs) it creates
	  invisible markers (Part, Anchored, no collision/query/touch, no shadow) tagged "EldoriaFx" with the attribute
	  FxSize, inside a Folder "FxMarkers" under the model. An existing "FxMarkers" folder is replaced.
	MODE "tag": only tags existing parts and attachments under the selection whose NAME starts with one of the six
	  prefixes (FireAnchor_, SmokeAnchor_, WaterfallAnchor_, RiverAnchor_, LavaAnchor_, LavaFallAnchor_).
	  Nothing is created or moved.

	DRY_RUN (default true): prints what would happen and, with SHOW_PREVIEW, shows temporary VISIBLE neon markers
	  in workspace.FxAnchorPreview (not tagged). Set DRY_RUN = false only after the preview matched.

	YAW: imported models carry different import yaws (180 degrees in one case, 22.29 in another). The conversion is
	  world = model pivot * rotateY(YAW_DEGREES) * (x, z, -y)  (Blender Z-up -> Roblox Y-up, then the yaw).
	  The yaw is a per-model value: do not reuse one model's value for another. VERIFY it against an asymmetric
	  feature (a chimney, a door, a gable end, a lean-to): look at the preview, check the marker stands where the
	  feature is, try YAW_DEGREES = 0 / 90 / 180 / 270 and then the fine value, only then switch DRY_RUN off.

	DEPENDENCY: the real effectAnchors specs live ONLY on the unmerged branch claude/angry-einstein-b8455f. The
	  SPEC below is a small example fixture; paste the real list there (same field names) when that branch is merged.

	Keep the conversion in sync with FxLogic.anchorOffset (src/shared/Eldoria/FxLogic.luau, tested in FxCases).
	Status: written for the FX kit, NOT yet run in Studio.
]]

-- ===== configuration ===========================================================================================
local MODE = "place" -- "place" | "tag"
local DRY_RUN = true
local SHOW_PREVIEW = true
local YAW_DEGREES = 0 -- per-model import yaw, see above
local SPEC = {
	-- example fixture, replace with village.effectAnchors
	{ id = "FireAnchor_S_01", sizeClass = "S", pos = { x = 2.0, y = -1.5, z = 0.6 } },
	{ id = "FireAnchor_L_02", sizeClass = "L", pos = { x = -3.0, y = 2.0, z = 0.4 } },
	{ id = "SmokeAnchor_M_01", sizeClass = "M", pos = { x = 0.0, y = 0.0, z = 6.5 } },
}
-- ================================================================================================================

local CollectionService = game:GetService("CollectionService")
local Selection = game:GetService("Selection")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local TAG = "EldoriaFx"
local PREFIXES =
	{ "FireAnchor_", "SmokeAnchor_", "WaterfallAnchor_", "RiverAnchor_", "LavaAnchor_", "LavaFallAnchor_" }
local SIZE_NAMES = { S = "Small", M = "Medium", L = "Large" }

local function hasPrefix(name: string): boolean
	for _, prefix in ipairs(PREFIXES) do
		if string.sub(name, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function anchorOffset(pos: any, yawDegrees: number): Vector3
	local x, y, z = pos.x, pos.z, -pos.y
	local yaw = math.rad(yawDegrees)
	local c, s = math.cos(yaw), math.sin(yaw)
	return Vector3.new(x * c + z * s, y, -x * s + z * c)
end

local selection = Selection:Get()
if #selection ~= 1 then
	error("[fx-anchor-place] select exactly one " .. (if MODE == "place" then "model" else "model or folder"))
end
local target = selection[1]

local previewFolder = workspace:FindFirstChild("FxAnchorPreview")
if previewFolder then
	previewFolder:Destroy()
end

if MODE == "tag" then
	local found = 0
	local function visit(instance: Instance)
		if (instance:IsA("BasePart") or instance:IsA("Attachment")) and hasPrefix(instance.Name) then
			found += 1
			print(
				string.format(
					"[fx-anchor-place] %s %s (%s)",
					if DRY_RUN then "would tag" else "tag",
					instance:GetFullName(),
					instance.ClassName
				)
			)
			if not DRY_RUN then
				CollectionService:AddTag(instance, TAG)
			end
		end
	end
	visit(target)
	for _, descendant in ipairs(target:GetDescendants()) do
		visit(descendant)
	end
	print(
		string.format(
			"[fx-anchor-place] tag mode: %d matching marker(s)%s",
			found,
			if DRY_RUN then " (dry run, nothing changed)" else " tagged"
		)
	)
	if not DRY_RUN then
		ChangeHistoryService:SetWaypoint("FX anchors tagged")
	end
	return
end

if MODE ~= "place" then
	error("[fx-anchor-place] MODE must be 'place' or 'tag'")
end
if not target:IsA("Model") then
	error("[fx-anchor-place] place mode needs the selected instance to be a Model")
end
local model = target :: Model
local pivot = model:GetPivot()
local yawCFrame = CFrame.Angles(0, math.rad(YAW_DEGREES), 0)

local planned = {}
for index, entry in ipairs(SPEC) do
	local size = SIZE_NAMES[entry.sizeClass]
	local pos = entry.pos
	if type(entry.id) ~= "string" or not hasPrefix(entry.id) then
		warn(
			string.format(
				"[fx-anchor-place] entry %d skipped: id %s does not start with an FX prefix",
				index,
				tostring(entry.id)
			)
		)
	elseif size == nil then
		warn(
			string.format(
				"[fx-anchor-place] entry %d (%s) skipped: sizeClass must be S, M or L",
				index,
				entry.id
			)
		)
	elseif type(pos) ~= "table" or not (finite(pos.x) and finite(pos.y) and finite(pos.z)) then
		warn(
			string.format(
				"[fx-anchor-place] entry %d (%s) skipped: pos needs finite x, y, z",
				index,
				entry.id
			)
		)
	else
		local world = pivot * yawCFrame * CFrame.new(anchorOffset({ x = pos.x, y = pos.y, z = pos.z }, 0))
		table.insert(planned, { id = entry.id, size = size, cframe = world })
	end
end
-- yaw is applied through yawCFrame above (same maths as FxLogic.anchorOffset with the yaw baked into the pivot)

for _, item in ipairs(planned) do
	local p = item.cframe.Position
	print(
		string.format(
			"[fx-anchor-place] %s %s size=%s at (%.2f, %.2f, %.2f)",
			if DRY_RUN then "would place" else "place",
			item.id,
			item.size,
			p.X,
			p.Y,
			p.Z
		)
	)
end

if DRY_RUN then
	if SHOW_PREVIEW then
		local folder = Instance.new("Folder")
		folder.Name = "FxAnchorPreview"
		folder.Parent = workspace
		for _, item in ipairs(planned) do
			local marker = Instance.new("Part")
			marker.Name = "Preview_" .. item.id
			marker.Shape = Enum.PartType.Ball
			marker.Size = Vector3.new(1.2, 1.2, 1.2)
			marker.Material = Enum.Material.Neon
			marker.Color = Color3.fromRGB(255, 120, 40)
			marker.Anchored = true
			marker.CanCollide = false
			marker.CanQuery = false
			marker.CanTouch = false
			marker.CastShadow = false
			marker.CFrame = item.cframe
			marker.Parent = folder
		end
		print("[fx-anchor-place] preview markers in workspace.FxAnchorPreview (temporary, delete when done)")
	end
	print(
		string.format(
			"[fx-anchor-place] DRY RUN with YAW_DEGREES = %s: nothing was created or tagged",
			tostring(YAW_DEGREES)
		)
	)
	return
end

local existing = model:FindFirstChild("FxMarkers")
if existing then
	existing:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "FxMarkers"
for _, item in ipairs(planned) do
	local marker = Instance.new("Part")
	marker.Name = item.id
	marker.Size = Vector3.new(1, 1, 1)
	marker.Transparency = 1
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanQuery = false
	marker.CanTouch = false
	marker.CastShadow = false
	marker.Massless = true
	marker.CFrame = item.cframe
	marker:SetAttribute("FxSize", item.size)
	CollectionService:AddTag(marker, TAG)
	marker.Parent = folder
end
folder.Parent = model
ChangeHistoryService:SetWaypoint("FX anchors placed")
print(string.format("[fx-anchor-place] placed %d marker(s) under %s", #planned, model:GetFullName()))
