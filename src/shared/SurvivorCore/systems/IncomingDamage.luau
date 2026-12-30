--!strict
--[[
	IncomingDamage — one optional hook that adjusts damage a PLAYER receives (mob hits, PvP).
	Content-free and require-free (no Instances, no `game`, no `script`), so Mobs.luau and Combat.luau
	require it and the Lune tests load it directly. Damage dealt TO mobs never goes through here.

	set(fn | nil)   fn(player, raw, source, attackerPosition, direction, attacker, tier) -> number, outcome? installs the hook; nil
	                resets to identity. attackerPosition: where the attacker stands (Vector3), nil when the caller has
	                none. direction: attack direction of a directional melee swing (prototype), nil for everything else.
	                source: "melee", "bow", "throw" (Combat), "mob" (a blow of an enemy), or for a shot of an enemy "bow"
	                (arrow) and "magic" (spell bolt); then attackerPosition is where the shot was released.
	                attacker: the model of the mob that hit (Mobs), nil for everything else.
	                tier: "heavy" for a strong blow of a mob (`tier` of its move) and for the last blow of a player's
	                combo (prototype), nil for everything else.
	                Anything else raises. The hook MUST NOT yield.
	apply(player, raw, source, attackerPosition?, direction?, attacker?, tier?) -> number, outcome
	                raw unchanged when raw is not a finite number > 0, the player is nil or no hook is
	                set. Otherwise the hook runs under pcall; an error, a non-number or a non-finite
	                result returns raw; a valid result is clamped to [0, raw].
	                outcome (feedback only, never changes the number): "hit", "blocked", "guardBreak" (blocked, and the
	                guard broke; both with damage > 0 when the guard stopped only a part) or "dodged".
	                Whenever raw is returned unasked, and for an unknown answer, it is "hit".
]]

local IncomingDamage = {}

local OUTCOMES = { hit = true, blocked = true, guardBreak = true, dodged = true }

local current: ((any, number, any, any, any, any, any) -> (number, string?))? = nil

function IncomingDamage.set(fn: any)
	if fn == nil then
		current = nil
		return
	end
	if type(fn) ~= "function" then
		error("IncomingDamage.set expects a function or nil", 2)
	end
	current = fn
end

function IncomingDamage.apply(
	player: any,
	raw: any,
	source: any,
	attackerPosition: any?,
	direction: any?,
	attacker: any?,
	tier: any?
): (any, string)
	if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw <= 0 then
		return raw, "hit"
	end
	local hook = current
	if player == nil or hook == nil then
		return raw, "hit"
	end
	local ok, result, answer = pcall(hook, player, raw, source, attackerPosition, direction, attacker, tier)
	if not ok or type(result) ~= "number" or result ~= result or result == math.huge or result == -math.huge then
		return raw, "hit"
	end
	local outcome = if type(answer) == "string" and OUTCOMES[answer] then answer else "hit"
	return math.clamp(result, 0, raw), outcome
end

return IncomingDamage
