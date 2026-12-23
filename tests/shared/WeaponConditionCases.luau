--!strict
-- Tests for the weapon condition of the owning client: message (WeaponConditionProtocol), outbox, client state, the
-- payload of the real WeaponInstances store, the scheduling block of EldoriaServer run with fakes, and source pins.
-- Lune only, no Studio. subject = { protocol, outbox, state, instances, rules, defs, items, read, load }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local CLIENT = "src/client/EldoriaClient.client.luau"
local MODULE = "src/client/WeaponConditionClient.luau"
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

local function count(text: string, needle: string): number
	local n, from = 0, 1
	while true do
		local at = string.find(text, needle, from, true)
		if at == nil then
			return n
		end
		n += 1
		from = at + #needle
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

local function entry(rarity: any, durability: any, maxDurability: any): any
	return {
		rarity = rarity,
		durability = durability,
		maxDurability = maxDurability,
		broken = durability == 0,
		damage = 10,
	}
end

local function message(items: any, rev: any?): any
	return { t = "weaponCondition", rev = if rev == nil then 1 else rev, items = items }
end

-- "Rare 5/10, Common 0/10!" (! = broken)
local function text(list: { any }?): string
	local out = {}
	for _, e: any in ipairs(list or {}) do
		local mark = if e.broken then "!" else ""
		table.insert(out, string.format("%s %d/%d%s", e.rarity, e.durability, e.maxDurability, mark))
	end
	return table.concat(out, ", ")
end

-- The real store over fake live inventories: world.inv[player] is the projection.
local function newWorld(s: any): any
	local api = assert(s.instances.new({ itemRules = s.rules, rows = s.defs.rows }))
	local w: any = { inv = {} }
	w.store = api.newStore(987654321012, s.items.Get, {
		projection = function(player: any): any
			return table.clone(w.inv[player] or {})
		end,
		userId = function(player: any): number
			return player.id
		end,
	})
	function w.set(player: any, inv: any)
		w.inv[player] = inv
		w.store.align(player)
	end
	function w.payload(player: any, rev: number?): any
		return s.protocol.encode(w.store.conditionsFor(player), rev or 1)
	end
	return w
end

-- Forces the look of a held record (the record itself is live).
local function forge(s: any, record: any, rarity: string, damageRoll: number, durability: number?)
	record.rarity = rarity
	record.damageRoll = damageRoll
	record.condition = (s.rules.newCondition(rarity, s.defs.byId[record.itemId].baseDurability))
	if durability then
		record.condition.durability = durability
	end
end

-- An outbox with a fake clock; box.payload is what build returns, box.fail makes send fail.
local function newBox(s: any): any
	local b: any = { now = 100, payload = {}, sent = {}, attempts = 0, fail = nil }
	b.out = s.outbox.new({
		clock = function(): number
			return b.now
		end,
		build = function(_player: any, rev: number): any
			return s.protocol.encode(b.payload, rev)
		end,
		send = function(player: any, msg: any): boolean
			b.attempts += 1
			if b.fail == "throw" then
				error("no network")
			elseif b.fail then
				return false
			end
			table.insert(b.sent, { player = player, message = msg, at = b.now })
			return true
		end,
		same = s.protocol.samePayload,
		empty = s.protocol.encode({}, 0),
	})
	-- Runs every flush that becomes due until `untilTime`, like the scheduler of the server.
	function b.run(player: any, untilTime: number)
		while true do
			local wait = b.out.delay(player, b.now)
			if wait == nil or b.now + wait > untilTime then
				break
			end
			b.now += wait
			b.out.flush(player)
		end
		b.now = untilTime
	end
	return b
end

