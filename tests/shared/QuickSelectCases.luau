--!strict
-- Tests for src/shared/Eldoria/QuickSelect.luau (interim hotbar model for issue #33).
type Case = { name: string, run: (any) -> () }

local owned: { [string]: boolean } = { sword1 = true, sword2 = true, potion1 = true }
local ctx = {
	owns = function(id: string): boolean
		return owned[id] == true
	end,
}

local function ok(qs: any, state: any, action: any): any
	local nextState, success, reason = qs.reduce(state, action, ctx)
	assert(success, "expected success, got " .. tostring(reason))
	return nextState
end

local function rejected(qs: any, state: any, action: any, expected: string)
	local nextState, success, reason = qs.reduce(state, action, ctx)
	assert(not success, "expected rejection")
	assert(reason == expected, "reason " .. tostring(reason) .. " ~= " .. expected)
	assert(nextState == state, "rejected action must return the same state")
end

local cases: { Case } = {
	{
		name = "quickselect equip: pinned slot, free slot, full bar, already selected, not owned",
		run = function(qs)
			local s = qs.new(2)
			s = ok(qs, s, { kind = "Equip", itemId = "sword1" })
			assert(s.slots[1] == "sword1" and s.selected == 1, "free slot")
			s = ok(qs, s, { kind = "Equip", itemId = "sword2" })
			assert(s.slots[2] == "sword2" and s.selected == 2, "next free slot")
			s = ok(qs, s, { kind = "Equip", itemId = "sword1" })
			assert(s.selected == 1 and s.slots[1] == "sword1", "pinned: select it")
			local same = ok(qs, s, { kind = "Equip", itemId = "sword1" })
			assert(same == s, "already selected: unchanged, never holstered")
			local replaced = ok(qs, s, { kind = "Equip", itemId = "potion1" })
			assert(replaced.slots[1] == "potion1" and replaced.selected == 1, "full: replace the selected")
			assert(qs.selectedItem(replaced) ~= qs.selectedItem(s), "same slot, new item")
			local idle = qs.clearSelection(s)
			local last = ok(qs, idle, { kind = "Equip", itemId = "potion1" })
			assert(last.slots[2] == "potion1" and last.selected == 2, "full, nothing selected: last slot")
			rejected(qs, s, { kind = "Equip", itemId = "stolen" }, "not-owned")
			rejected(qs, s, { kind = "Equip", itemId = string.rep("x", 65) }, "not-owned")
			rejected(qs, s, { kind = "Equip", itemId = 5 }, "not-owned")
		end,
	},
	{
		name = "quickselect assign validates slot and ownership",
		run = function(qs)
			local s = qs.new(3)
			rejected(qs, s, { kind = "Assign", slot = 0, itemId = "sword1" }, "bad-slot")
			rejected(qs, s, { kind = "Assign", slot = 4, itemId = "sword1" }, "bad-slot")
			rejected(qs, s, { kind = "Assign", slot = 1.5, itemId = "sword1" }, "bad-slot")
			rejected(qs, s, { kind = "Assign", slot = 1, itemId = "stolen" }, "not-owned")
			local s2 = ok(qs, s, { kind = "Assign", slot = 1, itemId = "sword1" })
			assert(s2.slots[1] == "sword1" and s2.revision == 1 and s.slots[1] == nil, "immutable assign")
		end,
	},
	{
		name = "quickselect keeps one slot per item",
		run = function(qs)
			local s = ok(qs, qs.new(3), { kind = "Assign", slot = 1, itemId = "sword1" })
			s = ok(qs, s, { kind = "Select", slot = 1 })
			s = ok(qs, s, { kind = "Assign", slot = 3, itemId = "sword1" })
			assert(s.slots[1] == nil and s.slots[3] == "sword1" and s.selected == nil, "moved pin")
		end,
	},
	{
		name = "quickselect select toggles and rejects empty slots",
		run = function(qs)
			local s = ok(qs, qs.new(3), { kind = "Assign", slot = 2, itemId = "potion1" })
			rejected(qs, s, { kind = "Select", slot = 1 }, "empty-slot")
			s = ok(qs, s, { kind = "Select", slot = 2 })
			assert(qs.selectedItem(s) == "potion1", "selected item")
			s = ok(qs, s, { kind = "Select", slot = 2 })
			assert(s.selected == nil and qs.selectedItem(s) == nil, "toggle holsters")
		end,
	},
	{
		name = "quickselect cycle wraps and skips empty slots",
		run = function(qs)
			local s = qs.new(4)
			rejected(qs, s, { kind = "Cycle", direction = 1 }, "nothing-to-select")
			s = ok(qs, s, { kind = "Assign", slot = 1, itemId = "sword1" })
			s = ok(qs, s, { kind = "Assign", slot = 3, itemId = "sword2" })
			s = ok(qs, s, { kind = "Cycle", direction = 1 })
			assert(s.selected == 1, "first forward")
			s = ok(qs, s, { kind = "Cycle", direction = 1 })
			assert(s.selected == 3, "skip empty")
			s = ok(qs, s, { kind = "Cycle", direction = 1 })
			assert(s.selected == 1, "wrap forward")
			s = ok(qs, s, { kind = "Cycle", direction = -1 })
			assert(s.selected == 3, "wrap backward")
			rejected(qs, s, { kind = "Cycle", direction = 2 }, "bad-direction")
		end,
	},
	{
		name = "quickselect swap moves selection pointer",
		run = function(qs)
			local s = ok(qs, qs.new(3), { kind = "Assign", slot = 1, itemId = "sword1" })
			s = ok(qs, s, { kind = "Assign", slot = 2, itemId = "sword2" })
			s = ok(qs, s, { kind = "Select", slot = 1 })
			s = ok(qs, s, { kind = "Swap", a = 1, b = 2 })
			assert(s.slots[1] == "sword2" and s.slots[2] == "sword1" and s.selected == 2, "swap")
			s = ok(qs, s, { kind = "Swap", a = 2, b = 3 })
			assert(s.slots[3] == "sword1" and s.slots[2] == nil and s.selected == 3, "swap into empty")
			rejected(qs, s, { kind = "Swap", a = 1, b = 1 }, "bad-slot")
		end,
	},
	{
		name = "quickselect prune drops lost items and stale selection",
		run = function(qs)
			local s = ok(qs, qs.new(3), { kind = "Assign", slot = 1, itemId = "sword1" })
			s = ok(qs, s, { kind = "Select", slot = 1 })
			assert(qs.prune(s, ctx) == s, "nothing to prune keeps state")
			owned.sword1 = false
			local pruned = qs.prune(s, ctx)
			owned.sword1 = true
			assert(pruned.slots[1] == nil and pruned.selected == nil, "pruned")
			assert(s.slots[1] == "sword1", "original untouched")
			-- A pin that lost ownership cannot be selected either.
			owned.sword1 = false
			rejected(qs, s, { kind = "Select", slot = 1 }, "not-owned")
			owned.sword1 = true
		end,
	},
	{
		name = "quickselect default size is six (issue #33) and replacing selected holsters",
		run = function(qs)
			assert(qs.new().size == 6 and qs.DEFAULT_SIZE == 6, "default six slots")
			local s = ok(qs, qs.new(3), { kind = "Assign", slot = 1, itemId = "sword1" })
			s = ok(qs, s, { kind = "Select", slot = 1 })
			s = ok(qs, s, { kind = "Assign", slot = 1, itemId = "sword2" })
			assert(s.selected == nil and s.slots[1] == "sword2", "replaced occupant is holstered")
			s = ok(qs, s, { kind = "Select", slot = 1 })
			local cleared = qs.clearSelection(s)
			assert(cleared.selected == nil and s.selected == 1, "clearSelection is immutable")
			assert(qs.clearSelection(cleared) == cleared, "no-op keeps state")
		end,
	},
	{
		name = "quickselect autoAssign fills free slots in order and reports overflow",
		run = function(qs)
			local s = ok(qs, qs.new(2), { kind = "Assign", slot = 1, itemId = "potion1" })
			local ids = { "sword1", "potion1", "stolen", "sword2" }
			assert(qs.hasOverflow(s, ids, ctx), "unpinned owned items exist")
			local filled = qs.autoAssign(s, ids, ctx)
			assert(filled.slots[1] == "potion1" and filled.slots[2] == "sword1", "free slot used")
			assert(filled.slots[3] == nil and s.slots[2] == nil, "bounded and immutable")
			assert(qs.hasOverflow(filled, ids, ctx), "sword2 does not fit")
			assert(qs.autoAssign(filled, ids, ctx) == filled, "idempotent when full")
			assert(not qs.hasOverflow(filled, { "sword1", "stolen" }, ctx), "no overflow")
		end,
	},
	{
		name = "quickselect clear unpins and rejects empty",
		run = function(qs)
			local s = ok(qs, qs.new(2), { kind = "Assign", slot = 1, itemId = "sword1" })
			rejected(qs, s, { kind = "Clear", slot = 2 }, "empty-slot")
			s = ok(qs, s, { kind = "Clear", slot = 1 })
			assert(s.slots[1] == nil, "cleared")
			rejected(qs, s, { kind = "Nope" } :: any, "unknown-action")
		end,
	},
}

return cases
