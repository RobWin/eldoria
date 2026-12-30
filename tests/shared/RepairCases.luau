--!strict
-- Tests for the repair kit (docs/WEAPON-ITEMS.md "Repair"): the real WeaponInstances.repair and RepairService, wired by
-- the real slices of EldoriaServer (service, UseItemRequest handler), over a fake inventory and character. The block with
-- a repaired shield runs in PortMovementCases on the real Port. Lune only, no Studio.
-- subject = { service, instances, rules, weaponDefs, shieldDefs, catalog (ItemData), healing (HealingUse), read, load, list }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local KIT = "RepairKit"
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

local function slice(text: string, first: string, last: string): string
	local from = string.find(text, first, 1, true)
	check(from, "missing " .. first)
	local to = string.find(text, last, (from :: number) + #first, true)
	check(to, "missing " .. last .. " after " .. first)
	return string.sub(text, from :: number, (to :: number) - 1)
end

--[[
	w.grid = { [stackId] = itemId } (one unit each), w.kits, w.worn = stack id of the worn shield. w.use(itemId?) sends a
	UseItemRequest through the real handler; w.notes are the notices since the last w.clear().
]]
local function newWorld(s: any): any
	local w: any = {
		grid = {},
		kits = 0,
		worn = nil,
		notes = {},
		canAct = true,
		away = false,
		used = 0,
		consumed = 0,
		marks = 0,
		heals = 0,
		nextId = 0,
	}
	local humanoid = { Health = 40, MaxHealth = 100 }
	w.humanoid = humanoid
	local player = {
		Character = {
			FindFirstChildOfClass = function(): any
				return humanoid
			end,
		},
		GetAttribute = function(): any
			return nil
		end,
	}
	w.player = player
	local rows = table.clone(s.weaponDefs.rows)
	for _, row in ipairs(s.shieldDefs.rows) do
		table.insert(rows, row)
	end
	local api = assert(s.instances.new({ itemRules = s.rules, rows = rows }))
	w.store = api.newStore(987654321012, s.catalog.Get, {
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
			return if w.worn then { { itemId = SHIELD, instanceId = w.worn } } else {}
		end,
	})
	local function projection(): any
		local counts: any = { [KIT] = if w.kits > 0 then w.kits else nil }
		for _, itemId in pairs(w.grid) do
			counts[itemId] = (counts[itemId] or 0) + 1
		end
		return counts
	end
	local handler: any = nil
	local server = s.read(SERVER)
	local env: any = {
		require = function(): any
			return s.service
		end,
		script = { Parent = {} },
		weaponStore = w.store,
		ItemData = s.catalog,
		HealingUse = s.healing,
		healing = {
			use = function()
				w.heals += 1
			end,
		},
		inventories = { [player] = { [KIT] = 1 } },
		SurvivorCorePort = {
			canAct = function(): boolean
				return w.canAct
			end,
			remove = function(_: any, itemId: string, n: number): boolean
				eq(itemId .. " " .. n, KIT .. " 1", "removes one kit")
				if w.onRemove then
					w.onRemove()
				end
				if w.refuseRemoval or w.kits < 1 then
					return false
				end
				w.kits -= 1
				return true
			end,
			projection = projection,
			itemUsed = function(_: any, itemId: string)
				eq(itemId, KIT, "counted item")
				w.used += 1
			end,
		},
		TelemetryHub = {
			consumed = function()
				w.consumed += 1
			end,
		},
		markWeaponConditions = function()
			w.marks += 1
		end,
		syncInventory = function()
			w.store.align(player)
		end,
		notify = function(_: any, text: string)
			table.insert(w.notes, text)
		end,
		removeItem = function(): boolean
			error("the healing and food path must not run")
		end,
		makeToolInstance = function()
			error("not a tool")
		end,
		Remotes = {
			UseItemRequest = {
				OnServerEvent = {
					Connect = function(_: any, fn: any)
						handler = fn
					end,
				},
			},
		},
	}
	w.inventories = env.inventories
	w.repair = s.load(
		slice(server, "local repair = require(script.Parent.RepairService).new({", "-- ===")
			.. "\nreturn repair",
		env
	)
	w.repair.setAwayCheck(function(): boolean
		return w.away
	end)
	function w.clear()
		table.clear(w.notes)
	end
	function w.use(itemId: any?)
		w.inventories[player] = projection()
		handler(player, itemId or KIT)
	end
	function w.said(): string
		local text = table.concat(w.notes, " | ")
		table.clear(w.notes)
		return text
	end
	-- One new unit with a chosen rarity and durability; returns its stack id.
	function w.give(itemId: string, rarity: string, durability: number): string
		w.nextId += 1
		local id = string.format("g%03d", w.nextId)
		local known: any = {}
		for _, record in ipairs(w.store.recordsFor(player, itemId)) do
			known[record.uid] = true
		end
		w.store.found(player, function()
			w.grid[id] = itemId
		end)
		for _, record in ipairs(w.store.recordsFor(player, itemId)) do
			if not known[record.uid] then
				local row = s.weaponDefs.byId[itemId] or s.shieldDefs.byId[itemId]
				record.rarity = rarity
				record.condition = (s.rules.newCondition(rarity, row.baseDurability))
				record.condition.durability = durability
			end
		end
		return id
	end
	function w.equip(id: string)
		w.grid[id] = nil
		w.worn = id
		w.store.align(player)
	end
	function w.dur(id: string): number
		return w.store.stacksFor(player)[id].durability
	end
	function w.max(id: string): number
		return w.store.stacksFor(player)[id].maxDurability
	end
	return w
end

local cases: { Case } = {
	{
		name = "repair kit item: a consumable without any healing, crafted cheaper than a new shield",
		run = function(s)
			local def = s.catalog.Get(KIT)
			eq(def.Type, "Consumable", "the grid offers Use")
			eq(s.service.ITEM, KIT, "one id")
			check(def.HealAmount == nil and def.healFraction == nil and def.healSeconds == nil, "no healing")
			check(not s.healing.isHealing(def), "not a healing item: the quick use never picks it")
			local function cost(id: string): number
				local n = 0
				for _, count in pairs(s.catalog.Recipes[id].Ingredients) do
					n += count
				end
				return n
			end
			check(cost(KIT) < cost(SHIELD), "cheaper than the shield")
		end,
	},
	{
		name = "repair sequence: broken to full in two kits of half the maximum, the last one only the missing part",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(SHIELD, "Rare", 0)
			w.equip(id)
			w.kits = 5
			w.use()
			eq(w.dur(id), 85, "ceil(170 / 2)")
			eq(w.said(), "Repaired Wooden Shield (+85 durability)", "one notice")
			w.store.wearBlock(w.player, SHIELD, id)
			w.use()
			eq(w.dur(id), 168, "83 + 85")
			w.clear()
			w.use()
			eq(w.dur(id), 170, "never above the maximum")
			eq(w.said(), "Repaired Wooden Shield (+2 durability)", "the restored part is named")
			eq(w.kits, 2, "one kit each")
			eq(w.used .. " " .. w.consumed .. " " .. w.marks, "3 3 3", "counted and shown once per repair")
			w.use()
			eq(w.said(), "Nothing to repair.", "full: refused")
			eq(w.kits .. " " .. w.used, "2 3", "and kept")
			eq(w.humanoid.Health .. " " .. w.heals, "40 0", "no health at any time")
		end,
	},
	{
		name = "repair sequence: many wear and repair rounds stay valid and are never taken for a replay",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(SHIELD, "Common", 100)
			w.equip(id)
			for round = 1, 40 do
				w.store.wearBlock(w.player, SHIELD, id)
				w.kits = 1
				w.use()
				eq(w.dur(id) .. " " .. w.kits, "100 0", "round " .. round)
			end
			local record = w.store.recordsFor(w.player, SHIELD)[1]
			check(s.rules.validate(record.condition), "a valid condition")
			check(#record.condition.ops <= s.rules.OPS_CAP, "bounded operations")
		end,
	},
	{
		name = "repair double click: one kit repairs once, two kits repair twice",
		run = function(s)
			for kits = 1, 2 do
				local w = newWorld(s)
				local id = w.give(SHIELD, "Common", 0)
				w.equip(id)
				w.kits = kits
				w.use()
				w.use()
				eq(w.dur(id), 50 * kits, "durability with " .. kits)
				eq(
					w.kits .. " " .. w.used .. " " .. #w.notes,
					"0 " .. kits .. " " .. kits,
					"kits, uses, notices"
				)
			end
			-- The projection still names a kit that the inventory no longer has.
			local w = newWorld(s)
			local id = w.give(SHIELD, "Common", 10)
			w.equip(id)
			w.kits = 0
			eq(select(2, w.repair.use(w.player)), "not-consumed", "refused")
			eq(w.dur(id) .. " " .. w.used, "10 0", "unchanged")
			eq(w.said(), "The repair failed.", "told")
		end,
	},
	{
		name = "repair order: the kit is taken before the record changes; a failed removal changes nothing",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(DAGGER, "Common", 3)
			w.kits = 1
			local during = nil
			w.onRemove = function()
				during = w.dur(id)
			end
			w.refuseRemoval = true
			w.use()
			eq(during, 3, "not repaired yet")
			eq(w.dur(id) .. " " .. w.kits, "3 1", "refused removal")
			eq(w.used .. " " .. w.marks, "0 0", "not counted")
			w.refuseRemoval = false
			w.clear()
			w.use()
			eq(during, 3, "again not before the removal")
			check(w.dur(id) > 3 and w.kits == 0, "then repaired")
		end,
	},
	{
		name = "repair refusals: dead, away, busy, a disabled layer and an unset leaving check keep kit and wear",
		run = function(s)
			local w = newWorld(s)
			local id = w.give(DAGGER, "Common", 3)
			w.kits = 2
			local function refused(note: string, label: string)
				w.use()
				eq(w.said(), note, label)
				eq(w.kits .. " " .. w.dur(id) .. " " .. w.used .. " " .. w.heals, "2 3 0 0", label)
			end
			w.humanoid.Health = 0
			refused("", "dead")
			eq(w.humanoid.Health, 0, "not revived")
			w.humanoid.Health = 40
			w.away = true
			refused("You cannot repair while leaving.", "away")
			w.away = false
			w.canAct = false
			refused("You cannot repair right now.", "busy")
			w.canAct = true

			local texts: { string } = {}
			local bare = s.service.new({
				isAlive = function(): boolean
					return true
				end,
				canAct = function(): boolean
					return true
				end,
				notify = function(_: any, text: string)
					table.insert(texts, text)
				end,
			})
			eq(select(2, bare.use(w.player)), "away", "closed until the check is set")
			bare.setAwayCheck(function(): boolean
				return false
			end)
			eq(select(2, bare.use(w.player)), "nothing", "no record layer")
			eq(#texts, 2, "one notice each")

			w.kits = 0
			w.use()
			eq(w.said(), "", "no kit: the handler ignores it")
			w.kits = 2
			w.use()
			eq(w.kits, 1, "control: it works")
		end,
	},
	{
		name = "repair target: the lowest share wins, not the lowest number; undamaged items never",
		run = function(s)
			local w = newWorld(s)
			w.kits = 9
			w.use()
			eq(w.said(), "Nothing to repair.", "no item at all")
			local full = w.give(SWORD, "Common", 1)
			w.store.recordsFor(w.player, SWORD)[1].condition.durability = w.max(full)
			w.use()
			eq(w.said() .. w.kits, "Nothing to repair.9", "only an undamaged one")

			local spear = w.give(SPEAR, "Common", 1)
			local spearMax = w.max(spear)
			w.store.recordsFor(w.player, SPEAR)[1].condition.durability = math.floor(spearMax * 0.6)
			local shield = w.give(SHIELD, "Epic", 110) -- half of 220: the larger number, the lower share
			w.equip(shield)
			check(110 > w.dur(spear), "the shield has more points")
			w.use()
			eq(w.dur(shield), 220, "the shield first")
			w.use()
			eq(w.dur(spear), spearMax, "then the spear")
			w.use()
			eq(w.kits, 7, "nothing left to repair")
		end,
	},
	{
		name = "repair target: equal shares go to the weapon, then to the item id, then to the earlier roll",
		run = function(s)
			local w = newWorld(s)
			w.kits = 9
			local shield = w.give(SHIELD, "Common", 0)
			w.equip(shield)
			local sword = w.give(SWORD, "Common", 0)
			local first = w.give(DAGGER, "Common", 0)
			local second = w.give(DAGGER, "Common", 0)
			local order = {}
			for _ = 1, 4 do
				local before: any = {}
				for _, id in ipairs({ shield, sword, first, second }) do
					before[id] = w.dur(id)
				end
				w.use()
				for id, durability in pairs(before) do
					if w.dur(id) ~= durability then
						table.insert(order, id)
					end
				end
			end
			eq(#order, 4, "one item per kit")
			eq(order[3] .. " " .. order[4], sword .. " " .. shield, "sword after the daggers, shield last")
			local records = w.store.recordsFor(w.player, DAGGER)
			check(records[1].condition.durability > 0 and records[2].condition.durability > 0, "both daggers")
		end,
	},
	{
		name = "repair target: a broken duplicate that the best record hides is repaired, bindings stay",
		run = function(s)
			local w = newWorld(s)
			w.kits = 1
			local broken = w.give(DAGGER, "Epic", 0)
			local good = w.give(DAGGER, "Common", 20)
			eq(w.store.bestFor(w.player, DAGGER).condition.durability, 20, "a hit uses the other one")
			w.use()
			check(w.dur(broken) > 0, "the broken cell")
			eq(w.dur(good), 20, "not the best one")
			eq(w.store.bestFor(w.player, DAGGER).rarity, "Epic", "usable again")
		end,
	},
	{
		name = "repair target: carried shields, the stash and loose records are not repaired",
		run = function(s)
			local w = newWorld(s)
			w.kits = 3
			local carried = w.give(SHIELD, "Common", 5)
			local stashed = w.give(DAGGER, "Common", 5)
			local dropped = w.give(SWORD, "Common", 5)
			w.store.stashRemoval(w.player, DAGGER, function()
				w.grid[stashed] = nil
			end)
			w.grid[dropped] = nil
			w.store.align(w.player)
			w.use()
			eq(w.said() .. w.kits, "Nothing to repair.3", "refused")
			eq(w.dur(carried), 5, "carried shield")
			eq(w.store.stashFor(w.player, DAGGER)[1].condition.durability, 5, "stash")
			w.grid.back = SWORD
			w.store.align(w.player)
			eq(w.dur("back"), 5, "loose")
			w.equip(carried)
			w.use()
			eq(w.dur("back") > 5, true, "back in the inventory: 5 of the larger maximum comes first")
			w.use()
			eq(w.dur(carried), 55, "worn: repairable")
		end,
	},
	{
		name = "repair broken: a broken shield works again and the next notices come once more",
		run = function(s)
			local w = newWorld(s)
			w.kits = 1
			local id = w.give(SHIELD, "Common", 1)
			w.equip(id)
			eq(w.store.wearBlock(w.player, SHIELD, id), "broken", "breaks")
			check(w.store.isStackBroken(w.player, SHIELD, id), "broken")
			w.use()
			check(not w.store.isStackBroken(w.player, SHIELD, id), "blocks again")
			local notices = {}
			for _ = 1, 30 do
				local notice = w.store.wearBlock(w.player, SHIELD, id)
				if notice then
					table.insert(notices, notice)
				end
			end
			eq(table.concat(notices, " "), "low broken", "once each")
		end,
	},
	{
		name = "repair wiring: one call site of the rule per store, the branch before healing and food, the leaving check, no gold",
		run = function(s)
			local sites = {}
			for _, path in ipairs(s.list("src")) do
				local text = s.read(path)
				for _ in string.gmatch(text, "%.applyRepair%(") do
					if not string.find(path, "ItemRules.luau", 1, true) then
						table.insert(sites, path)
					end
				end
			end
			-- WeaponLedger is the unwired successor (ADR 0027 slice 4b-2, step 5a); the cutover removes the first one.
			table.sort(sites)
			eq(
				table.concat(sites, " "),
				"src/server/WeaponInstances.luau src/server/WeaponLedger.luau",
				"one call site per store"
			)
			local instances = s.read("src/server/WeaponInstances.luau")
			local quotes = select(2, string.gsub(instances, "%.repairQuote%(", ""))
			eq(quotes, 1, "one quote")
			check(string.find(instances, '.repairQuote(before, "kit", baseValue)', 1, true), "kit, not gold")

			local server = s.read(SERVER)
			local handler = slice(server, "Remotes.UseItemRequest.OnServerEvent:Connect(", "\nend)\n")
			local kit = string.find(handler, 'if itemId == "RepairKit" then\n\t\trepair.use(player)', 1, true)
			local healing = string.find(handler, "HealingUse.isHealing(data)", 1, true)
			check(kit and healing and kit < healing, "the kit branch comes first")
			check(
				string.find(
					server,
					"repair.setAwayCheck(function(p)\n\treturn expeditionWorld.isLeaving(p) or (hubTransit ~= nil and hubTransit.isTravelling(p))",
					1,
					true
				),
				"leaving check"
			)
		end,
	},
}

return cases
