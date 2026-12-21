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

for _, case in ipairs(require("./shared/InventorySchemaCases")) do
	table.insert(suites, {
		case = case,
		subject = { schema = inventorySchema, getItem = catalog.Get, items = catalog.Items },
	})
end

-- Settlement (pure, unwired stash + first upgrade, #2); shape-compat test also needs InventorySchema.
local settlement = luau.load(fs.readFile("src/shared/Eldoria/Settlement.luau"), {
	debugName = "Settlement",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/SettlementCases")) do
	table.insert(suites, {
		case = case,
		subject = { settlement = settlement, schema = inventorySchema, getItem = catalog.Get },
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

-- Pure monetization policy; no runtime shop is wired here.
local policyGate = luau.load(fs.readFile("src/server/PolicyGate.luau"), {
	debugName = "PolicyGate",
	injectGlobals = true,
})()
for _, case in ipairs(require("./shared/PolicyGateCases")) do
	table.insert(suites, { case = case, subject = policyGate })
end

-- Unwired, modified ProfileStore (ADR-0019): lifecycle (require has no side effects, Start() does the work) under recording fakes.
local function loadProfileStore(isStudio: boolean): any
	local rec = {
		services = {} :: { [string]: boolean },
		getDataStore = {} :: { string },
		setAsync = {} :: { { store: string, key: string } },
		heartbeatConnects = 0,
		bindToClose = 0,
		messagingCalls = 0,
		module = nil :: any,
	}
	local fakeServices: { [string]: any } = {
		DataStoreService = {
			GetDataStore = function(_, name: string)
				table.insert(rec.getDataStore, name)
				return {
					SetAsync = function(_, key: string)
						table.insert(rec.setAsync, { store = name, key = key })
					end,
				}
			end,
		},
		MessagingService = {
			SubscribeAsync = function()
				rec.messagingCalls += 1
			end,
			PublishAsync = function()
				rec.messagingCalls += 1
			end,
		},
		HttpService = {},
		RunService = {
			IsStudio = function()
				return isStudio
			end,
			Heartbeat = {
				Connect = function()
					rec.heartbeatConnects += 1
					return { Disconnect = function() end }
				end,
			},
		},
	}
	local fakeGame = {
		PlaceId = 0,
		JobId = "test-job",
		GetService = function(_, name: string)
			rec.services[name] = true
			return fakeServices[name]
		end,
		BindToClose = function()
			rec.bindToClose += 1
		end,
	}
	local fakeTask = {
		spawn = function(fn: any, ...)
			fn(...)
		end,
		wait = function()
			return 0
		end,
	}
	rec.module = luau.load(fs.readFile("src/server/ProfileStore.luau"), {
		debugName = "ProfileStore",
		environment = {
			game = fakeGame,
			script = { Name = "ProfileStore" },
			task = fakeTask,
			Instance = {
				new = function()
					return { SetExperimentalFeatures = function() end }
				end,
			},
		},
		injectGlobals = true,
	})()
	return rec
end
for _, case in ipairs(require("./shared/ProfileStoreLoadCases")) do
	table.insert(suites, { case = case, subject = { load = loadProfileStore } })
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
