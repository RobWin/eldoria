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

-- A guard that stopped only a part of the hit (the sword guard "front") still lets damage through.
local function passed(payload: any): boolean
	return type(payload.damage) == "number" and payload.damage > 0
end

-- What the attacker sees of a CombatResult: "hit", "blocked", "partialBlock" (blocked, but with damage), "guardBreak" (with
-- or without damage) or nil (missed, refused, dodged, or a player
-- victim that took no damage, e.g. a ForceField).
function HitFeedback.attackerView(payload: any): string?
	if type(payload) ~= "table" or payload.ok ~= true or payload.hit ~= true then
		return nil
	end
	local outcome = payload.outcome
	if outcome == "blocked" then
		return if passed(payload) then "partialBlock" else "blocked"
	elseif outcome == "guardBreak" then
		return outcome
	end
	local harmless = type(payload.damage) == "number" and payload.damage <= 0
	return if outcome == "hit" and not harmless then "hit" else nil
end

-- The mark at the target of an own arrow or thrown spear, as Loc key: missed, dodged or stopped by a guard. nil for melee,
-- spells, a refused shot and every other hit, also one without damage (ForceField).
local MARKS: { [string]: string } =
	{ blocked = "combat.blocked", guardBreak = "combat.blocked", dodged = "combat.dodged" }

function HitFeedback.rangedMark(payload: any): string?
	if type(payload) ~= "table" or payload.ok ~= true then
		return nil
	elseif payload.source ~= "bow" and payload.source ~= "throw" then
		return nil
	elseif payload.hit == false then
		return "combat.miss"
	end
	return if payload.hit == true and type(payload.outcome) == "string" then MARKS[payload.outcome] else nil
end

-- Sound of a block. guardDirection = EldoriaGuardDir of the blocking character: set only while a sword guard is up.
function HitFeedback.blockCue(guardDirection: any): string
	return if guardDirection ~= nil then "swordBlock" else "shieldBlock"
end

-- What the victim sees of an IncomingHit beyond the health drop: "hit" (direction indicator and cry), "blocked" (text and kick),
-- "partialBlock" (its own text, kick and direction indicator; the number comes from the health drop),
-- "guardBreak" (its own text and a colour pulse) or nil. Spark and sound of both come from the shield feedback; a dodge
-- shows nothing.
function HitFeedback.victimView(payload: any): string?
	if type(payload) ~= "table" then
		return nil
	elseif payload.outcome == "blocked" then
		return if passed(payload) then "partialBlock" else "blocked"
	elseif payload.outcome == "guardBreak" then
		return payload.outcome
	end
	local hurt = type(payload.damage) == "number" and payload.damage > 0
	return if payload.outcome == "hit" and hurt then "hit" else nil
end

-- Screen angle of an attacker in degrees, clockwise: 0 = straight ahead (top), 90 = right, 180 = behind. (lookX, lookZ) is
-- the camera's look, (x, z) the way from the player to the attacker. nil without a horizontal direction.
function HitFeedback.hitAngle(lookX: number, lookZ: number, x: number, z: number): number?
	local ahead = lookX * x + lookZ * z
	local right = lookX * z - lookZ * x
	if not (math.abs(ahead) + math.abs(right) > 1e-6) then
		return nil -- also NaN
	end
	return math.deg(math.atan2(right, ahead))
end

-- Block and guard break texts: two rows, the own guard above the guard of the target. The marks at the target of a shot
-- (rangedMark) have the same text size near the camera.
HitFeedback.CUE = {
	KEYS = { -- every Loc key shown there; the longest one sets the text size of all
		"combat.blocked",
		"combat.guard_broken_own",
		"combat.attack_blocked",
		"combat.guard_broken_target",
		"combat.partly_blocked",
		"combat.attack_partly_blocked",
		"combat.miss",
		"combat.dodged",
	},
	MAX_TEXT_SIZE = 60, -- pixels
	OUTLINE = 3, -- pixels around the letters
	SIDE_MARGIN = 16, -- pixels kept free at the left and right screen edge
	OWN_Y = 0.62, -- screen fraction of the row centre
	ATTACK_Y = 0.72,
	AIM_CLEARANCE = 18, -- pixels below the screen centre; the lift for the boss bar stops there
	ROW_PADDING = 8, -- pixels between the rows; more than both outlines
	MARK_NEAR = 40, -- studs from the camera up to which a mark has the full size; beyond it shrinks like its target
	MARK_MIN_TEXT_SIZE = 28, -- pixels, still readable; reached at about 86 studs
}

export type CueLayout = { textSize: number, width: number, ownY: number, attackY: number }

