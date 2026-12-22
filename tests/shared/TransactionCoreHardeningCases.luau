--!strict
-- T05 preparation tests for src/shared/Eldoria/TransactionCore.luau (issue #12; pure, NOT wired):
-- hardening H1 (admission prunes expired applied records), H2 (config ceilings, config registry,
-- guarded terms hash), H3 (structural ceilings) and checkSection (round trip over every writer,
-- mutation probes per corrupt class, never throws). Names carry the TX / FM / INV id and the spec
-- section of docs/evaluation/TRANSACTION-SPEC.md (status in section 7.2). Fake clock and seeded
-- RNG only; Lune only. Subject: { core, makeFixtures, encodeJson }.
type Case = { name: string, run: (any) -> () }

local T0 = 1800000000

local function newRng(seed: number): (number) -> number
	local state = seed % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return 1 + state % n
	end
end

local function snapshot(value: any): string
	if type(value) ~= "table" then
		return type(value) .. ":" .. tostring(value)
	end
	local keys = {}
	for k in pairs(value) do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, k in ipairs(keys) do
		table.insert(parts, tostring(k) .. "=" .. snapshot(value[k]))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function expectFail(result: any, reason: string, label: string)
	assert(type(result) == "table", label .. ": no result")
	assert(result.ok == false, label .. ": expected failure " .. reason .. ", got ok")
	assert(
		result.reason == reason,
		label .. ": expected reason " .. reason .. ", got " .. tostring(result.reason)
	)
end

local function cfg(s: any, overrides: any?): any
	local made = s.core.makeConfig(overrides)
	assert(made.ok, "config refused: " .. tostring(made.reason) .. " " .. tostring(made.key))
	return made.config
end

local function txAt(s: any, now: number, rng: (number) -> number): string
	local made = s.core.generateTxId(now, rng)
	assert(made.ok, "txId generation failed: " .. tostring(made.reason))
	return made.txId
end

local function mintTerms(now: number, pk: string, id: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "a",
		createdAt = now,
		participants = { [pk] = { role = "mint-target", deltas = { [id] = n } } },
		mint = { authority = "quest", amounts = { [id] = n } },
	}
end

local function sinkTerms(now: number, pk: string, id: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "a",
		createdAt = now,
		participants = { [pk] = { role = "debit", deltas = { [id] = -n } } },
		sink = { authority = "upgrade", amounts = { [id] = n } },
	}
end

local function transferTerms(
	now: number,
	deadline: number,
	from: string,
	to: string,
	id: string,
	n: number
): any
	return {
		SchemaVersion = 1,
		kind = "d",
		createdAt = now,
		deadline = deadline,
		participants = {
			[from] = { role = "debit", deltas = { [id] = -n } },
			[to] = { role = "credit", deltas = { [id] = n } },
		},
	}
end

local function escrowTerms(now: number, deadline: number, pk: string, id: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "c",
		createdAt = now,
		deadline = deadline,
		participants = { [pk] = { role = "escrow", deltas = {}, reserve = { [id] = n } } },
	}
end

local function atomicArgs(txId: string, terms: any, value: any, now: number, config: any): any
	return {
		txId = txId,
		participantKey = "p1",
		terms = terms,
		expectedRevision = value.revision,
		epoch = 1,
		heldEpoch = 1,
		now = now,
		config = config,
	}
end

local function reserveArgs(txId: string, pk: string, terms: any, now: number, config: any): any
	return {
		txId = txId,
		participantKey = pk,
		terms = terms,
		epoch = 1,
		heldEpoch = 1,
		now = now,
		config = config,
	}
end

local function resolveArgs(
	txId: string,
	pk: string,
	decision: string,
	terms: any,
	now: number,
	config: any
): any
	return {
		txId = txId,
		participantKey = pk,
		decision = decision,
		terms = terms,
		epoch = 1,
		heldEpoch = 1,
		now = now,
		config = config,
	}
end

local function assertValid(s: any, section: any, now: number?, config: any, label: string)
	local res = s.core.checkSection(section, now, config)
	assert(
		type(res) == "table" and res.ok == true,
		label
			.. ": checkSection refused a writer's section: "
			.. tostring(res.reason)
			.. " "
			.. tostring(res.list)
			.. "["
			.. tostring(res.index)
			.. "]."
			.. tostring(res.field)
	)
end

-- A valid section with every list and record shape, produced by the core's own writers.
local function richSection(s: any): (any, any)
	local core = s.core
	local config = cfg(s, nil)
	local rng = newRng(5)
	local section, value = core.newSection(), core.newValue({ Wood = 50, sword = 1 }, 0)
	local a = core.applyAtomic(
		section,
		value,
		atomicArgs(txAt(s, T0, rng), mintTerms(T0, "p1", "Wood", 2), value, T0, config)
	)
	assert(a.ok, "rich: apply")
	section, value = a.section, a.value
	local dId = txAt(s, T0, rng)
	local dTerms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 3)
	local r = core.reserve(section, value, reserveArgs(dId, "p1", dTerms, T0, config))
	assert(r.ok, "rich: reserve d")
	section, value = r.section, r.value
	local cId = txAt(s, T0, rng)
	local c = core.reserve(
		section,
		value,
		reserveArgs(cId, "p1", escrowTerms(T0, T0 + 600, "p1", "sword", 1), T0, config)
	)
	assert(c.ok, "rich: reserve c")
	section, value = c.section, c.value
	local rId = txAt(s, T0, rng)
	local rTerms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 1)
	local r2 = core.reserve(section, value, reserveArgs(rId, "p1", rTerms, T0, config))
	assert(r2.ok, "rich: reserve 2")
	local settled =
		core.resolvePending(r2.section, r2.value, resolveArgs(rId, "p1", "release", rTerms, T0 + 1, config))
	assert(settled.ok, "rich: release")
	section, value = settled.section, settled.value
	local rec = core.applyReceipt(section, value, {
		purchaseKey = "purchase-1",
		grant = { potion = 1 },
		epoch = 1,
		heldEpoch = 1,
		now = T0 + 2,
		config = config,
	})
	assert(rec.ok, "rich: receipt")
	assertValid(s, rec.section, T0 + 2, config, "rich section")
	return deepCopy(rec.section), config
