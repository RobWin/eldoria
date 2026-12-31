--!strict
-- The body parts that FigureLibrary uses to build the four registered Robelior R15 figures.
local human = require("../../src/server/KitManifestRobeliorHumanM")
local orc = require("../../src/server/KitManifestRobeliorOrc")
local raceManifest = require("../../src/server/RobeliorRaceFigureManifest")
local meshes = require("../../src/server_storage/EldoriaAssets/CodeWeaponMeshes")

local JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso" },
	{ "Waist", "LowerTorso", "UpperTorso" },
	{ "Neck", "UpperTorso", "Head" },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm" },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm" },
	{ "LeftWrist", "LeftLowerArm", "LeftHand" },
	{ "RightShoulder", "UpperTorso", "RightUpperArm" },
	{ "RightElbow", "RightUpperArm", "RightLowerArm" },
	{ "RightWrist", "RightLowerArm", "RightHand" },
}
local presets = {
	robelior_elf_m = "Elf",
	robelior_dwarf = "Dwarf",
} :: { [string]: string }
local bows = { "Shortbow", "BowElfYew", "BowOrcHorn" }
local bodies: { [string]: any } = { Human = human.body, Orc = orc.body }
for _, race in raceManifest.races do
	local name = presets[race.id]
	if name then
		bodies[name] = race.body
	end
end

local function fixture(race: string, bow: string, grips: any): any
	local body = assert(bodies[race], race)
	local parts: { [string]: any } = {}
	for _, joint in JOINTS do
		local attachment = joint[1] .. "RigAttachment"
		local parent, child = joint[2], joint[3]
		-- FigureLibrary.buildRig uses a 2-stud root with the attachment at its lower face.
		local c0 = if parent == "HumanoidRootPart" then { 0, -1, 0 } else body[parent].attachments[attachment]
		parts[child] = { c0, body[child].attachments[attachment], body[child].size }
	end
	return {
		parts = parts,
		grip = body.LeftHand.attachments.LeftGripAttachment,
		rightGrip = body.RightHand.attachments.RightGripAttachment,
		stringZ = (meshes :: any)[bow].bow.stringZ,
		toolGrip = grips.getForItem("bow", bow),
	}
end

return { build = fixture, bows = bows }
