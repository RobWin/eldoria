-- Lune test entry point: executes real ItemData with Lune's Roblox datatype.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local serde = require("@lune/serde")

local cases = require("./shared/CatalogCases")
local catalog = luau.load(fs.readFile("src/shared/Eldoria/ItemData.luau"), {
	debugName = "ItemData",
	environment = { Color3 = roblox.Color3 },
	injectGlobals = true,
})()

local quickSelect = luau.load(fs.readFile("src/shared/Eldoria/QuickSelect.luau"), {
	debugName = "QuickSelect",
	injectGlobals = true,
})()
local cooldownGate = luau.load(fs.readFile("src/shared/Eldoria/CooldownGate.luau"), {
	debugName = "CooldownGate",
	injectGlobals = true,
})()

local inventorySchema = luau.load(fs.readFile("src/shared/Eldoria/InventorySchema.luau"), {
	debugName = "InventorySchema",
	injectGlobals = true,
})()

-- Each entry runs against the module it targets.
local suites = {}
for _, case in ipairs(cases) do
	table.insert(suites, { case = case, subject = catalog })
end
for _, case in ipairs(require("./shared/QuickSelectCases")) do
	table.insert(suites, { case = case, subject = quickSelect })
end

for _, case in ipairs(require("./shared/CooldownGateCases")) do
	table.insert(suites, { case = case, subject = cooldownGate })
end

