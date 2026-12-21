--!strict
-- Tests for slice G3a (server-side grid commands, no remote): InventoryGate.revision / layout / view /
-- stackOf, GridOwner.removeFrom, the pinned vendor remove, InventoryGrants.dropStack /
-- restoreDropped and source guards on the Port. Subject: { gate, owner, grid, grants, protocol,
-- items, newVendor, read }. Real modules, real vendor Inventory (fake Roblox environment).
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function ctxFor(s: any, gridInventory: any?, width: number?, height: number?): any
	local counter = 0
	return {
		gridOwner = s.owner,
		gridInventory = gridInventory or s.grid,
		defs = function(itemId: string)
			return s.items[itemId]
		end,
		newId = function(): string
			counter += 1
			return "g" .. counter
		end,
		width = width,
		height = height,
	}
end

-- Real vendor Inventory with a gate installed plus grants (starter = OldSword).
local function env(s: any, width: number?, height: number?): any
	local inv, newPlayer = s.newVendor()
	local gate = s.gate.new(ctxFor(s, nil, width, height))
	inv.setCapacityGate(gate)
	local grants = s.grants.new({
		inventory = inv,
		gate = gate,
		itemKnown = function(itemId: string): boolean
			return s.items[itemId] ~= nil
		end,
		isStarter = function(itemId: string): boolean
			return itemId == "OldSword" or itemId == "StoneAxe" or itemId == "StonePickaxe"
		end,
	})
	local p = newPlayer(64)
	return {
		inv = inv,
		gate = gate,
		grants = grants,
		p = p,
		consistent = function(): boolean
			local ok = gate.checkInvariant(p, function(id: string)
				return inv.getQty(p, id)
			end, { "Wood", "Bread", "OldSword", "WolfPelt" })
			return ok
		end,
	}
end

local function stacksOf(gate: any, p: any, itemId: string): { [string]: number }
	local out = {}
	for _, st in gate.view(p).stacks do
		if st.itemId == itemId then
			out[st.instanceId] = st.quantity
		end
	end
	return out
end

local function sameTotals(a: { [string]: number }, b: { [string]: number }): boolean
	for k, v in a do
		if b[k] ~= v then
			return false
		end
	end
	for k, v in b do
		if a[k] ~= v then
			return false
		end
	end
	return true
end

local function slice(text: string, startNeedle: string, endNeedle: string): string
	local at = string.find(text, startNeedle, 1, true)
	assert(at ~= nil, "missing " .. startNeedle)
	local stop = string.find(text, endNeedle, at :: number, true)
	assert(stop ~= nil, "missing end of " .. startNeedle)
	return string.sub(text, at :: number, stop :: number)
end

