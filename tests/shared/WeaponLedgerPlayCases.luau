--!strict
-- Seeded play over src/server/WeaponLedger.luau (ADR 0027 slice 4b-2, step 5c-2, unwired): one traveller between a hub
-- and a realm, a second player in each, on the world of WeaponLedgerPoolsCases. Lune only. The subject is the one of
-- WeaponLedgerStashCases.
--
-- The model holds every expected record of a player as text (item and all attributes) and predicts each step: where a
-- claim comes from, what a wear changes and exactly which records are lost. After every step the records in entries,
-- loose and custody must be the model, no more and no less. The record of a ground bag cannot be read, so it is kept
-- beside its handle and compared when it is adopted.
-- Identity: a record in an entry gets rev = mark * 1000, wear and repair add 1. An imported record has rev 0 until it
-- arrives in an entry; in the pools such records are a multiset. A new one must be the next roll of its player.
local kit = (require("./WeaponLedgerPoolsCases") :: any).kit
local newWorld, check, eq, show = kit.newWorld, kit.check, kit.eq, kit.show
type Case = { name: string, run: (any) -> () }

local KIT = "RepairKit"
local SHIELD = "WoodenShield"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"
local SPEAR = "SpearHuman"
local ITEMS = { SPEAR, SPEAR, SPEAR, DAGGER, SWORD, SHIELD }
local EMPTY = "{custody={} loose={}}"
local USER, OTHER = 4242, 77
local SPACE = 1000
local LIMITS = { records = 9, loose = 4, shields = 2, imports = 4 }
local SEEDS, STEPS = 24, 600

local ACTIONS = {
	"add",
	"found",
	"drop",
	"retake",
	"equip",
	"releaseLoose",
	"releaseStash",
	"repair",
	"wear",
	"throwHitFirst",
	"throwHitInBag",
	"throwHitLater",
	"lateHit",
	"adoptArrive",
	"adoptRefuse",
	"adoptRaise",
	"adoptRaiseLate",
	"adoptSpent",
	"death",
	"deposit",
	"withdraw",
	"craft",
	"stashRemoval",
	"stashGrant",
	"unstash",
	"toRealm",
	"toHub",
	"snapshot",
	"restore",
	-- Not an action of its own: a case that must have been met.
	"importedArrived",
	"arrivedInChest",
	"plainAtCap",
	"otherAdopts",
	"droppedPlan",
}
local LOSSES = {
	"looseLimit",
	"importLimit",
	"adoptRaise",
	"restorePools",
	"restoreBag",
	"restoreAdopted",
	"leaveHeld",
	"leaveLoose",
	"leaveBag",
}

local function newRng(seed: number): (number) -> number
	local state = seed
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return state % n + 1
	end
end

local function textOf(record: any): string
	return record.itemId .. show(record.attributes)
end

local function textsOf(list: { any }): string
	local out = {}
	for _, record in ipairs(list) do
		table.insert(out, textOf(record))
	end
	return table.concat(out, "\n")
end

local function markOf(attributes: any): number
	return math.floor(attributes.rev / SPACE)
end

-- What survives a journey.
local function travelText(itemId: string, values: any): string
	return string.format("%s %s %d %d", itemId, values.rarity, values.damageRoll, values.durability)
end

local function worn(attributes: any, amount: number): any
	local after: any = table.clone(attributes)
	if after.durability > 0 then
		after.durability = math.max(0, after.durability - amount)
		after.rev += 1
	end
	return after
end

