--!strict
--[[
	DirectionalMeleeRules — pure rules of the Studio-only directional melee PROTOTYPE (3 directions, one-handed
	sword, optional shield). No Instances, no services, no clock of its own: every time is injected (`now`, seconds).
	Only require: BlockRules (inArc is reused, not copied). BlockRules.DEFAULTS is not changed.

	DIRECTIONS "left" | "right" | "middle"   the attacks and the guards that match one; all that is ever sent, plus:
	FRONT "front"   a GUARD only, never an attack: the block button without a direction. It matches no attack.
	  An ATTACK direction is the side the weapon comes from AS THE ATTACKER SEES IT ("right" = the swing starts at
	  the attacker's right). A GUARD direction is the side the defender guards by SCREEN side (the defender looks at
	  the attacker, so the sides are mirrored): attack "right" is stopped by guard "left" and vice versa;
	  "middle" matches itself.

	CONSTANTS
	  WINDUP 0.6, GUARD_RAISE 0.05, MIN_GUARD_CHANGE_INTERVAL 0.1, SWING_RECOVERY 0.35 (swing interval is at least
	  WINDUP + SWING_RECOVERY), FRONT_ARC_DEGREES 120, SHIELD_COVERS_ALL_DIRECTIONS true (OWNER DECISION PENDING:
	  true = a worn shield stops every direction, false = the shield also needs the matching guard direction).

	  FRONT_THROUGH 0.5 (share of a melee hit that passes the guard "front")

	isDirection(value) / isGuard(value) -> boolean   an attack direction / the same or "front"
	clipFor(direction, weaponType) -> pose key?   the pose data keeps its keys "overhead" and "thrust": "middle" is the
	                                         "thrust" of a spear and the "overhead" of everything else. A pose key is
	                                         its own clip (tools and tests); "front" and junk = nil
	guardClipFor(guard, weaponType) -> pose key?   the same for a guard; "front" shows the pose of "middle"
	isOneHandedSword(item) -> boolean        the ItemData row swings and guards in this mode (server and client ask this)

	GUARD STATE (pure, mutated in place)
	  newState(direction?) -> state            lowered; direction defaults to "front"
	  raise(state, now, direction)             raise the guard (no restart if already raised), wish `direction`.
	                                           Invalid now/direction: nothing changes. An overdue latch is settled
	                                           BEFORE raising (applied at its due time while lowered), so the
	                                           GUARD_RAISE delay always counts from `now`.
	  lower(state)                             lowers; a latched change and the throttle survive
	  wish(state, now, direction)              change direction. Rules:
	    - same as the current direction: no restart of the raise; clears a latched change (A -> B -> A clears)
	    - throttled (< MIN_GUARD_CHANGE_INTERVAL since the last applied change): latched, latest wish wins; it
	      takes effect AT its due time even if queried later; until then the old direction protects
	    - otherwise applied now, and the raise restarts (protects after GUARD_RAISE)
	    - the throttle survives lowering and raising: raise(state, now, newDir) while throttled latches newDir
	      and the old direction is what the raised guard shows until the due time
	  settle(state, now)                       applies a latched change that is due (called by the queries)
	  protectingDirection(state, now) -> string?   guard direction if raised for >= GUARD_RAISE, else nil
	  blocks(attackDirection, guardDirection, hasShield, shieldCoversAll) -> boolean   direction decision only
	  guardThrough(attackDirection, guardDirection, source) -> number   share of a hit that passes a raised sword guard:
	                                           0 = the direction matches, FRONT_THROUGH = guard "front" against the
	                                           sources "melee" and "mob" with or without a direction, 1 = not blocked
	  nextSwingTime(now, weaponCooldown) -> number?   now + max(cooldown, WINDUP + SWING_RECOVERY)
	  inFrontCone(lookX, lookZ, toX, toZ) -> boolean  120 degree cone, BlockRules.inArc (finite-checked)
	  pack(sequence, direction, startTime, windup) -> string?   "seq|direction|start|windup" for a character attribute;
	                                                             sequence 0..MAX_SEQUENCE (2^53), windup 0..MAX_WINDUP
	  unpack(text) -> { sequence, direction, startTime, windup }?   same bounds as pack; rejects NaN/inf, unknown
	                                                             direction, extra fields, strings over MAX_PACKED_LENGTH
]]

local BlockRules = require(script.Parent.BlockRules)

local DirectionalMeleeRules = {}

