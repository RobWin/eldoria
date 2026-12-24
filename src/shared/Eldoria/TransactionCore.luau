--!strict
--[[
	Eldoria - TransactionCore (pure, UNWIRED; issue #12 task T03).

	Source of truth: docs/evaluation/TRANSACTION-SPEC.md (cited below as "spec <section>").
	No engine services, no require of other modules, no yields, no clock and no random source:
	time (`now`), the random source (`rng`) and the session epochs are always passed in. Nothing
	calls this module yet; the durable adapter of spec 6.1 (task T04) is meant to call it.
	Save writes stay OFF repo-wide. This module proves nothing about durability on its own: the
	"durable confirmation" of spec 4.5 is an uncached read done by the adapter, not here.

	Contents (only):
	  * txId generate / parse / validate (spec 3.4): `v1.<t>.<r>`, <t> = creation time in whole
	    seconds, base-36, 7 chars; <r> = 20 lowercase base-32 chars; 31 chars in total.
	    `rng(n)` must return an integer in 1..n (n = 32).
	  * Config {H, S, M, list limits} with DEFAULTS; every default is [open] (spec 8.3).
	  * Canonical terms encoding + hash (spec 3.5). The hash sits behind ONE swappable function
	    (`config.hash`, default `TransactionCore.defaultHash`); the algorithm is [open] (spec 8.3).
	    It guards against bugs, not adversaries (terms are server-built).
	  * Op key `<txId>:<participantKey>:<step>` with participantKey and step 1..8 chars of
	    [a-z0-9], starting with a letter (never a numeric user id): at most 49 chars.
	  * The state x event table of spec 4.2 (7 states x 13 events) as data (`TRANSITIONS`) plus a
	    lookup (`lookup`) and a pure stepper (`step`).
	  * The profile `Tx` section of spec 5.2: fixed-limit pending list (never evicts,
	    `pending-full`), applied list (`applied-full` counts pending entries too, never evicts
	    entries younger than H + 2S), receipt list (`receipt-list-full` -> NotProcessedYet).
	  * Stale/skew rule for NEW txIds / op keys only (`stale-tx`); resolution of a recorded pending
	    entry is exempt and removes that entry in the same step that adds its op record.
	  * Deadline cap: deadline <= createdAt + H - M.
	  * Kind (a) single-profile atomic mutation (`applyAtomic`) and kind (b) receipt flow
	    (`applyReceipt`): effect and record in one returned value.
	  Kinds (c) run payout and (d) commit-point record are NOT here (spec 3.6 step 1, 3.7); a
	  conformance model of them lives in tests only.
	  * T05 preparation (spec 7.2, every item [proposal] for owner review):
	    H1 admission (applyAtomic, reserve) prunes applied records older than H + 2S before it
	       counts `applied-full`, so the applied list stays bounded without a separate compact;
	    H2 makeConfig hard-caps every size-driving value and only configs made by makeConfig (or
	       nil = defaults) are accepted (`invalid-config` otherwise); the terms hash must be a
	       string of 1..64 chars and a throwing hash is caught (`invalid-hash`, `hash-failed`);
	    H3 config-independent structural ceilings STRUCT_MAX_* derived from the value limit;
	    checkSection: one deep, never-throwing validator of a persisted Tx section.

	Participant value: `{ revision = int, counts = { [id] = int 0..1e9 } }`, a count ledger used to
	plan and to check conservation; domain modules keep their own richer state.

	Results: `{ ok = true, ... }` or `{ ok = false, reason = string, ... }`; nothing throws for bad
	input. Inputs are never mutated; sections and values in results are fresh tables (entries
	inside the lists are treated as immutable and may be shared by reference).
]]

local TransactionCore = {}

TransactionCore.SCHEMA_VERSION = 1
TransactionCore.TX_ID_VERSION = "v1"
TransactionCore.TX_TIME_CHARS = 7
TransactionCore.TX_RANDOM_CHARS = 20
TransactionCore.TX_ID_LENGTH = 2 + 1 + 7 + 1 + 20 -- 31
TransactionCore.MAX_KEY_PART = 8
TransactionCore.MAX_OP_KEY_LENGTH = 31 + 1 + 8 + 1 + 8 -- 49
TransactionCore.MAX_COUNT = 1000000000
TransactionCore.MAX_ID_LENGTH = 64

-- H2 hard ceilings (config-independent; makeConfig refuses anything above them).
TransactionCore.MAX_TERMS_HASH_LENGTH = 64 -- spec 5.2 termsHash bound
TransactionCore.MAX_DELTA_LINES_CEILING = 16 -- spec 3.5 / 5.2 (16 lines)
TransactionCore.MAX_PURCHASE_KEY_CEILING = 128 -- [open] spec 5.2 receipt key bound
TransactionCore.MAX_TERMS_CHARS_CEILING = 2048 -- spec 3.5
TransactionCore.MAX_DEPTH_CEILING = 4 -- spec 3.5

--[[ H3 structural ceilings (spec 7.2). Derived from the persisted value limit of 4,194,304
	characters (DFM section 2) and the worst-case JSON size of one record built from the H2
	ceilings. Worst case per character of a free-form string (termsHash, item id, purchaseKey):
	6 characters (`\u00XX` escape); every number: 24 characters (sign, 17 significant digits,
	exponent). STR(n) = 6n + 2 (quotes).
	  AppliedOp   keys `"opKey":` 8, `"kind":` 7, `"termsHash":` 12, `"at":` 5, `"epoch":` 8 = 40;
	              values opKey 51 (validated [a-z0-9.:], no escapes), kind 3, termsHash STR(64) =
	              386, at 24, epoch 24 = 488; 4 commas + 2 braces = 6; total 534, +1 separator = 535.
	  PendingEntry keys txId 7, kind 7, termsHash 12, role 7, reserved 11, deadline 11, epoch 8,
	              state 8 = 71; values txId 33, kind 3, termsHash 386, role `"mint-target"` 13,
	              reserved 16 x (STR(64) 386 + `:` 1 + 24) + 15 commas + 2 braces = 6593,
	              deadline 24, epoch 24, state `"PREPARED"` 10 = 7086; 7 commas + 2 braces = 9;
	              total 7166, +1 separator = 7167.
	  ReceiptRecord keys purchaseKey 14, at 5, epoch 8 = 27; values STR(128) 770, 24, 24 = 818;
	              2 commas + 2 braces = 4; total 849, +1 separator = 850.
	Safety share: the Tx section may use at most one quarter of the value (1,048,576 chars); the
	other three quarters stay for the rest of the profile.
	  1024 x 535 = 547,840 + 16 x 7167 = 114,672 + 256 x 850 = 217,600 + 128 frame = 880,240
	  <= 1,048,576 (about 21% of the value limit).]]
TransactionCore.VALUE_LIMIT_CHARS = 4194304
TransactionCore.SECTION_SHARE_CHARS = 1048576
TransactionCore.APPLIED_RECORD_MAX_CHARS = 535
TransactionCore.PENDING_ENTRY_MAX_CHARS = 7167
TransactionCore.RECEIPT_RECORD_MAX_CHARS = 850
TransactionCore.SECTION_FRAME_MAX_CHARS = 128
TransactionCore.STRUCT_MAX_APPLIED = 1024
TransactionCore.STRUCT_MAX_PENDING = 16
TransactionCore.STRUCT_MAX_RECEIPTS = 256

local BASE36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local BASE32 = "0123456789abcdefghijklmnopqrstuv"
local MAX_TIME = 36 ^ 7 - 1
local MAX_EXACT = 2 ^ 52
local MAX_COUNT = TransactionCore.MAX_COUNT
local KEY_PART_PATTERN = "^[a-z][a-z0-9]*$"

local function fail(reason: string, extra: { [string]: any }?): any
	local result: { [string]: any } = { ok = false, reason = reason }
	if extra then
		for k, v in pairs(extra) do
			result[k] = v
		end
	end
	return result
end

local function isInt(value: any): boolean
	return type(value) == "number"
		and value == value
		and value > -math.huge
		and value < math.huge
		and math.floor(value) == value
		and math.abs(value) <= MAX_EXACT
end

local function isId(value: any): boolean
	return type(value) == "string" and #value >= 1 and #value <= TransactionCore.MAX_ID_LENGTH
end

-- Hash ---------------------------------------------------------------------------------------

-- 32-bit FNV-1a over the bytes of `text`; the multiply is split into 16-bit halves so every
-- intermediate value stays an exact integer.
local function fnv1a(text: string, basis: number): number
	local h = basis
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		local lo = bit32.band(h, 0xFFFF)
		local hi = bit32.rshift(h, 16)
		h = bit32.band(lo * 16777619 + bit32.lshift(bit32.band(hi * 16777619, 0xFFFF), 16), 0xFFFFFFFF)
	end
	return h
end

-- Default terms hash: two FNV-1a lanes with different bases, 16 lowercase hex chars. [open]
-- (spec 8.3): swap by passing `hash` to makeConfig; callers never depend on the output values.
function TransactionCore.defaultHash(text: string): string
	return string.format("%08x%08x", fnv1a(text, 0x811C9DC5), fnv1a(text, 0x050C5D1F))
end

-- Config -------------------------------------------------------------------------------------

-- Every value is a recommended default from spec 8.3 and is [open] until the owner decides.
TransactionCore.DEFAULTS = table.freeze({
	horizonSeconds = 86400, -- H [open] 24 h
	skewSeconds = 120, -- S [open]
	marginSeconds = 3600, -- M [open], must be >= 2S
	pendingLimit = 8, -- [open]
	appliedLimit = 512, -- [open]
	receiptLimit = 128, -- [open]
	receiptRetentionSeconds = 30 * 86400, -- [open]
	maxDeltaLines = 16, -- [proposal] spec 3.5
	maxTermsChars = 2048, -- [proposal] spec 3.5
	maxDepth = 4, -- [proposal] spec 3.5
	maxParticipants = 2, -- [open]
	maxPurchaseKeyLength = 64, -- [open] spec 5.2 (receipt key length bound)
	hash = TransactionCore.defaultHash, -- [open] spec 8.3
})

local POSITIVE_INT_KEYS = {
	"horizonSeconds",
	"skewSeconds",
	"marginSeconds",
	"pendingLimit",
	"appliedLimit",
	"receiptLimit",
	"receiptRetentionSeconds",
	"maxDeltaLines",
	"maxTermsChars",
	"maxDepth",
	"maxParticipants",
	"maxPurchaseKeyLength",
}

-- H2: upper bounds of the size-driving values (inclusive). The list limits are the H3
-- structural ceilings, so no admission limit can let a list outgrow its persisted budget.
local CEILINGS: { [string]: number } = {
	pendingLimit = TransactionCore.STRUCT_MAX_PENDING,
	appliedLimit = TransactionCore.STRUCT_MAX_APPLIED,
	receiptLimit = TransactionCore.STRUCT_MAX_RECEIPTS,
	maxDeltaLines = TransactionCore.MAX_DELTA_LINES_CEILING,
	maxTermsChars = TransactionCore.MAX_TERMS_CHARS_CEILING,
	maxDepth = TransactionCore.MAX_DEPTH_CEILING,
	maxPurchaseKeyLength = TransactionCore.MAX_PURCHASE_KEY_CEILING,
}

-- H2: configs made by makeConfig, as a weak set. Every function that takes a config accepts
-- nil (DEFAULTS) or a registered config and refuses anything else with `invalid-config`.
local REGISTERED: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Returns { ok, config } with DEFAULTS overlaid by `overrides`; unknown keys, values above the
-- H2 ceilings and violated relations (M >= 2S, H > M) are refused with `invalid-config`.
function TransactionCore.makeConfig(overrides: any): any
	if overrides ~= nil and type(overrides) ~= "table" then
		return fail("invalid-config")
	end
	local config: { [string]: any } = table.clone(TransactionCore.DEFAULTS)
	for k, v in pairs(overrides or {}) do
		if TransactionCore.DEFAULTS[k] == nil then
			return fail("invalid-config", { key = k })
		end
		config[k] = v
	end
	for _, key in ipairs(POSITIVE_INT_KEYS) do
		local v = config[key]
		if not isInt(v) or v < 1 then
			return fail("invalid-config", { key = key })
		end
		local ceiling = CEILINGS[key]
		if ceiling ~= nil and v > ceiling then
			return fail("invalid-config", { key = key, ceiling = ceiling })
		end
	end
	if type(config.hash) ~= "function" then
		return fail("invalid-config", { key = "hash" })
	end
	if config.marginSeconds < 2 * config.skewSeconds or config.horizonSeconds <= config.marginSeconds then
		return fail("invalid-config", { key = "marginSeconds" })
	end
	local frozen = table.freeze(config)
	REGISTERED[frozen] = true
	return { ok = true, config = frozen }
end

local DEFAULT_CONFIG = TransactionCore.makeConfig(nil).config

-- nil -> DEFAULTS; a config made by makeConfig -> itself; anything else -> nil (refused).
local function configOf(config: any): any
	if config == nil then
		return DEFAULT_CONFIG
	end
	if type(config) == "table" and REGISTERED[config] == true then
		return config
	end
	return nil
end

function TransactionCore.isConfig(config: any): boolean
	return configOf(config) ~= nil
end

local function retentionOf(c: any): number
	return c.horizonSeconds + 2 * c.skewSeconds
end

-- Retention of op records: H + 2S (spec 5.2, 5.5). nil for a config not made by makeConfig.
function TransactionCore.retentionSeconds(config: any): number?
	local c = configOf(config)
	if c == nil then
		return nil
	end
	return retentionOf(c)
end

local function capOf(createdAt: number, c: any): number
	return createdAt + c.horizonSeconds - c.marginSeconds
end

-- Latest allowed reservation deadline for a tx created at `createdAt` (spec 3.4). nil for a
-- config not made by makeConfig or a non-integer creation time.
function TransactionCore.deadlineCap(createdAt: any, config: any): number?
	local c = configOf(config)
	if c == nil or not isInt(createdAt) then
		return nil
	end
	return capOf(createdAt, c)
end

-- H2: the configured hash, guarded. Returns (hash?, reason?): `hash-failed` when it throws,
-- `invalid-hash` when the result is not a string of 1..MAX_TERMS_HASH_LENGTH characters.
local function hashText(c: any, text: string): (string?, string?)
	local ok, result = pcall(c.hash, text)
	if not ok then
		return nil, "hash-failed"
	end
	if type(result) ~= "string" or #result < 1 or #result > TransactionCore.MAX_TERMS_HASH_LENGTH then
		return nil, "invalid-hash"
	end
	return result, nil
end

-- txId ---------------------------------------------------------------------------------------

local function encodeBase36(value: number, width: number): string
	local chars = table.create(width, "0")
	local rest = value
	for i = width, 1, -1 do
		local digit = rest % 36
		chars[i] = string.sub(BASE36, digit + 1, digit + 1)
		rest = (rest - digit) / 36
	end
	return table.concat(chars)
end

function TransactionCore.generateTxId(now: any, rng: any): any
	if not isInt(now) or now < 0 or now > MAX_TIME then
		return fail("invalid-clock")
	end
	if type(rng) ~= "function" then
		return fail("invalid-rng")
	end
	local parts = table.create(TransactionCore.TX_RANDOM_CHARS)
	for i = 1, TransactionCore.TX_RANDOM_CHARS do
		local v = rng(32)
		if not isInt(v) or v < 1 or v > 32 then
			return fail("invalid-rng")
		end
		parts[i] = string.sub(BASE32, v, v)
	end
	return {
		ok = true,
		txId = TransactionCore.TX_ID_VERSION
			.. "."
			.. encodeBase36(now, TransactionCore.TX_TIME_CHARS)
			.. "."
			.. table.concat(parts),
	}
end

-- { ok, version, createdAt, random } or { ok = false, reason = "malformed-tx-id" }.
function TransactionCore.parseTxId(txId: any): any
	if type(txId) ~= "string" or #txId ~= TransactionCore.TX_ID_LENGTH then
		return fail("malformed-tx-id")
	end
	local version, t, r = string.match(txId, "^(v1)%.([0-9a-z]+)%.([0-9a-v]+)$")
	if version == nil or #t ~= TransactionCore.TX_TIME_CHARS or #r ~= TransactionCore.TX_RANDOM_CHARS then
		return fail("malformed-tx-id")
	end
	return { ok = true, version = version, createdAt = tonumber(t, 36), random = r }
end

function TransactionCore.isValidTxId(txId: any): boolean
	return TransactionCore.parseTxId(txId).ok == true
end

-- Age/skew rule for NEW txIds and NEW op keys (spec 3.4): stale when createdAt < now - H or
-- createdAt > now + S. Both boundaries are inclusive-accepted.
function TransactionCore.checkFresh(txId: any, now: any, config: any): any
	local parsed = TransactionCore.parseTxId(txId)
	if not parsed.ok then
		return parsed
	end
	if not isInt(now) then
		return fail("invalid-clock")
	end
	local c = configOf(config)
	if c == nil then
		return fail("invalid-config")
	end
	if parsed.createdAt < now - c.horizonSeconds or parsed.createdAt > now + c.skewSeconds then
		return fail("stale-tx")
	end
	return { ok = true, createdAt = parsed.createdAt }
end

-- Op keys ------------------------------------------------------------------------------------

local function isKeyPart(value: any): boolean
	return type(value) == "string"
		and #value >= 1
		and #value <= TransactionCore.MAX_KEY_PART
		and string.match(value, KEY_PART_PATTERN) ~= nil
end

function TransactionCore.isValidKeyPart(value: any): boolean
	return isKeyPart(value)
end

function TransactionCore.opKey(txId: any, participantKey: any, stepName: any): any
	if not TransactionCore.isValidTxId(txId) then
		return fail("malformed-tx-id")
	end
	if not isKeyPart(participantKey) then
		return fail("invalid-participant-key")
	end
	if not isKeyPart(stepName) then
		return fail("invalid-step")
	end
	return { ok = true, opKey = txId .. ":" .. participantKey .. ":" .. stepName }
end

-- Canonical terms ----------------------------------------------------------------------------

-- Self-delimiting encoding: strings "s<len>:<bytes>", integers "i<n>;", booleans "T"/"F",
-- tables "{" key value ... "}" with keys sorted by their own encoding. Integers only (no
-- fractional, NaN or infinite numbers), string or integer keys only, depth <= maxDepth, output
-- <= maxTermsChars. Work is bounded: every table stops as soon as its own encoding exceeds the
-- limit. Returns (text?, reason?).
local function canonical(value: any, config: any): (string?, string?)
	local limit = config.maxTermsChars
	local function encode(v: any, depth: number): (string?, string?)
		local kind = type(v)
		local out: string
		if kind == "string" then
			if #v > limit then
				return nil, "terms-too-large"
			end
			out = "s" .. #v .. ":" .. v
		elseif kind == "number" then
			if not isInt(v) then
				return nil, "terms-invalid"
			end
			out = "i" .. string.format("%d", v) .. ";"
		elseif kind == "boolean" then
			out = if v then "T" else "F"
		elseif kind == "table" then
			if depth + 1 > config.maxDepth then
				return nil, "terms-too-deep"
			end
			local pairsList = {}
			local size = 2
			for k, child in pairs(v) do
				if type(k) ~= "string" and not isInt(k) then
					return nil, "terms-invalid"
				end
				local keyText, keyReason = encode(k, depth + 1)
				if keyText == nil then
					return nil, keyReason
				end
				local childText, childReason = encode(child, depth + 1)
				if childText == nil then
					return nil, childReason
				end
				size += #keyText + #childText
				if size > limit then
					return nil, "terms-too-large"
				end
				table.insert(pairsList, { keyText, childText })
			end
			table.sort(pairsList, function(a, b)
				return a[1] < b[1]
			end)
			local parts = table.create(#pairsList)
			for i, pair in ipairs(pairsList) do
				parts[i] = pair[1] .. pair[2]
			end
			out = "{" .. table.concat(parts) .. "}"
		else
			return nil, "terms-invalid"
		end
		if #out > limit then
			return nil, "terms-too-large"
		end
		return out, nil
	end
	local text, reason = encode(value, 0)
	if text == nil then
		return nil, reason
	end
	if #text > limit then
		return nil, "terms-too-large"
	end
	return text, nil
end

function TransactionCore.canonicalize(value: any, config: any): any
	local c = configOf(config)
	if c == nil then
		return fail("invalid-config")
	end
	local text, reason = canonical(value, c)
	if text == nil then
		return fail(reason :: string)
	end
	return { ok = true, text = text }
end

local TERMS_KEYS = {
	SchemaVersion = true,
	kind = true,
	createdAt = true,
	deadline = true,
	participants = true,
	mint = true,
	sink = true,
	offerRevision = true,
}
local PARTICIPANT_KEYS = { role = true, ref = true, deltas = true, reserve = true }
local ROLES = { debit = true, credit = true, both = true, ["mint-target"] = true, escrow = true }
local KINDS = { a = true, b = true, c = true, d = true }

-- Count map { [id] = int }; `allowNegative` permits deltas (nonzero) instead of 1..1e9.
local function validCountMap(map: any, allowNegative: boolean, maxLines: number): (boolean, string?)
	if type(map) ~= "table" then
		return false, "terms-invalid"
	end
	local lines = 0
	for id, n in pairs(map) do
		lines += 1
		if lines > maxLines then
			return false, "too-many-delta-lines"
		end
		if not isId(id) or not isInt(n) then
			return false, "terms-invalid"
		end
		if allowNegative then
			if n == 0 or math.abs(n) > MAX_COUNT then
				return false, "terms-invalid"
			end
		elseif n < 1 or n > MAX_COUNT then
			return false, "terms-invalid"
		end
	end
	return true, nil
end

local function validAuthority(block: any, maxLines: number): (boolean, string?)
	if block == nil then
		return true, nil
	end
	if type(block) ~= "table" or not isId(block.authority) then
		return false, "terms-invalid"
	end
	for k in pairs(block) do
		if k ~= "authority" and k ~= "amounts" then
			return false, "terms-invalid"
		end
	end
	return validCountMap(block.amounts, false, maxLines)
end

-- Validates terms (spec 3.5) and computes canonical text and hash.
-- Shape: { SchemaVersion = 1, kind = "a".."d", createdAt = int, deadline = int?,
--   participants = { [participantKey] = { role, ref = string?, deltas = {[id]=nonzero int},
--   reserve = {[id]=int}? (role escrow only) } }, mint = { authority, amounts }?,
--   sink = { authority, amounts }?, offerRevision = int? }.
-- Conservation (spec 4.4): for every id, sum of deltas == mint - sink.
function TransactionCore.validateTerms(terms: any, config: any): any
	local c = configOf(config)
	if c == nil then
		return fail("invalid-config")
	end
	if type(terms) ~= "table" then
		return fail("terms-invalid")
	end
	for k in pairs(terms) do
		if TERMS_KEYS[k] == nil then
			return fail("terms-invalid")
		end
	end
	if terms.SchemaVersion ~= TransactionCore.SCHEMA_VERSION or not KINDS[terms.kind] then
		return fail("terms-invalid")
	end
	if not isInt(terms.createdAt) or terms.createdAt < 0 or terms.createdAt > MAX_TIME then
		return fail("terms-invalid")
	end
	if terms.deadline ~= nil then
		if not isInt(terms.deadline) or terms.deadline < terms.createdAt then
			return fail("terms-invalid")
		end
		if terms.deadline > capOf(terms.createdAt, c) then
			return fail("deadline-beyond-cap")
		end
	end
	if terms.offerRevision ~= nil and (not isInt(terms.offerRevision) or terms.kind ~= "d") then
		return fail("terms-invalid")
	end
	if type(terms.participants) ~= "table" then
		return fail("terms-invalid")
	end
	local sums: { [string]: number } = {}
	local participantCount = 0
	for key, p in pairs(terms.participants) do
		participantCount += 1
		if participantCount > c.maxParticipants then
			return fail("too-many-participants")
		end
		if not isKeyPart(key) or type(p) ~= "table" or not ROLES[p.role] then
			return fail("terms-invalid")
		end
		for field in pairs(p) do
			if PARTICIPANT_KEYS[field] == nil then
				return fail("terms-invalid")
			end
		end
		if p.ref ~= nil and not isId(p.ref) then
			return fail("terms-invalid")
		end
		local okDeltas, deltaReason = validCountMap(p.deltas, true, c.maxDeltaLines)
		if not okDeltas then
			return fail(deltaReason :: string)
		end
		local lines = 0
		for id, n in pairs(p.deltas) do
			lines += 1
			sums[id] = (sums[id] or 0) + n
		end
		if p.reserve ~= nil then
			if p.role ~= "escrow" then
				return fail("terms-invalid")
			end
			local okReserve, reserveReason = validCountMap(p.reserve, false, c.maxDeltaLines)
			if not okReserve then
				return fail(reserveReason :: string)
			end
			for _ in pairs(p.reserve) do
				lines += 1
			end
			if lines > c.maxDeltaLines then
				return fail("too-many-delta-lines")
			end
		end
	end
	if participantCount == 0 then
		return fail("terms-invalid")
	end
	for _, blockName in ipairs({ "mint", "sink" }) do
		local okBlock, blockReason = validAuthority(terms[blockName], c.maxDeltaLines)
		if not okBlock then
			return fail(blockReason :: string)
		end
	end
	local expected: { [string]: number } = {}
	if terms.mint then
		for id, n in pairs(terms.mint.amounts) do
			expected[id] = (expected[id] or 0) + n
		end
	end
	if terms.sink then
		for id, n in pairs(terms.sink.amounts) do
			expected[id] = (expected[id] or 0) - n
		end
	end
	for id, n in pairs(sums) do
		if n ~= (expected[id] or 0) then
			return fail("not-conserved", { id = id })
		end
	end
	for id, n in pairs(expected) do
		if n ~= (sums[id] or 0) then
			return fail("not-conserved", { id = id })
		end
	end
	local text, reason = canonical(terms, c)
	if text == nil then
		return fail(reason :: string)
	end
	local hash, hashReason = hashText(c, text)
	if hash == nil then
		return fail(hashReason :: string)
	end
	return { ok = true, canonical = text, termsHash = hash }
end

-- Hash of already canonical-encodable terms (no shape validation).
function TransactionCore.termsHash(terms: any, config: any): any
	local c = configOf(config)
	if c == nil then
		return fail("invalid-config")
	end
	local text, reason = canonical(terms, c)
	if text == nil then
		return fail(reason :: string)
	end
	local hash, hashReason = hashText(c, text)
	if hash == nil then
		return fail(hashReason :: string)
	end
	return { ok = true, termsHash = hash, canonical = text }
end

-- State machine (spec 4.1 - 4.3) -------------------------------------------------------------

TransactionCore.STATES = table.freeze({
	"PROPOSED",
	"PREPARED",
	"COMMITTING",
	"IN_DOUBT",
	"COMMITTED",
	"COMPENSATING",
	"ABORTED",
})
TransactionCore.EVENTS = table.freeze({
	"E1",
	"E2",
	"E3",
	"E4",
	"E5",
	"E6",
	"E7",
	"E8",
	"E9",
	"E10",
	"E11",
	"E12",
	"E13",
})
TransactionCore.TERMINAL = table.freeze({ COMMITTED = true, ABORTED = true })
TransactionCore.REPLAY_ANSWER = table.freeze({
	PROPOSED = "pending",
	PREPARED = "pending",
	COMMITTING = "pending",
	IN_DOUBT = "in-doubt",
	COMMITTED = "committed",
	COMPENSATING = "aborted",
	ABORTED = "aborted",
})
-- Reachable states per kind (spec 4.1 reachability).
TransactionCore.KIND_STATES = table.freeze({
	a = table.freeze({
		PROPOSED = true,
		COMMITTING = true,
		IN_DOUBT = true,
		COMMITTED = true,
		ABORTED = true,
	}),
	b = table.freeze({
		PROPOSED = true,
		COMMITTING = true,
		IN_DOUBT = true,
		COMMITTED = true,
		ABORTED = true,
	}),
	c = table.freeze({
		PROPOSED = true,
		PREPARED = true,
		COMMITTING = true,
		IN_DOUBT = true,
		COMMITTED = true,
		ABORTED = true,
	}),
	d = table.freeze({
		PROPOSED = true,
		PREPARED = true,
		COMMITTING = true,
		IN_DOUBT = true,
		COMMITTED = true,
		COMPENSATING = true,
		ABORTED = true,
	}),
})

-- Cell vocabulary. `next = SAME` keeps the state; `next = DECIDED` resolves to COMMITTED, or for
-- kind (c) to ABORTED when the accepted terminal write is not the payout (spec 4.2 preamble).
-- A (c) terminal write (`terminal`) moves to COMMITTING: local acceptance, then E4/E5/E6/E7
-- (spec 4.2 preamble: cells written "-> ABORTED" for a (c) terminal write mean this path).
local SAME = "="
local DECIDED = "<decided>"
TransactionCore.SAME = SAME
TransactionCore.DECIDED = DECIDED

local function go(nextState: string, action: string): any
	return table.freeze({ next = nextState, action = action })
end
local function stay(action: string): any
	return table.freeze({ next = SAME, action = action })
end
local function reject(reason: string): any
	return table.freeze({ next = SAME, reject = reason })
end
local function answer(text: string): any
	return table.freeze({ next = SAME, action = "replay", answer = text })
end
local function terminalWrite(terminal: string, action: string): any
	return table.freeze({ next = "COMMITTING", terminal = terminal, action = action })
end
local function kinds(map: { [string]: any }): any
	local byKind: { [string]: any } = {}
	for key, cell in pairs(map) do
		if key == "ab" then
			byKind.a = cell
			byKind.b = cell
		else
			byKind[key] = cell
		end
	end
	return table.freeze({ byKind = table.freeze(byKind) })
end
local function when(fact: string, yes: any, no: any): any
	return table.freeze({ when = fact, yes = yes, no = no })
end
local function byRead(fact: string, map: { [string]: any }): any
	return table.freeze({ readFact = fact, results = table.freeze(map) })
end

local NA = stay("not-applicable")
local BREACH = table.freeze({ next = SAME, reject = "invariant-breach", action = "freeze-report-live-ops" })
local INVALID = reject("invalid-transition")

local C_CANCEL_OR_ABORT =
	when("deployMayExist", terminalWrite("cancel", "cancelled-deploy-write"), go("ABORTED", "abort"))
local D_ABORT_PROPOSED =
	when("reservationMayExist", go("COMPENSATING", "abort-transform"), go("ABORTED", "abort-transform"))

-- The spec 4.2 table, one entry per (state, event): 7 x 13 = 91 cells.
TransactionCore.TRANSITIONS = table.freeze({
	PROPOSED = table.freeze({
		E1 = kinds({
			ab = stay("not-used"),
			c = go("PREPARED", "deploy-confirmed"),
			d = when("lastReservation", go("PREPARED", "prepare-confirmed"), stay("prepare-confirmed")),
		}),
		E2 = kinds({ ab = go("ABORTED", "abort"), c = C_CANCEL_OR_ABORT, d = D_ABORT_PROPOSED }),
		E3 = kinds({
			ab = go("COMMITTING", "decision-write"),
			c = reject("not-prepared"),
			d = reject("not-prepared"),
		}),
		E4 = INVALID,
		E5 = stay("resolve-reservation-by-read"),
		E6 = when("lastReservation", go("PREPARED", "reservation-confirmed"), stay("reservation-confirmed")),
		E7 = when("abandon", go("ABORTED", "abort"), stay("reissue-same-op-key")),
		E8 = kinds({ ab = stay("no-deadline"), c = C_CANCEL_OR_ABORT, d = D_ABORT_PROPOSED }),
		E9 = kinds({ ab = go("ABORTED", "abort"), c = C_CANCEL_OR_ABORT, d = D_ABORT_PROPOSED }),
		E10 = INVALID,
		E11 = answer("pending"),
		E12 = stay("drop-memory"),
		E13 = kinds({ ab = NA, c = stay("death-ignored-run-not-started"), d = NA }),
	}),
	PREPARED = table.freeze({
		E1 = stay("no-change"),
		E2 = kinds({ c = stay("payload-frozen"), d = go("COMPENSATING", "abort-decision-write") }),
		E3 = kinds({ c = terminalWrite("payout", "decision-write"), d = go("COMMITTING", "decision-write") }),
		E4 = go(DECIDED, "treated-as-E6"),
		E5 = reject("no-decision-issued"),
		E6 = go(DECIDED, "read-shows-committed"),
		E7 = stay("no-change"),
		E8 = kinds({
			c = when("runTerminal", stay("run-terminal-ignored"), terminalWrite("timeout", "timeout-write")),
			d = go("COMPENSATING", "abort-decision-write"),
		}),
		E9 = kinds({
			c = when(
				"runStarted",
				reject("cancel-after-start-open"),
				terminalWrite("cancel", "cancelled-deploy-write")
			),
			d = go("COMPENSATING", "abort-decision-write"),
		}),
		E10 = INVALID,
		E11 = answer("pending"),
		E12 = stay("recovery-owner-continues"),
		E13 = kinds({
			c = when(
				"afterIssue3",
				when("runTerminal", stay("death-ignored"), terminalWrite("death", "death-write")),
				stay("no-effect-q11")
			),
			d = NA,
		}),
	}),
	COMMITTING = table.freeze({
		E1 = stay("no-change"),
		E2 = stay("ignored-logged"),
		E3 = stay("no-second-write"),
		E4 = go(DECIDED, "confirmed"),
		E5 = go("IN_DOUBT", "outcome-unknown"),
		E6 = go(DECIDED, "read-shows-committed"),
		E7 = reject("write-in-flight"),
		E8 = stay("no-change"),
		E9 = reject("too-late"),
		E10 = INVALID,
		E11 = answer("pending"),
		E12 = go("IN_DOUBT", "fencing-failure"),
		E13 = kinds({ ab = NA, c = stay("death-ignored"), d = NA }),
	}),
	IN_DOUBT = table.freeze({
		E1 = stay("no-change"),
		E2 = stay("ignored"),
		E3 = reject("no-new-decision"),
		E4 = go(DECIDED, "confirmed"),
		E5 = stay("retry-read-backoff"),
		E6 = go(DECIDED, "read-shows-committed"),
		E7 = kinds({
			ab = when("sessionHeld", stay("resave-held-and-read"), go("ABORTED", "nothing-durable")),
			c = when(
				"sessionHeld",
				stay("resave-held-and-read"),
				go("PREPARED", "run-non-terminal-escrow-kept")
			),
			d = go("PREPARED", "record-prepared"),
		}),
		E8 = kinds({
			ab = stay("no-change"),
			c = stay("accepted-terminal-kept"),
			d = byRead("abortTransformResult", {
				ABORTED = go("COMPENSATING", "abort-transform"),
				COMMITTED = go("COMMITTED", "abort-transform-lost"),
			}),
		}),
		E9 = reject("too-late"),
		E10 = INVALID,
		E11 = answer("in-doubt"),
		E12 = stay("next-owner-resolves-at-load"),
		E13 = kinds({ ab = NA, c = stay("death-ignored"), d = NA }),
	}),
	COMMITTED = table.freeze({
		E1 = stay("no-change"),
		E2 = stay("no-change"),
		E3 = stay("replay"),
		E4 = stay("no-change"),
		E5 = stay("apply-step-in-doubt"),
		E6 = stay("no-change"),
		E7 = stay("stale-read-reread"),
		E8 = kinds({ ab = stay("no-change"), c = stay("no-change"), d = stay("abort-transform-refuses") }),
		E9 = reject("committed"),
		E10 = INVALID,
		E11 = answer("committed"),
		E12 = stay("next-owner-applies-at-load"),
		E13 = kinds({ ab = NA, c = stay("death-ignored"), d = NA }),
	}),
	COMPENSATING = table.freeze({
		E1 = stay("no-change"),
		E2 = stay("no-change"),
		E3 = reject("aborted"),
		E4 = INVALID,
		E5 = stay("resolve-release-by-read"),
		E6 = BREACH,
		E7 = stay("continue-releasing"),
		E8 = stay("no-change"),
		E9 = stay("no-change"),
		E10 = go("ABORTED", "all-released"),
		E11 = answer("aborted"),
		E12 = stay("release-continues-at-load"),
		E13 = NA,
	}),
	ABORTED = table.freeze({
		E1 = stay("no-change"),
		E2 = stay("no-change"),
		E3 = reject("aborted"),
		E4 = INVALID,
		E5 = stay("no-change"),
		E6 = BREACH,
		E7 = stay("no-change"),
		E8 = stay("no-change"),
		E9 = stay("no-change"),
		E10 = stay("no-change"),
		E11 = answer("aborted"),
		E12 = stay("no-change"),
		E13 = kinds({ ab = NA, c = stay("death-ignored"), d = NA }),
	}),
})

local function resolveCell(cell: any, kind: string, facts: { [string]: any }): any
	local current = cell
	while true do
		if current == nil then
			return nil
		elseif current.byKind then
			current = current.byKind[kind]
		elseif current.when then
			if facts[current.when] then
				current = current.yes
			else
				current = current.no
			end
		elseif current.readFact then
			current = current.results[facts[current.readFact]]
			if current == nil then
				return reject("needs-read-result")
			end
		else
			return current
		end
	end
end

local function isState(value: any): boolean
	return type(value) == "string" and TransactionCore.REPLAY_ANSWER[value] ~= nil
end

-- Raw table lookup: { ok, next, action, answer?, terminal? } or { ok = false, reason }.
-- `terminal` is the accepted (c) terminal write ("payout", "death", "timeout", "cancel").
function TransactionCore.lookup(state: any, event: any, kind: any, facts: any, terminal: any): any
	if not KINDS[kind] then
		return fail("invalid-kind")
	end
	if not isState(state) then
		return fail("invalid-state")
	end
	if not TransactionCore.KIND_STATES[kind][state] then
		return fail("state-not-used-by-kind")
	end
	local row = TransactionCore.TRANSITIONS[state]
	local cell = if type(event) == "string" then row[event] else nil
	if cell == nil then
		return fail("invalid-event")
	end
	local outcome = resolveCell(cell, kind, if type(facts) == "table" then facts else {})
	if outcome == nil then
		return fail("state-not-used-by-kind")
	end
	if outcome.reject then
		return fail(outcome.reject, { next = state, action = outcome.action })
	end
	local nextState = outcome.next
	local accepted = outcome.terminal or terminal
	if nextState == SAME then
		nextState = state
	elseif nextState == DECIDED then
		if kind == "c" and accepted ~= nil and accepted ~= "payout" then
			nextState = "ABORTED"
		else
			nextState = "COMMITTED"
		end
	end
	if not TransactionCore.KIND_STATES[kind][nextState] then
		return fail("state-not-used-by-kind")
	end
	return {
		ok = true,
		next = nextState,
		action = outcome.action,
		answer = outcome.answer,
		terminal = outcome.terminal,
	}
end

-- Pure stepper over a tx record `{ kind, state, terminal? }`; returns a NEW record.
-- { ok = true, tx, action, answer?, changed } or { ok = false, reason, tx (unchanged copy) }.
function TransactionCore.step(tx: any, event: any, facts: any): any
	if type(tx) ~= "table" then
		return fail("invalid-tx")
	end
	local copy = table.clone(tx)
	local found = TransactionCore.lookup(tx.state, event, tx.kind, facts, tx.terminal)
	if not found.ok then
		found.tx = copy
		return found
	end
	local nextTx = table.clone(tx)
	nextTx.state = found.next
	if found.terminal ~= nil then
		nextTx.terminal = found.terminal
	elseif found.next == "PREPARED" and tx.state ~= "PREPARED" then
		-- (c): a terminal accepted in memory but lost with the session is not replayed.
		nextTx.terminal = nil
	end
	return {
		ok = true,
		tx = nextTx,
		action = found.action,
		answer = found.answer,
		changed = found.next ~= tx.state,
	}
end

-- Profile Tx section (spec 5.2) --------------------------------------------------------------

function TransactionCore.newSection(): any
	return { SchemaVersion = TransactionCore.SCHEMA_VERSION, applied = {}, pending = {}, receipts = {} }
end

local function validSection(section: any): boolean
	return type(section) == "table"
		and section.SchemaVersion == TransactionCore.SCHEMA_VERSION
		and type(section.applied) == "table"
		and type(section.pending) == "table"
		and type(section.receipts) == "table"
end

local function copySection(section: any): any
	local copy = table.clone(section)
	copy.applied = table.clone(section.applied)
	copy.pending = table.clone(section.pending)
	copy.receipts = table.clone(section.receipts)
	return copy
end

local function validValue(value: any): boolean
	if type(value) ~= "table" or not isInt(value.revision) or type(value.counts) ~= "table" then
		return false
	end
	for id, n in pairs(value.counts) do
		if not isId(id) or not isInt(n) or n < 0 or n > MAX_COUNT then
			return false
		end
	end
	return true
end

local function copyValue(value: any): any
	local copy = table.clone(value)
	copy.counts = table.clone(value.counts)
	return copy
end

function TransactionCore.newValue(counts: any, revision: any): any
	return { revision = revision or 0, counts = table.clone(counts or {}) }
end

function TransactionCore.isRecorded(section: any, opKey: any): boolean
	if not validSection(section) then
		return false
	end
	for _, op in ipairs(section.applied) do
		if op.opKey == opKey then
			return true
		end
	end
	return false
end

local function findApplied(section: any, opKey: string): any
	for _, op in ipairs(section.applied) do
		if op.opKey == opKey then
			return op
		end
	end
	return nil
end

local function hasAppliedFor(section: any, prefix: string): boolean
	for _, op in ipairs(section.applied) do
		if string.sub(op.opKey, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

local function findPendingIndex(section: any, txId: any): number?
	for i, entry in ipairs(section.pending) do
		if entry.txId == txId then
			return i
		end
	end
	return nil
end

function TransactionCore.findPending(section: any, txId: any): any
	if not validSection(section) then
		return nil
	end
	local index = findPendingIndex(section, txId)
	return if index then section.pending[index] else nil
end

function TransactionCore.hasReceipt(section: any, purchaseKey: any): boolean
	if not validSection(section) then
		return false
	end
	for _, record in ipairs(section.receipts) do
		if record.purchaseKey == purchaseKey then
			return true
		end
	end
	return false
end

local function youngCount(section: any, now: number, c: any): number
	local cutoff = now - retentionOf(c)
	local n = 0
	for _, op in ipairs(section.applied) do
		if op.at >= cutoff then
			n += 1
		end
	end
	return n
end

-- Applied entries still inside the retention window H + 2S (never evicted). nil for a
-- malformed section, a non-integer clock or a config not made by makeConfig.
function TransactionCore.youngAppliedCount(section: any, now: any, config: any): number?
	local c = configOf(config)
	if c == nil or not validSection(section) or not isInt(now) then
		return nil
	end
	return youngCount(section, now, c)
end

-- H1: the applied records an admission keeps (at >= now - (H + 2S)), as a fresh list. The
-- same rule as compact and as applyReceipt's receipt pruning; records younger than H + 2S are
-- never dropped, so a NEW request with a pruned op key's txId is already `stale-tx` (spec 3.4).
local function prunedApplied(section: any, now: number, c: any): { any }
	local cutoff = now - retentionOf(c)
	local kept = {}
	for _, op in ipairs(section.applied) do
		if op.at >= cutoff then
			table.insert(kept, op)
		end
	end
	return kept
end

-- A new tx needs one future applied slot; every recorded pending entry already holds one.
-- `applied` is the pruned list (H1), so its length is the young count.
local function appliedFull(applied: { any }, section: any, c: any): boolean
	return #applied + #section.pending + 1 > c.appliedLimit
end

-- Compaction (spec 5.5): drops applied records older than H + 2S and receipts older than the
-- receipt retention. Never touches pending entries.
function TransactionCore.compact(section: any, now: any, config: any): any
	if not validSection(section) then
		return fail("malformed-section")
	end
	if not isInt(now) then
		return fail("invalid-clock")
	end
	local c = configOf(config)
	if c == nil then
		return fail("invalid-config")
	end
	local copy = copySection(section)
	local appliedCutoff = now - retentionOf(c)
	local receiptCutoff = now - c.receiptRetentionSeconds
	copy.applied = {}
	for _, op in ipairs(section.applied) do
		if op.at >= appliedCutoff then
			table.insert(copy.applied, op)
		end
	end
	copy.receipts = {}
	for _, record in ipairs(section.receipts) do
		if record.at >= receiptCutoff then
			table.insert(copy.receipts, record)
		end
	end
	return { ok = true, section = copy }
end

-- Shared argument checks. Fencing (spec 4.5): the writer's epoch must equal the held epoch.
local function commonChecks(section: any, value: any, args: any): string?
	if not validSection(section) then
		return "malformed-section"
	end
	if not validValue(value) then
		return "malformed-value"
	end
	if type(args) ~= "table" or not isInt(args.now) then
		return "invalid-clock"
	end
	if not isInt(args.epoch) or not isInt(args.heldEpoch) then
		return "invalid-epoch"
	end
	if args.epoch ~= args.heldEpoch then
		return "stale-epoch"
	end
	return nil
end

-- Kind (a): single-profile atomic mutation (spec 3.6 (a)). Order: shape, age/skew (NEW txId),
-- epoch, terms, replay (op key already recorded), revision, applied-full, plan, write.
-- args: { txId, participantKey, terms, expectedRevision, epoch, heldEpoch, now, config }.
-- Success: { ok, section, value, opKey, termsHash, state = "COMMITTING" } (local acceptance);
-- replay: { ok, replayed = true, answer = "committed", section, value } with no effect.
function TransactionCore.applyAtomic(section: any, value: any, args: any): any
	local problem = commonChecks(section, value, args)
	if problem then
		return fail(problem)
	end
	local c = configOf(args.config)
	if c == nil then
		return fail("invalid-config")
	end
	local fresh = TransactionCore.checkFresh(args.txId, args.now, c)
	if not fresh.ok then
		return fresh
	end
	local key = TransactionCore.opKey(args.txId, args.participantKey, "apply")
	if not key.ok then
		return key
	end
	local checked = TransactionCore.validateTerms(args.terms, c)
	if not checked.ok then
		return checked
	end
	local terms = args.terms
	if terms.kind ~= "a" or terms.createdAt ~= fresh.createdAt then
		return fail("terms-invalid")
	end
	local participant = terms.participants[args.participantKey]
	local count = 0
	for _ in pairs(terms.participants) do
		count += 1
	end
	if participant == nil or count ~= 1 then
		return fail("terms-invalid")
	end
	local recorded = findApplied(section, key.opKey)
	if recorded then
		if recorded.termsHash ~= checked.termsHash then
			return fail("terms-mismatch")
		end
		return {
			ok = true,
			replayed = true,
			answer = "committed",
			opKey = key.opKey,
			section = copySection(section),
			value = copyValue(value),
		}
	end
	if args.expectedRevision ~= value.revision then
		return fail("stale-revision")
	end
	local kept = prunedApplied(section, args.now, c)
	if appliedFull(kept, section, c) then
		return fail("applied-full")
	end
	local nextValue = copyValue(value)
	for id, delta in pairs(participant.deltas) do
		local n = (nextValue.counts[id] or 0) + delta
		if n < 0 then
			return fail("insufficient", { id = id })
		end
		if n > MAX_COUNT then
			return fail("quantity-overflow", { id = id })
		end
		nextValue.counts[id] = if n == 0 then nil else n
	end
	nextValue.revision += 1
	local nextSection = copySection(section)
	nextSection.applied = kept
	table.insert(nextSection.applied, {
		opKey = key.opKey,
		kind = "a",
		termsHash = checked.termsHash,
		at = args.now,
		epoch = args.epoch,
	})
	return {
		ok = true,
		section = nextSection,
		value = nextValue,
		opKey = key.opKey,
		termsHash = checked.termsHash,
		state = "COMMITTING",
	}
end

-- Reservation / prepare entry (spec 5.2 PendingEntry, plus `kind`). NEW txId: age-checked.
-- Reserved amounts: `reserve` (role escrow) or the participant's negative deltas.
-- args: { txId, participantKey, terms, epoch, heldEpoch, now, config }.
function TransactionCore.reserve(section: any, value: any, args: any): any
	local problem = commonChecks(section, value, args)
	if problem then
		return fail(problem)
	end
	local c = configOf(args.config)
	if c == nil then
		return fail("invalid-config")
	end
	local fresh = TransactionCore.checkFresh(args.txId, args.now, c)
	if not fresh.ok then
		return fresh
	end
	local key = TransactionCore.opKey(args.txId, args.participantKey, "reserve")
	if not key.ok then
		return key
	end
	local checked = TransactionCore.validateTerms(args.terms, c)
	if not checked.ok then
		return checked
	end
	local terms = args.terms
	if
		terms.kind == "a"
		or terms.kind == "b"
		or terms.createdAt ~= fresh.createdAt
		or terms.deadline == nil
	then
		return fail("terms-invalid")
	end
	local participant = terms.participants[args.participantKey]
	if participant == nil then
		return fail("terms-invalid")
	end
	local existing = TransactionCore.findPending(section, args.txId)
	if existing then
		if existing.termsHash ~= checked.termsHash then
			return fail("terms-mismatch")
		end
		return {
			ok = true,
			replayed = true,
			answer = "pending",
			section = copySection(section),
			value = copyValue(value),
		}
	end
	if hasAppliedFor(section, args.txId .. ":" .. args.participantKey .. ":") then
		return fail("tx-resolved")
	end
	if #section.pending >= c.pendingLimit then
		return fail("pending-full")
	end
	local kept = prunedApplied(section, args.now, c)
	if appliedFull(kept, section, c) then
		return fail("applied-full")
	end
	local reserved: { [string]: number } = {}
	if participant.reserve then
		for id, n in pairs(participant.reserve) do
			reserved[id] = n
		end
	else
		for id, delta in pairs(participant.deltas) do
			if delta < 0 then
				reserved[id] = -delta
			end
		end
	end
	local nextValue = copyValue(value)
	for id, n in pairs(reserved) do
		local have = nextValue.counts[id] or 0
		if have < n then
			return fail("insufficient", { id = id })
		end
		nextValue.counts[id] = if have == n then nil else have - n
	end
	nextValue.revision += 1
	local nextSection = copySection(section)
	nextSection.applied = kept
	table.insert(nextSection.pending, {
		txId = args.txId,
		kind = terms.kind,
		termsHash = checked.termsHash,
		role = participant.role,
		reserved = table.freeze(reserved),
		deadline = terms.deadline,
		epoch = args.epoch,
		state = "PREPARED",
	})
	return {
		ok = true,
		section = nextSection,
		value = nextValue,
		opKey = key.opKey,
		termsHash = checked.termsHash,
	}
end

-- Resolution of a RECORDED pending entry (spec 3.4): exempt from the age check; removes the
-- entry and adds the op record `<txId>:<participantKey>:<step>` in the same returned value.
-- `returned` (<= reserved, per id) goes back to counts, `credit` is added, the rest of the
-- reserved amounts is consumed (`consumed` in the result: a debit or a documented sink).
-- No pending entry -> `no-pending-entry` (nothing applied, spec 6.3); an op record already
-- present with no entry -> replay, no effect.
-- args: { txId, participantKey, step, termsHash, returned?, credit?, epoch, heldEpoch, now }.
function TransactionCore.settlePending(section: any, value: any, args: any): any
	local problem = commonChecks(section, value, args)
	if problem then
		return fail(problem)
	end
	local key = TransactionCore.opKey(args.txId, args.participantKey, args.step)
	if not key.ok then
		return key
	end
	local index = findPendingIndex(section, args.txId)
	if index == nil then
		local recorded = findApplied(section, key.opKey)
		if recorded and recorded.termsHash == args.termsHash then
			return {
				ok = true,
				replayed = true,
				opKey = key.opKey,
				section = copySection(section),
				value = copyValue(value),
			}
		end
		return fail("no-pending-entry")
	end
	local entry = section.pending[index]
	if entry.termsHash ~= args.termsHash then
		return fail("terms-mismatch")
	end
	local returned = args.returned or {}
	local credit = args.credit or {}
	if type(returned) ~= "table" or type(credit) ~= "table" then
		return fail("invalid-settlement")
	end
	for id, n in pairs(returned) do
		if not isInt(n) or n < 0 or n > (entry.reserved[id] or 0) then
			return fail("invalid-settlement", { id = id })
		end
	end
	for id, n in pairs(credit) do
		if not isId(id) or not isInt(n) or n < 1 or n > MAX_COUNT then
			return fail("invalid-settlement", { id = id })
		end
	end
	local nextValue = copyValue(value)
	local consumed: { [string]: number } = {}
	for id, n in pairs(entry.reserved) do
		local back = returned[id] or 0
		if n - back > 0 then
			consumed[id] = n - back
		end
	end
	local function add(id: string, n: number): boolean
		local total = (nextValue.counts[id] or 0) + n
		if total > MAX_COUNT then
			return false
		end
		nextValue.counts[id] = if total == 0 then nil else total
		return true
	end
	for id, n in pairs(returned) do
		if not add(id, n) then
			return fail("quantity-overflow", { id = id })
		end
	end
	for id, n in pairs(credit) do
		if not add(id, n) then
			return fail("quantity-overflow", { id = id })
		end
	end
	nextValue.revision += 1
	local nextSection = copySection(section)
	table.remove(nextSection.pending, index)
	table.insert(nextSection.applied, {
		opKey = key.opKey,
		kind = entry.kind,
		termsHash = entry.termsHash,
		at = args.now,
		epoch = args.epoch,
	})
	return {
		ok = true,
		section = nextSection,
		value = nextValue,
		opKey = key.opKey,
		consumed = consumed,
	}
end

-- Apply or release a recorded pending entry against full terms (kind (d) participant step).
-- decision "apply": reserved amounts are consumed, the participant's positive deltas credited.
-- decision "release": reserved amounts are returned, nothing credited.
-- args: { txId, participantKey, decision, terms, epoch, heldEpoch, now, config }.
function TransactionCore.resolvePending(section: any, value: any, args: any): any
	if type(args) ~= "table" or (args.decision ~= "apply" and args.decision ~= "release") then
		return fail("invalid-decision")
	end
	local checked = TransactionCore.validateTerms(args.terms, args.config)
	if not checked.ok then
		return checked
	end
	local participant = args.terms.participants[args.participantKey]
	if participant == nil then
		return fail("terms-invalid")
	end
	local returned: { [string]: number } = {}
	local credit: { [string]: number } = {}
	local entry = validSection(section) and TransactionCore.findPending(section, args.txId) or nil
	if args.decision == "apply" then
		for id, delta in pairs(participant.deltas) do
			if delta > 0 then
				credit[id] = delta
			end
		end
	elseif entry ~= nil then
		for id, n in pairs(entry.reserved) do
			returned[id] = n
		end
	end
	return TransactionCore.settlePending(section, value, {
		txId = args.txId,
		participantKey = args.participantKey,
		step = args.decision,
		termsHash = checked.termsHash,
		returned = returned,
		credit = credit,
		epoch = args.epoch,
		heldEpoch = args.heldEpoch,
		now = args.now,
	})
end

-- Kind (b): platform receipt (spec 3.6 (b)). Dedupe key is the platform PurchaseId.
-- Known key -> { ok, replayed, result = "duplicate" } with no effect. A list full of entries
-- inside the retention window -> { ok = false, reason = "receipt-list-full",
-- answer = "NotProcessedYet" } (fail closed, nothing granted, nothing evicted). Otherwise grant
-- and record go into one returned value (local acceptance, result = "accepted"); entries older
-- than the retention window are compacted in the same step. "PurchaseGranted" is the adapter's
-- answer after an uncached read confirms the record, never this function's.
-- args: { purchaseKey, grant = {[id]=int}, epoch, heldEpoch, now, config }.
function TransactionCore.applyReceipt(section: any, value: any, args: any): any
	local problem = commonChecks(section, value, args)
	if problem then
		return fail(problem, { answer = "NotProcessedYet" })
	end
	local c = configOf(args.config)
	if c == nil then
		return fail("invalid-config", { answer = "NotProcessedYet" })
	end
	local purchaseKey = args.purchaseKey
	if type(purchaseKey) ~= "string" or #purchaseKey < 1 or #purchaseKey > c.maxPurchaseKeyLength then
		return fail("invalid-purchase-key", { answer = "NotProcessedYet" })
	end
	if TransactionCore.hasReceipt(section, purchaseKey) then
		return {
			ok = true,
			replayed = true,
			result = "duplicate",
			section = copySection(section),
			value = copyValue(value),
		}
	end
	local okGrant = validCountMap(args.grant, false, c.maxDeltaLines)
	if not okGrant then
		return fail("invalid-grant", { answer = "NotProcessedYet" })
	end
	local cutoff = args.now - c.receiptRetentionSeconds
	local kept = {}
	for _, record in ipairs(section.receipts) do
		if record.at >= cutoff then
			table.insert(kept, record)
		end
	end
	if #kept >= c.receiptLimit then
		return fail("receipt-list-full", { answer = "NotProcessedYet" })
	end
	local nextValue = copyValue(value)
	for id, n in pairs(args.grant) do
		local total = (nextValue.counts[id] or 0) + n
		if total > MAX_COUNT then
			return fail("quantity-overflow", { id = id, answer = "NotProcessedYet" })
		end
		nextValue.counts[id] = total
	end
	nextValue.revision += 1
	local nextSection = copySection(section)
	table.insert(kept, { purchaseKey = purchaseKey, at = args.now, epoch = args.epoch })
	nextSection.receipts = kept
	return { ok = true, result = "accepted", section = nextSection, value = nextValue }
end

-- checkSection (T05 preparation, spec 7.2) ---------------------------------------------------
--
-- The single deep validator of a persisted `Tx` section (a read result). Field sets, enums and
-- caps are the ones this module's own writers produce:
--   section      exactly { SchemaVersion = SCHEMA_VERSION, applied, pending, receipts }
--   AppliedOp    exactly { opKey, kind, termsHash, at, epoch }; kind "a" (applyAtomic) or the
--                pending kind copied by settlePending ("c", "d")
--   PendingEntry exactly { txId, kind, termsHash, role, reserved, deadline, epoch, state };
--                kind "c" or "d" (reserve refuses "a"/"b"), role one of ROLES (incl.
--                "mint-target" and "escrow"), state "PREPARED" (the only state reserve writes),
--                reserved a count map of <= MAX_DELTA_LINES_CEILING lines, values 1..1e9
--   ReceiptRecord exactly { purchaseKey, at, epoch }
-- Lists are dense arrays with keys exactly 1..n and n <= STRUCT_MAX_* (never the admission
-- config). Numbers are exact integers (|x| <= 2^52; no NaN, no infinity); deadline >= 0. Unique
-- txIds, opKeys and purchaseKeys; #applied + #pending <= STRUCT_MAX_APPLIED (every pending
-- entry holds an applied slot); no pending txId has an applied record `<txId>:...` (spec 3.4: it
-- would be resolved twice). With `nowSeconds`, no record or pending txId may be newer than
-- now + S (S from `config`, default config when nil).
-- Bounded: no recursion, every loop stops at its cap; plain tables only (a metatable is refused).
-- Never throws: { ok = true } or { ok = false, reason, list?, index?, field? }.

local SECTION_FIELDS = { SchemaVersion = true, applied = true, pending = true, receipts = true }
local APPLIED_FIELDS = { opKey = true, kind = true, termsHash = true, at = true, epoch = true }
local PENDING_FIELDS = {
	txId = true,
	kind = true,
	termsHash = true,
	role = true,
	reserved = true,
	deadline = true,
	epoch = true,
	state = true,
}
local RECEIPT_FIELDS = { purchaseKey = true, at = true, epoch = true }
local APPLIED_KINDS = { a = true, c = true, d = true }
local PENDING_KINDS = { c = true, d = true }
local PENDING_STATES = { PREPARED = true }

local function plainTable(value: any): boolean
	return type(value) == "table" and getmetatable(value) == nil
end

-- Exactly the fields of `fields` (n of them), no others.
local function exactFields(record: any, fields: { [string]: boolean }, n: number): boolean
	local seen = 0
	for k in pairs(record) do
		if type(k) ~= "string" or fields[k] == nil then
			return false
		end
		seen += 1
		if seen > n then
			return false
		end
	end
	return seen == n
end

-- Dense list check: keys exactly 1..n with n <= cap. Returns (n?, reason?).
local function denseLength(list: any, cap: number): (number?, string?)
	if not plainTable(list) then
		return nil, "malformed-list"
	end
	local n, maxKey = 0, 0
	for k in pairs(list) do
		if type(k) ~= "number" or not isInt(k) or k < 1 then
			return nil, "non-integer-key"
		end
		n += 1
		if n > cap then
			return nil, "over-structural-cap"
		end
		if k > maxKey then
			maxKey = k
		end
	end
	if maxKey ~= n then
		return nil, "sparse-list"
	end
	return n, nil
end

local function validHash(value: any): boolean
	return type(value) == "string" and #value >= 1 and #value <= TransactionCore.MAX_TERMS_HASH_LENGTH
end

-- `<txId>:<participantKey>:<step>` as written by opKey(); returns the txId or nil.
local function opKeyTxId(value: any): string?
	if type(value) ~= "string" or #value > TransactionCore.MAX_OP_KEY_LENGTH then
		return nil
	end
	local idLength = TransactionCore.TX_ID_LENGTH
	local txId = string.sub(value, 1, idLength)
	if not TransactionCore.isValidTxId(txId) or string.sub(value, idLength + 1, idLength + 1) ~= ":" then
		return nil
	end
	local participantKey, stepName = string.match(string.sub(value, idLength + 2), "^([^:]+):([^:]+)$")
	if not isKeyPart(participantKey) or not isKeyPart(stepName) then
		return nil
	end
	return txId
end

local function validReserved(map: any): boolean
	if not plainTable(map) then
		return false
	end
	local lines = 0
	for id, n in pairs(map) do
		lines += 1
		if lines > TransactionCore.MAX_DELTA_LINES_CEILING then
			return false
		end
		if not isId(id) or not isInt(n) or n < 1 or n > MAX_COUNT then
			return false
		end
	end
	return true
end

local function sectionCheck(section: any, nowSeconds: any, config: any): any
	if section == nil then
		return fail("missing-section")
	end
	if not plainTable(section) then
		return fail("malformed-section")
	end
	local future: number = math.huge
	if nowSeconds ~= nil then
		if not isInt(nowSeconds) then
			return fail("invalid-clock")
		end
		local c = configOf(config)
		if c == nil then
			return fail("invalid-config")
		end
		future = nowSeconds + c.skewSeconds
	elseif config ~= nil and configOf(config) == nil then
		return fail("invalid-config")
	end
	for k in pairs(section) do
		if type(k) ~= "string" or SECTION_FIELDS[k] == nil then
			return fail("unknown-field", { list = "section" })
		end
	end
	if rawget(section, "SchemaVersion") ~= TransactionCore.SCHEMA_VERSION then
		return fail("schema-version")
	end
	local applied = rawget(section, "applied")
	local pending = rawget(section, "pending")
	local receipts = rawget(section, "receipts")
	local nApplied, appliedReason = denseLength(applied, TransactionCore.STRUCT_MAX_APPLIED)
	if nApplied == nil then
		return fail(appliedReason :: string, { list = "applied" })
	end
	local nPending, pendingReason = denseLength(pending, TransactionCore.STRUCT_MAX_PENDING)
	if nPending == nil then
		return fail(pendingReason :: string, { list = "pending" })
	end
	local nReceipts, receiptReason = denseLength(receipts, TransactionCore.STRUCT_MAX_RECEIPTS)
	if nReceipts == nil then
		return fail(receiptReason :: string, { list = "receipts" })
	end
	if nApplied + nPending > TransactionCore.STRUCT_MAX_APPLIED then
		return fail("over-structural-cap", { list = "applied" })
	end
	local function tooNew(t: number): boolean
		return t > future
	end

	local appliedTxIds: { [string]: boolean } = {}
	local opKeys: { [string]: boolean } = {}
	for i = 1, nApplied do
		local op = rawget(applied, i)
		local function bad(field: string): any
			return fail("malformed-record", { list = "applied", index = i, field = field })
		end
		if not plainTable(op) or not exactFields(op, APPLIED_FIELDS, 5) then
			return bad("fields")
		end
		local key = rawget(op, "opKey")
		local txId = opKeyTxId(key)
		if txId == nil then
			return bad("opKey")
		end
		if not APPLIED_KINDS[rawget(op, "kind")] then
			return bad("kind")
		end
		if not validHash(rawget(op, "termsHash")) then
			return bad("termsHash")
		end
		local at = rawget(op, "at")
		if not isInt(at) then
			return bad("at")
		end
		if not isInt(rawget(op, "epoch")) then
			return bad("epoch")
		end
		if tooNew(at) then
			return fail("record-from-future", { list = "applied", index = i })
		end
		if opKeys[key] then
			return fail("duplicate-key", { list = "applied", index = i })
		end
		opKeys[key] = true
		appliedTxIds[txId :: string] = true
	end

	local txIds: { [string]: boolean } = {}
	for i = 1, nPending do
		local entry = rawget(pending, i)
		local function bad(field: string): any
			return fail("malformed-record", { list = "pending", index = i, field = field })
		end
		if not plainTable(entry) or not exactFields(entry, PENDING_FIELDS, 8) then
			return bad("fields")
		end
		local txId = rawget(entry, "txId")
		local parsed = TransactionCore.parseTxId(txId)
		if not parsed.ok then
			return bad("txId")
		end
		if not PENDING_KINDS[rawget(entry, "kind")] then
			return bad("kind")
		end
		if not validHash(rawget(entry, "termsHash")) then
			return bad("termsHash")
		end
		if not ROLES[rawget(entry, "role")] then
			return bad("role")
		end
		if not validReserved(rawget(entry, "reserved")) then
			return bad("reserved")
		end
		local deadline = rawget(entry, "deadline")
		if not isInt(deadline) or deadline < 0 then
			return bad("deadline")
		end
		if not isInt(rawget(entry, "epoch")) then
			return bad("epoch")
		end
		if not PENDING_STATES[rawget(entry, "state")] then
			return bad("state")
		end
		if tooNew(parsed.createdAt) then
			return fail("record-from-future", { list = "pending", index = i })
		end
		if txIds[txId] then
			return fail("duplicate-key", { list = "pending", index = i })
		end
		txIds[txId] = true
		if appliedTxIds[txId] then
			return fail("pending-already-applied", { list = "pending", index = i })
		end
	end

	local purchaseKeys: { [string]: boolean } = {}
	for i = 1, nReceipts do
		local record = rawget(receipts, i)
		local function bad(field: string): any
			return fail("malformed-record", { list = "receipts", index = i, field = field })
		end
		if not plainTable(record) or not exactFields(record, RECEIPT_FIELDS, 3) then
			return bad("fields")
		end
		local key = rawget(record, "purchaseKey")
		if type(key) ~= "string" or #key < 1 or #key > TransactionCore.MAX_PURCHASE_KEY_CEILING then
			return bad("purchaseKey")
		end
		local at = rawget(record, "at")
		if not isInt(at) then
			return bad("at")
		end
		if not isInt(rawget(record, "epoch")) then
			return bad("epoch")
		end
		if tooNew(at) then
			return fail("record-from-future", { list = "receipts", index = i })
		end
		if purchaseKeys[key] then
			return fail("duplicate-key", { list = "receipts", index = i })
		end
		purchaseKeys[key] = true
	end
	return { ok = true }
end

function TransactionCore.checkSection(section: any, nowSeconds: any, config: any): any
	local ok, result = pcall(sectionCheck, section, nowSeconds, config)
	if not ok or type(result) ~= "table" then
		-- Defence in depth only; the checks above are written not to raise. Tests assert this
		-- reason never appears for fuzzed input.
		return fail("internal-error")
	end
	return result
end

return TransactionCore
