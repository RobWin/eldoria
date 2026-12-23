--!strict
-- Movement 2a (pure): sneak, hit-slow and limp rules with a fake clock (plain numbers), plus source
-- guards that the module stays pure. Subject: { modifiers = MovementModifiers, read = readFile }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

local function has(list: { string }, item: string): boolean
	for _, entry in ipairs(list) do
		if entry == item then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "MovementModifiers: shipped defaults are the planned values and valid",
		run = function(s)
			local M = s.modifiers
			local d = M.DEFAULTS
			expect(
				d.sneakMult == 0.5 and d.hitSlowMult == 0.7 and d.hitSlowSeconds == 0.6,
				"sneak/hit values"
			)
			expect(d.limpBelow == 0.30 and d.limpMinMult == 0.75 and d.floorMult == 0.35, "limp/floor values")
			expect(d.healUseMult == 0.5, "healing value")
			expect(#M.validate(d) == 0, "defaults invalid: " .. table.concat(M.validate(d), ", "))
		end,
	},
	{
		name = "MovementModifiers: validate rejects non-tables, unknown, missing, non-finite and out-of-range",
		run = function(s)
			local M = s.modifiers
			expect(has(M.validate(nil), "not-a-table"), "nil")
			local function with(key: string, value: any): { string }
				local c = table.clone(M.DEFAULTS)
				c[key] = value
				return M.validate(c)
			end
			expect(has(with("extra", 1), "unknown-field:extra"), "unknown")
			expect(has(with("sneakMult", nil), "invalid:sneakMult"), "missing")
			expect(has(with("hitSlowMult", 0 / 0), "invalid:hitSlowMult"), "NaN")
			expect(has(with("hitSlowSeconds", math.huge), "invalid:hitSlowSeconds"), "inf")
			expect(has(with("limpBelow", "0.3"), "invalid:limpBelow"), "string")
			expect(has(with("sneakMult", 1.5), "out-of-range:sneakMult"), "speed-up")
			expect(has(with("floorMult", 0), "out-of-range:floorMult"), "zero floor")
			expect(has(with("hitSlowSeconds", -1), "out-of-range:hitSlowSeconds"), "negative duration")
			expect(has(with("limpMinMult", 0.05), "out-of-range:limpMinMult"), "limp too strong")
			expect(has(with("healUseMult", 0), "out-of-range:healUseMult"), "no full stop")
		end,
	},
	{
		name = "MovementModifiers: limp is 1 at/above limpBelow and linear down to limpMinMult at 0 HP",
		run = function(s)
			local M = s.modifiers
			local d = M.DEFAULTS
			expect(M.limpMult(1, d) == 1, "full HP")
			expect(M.limpMult(0.30, d) == 1, "at threshold")
			expect(near(M.limpMult(0, d), 0.75), "0 HP -> limpMinMult")
			expect(near(M.limpMult(0.15, d), 0.875), "halfway")
			expect(near(M.limpMult(-1, d), 0.75), "negative clamps")
			expect(M.limpMult(0 / 0, d) == 1, "NaN -> 1")
			expect(M.limpMult(nil, d) == 1, "nil -> 1")
		end,
	},
	{
		name = "MovementModifiers: hit-slow lasts hitSlowSeconds, a new hit refreshes and never stacks",
		run = function(s)
			local M = s.modifiers
			local d = M.DEFAULTS
			local st = M.newState()
			expect(not M.hitSlowActive(st, 0), "fresh state inactive")
			M.onHit(st, 10, d)
			expect(M.hitSlowActive(st, 10), "active at hit")
			expect(M.hitSlowActive(st, 10.59), "active inside the window")
			expect(not M.hitSlowActive(st, 10.6), "expired at hitSlowSeconds")
			M.onHit(st, 10.0, d)
			M.onHit(st, 10.4, d) -- refresh
			expect(M.hitSlowActive(st, 10.9), "refreshed window")
			expect(not M.hitSlowActive(st, 11.0), "refresh = now + duration, not stacked")
			local mult = M.compose({ sneaking = false, hpFraction = 1, now = 10.5, state = st }, d)
			expect(near(mult, 0.7), "one hit-slow factor even after two hits: " .. mult)
			expect(not M.hitSlowActive(nil, 1), "nil state")
			expect(not M.hitSlowActive(st, 0 / 0), "NaN clock")
		end,
	},
	{
		name = "MovementModifiers: compose multiplies, refuses sprint while sneaking and clamps to floorMult",
		run = function(s)
			local M = s.modifiers
			local d = M.DEFAULTS
			local m, sprint = M.compose({ sneaking = false, hpFraction = 1, now = 0 }, d)
			expect(m == 1 and sprint == true, "neutral")
			m, sprint = M.compose({ sneaking = true, hpFraction = 1, now = 0 }, d)
			expect(near(m, 0.5) and sprint == false, "sneak halves speed and refuses sprint")
			local st = M.newState()
			M.onHit(st, 0, d)
			m, sprint = M.compose({ sneaking = false, hpFraction = 0.15, now = 0.1, state = st }, d)
			expect(near(m, 0.7 * 0.875) and sprint == true, "hit-slow * limp")
			m = M.compose({ sneaking = true, hpFraction = 0, now = 0.1, state = st }, d)
			expect(near(m, 0.35), "0.5 * 0.7 * 0.75 = 0.2625 clamps to floor 0.35: " .. m)
			m = M.compose({ sneaking = true, hpFraction = 0, now = 5, state = st }, d)
			expect(near(m, 0.375), "after expiry: 0.5 * 0.75")
			m, sprint = M.compose({ healing = true, hpFraction = 1, now = 0 }, d)
			expect(near(m, 0.5) and sprint == false, "a healing item halves speed and refuses sprint")
			m, sprint = M.compose({ healing = true, sneaking = true, hpFraction = 1, now = 0 }, d)
			expect(near(m, 0.35) and sprint == false, "with sneaking: the floor")
			m, sprint = M.compose({ healing = false, hpFraction = 1, now = 0 }, d)
			expect(m == 1 and sprint == true, "over")
			m, sprint = M.compose(nil, d)
			expect(m == 1 and sprint == true, "nil input neutral")
		end,
	},
	{
		name = "MovementModifiers and SpeedModifier source: no requires, no Instances, no services",
		run = function(s)
			for _, path in ipairs({
				"src/shared/Eldoria/MovementModifiers.luau",
				"src/shared/SurvivorCore/systems/SpeedModifier.luau",
			}) do
				local text = s.read(path)
				for _, needle in ipairs({
					"require(",
					"game:",
					"game.",
					"script.",
					"Instance.new",
					"GetService",
					":IsA(",
					"os.clock",
					"task.",
				}) do
					expect(not string.find(text, needle, 1, true), path .. " must not use " .. needle)
				end
			end
		end,
	},
}

return cases
