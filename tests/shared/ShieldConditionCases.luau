--!strict
-- Tests for shields in the weapon record store (docs/WEAPON-ITEMS.md "Shields"): rows, mint, wear per block, the broken
-- question, the pin of the worn record, stash and transit, and source pins. Fake inventory and salts; the block itself
-- runs in PortMovementCases on the real Port. Lune only, no Studio.
-- subject = { instances, rules, weaponDefs, shieldDefs, items, protocol, transit, settlement, read, load, list }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local SHIELD = "WoodenShield"
local DAGGER = "DaggerBanditBoot"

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

local function newApi(s: any): any
	local rows = table.clone(s.weaponDefs.rows)
	for _, row in ipairs(s.shieldDefs.rows) do
		table.insert(rows, row)
	end
	return assert(s.instances.new({ itemRules = s.rules, rows = rows }))
end

-- The store over a fake inventory: w.grid = { [stackId] = itemId }, w.worn = the stack id of the worn shield or nil.
local function newWorld(s: any, salt: number?): any
	local w: any = { grid = {}, worn = nil, player = {}, notices = {}, wears = 0, nextId = 0 }
	w.api = newApi(s)
	w.store = w.api.newStore(salt or 987654321012, s.items.Get, {
		projection = function(): (any, any)
			local counts: any, ids: any = {}, {}
			local function add(id: string, itemId: string)
				counts[itemId] = (counts[itemId] or 0) + 1
				ids[itemId] = ids[itemId] or {}
				table.insert(ids[itemId], id)
			end
			for id, itemId in pairs(w.grid) do
				add(id, itemId)
			end
			if w.worn then
				add(w.worn, SHIELD)
			end
			return counts, ids
		end,
		userId = function(): number
			return 7
		end,
		worn = function(): any
			local id = if w.pin then w.pin else w.worn
			return if id then { { itemId = SHIELD, instanceId = id } } else {}
		end,
		shieldWorn = function(_player: any, notice: string?)
			w.wears += 1
			if notice then
				table.insert(w.notices, notice)
			end
			if w.raise then
				error("no remote")
			end
		end,
	})
	function w.sync()
		w.store.align(w.player)
	end
	-- One new unit from a world source; returns its stack id.
	function w.give(itemId: string): string
		w.nextId += 1
		local id = string.format("g%03d", w.nextId)
		w.store.found(w.player, function()
			w.grid[id] = itemId
		end)
		return id
	end
	function w.equip(id: string)
		w.grid[id] = nil
		w.worn = id
		w.sync()
	end
	function w.unequip()
		w.grid[w.worn] = SHIELD
		w.worn = nil
		w.sync()
	end
	function w.look(id: string): string
		local e = w.store.stacksFor(w.player)[id]
		return if e then e.rarity .. " " .. e.durability .. "/" .. e.maxDurability else "-"
	end
	-- Forces the look of the record of a stack.
	function w.forge(id: string, rarity: string, durability: number)
		-- A mark in the live condition tells which record stacksFor shows for this stack.
		local own: any = nil
		for _, candidate in ipairs(w.store.recordsFor(w.player, SHIELD)) do
			local old = candidate.condition.durability
			candidate.condition.durability = -1
			local shown = w.store.stacksFor(w.player)[id]
			if shown and shown.durability == -1 then
				own = candidate
			end
			candidate.condition.durability = old
		end
		check(own, "a record is bound to " .. id)
		local record = own
		record.rarity = rarity
		record.condition = (s.rules.newCondition(rarity, s.shieldDefs.byId[SHIELD].baseDurability))
		record.condition.durability = durability
		table.clear(w.notices)
		w.wears = 0
	end
	function w.stash(): string
		local out = {}
		for _, record in ipairs(w.store.stashFor(w.player, SHIELD)) do
			table.insert(out, record.rarity .. " " .. record.condition.durability)
		end
		return table.concat(out, ", ")
	end
	return w
end

