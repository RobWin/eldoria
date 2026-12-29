--!strict
-- Tests for src/server/LedgerStore.luau (issue #12, ADR 0027 slice 3b; pure). Subject: see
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

local PURE = {
	"src/shared/Eldoria/ItemLedger.luau",
	"src/server/LedgerStore.luau",
	"src/server/LedgerGridOps.luau",
	"src/shared/Eldoria/InventoryGate.luau",
	"src/server/EquipmentOwner.luau",
}

add("source guard: the ledger modules and what stands on them are pure", function(s)
	for _, path in ipairs(PURE) do
		local text = s.read(path)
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
	end
end)

local function count(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local from, to = string.find(text, needle, at, true)
		if from == nil then
			return n
		end
		n, at = n + 1, (to :: number) + 1
	end
	return n
end

add(
	"source guard: one writable item store - built once, written once, no second place for a piece",
	function(s)
		local PORT = "src/server/EldoriaSurvivorCorePort.luau"
		local GATE = "src/shared/Eldoria/InventoryGate.luau"
		local STORE = "src/server/LedgerStore.luau"
		local scanned = 0
		for _, path in ipairs(s.listAll("src")) do
			scanned += 1
			local text = s.read(path)
			if
				path ~= PORT
				and path ~= GATE
				and path ~= STORE
				and not string.find(path, "ItemLedger", 1, true)
			then
				expect(not string.find(text, "LedgerStore", 1, true), path .. " names LedgerStore")
			end
			for _, gone in ipairs({
				"LedgerShadow",
				"takeLimbo",
				"limbo",
				"takeEntry(player",
				"gate.restore(",
			}) do
				local bags = path == "src/server/GroundBagService.luau"
					or path == "src/server/EldoriaServer.server.luau"
				if not (bags and gone == "takeEntry(player") then
					expect(not string.find(text, gone, 1, true), path .. " contains " .. gone)
				end
			end
		end
		expect(
			scanned > 50 and not table.find(s.listAll("src"), "src/server/LedgerShadow.luau"),
			"scan covered src"
		)

		local port, gate = s.read(PORT), s.read(GATE)
		expect(count(port, "store.restore(") == 1, "one creation, in join")
		expect(
			count(port, "store.commit(") == 0 and count(port, "store.plan(") == 0,
			"the Port writes through the gate"
		)
		expect(count(gate, "store.commit(") == 1, "one commit")
		expect(
			count(gate, "store.restore(") == 0 and count(gate, "store.forget(") == 0,
			"the gate creates nothing"
		)
		-- State per player: the gate has only two weak tables by record (what it means, and the attribute batches the
		-- client revision left out), the owner has none.
		expect(count(gate, "setmetatable({}") == 2 and count(gate, '__mode = "k"') == 2, "two weak tables")
		expect(
			count(gate, "derived[record] =") == 1 and count(gate, "skipped[token.next] =") == 1,
			"by record"
		)
		local owner = s.read("src/server/EquipmentOwner.luau")
		expect(count(owner, "[player] =") == 0 and count(gate, "[player] =") == 0, "no table by player")
		-- The Port keeps tables by player, none of them an owned item. loadRests is the named exception: what the last
		-- load could NOT place (overflow, quarantine). It is not owned, nothing reads it as items, the server spills it.
		expect(count(port, "loadRests[player] = {") == 1, "written by the load only")
		expect(count(port, "loadRests[player] = nil") == 1, "dropped with the player")
		-- Only the vendor inventory writes the slot attributes, and with a gate only from a ledger plan.
		local vendor = s.read("src/shared/SurvivorCore/systems/Inventory.luau")
		expect(count(vendor, "gate.commit(") == 1, "one commit in the vendor")
	end
)

-- The bulk half (slice 4a) ---------------------------------------------------------------------------------------
local function bulkStore(s: any): (any, any)
	local rules = s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = {
			carried = { width = 10, height = 6, requirePlaced = true },
			stash = { maxEntries = s.IL.STASH_MAX_ENTRIES },
		},
	})
	local counter = 0
	return s.LS.new({
		ledger = s.IL,
		rules = rules,
		bulkRules = s.IL.makeStashRules(rules, s.getItem),
		newId = function(): string
			counter += 1
			return "n" .. counter
		end,
	})
end

local function stashed(id: string, quantity: number): any
	return {
		op = "grant",
		instanceId = id,
		itemId = "Wood",
		quantity = quantity,
		secured = false,
		location = "stash",
	}
end

add("bulk: a second result, never a member of the store; without bulkRules there is none", function(s)
	local store, bulk = bulkStore(s)
	expect(type(bulk.apply) == "function", "there")
	for name, member in pairs(store) do
		expect(member ~= bulk and member ~= bulk.apply, "reachable through store." .. name)
	end
	local made: { any } = table.pack((newStore :: any)(s))
	expect(made[1] ~= nil and made[2] == nil, "not without rules")
	expect(bulk.apply("p", {}) == false and select(2, bulk.apply("p", {})) == "no-record", "no record")
	expect(select(2, store.plan("p", {})) == "no-record", "as plan")
end)

