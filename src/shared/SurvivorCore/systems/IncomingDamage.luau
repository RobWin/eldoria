--!strict
--[[
	IncomingDamage — one optional hook that adjusts damage a PLAYER receives (mob hits, PvP).
	Content-free and require-free (no Instances, no `game`, no `script`), so Mobs.luau and Combat.luau
	require it and the Lune tests load it directly. Damage dealt TO mobs never goes through here.

	set(fn | nil)   fn(player, raw, source, attackerPosition, direction) -> number installs the hook; nil resets
	                to identity. attackerPosition: where the attacker stands (Vector3), nil when the caller has none.
	                direction: attack direction of a directional melee swing (prototype), nil for everything else.
	                Anything else raises. The hook MUST NOT yield.
	apply(player, raw, source, attackerPosition?, direction?) -> number
	                raw unchanged when raw is not a finite number > 0, the player is nil or no hook is
	                set. Otherwise the hook runs under pcall; an error, a non-number or a non-finite
	                result returns raw; a valid result is clamped to [0, raw].
]]

local IncomingDamage = {}

local current: ((any, number, any, any, any) -> number)? = nil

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

function IncomingDamage.apply(player: any, raw: any, source: any, attackerPosition: any?, direction: any?): any
	if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw <= 0 then
		return raw
	end
	local hook = current
	if player == nil or hook == nil then
		return raw
	end
	local ok, result = pcall(hook, player, raw, source, attackerPosition, direction)
	if not ok or type(result) ~= "number" or result ~= result or result == math.huge or result == -math.huge then
		return raw
	end
	if result < 0 then
		return 0
	end
	if result > raw then
		return raw
	end
	return result
end

return IncomingDamage
