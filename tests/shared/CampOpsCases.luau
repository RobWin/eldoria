--!strict
-- Tests for src/server/CampOps.luau (part of issue #132; pure, UNWIRED, no save write). Subject:
-- { CO, CR, Hideout, Settlement, CooldownGate, getItem, read, listAll }.
type Case = { name: string, run: (any) -> () }

local OWNER = 101
local VISITOR = 202
local ITEMS = { "Wood", "Stone", "Herb" }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "CampOps: " .. name, run = run })
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function freshCamp(s: any): any
	local result = s.CR.fromSettlement(s.Settlement, s.Settlement.normalize(nil))
	expect(result.ok == true, "fresh camp")
	return result.camp
end

-- A fake inventory, clock and session. world.fault breaks the next remove or grant:
-- "false" | "throw-before" | "throw-after" | "partial" | "blind" (applied, then counts unreadable) |
-- "blind-none" (not applied, counts unreadable) | "garbage" (applied, then a NaN count).
local function newWorld(s: any, camp: any?, inventory: any?): any
	local world: any = {
		inv = inventory or { Wood = 50, Stone = 50, Herb = 50 },
		now = 0,
		calls = 0,
		warnings = {},
		fault = nil,
		blind = false,
		garbage = false,
		during = nil,
		config = { enabled = true },
	}
	local function move(itemId: string, delta: number)
		world.inv[itemId] = (world.inv[itemId] or 0) + delta
	end
	local function port(sign: number): (any, string, number) -> boolean
		return function(ownerId, itemId, n)
			expect(ownerId == OWNER, "port gets the owner")
			world.calls += 1
			if world.during then
				world.during()
			end
			local fault = world.fault
			world.fault = nil
			if fault == "throw-before" then
				error("port failed before the change")
			elseif fault == "false" then
				return false
			elseif fault == "partial" then
				move(itemId, sign * (n - 1))
				return true
			elseif fault == "blind-none" then
				world.blind = true
				return true
			end
			move(itemId, sign * n)
			if fault == "throw-after" then
				error("port failed after the change")
			end
			world.blind = fault == "blind"
			world.garbage = fault == "garbage"
			return true
		end
	end
	world.deps = {
		record = s.CR,
		settlement = s.Settlement,
		cooldownGate = s.CooldownGate,
		getItem = s.getItem,
		clock = function()
			return world.now
		end,
		config = world.config,
		ports = {
			counts = function(ownerId)
				expect(ownerId == OWNER, "counts gets the owner")
				if world.blind then
					error("inventory gone")
				end
				local out = deepCopy(world.inv)
				if world.garbage then
					out.Wood = 0 / 0
				end
				return out
			end,
			remove = port(-1),
			grant = port(1),
			depositRule = function(itemId)
				return itemId == "Wood" or itemId == "Stone" or itemId == "Herb"
			end,
			warn = function(text)
				table.insert(world.warnings, text)
			end,
		},
	}
	function world.open(from: any)
		local session, code = s.CO.open(world.deps, OWNER, from)
		expect(session ~= nil, "open: " .. tostring(code))
		world.session = session
	end
	-- One request, outside the rate window of the one before.
	function world.send(intent: any, actor: any?): any
		world.now += 1
		return world.session.submit(actor or OWNER, intent)
	end
	function world.reject(intent: any, code: string, actor: any?): any
		local camp0, inv0, calls0 = world.session.camp(), deepCopy(world.inv), world.calls
		local result = world.send(intent, actor)
		expect(result.ok == false and result.replayed == false, code .. ": must be rejected")
		expect(result.code == code, "expected " .. code .. ", got " .. tostring(result.code))
		expect(deepEqual(world.session.camp(), camp0), code .. ": camp unchanged")
		expect(deepEqual(world.inv, inv0), code .. ": inventory unchanged")
		return result, world.calls - calls0
	end
	world.open(camp or freshCamp(s))
	return world
end

local function intentOf(kind: string, opId: any, revision: any, itemId: any, quantity: any): any
	return { kind = kind, opId = opId, expectedRevision = revision, itemId = itemId, quantity = quantity }
end

local function deposit(opId: any, revision: any, itemId: any, quantity: any): any
	return intentOf("deposit", opId, revision, itemId, quantity)
