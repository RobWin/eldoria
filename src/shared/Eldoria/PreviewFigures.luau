--!strict
--[[
	Eldoria - uploaded figures for the race selection screen (pure rules, no Roblox Instances).
	The server loads the Model asset, builds a clean Model of the 15 R15 MeshParts and publishes it in
	ReplicatedStorage.EldoriaPreviewFigures; the client swaps it in for the generated rig. The in-game character and the
	other races are NOT affected: the preview figure differs from the character on purpose.

	  PreviewFigures.get(raceId) -> { assetId, heightStuds } | nil
	  PreviewFigures.validateParts(entries) -> ok, problem?    entries = { { name, isMeshPart } } of the model's parts
	  PreviewFigures.scaleFor(heightStuds, measuredHeight) -> scale?, problem?
]]

local PreviewFigures = {}

PreviewFigures.FOLDER_NAME = "EldoriaPreviewFigures"
-- Client: bounded wait for the parts to replicate, and for the asset preload, in seconds.
PreviewFigures.CLIENT_WAIT_SECONDS = 20
PreviewFigures.PRELOAD_SECONDS = 15

PreviewFigures.PART_NAMES = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}

-- The uploaded figure was imported at 0.28 scale; heightStuds is the whole-figure height it must end up with.
PreviewFigures.figures = {
	Human = {
		assetId = 138255623344970,
		heightStuds = 6.3262,
	},
}

-- The imported figure needs about 3.57; anything far from 1 is suspicious but the bounds admit it.
PreviewFigures.MIN_SCALE = 0.1
PreviewFigures.MAX_SCALE = 20

local wanted: { [string]: boolean } = {}
for _, name in PreviewFigures.PART_NAMES do
	wanted[name] = true
end

function PreviewFigures.get(raceId: any): any
	if type(raceId) ~= "string" then
		return nil
	end
	return PreviewFigures.figures[raceId]
end

-- Exactly the 15 names, each once, each a MeshPart.
function PreviewFigures.validateParts(entries: any): (boolean, string?)
	if type(entries) ~= "table" then
		return false, "no parts"
	end
	local seen: { [string]: boolean } = {}
	local count = 0
	for _, entry in entries do
		local name = entry.name
		if type(name) ~= "string" or not wanted[name] then
			return false, "unexpected part " .. tostring(name)
		end
		if seen[name] then
			return false, "duplicate part " .. name
		end
		if entry.isMeshPart ~= true then
			return false, name .. " is not a MeshPart"
		end
		seen[name] = true
		count += 1
	end
	if count ~= #PreviewFigures.PART_NAMES then
		for _, name in PreviewFigures.PART_NAMES do
			if not seen[name] then
				return false, "missing part " .. name
			end
		end
	end
	return true, nil
end

local function finitePositive(value: any): boolean
	return type(value) == "number" and value == value and value > 0 and value < math.huge
end

function PreviewFigures.scaleFor(heightStuds: any, measuredHeight: any): (number?, string?)
	if not finitePositive(heightStuds) or not finitePositive(measuredHeight) then
		return nil, "height is not a finite positive number"
	end
	local scale = (heightStuds :: number) / (measuredHeight :: number)
	if not finitePositive(scale) or scale < PreviewFigures.MIN_SCALE or scale > PreviewFigures.MAX_SCALE then
		return nil, "scale " .. tostring(scale) .. " out of bounds"
	end
	return scale, nil
end

return PreviewFigures
