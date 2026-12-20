--[[
	Eldoria - melee integration scenario, step 1: scratch-place installer (Studio tool, NOT shipped).
	Not mapped in default.project.json or tests.project.json. Do not upload; no publishing.

	PURPOSE
	Prepares an empty scratch place so the real game scripts (built by Rojo) boot and a real SurvivorCore
	melee scenario can run: Eldoria.Remotes, empty asset-library folders, Terrain under the slime spawns and
	the player spawn, and a SpawnLocation floor. It does NOT create the scenario scripts; see "USE".

	USE (executor, e.g. Studio MCP execute_luau in EDIT mode, once per scratch place)
	1. git archive <pinned SHA> into a fresh directory, then `rojo build default.project.json --output
	   <scratch>.rbxl` there, and open that file in Studio. Record the SHA: results are valid only for it.
	2. Replace NONCE below with a fresh random string (for example 24 hex characters) and run this script.
	3. Create the three scenario scripts as real instances (paste each file with a long-bracket string that
	   contains no closing bracket sequence; see docs/MELEE-ANIMATION.md, "Integration scenario"):
	   Script 'MeleeIntegrationServer' in ServerScriptService       <- melee-integration-server.luau
	   LocalScript 'MeleeIntegrationClient' in StarterPlayerScripts <- melee-integration-client.luau
	   LocalScript 'MeleeHarness' in StarterPlayerScripts           <- melee-animation-harness.luau
	4. Start a playtest and read the output: lines prefixed '[IT]', final '[IT] SUMMARY pass=N fail=M'.

	SAFETY
	- Scratch place only. The script errors unless game.PlaceId == 0 and game.GameId == 0 (a place that was
	  never published or saved to Roblox). It never touches the persisted 'Eldoria' place or the baseline.
	- A nonce marker (StringValue 'MeleeIntegrationNonce' in ServerStorage) is written on the first run; a
	  re-run must pass the same NONCE or the script errors. The scenario scripts refuse to run without it.
	- Nothing is saved, uploaded or published; do not save the scratch place over any real place file.
	- Requires the pinned-SHA build described above; other builds are not covered by the recorded results.
	Status: ran against commit 405e866 in a scratch place. Run 1 (unmodified game code) 58/49 (require race), run 2
	(require fix patched in the scratch copy only) 107/0, run 3 (100 ms +/-40 ms latency) 104/3 (the old strict
	buffered-gap assertion). These scripts and the game fix were edited after those runs, so the committed
	versions have not been run as committed; re-running from a fresh build of the committed SHA is the first
	thing to do. See docs/MELEE-ANIMATION.md.
]]

local NONCE = "REPLACE_WITH_RANDOM_NONCE"

if game.PlaceId ~= 0 or game.GameId ~= 0 then
	error(
		"[IT install] refusing to run: PlaceId/GameId are not 0 (this is not a never-published scratch place)."
	)
end
if NONCE == "REPLACE_WITH_RANDOM_NONCE" or #NONCE < 16 then
	error("[IT install] set NONCE to a random string of at least 16 characters first.")
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

-- Nonce marker: first run writes it, later runs must match.
local marker = ServerStorage:FindFirstChild("MeleeIntegrationNonce")
if marker then
	if not marker:IsA("StringValue") or marker.Value ~= NONCE then
		error(
			"[IT install] nonce marker exists and does not match NONCE; this is not the place created earlier."
		)
	end
else
	marker = Instance.new("StringValue")
	marker.Name = "MeleeIntegrationNonce"
	marker.Value = NONCE
	marker.Parent = ServerStorage
end

local function ensure(parent, className, name)
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing.ClassName == className, `[IT install] {name} exists as {existing.ClassName}`)
		return existing
	end
	local instance = Instance.new(className)
	instance.Name = name
	instance.Parent = parent
	return instance
end

-- Eldoria.Remotes (the Rojo build maps Eldoria as a folder; the Studio-authored Remotes are absent).
local eldoria = ReplicatedStorage:FindFirstChild("Eldoria")
assert(
	eldoria,
	"[IT install] ReplicatedStorage.Eldoria missing: build the place with rojo build default.project.json"
)
local remotes = ensure(eldoria, "Folder", "Remotes")
-- Names verified against src/server and src/client (Remotes.X uses; WeatherChanged also in EldoriaDayNight).
for _, name in { "Notify", "SyncInventory", "CraftRequest", "UseItemRequest", "SelectRace", "WeatherChanged" } do
	ensure(remotes, "RemoteEvent", name)
end

-- Empty asset-library folders: AssetLibrary indexes Library[folder] unguarded for Weapons/Bodies/Creatures
-- (src/server_storage/EldoriaAssets/AssetLibrary.luau:5); empty means "no approved asset" -> procedural fallback.
local assets = ServerStorage:FindFirstChild("EldoriaAssets")
assert(
	assets,
	"[IT install] ServerStorage.EldoriaAssets missing: build the place with rojo build default.project.json"
)
for _, name in { "Bodies", "Weapons", "Creatures" } do
	ensure(assets, "Folder", name)
end

-- Terrain (not creatable): top surface at y = 0. makeEnemy raycasts Terrain only (EldoriaServer:455-462), so
-- a slime spawns only where Terrain exists; spawns are at (60,100), (100,-40), (40,120) (:858).
local terrain = workspace.Terrain
local SLIME_SPAWNS = { Vector3.new(60, 0, 100), Vector3.new(100, 0, -40), Vector3.new(40, 0, 120) }
local RADIUS = 30
for _, spawn in SLIME_SPAWNS do
	terrain:FillBlock(
		CFrame.new(spawn.X, -8, spawn.Z),
		Vector3.new(RADIUS * 2, 16, RADIUS * 2),
		Enum.Material.Grass
	)
end
-- Fight area at the origin, large enough for the player and one mob moved next to it.
terrain:FillBlock(CFrame.new(0, -8, 0), Vector3.new(80, 16, 80), Enum.Material.Grass)

-- Mandatory SpawnLocation floor at the player spawn (anchored, top surface at y = 0).
local spawnLocation = workspace:FindFirstChild("MeleeIntegrationSpawn")
if not spawnLocation then
	spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "MeleeIntegrationSpawn"
	spawnLocation.Anchored = true
	spawnLocation.Size = Vector3.new(16, 1, 16)
	spawnLocation.CFrame = CFrame.new(0, -0.5, 0)
	spawnLocation.Neutral = true
	spawnLocation.Duration = 0
	spawnLocation.Parent = workspace
end

print(
	"[IT install] ok: Remotes, asset folders, Terrain and SpawnLocation ready. Now create the scenario scripts."
)
