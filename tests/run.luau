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
		subject = { adapter = survivorCoreAdapter, getItem = catalog.Get, items = catalog.Items },
	})
end

-- Vendored SurvivorCore: provenance plus the mapping, single-authority and read-only-persistence guards.
local function listLuau(directory: string, out: { string }?): { string }
	local result = out or {}
	for _, name in ipairs(fs.readDir(directory)) do
		local path = directory .. "/" .. name
		if fs.isDir(path) then
			listLuau(path, result)
		elseif string.match(name, "%.luau$") then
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
local vendorIo = {
	read = fs.readFile,
	exists = fs.isFile,
	countFiles = countFiles,
	list = listLuau,
	decodeJson = function(text: string): any
		return serde.decode("json", text)
	end,
}
for _, case in ipairs(require("./shared/VendorSurvivorCoreCases")) do
	table.insert(suites, { case = case, subject = vendorIo })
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
