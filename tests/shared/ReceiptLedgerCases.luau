--!strict
-- Lune-only cases for the pure ReceiptLedger module (not mapped into the Studio engine tests).
type Receipt = { PurchaseId: string, PlayerId: number, ProductId: number }
type Ledger = { process: (Ledger, any) -> string }
type Deps = {
	products: { [number]: { [string]: any } },
	store: { commit: (Receipt, { [string]: any }) -> string },
	isPlayerAvailable: (number) -> boolean,
}
type Module = { new: (Deps) -> Ledger }
type Case = { name: string, run: (Module) -> () }

type Fake = {
	receipts: { [string]: boolean },
	grants: number,
	calls: number,
	-- Optional hook run at the start of commit; may return an override result or throw.
	hook: ((Receipt) -> string?)?,
	-- When true, persist the receipt and grant, then report "unknown".
	landThenUnknown: boolean,
	landThenThrow: boolean,
}

local PRODUCT = 1001
local receipt: Receipt = { PurchaseId = "p-1", PlayerId = 7, ProductId = PRODUCT }

local function setup(mod: Module, online: { [number]: boolean }?): (Ledger, Fake, { [number]: boolean })
	local fake: Fake = {
		receipts = {},
		grants = 0,
		calls = 0,
		hook = nil,
		landThenUnknown = false,
		landThenThrow = false,
	}
	local availability = online or { [7] = true }
	local ledger: Ledger
	local deps: Deps = {
		products = { [PRODUCT] = { item = "potion", count = 1 } },
		store = {
			commit = function(r, _grant)
				fake.calls += 1
				if fake.hook then
					local override = fake.hook(r)
					if override ~= nil then
						return override
					end
				end
				if fake.receipts[r.PurchaseId] then
					return "duplicate"
				end
				fake.receipts[r.PurchaseId] = true
				fake.grants += 1
				if fake.landThenUnknown then
					return "unknown"
				end
				if fake.landThenThrow then
					error("timeout after write")
				end
				return "committed"
			end,
		},
		isPlayerAvailable = function(id)
			return availability[id] == true
		end,
	}
	ledger = mod.new(deps)
	return ledger, fake, availability
end

