--!strict
-- Tests for src/shared/Eldoria/OpenableRules.luau and the door server/client source contract.
type Case = { name: string, run: (any) -> () }

local function request(over: any?): any
	local r = { now = 10, distance = 3, alive = true, occupants = 0 }
	for k, v in pairs(over or {}) do
		r[k] = v
	end
	return r
end

local cases: { Case } = {
	{
		name = "openable toggles open then closed and starts the cooldown",
		run = function(rules)
			local state, config = rules.newState(false), rules.config(nil, nil)
			local r = rules.tryToggle(state, config, request())
			assert(r.ok and r.open and state.open, "opens")
			assert(state.readyAt == 10 + config.cooldown, "cooldown started")
			r = rules.tryToggle(state, config, request({ now = 11 }))
			assert(r.ok and not r.open and not state.open, "closes")
		end,
	},
	{
		name = "openable refuses inside cooldown without changing state",
		run = function(rules)
			local state, config = rules.newState(false), rules.config(nil, 2)
			assert(rules.tryToggle(state, config, request()).ok, "first toggle")
			local r = rules.tryToggle(state, config, request({ now = 11 }))
			assert(not r.ok and r.reason == "cooldown" and state.open, "still open")
			assert(rules.tryToggle(state, config, request({ now = 12 })).ok, "ready again")
		end,
	},
	{
		name = "openable refuses out of range, dead, and non finite input",
		run = function(rules)
			local state, config = rules.newState(false), rules.config(nil, nil)
			assert(rules.tryToggle(state, config, request({ distance = 50 })).reason == "range", "range")
			assert(rules.tryToggle(state, config, request({ alive = false })).reason == "dead", "dead")
			assert(
				rules.tryToggle(state, config, request({ distance = 0 / 0 })).reason == "invalid",
				"invalid"
			)
			assert(
				rules.tryToggle(state, config, request({ now = math.huge })).reason == "invalid",
				"invalid"
			)
			assert(
				rules.tryToggle(state, config, request({ occupants = 0 / 0 })).reason == "invalid",
				"invalid"
			)
			assert(not state.open and state.readyAt == 0, "refusals leave state untouched")
		end,
	},
	{
		name = "openable never closes on a living humanoid but may open",
		run = function(rules)
			local state, config = rules.newState(true), rules.config(nil, 0)
			local r = rules.tryToggle(state, config, request({ occupants = 1 }))
			assert(not r.ok and r.reason == "blocked" and state.open, "stays open")
			assert(rules.canClose(0) and not rules.canClose(2) and not rules.canClose(0 / 0), "canClose")
			assert(rules.tryToggle(state, config, request({ occupants = 0 })).ok, "closes when clear")
			assert(
				rules.tryToggle(state, config, request({ occupants = 3 })).open,
				"opening ignores occupants"
			)
		end,
	},
	{
		name = "openable config falls back and clamps",
		run = function(rules)
			local c = rules.config("x", 0 / 0)
			assert(c.range == rules.DEFAULT_RANGE and c.cooldown == rules.DEFAULT_COOLDOWN, "defaults")
			c = rules.config(1e9, -5)
			assert(c.range == rules.MAX_RANGE and c.cooldown == 0, "clamped")
		end,
	},
	{
		name = "openable collider CanCollide and CanQuery always change together",
		run = function(rules)
			for _, open in ipairs({ true, false }) do
				local f = rules.colliderFlags(open)
				assert(f.CanCollide == f.CanQuery, "pair must match")
				assert(f.CanCollide == not open, "solid only when closed")
			end
			local leaf = rules.leafFlags()
			assert(leaf.CanCollide == false and leaf.CanQuery == false, "leaves never collide or query")
		end,
	},
}

return cases
