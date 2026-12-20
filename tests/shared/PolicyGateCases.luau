--!strict
-- Lune-only cases for the pure PolicyGate module (not mapped into the Studio engine tests).
type Decision = {
	ok: boolean,
	reason: string,
	paidRandomItemsAllowed: boolean,
	paidItemTradingAllowed: boolean,
	commerceProductsAllowed: boolean,
	subscriptionsAllowed: boolean,
	robuxItemExchangeAllowed: boolean,
	chinaPolicyApplies: boolean,
	paidRandomRestricted: boolean,
}
type Gate = {
	evaluate: (() -> any) -> Decision,
	canSellProduct: (Decision, string, boolean) -> boolean,
}
type Case = { name: string, run: (Gate) -> () }

local function assertClosed(d: Decision)
	assert(not d.paidRandomItemsAllowed and not d.paidItemTradingAllowed, "trading/random must be closed")
	assert(not d.commerceProductsAllowed and not d.subscriptionsAllowed, "sales must be closed")
	assert(not d.robuxItemExchangeAllowed, "exchange must be closed")
	assert(d.chinaPolicyApplies and d.paidRandomRestricted, "restrictions must be assumed")
end

local cases: { Case } = {
	{
		name = "policy gate grants capabilities only for exact true",
		run = function(gate)
			local d = gate.evaluate(function()
				return {
					IsPaidItemTradingAllowed = true,
					IsEligibleToPurchaseCommerceProduct = true,
					IsEligibleToPurchaseSubscription = true,
					IsSubjectToChinaPolicies = false,
					ArePaidRandomItemsRestricted = false,
				}
			end)
			assert(
				d.ok and d.paidItemTradingAllowed and d.commerceProductsAllowed and d.subscriptionsAllowed,
				"granted"
			)
			assert(not d.chinaPolicyApplies and not d.paidRandomRestricted, "unrestricted")
		end,
	},
	{
		name = "policy gate keeps restricted users closed",
		run = function(gate)
			local d = gate.evaluate(function()
				return {
					IsPaidItemTradingAllowed = false,
					IsEligibleToPurchaseCommerceProduct = false,
					IsEligibleToPurchaseSubscription = false,
					IsSubjectToChinaPolicies = true,
					ArePaidRandomItemsRestricted = true,
				}
			end)
			assert(d.ok, "read should succeed")
			assertClosed(d)
		end,
	},
	{
		name = "policy gate treats missing fields as closed",
		run = function(gate)
			local d = gate.evaluate(function()
				return {}
			end)
			assert(d.ok, "read should succeed")
			assertClosed(d)
		end,
	},
	{
		name = "policy gate rejects strings instead of booleans",
		run = function(gate)
			local d = gate.evaluate(function()
				return {
					IsPaidItemTradingAllowed = "true",
					IsEligibleToPurchaseCommerceProduct = 1,
					IsEligibleToPurchaseSubscription = "true",
					IsSubjectToChinaPolicies = "false",
					ArePaidRandomItemsRestricted = "false",
				}
			end)
			assertClosed(d)
		end,
	},
	{
		name = "policy gate fails closed on nil and non-table results",
		run = function(gate)
			local bad: { any } = { "text", 5, true }
			for _, value in bad do
				local d = gate.evaluate(function()
					return value
				end)
				assert(not d.ok, "must be not ok")
				assertClosed(d)
			end
			local nilResult = gate.evaluate(function()
				return nil
			end)
			assert(not nilResult.ok, "nil must be not ok")
			assertClosed(nilResult)
		end,
	},
	{
		name = "policy gate fails closed when fetch throws",
		run = function(gate)
			local d = gate.evaluate(function()
				error("boom")
			end)
			assert(not d.ok and #d.reason > 0, "thrown fetch must fail closed")
			assertClosed(d)
		end,
	},
	{
		name = "permissive input never allows paid random items or robux exchange",
		run = function(gate)
			local d = gate.evaluate(function()
				return {
					ArePaidRandomItemsRestricted = false,
					IsPaidItemTradingAllowed = true,
					RobuxItemExchangeAllowed = true,
					ArePaidRandomItemsAllowed = true,
				}
			end)
			assert(not d.paidRandomItemsAllowed, "paid random must stay false")
			assert(not d.robuxItemExchangeAllowed, "robux exchange must stay false")
		end,
	},
	{
		name = "canSellProduct needs approval, a clean read and matching eligibility",
		run = function(gate)
			local open = gate.evaluate(function()
				return {
					IsSubjectToChinaPolicies = false,
					IsEligibleToPurchaseCommerceProduct = true,
					IsEligibleToPurchaseSubscription = true,
				}
			end)
			local empty = gate.evaluate(function()
				return {}
			end)
			local failed = gate.evaluate(function()
				error("x")
			end)
			local noSubs = gate.evaluate(function()
				return { IsSubjectToChinaPolicies = false }
			end)
			assert(not gate.canSellProduct(open, "pass", false), "needs approval")
			assert(gate.canSellProduct(open, "developerProduct", true), "approved product sells")
			assert(gate.canSellProduct(open, "subscription", true), "eligible subscription sells")
			assert(gate.canSellProduct(open, "commerce", true), "eligible commerce sells")
			assert(not gate.canSellProduct(noSubs, "subscription", true), "subscription needs eligibility")
			assert(not gate.canSellProduct(noSubs, "commerce", true), "commerce needs eligibility")
			assert(not gate.canSellProduct(empty, "pass", true), "unknown China status must not sell")
			assert(not gate.canSellProduct(failed, "pass", true), "failed read must not sell")
			assert(not gate.canSellProduct(open, "paidRandom", true), "unknown class refused")
		end,
	},
}

return cases