local cases: { Case } = {
	{
		name = "receipt ledger: same receipt twice grants once",
		run = function(mod)
			local ledger, fake = setup(mod)
			assert(ledger:process(receipt) == "PurchaseGranted", "first")
			assert(ledger:process(receipt) == "PurchaseGranted", "second via duplicate")
			assert(fake.grants == 1, "granted once")
		end,
	},
	{
		name = "receipt ledger: re-entrant replay is not processed and guard is released",
		run = function(mod)
			local ledger, fake = setup(mod)
			local inner: string? = nil
			fake.hook = function(r)
				fake.hook = nil
				inner = ledger:process(r)
				return nil
			end
			assert(ledger:process(receipt) == "PurchaseGranted", "outer commits")
			assert(inner == "NotProcessedYet", "inner re-entry refused")
			assert(fake.grants == 1 and fake.calls == 1, "committed once, inner never reached store")
			assert(ledger:process(receipt) == "PurchaseGranted", "later retry via duplicate")
			assert(fake.grants == 1, "still one grant")
		end,
	},
	{
		name = "receipt ledger: unknown before write persists nothing, retry commits once",
		run = function(mod)
			local ledger, fake = setup(mod)
			fake.hook = function()
				fake.hook = nil
				return "unknown"
			end
			assert(ledger:process(receipt) == "NotProcessedYet", "unknown")
			assert(fake.grants == 0, "nothing persisted")
			assert(ledger:process(receipt) == "PurchaseGranted", "retry")
			assert(fake.grants == 1, "one grant")
		end,
	},
	{
		name = "receipt ledger: throw before write persists nothing, retry commits once",
		run = function(mod)
			local ledger, fake = setup(mod)
			fake.hook = function()
				fake.hook = nil
				error("store down")
			end
			assert(ledger:process(receipt) == "NotProcessedYet", "thrown")
			assert(fake.grants == 0, "nothing persisted")
			assert(ledger:process(receipt) == "PurchaseGranted", "retry")
			assert(fake.grants == 1, "one grant")
		end,
	},
	{
		name = "receipt ledger: write landed then unknown, retry sees duplicate",
		run = function(mod)
			local ledger, fake = setup(mod)
			fake.landThenUnknown = true
			assert(ledger:process(receipt) == "NotProcessedYet", "unknown")
			assert(ledger:process(receipt) == "PurchaseGranted", "duplicate on retry")
			assert(fake.grants == 1, "total grants one")
		end,
	},
	{
		name = "receipt ledger: write landed then threw, retry sees duplicate",
		run = function(mod)
			local ledger, fake = setup(mod)
			fake.landThenThrow = true
			assert(ledger:process(receipt) == "NotProcessedYet", "thrown")
			assert(ledger:process(receipt) == "PurchaseGranted", "duplicate on retry")
			assert(fake.grants == 1, "total grants one")
		end,
	},
	{
		name = "receipt ledger: unknown store value is not processed",
		run = function(mod)
			local ledger, fake = setup(mod)
			fake.hook = function()
				return "bogus"
			end
			assert(ledger:process(receipt) == "NotProcessedYet", "bogus value")
		end,
	},
	{
		name = "receipt ledger: empty PurchaseId is refused before the store",
		run = function(mod)
			local ledger, fake = setup(mod)
			local r: Receipt = { PurchaseId = "", PlayerId = 7, ProductId = receipt.ProductId }
			assert(ledger:process(r) == "NotProcessedYet", "empty id")
			assert(fake.calls == 0, "store untouched")
		end,
	},
	{
		name = "receipt ledger: unknown product fails safe without store call",
		run = function(mod)
			local ledger, fake = setup(mod)
			local r: Receipt = { PurchaseId = "p-2", PlayerId = 7, ProductId = 9999 }
			assert(ledger:process(r) == "NotProcessedYet", "unknown product")
			assert(fake.calls == 0, "store untouched")
		end,
	},
	{
		name = "receipt ledger: offline player waits, reconnect replay grants once",
		run = function(mod)
			local ledger, fake, online = setup(mod, {})
			assert(ledger:process(receipt) == "NotProcessedYet", "offline")
			assert(fake.calls == 0, "store untouched")
			online[7] = true
			assert(ledger:process(receipt) == "PurchaseGranted", "after reconnect")
			assert(ledger:process(receipt) == "PurchaseGranted", "replay")
			assert(fake.grants == 1, "one grant")
		end,
	},
	{
		name = "receipt ledger: malformed receipts are not processed",
		run = function(mod)
			local ledger, fake = setup(mod)
			local bad: { any } = {
				"text",
				42,
				{},
				{ PlayerId = 7, ProductId = PRODUCT },
				{ PurchaseId = "p-3", ProductId = PRODUCT },
				{ PurchaseId = "p-3", PlayerId = 7 },
				{ PurchaseId = 5, PlayerId = 7, ProductId = PRODUCT },
				{ PurchaseId = "p-3", PlayerId = "7", ProductId = PRODUCT },
				{ PurchaseId = "p-3", PlayerId = 7, ProductId = "1001" },
			}
			for i, r in ipairs(bad) do
				assert(ledger:process(r) == "NotProcessedYet", "malformed " .. i)
			end
			assert(ledger:process(nil) == "NotProcessedYet", "nil")
			assert(fake.calls == 0, "store untouched")
		end,
	},
	{
		name = "receipt ledger: guard is released after a throwing store",
		run = function(mod)
			local ledger, fake = setup(mod)
			fake.hook = function()
				fake.hook = nil
				error("boom")
			end
			assert(ledger:process(receipt) == "NotProcessedYet", "thrown")
			assert(ledger:process(receipt) == "PurchaseGranted", "guard free, retry commits")
			assert(fake.grants == 1, "one grant")
		end,
	},
}

return cases
