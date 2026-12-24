--!strict
-- Pure hit-feedback maths (no Roblox instances, no services). Presentation only: the server stays
-- authoritative for damage; the client derives "damage dealt" from observed Humanoid health drops.

export type HealthState = { health: number, maxHealth: number }

local HitFeedback = {}

local function clamp01(value: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(value, 0, 1)
end

-- Damage number text: rounded to an integer, at least 1.
function HitFeedback.formatDamage(damage: number): string
	if damage ~= damage then
		return "1"
	end
	return tostring(math.max(1, math.floor(damage + 0.5)))
end

-- Hit intensity 0..1 = damage relative to max health (0 for an invalid max health).
function HitFeedback.intensity(damage: number, maxHealth: number): number
	if maxHealth ~= maxHealth or maxHealth <= 0 then
		return 0
	end
	return clamp01(damage / maxHealth)
end

-- Shake amplitude (studs) at `elapsed` seconds: quadratic decay from `peak` to 0 over `duration`.
function HitFeedback.shakeAmplitude(peak: number, elapsed: number, duration: number): number
	if duration <= 0 or elapsed >= duration then
		return 0
	end
	local remaining = 1 - math.max(elapsed, 0) / duration
	return peak * remaining * remaining
end

-- Vignette opacity (1 = opaque) at `elapsed` seconds: starts between minAlpha..maxAlpha by
-- intensity and fades linearly to 0 over `duration`.
function HitFeedback.vignetteAlpha(
	intensity: number,
	elapsed: number,
	duration: number,
	minAlpha: number,
	maxAlpha: number
): number
	if duration <= 0 or elapsed >= duration then
		return 0
	end
	local start = minAlpha + (maxAlpha - minAlpha) * clamp01(intensity)
	return start * (1 - math.max(elapsed, 0) / duration)
end

-- HealthTracker: returns (damageDealt, nextState).
-- Damage is 0 on the first sample (prev == nil), when health did not drop, or when MaxHealth
-- changed in the same step (rebaseline; e.g. race apply lowers MaxHealth and clamps Health).
-- A drop to 0 (killing blow) counts.
HitFeedback.HealthTracker = {}

function HitFeedback.HealthTracker.sample(
	prev: HealthState?,
	health: number,
	maxHealth: number
): (number, HealthState)
	local nextState: HealthState = { health = health, maxHealth = maxHealth }
	if prev == nil or prev.maxHealth ~= maxHealth then
		return 0, nextState
	end
	local dropped = prev.health - health
	if dropped > 0 then
		return dropped, nextState
	end
	return 0, nextState
end

-- Shield feedback: decides from a character attribute (EldoriaBlockSeq / EldoriaGuardBreakSeq, +1 per
-- server-confirmed event) whether one effect plays. `baseline` is the last value seen for this character
-- (nil = not read yet, a missing attribute counts as 0). Returns (play, nextBaseline): only a HIGHER value
-- plays, once, however far it jumped; an equal value plays nothing; a lower value (server reset) only
-- resets the baseline. Anything that is not a finite number reads as 0.
function HitFeedback.sequenceStep(baseline: number?, value: any): (boolean, number)
	local current = 0
	if type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
		current = value
	end
	if baseline == nil then
		return false, current -- first read is the baseline: streamed-in history never plays
	end
	return current > baseline, current
end

return HitFeedback
