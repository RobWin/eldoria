--!strict
--[[
	Per-player outbox for the weapon condition message: coalesces bursts, sends at most once per interval with a
	trailing flush, skips an unchanged payload and retries a failed send a bounded number of times. Pure: clock, payload
	and transport are injected, the owner schedules `flush` with `delay` (see EldoriaServer). Same idea as PingOutbox,
	but it holds "dirty" flags instead of messages, so a flush always builds the current state.
]]

export type Options = {
	clock: () -> number,
	build: (player: any, rev: number) -> any, -- the message for that player, built at flush time
	send: (player: any, message: any) -> boolean, -- true only when the message left
	same: (a: any, b: any) -> boolean, -- same content, revision ignored
	empty: any, -- what a client without any message knows
}
type State = {
	dirty: boolean,
	dueAt: number?, -- nil = nothing scheduled
	failures: number,
	lastAttempt: number?,
	rev: number,
	last: any, -- last message SENT
}

local WeaponConditionOutbox = {}

WeaponConditionOutbox.INTERVAL = 0.5
WeaponConditionOutbox.MAX_RETRIES = 3
WeaponConditionOutbox.RETRY_BASE = 1 -- seconds; doubles per retry: 1, 2, 4

function WeaponConditionOutbox.new(options: Options)
	local states: { [any]: State } = {}
	local box = {}

	-- The next flush may run now, or when the interval since the last one has passed. A burst never pushes it back.
	function box.markDirty(player: any)
		local state = states[player]
		if state == nil then
			state = {
				dirty = false,
				dueAt = nil,
				failures = 0,
				lastAttempt = nil,
				rev = 0,
				last = options.empty,
			}
			states[player] = state
		end
		local now = options.clock()
		state.dirty = true
		state.failures = 0
		state.dueAt = if state.lastAttempt
			then math.max(now, state.lastAttempt + WeaponConditionOutbox.INTERVAL)
			else now
	end

	-- Seconds until the player's next flush, or nil when nothing is scheduled.
	function box.delay(player: any, now: number): number?
		local state = states[player]
		if state == nil or state.dueAt == nil then
			return nil
		end
		return math.max(0, state.dueAt - now)
	end

	-- The players whose flush is due.
	function box.due(now: number): { any }
		local players = {}
		for player, state in pairs(states) do
			if state.dueAt ~= nil and state.dueAt <= now then
				table.insert(players, player)
			end
		end
		return players
	end

	-- Revision and last payload are recorded only after a successful send. build and send may throw, not yield.
	function box.flush(player: any): string
		local state = states[player]
		local now = options.clock()
		if state == nil or state.dueAt == nil or state.dueAt > now then
			return "idle"
		end
		state.lastAttempt = now
		state.dueAt = nil
		local rev = state.rev + 1
		local built, message = pcall(options.build, player, rev)
		if built and options.same(message, state.last) then
			state.dirty = false
			state.failures = 0
			return "unchanged"
		end
		if built then
			local ok, sent = pcall(options.send, player, message)
			if ok and sent == true then
				state.dirty = false
				state.failures = 0
				state.rev = rev
				state.last = message
				return "sent"
			end
		end
		if state.failures >= WeaponConditionOutbox.MAX_RETRIES then
			return "gave-up" -- stays dirty; the next markDirty schedules again
		end
		state.dueAt = now + WeaponConditionOutbox.RETRY_BASE * 2 ^ state.failures
		state.failures += 1
		return "retry"
	end

	function box.isDirty(player: any): boolean
		local state = states[player]
		return state ~= nil and state.dirty
	end

	-- The player left: revision, last payload, dirty flag and retries are gone.
	function box.release(player: any)
		states[player] = nil
	end

	return box
end

return WeaponConditionOutbox
