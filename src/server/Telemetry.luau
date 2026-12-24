--!strict
-- Pure telemetry core (issue #19, ADR 0023); wired by EldoriaTelemetry.server.luau. No requires, no Roblox API calls, no work on
-- require, no task.spawn/loops, no globals. Everything is injected: the adapter (four functions
-- mirroring AnalyticsService), the event builders/definitions, a clock and the budgets.
--
-- Telemetry is non-authoritative: every adapter call runs in pcall, failures are counted and
-- never thrown, and a rejected input emits nothing. Callers invoke it AFTER the committed outcome.
-- The player is opaque; the default key reads a numeric UserId (table or Player, via pcall),
-- else tostring(player).
-- Batches are bounded by maxBatchKeys and flushed explicitly (flush / flushPlayer / shutdown);
-- there is no timer. A batch whose flush exceeds the rate budget is dropped and counted.
export type Fields = { [string]: string }

export type Descriptor = {
	kind: string,
	flowType: string?,
	currency: string?,
	amount: number?,
	endingBalance: number?,
	transactionType: string?,
	itemSku: string?,
	funnel: string?,
	sessionId: string?,
	step: number?,
	stepName: string?,
	name: string?,
	value: number?,
	fields: Fields?,
}

export type Adapter = {
	LogEconomyEvent: (
		player: any,
		flowType: string,
		currency: string,
		amount: number,
		endingBalance: number,
		transactionType: string,
		itemSku: string?,
		customFields: Fields?
	) -> (),
	LogFunnelStepEvent: (
		player: any,
		funnelName: string,
		funnelSessionId: string?,
		step: number,
		stepName: string?,
		customFields: Fields?
	) -> (),
	LogOnboardingFunnelStepEvent: (player: any, step: number, stepName: string?, customFields: Fields?) -> (),
	LogCustomEvent: (player: any, eventName: string, value: number, customFields: Fields?) -> (),
}

export type EventsModule = {
	definitions: any,
	validateDefinitions: (defs: any) -> string?,
	economy: (defs: any, input: any) -> (Descriptor?, string?),
	funnel: (defs: any, input: any) -> (Descriptor?, string?),
	onboarding: (defs: any, input: any) -> (Descriptor?, string?),
	custom: (defs: any, input: any) -> (Descriptor?, string?),
}

export type Deps = {
	adapter: Adapter,
	events: EventsModule,
	clock: () -> number,
	maxEventsPerMinute: number,
	maxBatchKeys: number,
	definitions: any?,
	playerKey: ((player: any) -> string)?,
}

export type Stats = { sent: number, failed: number, dropped: number, rejected: number }

export type Telemetry = {
	start: () -> (),
	shutdown: () -> (),
	economy: (player: any, input: any) -> (boolean, string?),
	funnel: (player: any, input: any) -> (boolean, string?),
	onboarding: (player: any, input: any) -> (boolean, string?),
	custom: (player: any, input: any) -> (boolean, string?),
	counter: (player: any, input: any) -> (boolean, string?),
	flush: (now: number?) -> (),
	flushPlayer: (player: any) -> (),
	stats: () -> Stats,
}

type Batch = {
	playerKey: string,
	player: any,
	name: string,
	value: number,
	fields: Fields?,
}

local WINDOW_SECONDS = 60

local Telemetry = {}

-- Length-prefixed encoding so parts containing separators can never merge two distinct keys.
local function encode(parts: { string }): string
	local out = {}
	for _, part in ipairs(parts) do
		table.insert(out, tostring(#part) .. ":" .. part)
	end
	return table.concat(out, ";")
end

-- Reads player.UserId inside pcall: works for plain tables (tests) and Player Instances.
-- Anything without a numeric UserId falls back to tostring(player).
local function defaultPlayerKey(player: any): string
	local ok, id = pcall(function()
		return (player :: any).UserId
	end)
	if ok and type(id) == "number" then
		return tostring(id)
	end
	return tostring(player)
end

local function fieldsSignature(fields: Fields?): string
	if fields == nil then
		return ""
	end
	local keys = {}
	for key in pairs(fields) do
		table.insert(keys, key)
	end
	table.sort(keys)
	local parts = {}
	for _, key in ipairs(keys) do
		table.insert(parts, key)
		table.insert(parts, fields[key])
	end
	return encode(parts)
end

function Telemetry.new(deps: Deps): Telemetry
	local adapter = deps.adapter
	local events = deps.events
	local clock = deps.clock
	local defs = if deps.definitions ~= nil then deps.definitions else events.definitions
	local keyOf = deps.playerKey or defaultPlayerKey
	local maxPerMinute = deps.maxEventsPerMinute
	local maxBatchKeys = deps.maxBatchKeys

	local problem = events.validateDefinitions(defs)
	assert(problem == nil, "Telemetry definitions invalid: " .. tostring(problem))
	assert(maxPerMinute >= 0 and maxBatchKeys >= 0, "Telemetry budgets must not be negative")

	local state = "idle" -- "idle" -> "running" -> "stopped"
	local sent, failed, dropped, rejected = 0, 0, 0, 0

	-- Sliding-minute window over the injected clock; the array holds at most maxPerMinute stamps.
	local stamps: { [number]: number } = {}
	local head, tail = 1, 0

	local batches: { [string]: Batch } = {}
	local byPlayer: { [string]: { [string]: boolean } } = {}
	local batchCount = 0

	local function allow(now: number): boolean
		while head <= tail and stamps[head] <= now - WINDOW_SECONDS do
			stamps[head] = nil :: any
			head += 1
		end
		if tail - head + 1 >= maxPerMinute then
			return false
		end
		tail += 1
		stamps[tail] = now
		return true
	end

	local function send(player: any, d: Descriptor, now: number): (boolean, string?)
		if not allow(now) then
			dropped += 1
			return false, "rate budget exceeded"
		end
		local ok
		if d.kind == "economy" then
			ok = pcall(
				adapter.LogEconomyEvent,
				player,
				d.flowType :: string,
				d.currency :: string,
				d.amount :: number,
				d.endingBalance :: number,
				d.transactionType :: string,
				d.itemSku,
				d.fields
			)
		elseif d.kind == "funnel" then
			ok = pcall(
				adapter.LogFunnelStepEvent,
				player,
				d.funnel :: string,
				d.sessionId,
				d.step :: number,
				d.stepName,
				d.fields
			)
		elseif d.kind == "onboarding" then
			ok = pcall(adapter.LogOnboardingFunnelStepEvent, player, d.step :: number, d.stepName, d.fields)
		else
			ok = pcall(adapter.LogCustomEvent, player, d.name :: string, d.value :: number, d.fields)
		end
		if ok then
			sent += 1
			return true, nil
		end
		failed += 1
		return false, "adapter failed"
	end

	local function emit(
		builder: (any, any) -> (Descriptor?, string?),
		player: any,
		input: any
	): (boolean, string?)
		if state ~= "running" then
			dropped += 1
			return false, "telemetry not running"
		end
		local d, reason = builder(defs, input)
		if d == nil then
			rejected += 1
			return false, reason or "rejected"
		end
		return send(player, d, clock())
	end

	local function forget(batchKey: string)
		local batch = batches[batchKey]
		if batch == nil then
			return
		end
		batches[batchKey] = nil
		batchCount -= 1
		local owned = byPlayer[batch.playerKey]
		if owned then
			owned[batchKey] = nil
			if next(owned) == nil then
				byPlayer[batch.playerKey] = nil
			end
		end
	end

	local function flushKeys(keys: { string }, now: number)
		for _, batchKey in ipairs(keys) do
			local batch = batches[batchKey]
			if batch then
				forget(batchKey)
				send(batch.player, {
					kind = "custom",
					name = batch.name,
					value = batch.value,
					fields = batch.fields,
				}, now)
			end
		end
	end

	local function allKeys(): { string }
		local keys = {}
		for batchKey in pairs(batches) do
			table.insert(keys, batchKey)
		end
		table.sort(keys)
		return keys
	end

	local self = {} :: Telemetry

	function self.start()
		if state == "idle" then
			state = "running"
		end
	end

	function self.shutdown()
		if state ~= "running" then
			state = "stopped"
			return
		end
		flushKeys(allKeys(), clock())
		state = "stopped"
	end

	function self.economy(player, input)
		return emit(events.economy, player, input)
	end

	function self.funnel(player, input)
		return emit(events.funnel, player, input)
	end

	function self.onboarding(player, input)
		return emit(events.onboarding, player, input)
	end

	function self.custom(player, input)
		return emit(events.custom, player, input)
	end

	-- Batched counter-style custom event: sums value per (player, name, fields) until flushed.
	function self.counter(player, input)
		if state ~= "running" then
			dropped += 1
			return false, "telemetry not running"
		end
		local d, reason = events.custom(defs, input)
		if d == nil then
			rejected += 1
			return false, reason or "rejected"
		end
		local pk = keyOf(player)
		local batchKey = encode({ pk, d.name :: string, fieldsSignature(d.fields) })
		local batch = batches[batchKey]
		if batch then
			local sum = batch.value + (d.value :: number)
			if sum ~= sum or sum == math.huge or sum == -math.huge then
				rejected += 1
				return false, "batch sum overflow"
			end
			batch.value = sum
			return true, nil
		end
		if batchCount >= maxBatchKeys then
			dropped += 1
			return false, "batch capacity exceeded"
		end
		batches[batchKey] = {
			playerKey = pk,
			player = player,
			name = d.name :: string,
			value = d.value :: number,
			fields = d.fields,
		}
		batchCount += 1
		local owned = byPlayer[pk]
		if owned == nil then
			owned = {}
			byPlayer[pk] = owned
		end
		owned[batchKey] = true
		return true, nil
	end

	function self.flush(now)
		if state ~= "running" then
			return
		end
		flushKeys(allKeys(), if now ~= nil then now else clock())
	end

	function self.flushPlayer(player)
		if state ~= "running" then
			return
		end
		local owned = byPlayer[keyOf(player)]
		if owned == nil then
			return
		end
		local keys = {}
		for batchKey in pairs(owned) do
			table.insert(keys, batchKey)
		end
		table.sort(keys)
		flushKeys(keys, clock())
	end

	function self.stats()
		return { sent = sent, failed = failed, dropped = dropped, rejected = rejected }
	end

	return self
end

return Telemetry
