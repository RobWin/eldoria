--!strict
--[[
	ComboRules - pure rules of the three-hit sword combo, the special attack of the Studio-only directional melee PROTOTYPE
	(docs/DIRECTIONAL-MELEE.md, Combo). No Instances, no services, no clock: every time is injected, in seconds. The
	server decides with it (vendor Combat), the clients only show and move their own character. ALL NUMBERS ARE
	PLACEHOLDERS until playtests.

	The character attribute EldoriaCombo of the attacker holds `sequence|step|stamp`: step 1 to 3 = this blow is on its way
	since the server time `stamp`, step 0 = the combo has ended.
]]

local ComboRules = {}

ComboRules.ATTRIBUTE = "EldoriaCombo"
ComboRules.HITS = { 0.35, 0.85, 1.6 } -- when each blow lands, from the start of the combo
ComboRules.DIRECTIONS = { "right", "left", "middle" } -- attack directions of DirectionalMeleeRules
-- Shares of the damage of one normal swing. Together 1.5, as one heavy blow (EnemyMoves.heavy).
ComboRules.DAMAGE = { 0.4, 0.4, 0.7 }
ComboRules.COOLDOWN = 10 -- from the start of a combo to the next one, however it ended
ComboRules.ENERGY = 0 -- once, at the start; fighting costs no Energy in the prototype
ComboRules.ATTEMPT_INTERVAL = 0.2 -- between two requests the server looks at
ComboRules.REACH_GRACE = 2 -- studs the target that was hit first may be farther away at the later blows
ComboRules.HOLD_MARGIN = 0.15 -- a hit enemy is held until this long after the next blow
ComboRules.LAST_HOLD = 0.6 -- and this long after the last one; longer than its push (KnockbackRules.SHOVE_SECONDS)
ComboRules.LUNGE_STUDS = { 1.5, 2, 2.5 } -- how far the attacker's own client moves him at the beginning of each step
ComboRules.LUNGE_SECONDS = 0.2
ComboRules.STALE_SECONDS = 0.5 -- a step seen later than this is not followed by a lunge
ComboRules.MAX_SEQUENCE = 2 ^ 53
ComboRules.MAX_PACKED_LENGTH = 48

export type Packed = { sequence: number, step: number, stamp: number }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function ComboRules.count(): number
	return #ComboRules.HITS
end

-- Seconds from `elapsed` (since the start of the combo) to the blow `step`; never negative.
function ComboRules.waitFor(step: number, elapsed: number): number
	return math.max(0, ComboRules.HITS[step] - elapsed)
end

-- Seconds from the beginning of a step (the stamp of its attribute) to its blow.
function ComboRules.windupOf(step: number): number
	return ComboRules.HITS[step] - (ComboRules.HITS[step - 1] or 0)
end

-- The damage of one blow, `swing` being the damage of a normal swing with this weapon.
function ComboRules.damageOf(step: number, swing: number): number
	return math.max(1, math.floor(swing * ComboRules.DAMAGE[step] + 0.5))
end

function ComboRules.isLast(step: any): boolean
	return step == #ComboRules.HITS
end

-- The strength of a blow for IncomingDamage: only the last one staggers a player.
function ComboRules.tierOf(step: number): string?
	return if ComboRules.isLast(step) then "heavy" else nil
end

-- How long an enemy hit by this blow is held: until just after the next one.
function ComboRules.holdSeconds(step: number): number
	local following = ComboRules.HITS[step + 1]
	return if following
		then following - ComboRules.HITS[step] + ComboRules.HOLD_MARGIN
		else ComboRules.LAST_HOLD
end

function ComboRules.pack(sequence: any, step: any, stamp: any): string?
	if not (isFinite(sequence) and isFinite(step) and isFinite(stamp)) then
		return nil
	end
	if
		sequence < 0
		or sequence > ComboRules.MAX_SEQUENCE
		or sequence ~= math.floor(sequence)
		or step < 0
		or step > #ComboRules.HITS
		or step ~= math.floor(step)
	then
		return nil
	end
	local text = string.format("%d|%d|%.3f", sequence, step, stamp)
	return if #text <= ComboRules.MAX_PACKED_LENGTH then text else nil
end

function ComboRules.unpack(text: any): Packed?
	if type(text) ~= "string" or #text > ComboRules.MAX_PACKED_LENGTH then
		return nil
	end
	local sequenceText, stepText, stampText = string.match(text, "^(%d+)|(%d)|(%-?%d+%.?%d*)$")
	local sequence, step, stamp = tonumber(sequenceText), tonumber(stepText), tonumber(stampText)
	if not (sequence and step and stamp) then
		return nil
	end
	if not isFinite(stamp) or sequence > ComboRules.MAX_SEQUENCE or step > #ComboRules.HITS then
		return nil
	end
	return { sequence = sequence, step = step, stamp = stamp }
end

-- Whether the attribute shows a running combo.
function ComboRules.isActive(text: any): boolean
	local packed = ComboRules.unpack(text)
	return packed ~= nil and packed.step > 0
end

-- The speed (studs per second) of the lunge that begins with this step, nil = none: ended, or seen too late.
function ComboRules.lungeSpeed(packed: Packed?, now: number): number?
	if packed == nil or packed.step < 1 or now - packed.stamp > ComboRules.STALE_SECONDS then
		return nil
	end
	return ComboRules.LUNGE_STUDS[packed.step] / ComboRules.LUNGE_SECONDS
end

return ComboRules