local function run(s: any, seed: number, did: { [string]: number }, lost: { [string]: number })
	local rng = newRng(seed * 7919)
	local tick = 0

	local function newPlace(name: string): any
		local w = newWorld(s, LIMITS)
		local place: any = { name = name, w = w, marks = 0, bags = {} }
		-- model: text -> count of the expected records in entries, loose and custody.
		place.a = { who = w.player, user = USER, model = {}, serial = 0 }
		place.b = { who = { userId = OTHER }, user = OTHER, model = {}, serial = 0 }
		w.gate.join(place.a.who)
		w.gate.join(place.b.who)
		return place
	end
	local hub, realm = newPlace("hub"), newPlace("realm")
	local here = hub

	local function expect(p: any, text: string)
		p.model[text] = (p.model[text] or 0) + 1
	end
	local function forget(p: any, text: string)
		local n = p.model[text]
		check(n ~= nil, "the model has no " .. text)
		p.model[text] = if n > 1 then n - 1 else nil
	end
	local function replace(p: any, itemId: string, before: any, after: any)
		forget(p, itemId .. show(before))
		expect(p, itemId .. show(after))
	end

	local function pick(list: { any }): any
		return if #list > 0 then list[rng(#list)] else nil
	end
	local function entriesAt(at: any, p: any, location: string): { any }
		local list = {}
		for _, entry in ipairs(at.w.entries(p.who)) do
			if entry.location == location and entry.itemId ~= KIT then
				table.insert(list, entry)
			end
		end
		return list
	end
	local function withRecord(list: { any }): { any }
		local out = {}
		for _, entry in ipairs(list) do
			if entry.attributes ~= nil then
				table.insert(out, entry)
			end
		end
		return out
	end

	-- The whole state of a place against the model; then new and arrived entries get their mark.
	local function verify(at: any)
		local w = at.w
		for _, p in ipairs({ at.a, at.b }) do
			local seen: { [string]: number } = {}
			local outside = w.outside(p.who)
			local looseOf = { [true] = 0, [false] = 0 }
			for _, record in ipairs(outside.loose) do
				looseOf[record.itemId == SHIELD] += 1
			end
			check(
				looseOf[false] <= LIMITS.loose and looseOf[true] <= LIMITS.shields,
				"more in loose than allowed"
			)
			for _, list in ipairs({ withRecord(w.entries(p.who)), outside.loose, outside.custody }) do
				for _, record in ipairs(list) do
					local text = textOf(record)
					seen[text] = (seen[text] or 0) + 1
				end
			end
			for text, n in pairs(seen) do
				eq(n, p.model[text] or 0, p.user .. " holds " .. text)
			end
			for text, n in pairs(p.model) do
				eq(seen[text] or 0, n, p.user .. " lost " .. text)
			end
			for _, entry in ipairs(withRecord(w.entries(p.who))) do
				if entry.attributes.rev == 0 then
					at.marks += 1
					local attributes = table.clone(entry.attributes)
					attributes.rev = at.marks * SPACE
					w.commit(
						w.gate.planAttributes(p.who, {
							set = { { instanceId = entry.instanceId, attributes = attributes } },
						}),
						nil,
						p.who
					)
					replace(p, entry.itemId, entry.attributes, attributes)
				end
			end
		end
		-- One holder for each mark, over both players and the bags. Without a mark only in the pools.
		local holders: { [number]: boolean } = {}
		local function hold(attributes: any)
			local mark = markOf(attributes)
			check(not holders[mark], "two holders of mark " .. mark)
			holders[mark] = true
		end
		for _, p in ipairs({ at.a, at.b }) do
			for _, entry in ipairs(withRecord(w.entries(p.who))) do
				check(entry.attributes.rev >= SPACE, "an entry without a mark")
				hold(entry.attributes)
			end
			local outside = w.outside(p.who)
			for _, list in ipairs({ outside.loose, outside.custody }) do
				for _, record in ipairs(list) do
					if record.attributes.rev ~= 0 then
						hold(record.attributes)
					end
				end
			end
		end
		for _, bag in ipairs(at.bags) do
			if bag.live then
				hold(bag.attributes)
			end
		end
	end

	-- Puts a record at the tail of this list of loose records, as the pool should; the one over the limit is lost.
	local function toLoose(p: any, list: { any }, record: any)
		table.insert(list, record)
		local shields = record.itemId == SHIELD
		local n, oldest = 0, nil
		for index, other in ipairs(list) do
			if (other.itemId == SHIELD) == shields then
				n += 1
				oldest = oldest or index
			end
		end
		if n > (if shields then LIMITS.shields else LIMITS.loose) then
			forget(p, textOf(table.remove(list, oldest :: any)))
			lost.looseLimit += 1
		end
	end
	local function allToLoose(p: any, list: { any }, entries: { any })
		for _, entry in ipairs(withRecord(entries)) do
			toLoose(p, list, {
				instanceId = entry.instanceId,
				itemId = entry.itemId,
				attributes = entry.attributes,
			})
		end
	end
	local function newestOf(list: { any }, itemId: string): number?
		for index = #list, 1, -1 do
			if list[index].itemId == itemId then
				return index
			end
		end
		return nil
	end
	local function checkPools(at: any, p: any, loose: { any }, custody: { any })
		local outside = at.w.outside(p.who)
		eq(textsOf(outside.loose), textsOf(loose), "loose")
		eq(textsOf(outside.custody), textsOf(custody), "custody")
	end

	-- Where the next claim must come from and what it must bring. `gone` leaves in the same plan.
	local function predict(at: any, p: any, itemId: string, kind: string?, gone: string?): (string, string)
		local outside = at.w.outside(p.who)
		if kind ~= "found" then
			local index = if kind == "stash" then newestOf(outside.custody, itemId) else nil
			if index ~= nil then
				return "custody", show(outside.custody[index].attributes)
			end
			index = newestOf(outside.loose, itemId)
			if index ~= nil then
				return "loose", show(outside.loose[index].attributes)
			end
		end
		local shields, n = itemId == SHIELD, 0
		for _, entry in ipairs(withRecord(at.w.entries(p.who))) do
			if
				entry.location ~= "stash"
				and entry.instanceId ~= gone
				and (entry.itemId == SHIELD) == shields
			then
				n += 1
			end
		end
		for _, record in ipairs(outside.custody) do
			n += if (record.itemId == SHIELD) == shields then 1 else 0
		end
		if n >= (if shields then LIMITS.shields else LIMITS.records) then
			return "plain", "nil"
		end
		return "roll", at.w.roll(itemId, p.serial + 1, p.user)
	end
	local function claimed(at: any, p: any, id: string, source: string, look: string)
		local entry = at.w.entry(id, p.who)
		eq(show(entry.attributes), look, "a claim from " .. source)
		if source == "roll" then
			p.serial += 1
			expect(p, entry.itemId .. look)
		elseif source == "plain" then
			did.plainAtCap += 1
		elseif entry.attributes.rev == 0 then
			did.importedArrived += 1
		end
	end
	local function idsOf(at: any, p: any): { [string]: boolean }
		local ids = {}
		for _, entry in ipairs(at.w.entries(p.who)) do
			ids[entry.instanceId] = true
		end
		return ids
	end
	local function newId(at: any, p: any, before: { [string]: boolean }): string
		local found: string? = nil
		for _, entry in ipairs(at.w.entries(p.who)) do
			if not before[entry.instanceId] then
				check(found == nil, "one new entry")
				found = entry.instanceId
			end
		end
		return assert(found, "a new entry")
	end
	-- One unit through a normal grant. Nil when the grid is full or the plan was dropped, which must change nothing.
	local function grab(at: any, p: any, itemId: string, kind: string?): string?
		local source, look = predict(at, p, itemId, kind)
		local before = idsOf(at, p)
		local planned = at.w.gate.plan(p.who, { kind = "add", itemId = itemId, n = 1 })
		if planned == nil then
			return nil
		elseif rng(8) == 1 then
			did.droppedPlan += 1
			return nil
		end
		at.w.commit(planned, nil, p.who)
		claimed(at, p, newId(at, p, before), source, look)
		return source
	end

	local function hit(at: any, p: any, itemId: string, source: string)
		at.w.store.wearHit({ attacker = p.who, weapon = itemId, source = source, damage = 9 })
	end

	local act: { [string]: (any, any) -> () } = {}

	function act.add(at, p)
		local source = grab(at, p, ITEMS[rng(#ITEMS)], nil)
		if source ~= nil then
			did[if source == "loose" then "retake" else "add"] += 1
		end
	end
	function act.retake(at, p)
		local record = pick(at.w.outside(p.who).loose)
		if record and grab(at, p, record.itemId, nil) then
			did.retake += 1
		end
	end
	function act.found(at, p)
		local before = show(at.w.outside(p.who))
		at.w.store.found(p.who, function()
			did.found += if grab(at, p, ITEMS[rng(#ITEMS)], "found") then 1 else 0
		end)
		eq(show(at.w.outside(p.who)), before, "found leaves the pools alone")
	end
	function act.drop(at, p)
		local entry = pick(entriesAt(at, p, "carried"))
		if entry then
			local outside = at.w.outside(p.who)
			at.w.store.releaseStack(p.who, entry.instanceId, function()
				at.w.drop(entry.instanceId, p.who)
			end)
			allToLoose(p, outside.loose, { entry })
			checkPools(at, p, outside.loose, outside.custody)
			did.drop += 1
		end
	end
	function act.equip(at, p)
		local entry = pick(entriesAt(at, p, "carried"))
		if entry then
			local slot = if entry.itemId == SHIELD then "offhand" else "weapon" .. rng(2)
			local unequip = {}
			for _, other in ipairs(entriesAt(at, p, "equipped")) do
				if other.slot == slot then
					table.insert(unequip, other.instanceId)
				end
			end
			local planned = at.w.gate.planEquipment(p.who, {
				equip = { instanceId = entry.instanceId, slot = slot },
				unequip = unequip,
			})
			if planned then
				at.w.commit(planned, nil, p.who)
				did.equip += 1
			end
		end
	end
	function act.release(at, p)
		local entry = pick(entriesAt(at, p, "equipped"))
		if entry then
			local toStash = rng(2) == 1
			local outside = at.w.outside(p.who)
			at.w.store.releaseWorn(p.who, toStash, function()
				at.w.change({ remove = { entry.instanceId } }, p.who)
				return { entry.instanceId }
			end)
			allToLoose(p, outside.loose, { entry })
			if toStash and entry.attributes ~= nil then
				table.insert(outside.custody, table.remove(outside.loose))
			end
			checkPools(at, p, outside.loose, outside.custody)
			did[if toStash then "releaseStash" else "releaseLoose"] += 1
		end
	end
	function act.wear(at, p)
		local entry = pick(withRecord(entriesAt(at, p, "equipped")))
		if entry then
			local after = entry.attributes
			local shield = entry.itemId == SHIELD
			if not shield then
				check(at.w.store.swing(p.who, entry.itemId, entry.instanceId), "a swing with a record")
				p.thrown = nil
			end
			for _ = 1, rng(12) do
				if shield then
					at.w.store.wearBlock(p.who, entry.itemId, entry.instanceId)
				else
					hit(at, p, entry.itemId, "melee")
				end
				after = worn(after, if shield then s.rules.WEAR.blocked else s.rules.WEAR.hit)
			end
			replace(p, entry.itemId, entry.attributes, after)
			eq(at.w.look(entry.instanceId, p.who), show(after), "worn")
			did.wear += 1
		end
	end
	function act.repair(at, p)
		local w = at.w
		if (w.gate.totals(p.who)[KIT] or 0) == 0 then
			local planned = w.gate.plan(p.who, { kind = "add", itemId = KIT, n = 1 })
			if planned == nil then
				return
			end
			w.commit(planned, nil, p.who)
		end
		local kits = w.gate.totals(p.who)[KIT]
		local before: { [string]: any } = {}
		local lowest = 1
		for _, entry in ipairs(withRecord(w.entries(p.who))) do
			before[entry.instanceId] = entry
			if entry.location == "equipped" or (entry.location == "carried" and entry.itemId ~= SHIELD) then
				lowest = math.min(lowest, entry.attributes.durability / entry.attributes.maxDurability)
			end
		end
		local view, restored = w.store.repair(p.who, KIT)
		if lowest == 1 then
			eq(view, nil, "nothing to repair")
			eq(restored, "nothing", "the code")
			return
		end
		check(view, "repaired: " .. tostring(restored))
		eq(w.gate.totals(p.who)[KIT] or 0, kits - 1, "one kit")
		local changed = 0
		for _, entry in ipairs(withRecord(w.entries(p.who))) do
			local old = before[entry.instanceId]
			if show(old.attributes) ~= show(entry.attributes) then
				changed += 1
				local max = old.attributes.maxDurability
				local after: any = table.clone(old.attributes)
				eq(after.durability / max, lowest, "the most damaged one")
				eq(restored, math.min(max - after.durability, math.ceil(max / 2)), "restored")
				after.durability += restored
				after.rev += 1
				replace(p, old.itemId, old.attributes, after)
			end
		end
		eq(changed, 1, "one repaired record")
		did.repair += 1
	end
	function act.throw(at, p)
		local w = at.w
		local entry: any = nil
		for _, other in ipairs(withRecord(entriesAt(at, p, "equipped"))) do
			entry = if other.itemId == SPEAR then other else entry
		end
		if entry == nil then
			return
		end
		check(w.store.swing(p.who, SPEAR, entry.instanceId), "a throw with a record")
		p.thrown = nil
		local outside = w.outside(p.who)
		w.change({ remove = { entry.instanceId } }, p.who)
		allToLoose(p, outside.loose, { entry })
		checkPools(at, p, outside.loose, outside.custody)
		local after = worn(entry.attributes, s.rules.WEAR.hit)
		local mode = rng(3)
		if mode == 1 then
			hit(at, p, SPEAR, "throw")
			replace(p, SPEAR, entry.attributes, after)
			outside.loose[#outside.loose].attributes = after
			eq(w.store.takeThrown(p.who), nil, "the throw is over, the spear stays in loose")
			checkPools(at, p, outside.loose, outside.custody)
			did.throwHitFirst += 1
			return
		end
		local handle = assert(w.store.takeThrown(p.who), "a handle")
		forget(p, textOf(entry))
		table.remove(outside.loose)
		checkPools(at, p, outside.loose, outside.custody)
		local bag = { live = true, handle = handle, attributes = entry.attributes, owner = p, born = tick }
		table.insert(at.bags, bag)
		if mode == 2 then
			hit(at, p, SPEAR, "throw")
			bag.attributes = after
			did.throwHitInBag += 1
		else
			p.thrown = bag
			did.throwHitLater += 1
		end
	end
	-- The hit of an earlier throw: it finds the bag, or nothing when somebody has the spear already.
	function act.lateHit(at, p)
		local bag = p.thrown
		if bag then
			hit(at, p, SPEAR, "throw")
			p.thrown = nil
			if bag.live then
				bag.attributes = worn(bag.attributes, s.rules.WEAR.hit)
			end
			did.lateHit += 1
		end
	end
	local function liveBags(at: any): { any }
		local list = {}
		for _, bag in ipairs(at.bags) do
			if bag.live then
				table.insert(list, bag)
			end
		end
		return list
	end
	local function adopt(at: any, p: any, bag: any, mode: string)
		local w = at.w
		local pools = show(w.outside(p.who))
		local before = idsOf(at, p)
		local arrived = false
		local ok, answer = pcall(w.store.adopt, p.who, bag.handle, function(): any
			local planned = w.gate.plan(p.who, { kind = "add", itemId = SPEAR, n = 1 })
			if mode == "raise" then
				error("no", 0)
			elseif mode == "refuse" or planned == nil then
				return false
			end
			w.commit(planned, nil, p.who)
			arrived = true
			if mode == "raiseLate" then
				error("no", 0)
			end
			return true
		end)
		eq(show(w.outside(p.who)), pools, "adopt leaves the pools alone")
		if mode == "raise" then
			check(not ok and answer == "no", "the raise passes")
			bag.live, bag.spent = false, true
			lost.adoptRaise += 1
			did.adoptRaise += 1
		elseif not arrived then
			eq(answer, false, "refused")
			did.adoptRefuse += 1
		else
			eq(ok, mode ~= "raiseLate", "the result")
			local id = newId(at, p, before)
			eq(w.look(id, p.who), show(bag.attributes), "the record of the bag")
			expect(p, SPEAR .. show(bag.attributes))
			bag.live, bag.spent = false, true
			if bag.owner ~= p then
				bag.owner.snap = nil -- its unit is with somebody else now
				did.otherAdopts += 1
			end
			if p.snap and (bag.owner ~= p or bag.born < p.snap.at) then
				p.snap.adopted[markOf(bag.attributes)] = true
			end
			did[if mode == "raiseLate" then "adoptRaiseLate" else "adoptArrive"] += 1
		end
	end
	function act.adopt(at, p)
		local bag = pick(liveBags(at))
		if bag then
			local modes = { "arrive", "arrive", "arrive", "refuse", "raise", "raiseLate" }
			adopt(at, p, bag, modes[rng(#modes)])
		end
	end
	-- A handle without a record is a normal grant.
	function act.adoptSpent(at, p)
		local spent = {}
		for _, bag in ipairs(at.bags) do
			if bag.spent then
				table.insert(spent, bag)
			end
		end
		local bag = pick(spent)
		if bag then
			at.w.store.adopt(p.who, bag.handle, function(): boolean
				local source = grab(at, p, SPEAR, nil)
				did.adoptSpent += if source ~= nil then 1 else 0
				return source ~= nil
			end)
		end
	end
	function act.death(at, p)
		local w = at.w
		local outside = w.outside(p.who)
		local carried, equipped = entriesAt(at, p, "carried"), entriesAt(at, p, "equipped")
		local planned, code = w.gate.planClear(p.who)
		w.commit(planned, code, p.who)
		allToLoose(p, outside.loose, carried)
		checkPools(at, p, outside.loose, outside.custody)
		if #equipped > 0 then
			local ids = {}
			for index = #equipped, 1, -1 do
				table.insert(ids, equipped[index].instanceId)
			end
			w.store.releaseWorn(p.who, false, function()
				w.change({ remove = ids }, p.who)
				return ids
			end)
			allToLoose(p, outside.loose, equipped)
			for _, id in ipairs(ids) do
				for index, record in ipairs(outside.loose) do
					if record.instanceId == id then
						table.insert(outside.loose, table.remove(outside.loose, index))
						break
					end
				end
			end
			checkPools(at, p, outside.loose, outside.custody)
		end
		eq(#entriesAt(at, p, "carried") + #entriesAt(at, p, "equipped"), 0, "nothing is left")
		did.death += if #carried > 0 and #equipped > 0 then 1 else 0
	end
	function act.deposit(at, p)
		local entry = pick(entriesAt(at, p, "carried"))
		if entry then
			local before = show(at.w.outside(p.who))
			at.w.store.stashRemoval(p.who, entry.itemId, function()
				at.w.commit(
					at.w.gate.planStash(p.who, {
						kind = "deposit",
						itemId = entry.itemId,
						quantity = 1,
						chest = { new = { { itemId = entry.itemId, quantity = 1 } } },
					}),
					nil,
					p.who
				)
			end)
			eq(show(at.w.outside(p.who)), before, "the chest is no custody")
			did.deposit += 1
		end
	end
	function act.withdraw(at, p)
		local entry = pick(entriesAt(at, p, "stash"))
		if entry then
			local w = at.w
			local source, look = "chest", show(entry.attributes)
			if entry.attributes == nil then
				source, look = predict(at, p, entry.itemId, "stash")
			end
			w.store.stashGrant(p.who, entry.itemId, 1, function()
				local planned = w.gate.planStash(p.who, {
					kind = "withdraw",
					itemId = entry.itemId,
					quantity = 1,
					chest = { take = { { instanceId = entry.instanceId, quantity = 1 } } },
				})
				if planned then
					w.commit(planned, nil, p.who)
					claimed(at, p, entry.instanceId, source, look)
					did.withdraw += 1
				end
			end)
		end
	end
	function act.craft(at, p)
		local input = pick(entriesAt(at, p, "carried"))
		local output = ITEMS[rng(#ITEMS)]
		if input == nil or input.itemId == output then
			return
		end
		local w = at.w
		local outside, before = w.outside(p.who), w.entries(p.who)
		local ids = idsOf(at, p)
		local planned
		w.store.found(p.who, function()
			planned = w.gate.planExchange(p.who, { [input.itemId] = 1 }, { [output] = 1 })
		end)
		if planned == nil then
			return
		end
		-- The grid chooses the unit that is used up; the prediction needs to know it.
		local after: { [string]: boolean } = {}
		for _, entry in ipairs(planned.token.next.entries) do
			after[entry.instanceId] = true
		end
		local used: any = nil
		for _, entry in ipairs(before) do
			if not after[entry.instanceId] then
				check(used == nil and entry.itemId == input.itemId, "one unit is used up")
				used = entry
			end
		end
		local source, look = predict(at, p, output, "found", used.instanceId)
		w.commit(planned, nil, p.who)
		allToLoose(p, outside.loose, { used })
		checkPools(at, p, outside.loose, outside.custody)
		claimed(at, p, newId(at, p, ids), source, look)
		did.craft += 1
	end
	function act.stashRemoval(at, p)
		local entry = pick(entriesAt(at, p, "carried"))
		if entry then
			local outside = at.w.outside(p.who)
			at.w.store.stashRemoval(p.who, entry.itemId, function()
				at.w.drop(entry.instanceId, p.who)
			end)
			if entry.attributes ~= nil then
				table.insert(outside.custody, entry)
			end
			checkPools(at, p, outside.loose, outside.custody)
			did.stashRemoval += 1
		end
	end
	function act.stashGrant(at, p)
		local record = pick(at.w.outside(p.who).custody)
		if record then
			local n = rng(2)
			at.w.store.stashGrant(p.who, record.itemId, n, function()
				local left = n
				for _ = 1, rng(3) do
					local source = grab(at, p, record.itemId, if left > 0 then "stash" else nil)
					if source == "custody" then
						left -= 1
						did.stashGrant += 1
					end
				end
			end)
		end
	end
	function act.unstash(at, p)
		local outside = at.w.outside(p.who)
		local record = pick(outside.custody)
		if record then
			local n = rng(2)
			at.w.store.unstash(p.who, record.itemId, n)
			local moved = {}
			for _ = 1, n do
				local index = newestOf(outside.custody, record.itemId)
				if index ~= nil then
					table.insert(moved, 1, table.remove(outside.custody, index))
				end
			end
			for _, other in ipairs(moved) do
				toLoose(p, outside.loose, other)
			end
			checkPools(at, p, outside.loose, outside.custody)
			did.unstash += 1
		end
	end
	function act.snapshot(at, p)
		local snap: any = { at = tick, model = {}, marks = {}, pools = {}, adopted = {} }
		snap.record = at.w.gate.store.snapshot(p.who)
		for _, entry in ipairs(withRecord(at.w.entries(p.who))) do
			snap.model[textOf(entry)] = 1
			snap.marks[markOf(entry.attributes)] = true
		end
		local outside = at.w.outside(p.who)
		for _, list in ipairs({ outside.loose, outside.custody }) do
			for _, record in ipairs(list) do
				snap.pools[markOf(record.attributes)] = true
			end
		end
		p.snap = snap
		did.snapshot += 1
	end
	-- The older record comes back. Whatever is not in it is gone, except the bags that are older than it.
	function act.restore(at, p)
		local snap = p.snap
		if snap == nil then
			return
		end
		local w = at.w
		local outside = w.outside(p.who)
		for _, list in ipairs({ withRecord(w.entries(p.who)), outside.loose, outside.custody }) do
			for _, record in ipairs(list) do
				local mark = markOf(record.attributes)
				if mark ~= 0 and snap.marks[mark] then
					continue
				elseif snap.adopted[mark] then
					lost.restoreAdopted += 1
				elseif snap.pools[mark] then
					lost.restorePools += 1
				end
			end
		end
		for _, bag in ipairs(at.bags) do
			if bag.live and bag.owner == p and bag.born > snap.at then
				bag.live = false
				-- Discarded: the unit is in the restored record again, or gone when it came later.
				lost.restoreBag += 1
			end
		end
		check(w.gate.store.restore(p.who, snap.record), "restored")
		w.store.resetOutside(p.who)
		eq(show(w.outside(p.who)), EMPTY, "the pools are empty")
		p.model, p.snap, p.thrown = snap.model, nil, nil
		-- A swing or throw from before is forgotten: these hits must wear neither an entry nor an older bag.
		for _, itemId in ipairs({ SPEAR, DAGGER, SWORD }) do
			hit(at, p, itemId, "melee")
		end
		hit(at, p, SPEAR, "throw")
		did.restore += 1
	end
	function act.travel(at, _p)
		local p, w = at.a, at.w
		local there = if at == hub then realm else hub
		local q = there.a
		eq(#there.w.entries(q.who), 0, "nobody is there yet")
		eq(show(there.w.outside(q.who)), EMPTY, "nor anything outside")

		-- What the export must hold: the chest and custody, nothing else.
		local outside = w.outside(p.who)
		local expected: { string } = {}
		local maxOf: { [string]: number } = {}
		for _, list in ipairs({ withRecord(entriesAt(at, p, "stash")), outside.custody }) do
			for _, record in ipairs(list) do
				local text = travelText(record.itemId, record.attributes)
				table.insert(expected, text)
				maxOf[text] = record.attributes.maxDurability
			end
		end
		local out = w.store.exportStash(p.who) or {}
		local exported: { string } = {}
		local counts: { [string]: number } = {}
		for itemId, list in pairs(out) do
			counts[itemId] = #list
			for _, raw in ipairs(list) do
				table.insert(exported, travelText(itemId, raw))
			end
		end
		table.sort(expected)
		table.sort(exported)
		eq(table.concat(exported, "\n"), table.concat(expected, "\n"), "the export")

		-- Leaving: the chest through the bulk half, custody, what is held and the pools.
		local ops = {}
		for _, entry in ipairs(w.entries(p.who)) do
			if entry.location == "stash" then
				table.insert(
					ops,
					{ op = "consume", instanceId = entry.instanceId, quantity = entry.quantity }
				)
			end
		end
		if #ops > 0 then
			local ok, code, reason = w.gate.bulk.apply(p.who, ops)
			check(ok, "the chest: " .. tostring(code) .. "/" .. tostring(reason))
		end
		w.store.clearStash(p.who)
		eq(w.store.exportStash(p.who), nil, "the stash is empty")
		checkPools(at, p, outside.loose, {})
		lost.leaveLoose += #outside.loose
		local equipped = {}
		for _, entry in ipairs(entriesAt(at, p, "equipped")) do
			table.insert(equipped, entry.instanceId)
		end
		lost.leaveHeld += #withRecord(entriesAt(at, p, "equipped")) + #withRecord(entriesAt(at, p, "carried"))
		local planned, code = w.gate.planClear(p.who)
		w.commit(planned, code, p.who)
		if #equipped > 0 then
			w.change({ remove = equipped }, p.who)
		end
		w.store.resetOutside(p.who)
		for _, bag in ipairs(at.bags) do
			if bag.live and bag.owner == p then
				bag.live = false
				lost.leaveBag += 1
			end
		end
		eq(#w.entries(p.who), 0, "no entry stays")
		eq(show(w.outside(p.who)), EMPTY, "no pool stays")
		p.model, p.snap, p.thrown = {}, nil, nil

		-- Arriving: in the hub some as entries of the chest, the rest into custody up to the limits of both.
		local crossed = s.transit.weaponsOf(out, counts, function(itemId: string): boolean
			return itemId == SHIELD
		end) or {}
		local room = { [false] = LIMITS.imports, [true] = LIMITS.shields }
		local wanted: { string } = {}
		local rest: { [string]: { any } } = {}
		local function arrive(itemId: string, raw: any): any
			local text = travelText(itemId, raw)
			local attributes = {
				rarity = raw.rarity,
				damageRoll = raw.damageRoll,
				durability = raw.durability,
				maxDurability = maxOf[text],
				rev = 0,
			}
			table.insert(wanted, text)
			expect(q, itemId .. show(attributes))
			return attributes
		end
		for itemId, list in pairs(crossed) do
			rest[itemId] = {}
			for index, raw in ipairs(list) do
				if there == hub and index % 2 == tick % 2 then
					local imported = there.w.store.importedAttributes(itemId, raw)
					eq(show(imported), show(arrive(itemId, raw)), "the imported attributes")
					there.w.stash(string.format("trip%d-%s-%d", tick, itemId, index), itemId, imported)
					room[itemId == SHIELD] -= 1
					did.arrivedInChest += 1
				else
					table.insert(rest[itemId], raw)
				end
			end
		end
		for _, rows in ipairs({ s.weaponDefs.rows, s.shieldDefs.rows }) do
			for _, row in ipairs(rows) do
				for _, raw in ipairs(rest[row.id] or {}) do
					if room[row.id == SHIELD] > 0 then
						room[row.id == SHIELD] -= 1
						arrive(row.id, raw)
					else
						lost.importLimit += 1
					end
				end
			end
		end
		there.w.store.importStash(q.who, rest)
		local arrived: { string } = {}
		for itemId, list in pairs(there.w.store.exportStash(q.who) or {}) do
			for _, raw in ipairs(list) do
				table.insert(arrived, travelText(itemId, raw))
			end
		end
		table.sort(wanted)
		table.sort(arrived)
		eq(table.concat(arrived, "\n"), table.concat(wanted, "\n"), "the arrival")
		did[if there == hub then "toHub" else "toRealm"] += if #arrived > 0 then 1 else 0
		here = there
		verify(there)
	end

	-- The weights: enough of everything, but losses that empty a player are rare.
	local plan = {}
	for name, weight in pairs({
		add = 6,
		found = 4,
		drop = 5,
		retake = 4,
		equip = 8,
		release = 3,
		wear = 5,
		repair = 3,
		throw = 8,
		lateHit = 2,
		adopt = 5,
		adoptSpent = 1,
		death = 1,
		deposit = 3,
		withdraw = 2,
		craft = 3,
		stashRemoval = 4,
		stashGrant = 3,
		unstash = 2,
		snapshot = 2,
		restore = 1,
		travel = 1,
	}) do
		table.insert(plan, { name = name, weight = weight })
	end
	table.sort(plan, function(a: any, b: any)
		return a.name < b.name
	end)
	local bagOf: { string } = {}
	for _, item in ipairs(plan) do
		for _ = 1, item.weight do
			table.insert(bagOf, item.name)
		end
	end

	for index = 1, STEPS do
		tick = index
		local at = here
		local p = if rng(4) == 1 then at.b else at.a
		local name = bagOf[rng(#bagOf)]
		local ok, problem = pcall(function()
			act[name](at, p)
			verify(at)
		end)
		if not ok then
			error(
				string.format(
					"seed %d step %d %s in the %s, player %d: %s",
					seed,
					index,
					name,
					at.name,
					p.user,
					tostring(problem)
				),
				0
			)
		end
	end

	-- Every bag that is still open holds its record.
	tick = STEPS + 1
	for _, at in ipairs({ hub, realm }) do
		for _, bag in ipairs(liveBags(at)) do
			act.death(at, at.b)
			adopt(at, at.b, bag, "arrive")
			check(not bag.live, "the bag is empty")
			verify(at)
		end
		for _, text in ipairs(at.w.faults) do
			check(not string.find(text, "instances", 1, true), text)
		end
		for _, text in ipairs(at.w.warnings) do
			check(string.find(text, "adopt record-lost", 1, true), text)
		end
	end
end

local cases: { Case } = {
	{
		name = "weapon ledger play: seeded play over hub and realm keeps every record in exactly one place",
		run = function(s)
			local did: { [string]: number }, lost: { [string]: number } = {}, {}
			for _, name in ipairs(ACTIONS) do
				did[name] = 0
			end
			for _, name in ipairs(LOSSES) do
				lost[name] = 0
			end
			for seed = 1, SEEDS do
				run(s, seed, did, lost)
			end
			for _, name in ipairs(ACTIONS) do
				check(did[name] > 0, "control: never happened: " .. name)
			end
			for _, name in ipairs(LOSSES) do
				check(lost[name] > 0, "control: never lost by " .. name)
			end
		end,
	},
}

return cases
