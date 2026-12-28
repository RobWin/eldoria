--!strict
-- Live-tuning schema (epic #1, ADR 0023 amendment 4). Pure: no Roblox services, no live-config service,
-- nothing happens on require. Each key has a type, the default (today's constant in code) and an
-- allowed range. A value of the wrong type, non-finite or outside [min, max] is REJECTED and the
-- default is used instead; it is never clamped, so a typo in the dashboard cannot produce an
-- unintended edge value. There is deliberately no function that reads or resolves every key at once:
-- a caller asks for one key at the moment the value is needed (that moment is the experiment
-- exposure, see LiveConfig).
--
-- Defaults duplicate the constants of ExpeditionConfig, GroundBagCore and Settlement on purpose (this
-- module stays dependency free); tests/shared/LiveConfigCases.luau fails when they drift apart.

export type Definition = {
	key: string,
	type: string, -- "number" or "integer"
	default: number,
	min: number,
	max: number,
	scope: string, -- "global" or "player"
}

local Tuning = {}

Tuning.KEYS = table.freeze({
	RUN_TIMEOUT_SECONDS = "run_timeout_seconds",
	EXTRACT_CHANNEL_SECONDS = "extract_channel_seconds",
	DEATH_BAG_TTL_SECONDS = "death_bag_ttl_seconds",
	DEATH_BAG_OWNER_ONLY_SECONDS = "death_bag_owner_only_seconds",
	STASH_CAPACITY = "stash_capacity",
})

local function def(
	key: string,
	kind: string,
	default: number,
	min: number,
	max: number,
	scope: string
): Definition
	return table.freeze({ key = key, type = kind, default = default, min = min, max = max, scope = scope })
end

-- Stash capacity max 24: WeaponInstances.MAX_SHIELD_RECORDS (32) must cover the chest plus 7 grid
-- slots plus 1 worn shield, and the chest may never exceed Settlement's own limit of 1000.
local DEFINITIONS: { [string]: Definition } = table.freeze({
	run_timeout_seconds = def("run_timeout_seconds", "number", 3600, 60, 14400, "player"),
	extract_channel_seconds = def("extract_channel_seconds", "number", 5, 1, 60, "player"),
	death_bag_ttl_seconds = def("death_bag_ttl_seconds", "number", 600, 30, 1800, "global"),
	death_bag_owner_only_seconds = def("death_bag_owner_only_seconds", "number", 300, 0, 900, "global"),
	stash_capacity = def("stash_capacity", "integer", 20, 1, 24, "global"),
})

function Tuning.definition(key: any): Definition?
	if type(key) ~= "string" then
		return nil
	end
	return DEFINITIONS[key]
end

-- The default of a known key, else nil.
function Tuning.default(key: any): number?
	local definition = Tuning.definition(key)
	return if definition then definition.default else nil
end

-- Validates ONE raw value for one key. Returns (value, accepted). Unknown key: (nil, false).
-- Rejected input returns (default, false).
function Tuning.validate(key: any, raw: any): (number?, boolean)
	local definition = Tuning.definition(key)
	if definition == nil then
		return nil, false
	end
	if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw == -math.huge then
		return definition.default, false
	end
	if raw < definition.min or raw > definition.max then
		return definition.default, false
	end
	if definition.type == "integer" and raw ~= math.floor(raw) then
		return definition.default, false
	end
	return raw, true
end

-- The two death-bag windows are only meaningful together: the owner-only lock must end before the
-- bag disappears. When the (already validated) lock is not shorter than the TTL both fall back to
-- the defaults. Takes the two values, so it reads nothing itself.
function Tuning.deathBagWindows(ttl: any, ownerOnly: any): (number, number)
	local defaultTtl = DEFINITIONS.death_bag_ttl_seconds.default
	local defaultLock = DEFINITIONS.death_bag_owner_only_seconds.default
	if type(ttl) ~= "number" or type(ownerOnly) ~= "number" or ownerOnly >= ttl then
		return defaultTtl, defaultLock
	end
	return ttl, ownerOnly
end

return Tuning
