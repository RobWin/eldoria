--!strict
--[[
	Eldoria navigation realm data (pure data). The terrain grid is generated offline by
	scripts/studio/GenerateNavMap.luau in Studio edit mode; paste its output over an entry below.
	While a grid is empty the server surveys the terrain at run time (NavigationSurveyServer) and the
	map draws plain parchment until that arrives. A baked grid wins over the survey.
	grid: classes[row] and heights[row] are strings of gridWidth chars, row 1 = north (minZ).
	POI: { id, name, x, z, discovery = "known" | "discover", radius, landmark = boolean? } (landmark = visible from the start, also in Hardcore).
	The entry "four" is generated design data, not measured in the place.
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
	-- Design data from a local planning script (not in this repo), not measured in the place. Extents, grid and
	-- POIs are the plan of place 76842038277632; spot-check them there, or replace with a GenerateNavMap run.
	four = {
		id = "four",
		title = "Die vier Reiche",
		extents = { minX = -8000, maxX = 8000, minZ = -8000, maxZ = 8000 },
		gridWidth = 0,
		gridHeight = 0,
		classes = {},
		heights = {},
		pois = {
			{
				id = "castle_crownkeep",
				name = "Crownkeep",
				x = 200,
				z = 200,
				discovery = "known",
				radius = 220,
				landmark = true,
			},
			{
				id = "castle_lumenhold",
				name = "Lumenhold",
				x = -6000,
				z = 400,
				discovery = "known",
				radius = 220,
				landmark = true,
			},
			{
				id = "castle_eisenherz",
				name = "Eisenherz-Schmiede",
				x = -600,
				z = -5300,
				discovery = "known",
				radius = 220,
				landmark = true,
			},
			{
				id = "castle_schwarzhauer",
				name = "Schwarzhauer-Feste",
				x = 5100,
				z = -2500,
				discovery = "known",
				radius = 220,
				landmark = true,
			},
			{
				id = "village_koenigsbruecke",
				name = "Königsbrücke",
				x = -300,
				z = -1500,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_muehlfurt",
				name = "Mühlfurt",
				x = -1500,
				z = 2500,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_aehrenfeld",
				name = "Ährenfeld",
				x = 600,
				z = 4600,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_silberwurzel",
				name = "Silberwurzel",
				x = -4700,
				z = -2900,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_nebelwacht",
				name = "Nebelwacht",
				x = -4600,
				z = 3000,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_laubruh",
				name = "Laubruh",
				x = -6800,
				z = -1900,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_mondquell",
				name = "Mondquell",
				x = -3600,
				z = 5700,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_tiefader",
				name = "Tiefader",
				x = -3000,
				z = -4500,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_glutheim",
				name = "Glutheim",
				x = 2300,
				z = -4900,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_hammerfurt",
				name = "Hammerfurt",
				x = -5700,
				z = -5400,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_knochengrube",
				name = "Knochengrube",
				x = 6200,
				z = -500,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_moorhuetten",
				name = "Moorhütten",
				x = 5300,
				z = 6100,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "village_kesselstatt",
				name = "Kesselstatt",
				x = 7000,
				z = 3400,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_aschenbach",
				name = "Aschenbach",
				x = 1000,
				z = -3300,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_russhof",
				name = "Rußhof",
				x = 1750,
				z = -1900,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_brandfurt",
				name = "Brandfurt",
				x = 1000,
				z = -100,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_kohlweiler",
				name = "Kohlweiler",
				x = 1900,
				z = 1900,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_funkenau",
				name = "Funkenau",
				x = 1500,
				z = 3000,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_kohlenhain",
				name = "Kohlenhain",
				x = 1500,
				z = 4300,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_schwelendorf",
				name = "Schwelendorf",
				x = 2900,
				z = 3700,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_totenacker",
				name = "Totenacker",
				x = 1800,
				z = 5600,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_letztes_gehoeft",
				name = "Letztes Gehöft",
				x = 2500,
				z = 7000,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
			{
				id = "burnt_glimmhain",
				name = "Glimmhain",
				x = 400,
				z = -4500,
				discovery = "known",
				radius = 200,
				landmark = true,
			},
		},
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
