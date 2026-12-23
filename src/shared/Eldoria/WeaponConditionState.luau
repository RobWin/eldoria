--!strict
--[[
	Client copy of the weapon condition message: the newest revision replaces everything. Pure, read-only for its users.
	The input is a message that WeaponConditionProtocol.validate returned.
]]

local WeaponConditionState = {}

function WeaponConditionState.new()
	local rev = 0
	local items: { [string]: { any } } = {}
	local state = {}

	-- False for a stale, duplicate or out-of-order revision (nothing changes).
	function state.apply(message: any): boolean
		if message.rev <= rev then
			return false
		end
		rev = message.rev
		items = message.items
		return true
	end

	-- Copies of the best-first entries of itemId; empty when none are known. Entry i is NOT inventory stack i.
	function state.get(itemId: string): { any }
		local out = {}
		for _, entry in ipairs(items[itemId] or {}) do
			table.insert(out, table.clone(entry))
		end
		return out
	end

	return state
end

return WeaponConditionState
