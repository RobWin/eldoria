--!strict
-- Tests for the starter mission "Erster Erfolg" (#443): FirstSuccessRules (pure state), FirstSuccessConfig,
-- FirstSuccessPlacement (pure, fake probes) and source pins for the wiring. No Studio execution: the instances, the
-- guard AI and the chest in a running place are not covered here.
-- Subject: { rules, watch, point, config, loadPlacement, loc, read }.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- Flat open ground at height 5 unless `world` says otherwise.
local function probesOf(world: any): any
	return {
		terrainAt = function(x: number, z: number): number?
			if world.terrain then
				return world.terrain(x, z)
			end
			return 5
		end,
		firstSolidIsTerrain = function(x: number, z: number): boolean
			return not (world.covered and world.covered(x, z))
		end,
		clearBox = function(centre: any, size: any): boolean
			world.boxes = (world.boxes or 0) + 1
			return not (world.blocked and world.blocked(centre, size))
		end,
	}
end

local ORIGIN = { x = 100, y = 5, z = -40 }

-- Fake scheduler: one pending call at a time, fired by hand.
local function scheduler(): any
	local sched: any = { cancelled = 0, lastDelay = nil }
	local pendingFn: (() -> ())? = nil
	local lastFn: (() -> ())? = nil
	function sched.schedule(seconds: number, fn: () -> ()): () -> ()
		sched.lastDelay = seconds
		pendingFn = fn
		lastFn = fn
		return function()
			if pendingFn == fn then
				pendingFn = nil
				sched.cancelled += 1
			end
		end
	end
	function sched.pending(): number
		return if pendingFn then 1 else 0
	end
	function sched.fire()
		local fn = pendingFn
		pendingFn = nil
		if fn then
			fn()
		end
	end
	function sched.fireCancelled()
		if lastFn then
			lastFn()
		end
	end
	return sched
end

-- Fake enemy model with the few Instance members the watch uses.
local function fakeGuard(options: any): any
	local guard: any = { Parent = {}, health = 100, attributes = {}, destroyed = false, root = options.root }
	function guard:FindFirstChild(name: string): any
		if name == "HumanoidRootPart" and self.root then
			return {}
		end
		return nil
	end
	function guard:FindFirstChildOfClass(_class: string): any
		return { Health = self.health }
	end
	function guard:GetAttribute(name: string): any
		return self.attributes[name]
	end
	function guard:Destroy()
		self.destroyed = true
		self.Parent = nil
	end
	return guard
end

-- The same test as EldoriaServer.isAliveEnemy.
local function aliveCheck(model: any): boolean
	if not model or not model.Parent or model:GetAttribute("Dead") then
		return false
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return model:FindFirstChild("HumanoidRootPart") ~= nil and humanoid ~= nil and humanoid.Health > 0
end

local cases: { Case } = {
	{
		name = "first success rules: guard, chest, loot in order with the seconds of each step",
		run = function(s)
			local t = s.rules.new()
			local p = {}
			check(t.state(p) == "idle", "idle")
			local ok, code, id = t.start(p, 10)
			check(ok and code == "ok" and id == 1 and t.state(p) == "guard", "started")
			local locked, lockedCode = t.looted(p, id, 12)
			check(not locked and lockedCode == "locked", "no loot before the guard is gone")
			check(t.guardGone(p, id, 18.5) == true and t.state(p) == "chest", "guard gone")
			check(t.looted(p, id, 40) == true and t.state(p) == "done", "looted")
			local snap = t.snapshot(p)
			check(snap.startedAt == 10 and snap.killedAt == 18.5 and snap.lootedAt == 40, "times")
			local again, againCode = t.start(p, 50)
			check(not again and againCode == "done", "once per session")
		end,
	},
	{
		name = "first success rules: duplicate, stale and bad events are rejected without changing the state",
		run = function(s)
			local t = s.rules.new()
			local p = {}
			local _, _, id = t.start(p, 1)
			local dup, dupCode = t.start(p, 2)
			check(not dup and dupCode == "active", "second start while active")
			check(select(2, t.guardGone(p, id + 1, 3)) == "stale", "wrong id")
			check(select(2, t.guardGone(p, nil, 3)) == "stale", "no id")
			check(select(2, t.guardGone(p, id, 0 / 0)) == "bad_time", "NaN time")
			check(t.guardGone(p, id, 3) == true, "first death counts")
			check(select(2, t.guardGone(p, id, 4)) == "duplicate", "second death event")
			check(t.snapshot(p).killedAt == 3, "kept the first time")
			check(t.looted(p, id, 5) == true, "looted")
			check(select(2, t.looted(p, id, 6)) == "duplicate", "second loot")
			check(t.snapshot(p).lootedAt == 5, "kept the first time")
			check(select(2, t.abandon(p)) == "nothing" and t.state(p) == "done", "done is final")
		end,
	},
	{
		name = "first success rules: death or run end before the loot re-arms and old events go stale",
		run = function(s)
			local t = s.rules.new()
			local p = {}
			local _, _, first = t.start(p, 1)
			check(t.abandon(p, first) == true and t.state(p) == "idle", "re-armed in guard state")
			check(select(2, t.guardGone(p, first, 2)) == "stale", "late guard death of the old encounter")
			local _, _, second = t.start(p, 10)
			check(second ~= first, "new encounter id")
			t.guardGone(p, second, 11)
			check(t.abandon(p, second) == true and t.state(p) == "idle", "re-armed in chest state")
			check(select(2, t.looted(p, second, 12)) == "stale", "no loot from a removed chest")
			local _, _, third = t.start(p, 20)
			check(
				select(2, t.abandon(p, first)) == "stale" and t.state(p) == "guard",
				"stale abandon ignored"
			)
			check(t.guardGone(p, third, 21) and t.looted(p, third, 22) and t.state(p) == "done", "finished")
		end,
	},
	{
		name = "first success rules: players are independent and forget removes the session",
		run = function(s)
			local t = s.rules.new()
			local a, b = {}, {}
			local _, _, ida = t.start(a, 1)
			local _, _, idb = t.start(b, 1)
			check(ida ~= idb, "own ids")
			t.guardGone(a, ida, 2)
			t.looted(a, ida, 3)
			check(t.state(a) == "done" and t.state(b) == "guard", "independent")
			check(select(2, t.looted(b, ida, 4)) == "stale", "an id of another player does not match")
			t.forget(a)
			check(t.state(a) == "idle" and t.start(a, 5) == true, "no UserId: tolerated, a new session")
			check(s.rules.objectiveKey("guard") == "mission.first.guard", "objective key")
			check(s.rules.objectiveKey("chest") == "mission.first.chest", "objective key")
			check(s.rules.objectiveKey("done") == nil and s.rules.objectiveKey(nil) == nil, "no line")
		end,
	},
	{
		name = "first success rules: a finished mission is remembered by UserId across player objects",
		run = function(s)
			local t = s.rules.new()
			local old = { UserId = 7 }
			local _, _, id = t.start(old, 1)
			t.guardGone(old, id, 2)
			t.looted(old, id, 3)
			t.forget(old)
			local rejoined = { UserId = 7 }
			local again, code = t.start(rejoined, 10)
			check(not again and code == "done", "a rejoin stays done")
			check(t.start({ UserId = 8 }, 10) == true, "another user is not affected")
		end,
	},
	{
		name = "first success rules: a grant finishes the UserId whatever the encounter; a refused grant stays repeatable",
		run = function(s)
			local t = s.rules.new()
			local a = { UserId = 3 }
			local _, _, id = t.start(a, 1)
			check(t.abandon(a, id) == true, "abandoned")
			check(t.finishUser(a) == true and t.isFinished(a), "finished after the grant")
			local again, code = t.start(a, 5)
			check(not again and code == "done", "abandon -> finish -> start is done")
			-- Abandon A, start B (a rejoined object), finish A: B is no longer allowed.
			local u = s.rules.new()
			local oldObj, newObj = { UserId = 4 }, { UserId = 4 }
			local _, _, idA = u.start(oldObj, 1)
			u.abandon(oldObj, idA)
			check(u.start(newObj, 2) == true and u.state(newObj) == "guard", "B started")
			check(u.isFinished(newObj) == false, "B allowed before")
			u.finishUser(oldObj)
			check(u.isFinished(newObj) == true, "B refused after A's grant")
			-- A refused grant never calls finishUser: still repeatable.
			local r = s.rules.new()
			local p = { UserId = 5 }
			local _, _, idR = r.start(p, 1)
			r.abandon(p, idR)
			check(r.isFinished(p) == false and r.start(p, 2) == true, "repeatable")
			-- No UserId: nothing written; a live player is not touched.
			check(r.finishUser({}) == false and r.isFinished({}) == false, "no UserId, no entry")
			check(r.state(p) == "guard", "other state untouched")
			check(r.finishUser(p) == true and r.state(p) == "guard", "the set only")
		end,
	},
	{
		name = "mission layout: inside the run panel band, wrapped to the width, clear of the run chip on touch",
		run = function(s)
			local L = s.layout
			local wide = L.missionLayout(1280, false, 0)
			check(wide.banner.y == L.RUN_PANEL_TOP and wide.banner.h == L.RUN_PANEL_HEIGHT, "the free band")
			check(wide.objective.y >= L.RUN_PANEL_TOP, "objective in the band")
			check(
				wide.objective.y + wide.objective.h <= L.RUN_PANEL_TOP + L.RUN_PANEL_HEIGHT,
				"objective not cut off"
			)
			check(wide.objective.w == L.MISSION_MAX_WIDTH, "full width")
			check(math.abs(wide.objective.x - (1280 - wide.objective.w) / 2) < 1e-9, "centred")
			check(wide.banner.y + wide.banner.h <= L.notificationTop(true, false), "toasts start below")
			local phone = L.missionLayout(800, true, 0)
			check(
				phone.banner.x + phone.banner.w <= 800 - L.RUN_CHIP_RESERVE - L.RUN_CHIP_GAP,
				"clear of the chip"
			)
			local narrow = L.missionLayout(360, true, 0)
			check(
				narrow.objective.x + narrow.objective.w <= 360 - L.RUN_CHIP_RESERVE - L.RUN_CHIP_GAP + 1e-9
					or narrow.objective.w == L.MISSION_MIN_WIDTH,
				"narrow: shrinks, never below the minimum"
			)
			check(narrow.objective.x >= 0 and narrow.objective.w > 0, "inside the view")
			local converted = L.missionLayout(360, true, 100)
			check(converted.objective.w > narrow.objective.w - 1e-9, "a known device offset frees room")
			check(L.missionLayout(1280, false, 0).objective.w == wide.objective.w, "mouse ignores the chip")
			local bad = L.missionLayout(0 / 0, true, 0 / 0)
			check(bad.objective.w >= 0 and bad.objective.x == bad.objective.x, "bad input stays finite")
			check(wide.titleHeight < L.RUN_PANEL_HEIGHT, "banner has room for a detail line")
		end,
	},
	{
		name = "first success rules: a late forget of the old object does not wipe a rejoined encounter",
		run = function(s)
			local t = s.rules.new()
			local old, new = { UserId = 9 }, { UserId = 9 }
			local _, _, idOld = t.start(old, 1)
			local ok, _, idNew = t.start(new, 2)
			check(ok and idNew ~= idOld, "the rejoined object has its own encounter")
			t.forget(old)
			check(t.state(new) == "guard" and t.snapshot(new).id == idNew, "encounter kept")
			check(t.guardGone(new, idNew, 3) == true, "still usable")
			check(t.state(old) == "idle", "the unfinished old one is forgotten")
		end,
	},
	{
		name = "first success guard watch: a parented husk without HumanoidRootPart unlocks once and is destroyed",
		run = function(s)
			local sched = scheduler()
			local rules = s.rules.new()
			local player = { UserId = 1 }
			local _, _, id = rules.start(player, 0)
			local guard = fakeGuard({ root = false })
			local gone = 0
			s.watch.start({
				guard = guard,
				isAlive = aliveCheck,
				schedule = sched.schedule,
				onGone = function()
					gone += 1
					rules.guardGone(player, id, 5)
				end,
			})
			check(sched.pending() == 1 and sched.lastDelay == 1, "one check every second")
			sched.fire()
			check(gone == 1 and rules.state(player) == "chest", "chest unlocked")
			check(guard.destroyed and guard.Parent == nil, "the husk is destroyed")
			check(sched.pending() == 0, "no check after that")
			sched.fire()
			check(gone == 1, "exactly once")
		end,
	},
	{
		name = "first success guard watch: a healthy guard is watched, a dying one is not destroyed, a Dead one unlocks",
		run = function(s)
			local sched = scheduler()
			local guard = fakeGuard({ root = true })
			local gone = 0
			s.watch.start({
				guard = guard,
				isAlive = aliveCheck,
				schedule = sched.schedule,
				onGone = function()
					gone += 1
				end,
			})
			sched.fire()
			sched.fire()
			check(gone == 0 and sched.pending() == 1, "alive: keeps watching")
			guard.health = 0 -- Died handler still granting the loot; Dead not set
			sched.fire()
			check(gone == 0 and not guard.destroyed and guard.Parent ~= nil, "dying: not destroyed, not gone")
			check(sched.pending() == 1, "still watching")
			guard.attributes.Dead = true
			sched.fire()
			check(gone == 1 and not guard.destroyed, "Dead: gone, model left to its own handler")
		end,
	},
	{
		name = "first success guard watch: an unparented guard unlocks; cleanup stops the check",
		run = function(s)
			local sched = scheduler()
			local gone = 0
			local unparented = fakeGuard({ root = true })
			s.watch.start({
				guard = unparented,
				isAlive = aliveCheck,
				schedule = sched.schedule,
				onGone = function()
					gone += 1
				end,
			})
			unparented.Parent = nil
			sched.fire()
			check(gone == 1 and sched.pending() == 0, "gone")

			local sched2 = scheduler()
			local husk = fakeGuard({ root = false })
			local stop = s.watch.start({
				guard = husk,
				isAlive = aliveCheck,
				schedule = sched2.schedule,
				onGone = function()
					gone += 1
				end,
			})
			stop()
			check(sched2.pending() == 0 and sched2.cancelled == 1, "the pending check is cancelled")
			sched2.fireCancelled()
			check(gone == 1 and not husk.destroyed, "a check that was already due does nothing after stop")
		end,
	},
	{
		name = "first success config: on in Studio, off live by default, never outside a realm",
		run = function(s)
			local c = s.config
			check(c.STUDIO_ENABLED == true and c.LIVE_ENABLED == false, "shipped flags")
			check(c.enabled("realm", true) == true, "realm in Studio")
			check(c.enabled("realm", false) == false, "published realm: off")
			check(c.enabled("hub", true) == false and c.enabled("sandbox", true) == false, "only a realm")
			check(c.MIN_DISTANCE == 30 and c.MAX_DISTANCE == 36, "distance")
			check(c.REWARD_ITEM == "LeatherCap" and c.REWARD_COUNT == 1, "fixed reward")
			check(
				s.items.Items[c.REWARD_ITEM] ~= nil or s.items.Get(c.REWARD_ITEM) ~= nil,
				"the reward exists"
			)
		end,
	},
	{
		name = "first success placement: open ground gives chest, guard and cart 30 to 36 studs away and level",
		run = function(s)
			local placement = s.loadPlacement()
			local plan = placement.plan(ORIGIN, 0.3, probesOf({}), {})
			check(plan ~= nil, "a plan")
			local function away(v: any): number
				return math.sqrt((v.x - ORIGIN.x) ^ 2 + (v.z - ORIGIN.z) ^ 2)
			end
			check(
				away(plan.chest) >= 30 - 1e-6 and away(plan.chest) <= 36 + 1e-6,
				"chest distance " .. away(plan.chest)
			)
			check(plan.chest.y == 5 and plan.guard.y == 5 and plan.cart.y == 5, "on the ground")
			local function gap(a: any, b: any): number
				return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
			end
			check(
				gap(plan.guard, plan.chest) >= 4 and gap(plan.cart, plan.chest) >= 5,
				"nothing on the chest"
			)
			check(gap(plan.guard, plan.cart) <= 8, "the guard stands beside the cart")
			check(
				math.abs(plan.chestFacing.x ^ 2 + plan.chestFacing.z ^ 2 - 1) < 1e-9
					and plan.chestFacing.x * (ORIGIN.x - plan.chest.x)
							+ plan.chestFacing.z * (ORIGIN.z - plan.chest.z)
						> 0,
				"the chest faces the start"
			)
			-- The way from the start to the chest does not meet the cart.
			check(
				not placement.segmentHitsRect(
					ORIGIN.x,
					ORIGIN.z,
					plan.chest.x,
					plan.chest.z,
					plan.cart.x,
					plan.cart.z,
					plan.chestFacing.x,
					plan.chestFacing.z,
					3,
					1.8,
					1.5
				),
				"cart off the line of sight"
			)
		end,
	},
	{
		name = "first success placement: a cart on the way is detected, one beside it is not",
		run = function(s)
			local placement = s.loadPlacement()
			check(placement.segmentHitsRect(0, 0, 30, 0, 15, 0, 1, 0, 3, 1.8, 0) == true, "on the line")
			check(placement.segmentHitsRect(0, 0, 30, 0, 15, 4, 1, 0, 3, 1.8, 0) == false, "beside the line")
			check(
				placement.segmentHitsRect(0, 0, 30, 0, 15, 3.0, 1, 0, 3, 1.8, 1.5) == true,
				"a head's width counts"
			)
			check(
				placement.segmentHitsRect(0, 0, 10, 0, 15, 0, 1, 0, 3, 1.8, 0) == false,
				"ends before the cart"
			)
			check(
				placement.segmentHitsRect(0, 0, 30, 0, 15, 0, 0, 1, 3, 1.8, 0) == true,
				"turned cart on the line"
			)
		end,
	},
	{
		name = "first success placement: blocked, covered, sloped or marked spots move on; nothing free gives nil",
		run = function(s)
			local placement = s.loadPlacement()
			-- Everything within 8 studs of the first angle's chest spot is blocked: another angle is used.
			local first = placement.plan(ORIGIN, 1, probesOf({}), {})
			assert(first, "plan")
			local blocked = placement.plan(
				ORIGIN,
				1,
				probesOf({
					blocked = function(centre: any): boolean
						return math.abs(centre.x - first.chest.x) < 12
							and math.abs(centre.z - first.chest.z) < 12
					end,
				}),
				{}
			)
			check(
				blocked ~= nil and (blocked.chest.x ~= first.chest.x or blocked.chest.z ~= first.chest.z),
				"moved"
			)
			-- A marker on the first spot is avoided with its margin.
			local marked = placement.plan(ORIGIN, 1, probesOf({}), {
				{ x = first.chest.x, z = first.chest.z, radius = 10 },
			})
			assert(marked, "plan")
			local dx, dz = marked.chest.x - first.chest.x, marked.chest.z - first.chest.z
			check(math.sqrt(dx * dx + dz * dz) >= 10 + placement.AVOID_MARGIN, "clear of the marker")
			for _, spot in { marked.chest, marked.guard, marked.cart } do
				local ex, ez = spot.x - first.chest.x, spot.z - first.chest.z
				check(
					math.sqrt(ex * ex + ez * ez) >= 10 + placement.AVOID_MARGIN,
					"every part clear of the marker"
				)
			end
			-- Nothing free: every box blocked, canopy everywhere, water everywhere, a steep hill everywhere.
			check(placement.plan(
				ORIGIN,
				0,
				probesOf({
					blocked = function()
						return true
					end,
				}),
				{}
			) == nil, "blocked")
			check(placement.plan(
				ORIGIN,
				0,
				probesOf({
					covered = function()
						return true
					end,
				}),
				{}
			) == nil, "canopy")
			check(placement.plan(
				ORIGIN,
				0,
				probesOf({
					terrain = function()
						return nil
					end,
				}),
				{}
			) == nil, "water")
			check(placement.plan(
				ORIGIN,
				0,
				probesOf({
					terrain = function(x: number): number
						return x * 3
					end,
				}),
				{}
			) == nil, "slope")
			check(placement.plan({ x = 0 / 0, y = 0, z = 0 }, 0, probesOf({}), {}) == nil, "bad origin")
			-- The work is bounded.
			local world: any = {
				blocked = function()
					return true
				end,
			}
			placement.plan(ORIGIN, 0, probesOf(world), {})
			check(world.boxes <= placement.ANGLE_STEPS * #placement.DISTANCES, "bounded probes")
		end,
	},
	{
		name = "first success wiring: hooks are pcall wrapped, no new top-level local, the lock and the reward are fixed",
		run = function(s)
			local expedition = s.read("src/server/ExpeditionWorld.luau")
			check(has(expedition, "pcall(target[hook], player, ...)"), "pcall wrapper")
			for _, hook in { "onRunStarted", "onLeave" } do
				check(has(expedition, `mission(deps, "{hook}", player)`), hook)
			end
			check(has(expedition, 'mission(deps, "onRunEnded", player, kind, lots)'), "outcome and lots")
			check(
				has(expedition, 'if result.ok then\n\t\t\t\t\tmission(deps, "onRunStarted", player)'),
				"only an accepted start"
			)
			local server = s.read("src/server/EldoriaServer.server.luau")
			check(
				has(server, "firstSuccess = require(script.Parent.FirstSuccessWorld).start({"),
				"inline composition"
			)
			check(not has(server, "\nlocal FirstSuccess"), "no column-0 local for the mission")
			local world = s.read("src/server/FirstSuccessWorld.luau")
			check(has(world, "CampGuards.hold(encounter.guardId"), "lock through CampGuards")
			check(
				has(world, "ChestPlacement") == false and has(world, "ChestPlacement.select") == false,
				"no select"
			)
			check(
				has(world, "allowed = function(who: any)") and has(world, "noRefill = true"),
				"owner bound, no refill"
			)
			check(has(world, 'config.Rank = "Normal"') and has(world, "index = 1"), "normal sentry guard")
			check(has(world, "deps.isStudio ~= true"), "the race fallback is Studio only")
			check(
				has(world, "LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE") and has(world, "LoadReadiness.READY"),
				"fallback conditions"
			)
			local placement = s.read("src/server/FirstSuccessPlacement.luau")
			check(
				has(placement, "ChestPlacement.evaluate(") and not has(placement, "ChestPlacement.select("),
				"evaluate"
			)
			check(
				has(world, "buildChest(")
					and has(world, 'Loc.format("mission.first.chest_action", nil, localeId)'),
				"chest prompt texts from Loc"
			)
			check(
				has(world, "rules.finishUser(player)") and has(world, "not rules.isFinished(player)"),
				"finish rule"
			)
			-- Order: cart, chest and its lock before the figure wait, the guard after it, the wearing last, in a pcall.
			local function at(needle: string): number
				return (string.find(world, needle, 1, true) or 0)
			end
			check(
				at("buildCart(cartFrame)") > 0
					and at("buildCart(cartFrame)") < at("deps.figuresSettled")
					and at("LootContainerService.attach(") < at("deps.figuresSettled")
					and at("deps.figuresSettled") < at("deps.makeEnemy("),
				"cart and chest before the wait, guard after"
			)
			check(
				at("rules.finishUser(player)") < at("rules.looted(encounter")
					or at("rules.finishUser(player)") < at("local ok = rules.looted(player"),
				"finished first"
			)
			check(
				at("pcall(\n\t\t\t\tdeps.equipArrived,") > at("prompt.Enabled = false")
					and has(world, "FirstSuccessConfig.REWARD_SLOT")
					and not has(world, "Port.equip(")
					and not has(world, "SurvivorCorePort.equip("),
				"wearing last, in a pcall, never equip"
			)
			check(s.config.REWARD_SLOT == "head", "the cap goes on the head")
			local server2 = s.read("src/server/EldoriaServer.server.luau")
			check(
				has(server2, "equipArrived = SurvivorCorePort.equipArrived,\n\t\tnow = os.clock"),
				"injected"
			)
			for _, key in
				{
					"mission.first.guard",
					"mission.first.chest",
					"mission.first.success",
					"mission.first.chest_action",
					"mission.first.chest_object",
				}
			do
				local entry = s.loc.CATALOG[key]
				check(entry and entry.en and entry.de, "German and English: " .. key)
			end
		end,
	},
	{
		name = "first success sample: usable only with terrain under all three markers",
		run = function(s)
			local c = s.config
			check(c.sampleUsable(5, 6, 7), "all heights")
			check(c.sampleUsable(0, -3, 2.5), "zero and negative are heights")
			check(not c.sampleUsable(nil, 6, 7), "no start terrain")
			check(not c.sampleUsable(5, nil, 7), "no chest terrain")
			check(not c.sampleUsable(5, 6, nil), "no bandit terrain")
			check(not c.sampleUsable(5, 0 / 0, 7), "nan")
			check(not c.sampleUsable(5, math.huge, 7), "inf")
			check(c.SAMPLE_MODEL == "StartSample" and c.SAMPLE_CHEST_MODEL == "SampleChest", "names")
		end,
	},
	{
		name = "first success sample wiring: server-side move, static key, invisible chest, no cart, one claimant",
		run = function(s)
			local world = s.read("src/server/FirstSuccessWorld.luau")
			for _, needle in
				{
					"RealmWorld.hold(character)",
					"pcall(RealmWorld.stream, player, startPoint)",
					"RealmWorld.place(character, startPoint)",
					"encounter.accessKey = sample.chest",
					"ContainerAccess.unregister(accessKey)",
					"container = accessKey",
					"descendant.Transparency = 1",
					"descendant.CanCollide = false",
					"descendant.CanQuery = false",
					"if sampleClaim == encounter then",
					"if encounter.holding then",
					"FirstSuccessConfig.sampleUsable(",
				}
			do
				check(has(world, needle), needle)
			end
			check(
				not has(world, "sample.chest:Destroy") and not has(world, "sample.model:Destroy"),
				"static parts stay"
			)
			local function at(needle: string): number
				return (string.find(world, needle, 1, true) or 0)
			end
			check(
				at("ContainerAccess.unregister(accessKey)") < at("sampleClaim = nil"),
				"claim freed after unregister"
			)
			check(not has(world, "RealmEntry") and not has(world, "RealmPlan"), "no realm entry or plan")
			local client = s.read("src/client/EldoriaFirstSuccess.client.luau")
			check(has(client, "Enum.RenderPriority.Last.Value"), "last render priority")
			check(not has(client, "area:GetPivot()"), "mood centre is the start part, not the model pivot")
			check(
				has(client, "FirstSuccessConfig.SAMPLE_START") and has(client, 'start:IsA("BasePart")'),
				"mood centre from the SAMPLE_START part"
			)
			check(
				has(client, 'player:GetAttribute("ExpeditionState")')
					and has(client, 'player:GetAttribute("EldoriaAtmosphereReady") == true'),
				"mood run gate needs the expedition state and the atmosphere ready attribute"
			)
			local atmosphere = s.read("src/client/EldoriaAtmosphere.client.luau")
			local startAt = string.find(atmosphere, "RegionAtmosphere.start", 1, true)
			local failureAt =
				string.find(atmosphere, 'warn("[Eldoria] Region atmosphere not started"', 1, true)
			local readyAt =
				string.find(atmosphere, 'player:SetAttribute("EldoriaAtmosphereReady", true)', 1, true)
			check(
				startAt ~= nil
					and failureAt ~= nil
					and readyAt ~= nil
					and startAt < failureAt
					and failureAt < readyAt,
				"ready attribute set after RegionAtmosphere.start and after the failure return"
			)
			check(
				has(atmosphere, 'player:SetAttribute("EldoriaAtmosphereReady", nil)'),
				"ready attribute cleared on destroy"
			)
			local applier = s.read("src/client/EldoriaWeatherApplier.client.luau")
			check(has(applier, 'return "Morning"'), "sky while active")
		end,
	},
	{
		name = "sample mood: float32 read-back tracking, hysteresis, run gate, restore of the external value",
		run = function(s)
			local mood = s.mood
			local function f32(x: number): number
				return (string.unpack("f", string.pack("f", x)))
			end
			-- A property bag that rounds numbers and colour channels to float32 on write.
			local function bag(initial: any): any
				local data: any = table.clone(initial)
				return setmetatable({}, {
					__index = function(_t, k)
						return data[k]
					end,
					__newindex = function(_t: any, k: any, v: any)
						if type(v) == "number" then
							data[k] = f32(v)
						else
							data[k] = { R = f32(v.R), G = f32(v.G), B = f32(v.B) }
						end
					end,
				})
			end
			local lighting = bag({
				ClockTime = 3.3,
				GeographicLatitude = 41.7,
				Brightness = 1.1,
				ExposureCompensation = 0.2,
				Ambient = { R = 0.1, G = 0.2, B = 0.3 },
				OutdoorAmbient = { R = 0.1, G = 0.2, B = 0.3 },
				ColorShift_Top = { R = 0, G = 0, B = 0 },
			})
			local atmosphere = bag({
				Density = 0.3,
				Haze = 0.1,
				Color = { R = 1, G = 1, B = 1 },
				Decay = { R = 1, G = 1, B = 1 },
			})
			local before =
				{ clock = lighting.ClockTime, density = atmosphere.Density, ambient = lighting.Ambient }
			local position: any = { X = 1000, Z = 0 }
			local begun = false
			local step: (() -> ())? = nil
			local binds, unbinds, grades, destroyed = 0, 0, 0, 0
			local published = {}
			local clock = 0
			local m = mood.new({
				runBegun = function()
					return begun
				end,
				position = function()
					return position
				end,
				lookup = function()
					return { X = 0, Z = 0 }
				end,
				now = function()
					return clock
				end,
				find = function(class: string)
					if class == "Lighting" then
						return lighting
					elseif class == "Atmosphere" then
						return atmosphere
					end
					return nil -- no clouds in this place
				end,
				color = function(r: number, g: number, b: number)
					return { R = r / 255, G = g / 255, B = b / 255 }
				end,
				createGrade = function()
					grades += 1
					return {
						destroy = function()
							destroyed += 1
						end,
					}
				end,
				bind = function(fn: () -> ())
					binds += 1
					step = fn
					return function()
						unbinds += 1
						step = nil
					end
				end,
				onActive = function(active: boolean)
					table.insert(published, active)
				end,
			})
			local function tick(dt: number?)
				clock += dt or 2
				m.poll()
			end
			-- Far away: nothing.
			tick()
			check(not m.isActive() and binds == 0, "far away")
			-- Close, but the run has not begun: nothing, and nothing is captured.
			position = { X = 10, Z = 0 }
			tick()
			check(not m.isActive() and lighting.ClockTime == before.clock, "no activation before the run")
			begun = true
			tick()
			check(m.isActive() and binds == 1 and grades == 1 and published[1] == true, "active")
			check(
				math.abs(lighting.ClockTime - 11) < 1e-4 and math.abs(atmosphere.Density - 0.27) < 1e-4,
				"written"
			)
			check(math.abs(lighting.Ambient.R - 135 / 255) < 1e-4, "colour written")
			-- The float32 write never compares equal to the literal, yet nothing is written twice or flagged external.
			local step1: any = step
			step1()
			step1()
			-- Another owner moves the clock and the density while active: tracked as external.
			lighting.ClockTime = 5.5
			atmosphere.Density = 0.6
			step1()
			check(math.abs(lighting.ClockTime - 11) < 1e-4, "ours again")
			-- Hysteresis: between the two radii it stays active.
			position = { X = 140, Z = 0 }
			tick()
			check(m.isActive(), "inside the leave radius")
			position = { X = 160, Z = 0 }
			tick()
			check(not m.isActive() and unbinds == 1 and destroyed == 1 and published[2] == false, "left")
			check(math.abs(lighting.ClockTime - f32(5.5)) < 1e-6, "latest external clock restored")
			check(math.abs(atmosphere.Density - f32(0.6)) < 1e-6, "latest external density restored")
			check(math.abs(lighting.Ambient.R - before.ambient.R) < 1e-6, "untouched external value restored")
			check(math.abs(lighting.Brightness - f32(1.1)) < 1e-6, "brightness restored")
			-- Entering again after leaving works (and the run ending deactivates).
			position = { X = 0, Z = 0 }
			tick()
			check(m.isActive(), "active again")
			begun = false
			m.poll()
			check(not m.isActive() and unbinds == 2, "the run ended")
		end,
	},
	{
		name = "first success steps: objective, sub-line and device hint per step, all in German and English",
		run = function(s)
			local r = s.rules
			check(
				r.stepAfterLoot(true) == "exit" and r.stepAfterLoot(false) == "exit_far",
				"step after the loot"
			)
			for _, step in { "guard", "chest", "exit", "exit_far" } do
				local keys = { r.objectiveKey(step), r.subKey(step) }
				for _, device in { "mouse", "touch", "gamepad" } do
					table.insert(keys, r.hintKey(step, device))
				end
				check(#keys == 5, step .. " has every key")
				for _, key in keys do
					local entry = s.loc.CATALOG[key]
					check(entry and entry.en and entry.de, "German and English: " .. key)
				end
			end
			check(r.subKey("guard") == "mission.first.guard_sub", "he guards the chest")
			check(r.hintKey("guard", nil) == r.hintKey("guard", "mouse"), "unknown device counts as mouse")
			check(r.hintKey("done", "mouse") == nil and r.subKey(nil) == nil, "no step, no line")
			for _, name in { "exit_name", "exit_action", "sign", "result", "result_pending", "result_next" } do
				local entry = s.loc.CATALOG["mission.first." .. name]
				check(entry and entry.en and entry.de, "German and English: " .. name)
			end
			check(
				s.loc.format("mission.first.result", { item = "Leather Cap" }, "en-us")
					== "Extracted: Leather Cap",
				"result title"
			)
			check(
				not has(string.lower(s.loc.CATALOG["mission.first.result_pending"].en), "secured"),
				"nothing is called secured"
			)
		end,
	},
	{
		name = "first success result: only an extraction after the loot whose lots contain the cap",
		run = function(s)
			local item = s.rules.extractedItem
			local lots = { { lotId = "WolfPelt", qty = 2 }, { lotId = "LeatherCap", qty = 1 } }
			check(item(true, "extracted", lots, "LeatherCap") == "LeatherCap", "extracted with the cap")
			check(item(true, "dead", lots, "LeatherCap") == nil, "death claims nothing")
			check(item(true, "aborted", lots, "LeatherCap") == nil, "abort claims nothing")
			check(item(true, nil, nil, "LeatherCap") == nil, "leaving claims nothing")
			check(item(false, "extracted", lots, "LeatherCap") == nil, "not looted in this run")
			check(item(true, "extracted", { lots[1] }, "LeatherCap") == nil, "the cap was left behind")
			check(item(true, "extracted", {}, "LeatherCap") == nil, "empty lots")
			check(
				item(true, "extracted", { 5, { lotId = "LeatherCap", qty = 0 } } :: { any }, "LeatherCap")
					== nil,
				"bad"
			)
			-- The worn cap is part of the lots: RunController adds every worn piece to the granted loot.
			local controller = s.read("src/server/RunController.luau")
			check(
				has(
					controller,
					"for _, itemId in pairs(worn) do\n\t\t\tdrop[itemId] = (drop[itemId] or 0) + 1"
				),
				"worn gear is granted"
			)
		end,
	},
	{
		name = "mission point: only for its player, horizontal range, a throwing or bad hook gives no point",
		run = function(s)
			local M = s.point
			local owner, other = {}, {}
			local target = {
				extractPoint = function(player: any): any
					return if player == owner then { x = 10, y = 50, z = -20 } else nil
				end,
			}
			local function near(player: any, x: number, z: number): boolean
				return M.inRange((M.read(target, player)), x, z, 12)
			end
			check(near(owner, 10, -8), "the owner on the edge")
			check(not near(owner, 10, -7.9), "the owner beyond the edge")
			check(not near(other, 10, -20), "another player on the same spot")
			local point, err = M.read({
				extractPoint = function(): any
					error("boom")
				end,
			}, owner)
			check(point == nil and has(err, "boom"), "a throw means no point")
			check(M.read(nil, owner) == nil and M.read({}, owner) == nil, "no mission, no hook")
			for _, bad in
				{ 5, "x", {}, { x = 1, y = 2 }, { x = 0 / 0, y = 0, z = 0 }, { x = 0, y = 0, z = math.huge } } :: { any }
			do
				check(M.read({
					extractPoint = function(): any
						return bad
					end,
				}, owner) == nil, "bad position")
			end
			local base = { { 1, 2, 3 } }
			local list = M.with(base, (M.read(target, owner)))
			check(#base == 1 and #list == 2 and list[2][1] == 10 and list[2][3] == -20, "added to a copy")
			check(#M.with(base, nil) == 1, "without a point only the global ones")
		end,
	},
	{
		name = "first success exit: 80 to 120 studs ahead, turns away from water, markers and boxes, else nil",
		run = function(s)
			local P = s.loadPlacement()
			local ahead = { x = 0, z = -1 }
			local found = P.exit(ORIGIN, ahead, probesOf({}), {})
			check(found and found.distance == 100 and found.position.y == 5, "first choice")
			check(
				math.abs(found.position.x - ORIGIN.x) < 1e-6
					and math.abs(found.position.z - (ORIGIN.z - 100)) < 1e-6,
				"straight ahead"
			)
			local function check80(exit: any, label: string)
				check(exit ~= nil, label)
				local dx, dz = exit.position.x - ORIGIN.x, exit.position.z - ORIGIN.z
				local length = math.sqrt(dx * dx + dz * dz)
				check(length >= 80 - 1e-6 and length <= 120 + 1e-6, label .. ": distance")
				check(-dz > 0, label .. ": never behind the start")
			end
			-- A pond right ahead: the bridge stands beside it with a dry way.
			local function pond(x: number, z: number): number?
				return if math.abs(x - ORIGIN.x) < 25 and z < ORIGIN.z - 60 then nil else 5
			end
			local beside = P.exit(ORIGIN, ahead, probesOf({ terrain = pond }), {})
			check80(beside, "beside the pond")
			for step = 0, 20 do
				local t = step / 20
				check(
					pond(
						ORIGIN.x + (beside.position.x - ORIGIN.x) * t,
						ORIGIN.z + (beside.position.z - ORIGIN.z) * t
					) ~= nil,
					"dry way"
				)
			end
			-- A stream across the whole valley: only a way through water is left, the bridge itself stands dry.
			local stream = P.exit(
				ORIGIN,
				ahead,
				probesOf({
					terrain = function(_x: number, z: number): number?
						return if z < ORIGIN.z - 20 and z > ORIGIN.z - 32 then nil else 5
					end,
				}),
				{}
			)
			check80(stream, "behind the stream")
			-- A cliff across the way.
			check(P.exit(
				ORIGIN,
				ahead,
				probesOf({
					terrain = function(_x: number, z: number): number
						return if z < ORIGIN.z - 36 then 40 else 5
					end,
				}),
				{}
			) == nil, "no bridge on top of a cliff")
			-- Reserved circles and solid boxes move it.
			local moved =
				P.exit(ORIGIN, ahead, probesOf({}), { { x = ORIGIN.x, z = ORIGIN.z - 100, radius = 8 } })
			check80(moved, "beside the reserved circle")
			local mx, mz = moved.position.x - ORIGIN.x, moved.position.z - (ORIGIN.z - 100)
			check(math.sqrt(mx * mx + mz * mz) >= 8 + P.AVOID_MARGIN, "clear of the circle")
			local world: any = {
				blocked = function()
					return true
				end,
			}
			check(P.exit(ORIGIN, ahead, probesOf(world), {}) == nil, "everything blocked")
			check(world.boxes <= #P.EXIT_ANGLES * #P.EXIT_DISTANCES, "bounded")
			check(P.exit(ORIGIN, { x = 0, z = 0 }, probesOf({}), {}) == nil, "no heading")
			check(P.exit(ORIGIN, { x = 0 / 0, z = 1 }, probesOf({}), {}) == nil, "bad heading")
		end,
	},
	{
		name = "first success exit: lanterns lead from behind the chest to the bridge, the sign stands beside the start",
		run = function(s)
			local P = s.loadPlacement()
			local ahead = { x = 0, z = -1 }
			local exit = P.exit(ORIGIN, ahead, probesOf({}), {})
			local spots = P.lanterns(ORIGIN, exit, probesOf({}))
			check(#spots >= 3 and #spots <= 6, "a few lanterns, got " .. #spots)
			local last = 36
			for _, spot in spots do
				local along = ORIGIN.z - spot.z
				check(along > last and along < exit.distance - 5, "in order between chest and bridge")
				check(math.abs(math.abs(spot.x - ORIGIN.x) - P.LANTERN_SIDE) < 1e-6, "beside the way")
				last = along
			end
			check(#P.lanterns(
				ORIGIN,
				exit,
				probesOf({
					terrain = function()
						return nil
					end,
				})
			) == 0, "none in water")
			local sign = P.sign(ORIGIN, ahead, probesOf({}))
			check(sign and ORIGIN.z - sign.z > 0 and math.abs(sign.x - ORIGIN.x) >= 5, "ahead, off the way")
			check(P.sign(
				ORIGIN,
				ahead,
				probesOf({
					blocked = function()
						return true
					end,
				})
			) == nil, "no room, no sign")
		end,
	},
	{
		name = "first success exit wiring: one extraction path, the owner's point only, removed with the encounter",
		run = function(s)
			local expedition = s.read("src/server/ExpeditionWorld.luau")
			for _, needle in
				{
					"MissionPoint.read(deps.firstSuccess, player)",
					"local extractPoints = publishedPoints(player)",
					'mission(deps, "bind", { requestExtract = requestExtract, pointChanged = publish })',
					'makePrompt(parent, "Extract", "Extraction point", requestExtract)',
					'if kind == "extracted" and type(data) == "table" then data.lots else nil',
				}
			do
				check(has(expedition, needle), needle)
			end
			check(
				select(2, string.gsub(expedition, "controller:requestExtract%(", "")) == 1,
				"one request path"
			)
			check(
				string.find(
					expedition,
					"return anchors%.inRange%(position%)%s+or MissionPoint%.inRange%(%s*missionPoint%(player%)"
				) ~= nil,
				"global points or the player's own"
			)
			local world = s.read("src/server/FirstSuccessWorld.luau")
			for _, needle in
				{
					-- Anyone but the owner is ignored: no "Move into the extraction zone" on the bridge itself.
					"if who == player then\n\t\t\t\t\texpedition.requestExtract(who)",
					"FirstSuccessPlacement.exit(origin, heading, probes(), avoid())",
					"radius = RESERVE_EXIT_RADIUS",
					"model.Parent = folder",
					"pcall(openExit, encounter)",
					"encounter.exit = nil\n\t\t\tpointChanged(encounter.player)",
					"player:SetAttribute(RESULT_ATTRIBUTE, item)",
					"player:SetAttribute(RESULT_ATTRIBUTE, nil)",
				}
			do
				check(has(world, needle), needle)
			end
			for _, banned in { "ExpeditionStash", "RunController", "grantor", "addUpTo" } do
				check(not has(world, banned), "no grant of its own: " .. banned)
			end
			local client = s.read("src/client/EldoriaFirstSuccess.client.luau")
			check(
				has(client, '"EldoriaMissionResult"') and has(client, "UserInputService.PreferredInput"),
				"client"
			)
			check(not has(client, "FireServer"), "the client sends nothing")
			check(
				has(client, "local lastStep: any = player:GetAttribute(STEP_ATTRIBUTE)")
					and has(client, "if afterLoot and lastStep ~= step then"),
				"a script that runs again does not replay the success banner"
			)
			check(s.config.LIVE_ENABLED == false, "live stays off")
		end,
	},
	{
		name = "mission card: the rows fit the band; a narrow card drops the middle line",
		run = function(s)
			local L = s.layout
			for _, width in { 340, 260, 259, 120, 0 / 0 } do
				local card = L.missionCard(width)
				local bottom = card.title.y + card.title.h
				if card.sub then
					check(card.sub.y >= bottom, "sub below the title")
					bottom = card.sub.y + card.sub.h
				end
				check(card.last.y >= bottom, "last line below")
				check(card.last.y + card.last.h <= L.RUN_PANEL_HEIGHT, "inside the band")
			end
			check(L.missionCard(340).sub ~= nil and L.missionCard(200).sub == nil, "narrow")
		end,
	},
}

return cases
