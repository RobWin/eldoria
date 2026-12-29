-- Builds the combat arena place (docs/COMBAT-ARENA.md): a local, never-published Studio test place with a flat part floor,
-- the game's code, the arena scripts and the Studio-authored assets of assets/studio/eldoria-assets.rbxm.
--
--   lune run scripts/build-arena.luau        (writes arena.project.json, runs rojo, writes builds/combat-arena.rbxl)
--
-- Needs rojo on the PATH. arena.project.json is git-ignored and lies in the repository root, because Rojo resolves
-- $path and globIgnorePaths relative to the project file. Never publish the built place.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local SOURCE = "default.project.json"
local TARGET = "arena.project.json"
local OUTPUT = "builds/combat-arena.rbxl"
local ASSETS = "assets/studio/eldoria-assets.rbxm"
local ASSET_FOLDERS = { "Hair", "Faces", "Armor", "Clothing", "Accessories", "BodyMeshes" }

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

local function wall(x, z, sx, sz)
	return {
		["$className"] = "Part",
		["$properties"] = {
			Anchored = true,
			Size = { sx, 12, sz },
			CFrame = cframeAt(x, 6, z),
			Material = "Slate",
		},
	}
end

local overlay = {
	name = "Eldoria combat arena",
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
			EldoriaArenaRace = { ["$className"] = "RemoteEvent" },
			EldoriaArenaEnemy = { ["$className"] = "RemoteEvent" },
			EldoriaArenaShared = { ["$path"] = "src/arena/shared" },
		},
		ServerScriptService = {
			EldoriaArena = { ["$path"] = "src/arena/server" },
		},
		ServerStorage = {
			["$attributes"] = { EldoriaArena = true, EldoriaDirectionalMelee = true, EldoriaEnemyRigs = true },
			-- Empty: AssetLibrary indexes these folders; the asset folders of the .rbxm are added after the build.
			EldoriaAssets = {
				Bodies = folder({}),
				Weapons = folder({}),
				Creatures = folder({}),
			},
		},
		StarterPlayer = {
			StarterPlayerScripts = {
				EldoriaArena = { ["$path"] = "src/arena/client" },
			},
		},
		Workspace = {
			-- A part floor, top at Y 0. No Terrain: enemies stand on any surface (EldoriaServer test spawner).
			ArenaFloor = {
				["$className"] = "Part",
				["$properties"] = {
					Anchored = true,
					Size = { 400, 16, 400 },
					CFrame = cframeAt(0, -8, 0),
					Material = "Grass",
				},
			},
			ArenaSpawn = {
				["$className"] = "SpawnLocation",
				["$properties"] = {
					Anchored = true,
					Neutral = true,
					Duration = 0,
					Size = { 16, 1, 16 },
					CFrame = cframeAt(0, 0.5, 0),
				},
			},
			ArenaWallNorth = wall(0, -200, 400, 4),
			ArenaWallSouth = wall(0, 200, 400, 4),
			ArenaWallWest = wall(-200, 0, 4, 400),
			ArenaWallEast = wall(200, 0, 4, 400),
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
assert(not string.find(text, "arena", 1, true), SOURCE .. " must not contain the arena")
local project = serde.decode("json", text)
project.name = nil
merge(project, overlay, "project")
-- The Studio-only bow test kit fills the backpack (the same exclusion as the smoke test).
table.insert(project.globIgnorePaths, "src/server/EldoriaBowTestKit.server.luau")
fs.writeFile(TARGET, serde.encode("json", project, true) .. "\n")
print("Wrote " .. TARGET)

if not fs.isDir("builds") then
	fs.writeDir("builds")
end
local built = process.exec("rojo", { "build", TARGET, "--output", OUTPUT })
if not built.ok then
	error("rojo build failed: " .. built.stderr .. built.stdout)
end

-- The folders of the asset model go next to the modules of ServerStorage.EldoriaAssets.
local game = roblox.deserializePlace(fs.readFile(OUTPUT))
local library = game:GetService("ServerStorage"):FindFirstChild("EldoriaAssets")
assert(library, "ServerStorage.EldoriaAssets missing in the built place")
local added = {}
for _, root in roblox.deserializeModel(fs.readFile(ASSETS)) do
	local candidates = if root.Name == "EldoriaAssets" then root:GetChildren() else { root }
	for _, child in candidates do
		if table.find(ASSET_FOLDERS, child.Name) then
			assert(not library:FindFirstChild(child.Name), child.Name .. " already exists in EldoriaAssets")
			child.Parent = library
			table.insert(added, child.Name)
		end
	end
end
for _, name in ASSET_FOLDERS do
	assert(table.find(added, name), name .. " not found in " .. ASSETS)
end
fs.writeFile(OUTPUT, roblox.serializePlace(game))
print("Wrote " .. OUTPUT .. " (assets: " .. table.concat(added, ", ") .. ")")