local hitFeedback = luau.load(fs.readFile("src/shared/Eldoria/HitFeedback.luau"), {
	debugName = "HitFeedback",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/HitFeedbackCases")) do
	table.insert(suites, { case = case, subject = hitFeedback })
end

local meleeCombo = luau.load(fs.readFile("src/shared/Eldoria/MeleeCombo.luau"), {
	debugName = "MeleeCombo",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MeleeComboCases")) do
	table.insert(suites, { case = case, subject = meleeCombo })
end

-- Procedural melee swing: pure pose evaluation, MeleeAnimations data rules and source guards.
local meleeSwingPose = luau.load(fs.readFile("src/shared/Eldoria/MeleeSwingPose.luau"), {
	debugName = "MeleeSwingPose",
	injectGlobals = true,
})()
local meleeAnimations = luau.load(fs.readFile("src/shared/Eldoria/MeleeAnimations.luau"), {
	debugName = "MeleeAnimations",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MeleeSwingPoseCases")) do
	table.insert(suites, {
		case = case,
		subject = { pose = meleeSwingPose, animations = meleeAnimations, read = fs.readFile },
	})
end

for _, case in ipairs(require("./shared/InventorySchemaCases")) do
	table.insert(suites, {
		case = case,
		subject = { schema = inventorySchema, getItem = catalog.Get, items = catalog.Items },
	})
end

-- GridInventory (pure grid core) is owned by a parallel change; wired when the module exists.
if
	fs.isFile("src/shared/Eldoria/GridInventory.luau") and fs.isFile("tests/shared/GridInventoryCases.luau")
then
	local gridInventory = luau.load(fs.readFile("src/shared/Eldoria/GridInventory.luau"), {
		debugName = "GridInventory",
		injectGlobals = true,
	})()
	for _, case in ipairs(require("./shared/GridInventoryCases")) do
		table.insert(suites, { case = case, subject = gridInventory })
	end
end

-- SurvivorCore Layer 1 adapter (pure): ItemData mapping, v1 round trip, write-resume decision.
local survivorCoreAdapter = luau.load(fs.readFile("src/shared/Eldoria/SurvivorCoreAdapter.luau"), {
	debugName = "SurvivorCoreAdapter",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SurvivorCoreAdapterCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			getItem = catalog.Get,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 3c: strict achievement validation and the panel view model (pure).
local achievementDefs = luau.load(fs.readFile("src/shared/Eldoria/AchievementDefs.luau"), {
	debugName = "AchievementDefs",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/AchievementCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			defs = achievementDefs,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 4B: strict quest validation, the reward once-guard and payout, the quest view model (pure).
local questDefs = luau.load(fs.readFile("src/shared/Eldoria/QuestDefs.luau"), {
	debugName = "QuestDefs",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/QuestCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			quests = questDefs,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 5B: strict food/water validation, restore deltas and the no-effect refusal (pure).
local survivalDefs = luau.load(fs.readFile("src/shared/Eldoria/SurvivalDefs.luau"), {
	debugName = "SurvivalDefs",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SurvivalItemCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			adapter = survivorCoreAdapter,
			survival = survivalDefs,
			items = catalog.Items,
			recipes = catalog.Recipes,
		},
	})
end

-- Layer 6: movement stat/config validation and the race speed-factor clamp (pure), against RaceData.
local raceData = luau.load(fs.readFile("src/shared/Eldoria/RaceData.luau"), {
	debugName = "RaceData",
	environment = { Color3 = roblox.Color3 },
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/MovementCases")) do
	table.insert(suites, { case = case, subject = { adapter = survivorCoreAdapter, races = raceData } })
end

-- Vendored SurvivorCore: provenance plus the mapping, single-authority and read-only-persistence guards.
local function listLuau(directory: string, out: { string }?): { string }
	local result = out or {}
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if path == "src/shared/SurvivorCore" then
			-- moved SurvivorCore tree is not Eldoria-owned scan scope until slice S3
			continue
		elseif fs.isDir(path) then
			listLuau(path, result)
		elseif string.match(name, "%.luau$") then
			table.insert(result, path)
		end
	end
	return result
end
-- Unfiltered walk for guards that must also cover src/shared/SurvivorCore (no skip).
local function listAll(directory: string, out: { string }?): { string }
	local result = out or {}
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			listAll(path, result)
		elseif string.match(name, "%.luau$") or string.match(name, "%.json$") then
			table.insert(result, path)
		end
	end
	return result
end
local function countFiles(directory: string): number
	local n = 0
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			n += countFiles(path)
		else
			n += 1
		end
	end
	return n
end
local guardIo = {
	read = fs.readFile,
	exists = fs.isFile,
	countFiles = countFiles,
	list = listLuau,
	listAll = listAll,
	decodeJson = function(text: string): any
		return serde.decode("json", text)
	end,
}
for _, case in ipairs(require("./shared/SurvivorCoreGuardCases")) do
	table.insert(suites, { case = case, subject = guardIo })
end
for _, case in ipairs(require("./shared/RaceBodyCases")) do
	table.insert(suites, { case = case, subject = guardIo })
end
for _, case in ipairs(require("./shared/EnemyPlacementCases")) do
	table.insert(suites, { case = case, subject = guardIo })
end

-- UI foundation: pure theme/icon/layout data plus source guards for UiKit and the gallery.
local uiTheme = luau.load(fs.readFile("src/shared/Eldoria/UiTheme.luau"), {
	debugName = "UiTheme",
	injectGlobals = true,
})()
local itemIcons = luau.load(fs.readFile("src/shared/Eldoria/ItemIcons.luau"), {
	debugName = "ItemIcons",
	injectGlobals = true,
})()
local uiLayout = luau.load(fs.readFile("src/shared/Eldoria/UiLayout.luau"), {
	debugName = "UiLayout",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/UiKitCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			icons = itemIcons,
			theme = uiTheme,
			layout = uiLayout,
			items = catalog.Items,
			read = fs.readFile,
		},
	})
end

-- U3: character sheet and crafting helpers (UiLayout) plus source guards for the new module.
for _, case in ipairs(require("./shared/CharacterSheetCases")) do
	table.insert(suites, {
		case = case,
		subject = { layout = uiLayout, read = fs.readFile },
	})
end

-- G2a: pure per-player layout owner on GridInventory, against the real ItemData footprints.
local gridInventoryForOwner = luau.load(fs.readFile("src/shared/Eldoria/GridInventory.luau"), {
	debugName = "GridInventory",
	injectGlobals = true,
})()
local gridOwner = luau.load(fs.readFile("src/shared/Eldoria/GridOwner.luau"), {
	debugName = "GridOwner",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GridOwnerCases")) do
	table.insert(suites, {
		case = case,
		subject = { owner = gridOwner, grid = gridInventoryForOwner, items = catalog.Items },
	})
end

-- Game mode rules (normal mode has no Hunger/Thirst; hardcore mode does) and its source gates.
local gameMode = luau.load(fs.readFile("src/shared/Eldoria/GameMode.luau"), {
	debugName = "GameMode",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GameModeCases")) do
	table.insert(suites, { case = case, subject = { mode = gameMode, read = fs.readFile } })
end

-- L7b-1: pure ground-bag core (ADR 0021) plus source guards.
local groundBagCore = luau.load(fs.readFile("src/shared/Eldoria/GroundBagCore.luau"), {
	debugName = "GroundBagCore",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GroundBagCoreCases")) do
	table.insert(suites, {
		case = case,
		subject = { core = groundBagCore, read = fs.readFile, list = listLuau },
	})
end

-- L7b-2: ground-bag service (injected fakes; the module requires nothing).
local groundBagService = luau.load(fs.readFile("src/server/GroundBagService.luau"), {
	debugName = "GroundBagService",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/GroundBagServiceCases")) do
	table.insert(suites, {
		case = case,
		subject = { service = groundBagService, core = groundBagCore, read = fs.readFile, list = listLuau },
	})
end

-- G2b-1: pure capacity gate plus the vendor Inventory seam. The REAL vendor systems/Inventory.luau is
-- loaded in Lune with a fake Roblox environment (fake Player attributes and registries); each call
-- returns a fresh module copy so the module-level state (started, capacity gate) is isolated.
local inventoryTypesForVendor = luau.load(fs.readFile("src/shared/SurvivorCore/shared/InventoryTypes.luau"), {
	debugName = "InventoryTypes",
	injectGlobals = true,
})()
local inventoryGate = luau.load(fs.readFile("src/shared/Eldoria/InventoryGate.luau"), {
	debugName = "InventoryGate",
	injectGlobals = true,
})()
local function newVendor(extraDefs)
	local function node(path)
		return setmetatable({ _path = path }, {
			__index = function(_, key)
				local nextPath = table.clone(path)
				if key == "Parent" then
					table.remove(nextPath)
				else
					table.insert(nextPath, key)
				end
				return node(nextPath)
			end,
		})
	end
	local defs = {}
	for id in pairs(catalog.Items) do
		defs[id] = { id = id, stack = 2147483647 }
	end
	for id, def in pairs(extraDefs or {}) do
		defs[id] = def
	end
	local noop = function() end
	local fakes = {
		registries = {
			Items = {
				get = function(id)
					return defs[id]
				end,
				getAll = function()
					return defs
				end,
			},
		},
		["systems/SurvivalStats"] = {},
		["shared/InventoryConfig"] = {
			get = function()
				return {
					BasePocketSlots = 64,
					BasePocketWeight = 1000,
					HotbarSize = 9,
					UseCooldownSeconds = 0,
				}
			end,
		},
		["shared/InventoryTypes"] = inventoryTypesForVendor,
		["shared/ItemData"] = { publish = noop },
		["shared/Remotes"] = {
			event = function()
				return { OnServerEvent = { Connect = noop } }
			end,
		},
		["foundation/Hooks"] = { run = noop },
		["foundation/EventBridge"] = { fire = noop },
	}
	local fakeGame = {
		GetService = function(_, name)
			if name == "Players" then
				return {
					GetPlayers = function()
						return {}
					end,
					PlayerAdded = { Connect = noop },
					PlayerRemoving = { Connect = noop },
				}
			end
			return {
				IsServer = function()
					return true
				end,
			}
		end,
	}
	local function fakeRequire(target)
		local fake = fakes[table.concat(target._path, "/")]
		assert(fake ~= nil, "vendor requires an unknown module: " .. table.concat(target._path, "/"))
		return fake
	end
	local inventory = luau.load(fs.readFile("src/shared/SurvivorCore/systems/Inventory.luau"), {
		debugName = "VendorInventory",
		injectGlobals = true,
		environment = { game = fakeGame, script = node({ "systems", "Inventory" }), require = fakeRequire },
	})()
	inventory.start()
	-- G2b-2b-1: the REAL vendor systems/Crafting.luau bound to this inventory copy (fake Recipes).
	local function loadCrafting(recipes)
		local cfakes = table.clone(fakes)
		cfakes["systems/Inventory"] = inventory
		cfakes.registries = {
			Items = fakes.registries.Items,
			Recipes = {
				get = function(id)
					return recipes[id]
				end,
				getAll = function()
					return recipes
				end,
			},
		}
		cfakes["shared/RecipeData"] = { publish = noop }
		cfakes["shared/CraftingConfig"] = {
			get = function()
				return {}
			end,
		}
		local function craftingRequire(target)
			local fake = cfakes[table.concat(target._path, "/")]
			assert(
				fake ~= nil,
				"vendor Crafting requires an unknown module: " .. table.concat(target._path, "/")
			)
			return fake
		end
		return luau.load(fs.readFile("src/shared/SurvivorCore/systems/Crafting.luau"), {
			debugName = "VendorCrafting",
			injectGlobals = true,
			environment = {
				game = fakeGame,
				script = node({ "systems", "Crafting" }),
				require = craftingRequire,
			},
		})()
	end
	local function newPlayer(maxSlots)
		local attrs = {}
		local player = {}
		function player.GetAttribute(_, key)
			return attrs[key]
		end
		function player.SetAttribute(_, key, value)
			attrs[key] = value
		end
		function player.GetAttributes()
			return table.clone(attrs)
		end
		attrs.MaxInvSlots = maxSlots
		attrs.MaxCarryWeight = 1000
		attrs.CarryWeight = 0
		return player
	end
	return inventory, newPlayer, loadCrafting
end
for _, case in ipairs(require("./shared/InventoryGateCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			items = catalog.Items,
			newVendor = newVendor,
			adapter = survivorCoreAdapter,
			read = fs.readFile,
			listAll = listAll,
		},
	})
end

-- G2b-2b-1: pure grant logic of the Port (InventoryGrants) on the REAL vendor Inventory + Crafting.
local inventoryGrants = luau.load(fs.readFile("src/shared/Eldoria/InventoryGrants.luau"), {
	debugName = "InventoryGrants",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryGrantsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			grants = inventoryGrants,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			items = catalog.Items,
			newVendor = newVendor,
			read = fs.readFile,
		},
	})
end

-- G2b-2b-2: pure world grant rules (fake clock) plus source guards for the world grant call sites.
local worldGrantRules = luau.load(fs.readFile("src/shared/Eldoria/WorldGrantRules.luau"), {
	debugName = "WorldGrantRules",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/WorldGrantRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = { rules = worldGrantRules, read = fs.readFile, listAll = listAll },
	})
end

-- G2b-2b-3a: pure spill rules (fake RNG, fake spawn) plus source guards for the spill wiring.
local spillRules = luau.load(fs.readFile("src/shared/Eldoria/SpillRules.luau"), {
	debugName = "SpillRules",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SpillRulesCases")) do
	table.insert(suites, {
		case = case,
		subject = { rules = spillRules, core = groundBagCore, read = fs.readFile, listAll = listAll },
	})
end

-- P0: grid-inventory command protocol (pure).
local inventoryProtocol = luau.load(fs.readFile("src/shared/Eldoria/InventoryProtocol.luau"), {
	debugName = "InventoryProtocol",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryProtocolCases")) do
	table.insert(suites, { case = case, subject = inventoryProtocol })
end

-- G3a (BEGIN, server worker): grid commands without a remote (gate revision/layout/view, pinned
-- removal, drop core). Integrator: merge with the G4 worker's registrations.
for _, case in ipairs(require("./shared/InventoryG3aCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			protocol = inventoryProtocol,
			items = catalog.Items,
			newVendor = newVendor,
			read = fs.readFile,
		},
	})
end
-- G3a (END)

-- G4a (client worker block): grid inventory layout maths, view model and source guards.
for _, case in ipairs(require("./shared/UiLayoutCases")) do
	table.insert(suites, {
		case = case,
		subject = { layout = uiLayout, protocol = inventoryProtocol, read = fs.readFile },
	})
end

-- G3b-1 (BEGIN, server worker): InventoryCommands handler without a remote (real vendor, gate,
-- grants and ground-bag service with fakes; fake clock). Wiring into EldoriaServer is G3b-2.
local inventoryCommands = luau.load(fs.readFile("src/server/InventoryCommands.luau"), {
	debugName = "InventoryCommands",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/InventoryCommandsCases")) do
	table.insert(suites, {
		case = case,
		subject = {
			commands = inventoryCommands,
			service = groundBagService,
			core = groundBagCore,
			gate = inventoryGate,
			owner = gridOwner,
			grid = gridInventoryForOwner,
			grants = inventoryGrants,
			protocol = inventoryProtocol,
			items = catalog.Items,
			newVendor = newVendor,
			read = fs.readFile,
		},
	})
end
-- G3b-1 (END)

-- Pure monetization policy; no runtime shop is wired here.
local policyGate = luau.load(fs.readFile("src/server/PolicyGate.luau"), {
	debugName = "PolicyGate",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/PolicyGateCases")) do
	table.insert(suites, { case = case, subject = policyGate })
end

local passed, failed = 0, 0
for _, entry in ipairs(suites) do
	local case = entry.case
	local ok, err = pcall(case.run, entry.subject)
	if ok then
		passed += 1
		print("PASS " .. case.name)
	else
		failed += 1
		warn("FAIL " .. case.name .. ": " .. tostring(err))
	end
end
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 or passed == 0 then
	process.exit(1)
end
