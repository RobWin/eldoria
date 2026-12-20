--!strict
-- Tests for src/shared/Eldoria/MeleeCombo.luau (pure client melee combo gating).
type Case = { name: string, run: (any) -> () }

-- Pins bufferWindow = 0.15 explicitly so older tests keep exercising other behaviour; the default window
-- is covered by defaultConfig below.
local function config(steps: { { number } }?): any
	local list = {}
	for _, s in ipairs(steps or { { 0.12, 0.5 }, { 0.1, 0.5 }, { 0.15, 0.55 } }) do
		table.insert(list, { hitDelay = s[1], duration = s[2] })
	end
	return { steps = list, resetAfter = 1.2, cooldown = 0.6, jitter = 0.05, bufferWindow = 0.15 }
end

-- Same shape as MeleeAnimations.getConfig: no cooldown/jitter/bufferWindow, so MeleeCombo defaults apply.
local function defaultConfig(steps: { { number } }?): any
	local cfg = config(steps)
	cfg.cooldown = nil
	cfg.jitter = nil
	cfg.bufferWindow = nil
	return cfg
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

local cases: { Case } = {
	{
		name = "meleecombo accepts the first swing and computes the send time",
		run = function(m)
			local state = m.newState()
			local d = m.request(state, "sword", config(), 10)
			assert(d.kind == "accept" and d.step == 1, "first swing accepted as step 1")
			assert(near(d.swingAt, 10) and near(d.sendAt, 10.12), "send = start + hitDelay")
		end,
	},
	{
		name = "meleecombo does not handle a nil weaponType or empty config",
		run = function(m)
			local state = m.newState()
			assert(m.request(state, nil, config(), 0).kind == "unhandled", "nil weaponType")
			assert(m.request(state, "sword", nil, 0).kind == "unhandled", "nil config")
			assert(m.request(state, "sword", { steps = {} }, 0).kind == "unhandled", "no steps")
			assert(state.step == 0 and state.lastSendAt == nil, "state untouched")
		end,
	},
	{
		name = "meleecombo rejects a click far inside the cooldown and does not advance",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", config(), 10)
			local d = m.request(state, "sword", config(), 10.2)
			assert(d.kind == "reject", "too early to buffer")
			assert(state.step == 1 and state.bufferedAt == nil, "no advance, no buffer")
		end,
	},
	{
		name = "meleecombo buffers an early click within the window and fires it when ready",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", config(), 10) -- sent 10.12, ready 10.12+0.65 = 10.77
			-- step 2 hitDelay 0.1: swing may start at 10.77 - 0.1 = 10.67
			local d = m.request(state, "sword", config(), 10.55)
			assert(d.kind == "buffer" and near(d.swingAt, 10.67), "buffered until swing start")
			assert(state.step == 1, "buffer does not advance the step")
			assert(m.flush(state, "sword", config(), 10.6) == nil, "not due yet")
			local fired = m.flush(state, "sword", config(), 10.67)
			assert(fired ~= nil and fired.kind == "accept" and fired.step == 2, "fires as step 2")
			assert(fired.sendAt >= 10.12 + 0.65 - 1e-9, "send respects cooldown plus jitter")
			assert(state.bufferedAt == nil, "buffer consumed")
		end,
	},
	{
		name = "meleecombo buffers only one click and expires outside the window",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", config(), 10)
			assert(m.request(state, "sword", config(), 10.6).kind == "buffer", "first early click buffered")
			assert(m.request(state, "sword", config(), 10.61).kind == "reject", "second click rejected")
			local s2 = m.newState()
			m.request(s2, "sword", config(), 10)
			assert(m.request(s2, "sword", config(), 10.3).kind == "reject", "outside window rejected")
		end,
	},
	{
		name = "meleecombo default buffer window is 0.40 s (no bufferWindow in the config)",
		run = function(m)
			assert(near(m.DEFAULT_BUFFER_WINDOW, 0.40), "default constant is 0.40")
			-- Step 1 sends at 10.12, ready 10.77; step 2 hitDelay 0.1 -> swing may start at 10.67.
			-- Window edge is 10.67 - 0.40 = 10.27; never test the exact boundary (float rounding).
			local inside = m.newState()
			m.request(inside, "sword", defaultConfig(), 10)
			local d = m.request(inside, "sword", defaultConfig(), 10.28)
			assert(d.kind == "buffer" and near(d.swingAt, 10.67), "just inside the window is buffered")
			local outside = m.newState()
			m.request(outside, "sword", defaultConfig(), 10)
			assert(
				m.request(outside, "sword", defaultConfig(), 10.26).kind == "reject",
				"just outside rejected"
			)
			assert(outside.bufferedAt == nil, "rejected click buffers nothing")
		end,
	},
	{
		name = "meleecombo default window keeps a single buffer slot",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", defaultConfig(), 10)
			assert(m.request(state, "sword", defaultConfig(), 10.3).kind == "buffer", "first click buffered")
			assert(
				m.request(state, "sword", defaultConfig(), 10.4).kind == "reject",
				"second click queues nothing"
			)
			assert(near(state.bufferedAt, 10.67), "slot unchanged by the second click")
		end,
	},
	{
		name = "meleecombo default window: cancel drops the buffer and the send gate is independent of it",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", defaultConfig(), 10)
			assert(m.request(state, "sword", defaultConfig(), 10.3).kind == "buffer", "buffered")
			m.cancel(state)
			assert(m.flush(state, "sword", defaultConfig(), 11) == nil, "nothing to flush after cancel")
			-- Shorter next hitDelay (step 2 sends immediately): the send must still be >= lastSend + 0.65.
			local cfg = defaultConfig({ { 0.3, 0.5 }, { 0, 0.5 } })
			local s = m.newState()
			local first = m.request(s, "sword", cfg, 0) -- send at 0.3, ready 0.95
			local d = m.request(s, "sword", cfg, 0.6)
			assert(d.kind == "buffer" and near(d.swingAt, 0.95), "buffered until the gate opens")
			local fired = m.flush(s, "sword", cfg, d.swingAt)
			assert(
				fired ~= nil and fired.sendAt - first.sendAt >= 0.65 - 1e-9,
				"send gate >= lastSend + 0.65"
			)
		end,
	},
	{
		name = "meleecombo cancel on unequip drops the buffered click",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", config(), 10)
			assert(m.request(state, "sword", config(), 10.6).kind == "buffer", "buffered")
			m.cancel(state)
			assert(m.flush(state, "sword", config(), 11) == nil, "nothing to flush after cancel")
		end,
	},
	{
		name = "meleecombo advances steps only on accepted swings and wraps around",
		run = function(m)
			local state = m.newState()
			local t = 0
			local seen = {}
			for _ = 1, 4 do
				local d = m.request(state, "sword", config(), t)
				assert(d.kind == "accept", "accepted at t=" .. t)
				table.insert(seen, d.step)
				t += 0.8
			end
			assert(seen[1] == 1 and seen[2] == 2 and seen[3] == 3 and seen[4] == 1, "1,2,3,1")
			m.request(state, "sword", config(), t - 0.8 + 0.1) -- rejected
			assert(state.step == 1, "rejected click did not advance")
		end,
	},
	{
		name = "meleecombo resets to step 1 after the idle period",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", config(), 0)
			assert(m.request(state, "sword", config(), 1).step == 2, "within resetAfter continues")
			local d = m.request(state, "sword", config(), 1 + 1.3)
			assert(d.kind == "accept" and d.step == 1, "idle longer than resetAfter restarts")
		end,
	},
	{
		name = "meleecombo send gate is cooldown plus jitter",
		run = function(m)
			local cfg = config({ { 0, 0.5 } })
			local state = m.newState()
			local first = m.request(state, "axe", cfg, 0)
			assert(near(m.nextReadyAt(state, cfg), first.sendAt + 0.65), "ready = lastSend + 0.6 + 0.05")
			assert(m.request(state, "axe", cfg, 0.64).kind == "buffer", "just before ready buffers")
			local s2 = m.newState()
			m.request(s2, "axe", cfg, 0)
			assert(m.request(s2, "axe", cfg, 0.65).kind == "accept", "at ready accepts")
		end,
	},
	{
		name = "meleecombo a shorter next hitDelay cannot undercut the server cooldown",
		run = function(m)
			-- step 1 sends 0.3 after start, step 2 sends immediately: naive swing spacing of 0.6 would
			-- send only 0.3 s apart.
			local cfg = config({ { 0.3, 0.5 }, { 0, 0.5 } })
			local state = m.newState()
			local a = m.request(state, "sword", cfg, 0) -- send at 0.3
			local b = m.request(state, "sword", cfg, 0.6)
			assert(
				b.kind ~= "accept" or b.sendAt - a.sendAt >= 0.65 - 1e-9,
				"send spacing >= cooldown + jitter"
			)
			local c = m.request(m.newState(), "sword", cfg, 0)
			assert(c.kind == "accept", "sanity")
			local s = m.newState()
			local first = m.request(s, "sword", cfg, 0)
			local second = m.request(s, "sword", cfg, 0.6)
			if second.kind == "buffer" then
				local flushed = m.flush(s, "sword", cfg, second.swingAt)
				assert(
					flushed ~= nil and flushed.sendAt - first.sendAt >= 0.65 - 1e-9,
					"buffered send honours gate"
				)
			else
				assert(second.kind == "reject", "never accepted undercutting")
			end
		end,
	},
	{
		name = "meleecombo playback speed keeps the animation within the cooldown",
		run = function(m)
			local cfg = config()
			local step = cfg.steps[1]
			assert(m.playbackSpeed(nil, step, cfg) == 1, "unknown length plays at 1")
			assert(m.playbackSpeed(0.3, step, cfg) == 1, "short track never slowed")
			local speed = m.playbackSpeed(1.5, step, cfg)
			assert(near(speed, 3) and 1.5 / speed <= 0.6, "long track sped up to the duration")
			local slow = { hitDelay = 0, duration = 2 }
			assert(1.5 / m.playbackSpeed(1.5, slow, cfg) <= 0.6 + 1e-9, "duration capped by the cooldown")
		end,
	},
	{
		name = "meleecombo early flush keeps the buffer and reports the remaining wait",
		run = function(m)
			local state = m.newState()
			m.request(state, "sword", config(), 10)
			local d = m.request(state, "sword", config(), 10.6)
			assert(d.kind == "buffer", "buffered")
			local flushed, remaining = m.flush(state, "sword", config(), d.swingAt - 0.01)
			assert(flushed == nil and remaining ~= nil and near(remaining, 0.01), "early: wait the rest")
			assert(state.bufferedAt ~= nil, "buffer kept")
			local later = m.flush(state, "sword", config(), d.swingAt)
			assert(later ~= nil and later.kind == "accept", "fires once due")
			local none, rem = m.flush(state, "sword", config(), d.swingAt + 1)
			assert(none == nil and rem == nil, "nothing buffered afterwards")
		end,
	},
	{
		name = "meleecombo a send by another tool gates the next animated swing",
		run = function(m)
			local state = m.newState()
			m.recordSend(state, 10) -- pickaxe swing sent at t=10
			assert(m.request(state, "sword", config(), 10.1).kind == "reject", "inside cooldown, too early")
			local d = m.request(state, "sword", config(), 10.45)
			assert(d.kind == "buffer", "close to ready buffers")
			local fired = m.flush(state, "sword", config(), d.swingAt)
			assert(fired ~= nil and fired.sendAt >= 10.65 - 1e-9, "send honours cooldown plus jitter")
			m.recordSend(state, 5)
			assert(state.lastSendAt >= 10.65, "recordSend never lowers lastSendAt")
		end,
	},
}

return cases
