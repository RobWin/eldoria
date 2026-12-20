-- Validates that the expected source files exist and the project remains code-only Rojo.
local fs = require("@lune/fs")
local process = require("@lune/process")
local stdio = require("@lune/stdio")
local serde = require("@lune/serde")

local expected = {
	"src/server/EldoriaServer.server.luau",
	"src/server/EldoriaRaceSystem.server.luau",
	"src/server/EldoriaLootChests.server.luau",
	"src/server/EldoriaPersistence.server.luau",
	"src/server/EldoriaDayNight.server.luau",
	"src/server/EldoriaPickups.server.luau",
	"src/server/EldoriaHotbar.server.luau",
	"src/server_storage/EldoriaArtDirection.luau",
	"src/server_storage/EldoriaAssets/AssetLibrary.luau",
	"src/server_storage/EldoriaAssets/ImportGuide.luau",
	"src/client/EldoriaClient.client.luau",
	"src/client/EldoriaRaceUI.client.luau",
	"src/client/EldoriaWeatherFX.client.luau",
	"src/client/EldoriaHotbar.client.luau",
	"src/client/EldoriaCombat.client.luau",
	"src/client/EldoriaHitFeedback.client.luau",
	"src/client/EldoriaHarvest.client.luau",
	"src/client/EldoriaAchievements.client.luau",
	"src/shared/Eldoria/AchievementDefs.luau",
	"src/client/EldoriaQuests.client.luau",
	"src/shared/Eldoria/QuestDefs.luau",
	"src/shared/Eldoria/HitFeedback.luau",
	"src/shared/Eldoria/MeleeCombo.luau",
	"src/shared/Eldoria/MeleeAnimations.luau",
	"src/client/MeleeAnimator.luau",
	"src/shared/Eldoria/ItemData.luau",
	"src/shared/Eldoria/RaceData.luau",
	"src/shared/Eldoria/CreatureFactory.luau",
	"src/shared/Eldoria/QuickSelect.luau",
	"src/shared/Eldoria/CooldownGate.luau",
	"src/shared/Eldoria/InventorySchema.luau",
	"src/shared/Eldoria/GridInventory.luau",
	"src/shared/Eldoria/SurvivorCoreAdapter.luau",
	"src/server/EldoriaSurvivorCorePort.luau",
	"src/server/EldoriaRegen.server.luau",
	"src/client/EldoriaSurvival.client.luau",
	"src/shared/Eldoria/SurvivalDefs.luau",
	"src/client/EldoriaSprint.client.luau",
}

local missing = {}
for _, path in ipairs(expected) do
	if not fs.isFile(path) then
		table.insert(missing, path)
	end
end

if #missing > 0 then
	for _, path in ipairs(missing) do
		stdio.ewrite("Missing expected source file: " .. path .. "\n")
	end
	process.exit(1)
end

-- Vendored SurvivorCore: pin recorded, license present, mapped only as described below.
local vendorPin = "a0133473e3ce93fc805c9faf872cb750df1e11f5"
for _, path in ipairs({ "vendor/SurvivorCore/LICENSE", "vendor/SurvivorCore/VENDORED.md" }) do
	if not fs.isFile(path) then
		stdio.ewrite("Missing vendor file: " .. path .. "\n")
		process.exit(1)
	end
end
if not string.find(fs.readFile("vendor/SurvivorCore/VENDORED.md"), vendorPin, 1, true) then
	stdio.ewrite("VENDORED.md does not record pin " .. vendorPin .. "\n")
	process.exit(1)
end
-- Layer 1 (flag off by default): only src/shared/SurvivorCore is mapped, as
-- ReplicatedStorage.SurvivorCore; client modules and ToolEquip are glob-ignored, no Templates.
local projectText = fs.readFile("default.project.json")
local project = serde.decode("json", projectText)
local mapped = project.tree.ReplicatedStorage.SurvivorCore
local ignores = project.globIgnorePaths or {}
local _, vendorRefs = string.gsub(projectText, "src/shared/SurvivorCore", "")
local ignored = {}
for _, pattern in ipairs(ignores) do
	ignored[pattern] = string.sub(pattern, 1, 23) == "src/shared/SurvivorCore"
end
local mappingOk = mapped ~= nil
	and mapped["$path"] == "src/shared/SurvivorCore"
	and vendorRefs == 1 + #ignores
	and ignored["src/shared/SurvivorCore/client/**"] == true
	and ignored["src/shared/SurvivorCore/systems/ToolEquip.luau"] == true
	and not string.find(projectText, "Templates", 1, true)
for _, isVendorSrc in pairs(ignored) do
	mappingOk = mappingOk and isVendorSrc
end
if not mappingOk then
	stdio.ewrite(
		"default.project.json may map only src/shared/SurvivorCore (client and ToolEquip ignored, no Templates)\n"
	)
	process.exit(1)
end

print(string.format("Source inventory OK (%d Luau files).", #expected))
