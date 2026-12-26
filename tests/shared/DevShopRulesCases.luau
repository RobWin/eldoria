--!strict
-- Lune-only cases for the Studio test shop rules that sit around the session: entitlement and cape
-- visibility, rebuying, the real-policy rule and the per-player policy cache (src/server/DevShop*.luau).
type Subject = {
	shop: any,
	policyGate: any,
	catalog: any,
	ledger: any,
	policyCache: any,
	cape: any,
	readFile: (string) -> string,
}
type Case = { name: string, run: (Subject) -> () }

local ALLOWED = { IsSubjectToChinaPolicies = false, ArePaidRandomItemsRestricted = false }
local CHINA = { IsSubjectToChinaPolicies = true, ArePaidRandomItemsRestricted = true }

local function newSession(s: Subject, real: () -> any): any
	return s.shop.new({
		policyGate = s.policyGate,
		catalog = s.catalog,
		ledger = s.ledger,
		playerId = 7,
		realPolicy = real,
	})
end

local function allowedSession(s: Subject): any
	return newSession(s, function()
		return ALLOWED
	end)
end

local function entry(view: any, key: string): any
	for _, item in view.entries do
		if item.key == key then
			return item
		end
	end
	error("entry missing: " .. key)
end

local function removableParts(source: string): { [string]: boolean }
	local block = string.match(source, "local REMOVABLE_PARTS = (%b{})")
	assert(block, "REMOVABLE_PARTS not found in the race system")
	local names: { [string]: boolean } = {}
	for name in string.gmatch(block, "(%w+)%s*=%s*true") do
		names[name] = true
	end
	return names
end

