-- Generates smoke.project.json (git-ignored): default.project.json plus the parts of the world that are
-- authored in Studio and the smoke test scripts. The file has to lie in the repository root, because Rojo
-- resolves $path and globIgnorePaths relative to the project file.
--
--   lune run scripts/build-smoke-project.luau
--   rojo build smoke.project.json --output builds/smoke.rbxl
--
-- See docs/TEST-STRATEGY.md, "Studio smoke test". Never publish the built place.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local SOURCE = "default.project.json"
local TARGET = "smoke.project.json"
local SCRIPTS = "tools/studio/smoke/"

local function folder(children)
	local node = { ["$className"] = "Folder" }
	for name, className in children do
		node[name] = { ["$className"] = className }
	end
	return node
end

local function cframeAt(x, y, z)
	return { CFrame = { position = { x, y, z }, orientation = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } } } }
end

local overlay = {
	name = "Eldoria smoke test",
	tree = {
		ReplicatedStorage = {
			Eldoria = {
				-- Studio-authored in the game place; same names as tools/studio/melee-integration-install.luau.
				Remotes = folder({
					Notify = "RemoteEvent",
					SyncInventory = "RemoteEvent",
					CraftRequest = "RemoteEvent",
					UseItemRequest = "RemoteEvent",
					SelectRace = "RemoteEvent",
				}),
			},
			EldoriaSmokeConfig = { ["$path"] = SCRIPTS .. "SmokeConfig.luau" },
		},
		ServerScriptService = {
			EldoriaSmokeServer = { ["$path"] = SCRIPTS .. "SmokeServer.server.luau" },
		},
		ServerStorage = {
			-- Empty: AssetLibrary indexes these folders; without a template the prototypes are used.
			EldoriaAssets = {
				Bodies = folder({}),
				Weapons = folder({}),
				Creatures = folder({}),
			},
		},
		StarterPlayer = {
			StarterPlayerScripts = {
				EldoriaSmokeClient = { ["$path"] = SCRIPTS .. "SmokeClient.client.luau" },
			},
		},
		Workspace = {
			-- Top at Y 0. No Terrain, so the hard-coded enemies find no ground and do not spawn.
			SmokeBaseplate = {
				["$className"] = "Part",
				["$properties"] = {
					Anchored = true,
					Size = { 2048, 16, 2048 },
					CFrame = cframeAt(0, -8, 0),
					Material = "Grass",
				},
			},
			SmokeSpawn = {
				["$className"] = "SpawnLocation",
				["$properties"] = {
					Anchored = true,
					Neutral = true,
					Duration = 0,
					Size = { 16, 1, 16 },
					CFrame = cframeAt(0, 0.5, 0),
				},
			},
		},
	},
}

-- Adds overlay to base. Only tables are merged; an overlay value never replaces a project value.
local function merge(base, extra, path)
	for key, value in extra do
		local at = path .. "." .. key
		if base[key] == nil then
			base[key] = value
		elseif type(base[key]) == "table" and type(value) == "table" then
			merge(base[key], value, at)
		else
			error(at .. " already exists in " .. SOURCE)
		end
	end
end

local text = fs.readFile(SOURCE)
assert(not string.find(text, "smoke", 1, true), SOURCE .. " must not contain the smoke test")
local project = serde.decode("json", text)
project.name = nil
merge(project, overlay, "project")
-- The Studio-only bow test kit fills the backpack, so the smoke test's item grants would be refused as full.
table.insert(project.globIgnorePaths, "src/server/EldoriaBowTestKit.server.luau")
fs.writeFile(TARGET, serde.encode("json", project, true) .. "\n")
print("Wrote " .. TARGET)
