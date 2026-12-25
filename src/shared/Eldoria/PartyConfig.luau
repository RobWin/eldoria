--!strict
--[[
	Eldoria party configuration: pure data plus validation, no Instances, no requires.
	Every party rule is a value here (owner 2026-12-22: "everything configurable"); logic modules
	receive a validated copy instead of using literals. Defaults are the recommendations of epic #162.
	resolve(overrides) merges overrides over the defaults, rejects wrong types / non-finite / out-of-range
	values by falling back to the default for that key and reporting it in `problems`.
]]

export type Config = {
	partySize: number,
	fillDefault: boolean,
	minMembersToDeploy: number,
	rejoinWindowSeconds: number,
	voteTimeoutSeconds: number,
	kickCooldownSeconds: number,
	leaderUnilateralKick: boolean,
	leaderVoluntaryTransfer: boolean,
	inviteFriends: boolean,
	importRobloxParty: boolean,
	joinCode: boolean,
	joinCodeSeconds: number,
	readyCountdownSeconds: number,
	pingIntervalSeconds: number,
	pingLifetimeSeconds: number,
	markRangeStuds: number,
	markIntervalSeconds: number,
	markLifetimeSeconds: number,
}

local PartyConfig = {}

PartyConfig.DEFAULTS = {
	partySize = 3,
	fillDefault = true,
	minMembersToDeploy = 1,
	rejoinWindowSeconds = 300,
	voteTimeoutSeconds = 30,
	kickCooldownSeconds = 600,
	leaderUnilateralKick = false,
	leaderVoluntaryTransfer = true,
	inviteFriends = true,
	importRobloxParty = true,
	joinCode = true,
	joinCodeSeconds = 600,
	readyCountdownSeconds = 5,
	pingIntervalSeconds = 2,
	pingLifetimeSeconds = 300, -- a shared waypoint stays until cleared or replaced, up to 5 minutes
	markRangeStuds = 120, -- how far away an enemy can be marked
	markIntervalSeconds = 0.5, -- own timer, not shared with the waypoint pings
	markLifetimeSeconds = 600, -- safety cap only: a mark normally ends with the enemy
} :: Config

-- numeric keys: { min, max, integer }
local NUMBER_RULES: { [string]: { number } } = {
	partySize = { 1, 4, 1 },
	minMembersToDeploy = { 1, 4, 1 },
	rejoinWindowSeconds = { 0, 3600, 0 },
	voteTimeoutSeconds = { 5, 300, 0 },
	kickCooldownSeconds = { 0, 86400, 0 },
	joinCodeSeconds = { 30, 86400, 0 },
	readyCountdownSeconds = { 0, 60, 0 },
	pingIntervalSeconds = { 1, 60, 0 },
	pingLifetimeSeconds = { 5, 3600, 0 },
	markRangeStuds = { 10, 500, 0 },
	markIntervalSeconds = { 0.1, 60, 0 },
	markLifetimeSeconds = { 5, 3600, 0 },
}

-- Returns a fresh validated config and a list of problems (empty when all overrides were fine).
function PartyConfig.resolve(overrides: any): (Config, { string })
	local out: any = table.clone(PartyConfig.DEFAULTS)
	local problems = {}
	if overrides == nil then
		return out :: Config, problems
	end
	if type(overrides) ~= "table" then
		table.insert(problems, "overrides_not_a_table")
		return out :: Config, problems
	end
	for key, value in pairs(overrides) do
		local default = PartyConfig.DEFAULTS[key :: any]
		if default == nil then
			table.insert(problems, "unknown_key:" .. tostring(key))
		elseif type(default) == "boolean" then
			if type(value) == "boolean" then
				out[key] = value
			else
				table.insert(problems, "bad_type:" .. tostring(key))
			end
		else
			local rule = NUMBER_RULES[key :: string]
			local ok = type(value) == "number"
				and value == value
				and value ~= math.huge
				and value ~= -math.huge
				and value >= rule[1]
				and value <= rule[2]
				and (rule[3] == 0 or value % 1 == 0)
			if ok then
				out[key] = value
			else
				table.insert(problems, "bad_value:" .. tostring(key))
			end
		end
	end
	-- Cross-key rule: a party cannot require more members than it has seats.
	if out.minMembersToDeploy > out.partySize then
		out.minMembersToDeploy = out.partySize
		table.insert(problems, "min_members_above_party_size")
	end
	return out :: Config, problems
end

-- Votes needed for a majority among `eligible` voters (more than half).
function PartyConfig.majority(eligible: number): number
	if eligible < 1 then
		return 1
	end
	return math.floor(eligible / 2) + 1
end

return PartyConfig
