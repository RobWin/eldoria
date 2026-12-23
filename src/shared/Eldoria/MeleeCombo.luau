--!strict
-- Pure melee combo state machine (no Roblox services). Client presentation only: it decides WHEN the
-- client may start a swing animation and WHEN it may send CombatSwing. SurvivorCore stays the only
-- damage authority and silently drops swings inside the cooldown of the weapon that swung last, so every
-- send is gated.
--
-- Authority statement: `step.hitDelay` in the config is the single authority for WHEN CombatSwing is
-- sent (send time = swing start + hitDelay). A 'Hit' KeyframeMarker is only a presentation signal
-- (e.g. weapon trail on/off) and never triggers a send.

export type Step = { hitDelay: number, duration: number }
export type Config = {
	steps: { Step },
	resetAfter: number?, -- idle seconds after the last accepted swing before the combo restarts
	cooldown: number?, -- server cooldown of the weapon this config is for
	jitter: number?, -- safety margin on top of the cooldown (network/clock jitter)
	bufferWindow: number?, -- an early click up to this long before ready is remembered
}
export type State = {
	step: number, -- index of the last accepted step (0 = none)
	lastAcceptAt: number?,
	readyAt: number?, -- earliest next send, fixed at the last send with the cooldown of the weapon that sent
	bufferedAt: number?, -- swing start time of a buffered click
}
export type Decision = {
	kind: string, -- "accept" | "buffer" | "reject" | "unhandled"
	step: number?,
	swingAt: number?, -- accept: swing start; buffer: when to retry via flush
	sendAt: number?, -- accept only: when to fire CombatSwing
}

local MeleeCombo = {}

MeleeCombo.DEFAULT_COOLDOWN = 0.6
MeleeCombo.DEFAULT_JITTER = 0.05
MeleeCombo.DEFAULT_BUFFER_WINDOW = 0.40
MeleeCombo.DEFAULT_RESET_AFTER = 1.2

local function cooldownOf(config: Config): number
	return config.cooldown or MeleeCombo.DEFAULT_COOLDOWN
end

function MeleeCombo.newState(): State
	return { step = 0 }
end

-- Earliest time the next CombatSwing may be sent (0 when nothing was sent yet), whatever weapon is held now.
function MeleeCombo.nextReadyAt(state: State): number
	return state.readyAt or 0
end

-- Never lowers readyAt.
local function sent(state: State, sentAt: number, cooldown: number, jitter: number)
	state.readyAt = math.max(MeleeCombo.nextReadyAt(state), sentAt + cooldown + jitter)
end

-- Playback speed so a track of `trackLength` seconds takes at most min(step.duration, cooldown).
-- Never slower than 1 (tracks shorter than the target play at their natural speed).
function MeleeCombo.playbackSpeed(trackLength: number?, step: Step, config: Config): number
	local target = math.min(step.duration, cooldownOf(config))
	if trackLength == nil or trackLength <= 0 or target <= 0 then
		return 1
	end
	return math.max(1, trackLength / target)
end

-- Records a CombatSwing that did not go through request (non-animated tools): the server cooldown is per
-- player across all tools. `cooldown` is the one of the weapon that sent (nil = the default).
function MeleeCombo.recordSend(state: State, sentAt: number, cooldown: number?)
	sent(state, sentAt, cooldown or MeleeCombo.DEFAULT_COOLDOWN, MeleeCombo.DEFAULT_JITTER)
end

-- Drops a buffered click (unequip, death, character removal).
function MeleeCombo.cancel(state: State)
	state.bufferedAt = nil
end

function MeleeCombo.reset(state: State)
	state.step = 0
	state.lastAcceptAt = nil
	state.readyAt = nil
	state.bufferedAt = nil
end

local function nextStepIndex(state: State, config: Config, now: number): number
	local count = #config.steps
	local acceptedAt = state.lastAcceptAt
	local resetAfter = config.resetAfter or MeleeCombo.DEFAULT_RESET_AFTER
	if state.step == 0 or acceptedAt == nil or now - acceptedAt > resetAfter then
		return 1
	end
	return (state.step % count) + 1
end

-- Decides a click at time `now`. weaponType nil (not a handled weapon) or an empty step list returns
-- "unhandled". The state advances (step, readyAt) only on "accept".
function MeleeCombo.request(state: State, weaponType: string?, config: Config?, now: number): Decision
	if weaponType == nil or config == nil or #config.steps == 0 then
		return { kind = "unhandled" }
	end
	local index = nextStepIndex(state, config, now)
	local step = config.steps[index]
	local earliestSend = MeleeCombo.nextReadyAt(state)
	if now + step.hitDelay >= earliestSend - 1e-9 then -- epsilon: flush at readyStart must not lose to float rounding
		state.step = index
		state.lastAcceptAt = now
		sent(state, now + step.hitDelay, cooldownOf(config), config.jitter or MeleeCombo.DEFAULT_JITTER)
		state.bufferedAt = nil
		return { kind = "accept", step = index, swingAt = now, sendAt = now + step.hitDelay }
	end
	-- Not sendable yet: the swing could start at earliestSend - hitDelay.
	local readyStart = earliestSend - step.hitDelay
	if
		state.bufferedAt == nil
		and readyStart - now <= (config.bufferWindow or MeleeCombo.DEFAULT_BUFFER_WINDOW)
	then
		state.bufferedAt = readyStart
		return { kind = "buffer", step = index, swingAt = readyStart }
	end
	return { kind = "reject", step = index }
end

-- Called when a buffered click becomes due. Returns the accept decision, or nil when nothing is buffered
-- or it is not due yet.
-- Second return value: seconds still to wait when the call came early (the buffer is kept; the caller
-- reschedules), otherwise nil.
function MeleeCombo.flush(
	state: State,
	weaponType: string?,
	config: Config?,
	now: number
): (Decision?, number?)
	local due = state.bufferedAt
	if due == nil then
		return nil, nil
	end
	if now < due then
		return nil, due - now
	end
	state.bufferedAt = nil
	local decision = MeleeCombo.request(state, weaponType, config, now)
	if decision.kind == "accept" then
		return decision
	end
	return nil
end

return MeleeCombo
