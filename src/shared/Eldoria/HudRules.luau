--!strict
--[[
	Eldoria HUD rules: pure functions and validated configuration, no Instances, no requires.
	Visibility and state decisions of the vitals HUD live here so they can be tested with a fake clock;
	the client scripts only apply the results. See docs/HUD-DESIGN.md.
]]

export type Config = {
	staminaAutoHideSeconds: number,
	lowPercent: number,
}

local HudRules = {}

HudRules.DEFAULTS = {
	staminaAutoHideSeconds = 2,
	lowPercent = 25,
} :: Config

local RANGES: { [string]: { number } } = {
	staminaAutoHideSeconds = { 0, 60 },
	lowPercent = { 1, 90 },
}

local function finite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- Validated copy of the defaults with overrides applied; a bad value falls back and is reported.
function HudRules.resolve(overrides: any): (Config, { string })
	local out: any = table.clone(HudRules.DEFAULTS)
	local problems = {}
	if overrides == nil then
		return out :: Config, problems
	end
	if type(overrides) ~= "table" then
		return out :: Config, { "overrides_not_a_table" }
	end
	for key, value in pairs(overrides) do
		local range = RANGES[key :: string]
		if range == nil then
			table.insert(problems, "unknown_key:" .. tostring(key))
		elseif finite(value) and value >= range[1] and value <= range[2] then
			out[key] = value
		else
			table.insert(problems, "bad_value:" .. tostring(key))
		end
	end
	return out :: Config, problems
end

-- Fraction 0..1 of value/max, or nil when either is not a finite number or max <= 0.
function HudRules.fraction(value: any, max: any): number?
	if not finite(value) or not finite(max) or (max :: number) <= 0 then
		return nil
	end
	return math.clamp((value :: number) / (max :: number), 0, 1)
end

-- Whole-number percent 0..100 of a fraction (rounded).
function HudRules.percent(fraction: number): number
	return math.floor(math.clamp(fraction, 0, 1) * 100 + 0.5)
end

function HudRules.isLow(percent: number, config: Config): boolean
	return percent <= config.lowPercent
end

-- The stamina bar is shown while not full, and for staminaAutoHideSeconds after the last change.
-- lastChangeAt is the time the value last changed (nil = never changed since start: hidden when full).
function HudRules.staminaVisible(
	fraction: number?,
	lastChangeAt: number?,
	now: number,
	config: Config
): boolean
	if fraction == nil then
		return true -- a missing value is shown (grey "--") so a broken stat is noticed
	end
	if fraction < 0.995 then
		return true
	end
	if lastChangeAt == nil or now < lastChangeAt then
		return false
	end
	return now - lastChangeAt < config.staminaAutoHideSeconds
end

return HudRules
