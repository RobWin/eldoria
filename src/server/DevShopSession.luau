--!strict
-- Studio-only TEST SHOP session (docs/PLAYTEST-SHOP.md). Used only when RunService:IsStudio().
-- Pure: no Roblox APIs, no imports. PolicyGate, ProductCatalog and ReceiptLedger are injected.
-- Everything here is a fake: fixture items, fake ids, TEST prices and an in-memory store that
-- lives only as long as the session. The real inventory is never touched.
-- Policy: deps.realPolicy() returns the real PolicyService info (a synchronous read of an already
-- fetched value; it errors or returns a non-table when the lookup failed, which fails closed). The
-- tester's simulated mode can only TIGHTEN that result, never loosen or replace it.
-- handle() never yields, so the pending check and the receipt cannot interleave with another call.
-- Simplifications: the pass runs through the same simulated receipt path as developer products,
-- The policy/availability gate applies to new buys only: a replay redelivers an existing (already
-- paid) receipt and goes straight to the ReceiptLedger.
-- A buy answered NotProcessedYet stays pending for its key until a replay is granted.

export type Deps = {
	policyGate: any,
	catalog: any,
	ledger: any,
	playerId: number,
	realPolicy: () -> any,
}
export type Reply = { ok: boolean, reason: string, view: any }
export type Session = {
	handle: (request: any) -> Reply,
	view: () -> any,
	capeVisible: () -> boolean,
}

local DevShopSession = {}

local ENVIRONMENT = "test"
local LOG_LIMIT = 8

local ENTRIES: { any } = {
	{
		key = "test_cape",
		productClass = "developerProduct",
		itemDefId = "devshop_cape",
		contents = "cosmetic",
		benefit = "Cape (looks only)",
		duration = "permanent",
		uses = 1,
		enabled = true,
		productIds = { [ENVIRONMENT] = 1001 },
	},
	{
		key = "test_potions",
		productClass = "developerProduct",
		itemDefId = "devshop_potion",
		contents = "consumable",
		benefit = "Potion, 3 uses",
		duration = "until used up",
		uses = 3,
		earnableAlternative = "Can be crafted in game",
		enabled = true,
		productIds = { [ENVIRONMENT] = 1002 },
	},
	{
		key = "test_pass",
		productClass = "pass",
		contents = "access",
		benefit = "Access (permanent)",
		duration = "permanent",
		earnableAlternative = "Unlockable through quests",
		enabled = true,
		productIds = { [ENVIRONMENT] = 1003 },
	},
	{
		key = "test_random",
		productClass = "developerProduct",
		contents = "random",
		benefit = "TEST random crate (deliberately forbidden)",
		duration = "one time",
		uses = 1,
		earnableAlternative = "none",
		enabled = true,
		productIds = { [ENVIRONMENT] = 1004 },
	},
}

-- Fixture definitions only; deliberately not taken from ItemData.
local ITEMS: { [string]: any } = {
	devshop_cape = { tradeable = false },
	devshop_potion = { tradeable = false },
}

local TEST_PRICES: { [string]: number } = {
	test_cape = 10,
	test_potions = 5,
	test_pass = 50,
	test_random = 1,
}

local POLICY_MODES: { [string]: boolean } = { allowed = true, restricted = true, lookupFails = true }
local STORE_MODES: { [string]: boolean } = { committed = true, unknownLanded = true, unknownLost = true }

-- action -> the single extra field it takes (false: none).
local ACTIONS: { [string]: string | boolean } = {
	view = false,
	buy = "key",
	replay = false,
	setPolicy = "mode",
	setStore = "mode",
}

-- The real result first (an error or a non-table there fails closed whatever the mode is); the mode
-- may only tighten it.
local function fetchPolicy(mode: string, realPolicy: () -> any): any
	if mode == "lookupFails" then
		error("simulated PolicyService lookup failure")
	end
	local real = realPolicy()
	if type(real) ~= "table" then
		error("no real policy info")
	end
	if mode == "restricted" then
		local tightened = table.clone(real)
		tightened.IsSubjectToChinaPolicies = true
		tightened.ArePaidRandomItemsRestricted = true
		return tightened
	end
	return real
end

-- Cosmetics and passes are bought once. Consumables can be bought again.
local function singlePurchase(entry: any): boolean
	return entry.productClass == "pass" or entry.contents == "cosmetic"
end

local function getItem(itemDefId: string): any
	return ITEMS[itemDefId]
end

local function findEntry(key: string): any
	for _, entry in ENTRIES do
		if entry.key == key then
			return entry
		end
	end
	return nil
end

