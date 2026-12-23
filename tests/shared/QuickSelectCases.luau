--!strict
-- Tests for src/shared/Eldoria/QuickSelect.luau. Subject: the module.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function piece(slot: string, itemId: string?): any
	return { slot = slot, instanceId = slot .. "-id", itemId = itemId or "OldSword" }
end

local cases: { Case } = {
	{
		name = "quickselect view: five slots, 1-3 are the worn hand slots, 4 and 5 stay empty",
		run = function(QuickSelect)
			local state = QuickSelect.view({
				piece("tool", "StoneAxe"),
				piece("head", "LeatherCap"),
				piece("offhand", "WoodenShield"),
				piece("weapon2", "IronSword"),
			}, "weapon2-id")
			expect(state.size == 5, "five slots")
			expect(state.slots[1] == nil and state.slots[2].itemId == "IronSword", "weapons")
			expect(state.slots[3].itemId == "StoneAxe", "tool")
			expect(state.slots[4] == nil and state.slots[5] == nil, "armor never shows up")
			expect(state.selected == 2 and QuickSelect.selectedPiece(state).slot == "weapon2", "in the hand")
			expect(QuickSelect.view({ piece("weapon1") }, "gone").selected == nil, "a Tool of no worn piece")
			expect(QuickSelect.view({}, nil).selected == nil, "nothing worn")
		end,
	},
	{
		name = "quickselect view: the same item in both weapon slots is told apart by the stack id",
		run = function(QuickSelect)
			local pieces = { piece("weapon1"), piece("weapon2") }
			expect(QuickSelect.view(pieces, "weapon1-id").selected == 1, "first")
			expect(QuickSelect.view(pieces, "weapon2-id").selected == 2, "second")
		end,
	},
	{
		name = "quickselect select: toggles, refuses empty, inert and bad slots without a change",
		run = function(QuickSelect)
			local state = QuickSelect.view({ piece("weapon1"), piece("tool") }, nil)
			local drawn, ok = QuickSelect.reduce(state, { kind = "Select", slot = 3 })
			expect(ok and drawn.selected == 3 and state.selected == nil, "a new state")
			local holstered, okAgain = QuickSelect.reduce(drawn, { kind = "Select", slot = 3 })
			expect(okAgain and holstered.selected == nil, "again = holster")
			expect(QuickSelect.selectedPiece(holstered) == nil, "no piece")
			for slot, why in
				{
					[2] = "empty-slot",
					[4] = "inert-slot",
					[5] = "inert-slot",
					[0] = "bad-slot",
					[6] = "bad-slot",
				}
			do
				local same, done, reason = QuickSelect.reduce(drawn, { kind = "Select", slot = slot })
				expect(same == drawn and done == false and reason == why, "slot " .. slot)
			end
			for _, slot in { 1.5, 0 / 0, math.huge, "1" } :: { any } do
				local same, done, reason = QuickSelect.reduce(drawn, { kind = "Select", slot = slot })
				expect(same == drawn and not done and reason == "bad-slot", "bad " .. tostring(slot))
			end
		end,
	},
	{
		name = "quickselect cycle: wraps over the worn slots only, never reaches 4 and 5",
		run = function(QuickSelect)
			local state = QuickSelect.view({ piece("weapon1"), piece("weapon2"), piece("tool") }, nil)
			local function run(direction: number): string
				local out = {}
				local now = state
				for i = 1, 5 do
					now = QuickSelect.reduce(now, { kind = "Cycle", direction = direction })
					out[i] = tostring(now.selected)
				end
				return table.concat(out, " ")
			end
			expect(run(1) == "1 2 3 1 2", "forwards " .. run(1))
			expect(run(-1) == "3 2 1 3 2", "backwards " .. run(-1))
			state = QuickSelect.view({ piece("weapon1"), piece("tool") }, "weapon1-id")
			expect(run(1) == "3 1 3 1 3", "skips the empty slot")
			local empty = QuickSelect.view({}, nil)
			local same, ok, reason = QuickSelect.reduce(empty, { kind = "Cycle", direction = 1 })
			expect(same == empty and not ok and reason == "nothing-to-select", "nothing worn")
			same, ok, reason = QuickSelect.reduce(state, { kind = "Cycle", direction = 2 })
			expect(same == state and not ok and reason == "bad-direction", "direction")
		end,
	},
	{
		name = "quickselect: there is no pinning action",
		run = function(QuickSelect)
			local state = QuickSelect.view({ piece("weapon1") }, nil)
			for _, kind in { "Assign", "Equip", "Swap", "Clear" } do
				local same, ok, reason =
					QuickSelect.reduce(state, { kind = kind, slot = 1, itemId = "IronSword" })
				expect(same == state and not ok and reason == "unknown-action", kind)
			end
		end,
	},
}

return cases
