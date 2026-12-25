--!strict
-- Pure rules of the test roster: which preset ids exist and whether one request is accepted. No Instances, no clock.
-- Studio: ModuleScript ReplicatedStorage.RosterTest.RosterRules. Tested by tests/roster-rules.luau.

local RosterRules = {}

RosterRules.MIN_INTERVAL = 1 -- seconds between two requests of one player
RosterRules.MAX_ID_LENGTH = 64
RosterRules.PARTS = {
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

export type Gate = { last: number? }

-- Every problem of a manifest (empty when it is usable): duplicate or missing ids, missing parts, hip heights.
function RosterRules.manifestProblems(manifest: any): { string }
	local problems: { string } = {}
	if type(manifest) ~= "table" or type(manifest.races) ~= "table" or #manifest.races == 0 then
		return { "manifest has no races" }
	end
	local seen: { [string]: boolean } = {}
	for _, race in manifest.races do
		for _, part in RosterRules.PARTS do
			if type(race.body) ~= "table" or race.body[part] == nil then
				table.insert(problems, `{race.id}: body part {part} is missing`)
			end
		end
		for _, preset in race.presets or {} do
			local id = preset.id
			if type(id) ~= "string" or id == "" or #id > RosterRules.MAX_ID_LENGTH then
				table.insert(problems, `{race.id}: a preset has no valid id`)
				continue
			end
			if seen[id] then
				table.insert(problems, `{id}: duplicate id`)
			end
			seen[id] = true
			if type(preset.hipHeight) ~= "number" or not (preset.hipHeight > 0 and preset.hipHeight < 20) then
				table.insert(problems, `{id}: bad hipHeight`)
			end
			for _, part in RosterRules.PARTS do
				if type(preset.mesh) ~= "table" or preset.mesh[part] == nil then
					table.insert(problems, `{id}: mesh {part} is missing`)
				end
			end
		end
	end
	return problems
end

-- Set of the preset ids a client may ask for. isBuilt says whether the rig exists on the server.
function RosterRules.whitelist(manifest: any, isBuilt: (string) -> boolean): { [string]: boolean }
	local allowed: { [string]: boolean } = {}
	for _, race in manifest.races do
		for _, preset in race.presets do
			if isBuilt(preset.id) then
				allowed[preset.id] = true
			end
		end
	end
	return allowed
end

function RosterRules.newGate(): Gate
	return { last = nil }
end

-- The accepted preset id, or nil and the reason. A request inside the interval does not extend it; a request that is
-- let through the interval counts even when its id is refused, so bad ids are limited too.
function RosterRules.check(
	gate: Gate,
	allowed: { [string]: boolean },
	raw: any,
	now: number
): (string?, string?)
	local last = gate.last
	if last ~= nil and now - last < RosterRules.MIN_INTERVAL then
		return nil, "too fast"
	end
	gate.last = now
	if type(raw) ~= "string" or #raw > RosterRules.MAX_ID_LENGTH then
		return nil, "bad type"
	end
	if allowed[raw] ~= true then
		return nil, "unknown preset"
	end
	return raw, nil
end

return RosterRules