-- One text size for all cues, so none is smaller than another. widthPerPixel = width of the longest cue divided by the
-- text size it was measured at. All results in pixels; ownY and attackY are the row centres. bossTop: top edge of the
-- boss bar in the same pixels. Both rows move up as far as needed to end above it, but the own row (outline included) not
-- above AIM_CLEARANCE below the screen centre; they never move down or shrink.
function HitFeedback.cueLayout(
	widthPerPixel: number,
	screenWidth: number,
	screenHeight: number,
	bossTop: number?
): CueLayout
	local cue = HitFeedback.CUE
	local usable = screenWidth - 2 * (cue.SIDE_MARGIN + cue.OUTLINE)
	local textSize = cue.MAX_TEXT_SIZE
	if widthPerPixel > 0 then
		textSize = math.clamp(math.floor(usable / widthPerPixel), 1, cue.MAX_TEXT_SIZE)
	end
	local ownY = cue.OWN_Y * screenHeight
	local attackY = math.max(cue.ATTACK_Y * screenHeight, ownY + textSize + cue.ROW_PADDING)
	if bossTop then
		local half = textSize / 2 + cue.OUTLINE
		local highest = math.min(ownY, math.ceil(screenHeight / 2 + cue.AIM_CLEARANCE + half)) -- UDim offsets truncate
		local lifted = math.max(ownY - math.max(0, attackY + half - bossTop), highest)
		attackY -= ownY - lifted
		ownY = lifted
	end
	return {
		textSize = textSize,
		width = math.ceil(textSize * widthPerPixel) + 2 * cue.OUTLINE,
		ownY = ownY,
		attackY = attackY,
	}
end

-- Text size and box width in pixels of a mark `distance` studs from the camera. layout = cueLayout.
function HitFeedback.markSize(layout: CueLayout, distance: number): (number, number)
	local cue = HitFeedback.CUE
	local textSize = layout.textSize
	if distance > cue.MARK_NEAR then
		local smallest = math.min(cue.MARK_MIN_TEXT_SIZE, textSize)
		textSize = math.max(smallest, math.floor(textSize * cue.MARK_NEAR / distance))
	end
	local textWidth = (layout.width - 2 * cue.OUTLINE) * textSize / layout.textSize
	return textSize, math.ceil(textWidth) + 2 * cue.OUTLINE
end

-- Own arrows and spears: the server applies the damage at the release, the attacker's effects wait for the visible impact.
-- The CombatResult comes before the health drop, so it announces the drop of `key` (the victim); the next drop within
-- CLAIM_SECONDS takes the announcement and gets the seconds left to wait. An unannounced drop waits 0.
HitFeedback.CLAIM_SECONDS = 0.5
HitFeedback.Arrivals = {}

export type Arrivals = { [any]: { { expires: number, arrivesAt: number } } }

function HitFeedback.Arrivals.announce(state: Arrivals, key: any, now: number, arrivesAt: number)
	state[key] = state[key] or {}
	table.insert(state[key], { expires = now + HitFeedback.CLAIM_SECONDS, arrivesAt = arrivesAt })
end

function HitFeedback.Arrivals.take(state: Arrivals, key: any, now: number): number
	local list = state[key]
	while list and #list > 0 do
		local entry = table.remove(list, 1) :: any
		if now <= entry.expires then
			return math.max(0, entry.arrivesAt - now)
		end
	end
	state[key] = nil
	return 0
end

-- One blocked hit reaches the attacker twice, in either order: as CombatResult (`claim`) and as a raised counter of the
-- victim (`raised`). The attacker shows it once, from the CombatResult. raised() == false: claimed already, show nothing;
-- true: wait GRACE_SECONDS, then show it only if release() is true, i.e. no claim came meanwhile (somebody else's hit).
HitFeedback.GRACE_SECONDS = 0.1
HitFeedback.BlockClaims = {}

export type BlockClaims = { [any]: { waiting: number, claims: { number } } }

local function claimsOf(state: BlockClaims, key: any): any
	state[key] = state[key] or { waiting = 0, claims = {} }
	return state[key]
end

function HitFeedback.BlockClaims.claim(state: BlockClaims, key: any, now: number)
	local entry = claimsOf(state, key)
	if entry.waiting > 0 then
		entry.waiting -= 1
	else
		table.insert(entry.claims, now + HitFeedback.CLAIM_SECONDS)
	end
end

function HitFeedback.BlockClaims.raised(state: BlockClaims, key: any, now: number): boolean
	local entry = claimsOf(state, key)
	while #entry.claims > 0 do
		if now <= table.remove(entry.claims, 1) then
			return false
		end
	end
	entry.waiting += 1
	return true
end

function HitFeedback.BlockClaims.release(state: BlockClaims, key: any): boolean
	local entry = state[key]
	if entry == nil or entry.waiting == 0 then
		return false
	end
	entry.waiting -= 1
	return true
end

return HitFeedback