local cases: { Case } = {
	{
		name = "weapon condition message: round trip is a fresh copy with exactly the documented fields",
		run = function(s)
			local source = { [DAGGER] = { entry("Epic", 90, 100), entry("Common", 0, 40) } }
			local msg = s.protocol.encode(source, 7)
			local got, reason = s.protocol.validate(msg)
			check(got, "valid: " .. tostring(reason))
			eq(got.t, "weaponCondition", "type")
			eq(got.rev, 7, "rev")
			eq(text(got.items[DAGGER]), "Epic 90/100, Common 0/40!", "entries")
			check(got.items[DAGGER] ~= msg.items[DAGGER], "a new list")
			check(got.items[DAGGER][1] ~= msg.items[DAGGER][1], "new entries")
			check(msg.items[DAGGER][1] ~= source[DAGGER][1], "encode copies")
			check(s.protocol.validate(message({})), "an empty update is valid")
		end,
	},
	{
		name = "weapon condition message: bad types, bounds, rarities, sizes and unknown fields are rejected",
		run = function(s)
			local good = entry("Rare", 5, 10)
			check(s.protocol.validate(message({ [DAGGER] = { good } })), "the base message is valid")
			local function badEntry(what: string, change: (any) -> ())
				local e = table.clone(good)
				change(e)
				check(not s.protocol.validate(message({ [DAGGER] = { e } })), what .. " must be rejected")
			end
			for _, rarity in ipairs({ "Legendary", "rare", "", "Mythic", 3, false } :: { any }) do
				badEntry("rarity " .. tostring(rarity), function(e)
					e.rarity = rarity
				end)
			end
			badEntry("missing rarity", function(e)
				e.rarity = nil
			end)
			for _, n in ipairs({ 0 / 0, math.huge, -math.huge, -1, 11, "5", false } :: { any }) do
				badEntry("durability " .. tostring(n), function(e)
					e.durability = n
				end)
			end
			for _, n in ipairs({ 0 / 0, math.huge, -1, 4, 1e12, "10" } :: { any }) do
				badEntry("maxDurability " .. tostring(n), function(e)
					e.maxDurability = n
				end)
			end
			badEntry("both infinite", function(e)
				e.durability, e.maxDurability = math.huge, math.huge
			end)
			badEntry("broken as number", function(e)
				e.broken = 0
			end)
			for _, n in ipairs({ 0 / 0, math.huge, -1, 2.5, "10", false } :: { any }) do
				badEntry("damage " .. tostring(n), function(e)
					e.damage = n
				end)
			end
			badEntry("missing damage", function(e)
				e.damage = nil
			end)
			for _, field in ipairs({ "uid", "serial", "damageRoll", "x" }) do
				badEntry("extra field " .. field, function(e)
					e[field] = 1
				end)
			end
			badEntry("array part", function(e)
				e[1] = 1
			end)

			local full = {}
			for _ = 1, 64 do
				table.insert(full, good)
			end
			check(s.protocol.validate(message({ [DAGGER] = full })), "64 of one item fit")
			local over = table.clone(full)
			table.insert(over, good)
			local holed: any = { good }
			holed[3] = good
			local withKey: any = { good }
			withKey.x = good
			for what, items in
				pairs({
					["65 of one item"] = { [DAGGER] = over },
					["65 in total"] = { [DAGGER] = full, [SWORD] = { good } },
					["empty list"] = { [DAGGER] = {} },
					["list with a hole"] = { [DAGGER] = holed },
					["list with a string key"] = { [DAGGER] = withKey },
					["list is no table"] = { [DAGGER] = 5 },
					["entry is no table"] = { [DAGGER] = { 5 } },
					["numeric item id"] = { { good } },
					["empty item id"] = { [""] = { good } },
					["long item id"] = { [string.rep("a", 65)] = { good } },
					["items is a string"] = "x",
				} :: { [string]: any })
			do
				check(not s.protocol.validate(message(items)), what .. " must be rejected")
			end
			for _, rev in ipairs({ 0, -1, 1.5, 0 / 0, math.huge, "1", false } :: { any }) do
				check(not s.protocol.validate(message({}, rev)), "rev " .. tostring(rev))
			end
			for _, junk in
				ipairs(
					{ 5, "x", {}, { t = "snapshot", rev = 1, items = {} }, { t = "weaponCondition" } } :: { any }
				)
			do
				check(not s.protocol.validate(junk), "junk " .. tostring(junk))
			end
			local extra = message({})
			extra.salt = 1
			check(not s.protocol.validate(extra), "unknown message field")
		end,
	},
	{
		name = "weapon condition message: encode cuts to 64 best-first over all items and leaves out bad entries",
		run = function(s)
			local daggers, swords = {}, {}
			for i = 1, 40 do
				table.insert(daggers, entry(if i <= 20 then "Epic" else "Common", 10, 10))
				table.insert(swords, entry(if i <= 30 then "Rare" else "Epic", if i <= 30 then 9 else 0, 9))
			end
			local msg = s.protocol.encode({ [DAGGER] = daggers, [SWORD] = swords }, 1)
			check(s.protocol.validate(msg), "the client accepts the cut message")
			-- 20 epic daggers, 30 rare swords, then 14 of the common daggers; the broken epic swords come last.
			eq(#msg.items[DAGGER], 34, "daggers")
			eq(#msg.items[SWORD], 30, "swords")
			for i, e in ipairs(msg.items[DAGGER]) do
				eq(e.rarity, if i <= 20 then "Epic" else "Common", "the order is kept at " .. i)
			end
			for _, e in ipairs(msg.items[SWORD]) do
				check(not e.broken, "broken ones are cut first")
			end
			local mixed = s.protocol.encode({
				[DAGGER] = { entry("Legendary", 1, 1), entry("Rare", 0 / 0, 1), entry("Rare", 1, 2) },
				[SWORD] = { entry("Rare", 3, 2) },
				[string.rep("a", 65)] = { entry("Rare", 1, 2) },
			}, 1)
			check(s.protocol.validate(mixed), "still valid")
			eq(text(mixed.items[DAGGER]), "Rare 1/2", "only the good entry")
			eq(mixed.items[SWORD], nil, "no empty list")
		end,
	},
	{
		name = "weapon condition message: samePayload sees every difference and ignores the revision",
		run = function(s)
			local function msg(items: any, rev: number?): any
				return s.protocol.encode(items, rev or 1)
			end
			local base = msg({ [DAGGER] = { entry("Rare", 5, 10) } })
			check(s.protocol.samePayload(base, msg({ [DAGGER] = { entry("Rare", 5, 10) } }, 9)), "same")
			check(s.protocol.samePayload(msg({}), msg({})), "both empty")
			for _, other in
				ipairs({
					{},
					{ [SWORD] = { entry("Rare", 5, 10) } },
					{ [DAGGER] = { entry("Rare", 4, 10) } },
					{ [DAGGER] = { entry("Epic", 5, 10) } },
					{ [DAGGER] = { entry("Rare", 5, 11) } },
					{ [DAGGER] = { entry("Rare", 5, 10), entry("Rare", 5, 10) } },
					{ [DAGGER] = { entry("Rare", 5, 10) }, [SWORD] = { entry("Rare", 5, 10) } },
				} :: { any })
			do
				check(not s.protocol.samePayload(base, msg(other)), "differs")
				check(not s.protocol.samePayload(msg(other), base), "differs the other way round")
			end
		end,
	},
	{
		name = "weapon condition state: stale, duplicate and out-of-order revisions change nothing; full replace; copies",
		run = function(s)
			local state = s.state.new()
			eq(#state.get(DAGGER), 0, "nothing known")
			check(state.apply(message({ [DAGGER] = { entry("Rare", 5, 10) } }, 3)), "the first revision")
			check(not state.apply(message({}, 3)), "duplicate")
			check(not state.apply(message({}, 2)), "out of order")
			eq(text(state.get(DAGGER)), "Rare 5/10", "kept")
			local copy = state.get(DAGGER)
			copy[1].durability = 0
			table.insert(copy, entry("Epic", 1, 1))
			eq(text(state.get(DAGGER)), "Rare 5/10", "a reader cannot change the state")
			check(state.apply(message({ [SWORD] = { entry("Epic", 1, 2) } }, 5)), "a gap is fine")
			eq(#state.get(DAGGER), 0, "full replace")
			eq(text(state.get(SWORD)), "Epic 1/2", "new content")
			check(state.apply(message({}, 6)), "emptied")
			eq(#state.get(SWORD), 0, "empty")
		end,
	},
	{
		name = "weapon condition payload: held records best-first like bestFor, equals by the lower serial",
		run = function(s)
			local w, player = newWorld(s), { id = 1 }
			w.set(player, { [DAGGER] = 6, IronSword = 1 })
			local records = w.store.recordsFor(player, DAGGER)
			forge(s, records[1], "Common", 13)
			forge(s, records[2], "Epic", 14, 0) -- broken
			forge(s, records[3], "Rare", 12, 30)
			forge(s, records[4], "Rare", 14, 20)
			forge(s, records[5], "Rare", 12, 40) -- equal to record 3 except the condition: the serial decides
			forge(s, records[6], "Uncommon", 14, 10)
			local list = w.store.conditionsFor(player)[DAGGER]
			local got = {}
			for _, e in ipairs(list) do
				table.insert(got, e.rarity .. " " .. e.durability)
			end
			eq(
				table.concat(got, ", "),
				"Rare 20, Rare 30, Rare 40, Uncommon 10, Common "
					.. records[1].condition.durability
					.. ", Epic 0",
				"order"
			)
			eq(w.store.bestFor(player, DAGGER), records[4], "the first entry is the bestFor record")
			eq(list[6].broken, true, "broken flag")
			eq(w.store.conditionsFor(player).IronSword, nil, "legacy tools have no records")
			eq(next(w.store.conditionsFor({ id = 9 })), nil, "an unknown player has none")
		end,
	},
	{
		name = "weapon condition payload: plain copies with the resolved damage, without uid, serial or roll",
		run = function(s)
			local w, player = newWorld(s), { id = 1 }
			w.set(player, { [DAGGER] = 1 })
			local before = w.store.bestFor(player, DAGGER).condition.durability
			local allowed =
				{ rarity = true, durability = true, maxDurability = true, broken = true, damage = true }
			local api = s.instances.new({ itemRules = s.rules, rows = s.defs.rows })
			local resolved = api.resolve(w.store.bestFor(player, DAGGER), s.items.Get(DAGGER))
			eq(w.store.conditionsFor(player)[DAGGER][1].damage, resolved.damage, "damage equals resolve()")
			for _, list in ipairs({ w.store.conditionsFor(player)[DAGGER], w.payload(player).items[DAGGER] }) do
				for key in pairs(list[1]) do
					check(allowed[key], "leaks " .. tostring(key))
				end
				list[1].durability = 0
				list[1].rarity = "Epic"
				table.clear(list)
			end
			eq(w.store.bestFor(player, DAGGER).condition.durability, before, "the record is untouched")
			eq(#w.store.conditionsFor(player)[DAGGER], 1, "the pool is untouched")
		end,
	},
	{
		name = "weapon condition payload: stash and loose excluded; wear, deposit and withdrawal change it",
		run = function(s)
			local w, player = newWorld(s), { id = 1 }
			w.set(player, { [DAGGER] = 3 })
			local records = w.store.recordsFor(player, DAGGER)
			forge(s, records[1], "Epic", 13, 50)
			forge(s, records[2], "Rare", 13, 40)
			forge(s, records[3], "Common", 13, 30)
			local function now(): string
				local out = {}
				for _, e in ipairs(w.store.conditionsFor(player)[DAGGER] or {}) do
					table.insert(out, e.rarity .. e.durability)
				end
				return table.concat(out, " ")
			end
			eq(now(), "Epic50 Rare40 Common30", "all held")
			local full = w.payload(player)
			w.store.swing(player, DAGGER)
			local hit = { attacker = player, weapon = DAGGER, source = "melee", damage = 1 }
			eq(w.store.wearHit(hit), nil, "an ordinary hit has no notice")
			eq(now(), "Epic49 Rare40 Common30", "but it changes the payload")
			check(not s.protocol.samePayload(full, w.payload(player)), "so it is sent")

			w.store.stashRemoval(player, DAGGER, function()
				w.inv[player][DAGGER] = 2
			end)
			w.store.align(player) -- the sync after the deposit finds nothing left to move
			eq(now(), "Epic49 Rare40", "the deposited one is gone")
			w.set(player, { [DAGGER] = 1 })
			eq(now(), "Epic49", "a dropped one is gone")
			w.store.stashGrant(player, DAGGER, 1, function()
				w.inv[player][DAGGER] = 2
			end)
			eq(now(), "Epic49 Common30", "the withdrawn one is back")
			w.set(player, {})
			eq(next(w.payload(player).items), nil, "nothing held, nothing sent")
		end,
	},
	{
		name = "weapon condition payload: 64 units at most, also with more records held",
		run = function(s)
			local w, player = newWorld(s), { id = 1 }
			local arrived = {}
			for i = 1, 80 do
				arrived[i] = { rarity = "Common", damageRoll = 13, durability = 1 }
			end
			w.set(player, {})
			local def = s.items.Get(DAGGER)
			local low = s.instances.rollRange(def.Damage)
			for _, e in ipairs(arrived) do
				e.damageRoll = low
			end
			w.store.importStash(player, { [DAGGER] = arrived })
			w.store.stashGrant(player, DAGGER, 60, function()
				w.inv[player][DAGGER] = 60
			end)
			w.store.stashGrant(player, DAGGER, 20, function()
				w.inv[player][DAGGER] = 80
			end)
			eq(#w.store.conditionsFor(player)[DAGGER], 80, "80 held")
			local msg = w.payload(player)
			eq(#msg.items[DAGGER], 64, "64 sent")
			check(s.protocol.validate(msg), "accepted by the client")
		end,
	},
	{
		name = "weapon condition payload: each player gets only the own records",
		run = function(s)
			local w, a, b = newWorld(s), { id = 1 }, { id = 2 }
			w.set(a, { [DAGGER] = 2 })
			w.set(b, { [SWORD] = 1 })
			check(w.payload(a).items[DAGGER] and not w.payload(a).items[SWORD], "a")
			check(w.payload(b).items[SWORD] and not w.payload(b).items[DAGGER], "b")
			w.store.releasePlayer(a)
			eq(next(w.payload(a).items), nil, "a left")
			check(w.payload(b).items[SWORD], "b is unaffected")
		end,
	},
	{
		name = "weapon condition outbox: a burst is one send per 0.5 s, the trailing flush has the final state",
		run = function(s)
			local b, player = newBox(s), {}
			eq(b.out.delay(player, b.now), nil, "nothing scheduled")
			for i = 1, 20 do -- 20 hits in 1.0 s
				b.payload = { [DAGGER] = { entry("Rare", 100 - i, 100) } }
				b.out.markDirty(player)
				b.run(player, b.now + 0.05)
			end
			b.run(player, b.now + 5)
			check(#b.sent >= 2 and #b.sent <= 4, "coalesced, got " .. #b.sent)
			for i = 2, #b.sent do
				check(b.sent[i].at - b.sent[i - 1].at >= 0.5 - 1e-6, "interval kept")
				eq(b.sent[i].message.rev, b.sent[i - 1].message.rev + 1, "revisions count up by one")
			end
			eq(b.sent[1].message.rev, 1, "the first revision")
			eq(text(b.sent[#b.sent].message.items[DAGGER]), "Rare 80/100", "the final state was sent")
			check(not b.out.isDirty(player), "clean")
			eq(b.out.delay(player, b.now), nil, "nothing scheduled")
		end,
	},
	{
		name = "weapon condition outbox: due lists only players whose time has come; flush too early does nothing",
		run = function(s)
			local b, one, two = newBox(s), {}, {}
			b.payload = { [DAGGER] = { entry("Rare", 5, 10) } }
			b.out.markDirty(one)
			eq(b.out.due(b.now)[1], one, "due at once")
			eq(b.out.flush(one), "sent", "sent")
			b.out.markDirty(one)
			b.out.markDirty(two)
			local due = b.out.due(b.now)
			check(#due == 1 and due[1] == two, "only the second player")
			eq(b.out.flush(one), "idle", "too early")
			eq(#b.out.due(b.now + 0.5), 2, "both after the interval")
		end,
	},
	{
		name = "weapon condition outbox: unchanged is not sent, an emptied list is sent once, an empty start never",
		run = function(s)
			local b, player = newBox(s), {}
			local function step(): string
				b.now += 1
				b.out.markDirty(player)
				return b.out.flush(player)
			end
			eq(step(), "unchanged", "nothing owned at the start")
			b.payload = { [DAGGER] = { entry("Rare", 5, 10) } }
			eq(step(), "sent", "first content")
			eq(step(), "unchanged", "same content")
			b.payload = {}
			eq(step(), "sent", "emptied")
			eq(next(b.sent[2].message.items), nil, "an empty update")
			eq(b.sent[2].message.rev, 2, "the skipped flushes used no revision")
			eq(step(), "unchanged", "only once")
			eq(#b.sent, 2, "two sends")
		end,
	},
	{
		name = "weapon condition outbox: a failed send stays dirty and is retried with the same revision",
		run = function(s)
			for _, how in ipairs({ "false", "throw" }) do
				local b, player = newBox(s), {}
				b.payload = { [DAGGER] = { entry("Rare", 5, 10) } }
				b.fail = how
				b.out.markDirty(player)
				eq(b.out.flush(player), "retry", how)
				check(b.out.isDirty(player), "still dirty")
				eq(b.out.delay(player, b.now), 1, "first retry after 1 s")
				b.fail = nil
				b.payload = { [DAGGER] = { entry("Rare", 4, 10) } }
				b.run(player, b.now + 1)
				eq(#b.sent, 1, "sent by the retry")
				eq(b.sent[1].message.rev, 1, "the failure used no revision")
				eq(text(b.sent[1].message.items[DAGGER]), "Rare 4/10", "built at flush time")
				check(not b.out.isDirty(player), "clean")
			end
		end,
	},
	{
		name = "weapon condition outbox: three retries, then nothing until the next markDirty, which starts over",
		run = function(s)
			local b, player = newBox(s), {}
			b.payload = { [DAGGER] = { entry("Rare", 5, 10) } }
			b.fail = "false"
			b.out.markDirty(player)
			b.run(player, b.now + 1000)
			eq(b.attempts, 4, "one attempt and three retries")
			eq(b.out.delay(player, b.now), nil, "nothing scheduled")
			check(b.out.isDirty(player), "still dirty")
			b.out.markDirty(player)
			b.run(player, b.now + 1000)
			eq(b.attempts, 8, "the retry count started over")
			b.fail = nil
			b.out.markDirty(player)
			b.run(player, b.now + 1)
			eq(#b.sent, 1, "delivered")
			eq(b.sent[1].message.rev, 1, "still the first revision")
		end,
	},
	{
		name = "weapon condition outbox: release clears dirty, revision, last payload and retries of that player only",
		run = function(s)
			local b, player, other = newBox(s), {}, {}
			b.payload = { [DAGGER] = { entry("Rare", 5, 10) } }
			b.out.markDirty(player)
			b.out.markDirty(other)
			b.out.flush(player)
			b.fail = "false"
			b.payload = {}
			b.now += 1
			b.out.markDirty(player)
			eq(b.out.flush(player), "retry", "a retry is pending")
			b.out.release(player)
			eq(b.out.delay(player, b.now), nil, "nothing scheduled")
			check(not b.out.isDirty(player), "not dirty")
			eq(b.out.flush(player), "idle", "a late flush does nothing")
			check(b.out.delay(other, b.now), "the other player keeps the schedule")
			b.fail = nil
			b.payload = { [DAGGER] = { entry("Rare", 5, 10) } }
			b.out.markDirty(player)
			eq(b.out.flush(player), "sent", "the same content is sent again: last payload forgotten")
			eq(b.sent[2].message.rev, 1, "revision starts over")
		end,
	},
	{
		name = "weapon condition server block: owner only, one task per player, nothing after leave, late remote",
		run = function(s)
			local w = newWorld(s)
			local env: any = { now = 100, live = {}, fired = {}, cancelled = 0 }
			local inventories: any = {}
			local block = slice(
				s.read(SERVER),
				"local weaponConditionRemote = nil",
				"-- Records follow the live inventory."
			) .. [[
return {
	mark = markWeaponConditions,
	leave = function(player)
		cancelWeaponConditionTask(player)
		weaponConditions.release(player)
	end,
	setRemote = function(remote) weaponConditionRemote = remote end,
}]]
			local api = s.load(block, {
				WeaponConditionProtocol = s.protocol,
				WeaponConditionOutbox = s.outbox,
				weaponStore = w.store,
				inventories = inventories,
				warn = function() end,
				os = {
					clock = function(): number
						return env.now
					end,
				},
				task = {
					delay = function(seconds: number, fn: () -> ()): any
						local handle = { at = env.now + seconds, fn = fn }
						table.insert(env.live, handle)
						return handle
					end,
					cancel = function(handle: any)
						local at = table.find(env.live, handle)
						check(at, "only a live task is cancelled")
						table.remove(env.live, at :: number)
						env.cancelled += 1
					end,
				},
			})
			local function run(seconds: number)
				local stop = env.now + seconds
				while true do
					local at = nil
					for i, handle in ipairs(env.live) do
						if handle.at <= stop and (at == nil or handle.at < env.live[at].at) then
							at = i
						end
					end
					if at == nil then
						break
					end
					local handle = table.remove(env.live, at) :: any
					env.now = math.max(env.now, handle.at)
					handle.fn()
				end
				env.now = stop
			end
			local a, b = { id = 1, Name = "A" }, { id = 2, Name = "B" }
			w.set(a, { [DAGGER] = 1 })
			w.set(b, { [SWORD] = 1 })
			api.mark(a)
			api.mark(nil)
			eq(#env.live, 0, "no live inventory, no task")
			inventories[a], inventories[b] = w.inv[a], w.inv[b]
			api.mark(a)
			api.mark(a)
			api.mark(b)
			eq(#env.live, 2, "one task per player")
			run(0.2)
			eq(#env.fired, 0, "no remote yet")
			api.setRemote({
				FireClient = function(_: any, player: any, msg: any)
					table.insert(env.fired, { player = player, message = msg })
				end,
			})
			run(2)
			eq(#env.fired, 2, "both delivered by the retry")
			for _, fired in ipairs(env.fired) do
				local own, foreign = DAGGER, SWORD
				if fired.player == b then
					own, foreign = SWORD, DAGGER
				end
				check(fired.message.items[own], "the own weapon")
				check(not fired.message.items[foreign], "not the one of the other player")
			end
			check(env.fired[1].player ~= env.fired[2].player, "one message each")
			eq(#env.live, 0, "idle when clean")

			w.set(a, {})
			api.mark(a)
			inventories[a] = nil
			api.leave(a)
			eq(#env.live, 0, "the task of the leaving player is cancelled")
			api.mark(a)
			run(10)
			eq(#env.live, 0, "nothing is scheduled after leave")
			eq(#env.fired, 2, "nothing is sent after leave")
		end,
	},
	{
		name = "weapon condition client: require does nothing, start is idempotent, never yields and validates",
		run = function(s)
			local waits, connections, warnings = 0, {}, 0
			local spawned: { () -> () } = {}
			local remoteFound = false
			local modules = { WeaponConditionProtocol = s.protocol, WeaponConditionState = s.state }
			local remote = {
				IsA = function(_: any, class: string): boolean
					return class == "RemoteEvent"
				end,
				OnClientEvent = {
					Connect = function(_: any, fn: any)
						table.insert(connections, fn)
					end,
				},
			}
			local folder = {
				WaitForChild = function(_: any, name: string): any
					return modules[name]
				end,
			}
			local replicated = {
				WaitForChild = function(_: any, name: string): any
					waits += 1
					if name == "Eldoria" then
						return folder
					end
					eq(name, "WeaponCondition", "remote name")
					return if remoteFound then remote else nil
				end,
			}
			local client = s.load(s.read(MODULE), {
				game = {
					GetService = function(): any
						return replicated
					end,
				},
				require = function(module: any): any
					return module
				end,
				task = {
					spawn = function(fn: () -> ())
						table.insert(spawned, fn)
					end,
				},
				warn = function()
					warnings += 1
				end,
			})
			check(waits == 0 and #spawned == 0, "no import side effect")
			eq(#client.get(DAGGER), 0, "get works before start")
			client.start()
			client.start()
			eq(#spawned, 1, "one thread")
			eq(waits, 0, "start itself does not wait")
			spawned[1]()
			eq(warnings, 1, "a missing remote is reported")
			remoteFound = true
			client.start()
			spawned[2]()
			client.start()
			eq(#spawned, 2, "started")
			eq(#connections, 1, "one connection")
			connections[1](message({ [DAGGER] = { entry("Rare", 5, 10) } }, 2))
			eq(text(client.get(DAGGER)), "Rare 5/10", "stored")
			connections[1](message({}, 1))
			connections[1](message({ [DAGGER] = { entry("Rare", 50, 10) } }, 3))
			eq(text(client.get(DAGGER)), "Rare 5/10", "stale and invalid messages change nothing")
			eq(warnings, 2, "the invalid one is reported")
		end,
	},
	{
		name = "weapon condition wiring: remote after InventoryCommand, owner only, dirty marks, release on leave",
		run = function(s)
			local server = s.read(SERVER)
			ordered(server, {
				'commandRemote.Name = "InventoryCommand"',
				"inventoryCommandRemote = commandRemote",
				'remote.Name = "WeaponCondition"',
				"remote.Parent = ReplicatedStorage",
				"weaponConditionRemote = remote",
				"Players.PlayerAdded:Connect(onPlayerAdded)",
			})
			eq(count(server, "weaponConditionRemote"), 3, "declared, read by send, assigned")
			eq(count(server, "FireAllClients"), 0, "never to all clients")
			local created = slice(server, 'remote.Name = "WeaponCondition"', "\nend\n")
			check(not string.find(created, "OnServerEvent", 1, true), "no client to server handler")
			check(
				string.find(
					slice(server, "WeaponConditionOutbox.new({", "\n})\n"),
					"remote:FireClient(player, message)",
					1,
					true
				),
				"sent to the owner"
			)
			local ensure = slice(server, "local function ensureWeaponInstances(player)", "\nend\n")
			check(
				string.sub(ensure, -#"\n\tmarkWeaponConditions(player)") == "\n\tmarkWeaponConditions(player)",
				"every ensure marks as its last step, outside any branch"
			)
			ordered(slice(server, "SurvivorCorePort.onCombatHit(function(ctx)", "\n\tend)"), {
				"weaponStore.wearHit(ctx)\n\t\tmarkWeaponConditions(ctx.attacker)",
				"if notice then",
			})
			local leave = "Players.PlayerRemoving:Connect(function(player)\n\tinventories[player] = nil"
			ordered(slice(server, leave, "\nend)"), {
				"inventories[player] = nil",
				"weaponStore.releasePlayer(player)",
				"cancelWeaponConditionTask(player)",
				"weaponConditions.release(player)",
			})
			-- The inventory snapshot carries no weapon data.
			local inventoryProtocol = s.read("src/shared/Eldoria/InventoryProtocol.luau")
			for _, needle in ipairs({ "rarity", "durability", "weaponCondition" }) do
				check(
					not string.find(inventoryProtocol, needle, 1, true),
					"InventoryProtocol names " .. needle
				)
			end
		end,
	},
	{
		name = "weapon condition wiring: EldoriaClient starts the module after its listeners, in its own thread",
		run = function(s)
			local client = s.read(CLIENT)
			ordered(client, {
				"Remotes.SyncInventory.OnClientEvent:Connect(",
				"UserInputService.InputBegan:Connect(",
				'WaitForChild("EldoriaInventoryGrid", 10)',
				"task.spawn(function()",
				'require(script.Parent:WaitForChild("WeaponConditionClient", 10)).start()',
			})
			local module = s.read(MODULE)
			for _, needle in ipairs({ "FireServer", "Instance.new", "ScreenGui" }) do
				check(
					not string.find(module, needle, 1, true),
					"the client module must not contain " .. needle
				)
			end
			for _, name in ipairs({ "Protocol", "Outbox", "State" }) do
				local source = s.read("src/shared/Eldoria/WeaponCondition" .. name .. ".luau")
				for _, needle in ipairs({ "game:", "Instance.new", "task.", "os.clock" }) do
					check(not string.find(source, needle, 1, true), name .. " must not contain " .. needle)
				end
			end
		end,
	},
}

return cases
