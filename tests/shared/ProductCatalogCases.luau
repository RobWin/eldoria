--!strict
-- Lune-only cases for the pure ProductCatalog module (not mapped into the Studio engine tests).
type Validation = { ok: boolean, problems: { string } }
type Availability = { available: boolean, reason: string, displayPrice: number? }
type GetItem = (string) -> { tradeable: boolean }?
type Catalog = {
	validate: (any, GetItem) -> Validation,
	availability: (any, (string) -> boolean, () -> any, GetItem) -> Availability,
}
type Case = { name: string, run: (Catalog) -> () }

-- Fake item lookup: tradeable is returned as an explicit false, never omitted.
local function getItem(id: string): { tradeable: boolean }?
	if id == "cosmetic_cape" or id == "healing_potion" then
		return { tradeable = false }
	elseif id == "tradeable_sword" then
		return { tradeable = true }
	end
	return nil
end

local function allow(_class: string): boolean
	return true
end
local function price100(): any
	return 100
end

local function cosmetic(): { [string]: any }
	return {
		key = "cape",
		productClass = "pass",
		itemDefId = "cosmetic_cape",
		contents = "cosmetic",
		benefit = "Unlocks the cape",
		duration = "permanent",
		enabled = true,
	}
end

local function consumable(): { [string]: any }
	return {
		key = "potions",
		productClass = "developerProduct",
		itemDefId = "healing_potion",
		contents = "consumable",
		benefit = "5 healing potions",
		duration = "permanent",
		uses = 5,
		earnableAlternative = "Craft potions from herbs",
		enabled = true,
	}
end

