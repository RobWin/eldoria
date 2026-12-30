--!strict
--[[
	BlockRules — pure rules for the server-authoritative shield block (Combat 3): raise time, frontal
	arc, Energy cost of a blocked hit and guard break. No requires, no Instances, no services, no clock
	of its own: every time value is passed in by the caller (vendor Movement passes its server clock), so
	the Lune tests use a fake clock. No parry. Always on; tuning lives in DEFAULTS.

	DEFAULTS (all tunable; validate(cfg) checks every field):
	  raiseSeconds     0.15  seconds after raising before the shield protects
	  arcDegrees       120   full width of the protected arc around the victim's facing
	  energyPerDamage  1     Energy spent per point of raw damage of a blocked hit
	  breakSeconds     1     guard break: no block and no attack for this long
	  speedMult        0.5   walk speed factor while blocking (no sprint either)
	  attemptInterval  0.25  minimum seconds between two evaluated raise attempts (rate limit)
	  minRaiseEnergy   20    Energy needed to raise the shield (checked by the caller, Movement); a shield
	                         that is already up stays up below it

	newState() -> state (lowered)
	isBroken(state, now) -> boolean      guard break running
	takeAttempt(state, now, cfg) -> bool consumes one raise attempt; false inside attemptInterval
	raise(state, now, cfg) / lower(state)
	isRaised(state) -> boolean           raised, protecting or not
	protects(state, now) -> boolean      raised for at least raiseSeconds
	inArc(lookX, lookZ, toX, toZ, cfg)   horizontal facing against the horizontal direction to the
	                                     attacker; edge inclusive, zero or non-finite input = false
	absorb(state, now, energy, raw, cfg) -> (cost, broke)
	                                     call for a blocked hit. When the cost uses up the Energy the
	                                     guard breaks: shield down, brokenUntil = now + breakSeconds.
	                                     The hit that breaks the guard is still blocked. With energyPerDamage 0
	                                     (directional prototype) a hit costs nothing and never breaks it.
	validate(cfg) -> { string }          sorted problems, empty = valid
]]

local BlockRules = {}

BlockRules.DEFAULTS = {
	raiseSeconds = 0.15,
	arcDegrees = 120,
	energyPerDamage = 1,
	breakSeconds = 1,
	speedMult = 0.5,
	attemptInterval = 0.25,
	minRaiseEnergy = 20,
}

-- [field] = { min, max } inclusive.
local BOUNDS: { [string]: { number } } = {
	raiseSeconds = { 0, 2 },
	arcDegrees = { 1, 360 },
	energyPerDamage = { 0, 10 },
	breakSeconds = { 0, 10 },
	speedMult = { 0.1, 1 },
	attemptInterval = { 0, 2 },
	minRaiseEnergy = { 0, 100 },
}

local ARC_TOLERANCE = 1e-6

export type State = { raised: boolean, protectsAt: number, brokenUntil: number, nextAttemptAt: number }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function BlockRules.validate(cfg: any): { string }
	if type(cfg) ~= "table" then
		return { "not-a-table" }
	end
	local problems = {}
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

function BlockRules.newState(): State
	return { raised = false, protectsAt = math.huge, brokenUntil = -math.huge, nextAttemptAt = -math.huge }
end

function BlockRules.isBroken(state: State?, now: number): boolean
	return state ~= nil and isFinite(now) and now < state.brokenUntil
end

function BlockRules.takeAttempt(state: State, now: number, cfg: any): boolean
	if not isFinite(now) or now < state.nextAttemptAt then
		return false
	end
	state.nextAttemptAt = now + cfg.attemptInterval
	return true
end

function BlockRules.raise(state: State, now: number, cfg: any)
	if not state.raised then
		state.raised = true
		state.protectsAt = now + cfg.raiseSeconds
	end
end

function BlockRules.lower(state: State)
	state.raised = false
	state.protectsAt = math.huge
end

function BlockRules.isRaised(state: State?): boolean
	return state ~= nil and state.raised
end

function BlockRules.protects(state: State?, now: number): boolean
	return state ~= nil and state.raised and isFinite(now) and now >= state.protectsAt
end

function BlockRules.inArc(lookX: number, lookZ: number, toX: number, toZ: number, cfg: any): boolean
	local lengths = math.sqrt((lookX * lookX + lookZ * lookZ) * (toX * toX + toZ * toZ))
	if not isFinite(lengths) or lengths < 1e-6 then
		return false
	end
	local cosine = (lookX * toX + lookZ * toZ) / lengths
	return cosine >= math.cos(math.rad(cfg.arcDegrees / 2)) - ARC_TOLERANCE
end

function BlockRules.absorb(
	state: State,
	now: number,
	energy: number,
	raw: number,
	cfg: any
): (number, boolean)
	local cost = raw * cfg.energyPerDamage
	if cfg.energyPerDamage == 0 or energy - cost > 0 then
		return cost, false
	end
	BlockRules.lower(state)
	state.brokenUntil = now + cfg.breakSeconds
	return cost, true
end

return BlockRules
