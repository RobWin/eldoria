--!strict
-- Vendor SpeedModifier (SurvivorCore systems/SpeedModifier, Movement 2a): fail-open provider slot.
-- Lune only; no Studio run. Subject: { load = () -> module, read = readFile }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {
	{
		name = "SpeedModifier: no provider fails open to (1, true)",
		run = function(s)
			local m = s.load()
			local mult, sprint = m.get({}, {}, 0)
			expect(mult == 1 and sprint == true, "no provider -> neutral")
		end,
	},
	{
		name = "SpeedModifier: provider receives (player, humanoid, now); valid result passes, mult clamped to [0.1, 1]",
		run = function(s)
			local m = s.load()
			local seen: { any } = {}
			local p, h = {}, {}
			m.set(function(player: any, humanoid: any, now: any): (any, any)
				seen = { player, humanoid, now }
				return 0.5, false
			end)
			local mult, sprint = m.get(p, h, 12.5)
			expect(mult == 0.5 and sprint == false, "valid result kept")
			expect(seen[1] == p and seen[2] == h and seen[3] == 12.5, "arguments passed through")
			m.set(function(): (any, any)
				return 5, true
			end)
			expect((m.get(p, h, 0)) == 1, "speed-up clamped to 1")
			m.set(function(): (any, any)
				return 0, true
			end)
			expect((m.get(p, h, 0)) == 0.1, "zero clamped to 0.1 (never frozen)")
		end,
	},
	{
		name = "SpeedModifier: errors and bad returns fail open; set(nil) removes; set(non-function) raises",
		run = function(s)
			local m = s.load()
			local bads: { { any } } = {
				{ 0 / 0, true },
				{ math.huge, true },
				{ "0.5", true },
				{ nil, true },
				{ 0.5, nil },
				{ 0.5, "no" },
			}
			for i, bad in ipairs(bads) do
				m.set(function(): (any, any)
					return bad[1], bad[2]
				end)
				local mult, sprint = m.get({}, {}, 0)
				expect(mult == 1 and sprint == true, "bad return " .. i .. " must fail open")
			end
			m.set(function(): (any, any)
				error("boom")
			end)
			local mult, sprint = m.get({}, {}, 0)
			expect(mult == 1 and sprint == true, "error fails open")
			m.set(function(): (any, any)
				return 0.5, false
			end)
			m.set(nil)
			mult, sprint = m.get({}, {}, 0)
			expect(mult == 1 and sprint == true, "removed provider")
			expect(not pcall(m.set, 5), "non-function raises")
		end,
	},
}

return cases
