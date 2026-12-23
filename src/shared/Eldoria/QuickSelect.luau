--!strict
-- Pure-Luau model of the hotbar (issue #33). No Roblox services, no instances.
-- Slots 1-3 are views of the worn hand slots (EquipmentCore.HAND_SLOTS): nothing is pinned here, wearing a piece is what
-- fills a slot. Slots 4 and 5 are placeholders for healing and mana: always empty, never selected, skipped by Cycle.
-- The state is derived on the server from the worn pieces and the Tool in the hand, so there is nothing to keep in step;
-- the client only sends intents. A rejected action returns the original state table unchanged.

export type Piece = { slot: string, instanceId: string, itemId: string }
export type State = {
	size: number,
	slots: { [number]: Piece }, -- sparse: hotbar slot -> worn piece
	selected: number?,
}
export type Action = { kind: "Select", slot: number } | { kind: "Cycle", direction: number }

local QuickSelect = {}

QuickSelect.SIZE = 5
QuickSelect.WORN_SLOTS = { "weapon1", "weapon2", "tool" }

-- pieces = Port.wornPieces (other equipment slots are ignored); heldInstanceId = stack id of the Tool in the hand.
function QuickSelect.view(pieces: { Piece }, heldInstanceId: string?): State
	local state: State = { size = QuickSelect.SIZE, slots = {}, selected = nil }
	for _, piece in pieces do
		local slot = table.find(QuickSelect.WORN_SLOTS, piece.slot)
		if slot ~= nil then
			state.slots[slot] = piece
			if piece.instanceId == heldInstanceId then
				state.selected = slot
			end
		end
	end
	return state
end

local function select(state: State, slot: number?): State
	return { size = state.size, slots = state.slots, selected = slot }
end

function QuickSelect.reduce(state: State, action: Action): (State, boolean, string?)
	local kind = action.kind
	local count = #QuickSelect.WORN_SLOTS
	if kind == "Select" then
		local slot = (action :: any).slot
		if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > state.size then
			return state, false, "bad-slot"
		elseif slot > count then
			return state, false, "inert-slot"
		elseif state.slots[slot] == nil then
			return state, false, "empty-slot"
		end
		-- Selecting the active slot again deselects (holster).
		return select(state, if state.selected == slot then nil else slot), true, nil
	elseif kind == "Cycle" then
		local direction = (action :: any).direction
		if direction ~= 1 and direction ~= -1 then
			return state, false, "bad-direction"
		end
		local start = state.selected or (if direction == 1 then 0 else count + 1)
		for step = 1, count do
			local candidate = (start - 1 + direction * step) % count + 1
			if state.slots[candidate] ~= nil then
				return select(state, candidate), true, nil
			end
		end
		return state, false, "nothing-to-select"
	end
	return state, false, "unknown-action"
end

function QuickSelect.selectedPiece(state: State): Piece?
	return if state.selected then state.slots[state.selected] else nil
end

return QuickSelect
