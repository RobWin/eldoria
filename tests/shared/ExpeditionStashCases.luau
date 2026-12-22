--!nonstrict
-- Lune-only cases for the in-memory TEST stash of the gated extraction-run slice (EXPEDITION-DESIGN
-- section 5a). Fake inventory ports only; nothing durable, nothing wired.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local RUN_A = "{0F8FAD5B-D9CB-469F-A165-70867728950E}"
local RUN_B = "{1F8FAD5B-D9CB-469F-A165-70867728950E}"

local function copy(map)
	return table.clone(map)
end

-- A fake inventory with switches for the failure modes.
local function setup(subject, start)
	local w = {
		inv = copy(start),
		spilled = {},
		warnings = {},
		failRemoveOn = nil,
		throwRemoveOn = nil,
		failRestore = false,
		removeCalls = 0,
		heldIsTable = true,
	}
	local ports = {
		held = function(_owner)
			if not w.heldIsTable then
				return nil
			end
			return copy(w.inv)
		end,
		remove = function(_owner, itemId, count)
			w.removeCalls += 1
			if w.throwRemoveOn == itemId then
				error("remove exploded")
			end
			if w.failRemoveOn == itemId then
				return false
			end
			if (w.inv[itemId] or 0) < count then
				return false
			end
			w.inv[itemId] -= count
			if w.inv[itemId] == 0 then
				w.inv[itemId] = nil
			end
			return true
		end,
		restore = function(_owner, itemId, count)
			if w.failRestore then
				return false
			end
			w.inv[itemId] = (w.inv[itemId] or 0) + count
			return true
		end,
		spill = function(_owner, itemId, count)
			table.insert(w.spilled, { itemId = itemId, count = count })
		end,
		warn = function(message)
			table.insert(w.warnings, message)
		end,
	}
	w.stash = subject.new(ports)
	return w
end

local function payload(runId, lots)
	return { runId = runId, ownerId = 7, lots = lots }
end

local cases: { Case } = {
	{
		name = "commits: removes the lots from the inventory and keeps them in the stash",
		run = function(subject)
			local w = setup(subject, { Wood = 5, Herb = 2, OldSword = 1 })
			local answer = w.stash.grantor(
				RUN_A,
				payload(RUN_A, { { lotId = "Herb", qty = 2 }, { lotId = "Wood", qty = 5 } })
			)
			expect(answer == "committed", answer)
			expect(w.inv.Wood == nil and w.inv.Herb == nil and w.inv.OldSword == 1)
			local totals = w.stash:totals(7)
			expect(totals.Wood == 5 and totals.Herb == 2)
			expect(w.stash:count() == 1 and w.stash:get(RUN_A) ~= nil)
			expect(table.isfrozen(w.stash:get(RUN_A)))
		end,
	},
	{
		name = "a repeated runId answers duplicate and touches nothing",
		run = function(subject)
			local w = setup(subject, { Wood = 10 })
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 4 } })) == "committed")
			local calls = w.removeCalls
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 4 } })) == "duplicate")
			expect(w.removeCalls == calls and w.inv.Wood == 6 and w.stash:totals(7).Wood == 4)
		end,
	},
	{
		name = "insufficient holdings are rejected before anything is removed",
		run = function(subject)
			local w = setup(subject, { Wood = 1, Herb = 5 })
			local answer = w.stash.grantor(
				RUN_A,
				payload(RUN_A, { { lotId = "Herb", qty = 5 }, { lotId = "Wood", qty = 2 } })
			)
			expect(answer == "rejected")
			expect(w.removeCalls == 0 and w.inv.Wood == 1 and w.inv.Herb == 5 and w.stash:count() == 0)
		end,
	},
	{
		name = "partial removal is rolled back and rejected",
		run = function(subject)
			local w = setup(subject, { Herb = 2, Wood = 5 })
			w.failRemoveOn = "Wood"
			local answer = w.stash.grantor(
				RUN_A,
				payload(RUN_A, { { lotId = "Herb", qty = 2 }, { lotId = "Wood", qty = 5 } })
			)
			expect(answer == "rejected")
			expect(w.inv.Herb == 2 and w.inv.Wood == 5, "inventory must be whole again")
			expect(w.stash:count() == 0 and #w.spilled == 0)
		end,
	},
	{
		name = "a throwing remove port is caught, rolled back and rejected (never unknown)",
		run = function(subject)
			local w = setup(subject, { Herb = 2, Wood = 5 })
			w.throwRemoveOn = "Wood"
			local answer = w.stash.grantor(
				RUN_A,
				payload(RUN_A, { { lotId = "Herb", qty = 2 }, { lotId = "Wood", qty = 5 } })
			)
			expect(answer == "rejected")
			expect(w.inv.Herb == 2 and w.inv.Wood == 5 and w.stash:count() == 0)
		end,
	},
	{
		name = "a failed add-back is spilled and warned about",
		run = function(subject)
			local w = setup(subject, { Herb = 2, Wood = 5 })
			w.failRemoveOn = "Wood"
			w.failRestore = true
			local answer = w.stash.grantor(
				RUN_A,
				payload(RUN_A, { { lotId = "Herb", qty = 2 }, { lotId = "Wood", qty = 5 } })
			)
			expect(answer == "rejected")
			expect(#w.spilled == 1 and w.spilled[1].itemId == "Herb" and w.spilled[1].count == 2)
			expect(#w.warnings == 1)
		end,
	},
	{
		name = "malformed payloads and ports are rejected without side effects",
		run = function(subject)
			local w = setup(subject, { Wood = 5 })
			expect(w.stash.grantor(nil, payload(RUN_A, {})) == "rejected")
			expect(w.stash.grantor(RUN_A, nil) == "rejected")
			expect(w.stash.grantor(RUN_A, payload(RUN_B, { { lotId = "Wood", qty = 1 } })) == "rejected")
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 0 } })) == "rejected")
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 1.5 } })) == "rejected")
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "", qty = 1 } })) == "rejected")
			w.heldIsTable = false
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 1 } })) == "rejected")
			expect(w.removeCalls == 0 and w.inv.Wood == 5 and w.stash:count() == 0)
		end,
	},
	{
		name = "an empty payload commits an empty entry",
		run = function(subject)
			local w = setup(subject, { Wood = 5 })
			expect(w.stash.grantor(RUN_A, payload(RUN_A, {})) == "committed")
			expect(w.stash:count() == 1 and w.inv.Wood == 5)
		end,
	},
	{
		name = "dropOwner forgets only that owner's entries",
		run = function(subject)
			local w = setup(subject, { Wood = 10 })
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 3 } })) == "committed")
			expect(w.stash.grantor(RUN_B, { runId = RUN_B, ownerId = 8, lots = {} }) == "committed")
			w.stash:dropOwner(7)
			expect(w.stash:get(RUN_A) == nil and w.stash:get(RUN_B) ~= nil and w.stash:count() == 1)
			expect(next(w.stash:totals(7)) == nil)
		end,
	},
	{
		name = "totals add up several runs of one owner",
		run = function(subject)
			local w = setup(subject, { Wood = 10 })
			expect(w.stash.grantor(RUN_A, payload(RUN_A, { { lotId = "Wood", qty = 3 } })) == "committed")
			expect(w.stash.grantor(RUN_B, payload(RUN_B, { { lotId = "Wood", qty = 4 } })) == "committed")
			expect(w.stash:totals(7).Wood == 7 and w.inv.Wood == 3)
		end,
	},
}

return cases
