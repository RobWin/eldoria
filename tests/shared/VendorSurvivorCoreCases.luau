--!strict
-- Guards the vendored SurvivorCore copy (provenance, license, count) and the permanent
-- SurvivorCore path: only vendor/SurvivorCore/src is mapped, SurvivorCore is the single inventory,
-- melee and enemy-AI authority (no feature flags), and persistence is read-only until #12.
-- Subject io: read, exists, countFiles, list (Luau files under a directory), decodeJson.
type Case = { name: string, run: (any) -> () }

local PIN = "a0133473e3ce93fc805c9faf872cb750df1e11f5"
local EXPECTED_SRC_FILES = 68

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local PERSISTENCE = "src/server/EldoriaPersistence.server.luau"
local CLIENT = "src/client/EldoriaCombat.client.luau"

local cases: { Case } = {
	{
		name = "vendor SurvivorCore LICENSE is MIT",
		run = function(io)
			local text = io.read("vendor/SurvivorCore/LICENSE")
			assert(string.find(text, "MIT License", 1, true), "missing MIT License heading")
			assert(
				string.find(text, "Permission is hereby granted, free of charge", 1, true),
				"missing MIT grant"
			)
			assert(string.find(text, "Samuel Lison", 1, true), "missing upstream copyright holder")
		end,
	},
	{
		name = "vendor SurvivorCore VENDORED.md records the pin",
		run = function(io)
			assert(string.find(io.read("vendor/SurvivorCore/VENDORED.md"), PIN, 1, true), "pin missing")
			assert(io.exists("vendor/SurvivorCore/PATCHES.md"), "PATCHES.md missing")
		end,
	},
	{
		name = "vendor SurvivorCore src file count matches recorded constant",
		run = function(io)
			local count = io.countFiles("vendor/SurvivorCore/src")
			assert(
				count == EXPECTED_SRC_FILES,
				string.format("src files %d ~= %d", count, EXPECTED_SRC_FILES)
			)
		end,
	},
	{
		-- ONLY vendor/SurvivorCore/src is mapped (as ReplicatedStorage.SurvivorCore), with the
		-- client folder and systems/ToolEquip excluded and no upstream Templates models.
		name = "vendor SurvivorCore is mapped only as src, without client, ToolEquip or Templates",
		run = function(io)
			local text = io.read("default.project.json")
			local project = io.decodeJson(text)
			local mapped = project.tree.ReplicatedStorage.SurvivorCore
			assert(
				mapped and mapped["$path"] == "vendor/SurvivorCore/src",
				"must map vendor/SurvivorCore/src"
			)
			local ignores = project.globIgnorePaths or {}
			local _, vendorRefs = string.gsub(text, "vendor/", "")
			assert(vendorRefs == 1 + #ignores, "unexpected extra vendor path in default.project.json")
			local ignored: { [string]: boolean } = {}
			for _, pattern in ipairs(ignores) do
				assert(
					string.sub(pattern, 1, 23) == "vendor/SurvivorCore/src",
					"ignore outside vendor src: " .. pattern
				)
				ignored[pattern] = true
			end
			assert(ignored["vendor/SurvivorCore/src/client/**"], "client modules must be excluded")
			assert(ignored["vendor/SurvivorCore/src/systems/ToolEquip.luau"], "ToolEquip must be excluded")
			assert(not string.find(text, "Templates", 1, true), "upstream Templates must not be mapped")
			assert(not string.find(text, "assets/", 1, true), "upstream assets must not be mapped")
		end,
	},
	{
		name = "SurvivorCore feature flags and their config module are gone",
		run = function(io)
			assert(
				not io.exists("src/shared/Eldoria/SurvivorCoreConfig.luau"),
				"SurvivorCoreConfig must be deleted"
			)
			for _, path in ipairs(io.list("src")) do
				local text = io.read(path)
				for _, needle in ipairs({
					"ENABLE_SURVIVORCORE",
					"SurvivorCoreConfig",
					"combatEnabled",
					"isCombatEnabled",
				}) do
					assert(not string.find(text, needle, 1, true), path .. " still references " .. needle)
				end
			end
		end,
	},
	{
		name = "SurvivorCore boot is unconditional and a failed start halts the server with error()",
		run = function(io)
			local server = io.read(SERVER)
			local _, portRefs = string.gsub(server, "EldoriaSurvivorCorePort", "")
			assert(portRefs == 1, "EldoriaServer must require the port exactly once")
			assert(
				string.find(
					server,
					"\nlocal SurvivorCorePort = require(script.Parent.EldoriaSurvivorCorePort)\n",
					1,
					true
				),
				"port must be required unconditionally at top level"
			)
			assert(
				string.find(server, "if not SurvivorCorePort.start() then\n\terror(", 1, true),
				"Port.start() failure must call error()"
			)
			assert(
				string.find(server, "if not SurvivorCorePort.startCombat() then\n\terror(", 1, true),
				"Port.startCombat() failure must call error()"
			)
			assert(
				not string.find(server, "if SurvivorCorePort then", 1, true),
				"no table-inventory fallback"
			)
			assert(not string.find(server, "combatActive", 1, true), "no combat state switch")
			-- The port requires vendor modules only inside Port.start(), never at module load.
			local port = io.read(PORT)
			local startAt = string.find(port, "function Port.start()", 1, true)
			local firstVendor = string.find(port, "require(root.", 1, true)
			assert(startAt and firstVendor and firstVendor > startAt, "vendor require outside Port.start")
			assert(
				not string.find(port, "SurvivorCore.start(", 1, true),
				"SurvivorCore.start() must never be called"
			)
			assert(not string.find(port, "ToolEquip", 1, true), "ToolEquip must not be required")
			-- No other runtime script reaches the vendored module tree.
			for _, path in ipairs(io.list("src")) do
				if path ~= PORT then
					local text = io.read(path)
					assert(
						not string.find(text, 'WaitForChild("SurvivorCore"', 1, true),
						path .. " reaches SurvivorCore"
					)
					assert(
						not string.find(text, "ReplicatedStorage.SurvivorCore", 1, true),
						path .. " reaches SurvivorCore"
					)
				end
			end
		end,
	},
	{
		name = "SurvivorCore combat boots only Mobs + Combat with the damage wrapper",
		run = function(io)
			local port = io.read(PORT)
			local startAt = string.find(port, "function Port.start()", 1, true)
			local combatAt = string.find(port, "function Port.startCombat()", 1, true)
			assert(startAt and combatAt and combatAt > startAt, "startCombat must follow Port.start")
			assert(string.find(port, "require(root.systems.Mobs)", combatAt, true), "Mobs not booted")
			assert(string.find(port, "require(root.systems.Combat)", combatAt, true), "Combat not booted")
			for _, system in ipairs({
				"Progression",
				"LootBags",
				"Movement",
				"Harvesting",
				"SurvivalConsequences",
				"Achievements",
				"Quests",
				"Crafting",
				"Trade",
			}) do
				assert(
					not string.find(port, "root.systems." .. system, 1, true),
					system .. " must not be booted"
				)
			end
			assert(not string.find(port, "require(root)", 1, true), "root module must not be required")
			assert(string.find(port, "mobs.damage = function", 1, true), "damage wrapper missing")
			assert(string.find(port, "LastDamagerUserId", 1, true), "loot attribution missing")
		end,
	},
	{
		name = "EldoriaServer has no own melee, enemy AI or enemy damage; every enemy is adopted",
		run = function(io)
			local server = io.read(SERVER)
			assert(
				not string.find(server, ".Activated", 1, true),
				"no Tool Activated handler in EldoriaServer"
			)
			assert(
				not string.find(server, ":MoveTo(", 1, true),
				"no Humanoid:MoveTo enemy AI in EldoriaServer"
			)
			assert(not string.find(server, ":TakeDamage(", 1, true), "no TakeDamage from EldoriaServer")
			assert(not string.find(server, "CooldownGate", 1, true), "swing cooldown belongs to SurvivorCore")
			for _, gone in ipairs({ "onToolAdded", "adoptedEnemies", "wanderTargets", "onCharacterAdded" }) do
				assert(not string.find(server, gone, 1, true), gone .. " must be deleted")
			end
			assert(
				string.find(
					server,
					'-- SurvivorCore Combat resolves the weapon def from _ItemId (vendor Combat.luau:80).\n\ttool:SetAttribute("_ItemId", itemId)',
					1,
					true
				),
				"_ItemId must be set unconditionally"
			)
			-- Adopt after parenting to Workspace, inside makeEnemy (covers all archetypes).
			local makeAt = string.find(server, "local function makeEnemy(config, position)", 1, true)
			local parentAt = string.find(server, "model.Parent = enemiesFolder", makeAt or 1, true)
			local adoptAt = string.find(
				server,
				"if not SurvivorCorePort.adoptEnemy(model, config) then\n\t\tmodel:Destroy()\n\t\treturn nil, true",
				1,
				true
			)
			local makeEnd = string.find(server, "\nend\n", makeAt or 1, true)
			assert(
				makeAt and parentAt and adoptAt and makeEnd and adoptAt > parentAt and adoptAt < makeEnd,
				"failed adoption must destroy the model inside makeEnemy after parenting"
			)
			assert(
				string.find(server, "if adoptFailed then\n", 1, true),
				"spawner must handle adoption failure"
			)
			assert(
				string.find(server, "disabledSpawns[i] = true", 1, true),
				"failed spawn index must be disabled"
			)
			assert(string.find(server, "not disabledSpawns[i]", 1, true), "disabled spawn must not retry")
			local _, templates = string.gsub(server, '\tTemplate = "', "")
			assert(templates == 14, "expected 14 enemy archetypes, found " .. templates)
			local _, spawns = string.gsub(server, "makeEnemy%(", "")
			assert(spawns == 2, "every enemy must be created through makeEnemy")
			-- Loot is granted once per death (Died guard kept).
			assert(
				string.find(server, "if looted then\n\t\t\treturn\n\t\tend\n\t\tlooted = true", 1, true),
				"Died guard"
			)
		end,
	},
	{
		name = "client melee input is always wired to CombatSwing",
		run = function(io)
			local client = io.read(CLIENT)
			assert(string.find(client, '"CombatSwing"', 1, true), "client must fire CombatSwing")
			assert(
				not string.find(client, "SurvivorCoreAdapter", 1, true),
				"client needs no flag adapter check"
			)
		end,
	},
	{
		name = "persistence is read-only: no write calls anywhere in src",
		run = function(io)
			for _, path in ipairs(io.list("src")) do
				local text = io.read(path)
				for _, call in ipairs({ "SetAsync", "UpdateAsync", "RemoveAsync" }) do
					assert(not string.find(text, call, 1, true), path .. " contains " .. call)
				end
			end
			local text = io.read(PERSISTENCE)
			assert(not string.find(text, "BindToClose", 1, true), "no shutdown save")
			assert(not string.find(text, "savePlayer", 1, true), "no save function")
			assert(not string.find(text, "PlayerRemoving", 1, true), "no save on leave")
			assert(string.find(text, "store:GetAsync(key(player))", 1, true), "read path must stay")
			assert(string.find(text, 'player:SetAttribute("HasSavedRace"', 1, true), "HasSavedRace must stay")
			assert(string.find(text, '"EldoriaPlayerData_v1"', 1, true), "DataStore key changed")
			assert(
				string.find(text, "SAVES ARE OFF until persistence v2 (#12)", 1, true),
				"saves-off notice missing"
			)
		end,
	},
	{
		name = "persistence waits (bounded) for all three bridges before loading the first player",
		run = function(io)
			local text = io.read(PERSISTENCE)
			local firstLoad = string.find(text, "Players.PlayerAdded:Connect(onPlayerAdded)", 1, true)
			assert(firstLoad, "PlayerAdded hook missing")
			for _, bridge in ipairs({ "EldoriaSetInventory", "EldoriaEquipTool", "EldoriaSetRace" }) do
				local at = string.find(
					text,
					'ServerStorage:WaitForChild("' .. bridge .. '", BRIDGE_TIMEOUT)',
					1,
					true
				)
				assert(at and at < firstLoad, bridge .. " must be awaited before the first onPlayerAdded")
			end
			assert(string.find(text, "local BRIDGE_TIMEOUT = 10\n", 1, true), "bridge waits must be bounded")
			assert(
				not string.find(text, "FindFirstChild(", 1, true),
				"bridges come from the waits, not lookups"
			)
		end,
	},
}

return cases