local cases: { Case } = {
	{
		name = "dev shop rules: the cape shows only when owned and not pending",
		run = function(s)
			local session = allowedSession(s)
			assert(not session.capeVisible(), "nothing owned")
			session.handle({ action = "buy", key = "test_potions" })
			assert(not session.capeVisible(), "another product does not show the cape")
			session.handle({ action = "setStore", mode = "unknownLanded" })
			session.handle({ action = "buy", key = "test_cape" })
			assert(entry(session.view(), "test_cape").owned == 1, "write landed")
			assert(not session.capeVisible(), "owned but still pending: hidden")
			session.handle({ action = "setStore", mode = "committed" })
			session.handle({ action = "replay" })
			assert(session.capeVisible(), "delivered: shown")
		end,
	},
	{
		name = "dev shop rules: a lost write shows no cape until the receipt is redelivered",
		run = function(s)
			local session = allowedSession(s)
			session.handle({ action = "setStore", mode = "unknownLost" })
			session.handle({ action = "buy", key = "test_cape" })
			assert(entry(session.view(), "test_cape").owned == 0, "nothing granted")
			assert(not session.capeVisible(), "hidden")
			session.handle({ action = "setStore", mode = "committed" })
			session.handle({ action = "replay" })
			assert(session.capeVisible(), "shown after delivery")
		end,
	},
	{
		name = "dev shop rules: the owned cape cannot be bought again, consumables can",
		run = function(s)
			local session = allowedSession(s)
			assert(session.handle({ action = "buy", key = "test_cape" }).ok, "first purchase")
			local before = session.view()
			local again = session.handle({ action = "buy", key = "test_cape" })
			assert(not again.ok and again.reason == "already owned", "rebuy refused")
			assert(
				again.view.processedCount == before.processedCount and again.view.grantCount == 1,
				"no receipt, no second grant"
			)
			assert(entry(again.view, "test_cape").owned == 1, "still one cape")
			session.handle({ action = "buy", key = "test_pass" })
			assert(
				session.handle({ action = "buy", key = "test_pass" }).reason == "already owned",
				"pass too"
			)
			session.handle({ action = "buy", key = "test_potions" })
			local second = session.handle({ action = "buy", key = "test_potions" })
			assert(second.ok and entry(second.view, "test_potions").uses == 6, "potions are repeatable")
		end,
	},
	{
		name = "dev shop rules: a restricted real policy sells nothing, whatever the simulated mode",
		run = function(s)
			for _, mode in { "allowed", "restricted" } do
				local session = newSession(s, function()
					return CHINA
				end)
				session.handle({ action = "setPolicy", mode = mode })
				for _, key in { "test_cape", "test_potions", "test_pass" } do
					local bought = session.handle({ action = "buy", key = key })
					assert(not bought.ok and bought.reason == "sale not allowed", "refused: " .. key)
				end
				assert(session.view().processedCount == 0, "no receipt")
				assert(not session.capeVisible(), "no cape")
			end
		end,
	},
	{
		name = "dev shop rules: a failed real lookup is not overridden by the simulated allowed mode",
		run = function(s)
			local failures: { () -> any } = {
				function()
					error("lookup failed")
				end,
				function()
					return nil
				end,
				function()
					return "not a table"
				end,
			}
			for _, real in failures do
				local session = newSession(s, real)
				-- The session starts in "allowed", which must not mean "approved".
				assert(session.view().policyMode == "allowed", "starts allowed")
				for _, mode in { "allowed", "restricted" } do
					session.handle({ action = "setPolicy", mode = mode })
					assert(not entry(session.view(), "test_cape").available, "not available")
					local bought = session.handle({ action = "buy", key = "test_cape" })
					assert(not bought.ok and bought.reason == "sale not allowed", "refused")
				end
				assert(session.view().processedCount == 0, "no receipt")
			end
		end,
	},
	{
		name = "dev shop rules: the simulated mode can tighten an allowed real policy but not loosen it",
		run = function(s)
			local session = allowedSession(s)
			assert(entry(session.view(), "test_cape").available, "real policy allows")
			session.handle({ action = "setPolicy", mode = "restricted" })
			assert(not entry(session.view(), "test_cape").available, "tightened")
			session.handle({ action = "setPolicy", mode = "lookupFails" })
			assert(not entry(session.view(), "test_cape").available, "tightened further")
			session.handle({ action = "setPolicy", mode = "allowed" })
			assert(entry(session.view(), "test_cape").available, "back to the real result")
			-- An unknown China flag is never read as allowed (PolicyGate).
			local unknown = newSession(s, function()
				return { ArePaidRandomItemsRestricted = false }
			end)
			assert(not entry(unknown.view(), "test_cape").available, "missing flag fails closed")
		end,
	},
	{
		name = "dev shop policy cache: successes are cached, failures are retried on a later request",
		run = function(s)
			local calls, failing, present = 0, true, true
			local cache = s.policyCache.new({
				fetch = function(_player)
					calls += 1
					if failing then
						error("service down")
					end
					return ALLOWED
				end,
				isPresent = function(_player)
					return present
				end,
			})
			local info, why = cache:resolve("p1")
			assert(info == nil and why == "lookup failed" and calls == 1, "failure reported")
			info, why = cache:resolve("p1")
			assert(info == nil and why == "lookup failed" and calls == 2, "failure not cached")
			failing = false
			local retried, retriedWhy = cache:resolve("p1")
			assert(retried == ALLOWED and retriedWhy == "ok" and calls == 3, "retried and succeeded")
			local again = cache:resolve("p1")
			assert(again == ALLOWED and calls == 3, "success cached")
			cache:resolve("p2")
			assert(calls == 4, "fetched per player")
			cache:forget("p1")
			cache:resolve("p1")
			assert(calls == 5, "forgotten player is fetched again")
		end,
	},
	{
		name = "dev shop policy cache: one lookup per player at a time, and a result for a departed player is dropped",
		run = function(s)
			local cache: any
			local nested: string? = nil
			local present = true
			local calls = 0
			cache = s.policyCache.new({
				fetch = function(player)
					calls += 1
					-- A second request while this one yields.
					local _, reason = cache:resolve(player)
					nested = reason
					return ALLOWED
				end,
				isPresent = function(_player)
					return present
				end,
			})
			local info, why = cache:resolve("p1")
			assert(nested == "busy" and calls == 1, "second caller told busy, no second fetch")
			assert(info == ALLOWED and why == "ok", "first caller served")
			present = false
			local gone, reason = cache:resolve("p2")
			assert(gone == nil and reason == "gone", "player left during the lookup")
			present = true
			cache:resolve("p2")
			assert(calls == 3, "nothing was cached for the departed player")
			local notTable = s.policyCache.new({
				fetch = function()
					return 5
				end,
				isPresent = function()
					return true
				end,
			})
			local result, problem = notTable:resolve("p3")
			assert(result == nil and problem == "lookup failed", "a non-table result fails")
		end,
	},
	{
		name = "dev shop cape: part names avoid the race system's removable parts and accessories",
		run = function(s)
			local removable = removableParts(s.readFile("src/server/EldoriaRaceSystem.server.luau"))
			assert(removable.Cloak and removable.Hair, "parsed the real list")
			assert(#s.cape.PARTS > 0, "cape has parts")
			local seen: { [string]: boolean } = { [s.cape.FOLDER] = true }
			for _, part in s.cape.PARTS do
				assert(not removable[part.name], "removable name: " .. part.name)
				assert(not seen[part.name], "duplicate name: " .. part.name)
				seen[part.name] = true
				assert(part.width > 0 and part.height > 0 and part.depth > 0, "positive size")
			end
			assert(not removable[s.cape.FOLDER], "folder name is not removable")
			local source = s.readFile("src/server/DevShopCape.luau")
			assert(not string.find(source, 'Instance.new("Accessory")', 1, true), "never an Accessory")
		end,
	},
}

return cases