local function invalid(catalog: Catalog, entry: any, label: string)
	local v = catalog.validate(entry, getItem)
	assert(v.ok == false and #v.problems > 0, label .. " must be rejected")
	local a = catalog.availability(entry, allow, price100, getItem)
	assert(a.available == false and a.displayPrice == nil, label .. " must never be available")
end

local function priceRejected(catalog: Catalog, price: any, label: string)
	local a = catalog.availability(cosmetic(), allow, function()
		return price
	end, getItem)
	assert(a.available == false and a.reason == "price unavailable" and a.displayPrice == nil, label)
end

local cases: { Case } = {
	{
		name = "product catalog: valid enabled entries are available with the injected price",
		run = function(catalog)
			assert(catalog.validate(cosmetic(), getItem).ok, "cosmetic valid")
			assert(catalog.validate(consumable(), getItem).ok, "consumable valid")
			local a = catalog.availability(cosmetic(), allow, price100, getItem)
			assert(a.available == true and a.displayPrice == 100, "available with price")
		end,
	},
	{
		name = "product catalog: disabled entries are unavailable, enabled must be a boolean",
		run = function(catalog)
			local e = cosmetic()
			e.enabled = false
			assert(catalog.validate(e, getItem).ok, "disabled entry is still valid")
			local a = catalog.availability(e, allow, price100, getItem)
			assert(a.available == false and a.displayPrice == nil, "disabled")
			local missing = cosmetic()
			missing.enabled = nil
			invalid(catalog, missing, "missing enabled")
			local text = cosmetic()
			text.enabled = "true"
			invalid(catalog, text, "non-boolean enabled")
		end,
	},
	{
		name = "product catalog: missing price or throwing provider is unavailable",
		run = function(catalog)
			priceRejected(catalog, nil, "nil price")
			local a = catalog.availability(cosmetic(), allow, function()
				error("lookup failed")
			end, getItem)
			assert(a.available == false and a.reason == "price unavailable", "throwing provider")
		end,
	},
	{
		name = "product catalog: NaN, inf, zero, negative, fractional and non-number prices are rejected",
		run = function(catalog)
			priceRejected(catalog, 0 / 0, "nan")
			priceRejected(catalog, math.huge, "inf")
			priceRejected(catalog, -math.huge, "-inf")
			priceRejected(catalog, 0, "zero")
			priceRejected(catalog, -5, "negative")
			priceRejected(catalog, 1.5, "fraction")
			priceRejected(catalog, "100", "string")
			priceRejected(catalog, true, "boolean")
			priceRejected(catalog, {}, "table")
		end,
	},
	{
		name = "product catalog: canSell false, non-true or throwing keeps the entry unavailable",
		run = function(catalog)
			local denied = catalog.availability(cosmetic(), function(_class: string)
				return false
			end, price100, getItem)
			assert(denied.available == false and denied.displayPrice == nil, "canSell false")
			local truthy = catalog.availability(cosmetic(), function(_class: string): boolean
				return "yes" :: any
			end, price100, getItem)
			assert(truthy.available == false, "canSell must return exactly true")
			local thrown = catalog.availability(cosmetic(), function(_class: string): boolean
				error("gate failed")
			end, price100, getItem)
			assert(thrown.available == false, "canSell throws")
		end,
	},
	{
		name = "product catalog: random contents are rejected",
		run = function(catalog)
			local e = consumable()
			e.contents = "random"
			invalid(catalog, e, "random contents")
		end,
	},
	{
		name = "product catalog: paid tradeable and unknown items are rejected",
		run = function(catalog)
			local tradeable = cosmetic()
			tradeable.itemDefId = "tradeable_sword"
			invalid(catalog, tradeable, "tradeable item")
			local unknown = cosmetic()
			unknown.itemDefId = "no_such_item"
			invalid(catalog, unknown, "unknown item")
			local throwing = cosmetic()
			local v = catalog.validate(throwing, function(_id: string)
				error("lookup failed")
			end)
			assert(v.ok == false, "throwing item lookup")
		end,
	},
	{
		name = "product catalog: missing disclosure fields are rejected",
		run = function(catalog)
			for _, field in ipairs({ "benefit", "duration" }) do
				local missing = cosmetic()
				missing[field] = nil
				invalid(catalog, missing, "missing " .. field)
				local empty = cosmetic()
				empty[field] = ""
				invalid(catalog, empty, "empty " .. field)
			end
		end,
	},
	{
		name = "product catalog: per-class disclosure rules",
		run = function(catalog)
			local noUses = consumable()
			noUses.uses = nil
			invalid(catalog, noUses, "developerProduct without uses")
			local zeroUses = consumable()
			zeroUses.uses = 0
			invalid(catalog, zeroUses, "developerProduct with zero uses")

			local timedPass = cosmetic()
			timedPass.duration = "30 days"
			invalid(catalog, timedPass, "pass with a period")

			local subscription = cosmetic()
			subscription.productClass = "subscription"
			subscription.duration = "30 days"
			assert(catalog.validate(subscription, getItem).ok, "subscription with period is valid")
			subscription.duration = "permanent"
			invalid(catalog, subscription, "permanent subscription")
		end,
	},
	{
		name = "product catalog: non-cosmetic contents need an earnable alternative",
		run = function(catalog)
			local e = consumable()
			e.earnableAlternative = nil
			invalid(catalog, e, "consumable without alternative")
			local access = cosmetic()
			access.contents = "access"
			invalid(catalog, access, "access without alternative")
			access.earnableAlternative = "Reach level 10"
			assert(catalog.validate(access, getItem).ok, "access with alternative is valid")
			local unknown = cosmetic()
			unknown.contents = "mystery"
			invalid(catalog, unknown, "unknown contents")
		end,
	},
	{
		name = "product catalog: cosmetic and consumable need an item reference and consumables need uses",
		run = function(catalog)
			local noItem = cosmetic()
			noItem.itemDefId = nil
			invalid(catalog, noItem, "cosmetic without itemDefId")
			local noPotion = consumable()
			noPotion.itemDefId = nil
			invalid(catalog, noPotion, "consumable without itemDefId")
			local passPotion = consumable()
			passPotion.productClass = "pass"
			passPotion.uses = nil
			invalid(catalog, passPotion, "consumable pass without uses")
		end,
	},
	{
		name = "product catalog: contents is required",
		run = function(catalog)
			local e = cosmetic()
			e.contents = nil
			invalid(catalog, e, "entry without contents")
			local item = cosmetic()
			item.itemDefId = nil
			item.contents = nil
			invalid(catalog, item, "untyped grant without item")
		end,
	},
	{
		name = "product catalog: price-like fields are rejected",
		run = function(catalog)
			for _, field in ipairs({
				"price",
				"robux",
				"cost",
				"priceInRobux",
				"Price",
				"robuxPrice",
				"costRobux",
			}) do
				local e = cosmetic()
				e[field] = 100
				invalid(catalog, e, "field " .. field)
			end
		end,
	},
	{
		name = "product catalog: unknown or missing class is rejected",
		run = function(catalog)
			local unknown = cosmetic()
			unknown.productClass = "lootbox"
			invalid(catalog, unknown, "unknown class")
			local missing = cosmetic()
			missing.productClass = nil
			invalid(catalog, missing, "missing class")
			invalid(catalog, nil, "nil entry")
			invalid(catalog, "pass", "non-table entry")
		end,
	},
	{
		name = "product catalog: invalid entries are never available even with allowed sale and price",
		run = function(catalog)
			local e = cosmetic()
			e.benefit = nil
			local a = catalog.availability(e, allow, price100, getItem)
			assert(a.available == false and a.reason == "invalid entry", "invalid wins")
		end,
	},
}

return cases
