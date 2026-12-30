--!strict
-- Tests for the pools and new rolls of src/server/WeaponLedger.luau (ADR 0027 slice 4b-2, steps 5b-1 and 5b-2,
-- unwired): the module is the `instances` hook of the real InventoryGate (LedgerGateFixture). Lune only. The subject is the one of
-- WeaponLedgerCases.
type Case = { name: string, run: (any) -> () }

local USER = 4242
local SALT = 987654321012
local SHIELD = "WoodenShield"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"
local SPEAR = "SpearHuman"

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

local function copyOf(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, child in pairs(value) do
		copy[key] = copyOf(child)
	end
	return copy
end

-- A plain value as text with sorted keys, so that two of them can be compared and read in a failure.
local function show(value: any): string
	if type(value) ~= "table" then
		return tostring(value)
	end
	local keys = {}
	for key in pairs(value) do
		table.insert(keys, key)
	end
	table.sort(keys, function(a: any, b: any)
		return tostring(a) < tostring(b)
	end)
	local out = {}
	for _, key in ipairs(keys) do
		table.insert(out, tostring(key) .. "=" .. show(value[key]))
	end
	return "{" .. table.concat(out, " ") .. "}"
end

local function newRng(seed: number): (number) -> number
	local state = seed
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return state % n + 1
	end
end

--[[
	Players on a fresh gate whose hook is the store. `options`: records, loose, shields, imports (the limits). w.announced,
	w.bound and w.warnings log the callbacks; w.announce, w.bindings, w.warn and w.getDef replace them; w.faults are the
	complaints of the gate. Every action takes the player last and defaults to w.player.
]]
local function newWorld(s: any, options: any?): any
	local o = options or {}
	local w: any = { player = {}, warnings = {}, faults = {}, announced = {}, bound = 0, nextId = 0 }
	local rows = table.clone(s.weaponDefs.rows)
	for _, row in ipairs(s.shieldDefs.rows) do
		table.insert(rows, row)
	end
	local api = assert(s.instances.new({ itemRules = s.rules, rows = rows }))
	w.api = api
	local store: any
	local gate = s.gate.new({
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = s.catalog.Get,
		attributeRules = api.attributeRules(),
		newId = function(): string
			w.nextId += 1
			return string.format("n%04d", w.nextId)
		end,
		warn = function(text: string)
			table.insert(w.faults, text)
		end,
		instances = {
			open = function(player: any, origin: string): any
				return store.open(player, origin)
			end,
		},
	})
	w.gate = gate
	store = s.module.new({
		api = api,
		itemRules = s.rules,
		rows = rows,
		getDef = function(itemId: string): any
			if w.getDef then
				return w.getDef(itemId)
			end
			return s.catalog.Get(itemId)
		end,
		lowDurability = s.instances.LOW_DURABILITY,
		slotOrder = s.equipment.SLOT_ORDER,
		salt = SALT,
		limits = {
			records = o.records or 64,
			loose = o.loose or 64,
			shields = o.shields or 32,
			imports = o.imports or 128,
		},
		record = function(player: any): any
			return gate.store.record(player)
		end,
		userId = function(player: any): number
			return player.userId or USER
		end,
		plan = gate.planAttributes,
		commit = gate.commit,
		announce = function(player: any, view: any)
			table.insert(w.announced, { player = player, view = view })
			if w.announce then
				w.announce(player, view)
			end
		end,
		bindingsChanged = function(player: any)
			w.bound += 1
			if w.bindings then
				w.bindings(player)
			end
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
			if w.warn then
				w.warn(text)
			end
		end,
	})
	w.store = store

	function w.entries(player: any?): { any }
		local record = gate.store.record(player or w.player)
		return if record ~= nil then record.entries else {}
	end
	function w.entry(id: string, player: any?): any
		for _, entry in ipairs(w.entries(player)) do
			if entry.instanceId == id then
				return entry
			end
		end
		return nil
	end
	function w.commit(planned: any, code: any, player: any?)
		check(planned, "plan: " .. tostring(code))
		local ok, why = gate.commit(player or w.player, planned)
		check(ok, "commit: " .. tostring(why))
	end
	function w.planAdd(itemId: string, n: number?, player: any?): any
		local planned, code = gate.plan(player or w.player, { kind = "add", itemId = itemId, n = n or 1 })
		check(planned, "plan add: " .. tostring(code))
		return planned
	end
	-- Adds units and returns their new ids in the order in which they were claimed.
	function w.add(itemId: string, n: number?, player: any?): ...string
		local before: { [string]: boolean } = {}
		for _, entry in ipairs(w.entries(player)) do
			before[entry.instanceId] = true
		end
		w.commit(w.planAdd(itemId, n, player), nil, player)
		local ids = {}
		for _, entry in ipairs(w.entries(player)) do
			if not before[entry.instanceId] then
				table.insert(ids, entry.instanceId)
			end
		end
		return table.unpack(ids)
	end
	function w.planDrop(id: string, player: any?): any
		local entry = w.entry(id, player)
		local planned, code = gate.plan(player or w.player, {
			kind = "remove",
			itemId = entry.itemId,
			n = entry.quantity,
			instanceId = id,
		})
		check(planned, "plan drop: " .. tostring(code))
		return planned
	end
	function w.drop(id: string, player: any?)
		w.commit(w.planDrop(id, player), nil, player)
	end
	function w.change(change: any, player: any?)
		local planned, code = gate.planEquipment(player or w.player, change)
		w.commit(planned, code, player)
	end
	function w.equip(id: string, slot: string)
		w.change({ equip = { instanceId = id, slot = slot } })
	end
	function w.set(id: string, attributes: any)
		w.commit(gate.planAttributes(w.player, { set = { { instanceId = id, attributes = attributes } } }))
	end
	-- Changes single attributes of a unit, past the store.
	function w.mark(id: string, values: any): any
		local attributes = copyOf(w.entry(id).attributes)
		for key, value in pairs(values) do
			attributes[key] = value
		end
		w.set(id, attributes)
		return attributes
	end
	function w.stash(id: string, itemId: string, attributes: any)
		gate.join(w.player)
		local ok, code, reason = gate.bulk.apply(w.player, {
			{
				op = "grant",
				instanceId = id,
				itemId = itemId,
				quantity = 1,
				secured = false,
				location = "stash",
				attributes = attributes,
			},
		})
		check(ok, "chest: " .. tostring(code) .. "/" .. tostring(reason))
	end
	function w.withdraw(id: string)
		w.commit(gate.planStash(w.player, {
			kind = "withdraw",
			itemId = w.entry(id).itemId,
			quantity = 1,
			chest = { take = { { instanceId = id, quantity = 1 } } },
		}))
	end
	function w.deposit(itemId: string)
		w.commit(gate.planStash(w.player, {
			kind = "deposit",
			itemId = itemId,
			quantity = 1,
			chest = { new = { { itemId = itemId, quantity = 1 } } },
		}))
	end
	-- The attributes of a unit as text; "nil" without any.
	function w.look(id: string, player: any?): string
		return show(w.entry(id, player).attributes)
	end
	-- The roll with this running number.
	function w.roll(itemId: string, serial: number, userId: number?): string
		local def = s.catalog.Get(itemId)
		local row = s.weaponDefs.byId[itemId] or s.shieldDefs.byId[itemId]
		return show((api.toAttributes(assert(api.deriveRecord(row, def, SALT, userId or USER, serial)), def)))
	end
	function w.outside(player: any?): any
		return store.outsideFor(player or w.player)
	end
	-- The former instance ids in a pool, oldest first.
	function w.ids(pool: string, player: any?): string
		local out = {}
		for _, record in ipairs(w.outside(player)[pool]) do
			table.insert(out, record.instanceId)
		end
		return table.concat(out, " ")
	end
	-- A Common spear with this durability is thrown: swing, then the commit that takes it out of the hand.
	function w.throw(durability: number): string
		local id = w.add(SPEAR)
		local max = s.rules.maxDurability(s.weaponDefs.byId[SPEAR].baseDurability, "Common")
		w.mark(id, { rarity = "Common", maxDurability = max, durability = durability })
		w.equip(id, "weapon1")
		check(store.swing(w.player, SPEAR, id), "a throw with a record")
		w.change({ remove = { id } })
		return id
	end
	function w.hit(source: string): (any, any)
		return store.wearHit({ attacker = w.player, weapon = SPEAR, source = source, damage = 9 })
	end
	function w.quiet()
		eq(#w.faults, 0, "no fault of the gate: " .. tostring(w.faults[1]))
		eq(#w.warnings, 0, "no warning: " .. tostring(w.warnings[1]))
	end
	return w
end

local cases: { Case } = {
	{
		name = "weapon ledger pools: the same rolls as the live store for weapons and shields",
		run = function(s)
			local w = newWorld(s)
			local old = w.api.newStore(SALT, s.catalog.Get)
			local counts: { [string]: number } = {}
			local sequence = { DAGGER, SHIELD, SWORD, SWORD, DAGGER, SHIELD, SWORD }
			local expected = {}
			for index, itemId in ipairs(sequence) do
				counts[itemId] = (counts[itemId] or 0) + 1
				old.ensureForOwned(w.player, USER, itemId, counts[itemId])
				local id = w.add(itemId)
				eq(w.look(id), w.roll(itemId, index), itemId .. " has roll " .. index)
				eq(w.announced[index].view.itemId, itemId, "announced")
				eq(
					show((w.api.toAttributes(w.announced[index].view, s.catalog.Get(itemId)))),
					w.look(id),
					"view"
				)
				table.insert(expected, itemId .. w.look(id))
			end
			local live = {}
			for itemId in pairs(counts) do
				for _, record in ipairs(old.recordsFor(w.player, itemId)) do
					table.insert(live, itemId .. show((w.api.toAttributes(record, s.catalog.Get(itemId)))))
				end
			end
			table.sort(expected)
			table.sort(live)
			eq(table.concat(expected, "\n"), table.concat(live, "\n"), "live store")
			eq(#w.announced, #sequence, "one notice each")
			eq(w.bound, #sequence, "bindings")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: a dropped plan changes nothing and the next one rolls the same",
		run = function(s)
			local w = newWorld(s)
			local id = w.add(DAGGER)
			w.drop(id)
			local before, announced, bound = show(w.outside()), #w.announced, w.bound
			w.getDef = function(itemId: string): any
				return if itemId == SHIELD then nil else s.catalog.Get(itemId)
			end
			w.planAdd(DAGGER) -- takes the loose one
			w.planAdd(SWORD, 2)
			w.planAdd(SHIELD) -- would warn
			eq(show(w.outside()), before, "pools")
			eq(#w.announced, announced, "no notice")
			eq(w.bound, bound, "no bindings")
			w.quiet()
			w.getDef = nil
			local a, b = w.add(SWORD, 2)
			local looks = { w.look(a), w.look(b) }
			table.sort(looks)
			local rolls = { w.roll(SWORD, 2), w.roll(SWORD, 3) }
			table.sort(rolls)
			eq(table.concat(looks), table.concat(rolls), "no number was used up")
		end,
	},
	{
		name = "weapon ledger pools: a plan is stale once the pools or the serial moved on",
		run = function(s)
			local w = newWorld(s)
			local first, second = w.planAdd(DAGGER), w.planAdd(DAGGER)
			w.commit(first)
			local ok, code = w.gate.commit(w.player, second)
			eq(ok, false, "second")
			eq(code, "stale", "second")
			-- The drafts alone, without the record of the gate.
			local a, b = w.store.open(w.player, "grant"), w.store.open(w.player, "stash")
			check(a.claim(DAGGER, "x"), "a claims")
			check(a.check() and b.check(), "both fresh")
			a.settle()
			check(not a.check(), "settled")
			check(not b.check(), "b is stale")
			local outside, notices = show(w.outside()), #w.announced
			a.settle()
			eq(show(w.outside()) .. #w.announced, outside .. notices, "settling twice does nothing")

			local one, two = w.add(SWORD), w.add(SWORD)
			w.drop(one)
			w.drop(two)
			local open = w.planAdd(SWORD)
			w.store.releaseWorn(w.player, false, function()
				return { one }
			end)
			eq(w.ids("loose"), two .. " " .. one, "reordered")
			eq(select(2, w.gate.commit(w.player, open)), "stale", "after releaseWorn")
			open = w.planAdd(SWORD)
			w.store.resetOutside(w.player)
			eq(select(2, w.gate.commit(w.player, open)), "stale", "after resetOutside")
			w.add(SWORD)
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: drop and retake keep wear, roll and enchantment under a new id, newest first",
		run = function(s)
			local w = newWorld(s)
			local one, two = w.add(DAGGER), w.add(DAGGER)
			w.mark(one, {
				rarity = "Rare",
				maxDurability = s.rules.maxDurability(s.weaponDefs.byId[DAGGER].baseDurability, "Rare"),
				durability = 7,
				rev = 3,
				enchant = { element = "Fire", charges = 3, maxCharges = 10 },
			})
			w.mark(two, { durability = 5 })
			local first, second = w.look(one), w.look(two)
			w.drop(one)
			w.drop(two)
			eq(w.ids("loose"), one .. " " .. two, "oldest first")
			local notices, bound = #w.announced, w.bound
			local again = w.add(DAGGER)
			check(again ~= one and again ~= two, "a new id")
			eq(w.look(again), second, "the newest")
			local last = w.add(DAGGER)
			eq(w.look(last), first, "then the older")
			eq(w.ids("loose"), "", "loose is empty")
			eq(#w.announced, notices, "nothing new was rolled")
			eq(w.bound, bound + 2, "bindings")
			eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 3), "then a new roll")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: found always rolls, restores its context and passes results and errors on",
		run = function(s)
			local w = newWorld(s)
			local id = w.add(DAGGER)
			local worn = w.mark(id, { durability = 5 })
			w.drop(id)
			local store = w.store
			local inner, outer, planned
			local results = table.pack(store.found(w.player, function(): ...any
				store.found(w.player, function()
					inner = w.add(DAGGER)
				end)
				local ok = pcall(store.found, w.player, function()
					error("inner")
				end)
				check(not ok, "the inner raise passes")
				outer = w.add(DAGGER)
				planned = w.planAdd(DAGGER)
				return nil, 2, nil
			end))
			eq(results.n, 3, "all results")
			eq(results[2], 2, "in place")
			eq(w.look(inner), w.roll(DAGGER, 2), "nested")
			eq(w.look(outer), w.roll(DAGGER, 3), "still found after the nested ones")
			eq(w.ids("loose"), id, "loose was not touched")
			w.commit(planned) -- planned inside, committed outside: the plan counts
			eq(w.ids("loose"), id, "the draft remembers")
			local problem = { "original" }
			local ok, raised = pcall(store.found, w.player, function()
				error(problem)
			end)
			check(not ok and raised == problem, "the original error")
			eq(w.look((w.add(DAGGER))), show(worn), "outside of found the loose one comes back")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: one grant of two takes the one loose record and rolls the other",
		run = function(s)
			local w = newWorld(s)
			local id = w.add(DAGGER)
			local worn = show(w.mark(id, { durability = 5 }))
			w.drop(id)
			local a, b = w.add(DAGGER, 2)
			local looks = { w.look(a), w.look(b) }
			local expected = { worn, w.roll(DAGGER, 2) }
			table.sort(looks)
			table.sort(expected)
			eq(table.concat(looks), table.concat(expected), "one each")
			eq(w.ids("loose"), "", "loose")
			eq(#w.announced, 2, "one new notice")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: the cap counts carried, worn, custody and the same plan, weapons and shields apart",
		run = function(s)
			local w = newWorld(s, { records = 2, shields = 1 })
			w.stash(
				"chest",
				SWORD,
				copyOf(
					newWorld(s).api.toAttributes(
						assert(
							w.api.deriveRecord(
								s.weaponDefs.byId[SWORD],
								s.catalog.Get(SWORD),
								SALT,
								USER,
								900
							)
						),
						s.catalog.Get(SWORD)
					)
				)
			)
			local a, b, c = w.add(DAGGER, 3)
			local bare = 0
			for _, id in ipairs({ a, b, c }) do
				bare += if w.entry(id).attributes == nil then 1 else 0
			end
			eq(bare, 1, "the same plan counts, the chest does not; the third arrives plain")
			eq(#w.announced, 2, "two rolls")
			local shield, extra = w.add(SHIELD), w.add(SHIELD)
			eq(w.look(shield), w.roll(SHIELD, 3), "the refused one used no number, shields are apart")
			eq(w.look(extra), "nil", "the cap of the shields")

			local with = if w.entry(a).attributes ~= nil then a else b
			w.equip(with, "weapon1")
			eq(w.look((w.add(DAGGER))), "nil", "a worn one counts")
			w.store.releaseWorn(w.player, true, function()
				w.change({ remove = { with } })
				return { with }
			end)
			eq(w.ids("custody"), with, "custody")
			eq(w.look((w.add(SWORD))), "nil", "custody counts")
			w.store.resetOutside(w.player)
			local sword = w.add(SWORD)
			eq(w.look(sword), w.roll(SWORD, 4), "room again")

			-- At the cap: a swap in one plan, also inside found, where the new one cannot be the old one.
			w.store.found(w.player, function()
				w.commit(w.gate.planExchange(w.player, { [SWORD] = 1 }, { [SWORD] = 1 }))
			end)
			-- The smallest stack that leaves may be the plain one; then the cap still holds.
			local held = 0
			for _, entry in ipairs(w.entries()) do
				if entry.location ~= "stash" and entry.attributes ~= nil and entry.itemId ~= SHIELD then
					held += 1
				end
			end
			eq(held, 2, "never more than the cap")

			local swap = newWorld(s, { records = 1 })
			swap.add(DAGGER)
			swap.commit(swap.gate.planExchange(swap.player, { [DAGGER] = 1 }, { [SWORD] = 1 }))
			local entries = swap.entries()
			eq(#entries, 1, "swapped")
			eq(show(entries[1].attributes), swap.roll(SWORD, 2), "a swap at the cap rolls")
			-- A loose record comes back beyond the cap, but counts.
			local back = swap.add(DAGGER)
			eq(swap.look(back), swap.roll(DAGGER, 1), "the cap does not block a loose one")
			eq(swap.look((swap.add(DAGGER))), "nil", "but a new roll")
			w.quiet()
			swap.quiet()
		end,
	},
	{
		name = "weapon ledger pools: the loose limit drops the oldest of the same class only",
		run = function(s)
			local w = newWorld(s, { loose = 2, shields = 1 })
			local shield = w.add(SHIELD)
			local a, b, c = w.add(DAGGER), w.add(SWORD), w.add(DAGGER)
			w.drop(shield)
			w.drop(a)
			w.drop(b)
			eq(w.ids("loose"), table.concat({ shield, a, b }, " "), "both classes full")
			w.drop(c)
			eq(w.ids("loose"), table.concat({ shield, b, c }, " "), "the oldest weapon left")
			local other = w.add(DAGGER) -- c again
			w.store.found(w.player, function()
				shield = w.add(SHIELD)
			end)
			w.drop(shield)
			eq(w.ids("loose"), b .. " " .. shield, "the oldest shield left")
			w.drop(other)
			eq(w.ids("loose"), table.concat({ b, shield, other }, " "), "room for a weapon")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: releaseStack lets exactly the chosen sword leave, a failed removal nothing",
		run = function(s)
			local w = newWorld(s)
			local poor, good = w.add(SWORD), w.add(SWORD)
			w.mark(poor, { durability = 1 })
			local look = w.look(good)
			local before = show(w.outside())
			eq(
				w.store.releaseStack(w.player, good, function(): any
					w.planDrop(good)
					return false
				end),
				false,
				"refused"
			)
			local ok, problem = pcall(w.store.releaseStack, w.player, good, function()
				w.planDrop(good)
				error("no", 0)
			end)
			check(not ok and problem == "no", "the raise passes")
			eq(show(w.outside()), before, "nothing left")
			local results = table.pack(w.store.releaseStack(w.player, good, function(): ...any
				w.drop(good)
				return true, nil, 3, nil
			end))
			check(results.n == 4 and results[1] == true and results[3] == 3, "the results")
			eq(w.entry(good), nil, "gone")
			check(w.entry(poor), "the poor one stays")
			eq(w.ids("loose"), good, "loose")
			eq(show(w.outside().loose[1].attributes), look, "with its attributes")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: releaseWorn moves the records in order, unknown ids and failures are harmless",
		run = function(s)
			local w = newWorld(s, { records = 3 })
			local store = w.store
			local a, b, c = w.add(DAGGER), w.add(SWORD), w.add(DAGGER)
			local shield = w.add(SHIELD)
			w.drop(c)
			w.equip(a, "weapon1")
			w.equip(b, "weapon2")
			w.equip(shield, "offhand")
			store.releaseWorn(w.player, true, function()
				w.change({ remove = { a, b } })
				eq(w.ids("loose"), table.concat({ c, a, b }, " "), "through loose")
				return { b, "nobody", a, b, 5, a } :: any
			end)
			eq(w.ids("loose"), c, "loose keeps the other")
			eq(w.ids("custody"), b .. " " .. a, "in the order of the answer")
			store.releaseWorn(w.player, true, function()
				w.change({ remove = { shield } })
				return { shield }
			end)
			eq(w.ids("custody"), table.concat({ b, a, shield }, " "), "at the tail")

			-- c is taken up again; custody holds two, so a new weapon arrives plain.
			local d = w.add(DAGGER)
			local plain = w.add(DAGGER)
			eq(w.look(plain), "nil", "control: a piece without attributes")
			w.equip(d, "weapon1")
			w.equip(plain, "weapon2")
			store.releaseWorn(w.player, false, function()
				w.change({ remove = { plain, d } })
				return { plain, d }
			end)
			eq(w.ids("loose"), d, "only the one with a record")

			store.resetOutside(w.player)
			local e, f = w.add(DAGGER), w.add(SWORD)
			w.equip(e, "weapon1")
			w.equip(f, "weapon2")
			store.releaseWorn(w.player, false, function()
				w.change({ remove = { e, f } })
				return { f, e }
			end)
			eq(w.ids("loose"), f .. " " .. e, "to the tail of loose in order")

			local g = w.add(SWORD) -- f again
			w.equip(g, "weapon1")
			local ok, problem = pcall(store.releaseWorn, w.player, true, function()
				w.change({ remove = { g } })
				error("late", 0)
			end)
			check(not ok and problem == "late", "the raise passes")
			eq(w.ids("loose") .. "|" .. w.ids("custody"), e .. " " .. g .. "|", "it stays in loose")
			w.quiet()
			local before = show(w.outside())
			store.releaseWorn(w.player, true, function(): any
				return nil
			end)
			eq(#w.warnings, 1, "no list warns")
			eq(show(w.outside()), before, "and moves nothing")
			store.releaseWorn({}, true, function()
				return { g }
			end)
		end,
	},
	{
		name = "weapon ledger pools: a damaged loose record is dropped, an old one normalized, foreign keys stay out",
		run = function(s)
			local w = newWorld(s)
			local bad = w.store.open(w.player, "grant")
			check(
				bad.depart({
					instanceId = "bad",
					itemId = DAGGER,
					quantity = 1,
					location = "carried",
					attributes = { rarity = "Nonsense" },
				}),
				"departs"
			)
			bad.settle()
			eq(w.ids("loose"), "bad", "control")
			local id = w.add(DAGGER)
			eq(w.look(id), w.roll(DAGGER, 1), "rolled instead")
			eq(w.ids("loose"), "", "dropped")
			eq(#w.warnings, 1, "one warning")

			local before = w.mark(id, { durability = 5 })
			w.drop(id)
			w.getDef = function(itemId: string): any
				local def: any = table.clone(s.catalog.Get(itemId))
				def.Damage *= 10
				return def
			end
			local again = w.add(DAGGER)
			local after = w.entry(again).attributes
			check(after.damageRoll > before.damageRoll, "the roll of the current catalog")
			eq(after.durability, 5, "the wear stays")
			eq(#w.announced, 1, "not a new roll")
			w.getDef = nil

			local real = w.api.toAttributes
			for _, key in ipairs({ "quantity", "instanceId", "itemId", "secured", "ops" }) do
				local x = newWorld(s)
				real = x.api.toAttributes
				local first = x.add(DAGGER)
				x.drop(first)
				x.api.toAttributes = function(...: any): ...any
					local attributes, code, detail = real(...)
					if attributes ~= nil then
						attributes[key] = 1
					end
					return attributes, code, detail
				end
				local got = x.add(DAGGER)
				eq(x.look(got), "nil", key .. " never reaches the ledger")
				eq(#x.faults, 0, "the add went through")
				eq(#x.warnings, 1, "one warning for the same code")
			end
		end,
	},
	{
		name = "weapon ledger throw: the hit after the commit wears the record once, in the bag or in loose",
		run = function(s)
			local max = s.rules.maxDurability(s.weaponDefs.byId[SPEAR].baseDurability, "Common")
			local low = math.floor(max * s.instances.LOW_DURABILITY)
			for _, withBag in ipairs({ true, false }) do
				local label = if withBag then "bag: " else "loose: "
				for _, step in
					ipairs({
						{ from = low + 1, notice = "low" },
						{ from = 1, notice = "broken" },
						{ from = max },
					} :: { any })
				do
					local w = newWorld(s)
					local id = w.throw(step.from)
					local before = w.outside()
					eq(w.ids("loose"), id, label .. "the commit put it into loose")
					if withBag then
						local handle = w.store.takeThrown(w.player)
						eq(show(handle), "{itemId=" .. SPEAR .. "}", "the handle")
						check(table.isfrozen(handle), "is frozen")
						eq(w.ids("loose"), "", "it left loose")
						eq(w.store.takeThrown(w.player), nil, "only once")
					end
					local entries = show(w.entries())
					local notice, view = w.hit("throw")
					eq(notice, step.notice, label .. "the notice from " .. step.from)
					eq(view ~= nil, notice ~= nil, label .. "a view only with a notice")
					if view then
						eq(
							view.itemId .. view.condition.durability,
							SPEAR .. step.from - 1,
							label .. "the view"
						)
						view.condition.durability = 77
					end
					if not withBag then
						local expected = before.loose[1]
						expected.attributes.durability -= 1
						expected.attributes.rev += 1
						eq(show(w.outside()), show(before), "one wear, same id and place")
					end
					local after = show(w.outside())
					eq(w.hit("throw"), nil, label .. "a second hit")
					eq(w.hit("melee"), nil, label .. "nor a melee one")
					eq(show(w.outside()) .. show(w.entries()), after .. entries, label .. "wears nothing")
					w.quiet()
				end
			end
			-- An already broken one is not written again.
			local w = newWorld(s)
			w.throw(0)
			local before, planned = show(w.outside()), w.planAdd(DAGGER)
			eq(w.hit("throw"), nil, "broken already")
			eq(show(w.outside()), before, "unchanged")
			w.commit(planned)
			w.quiet()
		end,
	},
	{
		name = "weapon ledger throw: only the thrown one of several loose spears is taken and worn, in its place",
		run = function(s)
			local w = newWorld(s)
			local a, b, c = w.add(SPEAR), w.add(SPEAR), w.add(SPEAR)
			w.equip(b, "weapon1")
			w.store.swing(w.player, SPEAR, b)
			w.drop(a)
			w.change({ remove = { b } })
			w.drop(c)
			local before = w.outside()
			w.hit("throw")
			before.loose[2].attributes.durability -= 1
			before.loose[2].attributes.rev += 1
			eq(show(w.outside()), show(before), "the middle one")

			local x = newWorld(s)
			a, b, c = x.add(SPEAR), x.add(SPEAR), x.add(SPEAR)
			x.equip(b, "weapon1")
			x.store.swing(x.player, SPEAR, b)
			x.drop(a)
			x.change({ remove = { b } })
			x.drop(c)
			before = x.outside()
			check(x.store.takeThrown(x.player), "taken")
			table.remove(before.loose, 2)
			eq(show(x.outside()), show(before), "the others stay")
			x.hit("throw")
			eq(show(x.outside()), show(before), "and are not worn for it")
			w.quiet()
			x.quiet()
		end,
	},
	{
		name = "weapon ledger throw: no record, a thrower who left and a record claimed in between wear nothing",
		run = function(s)
			local w = newWorld(s, { records = 0 })
			eq(w.store.takeThrown(w.player), nil, "no throw")
			local id = w.add(SPEAR)
			eq(w.look(id), "nil", "control: over the cap")
			w.equip(id, "weapon1")
			eq(w.store.swing(w.player, SPEAR, id), nil, "no record")
			w.change({ remove = { id } })
			eq(w.store.takeThrown(w.player), nil, "nothing to take")
			eq(w.hit("throw"), nil, "nothing to wear")
			w.quiet()

			for _, forget in ipairs({ "releasePlayer", "resetOutside" }) do
				for _, withBag in ipairs({ true, false }) do
					local x = newWorld(s)
					x.throw(1) -- a wear would say "broken"
					if withBag then
						check(x.store.takeThrown(x.player), "taken")
					end
					x.store[forget](x.player)
					eq(x.hit("throw"), nil, forget .. ": no wear")
					eq(x.store.takeThrown(x.player), nil, forget .. ": nothing to take")
					x.quiet()
				end
			end

			local y = newWorld(s)
			y.throw(1)
			local again = y.add(SPEAR)
			local look = y.look(again)
			eq(y.entry(again).attributes.durability, 1, "control: the thrown record came back")
			eq(y.store.takeThrown(y.player), nil, "it is not loose any more")
			eq(y.hit("throw"), nil, "no wear")
			eq(y.look(again), look, "the new entry is untouched")
			y.quiet()
		end,
	},
	{
		name = "weapon ledger throw: a melee hit never wears a record outside",
		run = function(s)
			for _, withBag in ipairs({ true, false }) do
				local w = newWorld(s)
				w.throw(1)
				if withBag then
					check(w.store.takeThrown(w.player), "taken")
				end
				local before = show(w.outside())
				eq(w.hit("melee"), nil, "melee")
				eq(show(w.outside()), before, "unchanged")
				eq(w.hit("throw"), "broken", "control: it was still whole")
				w.quiet()
			end
		end,
	},
	{
		name = "weapon ledger throw: a plan from before takeThrown or a loose wear is stale",
		run = function(s)
			local w = newWorld(s)
			w.throw(5)
			local planned = w.planAdd(SPEAR)
			check(w.store.takeThrown(w.player), "taken")
			eq(select(2, w.gate.commit(w.player, planned)), "stale", "after takeThrown")
			planned = w.planAdd(SPEAR)
			w.hit("throw")
			w.commit(planned) -- the wear of a bagged record leaves the pools alone
			eq(w.look(w.entries()[1].instanceId), w.roll(SPEAR, 2), "the bagged record is not claimed")

			local x = newWorld(s)
			x.throw(5)
			planned = x.planAdd(SPEAR)
			x.hit("throw")
			eq(select(2, x.gate.commit(x.player, planned)), "stale", "after a loose wear")
			eq(x.entry((x.add(SPEAR))).attributes.durability, 4, "the next claim gets the worn one")
			w.quiet()
			x.quiet()
		end,
	},
	{
		name = "weapon ledger pools: a claim keeps a loose record whose definition is unusable and rolls nothing",
		run = function(s)
			for index, code in ipairs({ "unknown-definition", "invalid-damage" }) do
				local w = newWorld(s)
				local id = w.add(DAGGER)
				local worn = show(w.mark(id, { durability = 5 }))
				w.drop(id)
				local before, notices = show(w.outside()), #w.announced
				w.getDef = function(itemId: string): any
					if index == 1 then
						return nil
					end
					local def: any = table.clone(s.catalog.Get(itemId))
					def.Damage = "bad"
					return def
				end
				local plain = w.add(DAGGER)
				eq(w.look(plain), "nil", code .. ": arrives without attributes")
				eq(show(w.outside()), before, code .. ": the record stays")
				eq(#w.announced, notices, code .. ": nothing rolled")
				eq(#w.warnings, 1, code .. ": one warning")
				check(string.find(w.warnings[1], code, 1, true), code .. ": names the reason")
				w.getDef = nil
				eq(w.look((w.add(DAGGER))), worn, code .. ": claimed once the definition is back")
				eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 2), code .. ": no number was used up")
				eq(#w.faults, 0, "no fault")
			end
		end,
	},
	{
		name = "weapon ledger pools: raising callbacks change no result and double nothing",
		run = function(s)
			local w = newWorld(s)
			local function boom()
				error("boom")
			end
			w.announce, w.bindings, w.warn = boom, boom, boom
			local a, b = w.add(DAGGER, 2)
			check(w.entry(a).attributes and w.entry(b).attributes, "both rolled")
			eq(#w.announced, 2, "each was announced once")
			eq(w.bound, 1, "bindings once")
			w.drop(a)
			eq(w.ids("loose"), a, "the pools are written")
			eq(#w.entries(), 1, "one left")

			w.getDef = boom
			local plain = w.add(SWORD)
			eq(w.look(plain), "nil", "no definition, no attributes")
			local stays = w.add(DAGGER)
			eq(w.look(stays), "nil", "nor from loose")
			eq(w.ids("loose"), a, "a raise does not use up the loose record")
			eq(#w.warnings, 1, "warned once")
			w.getDef = nil
			w.add(DAGGER)
			eq(w.ids("loose"), "", "taken now")
			eq(w.look((w.add(SWORD))), w.roll(SWORD, 3), "and no number was lost")

			-- Raising only in settle.
			local planned = w.planAdd(SWORD)
			w.getDef = boom
			w.commit(planned)
			w.getDef = nil
			eq(w.look((w.add(SWORD))), w.roll(SWORD, 5), "the serial went on")
			eq(#w.entries(), 7, "nothing doubled")
			eq(#w.faults, 0, "no fault: " .. tostring(w.faults[1]))
		end,
	},
	{
		name = "weapon ledger pools: other units depart without a trace, a unit back from the chest is not claimed",
		run = function(s)
			local w = newWorld(s, { records = 0 })
			w.add("Wood", 7)
			w.commit(w.gate.plan(w.player, { kind = "remove", itemId = "Wood", n = 7 }))
			local plain = w.add(DAGGER)
			eq(w.look(plain), "nil", "control: no attributes")
			w.drop(plain)
			eq(#w.entries(), 0, "all gone")
			eq(show(w.outside()), "{custody={} loose={}}", "nothing kept")
			eq(w.bound, 0, "nothing bound")
			local draft = w.store.open(w.player, "grant")
			for _, entry in
				ipairs({
					{
						instanceId = "a",
						itemId = "Wood",
						quantity = 3,
						location = "carried",
						attributes = { x = 1 },
					},
					{ instanceId = "b", itemId = DAGGER, quantity = 3, location = "carried" },
					{},
				} :: { any })
			do
				eq(draft.depart(entry), true, "departs")
			end
			eq(draft.depart(nil), true, "never raises")
			eq(draft.claim("Wood", "x"), nil, "no row")
			w.quiet()

			local x = newWorld(s)
			local id = x.add(DAGGER)
			local look = x.look(id)
			x.deposit(DAGGER)
			eq(x.entry(id).location, "stash", "in the chest")
			local notices = #x.announced
			x.withdraw(id)
			eq(x.entry(id).location, "carried", "back")
			eq(x.look(id), look, "as it was")
			eq(#x.announced, notices, "not rolled")
			eq(x.look((x.add(SWORD))), x.roll(SWORD, 2), "no number used")
			x.stash("old", DAGGER, nil)
			x.withdraw("old")
			eq(x.look("old"), x.roll(DAGGER, 3), "one without attributes gets a roll")
			x.quiet()
		end,
	},
	{
		name = "weapon ledger pools: reset and leaving empty them, the serial goes on, players are separate",
		run = function(s)
			local w = newWorld(s)
			local other = { userId = 77 }
			local theirs = w.add(DAGGER, 1, other)
			eq(w.look(theirs, other), w.roll(DAGGER, 1, 77), "their own number")
			w.drop(theirs, other)
			local id = w.add(DAGGER)
			eq(w.look(id), w.roll(DAGGER, 1), "mine")
			w.equip(id, "weapon1")
			check(w.store.swing(w.player, DAGGER, id), "swing")
			w.change({ remove = { id } })
			w.store.resetOutside(w.player)
			eq(show(w.outside()), "{custody={} loose={}}", "reset")
			eq(w.ids("loose", other), theirs, "the other player keeps his")
			id = w.add(DAGGER)
			eq(w.look(id), w.roll(DAGGER, 2), "the serial went on")
			w.equip(id, "weapon1")
			w.store.swing(w.player, DAGGER, id)
			w.store.resetOutside(w.player)
			w.store.wearHit({ attacker = w.player, weapon = DAGGER, source = "melee", damage = 9 })
			eq(w.look(id), w.roll(DAGGER, 2), "the swing is forgotten")
			w.change({ remove = { id } })
			w.store.found(w.player, function()
				w.store.releasePlayer(w.player)
			end)
			eq(show(w.outside()), "{custody={} loose={}}", "left")
			id = w.add(DAGGER)
			eq(w.look(id), w.roll(DAGGER, 3), "also after leaving")
			w.drop(id)
			w.add(DAGGER)
			eq(w.ids("loose"), "", "no found context stays behind")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: plans and copies never edit what was published",
		run = function(s)
			local w = newWorld(s, { loose = 3 })
			local ids = { w.add(DAGGER), w.add(SWORD), w.add(SHIELD), w.add(DAGGER), w.add(SWORD) }
			for index = 1, 4 do
				w.drop(ids[index])
			end
			-- The tables the store itself reads: normalize gets the attributes of the loose records.
			local seen: { { table: any, copy: string } } = {}
			local real = w.api.normalize
			w.api.normalize = function(itemId: any, attributes: any, def: any): ...any
				table.insert(seen, { table = attributes, copy = show(attributes) })
				return real(itemId, attributes, def)
			end
			local function unchanged(what: string, run: () -> ())
				local before = show(w.outside())
				run()
				eq(show(w.outside()), before, what)
			end
			unchanged("a drop over the limit", function()
				w.planDrop(ids[5])
			end)
			unchanged("a claim", function()
				w.planAdd(DAGGER, 2)
			end)
			unchanged("an exchange", function()
				w.gate.planExchange(w.player, { [SWORD] = 1 }, { [SHIELD] = 1 })
			end)
			unchanged("a changed answer of claim", function()
				local draft = w.store.open(w.player, "grant")
				draft.claim(DAGGER, "x").durability = 1
			end)
			unchanged("an edited copy", function()
				local copy = w.outside()
				copy.loose[1].attributes.durability = 0
				copy.loose[1].itemId = "Wood"
				table.remove(copy.loose, 2)
				table.insert(copy.custody, {})
			end)
			-- An older draft still works on the pools it saw, whatever is published later.
			local old = w.store.open(w.player, "grant")
			local wanted = show(w.outside().loose[4].attributes)
			w.store.releaseWorn(w.player, true, function()
				return { ids[4], ids[1] }
			end)
			eq(w.ids("custody"), ids[4] .. " " .. ids[1], "moved")
			w.drop(ids[5])
			w.add(SWORD)
			eq(show(old.claim(DAGGER, "x")), wanted, "the old list is whole")
			check(not old.check(), "but stale")
			check(#seen > 0, "control: something was read")
			for _, entry in ipairs(seen) do
				eq(show(entry.table), entry.copy, "a record was edited")
			end
			-- What a departing entry holds is copied.
			local entry = {
				instanceId = "z",
				itemId = DAGGER,
				quantity = 1,
				location = "carried",
				attributes = copyOf(w.outside().custody[1].attributes),
			}
			local draft = w.store.open(w.player, "grant")
			draft.depart(entry)
			draft.settle()
			unchanged("the entry itself", function()
				entry.attributes.durability = 0
			end)
			w.quiet()
		end,
	},
	{
		name = "weapon ledger pools: random play keeps every record in exactly one place",
		run = function(s)
			local trimmed, retaken = 0, 0
			for seed = 1, 12 do
				local w = newWorld(s, { records = 6, loose = 3, shields = 2 })
				local rng = newRng(seed * 7919)
				local items = { DAGGER, SWORD, SHIELD }
				local nextMark = 0
				local wasLoose = { weapons = 0, shields = 0 } -- after the step before
				local alive: { [number]: string } = {} -- rev -> the record without its place

				-- Every record gets a rev of its own as soon as it is rolled; it has to survive every move.
				local function stamp()
					for _, entry in ipairs(w.entries()) do
						if entry.attributes ~= nil and entry.attributes.rev == 0 then
							nextMark += 1
							alive[nextMark] = entry.itemId
								.. show(w.mark(entry.instanceId, { rev = nextMark }))
						end
					end
				end
				local function verify(step: string)
					local seen: { [number]: boolean } = {}
					local function place(itemId: string, attributes: any)
						local rev = attributes.rev
						check(not seen[rev], step .. ": twice " .. rev)
						seen[rev] = true
						eq(itemId .. show(attributes), alive[rev], step .. ": record " .. rev)
					end
					for _, entry in ipairs(w.entries()) do
						if entry.attributes ~= nil then
							place(entry.itemId, entry.attributes)
						end
					end
					local outside = w.outside()
					local loose = { weapons = 0, shields = 0 }
					for _, pool in ipairs({ outside.loose, outside.custody }) do
						for _, record in ipairs(pool) do
							place(record.itemId, record.attributes)
							if pool == outside.loose then
								if record.itemId == SHIELD then
									loose.shields += 1
								else
									loose.weapons += 1
								end
							end
						end
					end
					check(loose.weapons <= 3 and loose.shields <= 2, step .. ": the limit of loose")
					for rev, text in pairs(alive) do
						if not seen[rev] then
							-- Only the full loose of its class lets a record go, and then for good. It was full before the
							-- step: a worn piece on its way to custody pushes one out and does not stay itself.
							local isShield = string.sub(text, 1, #SHIELD) == SHIELD
							check(
								if isShield then wasLoose.shields == 2 else wasLoose.weapons == 3,
								step .. ": lost " .. text
							)
							alive[rev] = nil
							trimmed += 1
						end
					end
					wasLoose = loose
				end
				local function pick(location: string): any
					local list = {}
					for _, entry in ipairs(w.entries()) do
						if entry.location == location then
							table.insert(list, entry)
						end
					end
					return if #list > 0 then list[rng(#list)] else nil
				end
				local function slotOf(itemId: string): string
					return if itemId == SHIELD then "offhand" else "weapon" .. rng(2)
				end
				local function tryAdd(itemId: string): boolean
					local planned = w.gate.plan(w.player, { kind = "add", itemId = itemId, n = 1 })
					return planned ~= nil and rng(4) > 1 and w.gate.commit(w.player, planned)
				end

				for index = 1, 150 do
					local action = rng(9)
					local step = string.format("seed %d step %d action %d", seed, index, action)
					local itemId = items[rng(3)]
					if action <= 2 then
						local before = #w.outside().loose
						tryAdd(itemId)
						retaken += if #w.outside().loose < before then 1 else 0
					elseif action == 3 then
						local before = #w.outside().loose
						w.store.found(w.player, function()
							tryAdd(itemId)
						end)
						eq(#w.outside().loose, before, step .. ": found leaves loose alone")
					elseif action <= 5 then
						local entry = pick("carried")
						if entry then
							local planned = w.planDrop(entry.instanceId)
							if rng(4) > 1 then
								w.store.releaseStack(w.player, entry.instanceId, function(): any
									return w.gate.commit(w.player, planned)
								end)
							end
						end
					elseif action == 6 then
						local entry = pick("carried")
						if entry then
							local planned = w.gate.planEquipment(w.player, {
								equip = { instanceId = entry.instanceId, slot = slotOf(entry.itemId) },
							})
							if planned then
								w.gate.commit(w.player, planned)
							end
						end
					elseif action == 7 then
						local entry = pick("equipped")
						-- Custody only fills up here, so it is emptied now and then.
						if #w.outside().custody >= 3 then
							w.store.resetOutside(w.player)
							alive = {}
							for _, left in ipairs(w.entries()) do
								if left.attributes ~= nil then
									alive[left.attributes.rev] = left.itemId .. show(left.attributes)
								end
							end
						elseif entry then
							w.store.releaseWorn(w.player, rng(2) == 1, function()
								w.change({ remove = { entry.instanceId } })
								return { entry.instanceId }
							end)
						end
					elseif action == 8 then
						local entry = pick("carried")
						if entry then
							w.deposit(entry.itemId)
						end
					else
						local entry = pick("stash")
						if entry then
							local planned = w.gate.planStash(w.player, {
								kind = "withdraw",
								itemId = entry.itemId,
								quantity = 1,
								chest = { take = { { instanceId = entry.instanceId, quantity = 1 } } },
							})
							if planned and rng(4) > 1 then
								w.commit(planned)
							end
						end
					end
					stamp()
					verify(step)
				end
				-- A full grid makes the equipment rules refuse; the gate reports no fault of the hook.
				for _, text in ipairs(w.faults) do
					check(not string.find(text, "instances", 1, true), text)
				end
				eq(#w.warnings, 0, "no warning: " .. tostring(w.warnings[1]))
			end
			check(trimmed > 0 and retaken > 0, "control: records were trimmed and retaken")
		end,
	},
}

-- For WeaponLedgerStashCases; the runner only iterates the list part.
local exported: any = cases
exported.kit = { newWorld = newWorld, check = check, eq = eq, copyOf = copyOf, show = show }

return exported
