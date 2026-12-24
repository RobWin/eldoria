--!strict
--[[
	Eldoria - TransactionReconciler (pure PLAN generator, UNWIRED; issue #12, T05 preparation).

	Source of truth: docs/evaluation/TRANSACTION-SPEC.md (cited as "spec <section>"; status and
	findings in spec 7.2). This module only PLANS: it reads an injected snapshot and returns a list
	of actions for an executor that does not exist yet (T04 adapter / T05 wiring). It never writes,
	never yields, uses no engine service, no clock and no random source of its own, and requires
	nothing: the transaction core is passed in as `core` (dependency injection), the clock as
	`input.now`, the jitter source as `input.rng` (`rng(n)` -> integer 1..n), every read result as
	data. Nothing in src/ calls this module.

	plan(core, input, state?) -> {
	  ok, reason?, actions = { Action }, statuses = { { key, status } }, reports = { Report },
	  droppedReports = int, deferred = { key }, state = State }
	Same inputs (including the rng sequence and `state`) -> same plan. Inputs are never mutated;
	the returned `state` is a fresh table (retry state is in memory, per session: start every
	session with `state = nil`, which resets every counter).

	input = {
	  now = int,                         -- injected clock (seconds)
	  rng = (n) -> int,                  -- jitter source
	  epoch = int, heldEpoch = int,      -- writer epoch and the epoch of the held session
	  config = reconciler config?,       -- from makeConfig; nil = DEFAULTS
	  coreConfig = core config?,         -- from core.makeConfig; nil = core DEFAULTS
	  read = { fresh = bool, ok = bool, section = Tx section?,
	           failure = { class = "retryable" | "non-retryable" | "budget-exhausted"
	                     | "shutdown" | "outage" }? },
	  descriptors = { Descriptor }?,     -- NON-persisted in-memory acceptances of this session
	  commitPoint = { [txId] = Lookup }?, -- kind (d) commit-point reads (fixture level)
	}
	Descriptor (one of):
	  { kind = "a", opKey, state = "COMMITTING" | "IN_DOUBT", heldValue = held Tx section }
	  { kind = "b", purchaseKey, state = "COMMITTING" | "IN_DOUBT", heldValue = held Tx section }
	  { kind = "c", txId, participantKey, state = "PROPOSED" | "PREPARED" | "COMMITTING" | "IN_DOUBT",
	    runStarted = bool, opKey? (required for COMMITTING / IN_DOUBT: the accepted terminal),
	    heldValue? (held Tx section, required with opKey) }
	Lookup: { status = "found", state = "PREPARED" | "COMMITTED" | "ABORTED", terms?,
	          participantKey?, epoch? } | { status = "not-found" }
	        | { status = "read-failed", class = <failure class> }

	Rules (spec 4.2, 4.3, 6.2, 6.3, DFM INV-06/07/08, FM-02/04/07/18):
	  * checkSection FIRST on every section (the read and every held value). An invalid section, a
	    non-fresh read, a failed read or an ambiguous read makes every descriptor UNKNOWN and is
	    retried or reported stuck; it NEVER yields not-recorded, a release, an abort or an apply.
	  * Only a fresh, ok, checkSection-valid section that lacks the key means not-recorded
	    (core.isRecorded / core.hasReceipt).
	  * Actions map 1:1 to core calls or to the commit-point transform:
	      apply-entry      core.resolvePending(decision "apply"), terms from the commit-point read
	      release-entry    core.settlePending, returned = the entry's reserved amounts (full release):
	                       (d) record ABORTED, or (c) cancelled deploy after the deadline
	      abort-entry      commit-point abort transform (create-if-absent ABORTED), (d) only, after
	                       the deadline only (E8)
	      re-save-and-read re-save the unchanged held state, then an uncached read (E7, session held)
	      schedule-read-retry { at, target = "profile" | "commit-point" }
	      mark-stuck       { report }
	      stop-retrying    { reason } (E12 stale epoch, shutdown, non-retryable, budget used up)
	    There is NO drop-as-terminal: a pending entry disappears only by the core write that adds
	    its op record.
	  * Never a cancel before the deadline (E9 belongs to the coordinator/participant); kind (c)
	    after the deadline without a cancelled deploy is mark-stuck ([open] #3), never a release;
	    kind (c) after local acceptance is never aborted or compensated.
	  * The planner takes no ack and no outcome from an executor result (in particular not from a
	    core `no-pending-entry`): every decision comes from the reads in `input` (spec 6.3).
	  * The `fresh` flag is SELF-REPORTED by the injected read; proving an uncached read is the T04
	    adapter's job (remaining gap, spec 7.2).
]]

local Reconciler = {}

Reconciler.DEFAULTS = table.freeze({
	baseBackoffSeconds = 2, -- [open]
	maxBackoffSeconds = 300, -- [open] cap of one delay
	maxAttempts = 8, -- [open] retry budget per key per session
	workBudget = 16, -- [open] descriptors + pending entries planned per pass
	stuckAfterSeconds = 3600, -- [open] entry age (from the txId creation time) that is reported
	maxReports = 32, -- [open] report records per pass (the rest is counted)
})

local CEILINGS: { [string]: number } = {
	baseBackoffSeconds = 3600,
	maxBackoffSeconds = 86400,
	maxAttempts = 32,
	workBudget = 64,
	stuckAfterSeconds = 30 * 86400,
	maxReports = 128,
}

Reconciler.MAX_DESCRIPTORS = 64

-- Failure class -> policy (DFM INV-07/FM-18, INV-08/FM-02, INV-06/FM-07, FM-01/03/04). The
-- mapping details are [open] defaults.
Reconciler.CLASS_POLICY = table.freeze({
	retryable = "retry", -- FM-01, FM-03: bounded retry with backoff
	outage = "retry", -- FM-04: bounded retry with backoff, reported
	["budget-exhausted"] = "retry", -- FM-02, INV-08: never skipped silently, reported, retried later
	["non-retryable"] = "stop", -- FM-18, INV-07: no retry storm, alert, entry stays non-terminal
	shutdown = "stop", -- FM-07, INV-06: no new work, resolved at the next load
})
local REPORTED_CLASSES =
	{ outage = true, ["budget-exhausted"] = true, ["non-retryable"] = true, shutdown = true }

local MAX_EXACT = 2 ^ 52

local function isInt(value: any): boolean
	return type(value) == "number"
		and value == value
		and value > -math.huge
		and value < math.huge
		and math.floor(value) == value
		and math.abs(value) <= MAX_EXACT
end

local REGISTERED: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

function Reconciler.makeConfig(overrides: any): any
	if overrides ~= nil and type(overrides) ~= "table" then
		return { ok = false, reason = "invalid-config" }
	end
	local config: { [string]: any } = table.clone(Reconciler.DEFAULTS)
	for k, v in pairs(overrides or {}) do
		if Reconciler.DEFAULTS[k] == nil then
			return { ok = false, reason = "invalid-config", key = k }
		end
		config[k] = v
	end
	for key, ceiling in pairs(CEILINGS) do
		local v = config[key]
		if not isInt(v) or v < 1 or v > ceiling then
			return { ok = false, reason = "invalid-config", key = key }
		end
	end
	if config.maxBackoffSeconds < config.baseBackoffSeconds then
		return { ok = false, reason = "invalid-config", key = "maxBackoffSeconds" }
	end
	local frozen = table.freeze(config)
	REGISTERED[frozen] = true
	return { ok = true, config = frozen }
end

local DEFAULT_CONFIG = Reconciler.makeConfig(nil).config

local function configOf(config: any): any
	if config == nil then
		return DEFAULT_CONFIG
	end
	if type(config) == "table" and REGISTERED[config] == true then
		return config
	end
	return nil
end

-- Exponential backoff with jitter for the n-th attempt (n >= 1): d = min(cap, base * 2^(n-1)),
-- delay = min(cap, d + jitter) with jitter in 0..d-1 from rng(d). Monotonic: attempt n stays
-- below base * 2^n, the lower bound of attempt n + 1 (or both are the cap). Returns nil when the
-- rng breaks its contract.
local function backoff(attempt: number, cfg: any, rng: any): number?
	local d = math.min(cfg.maxBackoffSeconds, cfg.baseBackoffSeconds * 2 ^ (attempt - 1))
	if d >= cfg.maxBackoffSeconds then
		return cfg.maxBackoffSeconds
	end
	local ok, v = pcall(rng, d)
	if not ok or not isInt(v) or v < 1 or v > d then
		return nil
	end
	return math.min(cfg.maxBackoffSeconds, d + v - 1)
end
Reconciler.backoff = backoff

local REQUIRED_CORE = {
	"checkSection",
	"isRecorded",
	"hasReceipt",
	"parseTxId",
	"isValidTxId",
	"isValidKeyPart",
	"validateTerms",
	"isConfig",
	"findPending",
}

local function validCore(core: any): boolean
	if type(core) ~= "table" then
		return false
	end
	for _, name in ipairs(REQUIRED_CORE) do
		if type(core[name]) ~= "function" then
			return false
		end
	end
	return type(core.MAX_PURCHASE_KEY_CEILING) == "number" and type(core.TX_ID_LENGTH) == "number"
end

local DESCRIPTOR_STATES = {
	a = { COMMITTING = true, IN_DOUBT = true },
	b = { COMMITTING = true, IN_DOUBT = true },
	c = { PROPOSED = true, PREPARED = true, COMMITTING = true, IN_DOUBT = true },
}
local ACCEPTED = { COMMITTING = true, IN_DOUBT = true }
local LOOKUP_STATES = { PREPARED = true, COMMITTED = true, ABORTED = true }

local function copyMap(map: any): { [string]: number }
	return table.clone(map)
end

-- Injected tables are read only when they are plain (no metatable), so no metamethod can run.
local function plain(value: any): boolean
	return type(value) == "table" and getmetatable(value) == nil
end

local function planUnsafe(core: any, input: any, state: any): any
	local out: any = {
		ok = true,
		actions = {},
		statuses = {},
		reports = {},
		droppedReports = 0,
		deferred = {},
		state = { attempts = {}, nextAt = {}, stopped = {} },
	}
	local reportLimit = Reconciler.DEFAULTS.maxReports

	local function report(record: any)
		if #out.reports < reportLimit then
			table.insert(out.reports, record)
		else
			out.droppedReports += 1
		end
	end
	local function status(key: string, value: string)
		table.insert(out.statuses, { key = key, status = value })
	end
	local function action(record: any)
		table.insert(out.actions, record)
	end
	local function stuck(key: string, reason: string, extra: any?)
		local record: { [string]: any } = { key = key, reason = reason }
		if extra then
			for k, v in pairs(extra) do
				record[k] = v
			end
		end
		action({ type = "mark-stuck", key = key, report = record })
		report(record)
	end
	local function refuse(reason: string): any
		out.ok = false
		out.reason = reason
		stuck("plan", reason)
		return out
	end

	if not validCore(core) then
		return refuse("invalid-core")
	end
	if not plain(input) then
		return refuse("invalid-input")
	end
	local cfg = configOf(input.config)
	if cfg == nil then
		return refuse("invalid-config")
	end
	reportLimit = cfg.maxReports
	local coreConfig = input.coreConfig
	if not core.isConfig(coreConfig) then
		return refuse("invalid-core-config")
	end

	-- Descriptor list: dense, bounded. Each element is checked on its own below.
	local descriptorList = input.descriptors
	local descriptors: { any } = {}
	if descriptorList ~= nil then
		if not plain(descriptorList) then
			return refuse("invalid-descriptors")
		end
		local n, maxKey = 0, 0
		for k in pairs(descriptorList) do
			if not isInt(k) or k < 1 then
				return refuse("invalid-descriptors")
			end
			n += 1
			if n > Reconciler.MAX_DESCRIPTORS then
				return refuse("invalid-descriptors")
			end
			maxKey = math.max(maxKey, k)
		end
		if maxKey ~= n then
			return refuse("invalid-descriptors")
		end
		for i = 1, n do
			descriptors[i] = descriptorList[i]
		end
	end

	-- Prior in-memory retry state (this session only). A malformed state is reported and
	-- replaced by an empty one.
	local prior = { attempts = {}, nextAt = {}, stopped = {} }
	if state ~= nil then
		if plain(state) and plain(state.attempts) and plain(state.nextAt) and plain(state.stopped) then
			prior = state
		else
			report({ key = "state", reason = "invalid-state" })
		end
	end

	-- A key that was given up in this session stays given up (no retry storm).
	local function carry(key: string)
		if prior.stopped[key] ~= nil then
			out.state.stopped[key] = prior.stopped[key]
		end
		if isInt(prior.attempts[key]) then
			out.state.attempts[key] = prior.attempts[key]
		end
		if isInt(prior.nextAt[key]) then
			out.state.nextAt[key] = prior.nextAt[key]
		end
	end

	local now = input.now
	local rng = input.rng

	-- Descriptor validation and keys -----------------------------------------------------
	local function validOpKey(value: any): string?
		if type(value) ~= "string" or #value > 49 then
			return nil
		end
		local idLength = core.TX_ID_LENGTH
		local txId = string.sub(value, 1, idLength)
		if not core.isValidTxId(txId) or string.sub(value, idLength + 1, idLength + 1) ~= ":" then
			return nil
		end
		local p, s = string.match(string.sub(value, idLength + 2), "^([^:]+):([^:]+)$")
		if not core.isValidKeyPart(p) or not core.isValidKeyPart(s) then
			return nil
		end
		return txId
	end

	-- Returns (info?, key) where info = { kind, key, opKey?, purchaseKey?, txId?, ... }.
	local function describe(d: any, index: number): (any, string)
		local fallback = "descriptor:" .. index
		if not plain(d) then
			return nil, fallback
		end
		local states = DESCRIPTOR_STATES[d.kind]
		if states == nil or not states[d.state] then
			return nil, fallback
		end
		if d.kind == "a" then
			local txId = validOpKey(d.opKey)
			if txId == nil then
				return nil, fallback
			end
			return { kind = "a", key = "op:" .. d.opKey, opKey = d.opKey, txId = txId, d = d },
				"op:" .. d.opKey
		elseif d.kind == "b" then
			local pk = d.purchaseKey
			if type(pk) ~= "string" or #pk < 1 or #pk > core.MAX_PURCHASE_KEY_CEILING then
				return nil, fallback
			end
			return { kind = "b", key = "receipt:" .. pk, purchaseKey = pk, d = d }, "receipt:" .. pk
		end
		-- kind (c)
		if not core.isValidTxId(d.txId) or not core.isValidKeyPart(d.participantKey) then
			return nil, fallback
		end
		if type(d.runStarted) ~= "boolean" then
			return nil, fallback
		end
		local key = "run:" .. d.txId
		if ACCEPTED[d.state] then
			local txId = validOpKey(d.opKey)
			if txId ~= d.txId then
				return nil, key
			end
		end
		return { kind = "c", key = key, opKey = d.opKey, txId = d.txId, d = d }, key
	end

	-- Global guards: every failure here makes every descriptor stuck (no write is planned).
	local function allStuck(reason: string)
		for i, d in ipairs(descriptors) do
			local _, key = describe(d, i)
			carry(key)
			status(key, "unknown")
			stuck(key, reason)
		end
		carry("read")
		stuck("read", reason)
	end
	if not isInt(now) then
		allStuck("invalid-clock")
		return out
	end
	if type(rng) ~= "function" then
		allStuck("invalid-rng")
		return out
	end
	if not isInt(input.epoch) or not isInt(input.heldEpoch) then
		allStuck("invalid-epoch")
		return out
	end

	-- Retry bookkeeping: bounded attempts, backoff gate, stop after the budget.
	local function stop(key: string, reason: string)
		out.state.stopped[key] = reason
		action({ type = "stop-retrying", key = key, reason = reason })
	end
	local function stopped(key: string): boolean
		return out.state.stopped[key] ~= nil
	end
	local function clear(key: string)
		out.state.attempts[key] = nil
		out.state.nextAt[key] = nil
		out.state.stopped[key] = nil
	end
	-- Returns the scheduled time, or nil when waiting / stopped / given up now.
	local function retry(key: string, makeAction: (number, number) -> any, reason: string?): number?
		if stopped(key) then
			return nil
		end
		local waitUntil = out.state.nextAt[key]
		if waitUntil ~= nil and now < waitUntil then
			return nil -- the previous retry is not due yet: no new attempt, nothing counted
		end
		local attempt = (out.state.attempts[key] or 0) + 1
		if attempt > cfg.maxAttempts then
			stuck(key, "retry-budget-exhausted", { attempts = attempt - 1, cause = reason })
			stop(key, "retry-budget-exhausted")
			return nil
		end
		local delay = backoff(attempt, cfg, rng)
		if delay == nil then
			stuck(key, "invalid-rng")
			return nil
		end
		out.state.attempts[key] = attempt
		out.state.nextAt[key] = now + delay
		action(makeAction(now + delay, attempt))
		return now + delay
	end
	local function readRetry(key: string, target: string, cls: string?)
		local policy = if cls ~= nil then Reconciler.CLASS_POLICY[cls] else nil
		if policy == nil then
			report({ key = key, reason = "unclassified-failure" })
			policy = "retry"
		elseif cls ~= nil and REPORTED_CLASSES[cls] then
			report({ key = key, reason = "read-failed", class = cls })
		end
		if policy == "stop" then
			if not stopped(key) then
				stuck(key, "read-failed", { class = cls })
				stop(key, cls or "read-failed")
			end
			return
		end
		retry(key, function(at: number, attempt: number): any
			return { type = "schedule-read-retry", key = key, at = at, attempt = attempt, target = target }
		end, cls)
	end

	-- Stale epoch (E12): the session is lost, nothing may act; no write, no retry.
	if input.epoch ~= input.heldEpoch then
		for i, d in ipairs(descriptors) do
			local _, key = describe(d, i)
			carry(key)
			status(key, "unknown")
		end
		carry("session")
		stuck("session", "stale-epoch")
		stop("session", "stale-epoch")
		return out
	end

	-- The profile read ---------------------------------------------------------------------
	carry("read")
	local read = input.read
	local section: any = nil
	local readProblem: string? = nil
	local readClass: string? = nil
	if not plain(read) then
		readProblem = "ambiguous-read"
	elseif read.ok ~= true then
		readProblem = "read-failed"
		if plain(read.failure) and type(read.failure.class) == "string" then
			readClass = read.failure.class
		else
			readClass = "unclassified"
		end
	elseif read.fresh ~= true then
		readProblem = "stale-read"
		readClass = "retryable"
	else
		local checked = core.checkSection(read.section, now, coreConfig)
		if type(checked) ~= "table" or checked.ok ~= true then
			readProblem = "invalid-section"
		else
			section = read.section
		end
	end

	if section == nil then
		for i, d in ipairs(descriptors) do
			local _, key = describe(d, i)
			carry(key)
			status(key, "unknown")
		end
		if readProblem == "invalid-section" or readProblem == "ambiguous-read" then
			-- Fail closed: nothing in this read can be trusted; never "not recorded".
			for i, d in ipairs(descriptors) do
				local _, key = describe(d, i)
				stuck(key, readProblem :: string)
			end
			stuck("read", readProblem :: string)
		else
			readRetry("read", "profile", readClass)
		end
		return out
	end
	-- A good read ends the read's retry series.
	clear("read")

	-- Work items -----------------------------------------------------------------------------
	local budget = cfg.workBudget
	local used = 0
	local function take(key: string): boolean
		if used >= budget then
			table.insert(out.deferred, key)
			return false
		end
		used += 1
		return true
	end
	local function ageOf(txId: string?): number?
		if txId == nil then
			return nil
		end
		local parsed = core.parseTxId(txId)
		if parsed.ok ~= true then
			return nil
		end
		return now - parsed.createdAt
	end
	local function checkAge(key: string, txId: string?)
		local age = ageOf(txId)
		if age ~= nil and age > cfg.stuckAfterSeconds then
			report({ key = key, reason = "stuck-by-age", ageSeconds = age })
		end
	end

	-- (c) descriptors by txId: the accepted terminal and the cancelled-deploy facts.
	local runs: { [string]: any } = {}
	for i, d in ipairs(descriptors) do
		local info = describe(d, i)
		if info ~= nil and info.kind == "c" then
			runs[info.txId] = info
		end
	end

	-- Descriptors (local acceptances of this session) -------------------------------------
	for i, d in ipairs(descriptors) do
		local info, key = describe(d, i)
		carry(key)
		if not take(key) then
			continue
		end
		if info == nil then
			status(key, "unknown")
			stuck(key, "invalid-descriptor")
			continue
		end
		if info.kind == "c" and not ACCEPTED[info.d.state] then
			continue -- planned with its pending entry below
		end
		checkAge(key, info.txId)
		local held = info.d.heldValue
		local heldCheck = core.checkSection(held, now, coreConfig)
		local recordedInHeld
		if info.kind == "b" then
			recordedInHeld = type(heldCheck) == "table"
				and heldCheck.ok == true
				and core.hasReceipt(held, info.purchaseKey)
		else
			recordedInHeld = type(heldCheck) == "table"
				and heldCheck.ok == true
				and core.isRecorded(held, info.opKey)
		end
		local recorded
		if info.kind == "b" then
			recorded = core.hasReceipt(section, info.purchaseKey)
		else
			recorded = core.isRecorded(section, info.opKey)
		end
		if recorded then
			status(key, "confirmed") -- E6
			clear(key)
		elseif not recordedInHeld then
			-- A re-save could not persist a record the held state does not contain.
			status(key, "unknown")
			if not stopped(key) then
				stuck(key, "held-lacks-record")
				stop(key, "held-lacks-record")
			end
		else
			status(key, "not-recorded") -- E7 with the session held
			retry(key, function(at: number, attempt: number): any
				return { type = "re-save-and-read", key = key, at = at, attempt = attempt }
			end, "not-recorded")
		end
	end

	-- Pending entries of the persisted section -----------------------------------------------
	local commitPoint = input.commitPoint
	if commitPoint ~= nil and not plain(commitPoint) then
		commitPoint = nil
		report({ key = "commitPoint", reason = "invalid-commit-point-map" })
	end
	local epoch, heldEpoch = input.epoch, input.heldEpoch
	for _, entry in ipairs(section.pending) do
		local txId: string = entry.txId
		local key = "tx:" .. txId
		carry(key)
		local cpKey = "cp:" .. txId
		carry(cpKey)
		if not take(key) then
			continue
		end
		checkAge(key, txId)
		local run = runs[txId]
		local afterDeadline = now > entry.deadline
		if entry.kind == "c" and run ~= nil and ACCEPTED[run.d.state] then
			-- (c) terminal accepted in memory: never aborted or compensated; its descriptor
			-- plans the re-save and read.
			status(key, "accepted-in-memory")
		elseif entry.kind == "c" then
			if not afterDeadline then
				status(key, "pending")
			elseif run ~= nil and run.d.state == "PROPOSED" and run.d.runStarted == false then
				-- Cancelled deploy (spec 3.6 (c) step 13): full release, after the deadline only.
				status(key, "resolving")
				action({
					type = "release-entry",
					key = key,
					call = "settlePending",
					reason = "cancelled-deploy",
					args = {
						txId = txId,
						participantKey = run.d.participantKey,
						step = "cancel",
						termsHash = entry.termsHash,
						returned = copyMap(entry.reserved),
						credit = {},
						epoch = epoch,
						heldEpoch = heldEpoch,
						now = now,
					},
				})
			else
				status(key, "stuck")
				stuck(key, "kind-c-after-deadline-open-#3")
			end
		else
			-- kind (d): decided only by the commit-point record.
			local lookup = if commitPoint ~= nil then rawget(commitPoint, txId) else nil
			local lookupStatus = if plain(lookup) then lookup.status else nil
			if lookup == nil then
				status(key, "unread")
				if not stopped(cpKey) then
					action({
						type = "schedule-read-retry",
						key = cpKey,
						at = now,
						attempt = 0,
						target = "commit-point",
					})
				end
			elseif lookupStatus == "read-failed" then
				status(key, "in-doubt") -- frozen, reserved amounts stay reserved
				local cls = if type(lookup.class) == "string" then lookup.class else "unclassified"
				readRetry(cpKey, "commit-point", cls)
			elseif lookupStatus == "not-found" then
				clear(cpKey)
				if not afterDeadline then
					status(key, "pending")
				else
					status(key, "resolving")
					action({
						type = "abort-entry",
						key = key,
						transform = { op = "abort", txId = txId, now = now, decidedBy = "deadline" },
						createIfAbsent = true,
					})
				end
			elseif lookupStatus == "found" and LOOKUP_STATES[lookup.state] then
				clear(cpKey)
				if lookup.state == "PREPARED" then
					if not afterDeadline then
						status(key, "pending")
					else
						status(key, "resolving")
						action({
							type = "abort-entry",
							key = key,
							transform = { op = "abort", txId = txId, now = now, decidedBy = "deadline" },
							createIfAbsent = true,
						})
					end
				elseif not core.isValidKeyPart(lookup.participantKey) then
					status(key, "stuck")
					stuck(key, "participant-key-unknown")
				elseif lookup.state == "COMMITTED" then
					local terms = lookup.terms
					local validated, checked = pcall(core.validateTerms, terms, coreConfig)
					if
						not validated
						or not plain(terms)
						or type(checked) ~= "table"
						or checked.ok ~= true
					then
						status(key, "stuck")
						stuck(key, "terms-unusable")
					elseif checked.termsHash ~= entry.termsHash then
						status(key, "stuck")
						stuck(key, "terms-mismatch")
					elseif
						not plain(terms.participants)
						or type(terms.participants[lookup.participantKey]) ~= "table"
					then
						status(key, "stuck")
						stuck(key, "participant-not-in-terms")
					else
						status(key, "resolving")
						action({
							type = "apply-entry",
							key = key,
							call = "resolvePending",
							args = {
								txId = txId,
								participantKey = lookup.participantKey,
								decision = "apply",
								terms = terms,
								epoch = epoch,
								heldEpoch = heldEpoch,
								now = now,
								config = coreConfig,
							},
						})
					end
				else -- ABORTED
					status(key, "resolving")
					action({
						type = "release-entry",
						key = key,
						call = "settlePending",
						reason = "aborted",
						args = {
							txId = txId,
							participantKey = lookup.participantKey,
							step = "release",
							termsHash = entry.termsHash,
							returned = copyMap(entry.reserved),
							credit = {},
							epoch = epoch,
							heldEpoch = heldEpoch,
							now = now,
						},
					})
				end
			else
				-- Ambiguous lookup: treated as a failed read (frozen, retried).
				status(key, "in-doubt")
				readRetry(cpKey, "commit-point", "unclassified")
			end
		end
	end
	-- (c) runs not yet accepted whose deploy entry is not in the stored section: nothing to plan
	-- (E7 for the deploy step belongs to the coordinator, spec 4.2 PROPOSED E7).
	for i, d in ipairs(descriptors) do
		local info = describe(d, i)
		if
			info ~= nil
			and info.kind == "c"
			and not ACCEPTED[info.d.state]
			and core.findPending(section, info.txId) == nil
		then
			status(info.key, "deploy-not-recorded")
		end
	end
	return out
end

-- Defence in depth: the planner reads injected tables only when they are plain, but an
-- unexpected error must still not escape. Fail closed: no write, one stuck report.
function Reconciler.plan(core: any, input: any, state: any): any
	local ok, result = pcall(planUnsafe, core, input, state)
	if ok and type(result) == "table" then
		return result
	end
	local record = { key = "plan", reason = "internal-error" }
	return {
		ok = false,
		reason = "internal-error",
		actions = { { type = "mark-stuck", key = "plan", report = record } },
		statuses = {},
		reports = { record },
		droppedReports = 0,
		deferred = {},
		state = { attempts = {}, nextAt = {}, stopped = {} },
	}
end

return Reconciler
