--!strict
--[[
	Equipment visuals S5a: pure resolver. Turns the equipment list of the server snapshot
	([{ slot, instanceId, itemId }]) and the race-outfit pieces present on the avatar
	([{ name, token }]) into a build list (what to draw) and a hide list (which outfit tokens to hide).
	No requires: `defs` (EquipmentVisualDefs api, 4th argument) is injected. No Instances. Never raises: bad input yields
	an empty result. Deterministic (ordered by slot), idempotent (same input, same output), and replacing:
	the result depends only on the current list, so removing an item drops its hides (the fallback outfit
	piece is shown again by the applier). Only tokens that exist in `pieces` are hidden.
]]

local Resolver = {}

-- Cosmetic readiness token only. The existing owners still decide which gear is equipped.
Resolver.KEY_ATTRIBUTE = "EldoriaEquipmentVisualKey"

function Resolver.viewKey(view: any): string
	local parts: { string } = {}
	for _, entry in ipairs(view) do
		table.insert(parts, string.format("%q/%q/%q", entry.slot, entry.instanceId, entry.itemId))
	end
	table.sort(parts)
	return table.concat(parts, ";")
end

function Resolver.matchesHand(view: any, slot: any, instanceId: any, itemId: any): boolean
	if slot == nil then
		return instanceId == nil -- legacy/non-slotted tool may still be held in the world
	end
	for _, entry in ipairs(view) do
		if entry.slot == slot then
			return entry.instanceId == instanceId and entry.itemId == itemId
		end
	end
	return false
end

export type Result = {
	build: { { slot: string, itemId: string, spec: any } },
	hide: { { token: string, bySlot: string } },
}

local MAX_SLOTS = 8

local function category(slot: string): string
	return (string.gsub(slot, "%d+$", ""))
end

function Resolver.resolve(view: any, _raceId: any, pieces: any, defs: any): Result
	local result: Result = { build = {}, hide = {} }
	if type(defs) ~= "table" or type(defs.get) ~= "function" or type(view) ~= "table" then
		return result
	end
	local present: { [string]: boolean } = {}
	if type(pieces) == "table" then
		for _, piece in pieces do
			if type(piece) == "table" and type(piece.token) == "string" then
				present[piece.token] = true
			end
		end
	end

	local picked: { { slot: string, itemId: string, spec: any } } = {}
	local seen: { [string]: boolean } = {}
	for _, entry in view do
		if type(entry) == "table" and type(entry.slot) == "string" and type(entry.itemId) == "string" then
			local slot: string = entry.slot
			if not seen[slot] then
				local okGet, spec = pcall(defs.get, entry.itemId)
				if okGet and type(spec) == "table" and spec.slot == category(slot) then
					seen[slot] = true
					table.insert(picked, { slot = slot, itemId = entry.itemId, spec = spec })
				end
			end
		end
	end
	table.sort(picked, function(a, b)
		return a.slot < b.slot
	end)

	local hidden: { [string]: boolean } = {}
	for i, item in picked do
		if i > MAX_SLOTS then
			break
		end
		table.insert(result.build, item)
		if type(item.spec.hides) == "table" then
			for _, token in item.spec.hides do
				if type(token) == "string" and present[token] and not hidden[token] then
					hidden[token] = true
					table.insert(result.hide, { token = token, bySlot = item.slot })
				end
			end
		end
	end
	return result
end

return Resolver
