--!strict
-- Guards enemy placement in the server: spawns land on Terrain, a spawn without ground is skipped and
-- retried quietly, and enemies that lost their body (husks) are destroyed and respawned instead of
-- being counted alive forever. Source-text assertions only; runtime behaviour is checked in Studio.
-- Subject io: read.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local cases: { Case } = {
	{
		name = "enemy spawn height comes from a Terrain-only downward ray that ignores water",
		run = function(io)
			local server = io.read(SERVER)
			assert(
				find(server, "groundRayParams.FilterType = Enum.RaycastFilterType.Include", 1),
				"ground ray must use an Include filter"
			)
			assert(
				find(server, "groundRayParams.FilterDescendantsInstances = { workspace.Terrain }", 1),
				"ground ray must only hit Terrain"
			)
			assert(find(server, "groundRayParams.IgnoreWater = true", 1), "ground ray must ignore water")
			local fnAt = find(server, "local function terrainGroundY(position)", 1)
			assert(fnAt, "terrainGroundY helper missing")
			assert(
				find(server, "Vector3.new(0, -2 * GROUND_RAY_TOP, 0)", fnAt),
				"ground ray must point straight down"
			)
			assert(
				find(server, "return hit and hit.Position.Y", fnAt),
				"terrainGroundY must return the hit height"
			)
		end,
	},
	{
		name = "makeEnemy reports missing ground before it builds anything and the spawner warns once",
		run = function(io)
			local server = io.read(SERVER)
			local makeAt = find(server, "local function makeEnemy(config, position, post)", 1)
			assert(makeAt, "makeEnemy missing")
			local noGroundAt = find(server, "return nil, false, true", makeAt)
			local creatureAt = find(server, "VisualAssets.GetCreature(", makeAt)
			assert(
				noGroundAt and creatureAt and noGroundAt < creatureAt,
				"no-ground return must come before the creature is built"
			)
			assert(
				find(server, "if noGround and not warnedNoGround[i] then", 1),
				"spawner must warn about missing ground only once per spawn"
			)
			assert(find(server, "warnedNoGround[i] = true", 1), "warning must be remembered per spawn index")
		end,
	},
	{
		name = "an enemy counts as alive only with parent, no Dead mark, root part and health",
		run = function(io)
			local server = io.read(SERVER)
			local fnAt = find(server, "local function isAliveEnemy(model)", 1)
			assert(fnAt, "isAliveEnemy missing")
			local fnEnd = find(server, "\nend\n", fnAt) or #server
			local body = string.sub(server, fnAt, fnEnd)
			assert(find(body, "model.Parent", 1), "alive check must test the parent")
			assert(find(body, 'GetAttribute("Dead")', 1), "alive check must honour the Dead mark")
			assert(find(body, '"HumanoidRootPart"', 1), "alive check must require the root part")
			assert(find(body, 'FindFirstChildOfClass("Humanoid")', 1), "alive check must require a Humanoid")
			assert(find(body, "humanoid.Health > 0", 1), "alive check must require health above zero")
		end,
	},
	{
		name = "a husk is destroyed before its spawn is rebuilt",
		run = function(io)
			local server = io.read(SERVER)
			local checkAt = find(server, "not isAliveEnemy(existing) then", 1)
			assert(checkAt, "spawner must test isAliveEnemy")
			local destroyAt = find(server, "existing:Destroy()", checkAt)
			local rebuildAt = find(server, "makeEnemy(def[1], def[2])", checkAt)
			assert(
				destroyAt and rebuildAt and destroyAt < rebuildAt,
				"husk must be destroyed before the spawn is rebuilt"
			)
		end,
	},
	{
		name = "enemy creation invariants stay: one makeEnemy, adopted after parenting",
		run = function(io)
			local server = io.read(SERVER)
			local _, calls = string.gsub(server, "makeEnemy%(", "")
			-- Definition, Greenvale spawner and realm camp director, Studio-only test enemies (TestPickerCases).
			assert(
				calls == 4,
				"every enemy must be created through makeEnemy (found " .. calls .. " occurrences)"
			)
			local makeAt = find(server, "local function makeEnemy(config, position, post)", 1)
			local parentAt = makeAt and find(server, "model.Parent = enemiesFolder", makeAt)
			local adoptAt = find(
				server,
				"if not SurvivorCorePort.adoptEnemy(model, config, post) then\n\t\tmodel:Destroy()\n\t\treturn nil, true",
				1
			)
			assert(
				parentAt and adoptAt and adoptAt > parentAt,
				"enemies must be adopted after they are parented"
			)
		end,
	},
}

return cases
