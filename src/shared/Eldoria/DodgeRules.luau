--!strict
--[[
	DodgeRules — pure rules for the server-authoritative dodge of Movement 2b: Energy cost, cooldown
	and invulnerability frames (i-frames). No requires, no Instances, no services, no clock of its
	own: every time value is passed in by the caller (vendor Movement passes its server clock), so the
	Lune tests use a fake clock. Always on; tuning lives in DEFAULTS.

	DEFAULTS (all tunable; validate(cfg) checks every field):
	  energyCost     25    Energy spent ONCE per accepted dodge (needs energy >= energyCost)
	  cooldown       1.2   seconds after an ACCEPTED dodge before the next one is allowed
	  iframeSeconds  0.35  seconds of invulnerability after an accepted dodge (<= cooldown)
	  dashDuration   0.25  seconds the client dash lasts (published for presentation, <= cooldown)

	newState() -> { cooldownUntil = -inf, iframeUntil = -inf }
	canDodge(state, now, energy, cfg) -> (ok, reason?)   reason "cooldown" | "energy"
	start(state, now, cfg)            cooldownUntil = now + cooldown, iframeUntil = now + iframeSeconds
	isInvulnerable(state, now) -> boolean
	validate(cfg) -> { string }       sorted problems, empty = valid

	A REJECTED dodge changes no state (no cooldown starts). An accepted dodge is never refunded:
	start() only moves the deadlines forward and nothing here gives Energy back.
]]

local DodgeRules = {}

DodgeRules.DEFAULTS = {
	energyCost = 25,
	cooldown = 1.2,
	iframeSeconds = 0.35,
	dashDuration = 0.25,
}

-- [field] = { min, max } inclusive.
local BOUNDS: { [string]: { number } } = {
	energyCost = { 0, 100 },
	cooldown = { 0.1, 10 },
	iframeSeconds = { 0, 2 },
	dashDuration = { 0, 2 },
}

export type State = { cooldownUntil: number, iframeUntil: number }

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
	table.sort(problems)
	return problems
end

function DodgeRules.newState(): State
	return { cooldownUntil = -math.huge, iframeUntil = -math.huge }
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

-- Call only after canDodge accepted. Starts the cooldown and the i-frame window at `now`.
function DodgeRules.start(state: State, now: number, cfg: any)
	state.cooldownUntil = now + cfg.cooldown
	state.iframeUntil = now + cfg.iframeSeconds
end

function DodgeRules.isInvulnerable(state: State?, now: number): boolean
	return state ~= nil and isFinite(now) and now < state.iframeUntil
end

return DodgeRules
