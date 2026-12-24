--[[
	Eldoria navigation - terrain survey for the map picture (server, wiring only).
	When the place's realm has no baked grid, the server casts one terrain-only ray per cell of a 128 x 128
	grid (water included), spread over frames with about 2 ms per frame, and publishes the rows once as the
	StringValue ReplicatedStorage.NavigationTerrain. Only terrain heights and materials are published: no
	positions of loot, enemies or camps. Encoding and rules are pure (Eldoria.NavigationRealm).
	It also warns once per published extraction point (player attribute "ExpeditionExtractPoints") that lies
	outside the map extents. Runtime behaviour is UNVERIFIED in Studio.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local NavigationMath = require(Eldoria:WaitForChild("NavigationMath"))
local NavigationRealm = require(Eldoria:WaitForChild("NavigationRealm"))
local NavRealmData = require(Eldoria:WaitForChild("NavRealmData"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local GroundProbe = require(script.Parent.GroundProbe)

local GRID = 128

local realm =
	NavRealmData.forPlace(PlaceConfig.role(game.PlaceId, game.GameId), PlaceConfig.realmOf(game.PlaceId))
if realm == nil then
	return
end

local reportOutside = NavigationRealm.newOutsideReporter(realm.extents, NavigationMath.contains)
local function checkExits(player: Player)
	local points = ExpeditionNav.parse(player:GetAttribute("ExpeditionExtractPoints"), function(json)
		return HttpService:JSONDecode(json)
	end)
	for _, point in ipairs(reportOutside(points)) do
		warn(
			string.format(
				"[NavigationSurvey] extraction point %.0f, %.0f is outside the map of %s",
				point.x,
				point.z,
				realm.id
			)
		)
	end
end
local function watch(player: Player)
	player:GetAttributeChangedSignal("ExpeditionExtractPoints"):Connect(function()
		checkExits(player)
	end)
	checkExits(player)
end
Players.PlayerAdded:Connect(watch)
for _, player in ipairs(Players:GetPlayers()) do
	watch(player)
end

if realm.gridWidth > 0 then
	return -- a baked grid wins
end

local grid, stats = NavigationRealm.survey(
	realm.extents,
	GRID,
	GRID,
	GroundProbe.surfaceAt,
	NavigationRealm.budgetedPause(os.clock, task.wait, 0.002)
)
local value = Instance.new("StringValue")
value.Name = "NavigationTerrain"
value.Value = NavigationRealm.encodeGrid(grid)
value.Parent = ReplicatedStorage
print(
	string.format(
		"[NavigationSurvey] %d of %d cells have terrain, X %.0f..%.0f, Z %.0f..%.0f",
		stats.cells,
		stats.total,
		stats.minX or 0,
		stats.maxX or 0,
		stats.minZ or 0,
		stats.maxZ or 0
	)
)
