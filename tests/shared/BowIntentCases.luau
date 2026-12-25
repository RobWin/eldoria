--!strict
-- Tests for the pure bow client modules BowIntent (what is sent when) and BowAim (screen centre to world point), and for
-- the bound of remote draws in RangedPose. subject = { intent = BowIntent, aim = BowAim, pose = RangedPose, Vector3 }
type Case = { name: string, run: (any) -> () }

local function eq(actual: any, expected: any, label: string)
	assert(
		actual == expected,
		string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
	)
end

local cases: { Case } = {
	{
		name = "bowintent: one press, one BowDraw; the pose begins only on drawing; one release fires once",
		run = function(s)
			local B = s.intent
			local i = B.new()
			eq(B.press(i, true, 0), "draw", "press")
			eq(i.phase, "requested", "phase")
			eq(B.press(i, true, 0.1), nil, "double press before the answer")
			eq(B.answer(i, "drawing", true, 0.2), "begin", "ack")
			eq(i.phase, "open", "open")
			eq(B.press(i, true, 0.3), nil, "press in an open draw")
			eq(B.lift(i, true, 1), "fire", "release")
			eq(B.lift(i, true, 1), nil, "only one release")
			eq(B.press(i, true, 1.1), nil, "blocked until the shot is answered")
			B.lift(i, true, 1.1)
			eq(B.answer(i, "fired", true, 1.2), nil, "fired")
			eq(i.phase, "idle", "idle")
			eq(B.press(i, true, 1.3), "draw", "next shot")
		end,
	},
	{
		name = "bowintent: a tap before the ack fires at once, once; its drawing is swallowed, also with the button down again",
		run = function(s)
			local B = s.intent
			for _, again in ipairs({ false, true }) do
				for _, outcome in ipairs({ "fired", "cancelled", "rejected" }) do
					local label = outcome .. (if again then ", pressed again" else "")
					local i = B.new()
					B.press(i, true, 0)
					eq(B.lift(i, true, 0.1), "fire", label .. ": released")
					eq(i.phase, "closing", label .. ": waits for the answer")
					eq(B.lift(i, true, 0.1), nil, label .. ": once")
					if again then
						eq(B.press(i, true, 0.15), nil, label .. ": lost while closing")
					end
					eq(B.answer(i, "drawing", true, 0.2), nil, label .. ": swallowed")
					eq(i.phase, "closing", label .. ": still waits")
					eq(B.answer(i, outcome, true, 0.3), nil, label)
					eq(i.phase, "idle", label .. ": resolved")
					eq(B.lift(i, true, 0.4), nil, label .. ": nothing left to release")
					eq(B.press(i, true, 0.5), "draw", label .. ": next press")
					eq(B.answer(i, "drawing", true, 0.6), "begin", label .. ": its drawing counts")
				end
			end
		end,
	},
	{
		name = "bowintent: only one drawing is swallowed; an outcome without it clears the mark",
		run = function(s)
			local B = s.intent
			local i = B.new()
			B.press(i, true, 0)
			B.lift(i, true, 0.1)
			B.answer(i, "drawing", true, 0.2)
			eq(B.answer(i, "drawing", true, 0.3), "abort", "a second one is ended")
			for _, outcome in ipairs({ "fired", "cancelled", "rejected" }) do
				i = B.new()
				B.press(i, true, 0)
				B.lift(i, true, 0.1)
				B.answer(i, outcome, true, 0.2)
				eq(B.answer(i, "drawing", true, 0.3), "abort", "after " .. outcome)
			end
		end,
	},
	{
		name = "bowintent: a tap without an answer times out; a late drawing is ended, or adopted while held",
		run = function(s)
			local B = s.intent
			for _, held in ipairs({ false, true }) do
				local i = B.new()
				B.press(i, true, 0)
				B.lift(i, true, 0.5)
				B.tick(i, 0.5 + B.TIMEOUT - 0.01)
				eq(i.phase, "closing", "the time counts from the release")
				B.tick(i, 0.5 + B.TIMEOUT)
				eq(i.phase, "idle", "timed out")
				if held then
					eq(B.press(i, true, 2), "draw", "press again")
				end
				eq(B.answer(i, "drawing", true, 5), if held then "begin" else "abort", "late drawing")
			end
		end,
	},
	{
		name = "bowintent: a tap that was cancelled, is ineligible or in the cooldown sends nothing; its drawing is ended",
		run = function(s)
			local B = s.intent
			local taps: { [string]: (any) -> any } = {
				cancelled = function(i)
					eq(B.cancel(i, 0.05), nil, "nothing to end yet")
					return B.lift(i, true, 0.1)
				end,
				ineligible = function(i)
					return B.lift(i, false, 0.1)
				end,
				cooldown = function(i)
					return B.lift(i, true, 0.1, true)
				end,
			}
			for name, tap in pairs(taps) do
				for _, at in ipairs({ 0.2, 5 }) do
					local i = B.new()
					B.press(i, true, 0)
					eq(tap(i), nil, name .. ": nothing sent")
					eq(i.phase, "requested", name .. ": the request stays")
					B.tick(i, at)
					eq(B.answer(i, "drawing", true, at), "abort", name .. ": ack at " .. at)
					eq(i.phase, "closing", name .. ": waits for the answer")
					eq(B.answer(i, "cancelled", true, at + 0.1), nil, name .. ": cancelled")
					eq(B.answer(i, "rejected", true, at + 0.1), nil, name .. ": rejected")
					eq(i.phase, "idle", name .. ": resolved")
				end
			end
			local i = B.new()
			B.press(i, true, 0)
			B.answer(i, "drawing", true, 0.1)
			eq(B.lift(i, true, 0.2, true), "fire", "an open draw is released in the cooldown too")
		end,
	},
	{
		name = "bowintent: press and hold before the ack of a tap that did not shoot adopts its draw",
		run = function(s)
			local B = s.intent
			local i = B.new()
			eq(B.press(i, true, 0), "draw", "tap")
			eq(B.lift(i, true, 0.05, true), nil, "in the cooldown")
			eq(B.press(i, true, 0.1), nil, "second press sends nothing")
			eq(B.answer(i, "drawing", true, 0.2), "begin", "adopted")
			eq(B.lift(i, true, 1), "fire", "one release")
			eq(B.lift(i, true, 1), nil, "exactly one")
		end,
	},
	{
		name = "bowintent: timeout frees the press; a drawing after it is adopted while held",
		run = function(s)
			local B = s.intent
			local i = B.new()
			B.press(i, true, 0)
			B.tick(i, B.TIMEOUT - 0.01)
			eq(i.phase, "requested", "not yet")
			B.tick(i, B.TIMEOUT)
			eq(i.phase, "idle", "timed out")
			eq(B.answer(i, "drawing", true, 1.5), "begin", "late ack, still held")
			B.tick(i, 100)
			eq(i.phase, "open", "an open draw has no local timeout")
			eq(B.lift(i, true, 101), "fire", "release")
			B.tick(i, 102)
			eq(i.phase, "idle", "unanswered release times out")
			eq(B.press(i, true, 102), "draw", "press again")
		end,
	},
	{
		name = "bowintent: rejected clears a request but never an open draw; unknown answers change nothing",
		run = function(s)
			local B = s.intent
			local i = B.new()
			B.press(i, true, 0)
			B.answer(i, "nonsense", true, 0.1)
			B.answer(i, nil, true, 0.1)
			eq(i.phase, "requested", "unknown state")
			B.answer(i, "rejected", true, 0.1)
			eq(i.phase, "idle", "request refused")
			B.lift(i, true, 0.2)
			B.press(i, true, 0.3)
			B.answer(i, "drawing", true, 0.4)
			B.answer(i, "rejected", true, 0.5)
			eq(i.phase, "open", "already_drawing does not end the draw")
			B.answer(i, "cancelled", true, 0.6)
			eq(i.phase, "idle", "cancelled ends it")
			eq(B.lift(i, true, 0.7), nil, "nothing left to release")
		end,
	},
	{
		name = "bowintent: cancel ends an open draw once and a requested one on its ack; stale answers are harmless",
		run = function(s)
			local B = s.intent
			local i = B.new()
			eq(B.cancel(i, 0), nil, "idle")
			B.press(i, true, 0)
			B.answer(i, "drawing", true, 0.1)
			eq(B.cancel(i, 0.2), "abort", "open")
			eq(B.cancel(i, 0.2), nil, "once")
			eq(B.lift(i, true, 0.3), nil, "button up after a cancel")
			B.answer(i, "fired", true, 0.4) -- stale
			eq(i.phase, "idle", "stale fired")
			eq(B.lift(i, true, 0.5), nil, "release without a draw")
			B.press(i, true, 1)
			eq(B.cancel(i, 1.1), nil, "no answer yet: nothing to end")
			eq(B.answer(i, "drawing", true, 1.2), "abort", "button must be pressed again")
		end,
	},
	{
		name = "bowintent: without eligibility no press, no adoption and no shot",
		run = function(s)
			local B = s.intent
			local i = B.new()
			eq(B.press(i, false, 0), nil, "press")
			eq(i.held, false, "not held")
			B.press(i, true, 0)
			eq(B.answer(i, "drawing", false, 0.1), "abort", "ack")
			B.answer(i, "cancelled", true, 0.2)
			B.press(i, true, 0.3)
			B.answer(i, "drawing", true, 0.4)
			eq(B.lift(i, false, 0.5), "abort", "release")
		end,
	},
	{
		name = "bowaim: starts beside the character, ends at the hit or at the maximum range",
		run = function(s)
			local V, A = s.Vector3, s.aim
			local camera, root = V.new(2, 5, 12), V.new(0, 3, 0)
			local from, span = A.cast(camera, V.new(0, 0, -1), root, 300)
			assert((from - V.new(2, 5, 0)).Magnitude < 1e-4, "start skips what is before the character")
			assert((span - V.new(0, 0, -300)).Magnitude < 1e-3, "span is the weapon range")
			assert(
				(A.point(from, span, nil) - V.new(2, 5, -300)).Magnitude < 1e-3,
				"no hit: maximum range along the ray"
			)
			eq(A.point(from, span, V.new(1, 2, -40)), V.new(1, 2, -40), "hit")
			local behind = A.cast(camera, V.new(0, 0, 1), root, 300)
			assert((behind - camera).Magnitude < 1e-4, "never starts behind the camera")
			local _, long = A.cast(camera, V.new(0, 0, -5), root, 10)
			assert(math.abs(long.Magnitude - 10) < 1e-3, "direction is normalised")
		end,
	},
	{
		name = "bowaim: non-finite, zero and huge input gives nil",
		run = function(s)
			local V, A = s.Vector3, s.aim
			local ok, nan = V.new(0, 0, -1), 0 / 0
			for _, bad in ipairs({ V.new(nan, 0, 0), V.new(0, math.huge, 0), V.new(0, 0, 1e6) }) do
				eq(A.cast(bad, ok, ok, 10), nil, "camera")
				eq(A.cast(ok, bad, ok, 10), nil, "direction")
				eq(A.cast(ok, ok, bad, 10), nil, "character")
				eq(A.point(ok, ok, bad), nil, "hit")
			end
			eq(A.cast(ok, V.new(0, 0, 0), ok, 10), nil, "zero direction")
			for _, range in ipairs({ 0, -1, nan, math.huge, "10", false } :: { any }) do
				eq(A.cast(ok, ok, ok, range), nil, "range " .. tostring(range))
			end
			eq(A.cast(ok, ok, ok, nil), nil, "no range")
		end,
	},
	{
		name = "rangedpose: remote draws are bounded by radius and number",
		run = function(s)
			local P = s.pose
			eq(P.REMOTE_CAP, 8, "cap")
			eq(P.REMOTE_RADIUS, 150, "radius")
			eq(P.allowsRemote(7, 150), true, "last slot at the edge")
			eq(P.allowsRemote(8, 0), false, "full")
			eq(P.allowsRemote(0, 150.1), false, "too far")
			eq(P.allowsRemote(0, 0 / 0), false, "NaN")
		end,
	},
}

return cases
