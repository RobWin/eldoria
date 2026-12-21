--!strict
-- Pure, unwired purchase receipt decision (issue #16, ADR 0018). No Roblox API calls, no
-- persistence and no marketplace handler: everything is injected. A later thin wrapper maps
-- "PurchaseGranted" / "NotProcessedYet" to Enum.ProductPurchaseDecision and the receipt binding.
--
-- Store contract: `store.commit(receipt, grant) -> "committed" | "duplicate" | "unknown"`.
--   The implementation must make the receipt marker and the grant durable together or not at
--   all, and may return "committed" only after durable confirmation. "duplicate" means the
--   receipt was already committed earlier (nothing is granted again). "unknown" means a timeout
--   or uncertain outcome. Only the store dedupes; the ledger never caches non-committed results.
--
-- The per-product map `products` is the allowlist (ADR 0018); there is no global sales flag.
-- The in-flight guard protects ONE server only. Cross-server safety (session fencing) is the
-- job of the persistence adapter delivered with #12. No real store exists yet.
export type Receipt = {
	PurchaseId: string,
	PlayerId: number,
	ProductId: number,
}
export type Grant = { [string]: any }
export type CommitResult = "committed" | "duplicate" | "unknown"
export type Store = {
	commit: (receipt: Receipt, grant: Grant) -> CommitResult,
}
export type Deps = {
	products: { [number]: Grant },
	store: Store,
	isPlayerAvailable: (playerId: number) -> boolean,
}
export type Result = "PurchaseGranted" | "NotProcessedYet"

export type Ledger = {
	process: (self: Ledger, receipt: any) -> Result,
}

type LedgerImpl = {
	process: (self: LedgerImpl, receipt: any) -> Result,
	_deps: Deps,
	_inFlight: { [string]: boolean },
}

local ReceiptLedger = {}

local function wellFormed(receipt: any): boolean
	if type(receipt) ~= "table" then
		return false
	end
	local r = receipt :: { [string]: any }
	return type(r.PurchaseId) == "string"
		and #(r.PurchaseId :: string) > 0
		and type(r.PlayerId) == "number"
		and type(r.ProductId) == "number"
end

local function process(self: LedgerImpl, receipt: any): Result
	if not wellFormed(receipt) then
		return "NotProcessedYet"
	end
	local r = receipt :: Receipt
	local grant = self._deps.products[r.ProductId]
	if grant == nil then
		return "NotProcessedYet"
	end
	local okAvail, available = pcall(self._deps.isPlayerAvailable, r.PlayerId)
	if not okAvail or available ~= true then
		return "NotProcessedYet"
	end
	if self._inFlight[r.PurchaseId] then
		return "NotProcessedYet"
	end
	self._inFlight[r.PurchaseId] = true
	local okCommit, result = pcall(self._deps.store.commit, r, grant)
	self._inFlight[r.PurchaseId] = nil
	if okCommit and (result == "committed" or result == "duplicate") then
		return "PurchaseGranted"
	end
	return "NotProcessedYet"
end

function ReceiptLedger.new(deps: Deps): Ledger
	local impl: LedgerImpl = {
		process = process,
		_deps = deps,
		_inFlight = {},
	}
	return impl :: any
end

return ReceiptLedger
