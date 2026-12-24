--!strict
-- Pure rules of the enemy nameplate and boss bar (#224 slice 3): what to show by rank, ranges and the boss
-- bar rect. No Roblox types. Every number is a proposal (docs/ENEMY-RANKS-DESIGN.md).

local Rules = {}

Rules.RANGE = 25 -- studs, nameplate on look-at
Rules.BOSS_RANGE = 80 -- studs, boss bar
Rules.RECENT_HIT_SECONDS = 8

Rules.BOSS_BAR_MAX_WIDTH = 600
Rules.BOSS_BAR_SIDE_MARGIN = 16
Rules.BOSS_BAR_BOTTOM = 156 -- px from the bottom; the healing use bar ends at 148
Rules.BOSS_NAME_HEIGHT = 18
Rules.BOSS_TRAIT_HEIGHT = 14
Rules.BOSS_BAR_HEIGHT = 18

-- Same ids as EnemyStats.Traits (server only); a test checks the parity.
Rules.TRAIT_LABELS = {
	tough = "Tough",
	fierce = "Fierce",
	swift = "Swift",
	armored = "Armored",
} :: { [string]: string }

export type Plate = { name: string, traitLine: string?, style: "veteran" | "elite" | "boss" }

local function finite(x: any): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function within(distance: any, range: number): boolean
	return finite(distance) and distance >= 0 and distance <= range
end

-- "tough,armored" -> "Tough, Armored". Unknown ids are left out; nil when nothing is left.
function Rules.traitLine(traits: any): string?
	if type(traits) ~= "string" then
		return nil
	end
	local labels = {}
	for id in string.gmatch(traits, "[^,]+") do
		local label = Rules.TRAIT_LABELS[id]
		if label then
			table.insert(labels, label)
		end
	end
	return if #labels > 0 then table.concat(labels, ", ") else nil
end

-- Name and traits for a rank, without any range check. Normal and unknown ranks show nothing.
function Rules.describe(rank: any, displayName: any, traits: any): Plate?
	if type(displayName) ~= "string" or displayName == "" then
		return nil
	end
	if rank == "Veteran" then
		return { name = displayName, style = "veteran" }
	elseif rank == "Elite" then
		return { name = displayName, traitLine = Rules.traitLine(traits), style = "elite" }
	elseif rank == "Boss" then
		return { name = displayName, traitLine = Rules.traitLine(traits), style = "boss" }
	end
	return nil
end

-- The look-at nameplate: describe(), only within RANGE studs.
function Rules.plate(rank: any, displayName: any, traits: any, distance: any): Plate?
	if not within(distance, Rules.RANGE) then
		return nil
	end
	return Rules.describe(rank, displayName, traits)
end

-- A living boss within BOSS_RANGE that is below max health or was hit a moment ago.
function Rules.bossEngaged(
	rank: any,
	health: any,
	maxHealth: any,
	distance: any,
	secondsSinceHit: any
): boolean
	if rank ~= "Boss" or not within(distance, Rules.BOSS_RANGE) then
		return false
	end
	if not finite(health) or not finite(maxHealth) or health <= 0 or maxHealth <= 0 then
		return false
	end
	return health < maxHealth or within(secondsSinceHit, Rules.RECENT_HIT_SECONDS)
end

-- Boss block (name, traits, bar), bottom centre. x in px from the left, bottom/top in px from the bottom.
function Rules.bossBarRect(viewW: any): { left: number, right: number, bottom: number, top: number }
	local w = if finite(viewW) then math.max(0, viewW) else 0
	local width = math.max(0, math.min(Rules.BOSS_BAR_MAX_WIDTH, w - 2 * Rules.BOSS_BAR_SIDE_MARGIN))
	local height = Rules.BOSS_NAME_HEIGHT + Rules.BOSS_TRAIT_HEIGHT + Rules.BOSS_BAR_HEIGHT
	return {
		left = (w - width) / 2,
		right = (w + width) / 2,
		bottom = Rules.BOSS_BAR_BOTTOM,
		top = Rules.BOSS_BAR_BOTTOM + height,
	}
end

return Rules
