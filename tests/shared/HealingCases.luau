--!nonstrict
-- Healing items (#198 S1): the pure rules and picker, the real HealingService with a fake clock and world, the
-- realm ration with the real RunController and ExpeditionStash, the real EldoriaRegen script per place role, and
-- source guards for the wiring. Lune only; Studio behaviour is not covered.
-- subject = { Rules, Service, Ration, RunController, ExpeditionRun, ExpeditionStash, Adapter, PlaceConfig,
--             items, layout, fakes, load(path, env), loadSource(source, env), read }
type Case = { name: string, run: (any) -> () }

local HUB, OLD_HUB, UNIVERSE, REALM = 139294693100935, 88476492267325, 10791440766, 75514499572181

local function expect(condition: any, message: string?)
	if not condition then
		error(message or "expectation failed", 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- One player with the real service. w.inv, w.health and w.character are the fake world.
local function world(s, opts)
	opts = opts or {}
	local w = {
		now = 100,
		inv = { Bandage = 2, HealingSalve = 1, MoonSalve = 1, Wood = 5 },
		character = { name = "first" },
		health = 40,
		maxHealth = 200,
		canAct = true,
		away = false,
		timers = {},
		watchers = 0,
		notes = {},
		used = {},
		draws = 0,
		removed = 0,
	} :: any
	local player = {}
	w.player = player
	w.service = s.Service.new({
		rules = s.Rules,
		item = function(itemId)
			return s.items[itemId]
		end,
		held = function(_, itemId)
			return w.inv[itemId] or 0
		end,
		body = function()
			if w.health <= 0 then
				return nil
			end
			return { character = w.character, health = w.health, maxHealth = w.maxHealth }
		end,
		canAct = function()
			return w.canAct
		end,
		consume = function(_, itemId)
			if w.refuseRemoval then
				return false
			end
			w.inv[itemId] -= 1
			w.removed += 1
			return true
		end,
		setHealth = function(_, health)
			expect(w.removed > #w.used, "the item is gone before the health arrives")
			w.health = health
		end,
		completed = function(_, itemId)
			table.insert(w.used, itemId)
		end,
		cancelDraw = function()
			w.draws += 1
		end,
		watch = function(_, _character, onHealth, onCancel)
			w.watchers += 1
			w.onHealth, w.onCancel = onHealth, onCancel
			return function()
				w.watchers -= 1
			end
		end,
		publish = function(_, character, itemId, endsAt, seconds)
			w.published = { character = character, itemId = itemId, endsAt = endsAt, seconds = seconds }
		end,
		publishReady = function(_, at)
			w.readyAt = at
		end,
		now = function()
			return w.now
		end,
		serverNow = function()
			return w.now + 5000
		end,
		delay = function(seconds, fn)
			local timer = { at = w.now + seconds, fn = fn }
			table.insert(w.timers, timer)
			return function()
				timer.cancelled = not opts.leakyTimers
			end
		end,
		notify = function(_, text)
			table.insert(w.notes, text)
		end,
	})
	if not opts.noAwayCheck then
		w.service.setAwayCheck(function()
			return w.away
		end)
	end
	function w.advance(seconds)
		w.now += seconds
		for _, timer in ipairs(table.clone(w.timers)) do
			if timer.at <= w.now + 1e-9 and not timer.cancelled and not timer.done then
				timer.done = true
				timer.fn()
			end
		end
	end
	function w.use(itemId)
		return w.service.use(player, itemId)
	end
	function w.damage(points)
		w.health -= points
		w.onHealth(w.health)
	end
	return w
end

local function expectKept(w, label)
	expect(w.removed == 0 and #w.used == 0, label .. ": the item is kept")
	expect(not w.service.isUsing(w.player), label .. ": the use is over")
	expect(w.published.itemId == nil and w.watchers == 0, label .. ": attributes and listeners are cleared")
	expect(w.readyAt == nil, label .. ": no cooldown")
end

-- The real `removeItem` and `healing` slices of EldoriaServer with the real HealingService, over a fake
-- ledger, character and timer.
local function serverSlices(s)
	local source = s.read("src/server/EldoriaServer.server.luau")
	local function slice(from, to)
		local first = string.find(source, from, 1, true)
		expect(first ~= nil, "slice start: " .. from)
		local last = string.find(source, to, first, true)
		expect(last ~= nil, "slice end: " .. to)
		return string.sub(source, first :: number, (last :: number) - 1)
	end
	local chunk = slice("local function removeItem(", "-- Layer 4A")
		.. slice("local healing = require(", "Remotes.UseItemRequest.OnServerEvent")
		.. "\nreturn healing"

	local function signal()
		local handlers = {}
		return {
			Connect = function(_, fn)
				handlers[fn] = true
				return {
					Disconnect = function()
						handlers[fn] = nil
					end,
				}
			end,
			Fire = function(...)
				for fn in pairs(table.clone(handlers)) do
					fn(...)
				end
			end,
		}
	end
	local w = { ledger = { Bandage = 3 }, removals = {}, timers = {}, synced = 0 } :: any
	local attributes, changed = {}, {}
	local humanoid = { Health = 40, MaxHealth = 200, HealthChanged = signal() }
	local character = {
		FindFirstChildOfClass = function()
			return humanoid
		end,
		GetAttribute = function(_, name)
			return attributes[name]
		end,
		GetAttributeChangedSignal = function(_, name)
			changed[name] = changed[name] or signal()
			return changed[name]
		end,
		SetAttribute = function(_, name, value)
			attributes[name] = value
			if changed[name] then
				changed[name].Fire()
			end
		end,
	}
	local player = { Character = character, CharacterRemoving = signal(), SetAttribute = function() end }
	local port = {
		projection = function()
			return table.clone(w.ledger)
		end,
		remove = function(_, itemId, count)
			table.insert(w.removals, { itemId = itemId, count = count })
			w.ledger[itemId] -= count
			return true
		end,
		canAct = function()
			return true
		end,
		itemUsed = function() end,
		cancelDraw = function() end,
		setItemUse = function() end,
	}
	local inventories = { [player] = port.projection() }
	local healing = s.loadSource(chunk, {
		require = function()
			return s.Service
		end,
		script = { Parent = {} },
		HealingUse = s.Rules,
		ItemData = {
			Get = function(itemId)
				return s.items[itemId]
			end,
		},
		SurvivorCorePort = port,
		TelemetryHub = { consumed = function() end },
		inventories = inventories,
		syncInventory = function()
			w.synced += 1
		end,
		notify = function() end,
		workspace = {
			GetServerTimeNow = function()
				return 0
			end,
		},
		task = {
			delay = function(_, fn)
				local timer = { fn = fn, cancelled = false }
				table.insert(w.timers, timer)
				return timer
			end,
			cancel = function(timer)
				timer.cancelled = true
			end,
		},
	})
	healing.setAwayCheck(function()
		return false
	end)
	w.healing, w.player, w.character, w.humanoid, w.inventories =
		healing, player, character, humanoid, inventories
	function w.finish()
		for _, timer in ipairs(w.timers) do
			if not timer.cancelled then
				timer.cancelled = true
				timer.fn()
			end
		end
	end
	return w
end

local cases: { Case } = {
	{
		name = "healing server slice: completion removes exactly one unit and syncs",
		run = function(s)
			local w = serverSlices(s)
			expect(w.healing.use(w.player, "Bandage") == true)
			expect(#w.removals == 0, "nothing removed before the end")
			w.finish()
			expect(#w.removals == 1 and w.removals[1].itemId == "Bandage" and w.removals[1].count == 1)
			expect(w.ledger.Bandage == 2 and w.inventories[w.player].Bandage == 2 and w.synced == 1)
			expect(w.humanoid.Health == 90)
		end,
	},
	{
		name = "healing server slice: raising the shield cancels and keeps the item",
		run = function(s)
			local w = serverSlices(s)
			expect(w.healing.use(w.player, "Bandage") == true)
			w.character:SetAttribute("EldoriaBlocking", true)
			expect(not w.healing.isUsing(w.player), "cancelled")
			w.finish()
			expect(#w.removals == 0 and w.ledger.Bandage == 3 and w.humanoid.Health == 40)
		end,
	},
	{
		name = "healing server slice: raising the sword guard cancels and keeps the item, lowering it does not",
		run = function(s)
			local w = serverSlices(s)
			expect(w.healing.use(w.player, "Bandage") == true)
			w.character:SetAttribute("EldoriaGuardDir", nil)
			expect(w.healing.isUsing(w.player), "a lowered guard changes nothing")
			w.character:SetAttribute("EldoriaGuardDir", "left")
			expect(not w.healing.isUsing(w.player), "cancelled")
			w.finish()
			expect(#w.removals == 0 and w.ledger.Bandage == 3 and w.humanoid.Health == 40)
		end,
	},
	{
		name = "healing: item data - a quarter in 2 s for one herb, half in 3 s, full in 5 s",
		run = function(s)
			for itemId, want in pairs({
				Bandage = { 0.25, 2 },
				HealingSalve = { 0.5, 3 },
				MoonSalve = { 1, 5 },
			}) do
				local def = s.items[itemId]
				expect(def.healFraction == want[1] and def.healSeconds == want[2], itemId)
				expect(s.Rules.isHealing(def) and def.HealAmount == nil, itemId .. " has no instant heal")
			end
			for _, itemId in ipairs({ "Bread", "WaterFlask", "Wildberries", "Herb", "OldSword" }) do
				expect(not s.Rules.isHealing(s.items[itemId]), itemId .. " keeps its own path")
			end
			expect(not s.Rules.isHealing(nil))
			local recipe = s.recipes.Bandage.Ingredients
			local ingredients = 0
			for _ in pairs(recipe) do
				ingredients += 1
			end
			expect(recipe.Herb == 1 and ingredients == 1, "one herb")
			expect(table.find(s.Adapter.STARTER_TOOLS, "Bandage") == nil, "not a starter tool")
			expect(has(s.Rules.describe(s.items.Bandage), "25% health in 2 s"), "tooltip")
			expect(s.Rules.describe(s.items.Bread) == nil)
		end,
	},
	{
		name = "healing picker: the largest heal that does not overheal, else the smallest held",
		run = function(s)
			local pick = function(held, health, maxHealth)
				return s.Rules.pick(held, s.items, health, maxHealth or 100)
			end
			local all = { Bandage = 1, HealingSalve = 1, MoonSalve = 1, Bread = 3, Wood = 9 }
			expect(pick(all, 75) == "Bandage" and pick(all, 74) == "Bandage")
			expect(pick(all, 50) == "HealingSalve" and pick(all, 1) == "HealingSalve")
			expect(pick(all, 0) == "MoonSalve")
			expect(pick(all, 90) == "Bandage", "everything overheals: the smallest")
			expect(pick({ HealingSalve = 1, MoonSalve = 1 }, 90) == "HealingSalve")
			expect(pick({ MoonSalve = 1 }, 90) == "MoonSalve")
			expect(pick(all, 100, 200) == "HealingSalve", "fractions of the own maximum")
			expect(pick({ Bandage = 0, Wood = 3 }, 10) == nil and pick({}, 10) == nil)
			expect(pick(nil, 10) == nil and pick(all, 0 / 0) == nil)
		end,
	},
	{
		name = "healing: completion consumes one item once, heals a share of the maximum and caps it",
		run = function(s)
			local w = world(s)
			expect(w.use("Bandage") == true)
			expect(w.service.isUsing(w.player) and w.draws == 1, "an open bow draw ends")
			expect(
				w.published.itemId == "Bandage" and w.published.endsAt == 5102 and w.published.seconds == 2
			)
			w.advance(1.9)
			expect(w.removed == 0 and w.health == 40, "nothing before the end")
			w.advance(0.1)
			expect(w.removed == 1 and w.inv.Bandage == 1 and w.health == 90, "25 % of 200")
			expect(#w.used == 1 and w.published.itemId == nil and w.watchers == 0)
			expect(w.readyAt == 5112, "10 s cooldown")
			w.advance(60)
			expect(w.removed == 1, "exactly once")
			w.health = 190
			expect(w.use("HealingSalve") == true)
			w.advance(3)
			expect(w.health == 200, "capped")
		end,
	},
	{
		name = "healing: every cancel reason keeps the item and starts no cooldown",
		run = function(s)
			for _, reason in ipairs({ "attack", "dodge", "block", "respawn", "left" }) do
				local w = world(s)
				w.use("MoonSalve")
				w.advance(4.9)
				w.service.cancel(w.player, reason)
				w.advance(1)
				expectKept(w, reason)
				expect(w.use("MoonSalve") == true, reason .. ": can be tried again at once")
			end
			local w = world(s)
			w.use("Bandage")
			w.damage(1)
			expectKept(w, "damage")
			w = world(s)
			w.use("Bandage")
			w.damage(40)
			expectKept(w, "death")
			w = world(s)
			w.use("Bandage")
			w.onCancel("block")
			expectKept(w, "raised shield")
			w = world(s)
			w.service.cancel(w.player, "attack")
			expect(#w.notes == 0, "no use, no message")
		end,
	},
	{
		name = "healing: health, leaving and the item are checked again at completion",
		run = function(s)
			local function atEnd(change)
				local w = world(s)
				w.use("Bandage")
				change(w)
				w.advance(2)
				return w
			end
			expectKept(
				atEnd(function(w)
					w.health = 39 -- without any event
				end),
				"unseen damage"
			)
			expectKept(
				atEnd(function(w)
					w.health = 60
					w.onHealth(60) -- the hub regenerates
					w.health = 50
				end),
				"unseen damage after a gain"
			)
			expectKept(
				atEnd(function(w)
					w.away = true
				end),
				"leaving"
			)
			expectKept(
				atEnd(function(w)
					w.canAct = false
				end),
				"rolling or blocking"
			)
			expectKept(
				atEnd(function(w)
					w.health = 200
				end),
				"already full"
			)
			expectKept(
				atEnd(function(w)
					w.health = 0
				end),
				"dead"
			)
			local w = atEnd(function(fake)
				fake.inv.Bandage = 0
			end)
			expectKept(w, "item gone")
			expect(w.health == 40, "no heal without the item")
			w = atEnd(function(fake)
				fake.refuseRemoval = true
			end)
			expectKept(w, "removal refused")
			expect(w.health == 40, "no heal without the removal")
			w = atEnd(function(fake)
				fake.health = 45
				fake.onHealth(45)
			end)
			expect(w.health == 95, "a gain during the use is no reason to stop")
		end,
	},
	{
		name = "healing: refusals start nothing, a second request during a use is ignored",
		run = function(s)
			local function refused(code, itemId, change)
				local w = world(s)
				change(w)
				local ok, why = w.use(itemId)
				expect(ok == false and why == code, code .. ": " .. tostring(why))
				expect(#w.timers == 0 and w.published == nil and w.draws == 0, code .. " starts nothing")
			end
			refused("full", "Bandage", function(w)
				w.health = 200
			end)
			refused("dead", "Bandage", function(w)
				w.health = 0
			end)
			refused("away", "Bandage", function(w)
				w.away = true
			end)
			refused("busy", "Bandage", function(w)
				w.canAct = false
			end)
			refused("unowned", "Bandage", function(w)
				w.inv.Bandage = nil
			end)
			refused("not_healing", "Wood", function() end)
			refused("not_healing", "NoSuchItem", function() end)
			local early = world(s, { noAwayCheck = true })
			local _, code = early.use("Bandage")
			expect(code == "away", "closed until the leaving check is installed")

			local w = world(s)
			w.use("Bandage")
			local ok, why = w.use("MoonSalve")
			expect(ok == false and why == "using" and #w.timers == 1 and #w.notes == 0, "ignored")
			w.advance(2)
			expect(w.inv.MoonSalve == 1 and w.inv.Bandage == 1)
			w.advance(9.5)
			ok, why = w.use("MoonSalve")
			expect(ok == false and why == "cooldown", "one cooldown for all healing items")
			expect(has(w.notes[#w.notes], "in 1 s"), "names the wait")
			w.advance(0.5)
			expect(w.use("MoonSalve") == true, "ready again")
		end,
	},
	{
		name = "healing: a stale timer after a respawn or a restart does nothing; leaving forgets everything",
		run = function(s)
			local w = world(s, { leakyTimers = true }) -- cancelled timers still fire
			w.use("Bandage")
			w.advance(1)
			w.service.cancel(w.player, "respawn")
			w.character = { name = "second" }
			w.use("Bandage")
			w.advance(1) -- the first timer
			expect(w.removed == 0 and w.service.isUsing(w.player), "the new use still runs")
			w.advance(1)
			expect(w.removed == 1, "the second timer completes")

			w = world(s)
			w.use("Bandage")
			w.character = { name = "second" } -- replaced without any event
			w.advance(2)
			expectKept(w, "another character")

			w = world(s)
			w.use("Bandage")
			w.advance(2)
			w.service.leave(w.player)
			expect(w.use("Bandage") == true, "the cooldown is forgotten")
			w.service.leave(w.player)
			expect(w.watchers == 0 and not w.service.isUsing(w.player))
		end,
	},
	{
		name = "ration: a realm visit tops the bandages up to three, once, after the kit; a death brings no second ration",
		run = function(s)
			local function run(held)
				local w = { held = held, runId = nil, ready = false, grants = {} } :: any
				w.ration = s.Ration.new(s.Rules, {
					runId = function()
						return w.runId
					end,
					ready = function()
						return w.ready
					end,
					held = function()
						return w.held
					end,
					grant = function(_, count)
						table.insert(w.grants, count)
						w.held += count
					end,
				})
				return w
			end
			for held, granted in pairs({ [0] = 3, [2] = 1, [5] = 0 }) do
				local w = run(held)
				w.ration.supply("p")
				w.runId = "run-1"
				w.ration.supply("p")
				expect(#w.grants == 0, "not before the kit")
				w.ready = true
				w.ration.supply("p")
				expect((w.grants[1] or 0) == granted, held .. " held: " .. tostring(w.grants[1]))
				w.held = 0
				w.ration.supply("p")
				expect(#w.grants <= 1, "once")
				w.runId = "run-2"
				w.ration.supply("p")
				expect(#w.grants <= 1 and w.held == 0, "not again in the next run of the visit")
				w.ration.leave("p")
				w.ration.supply("p")
				expect(w.held == 3, "again on the next visit")
			end

			-- Die, re-enter, collect the bag: still three.
			local w = run(0)
			w.ready = true
			w.runId = "run-1"
			w.ration.supply("p")
			local bag = w.held
			w.held, w.runId = 0, nil
			w.ration.supply("p")
			w.runId = "run-2"
			w.ration.supply("p")
			expect(w.held == 0, "the ration lies in the bag")
			w.held += bag
			w.ration.supply("p")
			expect(w.held == 3 and #w.grants == 1, "no bandage was made by the death")
		end,
	},
	{
		name = "ration: the real extraction keeps three bandages back: 3 is nothing to extract, 5 exports 2",
		run = function(s)
			local function extract(held)
				local inv = { OldSword = 1, StoneAxe = 1, StonePickaxe = 1 }
				for itemId, count in pairs(held) do
					inv[itemId] = count
				end
				local timers, now, ids, last = {}, 0, 0, nil
				local stash = s.ExpeditionStash.new({
					held = function()
						return table.clone(inv)
					end,
					remove = function(_, itemId, count)
						inv[itemId] = if inv[itemId] > count then inv[itemId] - count else nil
						return true
					end,
					restore = function()
						return true
					end,
					spill = function() end,
					warn = function() end,
				})
				local function yes()
					return true
				end
				local controller = s.RunController.new({
					ExpeditionRun = s.ExpeditionRun,
					stash = stash,
					config = {
						ENABLED = true,
						CARRY_GEAR = true,
						RUN_TIMEOUT_SECONDS = 3600,
						EXTRACT_CHANNEL_SECONDS = 5,
						RANGE_CHECK_INTERVAL_SECONDS = 5,
						REQUEST_COOLDOWN_SECONDS = 0,
						ABORT_CHANNEL_SECONDS = 10,
						ABORT_DAMAGE_LOCK_SECONDS = 10,
					},
					deathDrop = function(projection)
						return s.Rules.keepRation(s.Adapter.deathDrop(projection, s.Adapter.STARTER_TOOLS))
					end,
					now = function()
						return now
					end,
					delay = function(seconds, fn)
						local timer = { at = now + seconds, fn = fn }
						table.insert(timers, timer)
						return function()
							timer.at = math.huge
						end
					end,
					newId = function()
						ids += 1
						return string.format("%08x-0000-4000-8000-%012x", ids, ids)
					end,
					ports = {
						projection = function()
							return table.clone(inv)
						end,
						isLoaded = yes,
						isAlive = yes,
						inRange = yes,
						wornCount = function()
							return 0
						end,
						wornItems = function()
							return {}
						end,
						kill = function() end,
						notify = function(_, kind, data)
							last = { kind = kind, reason = data and data.reason }
						end,
					},
				})
				expect(controller:start("p").ok, "start")
				expect(type(controller:info("p").runId) == "string", "the ration asks for the run id")
				now = 1
				expect(controller:requestExtract("p").ok, "extract")
				now = 7
				for _, timer in ipairs(table.clone(timers)) do
					if timer.at <= now then
						timer.at = math.huge
						timer.fn()
					end
				end
				return stash:totals("p"), inv, last
			end
			local out, inv, last = extract({ Bandage = 3 })
			expect(next(out) == nil and last.reason == "nothing_to_extract", "only the ration")
			expect(inv.Bandage == 3)
			out, inv = extract({ Bandage = 5 })
			expect(out.Bandage == 2 and inv.Bandage == 3, "the rest leaves")
			out, inv = extract({ Bandage = 1, Wood = 4 })
			expect(out.Wood == 4 and out.Bandage == nil and inv.Bandage == 1)
			local death = s.Adapter.deathDrop({ Bandage = 3 }, s.Adapter.STARTER_TOOLS)
			expect(death.drop.Bandage == 3, "a death drops them all")
		end,
	},
	{
		name = "ration: up to three bandages do not disable take all; client and server use the same numbers",
		run = function(s)
			expect(s.Rules.isRation("Bandage", 3) and not s.Rules.isRation("Bandage", 4))
			expect(not s.Rules.isRation("Wood", 1))
			local function hint(...)
				local stacks = { { itemId = "OldSword", quantity = 1 } }
				for _, qty in ipairs({ ... }) do
					table.insert(stacks, { itemId = "Bandage", quantity = qty })
				end
				return s.layout.lootTakeAllHint(stacks)
			end
			local limit = s.Rules.RATION_COUNT
			expect(limit == 3 and hint() and hint(limit) and hint(1, 2), "ration")
			expect(not hint(limit + 1) and not hint(2, 2), "more than the ration, also over two stacks")
			local server = s.read("src/server/EldoriaServer.server.luau")
			expect(has(server, "and not HealingUse.isRation(id, count) then\n\t\t\treturn false"), "server")
		end,
	},
	{
		name = "regen: health refills only in the hub; the default Health script is removed in every place",
		run = function(s)
			for _, place in ipairs({
				{ HUB, UNIVERSE, true },
				{ OLD_HUB, UNIVERSE, true },
				{ REALM, UNIVERSE, false },
				{ 0, 0, false },
			}) do
				expect(s.PlaceConfig.boot(place[1], place[2]).healthRegen == place[3], "boot field")
				local F = s.fakes
				local w = F.newEnvironment()
				local humanoid = F.newHumanoid()
				humanoid.Health = 50
				local character = F.newCharacter(humanoid)
				local script = { Name = "Health", Enabled = true, destroyed = false } :: any
				script.IsA = function(_, class)
					return class == "BaseScript"
				end
				script.Destroy = function()
					script.destroyed = true
				end
				character.GetChildren = function()
					return { script }
				end
				character.ChildAdded = F.newSignal()
				local player = F.newPlayer("Hurt")
				player.Character = character
				w.players:join(player)
				w.env.game.PlaceId, w.env.game.GameId = place[1], place[2]
				local ticks = 0
				w.env.task.wait = function(seconds)
					ticks += 1
					if ticks > 5 then
						error("enough")
					end
					w.clock:advance(seconds)
				end
				w.env.warn = function() end
				w.env.require = F.makeRequire({
					["Eldoria/SurvivorCoreAdapter"] = s.Adapter,
					["Eldoria/PlaceConfig"] = s.PlaceConfig,
				}, "EldoriaRegen")
				pcall(s.load, "src/server/EldoriaRegen.server.luau", w.env)
				expect(script.destroyed, "default script")
				expect((ticks > 0) == place[3], "loop")
				expect(math.abs(humanoid.Health - (if place[3] then 55 else 50)) < 1e-6, "health")
			end
		end,
	},
	{
		name = "healing wiring: branch before the food path, leaving check, cleanup, realm-only ration",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local handler = string.find(server, "Remotes.UseItemRequest.OnServerEvent:Connect(", 1, true)
			local branch = string.find(
				server,
				"if HealingUse.isHealing(data) then\n\t\thealing.use(player, itemId)\n\t\treturn",
				handler,
				true
			)
			local food = string.find(server, 'if data.Type == "Consumable" then', handler, true)
			expect(handler and branch and food and branch < food, "branch first")
			expect(has(server, "SurvivorCorePort.setItemUse(healing)"))
			expect(
				has(
					server,
					"healing.setAwayCheck(function(p)\n\treturn expeditionWorld.isLeaving(p) or (hubTransit ~= nil and hubTransit.isTravelling(p))"
				)
			)
			expect(has(server, "healing.leave(player)"))
			expect(has(server, "player.CharacterRemoving:Connect(function()\n\t\t\t\tonCancel("), "respawn")
			local defaults = string.find(server, "local JOIN_DEFAULT_INVENTORY = {", 1, true)
			expect(not has(string.sub(server, defaults, defaults + 200), "Bandage"), "no bandage at join")
			local expedition = s.read("src/server/ExpeditionWorld.luau")
			expect(has(expedition, "return if realm then HealingUse.keepRation(plan) else plan"))
			expect(
				has(expedition, "returns.deliver(player)\n\t\tration.supply(player)"),
				"after the carried gear"
			)
			local _, leaves = string.gsub(expedition, "ration%.leave%(player%)", "")
			expect(leaves == 2, "forgotten on leave")
			local client = s.read("src/client/EldoriaClient.client.luau")
			expect(has(client, 'EldoriaInput.on("quickHeal"') and s.Rules.KEY_NAME == "G")
			local hud = s.read("src/client/EldoriaHealing.client.luau")
			for _, banned in ipairs({ "FireServer", "InvokeServer", "SetAttribute(", "rbxassetid" }) do
				expect(not has(hud, banned), "the HUD only shows: " .. banned)
			end
			expect(has(s.read("src/client/UiKit.luau"), "function drawers.bandage("), "drawn icon")
		end,
	},
}

return cases
