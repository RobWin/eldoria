--!strict
--[[
	Combat arena (docs/COMBAT-ARENA.md): the allowlists and the input validation, pure. Studio-only test place; this
	folder is mapped only by the generated arena project (scripts/build-arena.luau), never by default.project.json.
]]

local ArenaRules = {}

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
})
ArenaRules.ACTIONS = table.freeze({ "dummy", "clear" })
ArenaRules.MAX_ID_LENGTH = 32
ArenaRules.MIN_INTERVAL = 0.4 -- seconds between two requests of one player

ArenaRules.ATTRIBUTE = "EldoriaArena" -- ServerStorage
ArenaRules.REMOTE_RACE = "EldoriaArenaRace"
ArenaRules.REMOTE_ENEMY = "EldoriaArenaEnemy"

function ArenaRules.isRace(id: any): boolean
	return type(id) == "string"
		and #id <= ArenaRules.MAX_ID_LENGTH
		and table.find(ArenaRules.RACES, id) ~= nil
end

-- Enemy archetype, "dummy" or "clear".
function ArenaRules.isEnemyAction(id: any): boolean
	return type(id) == "string"
		and #id <= ArenaRules.MAX_ID_LENGTH
		and (table.find(ArenaRules.ENEMIES, id) ~= nil or table.find(ArenaRules.ACTIONS, id) ~= nil)
end

-- Studio, the arena switch and an unsaved place (PlaceId and GameId 0): a published place never runs the arena.
function ArenaRules.isActive(isStudio: any, switch: any, placeId: any, gameId: any): boolean
	return isStudio == true and switch == true and placeId == 0 and gameId == 0
end

-- Rate limit: true when the request at `now` is allowed after the last accepted one (nil = none yet).
function ArenaRules.allowed(last: number?, now: number): boolean
	return last == nil or now - last >= ArenaRules.MIN_INTERVAL
end

return table.freeze(ArenaRules)
