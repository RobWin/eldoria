--!strict
--[[
	Client copy of the weapon condition message: the newest revision replaces everything. Pure, read-only for its users.
	The input is a message that WeaponConditionProtocol.validate returned.
]]

local WeaponConditionState = {}

function WeaponConditionState.new()
	local rev = 0
	local items: { [string]: { any } } = {}
	local stacks: { [string]: any }? = nil
	local listeners: { { fn: () -> () } } = {}
	local state = {}

	-- False for a stale, duplicate or out-of-order revision (nothing changes).
	function state.apply(message: any): boolean
		if message.rev <= rev then
			return false
		end
		rev = message.rev
		items = message.items
		stacks = message.stacks
		for _, listener in ipairs(table.clone(listeners)) do
			if table.find(listeners, listener) then
				listener.fn()
			end
		end
		return true
	end

	-- Calls fn after every accepted revision, never for a stale one. Returns the disconnect function.
	-- fn must not throw; WeaponConditionClient isolates its own listeners.
	function state.onChanged(fn: () -> ()): () -> ()
		local listener = { fn = fn }
		table.insert(listeners, listener)
		return function()
			local at = table.find(listeners, listener)
			if at then
				table.remove(listeners, at)
			end
		end
	end

	-- Copies of the best-first entries of itemId; empty when none are known. Entry i is NOT inventory stack i.
	function state.get(itemId: string): { any }
		local out = {}
		for _, entry in ipairs(items[itemId] or {}) do
			table.insert(out, table.clone(entry))
		end
		return out
	end

	-- A copy of the entry of one inventory stack (nil when it has none), and whether the server tells it per stack at
	-- all: false means that only get(itemId) can be used.
	function state.getStack(stackId: string): (any, boolean)
		if stacks == nil then
			return nil, false
		end
		local entry = stacks[stackId]
		return if entry then table.clone(entry) else nil, true
	end

	return state
end

return WeaponConditionState
