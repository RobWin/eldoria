--!strict
-- Which worn head item shows which headgear of the modular character kit (dwarf kit, docs/CHARACTER-VARIANTS.md).
-- Pure and frozen: no services, no requires. The ids are manifest ids of KitManifest headgear; a test keeps them
-- equal to the cosmetic options of LookData (kitHeadgear) plus these. Helmets appear only through items.

local KitHeadgear = {}

KitHeadgear.BY_ITEM = table.freeze({
	IronHelm = "dwarf_helm",
	LeatherCap = "miner_cap",
})

-- The kit headgear id of a worn head item, or nil for an item without one (it stays hidden on a kit figure).
function KitHeadgear.forItem(itemId: any): string?
	if type(itemId) ~= "string" then
		return nil
	end
	return KitHeadgear.BY_ITEM[itemId]
end

-- Every equipment headgear id, sorted.
function KitHeadgear.ids(): { string }
	local seen, list = {}, {}
	for _, id in KitHeadgear.BY_ITEM do
		if not seen[id] then
			seen[id] = true
			table.insert(list, id)
		end
	end
	table.sort(list)
	return list
end

return table.freeze(KitHeadgear)