local cases: { Case } = {
	{
		name = "shield rows: real canBlock items without damage, outside the 52 weapon rows; durability grows with rarity",
		run = function(s)
			eq(#s.weaponDefs.rows, 52, "weapon rows")
			eq(#s.shieldDefs.rows, 5, "shield rows")
			check(s.shieldDefs.byId[SHIELD], "WoodenShield")
			for _, row in ipairs(s.shieldDefs.rows) do
				local def = s.items.Get(row.id)
				check(def and def.canBlock and def.equipSlot == "offhand", row.id .. " is a shield item")
				check(def.Damage == nil and (row :: any).damage == nil, "no damage")
				check(s.weaponDefs.byId[row.id] == nil, "no weapon row")
				eq(row.statsStatus, "placeholder-playtest-pending", "marked as placeholder")
				local last = 0
				for _, name in ipairs({ "Common", "Uncommon", "Rare", "Epic" }) do
					local max = s.rules.maxDurability(row.baseDurability, name)
					check(max > last, name .. " lasts longer")
					last = max
				end
			end
			for _, item in pairs(s.items.Items) do
				if item.canBlock then
					local found = false
					for _, row in ipairs(s.shieldDefs.rows) do
						found = found or s.items.Get(row.id) == item
					end
					check(found, item.Name .. " blocks but has no shield row")
				end
			end
		end,
	},
	{
		name = "shield mint: a valid record per unit with the weapon rarity weights, damageRoll 1, never Legendary",
		run = function(s)
			local api = newApi(s)
			local row, def = s.shieldDefs.byId[SHIELD], s.items.Get(SHIELD)
			local seen: any = {}
			for k = 1, 4000 do
				local record = assert(api.deriveRecord(row, def, 12345, 7, k))
				seen[record.rarity] = (seen[record.rarity] or 0) + 1
				eq(record.damageRoll, 1, "no damage roll")
				eq(
					record.condition.durability,
					s.rules.maxDurability(row.baseDurability, record.rarity),
					"new"
				)
			end
			check(seen.Common > seen.Uncommon and seen.Uncommon > seen.Rare, "order of the weights")
			check(seen.Rare > seen.Epic and seen.Epic > 0 and seen.Legendary == nil, "Epic is the top")
			check(math.abs(seen.Common / 4000 - 60 / 99.5) < 0.03, "Common share")
			local record = api.deriveRecord(row, def, 12345, 7, 1)
			record.damageRoll = 2
			check(not api.validate(record, def), "only 1 is a valid roll")

			local w = newWorld(s)
			local id = w.give(SHIELD)
			eq(#w.store.recordsFor(w.player, SHIELD), 1, "minted with the unit, not at equip")
			check(w.look(id) ~= "-", "bound to its cell")
		end,
	},
	{
		name = "shield display data: no damage in tooltip and notice, damage 0 in the unchanged message",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(SHIELD)
			w.equip(id)
			w.forge(id, "Rare", 78)
			local record = w.store.bestFor(w.player, SHIELD)
			local def = s.items.Get(SHIELD)
			eq(w.api.describe(record, def), "Rare Wooden Shield, 78/170", "notice")
			local tip = w.api.tooltip(record, def, s.shieldDefs.byId[SHIELD])
			for key in pairs(tip) do
				check(not string.find(string.lower(key), "damage", 1, true), "tooltip has " .. key)
			end
			eq(tip.rarity .. " " .. tip.durability .. "/" .. tip.maxDurability, "Rare 78/170", "condition")
			local message = s.protocol.encode(w.store.conditionsFor(w.player), 1, w.store.stacksFor(w.player))
			local valid, reason = s.protocol.validate(message)
			check(valid, "the client accepts it: " .. tostring(reason))
			eq(valid.items[SHIELD][1].damage, 0, "damage 0")
			eq(valid.stacks[id].durability, 78, "the worn stack is in the message")
		end,
	},
	{
		name = "shield wear: 2 per block down to 0 and no further; low and broken are told once",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(SHIELD)
			w.equip(id)
			w.forge(id, "Common", 29)
			eq(s.rules.WEAR.blocked, 2, "wear per block")
			local steps = {}
			for _ = 1, 17 do
				w.store.wearBlock(w.player, SHIELD, id)
				table.insert(steps, w.store.stacksFor(w.player)[id].durability)
			end
			eq(table.concat(steps, " "), "27 25 23 21 19 17 15 13 11 9 7 5 3 1 0 0 0", "sequence")
			eq(table.concat(w.notices, " "), "low broken", "each once")
			eq(w.wears, 17, "the display is marked on every block")
			w.raise = true
			w.forge(id, "Common", 10)
			eq(w.store.wearBlock(w.player, SHIELD, id), nil, "a raising host does not escape")
			eq(w.look(id), "Common 8/100", "worn all the same")
		end,
	},
	{
		name = "shield broken gate: only durability 0 of exactly this stack; no record never breaks",
		run = function(s)
			local w = newWorld(s)
			local a, b = w.give(SHIELD), w.give(SHIELD)
			w.equip(a)
			w.forge(a, "Common", 1)
			local function broken(id: string): boolean
				return w.store.isStackBroken(w.player, SHIELD, id)
			end
			eq(broken(a), false, "1 left")
			w.store.wearBlock(w.player, SHIELD, a)
			eq(broken(a), true, "0")
			eq(broken(b), false, "the other shield")
			eq(broken("nope"), false, "unknown stack")
			eq(w.store.isStackBroken({}, SHIELD, a), false, "unknown player")

			local full = newWorld(s)
			for _ = 1, s.instances.MAX_SHIELD_RECORDS do
				full.give(SHIELD)
			end
			local id = full.give(SHIELD)
			full.equip(id)
			eq(full.look(id), "-", "past the cap of the shields")
			for _ = 1, 200 do
				full.store.wearBlock(full.player, SHIELD, id)
			end
			eq(full.store.isStackBroken(full.player, SHIELD, id), false, "never wears, never breaks")
			eq(full.wears, 0, "nothing to show")
		end,
	},
	{
		name = "shield equip and unequip: record and wear stay with the instance id, no reset and no new roll",
		run = function(s)
			local w = newWorld(s)
			local a, b = w.give(SHIELD), w.give(SHIELD)
			w.forge(a, "Common", 40)
			w.forge(b, "Epic", 200)
			for _ = 1, 3 do
				w.equip(a)
				eq(w.look(a) .. ", " .. w.look(b), "Common 40/100, Epic 200/220", "worn")
				w.unequip()
				eq(w.look(a) .. ", " .. w.look(b), "Common 40/100, Epic 200/220", "in the backpack")
			end
			eq(#w.store.recordsFor(w.player, SHIELD), 2, "no new record")
		end,
	},
	{
		name = "shield pin: removals never take the worn record, even the worst one; an all-pinned list ends the loop",
		run = function(s)
			local w = newWorld(s)
			local a, b, c = w.give(SHIELD), w.give(SHIELD), w.give(SHIELD)
			w.equip(a)
			w.forge(a, "Common", 0)
			w.forge(b, "Rare", 100)
			w.forge(c, "Epic", 100)
			w.store.stashRemoval(w.player, SHIELD, function()
				w.grid[b] = nil
			end)
			eq(w.look(a), "Common 0/100", "the worn one keeps its record")
			eq(w.stash(), "Rare 100", "the worst of the others")
			w.grid[c] = nil
			w.sync()
			eq(w.look(a), "Common 0/100", "a loss (drop, death) spares it too")
			eq(#w.store.recordsFor(w.player, SHIELD), 1, "only the worn one is held")
			-- A host that contradicts itself: pinned, but not counted.
			w.pin, w.worn = a, nil
			w.sync()
			eq(#w.store.recordsFor(w.player, SHIELD), 1, "nothing to take: the loop ended")
			w.pin = nil
			w.sync()
			eq(#w.store.recordsFor(w.player, SHIELD), 0, "without the pin it leaves")
		end,
	},
	{
		name = "shield order: equal rarity is decided by durability, a weapon still by its roll",
		run = function(s)
			local w = newWorld(s)
			local a, b, c = w.give(SHIELD), w.give(SHIELD), w.give(SHIELD)
			w.forge(a, "Common", 90)
			w.forge(b, "Common", 10)
			w.forge(c, "Common", 50)
			eq(w.store.bestFor(w.player, SHIELD).condition.durability, 90, "best")
			w.store.stashRemoval(w.player, SHIELD, function()
				w.grid[c] = nil -- the grid takes the highest id, the store the worst record
			end)
			eq(w.stash(), "Common 10", "the most worn one leaves")

			local row, def = s.weaponDefs.byId[DAGGER], s.items.Get(DAGGER)
			local first = assert(w.api.deriveRecord(row, def, 1, 7, 1))
			local second = table.clone(first)
			first.condition = table.clone(first.condition)
			first.condition.durability = 1
			check(w.api.best({ first, second }) == first, "wear alone does not order weapons")
		end,
	},
	{
		name = "shield detach: exactly the record of the worn stack is stashed; without one none moves",
		run = function(s)
			local w = newWorld(s)
			local a, b = w.give(SHIELD), w.give(SHIELD)
			w.equip(a)
			w.forge(a, "Epic", 210)
			w.forge(b, "Common", 3)
			w.store.releaseWorn(w.player, true, function()
				return {}
			end)
			eq(w.stash(), "", "a detach that changed nothing moves nothing")
			w.store.releaseWorn(w.player, true, function()
				w.worn = nil
				return { a }
			end)
			eq(w.stash(), "Epic 210", "the worn one, not the worst")
			eq(w.look(b), "Common 3/100", "the carried one stays")

			local full = newWorld(s)
			local carried = full.give(SHIELD)
			for _ = 2, s.instances.MAX_SHIELD_RECORDS do
				full.give(SHIELD)
			end
			local worn = full.give(SHIELD)
			full.equip(worn)
			local before = full.look(carried)
			check(before ~= "-" and full.look(worn) == "-", "only the carried one has a record")
			full.store.releaseWorn(full.player, true, function()
				full.worn = nil
				return { worn }
			end)
			eq(full.stash(), "", "no record of another shield goes along")
			eq(full.look(carried), before, "and the carried one keeps its own")
		end,
	},
	{
		name = "shield stash and transit: rarity and wear survive deposit, withdrawal and a change of place",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(SHIELD)
			w.forge(id, "Rare", 33)
			w.store.stashRemoval(w.player, SHIELD, function()
				w.grid[id] = nil
			end)
			w.store.stashGrant(w.player, SHIELD, 1, function()
				w.grid.g900 = SHIELD
			end)
			eq(w.look("g900"), "Rare 33/170", "chest and back")
			w.equip("g900")
			w.store.releaseWorn(w.player, true, function()
				w.worn = nil
				return { "g900" }
			end)

			local record, reason = s.transit.build({
				userId = 7,
				nonce = "n",
				destinationPlaceId = 5,
				issuedAt = 1,
				stash = { [SHIELD] = 1 },
				loadout = { [SHIELD] = 1 },
				weapons = w.store.exportStash(w.player),
				equipped = { offhand = SHIELD },
			}, function()
				return true
			end, function()
				return true
			end)
			check(record, "record: " .. tostring(reason))
			eq(record.weapons[SHIELD][1].damageRoll, 1, "the fixed roll passes the record")
			local there = newWorld(s, 5555)
			there.store.importStash(there.player, record.weapons)
			there.store.stashGrant(there.player, SHIELD, 1, function()
				there.grid.g1 = SHIELD
			end)
			there.equip("g1")
			eq(there.look("g1"), "Rare 33/170", "worn again after the journey")
			local bad = newWorld(s)
			bad.store.importStash(
				bad.player,
				{ [SHIELD] = { { rarity = "Rare", damageRoll = 20, durability = 33 } } }
			)
			eq(bad.stash(), "", "a shield with a damage is refused")
		end,
	},
	{
		name = "shield wiring: worn piece only in the store host, wear in a pcall, notices",
		run = function(s)
			local server, port = s.read(SERVER), s.read(PORT)
			for _, name in ipairs({ "function Port.projection(", "function Port.stackIds(" }) do
				local body = slice(port, name, "\nend\n")
				check(not string.find(body, "worn", 1, true), name .. " has no worn piece")
			end
			local block = slice(
				port,
				"movement.tryBlock(player, raw, attackerPosition, direction, src)",
				"armorMitigation("
			)
			check(
				string.find(block, 'if guard == "shield" and type(raw) == "number" and raw > 0 then', 1, true),
				"a shield block with damage only"
			)
			check(string.find(block, "pcall(wearShield, player)", 1, true), "cannot raise")
			local told: any = {}
			local env: any = {
				markWeaponConditions = function()
					told.marks = (told.marks or 0) + 1
				end,
				notify = function(_player: any, text: string)
					table.insert(told, text)
				end,
			}
			local shieldWorn = s.load(
				"local shieldWorn\n"
					.. slice(server, "shieldWorn = function(player, notice, _record)\n\tmark", "\n-- ")
					.. "\nreturn shieldWorn",
				env
			)
			for _, notice in ipairs({ false, "low", "broken" } :: { any }) do
				shieldWorn({}, notice or nil, {})
			end
			eq(told.marks, 3, "every block marks the owner")
			eq(table.concat(told, " | "), "Your shield is almost broken | Your shield broke", "texts")
			-- The one caller of the repair rule is WeaponInstances.repair (RepairCases pins it over all of src).
			local store = s.read("src/server/WeaponInstances.luau")
			eq(select(2, string.gsub(store, "%.applyRepair%(", "")), 1, "single call site")
			check(not string.find(server .. port, "applyRepair", 1, true), "none outside the store")
		end,
	},
	{
		name = "shield budget: 64 weapons leave the shields their records, and the other way round",
		run = function(s)
			local w = newWorld(s)
			for _ = 1, s.instances.MAX_RECORDS_PER_PLAYER + 1 do
				w.give(DAGGER)
			end
			eq(#w.store.recordsFor(w.player, DAGGER), 64, "weapon cap")
			local id = w.give(SHIELD)
			check(w.look(id) ~= "-", "a shield still gets its record")
			for _ = 2, s.instances.MAX_SHIELD_RECORDS + 5 do
				w.give(SHIELD)
			end
			eq(#w.store.recordsFor(w.player, SHIELD), 32, "shield cap")

			local shields = newWorld(s)
			for _ = 1, s.instances.MAX_SHIELD_RECORDS do
				shields.give(SHIELD)
			end
			check(shields.look(shields.give(DAGGER)) ~= "-", "shields take nothing from the weapons")
		end,
	},
	{
		name = "shield budget: a full settlement chest, a full grid and a worn shield all have records",
		run = function(s)
			local w = newWorld(s)
			local chest = s.settlement.STASH_CAPACITY
			check(s.instances.MAX_SHIELD_RECORDS >= chest + 7 + 1, "the cap covers chest, grid and worn")
			for _ = 1, chest do
				local id = w.give(SHIELD)
				w.store.stashRemoval(w.player, SHIELD, function()
					w.grid[id] = nil
				end)
			end
			local ids = {}
			for i = 1, 8 do
				ids[i] = w.give(SHIELD)
			end
			w.equip(ids[1])
			eq(#w.store.stashFor(w.player, SHIELD), chest, "chest")
			for _, id in ipairs(ids) do
				check(w.look(id) ~= "-", "carried or worn " .. id)
			end
		end,
	},
	{
		name = "shield budget: loose records are bounded per class and do not push each other out",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(SHIELD)
			w.forge(id, "Epic", 123)
			w.grid[id] = nil
			w.sync()
			for _ = 1, s.instances.MAX_LOOSE_PER_PLAYER + 10 do
				local dagger = w.give(DAGGER)
				w.grid[dagger] = nil
				w.sync()
			end
			w.grid.back = SHIELD
			w.sync()
			eq(w.look("back"), "Epic 123/220", "74 dropped weapons did not evict it")

			w.grid.back = nil
			w.sync()
			for _ = 1, s.instances.MAX_SHIELD_RECORDS do
				local other = w.give(SHIELD)
				w.forge(other, "Common", 1)
				w.grid[other] = nil
				w.sync()
			end
			-- 32 loose shields: the Epic one was the oldest and is gone; a retake of 33 rolls nothing above the cap.
			for i = 1, s.instances.MAX_SHIELD_RECORDS + 1 do
				w.grid["r" .. i] = SHIELD
			end
			w.sync()
			local records = w.store.recordsFor(w.player, SHIELD)
			eq(#records, 32, "bounded")
			for _, record in ipairs(records) do
				eq(record.condition.durability, 1, "the oldest was evicted")
			end
		end,
	},
	{
		name = "shield budget: import and travel record cut weapons and shields apart",
		run = function(s)
			local function entries(n: number, roll: number): { any }
				local list = {}
				for i = 1, n do
					list[i] = { rarity = "Common", damageRoll = roll, durability = 1 + i % 40 }
				end
				return list
			end
			local roll = s.items.Get(DAGGER).Damage
			eq(s.transit.MAX_WEAPONS, s.instances.MAX_IMPORT_PER_PLAYER, "same weapon limit")
			eq(s.transit.MAX_SHIELDS, s.instances.MAX_SHIELD_RECORDS, "same shield limit")
			local weapons = { [DAGGER] = entries(200, roll), [SHIELD] = entries(50, 1) }
			local record = s.transit.build(
				{
					userId = 7,
					nonce = "n",
					destinationPlaceId = 5,
					issuedAt = 1,
					stash = { [DAGGER] = 200, [SHIELD] = 50 },
					weapons = weapons,
				},
				function()
					return true
				end,
				nil,
				function(itemId: string)
					return s.shieldDefs.byId[itemId] ~= nil
				end
			)
			eq(#record.weapons[DAGGER] .. " " .. #record.weapons[SHIELD], "128 32", "the record")
			eq(record.weapons[SHIELD][32].durability, weapons[SHIELD][50].durability, "the newest stay")

			local w = newWorld(s)
			for _ = 1, 2 do
				w.store.importStash(w.player, weapons)
				eq(#w.store.stashFor(w.player, DAGGER), 128, "imported weapons")
				eq(#w.store.stashFor(w.player, SHIELD), 32, "imported shields")
			end
			for _, path in ipairs({ "src/server/Transit.luau", "src/server/TransitWorld.luau" }) do
				check(string.find(s.read(path), "isShield", 1, true), path .. " passes the shield check")
			end
			eq(
				select(2, string.gsub(s.read("src/server/Transit.luau"), "deps%.isShield%)", "")),
				2,
				"both ways"
			)
		end,
	},
	{
		name = "shield numbers: durability and wear per block each have one source",
		run = function(s)
			eq(s.shieldDefs.byId[SHIELD].baseDurability, 100, "base")
			eq(s.rules.WEAR.blocked, 2, "wear per block")
			local base, wear = {}, {}
			for _, path in ipairs(s.list("src")) do
				local text = s.read(path)
				if
					string.find(text, "baseDurability = %d") and not string.find(path, "WeaponDefs", 1, true)
				then
					table.insert(base, path)
				end
				if string.find(text, "blocked = %d") then
					table.insert(wear, path)
				end
			end
			eq(table.concat(base, " "), "src/shared/Eldoria/ShieldDefs.luau", "durability")
			eq(table.concat(wear, " "), "src/server/ItemRules.luau", "wear")
			local store = s.read("src/server/WeaponInstances.luau")
			check(string.find(store, "wear(record, itemRules.WEAR.blocked)", 1, true), "read from the rules")
		end,
	},
}

return cases
