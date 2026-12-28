--!strict
--[[
	HitReaction — pure rules of the hit reactions, part of the Studio-only directional melee PROTOTYPE
	(docs/DIRECTIONAL-MELEE.md, Hit reactions). The server writes, clients only show.

	The attribute EldoriaReaction on the model that was hit holds `sequence|kind|dirX|dirZ|stamp|seconds`:
	  kind        "flinch", "heavy", "knockback" or "guardbreak"
	  dirX, dirZ  horizontal unit vector in world space, from the attacker to the victim; 0, 0 when unknown
	  stamp       server time of the hit
	  seconds     how long the reaction lasts

	Only a player is staggered by this module. An enemy is held by EnemyBrain.push, and its "knockback" only shows that.
	No clock in here: every function gets the time. ALL SECONDS ARE PLACEHOLDERS until playtests.
]]

local HitReaction = {}

HitReaction.ATTRIBUTE = "EldoriaReaction"
HitReaction.IMMUNE_SECONDS = 2 -- from the start of a stagger or guard break of a player to the next stagger
HitReaction.MOB_KNOCKBACK_SECONDS = 0.3 -- KnockbackRules.SHOVE_SECONDS, which the client cannot read (tested)
HitReaction.MAX_SEQUENCE = 2 ^ 30
HitReaction.MAX_SECONDS = 10
HitReaction.MAX_PACKED_LENGTH = 96
-- A guard break lasts as long as BlockRules.breakSeconds says; the value here is only for a missing one.
HitReaction.SECONDS = { flinch = 0.25, heavy = 0.5, knockback = 0.6, guardbreak = 1 } :: { [string]: number }

export type State = { immuneUntil: number }
export type Packed = {
	sequence: number,
	kind: string,
	dirX: number,
	dirZ: number,
	stamp: number,
	seconds: number,
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function HitReaction.isKind(value: any): boolean
	return type(value) == "string" and HitReaction.SECONDS[value] ~= nil
end

-- Unit vector from the attacker to the victim; 0, 0 when they stand in the same place or something is not a number.
function HitReaction.direction(fromX: any, fromZ: any, toX: any, toZ: any): (number, number)
	if not (isFinite(fromX) and isFinite(fromZ) and isFinite(toX) and isFinite(toZ)) then
		return 0, 0
	end
	local x, z = toX - fromX, toZ - fromZ
	local length = math.sqrt(x * x + z * z)
	if not isFinite(length) or length < 1e-3 then
		return 0, 0
	end
	return x / length, z / length
end

function HitReaction.pack(sequence: any, kind: any, dirX: any, dirZ: any, stamp: any, seconds: any): string?
	if
		not isFinite(sequence)
		or sequence < 0
		or sequence > HitReaction.MAX_SEQUENCE
		or sequence ~= math.floor(sequence)
		or not HitReaction.isKind(kind)
	then
		return nil
	end
	if not (isFinite(dirX) and isFinite(dirZ) and isFinite(stamp) and isFinite(seconds)) then
		return nil
	end
	if math.abs(dirX) > 1 or math.abs(dirZ) > 1 or seconds < 0 or seconds > HitReaction.MAX_SECONDS then
		return nil
	end
	local text = string.format("%d|%s|%.3f|%.3f|%.3f|%.3f", sequence, kind, dirX, dirZ, stamp, seconds)
	return if #text <= HitReaction.MAX_PACKED_LENGTH then text else nil
end

function HitReaction.unpack(text: any): Packed?
	if type(text) ~= "string" or #text > HitReaction.MAX_PACKED_LENGTH then
		return nil
	end
	local number = "(%-?%d+%.?%d*)"
	local sequenceText, kind, xText, zText, stampText, secondsText =
		string.match(text, "^(%d+)|(%a+)|" .. number .. "|" .. number .. "|" .. number .. "|(%d+%.?%d*)$")
	if sequenceText == nil or not HitReaction.isKind(kind) then
		return nil
	end
	local sequence, dirX, dirZ = tonumber(sequenceText), tonumber(xText), tonumber(zText)
	local stamp, seconds = tonumber(stampText), tonumber(secondsText)
	if
		not (
			isFinite(sequence)
			and isFinite(dirX)
			and isFinite(dirZ)
			and isFinite(stamp)
			and isFinite(seconds)
		)
	then
		return nil
	end
	if
		(sequence :: number) > HitReaction.MAX_SEQUENCE
		or math.abs(dirX :: number) > 1
		or math.abs(dirZ :: number) > 1
		or (seconds :: number) > HitReaction.MAX_SECONDS
	then
		return nil
	end
	return {
		sequence = sequence :: number,
		kind = kind,
		dirX = dirX :: number,
		dirZ = dirZ :: number,
		stamp = stamp :: number,
		seconds = seconds :: number,
	}
end

-- The next value of the attribute, `current` being the one it has now. nil = leave it: a flinch never replaces a stronger
-- reaction that still runs, and nothing invalid is published.
function HitReaction.following(
	current: any,
	kind: any,
	dirX: any,
	dirZ: any,
	stamp: any,
	seconds: any
): string?
	local last = HitReaction.unpack(current)
	if
		last ~= nil
		and kind == "flinch"
		and last.kind ~= "flinch"
		and isFinite(stamp)
		and stamp < last.stamp + last.seconds
	then
		return nil
	end
	local sequence = if last then last.sequence % HitReaction.MAX_SEQUENCE + 1 else 1
	return HitReaction.pack(sequence, kind, dirX, dirZ, stamp, seconds)
end

function HitReaction.newState(): State
	return { immuneUntil = -math.huge }
end

-- What a hit does to a player: a kind, or nil for nothing. `outcome` as in IncomingDamage, `dealt` = the damage that comes
-- through, `tier` = "heavy" or "knockback" for a strong blow, else nil. While immune a strong blow is only a flinch.
-- A guard break always happens (Movement locks the attacks itself) and starts the immunity too.
function HitReaction.decide(state: State, now: number, outcome: any, dealt: any, tier: any): string?
	if outcome == "guardBreak" then
		state.immuneUntil = now + HitReaction.IMMUNE_SECONDS
		return "guardbreak"
	end
	if outcome ~= "hit" or not isFinite(dealt) or dealt <= 0 then
		return nil
	end
	if (tier == "heavy" or tier == "knockback") and now >= state.immuneUntil then
		state.immuneUntil = now + HitReaction.IMMUNE_SECONDS
		return tier
	end
	return "flinch"
end

-- What a damaging hit does to an enemy. `shoved` = the brain accepted the push.
function HitReaction.ofMob(shoved: any): (string, number)
	if shoved == true then
		return "knockback", HitReaction.MOB_KNOCKBACK_SECONDS
	end
	return "flinch", HitReaction.SECONDS.flinch
end

return HitReaction
