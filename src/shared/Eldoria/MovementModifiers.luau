--!strict
--[[
	MovementModifiers — pure rules for the server-authoritative speed modifiers of Movement 2a:
	sneak stance, hit-slow, low-HP limp and
	the use of a healing item. No requires, no Instances, no services, no clock of its
	own: every time value is passed in by the caller (the Port passes the server clock), so the Lune tests use
	a fake clock.

	DEFAULTS (all tunable; validate(cfg) checks every field):
	  sneakMult      0.5   speed factor while sneaking (sprint is refused while sneaking)
	  hitSlowMult    0.7   speed factor while a hit-slow is active
	  hitSlowSeconds 0.6   hit-slow duration; a new hit REFRESHES the end time, it never stacks
	  limpBelow      0.30  HP fraction below which the limp starts
	  limpMinMult    0.75  limp factor at 0 HP (linear from 1 at limpBelow down to limpMinMult at 0)
	  healUseMult    0.5   speed factor while a healing item is used (sprint is refused meanwhile)
	  floorMult      0.35  lower clamp of the composed factor

	newState() -> { hitSlowUntil = -inf }
	limpMult(hpFraction, cfg) -> number
	onHit(state, now, cfg)         sets state.hitSlowUntil = now + hitSlowSeconds (refresh, no stack)
	hitSlowActive(state, now) -> boolean
	compose({ sneaking, healing, hpFraction, now, state }, cfg) -> (mult, sprintAllowed)
	validate(cfg) -> { string }    sorted problems, empty = valid
]]

local MovementModifiers = {}

MovementModifiers.DEFAULTS = {
	sneakMult = 0.5,
	hitSlowMult = 0.7,
	hitSlowSeconds = 0.6,
	limpBelow = 0.30,
	limpMinMult = 0.75,
	healUseMult = 0.5,
	floorMult = 0.35,
}

-- [field] = { min, max } inclusive.
local BOUNDS: { [string]: { number } } = {
	sneakMult = { 0.1, 1 },
	hitSlowMult = { 0.1, 1 },
	hitSlowSeconds = { 0, 5 },
	limpBelow = { 0, 1 },
	limpMinMult = { 0.1, 1 },
	healUseMult = { 0.1, 1 },
	floorMult = { 0.1, 1 },
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function MovementModifiers.validate(cfg: any): { string }
	local problems = {}
	if type(cfg) ~= "table" then
		return { "not-a-table" }
	end
	for key in pairs(cfg) do
		if type(key) ~= "string" or BOUNDS[key] == nil then
			table.insert(problems, "unknown-field:" .. tostring(key))
		end
	end
	for name, range in pairs(BOUNDS) do
		local value = cfg[name]
		if not isFinite(value) then
			table.insert(problems, "invalid:" .. name)
		elseif value < range[1] or value > range[2] then
			table.insert(problems, "out-of-range:" .. name)
		end
	end
	table.sort(problems)
	return problems
end

function MovementModifiers.newState(): { hitSlowUntil: number }
	return { hitSlowUntil = -math.huge }
end

-- 1 at or above limpBelow (and for a non-finite fraction), linear down to limpMinMult at 0 HP.
function MovementModifiers.limpMult(hpFraction: any, cfg: any): number
	if not isFinite(hpFraction) then
		return 1
	end
	local below = cfg.limpBelow
	if below <= 0 or hpFraction >= below then
		return 1
	end
	local t = math.clamp(hpFraction / below, 0, 1)
	return cfg.limpMinMult + (1 - cfg.limpMinMult) * t
end

-- A new hit refreshes the end time (never stacks, never shortens below the fresh window).
function MovementModifiers.onHit(state: any, now: number, cfg: any)
	if type(state) ~= "table" or not isFinite(now) then
		return
	end
	state.hitSlowUntil = now + cfg.hitSlowSeconds
end

function MovementModifiers.hitSlowActive(state: any, now: number): boolean
	if type(state) ~= "table" or not isFinite(now) then
		return false
	end
	local untilTime = state.hitSlowUntil
	return isFinite(untilTime) and now < untilTime
end

-- Composed speed factor (product of the active modifiers, clamped to [floorMult, 1]) and whether
-- sprinting is allowed (never while sneaking or using a healing item).
function MovementModifiers.compose(input: any, cfg: any): (number, boolean)
	local sneaking = type(input) == "table" and input.sneaking == true
	local healing = type(input) == "table" and input.healing == true
	local mult = 1
	if sneaking then
		mult *= cfg.sneakMult
	end
	if healing then
		mult *= cfg.healUseMult
	end
	if type(input) == "table" then
		if MovementModifiers.hitSlowActive(input.state, input.now) then
			mult *= cfg.hitSlowMult
		end
		mult *= MovementModifiers.limpMult(input.hpFraction, cfg)
	end
	return math.clamp(mult, cfg.floorMult, 1), not sneaking and not healing
end

return MovementModifiers
