--!strict
-- Tests for src/shared/Eldoria/GroundBagCore.luau (L7b-1, ADR 0021). Subject:
-- { core, read, list } where read/list are file helpers for the source guards.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string?)
	assert(condition, message or "assertion failed")
end

local function newRng(seed: number): (number) -> number
	local state = seed % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return state % n + 1
	end
end

local function sum(basket: { [string]: number }): number
	local total = 0
	for _, n in basket do
		total += n
	end
	return total
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function functionText(text: string, header: string): string
	local startAt = string.find(text, header, 1, true)
	if not startAt then
		error("missing " .. header)
	end
	local endAt = string.find(text, "\nend\n", startAt, true)
	if not endAt then
		error("unterminated " .. header)
	end
	return string.sub(text, startAt, endAt + 4)
end

local cases: { Case } = {
	{
		name = "GroundBag: constants",
		run = function(s)
			local c = s.core
			check(c.MAX_BAGS == 40 and c.MAX_ENTRIES == 64)
			check(c.TTL_DEATH == 300 and c.TTL_DROP == 120 and c.TTL_SPILL == 120)
			check(c.ttlFor("death") == 300 and c.ttlFor("drop") == 120 and c.ttlFor("spill") == 120)
			check(c.ttlFor("bogus") == 120 and c.ttlFor(nil) == 120)
		end,
	},
	{
		name = "GroundBag: normalize edge cases",
		run = function(s)
			local c = s.core
			local n = c.normalize({
				a = 3.9,
				b = 0,
				c = -2,
				d = 0 / 0,
				e = math.huge,
				f = -math.huge,
				g = "5",
				h = 0.5,
				[1] = 4,
				ok = 2,
			})
			check(n.a == 3 and n.ok == 2, "floors counts")
			check(count(n) == 2, "everything else dropped")
			local known = c.normalize({ a = 1, b = 2 }, function(id)
				return id == "a"
			end)
			check(known.a == 1 and known.b == nil)
			local throwing = c.normalize({ a = 1 }, function()
				error("boom")
			end)
			check(next(throwing) == nil, "throwing isKnown counts as unknown")
			check(next((c.normalize(nil))) == nil and next((c.normalize(5))) == nil)
			local big = {}
			for i = 1, 100 do
				big[string.format("item%03d", i)] = i
			end
			local capped, rest = c.normalize(big)
			check(count(capped) == 64 and count(rest) == 36)
			check(capped.item001 == 1 and capped.item064 == 64 and capped.item065 == nil)
			check(rest.item065 == 65 and rest.item100 == 100, "cut entries are returned")
		end,
	},
	{
		name = "GroundBag: merge sums and caps",
		run = function(s)
			local c = s.core
			local m = c.merge({ a = 1, b = 2.7 }, { b = 3, c = 4, z = -1 })
			check(m.a == 1 and m.b == 5 and m.c == 4 and m.z == nil)
			local a, b = {}, {}
			for i = 1, 40 do
				a[string.format("a%03d", i)] = 1
				b[string.format("b%03d", i)] = 2
			end
			local merged, rest = c.merge(a, b)
			check(count(merged) == 64 and count(rest) == 16)
			check(sum(merged) + sum(rest) == 40 + 80, "merge conserves with its rest")
		end,
	},
	{
		name = "GroundBag: pickup full, partial, all",
		run = function(s)
			local c = s.core
			local before = { sword = 1, coin = 10 }
			local full = c.applyPickup(before, function()
				return 0
			end)
			check(next(full.taken) == nil and full.remainder.sword == 1 and full.remainder.coin == 10)
			check(full.emptied == false, "full inventory: bag keeps everything")
			local partial = c.applyPickup(before, function(id)
				if id == "coin" then
					return 4
				end
				return 0
			end)
			check(partial.taken.coin == 4 and partial.remainder.coin == 6 and partial.remainder.sword == 1)
			check(partial.emptied == false)
			local all = c.applyPickup(before, function(_, n)
				return n
			end)
			check(all.emptied and next(all.remainder) == nil and all.taken.coin == 10)
			check(before.coin == 10, "input is not mutated")
		end,
	},
	{
		name = "GroundBag: pickup distrusts grantFn",
		run = function(s)
			local c = s.core
			local function run(fn: (string, number) -> any)
				local r = c.applyPickup({ a = 5 }, fn)
				check((r.taken.a or 0) + (r.remainder.a or 0) == 5, "conserved")
				return r
			end
			check(run(function()
				return 99
			end).taken.a == 5, "more than asked is clamped")
			check(run(function()
				return -3
			end).remainder.a == 5)
			check(run(function()
				return 0 / 0
			end).remainder.a == 5)
			check(run(function()
				return math.huge
			end).remainder.a == 5)
			check(run(function()
				return "3"
			end).remainder.a == 5)
			check(run(function()
				error("boom")
			end).remainder.a == 5)
			check(run(function()
				return 2.9
			end).taken.a == 2)
		end,
	},
	{
		name = "GroundBag: pickup order is deterministic by id",
		run = function(s)
			local order: { string } = {}
			s.core.applyPickup({ zeta = 1, alpha = 1, mid = 1, beta = 1 }, function(id)
				table.insert(order, id)
				return 1
			end)
			check(table.concat(order, ",") == "alpha,beta,mid,zeta")
		end,
	},
	{
		name = "GroundBag: eviction cap and ties",
		run = function(s)
			local c = s.core
			local bags = {}
			for i = 1, 39 do
				table.insert(bags, { id = i, createdAt = 100 + i })
			end
			check(#c.planEviction(bags, { id = 99, createdAt = 500 }) == 0, "40th bag fits")
			table.insert(bags, { id = 40, createdAt = 140 })
			local ev = c.planEviction(bags, { id = 99, createdAt = 500 })
			check(#ev == 1 and ev[1] == 1, "41st bag evicts the oldest")
			-- ties on createdAt: smaller id first; two over the cap evict two
			local tied = {}
			for i = 1, 41 do
				table.insert(tied, { id = 42 - i, createdAt = 10 })
			end
			local ev2 = c.planEviction(tied, { id = 100, createdAt = 11 })
			check(#ev2 == 2 and ev2[1] == 1 and ev2[2] == 2, "ties break by id")
			-- replacing an existing id does not count as an addition
			check(#c.planEviction(bags, { id = 7, createdAt = 500 }) == 0)
			check(#c.planEviction(nil, { id = 1 }) == 0)
			-- the input order does not matter
			local reversed = {}
			for i = #bags, 1, -1 do
				table.insert(reversed, bags[i])
			end
			check(c.planEviction(reversed, { id = 99 })[1] == 1)
		end,
	},
	{
		name = "GroundBag: expiry per kind",
		run = function(s)
			local c = s.core
			check(not c.isExpired({ kind = "death", createdAt = 0 }, 299))
			check(c.isExpired({ kind = "death", createdAt = 0 }, 300))
			check(not c.isExpired({ kind = "drop", createdAt = 0 }, 119))
			check(c.isExpired({ kind = "drop", createdAt = 0 }, 120))
			check(not c.isExpired({ kind = "spill", createdAt = 10 }, 129))
			check(c.isExpired({ kind = "spill", createdAt = 10 }, 130))
			check(c.isExpired({ kind = "unknown", createdAt = 0 }, 120))
			check(c.isExpired({ kind = "death" }, 1), "invalid bag is cleaned up")
			check(c.isExpired(nil, 1))
			check(not c.isExpired({ kind = "death", createdAt = 0 }, 0 / 0), "invalid now never expires")
		end,
	},
	{
		name = "GroundBag: buildDeathBasket keeps only positive removals",
		run = function(s)
			local b = (s.core.buildDeathBasket({ a = 2, b = 0, c = -1, d = 1.5, e = 0 / 0 }))
			check(b.a == 2 and b.d == 1 and count(b) == 2)
			local emptyBasket = s.core.buildDeathBasket(nil)
			check(next(emptyBasket) == nil)
		end,
	},
	{
		name = "GroundBag: buildDeathBasket returns the cap remainder",
		run = function(s)
			local many = {}
			for i = 1, 66 do
				many[string.format("m%03d", i)] = i
			end
			local kept, rest = s.core.buildDeathBasket(many)
			check(count(kept) == 64 and count(rest) == 2, "cap split")
			check(rest.m065 == 65 and rest.m066 == 66, "largest ids are the remainder")
			check(sum(kept) + sum(rest) == sum(many), "nothing lost")
		end,
	},
	{
		name = "GroundBag: drainWithRemove with failing removals",
		run = function(s)
			local c = s.core
			local ledger = { sword = 1, coin = 10, gem = 3, rock = 7 }
			local before = sum(ledger)
			local calls = {}
			local removed = c.drainWithRemove(ledger, function(id, n)
				table.insert(calls, id)
				if id == "gem" then
					return false
				end
				if id == "rock" then
					error("boom")
				end
				if (ledger[id] or 0) < n then
					return false
				end
				ledger[id] -= n
				return true
			end)
			check(table.concat(calls, ",") == "coin,gem,rock,sword", "deterministic order")
			check(removed.coin == 10 and removed.sword == 1 and removed.gem == nil and removed.rock == nil)
			check(sum(ledger) + sum(removed) == before, "ledger conserved")
			check(next(c.drainWithRemove(nil, function()
				return true
			end)) == nil)
			local many = {}
			for i = 1, 70 do
				many[string.format("m%03d", i)] = 1
			end
			local drained = c.drainWithRemove(many, function()
				return true
			end)
			check(count(drained) == 64, "never drains more than a bag can hold")
		end,
	},
	{
		name = "GroundBag: property, conservation over 200 seeded cases",
		run = function(s)
			local c = s.core
			for seed = 1, 200 do
				local rng = newRng(seed)
				local basket: { [string]: number } = {}
				for _ = 1, rng(12) do
					basket["item" .. rng(20)] = rng(30)
				end
				local capacity = rng(60) - 1
				local used = 0
				local inventory: { [string]: number } = {}
				local r = c.applyPickup(basket, function(id, n)
					local g = math.min(n, math.max(0, capacity - used))
					used += g
					inventory[id] = (inventory[id] or 0) + g
					return g
				end)
				for id, n in basket do
					check((r.taken[id] or 0) + (r.remainder[id] or 0) == n, "per item conservation")
					check((inventory[id] or 0) == (r.taken[id] or 0))
				end
				check(sum(r.taken) + sum(r.remainder) == sum(basket))
				check(sum(r.taken) <= capacity)
				check(r.emptied == (next(r.remainder) == nil))
				-- drain: some removals fail, the ledger total is conserved
				local ledger: { [string]: number } = table.clone(basket)
				local total = sum(ledger)
				local removed = c.drainWithRemove(ledger, function(id, n)
					if rng(3) == 1 then
						return false
					end
					ledger[id] -= n
					return true
				end)
				check(sum(ledger) + sum(removed) == total, "drain conserves")
			end
		end,
	},
	{
		name = "GroundBag: source guards",
		run = function(s)
			local core = s.read("src/shared/Eldoria/GroundBagCore.luau")
			for _, needle in ipairs({
				"GetService",
				"game:",
				"Instance",
				"Vector3",
				"CFrame",
				"Players",
				"ReplicatedStorage",
				"DataStore",
				"Remote",
				"Port.add(",
			}) do
				check(not string.find(core, needle, 1, true), "GroundBagCore mentions " .. needle)
			end
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local fn = functionText(port, "function Port.addUpTo(")
			for _, needle in ipairs({ "overflow", "grant(", "Port.add(", "ledgerOf" }) do
				check(not string.find(fn, needle, 1, true), "Port.addUpTo mentions " .. needle)
			end
			check(string.find(fn, "Inventory.addUpTo", 1, true), "wraps vendor addUpTo")
			local drain = functionText(port, "function Port.drainForDeath(")
			for _, needle in ipairs({ "overflow", "grant(", "Port.add(" }) do
				check(not string.find(drain, needle, 1, true), "Port.drainForDeath mentions " .. needle)
			end
			check(string.find(drain, "Port.remove", 1, true) and string.find(drain, "deathDrop", 1, true))
			check(string.find(drain, "Adapter.STARTER_TOOLS", 1, true), "nil starters default")
			check(string.find(drain, "isValidId", 1, true), "equippedIds validated")
			local first = string.find(fn, "getQty", 1, true)
			check(
				first ~= nil and string.find(fn, "getQty", (first :: number) + 1, true) ~= nil,
				"addUpTo reads getQty before and after"
			)
			check(string.find(fn, "isValidId", 1, true), "addUpTo refuses invalid ids")
			-- no GroundBag source file calls the Port grant path; no persistence write calls anywhere in src
			for _, path in ipairs(s.list("src")) do
				local name = string.match(path, "([^/\\]+)$") or path
				local text = s.read(path)
				if string.sub(name, 1, 9) == "GroundBag" then
					check(not string.find(text, "Port.add(", 1, true), name .. " calls Port.add")
				end
				for _, banned in ipairs({ "SetAsync", "UpdateAsync", "RemoveAsync" }) do
					check(not string.find(text, banned, 1, true), name .. " mentions " .. banned)
				end
			end
			check(not string.find(port, "root.systems.LootBags", 1, true), "LootBags never booted")
		end,
	},
}

return cases
