--!strict
-- The one question the loot chests ask about camps: is the loot of this site still guarded? EldoriaServer owns
-- the CampDirector and registers its cleared function here. Until then guarded loot is locked (fail closed).
-- A one-time guard (hold, the starter mission) is answered by its own function and never reaches the director.

local CampGuards = {}

local cleared: ((guard: string) -> boolean)? = nil
local held: { [string]: () -> boolean } = {}

function CampGuards.register(clearedFn: (guard: string) -> boolean)
	cleared = clearedFn
end

-- A guard id of its own: `isCleared` answers for it until the returned release is called. An id that is already
-- held is refused (nil), so two sites can never share one lock. A throwing answer counts as not cleared.
function CampGuards.hold(guard: string, isCleared: () -> boolean): (() -> ())?
	if type(guard) ~= "string" or guard == "" or held[guard] ~= nil then
		return nil
	end
	held[guard] = isCleared
	return function()
		if held[guard] == isCleared then
			held[guard] = nil
		end
	end
end

-- guard: the guard id of a container (RealmLayout). Nil or empty means the loot was never guarded.
function CampGuards.locked(guard: string?): boolean
	if guard == nil or guard == "" then
		return false
	end
	local own = held[guard]
	if own ~= nil then
		local ok, answer = pcall(own)
		return not (ok and answer == true)
	end
	return cleared == nil or not cleared(guard)
end

return CampGuards