end

-- Random garbage for the never-throws fuzz: scalars of every type, NaN/inf, long strings,
-- functions, nested tables, tables with metatables whose metamethods raise.
local function garbage(rng: (number) -> number, depth: number): any
	local pick = rng(14)
	if pick == 1 then
		return nil
	elseif pick == 2 then
		return 0 / 0
	elseif pick == 3 then
		return if rng(2) == 1 then math.huge else -math.huge
	elseif pick == 4 then
		return rng(1000) - 500 + (if rng(3) == 1 then 0.5 else 0)
	elseif pick == 5 then
		return string.rep("x", rng(80))
	elseif pick == 6 then
		return rng(2) == 1
	elseif pick == 7 then
		return function()
			error("garbage function called")
		end
	elseif pick == 8 then
		return setmetatable({}, {
			__index = function()
				error("__index raised")
			end,
			__len = function()
				error("__len raised")
			end,
		})
	elseif pick == 9 then
		return 2 ^ 60
	elseif depth <= 0 then
		return "leaf"
	end
	local t: { [any]: any } = {}
	local n = rng(6)
	for i = 1, n do
		local keyPick = rng(5)
		local key: any
		if keyPick == 1 then
			key = i
		elseif keyPick == 2 then
			key = ({ "SchemaVersion", "applied", "pending", "receipts", "opKey", "txId", "at", "epoch" })[rng(
				8
			)]
		elseif keyPick == 3 then
			key = i + 0.5
		elseif keyPick == 4 then
			key = rng(40)
		else
			key = "k" .. rng(9)
		end
		t[key] = garbage(rng, depth - 1)
	end
	return t
end

