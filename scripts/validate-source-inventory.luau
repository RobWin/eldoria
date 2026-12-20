-- Validates that the expected source files exist and the project remains code-only Rojo.
local fs = require("@lune/fs")
local process = require("@lune/process")
local stdio = require("@lune/stdio")

local expected = {
	"src/server/EldoriaServer.server.luau",
	"src/server/EldoriaRaceSystem.server.luau",
	"src/server/EldoriaLootChests.server.luau",
	"src/server/EldoriaPersistence.server.luau",
	"src/server/EldoriaDayNight.server.luau",
	"src/server/EldoriaPickups.server.luau",
	"src/server_storage/EldoriaArtDirection.luau",
	"src/server_storage/EldoriaAssets/AssetLibrary.luau",
	"src/server_storage/EldoriaAssets/ImportGuide.luau",
	"src/client/EldoriaClient.client.luau",
	"src/client/EldoriaRaceUI.client.luau",
	"src/client/EldoriaWeatherFX.client.luau",
	"src/shared/Eldoria/ItemData.luau",
	"src/shared/Eldoria/RaceData.luau",
	"src/shared/Eldoria/CreatureFactory.luau",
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

print(string.format("Source inventory OK (%d Luau files).", #expected))
