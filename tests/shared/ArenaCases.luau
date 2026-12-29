--!strict
-- Tests for src/arena/shared/ArenaRules.luau (allowlists and validation of the combat arena).
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "arena accepts exactly the four RaceData ids",
		run = function(m)
			for _, id in { "Elf", "Human", "Orc", "Dwarf" } do
				assert(m.isRace(id), id)
			end
			assert(#m.RACES == 4, "four races")
			for _, bad in { "elf", "Troll", "", "Elf ", "Human" .. string.rep("x", 40) } do
				assert(not m.isRace(bad), "must reject " .. bad)
			end
			assert(
				not m.isRace(5) and not m.isRace(true) and not m.isRace({}) and not m.isRace(nil),
				"non-strings"
			)
		end,
	},
	{
		name = "arena accepts every archetype, dummy and clear, and nothing else",
		run = function(m)
			assert(#m.ENEMIES == 12, "twelve archetypes")
			for _, id in m.ENEMIES do
				assert(m.isEnemyAction(id), id)
			end
			assert(m.isEnemyAction("dummy") and m.isEnemyAction("clear"), "dummy and clear")
			for _, bad in { "attacker", "bandit", "Troll", "", "Goblin\0" } do
				assert(not m.isEnemyAction(bad), "must reject " .. bad)
			end
			assert(
				not m.isEnemyAction(nil) and not m.isEnemyAction(1) and not m.isEnemyAction({}),
				"non-strings"
			)
		end,
	},
	{
		name = "arena archetypes match the spawner of the server",
		run = function(m)
			local server = m.io.read("src/server/EldoriaServer.server.luau")
			local first = string.find(server, "local testArchetypes = {", 1, true)
			assert(first, "testArchetypes missing")
			local last = string.find(server, "\n\t}", first, true)
			local block = string.sub(server, first, last)
			local count = 0
			for name in string.gmatch(block, "\n\t\t(%w+) = [A-Z]+,") do
				count += 1
				assert(table.find(m.ENEMIES, name), "server archetype not in the arena list: " .. name)
			end
			assert(count == #m.ENEMIES, "arena list and server list differ in size")
		end,
	},
	{
		name = "arena runs only in Studio, with the switch, in an unsaved place",
		run = function(m)
			assert(m.isActive(true, true, 0, 0))
			assert(not m.isActive(false, true, 0, 0), "no Studio")
			assert(not m.isActive(true, nil, 0, 0), "no switch")
			assert(not m.isActive(true, "true", 0, 0), "switch is a strict boolean")
			assert(not m.isActive(true, true, 123, 0), "published place")
			assert(not m.isActive(true, true, 0, 456), "published universe")
		end,
	},
	{
		name = "arena rate limit allows the first request and spaces the next",
		run = function(m)
			assert(m.allowed(nil, 0))
			assert(not m.allowed(10, 10.1), "too fast")
			assert(m.allowed(10, 10.5))
		end,
	},
}

return cases