local cases: { Case } = {
	{
		name = "G3a revision: monotonic, bumped by add/remove/basket/layout/reset/restore, not by refusals",
		run = function(s)
			local e = env(s, 3, 2)
			local gate, inv, p = e.gate, e.inv, e.p
			expect(gate.revision(p) == 0, "fresh revision is 0")
			local last = 0
			local function bumped(label: string)
				local r = gate.revision(p)
				expect(r > last, label .. " must bump the revision (" .. last .. " -> " .. r .. ")")
				last = r
			end
			local function unchanged(label: string)
				expect(gate.revision(p) == last, label .. " must not bump the revision")
			end
			expect(inv.add(p, "Bread", 4), "add bread")
			bumped("vendor add")
			expect(inv.remove(p, "Bread", 1), "remove bread")
			bumped("vendor remove")
			expect(e.grants.addBasket(p, { Wood = 3 }), "basket")
			bumped("addBasket")
			expect(not inv.add(p, "WolfPelt", 5), "a 2x2 pelt does not fit")
			unchanged("refused add")
			expect(not inv.remove(p, "Bread", 99), "remove too many")
			unchanged("refused remove")
			local planned = gate.plan(p, { kind = "add", itemId = "Bread", n = 1 })
			expect(planned ~= nil, "plan")
			unchanged("plan")
			expect(inv.add(p, "Bread", 1), "add again")
			bumped("add after plan")
			local okStale = gate.commit(p, planned)
			expect(okStale == false, "stale commit refused")
			unchanged("stale commit")
			local view = gate.view(p)
			local id = view.stacks[1].instanceId
			local okLayout, code = gate.layout(p, { kind = "move", id = id, x = 9, y = 9, rot = 0 })
			expect(
				not okLayout and code == "no_room",
				"out of bounds move -> no_room, got " .. tostring(code)
			)
			unchanged("refused layout")
			local snap = gate.snapshot(p)
			gate.restore(p, snap)
			bumped("restore")
			inv.clearAll(p, { equipment = false })
			bumped("clearAll -> reset")
			gate.rebuild(p, { Bread = 2 })
			bumped("rebuild")
			expect(e.gate.revision({}) == 0, "another key is independent")
		end,
	},
	{
		name = "G3a GridOwner.removeFrom: pinned stack only, others untouched; plain remove still smallest first",
		run = function(s)
			local ctx = ctxFor(s)
			ctx.gridOwner = nil
			local state = s.owner.new(10, 6, ctx)
			local added, code
			state, added, code = s.owner.add(state, "Wood", 15)
			expect(added == 15, "15 added")
			expect(code == nil, "add 15 wood")
			local g1, g2 = state.grid.items.g1, state.grid.items.g2
			expect(g1 and g2 and g1.entry.quantity == 10 and g2.entry.quantity == 5, "two wood stacks 10 + 5")
			local after, removed, c2 = s.owner.removeFrom(state, "g1", 3)
			expect(c2 == nil and removed == 3, "pinned removal ok")
			expect(after.grid.items.g1.entry.quantity == 7, "g1 lost 3")
			expect(after.grid.items.g1.x == g1.x and after.grid.items.g1.y == g1.y, "g1 keeps its cell")
			expect(after.grid.items.g2 == g2, "g2 untouched (same placement)")
			local gone = s.owner.removeFrom(after, "g2", 5)
			expect(gone.grid.items.g2 == nil and gone.grid.items.g1.entry.quantity == 7, "g2 removed at 0")
			for _, bad in
				{
					{ id = "nope", n = 1, code = "unknown-instance" },
					{ id = "g1", n = 11, code = "insufficient" },
					{ id = "g1", n = 0, code = "bad-amount" },
					{ id = "g1", n = 1.5, code = "bad-amount" },
				} :: { any }
			do
				local same, n, why = s.owner.removeFrom(state, bad.id, bad.n)
				expect(
					same == state and n == 0 and why == bad.code,
					"removeFrom refuses with " .. tostring(bad.code) .. ", got " .. tostring(why)
				)
			end
			local plain = s.owner.remove(state, "Wood", 3)
			expect(
				plain.grid.items.g2.entry.quantity == 2 and plain.grid.items.g1.entry.quantity == 10,
				"plain remove takes the smallest stack first"
			)
		end,
	},
	{
		name = "G3a pinned vendor remove: Inventory.remove(..., instanceId) plans the gate's pinned remove",
		run = function(s)
			local e = env(s)
			expect(e.inv.add(e.p, "Wood", 15), "15 wood")
			local before = stacksOf(e.gate, e.p, "Wood")
			local ids = {}
			for id in before do
				table.insert(ids, id)
			end
			table.sort(ids)
			local big = if before[ids[1]] == 10 then ids[1] else ids[2]
			local small = if big == ids[1] then ids[2] else ids[1]
			expect(e.inv.remove(e.p, "Wood", 3, big), "pinned vendor remove")
			local now = stacksOf(e.gate, e.p, "Wood")
			expect(now[big] == 7 and now[small] == 5, "only the pinned stack shrank")
			expect(e.inv.getQty(e.p, "Wood") == 12 and e.consistent(), "count 12 and invariant")
			expect(not e.inv.remove(e.p, "Wood", 1, "unknown"), "unknown pinned id refused")
			expect(not e.inv.remove(e.p, "Bread", 1, big), "pinned id of another item refused")
			expect(e.inv.getQty(e.p, "Wood") == 12 and e.consistent(), "refusals changed nothing")
			expect(e.inv.remove(e.p, "Wood", 3), "plain remove still works")
			local plain = stacksOf(e.gate, e.p, "Wood")
			expect(plain[small] == 2 and plain[big] == 7, "plain remove takes the smallest first")
			local planned, code =
				e.gate.plan(e.p, { kind = "add", itemId = "Wood", n = 1, instanceId = big } :: any)
			expect(planned == nil and code == "bad-op", "instanceId on an add is a bad op")
		end,
	},
	{
		name = "G3a layout: move/rotate/merge/split keep totals; occupied -> no_room; split at x,y is atomic",
		run = function(s)
			local e = env(s)
			local gate, p = e.gate, e.p
			expect(e.inv.add(p, "Bread", 6) and e.inv.add(p, "Wood", 4), "seed")
			local totals = gate.totals(p)
			local bread = next(stacksOf(gate, p, "Bread")) :: string
			local wood = next(stacksOf(gate, p, "Wood")) :: string
			local function placement(id: string): any
				for _, st in gate.view(p).stacks do
					if st.instanceId == id then
						return st
					end
				end
				return nil
			end
			local woodAt = placement(wood)
			-- move to a free cell (0-based protocol coordinates)
			local ok, code = gate.layout(p, { kind = "move", id = bread, x = 9, y = 5, rot = 0 })
			expect(ok and code == nil, "move to free cell: " .. tostring(code))
			expect(placement(bread).x == 9 and placement(bread).y == 5, "bread at (9,5)")
			-- occupied target
			local snap, rev = gate.snapshot(p), gate.revision(p)
			ok, code = gate.layout(p, { kind = "move", id = bread, x = woodAt.x, y = woodAt.y, rot = 0 })
			expect(not ok and code == "no_room", "occupied -> no_room, got " .. tostring(code))
			expect(gate.snapshot(p) == snap and gate.revision(p) == rev, "refused move changed nothing")
			ok, code = gate.layout(p, { kind = "move", id = "zz", x = 0, y = 0, rot = 0 })
			expect(not ok and code == "not_found", "unknown id -> not_found")
			for _, bad in
				{
					{ kind = "move", id = bread, x = 0, y = 0, rot = 2 },
					{ kind = "move", id = bread, x = -1, y = 0, rot = 0 },
					{ kind = "split", id = bread, x = 0, y = 0, rot = 0, n = 0 },
					{ kind = "swap", id = bread },
					{ kind = "move", id = bread, x = 0.5, y = 0, rot = 0 },
				} :: { any }
			do
				local okBad, why = gate.layout(p, bad :: any)
				expect(
					not okBad and why == "bad_request",
					"malformed op -> bad_request, got " .. tostring(why)
				)
			end
			-- rotate in place (wood 1x2 -> 2x1)
			ok, code = gate.layout(p, { kind = "rotate", id = wood })
			expect(ok, "rotate: " .. tostring(code))
			expect(
				placement(wood).rotated and placement(wood).w == 2 and placement(wood).h == 1,
				"rotated footprint"
			)
			-- split 2 bread to (8,5): bread stays 4 at (9,5)
			ok, code = gate.layout(p, { kind = "split", id = bread, n = 2, x = 8, y = 5, rot = 0 })
			expect(ok, "split: " .. tostring(code))
			local breads = stacksOf(gate, p, "Bread")
			local newId
			for id, n in breads do
				if id ~= bread then
					newId = id
					expect(n == 2, "split part 2")
				end
			end
			expect(newId ~= nil and breads[bread] == 4, "two bread stacks 4 + 2")
			expect(placement(newId).x == 8 and placement(newId).y == 5, "split part at the chosen cell")
			-- split onto an occupied cell: atomic, nothing changes
			snap, rev = gate.snapshot(p), gate.revision(p)
			ok, code = gate.layout(p, { kind = "split", id = bread, n = 1, x = 8, y = 5, rot = 0 })
			expect(not ok and code == "no_room", "split onto occupied -> no_room, got " .. tostring(code))
			expect(gate.snapshot(p) == snap and gate.revision(p) == rev, "refused split changed nothing")
			-- merge the part back onto the bread cell
			ok, code = gate.layout(p, { kind = "merge", id = newId, x = 9, y = 5 })
			expect(ok, "merge: " .. tostring(code))
			expect(
				stacksOf(gate, p, "Bread")[bread] == 6 and stacksOf(gate, p, "Bread")[newId] == nil,
				"merged back"
			)
			ok, code = gate.layout(p, { kind = "merge", id = bread, x = 0, y = 4 })
			expect(
				not ok and code == "not_found",
				"merge onto an empty cell -> not_found, got " .. tostring(code)
			)
			ok, code =
				gate.layout(p, { kind = "merge", id = bread, x = placement(wood).x, y = placement(wood).y })
			expect(not ok and code == "not_allowed", "merge into another item -> not_allowed")
			expect(sameTotals(totals, gate.totals(p)) and e.consistent(), "totals unchanged by layout")
		end,
	},
	{
		name = "G3a layout fails closed when a grid op would change totals",
		run = function(s)
			local cheat = setmetatable({
				move = function(grid: any, id: string, x: number, y: number, rot: boolean?, ctx: any)
					local g, ok, code = s.grid.move(grid, id, x, y, rot, ctx)
					if ok then
						local items = table.clone(g.items)
						local p: any = table.clone(items[id])
						p.entry = table.clone(p.entry)
						p.entry.quantity += 1
						items[id] = p
						g = table.clone(g)
						g.items = items
					end
					return g, ok, code
				end,
			}, { __index = s.grid })
			local gate = s.gate.new(ctxFor(s, cheat))
			local key = {}
			gate.rebuild(key, { Bread = 3 })
			local snap, rev = gate.snapshot(key), gate.revision(key)
			local id = gate.view(key).stacks[1].instanceId
			local ok, code = gate.layout(key, { kind = "move", id = id, x = 5, y = 5, rot = 0 })
			expect(not ok and code == "unavailable", "totals change -> unavailable, got " .. tostring(code))
			expect(gate.snapshot(key) == snap and gate.revision(key) == rev, "nothing written")
			expect(gate.totals(key).Bread == 3, "bread still 3")
		end,
	},
	{
		name = "G3a view/snapshot: field whitelist (no extras) and rotated w,h passed through unswapped",
		run = function(s)
			local gate = s.gate.new(ctxFor(s))
			local key = {}
			local gctx = {
				defs = function(id: string)
					return s.items[id]
				end,
			}
			local grid = s.grid.new(10, 6)
			local okPlace
			grid, okPlace = s.grid.place(
				grid,
				{
					instanceId = "w1",
					itemId = "Wood",
					quantity = 3,
					secured = false,
					extra = "SECRET",
					wear = 7,
				} :: any,
				2,
				3,
				true,
				gctx
			)
			expect(okPlace, "place rotated wood with extras")
			local state = s.owner.fromGrid(grid, ctxFor(s))
			gate.restore(key, state)
			local view = gate.view(key)
			local msg = s.protocol.encodeSnapshot(gate.revision(key), view.width, view.height, view.stacks)
			local st = msg.stacks[1]
			expect(#msg.stacks == 1 and st.instanceId == "w1", "one stack")
			expect(st.x == 1 and st.y == 2, "0-based protocol cell")
			local placed = state.grid.items.w1
			expect(st.rotated == true and st.w == placed.w and st.h == placed.h, "w,h are the placement's")
			expect(st.w == 2 and st.h == 1, "effective footprint of a rotated 1x2 is 2x1 (no second swap)")
			local allowed = {
				instanceId = true,
				itemId = true,
				quantity = true,
				secured = true,
				x = true,
				y = true,
				rotated = true,
				w = true,
				h = true,
			}
			for k in st do
				expect(allowed[k], "snapshot stack leaks field " .. tostring(k))
			end
			for k in view.stacks[1] do
				expect(allowed[k], "view leaks field " .. tostring(k))
			end
			expect(msg.rev == gate.revision(key) and msg.w == 10 and msg.h == 6, "header")
			expect(s.protocol.validateServerMessage(msg) ~= nil, "client validator accepts it")
			local stack = gate.stackOf(key, "w1")
			expect(
				stack and stack.extras.extra == "SECRET" and stack.extras.wear == 7,
				"stackOf keeps extras (server side)"
			)
			expect(gate.stackOf(key, "nope") == nil, "unknown stack nil")
		end,
	},
	{
		name = "G3a dropStack: pinned stack only, starter refused, replay not_found, restoreDropped round-trip",
		run = function(s)
			local e = env(s)
			local gate, inv, p, grants = e.gate, e.inv, e.p, e.grants
			expect(inv.add(p, "Wood", 15) and inv.add(p, "Bread", 4) and inv.add(p, "OldSword", 1), "seed")
			local totals = gate.totals(p)
			local woods = stacksOf(gate, p, "Wood")
			local big, small
			for id, n in woods do
				if n == 10 then
					big = id
				else
					small = id
				end
			end
			local ok, code, basket = grants.dropStack(p, big)
			expect(ok and code == nil and basket, "drop whole stack: " .. tostring(code))
			expect(
				basket.itemId == "Wood" and basket.count == 10 and type(basket.extras) == "table",
				"basket"
			)
			expect(
				stacksOf(gate, p, "Wood")[small] == 5 and stacksOf(gate, p, "Wood")[big] == nil,
				"other stack untouched"
			)
			expect(
				inv.getQty(p, "Wood") == 5 and inv.getQty(p, "Bread") == 4 and inv.getQty(p, "OldSword") == 1,
				"other items untouched"
			)
			expect(e.consistent(), "invariant after drop")
			local rev = gate.revision(p)
			local again, why = grants.dropStack(p, big)
			expect(not again and why == "not_found", "replayed drop -> not_found")
			local over, whyOver = grants.dropStack(p, small, 6)
			expect(not over and whyOver == "not_found", "n > stack -> not_found")
			local bad, whyBad = grants.dropStack(p, small, 0)
			expect(not bad and whyBad == "bad_request", "n = 0 -> bad_request")
			local sword = next(stacksOf(gate, p, "OldSword")) :: string
			local starter, whyStarter = grants.dropStack(p, sword)
			expect(not starter and whyStarter == "not_allowed", "starter tool -> not_allowed")
			expect(gate.revision(p) == rev and inv.getQty(p, "OldSword") == 1, "refusals changed nothing")
			local part, _, partBasket = grants.dropStack(p, small, 2)
			expect(
				part and partBasket and partBasket.count == 2 and stacksOf(gate, p, "Wood")[small] == 3,
				"partial drop"
			)
			expect(grants.restoreDropped(p, basket) and grants.restoreDropped(p, partBasket), "restore both")
			expect(
				sameTotals(totals, gate.totals(p)) and inv.getQty(p, "Wood") == 15 and e.consistent(),
				"round-trip totals equal"
			)
		end,
	},
	{
		name = "G3a restoreDropped refuses 'full' all or nothing",
		run = function(s)
			local e = env(s, 2, 2)
			local gate, inv, p, grants = e.gate, e.inv, e.p, e.grants
			expect(inv.add(p, "WolfPelt", 5), "pelt fills 2x2")
			local pelt = next(stacksOf(gate, p, "WolfPelt")) :: string
			local ok, _, basket = grants.dropStack(p, pelt)
			expect(ok and basket and basket.count == 5, "dropped pelt")
			expect(inv.add(p, "Bread", 1), "bread takes one cell")
			local totals, rev = gate.totals(p), gate.revision(p)
			local back, code = grants.restoreDropped(p, basket)
			expect(not back and code == "full", "restore refused full, got " .. tostring(code))
			expect(
				sameTotals(totals, gate.totals(p)) and gate.revision(p) == rev and e.consistent(),
				"nothing changed"
			)
			local invalid, whyInvalid = grants.restoreDropped(p, { itemId = "Nope", count = 1 })
			expect(not invalid and whyInvalid == "invalid", "unknown item invalid")
		end,
	},
	{
		name = "G3a guards: Port add-call count stays 2, drop paths never yield, snapshot uses the whitelist",
		run = function(s)
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local needle = "Port." .. "add("
			local count, at = 0, 1
			while true do
				local found = string.find(port, needle, at, true)
				if found == nil then
					break
				end
				count += 1
				at = found + 1
			end
			expect(count == 2, "Port add-call count must stay 2, got " .. count)
			local grantsText = s.read("src/shared/Eldoria/InventoryGrants.luau")
			for _, body in
				{
					slice(port, "function Port.dropStack(", "\nend\n"),
					slice(port, "function Port.restoreDropped(", "\nend\n"),
					slice(port, "function Port.layout(", "\nend\n"),
					slice(grantsText, "function grants.dropStack(", "\n\tend\n"),
					slice(grantsText, "function grants.restoreDropped(", "\n\tend\n"),
				}
			do
				for _, word in { "task.", "wait(", ":Wait", "Heartbeat", "Destroy", "spawnBag" } do
					expect(not string.find(body, word, 1, true), "drop/layout path uses " .. word)
				end
			end
			local snapshot = slice(port, "function Port.gridSnapshot(", "\nend\n")
			expect(string.find(snapshot, "gate.view(player)", 1, true), "gridSnapshot reads gate.view")
			expect(
				string.find(snapshot, "InventoryProtocol.encodeSnapshot(", 1, true),
				"gridSnapshot encodes"
			)
			expect(
				not string.find(snapshot, "extras", 1, true) and not string.find(snapshot, ".entry", 1, true),
				"no entry copy"
			)
			local gateText = s.read("src/shared/Eldoria/InventoryGate.luau")
			local layout = slice(gateText, "function gate.layout(", "\n\tend\n")
			expect(not string.find(layout, "inventory", 1, true), "layout never touches the vendor")
		end,
	},
	{
		name = "S2b-1 GridOwner.insertEntry: keeps instanceId and extras (deep copy), duplicate-id, full, secured, bad entry",
		run = function(s)
			local ctx = ctxFor(s)
			ctx.gridOwner = nil
			local state = s.owner.new(2, 4, ctx)
			local extras = { wear = 7, nested = { a = 1 } }
			local entry: any = { instanceId = "eq1", itemId = "OldSword", quantity = 1, secured = false }
			entry.wear = extras.wear
			entry.nested = extras.nested
			local nextState, code = s.owner.insertEntry(state, entry)
			expect(code == nil and nextState ~= state, "inserted")
			local p = nextState.grid.items.eq1
			expect(p ~= nil and p.entry.instanceId == "eq1", "same instanceId")
			expect(p.entry.wear == 7 and p.entry.nested.a == 1, "extras kept")
			expect(p.entry.nested ~= entry.nested, "extras are deep-copied")
			entry.nested.a = 99
			expect(nextState.grid.items.eq1.entry.nested.a == 1, "later input change does not leak in")
			local dup, dupCode = s.owner.insertEntry(
				nextState,
				{ instanceId = "eq1", itemId = "Wood", quantity = 1, secured = false }
			)
			expect(dupCode == "duplicate-id" and dup == nextState, "duplicate id refused, original state")
			local full, fullCode = s.owner.insertEntry(
				nextState,
				{ instanceId = "eq2", itemId = "OldSword", quantity = 1, secured = false }
			)
			expect(fullCode == "full" and full == nextState, "no space -> full, original state")
			local _, secCode = s.owner.insertEntry(
				state,
				{ instanceId = "eq3", itemId = "Wood", quantity = 1, secured = true }
			)
			expect(secCode == "secured_unsupported", "secured entry refused")
			local _, badCode = s.owner.insertEntry(state, 5)
			expect(badCode == "bad-entry", "non-table")
			local _, unknownCode = s.owner.insertEntry(
				state,
				{ instanceId = "x", itemId = "Nope", quantity = 1, secured = false }
			)
			expect(unknownCode == "unknown-item", "unknown item")
		end,
	},
	{
		name = "S2b-1 gate.plan entry: item-mismatch, n and quantity must be 1, add only, commit bumps and keeps id/extras",
		run = function(s)
			local gate = s.gate.new(ctxFor(s))
			local p = {}
			local entry: any =
				{ instanceId = "eq1", itemId = "LeatherCap", quantity = 1, secured = false, wear = 3 }
			local _, c1 = gate.plan(p, { kind = "add", itemId = "Wood", n = 1, entry = entry })
			expect(c1 == "item-mismatch", "item mismatch, got " .. tostring(c1))
			local _, c2 = gate.plan(p, { kind = "add", itemId = "LeatherCap", n = 2, entry = entry })
			expect(c2 == "bad-amount", "n must be 1")
			entry.quantity = 2
			local _, c3 = gate.plan(p, { kind = "add", itemId = "LeatherCap", n = 1, entry = entry })
			expect(c3 == "bad-amount", "entry quantity must be 1")
			entry.quantity = 1
			local _, c4 = gate.plan(p, { kind = "remove", itemId = "LeatherCap", n = 1, entry = entry })
			expect(c4 == "bad-op", "entry only on add")
			local _, c5 = gate.plan(p, { kind = "add", itemId = "LeatherCap", n = 1, entry = 5 })
			expect(c5 == "bad-op", "entry must be a table")
			expect(gate.revision(p) == 0, "refusals do not bump")
			local planned = gate.plan(p, { kind = "add", itemId = "LeatherCap", n = 1, entry = entry })
			expect(planned ~= nil, "planned")
			expect(gate.revision(p) == 0 and #gate.view(p).stacks == 0, "plan never mutates")
			expect(gate.commit(p, planned), "commit")
			expect(gate.revision(p) == 1, "commit bumps")
			local st = gate.stackOf(p, "eq1")
			expect(st ~= nil and st.extras.wear == 3 and st.secured == false, "id, extras and secured kept")
			local _, c6 = gate.plan(p, { kind = "add", itemId = "LeatherCap", n = 1, entry = entry })
			expect(c6 == "duplicate-id", "duplicate id")
		end,
	},
	{
		name = "S2b-1 take -> insert: instanceId and extras survive, count ledger equals the grid after every op",
		run = function(s)
			local e = env(s)
			local gate, inv, p, grants = e.gate, e.inv, e.p, e.grants
			expect(inv.add(p, "OldSword", 1), "add sword 1")
			expect(inv.add(p, "OldSword", 1), "add sword 2")
			expect(inv.add(p, "Wood", 3), "add wood")
			local ids = {}
			for id in stacksOf(gate, p, "OldSword") do
				table.insert(ids, id)
			end
			table.sort(ids)
			expect(#ids == 2, "two separate sword stacks")
			-- Give the first sword extras (counts unchanged).
			local state = gate.snapshot(p)
			local g = state.grid
			local old = g.items[ids[1]].entry
			local g2 = s.grid.remove(g, ids[1])
			local g3, okPlace = s.grid.place(
				g2,
				{
					instanceId = old.instanceId,
					itemId = "OldSword",
					quantity = 1,
					secured = false,
					wear = 4,
					tag = "x",
				} :: any,
				1,
				1,
				false,
				{
					defs = function(id: string)
						return s.items[id]
					end,
				}
			)
			expect(okPlace, "seed extras")
			gate.restore(p, s.owner.fromGrid(g3, ctxFor(s)))
			expect(e.consistent(), "consistent before")
			local rev = gate.revision(p)
			local entry, code = grants.takeEntry(p, ids[1])
			expect(entry ~= false and code == nil, "take ok: " .. tostring(code))
			expect(
				entry.instanceId == ids[1] and entry.itemId == "OldSword" and entry.quantity == 1,
				"entry identity"
			)
			expect(entry.wear == 4 and entry.tag == "x" and entry.secured == false, "entry extras")
			expect(
				inv.getQty(p, "OldSword") == 1 and gate.stackOf(p, ids[1]) == nil,
				"count and grid both dropped"
			)
			expect(e.consistent(), "consistent after take")
			expect(gate.revision(p) > rev, "take bumps the revision")
			rev = gate.revision(p)
			local ok, code2 = grants.insertEntry(p, entry)
			expect(ok == true and code2 == nil, "insert ok: " .. tostring(code2))
			local back = gate.stackOf(p, ids[1])
			expect(
				back ~= nil and back.extras.wear == 4 and back.extras.tag == "x",
				"same id and extras back"
			)
			expect(inv.getQty(p, "OldSword") == 2, "count back to 2")
			expect(e.consistent(), "consistent after insert")
			expect(gate.revision(p) > rev, "insert bumps the revision")
			-- Replay: the id is held again.
			local again, dupCode = grants.insertEntry(p, entry)
			expect(again == false and dupCode == "duplicate", "duplicate refused, got " .. tostring(dupCode))
			expect(inv.getQty(p, "OldSword") == 2 and e.consistent(), "replay changed nothing")
			-- Stale/unknown/bad ids.
			local r1, c1 = grants.takeEntry(p, "nope")
			expect(r1 == false and c1 == "not_found", "unknown id")
			local r2, c2 = grants.takeEntry(p, 5)
			expect(r2 == false and c2 == "bad_request", "bad id")
			local woodId = next(stacksOf(gate, p, "Wood"))
			local r3, c3 = grants.takeEntry(p, woodId)
			expect(r3 == false and c3 == "not_allowed", "wood stack of 3 is not takeable")
			expect(e.consistent(), "still consistent")
		end,
	},
	{
		name = "S2b-1 insertEntry full: refused all or nothing, ledger unchanged; quantity > 1 cannot be taken",
		run = function(s)
			local e = env(s, 2, 4)
			local gate, inv, p, grants = e.gate, e.inv, e.p, e.grants
			expect(inv.add(p, "OldSword", 1), "sword fills the 2x4 grid")
			local id = gate.view(p).stacks[1].instanceId
			local entry = grants.takeEntry(p, id)
			expect(entry ~= false, "take")
			expect(inv.add(p, "Wood", 40), "fill the grid with wood")
			expect(e.consistent(), "consistent")
			local rev = gate.revision(p)
			local ok, code = grants.insertEntry(p, entry)
			expect(ok == false and code == "full", "full, got " .. tostring(code))
			expect(
				gate.revision(p) == rev and inv.getQty(p, "OldSword") == 0 and e.consistent(),
				"nothing changed"
			)
			local r, c = grants.takeEntry(p, gate.view(p).stacks[1].instanceId)
			expect(r == false and c == "not_allowed", "a stack of 10 is not takeable")
			expect(e.consistent(), "still consistent")
			local bad, badCode = grants.insertEntry(p, { itemId = "OldSword" })
			expect(bad == false and badCode == "bad_request", "malformed entry")
		end,
	},
	{
		name = "S2b-1 canSwap: works by instance id with two copies of one item, pure, codes",
		run = function(s)
			local e = env(s, 4, 4)
			local gate, inv, p, grants = e.gate, e.inv, e.p, e.grants
			expect(inv.add(p, "OldSword", 1), "first sword")
			expect(inv.add(p, "OldSword", 1), "second sword, 4x4 is full")
			local ids = {}
			for id in stacksOf(gate, p, "OldSword") do
				table.insert(ids, id)
			end
			table.sort(ids)
			local cap: any = { instanceId = "cap1", itemId = "LeatherCap", quantity = 1, secured = false }
			local ok0, code0 = gate.canSwap(p, nil, cap)
			expect(ok0 == false and code0 == "full", "no room without taking")
			local before = s.owner.serialize(gate.snapshot(p))
			for _, id in ids do
				local ok, code = gate.canSwap(p, id, cap)
				expect(ok == true and code == nil, "taking " .. id .. " frees room for the cap")
			end
			local second: any = { instanceId = "sw3", itemId = "OldSword", quantity = 1, secured = false }
			expect(gate.canSwap(p, ids[2], second), "a third sword fits into the freed cells of copy 2")
			expect(gate.canSwap(p, ids[1], second), "and of copy 1")
			local dupOk, dupCode = gate.canSwap(
				p,
				ids[1],
				{ instanceId = ids[2], itemId = "OldSword", quantity = 1, secured = false }
			)
			expect(dupOk == false and dupCode == "duplicate-id", "id of the OTHER copy is a duplicate")
			expect(
				gate.canSwap(
					p,
					ids[1],
					{ instanceId = ids[1], itemId = "OldSword", quantity = 1, secured = false }
				),
				"own id after removal is free"
			)
			local nOk, nCode = gate.canSwap(p, "nope", cap)
			expect(nOk == false and nCode == "unknown-instance", "unknown instance")
			local bOk = gate.canSwap(p, 5 :: any, cap)
			expect(bOk == false, "bad id")
			expect(gate.canSwap(p, ids[1], nil), "removal only")
			local after = s.owner.serialize(gate.snapshot(p))
			expect(
				#gate.view(p).stacks == 2 and gate.revision(p) == 2,
				"canSwap is pure (revision of the two adds only)"
			)
			expect(
				s.grid.totalQuantity(gate.snapshot(p).grid, "OldSword") == 2
					and before ~= nil
					and after ~= nil,
				"grid intact"
			)
			-- The real swap: take copy 2 and put the cap into the freed cells.
			local entry = grants.takeEntry(p, ids[2])
			expect(entry ~= false, "take copy 2")
			expect(grants.insertEntry(p, cap), "cap goes in")
			expect(grants.insertEntry(p, entry) == false, "the sword no longer fits next to the cap")
			expect(e.consistent(), "ledger equals the grid")
		end,
	},
	{
		name = "S2b-1 touch bumps only the revision; refused for a forgotten player",
		run = function(s)
			local e = env(s)
			local gate, inv, p = e.gate, e.inv, e.p
			expect(inv.add(p, "Wood", 2), "add")
			local rev = gate.revision(p)
			local view = gate.view(p)
			local snap = gate.snapshot(p)
			expect(gate.touch(p) == true, "touch")
			expect(gate.revision(p) == rev + 1, "bumped by exactly one")
			expect(gate.snapshot(p) == snap and #gate.view(p).stacks == #view.stacks, "layout untouched")
			local fresh = {}
			expect(gate.touch(fresh) == true and gate.revision(fresh) == 1, "a fresh player may be touched")
			gate.forget(p)
			expect(gate.touch(p) == false and gate.revision(p) == 0, "forgotten player is not resurrected")
		end,
	},
	{
		name = "S2b-1 secured stacks never leave; vendor add with entry needs a gate and n == 1",
		run = function(s)
			local e = env(s)
			local gate, inv, p, grants = e.gate, e.inv, e.p, e.grants
			local gctx = {
				defs = function(id: string)
					return s.items[id]
				end,
			}
			local grid = s.grid.new(10, 6)
			local okPlace
			grid, okPlace = s.grid.place(
				grid,
				{ instanceId = "sec1", itemId = "LeatherCap", quantity = 1, secured = true } :: any,
				1,
				1,
				false,
				gctx
			)
			expect(okPlace, "secured stack")
			gate.restore(p, s.owner.fromGrid(grid, ctxFor(s)))
			local st = gate.stackOf(p, "sec1")
			expect(st ~= nil and st.secured == true, "stackOf reports secured")
			local r, code = grants.takeEntry(p, "sec1")
			expect(r == false and code == "secured", "secured refused, got " .. tostring(code))
			expect(gate.stackOf(p, "sec1") ~= nil, "still in the grid")
			-- Vendor seam without a gate, and with n ~= 1.
			local inv2, newPlayer = s.newVendor()
			local p2 = newPlayer(64)
			local entry: any = { instanceId = "eq1", itemId = "LeatherCap", quantity = 1, secured = false }
			expect(
				inv2.add(p2, "LeatherCap", 1, entry) == false and inv2.getQty(p2, "LeatherCap") == 0,
				"no gate: refused"
			)
			expect(inv.add(e.p, "LeatherCap", 2, entry) == false, "n ~= 1 refused")
			expect(inv.add(e.p, "LeatherCap", 1, 5) == false, "non-table entry refused")
			-- Without entry the old path is unchanged.
			expect(inv2.add(p2, "Wood", 2) == true and inv2.getQty(p2, "Wood") == 2, "plain add unchanged")
		end,
	},
}

return cases
