--!strict
--[[
	Eldoria navigation realm data (pure data). The terrain grid is generated offline by
	scripts/studio/GenerateNavMap.luau in Studio edit mode; paste its output over `greenvale` below.
	Until then the grid is empty and the map draws plain parchment with the POIs.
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
} :: { [string]: any }

return NavRealmData
