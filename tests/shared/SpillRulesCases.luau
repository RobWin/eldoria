--!strict
-- G2b-2b-3a: pure SpillRules (fake RNG, fake spawn that fails at random, 64-entry cap) plus source
-- guards for the spill wiring in EldoriaServer. Subject: { rules, core, read, listAll }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local SPILL = "src/shared/Eldoria/SpillRules.luau"

local function check(condition: any, message: string?)
	if not condition then
		error(message or "assertion failed", 2)
	end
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

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local function slice(text: string, startNeedle: string, endNeedle: string): string
	local a = find(text, startNeedle)
	check(a, "missing: " .. startNeedle)
	local b = find(text, endNeedle, a :: number)
	check(b, "missing end after: " .. startNeedle)
	return string.sub(text, a :: number, (b :: number) + #endNeedle - 1)
end

local function occurrences(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local found = find(text, needle, at)
		if not found then
			return n
		end
		n += 1
		at = found + #needle
	end
end

local function known(id: string): boolean
	return string.sub(id, 1, 5) == "item_"
end

local cases: { Case } = {
	{
		name = "spill: remainder clamps placed and rejects invalid counts",
		run = function(s)
			local r = s.rules
			check(r.remainder(5, 3) == 2)
			check(r.remainder(5, 0) == 5)
			check(r.remainder(5, 9) == 0, "over-placement clamps")
			check(r.remainder(5, -2) == 5, "negative placed counts as 0")
			check(r.remainder(5, 0 / 0) == 5, "NaN placed counts as 0")
			check(r.remainder(5, 2.7) == 3, "placed floors")
			check(r.remainder(0, 0) == 0 and r.remainder(-3, 0) == 0 and r.remainder(0 / 0, 0) == 0)
			check(r.remainder(math.huge, 1) == 0, "infinite count is invalid")
		end,
	},
	{
		name = "spill: fromMissing, fromOverflow and merge build merged baskets",
		run = function(s)
			local r = s.rules
			local missingInput: { any } = {
				{ item = "item_a", count = 2 },
				{ item = "item_a", count = 3 },
				{ item = "item_b", count = 0 },
				{ item = 7, count = 1 },
				{ item = "", count = 1 },
				"junk",
				{ item = "item_c", count = 1.9 },
			}
			local m = r.fromMissing(missingInput)
			check(m.item_a == 5 and m.item_c == 1 and count(m) == 2, "missing merged and cleaned")
			check(next(r.fromMissing(nil)) == nil and next(r.fromMissing("x")) == nil)
			local overflowInput: { any } = {
				{ itemId = "item_a", qty = 4, reason = "no-room" },
				{ itemId = "Ghost", qty = 2, reason = "unknown-item" },
				{ itemId = "item_a", qty = 1, reason = "load-refused" },
				{ itemId = "item_d", qty = 0 / 0 },
			}
			local o = r.fromOverflow(overflowInput)
			check(
				o.item_a == 5 and o.Ghost == 2 and count(o) == 2,
				"overflow merged, unknown kept for report"
			)
			local a = { item_a = 1 }
			local merged = r.merge(a, { item_a = 2, item_b = 1 })
			check(merged.item_a == 3 and merged.item_b == 1 and a.item_a == 1, "merge does not mutate")
		end,
	},
	{
		name = "spill: filterKnown reports unknown ids (and erroring checks) instead of dropping them",
		run = function(s)
			local r = s.rules
			local kept, unknown = r.filterKnown({ item_a = 2, Ghost = 3, Boom = 1 }, function(id)
				if id == "Boom" then
					error("lookup failed")
				end
				return known(id)
			end)
			check(kept.item_a == 2 and count(kept) == 1, "known kept")
			check(unknown.Ghost == 3 and unknown.Boom == 1 and count(unknown) == 2, "unknown reported")
		end,
	},
	{
		name = "spill: chunk splits at 64 entries in sorted id order",
		run = function(s)
			local r = s.rules
			check(r.MAX_ENTRIES == 64 and r.MAX_ENTRIES == s.core.MAX_ENTRIES, "cap matches GroundBagCore")
			local big = {}
			for i = 1, 150 do
				big[string.format("item_%03d", i)] = i
			end
			local chunks = r.chunk(big)
			check(#chunks == 3, "three chunks")
			check(count(chunks[1]) == 64 and count(chunks[2]) == 64 and count(chunks[3]) == 22)
			check(chunks[1].item_001 == 1 and chunks[1].item_064 == 64 and chunks[2].item_065 == 65)
			local total = 0
			for _, c in chunks do
				total += sum(c)
			end
			check(total == sum(big), "nothing lost by chunking")
			check(#r.chunk({}) == 0 and #r.chunk(nil) == 0, "empty yields no chunk")
			check(#r.chunk({ item_a = 1, item_b = 1, item_c = 1 }, 2) == 2, "custom limit")
		end,
	},
	{
		name = "spill: queue enqueue merges, take and drop empty it, keys are independent",
		run = function(s)
			local r = s.rules
			local q = r.newQueue()
			local a, b = {}, {}
			r.enqueue(q, a, { item_x = 2 })
			r.enqueue(q, a, { item_x = 1, item_y = 4 })
			r.enqueue(q, a, {})
			r.enqueue(q, b, { item_z = 1 })
			r.enqueue(q, nil, { item_z = 1 })
			local got = r.take(q, a)
			check(got.item_x == 3 and got.item_y == 4, "merged queue")
			check(next(r.take(q, a)) == nil, "take empties")
			local dropped = r.drop(q, b)
			check(dropped.item_z == 1 and q[b] == nil, "drop returns the lost basket")
			check(next(r.drop(q, b)) == nil and next(q) == nil, "queue empty")
			r.enqueue(q, a, { item_x = 0 })
			check(q[a] == nil, "empty basket creates no entry")
		end,
	},
	{
		name = "spill: queue is bounded per player; ids beyond the cap are returned as reportedLost (G2b-2b-3b)",
		run = function(s)
			local r = s.rules
			check(r.MAX_QUEUE_ENTRIES == 256, "cap is four full bags")
			local q = r.newQueue()
			local p = {}
			local first: { [string]: number } = {}
			for i = 1, 250 do
				first[string.format("item_%03d", i)] = 1
			end
			check(next(r.enqueue(q, p, first)) == nil, "under the cap nothing is lost")
			local second: { [string]: number } = { item_001 = 4 }
			for i = 251, 270 do
				second[string.format("item_%03d", i)] = 2
			end
			local lost = r.enqueue(q, p, second)
			check(count(q[p]) == 256, "queue holds exactly the cap")
			check(q[p].item_001 == 5, "an already queued id still adds up")
			check(q[p].item_256 == 2 and q[p].item_257 == nil, "new ids enter in sorted order")
			check(count(lost) == 14 and lost.item_257 == 2 and lost.item_270 == 2, "the rest is reportedLost")
			check(sum(q[p]) + sum(lost) == 250 + 4 + 40, "queue + reportedLost == input")
			local nilKey = r.enqueue(q, nil, { item_x = 3 })
			check(nilKey.item_x == 3, "a nil key returns the basket as lost")
			-- repeated refused flushes cannot grow the queue beyond the cap
			for round = 1, 20 do
				local more: { [string]: number } = {}
				for i = 1, 64 do
					more["z_" .. round .. "_" .. i] = 1
				end
				r.enqueue(q, p, more)
				check(count(q[p]) <= r.MAX_QUEUE_ENTRIES, "queue bounded")
			end
		end,
	},
	{
		name = "spill: a refused spill chunk (only death bodies at the bag cap) is re-queued, not lost",
		run = function(s)
			local r = s.rules
			local c = s.core
			-- a fake world at the 40-bag cap filled with death bodies, spawn driven by planEviction
			local live: { any } = {}
			for i = 1, c.MAX_BAGS do
				table.insert(live, { id = i, createdAt = i, kind = "death" })
			end
			local nextId = 100
			local inBags = 0
			local function spawn(chunk: { [string]: number }): (boolean, { [string]: number })
				local evict = c.planEviction(live, { id = nextId, createdAt = 1000, kind = "spill" })
				if evict == nil then
					return false, {}
				end
				nextId += 1
				inBags += sum(chunk)
				return true, {}
			end
			local q = r.newQueue()
			local p = {}
			local basket = { item_a = 3, item_b = 2 }
			local res = r.flush(basket, known, spawn)
			check(#res.bags == 0 and inBags == 0, "nothing spawned, no death body evicted")
			check(#live == c.MAX_BAGS, "all death bodies still there")
			check(res.requeue.item_a == 3 and res.requeue.item_b == 2, "the refused chunk is re-queued")
			check(next(r.enqueue(q, p, res.requeue)) == nil, "re-queued within the cap")
			-- a death body expires: the next flush (CharacterAdded) spawns the queued bag
			table.remove(live, 1)
			local res2 = r.flush(r.take(q, p), known, spawn)
			check(#res2.bags == 1 and inBags == 5 and next(res2.requeue) == nil, "spawned later, conserved")
		end,
	},
	{
		name = "spill: flush re-queues failed spawns and cut entries, reports unknown ids",
		run = function(s)
			local r = s.rules
			local basket: { [string]: number } = { Ghost = 2 }
			for i = 1, 130 do
				basket[string.format("item_%03d", i)] = 1
			end
			local calls = 0
			local result = r.flush(basket, known, function(chunk)
				calls += 1
				check(count(chunk) <= 64, "chunk within the cap")
				if calls == 2 then
					return false, {}
				elseif calls == 3 then
					error("spawn exploded")
				end
				return true, { item_001 = 1, notInChunk = 5 }
			end)
			check(calls == 3, "one spawn per chunk")
			check(#result.bags == 1 and count(result.bags[1]) == 63, "first chunk spawned minus the cut")
			check(result.requeue.item_001 == 1, "cut entry re-queued")
			check(result.requeue.notInChunk == nil, "cut cannot invent entries")
			check(count(result.requeue) == 1 + 64 + 2, "failed and erroring chunks re-queued")
			check(result.unknown.Ghost == 2 and count(result.unknown) == 1, "unknown reported")
		end,
	},
	{
		name = "spill: property, input = placed + bags + queue + reportedLost over 300 seeds",
		run = function(s)
			local r = s.rules
			for seed = 1, 300 do
				local rng = newRng(seed)
				local queue = r.newQueue()
				local player = {}
				local input: { [string]: number } = {}
				local placed: { [string]: number } = {}
				local inBags: { [string]: number } = {}
				local lost: { [string]: number } = {}
				local function add(t: { [string]: number }, id: string, n: number)
					if n > 0 then
						t[id] = (t[id] or 0) + n
					end
				end
				local capacity = rng(40) - 1
				local failRate = rng(4) -- 1 = always fails ... 4 = fails 1 in 4
				local function spawn(chunk: { [string]: number }): (boolean, { [string]: number })
					check(count(chunk) <= r.MAX_ENTRIES, "bag over the 64-entry cap")
					if rng(failRate + 1) == 1 then
						return false, {}
					end
					local cut: { [string]: number } = {}
					if rng(5) == 1 then
						for id, n in chunk do
							cut[id] = n
							break
						end
					end
					for id, n in chunk do
						add(inBags, id, n - (cut[id] or 0))
					end
					return true, cut
				end
				local function flush(basket: { [string]: number })
					local res = r.flush(basket, known, spawn)
					for id, n in res.unknown do
						add(lost, id, n)
					end
					for id, n in r.enqueue(queue, player, res.requeue) do
						add(lost, id, n)
					end
				end
				for _ = 1, rng(8) do
					-- one loss event: enemy loot, quest missing or load list
					local source = rng(3)
					local basket: { [string]: number } = {}
					if source == 1 then
						local id = if rng(6) == 1 then "Ghost" .. rng(3) else "item_" .. rng(90)
						local n = rng(9)
						add(input, id, n)
						local p = if known(id) then math.min(n, capacity) else 0
						capacity -= p
						add(placed, id, p)
						basket[id] = r.remainder(n, p)
					elseif source == 2 then
						local missing = {}
						for _ = 1, rng(5) do
							local id = "item_" .. rng(90)
							local n = rng(4)
							add(input, id, n)
							table.insert(missing, { item = id, count = n })
						end
						basket = r.fromMissing(missing)
					else
						local list = {}
						for _ = 1, rng(100) do
							local id = if rng(10) == 1 then "Ghost" .. rng(3) else "item_" .. rng(120)
							local n = rng(3)
							add(input, id, n)
							table.insert(list, { itemId = id, qty = n, reason = "no-room" })
						end
						basket = r.fromOverflow(list)
					end
					-- either the player has a live root (flush with the queue) or the loss is queued
					if rng(2) == 1 then
						flush(r.merge(r.take(queue, player), basket))
					else
						for id, n in r.enqueue(queue, player, basket) do
							add(lost, id, n)
						end
					end
				end
				-- the session ends: either a last flush or the player leaves and the queue is dropped
				if rng(2) == 1 then
					flush(r.take(queue, player))
				end
				local remaining = r.drop(queue, player)
				for id, n in remaining do
					add(lost, id, n)
				end
				local ids: { [string]: boolean } = {}
				for _, t in { input, placed, inBags, lost } do
					for id in t do
						ids[id] = true
					end
				end
				for id in ids do
					local out = (placed[id] or 0) + (inBags[id] or 0) + (lost[id] or 0)
					check(
						(input[id] or 0) == out,
						"seed " .. seed .. " id " .. id .. ": input " .. tostring(input[id]) .. " ~= " .. out
					)
				end
				check(next(queue) == nil, "queue empty after the drop")
			end
		end,
	},
	{
		name = "spill guard: SpillRules is pure",
		run = function(s)
			local text = s.read(SPILL)
			for _, needle in ipairs({
				"GetService",
				"game:",
				"Instance",
				"Vector3",
				"workspace",
				"require(",
				"math.random",
				"os.clock",
				"task.",
			}) do
				check(not find(text, needle), "SpillRules mentions " .. needle)
			end
		end,
	},
	{
		name = "spill guard: overflow only in the load path, no Trade/LootBags require, no split/move",
		run = function(s)
			local server = s.read(SERVER)
			local port = s.read(PORT)
			-- EldoriaServer: every mention of overflow is inside replaceInventory (and its comment).
			local loadPath = slice(server, "-- Every Port.replace goes through here", "\nend\n")
			check(find(loadPath, "SurvivorCorePort.takeLoadOverflow, player"), "takeLoadOverflow in replace")
			local lower = string.lower(server)
			check(
				occurrences(lower, "overflow") == occurrences(string.lower(loadPath), "overflow"),
				"EldoriaServer mentions overflow outside replaceInventory"
			)
			-- Port: only the load body, takeLoadOverflow and their comments.
			local replaceBody = slice(port, "-- The load path (G2b-2b-1)", "\nend\n")
			local rest = slice(port, "-- What the last load could not place", "local loadRests")
				.. slice(port, "-- { overflow, quarantine } of the last load", "\nend\n")
			local take = slice(port, "-- Returns the load overflow of the last Port.replace", "\nend\n")
			check(
				occurrences(string.lower(port), "overflow")
					== occurrences(string.lower(replaceBody), "overflow")
						+ occurrences(string.lower(take), "overflow")
						+ occurrences(string.lower(rest), "overflow"),
				"the Port mentions overflow outside its load code"
			)
			for _, path in ipairs(s.listAll("src/server")) do
				local text = s.read(path)
				-- EldoriaHotbar's QuickSelect hotbar-slot overflow and Telemetry's counter-sum overflow
				-- are unrelated to items; stash.overflow in CampRecord and CampOps is the unwired v1 stash flag.
				if
					path ~= SERVER
					and path ~= PORT
					and not find(path, "EldoriaHotbar")
					and not find(path, "Telemetry.luau")
					and path ~= "src/server/CampRecord.luau"
					and path ~= "src/server/CampOps.luau"
				then
					check(not find(string.lower(text), "overflow"), path .. " mentions overflow")
				end
				for line in string.gmatch(text, "[^\n]+") do
					if find(line, "require(") then
						check(
							not find(line, "Trade") and not find(line, "LootBags"),
							path .. " requires " .. line
						)
					end
				end
				check(
					not find(text, "Inventory.split") and not find(text, "Inventory.move"),
					path .. " split/move"
				)
			end
			check(occurrences(port, "Port.add(") == 2, "Port.add( still exactly twice in the Port")
		end,
	},
	{
		name = "spill guard: forward declaration, wiring order, queue dropped on leave, starter not spilled",
		run = function(s)
			local server = s.read(SERVER)
			local decl = find(server, "local spillLoss")
			local first = find(server, "spillLoss")
			check(decl and first == decl + #"local ", "spillLoss is forward-declared before its first use")
			local bags = find(server, "local groundBags = GroundBagService.new(")
			local assign = find(server, "spillLoss = function(")
			check(
				bags and assign and assign > bags and assign > (decl :: number),
				"assigned after groundBags"
			)
			check(occurrences(server, "spillLoss = function(") == 1, "assigned once")
			-- callers before the assignment go through queueOrSpill (queue while nil)
			local qos = slice(server, "local function queueOrSpill(", "\nend\n")
			check(
				find(qos, "if spillLoss ~= nil then") and find(qos, "queueLoss(player, basket)"),
				"nil queues"
			)
			check(find(qos, "pcall("), "spill failures are contained")
			-- enemy loot: addUpTo, spill at the enemy, all before the 3 s Destroy
			local died = slice(server, "humanoid.Died:Connect(function()", "model:Destroy()")
			local rolled =
				find(died, "local count = EnemyRankLoot.rollCount(min, max, math.random(), lootRank)")
			local addUpTo = find(died, "SurvivorCorePort.addUpTo(killer, lootId, count)")
			local spill = find(died, "queueOrSpill(killer, { [lootId] = rest }, origin, model)")
			local delay = find(died, "task.delay(3")
			local origin = find(died, "local origin = root.Position")
			check(addUpTo and spill and delay and origin, "enemy loot steps present")
			check(rolled and rolled < (addUpTo :: number), "one count roll before the grant")
			check(origin < (addUpTo :: number) and addUpTo < (spill :: number) and spill < (delay :: number))
			check(find(died, "pcall(function()"), "loot wrapped in pcall")
			-- G2b-2b-3b ordering: the remainder is spilled BEFORE the sync and the notifies
			local syncAt = find(died, "syncInventory(killer)")
			local lootedAt = find(died, 'notify(killer, "Looted "')
			local fullAt = find(died, "notifyFull(killer)")
			check(syncAt and lootedAt and fullAt, "enemy loot sync/notify present")
			check(
				spill < (syncAt :: number) and spill < (lootedAt :: number) and spill < (fullAt :: number),
				"enemy loot: spill before sync/notify"
			)
			-- quest: payout.missing spilled through queueOrSpill
			local quest =
				slice(server, "SurvivorCorePort.startQuests(function(player, questId, payout)", "end)")
			check(find(quest, "SpillRules.fromMissing("), "quest missing spilled")
			-- load path: taken every replace, unconditionally
			local replace = slice(server, "local function replaceInventory(", "\nend\n")
			local takeAt = find(replace, "pcall(SurvivorCorePort.takeLoadOverflow, player)")
			local starterIf = find(replace, "if starterKitGranted[player.UserId] then")
			check(takeAt and starterIf and takeAt < starterIf, "taken before (not inside) the starter branch")
			check(find(replace, "queueOrSpill(player, SpillRules.fromOverflow("), "load list spilled")
			-- G2b-2b-3b ordering: take, then spill/queue, then top-up and sync
			local spillAt = find(replace, "queueOrSpill(player, SpillRules.fromOverflow(")
			local topUpAt = find(replace, "topUpStarterKit(player)")
			local syncAt2 = find(replace, "syncInventory(player, true)")
			check(spillAt and topUpAt and syncAt2, "replace steps present")
			check(
				(takeAt :: number) < (spillAt :: number)
					and (spillAt :: number) < (topUpAt :: number)
					and (spillAt :: number) < (syncAt2 :: number),
				"load overflow spilled before top-up and sync"
			)
			-- starter top-up refusals are not spilled
			local topUp = slice(server, "local function topUpStarterKit(player)", "\nend\n")
			check(not find(topUp, "pill"), "starter top-up is never spilled")
			-- CharacterAdded flush inside hookDeath
			local hook = slice(server, "local function hookDeath(player, character)", "\nend\n")
			check(find(hook, 'character:WaitForChild("HumanoidRootPart", 10)'), "waits for the root")
			check(find(hook, "queueOrSpill(player, {}, nil, nil)"), "flushes the queue")
			-- PlayerRemoving drops the queue with a warning
			local leave =
				slice(server, "Players.PlayerRemoving:Connect(function(player)\n\tinventories", "\nend)")
			local dropAt = find(leave, "SpillRules.drop(spillQueue, player)")
			local warnAt = dropAt and find(leave, "warn(", dropAt)
			check(dropAt and warnAt, "queue dropped with a warning on leave")
			-- the spill bag kind
			check(find(server, 'groundBags:spawnBag(position, chunk, "spill", player.UserId)'), "spill kind")
		end,
	},
}

return cases
