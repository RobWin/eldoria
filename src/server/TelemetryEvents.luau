--!strict
-- Pure telemetry event definitions and builders (issue #19, ADR 0023). No Roblox API calls, no
-- requires, no state. Builders return (descriptor, nil) or (nil, reason) and never throw.
-- Nothing here talks to AnalyticsService; a later adapter maps descriptors to its methods.
--
-- Caps: max 5 currencies, 10 funnels, 100 custom event names come from the Roblox docs as
-- summarized in ADR 0023 (currency cap is stated as 5 and 10 on different pages; we plan for 5).
-- The 100-character length cap for names, SKUs and custom field values is OUR OWN cap; Roblox's
-- real limit is unverified (ADR 0023, open questions).
export type FunnelDefinition = {
	steps: number,
	oneTime: boolean?,
}

export type Definitions = {
	currencies: { string },
	funnels: { [string]: FunnelDefinition },
	customEvents: { string },
}

export type Fields = { [string]: string }

export type Descriptor = {
	kind: "economy" | "funnel" | "onboarding" | "custom",
	flowType: string?,
	currency: string?,
	amount: number?,
	endingBalance: number?,
	transactionType: string?,
	itemSku: string?,
	funnel: string?,
	sessionId: string?,
	step: number?,
	stepName: string?,
	name: string?,
	value: number?,
	fields: Fields?,
}

local MAX_CURRENCIES = 5
local MAX_FUNNELS = 10
local MAX_CUSTOM_EVENTS = 100
local MAX_STRING_LENGTH = 100
local MAX_ONBOARDING_STEP = 100

local TRANSACTION_TYPES: { [string]: boolean } = {
	IAP = true,
	TimedReward = true,
	Onboarding = true,
	Shop = true,
	Gameplay = true,
	ContextualPurchase = true,
}

local FIELD_KEYS: { [string]: boolean } = {
	CustomField01 = true,
	CustomField02 = true,
	CustomField03 = true,
}

local Events = {}

-- Sample taxonomy from docs/OBSERVABILITY-AND-MONETIZATION.md section 5.
Events.definitions = {
	currencies = { "Gold" },
	funnels = {
		Run = { steps = 6 },
		ShopCheckout = { steps = 4 },
	},
	customEvents = {
		"RunEnded",
		"PlayerDeath",
		"LootBanked",
		"GearLost",
		"FeatureOpened",
		"ActionRejected",
		"SessionIssue",
		-- Gameplay hook events (ADR 0023 amendment 3); sent as batched counters.
		"EnemyKilled",
		"ItemHarvested",
		"ItemCrafted",
		"ItemConsumed",
		"LootGranted",
	},
} :: Definitions

Events.maxStringLength = MAX_STRING_LENGTH
Events.transactionTypes = TRANSACTION_TYPES

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isInteger(value: any): boolean
	return isFinite(value) and math.floor(value :: number) == value
end

local function isShortString(value: any): boolean
	return type(value) == "string" and #value <= MAX_STRING_LENGTH
end

local function isName(value: any): boolean
	return isShortString(value) and #(value :: string) > 0
end

local function contains(list: { string }, name: any): boolean
	for _, entry in ipairs(list) do
		if entry == name then
			return true
		end
	end
	return false
end

-- Returns a copied field table (or nil when none) or a rejection reason.
local function checkFields(raw: any): (Fields?, string?)
	if raw == nil then
		return nil, nil
	end
	if type(raw) ~= "table" then
		return nil, "fields must be a table"
	end
	local copy: Fields = {}
	local count = 0
	for key, value in pairs(raw :: { [any]: any }) do
		if type(key) ~= "string" or not FIELD_KEYS[key] then
			return nil, "unknown field key"
		end
		if type(value) ~= "string" then
			return nil, "field value must be a string"
		end
		if #value > MAX_STRING_LENGTH then
			return nil, "field value too long"
		end
		copy[key] = value
		count += 1
	end
	if count == 0 then
		return nil, nil
	end
	return copy, nil
end

-- Returns nil when the definitions respect the caps and shapes, else a reason.
function Events.validateDefinitions(defs: any): string?
	if type(defs) ~= "table" then
		return "definitions must be a table"
	end
	local d = defs :: { [string]: any }
	if type(d.currencies) ~= "table" or #d.currencies > MAX_CURRENCIES then
		return "currencies missing or above cap"
	end
	for _, currency in ipairs(d.currencies) do
		if not isName(currency) then
			return "invalid currency name"
		end
	end
	if type(d.customEvents) ~= "table" or #d.customEvents > MAX_CUSTOM_EVENTS then
		return "customEvents missing or above cap"
	end
	for _, name in ipairs(d.customEvents) do
		if not isName(name) then
			return "invalid custom event name"
		end
	end
	if type(d.funnels) ~= "table" then
		return "funnels missing"
	end
	local funnelCount = 0
	for name, funnel in pairs(d.funnels) do
		funnelCount += 1
		if not isName(name) or type(funnel) ~= "table" then
			return "invalid funnel definition"
		end
		local steps = (funnel :: { [string]: any }).steps
		if not isInteger(steps) or steps < 1 then
			return "funnel steps must be a positive integer"
		end
	end
	if funnelCount > MAX_FUNNELS then
		return "funnels above cap"
	end
	return nil
end

function Events.economy(defs: Definitions, input: any): (Descriptor?, string?)
	if type(input) ~= "table" then
		return nil, "input must be a table"
	end
	local i = input :: { [string]: any }
	if i.flowType ~= "Source" and i.flowType ~= "Sink" then
		return nil, "flowType must be Source or Sink"
	end
	if not contains(defs.currencies, i.currency) then
		return nil, "unknown currency"
	end
	if not isFinite(i.amount) or (i.amount :: number) <= 0 then
		return nil, "amount must be finite and positive"
	end
	if not isFinite(i.endingBalance) then
		return nil, "endingBalance must be finite"
	end
	local transactionType = i.transactionType
	if not isName(transactionType) then
		return nil, "invalid transactionType"
	end
	-- Known enum values (Events.transactionTypes) pass directly; any other non-empty string
	-- within the cap is accepted as a custom transaction type.
	if i.itemSku ~= nil and not isName(i.itemSku) then
		return nil, "invalid itemSku"
	end
	local fields, reason = checkFields(i.fields)
	if reason then
		return nil, reason
	end
	return {
		kind = "economy",
		flowType = i.flowType :: string,
		currency = i.currency,
		amount = i.amount,
		endingBalance = i.endingBalance,
		transactionType = transactionType,
		itemSku = i.itemSku,
		fields = fields,
	},
		nil
end

function Events.funnel(defs: Definitions, input: any): (Descriptor?, string?)
	if type(input) ~= "table" then
		return nil, "input must be a table"
	end
	local i = input :: { [string]: any }
	local funnelName = i.funnel
	local funnel = if type(funnelName) == "string" then defs.funnels[funnelName] else nil
	if funnel == nil then
		return nil, "unknown funnel"
	end
	if not isInteger(i.step) or (i.step :: number) < 1 or (i.step :: number) > funnel.steps then
		return nil, "step out of range"
	end
	if i.stepName ~= nil and not isShortString(i.stepName) then
		return nil, "invalid stepName"
	end
	if i.sessionId == nil then
		if not funnel.oneTime then
			return nil, "sessionId required"
		end
	elseif not isName(i.sessionId) then
		return nil, "invalid sessionId"
	end
	local fields, reason = checkFields(i.fields)
	if reason then
		return nil, reason
	end
	return {
		kind = "funnel",
		funnel = funnelName,
		sessionId = i.sessionId,
		step = i.step,
		stepName = i.stepName,
		fields = fields,
	},
		nil
end

function Events.onboarding(_defs: Definitions, input: any): (Descriptor?, string?)
	if type(input) ~= "table" then
		return nil, "input must be a table"
	end
	local i = input :: { [string]: any }
	if not isInteger(i.step) or (i.step :: number) < 1 or (i.step :: number) > MAX_ONBOARDING_STEP then
		return nil, "step out of range"
	end
	if i.stepName ~= nil and not isShortString(i.stepName) then
		return nil, "invalid stepName"
	end
	local fields, reason = checkFields(i.fields)
	if reason then
		return nil, reason
	end
	return {
		kind = "onboarding",
		step = i.step,
		stepName = i.stepName,
		fields = fields,
	}, nil
end

function Events.custom(defs: Definitions, input: any): (Descriptor?, string?)
	if type(input) ~= "table" then
		return nil, "input must be a table"
	end
	local i = input :: { [string]: any }
	if not contains(defs.customEvents, i.name) then
		return nil, "unknown custom event"
	end
	local value = i.value
	if value == nil then
		value = 1
	end
	if not isFinite(value) then
		return nil, "value must be finite"
	end
	local fields, reason = checkFields(i.fields)
	if reason then
		return nil, reason
	end
	return {
		kind = "custom",
		name = i.name,
		value = value,
		fields = fields,
	}, nil
end

return Events
