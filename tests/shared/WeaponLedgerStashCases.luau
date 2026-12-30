--!strict
-- Tests for the chest, travel and ground bag part of src/server/WeaponLedger.luau (ADR 0027 slice 4b-2, step 5c-1,
-- unwired) on the world of WeaponLedgerPoolsCases. Lune only. The subject is the one of WeaponLedgerCases plus
-- transit (TransitRecord), settlement and session (SettlementSession).
local kit = (require("./WeaponLedgerPoolsCases") :: any).kit
local newWorld, check, eq, copyOf, show = kit.newWorld, kit.check, kit.eq, kit.copyOf, kit.show
type Case = { name: string, run: (any) -> () }

local SHIELD = "WoodenShield"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"
local SPEAR = "SpearHuman"
local EMPTY = "{custody={} loose={}}"

local function maxOf(s: any, itemId: string, rarity: string): number
	local row = s.weaponDefs.byId[itemId] or s.shieldDefs.byId[itemId]
	return s.rules.maxDurability(row.baseDurability, rarity)
end

-- A new carried unit with this durability; never one from loose.
local function make(s: any, w: any, itemId: string, durability: number, rarity: string?): string
	local id = ""
	w.store.found(w.player, function()
		id = w.add(itemId)
	end)
	local kind = rarity or "Common"
	w.mark(id, { rarity = kind, maxDurability = maxOf(s, itemId, kind), durability = durability })
	return id
end

-- The unit leaves the ledger for the stash of a run.
local function toCustody(w: any, itemId: string, id: string)
	w.store.stashRemoval(w.player, itemId, function()
		w.drop(id)
	end)
end

local function custodyOf(s: any, w: any, itemId: string, durability: number): string
	local id = make(s, w, itemId, durability)
	toCustody(w, itemId, id)
	return id
end

local function raw(s: any, itemId: string, durability: number, rarity: string?): any
	return {
		rarity = rarity or "Common",
		damageRoll = if itemId == SHIELD then 1 else s.catalog.Get(itemId).Damage,
		durability = durability,
	}
end

-- The durabilities of a list of attributes, records or views, in its order.
local function wear(list: { any }): string
	local out = {}
	for _, item in ipairs(list) do
		local from = item.attributes or item.condition or item
		table.insert(out, tostring(from.durability))
	end
	return table.concat(out, " ")
end

local function durability(w: any, id: string, player: any?): any
	local attributes = w.entry(id, player).attributes
	return if attributes then attributes.durability else nil
end

-- How many entries and records outside have this rev.
local function holders(w: any, rev: number): number
	local n = 0
	for _, entry in ipairs(w.entries()) do
		n += if entry.attributes ~= nil and entry.attributes.rev == rev then 1 else 0
	end
	local outside = w.outside()
	for _, pool in ipairs({ outside.loose, outside.custody }) do
		for _, record in ipairs(pool) do
			n += if record.attributes.rev == rev then 1 else 0
		end
	end
	return n
end

-- A spear with this durability lies in a ground bag; the hit of the throw is still open.
local function bag(w: any, from: number): any
	w.throw(from)
	return assert(w.store.takeThrown(w.player), "taken")
end

local function pickup(w: any, player: any?): () -> ...any
	return function(): ...any
		return true, (w.add(SPEAR, 1, player))
	end
end