local cases: { Case } = {
	{
		name = "TX-29/H1 [spec 5.2, 7.2] INV-04 admission prunes applied records older than H + 2S before applied-full; list bounded without compact",
		run = function(s)
			local core = s.core
			local config = cfg(s, { appliedLimit = 5, pendingLimit = 3 })
			local R = core.retentionSeconds(config)
			local rng = newRng(101)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			for i = 1, 5 do
				local res = core.applyAtomic(
					section,
					value,
					atomicArgs(txAt(s, T0, rng), mintTerms(T0, "p1", "Wood", 1), value, T0, config)
				)
				assert(res.ok, "apply " .. i)
				section, value = res.section, res.value
			end
			expectFail(
				core.applyAtomic(
					section,
					value,
					atomicArgs(
						txAt(s, T0 + R, rng),
						mintTerms(T0 + R, "p1", "Wood", 1),
						value,
						T0 + R,
						config
					)
				),
				"applied-full",
				"records exactly H + 2S old are still young (never dropped)"
			)
			local later = T0 + R + 1
			local res = core.applyAtomic(
				section,
				value,
				atomicArgs(txAt(s, later, rng), mintTerms(later, "p1", "Wood", 1), value, later, config)
			)
			assert(res.ok and #res.section.applied == 1, "expired records pruned in the admitting write")
			assert(#section.applied == 5, "input section not mutated")
			-- reserve prunes the same way
			local dId = txAt(s, later, rng)
			local r = core.reserve(
				section,
				value,
				reserveArgs(dId, "p1", transferTerms(later, later + 60, "p1", "p2", "Wood", 1), later, config)
			)
			assert(
				r.ok and #r.section.applied == 0 and #r.section.pending == 1,
				"reserve prunes expired records"
			)
			-- Long clock span, many applies, NO compact: the list stays within the limit.
			section, value = core.newSection(), core.newValue({}, 0)
			local now = T0
			local maxSeen = 0
			for step = 1, 300 do
				now += if step % 7 == 0 then R + 1 else 1 + rng(4000)
				local id = txAt(s, now, rng)
				local applied = core.applyAtomic(
					section,
					value,
					atomicArgs(id, mintTerms(now, "p1", "Gold", 1), value, now, config)
				)
				if applied.ok then
					section, value = applied.section, applied.value
				else
					assert(
						applied.reason == "applied-full",
						"only applied-full may refuse: " .. tostring(applied.reason)
					)
				end
				maxSeen = math.max(maxSeen, #section.applied)
				assert(#section.applied + #section.pending <= config.appliedLimit, "bounded at step " .. step)
				assertValid(s, section, now, config, "long span step " .. step)
			end
			assert(maxSeen <= 5 and value.counts.Gold > 50, "many applies, list never above the limit")
		end,
	},
	{
		name = "TX-07/H1 [spec 3.4, 6.3, 7.2] INV-04 a pruned op key: stale-tx on applyAtomic/reserve only; settle/resolve answer no-pending-entry and apply nothing",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local R = core.retentionSeconds(config)
			local rng = newRng(103)
			local txId = txAt(s, T0, rng)
			local terms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 3)
			local r = core.reserve(
				core.newSection(),
				core.newValue({ Wood = 10 }, 0),
				reserveArgs(txId, "p1", terms, T0, config)
			)
			assert(r.ok, "reserved")
			local applied = core.resolvePending(
				r.section,
				r.value,
				resolveArgs(txId, "p1", "apply", terms, T0 + 10, config)
			)
			assert(
				applied.ok and core.isRecorded(applied.section, txId .. ":p1:apply"),
				"applied with op record"
			)
			-- Another admission much later prunes the op record (no compact call).
			local later = T0 + 10 + R + 1
			local other = core.applyAtomic(
				applied.section,
				applied.value,
				atomicArgs(
					txAt(s, later, rng),
					mintTerms(later, "p1", "Gold", 1),
					applied.value,
					later,
					config
				)
			)
			assert(
				other.ok and not core.isRecorded(other.section, txId .. ":p1:apply"),
				"op record pruned by H1"
			)
			local section, value = other.section, other.value
			local before = snapshot({ section, value })
			expectFail(
				core.reserve(section, value, reserveArgs(txId, "p1", terms, later, config)),
				"stale-tx",
				"reserve: age rule"
			)
			local aTerms = mintTerms(T0, "p1", "Wood", 3)
			expectFail(
				core.applyAtomic(section, value, atomicArgs(txId, aTerms, value, later, config)),
				"stale-tx",
				"applyAtomic: age rule"
			)
			for _, decision in ipairs({ "apply", "release" }) do
				expectFail(
					core.resolvePending(
						section,
						value,
						resolveArgs(txId, "p1", decision, terms, later, config)
					),
					"no-pending-entry",
					"resolvePending " .. decision .. ": never age-checked, nothing to resolve"
				)
			end
			expectFail(
				core.settlePending(section, value, {
					txId = txId,
					participantKey = "p1",
					step = "apply",
					termsHash = r.termsHash,
					epoch = 1,
					heldEpoch = 1,
					now = later,
				}),
				"no-pending-entry",
				"settlePending: entry and record gone"
			)
			assert(snapshot({ section, value }) == before and value.counts.Wood == 7, "nothing applied twice")
		end,
	},
	{
		name = "H2 [spec 3.5, 5.2, 7.2] FM-18 makeConfig hard-caps every size-driving value; exact ceilings accepted",
		run = function(s)
			local core = s.core
			local ceilings = {
				pendingLimit = core.STRUCT_MAX_PENDING,
				appliedLimit = core.STRUCT_MAX_APPLIED,
				receiptLimit = core.STRUCT_MAX_RECEIPTS,
				maxDeltaLines = core.MAX_DELTA_LINES_CEILING,
				maxTermsChars = core.MAX_TERMS_CHARS_CEILING,
				maxDepth = core.MAX_DEPTH_CEILING,
				maxPurchaseKeyLength = core.MAX_PURCHASE_KEY_CEILING,
			}
			assert(
				core.MAX_DELTA_LINES_CEILING == 16 and core.MAX_TERMS_HASH_LENGTH == 64,
				"spec 3.5 / 5.2 bounds"
			)
			for key, ceiling in pairs(ceilings) do
				assert(core.makeConfig({ [key] = ceiling }).ok, key .. " at its ceiling accepted")
				local over = core.makeConfig({ [key] = ceiling + 1 })
				expectFail(over, "invalid-config", key .. " above its ceiling")
				assert(over.key == key, "named key " .. key)
				expectFail(core.makeConfig({ [key] = 0 / 0 }), "invalid-config", key .. " NaN")
				expectFail(core.makeConfig({ [key] = math.huge }), "invalid-config", key .. " inf")
				expectFail(core.makeConfig({ [key] = "8" }), "invalid-config", key .. " string")
			end
			local d = core.DEFAULTS
			assert(
				d.pendingLimit <= core.STRUCT_MAX_PENDING
					and d.appliedLimit <= core.STRUCT_MAX_APPLIED
					and d.receiptLimit <= core.STRUCT_MAX_RECEIPTS,
				"defaults within the structural ceilings"
			)
		end,
	},
	{
		name = "H2 [spec 3.5, 7.2] INV-04 terms hash guarded: non-string, empty, over 64 chars refused (invalid-hash); a throwing hash is caught (hash-failed); nothing changes",
		run = function(s)
			local core = s.core
			local rng = newRng(107)
			local bad: { [string]: any } = {
				long = function(_t: string): any
					return string.rep("a", 65)
				end,
				empty = function(_t: string): any
					return ""
				end,
				number = function(_t: string): any
					return 42
				end,
				none = function(_t: string): any
					return nil
				end,
			}
			for label, fn in pairs(bad) do
				local config = cfg(s, { hash = fn })
				local terms = mintTerms(T0, "p1", "Wood", 1)
				expectFail(core.validateTerms(terms, config), "invalid-hash", "validateTerms " .. label)
				expectFail(core.termsHash(terms, config), "invalid-hash", "termsHash " .. label)
				local section, value = core.newSection(), core.newValue({ Wood = 5 }, 0)
				local before = snapshot({ section, value })
				expectFail(
					core.applyAtomic(section, value, atomicArgs(txAt(s, T0, rng), terms, value, T0, config)),
					"invalid-hash",
					"applyAtomic " .. label
				)
				expectFail(
					core.reserve(
						section,
						value,
						reserveArgs(
							txAt(s, T0, rng),
							"p1",
							transferTerms(T0, T0 + 60, "p1", "p2", "Wood", 1),
							T0,
							config
						)
					),
					"invalid-hash",
					"reserve " .. label
				)
				assert(snapshot({ section, value }) == before, "no change " .. label)
			end
			local throwing = cfg(s, {
				hash = function(_t: string): string
					error("hash exploded")
				end,
			})
			expectFail(
				core.validateTerms(mintTerms(T0, "p1", "Wood", 1), throwing),
				"hash-failed",
				"throwing hash"
			)
			local exact = cfg(s, {
				hash = function(_t: string): string
					return string.rep("f", 64)
				end,
			})
			assert(core.validateTerms(mintTerms(T0, "p1", "Wood", 1), exact).ok, "64 chars accepted")
		end,
	},
	{
		name = "H2 [spec 7.2] config registry: only nil or a makeConfig result is accepted; raw tables refused everywhere (invalid-config), helpers return nil",
		run = function(s)
			local core = s.core
			local made = cfg(s, nil)
			local raw = table.clone(made)
			assert(core.isConfig(made) and core.isConfig(nil), "made and nil accepted")
			assert(
				not core.isConfig(raw) and not core.isConfig(core.DEFAULTS) and not core.isConfig("x"),
				"raw refused"
			)
			local rng = newRng(109)
			local txId = txAt(s, T0, rng)
			local section, value = core.newSection(), core.newValue({ Wood = 5 }, 0)
			local terms = transferTerms(T0, T0 + 60, "p1", "p2", "Wood", 1)
			for _, bogus in ipairs({ raw, core.DEFAULTS, { horizonSeconds = 1 } } :: { any }) do
				expectFail(
					core.applyAtomic(
						section,
						value,
						atomicArgs(txId, mintTerms(T0, "p1", "Wood", 1), value, T0, bogus)
					),
					"invalid-config",
					"applyAtomic"
				)
				expectFail(
					core.reserve(section, value, reserveArgs(txId, "p1", terms, T0, bogus)),
					"invalid-config",
					"reserve"
				)
				expectFail(
					core.resolvePending(section, value, resolveArgs(txId, "p1", "apply", terms, T0, bogus)),
					"invalid-config",
					"resolvePending"
				)
				local receipt = core.applyReceipt(section, value, {
					purchaseKey = "x",
					grant = { potion = 1 },
					epoch = 1,
					heldEpoch = 1,
					now = T0,
					config = bogus,
				})
				expectFail(receipt, "invalid-config", "applyReceipt")
				assert(receipt.answer == "NotProcessedYet", "receipt fails closed")
				expectFail(core.compact(section, T0, bogus), "invalid-config", "compact")
				expectFail(core.checkFresh(txId, T0, bogus), "invalid-config", "checkFresh")
				expectFail(core.validateTerms(terms, bogus), "invalid-config", "validateTerms")
				expectFail(core.canonicalize({ a = 1 }, bogus), "invalid-config", "canonicalize")
				expectFail(core.termsHash({ a = 1 }, bogus), "invalid-config", "termsHash")
				expectFail(core.checkSection(section, T0, bogus), "invalid-config", "checkSection")
				expectFail(
					core.checkSection(section, nil, bogus),
					"invalid-config",
					"checkSection without clock"
				)
				assert(core.retentionSeconds(bogus) == nil, "retentionSeconds nil")
				assert(core.deadlineCap(T0, bogus) == nil, "deadlineCap nil")
				assert(core.youngAppliedCount(section, T0, bogus) == nil, "youngAppliedCount nil")
			end
			assert(
				core.deadlineCap(0 / 0, made) == nil and core.youngAppliedCount(section, 0 / 0, made) == nil,
				"bad clock -> nil"
			)
		end,
	},
	{
		name = "H3 [spec 5.2, 7.2] FM-18 structural ceilings: worst-case records fit the documented sizes; the ceilings fit one quarter of the 4,194,304-char value",
		run = function(s)
			local core = s.core
			local function str(n: number): number
				return 6 * n + 2
			end
			local NUM = 24
			local applied = 40 + (51 + 3 + str(64) + NUM + NUM) + 6 + 1
			local reserved = 16 * (str(64) + 1 + NUM) + 15 + 2
			local pending = 71 + (33 + 3 + str(64) + 13 + reserved + NUM + NUM + 10) + 9 + 1
			local receipt = 27 + (str(core.MAX_PURCHASE_KEY_CEILING) + NUM + NUM) + 4 + 1
			assert(applied == core.APPLIED_RECORD_MAX_CHARS, "applied arithmetic " .. applied)
			assert(pending == core.PENDING_ENTRY_MAX_CHARS, "pending arithmetic " .. pending)
			assert(receipt == core.RECEIPT_RECORD_MAX_CHARS, "receipt arithmetic " .. receipt)
			local total = core.STRUCT_MAX_APPLIED * applied
				+ core.STRUCT_MAX_PENDING * pending
				+ core.STRUCT_MAX_RECEIPTS * receipt
				+ core.SECTION_FRAME_MAX_CHARS
			assert(total == 880240, "total " .. total)
			assert(
				core.SECTION_SHARE_CHARS * 4 == core.VALUE_LIMIT_CHARS and total <= core.SECTION_SHARE_CHARS,
				"within the share"
			)
			-- Encoded worst-case records (Lune JSON; Roblox's encoder may format numbers
			-- differently, which the 24-char number allowance covers).
			local ctl = string.rep("\1", 64)
			local rng = newRng(113)
			local txId = txAt(s, 36 ^ 7 - 1, rng)
			local worstApplied = {
				opKey = txId .. ":abcdefgh:zzzzzzzz",
				kind = "a",
				termsHash = ctl,
				at = -(2 ^ 52),
				epoch = -(2 ^ 52),
			}
			local map = {}
			for i = 1, 16 do
				map[string.rep("\1", 62) .. string.format("%02d", i)] = 1000000000
			end
			local worstPending = {
				txId = txId,
				kind = "d",
				termsHash = ctl,
				role = "mint-target",
				reserved = map,
				deadline = 2 ^ 52,
				epoch = -(2 ^ 52),
				state = "PREPARED",
			}
			local worstReceipt = {
				purchaseKey = string.rep("\1", core.MAX_PURCHASE_KEY_CEILING),
				at = -(2 ^ 52),
				epoch = -(2 ^ 52),
			}
			assertValid(
				s,
				{ SchemaVersion = 1, applied = { worstApplied }, pending = {}, receipts = { worstReceipt } },
				nil,
				nil,
				"worst records are valid"
			)
			assertValid(
				s,
				{ SchemaVersion = 1, applied = {}, pending = { worstPending }, receipts = {} },
				nil,
				nil,
				"worst pending valid"
			)
			assert(
				#s.encodeJson(worstApplied) + 1 <= applied,
				"applied encoded " .. #s.encodeJson(worstApplied)
			)
			assert(
				#s.encodeJson(worstPending) + 1 <= pending,
				"pending encoded " .. #s.encodeJson(worstPending)
			)
			assert(
				#s.encodeJson(worstReceipt) + 1 <= receipt,
				"receipt encoded " .. #s.encodeJson(worstReceipt)
			)
		end,
	},
	{
		name = "checkSection [spec 5.2, 7.2] round trip: every section from reserve, applyAtomic, settlePending, resolvePending, applyReceipt, compact passes (seeded, long spans, lowered limits)",
		run = function(s)
			local core = s.core
			local configs = {
				cfg(s, nil),
				cfg(s, {
					appliedLimit = 6,
					pendingLimit = 2,
					receiptLimit = 3,
					horizonSeconds = 7200,
					skewSeconds = 60,
					marginSeconds = 600,
				}),
				cfg(s, {
					appliedLimit = 3,
					pendingLimit = 1,
					receiptLimit = 1,
					horizonSeconds = 1000,
					skewSeconds = 10,
					marginSeconds = 100,
					receiptRetentionSeconds = 500,
				}),
			}
			local writes: { [string]: number } = {}
			for seed = 1, 60 do
				local rng = newRng(seed * 7919)
				local config = configs[1 + seed % #configs]
				local R = core.retentionSeconds(config)
				local now = T0
				local section, value =
					core.newSection(), core.newValue({ Wood = 200, Stone = 200, sword = 3 }, 0)
				local open: { any } = {}
				local function accept(res: any, label: string): boolean
					if not res.ok or res.replayed then
						return false
					end
					section = res.section
					if res.value ~= nil then
						value = res.value
					end
					writes[label] = (writes[label] or 0) + 1
					assertValid(s, section, now, config, "seed " .. seed .. " " .. label)
					assertValid(s, section, nil, nil, "seed " .. seed .. " " .. label .. " (no clock)")
					assert(
						#section.applied + #section.pending <= config.appliedLimit,
						"applied + pending within the limit"
					)
					assert(
						#section.pending <= config.pendingLimit and #section.receipts <= config.receiptLimit,
						"lists within limits"
					)
					return true
				end
				for _ = 1, 120 do
					local op = rng(10)
					if op == 1 or op == 2 then
						local id = txAt(s, now, rng)
						local terms = if op == 1
							then mintTerms(now, "p1", "Wood", rng(5))
							else sinkTerms(now, "p1", "Wood", rng(3))
						accept(
							core.applyAtomic(section, value, atomicArgs(id, terms, value, now, config)),
							"applyAtomic"
						)
					elseif op == 3 or op == 4 then
						local id = txAt(s, now, rng)
						local deadline = now + 60
						local terms = if op == 3
							then transferTerms(
								now,
								deadline,
								"p1",
								"p2",
								if rng(2) == 1 then "Wood" else "Stone",
								rng(4)
							)
							else transferTerms(now, deadline, "p2", "p1", "Stone", rng(4))
						if rng(4) == 1 then
							terms = escrowTerms(now, deadline, "p1", "sword", 1)
						end
						if
							accept(
								core.reserve(section, value, reserveArgs(id, "p1", terms, now, config)),
								"reserve"
							)
						then
							table.insert(open, { txId = id, terms = terms })
						end
					elseif op == 5 and #open > 0 then
						local index = rng(#open)
						local t = open[index]
						local decision = if rng(2) == 1 then "apply" else "release"
						if t.terms.kind == "c" then
							local entry = core.findPending(section, t.txId)
							if entry then
								local res = core.settlePending(section, value, {
									txId = t.txId,
									participantKey = "p1",
									step = ({ "payout", "death", "timeout", "cancel" })[rng(4)],
									termsHash = entry.termsHash,
									returned = if rng(2) == 1 then table.clone(entry.reserved) else {},
									credit = if rng(2) == 1 then { gem = rng(3) } else {},
									epoch = 1,
									heldEpoch = 1,
									now = now,
								})
								if accept(res, "settlePending") then
									table.remove(open, index)
								end
							end
						elseif
							accept(
								core.resolvePending(
									section,
									value,
									resolveArgs(t.txId, "p1", decision, t.terms, now, config)
								),
								"resolvePending"
							)
						then
							table.remove(open, index)
						end
					elseif op == 6 then
						accept(
							core.applyReceipt(section, value, {
								purchaseKey = "pk-" .. seed .. "-" .. rng(40),
								grant = { potion = 1 },
								epoch = 1,
								heldEpoch = 1,
								now = now,
								config = config,
							}),
							"applyReceipt"
						)
					elseif op == 7 and rng(3) == 1 then
						accept(core.compact(section, now, config), "compact")
					elseif op == 8 then
						now += if rng(5) == 1 then R + rng(R) else rng(300)
					end
				end
			end
			for _, label in ipairs({
				"applyAtomic",
				"reserve",
				"settlePending",
				"resolvePending",
				"applyReceipt",
				"compact",
			}) do
				assert(
					(writes[label] or 0) > 20,
					"writer exercised: " .. label .. " " .. tostring(writes[label])
				)
			end
			-- The (c) fixture's terminal writes (payout, death, timeout, cancel) on the core.
			local F = s.makeFixtures(core)
			for _, path in ipairs({ "payout", "death", "timeout", "cancel" }) do
				local config = cfg(s, nil)
				local p = F.newProfile({ sword = 1, potion = 2 }, config)
				local deployed = F.deploy(p, {
					now = T0,
					rng = newRng(3),
					escrow = { sword = 1, potion = 2 },
					lifetimeSeconds = 600,
					mode = "hardcore",
					carried = { potion = true },
					afterIssue3 = true,
				})
				assert(deployed.ok, "deploy")
				assertValid(s, F.read(p).section, T0, config, "deploy " .. path)
				local run = deployed.run
				local res
				if path == "payout" then
					res = F.payout(p, run, { gem = 2 }, T0 + 700)
				elseif path == "death" then
					res = F.death(p, run, T0 + 700)
				elseif path == "timeout" then
					res = F.timeout(p, run, T0 + 700)
				else
					res = F.cancelDeploy(p, run, T0 + 700)
				end
				assert(res.accepted, path)
				F.confirm(p, run)
				assertValid(s, F.read(p).section, T0 + 700, config, "fixture " .. path)
			end
		end,
	},
	{
		name = "checkSection [spec 5.2, 7.2] FM-12 FM-18 mutation probes: every corrupt class is refused with its reason",
		run = function(s)
			local core = s.core
			local base, config = richSection(s)
			local probes: { any } = {}
			local function probe(label: string, reason: string, edit: (any) -> any)
				table.insert(probes, { label, reason, edit } :: { any })
			end
			local function setRec(list: string, field: string, v: any): (any) -> any
				return function(sec: any): any
					sec[list][1][field] = v
					return sec
				end
			end
			probe("missing section", "missing-section", function(_sec: any): any
				return nil
			end)
			probe("string section", "malformed-section", function(_sec: any): any
				return "section"
			end)
			probe("metatable section", "malformed-section", function(sec: any): any
				return setmetatable(sec, {})
			end)
			probe("wrong SchemaVersion", "schema-version", function(sec: any): any
				sec.SchemaVersion = 2
				return sec
			end)
			probe("missing SchemaVersion", "schema-version", function(sec: any): any
				sec.SchemaVersion = nil
				return sec
			end)
			probe("extra section field", "unknown-field", function(sec: any): any
				sec.extra = {}
				return sec
			end)
			probe("list not a table", "malformed-list", function(sec: any): any
				sec.applied = "x"
				return sec
			end)
			probe("missing list", "malformed-list", function(sec: any): any
				sec.receipts = nil
				return sec
			end)
			probe("sparse list", "sparse-list", function(sec: any): any
				sec.pending[4] = sec.pending[1]
				return sec
			end)
			probe("hole at 1", "sparse-list", function(sec: any): any
				sec.applied[3] = sec.applied[1]
				sec.applied[1] = nil
				return sec
			end)
			probe("string-keyed list", "non-integer-key", function(sec: any): any
				sec.receipts.first = sec.receipts[1]
				return sec
			end)
			probe("fractional key", "non-integer-key", function(sec: any): any
				sec.applied[1.5] = sec.applied[1]
				return sec
			end)
			probe("non-table element", "malformed-record", function(sec: any): any
				sec.applied[1] = "op"
				return sec
			end)
			probe("element with metatable", "malformed-record", function(sec: any): any
				setmetatable(sec.pending[1], {})
				return sec
			end)
			probe("non-string opKey", "malformed-record", setRec("applied", "opKey", 12))
			probe("malformed opKey", "malformed-record", setRec("applied", "opKey", "v1.abc:p1:apply"))
			probe("uppercase step", "malformed-record", function(sec: any): any
				sec.applied[1].opKey = string.sub(sec.applied[1].opKey, 1, 32) .. "p1:Apply"
				return sec
			end)
			probe("non-string txId", "malformed-record", setRec("pending", "txId", 7))
			probe("non-string purchaseKey", "malformed-record", setRec("receipts", "purchaseKey", false))
			probe(
				"oversized purchaseKey",
				"malformed-record",
				setRec("receipts", "purchaseKey", string.rep("k", 129))
			)
			probe("missing field", "malformed-record", setRec("applied", "epoch", nil))
			probe("extra field", "malformed-record", setRec("applied", "note", "x"))
			for _, list in ipairs({ "applied", "receipts" }) do
				for label, v in
					pairs({
						NaN = 0 / 0,
						inf = math.huge,
						ninf = -math.huge,
						str = "1",
						frac = 1.5,
						big = 2 ^ 53,
					} :: { [string]: any })
				do
					probe(list .. ".at " .. label, "malformed-record", setRec(list, "at", v))
					probe(list .. ".epoch " .. label, "malformed-record", setRec(list, "epoch", v))
				end
			end
			for label, v in
				pairs(
					{ NaN = 0 / 0, inf = math.huge, str = "100", negative = -1, frac = 1.5, none = false } :: { [string]: any }
				)
			do
				probe("pending.deadline " .. label, "malformed-record", setRec("pending", "deadline", v))
				if label ~= "negative" then
					probe("pending.epoch " .. label, "malformed-record", setRec("pending", "epoch", v))
				end
			end
			probe("pending.deadline nil", "malformed-record", setRec("pending", "deadline", nil))
			probe("applied kind b", "malformed-record", setRec("applied", "kind", "b"))
			probe("pending kind a", "malformed-record", setRec("pending", "kind", "a"))
			probe("pending role", "malformed-record", setRec("pending", "role", "thief"))
			probe(
				"pending state IN_DOUBT (no core writer)",
				"malformed-record",
				setRec("pending", "state", "IN_DOUBT")
			)
			probe("pending state lowercase", "malformed-record", setRec("pending", "state", "prepared"))
			probe(
				"termsHash 65 chars",
				"malformed-record",
				setRec("applied", "termsHash", string.rep("a", 65))
			)
			probe("termsHash empty", "malformed-record", setRec("pending", "termsHash", ""))
			probe("termsHash number", "malformed-record", setRec("pending", "termsHash", 5))
			local many = {}
			for i = 1, 17 do
				many["id" .. i] = 1
			end
			probe("reserved 17 lines", "malformed-record", setRec("pending", "reserved", many))
			probe("reserved zero", "malformed-record", setRec("pending", "reserved", { Wood = 0 }))
			probe(
				"reserved over 1e9",
				"malformed-record",
				setRec("pending", "reserved", { Wood = 1000000001 })
			)
			probe("reserved NaN", "malformed-record", setRec("pending", "reserved", { Wood = 0 / 0 }))
			probe("reserved numeric key", "malformed-record", setRec("pending", "reserved", { [1] = 2 }))
			probe(
				"reserved long key",
				"malformed-record",
				setRec("pending", "reserved", { [string.rep("w", 65)] = 2 })
			)
			probe("reserved not a table", "malformed-record", setRec("pending", "reserved", "Wood"))
			probe("duplicate opKey", "duplicate-key", function(sec: any): any
				table.insert(sec.applied, table.clone(sec.applied[1]))
				return sec
			end)
			probe("duplicate pending txId", "duplicate-key", function(sec: any): any
				table.insert(sec.pending, table.clone(sec.pending[1]))
				return sec
			end)
			probe("duplicate purchaseKey", "duplicate-key", function(sec: any): any
				local copy: any = table.clone(sec.receipts[1])
				copy.at += 1
				table.insert(sec.receipts, copy)
				return sec
			end)
			probe(
				"pending with applied record (would re-apply)",
				"pending-already-applied",
				function(sec: any): any
					local entry = sec.pending[1]
					table.insert(sec.applied, {
						opKey = entry.txId .. ":p1:apply",
						kind = "d",
						termsHash = entry.termsHash,
						at = T0,
						epoch = 1,
					})
					return sec
				end
			)
			probe("over structural cap: pending", "over-structural-cap", function(sec: any): any
				for i = 1, core.STRUCT_MAX_PENDING + 1 do
					sec.pending[i] = sec.pending[1]
				end
				return sec
			end)
			probe("over structural cap: receipts", "over-structural-cap", function(sec: any): any
				for i = 1, core.STRUCT_MAX_RECEIPTS + 1 do
					sec.receipts[i] = sec.receipts[1]
				end
				return sec
			end)
			probe("over structural cap: applied + pending", "over-structural-cap", function(sec: any): any
				for i = 1, core.STRUCT_MAX_APPLIED - 1 do
					sec.applied[i] = sec.applied[1]
				end
				return sec
			end)
			probe(
				"record from the future",
				"record-from-future",
				setRec("applied", "at", T0 + 2 + config.skewSeconds + 1)
			)
			for _, p in ipairs(probes) do
				local label, reason, edit = p[1], p[2], p[3]
				local mutated = edit(deepCopy(base))
				local ok, res = pcall(core.checkSection, mutated, T0 + 2, config)
				assert(ok, label .. ": checkSection threw " .. tostring(res))
				expectFail(res, reason, label)
			end
			assert(#probes >= 60, "probe count " .. #probes)
			expectFail(core.checkSection(base, 0 / 0, config), "invalid-clock", "NaN clock")
			expectFail(core.checkSection(base, "now", config), "invalid-clock", "string clock")
			assertValid(s, base, T0 + 2, config, "base unchanged")
			-- A future record is only checked when a clock is given.
			local future = deepCopy(base)
			future.applied[1].at = T0 + 999999
			assertValid(s, future, nil, nil, "no clock, no future check")
		end,
	},
	{
		name = "checkSection [spec 7.2] FM-12 never throws: 3000 seeded garbage inputs, hostile metatables, huge lists; internal-error never reached",
		run = function(s)
			local core = s.core
			local reasons: { [string]: number } = {}
			for seed = 1, 3000 do
				local rng = newRng(seed)
				local input: any
				if seed % 3 == 0 then
					input = {
						SchemaVersion = if rng(4) == 1 then garbage(rng, 1) else 1,
						applied = garbage(rng, 3),
						pending = garbage(rng, 3),
						receipts = garbage(rng, 3),
					}
				else
					input = garbage(rng, 4)
				end
				local clock: any = if seed % 5 == 0 then garbage(rng, 0) else T0
				local ok, res = pcall(core.checkSection, input, clock, nil)
				assert(ok, "seed " .. seed .. " threw " .. tostring(res))
				assert(type(res) == "table" and type(res.ok) == "boolean", "seed " .. seed .. " result shape")
				assert(res.reason ~= "internal-error", "seed " .. seed .. " reached the defensive pcall")
				if not res.ok then
					reasons[res.reason] = (reasons[res.reason] or 0) + 1
				end
			end
			assert(
				(reasons["missing-section"] or 0) > 0
					and (reasons["malformed-record"] or reasons["malformed-list"] or 0) > 0,
				"classes hit"
			)
			-- A huge list stops at the cap (bounded walk), not after walking it.
			local huge = {}
			for i = 1, 100000 do
				huge[i] = 1
			end
			expectFail(
				core.checkSection({ SchemaVersion = 1, applied = huge, pending = {}, receipts = {} }),
				"over-structural-cap",
				"huge list"
			)
			local hostile = setmetatable({}, {
				__index = function()
					error("boom")
				end,
				__iter = function()
					error("boom")
				end,
			})
			for _, where in ipairs({ "applied", "pending", "receipts" }) do
				local sec: any = { SchemaVersion = 1, applied = {}, pending = {}, receipts = {} }
				sec[where] = hostile
				local ok, res = pcall(core.checkSection, sec, T0, nil)
				assert(ok and res.ok == false and res.reason ~= "internal-error", "hostile " .. where)
			end
		end,
	},
	{
		name = "checkSection [spec 3.4, 7.2] finding: reserve guards per participantKey, checkSection per txId; a second participant key on one profile is refused (fail closed)",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(127)
			local txId = txAt(s, T0, rng)
			local value = core.newValue({ Wood = 10 }, 0)
			local terms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 1)
			local r = core.reserve(core.newSection(), value, reserveArgs(txId, "p1", terms, T0, config))
			local a =
				core.resolvePending(r.section, r.value, resolveArgs(txId, "p1", "apply", terms, T0, config))
			assert(a.ok, "p1 applied")
			local again = core.reserve(a.section, a.value, reserveArgs(txId, "p2", terms, T0, config))
			assert(
				again.ok,
				"the core still accepts the same txId under another participant key (finding, spec 7.2)"
			)
			expectFail(
				core.checkSection(again.section, T0, config),
				"pending-already-applied",
				"checkSection refuses that section"
			)
		end,
	},
}

return cases
