--!nonstrict
-- Lune cases for Tuning (pure schema) and LiveConfig (ConfigService behind a fake port), epic #1,
-- ADR 0023 amendment 4. No real ConfigService is involved anywhere here.
-- Subject: { Tuning, LiveConfig, ExpeditionConfig, GroundBagCore, Settlement, read }.
type Case = { name: string, run: (any) -> () }

local function check(cond: any, message: string?)
	if not cond then
		error(message or "check failed", 2)
	end
end

-- Fake ConfigService snapshot: values by key, a log of GetValue calls, Refresh counter and an
-- UpdateAvailable signal with Connect / Disconnect bookkeeping.
local function newSnapshot(values: any)
	local snap: any = { values = values, getCalls = {}, refreshes = 0, listeners = {}, disconnects = 0 }
	function snap:GetValue(key: string)
		table.insert(self.getCalls, key)
		if self.getThrows then
			error("GetValue exploded")
		end
		return self.values[key]
	end
	function snap:Refresh()
		self.refreshes += 1
		if self.pending then
			self.values = self.pending
			self.pending = nil
		end
	end
	snap.UpdateAvailable = {
		Connect = function(_, fn)
			local listener = { fn = fn, live = true }
			table.insert(snap.listeners, listener)
			return {
				Disconnect = function()
					listener.live = false
					snap.disconnects += 1
				end,
			}
		end,
	}
	function snap:fire()
		for _, listener in ipairs(self.listeners) do
			if listener.live then
				listener.fn()
			end
		end
	end
	return snap
end

-- Fake port: spawn QUEUES the function, flush() runs the queue (so a fetch can be "in flight").
local function newWorld(s: any, globalValues: any?, playerValues: any?)
	local w: any = {
		queue = {},
		global = newSnapshot(globalValues or {}),
		players = {},
		globalThrows = false,
		playerThrows = false,
	}
	for player, values in pairs(playerValues or {}) do
		w.players[player] = newSnapshot(values)
	end
	local port = {
		getGlobalAsync = function()
			if w.globalThrows then
				error("ConfigService down")
			end
			return w.global
		end,
		getPlayerAsync = function(player: any)
			if w.playerThrows then
				error("ConfigService down")
			end
			return w.players[player]
		end,
		spawn = function(fn: any)
			table.insert(w.queue, fn)
		end,
	}
	function w.flush()
		while #w.queue > 0 do
			local fn = table.remove(w.queue, 1)
			fn()
		end
	end
	w.instance = s.LiveConfig.new(port)
	w.port = port
	return w
end

local K: any = nil

