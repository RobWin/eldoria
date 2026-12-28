--!strict
--[[
	Eldoria - uploaded figures for the race selection screen (pure rules, no Roblox Instances).
	The server loads the Model asset, builds a clean Model of the 15 R15 MeshParts (plus optional "<part>__N" splits) and publishes it in
	ReplicatedStorage.EldoriaPreviewFigures; the client swaps it in for the generated rig. The in-game character and the
	other races are NOT affected: the preview figure differs from the character on purpose.

	  PreviewFigures.get(raceId) -> { assetId } | nil
	  PreviewFigures.validateParts(entries) -> ok, problem?    entries = { { name, isMeshPart } } of the model's parts
	  PreviewFigures.expectedCount(attribute) -> count?        the PartCount attribute, validated
	  PreviewFigures.fit(measure) -> { scale, rotate }?, problem?   import factor and 180 degree turn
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

-- Each uploaded figure version has its own asset id (v2 138255623344970, v4 74985343308308). No per-version height is stored: the height is measured.
PreviewFigures.figures = {
	Human = {
		assetId = 74985343308308,
	},
}

-- Allowed import factors (the figure was imported at 0.28 scale; an FBX import may give 1). The one that brings the
-- measured height into [MIN_HEIGHT, MAX_HEIGHT] studs wins; none fits: the figure is rejected.
PreviewFigures.IMPORT_FACTORS = { 1, 1 / 0.28 }
PreviewFigures.MIN_HEIGHT = 4
PreviewFigures.MAX_HEIGHT = 9
-- Extra parts of a split base part are named "<R15Part>__N", N in this range.
PreviewFigures.SPLIT_MIN = 2
PreviewFigures.SPLIT_MAX = 4
-- Feet at most this far apart along x (unscaled) mean the figure faces sideways.
PreviewFigures.FOOT_EPSILON = 0.01
-- The server sets this attribute on the published model: the number of direct MeshParts.
PreviewFigures.COUNT_ATTRIBUTE = "PartCount"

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

-- Returns the base name of a valid split name "<R15Part>__N" (N in SPLIT_MIN..SPLIT_MAX), else nil.
local function splitBase(name: string): string?
	local base, digits = string.match(name, "^(.+)__(%d+)$")
	if not base or not wanted[base] then
		return nil
	end
	local n = tonumber(digits)
	if not n or tostring(n) ~= digits or n < PreviewFigures.SPLIT_MIN or n > PreviewFigures.SPLIT_MAX then
		return nil
	end
	return base
end
PreviewFigures.splitBase = splitBase

-- Every base name exactly once; extra "<base>__N" parts allowed once each; anything else rejected; all MeshParts.
function PreviewFigures.validateParts(entries: any): (boolean, string?)
	if type(entries) ~= "table" then
		return false, "no parts"
	end
	local seen: { [string]: boolean } = {}
	for _, entry in entries do
		local name = entry.name
		if type(name) ~= "string" or not (wanted[name] or splitBase(name)) then
			return false, "unexpected part " .. tostring(name)
		end
		if seen[name] then
			return false, "duplicate part " .. name
		end
		if entry.isMeshPart ~= true then
			return false, name .. " is not a MeshPart"
		end
		seen[name] = true
	end
	for _, name in PreviewFigures.PART_NAMES do
		if not seen[name] then
			return false, "missing part " .. name
		end
	end
	return true, nil
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The PartCount attribute as a usable count (integer from 15 to 15 * SPLIT_MAX), else nil.
function PreviewFigures.expectedCount(value: any): number?
	if not finite(value) or math.floor(value) ~= value then
		return nil
	end
	if
		value < #PreviewFigures.PART_NAMES
		or value > #PreviewFigures.PART_NAMES * PreviewFigures.SPLIT_MAX
	then
		return nil
	end
	return value
end

-- Decides how to place a measured figure. measure = { height, headY, footY, leftFootX, rightFootX } in the asset's own
-- unscaled units (height from all parts' extents, footY the mean foot centre height). Returns { scale, rotate } or
-- nil, problem. scale is the import factor; rotate means turn the model 180 degrees about Y (it faced away).
function PreviewFigures.fit(measure: any): (any, string?)
	if type(measure) ~= "table" then
		return nil, "no measurement"
	end
	for _, key in { "height", "headY", "footY", "leftFootX", "rightFootX" } do
		if not finite(measure[key]) then
			return nil, key .. " is not a finite number"
		end
	end
	local height = measure.height :: number
	if height <= 0 then
		return nil, "height is not positive"
	end
	local scale: number? = nil
	for _, factor in PreviewFigures.IMPORT_FACTORS do
		local scaled = height * factor
		if scaled >= PreviewFigures.MIN_HEIGHT and scaled <= PreviewFigures.MAX_HEIGHT then
			scale = factor
			break
		end
	end
	if not scale then
		return nil, "height " .. tostring(height) .. " fits no import factor"
	end
	if measure.headY - measure.footY < 0.5 * height then
		return nil, "head is not above the feet (figure not upright)"
	end
	local delta = measure.leftFootX - measure.rightFootX
	if math.abs(delta) <= PreviewFigures.FOOT_EPSILON then
		return nil, "feet are not apart along x (figure faces sideways)"
	end
	return { scale = scale, rotate = delta > PreviewFigures.FOOT_EPSILON }, nil
end

return PreviewFigures
