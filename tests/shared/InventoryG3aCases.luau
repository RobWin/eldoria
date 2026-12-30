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
local function env(s: any, width: number?, height: number?, mayLeave: any?, wrapGate: any?): any
	local inv, newPlayer = s.newVendor()
	local gate = s.gate.new(ctxFor(s, nil, width, height))
	inv.setCapacityGate(gate)
	local grants = s.grants.new({
		inventory = inv,
		gate = if wrapGate then wrapGate(gate) else gate,
		itemKnown = function(itemId: string): boolean
			return s.items[itemId] ~= nil
		end,
		isStarter = function(itemId: string): boolean
			return itemId == "OldSword" or itemId == "StoneAxe" or itemId == "StonePickaxe"
		end,
		mayLeave = mayLeave,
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
		name = "G3a revision: monotonic, bumped by add/remove/basket/layout/clear, not by refusals",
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
			-- A move onto its own cell was accepted: the client gets a new revision.
			local own = view.stacks[1]
			local rot = if own.rotated then 1 else 0
			expect(gate.layout(p, { kind = "move", id = id, x = own.x, y = own.y, rot = rot }), "same cell")
			bumped("move to the same cell")
			inv.clearAll(p, { equipment = false })
			bumped("clearAll")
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
			local snap, rev = gate.mark(p), gate.revision(p)
			ok, code = gate.layout(p, { kind = "move", id = bread, x = woodAt.x, y = woodAt.y, rot = 0 })
			expect(not ok and code == "no_room", "occupied -> no_room, got " .. tostring(code))
			expect(gate.mark(p) == snap and gate.revision(p) == rev, "refused move changed nothing")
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
			snap, rev = gate.mark(p), gate.revision(p)
			ok, code = gate.layout(p, { kind = "split", id = bread, n = 1, x = 8, y = 5, rot = 0 })
			expect(not ok and code == "no_room", "split onto occupied -> no_room, got " .. tostring(code))
			expect(gate.mark(p) == snap and gate.revision(p) == rev, "refused split changed nothing")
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
			local planned = gate.plan(key, { kind = "add", itemId = "Bread", n = 3 })
			expect(planned ~= nil and gate.commit(key, planned), "bread")
			local snap, rev = gate.mark(key), gate.revision(key)
			local id = gate.view(key).stacks[1].instanceId
			local ok, code = gate.layout(key, { kind = "move", id = id, x = 5, y = 5, rot = 0 })
			expect(not ok and code == "unavailable", "totals change -> unavailable, got " .. tostring(code))
			expect(gate.mark(key) == snap and gate.revision(key) == rev, "nothing written")
			expect(gate.totals(key).Bread == 3, "bread still 3")
		end,
	},
	{
		name = "G3a view/snapshot: field whitelist (no extras) and rotated w,h passed through unswapped",
		run = function(s)
			local gate = s.gate.new(ctxFor(s))
			local key = {}
			gate.seed(key, {
				{
					instanceId = "w1",
					itemId = "OldSword",
					quantity = 1,
					secured = false,
					x = 2,
					y = 3,
					rotated = true,
					attributes = { extra = "SECRET", wear = 7 },
				},
			})
			local view = gate.view(key)
			local msg = s.protocol.encodeSnapshot(gate.revision(key), view.width, view.height, view.stacks)
			local st = msg.stacks[1]
			expect(#msg.stacks == 1 and st.instanceId == "w1", "one stack")
			expect(st.x == 1 and st.y == 2, "0-based protocol cell")
			local def = s.items.OldSword
			expect(st.rotated == true and def.width ~= def.height, "rotated")
			expect(st.w == def.height and st.h == def.width, "effective footprint (no second swap)")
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
		name = "ADR 0027 mayLeave dropStack: only true lets a whole stack with extras go",
		run = function(s)
			local calls: { any } = {}
			local answer: any = nil
			local function mayLeave(piece: any): any
				table.insert(calls, piece)
				if answer == "raise" then
					error("mayLeave boom")
				end
				return answer
			end
			-- The ledger holds extras on single units only; the stack of five shows that the rule does not rely on it.
			local function wrapGate(gate: any): any
				local out = table.clone(gate)
				out.stackOf = function(player: any, id: string): any
					local stack = gate.stackOf(player, id)
					if stack ~= nil and id == "w5" then
						stack.extras.wear = 5
					end
					return stack
				end
				return out
			end
			local function seeded(hook: any?): any
				local e = env(s, nil, nil, hook, wrapGate)
				local function stack(id: string, itemId: string, n: number, x: number, attributes: any): any
					return {
						instanceId = id,
						itemId = itemId,
						quantity = n,
						secured = false,
						x = x,
						y = 1,
						attributes = attributes,
					}
				end
				e.gate.seed(e.p, {
					stack("w1", "LeatherCap", 1, 1, { wear = 7 }),
					stack("w5", "Wood", 5, 9, nil),
					stack("s1", "OldSword", 1, 4, { wear = 1 }),
					stack("b1", "Bread", 2, 7, nil),
				})
				expect(e.inv.reproject(e.p), "projection")
				return e
			end
			local function refused(e: any, id: string, n: number?, label: string)
				local rev, totals = e.gate.revision(e.p), e.gate.totals(e.p)
				local ok, code, basket = e.grants.dropStack(e.p, id, n)
				expect(
					ok == false and code == "not_allowed" and basket == nil,
					label .. ": got " .. tostring(code)
				)
				expect(
					e.gate.revision(e.p) == rev and sameTotals(totals, e.gate.totals(e.p)) and e.consistent(),
					label .. ": nothing changed"
				)
			end
			refused(seeded(nil), "w1", nil, "absent")
			local e = seeded(mayLeave)
			local answers: { any } = { false, 1, "yes", {}, "raise" }
			for index, value in answers do
				answer = value
				refused(e, "w1", nil, "answer " .. tostring(value))
				expect(#calls == index, "asked once per call")
			end
			answer = nil
			refused(e, "w1", nil, "no answer")
			calls = {}
			answer = true
			refused(e, "s1", nil, "starter")
			refused(e, "w5", 2, "partial")
			refused(e, "w5", 6, "over the quantity")
			refused(e, "w1", 2, "over one")
			expect(#calls == 0, "starter, partial and over never ask")
			answer = false
			expect(e.grants.dropStack(e.p, "b1") and #calls == 0, "without extras nobody asks")
			answer = true
			local ok, code, basket = e.grants.dropStack(e.p, "w1")
			expect(ok and code == nil and basket, "dropped, got " .. tostring(code))
			expect(basket.count == 1 and basket.extras.wear == 7, "the basket shows the extras")
			expect(e.gate.stackOf(e.p, "w1") == nil and e.consistent(), "gone")
			local piece = calls[1]
			expect(
				#calls == 1
					and piece.instanceId == "w1"
					and piece.itemId == "LeatherCap"
					and piece.quantity == 1
					and piece.extras.wear == 7,
				"what was asked"
			)
			expect(
				e.grants.dropStack(e.p, "w5", 5) == true and calls[2].quantity == 5,
				"a whole stack by number"
			)
			expect(#calls == 2 and e.gate.stackOf(e.p, "w5") == nil and e.consistent(), "gone too")
			local bads: { any } = { true, "x", 5, {} }
			for _, bad in bads do
				expect(not pcall(env, s, nil, nil, bad), "asserts on " .. type(bad))
			end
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
		name = "S2b-1 planEquipment: out of the grid and back, same id and extras, works by instance id, codes",
		run = function(s)
			local e = env(s, 4, 4)
			local gate, inv, p = e.gate, e.inv, e.p
			local function sword(id: string, x: number): any
				return {
					instanceId = id,
					itemId = "OldSword",
					quantity = 1,
					secured = false,
					x = x,
					y = 1,
					attributes = { wear = x, nested = { a = 1 } },
				}
			end
			gate.seed(p, { sword("a", 1), sword("b", 3) })
			expect(inv.reproject(p) and inv.getQty(p, "OldSword") == 2, "two swords, the 4x4 grid is full")
			local function change(request: any): (boolean, string?)
				local planned, code = gate.planEquipment(p, request)
				if planned == nil then
					return false, code
				end
				return inv.commitPlanned(p, planned)
			end
			local rev = gate.revision(p)
			expect(change({ equip = { instanceId = "a", slot = "weapon1" } }), "wear copy a")
			expect(gate.revision(p) == rev + 1, "one batch")
			expect(gate.stackOf(p, "a") == nil and gate.stackOf(p, "b") ~= nil, "exactly that copy")
			expect(gate.worn(p).weapon1.instanceId == "a", "worn")
			expect(gate.worn(p).weapon1.extras.nested.a == 1, "extras stay with it")
			gate.worn(p).weapon1.extras.nested.a = 99
			expect(gate.worn(p).weapon1.extras.nested.a == 1, "a copy")
			expect(inv.getQty(p, "OldSword") == 1 and e.consistent(), "the slots follow the carried units")
			-- The swap: b leaves, a takes the freed cells. No carried count changes.
			local planned =
				gate.planEquipment(p, { equip = { instanceId = "b", slot = "weapon1" }, unequip = { "a" } })
			expect(planned ~= nil and #planned.changes == 0 and planned.token ~= nil, "no carried change")
			expect(inv.commitPlanned(p, planned) and e.consistent(), "swapped")
			expect(
				gate.stackOf(p, "a").extras.wear == 1 and gate.worn(p).weapon1.instanceId == "b",
				"both kept"
			)
			-- No room: the whole change is refused.
			expect(inv.add(p, "LeatherCap", 1), "a cap in the free cells")
			local mark = gate.mark(p)
			local ok, code = change({ unequip = { "b" } })
			expect(ok == false and code == "full" and gate.mark(p) == mark, "full: " .. tostring(code))
			for want, request in
				{
					["unknown-instance"] = { equip = { instanceId = "nope", slot = "weapon1" } },
					unavailable = { equip = { instanceId = "a", slot = "head" } },
				} :: { [string]: any }
			do
				ok, code = change(request)
				expect(ok == false and code == want and gate.mark(p) == mark, want .. ": " .. tostring(code))
			end
			expect(select(2, change({ unequip = { "a" } })) == "unknown-instance", "a is not worn")
			expect(select(2, change({ remove = { "a" } })) == "unknown-instance", "only worn pieces")
			expect(change({ remove = { "b" } }) and next(gate.worn(p)) == nil, "gone for good")
			expect(
				s.items.OldSword ~= nil and gate.totals(p).OldSword == 1 and e.consistent(),
				"the grid stays"
			)
		end,
	},
	{
		name = "S2b-1 secured stacks never leave",
		run = function(s)
			local e = env(s)
			local gate, inv, p = e.gate, e.inv, e.p
			gate.seed(p, {
				{ instanceId = "sec1", itemId = "LeatherCap", quantity = 1, secured = true, x = 1, y = 1 },
			})
			expect(inv.reproject(p), "projection")
			expect(gate.stackOf(p, "sec1").secured == true, "stackOf reports secured")
			local mark = gate.mark(p)
			local planned, code = gate.planEquipment(p, { equip = { instanceId = "sec1", slot = "head" } })
			expect(planned == nil and code == "secured", "secured refused, got " .. tostring(code))
			expect(inv.remove(p, "LeatherCap", 1, "sec1") == false, "no removal either")
			expect(gate.mark(p) == mark and e.consistent(), "still in the grid")
		end,
	},
}

return cases