function DevShopSession.new(deps: Deps): Session
	local policyMode = "allowed"
	local storeMode = "committed"
	local committed: { [string]: boolean } = {}
	local owned: { [string]: number } = {}
	local uses: { [string]: number } = {}
	local grantCount = 0
	local receiptCount = 0
	local processedCount = 0
	local lastReceipt: any = nil
	local lastKey: string? = nil
	local lastProcessedId = "-"
	-- Oldest first, at most one per key.
	local pending: { { key: string, receipt: any } } = {}
	local lastLedger = "-"
	local lastStore = "-"
	local log: { string } = {}

	local function note(message: string)
		table.insert(log, message)
		while #log > LOG_LIMIT do
			table.remove(log, 1)
		end
	end

	local store = {
		commit = function(receipt: any, grant: any): string
			local result
			if committed[receipt.PurchaseId] then
				result = "duplicate"
			elseif storeMode == "unknownLost" then
				result = "unknown"
			else
				committed[receipt.PurchaseId] = true
				grantCount += 1
				owned[grant.key] = (owned[grant.key] or 0) + 1
				if grant.uses ~= nil then
					uses[grant.key] = (uses[grant.key] or 0) + grant.uses
				end
				result = if storeMode == "unknownLanded" then "unknown" else "committed"
			end
			lastStore = result
			return result
		end,
	}

	local products: { [number]: any } = {}
	for _, entry in ENTRIES do
		if deps.catalog.validate(entry, getItem).ok then
			products[entry.productIds[ENVIRONMENT]] = {
				key = entry.key,
				uses = if entry.contents == "consumable" then entry.uses else nil,
			}
		end
	end

	local ledger = deps.ledger.new({
		products = products,
		store = store,
		isPlayerAvailable = function(playerId: number): boolean
			return playerId == deps.playerId
		end,
	})

	local function availability(entry: any): any
		local decision = deps.policyGate.evaluate(function()
			return fetchPolicy(policyMode, deps.realPolicy)
		end)
		return deps.catalog.availability(entry, function(productClass: string): boolean
			-- true stands for the owner approval, which only this test shop simulates.
			return deps.policyGate.canSellProduct(decision, productClass, true)
		end, function(): number?
			return TEST_PRICES[entry.key]
		end, getItem)
	end

	local function pendingIndex(key: string): number?
		for index, item in pending do
			if item.key == key then
				return index
			end
		end
		return nil
	end

	local function view(): any
		local entries = {}
		for _, entry in ENTRIES do
			local state = availability(entry)
			local validation = deps.catalog.validate(entry, getItem)
			table.insert(entries, {
				key = entry.key,
				benefit = entry.benefit,
				productClass = entry.productClass,
				available = state.available,
				reason = state.reason,
				price = state.displayPrice,
				problems = table.concat(validation.problems, "; "),
				owned = owned[entry.key] or 0,
				uses = uses[entry.key] or 0,
				contents = entry.contents,
				duration = entry.duration,
				usesPerPurchase = entry.uses,
				earnableAlternative = entry.earnableAlternative,
				pending = pendingIndex(entry.key) ~= nil,
			})
		end
		return {
			entries = entries,
			policyMode = policyMode,
			storeMode = storeMode,
			grantCount = grantCount,
			processedCount = processedCount,
			hasReceipt = lastReceipt ~= nil,
			lastPurchaseId = lastProcessedId,
			lastLedger = lastLedger,
			lastStore = lastStore,
			log = table.clone(log),
		}
	end

	local function reply(ok: boolean, reason: string): Reply
		return { ok = ok, reason = reason, view = view() }
	end

	local function process(key: string, receipt: any, what: string): Reply
		processedCount += 1
		lastProcessedId = receipt.PurchaseId
		lastStore = "-"
		lastLedger = ledger:process(receipt)
		note(string.format("%s %s: Store=%s, Ledger=%s", what, receipt.PurchaseId, lastStore, lastLedger))
		local index = pendingIndex(key)
		if lastLedger == "PurchaseGranted" then
			if index ~= nil and pending[index].receipt == receipt then
				table.remove(pending, index)
			end
		elseif index == nil then
			table.insert(pending, { key = key, receipt = receipt })
		end
		return reply(true, lastLedger)
	end

	local function blocked(key: string, reason: string): Reply
		note(string.format("Abgelehnt (%s): %s", key, reason))
		return reply(false, reason)
	end

	local function handle(request: any): Reply
		if type(request) ~= "table" then
			return reply(false, "invalid request")
		end
		local action = request.action
		if type(action) ~= "string" or ACTIONS[action] == nil then
			return reply(false, "invalid request")
		end
		local extra = ACTIONS[action]
		for field in pairs(request) do
			if field ~= "action" and field ~= extra then
				return reply(false, "invalid request")
			end
		end

		if action == "buy" then
			local key = request.key
			local entry = if type(key) == "string" then findEntry(key) else nil
			if entry == nil then
				return reply(false, "invalid request")
			end
			if pendingIndex(entry.key) ~= nil then
				return blocked(entry.key, "pending")
			end
			local state = availability(entry)
			if not state.available then
				return blocked(entry.key, state.reason)
			end
			if singlePurchase(entry) and (owned[entry.key] or 0) > 0 then
				return blocked(entry.key, "already owned")
			end
			receiptCount += 1
			lastKey = entry.key
			lastReceipt = {
				PurchaseId = string.format("DEV-%d-%d", deps.playerId, receiptCount),
				PlayerId = deps.playerId,
				ProductId = entry.productIds[ENVIRONMENT],
			}
			return process(entry.key, lastReceipt, "Kauf")
		elseif action == "replay" then
			local oldest = pending[1]
			local key = if oldest then oldest.key else lastKey
			local receipt = if oldest then oldest.receipt else lastReceipt
			if key == nil or receipt == nil then
				return reply(false, "no receipt")
			end
			return process(key, receipt, "Wiederholung")
		elseif action == "setPolicy" then
			local mode = request.mode
			if type(mode) ~= "string" or not POLICY_MODES[mode] then
				return reply(false, "invalid request")
			end
			policyMode = mode
		elseif action == "setStore" then
			local mode = request.mode
			if type(mode) ~= "string" or not STORE_MODES[mode] then
				return reply(false, "invalid request")
			end
			storeMode = mode
		end
		return reply(true, "ok")
	end

	-- The avatar shows the cape only when it is owned and no purchase of it is still unconfirmed.
	local function capeVisible(): boolean
		return (owned.test_cape or 0) > 0 and pendingIndex("test_cape") == nil
	end

	return { handle = handle, view = view, capeVisible = capeVisible }
end

return DevShopSession
