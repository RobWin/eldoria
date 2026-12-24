--!strict
-- Pure rules of healing items (no Roblox services, no requires). Health does not refill by itself outside the
-- hub; an ItemData Consumable with healFraction (share of MaxHealth) and healSeconds (channel) restores it.
-- The server (HealingService) decides every use; the client only picks an item and shows the attributes.
-- Also here: the bandages a realm run hands out for safety, which never leave the realm again.

local HealingUse = {}

HealingUse.KEY_NAME = "G" -- Enum.KeyCode name of the quick use
HealingUse.HOTBAR_SLOT = 4 -- the hotbar slot that does the same quick use (see SlotKinds.HEAL_SLOT)
HealingUse.COOLDOWN_SECONDS = 10 -- shared by all healing items, only after a completed use

-- Written by the server only. Times are workspace:GetServerTimeNow() seconds.
HealingUse.ITEM_ATTRIBUTE = "EldoriaHealItem" -- character: item id of the running use, else nil
HealingUse.ENDS_ATTRIBUTE = "EldoriaHealEndsAt" -- character
HealingUse.DURATION_ATTRIBUTE = "EldoriaHealDuration" -- character
HealingUse.READY_ATTRIBUTE = "EldoriaHealReadyAt" -- player: end of the shared cooldown

HealingUse.RATION_ITEM = "Bandage"
HealingUse.RATION_COUNT = 3

local EPSILON = 0.01 -- health points; float noise is neither damage nor a missing point

local function finite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) ~= math.huge
end

function HealingUse.isHealing(def: any): boolean
	return type(def) == "table"
		and def.Type == "Consumable"
		and finite(def.healFraction)
		and def.healFraction > 0
		and def.healFraction <= 1
		and finite(def.healSeconds)
		and def.healSeconds > 0
end

function HealingUse.isFull(health: number, maxHealth: number): boolean
	return health >= maxHealth - EPSILON
end

function HealingUse.isDamage(before: number, now: number): boolean
	return now < before - EPSILON
end

function HealingUse.healed(health: number, maxHealth: number, fraction: number): number
	return math.min(maxHealth, health + maxHealth * fraction)
end

-- The largest held heal that does not overheal, else the smallest held one. nil = nothing held.
function HealingUse.pick(held: any, items: any, health: any, maxHealth: any): string?
	if type(held) ~= "table" or not finite(health) or not finite(maxHealth) then
		return nil
	end
	local missing = maxHealth - health
	local best: string?, bestFraction = nil, 0
	local smallest: string?, smallestFraction = nil, math.huge
	for itemId, count in pairs(held) do
		local def = items[itemId]
		if finite(count) and count >= 1 and HealingUse.isHealing(def) then
			local fraction = def.healFraction
			if fraction * maxHealth <= missing + EPSILON and fraction > bestFraction then
				best, bestFraction = itemId, fraction
			end
			if fraction < smallestFraction then
				smallest, smallestFraction = itemId, fraction
			end
		end
	end
	return best or smallest
end

-- Tooltip line, or nil for anything that is not a healing item.
function HealingUse.describe(def: any): string?
	if not HealingUse.isHealing(def) then
		return nil
	end
	return string.format(
		"Restores %d%% health in %g s (quick use: %s or hotbar slot %d)",
		math.floor(def.healFraction * 100 + 0.5),
		def.healSeconds,
		HealingUse.KEY_NAME,
		HealingUse.HOTBAR_SLOT
	)
end

-- ----- realm ration -----

-- Bandages missing to a full ration.
function HealingUse.rationMissing(held: any): number
	return math.max(0, HealingUse.RATION_COUNT - (if finite(held) then math.max(0, math.floor(held)) else 0))
end

-- A stack that counts as part of the starter kit ("take all" still works with it).
function HealingUse.isRation(itemId: any, count: any): boolean
	return itemId == HealingUse.RATION_ITEM and finite(count) and count <= HealingUse.RATION_COUNT
end

-- An Adapter.deathDrop result without the ration: the first RATION_COUNT bandages stay. For the extraction
-- of a realm; a death still drops every bandage.
function HealingUse.keepRation(plan: any): any
	local item = HealingUse.RATION_ITEM
	local held = plan.drop[item] or 0
	local kept = math.min(held, HealingUse.RATION_COUNT)
	if kept <= 0 then
		return plan
	end
	local drop, keep = table.clone(plan.drop), table.clone(plan.keep)
	drop[item] = if held > kept then held - kept else nil
	keep[item] = (keep[item] or 0) + kept
	return { drop = drop, keep = keep, totalDropped = plan.totalDropped - kept }
end

return HealingUse
