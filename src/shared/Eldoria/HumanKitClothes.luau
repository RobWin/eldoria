--!strict
-- Which worn items show which clothes of the modular human kit (docs/CHARACTER-VARIANTS.md, Human player look).
-- Pure and frozen: no services, no requires. The ids are options of KitManifestHumanM and KitManifestHumanF; a test
-- plans every one on both bodies, because one unknown id would drop the whole figure to the legacy body.
-- Display only: the worn items come from the server equipment, which stays the only authority.

local HumanKitClothes = {}

export type Clothes = { headgear: string, outfit: string, legs: string, footwear: string }

-- Equipment slot -> the kit slot it dresses. Gloves and the other slots have no part in the kit.
HumanKitClothes.KIT_SLOTS = table.freeze({
	head = "headgear",
	chest = "outfit",
	legs = "legs",
	feet = "footwear",
})

-- Equipment slot -> item id -> kit option. Headgear ids carry the body: human_m_cap, human_f_cap.
HumanKitClothes.BY_SLOT = table.freeze({
	head = table.freeze({ LeatherCap = "cap", IronHelm = "kettle" }),
	chest = table.freeze({ LeatherJerkin = "trapper" }),
	legs = table.freeze({ PaddedTrousers = "trousers" }),
	feet = table.freeze({ TravelBoots = "boots" }),
}) :: { [string]: { [string]: string } }

-- The clothes for worn = { [slot] = itemId }; an empty slot or an item without clothes is "none" (underwear).
-- nil for a race that does not wear the human kit.
function HumanKitClothes.choice(raceId: string, body: string?, worn: { [string]: any }): Clothes?
	if raceId ~= "Human" or body == nil then
		return nil
	end
	local function pick(slot: string): string
		local itemId = worn[slot]
		return if type(itemId) == "string" then HumanKitClothes.BY_SLOT[slot][itemId] or "none" else "none"
	end
	local head = pick("head")
	return {
		headgear = if head == "none" then "none" else `human_{body}_{head}`,
		outfit = pick("chest"),
		legs = pick("legs"),
		footwear = pick("feet"),
	}
end

function HumanKitClothes.same(a: Clothes, b: Clothes): boolean
	return a.headgear == b.headgear and a.outfit == b.outfit and a.legs == b.legs and a.footwear == b.footwear
end

return table.freeze(HumanKitClothes)
