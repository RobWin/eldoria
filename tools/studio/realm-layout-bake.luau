--[[
	Eldoria - realm layout bake (Studio tool, NOT shipped).
	Not mapped in default.project.json or tests.project.json.

	PURPOSE
	Writes the computed run layout (src/server/RealmPlan.luau) into a realm place as marker Parts in one
	Folder workspace.RunLayout, so the points can be checked and moved by hand:
	  RunStart          one per start point
	  EnemyCamp         one per loot camp, attribute Boss
	  ExtractionPoint   one per COMPUTED extraction point, attribute Kind = "Free"
	From then on the markers win: the game reads them instead of computing that kind. To compute again,
	delete the baked markers yourself and run the tool once more.

	GUARD MARKERS
	EnemyCamp markers with the attribute GuardSite are placed by hand (docs/EXPEDITION-DESIGN.md, guarded
	sites) and lie in the same folder. This tool never writes or changes them. WARNING: deleting the whole
	folder workspace.RunLayout deletes them too, and the loot of those sites is then unguarded. Delete only
	the children without GuardSite.

	USE
	Studio command bar, Edit mode, after Rojo has synced the code. The Parts are invisible and do not
	collide: select them in the Explorer to see and move them.

	SAFETY
	Only in a realm place (PlaceConfig) or an unsaved scratch file (PlaceId 0). Refuses when the folder
	holds anything but guard markers; with only those it adds to the same folder. Nothing is saved, uploaded or published here.
	Status: NOT yet run in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

if RunService:IsRunning() then
	error("[layout bake] run this in Edit mode, not during a playtest.")
end

local PlaceConfig = require(ReplicatedStorage.Eldoria.PlaceConfig)
if game.PlaceId ~= 0 and PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm" then
	error("[layout bake] refusing to run: this is not a realm place.")
end
local existing = workspace:FindFirstChild("RunLayout")
if existing then
	for _, child in ipairs(existing:GetChildren()) do
		local site = child:GetAttribute("GuardSite")
		local isPatrol = CollectionService:HasTag(child, "EnemyPatrol")
		if not isPatrol and (type(site) ~= "string" or site == "") then
			error("[layout bake] refusing to run: workspace.RunLayout already holds " .. child.Name .. ".")
		end
	end
end

local plan = require(ServerScriptService.RealmLayout).compute()
local camps = {}
for _, camp in ipairs(plan.camps) do
	if camp.guard == nil and camp.route == nil then -- guard camps and patrols are authored markers already
		table.insert(camps, camp)
	end
end
if #plan.starts == 0 and #camps == 0 and #plan.extraction == 0 then
	error("[layout bake] the plan is empty; nothing was written.")
end

local folder = existing or Instance.new("Folder")
folder.Name = "RunLayout"
local written = 0

local function marker(tag, spot, index)
	local part = Instance.new("Part")
	part.Name = tag .. "_" .. index
	part.Size = Vector3.new(4, 1, 4)
	part.Position = Vector3.new(spot.x, spot.y + 1, spot.z)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.Parent = folder
	CollectionService:AddTag(part, tag)
	written += 1
	return part
end

for index, start in ipairs(plan.starts) do
	marker("RunStart", start, index)
end
for index, camp in ipairs(camps) do
	marker("EnemyCamp", camp, index):SetAttribute("Boss", camp.boss)
end
for index, point in ipairs(plan.extraction) do
	if not point.authored then
		marker("ExtractionPoint", point, index):SetAttribute("Kind", "Free")
	end
end

folder.Parent = workspace
print("[layout bake] wrote " .. written .. " markers into workspace.RunLayout (not saved)")
