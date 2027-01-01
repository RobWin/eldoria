--!strict
-- The body parts that FigureLibrary uses to build the four registered Robelior R15 figures.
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
local function new(human: any, orc: any, raceManifest: any, meshes: any, grips: any)
	local bodies: { [string]: any } = { Human = human.body, Orc = orc.body }
	for _, race in raceManifest.races do
		local name = presets[race.id]
		if name then
			bodies[name] = race.body
		end
	end

	local function build(race: string, bow: string): any
		local body = assert(bodies[race], race)
		local parts: { [string]: any } = {}
		for _, joint in JOINTS do
			local attachment = joint[1] .. "RigAttachment"
			local parent, child = joint[2], joint[3]
			-- FigureLibrary.buildRig uses a 2-stud root with the attachment at its lower face.
			local c0 = if parent == "HumanoidRootPart"
				then { 0, -1, 0 }
				else body[parent].attachments[attachment]
			parts[child] = { c0, body[child].attachments[attachment], body[child].size }
		end
		return {
			parts = parts,
			grip = body.LeftHand.attachments.LeftGripAttachment,
			rightGrip = body.RightHand.attachments.RightGripAttachment,
			stringZ = meshes[bow].bow.stringZ,
			toolGrip = grips.getForItem("bow", bow),
		}
	end
	return { build = build, bows = bows }
end

return { new = new }
