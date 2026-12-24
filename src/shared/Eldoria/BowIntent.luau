--!strict
-- Pure input state machine of the bow client: which intent to send for a button, an answer or a cancel (no requires, no
-- services). It decides nothing about a shot; the server does. docs/RANGED-ANIMATION.md section 9, slice 3d.
--
-- PHASES (what this client knows about the server's draw)
--   idle       nothing asked
--   requested  BowDraw sent, no answer yet
--   open       the server confirmed the draw (BowState "drawing") and the button is held
--   closing    BowRelease sent, no answer yet
-- There is no request id, so a new BowDraw waits until the previous request is answered or TIMEOUT has passed.
-- `held` = the button is down by an accepted press; a cancel clears it, so the button must be pressed again.
--
-- EVERY "drawing" is dealt with, also a late one: adopted while the button is held and the tool can be used, else ended
-- with a release without a target. So a tap before the first answer never leaves a draw open on the server, and
-- "tap, then press and hold before the first answer" takes over the draw of the tap.
--
-- COMMANDS returned to the client
--   "draw"   send BowDraw
--   "fire"   send BowRelease with the target point
--   "abort"  send BowRelease WITHOUT a target (the server refuses it as invalid_aim: no ammo, no cooldown, draw ended)
--   "begin"  start the local draw pose

export type Phase = "idle" | "requested" | "open" | "closing"
export type Intent = { phase: Phase, held: boolean, deadline: number? }

local BowIntent = {}

BowIntent.TIMEOUT = 1 -- seconds without an answer

function BowIntent.new(): Intent
	return { phase = "idle", held = false, deadline = nil }
end

local function enter(intent: Intent, phase: Phase, deadline: number?)
	intent.phase = phase
	intent.deadline = deadline
end

-- Button down. eligible: ranged tool held, alive, cursor locked, not blocking or action locked.
function BowIntent.press(intent: Intent, eligible: boolean, now: number): "draw"?
	if not eligible then
		return nil
	end
	intent.held = true
	if intent.phase ~= "idle" then
		return nil -- the previous request is still unanswered; its "drawing" may still be adopted
	end
	enter(intent, "requested", now + BowIntent.TIMEOUT)
	return "draw"
end

-- Button up: ends an open draw with exactly one release.
function BowIntent.lift(intent: Intent, eligible: boolean, now: number): ("fire" | "abort")?
	intent.held = false
	if intent.phase ~= "open" then
		return nil
	end
	enter(intent, "closing", now + BowIntent.TIMEOUT)
	return if eligible then "fire" else "abort"
end

-- Unequip, death, respawn, free cursor, block or action lock. An unanswered request stays: its answer ends the draw.
function BowIntent.cancel(intent: Intent, now: number): "abort"?
	intent.held = false
	if intent.phase ~= "open" then
		return nil
	end
	enter(intent, "closing", now + BowIntent.TIMEOUT)
	return "abort"
end

-- BowState of the server. Unknown states change nothing.
function BowIntent.answer(intent: Intent, state: any, eligible: boolean, now: number): ("begin" | "abort")?
	if state == "drawing" then
		if intent.held and eligible then
			enter(intent, "open")
			return "begin"
		end
		intent.held = false
		enter(intent, "closing", now + BowIntent.TIMEOUT)
		return "abort"
	elseif state == "fired" or state == "cancelled" or (state == "rejected" and intent.phase ~= "open") then
		enter(intent, "idle") -- an open draw ends only with fired or cancelled, not with rejected
	end
	return nil
end

-- Gives up an unanswered request. Call it regularly while the phase is not idle.
function BowIntent.tick(intent: Intent, now: number)
	if intent.deadline and now >= intent.deadline then
		enter(intent, "idle")
	end
end

return table.freeze(BowIntent)
