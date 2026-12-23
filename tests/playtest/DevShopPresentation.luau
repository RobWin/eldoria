--!strict
-- Studio-only TEST SHOP presentation rules (docs/PLAYTEST-SHOP.md). Pure: no Roblox APIs, no
-- requires. Only names, flavour text, icon kinds and plain-English wording live here; the terms of
-- a purchase (benefit, duration, uses, earnable alternative, price) always come from the server view.

export type Info = { name: string, description: string, icon: string }
export type Category = { id: string, label: string }
export type Card = {
	state: string, -- "available" | "owned" | "pending" | "unavailable"
	badge: string,
	buttonLabel: string,
	enabled: boolean,
	explanation: string,
	priceLine: string, -- the price line of the detail pane
}
export type Banner = { kind: string, text: string } -- kind: "success" | "pending" | "error"

local DevShopPresentation = {}

local ITEMS: { [string]: Info } = {
	test_cape = {
		name = "Traveller's Cape",
		description = "A heavy wool cape for the long road. It changes your look, nothing else.",
		icon = "cape",
	},
	test_potions = {
		name = "Healer's Draught",
		description = "A corked flask from the herbalist's shelf.",
		icon = "potion",
	},
	test_pass = {
		name = "Gatekeeper's Key",
		description = "An old iron key that opens a door few travellers have seen.",
		icon = "key",
	},
}

DevShopPresentation.categories = {
	{ id = "all", label = "All" },
	{ id = "cosmetic", label = "Cosmetics" },
	{ id = "consumable", label = "Supplies" },
	{ id = "access", label = "Access" },
} :: { Category }

local EXPLANATIONS: { [string]: string } = {
	ok = "Ready to buy.",
	["invalid entry"] = "This offer is not available.",
	["entry disabled"] = "The merchant has withdrawn this offer for now.",
	["sale not allowed"] = "The shop cannot sell to your account right now.",
	["price unavailable"] = "The price could not be loaded. Please try again later.",
	["already owned"] = "You already own this.",
	pending = "Your purchase is still being confirmed. Please do not buy it again.",
	NotProcessedYet = "Your purchase is still being confirmed. Please do not buy it again.",
	PurchaseGranted = "Your purchase is complete.",
	["no receipt"] = "There is no earlier purchase to repeat.",
	["rate limited"] = "That was too fast. Wait a moment and try again.",
	["invalid request"] = "That did not work. Close the shop and open it again.",
}

function DevShopPresentation.explain(reason: string): string
	return EXPLANATIONS[reason] or "Something went wrong. Please try again later."
end

function DevShopPresentation.info(entry: any): Info
	return ITEMS[entry.key] or { name = entry.benefit, description = "", icon = "unknown" }
end

-- Rejected entries are for testers only and never reach the player window.
function DevShopPresentation.isShown(entry: any): boolean
	return entry.reason ~= "invalid entry" and entry.problems == ""
end

function DevShopPresentation.filter(entries: { any }, categoryId: string): { any }
	local shown = {}
	for _, entry in entries do
		if DevShopPresentation.isShown(entry) and (categoryId == "all" or entry.contents == categoryId) then
			table.insert(shown, entry)
		end
	end
	return shown
end

function DevShopPresentation.rejected(entries: { any }): { any }
	local list = {}
	for _, entry in entries do
		if not DevShopPresentation.isShown(entry) then
			table.insert(list, entry)
		end
	end
	return list
end

function DevShopPresentation.categoryLabel(contents: string): string
	for _, category in DevShopPresentation.categories do
		if category.id == contents then
			return category.label
		end
	end
	return "Other"
end

function DevShopPresentation.priceText(price: number?): string
	if price == nil then
		return "Not for sale"
	end
	return string.format("%d R$ (test)", price)
end

function DevShopPresentation.usesText(entry: any): string
	if entry.usesPerPurchase == nil then
		return "-"
	end
	return string.format("%d per purchase", entry.usesPerPurchase)
end

function DevShopPresentation.alternativeText(entry: any): string
	return entry.earnableAlternative or "Not listed"
end

-- Precedence: pending, then owned (consumables can be bought again), then availability.
function DevShopPresentation.card(entry: any): Card
	if entry.pending then
		return {
			state = "pending",
			badge = "Confirming",
			buttonLabel = "Confirming...",
			enabled = false,
			explanation = DevShopPresentation.explain("pending"),
			priceLine = if entry.price == nil
				then "Confirming"
				else DevShopPresentation.priceText(entry.price),
		}
	end
	if entry.owned > 0 and entry.contents ~= "consumable" then
		return {
			state = "owned",
			badge = "Owned",
			buttonLabel = "Owned",
			enabled = false,
			explanation = DevShopPresentation.explain("already owned"),
			priceLine = if entry.price == nil then "Owned" else DevShopPresentation.priceText(entry.price),
		}
	end
	if not entry.available or entry.price == nil then
		return {
			state = "unavailable",
			badge = "Unavailable",
			buttonLabel = "Unavailable",
			enabled = false,
			explanation = DevShopPresentation.explain(
				if entry.available then "price unavailable" else entry.reason
			),
			priceLine = DevShopPresentation.priceText(entry.price),
		}
	end
	local explanation = DevShopPresentation.explain("ok")
	if entry.contents == "consumable" and entry.uses > 0 then
		explanation = string.format("You have %d uses.", entry.uses)
	end
	return {
		state = "available",
		badge = DevShopPresentation.priceText(entry.price),
		buttonLabel = "Buy",
		enabled = true,
		explanation = explanation,
		priceLine = DevShopPresentation.priceText(entry.price),
	}
end

function DevShopPresentation.success(name: string): Banner
	return { kind = "success", text = name .. " is yours now." }
end

-- Outcome of a buy request, from the reason the server replied with.
function DevShopPresentation.outcome(reason: string, name: string): Banner
	if reason == "PurchaseGranted" then
		return DevShopPresentation.success(name)
	end
	if reason == "NotProcessedYet" or reason == "pending" then
		return { kind = "pending", text = DevShopPresentation.explain(reason) }
	end
	return { kind = "error", text = DevShopPresentation.explain(reason) }
end

return DevShopPresentation