DirectionalMeleeRules.DIRECTIONS = { "left", "right", "middle" }
DirectionalMeleeRules.FRONT = "front" -- guard only
DirectionalMeleeRules.FRONT_THROUGH = 0.5
DirectionalMeleeRules.POSES = { "left", "right", "overhead", "thrust" } -- keys of the pose data, see clipFor
DirectionalMeleeRules.WINDUP = 0.6
DirectionalMeleeRules.GUARD_RAISE = 0.05
DirectionalMeleeRules.MIN_GUARD_CHANGE_INTERVAL = 0.1
DirectionalMeleeRules.SWING_RECOVERY = 0.35
DirectionalMeleeRules.FRONT_ARC_DEGREES = 120
DirectionalMeleeRules.SHIELD_COVERS_ALL_DIRECTIONS = true -- owner decision pending
DirectionalMeleeRules.MAX_PACKED_LENGTH = 64
DirectionalMeleeRules.MAX_SEQUENCE = 2 ^ 53 -- largest exactly representable integer; shared by pack and unpack
DirectionalMeleeRules.MAX_WINDUP = 60 -- seconds; shared by pack and unpack

local MIRROR: { [string]: string } = { left = "right", right = "left", middle = "middle" }
local IS_POSE = { left = true, right = true, overhead = true, thrust = true }
local MELEE_SOURCES = { melee = true, mob = true } -- of IncomingDamage; bow and throw always pass a sword
local FRONT_CFG = { arcDegrees = DirectionalMeleeRules.FRONT_ARC_DEGREES }

export type State = {
	direction: string,
	raised: boolean,
	protectsAt: number,
	lastChangeAt: number,
	pending: string?,
	pendingDue: number,
}
export type Packed = { sequence: number, direction: string, startTime: number, windup: number }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DirectionalMeleeRules.isDirection(value: any): boolean
	return type(value) == "string" and MIRROR[value] ~= nil
end

-- A direction the block button may carry.
function DirectionalMeleeRules.isGuard(value: any): boolean
	return value == DirectionalMeleeRules.FRONT or DirectionalMeleeRules.isDirection(value)
end

function DirectionalMeleeRules.clipFor(direction: any, weaponType: any): string?
	if direction == "middle" then
		return if weaponType == "spear" then "thrust" else "overhead"
	end
	return if type(direction) == "string" and IS_POSE[direction] then direction else nil
end

function DirectionalMeleeRules.guardClipFor(guard: any, weaponType: any): string?
	return DirectionalMeleeRules.clipFor(
		if guard == DirectionalMeleeRules.FRONT then "middle" else guard,
		weaponType
	)
end

-- item: a row of ItemData.Items, or nil.
function DirectionalMeleeRules.isOneHandedSword(item: any): boolean
	return type(item) == "table" and item.weaponType == "sword" and item.twoHanded ~= true
end

-- The guard direction (screen side) that stops an attack direction; nil for an invalid direction.
function DirectionalMeleeRules.mirror(direction: any): string?
	if type(direction) ~= "string" then
		return nil
	end
	return MIRROR[direction]
end

function DirectionalMeleeRules.blocks(
	attackDirection: any,
	guardDirection: any,
	hasShield: boolean,
	shieldCoversAll: boolean
): boolean
	local needed = DirectionalMeleeRules.mirror(attackDirection)
	if needed == nil then
		return false
	end
	if hasShield and shieldCoversAll then
		return true
	end
	return needed == guardDirection
end

function DirectionalMeleeRules.guardThrough(attackDirection: any, guardDirection: any, source: any): number
	if DirectionalMeleeRules.blocks(attackDirection, guardDirection, false, false) then
		return 0
	end
	if
		guardDirection == DirectionalMeleeRules.FRONT
		and type(source) == "string"
		and MELEE_SOURCES[source]
	then
		return DirectionalMeleeRules.FRONT_THROUGH
	end
	return 1
end

function DirectionalMeleeRules.nextSwingTime(now: number, weaponCooldown: number): number?
	if not isFinite(now) or not isFinite(weaponCooldown) then
		return nil
	end
	return now + math.max(weaponCooldown, DirectionalMeleeRules.WINDUP + DirectionalMeleeRules.SWING_RECOVERY)
end

function DirectionalMeleeRules.inFrontCone(lookX: number, lookZ: number, toX: number, toZ: number): boolean
	return BlockRules.inArc(lookX, lookZ, toX, toZ, FRONT_CFG)
end

-- Guard state ---------------------------------------------------------------------------------------------------

