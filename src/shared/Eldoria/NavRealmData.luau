--!strict
--[[
	Eldoria navigation realm data (pure data). The terrain grid is generated offline by
	scripts/studio/GenerateNavMap.luau in Studio edit mode; paste its output over an entry below.
	While a grid is empty the server surveys the terrain at run time (NavigationSurveyServer) and the
	map draws plain parchment until that arrives. A baked grid wins over the survey.
	grid: classes[row] and heights[row] are strings of gridWidth chars, row 1 = north (minZ).
	POI: { id, name, x, z, discovery = "known" | "discover", radius, landmark = boolean? } (landmark = visible from the start, also in Hardcore).
]]

local NavRealmData = {}

NavRealmData.DEFAULT_REALM = "greenvale"

NavRealmData.realms = {
	greenvale = {
		id = "greenvale",
		title = "Greenvale",
		extents = { minX = -500, maxX = 500, minZ = -500, maxZ = 500 },
		gridWidth = 0,
		gridHeight = 0,
		classes = {},
		heights = {},
		pois = {},
	},
	humans = {
		id = "humans",
		title = "Humans Realm",
		-- ASSUMED extents (HUB-HIDEOUT-DESIGN realm size), not measured in the place.
		extents = { minX = -8000, maxX = 8000, minZ = -8000, maxZ = 8000 },
		gridWidth = 0,
		gridHeight = 0,
		classes = {},
		heights = {},
		pois = {},
	},
} :: { [string]: any }

-- Map data of a place from its PlaceConfig role and realm name, or nil: the hub and realms without
-- data have no map. The sandbox keeps the default realm.
function NavRealmData.forPlace(role: any, realmName: any): any
	if role == "sandbox" then
		return NavRealmData.realms[NavRealmData.DEFAULT_REALM]
	end
	if role == "realm" and type(realmName) == "string" then
		return NavRealmData.realms[string.lower(realmName)]
	end
	return nil
end

return NavRealmData
