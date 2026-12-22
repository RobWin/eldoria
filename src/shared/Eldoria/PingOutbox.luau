--!strict
--[[
	Eldoria ping outbox: pure client-side rate-limit queue for party ping/clear messages.
	The server drops any message (ping or clear) inside its per-user interval, so every path
	(click, Ctrl+click, right click, Ctrl+right click) goes through one latest-wins outbox:
	a message is sent at once when the interval has passed, otherwise it replaces whatever is
	pending and is released by `due` when the interval ends. `reset` empties it (party change).
	Messages are opaque tables; no Roblox types, time is injected.
]]

export type Outbox = {
	interval: number,
	lastSent: number?,
	pending: any?,
}

local PingOutbox = {}

function PingOutbox.new(interval: number): Outbox
	return { interval = interval, lastSent = nil, pending = nil }
end

-- Returns the message to send now, or nil when it was queued (replacing any older pending one).
function PingOutbox.submit(box: Outbox, message: any, now: number): any?
	if box.lastSent == nil or now < box.lastSent or now - box.lastSent >= box.interval then
		box.lastSent = now
		box.pending = nil
		return message
	end
	box.pending = message
	return nil
end

-- Seconds until the pending message may be sent, or nil when nothing is pending.
function PingOutbox.delay(box: Outbox, now: number): number?
	if box.pending == nil then
		return nil
	end
	local last = box.lastSent :: number
	return math.max(0, box.interval - (now - last))
end

-- Returns the pending message when the interval has passed (and clears it), else nil.
function PingOutbox.due(box: Outbox, now: number): any?
	if box.pending == nil then
		return nil
	end
	local last = box.lastSent :: number
	if now >= last and now - last < box.interval then
		return nil
	end
	local message = box.pending
	box.pending = nil
	box.lastSent = now
	return message
end

function PingOutbox.reset(box: Outbox)
	box.pending = nil
	box.lastSent = nil
end

return PingOutbox