local cases: { Case } = {
	{
		name = "tuning: defaults equal today's constants in code",
		run = function(s)
			K = s.Tuning.KEYS
			check(s.Tuning.default(K.RUN_TIMEOUT_SECONDS) == s.ExpeditionConfig.RUN_TIMEOUT_SECONDS)
			check(s.Tuning.default(K.EXTRACT_CHANNEL_SECONDS) == s.ExpeditionConfig.EXTRACT_CHANNEL_SECONDS)
			check(s.Tuning.default(K.DEATH_BAG_TTL_SECONDS) == s.GroundBagCore.TTL_DEATH)
			check(s.Tuning.default(K.DEATH_BAG_OWNER_ONLY_SECONDS) == s.GroundBagCore.OWNER_ONLY_SECONDS)
			check(s.Tuning.default(K.STASH_CAPACITY) == s.Settlement.STASH_CAPACITY)
			for _, key in pairs(K) do
				local def = s.Tuning.definition(key)
				check(
					def ~= nil and def.default >= def.min and def.default <= def.max,
					key .. " default in range"
				)
				check(def.scope == "global" or def.scope == "player")
			end
			check(s.Tuning.default("nope") == nil and s.Tuning.default(5) == nil)
		end,
	},
	{
		name = "tuning: a bounded range, wrong types and non-finite values are rejected to the default, never clamped",
		run = function(s)
			local T = s.Tuning
			local v, ok = T.validate("run_timeout_seconds", 600)
			check(v == 600 and ok)
			v, ok = T.validate("run_timeout_seconds", 60)
			check(v == 60 and ok, "min is allowed")
			v, ok = T.validate("run_timeout_seconds", 14400)
			check(v == 14400 and ok, "max is allowed")
			for _, bad in { 59, 14401, -1, 0, "600", true, {}, 0 / 0, math.huge, -math.huge } do
				v, ok = T.validate("run_timeout_seconds", bad)
				check(v == 3600 and not ok, "rejected: " .. tostring(bad))
			end
			v, ok = T.validate("run_timeout_seconds", nil)
			check(v == 3600 and not ok, "missing value")
			v, ok = T.validate("stash_capacity", 24)
			check(v == 24 and ok)
			for _, bad in { 25, 0, 20.5, 1000, -3, "20" } do
				v, ok = T.validate("stash_capacity", bad)
				check(v == 20 and not ok, "stash rejected: " .. tostring(bad))
			end
			v, ok = T.validate("death_bag_owner_only_seconds", 0)
			check(v == 0 and ok, "a zero lock is legal")
			v, ok = T.validate("unknown_key", 1)
			check(v == nil and not ok)
			v, ok = T.validate(nil, 1)
			check(v == nil and not ok)
		end,
	},
	{
		name = "tuning: the stash capacity range stays inside what the weapon record caps and Settlement support",
		run = function(s)
			local def = s.Tuning.definition("stash_capacity")
			check(def.max <= 1000, "never above 1000")
			local text = s.read("src/server/WeaponInstances.luau")
			local shieldCap = tonumber(string.match(text, "MAX_SHIELD_RECORDS = (%d+)"))
			check(shieldCap ~= nil and shieldCap >= def.max + 7 + 1, "shield cap covers chest + grid + worn")
		end,
	},
	{
		name = "tuning: death bag windows fall back to the defaults together when the lock is not shorter than the TTL",
		run = function(s)
			local T = s.Tuning
			local ttl, lock = T.deathBagWindows(600, 200)
			check(ttl == 600 and lock == 200)
			for _, pair in { { 100, 100 }, { 100, 101 }, { 50, 400 } } do
				ttl, lock = T.deathBagWindows(pair[1], pair[2])
				check(ttl == 600 and lock == 300, "fallback for " .. pair[1] .. "/" .. pair[2])
			end
			ttl, lock = T.deathBagWindows(nil, nil)
			check(ttl == 600 and lock == 300)
			ttl, lock = T.deathBagWindows(100, 0)
			check(ttl == 100 and lock == 0, "a zero lock is fine")
		end,
	},
	{
		name = "tuning: no function resolves every key at once",
		run = function(s)
			for name, fn in pairs(s.Tuning) do
				if type(fn) == "function" then
					check(
						not string.find(string.lower(name), "all", 1, true),
						"forbidden bulk function " .. name
					)
					check(not string.find(string.lower(name), "snapshot", 1, true))
				end
			end
		end,
	},
	{
		name = "live config global: defaults until fetched, then validated values; a throwing port keeps defaults",
		run = function(s)
			local w =
				newWorld(s, { stash_capacity = 24, death_bag_ttl_seconds = 5000, run_timeout_seconds = 600 })
			local c = w.instance
			c:start()
			c:start() -- idempotent
			check(c:getGlobal("stash_capacity") == 20, "before the fetch: default")
			check(#w.global.getCalls == 0, "nothing read before the fetch")
			w.flush()
			check(c:getGlobal("stash_capacity") == 24)
			check(c:getGlobal("death_bag_ttl_seconds") == 600, "out of range 5000 -> default")
			check(c:getGlobal("death_bag_owner_only_seconds") == 300, "missing -> default")
			check(c:getGlobal("nope") == nil)
			-- reads happen per call and only for the requested key
			check(#w.global.getCalls == 4 or #w.global.getCalls == 3, "only asked keys are read")

			local down = newWorld(s, { stash_capacity = 24 })
			down.globalThrows = true
			down.instance:start()
			down.flush()
			check(down.instance:getGlobal("stash_capacity") == 20, "ConfigService down: default")

			local thrower = newWorld(s, { stash_capacity = 24 })
			thrower.instance:start()
			thrower.flush()
			thrower.global.getThrows = true
			check(thrower.instance:getGlobal("stash_capacity") == 20, "GetValue throws: default")
		end,
	},
	{
		name = "live config global: UpdateAvailable refreshes the snapshot (also when Refresh throws)",
		run = function(s)
			local w = newWorld(s, { stash_capacity = 10 })
			w.instance:start()
			w.flush()
			check(w.instance:getGlobal("stash_capacity") == 10)
			w.global.pending = { stash_capacity = 16 }
			w.global:fire()
			check(w.global.refreshes == 0, "the refresh runs through spawn, not inline")
			w.flush()
			check(w.global.refreshes == 1 and w.instance:getGlobal("stash_capacity") == 16)
			function w.global:Refresh()
				error("refresh down")
			end
			w.global:fire()
			w.flush()
			check(w.instance:getGlobal("stash_capacity") == 16, "a failed refresh keeps the old values")
			w.instance:shutdown()
			check(w.global.disconnects == 1, "listener disconnected")
		end,
	},
	{
		name = "live config per player: prefetch reads no key; the first getPlayer is the exposure",
		run = function(s)
			local p1, p2 = "p1", "p2"
			local w = newWorld(s, {}, {
				[p1] = { run_timeout_seconds = 600, extract_channel_seconds = 3 },
				[p2] = { run_timeout_seconds = 7200 },
			})
			local c = w.instance
			c:prefetch(p1)
			c:prefetch(p1) -- idempotent
			c:prefetch(p2)
			check(c:getPlayer(p1, "run_timeout_seconds") == 3600, "fetch in flight: default")
			check(#w.players[p1].getCalls == 0, "no GetValue (no enrollment) before the snapshot is there")
			w.flush()
			check(#w.players[p1].getCalls == 0 and #w.players[p2].getCalls == 0, "prefetch never reads a key")
			check(c:getPlayer(p1, "run_timeout_seconds") == 600)
			check(#w.players[p1].getCalls == 1 and w.players[p1].getCalls[1] == "run_timeout_seconds")
			check(#w.players[p2].getCalls == 0, "another player is not touched")
			check(c:getPlayer(p2, "run_timeout_seconds") == 7200)
			check(c:getPlayer(p2, "extract_channel_seconds") == 5, "missing key: default")
			check(c:getPlayer("stranger", "run_timeout_seconds") == 3600, "unknown player: default")
		end,
	},
	{
		name = "live config per player: leave during the fetch drops it; release disconnects; a failing fetch means defaults",
		run = function(s)
			local p1, p2, p3 = "p1", "p2", "p3"
			local w = newWorld(s, {}, {
				[p1] = { run_timeout_seconds = 600 },
				[p2] = { run_timeout_seconds = 600 },
				[p3] = { run_timeout_seconds = 600 },
			})
			local c = w.instance
			c:prefetch(p1)
			c:release(p1) -- leaves before the answer
			w.flush()
			check(c:getPlayer(p1, "run_timeout_seconds") == 3600, "late answer is dropped")
			check(
				#w.players[p1].getCalls == 0 and #w.players[p1].listeners == 0,
				"nothing connected for a gone player"
			)

			c:prefetch(p2)
			w.flush()
			check(c:getPlayer(p2, "run_timeout_seconds") == 600)
			c:release(p2)
			check(w.players[p2].disconnects == 1, "listener disconnected on leave")
			check(c:getPlayer(p2, "run_timeout_seconds") == 3600, "after leave: default")
			c:release(p2) -- twice is fine

			w.playerThrows = true
			c:prefetch(p3)
			w.flush()
			check(c:getPlayer(p3, "run_timeout_seconds") == 3600, "failing fetch: default")

			-- a rejoin after the release fetches again
			w.playerThrows = false
			c:prefetch(p2)
			w.flush()
			check(c:getPlayer(p2, "run_timeout_seconds") == 600)
			c:shutdown()
			check(c:getPlayer(p2, "run_timeout_seconds") == 3600, "after shutdown: default")
			c:prefetch("late")
			w.flush()
			check(c:getPlayer("late", "run_timeout_seconds") == 3600)
		end,
	},
	{
		name = "live config per player: an update refreshes the player's snapshot; invalid values are rejected",
		run = function(s)
			local p = "p"
			local w = newWorld(s, {}, { [p] = { run_timeout_seconds = 600, extract_channel_seconds = 999 } })
			w.instance:prefetch(p)
			w.flush()
			check(w.instance:getPlayer(p, "extract_channel_seconds") == 5, "999 is out of range -> default")
			w.players[p].pending = { run_timeout_seconds = 900 }
			w.players[p]:fire()
			w.flush()
			check(w.instance:getPlayer(p, "run_timeout_seconds") == 900)
		end,
	},
	{
		name = "live config holder: defaults while uninstalled; install, prefetch and release delegate",
		run = function(s)
			local LC = s.LiveConfig
			LC.uninstall()
			check(LC.getGlobal("stash_capacity") == 20 and LC.getPlayer("p", "run_timeout_seconds") == 3600)
			local ttl, lock = LC.deathBagWindows()
			check(ttl == 600 and lock == 300)
			LC.prefetch("p")
			LC.release("p")
			local w = newWorld(
				s,
				{ stash_capacity = 12, death_bag_ttl_seconds = 400, death_bag_owner_only_seconds = 50 },
				{
					p = { run_timeout_seconds = 1200 },
				}
			)
			LC.install(w.port)
			w.flush()
			check(LC.getGlobal("stash_capacity") == 12)
			ttl, lock = LC.deathBagWindows()
			check(ttl == 400 and lock == 50)
			LC.prefetch("p")
			w.flush()
			check(LC.getPlayer("p", "run_timeout_seconds") == 1200)
			LC.release("p")
			check(LC.getPlayer("p", "run_timeout_seconds") == 3600)
			LC.uninstall()
			check(LC.getGlobal("stash_capacity") == 20)
		end,
	},
	{
		name = "live config wiring: only LiveConfig and the root touch ConfigService; gameplay modules stay pure",
		run = function(s)
			for _, path in
				{
					"src/server/Tuning.luau",
					"src/server/RunController.luau",
					"src/server/GroundBagService.luau",
					"src/shared/Eldoria/SettlementSession.luau",
					"src/shared/Eldoria/GroundBagCore.luau",
				}
			do
				check(
					not string.find(s.read(path), "ConfigService", 1, true),
					path .. " must not use ConfigService"
				)
			end
			local live = s.read("src/server/LiveConfig.luau")
			check(
				not string.find(live, "game:GetService", 1, true),
				"LiveConfig takes the service through the port"
			)
			local root = s.read("src/server/EldoriaLiveConfig.server.luau")
			check(string.find(root, "GetConfigForPlayerAsync", 1, true) ~= nil)
			check(string.find(root, "GetValue", 1, true) == nil, "the root never reads a key")
			check(
				string.find(root, "PlayerRemoving:Connect(LiveConfig.release)", 1, true) ~= nil,
				"release on leave"
			)
			local world = s.read("src/server/ExpeditionWorld.luau")
			check(string.find(world, "runLimits", 1, true) ~= nil, "ExpeditionWorld feeds the run limits")
		end,
	},
}

return cases
