--[[
	How far the shown arrow of the own bow is ahead of the server's message (docs/RANGED-ANIMATION.md, section 16).
	Presentation only: it decides which BowShot is the own predicted one, never a hit.

	EldoriaBow shows an arrow at the release, before the server answered. When BowShot and CombatResult arrive, that arrow has
	been flying for a while: the lead. The view of the arrow, the hit effects (EldoriaHitFeedback) and the hit sound
	(EldoriaAudio) must use the same one, whichever script is called first. So the first question about a shot decides
	and the answer is kept. BowShot carries a thinned path and CombatResult the full one, so a shot is known by its
	first point, last point and speed.

	  ShotLead.released(origin, shown)  own release from `origin` (root + 1.5, as the server); shown: an arrow was predicted
	  ShotLead.accepted()               the server answered "fired"
	  ShotLead.drop()                   the release is off: cancelled, rejected or respawned
	  ShotLead.of(path, speed, own?)    seconds the shot is already under way (0 unless predicted), and whether it is the
	                                    own one. own = true: the caller knows it is (CombatResult goes to the shooter only)
	  ShotLead.wait(payload)            seconds until the shot of an own CombatResult arrives on screen
	Not run in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShotPath = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("ShotPath"))

local ShotLead = {}

ShotLead.SECONDS = 1 -- a release without an answer is given up after this time (as BowIntent.TIMEOUT)
-- Studs between the origin at the release and the path. The server sees a runner (24 studs/s) or the end of a dodge late.
ShotLead.REACH = 12
local KEEP_SECONDS = 2 -- how long an answer is kept for the other scripts

local pending = nil -- the own release without its shot: { at, origin, shown, accepted }
local decided = {} -- [key] = { at, own, start = when the predicted arrow left, or nil }

local function keyOf(path, speed)
	local first, last = path[1], path[#path]
	return string.format(
		"%.3f %.3f %.3f %.3f %.3f %.3f %.3f",
		first.X,
		first.Y,
		first.Z,
		last.X,
		last.Y,
		last.Z,
		speed
	)
end

function ShotLead.released(origin, shown)
	pending = { at = os.clock(), origin = origin, shown = shown, accepted = false }
	table.clear(decided) -- the same shot again (standing still) has the same key
end

function ShotLead.accepted()
	if pending then
		pending.accepted = true
	end
end

function ShotLead.drop()
	pending = nil
end

function ShotLead.of(path, speed, own)
	local now = os.clock()
	for key, entry in pairs(decided) do
		if now - entry.at > KEEP_SECONDS then
			decided[key] = nil
		end
	end
	local key = keyOf(path, speed)
	local entry = decided[key]
	if not entry then
		local mine = pending ~= nil
			and (own == true or pending.accepted)
			and now - pending.at < ShotLead.SECONDS
			and (path[1] - pending.origin).Magnitude <= ShotLead.REACH
		entry = { at = now, own = mine, start = if mine and pending.shown then pending.at else nil }
		decided[key] = entry
		if mine then
			pending = nil
		end
	end
	local lead = if entry.start then math.min(now - entry.start, ShotPath.duration(path, speed)) else 0
	return lead, entry.own
end

function ShotLead.wait(payload)
	local duration = ShotPath.duration(payload.path, payload.speed)
	if payload.source ~= "bow" or duration <= 0 then
		return duration
	end
	return math.max(0, duration - (ShotLead.of(payload.path, payload.speed, true)))
end

return ShotLead
