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
TrailMarkers.MARKERS = { "TrailOn", "Hit", "TrailOff", "End", "TrailStart", "TrailEnd", "RecoveryEnd" }

-- Studio export compatibility. These are cue times, not hit authorization or input buffer gates.
-- Reuse existing keyframe instants so adding markers cannot perturb pose interpolation.
TrailMarkers.EXPORT_ALIASES = {
	{ name = "HitStart", at = "Hit" },
	{ name = "HitEnd", at = "TrailOff" },
	{ name = "TrailStart", at = "TrailOn" },
	{ name = "TrailEnd", at = "TrailOff" },
	{ name = "ComboWindowOpen", at = "TrailOff" },
	{ name = "ComboWindowClose", at = "End" },
	{ name = "RecoveryEnd", at = "End" },
}

local ON = { TrailOn = true, Hit = true, TrailStart = true }
local OFF = { TrailOff = true, End = true, Stopped = true, TrailEnd = true, RecoveryEnd = true }

-- The streak covers only the outer blade: this share of the blade length, at most this many studs.
TrailMarkers.SPAN_SHARE = 0.35
TrailMarkers.SPAN_MAX = 1.0

-- Where the streak begins and ends along the blade axis, in studs from the part's middle towards the tip.
-- length: size of the part along that axis. The streak ends at the tip.
function TrailMarkers.bladeSpan(length: number): (number, number)
	local tip = length / 2
	return tip - math.min(length * TrailMarkers.SPAN_SHARE, TrailMarkers.SPAN_MAX), tip
end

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
