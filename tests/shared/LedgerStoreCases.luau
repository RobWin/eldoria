--!strict
-- Tests for src/server/LedgerStore.luau (issue #12, ADR 0027 slice 3b part A; pure, UNWIRED). Subject: see
-- ledgerStoreSubject in tests/run.luau.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "LedgerStore: " .. name, run = run })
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

local function realRules(s: any): any
	return s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = { carried = { width = 10, height = 6, requirePlaced = true }, stash = {} },
	})
end

local function newStore(s: any, rules: any?): any
	local counter = 0
	return s.LS.new({
		ledger = s.IL,
		rules = rules or realRules(s),
		newId = function(): string
			counter += 1
			return "n" .. counter
		end,
	})
end

local function grant(id: string, quantity: number, x: number): any
	return {
		op = "grant",
		instanceId = id,
		itemId = "Wood",
		quantity = quantity,
		secured = false,
		location = "carried",
		x = x,
		y = 1,
	}
end

add("plan stores nothing, commit stores exactly the planned record", function(s)
	local store = newStore(s)
	expect(store.restore("p", s.IL.new()), "new player")
	local base = store.record("p")
	local token = store.plan("p", { grant("a", 3, 1) })
	expect(token ~= nil and token.deltas.Wood == 3, "planned")
	expect(store.record("p") == base and #base.entries == 0, "a plan changes nothing")
	expect(store.commit("p", token) == true, "committed")
	expect(store.record("p") == token.next and token.next.revision == 1, "the planned record")
	expect(s.IL.counts(store.record("p")).Wood == 3, "counts")
end)

add("of two plans on one record only the first commits; a token works once", function(s)
	local store = newStore(s)
	store.restore("p", s.IL.new())
	local first = store.plan("p", { grant("a", 3, 1) })
	local second = store.plan("p", { grant("b", 4, 2) })
	expect(store.commit("p", first) == true, "first")
	local after = store.record("p")
	local ok, code = store.commit("p", second)
	expect(ok == false and code == "stale" and store.record("p") == after, "second is stale")
	ok, code = store.commit("p", first)
	expect(ok == false and code == "bad-token" and store.record("p") == after, "used token")
end)

add("a token is bound to its player, also when two players have equal records", function(s)
	local store = newStore(s)
	local a, b = {}, {}
	store.restore(a, s.IL.new())
	store.restore(b, s.IL.new())
	local token = store.plan(a, { grant("a", 3, 1) })
	local recordA, recordB = store.record(a), store.record(b)
	local ok, code = store.commit(b, token)
	expect(ok == false and code == "stale", "another player")
	expect(store.record(a) == recordA and store.record(b) == recordB, "nothing changed")
	expect(store.commit(a, token) == true and #store.record(b).entries == 0, "still good for its player")
end)

add("forget and restore make every earlier plan stale", function(s)
	local store = newStore(s)
	store.restore("p", s.IL.new())
	local token = store.plan("p", { grant("a", 3, 1) })
	store.forget("p")
	expect(store.record("p") == nil and store.snapshot("p") == nil, "forgotten")
	local ok, code = store.commit("p", token)
	expect(ok == false and code == "stale" and store.record("p") == nil, "no resurrection")
	local none, reason = store.plan("p", { grant("a", 3, 1) })
	expect(none == nil and reason == "no-record", "no plan without a record")

	-- Equal content comes back: the plan is stale all the same.
	store.restore("p", s.IL.new())
	local before = store.record("p")
	token = store.plan("p", { grant("a", 3, 1) })
	expect(store.restore("p", before), "restore of its own record")
	local restored = store.record("p")
	ok, code = store.commit("p", token)
	expect(ok == false and code == "stale" and store.record("p") == restored, "stale after a restore")
	expect(deepEqual(restored, before), "the restored record is equal")
	-- Another player's forget does not matter.
	token = store.plan("p", { grant("a", 3, 1) })
	store.restore("q", s.IL.new())
	store.forget("q")
	expect(store.commit("p", token) == true, "independent players")
end)

add("a rule that calls back into the store makes its own plan stale", function(s)
	for _, action in ipairs({ "commit", "restore", "forget" }) do
		local rules = realRules(s)
		local entryRule = rules.entry
		local store: any
		local armed = false
		rules.entry = function(entry: any): (boolean, string?)
			if armed then
				armed = false
				if action == "commit" then
					store.commit("p", store.plan("p", { grant("inner", 2, 5) }))
				elseif action == "restore" then
					store.restore("p", store.snapshot("p"))
				else
					store.forget("p")
				end
			end
			return entryRule(entry)
		end
		store = newStore(s, rules)
		store.restore("p", s.IL.new())
		armed = true
		local token = store.plan("p", { grant("a", 3, 1) })
		expect(token ~= nil, "planned")
		local held = store.record("p")
		local ok, code = store.commit("p", token)
		expect(ok == false and code == "stale" and store.record("p") == held, action .. " inside a plan")
	end
end)

add("refusals pass the ledger code on and change nothing", function(s)
	local store = newStore(s)
	store.restore("p", s.IL.new())
	expect(store.commit("p", (store.plan("p", { grant("a", 3, 1) }))), "start")
	local record, copy = store.record("p"), store.snapshot("p")
	local token, code, reason, opIndex = store.plan("p", { grant("b", 2, 3), grant("a", 1, 4) })
	expect(token == nil and code == "duplicate-id" and opIndex == 2, "duplicate id")
	token, code, reason = store.plan("p", { grant("b", 2, 1) })
	expect(token == nil and code == "container-refused" and reason == "blocked", "blocked cell")
	for _, bad in ipairs({ {}, "ops", false } :: { any }) do
		token, code = store.plan("p", bad)
		expect(token == nil and code == "bad-batch", "bad batch")
	end
	for _, bad in ipairs({ {}, "token", false, { player = "p", base = record, next = copy } } :: { any }) do
		local ok, why = store.commit("p", bad)
		expect(ok == false and why == "bad-token", "forged token")
	end
	expect(store.commit("p", nil) == false, "no token")
	for _, bad in ipairs({ {}, false, { SchemaVersion = 1, revision = 0 } } :: { any }) do
		local ok, why = store.restore("p", bad)
		expect(ok == false and type(why) == "string", "bad record")
	end
	expect(store.restore(nil, s.IL.new()) == false and store.record(nil) == nil, "no player")
	expect(store.record("p") == record and deepEqual(record, copy), "nothing changed")
	-- A refused restore does not make a plan stale either.
	token = store.plan("p", { grant("b", 2, 2) })
	store.restore("p", {})
	expect(store.commit("p", token) == true, "still valid")
end)

add("records cannot be changed from outside; snapshots and restored tables are copies", function(s)
	local store = newStore(s)
	local source = s.IL.new()
	store.restore("p", source)
	source.revision = 99
	expect(store.record("p").revision == 0, "restore copies")
	store.commit("p", (store.plan("p", { grant("a", 3, 1) })))
	local record = store.record("p")
	expect(not pcall(function()
		record.entries[1].quantity = 99
	end), "the live record is frozen")
	local copy = store.snapshot("p")
	copy.entries[1].quantity = 99
	table.clear(copy.entries)
	expect(store.record("p").entries[1].quantity == 3, "a snapshot is a copy")
	local token = store.plan("p", { grant("b", 1, 2) })
	expect(not pcall(function()
		token.next = s.IL.new()
	end), "the token is frozen")
end)

add("live batches: 256 operations pass, 257 refuse", function(s)
	local store = newStore(s, {
		entry = function(): boolean
			return true
		end,
		merge = function(from: any): number
			return from.quantity
		end,
		container = function(): boolean
			return true
		end,
		slots = function(): boolean
			return true
		end,
	})
	store.restore("p", s.IL.new())
	local ops = {}
	for i = 1, 257 do
		ops[i] = grant("g" .. i, 1, i)
	end
	local token, code = store.plan("p", ops)
	expect(token == nil and code == "bad-batch", "257")
	ops[257] = nil
	expect(store.commit("p", (store.plan("p", ops))) == true, "256")
end)

add("newId never answers an id the record holds", function(s)
	local store = newStore(s)
	expect(store.newId("p") == nil, "no record")
	store.restore("p", s.IL.new())
	store.commit("p", (store.plan("p", { grant("n1", 1, 1), grant("n2", 1, 2) })))
	expect(store.newId("p") == "n3" and store.newId("p") == "n4", "skips held ids")
	local stuck = s.LS.new({
		ledger = s.IL,
		rules = realRules(s),
		newId = function(): string
			return "same"
		end,
	})
	stuck.restore("p", s.IL.new())
	stuck.commit("p", (stuck.plan("p", { grant("same", 1, 1) })))
	expect(stuck.newId("p") == nil, "a stuck id source ends")
end)

add("wrong deps are found at the start", function(s)
	local good = { ledger = s.IL, rules = realRules(s), newId = function() end }
	for _, name in ipairs({ "ledger", "rules", "newId" }) do
		local deps: any = table.clone(good) :: any
		deps[name] = nil
		expect(not pcall(s.LS.new, deps), name .. " is required")
	end
end)

add("source guard: pure, and nothing under src/ uses the slice 3b modules yet", function(s)
	local own: { [string]: boolean } = {
		["src/shared/Eldoria/ItemLedger.luau"] = true, -- its header names them
		["src/server/LedgerStore.luau"] = true,
		["src/server/LedgerGridOps.luau"] = true,
	}
	local seen, scanned = 0, 0
	for _, path in ipairs(s.listAll("src")) do
		scanned += 1
		local text = s.read(path)
		if own[path] then
			seen += 1
			for _, needle in ipairs({
				"require(",
				"game:",
				"GetService",
				"DataStore",
				"Async",
				"task.",
				"Instance.new",
				"math.random",
				"os.clock",
				"os.time",
			}) do
				expect(not string.find(text, needle, 1, true), path .. " must not contain " .. needle)
			end
		else
			for _, name in ipairs({ "LedgerStore", "LedgerGridOps" }) do
				expect(not string.find(text, name, 1, true), path .. " names " .. name)
			end
		end
	end
	expect(seen == 3 and scanned > 50, "scan covered src")
end)

return cases
