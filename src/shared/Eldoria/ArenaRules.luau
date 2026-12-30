--!strict
--[[
	Combat test corner (docs/COMBAT-ARENA.md): the allowlists, the input validation and the place of the platform, pure.
	Used only by EldoriaArenaServer and EldoriaArenaClient, which run only in Studio.
]]

local ArenaRules = {}

export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }
export type Spot = { x: number, z: number }
export type Site = { x: number, y: number, z: number } -- centre of the floor, y = its top

-- RaceData ids, in the order of the panel.
ArenaRules.RACES = table.freeze({ "Elf", "Human", "Orc", "Dwarf" })
-- Archetypes of the spawner of src/server/EldoriaServer.server.luau (testArchetypes) plus the two other actions.
ArenaRules.ENEMIES = table.freeze({
	"Goblin",
	"Kobold",
	"Bandit",
	"Wolf",
	"WildBoar",
	"Skeleton",
	"GiantRat",
	"OrcRaider",
	"DwarfOutlaw",
	"ElfRogue",
	"CaveTroll",
	"Minotaur",
	"Zombie",
	"SkeletonArcher",
	"OrcShaman",
	"ShadowCultist",
	"Necromancer",
	"AxeKnight",
})
ArenaRules.ACTIONS = table.freeze({ "dummy", "clear" })
ArenaRules.TRAVEL = table.freeze({ "enter", "back" })
ArenaRules.MAX_ID_LENGTH = 32
ArenaRules.MIN_INTERVAL = 0.4 -- seconds between two requests of one player

ArenaRules.ATTRIBUTE = "EldoriaArena" -- ServerStorage
ArenaRules.REMOTE = "EldoriaArenaRequest" -- (kind, id); kind = "race", "enemy" or "travel"

ArenaRules.HALF_SIZE = 100 -- the floor is a square of twice this, studs
ArenaRules.WALL_HEIGHT = 30
ArenaRules.MAP_GAP = 600 -- between the map border and the floor
ArenaRules.SPOT_DISTANCE = 500 -- every point of the floor is farther than this from every camp and marker
ArenaRules.CLEARANCE = 150 -- floor above the highest terrain sample below it

local function isListed(list: { string }, id: any): boolean
	return type(id) == "string" and #id <= ArenaRules.MAX_ID_LENGTH and table.find(list, id) ~= nil
end

function ArenaRules.isRace(id: any): boolean
	return isListed(ArenaRules.RACES, id)
end

-- Enemy archetype, "dummy" or "clear".
function ArenaRules.isEnemyAction(id: any): boolean
	return isListed(ArenaRules.ENEMIES, id) or isListed(ArenaRules.ACTIONS, id)
end

function ArenaRules.isTravel(id: any): boolean
	return isListed(ArenaRules.TRAVEL, id)
end

-- Studio, the arena switch and a place with map bounds (RealmWorld.mapBounds, nil outside the realm places).
function ArenaRules.isActive(isStudio: any, switch: any, bounds: any): boolean
	return isStudio == true and switch == true and bounds ~= nil
end

-- Rate limit: true when the request at `now` is allowed after the last accepted one (nil = none yet).
function ArenaRules.allowed(last: number?, now: number): boolean
	return last == nil or now - last >= ArenaRules.MIN_INTERVAL
end

-- Centre of the floor beside the map: the first side that keeps the distance to all spots. Nil = no side does.
function ArenaRules.pickCentre(bounds: Bounds, spots: { Spot }): Spot?
	local out = ArenaRules.MAP_GAP + ArenaRules.HALF_SIZE
	local midX, midZ = (bounds.minX + bounds.maxX) / 2, (bounds.minZ + bounds.maxZ) / 2
	local reach = ArenaRules.SPOT_DISTANCE + ArenaRules.HALF_SIZE * math.sqrt(2)
	for _, side in
		{
			{ x = bounds.maxX + out, z = midZ },
			{ x = bounds.minX - out, z = midZ },
			{ x = midX, z = bounds.maxZ + out },
			{ x = midX, z = bounds.minZ - out },
		}
	do
		local free = true
		for _, spot in spots do
			if math.sqrt((spot.x - side.x) ^ 2 + (spot.z - side.z) ^ 2) <= reach then
				free = false
				break
			end
		end
		if free then
			return side
		end
	end
	return nil
end

-- Top of the floor above the terrain heights found below it (none = no terrain there).
function ArenaRules.floorY(heights: { number }): number
	local highest = 0
	for _, height in heights do
		highest = math.max(highest, height)
	end
	return highest + ArenaRules.CLEARANCE
end

-- True for a position on or above the floor, inside the walls.
function ArenaRules.inside(site: Site, x: number, y: number, z: number): boolean
	return math.abs(x - site.x) <= ArenaRules.HALF_SIZE
		and math.abs(z - site.z) <= ArenaRules.HALF_SIZE
		and y >= site.y
		and y <= site.y + 200
end

return table.freeze(ArenaRules)
