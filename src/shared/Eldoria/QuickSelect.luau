--!strict
-- Pure-Luau quick-select (hotbar) model. No Roblox services, no instances.
-- INTERIM slice toward issue #33 (which specifies six slots); implemented without SurvivorCore code.
-- Slots reference Eldoria ITEM ids (the server inventory is itemId -> count and the single authority).
-- The reducer runs on the server; the client only sends intents. A rejected action returns the
-- original state table unchanged.

export type State = {
	size: number,
	slots: { [number]: string }, -- sparse: slot index -> item id
	selected: number?,
	revision: number,
}

export type Action =
	{ kind: "Assign", slot: number, itemId: string }
	| { kind: "Clear", slot: number }
	| { kind: "Select", slot: number }
	| { kind: "Cycle", direction: number }
	| { kind: "Swap", a: number, b: number }
	| { kind: "Equip", itemId: string }

-- Authoritative ownership check supplied by the caller (server inventory).
export type Context = { owns: (itemId: string) -> boolean }

local QuickSelect = {}

QuickSelect.DEFAULT_SIZE = 6
local MAX_ITEM_ID = 64

function QuickSelect.new(size: number?): State
	local count = size or QuickSelect.DEFAULT_SIZE
	assert(count >= 1 and count == math.floor(count), "size must be a positive integer")
	return { size = count, slots = {}, selected = nil, revision = 0 }
end

local function validSlot(state: State, slot: any): boolean
	return type(slot) == "number" and slot == math.floor(slot) and slot >= 1 and slot <= state.size
end

local function copy(state: State): State
	return {
		size = state.size,
		slots = table.clone(state.slots),
		selected = state.selected,
		revision = state.revision + 1,
	}
end

-- Drop pins whose item is no longer owned (item dropped, traded, consumed).
function QuickSelect.prune(state: State, ctx: Context): State
	local result: State? = nil
	for slot, id in state.slots do
		if not ctx.owns(id) then
			local target = result or copy(state)
			target.slots[slot] = nil
			result = target
		end
	end
	if result == nil then
		return state
	end
	if result.selected ~= nil and result.slots[result.selected] == nil then
		result.selected = nil
	end
	return result
end

-- Put every owned, not yet pinned item of `itemIds` into the lowest free slot (in list order).
function QuickSelect.autoAssign(state: State, itemIds: { string }, ctx: Context): State
	local pinned: { [string]: boolean } = {}
	for _, id in state.slots do
		pinned[id] = true
	end
	local result: State? = nil
	for _, id in itemIds do
		if not pinned[id] and ctx.owns(id) then
			local target = result or state
			for slot = 1, target.size do
				if target.slots[slot] == nil then
					local nextState = result or copy(state)
					nextState.slots[slot] = id
					result = nextState
					pinned[id] = true
					break
				end
			end
		end
	end
	return result or state
end

-- True when some of `itemIds` are owned but have no slot (hotbar too small).
function QuickSelect.hasOverflow(state: State, itemIds: { string }, ctx: Context): boolean
	local pinned: { [string]: boolean } = {}
	for _, id in state.slots do
		pinned[id] = true
	end
	for _, id in itemIds do
		if not pinned[id] and ctx.owns(id) then
			return true
		end
	end
	return false
end

-- Holster without any other change (e.g. after respawn the Backpack is empty).
function QuickSelect.clearSelection(state: State): State
	if state.selected == nil then
		return state
	end
	local nextState = copy(state)
	nextState.selected = nil
	return nextState
end

function QuickSelect.reduce(state: State, action: Action, ctx: Context): (State, boolean, string?)
	local kind = action.kind
	if kind == "Assign" then
		local a = action :: any
		if not validSlot(state, a.slot) then
			return state, false, "bad-slot"
		end
		if type(a.itemId) ~= "string" or a.itemId == "" or not ctx.owns(a.itemId) then
			return state, false, "not-owned"
		end
		local nextState = copy(state)
		-- One item occupies at most one slot: move it.
		for slot, id in nextState.slots do
			if id == a.itemId then
				nextState.slots[slot] = nil
				if nextState.selected == slot then
					nextState.selected = nil
				end
			end
		end
		-- Replacing the occupant of the selected slot holsters it.
		if nextState.selected == a.slot then
			nextState.selected = nil
		end
		nextState.slots[a.slot] = a.itemId
		return nextState, true, nil
	elseif kind == "Equip" then
		-- Wield an item from the inventory: its pinned slot, else a free one, else the selected, else the last.
		local a = action :: any
		if
			type(a.itemId) ~= "string"
			or a.itemId == ""
			or #a.itemId > MAX_ITEM_ID
			or not ctx.owns(a.itemId)
		then
			return state, false, "not-owned"
		end
		local target: number? = nil
		for slot, id in state.slots do
			if id == a.itemId then
				target = slot
			end
		end
		if target ~= nil and target == state.selected then
			return state, true, nil -- already selected: never holsters (the server re-equips a drifted Tool)
		end
		if target == nil then
			for slot = 1, state.size do
				if state.slots[slot] == nil then
					target = slot
					break
				end
			end
		end
		local chosen: number = target or state.selected or state.size
		local nextState = copy(state)
		nextState.slots[chosen] = a.itemId
		nextState.selected = chosen
		return nextState, true, nil
	elseif kind == "Clear" then
		local a = action :: any
		if not validSlot(state, a.slot) then
			return state, false, "bad-slot"
		end
		if state.slots[a.slot] == nil then
			return state, false, "empty-slot"
		end
		local nextState = copy(state)
		nextState.slots[a.slot] = nil
		if nextState.selected == a.slot then
			nextState.selected = nil
		end
		return nextState, true, nil
	elseif kind == "Select" then
		local a = action :: any
		if not validSlot(state, a.slot) then
			return state, false, "bad-slot"
		end
		local id = state.slots[a.slot]
		if id == nil then
			return state, false, "empty-slot"
		end
		if not ctx.owns(id) then
			return state, false, "not-owned"
		end
		local nextState = copy(state)
		-- Selecting the active slot again deselects (holster).
		nextState.selected = if state.selected == a.slot then nil else a.slot
		return nextState, true, nil
	elseif kind == "Cycle" then
		local a = action :: any
		if a.direction ~= 1 and a.direction ~= -1 then
			return state, false, "bad-direction"
		end
		local start = state.selected or (if a.direction == 1 then 0 else state.size + 1)
		for step = 1, state.size do
			local candidate = (start - 1 + a.direction * step) % state.size + 1
			local id = state.slots[candidate]
			if id ~= nil and ctx.owns(id) then
				local nextState = copy(state)
				nextState.selected = candidate
				return nextState, true, nil
			end
		end
		return state, false, "nothing-to-select"
	elseif kind == "Swap" then
		local a = action :: any
		if not validSlot(state, a.a) or not validSlot(state, a.b) or a.a == a.b then
			return state, false, "bad-slot"
		end
		local nextState = copy(state)
		nextState.slots[a.a], nextState.slots[a.b] = state.slots[a.b], state.slots[a.a]
		if state.selected == a.a then
			nextState.selected = a.b
		elseif state.selected == a.b then
			nextState.selected = a.a
		end
		return nextState, true, nil
	end
	return state, false, "unknown-action"
end

-- Item id of the currently selected slot, if any.
function QuickSelect.selectedItem(state: State): string?
	if state.selected == nil then
		return nil
	end
	return state.slots[state.selected]
end

return QuickSelect
