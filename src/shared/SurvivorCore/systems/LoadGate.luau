--!strict
--[[
	LoadGate — one optional predicate that says whether a player's profile is loaded, for vendor code that
	spends inventory outside the Port mutators (Combat bow release spends ammo). Require-free (no Instances,
	no `game`, no `script`), so Combat.luau requires it and the Lune tests load it directly.

	set(fn | nil)   fn(player) -> true installs the predicate; nil removes it. Anything else raises.
	                The predicate MUST NOT yield.
	allows(player) -> boolean
	                Fails closed: true only when a predicate is set, it runs without error under pcall and
	                returns exactly `true`. No predicate, an error or any other result refuses.
]]

local LoadGate = {}

local current: ((any) -> any)? = nil

function LoadGate.set(fn: any)
	if fn == nil then
		current = nil
		return
	end
	if type(fn) ~= "function" then
		error("LoadGate.set expects a function or nil", 2)
	end
	current = fn
end

function LoadGate.allows(player: any): boolean
	local check = current
	if check == nil then
		return false
	end
	local ok, result = pcall(check, player)
	return ok and result == true
end

return LoadGate