end

local function withdraw(opId: any, revision: any, itemId: any, quantity: any): any
	return intentOf("withdraw", opId, revision, itemId, quantity)
end

local function held(camp: any, itemId: string): number
	local total = 0
	for _, instance in ipairs(camp.stash.instances) do
		if instance.itemId == itemId then
			total += instance.quantity
		end
	end
	return total
end

local function sameButReplayed(first: any, second: any): boolean
	local copy = table.clone(second)
	copy.replayed = false
	return second.replayed == true and deepEqual(first, copy)
end

add("the same deposit twice has one effect and the first result", function(s)
	local w = newWorld(s)
	local intent = deposit("X", 0, "Wood", 5)
	local first = w.send(intent)
	expect(
		deepEqual(first, {
			ok = true,
			code = "deposited",
			opId = "X",
			kind = "deposit",
			itemId = "Wood",
			quantity = 5,
			revision = 1,
			replayed = false,
		}),
		"first result"
	)
	local camp = w.session.camp()
	expect(#camp.stash.instances == 1 and held(camp, "Wood") == 5, "one instance of 5")
	expect(w.inv.Wood == 45 and w.calls == 1, "removed once")
	local second = w.send(intent)
	expect(sameButReplayed(first, second), "second result equals the first except replayed")
	expect(deepEqual(w.session.camp(), camp) and w.inv.Wood == 45 and w.calls == 1, "no second effect")
	-- A replay still gives the first revision after later operations.
	expect(w.send(deposit("Y", 1, "Stone", 1)).ok, "later deposit")
	expect(sameButReplayed(first, w.send(intent)), "replay after a later operation")
end)

add("the same withdraw twice has one effect and the first result", function(s)
	local w = newWorld(s)
	expect(w.send(deposit("in", 0, "Wood", 8)).ok, "deposit")
	local intent = withdraw("out", 1, "Wood", 3)
	local first = w.send(intent)
	expect(first.ok and first.code == "withdrawn" and first.revision == 2, "withdrawn")
	expect(held(w.session.camp(), "Wood") == 5 and w.inv.Wood == 45, "moved once")
	expect(sameButReplayed(first, w.send(intent)), "replay")
	expect(held(w.session.camp(), "Wood") == 5 and w.inv.Wood == 45, "no second effect")
end)

add("an opId reused with other parameters is rejected", function(s)
	local w = newWorld(s)
	expect(w.send(deposit("X", 0, "Wood", 5)).ok, "deposit")
	w.reject(deposit("X", 0, "Wood", 6), "op-id-reused")
	w.reject(deposit("X", 0, "Stone", 5), "op-id-reused")
	w.reject(deposit("X", 1, "Wood", 5), "op-id-reused")
	w.reject(withdraw("X", 0, "Wood", 5), "op-id-reused")
end)

add("a request older than the ledger gets stale-revision with no effect", function(s)
	local w = newWorld(s)
	for i = 0, 32 do
		expect(w.send(deposit("op" .. i, i, "Wood", 1)).ok, "deposit " .. i)
	end
	expect(#w.session.camp().ledger == 32, "ledger bound")
	w.reject(deposit("op0", 0, "Wood", 1), "stale-revision")
	expect(w.send(deposit("op1", 1, "Wood", 1)).replayed == true, "the 32nd last success still replays")
end)

add("flag off rejects everything before validation, also a replay; the default is off", function(s)
	local w = newWorld(s)
	local intent = deposit("X", 0, "Wood", 5)
	expect(w.send(intent).ok, "deposit")
	for _, value in ipairs({ false, "true", 1 } :: { any }) do
		w.config.enabled = value
		w.reject(intent, "camp-disabled")
		w.reject(withdraw("Y", 1, "Wood", 1), "camp-disabled")
		w.reject("garbage", "camp-disabled")
		w.reject(intent, "camp-disabled", VISITOR)
	end
	for _, config in ipairs({ {}, false } :: { any }) do
		w.deps.config = config or nil
		w.open(freshCamp(s))
		local result = w.reject(intent, "camp-disabled")
		expect(result.revision == nil and result.opId == nil, "nothing is disclosed")
	end
end)

add("only the owner may act, whatever the intent claims", function(s)
	local w = newWorld(s)
	expect(w.send(deposit("X", 0, "Wood", 5)).ok, "deposit")
	local forged = withdraw("Y", 1, "Wood", 5)
	forged.actorId = OWNER
	forged.ownerId = OWNER
	local result = w.reject(forged, "not-owner", VISITOR)
	expect(result.revision == nil, "no revision for a visitor")
	w.reject(deposit("X", 0, "Wood", 5), "not-owner", VISITOR)
	w.reject(forged, "not-owner", tostring(OWNER))
	w.now += 1
	expect(w.session.submit(nil, forged).code == "not-owner", "nil actor")
end)

add("forged kinds, stale and malformed revisions", function(s)
	local w = newWorld(s)
	expect(w.send(deposit("X", 0, "Wood", 5)).ok, "deposit")
	for _, kind in ipairs({ "upgrade", "move", "import", "refresh", "Deposit", "", 1, true, {} } :: { any }) do
		w.reject(intentOf(kind, "Y", 1, "Wood", 1), "unknown-kind")
	end
	w.reject({ opId = "Y", expectedRevision = 1, itemId = "Wood", quantity = 1 }, "unknown-kind")
	w.reject(withdraw("Y", 0, "Wood", 1), "stale-revision")
	w.reject(withdraw("Y", 2, "Wood", 1), "stale-revision")
	for _, revision in ipairs({ 0 / 0, math.huge, -math.huge, -1, 0.5, "1", {} } :: { any }) do
		w.reject(withdraw("Y", revision, "Wood", 1), "invalid-revision")
	end
	w.reject(withdraw("Y", nil, "Wood", 1), "invalid-revision")
end)

add("bad quantities, items, opIds and intents", function(s)
	local w = newWorld(s, nil, { Wood = 500 })
	for _, kind in ipairs({ "deposit", "withdraw" }) do
		for _, quantity in
			ipairs({ 0 / 0, math.huge, -math.huge, -1, 0, 1.5, 100, 1e300, "5", {} } :: { any })
		do
			w.reject(intentOf(kind, "Y", 0, "Wood", quantity), "invalid-quantity")
		end
		w.reject(intentOf(kind, "Y", 0, "Wood", nil), "invalid-quantity")
		for _, itemId in ipairs({ "NoSuchItem", "", 5, {}, true } :: { any }) do
			w.reject(intentOf(kind, "Y", 0, itemId, 1), "unknown-item")
		end
		w.reject(intentOf(kind, "Y", 0, nil, 1), "unknown-item")
		for _, opId in
			ipairs({ "", string.rep("a", 65), "a b", "a\n", "a/b", "\0", "\u{e4}", 5, {} } :: { any })
		do
			w.reject(intentOf(kind, opId, 0, "Wood", 1), "invalid-op-id")
		end
		w.reject(intentOf(kind, nil, 0, "Wood", 1), "invalid-op-id")
	end
	for _, intent in ipairs({ "deposit", 5, true } :: { any }) do
		w.reject(intent, "invalid-intent")
	end
	w.now += 1
	expect(w.session.submit(OWNER, nil).code == "invalid-intent", "nil intent")
	local hostile = setmetatable({}, {
		__index = function()
			error("hostile")
		end,
	})
	w.reject(hostile, "invalid-intent")
	expect(w.send(deposit("aZ09-_:." .. string.rep("x", 56), 0, "Wood", 99)).ok, "64 characters and 99 units")
end)

add("Settlement refusals pass through with no change and no port call", function(s)
	local w = newWorld(s, nil, { Wood = 3 })
	local _, calls = w.reject(deposit("A", 0, "Wood", 4), "insufficient-inventory")
	expect(calls == 0, "no port call")
	_, calls = w.reject(withdraw("A", 0, "Wood", 1), "insufficient-stash")
	expect(calls == 0, "no port call")
	local camp = freshCamp(s)
	camp.stash.capacity = 1
	table.insert(camp.stash.instances, { instanceId = "a", itemId = "Stone", quantity = 1, secured = true })
	w.open(camp)
	w.reject(deposit("A", 0, "Wood", 1), "stash-full")
end)

add("a deposit needs an exact true from the deposit rule", function(s)
	local w = newWorld(s)
	local intent = deposit("A", 0, "Wood", 1)
	for _, rule in
		ipairs({
			function()
				return false
			end,
			function()
				return "yes"
			end,
			function()
				error("rule failed")
			end,
		} :: { any })
	do
		w.deps.ports.depositRule = rule
		w.reject(intent, "deposit-not-enabled")
	end
	w.deps.ports.depositRule = nil
	w.reject(intent, "deposit-not-enabled")
end)

add("rate limit: one request per window, also after a reject", function(s)
	local w = newWorld(s)
	-- send adds 1 to the clock first.
	w.now = 9
	expect(w.send(deposit("A", 0, "Wood", 1)).ok, "first, at 10")
	w.now = 9.125
	w.reject(deposit("B", 1, "Wood", 1), "rate-limited")
	w.now = 9.25
	expect(w.send(deposit("B", 1, "Wood", 1)).ok, "open again after 0.25 s")
	w.reject("garbage", "invalid-intent")
	w.now -= 0.875
	w.reject(deposit("C", 2, "Wood", 1), "rate-limited")
end)

add("a clock that is not finite or raises fails closed and does not poison the window", function(s)
	local w = newWorld(s)
	local real = w.deps.clock
	for _, value in ipairs({ 0 / 0, math.huge, -math.huge, "1" } :: { any }) do
		w.deps.clock = function()
			return value
		end
		w.reject(deposit("A", 0, "Wood", 1), "rate-limited")
	end
	w.deps.clock = function()
		error("no clock")
	end
	w.reject(deposit("A", 0, "Wood", 1), "rate-limited")
	w.deps.clock = real
	expect(w.send(deposit("A", 0, "Wood", 1)).ok, "works again")
end)

add("a submit from inside a port call is busy", function(s)
	local w = newWorld(s)
	local inner: { any } = {}
	w.during = function()
		w.now += 1
		table.insert(inner, w.session.submit(OWNER, deposit("inner", 0, "Stone", 1)))
	end
	expect(w.send(deposit("A", 0, "Wood", 2)).ok, "outer deposit")
	expect(w.send(withdraw("B", 1, "Wood", 1)).ok, "outer withdraw")
	expect(#inner == 2 and inner[1].code == "busy" and inner[2].code == "busy", "inner requests are busy")
	expect(held(w.session.camp(), "Stone") == 0 and w.inv.Stone == 50, "inner requests had no effect")
end)

-- A world with 10 Wood stored, and the request of one kind for 4 of them.
local function portWorld(s: any, kind: string): (any, any)
	local w = newWorld(s)
	expect(w.send(deposit("setup", 0, "Wood", 10)).ok, "setup")
	return w, intentOf(kind, "P", 1, "Wood", 4)
end

for _, kind in ipairs({ "deposit", "withdraw" }) do
	local sign = if kind == "deposit" then 1 else -1
	local failed = if kind == "deposit" then "remove-failed" else "grant-failed"

	add(kind .. ": a port that changes nothing is a reject and the request can be retried", function(s)
		for _, fault in ipairs({ "false", "throw-before" }) do
			local w, intent = portWorld(s, kind)
			w.fault = fault
			w.reject(intent, failed)
			expect(#w.warnings == 0, "no warning")
			expect(w.send(intent).ok, fault .. ": retry works")
			expect(
				held(w.session.camp(), "Wood") == 10 + sign * 4 and w.inv.Wood == 40 - sign * 4,
				"moved once"
			)
		end
	end)

	add(kind .. ": a port that raises after the change commits", function(s)
		local w, intent = portWorld(s, kind)
		w.fault = "throw-after"
		local first = w.send(intent)
		expect(first.ok and first.revision == 2, "committed")
		expect(held(w.session.camp(), "Wood") == 10 + sign * 4 and w.inv.Wood == 40 - sign * 4, "moved once")
		expect(sameButReplayed(first, w.send(intent)), "replay")
	end)

	add(kind .. ": partial or unreadable is unverified and locks the session", function(s)
		for _, fault in ipairs({ "partial", "blind", "blind-none", "garbage" }) do
			local w, intent = portWorld(s, kind)
			w.fault = fault
			local first = w.send(intent)
			expect(first.ok == false and first.code == "unverified", fault .. ": unverified")
			expect(#w.warnings == 1, fault .. ": one warning")
			w.blind = false
			w.garbage = false
			local camp = w.session.camp()
			expect(
				held(camp, "Wood") == (if kind == "deposit" then 10 else 6),
				fault .. ": not credited / debited"
			)
			expect(held(camp, "Wood") + w.inv.Wood <= 50, fault .. ": never a duplicate")
			expect(first.revision == camp.revision, fault .. ": revision of the camp")
			local inv, calls = deepCopy(w.inv), w.calls
			expect(deepEqual(w.send(intent), first), fault .. ": the same request gets the same result")
			w.reject(deposit("other", camp.revision, "Stone", 1), "session-locked")
			w.reject(deposit("setup", 0, "Wood", 10), "session-locked")
			w.reject(intentOf(kind, "P", 1, "Wood", 3), "session-locked")
			expect(deepEqual(w.inv, inv) and w.calls == calls, fault .. ": nothing moved while locked")
		end
	end)
end

add("an inventory that cannot be read before the call is a reject", function(s)
	for _, kind in ipairs({ "deposit", "withdraw" }) do
		local w, intent = portWorld(s, kind)
		w.blind = true
		local _, calls = w.reject(intent, "inventory-unavailable")
		w.blind = false
		w.garbage = true
		local _, more = w.reject(intent, "inventory-unavailable")
		expect(calls + more == 0, "no port call")
		w.garbage = false
		expect(w.send(intent).ok, "works again, not locked")
	end
end)

add("a plan that breaks the camp invariant never reaches the port", function(s)
	local w, intent = portWorld(s, "deposit")
	local broken = table.clone(s.Settlement)
	broken.deposit = function(...)
		local result = s.Settlement.deposit(...)
		result.section.stash.instances[1].quantity = -1
		return result
	end
	w.deps.settlement = broken
	w.open(w.session.camp())
	local _, calls = w.reject(intent, "invalid-plan")
	expect(calls == 0, "no port call")
	broken.deposit = function()
		error("rules failed")
	end
	w.reject(intent, "internal-error")
	broken.deposit = s.Settlement.deposit
	expect(w.send(intent).ok, "not stuck in busy")
end)

-- In-memory evidence only: nothing here is written or read back from storage.
add("in memory: throw before the change, then reopen from the last camp copy", function(s)
	for _, kind in ipairs({ "deposit", "withdraw" }) do
		local w, intent = portWorld(s, kind)
		w.fault = "throw-before"
		w.reject(intent, if kind == "deposit" then "remove-failed" else "grant-failed")
		w.open(w.session.camp())
		expect(held(w.session.camp(), "Wood") == 10 and w.inv.Wood == 40, "no partial state")
		local first = w.send(intent)
		expect(first.ok and first.replayed == false, "applied once")
		w.open(w.session.camp())
		expect(sameButReplayed(first, w.send(intent)), "the reopened session replays")
		expect(held(w.session.camp(), "Wood") + w.inv.Wood == 50, "conserved")
	end
end)

add("open checks the camp and the dependencies; no table is shared", function(s)
	local w = newWorld(s)
	local bad = freshCamp(s)
	bad.revision = -1
	local session, code = s.CO.open(w.deps, OWNER, bad)
	expect(session == nil and code == "malformed-camp", "malformed camp")
	session, code = s.CO.open(w.deps, OWNER, nil)
	expect(session == nil and code == "malformed-camp", "no camp")
	session, code = s.CO.open(w.deps, nil, freshCamp(s))
	expect(session == nil and code == "invalid-owner", "no owner")
	session, code = s.CO.open({}, OWNER, freshCamp(s))
	expect(session == nil and code == "invalid-deps", "no dependencies")

	local input = freshCamp(s)
	local copy = deepCopy(input)
	w.open(input)
	expect(w.send(deposit("A", 0, "Wood", 5)).ok, "deposit")
	expect(deepEqual(input, copy), "the input camp is not mutated")
	input.stash.instances[1] = "broken"
	local out = w.session.camp()
	out.stash.instances[1].quantity = 9999
	out.ledger[1].opId = "forged"
	expect(held(w.session.camp(), "Wood") == 5, "camp() is a copy")
	expect(w.session.camp().ledger[1].opId == "A", "the ledger is a copy")
end)

add("differential: a v1 camp ends exactly like direct Settlement", function(s)
	local section = s.Settlement.normalize(nil)
	section.workbenchLevel = 2
	section.future = { note = "kept" }
	section.stash.future = 7
	local start = s.CR.fromSettlement(s.Settlement, section)
	expect(start.ok == true, "migrated")
	local w = newWorld(s, start.camp)
	local inv = deepCopy(w.inv)
	local steps = {
		deposit("a", 0, "Wood", 25),
		deposit("b", 1, "Stone", 30),
		withdraw("c", 2, "Wood", 12),
		withdraw("d", 3, "Stone", 99),
		deposit("a", 0, "Wood", 25),
		deposit("e", 3, "Wood", 7),
		withdraw("f", 4, "Stone", 30),
	}
	for i, step in ipairs(steps) do
		local direct: any
		if step.kind == "deposit" then
			local policy = { securedItems = { [step.itemId] = true } }
			direct = s.Settlement.deposit(inv, section, step, s.getItem, policy)
		else
			direct = s.Settlement.withdraw(inv, section, step, s.getItem)
		end
		local result = w.send(step)
		expect(result.ok == direct.ok, "step " .. i .. ": same verdict")
		if direct.ok then
			section, inv = direct.section, direct.inventory
			expect(result.replayed == direct.replayed, "step " .. i .. ": same replay flag")
		else
			expect(result.code == direct.reason, "step " .. i .. ": same reason")
		end
		local back = s.CR.toSettlement(s.Settlement, w.session.camp())
		expect(back.ok == true and deepEqual(back.section, section), "step " .. i .. ": same section")
		for _, itemId in ipairs(ITEMS) do
			expect((w.inv[itemId] or 0) == (inv[itemId] or 0), "step " .. i .. ": same inventory")
		end
	end
end)

add("a tier 2, level 2 camp with unknown upgrades and legacy fields works and keeps them", function(s)
	local camp = {
		schema = 1,
		revision = 5,
		level = 2,
		stash = {
			tierId = "stash.t2",
			capacity = 25,
			overflow = true,
			instances = {} :: { any },
			later = { 1 },
		},
		upgrades = {
			["camp.workbench.1"] = { source = "settlement-v1" },
			["camp.future.7"] = { source = "earn", opId = "u1" },
		},
		ledger = {},
		legacy = { section = { old = { a = 1 } }, stash = { older = true } },
		later = { plot = "x" },
	}
	for i = 1, 26 do
		table.insert(
			camp.stash.instances,
			{ instanceId = "i" .. i, itemId = "Stone", quantity = 1, secured = true, mark = i }
		)
	end
	expect(s.CR.toSettlement(s.Settlement, camp).ok == false, "v1 cannot hold this camp")
	local w = newWorld(s, camp)
	w.reject(deposit("a", 5, "Wood", 1), "stash-full")
	expect(w.send(withdraw("b", 5, "Stone", 2)).ok, "withdraw")
	local result = w.session.camp()
	expect(result.stash.overflow == nil and #result.stash.instances == 24, "overflow ends when it fits")
	expect(w.send(deposit("c", 6, "Wood", 1)).ok, "deposit")
	result = w.session.camp()
	expect(#result.stash.instances == 25 and result.stash.instances[1].mark == 1, "instances")
	expect(result.revision == 7 and #result.ledger == 2, "revision and ledger")
	local expected: any = deepCopy(camp)
	expected.revision = result.revision
	expected.ledger = result.ledger
	expected.stash.overflow = nil
	expected.stash.instances = result.stash.instances
	expect(deepEqual(result, expected), "everything else is kept")
end)

local function lcg(seed: number): (number) -> number
	local state = seed
	return function(n: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return (state // 65536) % n + 1
	end
end

add("seeded fuzz with port faults: conserved unless unverified, never more", function(s)
	local FAULTS = { "false", "throw-before", "throw-after", "partial", "blind", "blind-none", "garbage" }
	local seen: { [string]: number } = {}
	for seed = 1, 12 do
		local roll = lcg(seed * 7919)
		local w = newWorld(s, nil, { Wood = 200, Stone = 200, Herb = 200 })
		local last: any = nil
		for step = 1, 120 do
			local camp = w.session.camp()
			local before: { [string]: number } = {}
			for _, itemId in ipairs(ITEMS) do
				before[itemId] = held(camp, itemId) + (w.inv[itemId] or 0)
			end
			local intent: any = last
			if intent == nil or roll(6) > 1 then
				intent = intentOf(
					if roll(2) == 1 then "deposit" else "withdraw",
					"s" .. seed .. "-" .. step,
					camp.revision - (if roll(10) == 1 then 1 else 0),
					ITEMS[roll(3)],
					roll(40)
				)
			end
			last = intent
			w.fault = if roll(4) == 1 then FAULTS[roll(#FAULTS)] else nil
			local result = w.send(intent)
			w.fault = nil
			w.blind = false
			w.garbage = false
			seen[result.code] = (seen[result.code] or 0) + 1
			local after = w.session.camp()
			local label = "seed " .. seed .. " step " .. step .. " (" .. result.code .. ")"
			expect(s.CR.checkInvariant(after), label .. ": invariant")
			for _, itemId in ipairs(ITEMS) do
				local total = held(after, itemId) + (w.inv[itemId] or 0)
				if result.code == "unverified" then
					expect(total <= before[itemId], label .. ": never increases")
				else
					expect(total == before[itemId], label .. ": conserved")
				end
			end
			if not result.ok and result.code ~= "unverified" then
				expect(deepEqual(after, camp), label .. ": a reject changes nothing")
			end
			if result.code == "unverified" then
				w.open(after)
			end
		end
	end
	for _, code in ipairs({ "deposited", "withdrawn", "unverified", "remove-failed", "grant-failed" }) do
		expect((seen[code] or 0) > 0, "the fuzz reached " .. code)
	end
end)

add("a camp with a hideout stage is refused: deposits here know no grid", function(s)
	local w = newWorld(s)
	local function opened(stage: string, capacity: number, hideout: any): (any, any)
		local camp = freshCamp(s)
		camp.stash.capacity = capacity
		camp.hideout = { stage = stage, revision = 1, ledger = {} }
		w.deps.hideout = hideout
		return s.CO.open(w.deps, OWNER, camp)
	end
	for stage, capacity in pairs({ campfire = 150, tent = 240, house = 360 }) do
		local session, code = opened(stage, capacity, s.Hideout)
		expect(session == nil and code == "hideout-stage-unsupported", stage .. ": " .. tostring(code))
	end
	local session, code = opened("house", 150, s.Hideout)
	expect(session == nil and code == "hideout-capacity", "invalid camp first: " .. tostring(code))
	session, code = opened("house", 360, nil)
	expect(session == nil and code == "hideout-unavailable", "without the module: " .. tostring(code))
	session, code = opened("none", 20, 5)
	expect(session == nil and code == "invalid-deps", "bad module: " .. tostring(code))
end)

add("a hideout state of stage none stays in the camp through an operation", function(s)
	local w = newWorld(s)
	w.deps.hideout = s.Hideout
	local camp = freshCamp(s)
	camp.hideout = { stage = "none", revision = 2, ledger = {} }
	w.open(camp)
	expect(w.send(deposit("X", 0, "Wood", 5)).ok, "deposit")
	expect(deepEqual(w.session.camp().hideout, camp.hideout), "hideout unchanged")
end)

add("source guard: CampOps is pure and referenced by no other file in src", function(s)
	local text = s.read("src/server/CampOps.luau")
	for _, word in ipairs({ "require", "game:", "GetService", "DataStore", "CampDefs" }) do
		expect(string.find(text, word, 1, true) == nil, "must not contain " .. word)
	end
	for _, path in ipairs(s.listAll("src")) do
		if path ~= "src/server/CampOps.luau" then
			expect(string.find(s.read(path), "CampOps", 1, true) == nil, path .. " mentions CampOps")
		end
	end
end)

return cases