function DirectionalMeleeRules.newState(direction: string?): State
	local initial = direction or DirectionalMeleeRules.FRONT
	assert(DirectionalMeleeRules.isGuard(initial), "invalid direction")
	return {
		direction = initial,
		raised = false,
		protectsAt = math.huge,
		lastChangeAt = -math.huge,
		pending = nil,
		pendingDue = math.huge,
	}
end

local function apply(state: State, direction: string, at: number)
	state.direction = direction
	state.lastChangeAt = at
	state.pending = nil
	state.pendingDue = math.huge
	if state.raised then
		state.protectsAt = at + DirectionalMeleeRules.GUARD_RAISE
	end
end

function DirectionalMeleeRules.settle(state: State, now: number)
	local pending = state.pending
	if pending ~= nil and isFinite(now) and now >= state.pendingDue then
		apply(state, pending, state.pendingDue) -- effective AT the due time, however late it is queried
	end
end

function DirectionalMeleeRules.wish(state: State, now: number, direction: any)
	if not isFinite(now) or not DirectionalMeleeRules.isGuard(direction) then
		return
	end
	DirectionalMeleeRules.settle(state, now)
	if direction == state.direction then
		state.pending = nil
		state.pendingDue = math.huge
		return
	end
	local due = state.lastChangeAt + DirectionalMeleeRules.MIN_GUARD_CHANGE_INTERVAL
	if now >= due then
		apply(state, direction, now)
	else
		state.pending = direction
		state.pendingDue = due
	end
end

function DirectionalMeleeRules.raise(state: State, now: number, direction: any)
	if not isFinite(now) or not DirectionalMeleeRules.isGuard(direction) then
		return
	end
	-- Settle an overdue latch first, while still lowered: it must not backdate protectsAt past the raise delay.
	DirectionalMeleeRules.settle(state, now)
	if not state.raised then
		state.raised = true
		state.protectsAt = now + DirectionalMeleeRules.GUARD_RAISE
	end
	DirectionalMeleeRules.wish(state, now, direction)
end

function DirectionalMeleeRules.lower(state: State)
	state.raised = false
	state.protectsAt = math.huge
end

function DirectionalMeleeRules.protectingDirection(state: State, now: number): string?
	if not isFinite(now) then
		return nil
	end
	DirectionalMeleeRules.settle(state, now)
	if state.raised and now >= state.protectsAt then
		return state.direction
	end
	return nil
end

-- Attribute string -------------------------------------------------------------------------------------------------

function DirectionalMeleeRules.pack(sequence: any, direction: any, startTime: any, windup: any): string?
	if
		not isFinite(sequence)
		or sequence < 0
		or sequence > DirectionalMeleeRules.MAX_SEQUENCE
		or sequence ~= math.floor(sequence)
	then
		return nil
	end
	if
		not DirectionalMeleeRules.isDirection(direction)
		or not isFinite(startTime)
		or not isFinite(windup)
	then
		return nil
	end
	if windup < 0 or windup > DirectionalMeleeRules.MAX_WINDUP then
		return nil
	end
	-- %.3f keeps millisecond precision at epoch-sized times (a double has about 1e-7 s there); %d is exact.
	local text = string.format("%d|%s|%.3f|%.3f", sequence, direction, startTime, windup)
	if #text > DirectionalMeleeRules.MAX_PACKED_LENGTH then
		return nil
	end
	return text
end

function DirectionalMeleeRules.unpack(text: any): Packed?
	if type(text) ~= "string" or #text > DirectionalMeleeRules.MAX_PACKED_LENGTH then
		return nil
	end
	local seqText, direction, startText, windupText =
		string.match(text, "^(%d+)|(%a+)|(%-?%d+%.?%d*)|(%d+%.?%d*)$")
	if seqText == nil or not DirectionalMeleeRules.isDirection(direction) then
		return nil
	end
	local sequence, startTime, windup = tonumber(seqText), tonumber(startText), tonumber(windupText)
	if not isFinite(sequence) or not isFinite(startTime) or not isFinite(windup) then
		return nil
	end
	if
		(sequence :: number) > DirectionalMeleeRules.MAX_SEQUENCE
		or (windup :: number) > DirectionalMeleeRules.MAX_WINDUP
	then
		return nil
	end
	return {
		sequence = sequence :: number,
		direction = direction,
		startTime = startTime :: number,
		windup = windup :: number,
	}
end

return DirectionalMeleeRules
