-- Lune test entry point: executes real ItemData with Lune's Roblox datatype.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")

local cases = require("./shared/CatalogCases")
local catalog = luau.load(fs.readFile("src/shared/Eldoria/ItemData.luau"), {
	debugName = "ItemData",
	environment = { Color3 = roblox.Color3 },
	injectGlobals = true,
})()

local passed, failed = 0, 0
for _, case in ipairs(cases) do
	local ok, err = pcall(case.run, catalog)
	if ok then
		passed += 1
		print("PASS " .. case.name)
	else
		failed += 1
		warn("FAIL " .. case.name .. ": " .. tostring(err))
	end
end
-- Pure policy module (ADR 0005): Lune only, no Roblox environment needed.
do
	local policyCases = require("./shared/PolicyGateCases")
	local policyGate = luau.load(fs.readFile("src/server/PolicyGate.luau"), {
		debugName = "PolicyGate",
		injectGlobals = true,
	})()
	for _, case in ipairs(policyCases) do
		local ok, err = pcall(case.run, policyGate)
		if ok then
			passed += 1
			print("PASS " .. case.name)
		else
			failed += 1
			warn("FAIL " .. case.name .. ": " .. tostring(err))
		end
	end
end
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 or passed == 0 then
	process.exit(1)
end
