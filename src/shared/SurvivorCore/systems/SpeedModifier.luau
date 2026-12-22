--!strict
--[[
	SpeedModifier — one optional provider that scales a player's walk speed and may refuse sprinting
	(Movement 2a: sneak stance, hit-slow, low-HP limp). Require-free (no Instances, no `game`, no
	`script`), so the vendor movement tick requires it and the Lune tests load it directly.

	set(fn | nil)   fn(player, humanoid, now) -> (mult, sprintAllowed) installs the provider; nil
	                removes it. Anything else raises. The provider MUST NOT yield.
	get(player, humanoid, now) -> (mult, sprintAllowed)
	                Fails OPEN to (1, true): no provider, an error, a non-finite or non-number mult or
	                a non-boolean sprintAllowed. A valid mult is clamped to [0.1, 1].
]]

local SpeedModifier = {}

local MIN_MULT = 0.1

local current: ((any, any, any) -> (any, any))? = nil

function SpeedModifier.set(fn: any)
	if fn == nil then
		current = nil
		return
	end
	if type(fn) ~= "function" then
		error("SpeedModifier.set expects a function or nil", 2)
	end
	current = fn
end

function SpeedModifier.get(player: any, humanoid: any, now: any): (number, boolean)
	local provider = current
	if provider == nil then
		return 1, true
	end
	local ok, mult, sprintAllowed = pcall(provider, player, humanoid, now)
	if
		not ok
		or type(mult) ~= "number"
		or mult ~= mult
		or mult == math.huge
		or mult == -math.huge
		or type(sprintAllowed) ~= "boolean"
	then
		return 1, true
	end
	return math.clamp(mult, MIN_MULT, 1), sprintAllowed
end

return SpeedModifier
