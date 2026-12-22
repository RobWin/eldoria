--!strict
--[[
	Eldoria navigation rules per mode: pure data and functions, no Instances, no requires.
	Normal is the easy mode, Hardcore makes the player find their own way. Unknown or wrongly typed
	mode ids resolve to HARDCORE (fail closed: the stricter rules never leak information).
	Mode ids match Eldoria.GameMode (ADR 0020). See docs/NAVIGATION-DESIGN.md.
]]

export type Rules = {
	mapStyle: string, -- "terrain" | "paper"
	mapShowsPlayer: boolean, -- live own position and heading arrow on the map
	poiMode: string, -- "known_and_discovered" | "discovered_only"
	discoverWhileOpen: boolean, -- false: discovery only evaluated when the map is opened
	maxDiscoverRadius: number,
	waypointKind: string, -- "marker" | "note"
	compass: string, -- "off" | "heading" | "full"
	compassWaypointDot: boolean,
	beamAllowed: boolean,
	distanceAllowed: boolean,
	mapShowsTeammates: boolean, -- server-sent teammate positions on the map
	partyPingOnCompass: boolean, -- party ping dots on the compass bar
}

export type Settings = { distance: boolean?, beam: boolean? }

export type Effective = { showDistance: boolean, showBeam: boolean }

local NavigationRules = {}

NavigationRules.MODE_IDS = { "normal", "hardcore" }

local MODES: { [string]: Rules } = {
	normal = {
		mapStyle = "terrain",
		mapShowsPlayer = true,
		poiMode = "known_and_discovered",
		discoverWhileOpen = true,
		maxDiscoverRadius = 120,
		waypointKind = "marker",
		compass = "full",
		compassWaypointDot = true,
		beamAllowed = true,
		distanceAllowed = true, -- owner 2026-12-22 (revised): distance readout in every mode
		mapShowsTeammates = true,
		partyPingOnCompass = true,
	},
	hardcore = {
		mapStyle = "paper",
		mapShowsPlayer = false,
		poiMode = "discovered_only",
		discoverWhileOpen = false,
		maxDiscoverRadius = 40,
		waypointKind = "note",
		compass = "heading",
		compassWaypointDot = false,
		beamAllowed = false,
		distanceAllowed = true, -- owner 2026-12-22 (revised): distance readout in every mode
		mapShowsTeammates = false,
		partyPingOnCompass = false,
	},
}

local function copy(rules: Rules): Rules
	return table.clone(rules)
end

-- True for the two known mode ids only.
function NavigationRules.isKnownMode(id: any): boolean
	return type(id) == "string" and MODES[id] ~= nil
end

-- Rules of a mode id as a fresh copy; anything unknown resolves to hardcore (fail closed).
function NavigationRules.forMode(id: any): Rules
	local rules = if type(id) == "string" then MODES[id] else nil
	return copy(rules or MODES.hardcore)
end

-- Player settings can only switch help OFF or on where the mode allows it; a mode never loses a
-- restriction because of a setting. The distance readout defaults to ON (a player may switch it off), the beam to off.
function NavigationRules.effective(rules: Rules, settings: Settings?): Effective
	local s = settings or {}
	return {
		showDistance = rules.distanceAllowed and s.distance ~= false,
		showBeam = rules.beamAllowed and rules.compassWaypointDot and s.beam == true,
	}
end

-- Server side: which mode id is published. The configured mode (GameMode.CURRENT) is the only owner;
-- an override is honoured only in Studio and only when it is a known id.
function NavigationRules.resolveServerMode(configured: any, override: any, isStudio: boolean): string
	if isStudio and NavigationRules.isKnownMode(override) then
		return override :: string
	end
	if NavigationRules.isKnownMode(configured) then
		return configured :: string
	end
	return "hardcore"
end

return NavigationRules
