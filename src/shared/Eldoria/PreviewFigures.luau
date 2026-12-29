--!strict
--[[
	Eldoria - finished figures for the race selection screen (pure rules, no Roblox Instances).
	The server (PreviewFigurePublisher) publishes one Model per race in ReplicatedStorage.EldoriaPreviewFigures, built from
	the templates the players wear; the client swaps it in for the generated rig. A model is flat: visible MeshParts and one
	invisible Part "Head", which the portrait is framed from. Shared by both sides so that they agree on "complete".

	  PreviewFigures.isRace(raceId) -> boolean
	  PreviewFigures.expectedCount(attribute) -> count?      the PartCount attribute, validated
	  PreviewFigures.check(entries, attribute) -> ok, problem?   entries = { { name, isMeshPart } } of the model's children
]]

local PreviewFigures = {}

-- Not "EldoriaPreview": the client takes any child of that folder with a matching Race attribute as the outfit set.
PreviewFigures.FOLDER_NAME = "EldoriaPreviewFigures"
PreviewFigures.RACES = { "Human", "Elf", "Dwarf", "Orc" } -- RaceData ids
PreviewFigures.RACE_ATTRIBUTE = "Race"
-- The server sets this attribute on the published model: the number of its children.
PreviewFigures.COUNT_ATTRIBUTE = "PartCount"
PreviewFigures.MAX_PARTS = 200
PreviewFigures.HEAD_NAME = "Head"
-- Client: bounded wait for the parts to replicate, and for the asset preload, in seconds.
PreviewFigures.CLIENT_WAIT_SECONDS = 20
PreviewFigures.PRELOAD_SECONDS = 15

function PreviewFigures.isRace(raceId: any): boolean
	return type(raceId) == "string" and table.find(PreviewFigures.RACES, raceId) ~= nil
end

-- The PartCount attribute as a usable count (an integer; a head and at least one mesh), else nil.
function PreviewFigures.expectedCount(value: any): number?
	if type(value) ~= "number" or value ~= value or math.floor(value) ~= value then
		return nil
	end
	return if value >= 2 and value <= PreviewFigures.MAX_PARTS then value else nil
end

-- True when exactly the promised number of children is there: one Part "Head", all others MeshParts.
function PreviewFigures.check(entries: any, attribute: any): (boolean, string?)
	local expected = PreviewFigures.expectedCount(attribute)
	if not expected then
		return false, "missing or invalid " .. PreviewFigures.COUNT_ATTRIBUTE
	end
	if type(entries) ~= "table" or #entries ~= expected then
		return false, `parts {if type(entries) == "table" then #entries else 0} of {expected}`
	end
	local heads = 0
	for _, entry in entries do
		if entry.name == PreviewFigures.HEAD_NAME then
			heads += 1
		elseif entry.isMeshPart ~= true then
			return false, tostring(entry.name) .. " is not a MeshPart"
		end
	end
	if heads ~= 1 then
		return false, heads .. " heads"
	end
	return true, nil
end

return PreviewFigures
