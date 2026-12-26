--!strict
-- Lune-only cases for src/client/DevShopPresentation.luau, fed by real session views.
type Subject = { presentation: any, shop: any, policyGate: any, catalog: any, ledger: any }
type Case = { name: string, run: (Subject) -> () }

local REASONS = {
	"ok",
	"invalid entry",
	"entry disabled",
	"sale not allowed",
	"price unavailable",
	"already owned",
	"pending",
	"NotProcessedYet",
	"PurchaseGranted",
	"no receipt",
	"rate limited",
	"invalid request",
}

local function newSession(s: Subject): any
	return s.shop.new({
		policyGate = s.policyGate,
		catalog = s.catalog,
		ledger = s.ledger,
		playerId = 7,
		realPolicy = function(): any
			return { IsSubjectToChinaPolicies = false, ArePaidRandomItemsRestricted = false }
		end,
	})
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
		name = "dev shop presentation: rejected entries are hidden and categories follow contents",
		run = function(s)
			local p = s.presentation
			local view = newSession(s).view()
			assert(#p.filter(view.entries, "all") == 3, "three shown entries")
			assert(#p.rejected(view.entries) == 1, "one rejected entry")
			assert(p.rejected(view.entries)[1].key == "test_random", "random crate is rejected")
			local expected: { [string]: string } =
				{ cosmetic = "test_cape", consumable = "test_potions", access = "test_pass" }
			for category, key in expected do
				local shown = p.filter(view.entries, category)
				assert(#shown == 1 and shown[1].key == key, "category " .. category)
				assert(p.info(shown[1]).icon ~= "unknown", "icon for " .. key)
			end
		end,
	},
	{
		name = "dev shop presentation: terms come from the server view",
		run = function(s)
			local p = s.presentation
			local view = newSession(s).view()
			local potion, pass = entry(view, "test_potions"), entry(view, "test_pass")
			assert(potion.duration ~= "" and potion.usesPerPurchase == 3, "terms sent")
			assert(p.usesText(potion) == "3 per purchase" and p.usesText(pass) == "-", "uses text")
			assert(p.alternativeText(potion) == potion.earnableAlternative, "alternative text")
			assert(p.priceText(potion.price) == "5 R$ (test)", "price text")
		end,
	},
	{
		name = "dev shop presentation: card states and their precedence",
		run = function(s)
			local p = s.presentation
			local session = newSession(s)
			local first = p.card(entry(session.view(), "test_cape"))
			assert(first.state == "available" and first.enabled and first.buttonLabel == "Buy", "available")
			session.handle({ action = "setStore", mode = "unknownLanded" })
			local pending =
				p.card(entry(session.handle({ action = "buy", key = "test_cape" }).view, "test_cape"))
			assert(pending.state == "pending" and not pending.enabled, "pending beats owned")
			local owned = p.card(entry(session.handle({ action = "replay" }).view, "test_cape"))
			assert(owned.state == "owned" and not owned.enabled, "owned")
			session.handle({ action = "setStore", mode = "committed" })
			local potion =
				entry(session.handle({ action = "buy", key = "test_potions" }).view, "test_potions")
			assert(p.card(potion).state == "available", "consumables can be bought again")
			local restricted = session.handle({ action = "setPolicy", mode = "restricted" }).view
			local blocked = p.card(entry(restricted, "test_pass"))
			assert(blocked.state == "unavailable" and not blocked.enabled, "unavailable")
			assert(blocked.explanation == p.explain("sale not allowed"), "reason explained")
		end,
	},
	{
		name = "dev shop presentation: the detail price line follows the card state",
		run = function(s)
			local p = s.presentation
			local session = newSession(s)
			session.handle({ action = "setStore", mode = "unknownLost" })
			session.handle({ action = "buy", key = "test_cape" })
			local view = session.handle({ action = "setPolicy", mode = "restricted" }).view
			assert(p.card(entry(view, "test_cape")).priceLine == "Confirming", "pending without price")
			session.handle({ action = "setStore", mode = "committed" })
			view = session.handle({ action = "replay" }).view
			assert(p.card(entry(view, "test_cape")).priceLine == "Owned", "owned without price")
			view = session.handle({ action = "setPolicy", mode = "allowed" }).view
			assert(p.card(entry(view, "test_cape")).priceLine == "10 R$ (test)", "owned with price")
		end,
	},
	{
		name = "dev shop presentation: every reason has its own plain explanation",
		run = function(s)
			local p = s.presentation
			local fallback = p.explain("something else")
			for _, reason in REASONS do
				local text = p.explain(reason)
				assert(text ~= "" and text ~= fallback, "no explanation for " .. reason)
				local lowered = string.lower(text)
				for _, word in { "ledger", "store", "receipt" } do
					assert(not string.find(lowered, word, 1, true), "technical word in " .. reason)
				end
			end
		end,
	},
	{
		name = "dev shop presentation: outcome banners",
		run = function(s)
			local p = s.presentation
			local granted = p.outcome("PurchaseGranted", "Cape")
			assert(granted.kind == "success" and granted.text == "Cape is yours now.", "success")
			assert(p.outcome("NotProcessedYet", "Cape").kind == "pending", "still confirming")
			assert(p.outcome("pending", "Cape").kind == "pending", "refused while pending")
			assert(p.outcome("rate limited", "Cape").kind == "error", "failure")
		end,
	},
}

return cases
