--!strict
-- Tests for src/shared/Eldoria/ArenaRules.luau (combat test corner) and the guards of its two scripts.
type Case = { name: string, run: (any) -> () }

local BOUNDS = { minX = -8000, maxX = 8000, minZ = -8000, maxZ = 8000 }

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
			assert(#m.ENEMIES == 17, "seventeen archetypes")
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
		name = "arena runs only in Studio, with the switch, in a place with map bounds",
		run = function(m)
			assert(m.isActive(true, true, BOUNDS))
			assert(not m.isActive(false, true, BOUNDS), "no Studio")
			assert(not m.isActive(true, nil, BOUNDS), "no switch")
			assert(not m.isActive(true, "true", BOUNDS), "switch is a strict boolean")
			assert(not m.isActive(true, true, nil), "no realm place")
		end,
	},
	{
		name = "arena travel accepts only enter and back",
		run = function(m)
			assert(m.isTravel("enter") and m.isTravel("back"), "both ways")
			assert(not m.isTravel("clear") and not m.isTravel(nil) and not m.isTravel({}), "others")
		end,
	},
	{
		name = "arena floor lies beside the map and far from every spot",
		run = function(m)
			local function nearestCorner(at: any, spot: any): number
				local dx = math.max(math.abs(spot.x - at.x) - m.HALF_SIZE, 0)
				local dz = math.max(math.abs(spot.z - at.z) - m.HALF_SIZE, 0)
				return math.sqrt(dx * dx + dz * dz)
			end
			local onBorder = { { x = 8000, z = 0 }, { x = -8000, z = 0 } }
			local at = m.pickCentre(BOUNDS, onBorder)
			assert(at.x - m.HALF_SIZE > BOUNDS.maxX, "east, outside the map")
			for _, spot in onBorder do
				assert(nearestCorner(at, spot) > 500, "too near")
			end
			-- A marker outside the map blocks that side.
			local outside = { { x = 8500, z = 0 } }
			local west = m.pickCentre(BOUNDS, outside)
			assert(west.x + m.HALF_SIZE < BOUNDS.minX, "the next side")
			assert(nearestCorner(west, outside[1]) > 500, "too near")
			local all =
				{ { x = 8700, z = 0 }, { x = -8700, z = 0 }, { x = 0, z = 8700 }, { x = 0, z = -8700 } }
			assert(m.pickCentre(BOUNDS, all) == nil, "no side free")
		end,
	},
	{
		name = "arena floor is above the terrain and knows who stands on it",
		run = function(m)
			assert(m.floorY({}) == m.CLEARANCE and m.floorY({ -40 }) == m.CLEARANCE, "no or low terrain")
			assert(m.floorY({ 10, 320, 5 }) == 320 + m.CLEARANCE, "highest sample")
			local site = { x = 8700, y = 150, z = 0 }
			assert(m.inside(site, 8700, 153, 0) and m.inside(site, 8790, 160, -90), "on the floor")
			assert(not m.inside(site, 8700, 20, 0), "below it")
			assert(not m.inside(site, 8000, 153, 0), "on the map")
		end,
	},
	{
		name = "arena scripts: Studio return first, switch and place before any instance, hidden panel",
		run = function(m)
			local studio = "if not RunService:IsStudio() then\n\treturn\nend\n"
			local server = m.io.read("src/server/EldoriaArenaServer.server.luau")
			local client = m.io.read("src/client/EldoriaArenaClient.client.luau")
			local function at(text: string, needle: string): number
				return assert(string.find(text, needle, 1, true), "missing: " .. needle) :: number
			end
			local guard = at(server, "not ArenaRules.isActive(")
			assert(at(server, studio) < at(server, "require("), "server: Studio check first")
			assert(at(client, studio) < at(client, "require("), "client: Studio check first")
			assert(guard < at(server, "Instance.new("), "server: guard before instances")
			assert(guard < at(server, ":Connect("), "server: guard before connections")
			assert(
				at(client, "WaitForChild(ArenaRules.REMOTE, 60)") < at(client, "Instance.new("),
				"client: remote first"
			)
			assert(
				at(client, "panel.Visible = false") < at(client, "CollectionService:AddTag(panel"),
				"starts hidden"
			)
			assert(
				at(server, "if root.Anchored") < at(server, "RealmWorld.hold("),
				"a held character is refused"
			)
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
