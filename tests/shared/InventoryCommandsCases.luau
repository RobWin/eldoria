--!nonstrict
-- Tests for slice G3b-1: src/server/InventoryCommands.luau (no remote, no EldoriaServer wiring),
-- the extras refusal in InventoryGrants.dropStack and GroundBagService:countLive. The handler runs
-- against the REAL vendor Inventory, InventoryGate, InventoryGrants and GroundBagService (fake
-- Roblox environment, fake clock). Subject: { commands, service, core, gate, owner, grid, grants,
-- protocol, items, newVendor, equip, equipCore, read }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local SPEAR = "SpearHuman"
local STARTERS = { OldSword = true, StoneAxe = true, StonePickaxe = true }

local function ctxFor(s: any): any
	local counter = 0
	return {
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = function(itemId: string)
			return s.items[itemId]
		end,
		newId = function(): string
			counter += 1
			return "g" .. counter
		end,
	}
end

-- A world: real vendor + gate + grants (the Port's logic), a real GroundBagService with fakes and
-- an InventoryCommands handler wired the way G3b-2 will wire it.
local function env(s: any, overrides: any?): any
	local inv, newPlayer = s.newVendor()
	local gate = s.gate.new(ctxFor(s))
	inv.setCapacityGate(gate)
	local grants = s.grants.new({
		inventory = inv,
		gate = gate,
		itemKnown = function(itemId: string): boolean
			return s.items[itemId] ~= nil
		end,
		isStarter = function(itemId: string): boolean
			return STARTERS[itemId] == true
		end,
	})
	local w: any = {
		clock = 0,
		sent = {},
		resyncs = 0,
		spills = {},
		warns = {},
		destroyed = {},
		alive = true,
		pos = { x = 0, y = 0, z = 0 },
		inv = inv,
		gate = gate,
		grants = grants,
	}
	local service = s.service.new({
		core = s.core,
		addUpTo = function()
			return 0
		end,
		drainForDeath = function()
			return {}
		end,
		notify = function() end,
		resync = function() end,
		now = function()
			return w.clock
		end,
		delay = function()
			return {}
		end,
		cancel = function() end,
		makeVisual = function()
			return { Destroy = function() end }
		end,
		isAlive = function()
			return true
		end,
		rootPosition = function()
			return nil
		end,
		itemKnown = function(id: string)
			return s.items[id] ~= nil
		end,
		isInventoryEmpty = function()
			return false
		end,
		tryAcquire = function()
			return true
		end,
		forgetCooldown = function() end,
		warn = function(t: string)
			table.insert(w.warns, t)
		end,
	})
	w.service = service
	local p = newPlayer(64)
	p.UserId = 7
	w.p = p
	local positionOf = function(_player: any)
		return w.pos
	end
	local deps: any = {
		protocol = s.protocol,
		layout = gate.layout,
		dropStack = grants.dropStack,
		restoreDropped = grants.restoreDropped,
		revision = gate.revision,
		gridSnapshot = function(player: any)
			local view = gate.view(player)
			return s.protocol.encodeSnapshot(gate.revision(player), view.width, view.height, view.stacks)
		end,
		spawnDrop = s.commands.makeSpawnDrop(service, positionOf),
		countDropBags = function(userId: any, kind: any)
			return service:countLive(userId, kind)
		end,
		bagCount = function()
			return service:count()
		end,
		maxBags = s.core.MAX_BAGS,
		isAlive = function()
			return w.alive
		end,
		position = positionOf,
		destroyTools = function(_player: any, itemId: string)
			table.insert(w.destroyed, itemId)
		end,
		ledgerCount = function(player: any, itemId: string)
			return inv.getQty(player, itemId)
		end,
		known = function(itemId: string)
			return s.items[itemId] ~= nil
		end,
		send = function(_player: any, msg: any)
			table.insert(w.sent, msg)
		end,
		resync = function(_player: any)
			w.resyncs += 1
		end,
		spill = function(_player: any, basket: any)
			table.insert(w.spills, basket)
		end,
		now = function()
			return w.clock
		end,
		warn = function(t: string)
			table.insert(w.warns, t)
		end,
	}
	for k, v in overrides or {} do
		deps[k] = v
	end
	w.deps = deps
	w.cmds = s.commands.new(deps)
	function w.last(): any
		return w.sent[#w.sent]
	end
	function w.rev(): number
		return gate.revision(p)
	end
	function w.stackId(itemId: string): string?
		for _, st in gate.view(p).stacks do
			if st.itemId == itemId then
				return st.instanceId
			end
		end
		return nil
	end
	function w.qty(itemId: string): number
		return inv.getQty(p, itemId)
	end
	-- Advances the fake clock so the token bucket never limits a scripted sequence.
	function w.send(raw: any)
		w.clock += 1
		w.cmds.handle(p, raw)
	end
	return w
end

-- env with a real EquipmentOwner on the same grid and the optional dep dropWorn. w.wear(itemId, slot) -> instance id;
-- w.wornIn(slot) -> instance id or nil. The weapon records and Port.dropWorn are in PortMovementCases.
local function wornEnv(s: any, overrides: any?): any
	local equip: any = nil
	local w: any = nil
	local extra: any = {
		gridSnapshot = function(player: any)
			local view = w.gate.view(player)
			return s.protocol.encodeSnapshot(
				w.rev(),
				view.width,
				view.height,
				view.stacks,
				equip.view(player)
			)
		end,
		dropWorn = function(player: any, id: any): (any, any, any)
			return equip.takeWorn(player, id)
		end,
	}
	for k, v in overrides or {} do
		extra[k] = v
	end
	w = env(s, extra)
	local function yes(): boolean
		return true
	end
	equip = s.equip.new({
		grants = w.grants,
		gate = w.gate,
		defs = s.items,
		equipmentCore = s.equipCore.create(nil),
		isLoaded = yes,
		isAlive = yes,
		heldWeaponId = function() end,
		mode = function()
			return "normal"
		end,
		isStarter = function(entry: any): boolean
			return STARTERS[entry.itemId] == true
		end,
		warn = function(t: string)
			table.insert(w.warns, t)
		end,
	})
	function w.wornIn(slot: string): string?
		for _, piece in equip.view(w.p) do
			if piece.slot == slot then
				return piece.instanceId
			end
		end
		return nil
	end
	function w.wear(itemId: string, slot: string): string
		expect(w.inv.add(w.p, itemId, 1), "add " .. itemId)
		local id = w.stackId(itemId)
		local ok, code = equip.equip(w.p, id, slot)
		expect(ok, "wear " .. itemId .. ": " .. tostring(code))
		return id :: string
	end
	function w.warned(needle: string): boolean
		for _, t in w.warns do
			if string.find(t, needle, 1, true) then
				return true
			end
		end
		return false
	end
	return w
end

local function dropCmd(w: any, itemId: string, n: number?): any
	return { op = "drop", id = w.stackId(itemId), rev = w.rev(), n = n }
end

local function expectReject(w: any, code: string, label: string)
	local msg = w.last()
	expect(
		msg ~= nil and msg.t == "reject" and msg.code == code,
		label .. ": expected reject " .. code .. ", got " .. tostring(msg and msg.code)
	)
end

local function slice(text: string, startNeedle: string, endNeedle: string): string
	local at = string.find(text, startNeedle, 1, true)
	assert(at ~= nil, "missing " .. startNeedle)
	local stop = string.find(text, endNeedle, at :: number, true)
	assert(stop ~= nil, "missing end of " .. startNeedle)
	return string.sub(text, at :: number, stop :: number)
end

local function count(text: string, needle: string): number
	local n, from = 0, 1
	while true do
		local at = string.find(text, needle, from, true)
		if at == nil then
			return n
		end
		n += 1
		from = (at :: number) + #needle
	end
end

local cases: { Case } = {
	{
		name = "G3b-1 drop: success spawns one bag, resyncs, replay is stale with exactly one bag",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "Bread", 4), "add bread")
			local cmd = dropCmd(w, "Bread")
			w.send(cmd)
			expect(#w.sent == 0, "success sends no reject")
			expect(w.service:count() == 1 and w.qty("Bread") == 0, "one bag, bread left the inventory")
			expect(w.resyncs == 1, "resync after a successful drop")
			w.send(cmd)
			expectReject(w, "stale", "replayed drop")
			expect(w.service:count() == 1, "still exactly ONE bag after the replay")
			expect(w.resyncs == 2, "stale resyncs")
		end,
	},
	{
		name = "G3b-1 drop with the pre-pickup revision is stale and changes nothing",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "Bread", 2), "add bread")
			local cmd = dropCmd(w, "Bread")
			expect(w.inv.add(w.p, "Wood", 1), "pickup bumps the revision")
			w.send(cmd)
			expectReject(w, "stale", "old rev")
			expect(w.service:count() == 0 and w.qty("Bread") == 2, "nothing dropped")
		end,
	},
	{
		name = "G3b-1 failed spawn variants restore the totals and destroy no Tool",
		run = function(s)
			local variants = {
				function()
					return false, {}, nil
				end,
				function()
					error("spawn boom")
				end,
				function(_p: any, basket: any)
					return true, { [basket.itemId] = basket.count }, nil
				end,
				function()
					return true, {}, nil
				end,
			}
			for index, spawn in variants do
				local w = env(s, { spawnDrop = spawn })
				expect(w.inv.add(w.p, "Bread", 3), "add bread")
				w.send(dropCmd(w, "Bread"))
				expectReject(w, "unavailable", "variant " .. index)
				expect(
					w.qty("Bread") == 3,
					"variant " .. index .. ": totals restored, got " .. w.qty("Bread")
				)
				expect(#w.destroyed == 0, "variant " .. index .. ": no Tool destroyed")
				expect(#w.spills == 0, "variant " .. index .. ": restore succeeded, no spill")
				expect(w.resyncs == 1, "variant " .. index .. ": resync after the failed drop")
			end
		end,
	},
	{
		name = "G3b-1 bag with a non-empty cut restores only the cut; failed restore spills",
		run = function(s)
			local w = env(s, {
				spawnDrop = function(_p: any, basket: any)
					return true, { [basket.itemId] = 1 }, 99
				end,
			})
			expect(w.inv.add(w.p, "Bread", 3), "add bread")
			w.send(dropCmd(w, "Bread"))
			expectReject(w, "unavailable", "cut")
			expect(w.qty("Bread") == 1, "only the cut (1) came back, got " .. w.qty("Bread"))
			local w2 = env(s, {
				spawnDrop = function()
					return false, {}, nil
				end,
				restoreDropped = function()
					return false, "full"
				end,
			})
			expect(w2.inv.add(w2.p, "Bread", 2), "add bread")
			w2.send(dropCmd(w2, "Bread"))
			expectReject(w2, "unavailable", "restore failed")
			expect(#w2.spills == 1 and w2.spills[1].Bread == 2, "whole basket spilled")
			expect(#w2.warns > 0, "warned")
		end,
	},
	{
		name = "G3b-1 extras-bearing stack: dropStack refuses not_allowed and removes nothing",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "Wood", 3), "add wood")
			local realStackOf = w.gate.stackOf
			w.gate.stackOf = function(player: any, id: string)
				local st = realStackOf(player, id)
				if st ~= nil then
					st.extras = { wear = 3 }
				end
				return st
			end
			local revBefore = w.rev()
			local ok, code = w.grants.dropStack(w.p, w.stackId("Wood"))
			expect(not ok and code == "not_allowed", "refused, got " .. tostring(code))
			expect(w.qty("Wood") == 3 and w.rev() == revBefore, "nothing removed")
			w.send(dropCmd(w, "Wood"))
			expectReject(w, "not_allowed", "handler")
			expect(w.service:count() == 0 and w.qty("Wood") == 3, "no bag, nothing removed")
		end,
	},
	{
		name = "G3b-1 unknown item (known false or raising) is refused up front",
		run = function(s)
			for _, known in
				{
					function()
						return false
					end,
					function()
						error("catalog boom")
					end,
				}
			do
				local removed = 0
				local w
				w = env(s, {
					known = known,
					dropStack = function(...)
						removed += 1
						return w.grants.dropStack(...)
					end,
				})
				expect(w.inv.add(w.p, "Bread", 1), "add")
				w.send(dropCmd(w, "Bread"))
				expectReject(w, "not_allowed", "unknown")
				expect(removed == 0 and w.qty("Bread") == 1, "dropStack never called")
			end
		end,
	},
	{
		name = "G3b-2A token bucket: burst 5, 10/s refill, ONE rate_limited per empty period; forget clears it",
		run = function(s)
			local w = env(s)
			local cmd = { op = "rotate", id = "nope", rev = 0 }
			for i = 1, 5 do
				w.cmds.handle(w.p, cmd)
				expect(#w.sent == i and w.last().code ~= "rate_limited", "burst command " .. i .. " allowed")
			end
			w.cmds.handle(w.p, cmd)
			expectReject(w, "rate_limited", "sixth at the same instant")
			expect(#w.sent == 6, "one rate_limited reject")
			w.cmds.handle(w.p, cmd)
			w.clock += 0.05
			w.cmds.handle(w.p, cmd)
			expect(#w.sent == 6, "further refusals in the same empty period are silent")
			w.clock += 0.05
			w.cmds.handle(w.p, cmd)
			expect(#w.sent == 7 and w.last().code ~= "rate_limited", "one token after 100 ms")
			w.cmds.handle(w.p, cmd)
			expectReject(w, "rate_limited", "new empty period answers again")
			w.cmds.handle(w.p, cmd)
			expect(#w.sent == 8, "and is silent again afterwards")
			w.clock += 100
			for i = 1, 5 do
				w.cmds.handle(w.p, "garbage")
				expectReject(w, "bad_request", "malformed payload " .. i .. " admitted")
			end
			w.cmds.handle(w.p, cmd)
			expectReject(w, "rate_limited", "malformed payloads cost tokens (refill capped at the burst)")
			local before = #w.sent
			w.cmds.forget(w.p)
			w.cmds.handle(w.p, cmd)
			expect(#w.sent == before + 1 and w.last().code ~= "rate_limited", "forget resets the bucket")
			for _ = 1, 4 do
				w.cmds.handle(w.p, cmd)
			end
			w.cmds.handle(w.p, cmd)
			expectReject(w, "rate_limited", "forget also reset the rate_limited flag")
		end,
	},
	{
		name = "G3b-2A malformed flood at one instant: one rate_limited reject, never throws",
		run = function(s)
			local w = env(s)
			for i = 1, 200 do
				local ok, err = pcall(w.cmds.handle, w.p, { op = i })
				expect(ok, "flood " .. i .. " threw: " .. tostring(err))
			end
			local limited, bad = 0, 0
			for _, msg in w.sent do
				if msg.code == "rate_limited" then
					limited += 1
				elseif msg.code == "bad_request" then
					bad += 1
				end
			end
			expect(
				bad == 5 and limited == 1 and #w.sent == 6,
				"5 bad_request + 1 rate_limited, got " .. #w.sent
			)
		end,
	},
	{
		name = "G3b-2A fuzzed payloads never throw; malformed ones answer bad_request or rate_limited",
		run = function(s)
			local w = env(s)
			local nested: any = { op = "move" }
			nested.id = nested
			local evil = setmetatable({}, {
				__index = function()
					error("evil index")
				end,
			})
			local payloads: { any } = {
				nil,
				true,
				42,
				"drop",
				{},
				{ op = "nope" },
				{ op = "drop", id = 0 / 0, rev = 0 },
				{ op = "drop", id = "x", rev = 0 / 0 },
				{ op = "drop", id = "x", rev = math.huge },
				{ op = "drop", id = "x", rev = 1e300 },
				{ op = "drop", id = "x", rev = -1 },
				{ op = "drop", id = string.rep("a", 65), rev = 0 },
				{ op = "drop", id = "x", rev = 0, n = 0.5 },
				{ op = "split", id = "x", n = 1e9, x = 0, y = 0, rot = 0, rev = 0 },
				{ op = "move", id = { "x" }, x = 0, y = 0, rot = 0, rev = 0 },
				nested,
				evil,
			}
			local seed = 1
			local function rnd(n: number): number
				seed = (seed * 1103515245 + 12345) % 2147483648
				return seed % n + 1
			end
			local pool: { any } = { 0, -1, 0 / 0, math.huge, 1e300, "x", "", true, {}, 0.5, 63, 64 }
			local ops =
				{ "move", "rotate", "merge", "split", "drop", "lootTake", "lootTakeAll", "lootClose", 5 }
			for _ = 1, 300 do
				local t: any = { op = ops[rnd(#ops)] }
				for _, key in { "id", "x", "y", "rot", "n", "rev", "bagId", "itemId", "extra" } do
					if rnd(3) > 1 then
						t[key] = pool[rnd(#pool)]
					end
				end
				table.insert(payloads, t)
			end
			for i = 1, #payloads + 1 do
				w.clock += 1
				local ok, err = pcall(w.cmds.handle, w.p, payloads[i])
				expect(ok, "payload " .. i .. " threw: " .. tostring(err))
			end
			w.cmds.handle(w.p, "drop")
			expectReject(w, "bad_request", "string payload")
			w.clock += 1
			w.cmds.handle(w.p, evil)
			expect(w.last().t == "reject", "raising payload answers a reject")
			expect(w.service:count() == 0, "no bag from fuzzing")
		end,
	},
	{
		name = "G3b-1 InventoryCommands source never yields and never writes saves",
		run = function(s)
			local text = s.read("src/server/InventoryCommands.luau")
			for _, needle in
				{
					"task.",
					"wait(",
					":Wait(",
					"WaitForChild",
					"coroutine",
					"delay(",
					"spawn(",
					"Async",
					"game:",
					"require(",
				}
			do
				expect(
					not string.find(text, needle, 1, true),
					"forbidden text in InventoryCommands: " .. needle
				)
			end
		end,
	},
	{
		name = "G3b-1 Tools destroyed only after a successful spawn and only when no unit is left",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "Bread", 3), "add bread")
			w.send(dropCmd(w, "Bread", 1))
			expect(w.service:count() == 1 and #w.destroyed == 0, "units left: no Tool destroyed")
			w.send(dropCmd(w, "Bread"))
			expect(
				w.service:count() == 2 and #w.destroyed == 1 and w.destroyed[1] == "Bread",
				"last unit: destroyed"
			)
		end,
	},
	{
		name = "G3b-1 starter tool drop refused; dead player and missing position refused",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "OldSword", 1), "add starter")
			w.send(dropCmd(w, "OldSword"))
			expectReject(w, "not_allowed", "starter")
			expect(w.qty("OldSword") == 1 and #w.destroyed == 0 and w.service:count() == 0, "kept")
			expect(w.inv.add(w.p, "Bread", 1), "add bread")
			w.alive = false
			w.send(dropCmd(w, "Bread"))
			expectReject(w, "not_allowed", "dead")
			w.alive = true
			w.pos = nil
			w.send(dropCmd(w, "Bread"))
			expectReject(w, "unavailable", "no position")
			expect(w.qty("Bread") == 1 and w.service:count() == 0, "nothing dropped")
		end,
	},
	{
		name = "G3b-1 per-owner cap: 3 live drop bags, the fourth drop is not_allowed",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "Bread", 5), "add bread")
			for _ = 1, 3 do
				w.send(dropCmd(w, "Bread", 1))
			end
			expect(w.service:countLive(7, "drop") == 3, "three drop bags")
			w.send(dropCmd(w, "Bread", 1))
			expectReject(w, "not_allowed", "fourth")
			expect(w.qty("Bread") == 2 and w.service:count() == 3, "nothing removed")
			expect(
				w.service:countLive(7, "death") == 0 and w.service:countLive(8, "drop") == 0,
				"by owner and kind"
			)
			expect(w.service:countLive(7, nil) == 3, "nil kind counts every kind")
		end,
	},
	{
		name = "G3b-1 global cap: 40 foreign bags refuse the drop and evict nothing",
		run = function(s)
			local w = env(s)
			local ids = {}
			for i = 1, s.core.MAX_BAGS do
				local ok, _, bagId = w.service:spawnBag(
					{ x = i, y = 0, z = 0 },
					{ Wood = 1 },
					"drop",
					1000 + i
				)
				expect(ok and bagId, "foreign bag " .. i)
				table.insert(ids, bagId)
			end
			expect(w.inv.add(w.p, "Bread", 1), "add bread")
			w.send(dropCmd(w, "Bread"))
			expectReject(w, "not_allowed", "global cap")
			expect(w.qty("Bread") == 1, "nothing removed")
			expect(w.service:count() == s.core.MAX_BAGS, "still 40 bags")
			for _, id in ids do
				expect(w.service:contents(id) ~= nil, "foreign bag " .. id .. " kept")
			end
		end,
	},
	{
		name = "dropWornAt: exactly the worn piece at the given position, no message; canDropWorn changes nothing",
		run = function(s)
			local placed = {}
			local w = wornEnv(s)
			local spawnBag = w.service.spawnBag
			w.service.spawnBag = function(self: any, position: any, ...)
				table.insert(placed, position)
				return spawnBag(self, position, ...)
			end
			local first, second = w.wear(SPEAR, "weapon1"), w.wear(SPEAR, "weapon2")
			expect(w.inv.add(w.p, SPEAR, 1), "a spare in the grid")
			local rev = w.rev()
			expect(w.cmds.canDropWorn(w.p, second) == true, "may drop")
			expect(
				w.rev() == rev and w.wornIn("weapon2") == second and w.resyncs == 0,
				"the check changes nothing"
			)
			local spot = { x = 30, y = 1, z = -4 }
			expect(w.cmds.dropWornAt(w.p, second, spot) == true, "dropped")
			expect(w.wornIn("weapon2") == nil and w.wornIn("weapon1") == first, "exactly this piece")
			expect(w.qty(SPEAR) == 1 and w.service:count() == 1, "the spare stays; one bag")
			expect(w.service:contents(1)[SPEAR] == 1, "with one spear")
			expect(placed[1] == spot, "at the position, not at the player")
			expect(w.resyncs == 1 and #w.sent == 0, "one resync, no message")
			-- The client command names grid stacks only.
			w.send({ op = "drop", id = first, rev = w.rev() })
			expectReject(w, "not_found", "client drop of a worn id")
			expect(w.wornIn("weapon1") == first and w.service:count() == 1, "still worn")
			local ok, code = w.cmds.dropWornAt(w.p, w.stackId(SPEAR), spot)
			expect(ok == false and code == "not_found", "a grid id is no worn piece")
			-- Thrown spears and ordinary drops have separate caps of three.
			expect(w.inv.add(w.p, "Bread", 4), "add bread")
			for _ = 1, 3 do
				w.send(dropCmd(w, "Bread", 1))
			end
			expect(w.service:countLive(7, "drop") == 3, "a lying spear does not block a drop")
			expect(w.service:countLive(7, "thrown") == 1, "and is counted on its own")
			expect(placed[2] == w.pos, "the client command drops at the player")
			w.send(dropCmd(w, "Bread", 1))
			expectReject(w, "not_allowed", "fourth drop")
			expect(w.cmds.canDropWorn(w.p, first) == true, "three drops do not block a throw")
			-- Own cap reached: both refuse with the code of the command, without a message.
			for _ = 1, 2 do
				w.service:spawnBag(w.pos, { [SPEAR] = 1 }, "thrown", 7)
			end
			local sent, resyncs = #w.sent, w.resyncs
			for _, call in { w.cmds.canDropWorn, w.cmds.dropWornAt } do
				ok, code = call(w.p, first, spot)
				expect(ok == false and code == "not_allowed", "cap")
			end
			expect(
				w.wornIn("weapon1") == first and w.service:count() == 6 and #w.sent == sent,
				"nothing changed"
			)
			expect(w.resyncs == resyncs + 1, "dropWornAt resyncs a refusal too")
		end,
	},
	{
		name = "dropWornAt: refusals answer a code and never throw, also without the dep",
		run = function(s)
			local w = wornEnv(s)
			local id, sword = w.wear(SPEAR, "weapon1"), w.wear("OldSword", "weapon2")
			local spot = { x = 1, y = 1, z = 1 }
			local function refused(world: any, code: string, ...)
				local before = world.resyncs
				local ok, got = world.cmds.dropWornAt(world.p, ...)
				expect(ok == false and got == code, code .. ", got " .. tostring(got))
				expect(world.resyncs == before + 1 and #world.sent == 0, code .. ": resync, no message")
			end
			refused(w, "unavailable", id, nil)
			refused(w, "not_found", "nothing", spot)
			refused(w, "not_allowed", sword, spot)
			w.alive = false
			refused(w, "not_allowed", id, spot)
			expect(w.cmds.canDropWorn(w.p, id) == false, "dead")
			w.alive = true
			w.pos = nil
			local ok, code = w.cmds.canDropWorn(w.p, id)
			expect(ok == false and code == "unavailable", "no ground position at the player")
			expect(w.wornIn("weapon1") == id and w.wornIn("weapon2") == sword, "nothing left")
			expect(w.service:count() == 0, "no bag")
			w = wornEnv(s, { dropWorn = false })
			id = w.wear(SPEAR, "weapon1")
			ok, code = w.cmds.canDropWorn(w.p, id)
			expect(ok == false and code == "unavailable", "no dep: the check refuses")
			refused(w, "unavailable", id, spot)
			expect(w.wornIn("weapon1") == id, "still worn")
		end,
	},
	{
		name = "dropWornAt: a failed spawn puts the piece into the grid, or spills it when the grid is full",
		run = function(s)
			local spot = { x = 1, y = 1, z = 1 }
			for _, full in { false, true } do
				for _, spawn in
					{
						function(): (any, any, any)
							return false, {}, nil
						end,
						function(): (any, any, any)
							error("boom")
						end,
					}
				do
					local w = wornEnv(s, { spawnDrop = spawn })
					local id = w.wear(SPEAR, "weapon1")
					for _ = 1, if full then 64 else 0 do -- until nothing fits
						w.inv.add(w.p, "OldSword", 1)
					end
					local ok, code = w.cmds.dropWornAt(w.p, id, spot)
					expect(ok == false and code == "unavailable", "refused, got " .. tostring(code))
					expect(w.wornIn("weapon1") == nil, "not back in the hand")
					expect(w.qty(SPEAR) == (if full then 0 else 1), "in the grid when it fits")
					expect(#w.spills == (if full then 1 else 0), "spills: " .. #w.spills)
					expect(not full or w.spills[1][SPEAR] == 1, "the spear is spilled")
					expect(#w.destroyed == 0 and w.resyncs == 1, "one resync")
				end
			end
		end,
	},
	{
		name = "dropWornAt: answers the bag id and hands the details to the bag",
		run = function(s)
			local seen: any = nil
			local w = wornEnv(s)
			local spawnBag = w.service.spawnBag
			w.service.spawnBag = function(
				self: any,
				position: any,
				basket: any,
				kind: any,
				owner: any,
				details: any
			)
				seen = { kind = kind, details = details }
				return spawnBag(self, position, basket, kind, owner, details)
			end
			local details = { flightTime = 1 }
			local ok, code, bagId = w.cmds.dropWornAt(w.p, w.wear(SPEAR, "weapon1"), w.pos, details)
			expect(ok == true and code == nil and bagId == 1, "ok and the id")
			expect(seen.kind == "thrown" and seen.details == details, "kind and details")
			local refused, _, none = w.cmds.dropWornAt(w.p, "nothing", w.pos, details)
			expect(refused == false and none == nil, "no id on a refusal")
		end,
	},
	{
		name = "dropWornAt: a raising spawn that left a bag is an UNKNOWN loss and restores nothing",
		run = function(s)
			local w: any = nil
			w = wornEnv(s, {
				spawnDrop = function(player: any, basket: any, _: any, kind: any): any
					w.service:spawnBag(w.pos, { [basket.itemId] = basket.count }, kind, player.UserId)
					error("after the bag")
				end,
			})
			local id = w.wear(SPEAR, "weapon1")
			local ok, code = w.cmds.dropWornAt(w.p, id, { x = 1, y = 1, z = 1 })
			expect(ok == false and code == "unavailable", "refused, got " .. tostring(code))
			expect(w.warned("UNKNOWN loss"), "reported")
			expect(w.qty(SPEAR) == 0 and w.wornIn("weapon1") == nil and #w.spills == 0, "no second spear")
			expect(w.service:count() == 1, "the bag holds it")
		end,
	},
	{
		name = "G3b-1 layout ops resync on success and on refusal; reject carries the protocol code",
		run = function(s)
			local w = env(s)
			expect(w.inv.add(w.p, "Bread", 1), "add bread")
			local id = w.stackId("Bread")
			w.send({ op = "move", id = id, x = 3, y = 2, rot = 0, rev = w.rev() })
			expect(#w.sent == 0 and w.resyncs == 1, "move ok, resynced")
			local st = w.gate.view(w.p).stacks[1]
			expect(st.x == 3 and st.y == 2, "moved")
			w.send({ op = "move", id = id, x = 63, y = 63, rot = 0, rev = w.rev() })
			expectReject(w, "no_room", "out of bounds")
			expect(w.resyncs == 2, "resync after the refused layout op")
			expect(w.last().rev == w.rev(), "reject carries the current revision")
		end,
	},
	{
		name = "G3b-1 spawnDrop adapter converts {itemId,count} into {[itemId]=count} as a drop bag",
		run = function(s)
			local C = s.commands
			local b = C.toBagBasket({ itemId = "Bread", count = 2, extras = {} })
			expect(b ~= nil and b.Bread == 2, "converted")
			local keys = 0
			for _ in b :: any do
				keys += 1
			end
			expect(keys == 1, "exactly one entry")
			expect(C.toBagBasket({ itemId = "", count = 1 }) == nil, "empty id")
			expect(C.toBagBasket({ itemId = "Bread", count = 0 }) == nil, "zero")
			expect(C.toBagBasket({ itemId = "Bread", count = 0 / 0 }) == nil, "NaN")
			expect(C.toBagBasket("x") == nil, "not a table")
			local calls = {}
			local fake = {
				spawnBag = function(_self: any, pos: any, basket: any, kind: any, owner: any)
					table.insert(calls, { pos = pos, basket = basket, kind = kind, owner = owner })
					return true, {}, 5
				end,
			}
			local spawn = C.makeSpawnDrop(fake, function()
				return { x = 1, y = 2, z = 3 }
			end)
			local ok, cut, bagId = spawn(
				{ UserId = 42 },
				{ itemId = "Wood", count = 3, extras = {} },
				nil,
				"drop"
			)
			expect(ok and next(cut) == nil and bagId == 5, "passes the result through")
			local c = calls[1]
			expect(
				c.kind == "drop" and c.owner == 42 and c.basket.Wood == 3 and c.pos.y == 2,
				"drop bag args"
			)
			local okBad = spawn({ UserId = 42 }, { itemId = "Wood" })
			expect(okBad == false and #calls == 1, "malformed basket never spawns")
			local noPos = C.makeSpawnDrop(fake, function()
				return nil
			end)
			expect(
				noPos({ UserId = 1 }, { itemId = "Wood", count = 1 }) == false and #calls == 1,
				"no position"
			)
		end,
	},
	{
		name = "G3c-2 loot takes: ok sends nothing; codes stay in the closed set (busy/unknown/raise -> unavailable)",
		run = function(s)
			local answer: any = "ok"
			local calls = {}
			local w = env(s, {
				lootTake = function(_p: any, bagId: any, itemId: any, n: any)
					table.insert(calls, { op = "lootTake", bagId = bagId, itemId = itemId, n = n })
					if answer == "raise" then
						error("take boom")
					end
					return answer
				end,
				lootTakeAll = function(_p: any, bagId: any, extra: any)
					table.insert(calls, { op = "lootTakeAll", bagId = bagId, extra = extra })
					if answer == "raise" then
						error("take all boom")
					end
					return answer
				end,
			})
			-- no rev on loot ops: an inventory change in between is not stale
			expect(w.inv.add(w.p, "Bread", 1), "add bread")
			w.send({ op = "lootTake", bagId = 3, itemId = "Wood" })
			expect(#w.sent == 0 and w.resyncs == 0, "ok: no reject and no extra resync")
			expect(
				calls[1].bagId == 3 and calls[1].itemId == "Wood" and calls[1].n == nil,
				"args passed through"
			)
			w.send({ op = "lootTakeAll", bagId = 4 })
			expect(#w.sent == 0 and calls[2].bagId == 4 and calls[2].extra == nil, "takeAll ok")
			for _, code in { "not_found", "not_allowed", "out_of_range", "full", "unavailable" } do
				answer = code
				for _, op in { "lootTake", "lootTakeAll" } do
					w.send({ op = op, bagId = 1, itemId = "Wood" })
					expectReject(w, code, op .. " " .. code)
				end
			end
			for _, code in { "busy", "stale", "bad_request", "rate_limited", "weird", 5, "raise" } do
				answer = code
				for _, op in { "lootTake", "lootTakeAll" } do
					w.send({ op = op, bagId = 1, itemId = "Wood" })
					expectReject(w, "unavailable", op .. " " .. tostring(code))
				end
			end
			answer = nil
			w.send({ op = "lootTake", bagId = 1, itemId = "Wood" })
			expectReject(w, "unavailable", "nil code")
			for _, msg in w.sent do
				expect(msg.code ~= "busy", "busy is never emitted")
			end
			local raised = 0
			for _, t in w.warns do
				if string.find(t, "raised", 1, true) then
					raised += 1
				end
			end
			expect(raised == 2, "both raises reported, got " .. raised)
			expect(w.resyncs == 0, "loot ops never resync from the handler")
			-- a malformed loot command is bad_request and never reaches the service
			local before = #calls
			w.send({ op = "lootTake", bagId = 0, itemId = "Wood" })
			expectReject(w, "bad_request", "bagId 0")
			expect(#calls == before, "not forwarded")
			-- single take: a valid n is passed through, an invalid n is bad_request and not forwarded
			w.cmds.forget(w.p)
			answer = "ok"
			w.send({ op = "lootTake", bagId = 3, itemId = "Wood", n = 1 })
			expect(#calls == before + 1 and calls[#calls].n == 1, "n = 1 passed through")
			w.send({ op = "lootTake", bagId = 3, itemId = "Wood", n = 9999 })
			expect(#calls == before + 2 and calls[#calls].n == 9999, "n = MAX_COUNT passed through")
			for _, bad in { 0, -1, 0 / 0, 1.5, 10000, math.huge, "1", true, {} } do
				w.cmds.forget(w.p)
				local n0 = #calls
				w.send({ op = "lootTake", bagId = 3, itemId = "Wood", n = bad })
				expectReject(w, "bad_request", "n " .. tostring(bad))
				expect(#calls == n0, "invalid n not forwarded: " .. tostring(bad))
			end
		end,
	},
	{
		name = "G3c-2 loot ops cost a rate token each; missing deps answer unavailable",
		run = function(s)
			local taken = 0
			local w = env(s, {
				lootTake = function()
					taken += 1
					return "ok"
				end,
			})
			for _ = 1, 7 do
				w.cmds.handle(w.p, { op = "lootTake", bagId = 1, itemId = "Wood" })
			end
			expect(taken == 5, "burst of 5 admitted, got " .. taken)
			expect(#w.sent == 1 and w.sent[1].code == "rate_limited", "one rate_limited reject")
			local bare = env(s)
			bare.send({ op = "lootTake", bagId = 1, itemId = "Wood" })
			expectReject(bare, "unavailable", "no lootTake dep")
			bare.send({ op = "lootTakeAll", bagId = 1 })
			expectReject(bare, "unavailable", "no lootTakeAll dep")
			bare.send({ op = "lootClose", bagId = 6 })
			local m = bare.last()
			expect(m.t == "lootClosed" and m.bagId == 6, "lootClose answered without a dep")
		end,
	},
	{
		name = "G3c-2 lootClose is answered even when the rate bucket is empty",
		run = function(s)
			local w = env(s, {
				lootTake = function()
					return "ok"
				end,
			})
			for _ = 1, 8 do
				w.cmds.handle(w.p, { op = "lootTake", bagId = 1, itemId = "Wood" })
			end
			local rejects = #w.sent
			expect(rejects == 1 and w.sent[1].code == "rate_limited", "bucket is empty, one reject")
			w.cmds.handle(w.p, { op = "lootClose", bagId = 4 })
			expect(
				#w.sent == rejects + 1 and w.last().t == "lootClosed" and w.last().bagId == 4,
				"lootClosed even while limited"
			)
			w.cmds.handle(w.p, { op = "lootTake", bagId = 1, itemId = "Wood" })
			expect(#w.sent == rejects + 1, "other ops stay silent while limited")
			for _ = 1, 20 do
				w.cmds.handle(w.p, { op = "lootClose", bagId = 4 })
			end
			expect(
				#w.sent == rejects + 1,
				"further closes in the same empty period stay silent (no amplification)"
			)
			-- the bucket refills: an admitted command resets the once-per-period answer
			w.clock += 10
			w.cmds.handle(w.p, { op = "lootTake", bagId = 1, itemId = "Wood" })
			for _ = 1, 8 do
				w.cmds.handle(w.p, { op = "lootTake", bagId = 1, itemId = "Wood" })
			end
			local beforeClose = #w.sent
			w.cmds.handle(w.p, { op = "lootClose", bagId = 5 })
			expect(
				#w.sent == beforeClose + 1 and w.last().t == "lootClosed" and w.last().bagId == 5,
				"a new empty period answers one close again"
			)
			-- forget clears the flag together with the bucket
			w.cmds.forget(w.p)
			w.cmds.handle(w.p, { op = "lootClose", bagId = 6 })
			expect(w.last().t == "lootClosed" and w.last().bagId == 6, "answered after forget")
		end,
	},
	{
		name = "G3c-2 lootClose is never rejected and always answers lootClosed (also non-viewer, raising dep)",
		run = function(s)
			local mode = "ok"
			local closes = {}
			local w = env(s, {
				lootClose = function(_p: any, bagId: any)
					table.insert(closes, bagId)
					if mode == "raise" then
						error("close boom")
					end
					return "not_allowed"
				end,
			})
			w.send({ op = "lootClose", bagId = 9 })
			expect(#w.sent == 1 and w.last().t == "lootClosed" and w.last().bagId == 9, "answered")
			expect(closes[1] == 9, "dep called with the bagId")
			mode = "raise"
			w.send({ op = "lootClose", bagId = 2 })
			expect(
				#w.sent == 2 and w.last().t == "lootClosed" and w.last().bagId == 2,
				"answered after a raise"
			)
			local ok = s.protocol.validateServerMessage(w.last())
			expect(ok ~= nil, "lootClosed passes the client validator")
			for _, msg in w.sent do
				expect(msg.t ~= "reject", "lootClose is never rejected")
			end
			expect(w.resyncs == 0, "no resync")
		end,
	},
	{
		name = "G3c-2 loot ops against the real GroundBagService and grants: take, refusals, close",
		run = function(s)
			local w
			w = env(s, {
				lootTake = function(p: any, bagId: any, itemId: any, n: any)
					return w.service:takeEntry(p, bagId, itemId, n)
				end,
				lootTakeAll = function(p: any, bagId: any)
					return w.service:takeAll(p, bagId)
				end,
				lootClose = function(p: any, bagId: any)
					w.service:closeViewer(p, bagId)
				end,
			})
			local d = w.service.deps
			d.rootPosition = function()
				return w.pos
			end
			d.send = w.deps.send
			d.addBasket = w.grants.addBasket
			d.gridRev = w.gate.revision
			expect(w.inv.add(w.p, "Wood", 1), "inventory not empty")
			local _, _, bagId = w.service:spawnBag(w.pos, { Bread = 2, Herb = 1 }, "drop", 99)
			expect(bagId == 1, "bag spawned")
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread" })
			expectReject(w, "not_allowed", "not a viewer")
			expect(w.service:openViewer(w.p, 1) == "ok" and w.last().t == "loot", "window open")
			local sentBefore = #w.sent
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread" })
			expect(w.qty("Bread") == 2 and w.service:contents(1).Bread == nil, "whole entry granted")
			expect(#w.sent == sentBefore + 1 and w.last().t == "loot", "only the service push, no reject")
			expect(w.last().rev == w.rev(), "push carries the new grid revision")
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread" })
			expectReject(w, "not_found", "already taken")
			w.send({ op = "lootTakeAll", bagId = 1 })
			expectReject(w, "not_allowed", "take all needs an empty inventory")
			-- close a bag the player does not view: still answered, the open window stays
			w.send({ op = "lootClose", bagId = 7 })
			expect(w.last().t == "lootClosed" and w.last().bagId == 7, "non-viewer close answered")
			expect(w.service.viewerOf[w.p] == 1, "open window untouched")
			local before = #w.sent
			w.send({ op = "lootClose", bagId = 1 })
			expect(#w.sent == before + 1, "exactly one message for the close")
			expect(w.last().t == "lootClosed" and w.last().bagId == 1, "viewer close answered")
			expect(w.service.viewerOf[w.p] == nil, "viewer detached")
			w.send({ op = "lootTake", bagId = 1, itemId = "Herb" })
			expectReject(w, "not_allowed", "closed window")
			expect(w.qty("Herb") == 0 and w.service:contents(1).Herb == 1, "nothing taken after close")
			expect(w.resyncs == 0, "no handler resync after loot ops")
		end,
	},
	{
		name = "loot single take end-to-end: n=1 takes one unit per command, n > entry not_found, n = entry removes it",
		run = function(s)
			local w
			w = env(s, {
				lootTake = function(p: any, bagId: any, itemId: any, n: any)
					return w.service:takeEntry(p, bagId, itemId, n)
				end,
			})
			local d = w.service.deps
			d.rootPosition = function()
				return w.pos
			end
			d.send = w.deps.send
			d.addBasket = w.grants.addBasket
			d.gridRev = w.gate.revision
			w.service:spawnBag(w.pos, { Bread = 5, Herb = 1 }, "drop", 99)
			expect(w.service:openViewer(w.p, 1) == "ok", "window open")
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread", n = 1 })
			expect(w.qty("Bread") == 1 and w.service:contents(1).Bread == 4, "1 of 5 taken, 4 left")
			expect(w.last().t == "loot", "push, no reject")
			-- a double click is two commands: each takes at most one unit
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread", n = 1 })
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread", n = 1 })
			expect(w.qty("Bread") == 3 and w.service:contents(1).Bread == 2, "one unit per click")
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread", n = 3 })
			expectReject(w, "not_found", "more than the entry holds")
			expect(w.qty("Bread") == 3 and w.service:contents(1).Bread == 2, "unchanged after not_found")
			w.send({ op = "lootTake", bagId = 1, itemId = "Bread", n = 2 })
			expect(w.qty("Bread") == 5 and w.service:contents(1).Bread == nil, "n = entry removes the entry")
			expect(w.service:contents(1).Herb == 1, "other entries stay")
			-- invalid n never reaches the service
			w.send({ op = "lootTake", bagId = 1, itemId = "Herb", n = 0 })
			expectReject(w, "bad_request", "n = 0")
			expect(w.service:contents(1).Herb == 1 and w.qty("Herb") == 0, "nothing moved")
			-- whole entry path unchanged: no n takes the rest, the bag empties and closes
			w.send({ op = "lootTake", bagId = 1, itemId = "Herb" })
			expect(w.qty("Herb") == 1 and w.service:count() == 0, "whole entry, bag gone")
			expect(w.last().t == "lootClosed", "window closed by the server")
		end,
	},
	{
		name = "G3c-2 guards: EldoriaServer wires the loot deps (addBasket cannot raise after the grant)",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(count(server, "local BAG_OPEN_VIA_PROMPT = true") == 1, "prompt flag ON")
			expect(
				count(server, 'prompt.ActionText = if BAG_OPEN_VIA_PROMPT then "Open" else "Take item"') == 1,
				"ActionText follows the flag"
			)
			local bags = slice(server, "local groundBags = GroundBagService.new(", "\n})\n")
			expect(string.find(bags, "openViaPrompt = BAG_OPEN_VIA_PROMPT", 1, true), "openViaPrompt wired")
			local add = slice(bags, "addBasket = function(player, basket)", "\n\tend,")
			local grantAt = string.find(add, "SurvivorCorePort.addBasket(player, basket)", 1, true)
			local pcallAt = string.find(add, "pcall(function()", 1, true)
			local syncAt = string.find(add, "syncInventory(player)", 1, true)
			expect(
				grantAt and pcallAt and syncAt and grantAt < pcallAt and pcallAt < syncAt,
				"sync pcall-wrapped"
			)
			expect(string.find(bags, "GridInventory.footprint(def, false)", 1, true), "footprint wired")
			expect(string.find(bags, "remote:FireClient(player, message)", 1, true), "send wired")
			expect(string.find(bags, "SurvivorCorePort.revision(player)", 1, true), "gridRev wired")
			local cmds = slice(server, "local inventoryCommands = InventoryCommands.new(", "\n})\n")
			expect(string.find(cmds, "lootTake = function(p, bagId, itemId, n)", 1, true), "lootTake takes n")
			expect(
				string.find(cmds, "groundBags:takeEntry(p, bagId, itemId, n)", 1, true),
				"lootTake wired with n"
			)
			expect(string.find(cmds, "groundBags:takeAll(p, bagId)", 1, true), "lootTakeAll wired")
			expect(string.find(cmds, "groundBags:closeViewer(p, bagId)", 1, true), "lootClose wired")
			local removing = slice(
				server,
				"Players.PlayerRemoving:Connect(function(player)\n\tinventories[player] = nil",
				"\nend)"
			)
			expect(string.find(removing, "groundBags:forgetPlayer(player)", 1, true), "forgetPlayer on leave")
			expect(count(server, 'Instance.new("RemoteEvent")') == 2, "no further RemoteEvent")
		end,
	},
	{
		name = "G3b-2A dropStack ok with a malformed basket warns UNKNOWN loss and never throws",
		run = function(s)
			local evil = setmetatable({}, {
				__index = function()
					error("evil basket")
				end,
			})
			for index, basket in { { itemId = 5, count = "x" }, "junk", evil } do
				local w
				w = env(s, {
					dropStack = function(player: any, id: string, n: any)
						w.grants.dropStack(player, id, n)
						return true, nil, basket
					end,
				})
				expect(w.inv.add(w.p, "Bread", 2), "add bread")
				local id = w.stackId("Bread")
				local ok, err = pcall(w.cmds.handle, w.p, { op = "drop", id = id, rev = w.rev() })
				expect(ok, "variant " .. index .. " threw: " .. tostring(err))
				expectReject(w, "unavailable", "variant " .. index)
				local found = nil
				for _, t in w.warns do
					if string.find(t, "UNKNOWN loss", 1, true) then
						found = t
					end
				end
				expect(found ~= nil, "variant " .. index .. ": UNKNOWN loss warned")
				expect(
					string.find(found, "(7)", 1, true) and string.find(found, id :: string, 1, true),
					"variant " .. index .. ": warn names userId and instanceId: " .. tostring(found)
				)
				if index == 1 then
					expect(string.find(found, "count = x", 1, true), "raw basket fields: " .. found)
				end
				expect(w.service:count() == 0 and #w.spills == 0, "variant " .. index .. ": no bag, no spill")
				expect(w.qty("Bread") == 0, "variant " .. index .. ": nothing restored")
			end
		end,
	},
	{
		name = "G3b-2A spawn raising AFTER creating a bag: UNKNOWN loss, no restore, unavailable",
		run = function(s)
			local w
			w = env(s, {
				spawnDrop = function(player: any, basket: any)
					w.service:spawnBag(w.pos, { [basket.itemId] = basket.count }, "drop", player.UserId)
					error("raised after the bag")
				end,
			})
			expect(w.inv.add(w.p, "Bread", 3), "add bread")
			w.send(dropCmd(w, "Bread"))
			expectReject(w, "unavailable", "raise after bag")
			expect(w.service:count() == 1, "the bag exists")
			expect(w.qty("Bread") == 0 and #w.spills == 0, "not restored, not spilled (no duplication)")
			local found = false
			for _, t in w.warns do
				found = found or string.find(t, "UNKNOWN loss", 1, true) ~= nil
			end
			expect(found, "UNKNOWN loss warned")
			expect(#w.destroyed == 0 and w.resyncs == 1, "no Tool destroyed, resynced")
			-- Unreadable recount after a raise: also no restore.
			local calls = 0
			local w2 = env(s, {
				spawnDrop = function()
					error("boom")
				end,
				countDropBags = function()
					calls += 1
					if calls > 1 then
						error("count boom")
					end
					return 0
				end,
			})
			expect(w2.inv.add(w2.p, "Bread", 2), "add bread")
			w2.send(dropCmd(w2, "Bread"))
			expectReject(w2, "unavailable", "unreadable recount")
			expect(w2.qty("Bread") == 0 and #w2.spills == 0, "unreadable recount restores nothing")
		end,
	},
	{
		name = "G3b-2A ledgerCount nil or raising after a successful spawn warns and keeps the Tools",
		run = function(s)
			for index, ledger in
				{
					function()
						return nil
					end,
					function()
						error("ledger boom")
					end,
				}
			do
				local w = env(s, { ledgerCount = ledger })
				expect(w.inv.add(w.p, "Bread", 2), "add bread")
				w.send(dropCmd(w, "Bread"))
				expect(#w.sent == 0 and w.service:count() == 1, "variant " .. index .. ": dropped")
				expect(#w.destroyed == 0, "variant " .. index .. ": no Tool destroyed")
				local found = false
				for _, t in w.warns do
					found = found or string.find(t, "ledgerCount unavailable after drop", 1, true) ~= nil
				end
				expect(found, "variant " .. index .. ": warned")
				expect(w.resyncs == 1, "variant " .. index .. ": resynced")
			end
		end,
	},
	{
		name = "G3b guards: EldoriaServer requires and constructs InventoryCommands once; drop checks precede the removal",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(
				count(server, "require(script.Parent.InventoryCommands)") == 1,
				"EldoriaServer requires InventoryCommands exactly once"
			)
			expect(count(server, "InventoryCommands.new(") == 1, "InventoryCommands constructed exactly once")
			local text = s.read("src/server/InventoryCommands.luau")
			local body = slice(text, "local function drop(", "local function dispatch(")
			local capAt = string.find(body, "all >= deps.maxBags", 1, true)
			local dropAt = string.find(body, "pcall(source.remove", 1, true)
			local toolsAt = string.find(body, "deps.destroyTools", 1, true)
			local spawnAt = string.find(body, "deps.spawnDrop", 1, true)
			expect(capAt and dropAt and capAt < dropAt, "global cap refused before the removal")
			expect(spawnAt and toolsAt and spawnAt < toolsAt, "tools destroyed after the spawn")
		end,
	},
	{
		name = "G3b-2B guards: InventoryCommand remote wiring in EldoriaServer",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local function at(needle: string): number
				local pos = string.find(server, needle, 1, true)
				assert(pos ~= nil, "missing " .. needle)
				return pos :: number
			end
			-- Exactly one InventoryCommand RemoteEvent, in this file; the second RemoteEvent is WeaponCondition
			-- (server to owner only), created after it.
			expect(count(server, 'Instance.new("RemoteEvent")') == 2, "two RemoteEvents created")
			expect(count(server, '.Name = "InventoryCommand"') == 1, "one InventoryCommand remote")
			-- Order: groundBags and spillPosition exist, then the remote, then onPlayerAdded and its loop.
			local created = at('Instance.new("RemoteEvent")')
			expect(at("local groundBags = GroundBagService.new(") < created, "remote after groundBags")
			expect(at("local function spillPosition(") < created, "remote after spillPosition")
			expect(created < at("local function onPlayerAdded("), "remote before onPlayerAdded")
			expect(
				created < at("Players.PlayerAdded:Connect(onPlayerAdded)"),
				"remote before the player loop"
			)
			-- OnServerEvent connected before Parent; handler pcall-wrapped, no yield in that path.
			local wiring =
				slice(server, 'Instance.new("RemoteEvent")', "inventoryCommandRemote = commandRemote")
			local connectAt = string.find(wiring, "commandRemote.OnServerEvent:Connect(", 1, true)
			local parentAt = string.find(wiring, "commandRemote.Parent = ReplicatedStorage", 1, true)
			expect(connectAt and parentAt and connectAt < parentAt, "OnServerEvent before Parent")
			expect(
				string.find(wiring, "pcall(inventoryCommands.handle, player, raw)", 1, true),
				"handler pcall"
			)
			for _, needle in { "task.wait", "wait(", "WaitForChild", "task.delay", "task.spawn", "yield" } do
				expect(not string.find(wiring, needle, 1, true), "OnServerEvent path uses " .. needle)
			end
			-- syncInventory push: nil message sends nothing; revision recorded only after FireClient.
			local push = slice(server, "local function pushGridSnapshot(", "\nend\n")
			local fireAt = string.find(push, "remote:FireClient(player, msg)", 1, true)
			local recordAt = string.find(push, "lastPushedRev[player] = msg.rev", 1, true)
			expect(fireAt and recordAt and fireAt < recordAt, "revision recorded after FireClient")
			expect(string.find(push, "if msg == nil then\n\t\treturn", 1, true), "nil snapshot sends nothing")
			expect(not string.find(server, "encodeSnapshot", 1, true), "no second encodeSnapshot")
			expect(
				string.find(
					slice(server, "local function syncInventory(", "\nend\n"),
					"pushGridSnapshot(",
					1,
					true
				),
				"syncInventory pushes the grid snapshot"
			)
			-- resync only while the inventory entry exists (no leak after PlayerRemoving).
			local resync = slice(server, "\tresync = function(p)", "\tend,")
			expect(string.find(resync, "if inventories[p] then", 1, true), "resync guarded by inventories[")
			-- Forced pushes: replaceInventory and the CharacterAdded connect (before hookDeath).
			expect(
				string.find(
					slice(server, "local function replaceInventory(", "\nend\n"),
					"syncInventory(player, true)",
					1,
					true
				),
				"replaceInventory force-pushes"
			)
			local charAdded = slice(server, "player.CharacterAdded:Connect(function(character)", "end)")
			local forceAt = string.find(charAdded, "pushGridSnapshot(player, true)", 1, true)
			local hookAt = string.find(charAdded, "hookDeath(player, character)", 1, true)
			expect(forceAt and hookAt and forceAt < hookAt, "CharacterAdded force push before hookDeath")
			-- PlayerRemoving forgets the handler state and the pushed revision.
			local removing = slice(
				server,
				"Players.PlayerRemoving:Connect(function(player)\n\tinventories[player] = nil",
				"end)"
			)
			expect(
				string.find(removing, "inventoryCommands.forget(player)", 1, true),
				"forget on PlayerRemoving"
			)
			expect(
				string.find(removing, "lastPushedRev[player] = nil", 1, true),
				"revision cleared on PlayerRemoving"
			)
		end,
	},
	{
		name = "S2b-2b equip/unequip routing: args, ok answers nothing, resync always, token cost",
		run = function(s)
			local calls = {}
			local w = env(s, {
				equip = function(_p: any, id: any, slot: any)
					table.insert(calls, { "equip", id, slot })
					return true, nil, {}
				end,
				unequip = function(_p: any, slot: any)
					table.insert(calls, { "unequip", slot })
					return true, nil, {}
				end,
			})
			w.send({ op = "equip", id = "c1", slot = "head", rev = w.rev() })
			w.send({ op = "unequip", slot = "head", rev = w.rev() })
			w.send({ op = "equip", id = "c2", rev = w.rev() })
			expect(#calls == 3, "three calls")
			expect(calls[1][2] == "c1" and calls[1][3] == "head", "equip args")
			expect(calls[2][1] == "unequip" and calls[2][2] == "head", "unequip args")
			expect(calls[3][3] == nil, "slot optional")
			expect(#w.sent == 0 and w.resyncs == 3, "no reject, one resync each")
			-- stale: dep not called
			w.send({ op = "equip", id = "c1", rev = w.rev() + 1 })
			expectReject(w, "stale", "stale equip")
			expect(#calls == 3, "stale equip never reaches the dep")
			-- token cost: a burst without clock advance is limited
			local w2 = env(s, {
				equip = function()
					return true, nil, {}
				end,
			})
			for _ = 1, 6 do
				w2.cmds.handle(w2.p, { op = "equip", id = "c1", rev = w2.rev() })
			end
			expectReject(w2, "rate_limited", "equip costs a token")
			expect(w2.resyncs == 5, "five admitted")
		end,
	},
	{
		name = "S2b-2b equip code mapping, raise, missing deps and limbo spill",
		run = function(s)
			for code, want in
				{
					not_found = "not_found",
					full = "full",
					not_allowed = "not_allowed",
					bad_request = "bad_request",
					weird = "unavailable",
					[""] = "unavailable",
				}
			do
				local w = env(s, {
					unequip = function()
						return false, if code == "" then 5 else code, {}
					end,
				})
				w.send({ op = "unequip", slot = "head", rev = w.rev() })
				expectReject(w, want, "code " .. code)
				expect(w.resyncs == 1, "resync after a reject")
			end
			local w = env(s, {
				equip = function()
					error("boom")
				end,
			})
			w.send({ op = "equip", id = "c1", rev = w.rev() })
			expectReject(w, "unavailable", "raise")
			expect(w.resyncs == 1 and #w.warns > 0, "raise resyncs and warns")
			local w3 = env(s)
			w3.send({ op = "equip", id = "c1", rev = w3.rev() })
			expectReject(w3, "unavailable", "missing equip")
			w3.send({ op = "unequip", slot = "head", rev = w3.rev() })
			expectReject(w3, "unavailable", "missing unequip")
			expect(w3.resyncs == 2, "missing deps still resync")
			local w4 = env(s, {
				equip = function()
					return false, "unavailable", { IronHelm = 1, [5] = 2 }
				end,
			})
			w4.send({ op = "equip", id = "c1", rev = w4.rev() })
			expectReject(w4, "unavailable", "limbo")
			expect(#w4.spills == 1 and w4.spills[1].IronHelm == 1, "limbo spilled")
			expect(w4.spills[1][5] == nil, "malformed limbo entry not spilled")
			local w5 = env(s, {
				equip = function()
					return true, nil, {}
				end,
			})
			w5.send({ op = "equip", id = "c1", rev = w5.rev() })
			expect(#w5.spills == 0, "empty limbo not spilled")
		end,
	},
	{
		name = "S2b-2b guards: Port owns the equipment owner; remotes, Port.add, hooks and saves unchanged",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local port = s.read("src/server/EldoriaSurvivorCorePort.luau")
			local cmdsText = s.read("src/server/InventoryCommands.luau")
			for _, needle in { "InventoryGate", "InventoryGrants", "EquipmentOwner", "CooldownGate" } do
				expect(not string.find(server, needle, 1, true), "EldoriaServer names " .. needle)
			end
			expect(count(port, "require(script.Parent.EquipmentOwner)") == 1, "Port requires the owner once")
			local remotes = 0
			for _, path in ipairs(s.listAll("src")) do
				local text = s.read(path)
				if not string.find(path, "NavigationPartyServer", 1, true) then -- counted by NavigationCases
					remotes += count(text, 'Instance.new("RemoteEvent")')
				end
				remotes += count(text, 'Instance.new("RemoteFunction")')
				remotes += count(text, 'Instance.new("UnreliableRemoteEvent")')
				if
					path ~= "src/server/EldoriaSurvivorCorePort.luau"
					and path ~= "src/server/EquipmentOwner.luau"
					and string.find(path, "^src/server/")
				then
					expect(not string.find(text, "EquipmentOwner.new(", 1, true), path .. " builds the owner")
				end
			end
			-- 5: the weather slice removed WeatherChanged, #2 added the one creation helper in
			-- EldoriaSettlement and the realm exit added its one intent remote in ExpeditionWorld.
			-- 6: WeaponCondition in EldoriaServer (server to owner only).
			-- 8: the two Studio-only, display-only remotes of EldoriaSpellCast (SpellCastCases).
			-- 9: the look choice of EldoriaRaceSystem (#338).
			-- 10: the Studio-only test shop RemoteFunction (EldoriaDevShop; no remote outside Studio).
			-- 11: the Studio-only weapon picker (TestPickerCases).
			expect(remotes == 11, "remote count stays 11, got " .. remotes)
			expect(count(port, "Port.add(") == 2, "Port.add( exactly twice")
			local _, subs = string.gsub(port, 'on%("inventory:changed"', "")
			expect(subs == 1, "one inventory:changed subscription")
			for _, text in { server, port, cmdsText, s.read("src/server/EquipmentOwner.luau") } do
				for _, banned in { "SetAsync", "UpdateAsync", "RemoveAsync" } do
					expect(not string.find(text, banned, 1, true), "save write " .. banned)
				end
			end
			-- Wiring order and seams.
			local startAt = string.find(server, "SurvivorCorePort.startEquipment(", 1, true)
			local newAt = string.find(server, "InventoryCommands.new(", 1, true)
			expect(startAt and newAt and startAt < newAt, "startEquipment before InventoryCommands.new")
			local cmds = slice(server, "local inventoryCommands = InventoryCommands.new(", "\n})\n")
			expect(string.find(cmds, "SurvivorCorePort.equip(p, id, slot)", 1, true), "equip wired")
			expect(string.find(cmds, "SurvivorCorePort.unequip(p, slot)", 1, true), "unequip wired")
			local forget = slice(port, "function Port.forget(player)", "\nend\n")
			local eqAt = string.find(forget, "equipment.forget", 1, true)
			local ledAt = string.find(forget, "ledgers[player] = nil", 1, true)
			expect(eqAt and ledAt and eqAt < ledAt, "Port.forget forgets equipment first")
			local snap = slice(port, "function Port.gridSnapshot(", "\nend\n")
			expect(string.find(snap, "pcall(equipment.view, player)", 1, true), "snapshot view under pcall")
			local body = slice(port, "local function replaceBody(", "\nend\n")
			local recAt = string.find(body, "equipment.reconcileReplace", 1, true)
			local setAt = string.find(body, "ledgers[player] =", 1, true)
			expect(recAt and setAt and recAt < setAt, "reconcile before the ledger is set")
			expect(string.find(body, 'reason = "equipped"', 1, true), "reason equipped")
			local death = slice(port, "function Port.drainForDeath(", "\nend\n")
			expect(
				string.find(death, "local wornDrop = dropWornAtDeath(player)", 1, true),
				"death drop merged"
			)
			local worn = slice(port, "local function dropWornAtDeath(", "\nend\n")
			expect(string.find(worn, "equipment.deathDrop(player)", 1, true), "through the owner")
			expect(string.find(worn, "pcall(drop)", 1, true), "a raising owner is reported")
			local loaded = slice(port, "function Port.startEquipment(", "\nend\n")
			expect(string.find(loaded, 'GetAttribute("EldoriaLoadState")', 1, true), "load-state seam")
			local dispatch = slice(cmdsText, "local function dispatch(", "\n\tend\n")
			local staleAt = string.find(dispatch, "cmd.rev ~= currentRevision(player)", 1, true)
			local eqOpAt = string.find(dispatch, "equipOp(player, cmd)", 1, true)
			local dropAt = string.find(dispatch, "drop(player, cmd)", 1, true)
			expect(staleAt and eqOpAt and dropAt and staleAt < eqOpAt and eqOpAt < dropAt, "dispatch order")
		end,
	},
}

return cases
