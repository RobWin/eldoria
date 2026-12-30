--!strict
-- Guards the adopted SurvivorCore code (MIT attribution kept) and the permanent
-- SurvivorCore path: only src/shared/SurvivorCore is mapped, SurvivorCore is the single inventory,
-- melee and enemy-AI authority (no feature flags), and persistence is read-only until #12.
-- Subject io: read, exists, countFiles, list (Luau files, skips SurvivorCore), listAll (no skip), decodeJson.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local PERSISTENCE = "src/server/EldoriaPersistence.server.luau"
local LOAD_GATE = "src/server/PlayerLoadGate.luau"
local CLIENT = "src/client/EldoriaCombat.client.luau"

-- Pure scanner: unique numeric asset ids in a source text (digit runs only, so engine paths such as
-- rbxasset:// and placeholders such as <id>, ... or %d+ are not flagged).
local function scanAssetIds(text: string): { string }
	local found: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(id: string)
		if not seen[id] then
			seen[id] = true
			table.insert(found, id)
		end
	end
	for id in string.gmatch(text, "rbxassetid://(%d+)") do
		add(id)
	end
	for id in string.gmatch(text, 'rbxthumb://[^"\n]*id=(%d+)') do
		add(id)
	end
	for id in string.gmatch(text, "fromAssetId%(%s*(%d+)") do
		add(id)
	end
	for id in string.gmatch(text, "Id%s*=%s*(%d%d%d%d%d+)") do
		add(id)
	end
	for line in string.gmatch(text, "[^\n]+") do
		if string.find(string.lower(line), "asset", 1, true) then
			for id in string.gmatch(line, "[?&]id=(%d+)") do
				add(id)
			end
		end
	end
	return found
end

-- Persistence write calls are forbidden everywhere in src except the adopted, modified, unwired ProfileStore file
-- (ADR-0019). Exact path compare on purpose: no glob, prefix or suffix is exempt.
local WRITE_CALLS = { "SetAsync", "UpdateAsync", "RemoveAsync" }
local WRITE_ALLOWED_PATH = "src/server/ProfileStore.luau"
local PROFILE_STORE_NAME = "ProfileStore"
local function findForbiddenWrite(path: string, text: string, allowedPath: string?): string?
	if path == (allowedPath or WRITE_ALLOWED_PATH) then
		return nil
	end
	for _, call in ipairs(WRITE_CALLS) do
		if string.find(text, call, 1, true) then
			return call
		end
	end
	return nil
end

local cases: { Case } = {
	{
		name = "SurvivorCore MIT notice is kept in the init.luau header and LICENSES/",
		run = function(io)
			local text = io.read("src/shared/SurvivorCore/init.luau")
			local header = string.sub(text, 1, 3000)
			for _, text2 in ipairs({ header, io.read("LICENSES/SurvivorCore-MIT.txt") }) do
				assert(string.find(text2, "MIT License", 1, true), "missing MIT License heading")
				assert(
					string.find(text2, "Permission is hereby granted, free of charge", 1, true),
					"missing MIT grant"
				)
				assert(
					string.find(
						text2,
						"The above copyright notice and this permission notice shall be included in all",
						1,
						true
					),
					"missing notice-inclusion clause"
				)
				assert(string.find(text2, "Samuel Lison", 1, true), "missing upstream copyright holder")
			end
		end,
	},
	{
		-- ONLY src/shared/SurvivorCore is mapped (as ReplicatedStorage.SurvivorCore), with the
		-- client folder and systems/ToolEquip excluded and no upstream Templates models.
		name = "SurvivorCore is mapped only as src, without client, ToolEquip or Templates",
		run = function(io)
			local text = io.read("default.project.json")
			local project = io.decodeJson(text)
			local mapped = project.tree.ReplicatedStorage.SurvivorCore
			assert(
				mapped and mapped["$path"] == "src/shared/SurvivorCore",
				"must map src/shared/SurvivorCore"
			)
			local ignores = project.globIgnorePaths or {}
			local _, vendorRefs = string.gsub(text, "src/shared/SurvivorCore", "")
			assert(vendorRefs == 1 + #ignores, "unexpected extra SurvivorCore path in default.project.json")
			local ignored: { [string]: boolean } = {}
			for _, pattern in ipairs(ignores) do
				assert(
					string.sub(pattern, 1, 23) == "src/shared/SurvivorCore",
					"ignore outside SurvivorCore src: " .. pattern
				)
				ignored[pattern] = true
			end
			assert(ignored["src/shared/SurvivorCore/client/**"], "client modules must be excluded")
			assert(ignored["src/shared/SurvivorCore/systems/ToolEquip.luau"], "ToolEquip must be excluded")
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
			-- The port requires SurvivorCore modules only inside Port.start(), never at module load.
			local port = io.read(PORT)
			local startAt = string.find(port, "function Port.start(", 1, true)
			local firstVendor = string.find(port, "require(root.", 1, true)
			assert(
				startAt and firstVendor and firstVendor > startAt,
				"SurvivorCore require outside Port.start"
			)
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
			local startAt = string.find(port, "function Port.start(", 1, true)
			local combatAt = string.find(port, "function Port.startCombat()", 1, true)
			assert(startAt and combatAt and combatAt > startAt, "startCombat must follow Port.start")
			assert(string.find(port, "require(root.systems.Mobs)", combatAt, true), "Mobs not booted")
			assert(string.find(port, "require(root.systems.Combat)", combatAt, true), "Combat not booted")
			-- Quests is booted only inside Port.startQuests (see the Layer 4B case); Movement only
			-- inside Port.startMovement (see the Layer 6 case, which replaced the former ban).
			for _, system in ipairs({
				"LootBags",
				"SurvivalConsequences",
				"Trade",
			}) do
				assert(
					not string.find(port, "root.systems." .. system, 1, true),
					system .. " must not be booted"
				)
			end
			-- Progression and Achievements are required only inside Port.startProgression.
			local progAt = string.find(port, "function Port.startProgression(onUnlocked)", 1, true)
			local progEnd = string.find(port, "\nend\n", progAt or 1, true)
			assert(progAt and progEnd, "Port.startProgression missing")
			for _, system in ipairs({ "Progression", "Achievements" }) do
				local needle = "root.systems." .. system
				local at = string.find(port, needle, 1, true)
				assert(at and at > progAt and at < progEnd, system .. " required outside startProgression")
				local pattern = string.gsub(needle, "%.", "%%.")
				local _, n = string.gsub(port, pattern, "")
				assert(n == 1, system .. " must be required exactly once")
			end
			assert(not string.find(port, "require(root)", 1, true), "root module must not be required")
			-- The wrapper logic is the pure, idempotent Adapter.wrapDamage (double-wrap guard).
			assert(
				string.find(
					port,
					"mobs.damage = Adapter.wrapDamage(mobs.damage, damageProbe)",
					combatAt,
					true
				),
				"damage wrapper must go through Adapter.wrapDamage"
			)
			local _, assigns = string.gsub(port, "mobs%.damage = ", "")
			assert(assigns == 1, "Mobs.damage must be assigned exactly once")
			assert(not string.find(port, "mobs.damage = function", 1, true), "no inline wrapper")
			assert(string.find(port, "LastDamagerUserId", 1, true), "loot attribution missing")
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			assert(
				string.find(adapter, "if wrappedDamage[rawDamage] then\n\t\treturn rawDamage", 1, true),
				"wrapDamage double-wrap guard missing"
			)
		end,
	},
	{
		name = "InventoryProtocol stays pure (no require, no Instances, no services)",
		run = function(io)
			local text = io.read("src/shared/Eldoria/InventoryProtocol.luau")
			for _, word in { "require(", "Instance.new", "game:", "GetService", "script.Parent" } do
				assert(not string.find(text, word, 1, true), "InventoryProtocol must not use " .. word)
			end
		end,
	},
	{
		name = "SurvivorCore inventory remotes are destroyed after Inventory.start (no SurvivorCore patch)",
		run = function(io)
			local vendor = io.read("src/shared/SurvivorCore/systems/Inventory.luau")
			local wireAt = string.find(vendor, "local function wireRemotes()", 1, true)
			local wireEnd = string.find(vendor, "\nend\n", wireAt or 1, true)
			assert(wireAt and wireEnd, "SurvivorCore wireRemotes not found")
			local body = string.sub(vendor, wireAt, wireEnd)
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			local listAt = string.find(adapter, "Adapter.DISABLED_INVENTORY_REMOTES = {", 1, true)
			local listEnd = string.find(adapter, "\n}\n", listAt or 1, true)
			assert(listAt and listEnd, "DISABLED_INVENTORY_REMOTES missing")
			local list = string.sub(adapter, listAt, listEnd)
			local wired, listed = 0, 0
			for name in string.gmatch(body, 'Remotes%.event%("([%w_]+)"%)') do
				wired += 1
				assert(string.find(list, '"' .. name .. '"', 1, true), "remote not disabled: " .. name)
			end
			for _ in string.gmatch(list, '"([%w_]+)"') do
				listed += 1
			end
			assert(wired == 8 and listed == wired, string.format("wired %d, listed %d", wired, listed))
			local port = io.read(PORT)
			local startAt = string.find(port, "inventory.start()", 1, true)
			local loopAt =
				string.find(port, "for _, name in ipairs(Adapter.DISABLED_INVENTORY_REMOTES) do", 1, true)
			local destroyAt = string.find(port, "remote:Destroy()", loopAt or 1, true)
			local combatAt = string.find(port, "function Port.startCombat()", 1, true)
			assert(
				startAt and loopAt and destroyAt and combatAt and startAt < loopAt and destroyAt < combatAt,
				"remotes must be destroyed inside Port.start after inventory.start()"
			)
		end,
	},
	{
		name = "SurvivorCore crafting is booted without the SurvivorCore start, remote or recipe value",
		run = function(io)
			local port = io.read(PORT)
			local craftAt = string.find(port, "function Port.startCrafting()", 1, true)
			local combatAt = string.find(port, "function Port.startCombat()", 1, true)
			assert(craftAt and combatAt and craftAt > combatAt, "startCrafting must follow startCombat")
			assert(
				string.find(port, "require(root.systems.Crafting)", craftAt, true),
				"Crafting not required in startCrafting"
			)
			local firstRequire = string.find(port, "require(root.systems.Crafting)", 1, true)
			assert(firstRequire and firstRequire > craftAt, "Crafting required outside startCrafting")
			assert(string.find(port, "Registries.Recipes.register(def)", craftAt, true), "no registration")
			assert(string.find(port, "return false", craftAt, true), "boot failure must return false")
			assert(
				not string.find(port, "Crafting.start(", 1, true),
				"SurvivorCore Crafting.start must not run"
			)
			assert(
				not string.find(port, "crafting.start(", 1, true),
				"SurvivorCore Crafting.start must not run"
			)
			-- The two client-visible SurvivorCore objects may only appear inside absence assertions.
			for line in string.gmatch(port, "[^\n]+") do
				if string.find(line, "CraftRecipe", 1, true) or string.find(line, "RecipeData", 1, true) then
					assert(
						string.find(line, "FindFirstChild", 1, true),
						"SurvivorCore craft object used: " .. line
					)
				end
			end
			assert(string.find(port, "function Port.craft(player, recipeId)", 1, true), "Port.craft missing")
			local canAt = string.find(port, "Crafting.canCraft(player, recipeId)", craftAt, true)
			local craftCall = string.find(port, "Crafting.craft(player, recipeId)", craftAt, true)
			assert(canAt and craftCall and canAt < craftCall, "canCraft must precede craft")

			local server = io.read(SERVER)
			local startAt =
				string.find(server, "if not SurvivorCorePort.startCrafting() then\n\terror(", 1, true)
			local combatBoot = string.find(server, "if not SurvivorCorePort.startCombat() then", 1, true)
			assert(startAt and combatBoot and startAt > combatBoot, "server must halt if crafting fails")
			assert(string.find(server, "SurvivorCorePort.craft(", 1, true), "server must call Port.craft")
			assert(not string.find(server, "hasIngredients", 1, true), "hasIngredients must be deleted")
			assert(not string.find(server, "ItemData.Recipes[", 1, true), "no own recipe lookup")

			local vendor = io.read("src/shared/SurvivorCore/systems/Crafting.luau")
			for _, field in ipairs({ "recipe.station", "ing.item", "ing.count", "output.item" }) do
				assert(string.find(vendor, field, 1, true), "SurvivorCore Crafting no longer reads " .. field)
			end
		end,
	},
	{
		name = "SurvivorCore harvesting is booted inside startHarvesting, prompt only, nodes never destroyed",
		run = function(io)
			local port = io.read(PORT)
			local harvestAt = string.find(port, "function Port.startHarvesting()", 1, true)
			local craftAt = string.find(port, "function Port.startCrafting()", 1, true)
			assert(harvestAt and craftAt and harvestAt > craftAt, "startHarvesting must follow startCrafting")
			local firstRequire = string.find(port, "require(root.systems.Harvesting)", 1, true)
			assert(firstRequire and firstRequire > harvestAt, "Harvesting required outside startHarvesting")
			assert(not string.find(port, "root.components", 1, true), "root.components must not be required")
			assert(not string.find(port, "Gatherable.", 1, true), "Gatherable component must not be used")
			assert(not string.find(port, "require(root)", 1, true), "root module must not be required")
			assert(string.find(port, "harvesting.start()", harvestAt, true), "Harvesting.start missing")
			assert(string.find(port, 'Config.override("Harvesting"', harvestAt, true), "config delta")
			-- HarvestSwing may only appear in the destroy / absence lines.
			for line in string.gmatch(port, "[^\n]+") do
				if string.find(line, "HarvestSwing", 1, true) then
					assert(
						string.find(line, "FindFirstChild", 1, true),
						"HarvestSwing used outside destroy/absence: " .. line
					)
				end
			end
			assert(string.find(port, "swing:Destroy()", harvestAt, true), "HarvestSwing must be destroyed")
			assert(string.find(port, '"prompt"', harvestAt, true), "harvest must use the prompt mode")
			assert(not string.find(port, '"tool"', harvestAt, true), "no tool mode")
			assert(string.find(port, "return false", harvestAt, true), "boot failure must return false")

			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			assert(
				string.find(adapter, "_DestroyOnDeplete = false", 1, true),
				"_DestroyOnDeplete not stamped"
			)
			assert(not string.find(adapter, "toolType =", 1, true), "no tool type mapping")

			local server = io.read(SERVER)
			assert(
				string.find(server, "if not SurvivorCorePort.startHarvesting() then\n\terror(", 1, true),
				"server must halt if harvesting fails"
			)
			assert(string.find(server, "SurvivorCorePort.harvest(", 1, true), "server must call Port.harvest")
			assert(string.find(server, "SurvivorCorePort.adoptNode(", 1, true), "server must adopt nodes")
			local nodeService = io.read("src/server/ResourceNodeService.luau")
			assert(
				string.find(nodeService, 'node:SetAttribute("_HP", 1)', 1, true),
				"the respawn must reset _HP"
			)
			assert(not string.find(server, "Depleted", 1, true), "Depleted attribute logic must be gone")
			assert(not string.find(server, "Remotes.HarvestSwing", 1, true), "no swing remote use")

			local vendor = io.read("src/shared/SurvivorCore/systems/Harvesting.luau")
			for _, field in ipairs({
				'"_ItemId"',
				'"_YieldMin"',
				'"_YieldMax"',
				'"_HP"',
				'"_DestroyOnDeplete"',
				'GATHERABLE_TAG = "Gatherable"',
				"tryHarvest(node: Instance, player: Player, mode: string)",
			}) do
				assert(
					string.find(vendor, field, 1, true),
					"SurvivorCore Harvesting no longer reads " .. field
				)
			end
			assert(
				io.exists("src/client/EldoriaHarvest.client.luau"),
				"client HarvestResult listener missing"
			)
		end,
	},
	{
		name = "SurvivorCore progression boots defs first, both starts, toasts off, Notify destroyed",
		run = function(io)
			local port = io.read(PORT)
			local progAt = string.find(port, "function Port.startProgression(onUnlocked)", 1, true)
			local harvestAt = string.find(port, "function Port.startHarvesting()", 1, true)
			local progEnd = string.find(port, "\nend\n", progAt or 1, true)
			assert(progAt and harvestAt and progEnd, "startProgression missing")
			local body = string.sub(port, progAt, progEnd)
			local function at(needle: string): number
				local pos = string.find(body, needle, 1, true)
				assert(pos, "startProgression lacks " .. needle)
				return pos :: number
			end
			assert(at("harvestingStarted") < at("pcall("), "startProgression must require the earlier layers")
			local override = at('Config.override("Achievements", Adapter.ACHIEVEMENTS_CONFIG)')
			local validate = at("Adapter.toAchievementDefs(AchievementDefs.Defs, vocab)")
			local rejectFail = at('error("achievements rejected: "')
			local register = at("Registries.Achievements.register(def)")
			local hook = at('hooks.on("achievement:unlocked", function(ctx)')
			local progStart = at("progression.start()")
			local achStart = at("achievements.start()")
			local destroy = at("toast:Destroy()")
			local absent = at('assert(not (remotes and remotes:FindFirstChild("Notify"))')
			assert(override < register, "Toasts override must precede registration")
			assert(
				validate < rejectFail and rejectFail < register,
				"strict validation must gate registration"
			)
			assert(register < progStart and register < achStart, "defs must be registered before start")
			assert(hook < achStart, "unlock hook must be wired before Achievements.start")
			assert(progStart < achStart, "Progression.start must run (Achievements only subscribes)")
			assert(achStart < destroy and destroy < absent, "Notify must be destroyed after start")
			assert(at("return false") > 0, "boot failure must return false")
			-- No SurvivorCore Notify bridge: Notify only appears in the destroy / absence lines.
			for line in string.gmatch(port, "[^\n]+") do
				if string.find(line, '"Notify"', 1, true) then
					assert(string.find(line, "FindFirstChild", 1, true), "SurvivorCore Notify used: " .. line)
				end
			end
			assert(not string.find(port, "FireClient", 1, true), "port must not fire clients")
			assert(not string.find(port, "AchievementData", 1, true), "no SurvivorCore AchievementData use")
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			assert(
				string.find(adapter, "Adapter.ACHIEVEMENTS_CONFIG = { Toasts = false }", 1, true),
				"Toasts must be off"
			)

			local server = io.read(SERVER)
			local harvestBoot = string.find(server, "if not SurvivorCorePort.startHarvesting() then", 1, true)
			local notifyAt = string.find(server, "local function notify(player, message, color)", 1, true)
			local progBoot =
				string.find(server, "not SurvivorCorePort.startProgression(function(player, def)", 1, true)
			assert(harvestBoot and notifyAt and progBoot, "progression boot missing")
			assert(
				progBoot > harvestBoot and progBoot > notifyAt,
				"progression boots after harvesting and notify"
			)
			local thenAt = string.find(server, "then\n\terror(", progBoot, true)
			local nextStatement = string.find(server, "\nend\n", progBoot, true)
			assert(thenAt and nextStatement and thenAt < nextStatement, "server must error() on boot failure")
			assert(
				string.find(server, 'notify(player, "Achievement unlocked: "', progBoot, true),
				"unlock must use Eldoria notify"
			)

			-- item:use is emitted only after a successful removal: once in the food path (every effect after it
			-- inside the branch), once when a healing item completes (HealingService) and once after a repair.
			assert(
				string.find(
					server,
					"\t\tif removeItem(player, itemId, 1) then\n"
						.. "\t\t\t-- Progression counts uses only for a consumed item (after the successful removal).\n"
						.. "\t\t\tSurvivorCorePort.itemUsed(player, itemId)\n",
					1,
					true
				),
				"item:use must follow a successful removal"
			)
			local _, uses = string.gsub(server, "SurvivorCorePort%.itemUsed%(", "")
			assert(uses == 3, "itemUsed: the food path, the completed healing item and the repair kit")
			local usedAt = string.find(port, "function Port.itemUsed(player, itemId)", 1, true)
			local usedEnd = string.find(port, "\nend\n", usedAt or 1, true)
			assert(usedAt and usedEnd, "Port.itemUsed missing")
			local used = string.sub(port, usedAt, usedEnd)
			assert(string.find(used, 'Hooks.run("item:use"', 1, true), "item:use hook")
			assert(
				string.find(used, 'EventBridge.fire("item:use", player, { itemId = itemId })', 1, true),
				"bus"
			)
			-- Kills, crafts and gathers already come from SurvivorCore systems: no Eldoria re-emit.
			for _, event in ipairs({ "mob:died", "craft:end", "gather:hit" }) do
				assert(not string.find(server, event, 1, true), "server must not emit " .. event)
				assert(not string.find(port, '"' .. event .. '"', 1, true), "port must not emit " .. event)
			end
			local vendorProg = io.read("src/shared/SurvivorCore/systems/Progression.luau")
			for _, mapping in ipairs({
				'resolvers["gather:hit"]',
				'resolvers["craft:end"]',
				'resolvers["mob:died"]',
				'resolvers["item:use"]',
				'local ids = { kind .. "s_total" }',
			}) do
				assert(
					string.find(vendorProg, mapping, 1, true),
					"SurvivorCore Progression changed: " .. mapping
				)
			end
			local vendorAch = io.read("src/shared/SurvivorCore/systems/Achievements.luau")
			assert(
				string.find(vendorAch, 'Remotes.event("Notify") -- eager', 1, true),
				"SurvivorCore Achievements remote set changed"
			)
			local _, vendorRemotes = string.gsub(vendorAch, "Remotes%.event%(", "")
			assert(vendorRemotes == 2, "SurvivorCore Achievements must create only Notify")
			assert(
				string.find(
					io.read("src/shared/SurvivorCore/shared/AchievementData.luau"),
					'AchievementData.STATE_ATTR = "AchievementState"',
					1,
					true
				),
				"SurvivorCore state attribute renamed"
			)
			assert(
				string.find(
					io.read("src/shared/Eldoria/AchievementDefs.luau"),
					'AchievementDefs.STATE_ATTR = "AchievementState"',
					1,
					true
				),
				"Eldoria state attribute name"
			)
		end,
	},
	{
		name = "Adapter.ENEMY_TEMPLATES equals the enemy archetype templates in EldoriaServer",
		run = function(io)
			local server = io.read(SERVER)
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			local listAt = string.find(adapter, "Adapter.ENEMY_TEMPLATES = {", 1, true)
			local listEnd = string.find(adapter, "\n}\n", listAt or 1, true)
			assert(listAt and listEnd, "ENEMY_TEMPLATES missing")
			local list = string.sub(adapter, listAt, listEnd)
			local listed: { [string]: boolean } = {}
			local nListed = 0
			for name in string.gmatch(list, '"([%w_]+)"') do
				listed[name] = true
				nListed += 1
			end
			local nServer = 0
			for name in string.gmatch(server, '\tTemplate = "([%w_]+)"') do
				nServer += 1
				assert(listed[name], "template not in ENEMY_TEMPLATES: " .. name)
			end
			assert(
				nServer == 25 and nListed == nServer,
				string.format("server %d, listed %d", nServer, nListed)
			)
		end,
	},
	{
		name = "starter kit is a top-up re-run after every Port.replace; missing templates warn once",
		run = function(io)
			local server = io.read(SERVER)
			assert(
				string.find(server, "topUp = Adapter.starterTopUp", 1, true)
					and string.find(
						server,
						"StarterKit.apply(starterPort(player), starterConfig, true)",
						1,
						true
					),
				"starter kit must use the pure top-up"
			)
			for _, id in ipairs({ "OldSword", "StoneAxe", "StonePickaxe" }) do
				assert(
					not string.find(server, 'addItem(player, "' .. id .. '", 1)', 1, true),
					id .. " must not be added unconditionally"
				)
			end
			local _, replaces = string.gsub(server, "SurvivorCorePort%.replace%(", "")
			assert(replaces == 1, "Port.replace must only be called from replaceInventory")
			local helperAt =
				string.find(server, "local function replaceInventory(player, v1Inventory)", 1, true)
			local helperEnd = string.find(server, "\nend\n", helperAt or 1, true)
			assert(helperAt and helperEnd, "replaceInventory missing")
			local helper = string.sub(server, helperAt, helperEnd)
			assert(
				string.find(
					helper,
					"if starterKitGranted[player.UserId] then\n\t\ttopUpStarterKit(player)",
					1,
					true
				),
				"top-up must re-run after Port.replace"
			)
			assert(
				string.find(server, "if not warnedMissingTemplates[templateName] then", 1, true),
				"missing template warning must be once per name"
			)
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
			local makeAt = string.find(server, "local function makeEnemy(config, position, post)", 1, true)
			local parentAt = string.find(server, "model.Parent = enemiesFolder", makeAt or 1, true)
			local adoptAt = string.find(
				server,
				"if not SurvivorCorePort.adoptEnemy(model, config, post) then\n\t\tmodel:Destroy()\n\t\treturn nil, true",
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
			assert(templates == 25, "expected 25 enemy archetypes, found " .. templates)
			local _, spawns = string.gsub(server, "makeEnemy%(", "")
			-- Definition, Greenvale spawner and realm camp director, Studio-only test enemies (TestPickerCases).
			assert(spawns == 4, "every enemy must be created through makeEnemy")
			-- Loot is granted once per death (Died guard kept).
			assert(
				string.find(server, "if looted then\n\t\t\treturn\n\t\tend\n\t\tlooted = true", 1, true),
				"Died guard"
			)
		end,
	},
	{
		name = "Layer 4A inventory sync: one inventory:changed listener, deferred, replace-suppressed",
		run = function(io)
			local port = io.read(PORT)
			-- The SurvivorCore seam exists as read (Hooks-only, Hooks.run task.spawns each listener).
			local vendorInv = io.read("src/shared/SurvivorCore/systems/Inventory.luau")
			assert(
				string.find(vendorInv, 'Hooks.run("inventory:changed", payload)', 1, true),
				"SurvivorCore inventory:changed seam moved"
			)
			assert(
				string.find(
					io.read("src/shared/SurvivorCore/foundation/Hooks.luau"),
					"task.spawn(cb, ...)",
					1,
					true
				),
				"SurvivorCore Hooks.run no longer task.spawns listeners"
			)
			-- Exactly one subscription, inside Port.onInventoryChanged, guarded against re-registration.
			local _, subs = string.gsub(port, 'on%("inventory:changed"', "")
			assert(subs == 1, "exactly one inventory:changed subscription, got " .. subs)
			local fnAt = string.find(port, "function Port.onInventoryChanged(callback)", 1, true)
			local subAt = string.find(port, 'hooks.on("inventory:changed"', 1, true)
			local fnEnd = fnAt and string.find(port, "\nend\n", fnAt, true)
			assert(
				fnAt and subAt and fnEnd and subAt > fnAt and subAt < fnEnd,
				"subscription outside onInventoryChanged"
			)
			local fn = string.sub(port, fnAt, fnEnd)
			assert(
				string.find(
					fn,
					'if inventorySync ~= nil or not started or type(callback) ~= "function" then',
					1,
					true
				),
				"onInventoryChanged must refuse a second registration and run only after Port.start"
			)
			assert(string.find(fn, "task.defer(fn)", 1, true), "flush must be deferred")
			assert(
				string.find(fn, "Adapter.newInventorySync(", 1, true),
				"must use the tested sync state machine"
			)
			assert(string.find(fn, "sync.changed(player)", 1, true), "listener must only mark dirty")
			assert(not string.find(fn, "callback(", 1, true), "listener must not push directly")
			assert(
				string.find(fn, "if not hasInventory(player) or player.Parent == nil then", 1, true),
				"players without an inventory must be skipped"
			)
			-- Replace suppression and cleanup.
			local replaceAt = string.find(port, "function Port.replace(player, v1Inventory)", 1, true)
			local replaceEnd = replaceAt and string.find(port, "\nend\n", replaceAt, true)
			assert(replaceAt and replaceEnd, "Port.replace missing")
			local replace = string.sub(port, replaceAt, replaceEnd)
			local beginAt = string.find(replace, "inventorySync.beginReplace(player)", 1, true)
			local bodyAt = string.find(replace, "pcall(replaceBody, player, v1Inventory)", 1, true)
			local endAt = string.find(replace, "inventorySync.endReplace(player)", 1, true)
			assert(
				beginAt and bodyAt and endAt and beginAt < bodyAt and bodyAt < endAt,
				"replace must be suppressed"
			)
			local forgetAt = string.find(port, "function Port.forget(player)", 1, true)
			local forgetEnd = forgetAt and string.find(port, "\nend\n", forgetAt, true)
			assert(
				forgetAt
					and string.find(
						string.sub(port, forgetAt, forgetEnd),
						"inventorySync.forget(player)",
						1,
						true
					),
				"Port.forget must drop the sync state"
			)

			-- EldoriaServer wires exactly one callback into its existing syncInventory, halts on failure.
			local server = io.read(SERVER)
			local _, regs = string.gsub(server, "SurvivorCorePort%.onInventoryChanged%(", "")
			assert(regs == 1, "EldoriaServer must register exactly one inventory sync callback")
			local regAt = string.find(
				server,
				"not SurvivorCorePort.onInventoryChanged(function(player, projection)",
				1,
				true
			)
			local syncAt = string.find(server, "local function syncInventory(player", 1, true)
			local startAt = string.find(server, "if not SurvivorCorePort.start() then", 1, true)
			assert(regAt and syncAt and startAt and startAt < syncAt and syncAt < regAt, "registration order")
			local regEnd = string.find(server, "\nend\n", regAt, true)
			local reg = string.sub(server, regAt, regEnd)
			assert(string.find(reg, "syncInventory(player)", 1, true), "callback must reuse syncInventory")
			assert(not string.find(reg, "FireClient", 1, true), "no second client sync path")
			assert(string.find(reg, "error(", 1, true), "failed registration must call error()")
			local _, fires = string.gsub(server, "Remotes%.SyncInventory:FireClient%(", "")
			assert(fires == 1, "SyncInventory must be fired from syncInventory only")
			local syncEnd = string.find(server, "\nend\n", syncAt, true)
			local syncFn = string.sub(server, syncAt, syncEnd)
			assert(
				string.find(syncFn, "SurvivorCorePort.notePushed(player, inv)", 1, true),
				"syncInventory must record the pushed projection"
			)
			-- Only the capture of a leaving realm player comes between: it still reads the port (ADR 0024).
			local leave = string.find(
				server,
				"\tinventories[player] = nil\n\tif expeditionWorld ~= nil then\n"
					.. "\t\texpeditionWorld.captureLeave(player) -- still needs the ledger and the worn pieces\n\tend\n"
					.. "\tSurvivorCorePort.forget(player)",
				1,
				true
			)
			assert(leave, "PlayerRemoving must forget the player in the port")
		end,
	},
	{
		name = "Layer 4B quests: booted only in startQuests, defs first, toasts off, remotes destroyed",
		run = function(io)
			local port = io.read(PORT)
			local fnAt = string.find(port, "function Port.startQuests(onRewarded)", 1, true)
			local fnEnd = fnAt and string.find(port, "\nend\n", fnAt, true)
			assert(fnAt and fnEnd, "Port.startQuests missing")
			local body = string.sub(port, fnAt :: number, fnEnd :: number)
			-- Quests is required exactly once, inside Port.startQuests.
			local _, questRequires = string.gsub(port, "root%.systems%.Quests", "")
			assert(questRequires == 1, "Quests must be required exactly once, got " .. questRequires)
			local reqAt = string.find(port, "require(root.systems.Quests)", 1, true)
			assert(reqAt and reqAt > fnAt and reqAt < fnEnd, "Quests required outside Port.startQuests")
			local function at(needle: string): number
				local pos = string.find(body, needle, 1, true)
				assert(pos, "startQuests lacks " .. needle)
				return pos :: number
			end
			-- Preconditions: progression started and the 4A inventory sync registered.
			local pre = at("if not (progressionStarted and inventorySync ~= nil) then\n\t\treturn false")
			local pcallAt = at("pcall(")
			assert(pre < pcallAt, "preconditions must be checked before boot")
			assert(at('if type(onRewarded) ~= "function" then\n\t\treturn false') < pcallAt, "callback check")
			-- Boot order: section defined, toast off, strict validation, register, hook, start, destroy.
			local section = at("require(root.shared.QuestsConfig)")
			local override = at('Config.override("Quests", Adapter.QUESTS_CONFIG)')
			local validate = at(
				"Adapter.toQuestDefs(QuestDefs.Defs, ItemData.Items, ItemData.Recipes, Adapter.ENEMY_TEMPLATES)"
			)
			local rejectFail = at('error("quests rejected: "')
			local register = at("Registries.Quests.register(def)")
			local hook = at('Hooks.on("quest:completed", function(ctx)')
			local start = at("quests.start()")
			local loop = at("for _, name in ipairs(Adapter.DISABLED_QUEST_REMOTES) do")
			local destroy = at("remote:Destroy()")
			local absent = at("not (remotes and remotes:FindFirstChild(name)),")
			assert(section < override, "QuestsConfig must define the section before Config.override")
			assert(override < validate and validate < rejectFail and rejectFail < register, "strict gate")
			assert(register < hook and hook < start, "defs and reward hook before Quests.start")
			assert(start < loop and loop < destroy and destroy < absent, "remotes destroyed after start")
			assert(at("return false") > 0, "boot failure must return false")
			-- Rewards are paid only on quest:completed, through Port.add, behind the once-guard.
			local guardAt = at("local guard = Adapter.newQuestRewardGuard()")
			local payAt = at(
				"Adapter.payQuestReward(\n\t\t\t\tguard,\n\t\t\t\tplayer.UserId,\n\t\t\t\tquestId,\n\t\t\t\trewards,"
			)
			-- G2b-2b-1: Port.add is all or nothing (true | false, code); the closure maps it to count or 0.
			local addAt = at("return Port.add(player, itemId, count)")
			assert(at("return placed and count or 0") > addAt, "reward closure maps the boolean to a count")
			local reportAt = at("onRewarded(player, questId, payout)")
			assert(guardAt < hook and hook < payAt and payAt < addAt and addAt < reportAt, "reward flow")
			local _, adds = string.gsub(port, "Port%.add%(", "")
			assert(adds == 2, "Port.add: definition plus the quest reward call only, got " .. adds)
			local _, guards = string.gsub(port, "newQuestRewardGuard", "")
			assert(guards == 1, "one reward guard, never recreated")
			-- No components, no QuestGiver, no root module, no quest re-emit, no client fire.
			assert(not string.find(port, "root.components", 1, true), "root.components must not be required")
			assert(not string.find(port, "QuestGiver", 1, true), "QuestGiver must not be loaded")
			assert(not string.find(port, "require(root)", 1, true), "root module must not be required")
			for _, needle in ipairs({ 'run("quest:', 'fire("quest:', "QuestAccept", "QuestTurnIn" }) do
				assert(not string.find(port, needle, 1, true), "port must not use " .. needle)
			end
			for _, path in ipairs(io.list("src")) do
				local text = io.read(path)
				local _, n = string.gsub(text, '"quest:completed"', "")
				assert(
					n == (if path == PORT then 1 else 0),
					path .. ": quest:completed only in the port hook"
				)
			end

			-- Adapter: toast off, remotes list, empty SurvivorCore rewards, autoStart on, turnIn off.
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			assert(string.find(adapter, "Adapter.QUESTS_CONFIG = { Toasts = false }", 1, true), "Toasts off")
			for _, needle in ipairs({ "rewards = {},", "autoStart = true,", "turnIn = false," }) do
				assert(
					string.find(adapter, "\t\t\t\t" .. needle, 1, true),
					"SurvivorCore def must carry " .. needle
				)
			end

			-- Vendor assumptions (read, not patched).
			local vendor = io.read("src/shared/SurvivorCore/systems/Quests.luau")
			local _, remoteCalls = string.gsub(vendor, "Remotes%.event%(", "")
			assert(remoteCalls == 4, "SurvivorCore Quests Remotes.event calls changed: " .. remoteCalls)
			local listAt = string.find(adapter, "Adapter.DISABLED_QUEST_REMOTES = {", 1, true)
			local listEnd = listAt and string.find(adapter, "}", listAt, true)
			assert(listAt and listEnd, "DISABLED_QUEST_REMOTES missing")
			local list = string.sub(adapter, listAt :: number, listEnd :: number)
			for name in string.gmatch(vendor, 'Remotes%.event%("([%w_]+)"%)') do
				assert(
					string.find(list, '"' .. name .. '"', 1, true),
					"SurvivorCore quest remote not destroyed: " .. name
				)
			end
			for _, needle in ipairs({
				"if QuestsConfig.get().Toasts == false then",
				"if not Inventory.add(player, reward.item, reward.count) then",
				'emit("quest:completed", player, { questId = questId, def = quest })',
				"if def.autoStart and def.requires == questId then",
				"for _, raw in Registries.Quests.getAll() do",
				"function Quests.start(_options: { [string]: any }?)",
			}) do
				assert(string.find(vendor, needle, 1, true), "SurvivorCore Quests changed: " .. needle)
			end
			local questData = io.read("src/shared/SurvivorCore/shared/QuestData.luau")
			assert(
				string.find(questData, 'QuestData.LOG_ATTR = "QuestLog"', 1, true),
				"SurvivorCore LOG_ATTR renamed"
			)
			assert(
				string.find(questData, "turnIn = def.turnIn == true,", 1, true),
				"SurvivorCore turnIn default"
			)
			assert(
				string.find(
					io.read("src/shared/SurvivorCore/foundation/Config.luau"),
					"assert(sections[name] ~= nil, `Config section '{name}' not defined`)",
					1,
					true
				),
				"SurvivorCore Config.override assertion changed"
			)
			assert(
				string.find(
					io.read("src/shared/SurvivorCore/systems/Progression.luau"),
					'resolvers["quest:completed"]',
					1,
					true
				),
				"SurvivorCore Progression quest mapping changed"
			)
			assert(
				string.find(
					io.read("src/shared/Eldoria/QuestDefs.luau"),
					'QuestDefs.LOG_ATTR = "QuestLog"',
					1,
					true
				),
				"Eldoria quest log attribute name"
			)

			-- EldoriaServer boots quests after progression and halts with error() on false.
			local server = io.read(SERVER)
			local _, calls = string.gsub(server, "SurvivorCorePort%.startQuests%(", "")
			assert(calls == 1, "startQuests must be called exactly once")
			local progBoot =
				string.find(server, "not SurvivorCorePort.startProgression(function(player, def)", 1, true)
			local questBoot = string.find(
				server,
				"if\n\tnot SurvivorCorePort.startQuests(function(player, questId, payout)",
				1,
				true
			)
			assert(progBoot and questBoot and questBoot > progBoot, "quests boot after progression")
			local thenAt = string.find(server, "then\n\terror(", questBoot, true)
			local nextEnd = string.find(server, "\nend\n", questBoot, true)
			assert(thenAt and nextEnd and thenAt < nextEnd, "server must error() when startQuests fails")
			assert(
				string.find(server, "QuestDefs.rewardMessage(", questBoot, true),
				"payout via Eldoria notify"
			)

			-- Client panel: read-only, no remotes, no SurvivorCore access, its own key.
			local client = io.read("src/client/EldoriaQuests.client.luau")
			for _, needle in ipairs({ "FireServer", "InvokeServer", "Remotes", "SurvivorCore", "RemoteEvent" }) do
				assert(not string.find(client, needle, 1, true), "quest panel must not use " .. needle)
			end
			assert(string.find(client, "QuestDefs.LOG_ATTR", 1, true), "panel reads the QuestLog attribute")
			assert(string.find(client, 'EldoriaInput.on("quests"', 1, true), "panel key L (InputMapCases)")
			for _, path in ipairs(io.list("src/client")) do
				if path ~= "src/client/EldoriaQuests.client.luau" then
					assert(not string.find(io.read(path), "KeyCode.L ", 1, true), path .. " also binds L")
					assert(not string.find(io.read(path), "KeyCode.L\n", 1, true), path .. " also binds L")
				end
			end
		end,
	},
	{
		name = "Layer 5A survival: only Hunger/Thirst via the SurvivorCore stat system, never lethal, no MaxHealth write",
		run = function(io)
			local port = io.read(PORT)
			local fnAt = string.find(port, "function Port.startSurvival()", 1, true)
			local fnEnd = fnAt and string.find(port, "\nend\n", fnAt, true)
			assert(fnAt and fnEnd, "Port.startSurvival missing")
			local body = string.sub(port, fnAt :: number, fnEnd :: number)
			local function at(needle: string): number
				local pos = string.find(body, needle, 1, true)
				assert(pos, "startSurvival lacks " .. needle)
				return pos :: number
			end
			local pre = at("if not questsStarted then\n\t\treturn false")
			local pcallAt = at("pcall(")
			assert(pre < pcallAt, "survival must be gated on the earlier layers")
			local validate = at("Adapter.toSurvivalStatDefs(Adapter.SURVIVAL_STATS)")
			local rejectFail = at('error("survival stats rejected: "')
			local empty = at("assert(#Registries.Stats.getAll() == 0")
			local define = at('Config.defineSection("SurvivalStats", {})')
			local override = at('Config.override("SurvivalStats", section)')
			local register = at("Registries.Stats.register(def)")
			local onlyOurs = at("assert(#registered == #defs")
			local start = at("stats.start()")
			local destroy = at("child:Destroy()")
			local reset = at("stats.resetPlayer(player)")
			assert(validate < rejectFail and rejectFail < empty and empty < define, "strict gate first")
			assert(define < override and override < register and register < onlyOurs, "config then register")
			assert(onlyOurs < start and start < destroy and destroy < reset, "start, remote sweep, reset")
			assert(at("return false") > 0, "boot failure must return false")
			-- Exactly one stat registration and one SurvivorCore stat-system require, both in startSurvival.
			local _, regs = string.gsub(port, "Registries%.Stats%.register%(", "")
			assert(regs == 1, "exactly one Stats registration, got " .. regs)
			local _, statReq = string.gsub(port, "root%.systems%.SurvivalStats", "")
			assert(statReq == 1, "SurvivalStats must be required exactly once")
			local reqAt = string.find(port, "require(root.systems.SurvivalStats)", 1, true)
			assert(reqAt and reqAt > fnAt and reqAt < fnEnd, "SurvivalStats required outside startSurvival")
			-- Layer 5B: the SurvivorCore instant-change function is used exactly once in src, only inside
			-- Port.restoreSurvival (case-insensitive: any `x.adjust` counts).
			local restoreAt =
				string.find(port, "function Port.restoreSurvival(player, hunger, thirst)", 1, true)
			local restoreEnd = restoreAt and string.find(port, "\nend\n", restoreAt, true)
			assert(restoreAt and restoreEnd, "Port.restoreSurvival missing")
			local adjustTotal = 0
			for _, path in ipairs(io.list("src")) do
				local lowered = string.lower(io.read(path))
				local _, n = string.gsub(lowered, "%.adjust[^%w_]", "")
				adjustTotal += n
				if n > 0 then
					assert(path == PORT, path .. " uses the SurvivorCore adjust")
				end
			end
			assert(adjustTotal == 1, "SurvivorCore adjust must be used exactly once, got " .. adjustTotal)
			local adjustAt = string.find(string.lower(port), "%.adjust[^%w_]")
			assert(
				adjustAt and adjustAt > (restoreAt :: number) and adjustAt < (restoreEnd :: number),
				"SurvivorCore adjust only inside Port.restoreSurvival"
			)
			local restore = string.sub(port, restoreAt :: number, restoreEnd :: number)
			assert(
				string.find(
					restore,
					"if not survivalStarted or SurvivalStats == nil then\n\t\treturn false",
					1,
					true
				),
				"restore refuses before survival started"
			)
			assert(
				string.find(restore, "Adapter.survivalDeltas(hunger, thirst)", 1, true),
				"finite > 0 deltas only"
			)
			assert(
				string.find(restore, "Adapter.SURVIVAL_STAT_NAMES[entry.name]", 1, true),
				"Hunger/Thirst only"
			)
			assert(string.find(restore, "pcall(SurvivalStats.adjust,", 1, true), "adjust inside pcall")
			-- The module is hoisted (assigned in startSurvival), never required a second time.
			assert(
				string.find(body, "SurvivalStats = stats", 1, true),
				"hoist the stat module in startSurvival"
			)
			-- Never booted / loaded anywhere in src: the lethal consequence system, the seven-stat
			-- roster, its config. (Vendor Movement is allowed since Layer 6, only inside
			-- Port.startMovement; see the Layer 6 case.)
			for _, path in ipairs(io.list("src")) do
				local text = io.read(path)
				for _, needle in ipairs({
					"SurvivalConsequences",
					"ConsequenceConfig",
					"root.stats.",
					"stats/StatDefs",
				}) do
					assert(not string.find(text, needle, 1, true), path .. " references " .. needle)
				end
			end
			-- The SurvivorCore stat system is what ticks and clamps (read, not patched).
			local vendor = io.read("src/shared/SurvivorCore/systems/SurvivalStats.luau")
			for _, needle in ipairs({
				"local rate = stat.ratePerSecond + sumModifiers(player, stat.name, step)",
				"local nextValue = math.clamp(current + rate * step, 0, stat.max)",
				"function SurvivalStats.resetPlayer(player: Player)",
				"function SurvivalStats.start(_options: { [string]: any }?)",
				'local templates = root:FindFirstChild("Templates")',
				-- Layer 5B relies on the one-time delta clamping to 0..max.
				"function SurvivalStats.adjust(player: Player, name: string, delta: number): number?",
				"local nextValue = math.clamp(current + delta, 0, stat.max)",
			}) do
				assert(string.find(vendor, needle, 1, true), "SurvivorCore SurvivalStats changed: " .. needle)
			end
			local _, vendorRemotes = string.gsub(vendor, "Remotes", "")
			assert(vendorRemotes == 0, "SurvivorCore SurvivalStats now touches remotes")
			assert(
				not string.find(vendor, "Health", 1, true),
				"SurvivorCore SurvivalStats now touches Health"
			)
			local statConfig = io.read("src/shared/SurvivorCore/stats/StatConfig.luau")
			assert(
				string.find(statConfig, "applyTable(resolved, section[def.name])", 1, true),
				"SurvivorCore StatConfig override layer changed"
			)

			-- EldoriaServer boots survival after quests and halts with error().
			local server = io.read(SERVER)
			local _, calls = string.gsub(server, "SurvivorCorePort%.startSurvival%(", "")
			assert(calls == 1, "startSurvival must be called exactly once")
			local questBoot = string.find(server, "not SurvivorCorePort.startQuests(", 1, true)
			local survivalBoot =
				string.find(server, "if not SurvivorCorePort.startSurvival() then\n\terror(", 1, true)
			assert(
				questBoot and survivalBoot and survivalBoot > questBoot,
				"survival boots after quests, error()"
			)

			-- Regen: Eldoria-owned, pure factor, default Health script removed, never writes MaxHealth.
			local regen = io.read("src/server/EldoriaRegen.server.luau")
			assert(string.find(regen, "Adapter.regenFactor(", 1, true), "regen must use the pure factor")
			assert(string.find(regen, "Adapter.regenStep(", 1, true), "regen must use the pure step")
			assert(
				string.find(regen, 'child.Name == "Health" and child:IsA("BaseScript")', 1, true),
				"default regen"
			)
			assert(string.find(regen, "child:Destroy()", 1, true), "default Health script must be removed")
			assert(string.find(regen, "Enum.HumanoidStateType.Dead", 1, true), "dead humanoids skipped")
			assert(string.find(regen, "Players.PlayerRemoving:Connect(", 1, true), "cleanup on leave")
			assert(not string.find(regen, "TakeDamage", 1, true), "regen never damages")
			assert(
				not string.find(regen, "root.systems", 1, true),
				"regen must not reach SurvivorCore systems"
			)
			for _, path in ipairs(io.list("src")) do
				local text = io.read(path)
				if string.find(text, "%.MaxHealth%s*=[^=]") then
					assert(
						path == "src/server/EldoriaRaceSystem.server.luau" or path == SERVER,
						path .. " writes MaxHealth"
					)
				end
			end
			assert(not string.find(regen, "MaxHealth =", 1, true), "regen must never write MaxHealth")

			-- HUD: read-only, no remotes, no SurvivorCore access.
			local hud = io.read("src/client/EldoriaSurvival.client.luau")
			for _, needle in ipairs({
				"FireServer",
				"InvokeServer",
				"Remotes",
				"RemoteEvent",
				"ReplicatedStorage.SurvivorCore",
			}) do
				assert(not string.find(hud, needle, 1, true), "survival HUD must not use " .. needle)
			end
			assert(string.find(hud, "Adapter.survivalFraction(", 1, true), "HUD must use the robust fraction")
			assert(
				string.find(hud, "GetAttributeChangedSignal(stat.name)", 1, true),
				"HUD reads the attributes"
			)
		end,
	},
	{
		name = "Layer 5B food/water: refusal before removal, effects only after a successful removal, chest-only source",
		run = function(io)
			local server = io.read(SERVER)
			local useAt = string.find(server, "Remotes.UseItemRequest.OnServerEvent:Connect(", 1, true)
			local useEnd = useAt and string.find(server, "\nend)\n", useAt, true)
			assert(useAt and useEnd, "UseItemRequest handler missing")
			local handler = string.sub(server, useAt :: number, useEnd :: number)
			local function at(needle: string): number
				local pos = string.find(handler, needle, 1, true)
				assert(pos, "UseItemRequest lacks " .. needle)
				return pos :: number
			end
			local living = at("if not (humanoid and humanoid.Health > 0) then\n\t\t\treturn\n\t\tend")
			local lookup = at("SurvivorCorePort.survivalItem(itemId)")
			local predicate = at(
				"if not Adapter.wouldHaveEffect(data, survival, stats, humanoid.Health, humanoid.MaxHealth) then"
			)
			local refuseNotify = at('notify(player, "You are not hungry or thirsty.", "yellow")')
			local remove = at("if removeItem(player, itemId, 1) then")
			local used = at("SurvivorCorePort.itemUsed(player, itemId)")
			local heal = at(
				"humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + (data.HealAmount or 25))"
			)
			local restore = at("SurvivorCorePort.restoreSurvival(player, survival.hunger, survival.thirst)")
			assert(living < lookup and lookup < predicate, "living check before the refusal predicate")
			assert(predicate < refuseNotify and refuseNotify < remove, "refusal before removal")
			-- The refusal branch returns and removes nothing.
			local refusal = string.sub(handler, predicate, remove - 1)
			assert(string.find(refusal, "\t\t\treturn\n\t\tend", 1, true), "refusal must return")
			assert(not string.find(refusal, "removeItem", 1, true), "refusal must not remove")
			assert(not string.find(refusal, "restoreSurvival", 1, true), "refusal must not restore")
			assert(not string.find(refusal, "itemUsed", 1, true), "refusal must not count a use")
			-- Removal precedes every effect; effects live inside the successful branch.
			assert(remove < used and used < heal and heal < restore, "removal, itemUsed, then effects")
			local branchEnd = string.find(handler, "\n\t\tend\n", remove, true)
			assert(branchEnd and restore < branchEnd, "effects inside the successful removal branch")
			local _, heals = string.gsub(handler, "humanoid%.Health = ", "")
			assert(heals == 1, "exactly one heal")
			local before = string.sub(handler, 1, remove)
			assert(not string.find(before, "humanoid.Health = ", 1, true), "no heal before removal")
			-- restoreSurvival has exactly one caller in src: this handler.
			for _, path in ipairs(io.list("src")) do
				local _, n = string.gsub(io.read(path), "%.restoreSurvival%(", "")
				if path == SERVER then
					assert(n == 1, "restoreSurvival must be called exactly once")
				elseif path ~= PORT then
					assert(n == 0, path .. " calls restoreSurvival")
				end
			end

			-- Source: the Eldoria starter chest only (not the starter tools, not the session default).
			-- G2b-2b-2: anchored on the chest prompt; ONE addBasket comes BEFORE chestOpened is set.
			local chestAt = string.find(server, '"Adventurer\'s Chest"', 1, true)
			local chestEnd = chestAt and string.find(server, "\nend)\n", chestAt, true)
			assert(chestAt and chestEnd, "starter chest missing")
			local chest = string.sub(server, chestAt :: number, chestEnd :: number)
			local basketAt = string.find(chest, "addBasket(player, basket)", 1, true)
			local openedAt = string.find(chest, "chestOpened[player.UserId] = true", 1, true)
			assert(basketAt and openedAt and basketAt < openedAt, "addBasket before chestOpened is set")
			local _, baskets = string.gsub(chest, "addBasket%(", "")
			assert(baskets == 1, "exactly one addBasket in the starter chest")
			assert(not string.find(chest, "addItem(", 1, true), "no per-item addItem in the starter chest")
			local gateAt = string.find(chest, "if GameMode.rules(GameMode.CURRENT).survival then", 1, true)
			local gateEnd = gateAt and string.find(chest, "\n\t\tend\n", gateAt, true)
			assert(gateAt and gateEnd and gateEnd < (basketAt :: number), "survival gate before the basket")
			local food: { [string]: number } = { WaterFlask = 2, Bread = 2, Wildberries = 3 }
			local defaultAt = string.find(server, "local function onPlayerAdded(player)", 1, true)
			local defaultEnd = defaultAt and string.find(server, "\nend\n", defaultAt, true)
			assert(defaultAt and defaultEnd, "session default missing")
			local sessionDefault = string.sub(server, defaultAt :: number, defaultEnd :: number)
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			local toolsLine = string.match(adapter, "Adapter%.STARTER_TOOLS = (%b{})")
			assert(toolsLine, "STARTER_TOOLS missing")
			for _, itemId in ipairs({ "WaterFlask", "Bread", "Wildberries" }) do
				local foodAt = string.find(
					chest,
					"basket." .. itemId .. " = " .. tostring(food[itemId]) .. "\n",
					1,
					true
				)
				assert(
					foodAt and foodAt > (gateAt :: number) and foodAt < (gateEnd :: number),
					"chest grants " .. itemId .. " in basket form inside the survival gate"
				)
				assert(not string.find(sessionDefault, itemId, 1, true), itemId .. " in the session default")
				assert(not string.find(toolsLine :: string, itemId, 1, true), itemId .. " in STARTER_TOOLS")
				for _, loot in ipairs({
					"src/server/EldoriaLootChests.server.luau",
					"src/server/LootContainerService.luau",
					"src/server/HouseLootRules.luau",
					"src/server/HouseContainers.luau",
				}) do
					assert(io.exists(loot), loot .. " is missing: retarget this guard")
					assert(not string.find(io.read(loot), itemId, 1, true), itemId .. " in " .. loot)
				end
			end

			-- SurvivalDefs is validated at the survival boot (any rejection fails it).
			local port = io.read(PORT)
			local fnAt = string.find(port, "function Port.startSurvival()", 1, true)
			local fnEnd = fnAt and string.find(port, "\nend\n", fnAt, true)
			assert(fnAt and fnEnd, "startSurvival missing")
			local body = string.sub(port, fnAt :: number, fnEnd :: number)
			local validate =
				string.find(body, "Adapter.toSurvivalItemDefs(SurvivalDefs.Defs, ItemData.Items)", 1, true)
			local fail = string.find(body, 'error("survival items rejected: "', 1, true)
			local start = string.find(body, "stats.start()", 1, true)
			assert(
				validate and fail and start and validate < fail and fail < start,
				"items validated before start"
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
		name = "write-call scanner exempts only the exact ProfileStore path",
		run = function()
			local allowed = "src/server/ProfileStore.luau"
			local text = "store:SetAsync(key, value)"
			assert(findForbiddenWrite(allowed, text, allowed) == nil, "exact path is exempt")
			for _, other in ipairs({
				"src/server/EldoriaPersistence.server.luau",
				"src/shared/SurvivorCore/init.luau",
				"src/server/ProfileStore.luau.bak",
				"src/server/ProfileStore.luau/x.luau",
				"src/server/ProfileStoreX.luau",
				"src/server/Other/ProfileStore.luau",
				"src/shared/ProfileStore.luau",
				"xsrc/server/ProfileStore.luau",
				"src/server/profilestore.luau",
				"",
			}) do
				assert(findForbiddenWrite(other, text, allowed) == "SetAsync", other .. " must still fail")
			end
			for _, call in ipairs(WRITE_CALLS) do
				assert(findForbiddenWrite("src/x.luau", "a:" .. call .. "(1)") == call, call .. " detected")
			end
			assert(findForbiddenWrite("src/x.luau", "GetAsync only") == nil, "reads are fine")
			assert(
				findForbiddenWrite(WRITE_ALLOWED_PATH, text) == nil
					and findForbiddenWrite("src/server/Foo.luau", text) == "SetAsync",
				"default allowlist is the ProfileStore path"
			)
		end,
	},
	{
		name = "only src/server/ProfileStore.luau names or requires ProfileStore (unwired until #12)",
		run = function(io)
			assert(io.exists(WRITE_ALLOWED_PATH), "adopted ProfileStore copy missing")
			for _, path in ipairs(io.listAll("src")) do
				if path ~= WRITE_ALLOWED_PATH then
					assert(
						not string.find(io.read(path), PROFILE_STORE_NAME, 1, true),
						path .. " names ProfileStore; wiring needs the #12 evidence and a reviewed change"
					)
				end
			end
		end,
	},
	{
		name = "persistence is read-only: no write calls in src except the unwired ProfileStore copy and the Studio test save",
		run = function(io)
			for _, path in ipairs(io.listAll("src")) do
				local source = io.read(path)
				-- ADR 0024: the transit wiring writes ONE temporary MemoryStore map; no DataStore there.
				if path == "src/server/TransitWorld.luau" then
					assert(not string.find(source, "DataStoreService", 1, true), "transit is never a save")
					local calls
					source, calls = string.gsub(source, "map:UpdateAsync%(", "")
					assert(calls == 1, "exactly one MemoryStore write call")
					assert(string.find(source, "MemoryStoreService:GetHashMap(MAP_NAME)", 1, true), "map")
				end
				-- ADR 0028: the Studio-only test save of the hub writes ONE call into its own store, behind the Studio return.
				if path == "src/server/EldoriaStudioTestSave.server.luau" then
					local guard = "if not RunService:IsStudio() then\n\treturn\nend\n"
					local guardAt = string.find(source, guard, 1, true)
					local roleAt = string.find(
						source,
						"if not StudioTestSave.isActive(RunService:IsStudio(), role) then\n\treturn\nend\n",
						1,
						true
					)
					local storeAt = string.find(source, 'GetService("DataStoreService")', 1, true)
					assert(guardAt and roleAt and storeAt, "both guards and the store")
					assert(guardAt < roleAt and roleAt < storeAt, "Studio return, hub return, then the store")
					assert(not string.find(source, "EldoriaPlayerData", 1, true), "never the profile store")
					local _, stores = string.gsub(source, "GetDataStore%(", "")
					local _, named = string.gsub(source, "GetDataStore%(StudioTestSave%.STORE_NAME%)", "")
					assert(stores == named, "only the test store")
					local calls
					source, calls = string.gsub(source, ":SetAsync%(key, record%)", "")
					assert(calls == 1, "exactly one test store write call")
				end
				local found = findForbiddenWrite(path, source)
				assert(not found, path .. " contains " .. tostring(found))
			end
			local text = io.read(PERSISTENCE)
			assert(not string.find(text, "BindToClose", 1, true), "no shutdown save")
			assert(not string.find(text, "savePlayer", 1, true), "no save function")
			assert(not string.find(text, "PlayerRemoving", 1, true), "no save on leave")
			assert(string.find(text, "store:GetAsync(key(player))", 1, true), "read path must stay")
			-- Applying saved data is delegated to the pure PlayerLoadGate.applyLoadedProfile (behaviour
			-- tests in PlayerLoadGateCases); the wiring only supplies the real dependencies.
			assert(
				string.find(text, 'player:SetAttribute("HasSavedRace", sent)', 1, true),
				"HasSavedRace must stay and report whether the saved race was sent"
			)
			assert(
				string.find(
					text,
					"return PlayerLoadGate.applyLoadedProfile(data, applyDeps(player), travelledRace)",
					1,
					true
				),
				"onPlayerAdded must apply through applyLoadedProfile"
			)
			for _, direct in ipairs({
				"setRaceBridge:Fire",
				"setInventoryBridge:Fire",
				"equipToolBridge:Fire",
			}) do
				assert(
					not string.find(text, direct, 1, true),
					"no direct bridge fire in persistence: " .. direct
				)
			end
			-- Fail safe: a saved race is sent only with the bridge and a valid RaceData id.
			assert(string.find(text, "fireRace = sender(setRaceBridge, player),", 1, true), "race sender")
			assert(
				string.find(text, "return RaceData.Get(race) ~= nil", 1, true),
				"race must be valid in RaceData"
			)
			local gate = io.read(LOAD_GATE)
			local fnAt = string.find(gate, "function PlayerLoadGate.applyLoadedProfile(", 1, true)
			local fnEnd = string.find(gate, "\nend\n", fnAt or 1, true)
			assert(fnAt and fnEnd, "applyLoadedProfile missing")
			local fn = string.sub(gate, fnAt, fnEnd)
			assert(string.find(fn, "if deps.fireRace == nil then", 1, true), "bridge must be required")
			assert(
				string.find(fn, "elseif not deps.isValidRace(data.Race) then", 1, true),
				"race must be valid"
			)
			assert(string.find(fn, "deps.warn(", 1, true), "fail-safe path must warn")
			local raceSend =
				string.find(fn, "if plan.race ~= nil then\n\t\tlocal ok, err = pcall(deps.fireRace", 1, true)
			local raceFlag = string.find(fn, "setHasSavedRace(ok)", 1, true)
			assert(
				raceSend and raceFlag and raceSend < raceFlag,
				"race must be sent only when applicable; HasSavedRace set after the send returned"
			)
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
	{
		-- SurvivorCore is Eldoria code (ADR 0017). This guards the Layer 6 change in Movement.luau.
		name = "Layer 6 change: Movement setWalkSpeed applies the speed factor",
		run = function(io)
			local vendor = io.read("src/shared/SurvivorCore/systems/Movement.luau")
			local function section(startNeedle: string, endNeedle: string): string
				local at = string.find(vendor, startNeedle, 1, true)
				assert(at, "SurvivorCore lacks " .. startNeedle)
				local stop = string.find(vendor, endNeedle, at :: number, true)
				assert(stop, "SurvivorCore lacks " .. endNeedle)
				return string.sub(vendor, at :: number, stop :: number)
			end
			-- The scaled desired speed is computed in exactly one helper.
			local helper = section("local function desiredWalkSpeed(", "\nend\n")
			assert(
				string.find(
					helper,
					'return speed * (tonumber(humanoid:GetAttribute("EldoriaSpeedMult")) or 1)',
					1,
					true
				),
				"desiredWalkSpeed must scale by the attribute"
			)
			local _, attrReads = string.gsub(vendor, 'GetAttribute%("EldoriaSpeedMult"%)', "")
			assert(attrReads == 1, "the factor attribute must be read in one place only: " .. attrReads)
			-- The tick guard and the write compare against the scaled value, never the raw speed.
			local body = section("local function setWalkSpeed(state: State, speed: number)", "\nend\n")
			for _, line in ipairs({
				"\tlocal desired = desiredWalkSpeed(humanoid, speed)\n",
				"\tif state.currentWalkSpeed ~= desired or not (math.abs(humanoid.WalkSpeed - desired) <= 1e-3) then\n",
				"\t\tstate.currentWalkSpeed = desired\n",
				"\t\thumanoid.WalkSpeed = desired\n",
			}) do
				assert(string.find(body, line, 1, true), "setWalkSpeed lacks: " .. line)
			end
			assert(not string.find(body, "~= speed", 1, true), "setWalkSpeed must not compare the raw speed")
			-- The spawn write uses the scaled value too, so handler order cannot leave a raw 16.
			local setup = section("local function setupCharacter(", "\nend\n")
			assert(
				string.find(
					setup,
					"state.currentWalkSpeed = desiredWalkSpeed(humanoid, c.Movement.WalkSpeed)",
					1,
					true
				),
				"spawn tracking must use the scaled speed"
			)
			assert(
				string.find(setup, "humanoid.WalkSpeed = state.currentWalkSpeed\n", 1, true),
				"spawn write must use the scaled speed"
			)
			assert(
				not string.find(vendor, "humanoid.WalkSpeed = c.Movement.WalkSpeed", 1, true),
				"raw spawn WalkSpeed write still present"
			)
			local _, writes = string.gsub(vendor, "humanoid%.WalkSpeed = ", "")
			-- setWalkSpeed + setupCharacter's spawn write, both scaled.
			assert(writes == 2, "SurvivorCore Movement WalkSpeed writes changed: " .. writes)
			-- Race jump factor: one helper, one attribute read, used by the gate write and the spawn write only.
			local jumpHelper = section("local function desiredJumpPower(", "\nend\n")
			assert(
				string.find(jumpHelper, 'local raw = humanoid:GetAttribute("EldoriaJumpMult")', 1, true),
				"desiredJumpPower must read the jump attribute"
			)
			-- Only a real number counts: a string JumpMult falls back to factor 1 (mirrors Adapter.jumpFactor).
			assert(
				string.find(jumpHelper, 'local factor = if type(raw) == "number" then raw else 1', 1, true),
				"string/non-number JumpMult must fall back to factor 1"
			)
			assert(not string.find(jumpHelper, "tonumber(", 1, true), "no tonumber coercion of JumpMult")
			-- The vendor clamp literals must equal the adapter constants.
			local adapterSrc = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			local minC = string.match(adapterSrc, "Adapter%.JUMP_FACTOR_MIN = ([%d%.]+)")
			local maxC = string.match(adapterSrc, "Adapter%.JUMP_FACTOR_MAX = ([%d%.]+)")
			assert(minC and maxC, "adapter jump factor constants not found")
			assert(
				string.find(jumpHelper, "math.clamp(factor, " .. minC .. ", " .. maxC .. ")", 1, true),
				"vendor factor clamp must match the adapter JUMP_FACTOR_MIN/MAX"
			)
			local _, jumpReads = string.gsub(vendor, 'GetAttribute%("EldoriaJumpMult"%)', "")
			assert(jumpReads == 1, "the jump attribute must be read in one place only: " .. jumpReads)
			local gate = section("local function setJumpEnabled(", "\nend\n")
			assert(
				string.find(
					gate,
					"local desired = if enabled then desiredJumpPower(humanoid, jumpPower) else 0",
					1,
					true
				),
				"gate keeps 0 when disabled and uses the helper when enabled"
			)
			assert(
				string.find(
					gate,
					"state.jumpEnabled ~= enabled or not (math.abs(humanoid.JumpPower - desired) <= 1e-3) then",
					1,
					true
				),
				"gate readback must use the NaN-safe tolerance"
			)
			assert(
				string.find(
					setup,
					"humanoid.JumpPower = desiredJumpPower(humanoid, c.Movement.JumpPower)",
					1,
					true
				),
				"spawn JumpPower write must use the helper"
			)
			local _, jumpWrites = string.gsub(vendor, "humanoid%.JumpPower = ", "")
			-- setJumpEnabled + setupCharacter's spawn write, both through desired/helper.
			assert(jumpWrites == 2, "SurvivorCore Movement JumpPower writes changed: " .. jumpWrites)
			assert(
				not string.find(vendor, "humanoid.JumpPower = c.Movement.JumpPower", 1, true),
				"raw spawn write"
			)
			-- The remote contract the Eldoria clients rely on: boolean-only SprintIntent and StanceIntent.
			local _, events = string.gsub(vendor, "Remotes%.event%(", "")
			assert(events == 4, "SurvivorCore Movement must create exactly four remotes")
			assert(string.find(vendor, 'Remotes.event("BlockIntent")', 1, true), "BlockIntent remote")
			assert(
				string.find(
					vendor,
					"blockRemote.OnServerEvent:Connect(function(player, wantsToBlock)\n"
						.. '\t\tif typeof(wantsToBlock) ~= "boolean" then\n\t\t\treturn',
					1,
					true
				),
				"BlockIntent must accept a boolean and nothing else"
			)
			assert(string.find(vendor, 'Remotes.event("SprintIntent")', 1, true), "SprintIntent remote")
			assert(
				string.find(vendor, 'if typeof(wantsToSprint) ~= "boolean" then', 1, true),
				"SprintIntent must accept a boolean only"
			)
			-- Movement 2a: StanceIntent is an absolute boolean; entering sneak is refused while dead or
			-- before the profile is loaded; the stance is published on the character, not the Humanoid.
			assert(string.find(vendor, 'Remotes.event("StanceIntent")', 1, true), "StanceIntent remote")
			assert(
				string.find(vendor, 'if typeof(wantsToSneak) ~= "boolean" then', 1, true),
				"StanceIntent must accept a boolean only"
			)
			assert(
				string.find(vendor, "local LoadGate = require(script.Parent.LoadGate)", 1, true),
				"LoadGate"
			)
			assert(string.find(vendor, "if not LoadGate.allows(player) then", 1, true), "stance load gate")
			-- Movement 2b: DodgeIntent is payload-free; refused when dead/unspawned, before load, on
			-- cooldown or without Energy; Energy spent exactly once through SurvivalStats.adjust and the
			-- regen delay restarts; the dodge state is cleared on spawn and on PlayerRemoving.
			assert(string.find(vendor, 'Remotes.event("DodgeIntent")', 1, true), "DodgeIntent remote")
			assert(
				string.find(
					vendor,
					"dodgeRemote.OnServerEvent:Connect(function(player)\n\t\tonDodgeIntent(player)\n\tend)",
					1,
					true
				),
				"DodgeIntent must not read a payload"
			)
			assert(
				string.find(vendor, "local DodgeProvider = require(script.Parent.DodgeProvider)", 1, true),
				"DodgeProvider"
			)
			local dodgeAt = string.find(vendor, "local function onDodgeIntent(player: Player)", 1, true)
			local dodgeEnd = dodgeAt and string.find(vendor, "\nend\n", dodgeAt, true)
			assert(dodgeAt and dodgeEnd, "onDodgeIntent missing")
			local dodge = string.sub(vendor, dodgeAt :: number, dodgeEnd :: number)
			local function dpos(needle: string): number
				local pos = string.find(dodge, needle, 1, true)
				assert(pos, "onDodgeIntent missing: " .. needle)
				return pos :: number
			end
			local dead = dpos(
				"humanoid.Parent == nil or humanoid.Health <= 0 or not character then\n\t\treturn -- dead"
			)
			local loadGate = dpos("if not LoadGate.allows(player) then\n\t\treturn -- profile not loaded")
			local noRules = dpos("if rules == nil then\n\t\treturn -- no rules installed: fail closed")
			local can = dpos("if not rules.canDodge(dodge, now, energyOf(player), dodgeCfg) then\n\t\treturn")
			local begin = dpos("rules.start(dodge, now, dodgeCfg)")
			local spend = dpos('SurvivalStats.adjust(player, "Energy", -dodgeCfg.energyCost)')
			local reset = dpos("state.lastEnergyUseTime = now")
			local seq = dpos("character:SetAttribute(DODGE_SEQ_ATTRIBUTE, state.dodgeSeq)")
			dpos(
				"character:SetAttribute(DODGE_UNTIL_ATTRIBUTE, workspace:GetServerTimeNow() + dodgeCfg.dashDuration)"
			)
			assert(
				dead < loadGate and loadGate < noRules and noRules < can and can < begin and begin < spend,
				"all refusals before any mutation"
			)
			assert(spend < reset and reset < seq, "spend, then regen delay, then publish")
			local _, spends = string.gsub(dodge, "SurvivalStats%.adjust%(", "")
			assert(spends == 1, "dodge spends Energy exactly once")
			assert(not string.find(dodge, 'Energy", %+', 1, false), "dodge never refunds Energy")
			local _, adjusts = string.gsub(vendor, "SurvivalStats%.adjust%(", "")
			assert(
				adjusts == 7,
				"Energy writes: jump, sprint drain, regen, dodge, blocked hit, combo spend, swimming; got "
					.. adjusts
			)
			local setupDodge = section("local function setupCharacter(", "\nend\n")
			assert(
				string.find(setupDodge, "state.dodge = nil -- every spawn starts without dodge", 1, true),
				"spawn clears the dodge state"
			)
			local removeDodge = section("local function removePlayer(", "\nend\n")
			assert(
				string.find(removeDodge, "state.dodge = nil", 1, true),
				"PlayerRemoving clears the dodge state"
			)
			assert(
				string.find(vendor, "return rules.isInvulnerable(state.dodge, os.clock()) == true", 1, true),
				"isDodging reads the i-frames"
			)
			assert(
				string.find(
					vendor,
					"humanoid.Parent == nil or humanoid.Health <= 0 then\n\t\t\t\treturn -- dead",
					1,
					true
				),
				"stance refused while dead"
			)
			assert(not string.find(vendor, "not state.sneakRequested", 1, true), "no toggle")
			assert(
				string.find(vendor, "character:SetAttribute(SNEAK_ATTRIBUTE, sneaking)", 1, true),
				"stance published on the character"
			)
			assert(
				not string.find(vendor, "humanoid:SetAttribute(", 1, true),
				"Movement writes no Humanoid attribute"
			)
			local setupSneak = section("local function setupCharacter(", "\nend\n")
			assert(string.find(setupSneak, "setSneaking(state, false)", 1, true), "spawn resets the stance")
			-- Every tick asks the SpeedModifier slot; the factor scales the base speed, sprint needs permission.
			assert(
				string.find(vendor, "local SpeedModifier = require(script.Parent.SpeedModifier)", 1, true),
				"SpeedModifier"
			)
			assert(
				string.find(
					vendor,
					"local speedMult, sprintAllowed = SpeedModifier.get(player, humanoid, os.clock())",
					1,
					true
				),
				"tick reads the modifier"
			)
			assert(
				string.find(
					vendor,
					"local shouldSprint = state.sprintRequested and sprintAllowed and moving and energy > 0",
					1,
					true
				),
				"sprint requires permission"
			)
			for _, speed in ipairs({ "ExhaustedSpeed", "SprintSpeed", "WalkSpeed" }) do
				assert(
					string.find(
						vendor,
						"setWalkSpeed(state, c.Movement." .. speed .. " * speedMult)",
						1,
						true
					),
					speed .. " must be scaled by the modifier"
				)
			end
			assert(
				string.find(vendor, 'return SurvivalStats.getValue(player, "Energy") or 0', 1, true),
				"SurvivorCore Movement reads the Energy stat"
			)
			local adapter = io.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			assert(
				string.find(adapter, 'Adapter.SPEED_FACTOR_ATTRIBUTE = "EldoriaSpeedMult"', 1, true),
				"attribute name must match the Movement change"
			)
		end,
	},
	{
		name = "Layer 6 movement: Movement booted once in Port.startMovement after Energy, SprintIntent-only, factor-only Humanoid write",
		run = function(io)
			local port = io.read(PORT)
			-- Energy is registered in startSurvival, under its own allowlist, before stats.start().
			local survAt = string.find(port, "function Port.startSurvival()", 1, true)
			local survEnd = survAt and string.find(port, "\nend\n", survAt, true)
			assert(survAt and survEnd, "Port.startSurvival missing")
			local surv = string.sub(port, survAt :: number, survEnd :: number)
			local function within(text: string, needle: string): number
				local pos = string.find(text, needle, 1, true)
				assert(pos, "missing: " .. needle)
				return pos :: number
			end
			local movementDefsAt = within(surv, "Adapter.toMovementStatDefs(Adapter.MOVEMENT_STATS)")
			local movementFail = within(surv, 'error("movement stats rejected: "')
			local registerAt = within(surv, "Registries.Stats.register(def)")
			local exact = within(surv, "assert(#registered == #defs + #movementDefs")
			local disjoint = within(surv, "Adapter.MOVEMENT_STAT_NAMES[def.name] == true")
			local statsStart = within(surv, "stats.start()")
			assert(
				movementDefsAt < movementFail and movementFail < registerAt and registerAt < exact,
				"validate, then register"
			)
			assert(exact < statsStart and disjoint < statsStart, "Energy registered before stats.start()")
			-- restoreSurvival stays Hunger/Thirst only (food never touches Energy).
			local restoreAt =
				string.find(port, "function Port.restoreSurvival(player, hunger, thirst)", 1, true)
			local restoreEnd = restoreAt and string.find(port, "\nend\n", restoreAt, true)
			assert(restoreAt and restoreEnd, "restoreSurvival missing")
			local restore = string.sub(port, restoreAt :: number, restoreEnd :: number)
			assert(not string.find(restore, "MOVEMENT_STAT_NAMES", 1, true), "restore must not touch Energy")
			assert(not string.find(restore, "Energy", 1, true), "restore must not touch Energy")

			-- Movement is required exactly once, only inside Port.startMovement.
			local fnAt = string.find(port, "function Port.startMovement()", 1, true)
			local fnEnd = fnAt and string.find(port, "\nend\n", fnAt, true)
			assert(fnAt and fnEnd, "Port.startMovement missing")
			local body = string.sub(port, fnAt :: number, fnEnd :: number)
			local _, reqs = string.gsub(port, "root%.systems%.Movement", "")
			assert(reqs == 1, "SurvivorCore Movement must be required exactly once, got " .. reqs)
			local reqAt = string.find(port, "require(root.systems.Movement)", 1, true)
			assert(reqAt and reqAt > fnAt and reqAt < fnEnd, "Movement required outside startMovement")
			for _, path in ipairs(io.list("src")) do
				if path ~= PORT then
					assert(
						not string.find(io.read(path), "systems.Movement", 1, true),
						path .. " reaches Movement"
					)
				end
			end
			local gate = within(body, "if not survivalStarted or SurvivalStats == nil then\n\t\treturn false")
			local validate = within(body, "Adapter.validateMovementConfig(Adapter.MOVEMENT_CONFIG)")
			local reject = within(body, 'error("movement config rejected: "')
			local energy = within(body, "SurvivalStats.getDefinition(name)")
			local define = within(body, "require(root.shared.MovementConfig)")
			local override = within(body, 'Config.override("Movement", Adapter.MOVEMENT_CONFIG)')
			local start = within(body, "movement.start()")
			-- Movement 2a: provider installed before start; hit-slow via Hooks listeners, never IncomingDamage.
			local modValidate = within(body, "MovementModifiers.validate(modifierCfg)")
			local providerSet =
				within(body, "require(root.systems.SpeedModifier).set(function(player, hum, now)")
			local mobHook = within(body, 'hooks.on("mob:attack", function(ctx)')
			local hitHook = within(body, 'hooks.on("combat:hit", function(ctx)')
			assert(
				validate < modValidate and modValidate < energy,
				"modifier config validated with the movement config"
			)
			assert(
				mobHook < start and hitHook < start and providerSet < start,
				"SpeedModifier.set before Movement.start"
			)
			within(body, "MovementModifiers.compose({")
			within(body, "sneaking = movement.isSneaking(player),")
			within(body, "MovementModifiers.onHit(slowState, os.clock(), modifierCfg)")
			within(body, 'type(ctx.damage) == "number" and ctx.damage > 0')
			within(body, "hitSlow[player] = nil -- a new life starts without hit-slow")
			within(body, "Players.PlayerRemoving:Connect(function(player)\n\t\t\thitSlow[player] = nil")
			-- Movement 2b: the only IncomingDamage use in startMovement is the single i-frame/armor hook;
			-- hit-slow stays on Hooks listeners (noteHit is never called from the hook).
			local _, idUses = string.gsub(body, "IncomingDamage%)%.set%(", "")
			assert(idUses == 1, "exactly one IncomingDamage.set in startMovement")
			local _, idNames = string.gsub(body, "root%.systems%.IncomingDamage", "")
			assert(idNames == 1, "startMovement names the IncomingDamage module once")
			local hookAt = within(
				body,
				"require(root.systems.IncomingDamage).set(function(player, raw, src, attackerPosition, direction, ...)"
			)
			local blockSet = within(body, "require(root.systems.BlockProvider).set(BlockRules, blockCfg,")
			assert(blockSet < start, "BlockProvider.set before Movement.start")
			assert(within(body, "BlockRules.validate(blockCfg)") < energy, "block config validated early")
			local hookEnd = string.find(body, "\n\t\tend)\n", hookAt, true)
			assert(hookEnd, "hook end")
			local hookText = string.sub(body, hookAt, hookEnd :: number)
			assert(not string.find(hookText, "noteHit", 1, true), "hit-slow must not use IncomingDamage")
			assert(not string.find(hookText, "hitSlow", 1, true), "hit-slow must not use IncomingDamage")
			-- Movement 2b: dodge rules validated with the other configs and installed before start.
			local dodgeValidate = within(body, "DodgeRules.validate(dodgeCfg)")
			within(body, 'error("dodge config rejected: "')
			local dodgeSet = within(body, "require(root.systems.DodgeProvider).set(DodgeRules, dodgeCfg)")
			assert(modValidate < dodgeValidate and dodgeValidate < energy, "dodge config validated early")
			assert(
				dodgeSet < start and hookAt < start,
				"DodgeProvider.set and the hook before Movement.start"
			)
			local _, dodgeProviders = string.gsub(port, "DodgeProvider%)%.set%(", "")
			assert(dodgeProviders == 1, "exactly one DodgeProvider install")
			assert(
				within(body, "Combat.setAttackGate(function(player, action)") < start,
				"attack gate before Movement.start"
			)
			within(body, "local mayAttack = movement.canAttack(player)")
			within(body, "healing = itemUse ~= nil and itemUse.isUsing(player),")
			assert(
				within(body, 'Combat.cancelDraw(player, "dodged")') < start,
				"dodge listener before Movement.start"
			)
			local combatClient = io.read("src/client/EldoriaCombat.client.luau")
			within(combatClient, "if itemId == nil or attackLocked(player.Character) then")
			within(combatClient, '"EldoriaActionLockUntil"')
			-- The own spear throw locks and unlocks the same way (set by EldoriaSpearThrow on this client only).
			within(combatClient, "or character:GetAttribute(THROWING_ATTRIBUTE) == true")
			within(combatClient, "or character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= nil")
			within(
				combatClient,
				"ipairs({\n\t\tACTION_LOCK_ATTRIBUTE,\n\t\tBLOCKING_ATTRIBUTE,\n\t\tGUARD_DIRECTION_ATTRIBUTE,\n\t\tTHROWING_ATTRIBUTE,\n\t})"
			)
			assert(
				not string.find(body, "HealthChanged", 1, true),
				"limp reads Health per tick, no connection"
			)
			local _, providers = string.gsub(port, "SpeedModifier%)%.set%(", "")
			assert(providers == 1, "exactly one SpeedModifier provider")
			local destroy = within(body, "child:Destroy()")
			local allowlist = within(body, "not allowed[child.Name]")
			local present = within(body, 'remote:IsA("RemoteEvent")')
			assert(gate < validate and validate < reject and reject < energy, "gate, validate, Energy check")
			assert(energy < define and define < override and override < start, "Energy before Movement.start")
			assert(
				start < allowlist and allowlist < destroy and destroy < present,
				"remote sweep after start"
			)
			within(body, "for _, name in ipairs(Adapter.MOVEMENT_REMOTES) do")
			within(body, 'GetAttributeChangedSignal("RaceId")')
			within(body, "player.CharacterAdded:Connect(onCharacter)")
			local _, starts = string.gsub(port, "\n%s*movement%.start%(%)\n", "")
			assert(starts == 1, "Movement.start must be called exactly once")
			-- The port never destroys SprintIntent or StanceIntent by name.
			for line in string.gmatch(port, "[^\n]+") do
				for _, remoteName in ipairs({ "SprintIntent", "StanceIntent", "DodgeIntent", "BlockIntent" }) do
					if string.find(line, remoteName, 1, true) then
						assert(
							not string.find(line, "Destroy", 1, true),
							remoteName .. " must not be destroyed"
						)
					end
				end
			end

			-- The port's only Humanoid writes are the two race factor attributes (speed, and since race locomotion PR1
			-- the jump factor). Intent kept: no property write of any kind; JumpPower itself stays vendor-only.
			for _, needle in ipairs({
				"%.WalkSpeed%s*=[^=]",
				"%.JumpPower%s*=[^=]",
				"%.JumpHeight%s*=[^=]",
				"%.UseJumpPower%s*=[^=]",
				"%.HipHeight%s*=[^=]",
				"%.AutoRotate%s*=[^=]",
				"%.MaxHealth%s*=[^=]",
				"%.Health%s*=[^=]",
				"SetStateEnabled",
			}) do
				assert(not string.find(port, needle), "port writes a Humanoid property: " .. needle)
			end
			local _, humanoidAttrs = string.gsub(port, "humanoid:SetAttribute%(", "")
			assert(humanoidAttrs == 2, "exactly two Humanoid attribute writes (speed factor, jump factor)")
			assert(
				string.find(
					port,
					"humanoid:SetAttribute(Adapter.JUMP_FACTOR_ATTRIBUTE, Adapter.raceJumpFactor(race))",
					1,
					true
				),
				"the jump attribute write is the sanitized race factor"
			)
			assert(
				string.find(
					port,
					"humanoid:SetAttribute(Adapter.SPEED_FACTOR_ATTRIBUTE, Adapter.raceSpeedFactor(race))",
					1,
					true
				),
				"the Humanoid write is the sanitized race factor"
			)
			assert(not string.find(port, '%.adjust%(player, "Energy"'), "the port never changes Energy")

			-- EldoriaServer boots movement after survival and halts with error().
			local server = io.read(SERVER)
			local _, calls = string.gsub(server, "SurvivorCorePort%.startMovement%(", "")
			assert(calls == 1, "startMovement must be called exactly once")
			local survivalBoot = string.find(server, "if not SurvivorCorePort.startSurvival() then", 1, true)
			local movementBoot =
				string.find(server, "if not SurvivorCorePort.startMovement() then\n\terror(", 1, true)
			assert(
				survivalBoot and movementBoot and movementBoot > survivalBoot,
				"movement boots after survival, error()"
			)

			-- Client: boolean-only intent on the SurvivorCore remote, read-only stamina bar, no SurvivorCore code.
			local client = io.read("src/client/EldoriaSprint.client.luau")
			assert(
				string.find(client, 'ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)', 1, true),
				"SurvivorCore remotes folder"
			)
			assert(string.find(client, 'remotes:WaitForChild("SprintIntent", 30)', 1, true), "SprintIntent")
			local _, fires = string.gsub(client, "FireServer%(", "")
			assert(fires == 1, "exactly one FireServer call")
			assert(string.find(client, "sprintRemote:FireServer(wants)", 1, true), "fires the boolean only")
			assert(
				string.find(client, "request(true)", 1, true)
					and string.find(client, "request(false)", 1, true),
				"wants is a boolean"
			)
			assert(string.find(client, 'GetAttributeChangedSignal("Energy")', 1, true), "reads Energy")
			for _, needle in ipairs({
				"InvokeServer",
				"WalkSpeed",
				"JumpPower",
				"SetAttribute",
				"require(remotes",
			}) do
				assert(not string.find(client, needle, 1, true), "sprint client must not use " .. needle)
			end
			-- Movement 2a stance client: toggle from the authoritative attribute, absolute boolean only, tolerant of a missing remote.
			local stance = io.read("src/client/EldoriaStance.client.luau")
			assert(
				string.find(stance, 'remotes:WaitForChild("StanceIntent", 30)', 1, true),
				"StanceIntent wait"
			)
			local _, stanceFires = string.gsub(stance, "FireServer%(", "")
			assert(stanceFires == 1, "exactly one stance FireServer call")
			assert(string.find(stance, "stanceRemote:FireServer(wants)", 1, true), "fires the boolean only")
			assert(string.find(stance, "request(not stance)", 1, true), "toggle sends the negated stance")
			assert(
				string.find(stance, "character:GetAttribute(SNEAK_ATTRIBUTE) == true", 1, true),
				"toggle reads the authoritative attribute"
			)
			assert(not string.find(stance, "sneaking =", 1, true), "no client-side stance copy")
			assert(not string.find(stance, "InputEnded", 1, true), "no hold: key release is not used")
			assert(not string.find(stance, "WindowFocusReleased", 1, true), "focus loss keeps the stance")
			assert(not string.find(stance, "CharacterAdded", 1, true), "no re-send after a respawn")
			-- Keys, open panels and typing: both actions are in the gameplay context of EldoriaInput (InputMapCases).
			assert(string.find(stance, 'EldoriaInput.on("stance"', 1, true), "toggle action")
			assert(string.find(stance, 'EldoriaInput.on("sprint"', 1, true), "the sprint action stands up")
			for _, needle in ipairs({
				"InvokeServer",
				"WalkSpeed",
				"JumpPower",
				"SetAttribute",
				'SurvivorCore"',
				"require(remotes",
			}) do
				assert(not string.find(stance, needle, 1, true), "stance client must not use " .. needle)
			end
		end,
	},
	{
		name = "Movement 2b dodge client: V/ButtonB, payload-free intent, server-confirmed finite plane dash, cleanup",
		run = function(io)
			local dodge = io.read("src/client/EldoriaDodge.client.luau")
			local function has(needle: string, message: string)
				assert(string.find(dodge, needle, 1, true), message)
			end
			has('EldoriaInput.on("dodge"', "V key and gamepad ButtonB, not while typing (InputMapCases)")
			has('remotes:WaitForChild("DodgeIntent", 30)', "DodgeIntent wait")
			local _, fires = string.gsub(dodge, "FireServer%(", "")
			assert(fires == 1, "exactly one FireServer call")
			has("dodgeRemote:FireServer()", "intent carries no argument")
			has('"EldoriaDodgeSeq"', "listens to the server sequence")
			has("GetAttributeChangedSignal(SEQ_ATTRIBUTE)", "dash starts on server confirmation")
			has('Instance.new("LinearVelocity")', "LinearVelocity dash")
			has("Enum.VelocityConstraintMode.Plane", "plane mode keeps Y free")
			has("velocity.MaxForce = ", "finite MaxForce")
			has("ForceLimitsEnabled = true", "force limits on")
			has('"EldoriaDodgeDuration"', "reads the published dash duration")
			has("character:GetAttribute(DURATION_ATTRIBUTE)", "duration read at confirmation time")
			has("DodgeDash.DEFAULTS.staleWindow", "stale confirmation window")
			has("humanoid.Died:Connect(function()", "cleanup on Died")
			has("stopDash(session)", "dash state is per character session")
			has("player.CharacterAdded:Connect(onCharacter)", "per-character setup")
			has("player.Character ~= character", "abort when the character changed during the waits")
			has("current.character == character", "double onCharacter call deduped")
			has("cleanup(current)", "cleanup on character change")
			has("task.cancel(session.dashTask)", "dash task cancelled")
			assert(not string.find(dodge, "local dashTask", 1, true), "no module-level dash task")
			assert(not string.find(dodge, "local dashVelocity", 1, true), "no module-level dash velocity")
			local movement = io.read("src/shared/SurvivorCore/systems/Movement.luau")
			assert(
				string.find(movement, 'DODGE_DURATION_ATTRIBUTE = "EldoriaDodgeDuration"', 1, true),
				"server defines EldoriaDodgeDuration"
			)
			assert(
				string.find(
					movement,
					"SetAttribute(DODGE_DURATION_ATTRIBUTE, dodgeCfg.dashDuration)",
					1,
					true
				),
				"server publishes the configured dash duration"
			)
			for _, needle in ipairs({
				"InvokeServer",
				"WalkSpeed",
				"JumpPower",
				"SetAttribute(",
				'Instance.new("RemoteEvent")',
				'Instance.new("RemoteFunction")',
				"math.huge",
			}) do
				assert(not string.find(dodge, needle, 1, true), "dodge client must not use " .. needle)
			end
			assert(not string.find(dodge, "humanoid%.%a+%s*=[^=]"), "no Humanoid property writes")
		end,
	},
	{
		name = "no numeric asset ids ship in src except the catalogued allowlist",
		run = function(io)
			local allowed = {
				["243098098"] = true, -- recorded in docs/MODEL-INVENTORY.md
				-- Blender longsword v3 (owner's upload): Model 70744798453707 holds the MeshPart with MeshId
				-- 140629651417842. Only CodeWeaponMeshes.luau references it.
				["140629651417842"] = true, -- recorded in docs/MODEL-INVENTORY.md
				-- Navigation race icons (owner upload 2026-12-23, Blender renders): src/shared/Eldoria/NavigationIcons.luau.
				["112726368403657"] = true, -- Human, assets/catalog/roblox-asset-ids.md
				["89609658122449"] = true, -- Elf
				["100663803934310"] = true, -- Orc
				["103642693639453"] = true, -- Dwarf

				-- 8 enemy weapon meshes (owner's upload). Only src/shared/Eldoria/WeaponDefs.luau references them;
				-- recorded in assets/catalog/roblox-landscape-asset-ids.md.
				["96535246178157"] = true, -- DaggerGoblin
				["84173325393176"] = true, -- HammerGoblinClubhammer
				["113444349209013"] = true, -- DaggerBandit
				["130059234091322"] = true, -- SpearBandit
				["128180145116130"] = true, -- SwordUndeadGrave
				["76557391247461"] = true, -- HammerBanditMace
				["109352758757285"] = true, -- SpearGoblin
				["117655431926824"] = true, -- HammerUndeadGravemaul
				-- The other 44 WeaponDefs meshes (uploaded 2026-12-25), same catalog file.
				["72749763678584"] = true, -- AxeDwarfBearded
				["97240490765732"] = true, -- AxeHumanHatchet
				["125281566682909"] = true, -- AxeOrcCleaver
				["121498115759447"] = true, -- AxeOrcWar
				["138454455223057"] = true, -- DaggerBanditBoot
				["70617290009443"] = true, -- DaggerBanditShort
				["78858571105033"] = true, -- DaggerBanditStiletto
				["80198156726567"] = true, -- DaggerDwarf
				["140685607858176"] = true, -- DaggerDwarfChisel
				["102948741323038"] = true, -- DaggerDwarfMining
				["132325437854479"] = true, -- DaggerElf
				["120562878987267"] = true, -- DaggerElfStiletto
				["109138116127092"] = true, -- DaggerElfThorn
				["79085659622661"] = true, -- DaggerGoblinHook
				["106016591228223"] = true, -- DaggerGoblinShiv
				["84728987873542"] = true, -- DaggerHuman
				["89061487158987"] = true, -- DaggerHumanHunting
				["140047086278974"] = true, -- DaggerHumanRondel
				["88528816806222"] = true, -- DaggerHumanShort
				["131400755611123"] = true, -- DaggerHumanThrowing
				["82639017366129"] = true, -- DaggerOrc
				["113205441115199"] = true, -- DaggerOrcBone
				["75805623230292"] = true, -- DaggerTusk
				["90155897362308"] = true, -- DaggerUndead
				["134182322329606"] = true, -- HammerDwarfGreathammer
				["139268803817264"] = true, -- HammerElfOakmace
				["110247298172859"] = true, -- HammerHumanFlangedmace
				["120626317635649"] = true, -- HammerHumanWarhammer
				["110026710425634"] = true, -- HammerOrcMaul
				["94575508320927"] = true, -- SpearDwarf
				["74567974019764"] = true, -- SpearElf
				["135799784894921"] = true, -- SpearHalberd
				["84420358714065"] = true, -- SpearHuman
				["103411409927536"] = true, -- SpearOrc
				["131782269465217"] = true, -- SpearWraith
				["73404849386313"] = true, -- SwordDwarfBroad
				["82570600738878"] = true, -- SwordDwarfShort
				["102548132259423"] = true, -- SwordElfLeafBlade
				["108426108888962"] = true, -- SwordElfShort
				["120059692235832"] = true, -- SwordGoblinRusty
				["73966172129741"] = true, -- SwordGoblinScrap
				["107001409419394"] = true, -- SwordHumanArming
				["111340888728017"] = true, -- SwordHumanBastard
				["93098504223213"] = true, -- SwordOrcSlab
				-- Ranged weapons, ammunition, staffs and shields (own work), only in CodeWeaponMeshes.luau; same catalog file.
				["91762939093934"] = true, -- HuntingCrossbow
				["86473700567982"] = true, -- CrossbowDwarfHeavy
				["130355314152836"] = true, -- StaffElfMoonwood
				["121975932516852"] = true, -- StaffHumanArchmage
				["81862012182523"] = true, -- Shortbow
				["79387176799266"] = true, -- BowElfYew
				["72098035248399"] = true, -- BowOrcHorn
				["85699438476338"] = true, -- ShieldHumanHeater
				["87291644006150"] = true, -- ShieldElfLeaf
				["94363567886959"] = true, -- ShieldDwarfIronbound
				["126032445661332"] = true, -- ShieldOrcScrapwood
				["114388364841356"] = true, -- Arrow
				["94655217487646"] = true, -- WarArrow
				["97355501430310"] = true, -- FireArrow
				["109647526589690"] = true, -- CrossbowBolt
				-- FX kit textures (own procedural work, tools/gen/fx_textures.py), only in FxDefs.luau;
				-- recorded in assets/catalog/roblox-asset-ids.md and THIRD-PARTY-NOTICES.md.
				["130784236609312"] = true, -- water_streaks
				["124667894175275"] = true, -- lava_flow
				-- ember_lance spell textures (own procedural work, tools/gen/fx_spell_textures.py), only in
				-- SpellEmberDefs.luau; recorded in assets/catalog/roblox-asset-ids.md and THIRD-PARTY-NOTICES.md.
				["90638186830010"] = true, -- ember_flame_flipbook
				["97887309341318"] = true, -- ember_fireball_flipbook
				["128878440204294"] = true, -- ember_smoke_flipbook
				["108504562238966"] = true, -- ember_glow
				["103036689939279"] = true, -- ember_spark
				["81489707657787"] = true, -- ember_ring
				["104382067859695"] = true, -- ember_rune (superseded)
				["89916287911667"] = true, -- ember_rune_v2
				-- shared spell textures (same generator), only in SpellTextureDefs.luau; same catalog and notices.
				["104261109070072"] = true, -- spell_glow
				["117663143517098"] = true, -- spell_arc_flipbook
				["98250511985517"] = true, -- spell_frost_flipbook
				["130439470089137"] = true, -- spell_wisp_flipbook
				["70382506966022"] = true, -- spell_splash_flipbook
				["92551373401512"] = true, -- spell_shard
				["72023924449861"] = true, -- spell_leaf
				["107704404242979"] = true, -- spell_petal
				["139341518724764"] = true, -- spell_droplet
				["88475850071797"] = true, -- spell_crescent
				["89663575461649"] = true, -- spell_star
				["88619817988073"] = true, -- spell_spark
				["119412576234431"] = true, -- spell_ring
				["101498965267773"] = true, -- spell_vine
				["74984069640230"] = true, -- spell_bark
				["135935489300307"] = true, -- spell_rune_frost
				["97279089847276"] = true, -- spell_rune_nature
				["102087744933743"] = true, -- spell_rune_moon
				["133528178697349"] = true, -- spell_rune_arcane
				-- Store fire textures (Creator Store model 12136850996), only in FxDefs.luau. Origin unverifiable;
				-- release-blocking exceptions in assets/catalog/license-exceptions.json (checked below).
				["11414939890"] = true,
				["11414936089"] = true,
				["11489199156"] = true,
				["11490546802"] = true,
				["14202464705"] = true,
				["18856103258"] = true,
				["251657030"] = true,
				-- Figure roster models (own work), only in src/server/FigureLibrary.luau; recorded in
				-- assets/catalog/roblox-asset-ids.md, "Race roster".
				["100093920669602"] = true, -- roster_elf_f
				-- Race and bandit figures (own work), "Robelior ready-made figures" in the catalog; the race ones are
				-- in src/server/RobeliorRaceFigureManifest.luau.
				["129003685619999"] = true, -- robelior_figure_elf v2 (no rigid cape)
				["132502298747002"] = true, -- robelior_cloak_elf (skinned)
				["72825286555710"] = true, -- robelior_figure_dwarf v2
				["109627192944807"] = true, -- robelior_mouths_human
				["78595629256002"] = true, -- robelior_mouthpack_elf
				["117780680219008"] = true, -- robelior_mouthpack_dwarf
				["99368682887136"] = true, -- robelior_mouthpack_orc
				["88132176182433"] = true, -- robelior_figure_orc
				["105746221831927"] = true, -- kit_robelior_orc
				["71893974077487"] = true, -- robelior_mouths_orc
				["114153927399013"] = true, -- robelior_cloak_human_m_knight (skinned)
				["138253540225453"] = true, -- kit_robelior_human_m_leather
				["90022314686970"] = true, -- robelior_cloak_human_m_leather (skinned)
				["88602491481972"] = true, -- robelior_bandit_a
				["127684222239556"] = true, -- robelior_bandit_b
				["78838652016443"] = true, -- robelior_bandit_c
				["120217995772565"] = true, -- robelior_bandit_d
				["130698752641485"] = true, -- robelior_bandit_e
				["109278802390473"] = true, -- robelior_bandit_f
				["108215826874491"] = true, -- wildlife creatures-deer-v1 fur, assets/catalog/roblox-asset-ids.md
				["131860023049659"] = true, -- wildlife creatures-deer-v1 fur2, assets/catalog/roblox-asset-ids.md
				["116036412937194"] = true, -- wildlife creatures-roedeer-v1 fur, assets/catalog/roblox-asset-ids.md
				["80060817170620"] = true, -- wildlife creatures-roedeer-v1 fur2, assets/catalog/roblox-asset-ids.md
				["102309597400893"] = true, -- wildlife creatures-rabbit-v1 fur, assets/catalog/roblox-asset-ids.md
				["118744979473358"] = true, -- wildlife creatures-rabbit-v1 fur2, assets/catalog/roblox-asset-ids.md
				["112105981467244"] = true, -- wildlife creatures-wolf-v1 fur, assets/catalog/roblox-asset-ids.md
				["133244102577103"] = true, -- wildlife creatures-wolf-v1 fur2, assets/catalog/roblox-asset-ids.md
				["114032406348678"] = true, -- wildlife creatures-wolf-v1 toy1, assets/catalog/roblox-asset-ids.md
				["130821780693431"] = true, -- wildlife creatures-pig-v1 fur, assets/catalog/roblox-asset-ids.md
				["89776767392487"] = true, -- wildlife creatures-pig-v1 fur2, assets/catalog/roblox-asset-ids.md
				["128274815488680"] = true, -- wildlife creatures-sheep-v1 fur, assets/catalog/roblox-asset-ids.md
				["103401732480307"] = true, -- wildlife creatures-goat-v1 fur, assets/catalog/roblox-asset-ids.md
				["119831940106163"] = true, -- wildlife creatures-cow-v1 fur, assets/catalog/roblox-asset-ids.md
				["136164507191009"] = true, -- wildlife creatures-cow-v1 fur2, assets/catalog/roblox-asset-ids.md
				["136532392423145"] = true, -- wildlife creatures-horse-v1 fur, assets/catalog/roblox-asset-ids.md
				["95734697232570"] = true, -- wildlife creatures-horse-v1 fur2, assets/catalog/roblox-asset-ids.md
				["87614297042913"] = true, -- wildlife creatures-hen-v1 fur, assets/catalog/roblox-asset-ids.md
				["71255485119926"] = true, -- wildlife creatures-rooster-v1 fur, assets/catalog/roblox-asset-ids.md
				["123707382048571"] = true, -- wildlife creatures-goose-v1 fur, assets/catalog/roblox-asset-ids.md
				["102685037446303"] = true, -- wildlife creatures-deer-v1, assets/catalog/roblox-asset-ids.md
				["111552405147288"] = true, -- wildlife creatures-roedeer-v1, assets/catalog/roblox-asset-ids.md
				["103674516194980"] = true, -- wildlife creatures-rabbit-v1, assets/catalog/roblox-asset-ids.md
				["81354793632023"] = true, -- wildlife creatures-wolf-v1, assets/catalog/roblox-asset-ids.md
				["92413348831447"] = true, -- kit_human_m (own work), "Human modular parts" in the catalog
				["71970169358468"] = true, -- kit_human_f (own work), "Human modular parts" in the catalog
				["121604607545293"] = true, -- kit_bandit (own work), "Bandit modular parts" in the catalog
				-- Enemy models (own work), only in src/server/EnemyRigData.luau; recorded in
				-- assets/catalog/roblox-asset-ids.md, "Enemy models v3".
				["73949395468578"] = true, -- orc_warrior_common
				["137211204509314"] = true, -- orc_warrior_rare
				["99857538161772"] = true, -- orc_raider_light
				["113034952722734"] = true, -- skeleton_warrior_common
				["115128357887852"] = true, -- skeleton_warrior_uncommon
				["73386239428231"] = true, -- skeleton_warrior_rare
				["88850982380041"] = true, -- skeleton_warrior_legendary
				["118553456968865"] = true, -- minotaur_brute_uncommon
				["86169978859342"] = true, -- cave_troll_common
				["131999231066908"] = true, -- goblin_common
				["77454392780989"] = true, -- goblin_uncommon
				["138751681852752"] = true, -- goblin_rare
				["71887532369764"] = true, -- goblin_legendary
				["131752748331372"] = true, -- kobold_common
				["87492535106177"] = true, -- kobold_uncommon
				["138932260110483"] = true, -- kobold_rare
				["127945927297841"] = true, -- kobold_legendary
				["98645334993940"] = true, -- zombie_common
				["135058180360782"] = true, -- zombie_uncommon
				["120588061927013"] = true, -- zombie_rare
				["95079413943927"] = true, -- zombie_legendary
				["99190519061652"] = true, -- skeleton_archer_common
				["70541677870307"] = true, -- skeleton_archer_uncommon
				["132817438054678"] = true, -- skeleton_archer_rare
				["72250951096988"] = true, -- skeleton_archer_legendary
				["79430215977619"] = true, -- bandit_common
				["131212014907459"] = true, -- bandit_uncommon
				["84646406025020"] = true, -- bandit_rare
				["99274227483977"] = true, -- bandit_legendary
				["133341892865873"] = true, -- orc_shaman_common
				["90597327001099"] = true, -- orc_shaman_uncommon
				["108784591223706"] = true, -- orc_shaman_rare
				["91463099352888"] = true, -- orc_shaman_legendary
				["131622287473923"] = true, -- shadow_cultist_common
				["122755892021538"] = true, -- shadow_cultist_uncommon
				["119295462064384"] = true, -- shadow_cultist_rare
				["112781661470317"] = true, -- shadow_cultist_legendary
				["134590592423220"] = true, -- necromancer_common
				["101770844984882"] = true, -- necromancer_uncommon
				["83205744211544"] = true, -- necromancer_rare
				["96190024148661"] = true, -- necromancer_legendary
				["122709265305489"] = true, -- axe_knight_common
				-- Hub hideout models (own work), only in src/shared/Eldoria/HideoutModels.luau; recorded in
				-- assets/catalog/roblox-landscape-asset-ids.md, "Hub hideout".
				["135629253292812"] = true, -- hideout-campfire
				["88964058392033"] = true, -- hideout-tent
				["102928420577088"] = true, -- hideout-house
			}
			local exceptions = io.decodeJson(io.read("assets/catalog/license-exceptions.json"))
			for _, id in ipairs({
				"11414939890",
				"11414936089",
				"11489199156",
				"11490546802",
				"14202464705",
				"18856103258",
				"251657030",
			}) do
				local entry = exceptions.assets[id]
				assert(entry ~= nil, id .. " needs a license exception entry")
				for _, field in ipairs({ "owner", "rationale", "approval", "expiry" }) do
					assert(
						type(entry[field]) == "string" and entry[field] ~= "",
						id .. " exception needs " .. field
					)
				end
				assert(entry.releaseBlocking == true, id .. " exception must be releaseBlocking")
			end
			local files = io.listAll("src")
			assert(#files >= 100, "asset walk visited only " .. #files .. " files")
			local seen = {}
			-- Sound ids live only in SoundDefs; SoundCases checks source, author and licence of each catalog row.
			local audioCatalog = io.read("assets/catalog/roblox-audio-asset-ids.md")
			-- Item icon image ids live only in ItemIconImages; each must be a row of the "Item icon images" catalog table.
			local assetCatalog = io.read("assets/catalog/roblox-asset-ids.md")
			-- Race UI art ids live only in UiRaceFrameImages; each must be a row `| name | digits | file` of its catalog.
			local raceCatalog = io.read("assets/catalog/ui-race-asset-ids.md")
			for _, path in ipairs(files) do
				seen[path] = true
				local isSoundDefs = path == "src/shared/Eldoria/SoundDefs.luau"
				local isItemIconImages = path == "src/shared/Eldoria/ItemIconImages.luau"
				local isUiFrameImages = path == "src/shared/Eldoria/UiFrameImages.luau"
				local isHudIconAtlas = path == "src/shared/Eldoria/HudIconAtlas.luau"
				local isUiRaceImages = path == "src/shared/Eldoria/UiRaceFrameImages.luau"
				for _, id in ipairs(scanAssetIds(io.read(path))) do
					local catalogued = (
						isSoundDefs
						and string.find(audioCatalog, "`rbxassetid://" .. id .. "`", 1, true) ~= nil
					)
						or (isItemIconImages and string.find(
							assetCatalog,
							"| `rbxassetid://" .. id .. "` | `assets/ui/item-icons/",
							1,
							true
						) ~= nil)
						or (isUiFrameImages and string.find(
							assetCatalog,
							"| `rbxassetid://" .. id .. "` | `assets/ui/frames/",
							1,
							true
						) ~= nil)
						or (isHudIconAtlas and string.find(
							raceCatalog,
							"| " .. id .. " | assets/ui/hud-icons/",
							1,
							true
						) ~= nil)
						or (
							isUiRaceImages
							and string.find(raceCatalog, "| [%a%-]+ | " .. id .. " | %a+/") ~= nil
						)
					assert(
						allowed[id] or catalogued,
						path
							.. " references uncatalogued asset id "
							.. id
							.. "; add it to the asset catalog and THIRD-PARTY-NOTICES.md first (AGENTS.md, docs/SECURITY-AND-LICENSING.md)"
					)
				end
			end
			assert(seen["src/shared/SurvivorCore/stats/StatDefs.luau"], "walk must include StatDefs")
			assert(
				seen["src/shared/SurvivorCore/shared/MovementConfig.luau"],
				"walk must include MovementConfig"
			)
		end,
	},
	{
		name = "asset id scanner flags numeric ids and ignores engine paths and placeholders",
		run = function()
			for _, bad in ipairs({
				'Icon = "rbxassetid://123456"',
				'x = "rbxthumb://type=Asset&id=987654&w=150&h=150"',
				'u = "https://assetdelivery.roblox.com/v1/asset/?id=555666"',
				"InsertService:LoadAsset(1)\nlocal m = fromAssetId( 777888 )",
				"SoundId = 1234567",
			}) do
				assert(#scanAssetIds(bad) == 1, "scanner must flag: " .. bad)
			end
			for _, good in ipairs({
				'p = "rbxasset://sounds/action_jump.mp3"',
				"-- format rbxassetid://<id> or rbxassetid://…",
				'pattern = "rbxassetid://(%d+)"',
				'Icon = ""',
				"UserId = 12",
			}) do
				assert(#scanAssetIds(good) == 0, "scanner must pass: " .. good)
			end
		end,
	},
}

return cases
