--!strict
-- Lune-only cases for the Studio-only expedition prototype: the pure controller on the real
-- ExpeditionRun (fake clock and effects), ExpeditionLoot, and source guards for the wiring script.
-- Subject: { controller, run, loot, read }.
type Case = { name: string, run: (any) -> () }

local USER = 7
local SERVER = "src/server/EldoriaExpeditionPrototype.server.luau"

local function eq(actual: any, expected: any, what: string)
	assert(
		actual == expected,
		string.format("%s: expected %s, got %s", what, tostring(expected), tostring(actual))
	)
end

local function setup(s: any): any
	local h: any = { time = 1000, inventories = { [USER] = { Wood = 5 } }, notices = {}, views = {}, ids = 0 }
	h.controller = s.controller.new({
		now = function()
			return h.time
		end,
		newId = function()
			h.ids += 1
			return string.format("00000000-0000-0000-0000-%012d", h.ids)
		end,
		getInventory = function(userKey: any)
			return h.inventories[userKey]
		end,
		runModule = s.run,
		lootModule = s.loot,
		notify = function(_userKey: any, text: string, _color: string)
			table.insert(h.notices, text)
		end,
		publish = function(userKey: any, view: any)
			h.views[userKey] = view
		end,
	})
	h.state = function(): string?
		local view = h.views[USER]
		return view and view.state
	end
	h.lastNotice = function(): string
		return h.notices[#h.notices] or ""
	end
	return h
end

local function started(s: any): any
	local h = setup(s)
	assert(h.controller:start(USER), "start expected")
	return h
end

local cases: { Case } = {
	{
		name = "ExpeditionPrototype: start needs a loaded inventory and allows one run per player",
		run = function(s)
			local h = setup(s)
			h.inventories[USER] = nil
			local ok, code = h.controller:start(USER)
			eq(ok, false, "start without inventory")
			eq(code, "inventory_unavailable", "code")
			eq(h.views[USER], nil, "nothing published")

			h.inventories[USER] = { Wood = 5 }
			eq(h.controller:start(USER), true, "start")
			eq(h.state(), "Deployed", "state")
			eq(h.views[USER].endsAt, 1600, "600 s test timer")
			ok, code = h.controller:start(USER)
			eq(ok, false, "second start")
			eq(code, "active", "code")
			eq(h.ids, 1, "no second run created")

			h.controller:holdBegan(USER)
			eq(h.controller:start(USER), false, "start while Extracting")

			h.inventories[8] = {}
			eq(h.controller:start(8), true, "another player has an own run")
			eq(h.state(), "Extracting", "first run untouched")
		end,
	},
	{
		name = "ExpeditionPrototype: hold begins, release cancels, and can be repeated",
		run = function(s)
			local h = started(s)
			for _ = 1, 3 do
				h.controller:holdBegan(USER)
				eq(h.state(), "Extracting", "hold")
				h.controller:holdEnded(USER)
				eq(h.state(), "Deployed", "release")
			end
		end,
	},
	{
		name = "ExpeditionPrototype: triggered then holdEnded secures the loot once",
		run = function(s)
			local h = started(s)
			h.inventories[USER] = { Wood = 7, Stone = 1 }
			h.controller:holdBegan(USER)
			eq(h.controller:triggered(USER, true), true, "triggered")
			h.controller:holdEnded(USER)
			eq(h.state(), "Extracted", "state")
			eq(h.views[USER].loot, 3, "loot")
			eq(h.lastNotice(), "Loot secured! 3 items.", "notice")
			local ok, code = h.controller:triggered(USER, true)
			eq(ok, false, "second trigger")
			eq(code, "no_run", "code")
			eq(h.inventories[USER].Wood, 7, "inventory untouched")
		end,
	},
	{
		name = "ExpeditionPrototype: holdEnded then triggered (still Deployed) also extracts",
		run = function(s)
			local h = started(s)
			h.controller:holdBegan(USER)
			h.controller:holdEnded(USER)
			eq(h.state(), "Deployed", "before triggered")
			eq(h.controller:triggered(USER, true), true, "triggered")
			eq(h.state(), "Extracted", "state")
		end,
	},
	{
		name = "ExpeditionPrototype: a bad distance refuses, leaves the channel and allows a retry",
		run = function(s)
			local h = started(s)
			h.controller:holdBegan(USER)
			local ok, code = h.controller:triggered(USER, false)
			eq(ok, false, "refused")
			eq(code, "too_far", "code")
			eq(h.state(), "Deployed", "channel left")
			h.controller:holdEnded(USER)
			eq(h.state(), "Deployed", "late holdEnded")
			eq(h.controller:triggered(USER, false), false, "refused while Deployed")
			eq(h.state(), "Deployed", "still Deployed")
			eq(h.controller:triggered(USER, true), true, "retry in range")
		end,
	},
	{
		name = "ExpeditionPrototype: loot refresh is display only and follows the inventory",
		run = function(s)
			local h = started(s)
			h.inventories[USER] = { Wood = 6, Stone = 2 }
			h.controller:inventoryChanged(USER)
			eq(h.views[USER].loot, 3, "gained")
			h.inventories[USER] = { Wood = 1 }
			h.controller:inventoryChanged(USER)
			eq(h.views[USER].loot, 0, "used up")
			h.inventories[USER] = nil
			h.controller:inventoryChanged(USER)
			eq(h.views[USER].loot, 0, "unavailable inventory keeps the last value")
		end,
	},
	{
		name = "ExpeditionPrototype: the baseline is a copy of the start inventory",
		run = function(s)
			local h = started(s)
			h.inventories[USER].Wood = 9
			h.controller:inventoryChanged(USER)
			eq(h.views[USER].loot, 4, "in-place change is seen")
		end,
	},
	{
		name = "ExpeditionPrototype: death ends the run and a new one can start",
		run = function(s)
			local h = started(s)
			h.controller:holdBegan(USER)
			h.controller:died(USER)
			eq(h.state(), "Dead", "state")
			eq(h.controller:triggered(USER, true), false, "no extraction after death")
			local notices = #h.notices
			h.controller:died(USER)
			eq(#h.notices, notices, "second death is ignored")

			h.inventories[USER] = { Wood = 20 }
			eq(h.controller:start(USER), true, "restart")
			eq(h.state(), "Deployed", "new run")
			eq(h.views[USER].loot, 0, "new baseline")
			eq(h.ids, 2, "new run id")
		end,
	},
	{
		name = "ExpeditionPrototype: timeout only ends the run record",
		run = function(s)
			local h = started(s)
			h.time = 1599
			eq(h.controller:tick(), true, "still running")
			eq(h.state(), "Deployed", "before the end")
			h.time = 1600
			h.controller:tick()
			eq(h.state(), "Dead", "expired")
			assert(string.find(h.lastNotice(), "Time over", 1, true), "time over message")
			eq(h.inventories[USER].Wood, 5, "items kept")
			eq(#h.notices, 2, "start and time over only")
			eq(h.controller:start(USER), true, "restart after the timeout")
		end,
	},
	{
		name = "ExpeditionPrototype: a trigger after the end of the time cannot extract before the tick",
		run = function(s)
			local h = started(s)
			h.controller:holdBegan(USER)
			h.time = 1601
			eq(h.controller:triggered(USER, true), false, "too late")
			eq(h.state(), "Dead", "state")
		end,
	},
	{
		name = "ExpeditionPrototype: a finished run is cleared after the result time",
		run = function(s)
			local h = started(s)
			h.controller:triggered(USER, true)
			h.time += s.controller.RESULT_SECONDS - 1
			eq(h.controller:tick(), true, "result still shown")
			eq(h.state(), "Extracted", "state")
			h.time += 1
			eq(h.controller:tick(), false, "nothing left to time")
			eq(h.views[USER], nil, "view cleared")
		end,
	},
	{
		name = "ExpeditionPrototype: leave drops the state; events without a run are harmless",
		run = function(s)
			local h = started(s)
			h.controller:leave(USER)
			eq(h.controller:tick(), false, "no entries")
			local notices = #h.notices
			h.controller:holdBegan(USER)
			h.controller:holdEnded(USER)
			h.controller:died(USER)
			h.controller:inventoryChanged(USER)
			eq(#h.notices, notices, "silent")
			eq(h.controller:triggered(USER, true), false, "triggered without a run")
			eq(h.controller:start(USER), true, "start after rejoin")
		end,
	},
	{
		name = "ExpeditionLoot: gained counts positive differences only",
		run = function(s)
			local items, total = s.loot.gained({ Wood = 5, Stone = 3 }, { Wood = 7, Stone = 1, Ore = 4 })
			eq(items.Wood, 2, "Wood")
			eq(items.Stone, nil, "Stone")
			eq(items.Ore, 4, "Ore")
			eq(total, 6, "total")
			local none, zero = s.loot.gained({ Wood = 5 }, {})
			eq(next(none), nil, "no items")
			eq(zero, 0, "zero")
		end,
	},
	{
		name = "ExpeditionLoot: formatTime is mm:ss, rounded up and never negative",
		run = function(s)
			eq(s.loot.formatTime(600), "10:00", "600")
			eq(s.loot.formatTime(59.2), "01:00", "59.2")
			eq(s.loot.formatTime(9), "00:09", "9")
			eq(s.loot.formatTime(-3), "00:00", "-3")
		end,
	},
	{
		name = "ExpeditionPrototype source: the IsStudio return precedes every side effect",
		run = function(s)
			local source: string = string.gsub(s.read(SERVER), "%-%-%[%[.-%]%]", "")
			local guard = "if not RunService:IsStudio() then\n\treturn\nend\n"
			local first, last = string.find(source, guard, 1, true)
			assert(first ~= nil and last ~= nil, "IsStudio guard missing")
			local head = string.gsub(string.sub(source, 1, first - 1), "%s+$", "")
			eq(
				string.gsub(head, "^%s+", ""),
				'local RunService = game:GetService("RunService")',
				"only the RunService lookup may precede the guard"
			)
			for _, effect in ipairs({ "Instance.new", ":Connect(", "workspace", "require(" }) do
				local at = string.find(source, effect, 1, true)
				assert(at ~= nil and at > last, effect .. " must come after the guard")
			end
		end,
	},
	{
		name = "ExpeditionPrototype source: the controller is pure and never writes the run-loot ledger",
		run = function(s)
			local source: string =
				string.gsub(s.read("src/server/ExpeditionPrototypeController.luau"), "%-%-%[%[.-%]%]", "")
			for _, word in ipairs({ "game:", "workspace", "task.", "require(", ":addRunLoot(" }) do
				assert(not string.find(source, word, 1, true), "controller must not use " .. word)
			end
		end,
	},
}

return cases
