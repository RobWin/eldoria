--!strict
--[[
	DirectionalMeleeRules — pure rules of the Studio-only directional melee PROTOTYPE (3 directions, one-handed
	sword, optional shield). No Instances, no services, no clock of its own: every time is injected (`now`, seconds).
	Only require: BlockRules (inArc is reused, not copied). BlockRules.DEFAULTS is not changed.

	DIRECTIONS "left" | "right" | "middle"   the attacks. Nobody chooses one: the server counts (nextAttack).
	  An ATTACK direction is the side the weapon comes from AS THE ATTACKER SEES IT ("right" = the swing starts at
	  the attacker's right). The defender looks at the attacker, so on his SCREEN the sides are mirrored (mirror).
	FRONT "front"   what every guard is: blocking has no direction. The guard POSE may show a side (EldoriaGuardDir,
	  EldoriaBlockDir: "front" or a mirrored attack direction); that is display only and no rule reads it.

	CONSTANTS
	  WINDUP 0.6, GUARD_RAISE 0.05, SWING_RECOVERY 0.35 (swing interval is at least WINDUP + SWING_RECOVERY),
	  CYCLE_PAUSE 1.2, FRONT_ARC_DEGREES 120, FRONT_THROUGH 0.5 (share of a melee hit that passes the sword guard)

	isDirection(value) -> boolean            an attack direction
	clipFor(direction, weaponType) -> pose key?   the pose data keeps its keys "overhead" and "thrust": "middle" is the
	                                         "thrust" of a spear and the "overhead" of everything else. A pose key is
	                                         its own clip (tools and tests); "front" and junk = nil
	guardClipFor(guard, weaponType) -> pose key?   the same for a shown guard; "front" shows the pose of "middle"
	mirror(direction) -> direction?          the side of the defender an attack direction arrives at
	isOneHandedSword(item) -> boolean        the ItemData row swings and guards in this mode (server and client ask this)

	ATTACK CYCLE  CYCLE = right, left, middle, and again.
	  nextAttack(last, readyAt, now) -> direction   the successor of `last`, the direction of the last accepted swing;
	                                         readyAt = nextSwingTime of that swing. "right" when now is more than
	                                         CYCLE_PAUSE later than readyAt, without a last swing and for junk. The
	                                         server decides with it and the client predicts with it (one clock each).

	GUARD STATE (pure, mutated in place)
	  newState() -> state                      lowered
	  raise(state, now)                        protects GUARD_RAISE later; no restart if already raised; invalid now: nothing
	  lower(state)
	  protects(state, now) -> boolean          raised for >= GUARD_RAISE
	  guardThrough(source) -> number           share of a hit from the front that passes a raised sword guard:
	                                           FRONT_THROUGH for the sources "melee" and "mob", 1 = not blocked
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
DirectionalMeleeRules.CYCLE = { "right", "left", "middle" } -- order of the attacks
DirectionalMeleeRules.FRONT = "front" -- a guard, never an attack
DirectionalMeleeRules.FRONT_THROUGH = 0.5
DirectionalMeleeRules.POSES = { "left", "right", "overhead", "thrust" } -- keys of the pose data, see clipFor
DirectionalMeleeRules.WINDUP = 0.6
DirectionalMeleeRules.GUARD_RAISE = 0.05
DirectionalMeleeRules.SWING_RECOVERY = 0.35
DirectionalMeleeRules.CYCLE_PAUSE = 1.2 -- seconds after the earliest next swing until the cycle starts again
DirectionalMeleeRules.FRONT_ARC_DEGREES = 120
DirectionalMeleeRules.MAX_PACKED_LENGTH = 64
DirectionalMeleeRules.MAX_SEQUENCE = 2 ^ 53 -- largest exactly representable integer; shared by pack and unpack
DirectionalMeleeRules.MAX_WINDUP = 60 -- seconds; shared by pack and unpack

local MIRROR: { [string]: string } = { left = "right", right = "left", middle = "middle" }
local IS_POSE = { left = true, right = true, overhead = true, thrust = true }
local MELEE_SOURCES = { melee = true, mob = true } -- of IncomingDamage; bow and throw always pass a sword
local FRONT_CFG = { arcDegrees = DirectionalMeleeRules.FRONT_ARC_DEGREES }

export type State = { raised: boolean, protectsAt: number }
export type Packed = { sequence: number, direction: string, startTime: number, windup: number }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DirectionalMeleeRules.isDirection(value: any): boolean
	return type(value) == "string" and MIRROR[value] ~= nil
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

-- The side of the defender (screen side) an attack direction arrives at; nil for an invalid direction.
function DirectionalMeleeRules.mirror(direction: any): string?
	if type(direction) ~= "string" then
		return nil
	end
	return MIRROR[direction]
end

function DirectionalMeleeRules.guardThrough(source: any): number
	return if type(source) == "string" and MELEE_SOURCES[source]
		then DirectionalMeleeRules.FRONT_THROUGH
		else 1
end

function DirectionalMeleeRules.nextSwingTime(now: number, weaponCooldown: number): number?
	if not isFinite(now) or not isFinite(weaponCooldown) then
		return nil
	end
	return now + math.max(weaponCooldown, DirectionalMeleeRules.WINDUP + DirectionalMeleeRules.SWING_RECOVERY)
end

function DirectionalMeleeRules.nextAttack(last: any, readyAt: any, now: any): string
	local cycle = DirectionalMeleeRules.CYCLE
	local index = table.find(cycle, last)
	if
		index == nil
		or not isFinite(readyAt)
		or not isFinite(now)
		or now - readyAt > DirectionalMeleeRules.CYCLE_PAUSE
	then
		return cycle[1]
	end
	return cycle[index % #cycle + 1]
end

function DirectionalMeleeRules.inFrontCone(lookX: number, lookZ: number, toX: number, toZ: number): boolean
	return BlockRules.inArc(lookX, lookZ, toX, toZ, FRONT_CFG)
end

-- Guard state ---------------------------------------------------------------------------------------------------

function DirectionalMeleeRules.newState(): State
	return { raised = false, protectsAt = math.huge }
end

function DirectionalMeleeRules.raise(state: State, now: number)
	if isFinite(now) and not state.raised then
		state.raised = true
		state.protectsAt = now + DirectionalMeleeRules.GUARD_RAISE
	end
end

function DirectionalMeleeRules.lower(state: State)
	state.raised = false
	state.protectsAt = math.huge
end

function DirectionalMeleeRules.protects(state: State?, now: number): boolean
	return state ~= nil and state.raised and isFinite(now) and now >= state.protectsAt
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
