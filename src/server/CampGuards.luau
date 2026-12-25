--!strict
-- The one question the loot chests ask about camps: is the loot of this site still guarded? EldoriaServer owns
-- the CampDirector and registers its cleared function here. Until then guarded loot is locked (fail closed).

local CampGuards = {}

local cleared: ((guard: string) -> boolean)? = nil

function CampGuards.register(clearedFn: (guard: string) -> boolean)
	cleared = clearedFn
end

-- guard: the guard id of a container (RealmLayout). Nil or empty means the loot was never guarded.
function CampGuards.locked(guard: string?): boolean
	if guard == nil or guard == "" then
		return false
	end
	return cleared == nil or not cleared(guard)
end

return CampGuards
