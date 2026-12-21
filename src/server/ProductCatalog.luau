--!strict
-- Pure product catalog rules (issue #15, FR-010 / FR-052, ADR 0018). No Roblox API calls and no
-- requires: everything is injected by the caller. No Robux price is stored here; a price is only
-- ever accepted from an injected provider at availability time.
--
-- Seam for later wiring (NOT wired, blocked by #12 and #16; purchases stay disabled):
--   canSell       = PolicyGate.canSellProduct bound to a policy Decision and the owner approval flag.
--   priceProvider = a Roblox price lookup for the product in the current environment.
--   getItem       = lookup into the item definitions (ItemData); paid items must be non-tradable.
-- Any doubt means "not available": invalid entry, disabled entry, refused class, missing or
-- malformed price, or a throwing dependency.
export type ProductClass = "developerProduct" | "pass" | "subscription" | "commerce"
export type Contents = "cosmetic" | "consumable" | "access" | "random"

export type Entry = {
	key: string,
	productClass: ProductClass,
	itemDefId: string?,
	contents: Contents,
	benefit: string,
	duration: string,
	uses: number?,
	earnableAlternative: string?,
	enabled: boolean,
	productIds: { [string]: number }?,
}

export type Item = { tradeable: boolean }
export type GetItem = (itemDefId: string) -> Item?

export type Validation = { ok: boolean, problems: { string } }
export type Availability = { available: boolean, reason: string, displayPrice: number? }

local ProductCatalog = {}

local CLASSES: { [string]: boolean } = {
	developerProduct = true,
	pass = true,
	subscription = true,
	commerce = true,
}
local CONTENTS: { [string]: boolean } = {
	cosmetic = true,
	consumable = true,
	access = true,
	random = true,
}
-- Lower-case fragments of field names that would smuggle a price into the catalog
-- (matches robuxPrice, priceInRobux, costRobux, ...).
local PRICE_FRAGMENTS: { string } = { "price", "robux", "cost" }

local function isText(value: any): boolean
	return type(value) == "string" and #(value :: string) > 0
end

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function ProductCatalog.validate(entry: any, getItem: GetItem): Validation
	local problems: { string } = {}
	local function fail(message: string)
		table.insert(problems, message)
	end

	if type(entry) ~= "table" then
		fail("entry is not a table")
		return { ok = false, problems = problems }
	end
	local e = entry :: { [any]: any }

	for field in pairs(e) do
		if type(field) == "string" then
			local lowered = string.lower(field)
			for _, fragment in PRICE_FRAGMENTS do
				if string.find(lowered, fragment, 1, true) ~= nil then
					fail("price-like field is forbidden: " .. field)
					break
				end
			end
		end
	end

	if not isText(e.key) then
		fail("key is missing")
	end
	local class = e.productClass
	if type(class) ~= "string" or CLASSES[class] ~= true then
		fail("unknown product class")
	end
	if type(e.enabled) ~= "boolean" then
		fail("enabled must be a boolean")
	end

	local contents = e.contents
	-- Required: an untyped grant would skip the itemDefId and non-tradable checks below.
	if contents == nil then
		fail("contents is required")
	elseif type(contents) ~= "string" or CONTENTS[contents] ~= true then
		fail("unknown contents")
	elseif contents == "random" then
		fail("paid random contents are forbidden")
	end

	if not isText(e.benefit) then
		fail("benefit is missing")
	end
	local duration = e.duration
	if not isText(duration) then
		fail("duration is missing")
	end

	-- Cosmetic and consumable grants must name an item definition so the
	-- non-tradable rule below can be checked (ADR 0018).
	if (contents == "cosmetic" or contents == "consumable") and not isText(e.itemDefId) then
		fail("cosmetic and consumable contents require itemDefId")
	end

	local uses = e.uses
	if contents == "consumable" and (not isFiniteNumber(uses) or (uses :: number) <= 0) then
		fail("consumable contents require uses above zero")
	end
	if uses ~= nil and (not isFiniteNumber(uses) or (uses :: number) <= 0) then
		fail("uses must be a finite number above zero")
	end

	if class == "developerProduct" then
		if not isFiniteNumber(uses) or (uses :: number) <= 0 then
			fail("developerProduct requires uses above zero")
		end
	elseif class == "pass" then
		if duration ~= "permanent" then
			fail("pass requires permanent duration")
		end
	elseif class == "subscription" then
		if not isText(duration) or duration == "permanent" then
			fail("subscription requires a period duration")
		end
	end

	-- Anything that is not plainly cosmetic needs a free way to earn it (FR-010).
	if contents ~= "cosmetic" and not isText(e.earnableAlternative) then
		fail("non-cosmetic contents require earnableAlternative")
	end
	if e.earnableAlternative ~= nil and type(e.earnableAlternative) ~= "string" then
		fail("earnableAlternative must be a string")
	end

	local productIds = e.productIds
	if productIds ~= nil then
		if type(productIds) ~= "table" then
			fail("productIds must be a table")
		else
			for env, id in pairs(productIds :: { [any]: any }) do
				if type(env) ~= "string" or not isFiniteNumber(id) or (id :: number) <= 0 then
					fail("productIds entries must map an environment name to a positive number")
				end
			end
		end
	end

	-- Paid items must be non-tradable (ADR 0018): the referenced definition must say so explicitly.
	local itemDefId = e.itemDefId
	if itemDefId ~= nil then
		if not isText(itemDefId) then
			fail("itemDefId must be a non-empty string")
		else
			local fetched, item = pcall(getItem, itemDefId :: string)
			if not fetched or type(item) ~= "table" then
				fail("item definition not found: " .. tostring(itemDefId))
			elseif (item :: { [any]: any }).tradeable ~= false then
				fail("paid item must be non-tradable: " .. tostring(itemDefId))
			end
		end
	end

	return { ok = #problems == 0, problems = problems }
end

local function unavailable(reason: string): Availability
	return { available = false, reason = reason, displayPrice = nil }
end

function ProductCatalog.availability(
	entry: any,
	canSell: (productClass: string) -> boolean,
	priceProvider: () -> any,
	getItem: GetItem
): Availability
	local checked, validation = pcall(ProductCatalog.validate, entry, getItem)
	if not checked or type(validation) ~= "table" or (validation :: Validation).ok ~= true then
		return unavailable("invalid entry")
	end
	local e = entry :: { [any]: any }
	if e.enabled ~= true then
		return unavailable("entry disabled")
	end

	local sold, allowed = pcall(canSell, e.productClass :: string)
	if not sold or allowed ~= true then
		return unavailable("sale not allowed")
	end

	local priced, price = pcall(priceProvider)
	if
		not priced
		or not isFiniteNumber(price)
		or (price :: number) <= 0
		or math.floor(price :: number) ~= price
	then
		return unavailable("price unavailable")
	end
	return { available = true, reason = "ok", displayPrice = price :: number }
end

return ProductCatalog
