--!strict
--[[
	DodgeRules — pure rules for the server-authoritative dodge of Movement 2b: Energy cost, cooldown
	and invulnerability frames (i-frames). No requires, no Instances, no services, no clock of its
	own: every time value is passed in by the caller (vendor Movement passes its server clock), so the
	Lune tests use a fake clock. Always on; tuning lives in DEFAULTS.

	DEFAULTS (all tunable; validate(cfg) checks every field):
	  energyCost     25    Energy spent ONCE per accepted dodge (needs energy >= energyCost)
	  cooldown       1.6   seconds after an ACCEPTED dodge before the next one is allowed
	  iframeSeconds  0.35  seconds of invulnerability after an accepted dodge (<= cooldown)
	  dashDuration   0.25  seconds the client dash lasts (published for presentation, <= cooldown)
	  rollSeconds    0.45  length of the roll (the visible roll of MovementPose.rollDuration(dashDuration))
	  recoverySeconds 0.4  getting up after the roll. No attack or block during roll and recovery, and the
	                       i-frames must end within the roll, so the player is always hittable while recovering
	  busySpeedMult  0.5   walk speed factor during roll and recovery (no sprint either)
	  regenDelay     1     seconds after the END of the roll without Energy regeneration

	newState() -> { cooldownUntil = -inf, iframeUntil = -inf, busyUntil = -inf, regenAt = -inf }
	canDodge(state, now, energy, cfg) -> (ok, reason?)   reason "cooldown" | "energy"
	start(state, now, cfg)            sets every deadline from `now`
	isInvulnerable(state, now) -> boolean
	busySeconds(cfg) -> number        rollSeconds + recoverySeconds
	isBusy(state, now) -> boolean     rolling or recovering
	mayRegen(state, now) -> boolean   the regeneration pause after the roll is over (nil state: true)
	validate(cfg) -> { string }       sorted problems, empty = valid

	A REJECTED dodge changes no state (no cooldown starts). An accepted dodge is never refunded:
	start() only moves the deadlines forward and nothing here gives Energy back.
]]

local DodgeRules = {}

DodgeRules.DEFAULTS = {
	energyCost = 25,
	cooldown = 1.6,
	iframeSeconds = 0.35,
	dashDuration = 0.25,
	rollSeconds = 0.45,
	recoverySeconds = 0.4,
	busySpeedMult = 0.5,
	regenDelay = 1,
}

-- [field] = { min, max } inclusive.
local BOUNDS: { [string]: { number } } = {
	energyCost = { 0, 100 },
	cooldown = { 0.1, 10 },
	iframeSeconds = { 0, 2 },
	dashDuration = { 0, 2 },
	rollSeconds = { 0, 2 },
	recoverySeconds = { 0, 5 },
	busySpeedMult = { 0.1, 1 },
	regenDelay = { 0, 10 },
}

export type State = { cooldownUntil: number, iframeUntil: number, busyUntil: number, regenAt: number }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DodgeRules.validate(cfg: any): { string }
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
	if isFinite(cfg.cooldown) then
		if isFinite(cfg.iframeSeconds) and cfg.iframeSeconds > cfg.cooldown then
			table.insert(problems, "iframes-exceed-cooldown")
		end
		if isFinite(cfg.dashDuration) and cfg.dashDuration > cfg.cooldown then
			table.insert(problems, "dash-exceeds-cooldown")
		end
	end
	if isFinite(cfg.rollSeconds) then
		if isFinite(cfg.iframeSeconds) and cfg.iframeSeconds > cfg.rollSeconds then
			table.insert(problems, "iframes-exceed-roll")
		end
		if
			isFinite(cfg.recoverySeconds)
			and isFinite(cfg.cooldown)
			and cfg.rollSeconds + cfg.recoverySeconds > cfg.cooldown
		then
			table.insert(problems, "recovery-exceeds-cooldown")
		end
	end
	table.sort(problems)
	return problems
end

function DodgeRules.newState(): State
	return {
		cooldownUntil = -math.huge,
		iframeUntil = -math.huge,
		busyUntil = -math.huge,
		regenAt = -math.huge,
	}
end

-- Pure check, never mutates. A non-finite clock refuses as "cooldown"; a non-finite Energy as "energy".
function DodgeRules.canDodge(state: State, now: number, energy: number, cfg: any): (boolean, string?)
	if not isFinite(now) or now < state.cooldownUntil then
		return false, "cooldown"
	end
	if not isFinite(energy) or energy < cfg.energyCost then
		return false, "energy"
	end
	return true, nil
end

function DodgeRules.busySeconds(cfg: any): number
	return cfg.rollSeconds + cfg.recoverySeconds
end

-- Call only after canDodge accepted. Starts every window at `now`.
function DodgeRules.start(state: State, now: number, cfg: any)
	state.cooldownUntil = now + cfg.cooldown
	state.iframeUntil = now + cfg.iframeSeconds
	state.busyUntil = now + DodgeRules.busySeconds(cfg)
	state.regenAt = now + cfg.rollSeconds + cfg.regenDelay
end

function DodgeRules.isInvulnerable(state: State?, now: number): boolean
	return state ~= nil and isFinite(now) and now < state.iframeUntil
end

function DodgeRules.isBusy(state: State?, now: number): boolean
	return state ~= nil and isFinite(now) and now < state.busyUntil
end

function DodgeRules.mayRegen(state: State?, now: number): boolean
	return state == nil or (isFinite(now) and now >= state.regenAt)
end

return DodgeRules
