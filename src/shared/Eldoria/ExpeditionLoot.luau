--!strict
-- Pure display helpers for the Studio-only expedition prototype (docs/EXPEDITION-DESIGN.md 5a).
-- Compares two { [itemId] = count } snapshots; it grants, moves and removes nothing.

export type Counts = { [string]: number }

local ExpeditionLoot = {}

-- Positive per-item differences (current - baseline) and their total. Items that shrank are ignored.
function ExpeditionLoot.gained(baseline: Counts, current: Counts): (Counts, number)
	local items: Counts = {}
	local total = 0
	for itemId, count in pairs(current) do
		local diff = count - (baseline[itemId] or 0)
		if diff > 0 then
			items[itemId] = diff
			total += diff
		end
	end
	return items, total
end

-- "mm:ss", rounded up so the display reaches 00:00 only when the time is really over.
function ExpeditionLoot.formatTime(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", math.floor(whole / 60), whole % 60)
end

return ExpeditionLoot
