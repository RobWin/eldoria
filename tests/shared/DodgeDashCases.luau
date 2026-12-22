--!strict
-- Movement 2b client slice: pure dash maths (DodgeDash). Subject: { dash = DodgeDash }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

local cases: { Case } = {
	{
		name = "DodgeDash: DEFAULTS are speed 36, cap 0.5 s, stale window 0.5 s",
		run = function(s)
			local defaults = s.dash.DEFAULTS
			expect(
				defaults.speed == 36 and defaults.maxDuration == 0.5 and defaults.staleWindow == 0.5,
				"defaults"
			)
		end,
	},
	{
		name = "DodgeDash: move input wins, Y is ignored, diagonal is normalised",
		run = function(s)
			local d = s.dash.dashDirection({ x = 3, y = 9, z = 4 }, { x = 0, z = 1 })
			expect(near(d.x, 0.6) and near(d.z, 0.8), "3-4-5 normalised")
			local diag = s.dash.dashDirection({ x = 1, z = 1 }, { x = 1, z = 0 })
			expect(near(diag.x, math.sqrt(0.5)) and near(diag.z, math.sqrt(0.5)), "diagonal unit")
			expect(near(math.sqrt(d.x * d.x + d.z * d.z), 1), "unit length")
		end,
	},
	{
		name = "DodgeDash: no move input dashes backward from the look direction",
		run = function(s)
			local d = s.dash.dashDirection({ x = 0, z = 0 }, { x = 0, y = -0.7, z = -2 })
			expect(near(d.x, 0) and near(d.z, 1), "backward of look -Z is +Z")
			local e = s.dash.dashDirection({ x = 1e-9, z = 0 }, { x = 5, z = 0 })
			expect(near(e.x, -1) and near(e.z, 0), "tiny move counts as zero")
		end,
	},
	{
		name = "DodgeDash: both zero or non-finite fall back to {0,-1}",
		run = function(s)
			local function isFallback(d: any)
				return d.x == 0 and d.z == -1
			end
			expect(isFallback(s.dash.dashDirection({ x = 0, z = 0 }, { x = 0, z = 0 })), "both zero")
			expect(isFallback(s.dash.dashDirection(nil, nil)), "nil")
			expect(
				isFallback(s.dash.dashDirection({ x = 0 / 0, z = 1 }, { x = math.huge, z = 0 })),
				"nan inf"
			)
			expect(isFallback(s.dash.dashDirection("x", 5)), "wrong types")
			-- bad move but good look: backward of look
			local d = s.dash.dashDirection({ x = 0 / 0, z = 0 }, { x = 0, z = 1 })
			expect(near(d.x, 0) and near(d.z, -1), "bad move uses look")
		end,
	},
	{
		name = "DodgeDash: dashDuration is latency independent, stale-gated and capped",
		run = function(s)
			local d = s.dash.dashDuration
			expect(near(d(10.25, 10, 0.25, 0.5), 0.25), "fresh, no latency")
			expect(near(d(10.0, 10.3, 0.25, 0.5), 0.25), "fresh despite 0.3 s latency (until already past)")
			expect(near(d(9.6, 10, 0.25, 0.5), 0.25), "fresh 0.4 s old, inside the window")
			expect(d(9.5, 10, 0.25, 0.5) == 0, "exactly at the window is stale")
			expect(d(9, 10, 0.25, 0.5) == 0, "stale beyond the window")
			expect(d(9.8, 10, 0.25, 0.5, 0.1) == 0, "custom window respected")
			expect(d(10.25, 10, 0, 0.5) == 0, "published zero")
			expect(d(10.25, 10, -1, 0.5) == 0, "published negative")
			expect(near(d(10.25, 10, 100, 0.5), 0.5), "published above cap")
			expect(near(d(10.25, 10, 0.1, 0.5), 0.1), "published below cap")
			expect(d(nil, 10, 0.25, 0.5) == 0, "nil until")
			expect(d(10.25, nil, 0.25, 0.5) == 0, "nil now")
			expect(d(10.25, 10, nil, 0.5) == 0, "nil published")
			expect(d(10.25, 10, 0.25, nil) == 0, "nil max")
			expect(d(10.25, 0 / 0, 0.25, 0.5) == 0, "nan now")
			expect(d(10.25, 10, 0 / 0, 0.5) == 0, "nan published")
			expect(d(math.huge, 10, 0.25, 0.5) == 0, "inf until")
			expect(d(10.25, 10, math.huge, 0.5) == 0, "inf published")
			expect(d(10.25, 10, 0.25, 0) == 0, "zero max")
			expect(d(10.25, 10, 0.25, 0.5, 0 / 0) == 0, "nan window")
			expect(near(d(10.25, 10, 0.25, 0.5, nil), 0.25), "nil window uses default")
		end,
	},
	{
		name = "DodgeDash: source stays pure (no requires, services or Instances)",
		run = function(s)
			local src = s.read("src/shared/Eldoria/DodgeDash.luau")
			for _, needle in ipairs({ "require(", "game:", "Instance.new", "GetService", "Vector3" }) do
				expect(not string.find(src, needle, 1, true), "DodgeDash must not use " .. needle)
			end
		end,
	},
}

return cases