add(
	"bulk: refuses every operation that touches or makes a carried or worn entry, and changes nothing",
	function(s)
		local store, bulk = bulkStore(s)
		local p = "p"
		store.restore(p, s.IL.new())
		local cap = grant("cap", 1, 5)
		cap.itemId = "LeatherCap"
		local token, why, reason =
			store.plan(p, { grant("held", 5, 1), cap, stashed("chest", 5), stashed("other", 5) })
		expect(token ~= nil and store.commit(p, token), "setup: " .. tostring(why) .. " " .. tostring(reason))
		token = store.plan(p, { { op = "equip", instanceId = "cap", slot = "head" } })
		expect(token ~= nil and store.commit(p, token), "worn")
		local before = store.record(p)
		local worn = stashed("w", 1)
		worn.itemId, worn.location, worn.slot = "LeatherJerkin", "equipped", "chest"
		for index, op in
			ipairs({
				{ op = "consume", instanceId = "held", quantity = 1 },
				{ op = "consume", instanceId = "cap", quantity = 1 },
				{ op = "merge", instanceId = "held", intoInstanceId = "chest" },
				{ op = "merge", instanceId = "chest", intoInstanceId = "held" },
				{ op = "move", instanceId = "held", location = "stash" },
				{ op = "move", instanceId = "chest", location = "carried", x = 8, y = 4, rotated = false },
				{
					op = "split",
					instanceId = "chest",
					newInstanceId = "n",
					quantity = 1,
					location = "carried",
				},
				{ op = "unequip", instanceId = "cap", location = "stash" },
				{ op = "equip", instanceId = "chest", slot = "weapon1" },
				{ op = "consume", instanceId = "nobody", quantity = 1 },
				grant("new", 1, 3),
				worn,
				"junk",
			} :: { any })
		do
			local ok, code, _, at = bulk.apply(p, { stashed("fine", 1), op })
			expect(ok == false and code == "not-stash" and at == 2, index .. ": " .. tostring(code))
			expect(store.record(p) == before, index .. ": the record is another one")
		end
		-- An id that is taken elsewhere does not become a stash entry by naming it in a grant.
		local ok, code =
			bulk.apply(p, { stashed("held", 1), { op = "consume", instanceId = "held", quantity = 1 } })
		expect(
			ok == false and code == "duplicate-id" and store.record(p) == before,
			"stolen id: " .. tostring(code)
		)
		local merge = { op = "merge", instanceId = "other", intoInstanceId = "chest" }
		expect(bulk.apply(p, { merge, stashed("fine", 1) }) == true, "stash only")
		expect(#store.record(p).entries == 4 and before ~= store.record(p), "held, cap, chest, fine")
	end
)

add(
	"bulk: 896 stash entries and 2048 operations fit, one more is refused; the live plan stops at 256",
	function(s)
		local store, bulk = bulkStore(s)
		local p = "p"
		store.restore(p, s.IL.new())
		local most = s.IL.STASH_MAX_ENTRIES
		expect(most == 896 and s.IL.LIVE_MAX_OPS == 256, "the limits")
		local ops = {}
		for i = 1, most do
			ops[i] = stashed("a" .. i, 1)
		end
		table.insert(ops, stashed("over", 1))
		expect(bulk.apply(p, ops) == false and #store.record(p).entries == 0, "897 entries")
		table.remove(ops)
		expect(bulk.apply(p, ops) == true and #store.record(p).entries == most, "896 entries")
		ops = {}
		for i = 1, most do
			table.insert(ops, { op = "consume", instanceId = "a" .. i, quantity = 1 })
			table.insert(ops, stashed("b" .. i, 1))
		end
		while #ops < 2048 do
			local id = "c" .. #ops
			table.insert(ops, stashed(id, 1))
			table.insert(ops, { op = "consume", instanceId = id, quantity = 1 })
		end
		local before = store.record(p)
		local tooMany = table.clone(ops)
		table.insert(tooMany, { op = "consume", instanceId = "b1", quantity = 1 })
		expect(bulk.apply(p, tooMany) == false and store.record(p) == before, "2049 operations")
		expect(store.plan(p, table.move(ops, 1, 257, 1, {})) == nil, "257 through the live plan")
		expect(store.plan(p, table.move(ops, 1, 256, 1, {})) ~= nil, "256 through the live plan")
		expect(bulk.apply(p, ops) == true and #store.record(p).entries == most, "2048 operations")
	end
)

add("bulk: an oversized stack may arrive and only shrink; the live rules never make or grow one", function(s)
	local store, bulk = bulkStore(s)
	local p = "p"
	store.restore(p, s.IL.new())
	expect(store.plan(p, { stashed("big", 5000) }) == nil, "not by the live plan")
	expect(bulk.apply(p, { stashed("big", 5000), stashed("small", 1) }) == true, "arrives")
	expect(
		store.plan(p, { { op = "merge", instanceId = "small", intoInstanceId = "big" } }) == nil,
		"no growth"
	)
	local unknown = stashed("x", 1)
	unknown.itemId = "Ghost"
	expect(select(3, bulk.apply(p, { unknown })) == "unknown-item", "still a known item")
end)

return cases
