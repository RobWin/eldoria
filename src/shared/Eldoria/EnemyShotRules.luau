--!strict
--[[
	EnemyShotRules - what the server simulation (EnemyShots) and the view (EldoriaEnemyShots) of an enemy's arrow or spell
	bolt share. Pure: no requires, no Instances, no clock; points are values with X, Y, Z. ALL NUMBERS ARE PLACEHOLDERS until playtests.

	One remote, server to client only: a launch { id, kind, path = { from, to }, speed, element?, model } and later, to the
	same players and in every case, its end { id, reason, position }. `to` is where the shot ends when it meets nobody.
]]

local EnemyShotRules = {}

export type Kind = { radius: number, source: string }

EnemyShotRules.REMOTE = "EldoriaEnemyShot"
EnemyShotRules.SPEED = 60 -- studs/s, the flight speed of SpellFxDefs: a player can step aside
EnemyShotRules.RANGE = 80 -- studs; at SPEED below the 1.5 s of ShotPath.FLIGHT_CAP, or the view would run ahead
EnemyShotRules.MAX_LIVE = 24 -- in the whole place
EnemyShotRules.REASONS = { hit = true, wall = true, range = true, cancel = true } :: { [string]: boolean }

-- radius  studs from the shot to the upright line through the player's body at which it hits
-- source  of the damage (IncomingDamage): a shield stops both, a raised sword guard stops neither
EnemyShotRules.KINDS = {
	arrow = { radius = 1.2, source = "bow" },
	bolt = { radius = 1.6, source = "magic" },
} :: { [string]: Kind }
EnemyShotRules.ELEMENTS = {
	OrcShaman = "storm",
	ShadowCultist = "arcane",
	Necromancer = "nature",
} :: { [string]: string }

local BODY = 2 -- studs above and below the root that count as the body
local BEHIND = 1.5 -- studs a player may have run past the shot between two steps
local MAX_LEAD = 0.1 -- seconds of the way a client leaves out for its delay
local SHORTEST = 1 -- studs; a shorter flight is not shown
local EARLY = 2 -- studs before the end of the path: it ended sooner than the launch said

-- Both switches must be exactly true.
function EnemyShotRules.enabled(rigs: any, ranged: any): boolean
	return rigs == true and ranged == true
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- Where the way from `from` along the unit vector `dir` comes closest to the body around `root`: studs along the way and
-- the height of that point of the body relative to the root; nil when it passes farther away than `radius`.
function EnemyShotRules.closest(from: any, dir: any, root: any, radius: number): (number?, number)
	local x, y, z = from.X - root.X, from.Y - root.Y, from.Z - root.Z
	local along = x * dir.X + y * dir.Y + z * dir.Z
	local flat = 1 - dir.Y * dir.Y
	local height = if flat < 1e-6 then 0 else math.clamp((y - dir.Y * along) / flat, -BODY, BODY)
	local way = height * dir.Y - along
	local dx, dy, dz = x + dir.X * way, y + dir.Y * way - height, z + dir.Z * way
	if not (dx * dx + dy * dy + dz * dz <= radius * radius) then
		return nil, 0
	end
	return way, height
end

-- Whether a step of `length` studs reaches a player `way` studs ahead. `flown` = studs before this step.
function EnemyShotRules.reaches(way: number, length: number, flown: number): boolean
	return way <= length and way >= -math.min(BEHIND, flown)
end

-- The way a client shows: from the weapon when it is known, minus what the shot has flown meanwhile. nil = nothing to show.
function EnemyShotRules.shownPath(path: { any }, weapon: any, late: any): { any }?
	local from, to = weapon or path[1], path[#path]
	local way = to - from
	local length = way.Magnitude
	local lead = EnemyShotRules.SPEED * (if finite(late) then math.clamp(late, 0, MAX_LEAD) else 0)
	if not finite(length) or length - lead < SHORTEST then
		return nil
	end
	return { from + way * (lead / length), to }
end

-- Did the shot end before the end of its shown path? Then the view has to end it itself.
function EnemyShotRules.endsEarly(path: { any }, reason: any, position: any): boolean
	return reason == "hit" or reason == "cancel" or (path[#path] - position).Magnitude > EARLY
end

return EnemyShotRules
