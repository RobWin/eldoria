--!strict
-- Lune-only cases for the pure TelemetryEvents and Telemetry modules (issue #19, ADR 0023).
-- Fake adapter and fake clock; no AnalyticsService exists here.
type Call = { method: string, args: { any } }
type Subject = { Events: any, Telemetry: any }
type Case = { name: string, run: (Subject) -> () }

local function check(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function setup(
	subject: Subject,
	overrides: { [string]: any }?
): (any, { Call }, { now: number }, { value: boolean })
	local calls: { Call } = {}
	local clock = { now = 1000 }
	local failing = { value = false }
	local function record(method: string)
		return function(...)
			if failing.value then
				error("adapter down")
			end
			table.insert(calls, { method = method, args = { ... } })
		end
	end
	local adapter = {
		LogEconomyEvent = record("economy"),
		LogFunnelStepEvent = record("funnel"),
		LogOnboardingFunnelStepEvent = record("onboarding"),
		LogCustomEvent = record("custom"),
	}
	local deps: { [string]: any } = {
		adapter = adapter,
		events = subject.Events,
		clock = function()
			return clock.now
		end,
		maxEventsPerMinute = 100,
		maxBatchKeys = 10,
	}
	for key, value in pairs(overrides or {}) do
		deps[key] = value
	end
	local telemetry = subject.Telemetry.new(deps)
	return telemetry, calls, clock, failing
end

local player = { UserId = 7 }
local other = { UserId = 8 }

local function expectReject(events: any, builder: string, input: any, label: string)
	local d, reason = events[builder](events.definitions, input)
	check(d == nil, label .. ": expected rejection")
	check(type(reason) == "string", label .. ": expected a reason")
end

local function validEconomy(extra: { [string]: any }?): { [string]: any }
	local input: { [string]: any } = {
		flowType = "Source",
		currency = "Gold",
		amount = 10,
		endingBalance = 50,
		transactionType = "Gameplay",
	}
	for key, value in pairs(extra or {}) do
		input[key] = value
	end
	return input
end

local cases: { Case } = {
	{
		name = "telemetry events: economy builder happy path and custom transaction type",
		run = function(s)
			local d, reason = s.Events.economy(s.Events.definitions, validEconomy({ itemSku = "sword" }))
			check(d ~= nil and reason == nil, "valid economy rejected")
			eq(d.kind, "economy", "kind")
			eq(d.itemSku, "sword", "sku")
			local custom =
				s.Events.economy(s.Events.definitions, validEconomy({ transactionType = "Bounty" }))
			check(custom ~= nil, "custom transaction type rejected")
		end,
	},
	{
		name = "telemetry events: economy builder reject paths",
		run = function(s)
			local e = s.Events
			expectReject(e, "economy", nil, "nil input")
			expectReject(e, "economy", validEconomy({ flowType = "Gain" }), "flowType")
			expectReject(e, "economy", validEconomy({ currency = "Silver" }), "currency")
			expectReject(e, "economy", validEconomy({ amount = 0 }), "zero amount")
			expectReject(e, "economy", validEconomy({ amount = -1 }), "negative amount")
			expectReject(e, "economy", validEconomy({ amount = 0 / 0 }), "nan amount")
			expectReject(e, "economy", validEconomy({ amount = math.huge }), "inf amount")
			expectReject(e, "economy", validEconomy({ amount = "5" }), "string amount")
			expectReject(e, "economy", validEconomy({ endingBalance = math.huge }), "inf balance")
			expectReject(e, "economy", validEconomy({ endingBalance = "50" }), "string balance")
			expectReject(e, "economy", validEconomy({ transactionType = "" }), "empty type")
			expectReject(e, "economy", validEconomy({ transactionType = string.rep("a", 101) }), "long type")
			expectReject(e, "economy", validEconomy({ itemSku = "" }), "empty sku")
			expectReject(e, "economy", validEconomy({ itemSku = 5 }), "number sku")
			expectReject(e, "economy", validEconomy({ fields = { Other = "x" } }), "bad field key")
		end,
	},
	{
		name = "telemetry events: funnel builder happy path and one-time funnel without session",
		run = function(s)
			local d = s.Events.funnel(
				s.Events.definitions,
				{ funnel = "Run", step = 2, stepName = "Deployed", sessionId = "7:abc" }
			)
			check(d ~= nil, "valid funnel rejected")
			eq(d.step, 2, "step")
			local defs = {
				currencies = {},
				funnels = { Tutorial = { steps = 3, oneTime = true } },
				customEvents = {},
			}
			check(s.Events.funnel(defs, { funnel = "Tutorial", step = 1 }) ~= nil, "one-time without session")
			check(
				s.Events.funnel(defs, { funnel = "Tutorial", step = 1, sessionId = "" }) == nil,
				"empty session"
			)
		end,
	},
	{
		name = "telemetry events: funnel builder reject paths",
		run = function(s)
			local e = s.Events
			expectReject(e, "funnel", nil, "nil input")
			expectReject(e, "funnel", { funnel = "Nope", step = 1, sessionId = "a" }, "unknown funnel")
			expectReject(e, "funnel", { step = 1, sessionId = "a" }, "missing funnel")
			expectReject(e, "funnel", { funnel = "Run", step = 0, sessionId = "a" }, "step zero")
			expectReject(e, "funnel", { funnel = "Run", step = 7, sessionId = "a" }, "step above count")
			expectReject(e, "funnel", { funnel = "Run", step = 1.5, sessionId = "a" }, "fractional step")
			expectReject(e, "funnel", { funnel = "Run", step = 1 }, "missing session")
			expectReject(e, "funnel", { funnel = "Run", step = 1, sessionId = "" }, "empty session")
			expectReject(
				e,
				"funnel",
				{ funnel = "Run", step = 1, sessionId = "a", stepName = 3 },
				"stepName type"
			)
			expectReject(
				e,
				"funnel",
				{ funnel = "Run", step = 1, sessionId = "a", fields = { CustomField04 = "x" } },
				"field"
			)
		end,
	},
	{
		name = "telemetry events: onboarding builder happy path and reject paths",
		run = function(s)
			local e = s.Events
			check(e.onboarding(e.definitions, { step = 1, stepName = "Joined" }) ~= nil, "valid onboarding")
			check(e.onboarding(e.definitions, { step = 100 }) ~= nil, "step 100")
			expectReject(e, "onboarding", nil, "nil input")
			expectReject(e, "onboarding", { step = 0 }, "step zero")
			expectReject(e, "onboarding", { step = 101 }, "step 101")
			expectReject(e, "onboarding", { step = 2.5 }, "fractional")
			expectReject(e, "onboarding", { step = 1, stepName = string.rep("a", 101) }, "long name")
		end,
	},
	{
		name = "telemetry events: custom builder defaults value and validates fields",
		run = function(s)
			local e = s.Events
			local d = e.custom(e.definitions, { name = "RunEnded" })
			check(d ~= nil, "valid custom rejected")
			eq(d.value, 1, "default value")
			local withFields = e.custom(e.definitions, {
				name = "LootBanked",
				value = 5,
				fields = { CustomField01 = "rare", CustomField03 = "zone1" },
			})
			eq(withFields.fields.CustomField01, "rare", "field copied")
			expectReject(e, "custom", nil, "nil input")
			expectReject(e, "custom", { name = "Unknown" }, "unknown name")
			expectReject(e, "custom", { name = "RunEnded", value = 0 / 0 }, "nan value")
			expectReject(e, "custom", { name = "RunEnded", value = math.huge }, "inf value")
			expectReject(e, "custom", { name = "RunEnded", value = "1" }, "string value")
			expectReject(e, "custom", { name = "RunEnded", fields = "x" }, "fields type")
			expectReject(e, "custom", { name = "RunEnded", fields = { CustomField04 = "x" } }, "field key")
			expectReject(
				e,
				"custom",
				{ name = "RunEnded", fields = { CustomField01 = 3 } },
				"field value type"
			)
			expectReject(
				e,
				"custom",
				{ name = "RunEnded", fields = { CustomField01 = string.rep("a", 101) } },
				"long field"
			)
			expectReject(e, "custom", { name = "RunEnded", fields = { "positional" } }, "array field key")
		end,
	},
	{
		name = "telemetry events: definitions caps are validated",
		run = function(s)
			local e = s.Events
			eq(e.validateDefinitions(e.definitions), nil, "sample definitions valid")
			local function with(change: (any) -> ()): string?
				local defs =
					{ currencies = { "Gold" }, funnels = { Run = { steps = 2 } }, customEvents = { "A" } }
				change(defs)
				return e.validateDefinitions(defs)
			end
			check(with(function(d)
				d.currencies = { "a", "b", "c", "d", "e", "f" }
			end) ~= nil, "6 currencies")
			check(with(function(d)
				for i = 1, 11 do
					d.funnels["F" .. i] = { steps = 1 }
				end
			end) ~= nil, "11 funnels")
			check(with(function(d)
				d.customEvents = {}
				for i = 1, 101 do
					table.insert(d.customEvents, "E" .. i)
				end
			end) ~= nil, "101 custom events")
			check(with(function(d)
				d.funnels.Run.steps = 0
			end) ~= nil, "zero steps")
			check(e.validateDefinitions(nil) ~= nil, "nil definitions")
		end,
	},
	{
		name = "telemetry: happy path emits each type through the adapter",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			check(t.economy(player, validEconomy({ itemSku = "sword" })), "economy")
			check(t.funnel(player, { funnel = "Run", step = 1, sessionId = "7:a" }), "funnel")
			check(t.onboarding(player, { step = 3, stepName = "Loot" }), "onboarding")
			check(
				t.custom(player, { name = "RunEnded", value = 90, fields = { CustomField01 = "Extracted" } }),
				"custom"
			)
			eq(#calls, 4, "call count")
			eq(calls[1].method, "economy", "first method")
			eq(calls[1].args[2], "Source", "flowType arg")
			eq(calls[1].args[6], "Gameplay", "transactionType arg")
			eq(calls[1].args[7], "sword", "sku arg")
			eq(calls[2].args[3], "7:a", "session arg")
			eq(calls[3].args[2], 3, "onboarding step")
			eq(calls[4].args[3], 90, "custom value")
			eq(calls[4].args[4].CustomField01, "Extracted", "custom field")
			local stats = t.stats()
			eq(stats.sent, 4, "sent")
			eq(stats.failed + stats.dropped + stats.rejected, 0, "no other counters")
		end,
	},
	{
		name = "telemetry: rejected builder input emits nothing and is counted",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			local ok, reason = t.economy(player, validEconomy({ amount = -5 }))
			eq(ok, false, "rejected result")
			check(reason ~= nil, "reason present")
			t.funnel(player, { funnel = "Run", step = 99, sessionId = "a" })
			t.custom(player, { name = "Nope" })
			eq(#calls, 0, "no adapter calls")
			local stats = t.stats()
			eq(stats.rejected, 3, "rejected count")
			eq(stats.sent, 0, "sent")
		end,
	},
	{
		name = "telemetry: failing adapter never raises and increments failed",
		run = function(s)
			local t, calls, _, failing = setup(s)
			t.start()
			failing.value = true
			local ok = pcall(function()
				t.economy(player, validEconomy())
				t.funnel(player, { funnel = "Run", step = 1, sessionId = "a" })
				t.onboarding(player, { step = 1 })
				t.custom(player, { name = "RunEnded" })
			end)
			check(ok, "telemetry raised")
			eq(t.stats().failed, 4, "failed")
			eq(t.stats().sent, 0, "sent")
			eq(#calls, 0, "no recorded calls")
			failing.value = false
			t.custom(player, { name = "RunEnded" })
			eq(t.stats().sent, 1, "recovers after adapter returns")
		end,
	},
	{
		name = "telemetry: rate budget drops over the limit and recovers after the window",
		run = function(s)
			local t, calls, clock = setup(s, { maxEventsPerMinute = 3 })
			t.start()
			for _ = 1, 3 do
				check(t.custom(player, { name = "RunEnded" }), "within budget")
			end
			local ok, reason = t.custom(player, { name = "RunEnded" })
			eq(ok, false, "over budget")
			eq(reason, "rate budget exceeded", "reason")
			eq(t.stats().dropped, 1, "dropped")
			clock.now += 30
			eq(t.custom(player, { name = "RunEnded" }), false, "still inside the window")
			clock.now += 31
			check(t.custom(player, { name = "RunEnded" }), "recovered after the minute")
			eq(#calls, 4, "calls")
			eq(t.stats().dropped, 2, "dropped total")
		end,
	},
	{
		name = "telemetry: counter batches sum per key and flush emits one event",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			t.counter(player, { name = "ActionRejected", fields = { CustomField01 = "move" } })
			t.counter(player, { name = "ActionRejected", value = 4, fields = { CustomField01 = "move" } })
			t.counter(player, { name = "ActionRejected", fields = { CustomField01 = "loot" } })
			eq(#calls, 0, "nothing before flush")
			t.flush(1001)
			eq(#calls, 2, "one event per distinct key")
			local sums: { [string]: number } = {}
			for _, call in ipairs(calls) do
				eq(call.method, "custom", "method")
				sums[call.args[4].CustomField01] = call.args[3]
			end
			eq(sums.move, 5, "summed move")
			eq(sums.loot, 1, "loot")
			t.flush(1002)
			eq(#calls, 2, "flush clears batches")
			local ok = t.counter(player, { name = "Nope" })
			eq(ok, false, "invalid counter rejected")
			eq(t.stats().rejected, 1, "rejected counted")
		end,
	},
	{
		name = "telemetry: maxBatchKeys overflow is dropped and counted, existing keys still sum",
		run = function(s)
			local t, calls = setup(s, { maxBatchKeys = 2 })
			t.start()
			check(t.counter(player, { name = "RunEnded", fields = { CustomField01 = "a" } }), "key 1")
			check(t.counter(player, { name = "RunEnded", fields = { CustomField01 = "b" } }), "key 2")
			local ok = t.counter(player, { name = "RunEnded", fields = { CustomField01 = "c" } })
			eq(ok, false, "overflow")
			eq(t.stats().dropped, 1, "dropped")
			check(
				t.counter(player, { name = "RunEnded", fields = { CustomField01 = "a" } }),
				"existing key accepted"
			)
			t.flush()
			eq(#calls, 2, "two batches flushed")
		end,
	},
	{
		name = "telemetry: flushPlayer flushes that player and forgets its batches",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			t.counter(player, { name = "LootBanked", value = 2 })
			t.counter(other, { name = "LootBanked", value = 3 })
			t.flushPlayer(player)
			eq(#calls, 1, "only one player flushed")
			eq(calls[1].args[1], player, "player passed through")
			eq(calls[1].args[3], 2, "value")
			t.flushPlayer(player)
			eq(#calls, 1, "second flushPlayer has nothing left")
			t.flush()
			eq(#calls, 2, "other player's batch survived")
			eq(calls[2].args[1], other, "other player")
		end,
	},
	{
		name = "telemetry: shutdown flushes everything once and stops emission",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			t.counter(player, { name = "LootBanked", value = 2 })
			t.counter(other, { name = "LootBanked", value = 3 })
			t.shutdown()
			eq(#calls, 2, "flushed on shutdown")
			t.shutdown()
			eq(#calls, 2, "second shutdown has no effect")
			local ok = t.custom(player, { name = "RunEnded" })
			eq(ok, false, "no emission after shutdown")
			eq(t.counter(player, { name = "RunEnded" }), false, "no counter after shutdown")
			t.start()
			eq(t.custom(player, { name = "RunEnded" }), false, "start after shutdown has no effect")
			t.flush()
			eq(#calls, 2, "still no extra calls")
		end,
	},
	{
		name = "telemetry: start is idempotent and nothing is emitted before start",
		run = function(s)
			local t, calls = setup(s)
			eq(t.custom(player, { name = "RunEnded" }), false, "before start")
			eq(t.economy(player, validEconomy()), false, "economy before start")
			eq(t.counter(player, { name = "RunEnded" }), false, "counter before start")
			t.flush()
			eq(#calls, 0, "no calls before start")
			eq(t.stats().dropped, 3, "dropped before start")
			t.start()
			t.start()
			check(t.custom(player, { name = "RunEnded" }), "emits after start")
			t.counter(player, { name = "RunEnded" })
			t.start()
			t.flush()
			eq(#calls, 2, "second start did not reset or duplicate batches")
		end,
	},
	{
		name = "telemetry: shutdown before start leaves it stopped",
		run = function(s)
			local t, calls = setup(s)
			t.shutdown()
			t.start()
			eq(t.custom(player, { name = "RunEnded" }), false, "stopped stays stopped")
			eq(#calls, 0, "no calls")
		end,
	},
	{
		name = "telemetry: default player key uses UserId and falls back safely",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			local a1 = { UserId = 42 }
			local a2 = { UserId = 42 }
			t.counter(a1, { name = "LootBanked", value = 1 })
			t.counter(a2, { name = "LootBanked", value = 2 })
			t.flush()
			eq(#calls, 1, "same UserId shares one batch")
			eq(calls[1].args[3], 3, "summed across equal UserIds")
			-- No UserId on plain tables: tostring fallback keeps them distinct.
			local n1, n2 = {}, {}
			t.counter(n1, { name = "LootBanked" })
			t.counter(n2, { name = "LootBanked" })
			t.flush()
			eq(#calls, 3, "distinct anonymous players stay distinct")
			-- Userdata-like value whose property read throws: pcall guard falls back to tostring.
			local ghost = setmetatable({}, {
				__index = function()
					error("no such property UserId")
				end,
				__tostring = function()
					return "ghost-player"
				end,
			})
			local ok = pcall(function()
				t.counter(ghost, { name = "LootBanked" })
				t.counter(ghost, { name = "LootBanked" })
				t.flushPlayer(ghost)
			end)
			check(ok, "throwing player did not raise")
			eq(#calls, 4, "fallback key batches the ghost player")
			eq(calls[4].args[3], 2, "ghost batch summed")
		end,
	},
	{
		name = "telemetry: counter sum overflow is rejected and keeps the old sum",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			check(t.counter(player, { name = "LootBanked", value = 1e308 }), "first value")
			local ok = t.counter(player, { name = "LootBanked", value = 1e308 })
			eq(ok, false, "overflowing sum rejected")
			eq(t.stats().rejected, 1, "rejected counted")
			t.flush()
			eq(#calls, 1, "one event")
			eq(calls[1].args[3], 1e308, "old sum kept, finite")
		end,
	},
	{
		name = "telemetry: batch keys with separator characters do not merge distinct batches",
		run = function(s)
			local t, calls = setup(s)
			t.start()
			t.counter(player, {
				name = "ActionRejected",
				fields = { CustomField01 = "x", CustomField02 = "y" },
			})
			t.counter(player, {
				name = "ActionRejected",
				fields = { CustomField01 = "x\nCustomField02=y" },
			})
			t.flush()
			eq(#calls, 2, "two distinct field sets stay two batches")
		end,
	},
	{
		name = "telemetry: invalid injected definitions fail at construction",
		run = function(s)
			local ok = pcall(s.Telemetry.new, {
				adapter = {},
				events = s.Events,
				definitions = {
					currencies = { "a", "b", "c", "d", "e", "f" },
					funnels = {},
					customEvents = {},
				},
				clock = function()
					return 0
				end,
				maxEventsPerMinute = 1,
				maxBatchKeys = 1,
			})
			eq(ok, false, "invalid definitions accepted")
		end,
	},
}

return cases
