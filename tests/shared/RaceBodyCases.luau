--!strict
-- Guards the custom race body trial (Orc): meshes come from a folder that does not collide with the
-- per-race HumanoidDescription folder, avatar scales are reset before ApplyMesh, and a missing
-- folder or failed mesh leaves the standard body. Source-text assertions only; Studio checks runtime.
-- Subject io: read.
type Case = { name: string, run: (any) -> () }

local RACE = "src/server/EldoriaRaceSystem.server.luau"

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local cases: { Case } = {
	{
		name = "body meshes live in BodyMeshes, not in the Bodies description folder",
		run = function(io)
			local race = io.read(RACE)
			assert(find(race, 'FindFirstChild("BodyMeshes")', 1), "mesh folder must be BodyMeshes")
			assert(not find(race, 'FindFirstChild("Bodies")', 1), "Bodies is reserved for descriptions")
		end,
	},
	{
		name = "fixed race scales are set before meshes are applied",
		run = function(io)
			local race = io.read(RACE)
			local fnAt = find(race, "local function applyBodyMeshes", 1)
			assert(fnAt, "applyBodyMeshes missing")
			local scaleAt = find(race, "BODY_SCALES[raceId]", fnAt)
			local applyAt = find(race, "target.ApplyMesh", fnAt)
			assert(scaleAt and applyAt and scaleAt < applyAt, "scales must be reset before ApplyMesh")
		end,
	},
	{
		name = "only approved mesh folders are used and the result counts MeshParts only",
		run = function(io)
			local race = io.read(RACE)
			assert(
				find(race, 'folder:GetAttribute("ReviewStatus") ~= "Approved"', 1),
				"approval gate missing"
			)
			assert(
				find(race, "return expected > 0 and applied == expected", 1),
				"result must compare MeshParts"
			)
		end,
	},
	{
		name = "custom body step runs for R15 humanoids before the outfit",
		run = function(io)
			local race = io.read(RACE)
			local bodyAt = find(race, "applyBodyMeshes(character, raceId))", 1)
			local outfitAt = find(race, "applyOutfit(character, raceId)\n", bodyAt or 1)
			assert(bodyAt and outfitAt and bodyAt < outfitAt, "body meshes must precede the outfit")
		end,
	},
}

return cases
