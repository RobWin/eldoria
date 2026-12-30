--!strict
-- Pure place-role lookup (no Roblox services): which systems a server or client boots in this place.
-- Roles: "hub" (Zentrum), "realm" (one of the four realm places or the combined place "four", which
-- holds all four realms on one map) and "sandbox" (every other place, also every unknown universe and an
-- unsaved Studio file). The sandbox boots exactly what it always did.
-- Place ids are public. REALMS is also the allowlist for realm destinations: an id that is not listed
-- here is never a realm.

export type Role = "hub" | "realm" | "sandbox"
export type Boot = {
	role: Role,
	settlementChest: boolean,
	lootChests: "greenvale" | "realm" | "none",
	prototype: boolean, -- Studio-only expedition prototype and its HUD
	greenvaleEnemies: boolean, -- hard-coded Greenvale spawn list
	starterKitOnly: boolean, -- join default holds the starter tools and nothing else
	savedInventory: boolean, -- apply the read-only v1 inventory and equipped tools
	savedPosition: boolean, -- apply the v1 position (a Greenvale coordinate)
	pickups: boolean, -- hard-coded Greenvale item pickups
	transit: boolean, -- the stash travels between places (ADR 0024)
	openDeposits: boolean, -- the settlement chest takes every item except starter tools
	healthRegen: boolean, -- health refills by itself (EldoriaRegen); elsewhere only items heal
	fallDamage: boolean, -- a deep fall hurts (EldoriaFallDamage)
	drowning: boolean, -- swimming costs Energy, no air under water (EldoriaBreath)
}

local PlaceConfig = {}

PlaceConfig.UNIVERSE_ID = 10791440766
PlaceConfig.HUB_PLACE_ID = 139294693100935 -- hub place and teleport return target (owner decision 2026-12-25)
PlaceConfig.LEGACY_HUB_PLACE_ID = 88476492267325 -- old "Zentrum" place; still role "hub", never a realm
PlaceConfig.REALMS = table.freeze({
	Humans = 75514499572181,
	Elves = 125591122962083,
	Dwarves = 116380495773514,
	Orcs = 70528221358250,
	four = 76842038277632, -- combined place, the one hub gate (owner decision 2026-12-25); no single people, so no weapon people below
})

local BOOT: { [Role]: Boot } = {
	sandbox = table.freeze({
		role = "sandbox" :: Role,
		settlementChest = true,
		lootChests = "greenvale" :: "greenvale",
		prototype = true,
		greenvaleEnemies = true,
		starterKitOnly = false,
		savedInventory = true,
		savedPosition = true,
		pickups = true,
		transit = false,
		openDeposits = false,
		healthRegen = false,
		fallDamage = true,
		drowning = true,
	}),
	hub = table.freeze({
		role = "hub" :: Role,
		settlementChest = true,
		lootChests = "none" :: "none",
		prototype = false,
		greenvaleEnemies = false,
		starterKitOnly = true,
		savedInventory = false, -- it would come back on every hub join, next to the stash that travelled
		savedPosition = false,
		pickups = false,
		transit = true,
		openDeposits = true,
		healthRegen = true,
		fallDamage = false,
		drowning = false,
	}),
	realm = table.freeze({
		role = "realm" :: Role,
		settlementChest = false,
		lootChests = "realm" :: "realm",
		prototype = false,
		greenvaleEnemies = false,
		starterKitOnly = true,
		savedInventory = false, -- a realm run always starts with the starter kit only
		savedPosition = false,
		pickups = false,
		transit = true,
		openDeposits = false,
		healthRegen = false,
		fallDamage = true,
		drowning = true,
	}),
}

-- Name of the realm that owns a place id, or nil.
function PlaceConfig.realmOf(placeId: any): string?
	for name, id in pairs(PlaceConfig.REALMS) do
		if id == placeId then
			return name
		end
	end
	return nil
end

local WEAPON_PEOPLE: { [string]: string } =
	table.freeze({ Humans = "human", Elves = "elf", Dwarves = "dwarf", Orcs = "orc" })

-- People (WeaponDefs row.people) whose weapons a realm place favours, or nil outside the four single-people
-- realms (also nil in the combined place).
function PlaceConfig.weaponPeopleOf(placeId: any): string?
	local realm = PlaceConfig.realmOf(placeId)
	return if realm ~= nil then WEAPON_PEOPLE[realm] else nil
end

-- Destination of a hub gate from its two authored attributes: the place id only when it is the one
-- listed for that realm name, else nil.
function PlaceConfig.gateDestination(realm: any, placeId: any): number?
	if type(realm) ~= "string" or type(placeId) ~= "number" then
		return nil
	end
	return if PlaceConfig.realmOf(placeId) == realm then placeId else nil
end

-- Text shown on a gate prompt: its DisplayName attribute when that is a non-empty string, else the realm name.
function PlaceConfig.gateLabel(realmName: string, displayName: any): string
	return if type(displayName) == "string" and displayName ~= "" then displayName else realmName
end

function PlaceConfig.role(placeId: any, gameId: any): Role
	if gameId ~= PlaceConfig.UNIVERSE_ID then
		return "sandbox"
	end
	if placeId == PlaceConfig.HUB_PLACE_ID or placeId == PlaceConfig.LEGACY_HUB_PLACE_ID then
		return "hub"
	end
	if PlaceConfig.realmOf(placeId) ~= nil then
		return "realm"
	end
	return "sandbox"
end

-- What boots in this place: PlaceConfig.boot(game.PlaceId, game.GameId).
function PlaceConfig.boot(placeId: any, gameId: any): Boot
	return BOOT[PlaceConfig.role(placeId, gameId)]
end

-- Effective switch of the extraction-run slice: always on in a realm, never in the hub, and in the
-- sandbox only with ExpeditionConfig.ENABLED (false as shipped).
function PlaceConfig.runSliceEnabled(role: any, flag: any): boolean
	if role == "realm" then
		return true
	end
	if role == "hub" then
		return false
	end
	return flag == true
end

return PlaceConfig