local cases: { Case } = {
	{
		name = "weapon ledger stash: a realm round trip keeps the attributes under a new id and leaves a full loose alone",
		run = function(s)
			local w = newWorld(s, { loose = 2 })
			local a, b, c = make(s, w, DAGGER, 3), make(s, w, DAGGER, 4), make(s, w, DAGGER, 5, "Rare")
			w.mark(c, { rev = 9, enchant = { element = "Fire", charges = 3, maxCharges = 10 } })
			local look = w.look(c)
			w.drop(a)
			w.drop(b)
			local results = table.pack(w.store.stashRemoval(w.player, DAGGER, function(): ...any
				w.drop(c)
				return true, nil, 3, nil
			end))
			check(results.n == 4 and results[1] == true and results[3] == 3, "the results")
			eq(w.ids("custody"), c, "custody")
			eq(w.ids("loose"), a .. " " .. b, "loose is untouched")
			local again = ""
			results = table.pack(w.store.stashGrant(w.player, DAGGER, 1, function(): ...any
				again = w.add(DAGGER)
				return nil, "x", nil
			end))
			check(results.n == 3 and results[2] == "x", "the results of the grant")
			check(again ~= c, "a new id")
			eq(w.look(again), look, "the same record")
			eq(w.ids("custody") .. "|" .. w.ids("loose"), "|" .. a .. " " .. b, "the pools")
			-- An item without a row runs as it is.
			w.store.stashRemoval(w.player, "Wood", function()
				w.add("Wood", 2)
			end)
			eq(
				w.store.stashGrant(w.player, "Wood", 1, function()
					return 7
				end),
				7,
				"no weapon"
			)
			w.quiet()
		end,
	},
	{
		name = "weapon ledger stash: several units go to custody worst first, equals by the higher id, the best returns first",
		run = function(s)
			local w = newWorld(s)
			local first = custodyOf(s, w, DAGGER, 2)
			local stays, good, bad =
				make(s, w, DAGGER, 5, "Rare"), make(s, w, DAGGER, 6, "Epic"), make(s, w, DAGGER, 7)
			w.store.stashRemoval(w.player, DAGGER, function()
				w.commit(w.gate.plan(w.player, { kind = "remove", itemId = DAGGER, n = 2 }))
			end)
			check(w.entry(stays), "control: the grid lets the higher ids go")
			eq(w.ids("custody"), table.concat({ first, bad, good }, " "), "behind the older one")
			w.store.stashGrant(w.player, DAGGER, 1, function()
				eq(durability(w, (w.add(DAGGER))), 6, "the better one")
			end)
			eq(w.ids("custody"), first .. " " .. bad, "the others stay")

			local x = newWorld(s)
			local a, b = make(s, x, SHIELD, 4), make(s, x, SHIELD, 4)
			x.store.stashRemoval(x.player, SHIELD, function()
				x.commit(x.gate.plan(x.player, { kind = "remove", itemId = SHIELD, n = 2 }))
			end)
			eq(x.ids("custody"), b .. " " .. a, "equals")
			-- Another item in the same removal is a normal drop.
			local dagger = make(s, x, DAGGER, 3)
			toCustody(x, SHIELD, dagger)
			eq(x.ids("loose"), dagger, "loose")
			w.quiet()
			x.quiet()
		end,
	},
	{
		name = "weapon ledger stash: the chest of the hub keeps id and attributes, one notice, no roll",
		run = function(s)
			local w = newWorld(s)
			local id = w.add(DAGGER)
			w.mark(id, { durability = 5 })
			local look = w.look(id)
			w.store.stashRemoval(w.player, DAGGER, function()
				w.deposit(DAGGER)
			end)
			eq(w.entry(id).location, "stash", "in the chest")
			eq(show(w.outside()), EMPTY, "nothing departed")
			local other = w.add(SWORD)
			local notices = #w.announced
			w.store.stashGrant(w.player, DAGGER, 1, function()
				w.withdraw(id)
			end)
			eq(w.entry(id).location, "carried", "back")
			eq(w.look(id), look, "as it was")
			eq(#w.announced, notices + 1, "one notice")
			eq(w.announced[notices + 1].view.condition.durability, 5, "of this one")
			w.store.stashGrant(w.player, DAGGER, 1, function() end)
			eq(#w.announced, notices + 1, "a held one is not announced")
			eq(w.look(other), w.roll(SWORD, 2), "control")
			eq(w.look((w.add(SWORD))), w.roll(SWORD, 3), "no number was used")
			-- Also when the grant raises after its commit.
			w.store.stashRemoval(w.player, DAGGER, function()
				w.deposit(DAGGER)
			end)
			notices = #w.announced
			local ok, problem = pcall(w.store.stashGrant, w.player, DAGGER, 1, function()
				w.withdraw(id)
				error("late", 0)
			end)
			check(not ok and problem == "late", "the raise passes")
			eq(#w.announced, notices + 1, "still announced")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger stash: a grant takes custody, then loose, then rolls; n and the item limit custody",
		run = function(s)
			local w = newWorld(s)
			local old, new = custodyOf(s, w, DAGGER, 2), custodyOf(s, w, DAGGER, 3)
			w.drop((make(s, w, DAGGER, 4)))
			local notices = #w.announced
			w.store.stashGrant(w.player, DAGGER, 1, function()
				local draft = w.store.open(w.player, "grant")
				eq(draft.claim(DAGGER, "x").durability, 3, "newest custody")
				eq(draft.claim(DAGGER, "y").durability, 4, "then loose")
				eq(show(draft.claim(DAGGER, "z")), w.roll(DAGGER, 4), "then a roll")
				-- The draft is dropped; the real grant of three gets the same.
				local ids = { w.add(DAGGER, 3) }
				local looks = {}
				for _, id in ipairs(ids) do
					table.insert(looks, tostring(durability(w, id)))
				end
				check(table.find(looks, "3") and table.find(looks, "4"), "custody and loose arrived")
				eq(#w.announced, notices + 2, "custody and the roll are announced, loose is not")
			end)
			eq(w.ids("custody"), old, "n = 1")
			eq(w.ids("loose"), "", "loose is used up")

			local x = newWorld(s)
			for index = 1, 3 do
				custodyOf(s, x, DAGGER, index)
			end
			x.store.stashGrant(x.player, DAGGER, 2, function()
				eq(durability(x, (x.add(DAGGER))), 3, "first commit")
				eq(durability(x, (x.add(DAGGER))), 2, "second commit")
				eq(x.look((x.add(DAGGER))), x.roll(DAGGER, 4), "n is used up over the commits")
			end)
			eq(wear(x.outside().custody), "1", "one is left")
			x.store.stashGrant(x.player, SWORD, 5, function()
				eq(x.look((x.add(DAGGER))), x.roll(DAGGER, 5), "another item never takes custody")
			end)
			eq(x.look((x.add(DAGGER))), x.roll(DAGGER, 6), "nor does a grant without the context")
			for _, bad in ipairs({ 0, -1, 1.5, 0 / 0, math.huge, "2" } :: { any }) do
				x.store.stashGrant(x.player, DAGGER, bad, function()
					local draft = x.store.open(x.player, "grant")
					check(draft.claim(DAGGER, "x").durability ~= 1, "n = " .. tostring(bad))
				end)
			end
			eq(wear(x.outside().custody), "1", "still there")
			check(new ~= old, "control")
			w.quiet()
			x.quiet()
		end,
	},
	{
		name = "weapon ledger stash: a refused, dropped or raising grant leaves custody as it was",
		run = function(s)
			local w = newWorld(s)
			custodyOf(s, w, DAGGER, 2)
			custodyOf(s, w, DAGGER, 3)
			w.drop((make(s, w, DAGGER, 4)))
			local before = show(w.outside())
			eq(
				w.store.stashGrant(w.player, DAGGER, 2, function()
					return false
				end),
				false,
				"refused"
			)
			w.store.stashGrant(w.player, DAGGER, 2, function()
				w.planAdd(DAGGER, 2)
			end)
			local problem = {}
			local ok, raised = pcall(w.store.stashGrant, w.player, DAGGER, 2, function()
				w.planAdd(DAGGER, 2)
				error(problem)
			end)
			check(not ok and raised == problem, "the original error")
			eq(show(w.outside()), before, "identical")

			local id = make(s, w, SWORD, 6)
			w.mark(id, { rev = 77 })
			ok = pcall(w.store.stashRemoval, w.player, SWORD, function()
				w.planDrop(id)
				error("early")
			end)
			check(not ok and w.entry(id), "nothing left")
			ok, raised = pcall(w.store.stashRemoval, w.player, SWORD, function()
				w.drop(id)
				error("late", 0)
			end)
			check(not ok and raised == "late", "the raise passes")
			eq(string.sub(w.ids("custody"), -#id), id, "the move stands")
			eq(holders(w, 77), 1, "one holder after the removal")
			ok = pcall(w.store.stashGrant, w.player, SWORD, 1, function()
				w.add(SWORD)
				error("late")
			end)
			check(not ok, "raises")
			eq(holders(w, 77), 1, "one holder after the grant")
			eq(#w.outside().custody, 2, "it left custody")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger stash: the innermost context counts and none stays behind",
		run = function(s)
			local w = newWorld(s)
			local store = w.store
			for index = 1, 3 do
				custodyOf(s, w, DAGGER, index)
			end
			w.drop((make(s, w, DAGGER, 9)))
			store.found(w.player, function()
				check(not pcall(store.stashGrant, w.player, DAGGER, 1, function()
					eq(durability(w, (w.add(DAGGER))), 3, "custody inside found")
					error("inner")
				end), "the inner raise")
				eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 5), "found again")
			end)
			store.stashGrant(w.player, DAGGER, 1, function()
				check(not pcall(store.found, w.player, function()
					eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 6), "found inside a grant")
					error("inner")
				end), "the inner raise")
				store.adopt(w.player, nil, function()
					eq(durability(w, (w.add(DAGGER))), 9, "an unknown handle: the default order")
				end)
				eq(durability(w, (w.add(DAGGER))), 2, "the grant again")
			end)
			eq(wear(w.outside().custody), "1", "one left")
			w.drop((make(s, w, DAGGER, 8)))
			eq(durability(w, (w.add(DAGGER))), 8, "no context: loose")
			eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 8), "then a roll, never custody")
			-- Leaving inside a grant ends the context.
			custodyOf(s, w, DAGGER, 4)
			store.stashGrant(w.player, DAGGER, 1, function()
				store.releasePlayer(w.player)
				eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 10), "nothing to take")
			end)
			eq(show(w.outside()), EMPTY, "left")
			-- The plan keeps its context.
			custodyOf(s, w, DAGGER, 4)
			local planned
			store.stashGrant(w.player, DAGGER, 1, function()
				planned = w.planAdd(DAGGER)
			end)
			w.commit(planned)
			eq(show(w.outside()), EMPTY, "taken although committed outside")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger stash: custody and bag records arrive at the cap, only a roll is refused, shields apart",
		run = function(s)
			local w = newWorld(s, { records = 2, shields = 1 })
			local attributes = copyOf(w.store.importedAttributes(SWORD, raw(s, SWORD, 5)))
			w.stash("chest", SWORD, attributes)
			custodyOf(s, w, DAGGER, 2)
			custodyOf(s, w, DAGGER, 3)
			eq(w.look((w.add(SWORD))), "nil", "custody fills the cap")
			local shield = w.add(SHIELD)
			check(w.entry(shield).attributes, "shields have their own")
			toCustody(w, SHIELD, shield)
			eq(w.look((w.add(SHIELD))), "nil", "and are full too")
			w.store.stashGrant(w.player, DAGGER, 5, function()
				local bare, got = 0, 0
				for _, id in ipairs({ w.add(DAGGER, 3) }) do
					if w.entry(id).attributes == nil then
						bare += 1
					else
						got += 1
					end
				end
				eq(got .. "/" .. bare, "2/1", "both of custody, no roll")
			end)
			w.store.stashGrant(w.player, SHIELD, 1, function()
				check(w.entry((w.add(SHIELD))).attributes, "the shield too")
			end)
			-- The units of a removal still count in the same plan: they are in custody.
			w.store.stashRemoval(w.player, DAGGER, function()
				w.commit(w.gate.planExchange(w.player, { [DAGGER] = 3 }, { [SWORD] = 1 }))
			end)
			eq(#w.outside().custody, 2, "both went back")
			for _, entry in ipairs(w.entries()) do
				if entry.itemId == SWORD and entry.location == "carried" then
					eq(entry.attributes, nil, "no roll")
				end
			end

			local x = newWorld(s, { records = 1 })
			local handle = bag(x, 4)
			check(x.entry((x.add(DAGGER))).attributes, "the only one the cap allows")
			x.store.adopt(x.player, handle, function()
				eq(durability(x, (x.add(SPEAR))), 4, "adopted at the cap")
				return true
			end)
			w.quiet()
			x.quiet()
		end,
	},
	{
		name = "weapon ledger stash: unstash moves the newest n to loose, oldest first, within the limit",
		run = function(s)
			local w = newWorld(s, { loose = 3 })
			for index = 1, 4 do
				custodyOf(s, w, DAGGER, index)
			end
			local sword = custodyOf(s, w, SWORD, 8)
			local before = show(w.outside())
			for _, bad in ipairs({ 0, -1, 1.5, 0 / 0, math.huge, "1" } :: { any }) do
				w.store.unstash(w.player, DAGGER, bad)
			end
			w.store.unstash(w.player, DAGGER, nil)
			w.store.unstash(w.player, SPEAR, 2)
			w.store.unstash({}, DAGGER, 2)
			eq(show(w.outside()), before, "nothing to do")
			w.drop((make(s, w, SWORD, 9)))
			local planned = w.planAdd(DAGGER)
			w.store.unstash(w.player, DAGGER, 2)
			eq(select(2, w.gate.commit(w.player, planned)), "stale", "an older plan")
			eq(wear(w.outside().loose), "9 3 4", "oldest of the moved first")
			eq(wear(w.outside().custody), "1 2 8", "the rest stays")
			w.store.unstash(w.player, DAGGER, 9)
			eq(wear(w.outside().loose), "4 1 2", "the limit drops the oldest")
			eq(w.ids("custody"), sword, "only this item")
			eq(durability(w, (w.add(DAGGER))), 2, "the newest comes back first")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger stash: the export has the chest in ledger order, then custody, and survives the transit",
		run = function(s)
			local w = newWorld(s)
			eq(w.store.exportStash(w.player), nil, "nothing")
			custodyOf(s, w, DAGGER, 3)
			for index, id in ipairs({ "z", "a" }) do
				w.stash(id, DAGGER, copyOf(w.store.importedAttributes(DAGGER, raw(s, DAGGER, index))))
			end
			w.stash("plain", DAGGER, nil)
			custodyOf(s, w, SHIELD, 6)
			w.add(SWORD)
			local chest = {}
			for _, entry in ipairs(w.entries()) do
				if entry.location == "stash" and entry.attributes then
					table.insert(chest, entry)
				end
			end
			local order = wear(chest) .. " 3"
			local before = show(w.outside()) .. show(w.entries())
			local out = w.store.exportStash(w.player)
			eq(wear(out[DAGGER]), order, "chest, then custody")
			eq(wear(w.store.stashFor(w.player, DAGGER)), order, "stashFor")
			eq(wear(out[SHIELD]), "6", "the shield")
			eq(out[SWORD], nil, "what is carried stays out")
			eq(show(out[SHIELD][1]), show(raw(s, SHIELD, 6)), "three values")
			w.store.stashFor(w.player, DAGGER)[3].condition.durability = 77
			out[DAGGER][3].durability = 77
			eq(show(w.outside()) .. show(w.entries()), before, "read only, copies")
			eq(#w.store.stashFor(w.player, "Wood"), 0, "no weapon")

			out = w.store.exportStash(w.player)
			local crossed = s.transit.weaponsOf(out, { [DAGGER] = 4, [SHIELD] = 1 }, function(itemId: string)
				return itemId == SHIELD
			end)
			local there = newWorld(s)
			there.store.importStash(there.player, crossed)
			eq(show(there.store.exportStash(there.player)), show(out), "the same after the journey")

			-- Another catalog: the values are normalized. A damaged record stays out, with one warning.
			w.getDef = function(itemId: string): any
				local def: any = table.clone(s.catalog.Get(itemId))
				def.Damage = if def.Damage then def.Damage * 10 else nil
				return def
			end
			check(w.store.exportStash(w.player)[DAGGER][1].damageRoll > out[DAGGER][1].damageRoll, "in range")
			w.getDef = nil
			w.quiet()
			for index = 1, 2 do
				w.store.stashRemoval(w.player, DAGGER, function()
					local draft = w.store.open(w.player, "grant")
					draft.depart({
						instanceId = "bad" .. index,
						itemId = DAGGER,
						attributes = { rarity = "No" },
					})
					draft.settle()
				end)
			end
			eq(#w.outside().custody, 4, "control: they are there")
			eq(show(w.store.exportStash(w.player)), show(out), "without them")
			w.store.exportStash(w.player)
			eq(#w.warnings, 1, "one warning")
		end,
	},
	{
		name = "weapon ledger stash: the import drops bad entries and keeps the limits of weapons and shields",
		run = function(s)
			local w = newWorld(s)
			local function with(itemId: string, key: string, value: any): any
				local entry = raw(s, itemId, 5)
				entry[key] = value
				return entry
			end
			local arrived: { [any]: any } = {
				[DAGGER] = {
					with(DAGGER, "rarity", "Nonsense"),
					with(DAGGER, "rarity", 5),
					with(DAGGER, "damageRoll", 1000000),
					with(DAGGER, "damageRoll", 0),
					with(DAGGER, "damageRoll", 0 / 0),
					with(DAGGER, "durability", -1),
					with(DAGGER, "durability", 1.5),
					with(DAGGER, "durability", maxOf(s, DAGGER, "Common") + 1),
					with(DAGGER, "durability", "5"),
					"junk",
					7,
					raw(s, DAGGER, 0),
					raw(s, DAGGER, maxOf(s, DAGGER, "Common")),
				},
				[SHIELD] = { with(SHIELD, "damageRoll", 2), raw(s, SHIELD, 4) },
				Wood = { raw(s, DAGGER, 5) },
			}
			arrived[SWORD] = "junk"
			arrived[5] = {}
			w.store.importStash(w.player, arrived)
			eq(wear(w.store.stashFor(w.player, DAGGER)), "0 " .. maxOf(s, DAGGER, "Common"), "the good ones")
			eq(wear(w.store.stashFor(w.player, SHIELD)), "4", "the good shield")
			eq(#w.outside().custody, 3, "nothing else")
			local before = show(w.outside())
			for _, junk in ipairs({ "x", 5, true, {} } :: { any }) do
				w.store.importStash(w.player, junk)
			end
			w.store.importStash(w.player, nil)
			eq(show(w.outside()), before, "junk")
			-- No former id: a releaseWorn never finds an imported one.
			w.store.unstash(w.player, SHIELD, 1)
			before = show(w.outside())
			w.store.releaseWorn(w.player, true, function()
				return { "" }
			end)
			eq(show(w.outside()), before, "an empty id moves nothing")

			local x = newWorld(s)
			x.stash("chest", DAGGER, copyOf(x.store.importedAttributes(DAGGER, raw(s, DAGGER, 1))))
			x.stash("plain", DAGGER, nil)
			custodyOf(s, x, SWORD, 2)
			custodyOf(s, x, SHIELD, 2)
			local function many(itemId: string, n: number): { any }
				local list = {}
				for _ = 1, n do
					table.insert(list, raw(s, itemId, 5))
				end
				return list
			end
			x.store.importStash(x.player, { [DAGGER] = many(DAGGER, 100), [SHIELD] = many(SHIELD, 20) })
			x.store.importStash(x.player, { [DAGGER] = many(DAGGER, 100), [SHIELD] = many(SHIELD, 20) })
			local weapons, shields = 0, 0
			for _, record in ipairs(x.outside().custody) do
				if record.itemId == SHIELD then
					shields += 1
				else
					weapons += 1
				end
			end
			eq(weapons, 127, "128 with the one in the chest")
			eq(shields, 32, "shields")
			eq(wear({ x.outside().custody[1] }), "2", "behind what was there")
			eq(x.look((x.add(SPEAR))), "nil", "custody above the cap refuses a roll")
			w.quiet()
			x.quiet()
		end,
	},
	{
		name = "weapon ledger stash: imported attributes fit the ledger and a real settlement import keeps the wear",
		run = function(s)
			local w = newWorld(s)
			local store = w.store
			local rules = w.api.attributeRules()
			for _, itemId in ipairs({ DAGGER, SHIELD, SPEAR }) do
				local source = raw(s, itemId, 5, "Rare")
				source.foreign = 1
				local attributes = store.importedAttributes(itemId, source)
				check(rules[itemId](attributes), itemId .. ": the rule")
				eq(attributes.rev, 0, "rev")
				eq(attributes.foreign, nil, "no foreign key")
				w.stash("in" .. itemId, itemId, attributes)
				eq(w.look("in" .. itemId), show(attributes), itemId .. ": stored")
			end
			w.getDef = function()
				error("boom")
			end
			eq(store.importedAttributes(DAGGER, raw(s, DAGGER, 5)), nil, "a raise is a nil")
			w.getDef = nil
			for _, itemId in ipairs({ "Wood", 5, {} } :: { any }) do
				eq(store.importedAttributes(itemId, raw(s, DAGGER, 5)), nil, "no row")
			end
			eq(store.importedAttributes(nil, nil), nil, "nothing")

			local x = newWorld(s)
			x.gate.join(x.player)
			local warnings: { string } = {}
			local function yes(): boolean
				return true
			end
			local session = s.session.new(s.settlement, s.catalog.Get, {
				projection = function(): any
					return x.gate.totals(x.player)
				end,
				pay = yes,
				isLoaded = yes,
				alive = yes,
				inRange = yes,
				isStudio = yes,
				clock = function(): number
					return 0
				end,
				warn = function(text: string)
					table.insert(warnings, text)
				end,
				unitAttributes = x.store.importedAttributes,
				stash = {
					entries = function(): { any }
						local list = {}
						for _, entry in ipairs(x.entries()) do
							if entry.location == "stash" then
								table.insert(list, copyOf(entry))
							end
						end
						return list
					end,
					import = function(player: any, change: any): any
						local ops = {}
						for _, unit in ipairs(change.new) do
							x.nextId += 1
							table.insert(ops, {
								op = "grant",
								instanceId = "arrived" .. x.nextId,
								itemId = unit.itemId,
								quantity = unit.quantity,
								secured = false,
								location = "stash",
								attributes = unit.attributes,
							})
						end
						return x.gate.bulk.apply(player, ops)
					end,
				},
			})
			session.join(x.player)
			check(
				session.import(x.player, { [DAGGER] = 3, [SHIELD] = 1 }, "trip", {
					weapons = {
						[DAGGER] = { raw(s, DAGGER, 5), raw(s, DAGGER, 6, "Rare"), "junk" },
						[SHIELD] = { raw(s, SHIELD, 7) },
					},
				}),
				"imported"
			)
			local found = {}
			for _, view in ipairs(x.store.stashFor(x.player, DAGGER)) do
				table.insert(found, view.rarity .. view.condition.durability)
			end
			table.sort(found)
			eq(table.concat(found, " "), "Common5 Rare6", "the wear arrived")
			eq(wear(x.store.stashFor(x.player, SHIELD)), "7", "the shield")
			eq(#x.entries(), 4, "every unit arrived")
			eq(#warnings, 1, "one warning for the junk")
			eq(#x.outside().custody, 0, "nothing in custody")
			x.quiet()
		end,
	},
	{
		name = "weapon ledger stash: clearStash empties custody only",
		run = function(s)
			local w = newWorld(s)
			local handle = bag(w, 5)
			w.stash("chest", DAGGER, copyOf(w.store.importedAttributes(DAGGER, raw(s, DAGGER, 1))))
			local loose = make(s, w, DAGGER, 2)
			w.drop(loose)
			w.store.clearStash(w.player)
			w.store.clearStash({})
			custodyOf(s, w, SWORD, 3)
			local planned = w.planAdd(SWORD)
			w.store.clearStash(w.player)
			eq(select(2, w.gate.commit(w.player, planned)), "stale", "an older plan")
			eq(w.ids("custody") .. "|" .. w.ids("loose"), "|" .. loose, "loose stays")
			eq(wear(w.store.stashFor(w.player, DAGGER)), "1", "the chest stays")
			local _, id = w.store.adopt(w.player, handle, pickup(w))
			eq(durability(w, id), 5, "the bag stays")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger adopt: a thrown spear arrives one hit lower for anybody, a second hit wears nothing",
		run = function(s)
			for _, player in ipairs({ false, { userId = 77 } } :: { any }) do
				local w = newWorld(s)
				local who = player or w.player
				local handle = bag(w, 5)
				local expected = w.roll(SPEAR, 1)
				w.hit("throw")
				w.drop((make(s, w, SPEAR, 9))) -- a loose one of the thrower never comes first
				local before, notices = show(w.outside()), #w.announced
				local results = table.pack(w.store.adopt(who, handle, function(): ...any
					return true, w.add(SPEAR, 1, who), nil
				end))
				eq(results.n, 3, "the results")
				local id = results[2]
				eq(durability(w, id, who), 4, "exactly one lower")
				eq(#w.announced, notices + 1, "one notice")
				eq(w.announced[notices + 1].player, who, "for the one who took it")
				eq(show(w.outside()), before, "loose is untouched")
				eq(w.hit("throw"), nil, "a second hit")
				eq(w.hit("melee"), nil, "a melee one")
				eq(durability(w, id, who), 4, "wears nothing")
				-- The handle is empty now: the default order.
				local _, again = w.store.adopt(w.player, handle, pickup(w))
				eq(durability(w, again), 9, "from loose")
				check(w.look(again) ~= expected, "control")
				w.quiet()
			end
		end,
	},
	{
		name = "weapon ledger adopt: a refused pickup keeps handle and record, a hit in the bag still wears",
		run = function(s)
			local w = newWorld(s)
			local handle = bag(w, 5)
			w.drop((make(s, w, SPEAR, 9)))
			local before, entries = show(w.outside()), show(w.entries())
			for _, answer in ipairs({ false, "true", 1 } :: { any }) do
				eq(
					w.store.adopt(w.player, handle, function()
						w.planAdd(SPEAR)
						return answer
					end),
					answer,
					"the answer"
				)
			end
			w.store.adopt(w.player, handle, function() end)
			eq(show(w.outside()) .. show(w.entries()), before .. entries, "unchanged")
			w.hit("throw")
			eq(show(w.outside()), before, "the hit went to the bag")
			local _, id = w.store.adopt(w.player, handle, pickup(w))
			eq(durability(w, id), 4, "the second pickup gets it worn")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger adopt: raises and wrong answers never leave two holders or an old throw",
		run = function(s)
			for _, mode in ipairs({ "before", "after", "false", "unclaimed" }) do
				local w = newWorld(s)
				local handle = bag(w, 1) -- a wear would say "broken"
				local id: string? = nil
				local ok, problem = pcall(w.store.adopt, w.player, handle, function(): any
					if mode == "before" then
						w.planAdd(SPEAR)
						error("no", 0)
					elseif mode == "unclaimed" then
						return true
					end
					id = w.add(SPEAR)
					if mode == "after" then
						error("no", 0)
					end
					return false
				end)
				eq(ok, mode == "false" or mode == "unclaimed", mode .. ": raises")
				if not ok then
					eq(problem, "no", mode .. ": the original error")
				end
				local lost = mode == "before" or mode == "unclaimed"
				eq(#w.warnings, if lost then 1 else 0, mode .. ": a loss is warned")
				eq(show(w.outside()), EMPTY, mode .. ": no pool has it")
				if id ~= nil then
					eq(durability(w, id), 1, mode .. ": the entry has it")
				end
				eq(w.hit("throw"), nil, mode .. ": the throw is over")
				if id ~= nil then
					eq(durability(w, id), 1, mode .. ": not worn")
				end
				local _, again = w.store.adopt(w.player, handle, pickup(w))
				eq(w.look(again), w.roll(SPEAR, 2), mode .. ": the handle is empty")
				eq(#w.faults, 0, "no fault")
			end
		end,
	},
	{
		name = "weapon ledger adopt: a hit or another pickup between plan and commit makes the plan stale",
		run = function(s)
			local w = newWorld(s)
			local handle = bag(w, 5)
			eq(
				w.store.adopt(w.player, handle, function(): any
					local planned = w.planAdd(SPEAR)
					w.hit("throw")
					local ok, code = w.gate.commit(w.player, planned)
					eq(code, "stale", "the code")
					return ok
				end),
				false,
				"refused"
			)
			local other = { userId = 77 }
			local planned
			w.store.adopt(w.player, handle, function()
				planned = w.planAdd(SPEAR)
			end)
			local _, id = w.store.adopt(other, handle, pickup(w, other))
			eq(durability(w, id, other), 4, "the other one has it")
			eq(select(2, w.gate.commit(w.player, planned)), "stale", "the older plan")
			w.quiet()
		end,
	},
	{
		name = "weapon ledger stash: a restored record needs resetOutside, else a unit has two holders",
		run = function(s)
			for _, reset in ipairs({ true, false }) do
				for _, way in ipairs({ "loose", "custody" }) do
					local w = newWorld(s)
					local id = make(s, w, DAGGER, 5)
					w.mark(id, { rev = 77 })
					local snapshot = w.gate.store.snapshot(w.player)
					if way == "loose" then
						w.drop(id)
					else
						toCustody(w, DAGGER, id)
					end
					eq(holders(w, 77), 1, "control: one before")
					check(w.gate.store.restore(w.player, snapshot), "restored")
					if reset then
						w.store.resetOutside(w.player)
					end
					w.store.stashGrant(w.player, DAGGER, 1, function()
						w.add(DAGGER)
					end)
					eq(holders(w, 77), if reset then 1 else 2, way .. ", reset " .. tostring(reset))
					w.quiet()
				end
			end
		end,
	},
	{
		name = "weapon ledger stash: custody and bag follow the rules of loose for damaged records and definitions",
		run = function(s)
			local w = newWorld(s, { records = 1 })
			w.store.stashRemoval(w.player, DAGGER, function()
				local draft = w.store.open(w.player, "grant")
				draft.depart({ instanceId = "bad", itemId = DAGGER, attributes = { rarity = "No" } })
				draft.settle()
			end)
			w.store.stashGrant(w.player, DAGGER, 1, function()
				eq(w.look((w.add(DAGGER))), w.roll(DAGGER, 1), "dropped, which makes room for the roll")
			end)
			eq(show(w.outside()), EMPTY, "gone")
			eq(#w.warnings, 1, "warned")

			local x = newWorld(s)
			custodyOf(s, x, DAGGER, 2)
			local handle = bag(x, 5)
			local before = show(x.outside())
			x.getDef = function() end
			x.store.stashGrant(x.player, DAGGER, 1, function()
				eq(x.look((x.add(DAGGER))), "nil", "no definition")
			end)
			eq(show(x.outside()), before, "custody keeps it")
			x.store.adopt(x.player, handle, function()
				check(x.planAdd(SPEAR), "a plan without attributes")
				return false
			end)
			x.getDef = nil
			local _, id = x.store.adopt(x.player, handle, pickup(x))
			eq(durability(x, id), 5, "the bag kept it")
			x.store.stashGrant(x.player, DAGGER, 1, function()
				eq(durability(x, (x.add(DAGGER))), 2, "custody too")
			end)
		end,
	},
}

return cases
