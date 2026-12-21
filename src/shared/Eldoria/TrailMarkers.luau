--!strict
-- Pure weapon-trail state machine for melee KeyframeMarkers (no Roblox services). Presentation only:
-- markers never trigger a CombatSwing send (hitDelay in MeleeAnimations is the single authority).
--
--   TrailOn                 -> on  (start of the strike)
--   Hit                     -> on  (idempotent; fallback for older sequences that have only Hit/End)
--   TrailOff, End, Stopped  -> off ("Stopped" = track stopped or animator cleanup)
--   anything else           -> unchanged
--
-- Hitstop (speed 0 on Action tracks) only delays markers; it does not reorder them, so it is irrelevant
-- here. If Hit and TrailOff share one time the engine order decides; authored data keeps Hit < TrailOff.

local TrailMarkers = {}

-- Marker names MeleeAnimator listens to (GetMarkerReachedSignal).
TrailMarkers.MARKERS = { "TrailOn", "Hit", "TrailOff", "End" }

local ON = { TrailOn = true, Hit = true }
local OFF = { TrailOff = true, End = true, Stopped = true }

-- Returns the trail state after `event`, given the current state.
function TrailMarkers.next(current: boolean, event: string): boolean
	if ON[event] then
		return true
	elseif OFF[event] then
		return false
	end
	return current
end

return TrailMarkers
