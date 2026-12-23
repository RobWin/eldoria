--[[
	Eldoria - extraction-run test slice, scratch place setup (Studio tool, NOT shipped).
	Not mapped in default.project.json or tests.project.json. Do not upload; no publishing.

	PURPOSE
	Prepares a SCRATCH COPY of the baseline place for a manual playtest of the gated extraction-run
	slice (docs/EXPEDITION-DESIGN.md section 5a, docs/RUN-SLICE-PLAYTEST.md): it turns the flag on
	in the scratch copy only and creates the two world parts the slice looks for, near the spawn:
	  ExpeditionStart   (blue)  where the "Start run" prompt appears
	  ExpeditionExtract (green) the extraction zone (ExpeditionConfig.EXTRACT_RADIUS_STUDS)
	It changes no repository file. The flag in git stays false.

	USE
	Run it in the Studio command bar (Edit mode, not during a playtest) AFTER Rojo has synced the
	branch code into the scratch copy (ReplicatedStorage.Eldoria.ExpeditionConfig must exist).
	Running it twice is safe: it reuses existing parts and does not duplicate them.

	SAFETY
	- Scratch place only: errors unless game.PlaceId == 0 and game.GameId == 0, so it refuses the
	  persisted 'Eldoria' place and every cloud place. Nothing is saved, uploaded or published here.
	- Valid only for the commit the scratch place was synced from. Verify the script sources first
	  (the Rojo trap in docs/TEST-STRATEGY.md): another session's `rojo serve` may overwrite scripts.
	Status: written for the test slice, NOT yet run in Studio.
]]

if game.PlaceId ~= 0 or game.GameId ~= 0 then
	error("[run-slice setup] refusing to run: PlaceId/GameId are not 0 (not a scratch place).")
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local eldoria = ReplicatedStorage:FindFirstChild("Eldoria")
local config = eldoria and eldoria:FindFirstChild("ExpeditionConfig")
if not (config and config:IsA("ModuleScript")) then
	error(
		"[run-slice setup] ReplicatedStorage.Eldoria.ExpeditionConfig is missing: sync the branch with Rojo first."
	)
end

-- 1) Flag on, in the scratch copy only.
local source = config.Source
if string.find(source, "ENABLED = true", 1, true) then
	print("[run-slice setup] flag already on")
elseif string.find(source, "ENABLED = false", 1, true) then
	config.Source = string.gsub(source, "ENABLED = false", "ENABLED = true", 1)
	print("[run-slice setup] ExpeditionConfig.ENABLED set to true (scratch copy only)")
else
	error("[run-slice setup] could not find the ENABLED line in ExpeditionConfig; check the synced source.")
end

-- 2) The two parts, near the spawn.
local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
local origin = if spawn then spawn.Position else Vector3.new(0, 5, 0)

local function ensurePart(name, offset, color)
	local part = workspace:FindFirstChild(name, true)
	if part and part:IsA("BasePart") then
		print("[run-slice setup] reusing " .. name)
		return part
	end
	part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = true
	part.Size = Vector3.new(6, 1, 6)
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Transparency = 0.5
	part.Position = origin + offset
	part.Parent = workspace
	print("[run-slice setup] created " .. name .. " at " .. tostring(part.Position))
	return part
end

ensurePart("ExpeditionStart", Vector3.new(10, 1, 0), Color3.fromRGB(70, 130, 255))
ensurePart("ExpeditionExtract", Vector3.new(60, 1, 0), Color3.fromRGB(70, 200, 110))

print("[run-slice setup] done. Start a playtest and follow docs/RUN-SLICE-PLAYTEST.md.")
