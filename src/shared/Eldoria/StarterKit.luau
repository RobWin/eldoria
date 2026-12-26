--!strict
-- Starter kit top-up and wearing as one ordered step per tool (pure: no Roblox services, no requires).
-- Adding every tool to the grid first and wearing afterwards loses a tool when a restored grid has room for
-- one more item only: the sword takes the last cell and the axe is refused. Per tool, in kit order: add it
-- when missing, then wear it at once if it has a hand slot and that slot is free. The pickaxe has no slot and
-- stays in the grid. The server owns the port (inventory and equipment authority); this module only orders it.

local StarterKit = {}

export type Entry = { itemId: string, qty: number }

-- port.owned() -> itemId -> count (grid and worn); port.add(itemId, qty) -> (ok, code);
-- port.isWorn(itemId) -> boolean; port.slotTaken(slot) -> boolean; port.equip(slot, itemId) -> ();
-- port.refused(itemId, code) -> () optional, told once per refused add.
export type Port = {
	owned: () -> any,
	add: (itemId: string, qty: number) -> (boolean, any),
	isWorn: (itemId: string) -> boolean,
	slotTaken: (slot: string) -> boolean,
	equip: (slot: string, itemId: string) -> (),
	refused: ((itemId: string, code: any) -> ())?,
}

-- tools: starter ids in kit order; slots: slot -> itemId (Adapter.STARTER_SLOTS);
-- topUp(held, tools) -> { Entry } (Adapter.starterTopUp, the duplicate guard).
export type Config = {
	tools: { string },
	slots: { [string]: string },
	topUp: (held: any, tools: { string }) -> { Entry },
}

function StarterKit.slotOf(slots: { [string]: string }, itemId: string): string?
	for slot, id in pairs(slots) do
		if id == itemId then
			return slot
		end
	end
	return nil
end

-- Wears one tool when it has a slot, is not worn yet and the slot is empty; an occupied slot is left alone.
local function wear(port: Port, slots: { [string]: string }, itemId: string)
	local slot = StarterKit.slotOf(slots, itemId)
	if slot == nil or port.isWorn(itemId) or port.slotTaken(slot) then
		return
	end
	port.equip(slot, itemId)
end

-- addMissing = true: top up and wear tool by tool. false: wear only (respawn; nothing is added).
-- A refused add reports and skips wearing that tool; the next tools are still tried.
function StarterKit.apply(port: Port, config: Config, addMissing: boolean)
	for _, itemId in ipairs(config.tools) do
		local added = true
		if addMissing then
			for _, entry in ipairs(config.topUp(port.owned(), { itemId })) do
				local ok, code = port.add(entry.itemId, entry.qty)
				if not ok then
					added = false
					if port.refused then
						port.refused(entry.itemId, code)
					end
				end
			end
		end
		if added then
			wear(port, config.slots, itemId)
		end
	end
end

return StarterKit
