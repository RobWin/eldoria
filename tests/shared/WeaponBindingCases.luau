--!strict
-- Tests for the weapon records bound to inventory stacks (WeaponInstances stacksFor, releaseStack). The store runs on
-- the real grid gate, grants and vendor Inventory through the real Port functions (cut out of the Port source); then
-- the `stacks` part of the message, the client state and the view. Lune only, no Studio.
-- subject = { instances, rules, defs, items, gate, owner, grid, grants, newVendor, service, core, protocol, outbox, state, view, read, load }.
type Case = { name: string, run: (any) -> () }

local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local SERVER = "src/server/EldoriaServer.server.luau"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function slice(text: string, first: string, last: string): string
	local from = string.find(text, first, 1, true)
	check(from, "missing " .. first)
	local to = string.find(text, last, (from :: number) + #first, true)
	check(to, "missing " .. last .. " after " .. first)
	return string.sub(text, from :: number, (to :: number) - 1)
end

local function ordered(text: string, needles: { string })
	local at = 1
	for _, needle in ipairs(needles) do
		local found = string.find(text, needle, at, true)
		check(found, "missing or out of order: " .. needle)
		at = (found :: number) + #needle
	end
end

local function newApi(s: any): any
	return assert(s.instances.new({ itemRules = s.rules, rows = s.defs.rows }))
end

-- Forces the look of a live record.
local function forge(s: any, record: any, rarity: string, durability: number)
	record.rarity = rarity
	record.condition = (s.rules.newCondition(rarity, s.defs.byId[record.itemId].baseDurability))
	record.condition.durability = durability
end

--[[
	The real grid with the real weapon functions of the Port. w.changed counts bindingsChanged; w.warnings the reports;
	w.fail makes every host call raise. w.worn = the pieces the store takes for worn; here they stay in the grid (the real
	slots are in PortMovementCases and SpearThrowCases).
]]
local function newWorld(s: any): any
	local w: any = { changed = 0, warnings = 0, fail = false, worn = {} }
	local inv, newPlayer = s.newVendor()
	local nextId = 0
	local gate = s.gate.new({
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = s.items.Get,
		newId = function(): string
			nextId += 1
			return "g" .. nextId
		end,
	})
	inv.setCapacityGate(gate)
	local grants = s.grants.new({
		inventory = inv,
		gate = gate,
		itemKnown = function(itemId: string): boolean
			return s.items.Get(itemId) ~= nil
		end,
		isStarter = function(itemId: string): boolean
			return itemId == "OldSword"
		end,
	})
	w.gate, w.grants, w.inv = gate, grants, inv
	w.player = newPlayer(64)
	w.player.UserId = 7
	local port = s.read(PORT)
	w.port = s.load(
		"local Port = {}\n"
			.. slice(port, "local weaponRecords = nil", "-- Every landed hit of the vendor Combat")
			.. slice(port, "function Port.stackIds(player)", "--[[")
			.. slice(port, "local function ready(player)", "function Port.revision(player)")
			.. slice(port, "function Port.dropStack(", "function Port.restoreDropped(")
			.. [[
Port.isLoaded = function() return true end
Port.remove = remove
return Port]],
		{
			started = true,
			gate = gate,
			grants = grants,
			hasInventory = function(): boolean
				return true
			end,
			LoadReadiness = { refusalCode = "unavailable" },
			remove = function(player: any, itemId: string, n: number): boolean
				return inv.remove(player, itemId, n)
			end,
		}
	)
	w.store = newApi(s).newStore(987654321012, s.items.Get, {
		projection = function(player: any): (any, any)
			if w.fail then
				error("no projection")
			end
			return gate.totals(player), w.port.stackIds(player)
		end,
		userId = function(player: any): number
			return player.UserId
		end,
		worn = function(): any
			return w.worn
		end,
		bindingsChanged = function()
			w.changed += 1
		end,
		warn = function()
			w.warnings += 1
		end,
	})
	w.port.setWeaponRecords(w.store)

	function w.join(userId: number): any
		local player = newPlayer(64)
		player.UserId = userId
		return player
	end
	function w.sync()
		w.store.align(w.player)
	end
	function w.give(itemId: string, n: number)
		check(grants.addBasket(w.player, { [itemId] = n }), "the units fit")
		w.sync()
	end
	function w.ids(itemId: string): { string }
		return w.port.stackIds(w.player)[itemId] or {}
	end
	-- "Epic 50" of one cell, "?" without a record.
	function w.cell(id: string): string
		local entry = w.store.stacksFor(w.player)[id]
		return if entry then entry.rarity .. " " .. entry.durability else "?"
	end
	function w.cells(itemId: string): string
		local out = {}
		for _, id in ipairs(w.ids(itemId)) do
			table.insert(out, w.cell(id))
		end
		return table.concat(out, ", ")
	end
	-- Gives the cells of itemId (in id order) these looks, in the format of w.cells.
	function w.paint(itemId: string, looks: string)
		local byMark = {}
		for i, record in ipairs(w.store.recordsFor(w.player, itemId)) do
			record.condition.durability = i
			byMark[i] = record
		end
		local entries = w.store.stacksFor(w.player)
		local records = {}
		for i, id in ipairs(w.ids(itemId)) do
			local entryOfCell = entries[id]
			records[i] = if entryOfCell then byMark[entryOfCell.durability] else nil
		end
		local i = 0
		for rarity, durability in string.gmatch(looks, "(%a+) (%d+)") do
			i += 1
			forge(s, records[i], rarity, tonumber(durability) :: number)
		end
		return records
	end
	function w.drop(id: string): (any, any, any)
		return w.port.dropStack(w.player, id, nil)
	end
	function w.payload(rev: number?): any
		return s.protocol.encode(w.store.conditionsFor(w.player), rev or 1, w.store.stacksFor(w.player))
	end
	-- Every record of the player outside loose, as sorted text.
	function w.all(itemId: string): string
		local out = {}
		for _, list in ipairs({ w.store.recordsFor(w.player, itemId), w.store.stashFor(w.player, itemId) }) do
			for _, record in ipairs(list) do
				table.insert(
					out,
					record.uid
						.. " "
						.. record.rarity
						.. " "
						.. record.damageRoll
						.. " "
						.. record.condition.durability
				)
			end
		end
		table.sort(out)
		return table.concat(out, "; ")
	end
	return w
end

local function entry(rarity: any, durability: any, maxDurability: any): any
	return {
		rarity = rarity,
		durability = durability,
		maxDurability = maxDurability,
		broken = durability == 0,
		damage = 7,
	}
end

local function message(stacks: any, rev: number?): any
	return { t = "weaponCondition", rev = rev or 1, items = {}, stacks = stacks }
end

local SPEAR = "SpearHuman"
local HERE = { x = 0, y = 0, z = 0 }

--[[
	Real ground bags on the world above. b.throw() throws the only worn spear of w.player and returns bag id and record;
	b.take(player, bagId) = the loot window, b.records(player). b.raise makes a grant raise "before" or "after" the units
	arrive.
]]
local function newBags(s: any, w: any): any
	local b: any = { now = 0, timers = {}, raise = nil }
	local noop = function() end
	local function yes(): boolean
		return true
	end
	local function granted(player: any, basket: any): (boolean, any)
		if b.raise == "before" then
			error("before the grant")
		end
		local ok, code = w.grants.addBasket(player, basket)
		w.store.align(player) -- the sync inside the grant of EldoriaServer
		if b.raise == "after" then
			error("after the grant")
		end
		return ok, code
	end
	b.service = s.service.new({
		core = s.core,
		addUpTo = function(player: any, itemId: string, n: number): number
			return if granted(player, { [itemId] = n }) then n else 0
		end,
		addBasket = granted,
		adoptRecord = w.store.adopt,
		drainForDeath = noop,
		notify = noop,
		resync = w.store.align,
		send = noop,
		now = function(): number
			return b.now
		end,
		delay = function(seconds: number, run: any): any
			local timer = { at = b.now + seconds, run = run }
			table.insert(b.timers, timer)
			return timer
		end,
		cancel = function(timer: any)
			timer.run = noop
		end,
		makeVisual = function(): any
			return { Destroy = noop, reveal = noop }
		end,
		isAlive = yes,
		rootPosition = function(): any
			return HERE
		end,
		itemKnown = yes,
		isInventoryEmpty = function(): boolean
			return false
		end,
		tryAcquire = yes,
		forgetCooldown = noop,
	})
	function b.advance(seconds: number)
		b.now += seconds
		for _, timer in ipairs(b.timers) do
			if timer.at <= b.now then
				local run = timer.run
				timer.run = noop
				run()
			end
		end
	end
	function b.records(player: any): { any }
		return w.store.recordsFor(player, SPEAR)
	end
	-- As the provider of EldoriaServer: swing, drop, bag, hand-over.
	function b.throw(): (number, any)
		local id = w.ids(SPEAR)[1]
		w.worn = { { slot = "weapon1", itemId = SPEAR, instanceId = id } }
		local record = w.store.swing(w.player, SPEAR, id)
		check(w.drop(id), "it leaves")
		w.worn = {}
		local _, _, bagId = b.service:spawnBag(HERE, { [SPEAR] = 1 }, "thrown", 7)
		b.service:attachRecord(bagId, function(): any
			return w.store.takeThrown(w.player)
		end)
		w.sync()
		return bagId, record
	end
	function b.take(player: any, bagId: number): string
		b.service:openViewer(player, bagId)
		return b.service:takeEntry(player, bagId, SPEAR)
	end
	return b
end

local function newThrow(s: any): (any, any, any)
	local w = newWorld(s)
	w.give(SPEAR, 1)
	forge(s, w.store.recordsFor(w.player, SPEAR)[1], "Epic", 37)
	return w, newBags(s, w), w.join(8)
end

-- Fills the grid so that no spear fits; returns the function that makes room again.
local function fill(w: any, player: any): () -> ()
	local n = 0
	while w.grants.addBasket(player, { [SWORD] = 1 }) do
		n += 1
	end
	while w.grants.addBasket(player, { [DAGGER] = 1 }) do
		n += 1
	end
	check(n > 0, "filled")
	return function()
		for _, stack in ipairs(w.gate.view(player).stacks) do
			w.grants.dropStack(player, stack.instanceId, nil)
		end
	end
end

local cases: { Case } = {
	{
		name = "thrown spear: whoever picks it up gets exactly its record, once, also after the thrower left",
		run = function(s)
			for _, way in ipairs({ "window", "prompt", "thrower left", "own" }) do
				local w, b, other = newThrow(s)
				local bagId, record = b.throw()
				eq(#b.records(w.player), 0, way .. ": gone from the thrower")
				if way == "thrower left" then
					w.store.releasePlayer(w.player)
				end
				local taker = if way == "own" then w.player else other
				if way == "prompt" then
					b.service:pickupOne(taker, bagId, SPEAR)
				else
					eq(b.take(taker, bagId), "ok", way)
				end
				local got = b.records(taker)
				check(#got == 1 and got[1] == record, way .. ": the same record")
				eq(record.condition.durability .. record.rarity, "37Epic", way .. ": with its state")
				eq(b.take(w.player, bagId), "not_found", way .. ": no second pickup")
				eq(b.service:count(), 0, way .. ": the bag is gone")
				-- Another spear for the thrower never finds the record again.
				if way ~= "own" then
					check(w.grants.addBasket(w.player, { [SPEAR] = 1 }), "another one")
					w.sync()
					check(b.records(w.player)[1] ~= record, way .. ": not a second time")
				end
			end
		end,
	},
	{
		name = "thrown spear: a full inventory leaves spear and record in the bag; an own loose record stays apart",
		run = function(s)
			for _, way in ipairs({ "window", "prompt" }) do
				local w, b, other = newThrow(s)
				local bagId, record = b.throw()
				local function pick()
					if way == "prompt" then
						b.service:pickupOne(other, bagId, SPEAR)
					else
						b.take(other, bagId)
					end
				end
				local room = fill(w, other)
				pick()
				pick()
				check(b.service:contents(bagId)[SPEAR] == 1, way .. ": still there")
				check(b.service.bags[bagId].record == record, way .. ": with its record")
				eq(#b.records(other), 0, way .. ": nothing arrived")
				room()
				pick()
				check(b.records(other)[1] == record, way .. ": arrives when there is room")
			end
		end,
	},
	{
		name = "thrown spear: a unit without a record cannot steal the one of a refused pickup",
		run = function(s)
			local w, b, other = newThrow(s)
			local bagId, record = b.throw()
			-- 64 records are the cap, so the spear in the grid has none.
			w.store.importStash(other, {
				[DAGGER] = (function(): any
					local list = {}
					for i = 1, 64 do
						local roll = s.items.Get(DAGGER).Damage
						list[i] = { rarity = "Common", damageRoll = roll, durability = 1 }
					end
					return list
				end)(),
			})
			check(w.grants.addBasket(other, { [SPEAR] = 1 }), "a spear beyond the cap")
			w.store.align(other)
			eq(#b.records(other), 0, "without a record")
			fill(w, other)
			eq(b.take(other, bagId), "full", "refused")
			check(
				b.service.bags[bagId].record == record and #b.records(other) == 0,
				"the record stays in the bag"
			)
		end,
	},
	{
		name = "thrown spear: a raising grant never doubles the record",
		run = function(s)
			for _, when in ipairs({ "before", "after" }) do
				local w, b, other = newThrow(s)
				local bagId, record = b.throw()
				b.raise = when
				eq(b.take(other, bagId), "unavailable", when)
				b.raise = nil
				eq(b.service:count(), 0, when .. ": the bag is gone (unknown grant)")
				eq(#b.records(other), if when == "after" then 1 else 0, when .. ": record only with the unit")
				for _, player in ipairs({ w.player, other }) do
					check(w.grants.addBasket(player, { [SPEAR] = 1 }), "another one")
					w.store.align(player)
				end
				local found = 0
				for _, player in ipairs({ w.player, other }) do
					for _, held in ipairs(b.records(player)) do
						found += if held == record then 1 else 0
					end
				end
				eq(found, if when == "after" then 1 else 0, when .. ": never twice")
			end
		end,
	},
	{
		name = "thrown spear: a raising prompt pickup drops the record from the bag, so nobody can get it twice",
		run = function(s)
			local w, b, other = newThrow(s)
			local bagId, record = b.throw()
			b.raise = "after"
			b.service:pickupOne(other, bagId, SPEAR)
			b.raise = nil
			eq(b.records(other)[1], record, "the unit had already taken it")
			eq(b.service.bags[bagId].record, nil, "so the bag has none any more")
			eq(#b.records(w.player), 0, "nor has the thrower")
		end,
	},
	{
		name = "thrown spear: it lies for 300 s; expiry and eviction end the record with the bag",
		run = function(s)
			for _, way in ipairs({ "expiry", "eviction" }) do
				local w, b, other = newThrow(s)
				local bagId, record = b.throw()
				local bag = b.service.bags[bagId]
				if way == "expiry" then
					b.advance(299)
					check(b.service:contents(bagId), "still there after 299 s")
					b.advance(1)
				else
					for i = 1, s.core.MAX_BAGS do
						b.service:spawnBag(HERE, { Wood = 1 }, "death", 100 + i)
					end
				end
				eq(b.service:contents(bagId), nil, way)
				eq(bag.record, nil, way .. ": no record left")
				eq(b.take(other, bagId), "not_found", way .. ": nothing to take")
				w.give(SPEAR, 1)
				check(b.records(w.player)[1] ~= record, way .. ": not back at the thrower")
			end
		end,
	},
	{
		name = "thrown spear: the thrower's hit wears it once; after another player took it never again",
		run = function(s)
			local w, b, other = newThrow(s)
			local bagId, record = b.throw()
			local ctx = { attacker = w.player, weapon = SPEAR, source = "throw", damage = 5 }
			w.store.wearHit(ctx)
			w.store.wearHit(ctx)
			eq(record.condition.durability, 37 - s.rules.WEAR.hit, "one throw, one hit")
			eq(b.take(other, bagId), "ok", "taken")
			w, b, other = newThrow(s)
			bagId, record = b.throw() -- a miss
			eq(b.take(other, bagId), "ok", "taken")
			for _, source in ipairs({ "throw", "melee" }) do
				w.store.wearHit({ attacker = w.player, weapon = SPEAR, source = source, damage = 5 })
			end
			eq(record.condition.durability, 37, "a later hit of the thrower")
			local id = w.port.stackIds(other)[SPEAR][1]
			w.worn = { { slot = "weapon1", itemId = SPEAR, instanceId = id } }
			check(w.store.swing(other, SPEAR, id) == record, "the new owner swings it")
			w.store.wearHit({ attacker = other, weapon = SPEAR, source = "melee", damage = 5 })
			eq(record.condition.durability, 37 - s.rules.WEAR.hit, "and wears it")
		end,
	},
	{
		name = "thrown spear: attachRecord takes the record only for a live thrown bag; an ordinary drop keeps the old rule",
		run = function(s)
			local w, b, other = newThrow(s)
			local bagId, record = b.throw()
			local asked = 0
			local function take(): any
				asked += 1
				return record
			end
			local _, _, dropId = b.service:spawnBag(HERE, { [SPEAR] = 1 }, "drop", 7)
			for _, id in ipairs({ bagId, dropId, 99, "x" } :: { any }) do
				eq(b.service:attachRecord(id, take), false, "refused " .. tostring(id))
			end
			eq(asked, 0, "nothing was taken from the owner")
			eq(b.take(other, dropId), "ok", "the ordinary bag")
			check(b.records(other)[1] ~= record, "rolls a new record")
			eq(w.store.takeThrown(w.player), nil, "handed over once")
			eq(b.take(other, bagId), "ok", "the thrown one")
			check(table.find(b.records(other), record), "comes with its own")
		end,
	},
	{
		name = "weapon binding: every rolled weapon has maxStack 1, so a cell is one unit",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				eq(s.items.Get(row.id).maxStack, 1, row.id)
			end
			local w = newWorld(s)
			w.give(DAGGER, 4)
			eq(#w.ids(DAGGER), 4, "four units, four stacks")
			check(not string.find(w.cells(DAGGER), "?", 1, true), "each with a record")
		end,
	},
	{
		name = "weapon binding: stays over move, rotate, sync, other items and more units",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 3)
			w.paint(DAGGER, "Common 11, Epic 12, Rare 13")
			local ids = w.ids(DAGGER)
			local function same(what: string)
				w.sync()
				eq(
					w.cell(ids[1]) .. ", " .. w.cell(ids[2]) .. ", " .. w.cell(ids[3]),
					"Common 11, Epic 12, Rare 13",
					what
				)
			end
			w.changed = 0
			same("sync")
			check(w.gate.layout(w.player, { kind = "move", id = ids[2], x = 7, y = 3, rot = 0 }), "move")
			same("move")
			check(w.gate.layout(w.player, { kind = "rotate", id = ids[2] }), "rotate")
			same("rotate")
			w.give("Wood", 5)
			w.give("LeatherCap", 1)
			local cap = w.ids("LeatherCap")[1]
			local function wear(request: any): boolean
				local planned = w.gate.planEquipment(w.player, request)
				return planned ~= nil and w.inv.commitPlanned(w.player, planned) == true
			end
			check(wear({ equip = { instanceId = cap, slot = "head" } }), "armor is worn")
			same("equip")
			check(wear({ unequip = { cap } }), "and taken off")
			same("unequip")
			eq(w.changed, 0, "no binding changed, nothing marked")
			w.give(DAGGER, 2)
			same("two more")
			eq(w.changed, 1, "the new cells are marked")
			eq(w.warnings, 0, "no report")
		end,
	},
	{
		name = "weapon binding: dropping the Epic cell takes the Epic; the Common stays on its cell",
		run = function(s)
			for _, order in ipairs({ { "Epic", "Common" }, { "Common", "Epic" } }) do
				for dropped = 1, 2 do
					local w = newWorld(s)
					w.give(DAGGER, 2)
					w.paint(DAGGER, order[1] .. " 21, " .. order[2] .. " 22")
					local ids = w.ids(DAGGER)
					local before = w.all(DAGGER)
					local ok, code, basket = w.drop(ids[dropped])
					check(ok == true and code == nil, "dropped")
					eq(basket.itemId .. basket.count, DAGGER .. "1", "the basket is passed through")
					local kept = 3 - dropped
					eq(w.cell(ids[kept]), order[kept] .. " " .. (20 + kept), "the other cell is unchanged")
					eq(w.cell(ids[dropped]), "?", "the dropped cell has none")
					-- The owner takes it back: a new stack id, the same record.
					check(w.grants.restoreDropped(w.player, basket), "retaken")
					w.sync()
					local now = w.ids(DAGGER)
					local fresh = if now[1] == ids[kept] then now[2] else now[1]
					check(fresh ~= ids[dropped], "a new stack id")
					eq(w.cell(fresh), order[dropped] .. " " .. (20 + dropped), "the same record")
					eq(w.cell(ids[kept]), order[kept] .. " " .. (20 + kept), "still unchanged")
					eq(w.all(DAGGER), before, "same records, rolls and wear")
				end
			end
		end,
	},
	{
		name = "weapon binding: after several drops the newest record comes back first",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 3)
			w.paint(DAGGER, "Epic 1, Rare 2, Common 3")
			local before = w.all(DAGGER)
			local ids = w.ids(DAGGER)
			w.drop(ids[1])
			w.drop(ids[2])
			w.give(DAGGER, 1) -- whichever bag it was
			eq(w.store.bestFor(w.player, DAGGER).rarity, "Rare", "the last one dropped")
			w.give(DAGGER, 1)
			eq(w.all(DAGGER), before, "all of them in the end")
		end,
	},
	{
		name = "weapon binding: an unpinned removal takes the worst record and the highest id, then binds again",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 3)
			w.paint(DAGGER, "Common 31, Rare 32, Epic 33")
			local ids = w.ids(DAGGER)
			check(w.port.remove(w.player, DAGGER, 1), "craft, death and the like")
			w.sync()
			eq(table.concat(w.ids(DAGGER), " "), ids[1] .. " " .. ids[2], "the highest id is gone")
			eq(w.cells(DAGGER), "Epic 33, Rare 32", "the Common record left; its cell shows the Epic now")
			-- Same towards the stash, without a sync in between.
			w.port.stashRemove(w.player, DAGGER, 1)
			eq(w.cells(DAGGER), "Epic 33", "the worst was stored")
			eq(w.store.stashFor(w.player, DAGGER)[1].rarity, "Rare", "stash")
			w.port.stashGrant(w.player, DAGGER, 1, function()
				return w.grants.addBasket(w.player, { [DAGGER] = 1 })
			end)
			eq(w.cells(DAGGER), "Epic 33, Rare 32", "back on a new cell")
		end,
	},
	{
		name = "weapon binding: more units than records leaves ? cells; they fill up as soon as a record exists",
		run = function(s)
			local w = newWorld(s)
			local low = s.instances.rollRange(s.items.Get(DAGGER).Damage)
			local arrived = {}
			for i = 1, s.instances.MAX_RECORDS_PER_PLAYER - 2 do
				arrived[i] = { rarity = "Common", damageRoll = low, durability = 1 }
			end
			w.store.importStash(w.player, { [DAGGER] = arrived })
			w.give(SWORD, 3)
			eq(#w.store.recordsFor(w.player, SWORD), 2, "the cap refuses the third")
			w.paint(SWORD, "Rare 41, Common 42")
			local ids = w.ids(SWORD)
			eq(w.cells(SWORD), "Rare 41, Common 42, ?", "the last id has none")
			check(w.drop(ids[3]), "a unit without a record")
			eq(w.cells(SWORD), "Rare 41, Common 42", "the others keep theirs")
			w.give(SWORD, 1)
			w.store.clearStash(w.player)
			w.sync()
			check(not string.find(w.cells(SWORD), "?", 1, true), "room again: the unit is rolled")
			check(
				string.find(w.cells(SWORD), "Rare 41, Common 42", 1, true) == 1,
				"the first two are unchanged"
			)
		end,
	},
	{
		name = "weapon binding: best-first in string order of the ids, whatever order the host lists them in",
		run = function(s)
			local results = {}
			for _, ids in ipairs({ { "g9", "g10", "g11" }, { "g11", "g9", "g10" } }) do
				local player = {}
				local listed: any = {}
				local store = newApi(s).newStore(5, s.items.Get, {
					projection = function(): (any, any)
						return { [DAGGER] = 3 }, listed
					end,
					userId = function(): number
						return 1
					end,
				})
				store.align(player)
				eq(next(store.stacksFor(player)), nil, "no stack ids, no bindings")
				local records = store.recordsFor(player, DAGGER)
				forge(s, records[1], "Common", 1)
				forge(s, records[2], "Epic", 0) -- broken
				forge(s, records[3], "Rare", 3)
				listed[DAGGER] = ids
				store.align(player)
				local got = store.stacksFor(player)
				table.insert(results, got.g10.rarity .. " " .. got.g11.rarity .. " " .. got.g9.rarity)
				check(got.g9.broken and not got.g10.broken, "broken flag")
			end
			eq(results[1], "Rare Common Epic", "unbroken first, then rarity")
			eq(results[2], results[1], "the same")
		end,
	},
	{
		name = "weapon binding: drop, retake, stash and withdrawal conserve the records; no wear is lost",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 4)
			w.paint(DAGGER, "Epic 0, Rare 2, Common 3, Uncommon 4")
			local before = w.all(DAGGER)
			for round = 1, 12 do
				local ids = w.ids(DAGGER)
				local ok, _, basket = w.drop(ids[round % #ids + 1])
				check(ok, "drop")
				w.port.stashRemove(w.player, DAGGER, 2)
				check(w.grants.restoreDropped(w.player, basket), "retake")
				w.sync()
				w.port.stashGrant(w.player, DAGGER, 2, function()
					return w.grants.addBasket(w.player, { [DAGGER] = 2 })
				end)
				eq(w.all(DAGGER), before, "round " .. round)
				check(not string.find(w.cells(DAGGER), "?", 1, true), "every cell is bound")
			end
			-- A reload gives every stack a new id.
			local old = w.ids(DAGGER)
			w.grants.replace(w.player, { [DAGGER] = 4 })
			w.sync()
			eq(w.all(DAGGER), before, "reload")
			for _, id in ipairs(old) do
				eq(w.cell(id), "?", "the old binding is gone")
			end
			eq(w.cells(DAGGER), "Rare 2, Uncommon 4, Common 3, Epic 0", "best-first on the new ones")
		end,
	},
	{
		name = "weapon binding: hits use and wear the best record, which shows on its own cell",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 2)
			local records = w.paint(DAGGER, "Common 51, Epic 52")
			eq(w.store.swing(w.player, DAGGER), records[2], "the best one")
			w.store.wearHit({ attacker = w.player, weapon = DAGGER, source = "melee", damage = 1 })
			eq(w.cells(DAGGER), "Common 51, Epic 51", "only the Epic cell is worn")
		end,
	},
	{
		name = "weapon throw: swing names the record of the held stack, best or not; it wears after it left and returns worn",
		run = function(s)
			for index, look in ipairs({ "Epic", "Common" }) do
				local w = newWorld(s)
				w.give(SPEAR, 2)
				local records = w.paint(SPEAR, "Epic 41, Common 42")
				local held, other = records[index], records[3 - index]
				local ids = w.ids(SPEAR)
				w.worn = { { slot = "weapon1", itemId = SPEAR, instanceId = ids[index] } }
				local record = w.store.swing(w.player, SPEAR, ids[index])
				check(record == held and record.rarity == look, "the held one, not the best one")
				check(w.drop(ids[index]), "it leaves")
				w.worn = {}
				local left = w.store.recordsFor(w.player, SPEAR)
				check(#left == 1 and left[1] == other, "the other record stayed")
				check(w.store.stacksFor(w.player)[ids[3 - index]], "on its own stack")
				-- The hit comes after the item left.
				local before, untouched = held.condition.durability, other.condition.durability
				w.store.wearHit({ attacker = w.player, weapon = SPEAR, source = "throw", damage = 5 })
				eq(held.condition.durability, before - s.rules.WEAR.hit, "the thrown one wears")
				eq(other.condition.durability, untouched, "the other one does not")
				w.give(SPEAR, 1)
				check(table.find(w.store.recordsFor(w.player, SPEAR), held), "picked up again")
				eq(held.condition.durability, before - s.rules.WEAR.hit, "still worn")
			end
		end,
	},
	{
		name = "weapon throw: only a throw or a melee hit wears; a stack that is not worn gives no record and forgets the last",
		run = function(s)
			local w = newWorld(s)
			w.give(SPEAR, 2)
			local ids = w.ids(SPEAR)
			w.worn = { { slot = "weapon1", itemId = SPEAR, instanceId = ids[1] } }
			local record = w.store.swing(w.player, SPEAR, ids[1])
			local full = record.condition.durability
			local function hit(source: string)
				w.store.wearHit({ attacker = w.player, weapon = SPEAR, source = source, damage = 5 })
			end
			hit("bow")
			eq(record.condition.durability, full, "another source")
			hit("throw")
			eq(record.condition.durability, full - s.rules.WEAR.hit, "throw")
			eq(w.store.swing(w.player, SPEAR, ids[2]), nil, "a grid spear is not thrown")
			hit("throw")
			eq(record.condition.durability, full - s.rules.WEAR.hit, "forgotten")
		end,
	},
	{
		name = "weapon binding: a refused or raising drop keeps the item and the binding",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 2)
			w.give("OldSword", 1)
			w.paint(DAGGER, "Common 61, Epic 62")
			local ids = w.ids(DAGGER)
			local before = w.all(DAGGER)
			local ok, code = w.port.dropStack(w.player, "nothing", nil)
			check(ok == false and code == "not_found", "unknown stack")
			ok, code = w.port.dropStack(w.player, ids[2], 2)
			check(ok == false and code == "not_found", "more than the stack holds")
			ok, code = w.port.dropStack(w.player, w.ids("OldSword")[1], nil)
			check(ok == false and code == "not_allowed", "starter")
			ok, code = w.port.dropStack(w.player, nil, nil)
			check(ok == false and code == "bad_request", "no id")
			local raised = pcall(w.store.releaseStack, w.player, ids[2], function()
				error("boom")
			end)
			check(not raised, "an error of the removal itself is passed on")
			eq(w.cells(DAGGER), "Common 61, Epic 62", "bindings")
			eq(w.all(DAGGER), before, "records")
			eq(w.gate.totals(w.player)[DAGGER], 2, "units")
		end,
	},
	{
		name = "weapon binding: a record error after the removal still returns the basket, so nothing is lost",
		run = function(s)
			local w = newWorld(s)
			w.give(DAGGER, 2)
			w.paint(DAGGER, "Common 71, Epic 72")
			local before = w.all(DAGGER)
			w.fail = true
			local ok, _, basket = w.drop(w.ids(DAGGER)[2])
			check(ok == true and basket.count == 1, "the drop is a success")
			check(w.warnings > 0, "reported")
			w.fail = false
			w.sync()
			eq(w.cells(DAGGER), "Common 71", "the right record left")
			check(w.grants.restoreDropped(w.player, basket), "the handler can put it back")
			w.sync()
			eq(w.all(DAGGER), before, "same records")
		end,
	},
	{
		name = "weapon binding: every step that rebinds reports it; a raising listener does no harm",
		run = function(s)
			local w = newWorld(s)
			local function marks(what: string, step: () -> ())
				w.changed = 0
				step()
				check(w.changed > 0, what .. " must mark")
			end
			marks("a new find", function()
				w.port.newFind(w.player, function()
					return w.grants.addBasket(w.player, { [DAGGER] = 3 })
				end)
			end)
			marks("a drop", function()
				w.drop(w.ids(DAGGER)[1])
			end)
			marks("a deposit", function()
				w.port.stashRemove(w.player, DAGGER, 1)
			end)
			marks("a withdrawal", function()
				w.port.stashGrant(w.player, DAGGER, 1, function()
					return w.grants.addBasket(w.player, { [DAGGER] = 1 })
				end)
			end)
			w.changed = 0
			w.sync()
			eq(w.changed, 0, "nothing changed")
			local store = newApi(s).newStore(5, s.items.Get, {
				projection = function(): (any, any)
					return { [DAGGER] = 1 }, { [DAGGER] = { "g1" } }
				end,
				userId = function(): number
					return 1
				end,
				bindingsChanged = function()
					error("listener")
				end,
			})
			local player = {}
			store.align(player)
			check(store.stacksFor(player).g1, "bound")
		end,
	},
	{
		name = "weapon binding: only the own stacks, gone after leaving; no uid, serial or roll",
		run = function(s)
			local a, b = { id = 1 }, { id = 2 }
			local ids: any = { [a] = { [DAGGER] = { "g1" } }, [b] = { [SWORD] = { "g2" } } }
			local store = newApi(s).newStore(5, s.items.Get, {
				projection = function(player: any): (any, any)
					local counts = {}
					for itemId, list in pairs(ids[player]) do
						counts[itemId] = #list
					end
					return counts, ids[player]
				end,
				userId = function(player: any): number
					return player.id
				end,
			})
			store.align(a)
			store.align(b)
			local own = store.stacksFor(a)
			check(own.g1 and not own.g2, "a")
			check(store.stacksFor(b).g2 and not store.stacksFor(b).g1, "b")
			eq(next(store.stacksFor({})), nil, "an unknown player")
			local allowed =
				{ rarity = true, durability = true, maxDurability = true, broken = true, damage = true }
			local sent = s.protocol.encode(store.conditionsFor(a), 1, own)
			for _, e in ipairs({ own.g1, sent.stacks.g1 }) do
				for key in pairs(e) do
					check(allowed[key], "leaks " .. tostring(key))
				end
			end
			local record = store.recordsFor(a, DAGGER)[1]
			local durability = record.condition.durability
			own.g1.durability = -5
			eq(record.condition.durability, durability, "a copy")
			store.releasePlayer(a)
			eq(next(store.stacksFor(a)), nil, "a left")
			check(store.stacksFor(b).g2, "b stays")
		end,
	},
	{
		name = "weapon binding message: stacks round trip, caps, bad ids, fields and values; absent stays absent",
		run = function(s)
			local P = s.protocol
			local good = entry("Rare", 5, 10)
			local got = assert(P.validate(P.encode({}, 3, { g1 = good })))
			check(got.stacks.g1.rarity == "Rare" and got.stacks.g1 ~= good, "a copy")
			eq(assert(P.validate(P.encode({}, 3))).stacks, nil, "an old server sends none")
			check(assert(P.validate(P.encode({}, 3, {}))).stacks, "an empty table is not absent")
			local function bad(what: string, stacks: any)
				check(not P.validate(message(stacks)), what .. " must be rejected")
			end
			local function changed(key: any, value: any): any
				local e = table.clone(good)
				e[key] = value
				return { g1 = e }
			end
			bad("no table", 5)
			bad("numeric id", { good })
			bad("empty id", { [""] = good })
			bad("long id", { [string.rep("g", 65)] = good })
			check(P.validate(message({ [string.rep("g", 64)] = good })), "64 characters fit")
			bad("entry is no table", { g1 = 5 })
			for _, key in ipairs({ "uid", "serial", "damageRoll", "itemId" }) do
				bad("field " .. key, changed(key, 1))
			end
			bad("array part", changed(1, 1))
			bad("Legendary", changed("rarity", "Legendary"))
			bad("no rarity", changed("rarity", nil))
			bad("above the maximum", changed("durability", 11))
			bad("NaN", changed("durability", 0 / 0))
			bad("infinite", changed("maxDurability", math.huge))
			bad("broken as number", changed("broken", 1))
			bad("no damage", changed("damage", nil))
			bad("half damage", changed("damage", 1.5))
			local many: any = {}
			for i = 1, 64 do
				many["g" .. i] = good
			end
			check(P.validate(message(many)), "64 fit")
			many.g65 = good
			bad("65", many)
			many.g65 = entry("Common", 0, 10)
			many[string.rep("g", 65)] = good
			many.g66 = entry("Legendary", 1, 1)
			local cut = P.encode({}, 1, many)
			check(P.validate(cut), "encode never sends what the client refuses")
			check(cut.stacks.g64 and not cut.stacks.g65 and not cut.stacks.g66, "the broken one is cut")
			-- The caps are separate.
			local list = {}
			for i = 1, 64 do
				list[i] = table.clone(good)
				list[i].damage = 1
			end
			many.g65, many.g66 = nil, nil
			check(P.validate(P.encode({ [DAGGER] = list }, 1, many)), "64 entries and 64 stacks")
		end,
	},
	{
		name = "weapon binding outbox: sent when only the stack ids change, not when nothing changed",
		run = function(s)
			local w = newWorld(s)
			local now, sent = 100, {}
			local box = s.outbox.new({
				clock = function(): number
					return now
				end,
				build = function(_player: any, rev: number): any
					return w.payload(rev)
				end,
				send = function(_player: any, msg: any): boolean
					table.insert(sent, msg)
					return true
				end,
				same = s.protocol.samePayload,
				empty = s.protocol.encode({}, 0, {}),
			})
			local function flush(): string
				now += 1
				box.markDirty(w.player)
				return box.flush(w.player)
			end
			eq(flush(), "unchanged", "nothing owned at the start")
			w.give(DAGGER, 1)
			eq(flush(), "sent", "first")
			eq(flush(), "unchanged", "same")
			local old = w.ids(DAGGER)[1]
			local _, _, basket = w.drop(old)
			w.grants.restoreDropped(w.player, basket)
			w.sync()
			eq(flush(), "sent", "dropped and retaken within one interval")
			local a, b = sent[1], sent[2]
			eq(b.rev, a.rev + 1, "next revision")
			a.stacks, b.stacks = nil, nil
			check(s.protocol.samePayload(a, b), "the lists per itemId are equal")
			local P = s.protocol
			local base = P.encode({}, 1, { g1 = entry("Rare", 5, 10) })
			check(
				P.samePayload(base, P.encode({}, 9, { g1 = entry("Rare", 5, 10) })),
				"the revision is ignored"
			)
			for _, stacks in
				ipairs({
					{},
					{ g2 = entry("Rare", 5, 10) },
					{ g1 = entry("Rare", 4, 10) },
					{ g1 = entry("Epic", 5, 10) },
					{ g1 = entry("Rare", 5, 10), g2 = entry("Rare", 5, 10) },
				} :: { any })
			do
				check(not P.samePayload(base, P.encode({}, 1, stacks)), "differs")
				check(not P.samePayload(P.encode({}, 1, stacks), base), "differs the other way round")
			end
			check(not P.samePayload(base, P.encode({}, 1)), "absent differs")
		end,
	},
	{
		name = "weapon binding client: getStack copies, full replace, stale ignored; the view shows the own record",
		run = function(s)
			local state = s.state.new()
			local own, perStack = state.getStack("g1")
			check(own == nil and perStack == false, "before the first message")
			state.apply(message({ g1 = entry("Rare", 1, 10) }, 2))
			own, perStack = state.getStack("g1")
			check(own.rarity == "Rare" and perStack == true, "known")
			own.rarity = "Epic"
			eq((state.getStack("g1")).rarity, "Rare", "a reader cannot change the state")
			state.apply(message({}, 1))
			check(state.getStack("g1"), "stale")

			local V = s.view
			local list = { entry("Epic", 9, 10), entry("Rare", 1, 10) }
			local function look(id: string, rolled: boolean): string
				local record, known = state.getStack(id)
				local r = V.resolve(list, 2, rolled, known, record)
				return tostring(r.rarity)
					.. " "
					.. (if r.wear then r.wear.tier else "-")
					.. (if r.mixed then " mixed" else "")
			end
			eq(look("g1", true), "Rare worn", "the own record although the rarities differ")
			eq(look("g2", true), "nil - mixed", "rolled, no entry")
			eq(look("g2", false), "nil -", "not rolled: the definition")
			state.apply(message({ g2 = entry("Epic", 9, 10) }, 3))
			eq(look("g1", true), "nil - mixed", "full replace")
			eq(look("g2", true), "Epic new", "the new stack")
			state.apply(message(nil, 4))
			eq(look("g2", true), "nil - mixed", "an old server: two rarities cannot be named")
			list = { entry("Rare", 5, 10), entry("Rare", 1, 10) }
			eq(look("g2", true), "Rare -", "one rarity for all units")
			state.apply(message({}, 5))
			eq(look("g2", true), "nil - mixed", "an empty table is an answer")
		end,
	},
	{
		name = "weapon binding wiring: server host, message and marks; only dropStack and dropWorn are pinned; no durable use",
		run = function(s)
			local server, port = s.read(SERVER), s.read(PORT)
			ordered(server, {
				"SurvivorCorePort.projection(player), SurvivorCorePort.stackIds(player)",
				"for _, worn in ipairs(SurvivorCorePort.wornPieces(player)) do", -- only here, never in Port.projection
				"bindingsChanged = function(player)",
				"weaponBindingsChanged(player)",
				"weaponStore.conditionsFor(player),",
				"weaponStore.stacksFor(player)",
				"WeaponConditionProtocol.encode({}, 0, {})",
				"local function markWeaponConditions(player)",
				"weaponBindingsChanged = markWeaponConditions",
			})
			local _, pinned = string.gsub(port, "weaponRecords%.releaseStack%(", "")
			eq(pinned, 2, "two pinned removals")
			local drop = slice(port, "function Port.dropStack(", "\nend\n")
			check(
				string.find(drop, "weaponRecords.releaseStack(player, instanceId, drop)", 1, true),
				"in dropStack"
			)
			check(
				string.find(
					slice(port, "function Port.dropWorn(", "\nend\n"),
					"weaponRecords.releaseStack(player, instanceId, take)",
					1,
					true
				),
				"in dropWorn"
			)
			-- The stack ids are neither saved nor carried to another place.
			local w = newWorld(s)
			w.give(DAGGER, 1)
			w.port.stashRemove(w.player, DAGGER, 1)
			for key in pairs(w.port.exportWeapons(w.player)[DAGGER][1]) do
				check(
					key == "rarity" or key == "damageRoll" or key == "durability",
					"exports " .. tostring(key)
				)
			end
			check(
				not string.find(s.read("src/shared/Eldoria/InventoryProtocol.luau"), "stacksFor", 1, true),
				"the inventory protocol is untouched"
			)
		end,
	},
}

return cases
