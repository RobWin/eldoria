--!strict
-- Pure, fail-closed monetization policy decision (ADR 0018). No Roblox API calls:
-- the caller injects a fetch function (e.g. wrapping PolicyService:GetPolicyInfoForPlayerAsync).
export type Decision = {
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

local PolicyGate = {}

local function closed(reason: string): Decision
	return {
		ok = false,
		reason = reason,
		paidRandomItemsAllowed = false,
		paidItemTradingAllowed = false,
		commerceProductsAllowed = false,
		subscriptionsAllowed = false,
		robuxItemExchangeAllowed = false,
		chinaPolicyApplies = true,
		paidRandomRestricted = true,
	}
end

function PolicyGate.evaluate(fetch: () -> any): Decision
	local fetched, info = pcall(fetch)
	if not fetched then
		return closed("fetch failed: " .. tostring(info))
	end
	if type(info) ~= "table" then
		return closed("policy info is not a table")
	end
	local policy = info :: { [string]: any }
	local decision = closed("ok")
	decision.ok = true
	-- Permissions are granted only by an exact boolean true.
	decision.paidItemTradingAllowed = policy.IsPaidItemTradingAllowed == true
	decision.commerceProductsAllowed = policy.IsEligibleToPurchaseCommerceProduct == true
	decision.subscriptionsAllowed = policy.IsEligibleToPurchaseSubscription == true
	-- Restrictions hold unless the field is exactly false (never `not field`).
	decision.chinaPolicyApplies = policy.IsSubjectToChinaPolicies ~= false
	decision.paidRandomRestricted = policy.ArePaidRandomItemsRestricted ~= false
	-- Issue #6 forbids paid random loot; custom Robux-for-item exchange is unverified. Both stay false.
	decision.paidRandomItemsAllowed = false
	decision.robuxItemExchangeAllowed = false
	return decision
end

export type ProductClass = "developerProduct" | "pass" | "subscription" | "commerce"

-- A product may be sold only with explicit owner approval, a successful policy read,
-- no China-policy restriction, and (for subscriptions/commerce) the matching eligibility flag.
-- Developer products and passes have no PolicyService eligibility flag (ADR 0018): approval gates them.
-- Unknown classes are refused. Paid random items are never sellable.
function PolicyGate.canSellProduct(decision: Decision, productClass: ProductClass, approved: boolean): boolean
	if approved ~= true or decision.ok ~= true or decision.chinaPolicyApplies ~= false then
		return false
	end
	if productClass == "developerProduct" or productClass == "pass" then
		return true
	elseif productClass == "subscription" then
		return decision.subscriptionsAllowed == true
	elseif productClass == "commerce" then
		return decision.commerceProductsAllowed == true
	end
	return false
end

return PolicyGate
