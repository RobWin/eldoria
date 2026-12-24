--!strict
--[[
	Rules of a thrown spear (docs/RANGED-ANIMATION.md section 13). Pure: no Roblox globals, no requires.

	The vendor Combat runs the throw and gets this table through Combat.setThrowProvider; EldoriaServer asks canThrow
	with the ItemData row, because the vendor item definition has no weaponType. The client uses canThrow and AIM_RANGE
	for its dot and its aim point only: the server decides every throw and every hit.

	ALL NUMBERS ARE PLACEHOLDERS (owner decision pending, no playtest yet).
]]

local SpearThrow = {}

SpearThrow.DAMAGE_FACTOR = 1.0 -- of the melee damage of the thrown spear
SpearThrow.COOLDOWN = 1.5 -- seconds; the shared swing time, so a throw also blocks the next melee swing
SpearThrow.SPEED = 90 -- studs/s
SpearThrow.GRAVITY = 80 -- studs/s^2
SpearThrow.AIM_RANGE = 60 -- studs; farther aim points fly direct (the horizon rule of the bow)
SpearThrow.MAX_ARC = 120 -- studs along the arc; above AIM_RANGE so that most throws land
SpearThrow.ATTEMPT_INTERVAL = 0.1 -- seconds between processed requests per player

local LANDING_BACKSTEP = 1 -- studs

-- item = ItemData row. Every one-handed spear; the two-handed halberd is excluded.
function SpearThrow.canThrow(item: any): boolean
	return type(item) == "table" and item.weaponType == "spear" and not item.twoHanded
end

-- Thrown damage from the melee damage of the same spear.
function SpearThrow.damage(meleeDamage: number): number
	return math.max(1, math.floor(meleeDamage * SpearThrow.DAMAGE_FACTOR + 0.5))
end

-- Where the search for the ground below an impact starts: slightly back along the flight (`from` = the waypoint before
-- the impact), so that it is in front of a wall and above a floor. Vector3 values come from the caller.
function SpearThrow.landingOrigin(from: any, impact: any): any
	local back = from - impact
	local length = back.Magnitude
	if length <= LANDING_BACKSTEP then
		return from
	end
	return impact + back * (LANDING_BACKSTEP / length)
end

return table.freeze(SpearThrow)
