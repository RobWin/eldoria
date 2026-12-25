--!strict
-- Live config holder (epic #1, ADR 0023 amendment 4). ConfigService sits behind an injected port; every
-- call into it is wrapped in pcall; every value is validated by Tuning and falls back to the default when
-- it is missing, of the wrong type, out of range or when ConfigService is unavailable. No work on require.
--
--   port.getGlobalAsync() -> snapshot        (yields; ConfigService:GetConfigAsync())
--   port.getPlayerAsync(player) -> snapshot  (yields; ConfigService:GetConfigForPlayerAsync(player))
--   port.spawn(fn)                           (task.spawn; every yielding call runs through it)
--   snapshot:GetValue(key), snapshot:Refresh(), snapshot.UpdateAvailable:Connect(fn) -> connection
--
-- Rules: getGlobal / getPlayer never yield and never throw. The per-player snapshot is prefetched when
-- the player joins; GetValue(key) is called only inside getPlayer, i.e. at the moment the caller really
-- uses the value (that first call is what enrolls the player in an experiment). Nothing reads a key
-- ahead of time. Before the prefetch has finished, getPlayer returns the default WITHOUT calling
-- GetValue (no enrollment). Snapshots are refreshed when UpdateAvailable fires, and released on leave.
-- Not executed against the real ConfigService (UNVERIFIED); tests use a fake port.
local Tuning = require(script.Parent.Tuning)

export type Port = {
	getGlobalAsync: () -> any,
	getPlayerAsync: (player: any) -> any,
	spawn: (fn: () -> ()) -> (),
}

export type Instance = {
	start: (self: Instance) -> (),
	prefetch: (self: Instance, player: any) -> (),
	release: (self: Instance, player: any) -> (),
	shutdown: (self: Instance) -> (),
	getGlobal: (self: Instance, key: string) -> number?,
	getPlayer: (self: Instance, player: any, key: string) -> number?,
	deathBagWindows: (self: Instance) -> (number, number),
}

type Entry = { token: number, snapshot: any?, connection: any? }

local LiveConfig = {}

local function readKey(snapshot: any, key: string): number?
	if snapshot == nil then
		return Tuning.default(key)
	end
	local ok, raw = pcall(function()
		return snapshot:GetValue(key)
	end)
	if not ok then
		return Tuning.default(key)
	end
	local value = Tuning.validate(key, raw)
	return value
end

function LiveConfig.new(port: Port): Instance
	local globalSnapshot: any? = nil
	local globalConnection: any? = nil
	local started = false
	local down = false
	local entries: { [any]: Entry } = {}
	local nextToken = 0

	local function watch(snapshot: any): any?
		local ok, connection = pcall(function()
			return snapshot.UpdateAvailable:Connect(function()
				port.spawn(function()
					pcall(function()
						snapshot:Refresh()
					end)
				end)
			end)
		end)
		return if ok then connection else nil
	end

	local function disconnect(connection: any?)
		if connection ~= nil then
			pcall(function()
				connection:Disconnect()
			end)
		end
	end

	local self: Instance = {} :: any

	function self.start(_: Instance)
		if started or down then
			return
		end
		started = true
		port.spawn(function()
			local ok, snapshot = pcall(port.getGlobalAsync)
			if not ok or snapshot == nil or down then
				return
			end
			globalSnapshot = snapshot
			globalConnection = watch(snapshot)
		end)
	end

	function self.prefetch(_: Instance, player: any)
		if down or player == nil or entries[player] ~= nil then
			return
		end
		nextToken += 1
		local entry: Entry = { token = nextToken, snapshot = nil, connection = nil }
		entries[player] = entry
		port.spawn(function()
			local ok, snapshot = pcall(port.getPlayerAsync, player)
			-- The player may have left while the request was in flight: drop the result.
			if not ok or snapshot == nil or entries[player] ~= entry or down then
				return
			end
			entry.snapshot = snapshot
			entry.connection = watch(snapshot)
		end)
	end

	function self.release(_: Instance, player: any)
		local entry = entries[player]
		if entry ~= nil then
			entries[player] = nil
			disconnect(entry.connection)
			entry.connection = nil
			entry.snapshot = nil
		end
	end

	function self.shutdown(_: Instance)
		down = true
		disconnect(globalConnection)
		globalConnection = nil
		globalSnapshot = nil
		for player in pairs(entries) do
			self:release(player)
		end
	end

	function self.getGlobal(_: Instance, key: string): number?
		return readKey(globalSnapshot, key)
	end

	function self.getPlayer(_: Instance, player: any, key: string): number?
		local entry = entries[player]
		if entry == nil or entry.snapshot == nil then
			return Tuning.default(key)
		end
		return readKey(entry.snapshot, key)
	end

	-- Both windows of a death bag from the GLOBAL snapshot; a lock that is not shorter than the TTL
	-- sends both back to the defaults (see Tuning.deathBagWindows).
	function self.deathBagWindows(_: Instance): (number, number)
		return Tuning.deathBagWindows(
			readKey(globalSnapshot, Tuning.KEYS.DEATH_BAG_TTL_SECONDS),
			readKey(globalSnapshot, Tuning.KEYS.DEATH_BAG_OWNER_ONLY_SECONDS)
		)
	end

	return self
end

-- Holder shared by the server roots (EldoriaServer bags, ExpeditionWorld run, EldoriaSettlement stash),
-- like TelemetryHub: no-ops and defaults while nothing is installed.
local current: Instance? = nil

function LiveConfig.install(port: Port): Instance
	if current ~= nil then
		current:shutdown()
	end
	local instance = LiveConfig.new(port)
	current = instance
	instance:start()
	return instance
end

function LiveConfig.uninstall()
	local instance = current
	current = nil
	if instance ~= nil then
		instance:shutdown()
	end
end

function LiveConfig.prefetch(player: any)
	if current ~= nil then
		current:prefetch(player)
	end
end

function LiveConfig.release(player: any)
	if current ~= nil then
		current:release(player)
	end
end

function LiveConfig.getGlobal(key: string): number?
	if current == nil then
		return Tuning.default(key)
	end
	return current:getGlobal(key)
end

function LiveConfig.getPlayer(player: any, key: string): number?
	if current == nil then
		return Tuning.default(key)
	end
	return current:getPlayer(player, key)
end

function LiveConfig.deathBagWindows(): (number, number)
	if current == nil then
		return Tuning.deathBagWindows(nil, nil)
	end
	return current:deathBagWindows()
end

return LiveConfig
