--!strict
-- Lune-only cases for the Studio-only test shop session (tests/playtest/DevShopSession.luau).
type Subject = { shop: any, policyGate: any, catalog: any, ledger: any }
type Case = { name: string, run: (Subject) -> () }

local KEYS = { "test_cape", "test_potions", "test_pass", "test_random" }

local function newSession(s: Subject): any
	return s.shop.new({ policyGate = s.policyGate, catalog = s.catalog, ledger = s.ledger, playerId = 7 })
end

local function entry(view: any, key: string): any
	for _, item in view.entries do
		if item.key == key then
			return item
		end
	end
	error("entry missing: " .. key)
end

local cases: { Case } = {
	{
		name = "dev shop: restricted or failed policy sells nothing and processes no receipt",
		run = function(s)
			for _, mode in { "restricted", "lookupFails" } do
				local session = newSession(s)
				session.handle({ action = "buy", key = "test_cape" })
				session.handle({ action = "setPolicy", mode = mode })
				for _, key in KEYS do
					assert(not entry(session.view(), key).available, "must not be purchasable: " .. key)
					assert(not session.handle({ action = "buy", key = key }).ok, "buy must be rejected")
				end
				assert(not session.handle({ action = "replay" }).ok, "replay must be rejected")
				local view = session.view()
				assert(view.processedCount == 1 and view.grantCount == 1, "no further receipt or grant")
			end
		end,
	},
	{
		name = "dev shop: allowed buy grants once and replay grants nothing more",
		run = function(s)
			local session = newSession(s)
			local bought = session.handle({ action = "buy", key = "test_potions" })
			assert(
				bought.reason == "PurchaseGranted" and bought.view.lastStore == "committed",
				"dev shop expectation failed"
			)
			local replayed = session.handle({ action = "replay" })
			assert(
				replayed.reason == "PurchaseGranted" and replayed.view.lastStore == "duplicate",
				"dev shop expectation failed"
			)
			assert(replayed.view.grantCount == 1, "exactly one grant")
			assert(entry(replayed.view, "test_potions").uses == 3, "uses added once")
		end,
	},
	{
		name = "dev shop: unknown outcome with landed write grants once across retry",
		run = function(s)
			local session = newSession(s)
			session.handle({ action = "setStore", mode = "unknownLanded" })
			local first = session.handle({ action = "buy", key = "test_cape" })
			assert(
				first.reason == "NotProcessedYet" and first.view.grantCount == 1,
				"dev shop expectation failed"
			)
			local retry = session.handle({ action = "replay" })
			assert(
				retry.reason == "PurchaseGranted" and retry.view.lastStore == "duplicate",
				"dev shop expectation failed"
			)
			assert(retry.view.grantCount == 1, "exactly one grant")
		end,
	},
	{
		name = "dev shop: unknown outcome with lost write grants once after the store recovers",
		run = function(s)
			local session = newSession(s)
			session.handle({ action = "setStore", mode = "unknownLost" })
			local first = session.handle({ action = "buy", key = "test_pass" })
			assert(
				first.reason == "NotProcessedYet" and first.view.grantCount == 0,
				"dev shop expectation failed"
			)
			assert(session.handle({ action = "replay" }).view.grantCount == 0, "dev shop expectation failed")
			session.handle({ action = "setStore", mode = "committed" })
			local retry = session.handle({ action = "replay" })
			assert(
				retry.reason == "PurchaseGranted" and retry.view.grantCount == 1,
				"dev shop expectation failed"
			)
			assert(session.handle({ action = "replay" }).view.grantCount == 1, "dev shop expectation failed")
			assert(
				session.handle({ action = "buy", key = "test_pass" }).reason == "already owned",
				"dev shop expectation failed"
			)
		end,
	},
	{
		name = "dev shop: the random entry is never purchasable",
		run = function(s)
			local session = newSession(s)
			local reply = session.handle({ action = "buy", key = "test_random" })
			assert(not reply.ok and reply.reason == "invalid entry", "dev shop expectation failed")
			assert(
				reply.view.processedCount == 0 and reply.view.grantCount == 0,
				"dev shop expectation failed"
			)
			assert(not entry(reply.view, "test_random").available, "dev shop expectation failed")
		end,
	},
	{
		name = "dev shop: invalid client input is rejected without effect",
		run = function(s)
			local session = newSession(s)
			local bad: { any } = {
				false,
				"buy",
				{},
				{ action = "grant" },
				{ action = "buy" },
				{ action = "buy", key = "nope" },
				{ action = "buy", key = 1001 },
				{ action = "buy", key = "test_cape", price = 0 },
				{ action = "buy", key = "test_cape", receipt = {} },
				{ action = "replay", key = "test_cape" },
				{ action = "setPolicy", mode = "free" },
				{ action = "setStore", mode = "duplicate" },
			}
			assert(session.handle(nil).reason == "invalid request", "dev shop expectation failed")
			for index, request in bad do
				assert(session.handle(request).reason == "invalid request", "accepted input " .. index)
			end
			local view = session.view()
			assert(view.processedCount == 0 and view.grantCount == 0, "dev shop expectation failed")
			assert(
				view.policyMode == "allowed" and view.storeMode == "committed",
				"dev shop expectation failed"
			)
		end,
	},
}

return cases
