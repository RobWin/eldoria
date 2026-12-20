--!strict
-- Layer 6 movement (pure): Energy stat validation, the Eldoria Movement config validation and
-- the race speed-factor clamp. Subject: { adapter = SurvivorCoreAdapter, races = RaceData }.
type Case = { name: string, run: (any) -> () }

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = deepCopy(v)
	end
	return out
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
		name = "Layer 6 speedFactor clamps to 0.5..1.5 and defaults to 1 for invalid input",
		run = function(s)
			local A = s.adapter
			assert(A.speedFactor(1.25) == 1.25, "in range kept")
			assert(A.speedFactor(0.9) == 0.9, "in range kept")
			assert(A.speedFactor(10) == A.SPEED_FACTOR_MAX, "upper clamp")
			assert(A.speedFactor(-3) == A.SPEED_FACTOR_MIN, "lower clamp")
			assert(A.speedFactor(0) == A.SPEED_FACTOR_MIN, "zero clamps up (never frozen)")
			local bads: { any } = { 0 / 0, math.huge, -math.huge, "1.25", true, {} }
			for _, bad in ipairs(bads) do
				assert(A.speedFactor(bad) == 1, "invalid -> 1: " .. tostring(bad))
			end
			assert(A.speedFactor(nil) == 1, "nil -> 1")
		end,
	},
	{
		name = "Layer 6 desiredWalkSpeed scales the base by the clamped factor (boundaries)",
		run = function(s)
			local A = s.adapter
			assert(A.desiredWalkSpeed(16, 1.25) == 20, "Elf walk")
			assert(A.desiredWalkSpeed(24, 1.25) == 30, "Elf sprint")
			assert(A.desiredWalkSpeed(16, 0.5) == 8, "lower bound")
			assert(A.desiredWalkSpeed(16, 1.5) == 24, "upper bound")
			assert(A.desiredWalkSpeed(16, 0.49) == 8, "below range clamps up")
			assert(A.desiredWalkSpeed(16, 1.51) == 24, "above range clamps down")
			assert(A.desiredWalkSpeed(16, nil) == 16, "missing -> 1")
			assert(A.desiredWalkSpeed(16, 0 / 0) == 16, "NaN -> 1")
			assert(A.desiredWalkSpeed(16, "x") == 16, "non-number -> 1")
		end,
	},
	{
		name = "Layer 6 raceSpeedFactor reproduces every RaceData WalkSpeedMult unclamped",
		run = function(s)
			local A = s.adapter
			local n = 0
			for raceId, race in pairs(s.races.Races) do
				n += 1
				assert(
					A.raceSpeedFactor(race) == race.WalkSpeedMult,
					raceId .. " WalkSpeedMult outside the speed-factor range"
				)
			end
			assert(n >= 4, "expected the four races")
			assert(A.raceSpeedFactor(s.races.Get("Elf")) == 1.25, "Elf +25%")
			assert(A.raceSpeedFactor(nil) == 1, "no race -> 1")
			assert(A.raceSpeedFactor({}) == 1, "race without mult -> 1")
			assert(A.raceSpeedFactor({ WalkSpeedMult = 0 / 0 }) == 1, "NaN mult -> 1")
			-- The race system base speed and the Movement WalkSpeed agree, so the patched vendor line
			-- yields exactly the race system's 16 * WalkSpeedMult.
			assert(A.MOVEMENT_CONFIG.Movement.WalkSpeed == A.BASE_WALK_SPEED, "base walk speed")
			assert(A.BASE_WALK_SPEED == 16, "race system base is 16")
		end,
	},
	{
		name = "Layer 6 toMovementStatDefs accepts exactly Energy (max 100, start 100, rate 0)",
		run = function(s)
			local A = s.adapter
			local defs, rejected = A.toMovementStatDefs(A.MOVEMENT_STATS)
			assert(#rejected == 0, "shipped Energy def must be valid")
			assert(#defs == 1, "exactly one movement stat")
			local e = defs[1]
			assert(e.name == "Energy" and e.attribute == "Energy", "Energy")
			assert(e.max == 100 and e.start == 100 and e.ratePerSecond == 0, "full, no passive drift")
			assert(e.dangerHigh == false and e.display == false, "not a danger stat, no vendor HUD")
			assert(A.MOVEMENT_STAT_NAMES.Energy == true, "allowlist")
			for name in pairs(A.MOVEMENT_STAT_NAMES) do
				assert(not A.SURVIVAL_STAT_NAMES[name], "allowlists must be disjoint: " .. name)
			end
			assert(not A.SURVIVAL_STAT_NAMES.Energy, "Energy is not a survival (food) stat")
		end,
	},
	{
		name = "Layer 6 toMovementStatDefs rejects bad Energy defs",
		run = function(s)
			local A = s.adapter
			local function reason(defs: any): string?
				local _, rejected = A.toMovementStatDefs(defs)
				return rejected[1] and rejected[1].reason
			end
			local function energy(patch: { [string]: any }): any
				local def: { [string]: any } = { name = "Energy", max = 100, start = 100, ratePerSecond = 0 }
				for k, v in pairs(patch) do
					def[k] = v
				end
				return { def }
			end
			assert(reason("x") == "defs-not-a-list", "non-list")
			assert(reason({ x = 1 }) == "defs-not-a-list", "map")
			assert(reason({}) == "missing-stat", "empty set")
			assert(
				reason({ { name = "Hunger", max = 100, start = 100, ratePerSecond = 0 } }) == "unknown-stat",
				"Hunger"
			)
			assert(reason(energy({ extra = 1 })) == "unknown-field:extra", "unknown field")
			assert(reason(energy({ max = 50 })) == "invalid-max", "max")
			assert(reason(energy({ start = 0 })) == "invalid-start", "start 0")
			assert(reason(energy({ start = 101 })) == "invalid-start", "start > max")
			assert(reason(energy({ ratePerSecond = -1 })) == "invalid-rate", "passive drain")
			assert(reason(energy({ ratePerSecond = 0 / 0 })) == "invalid-rate", "NaN rate")
			local two = energy({})
			table.insert(two, two[1])
			assert(reason(two) == "duplicate-stat", "duplicate")
			assert(reason({ 5 }) == "not-a-table", "non-table def")
		end,
	},
	{
		name = "Layer 6 MOVEMENT_CONFIG is valid and conservative",
		run = function(s)
			local A = s.adapter
			local problems = A.validateMovementConfig(A.MOVEMENT_CONFIG)
			assert(#problems == 0, "shipped config invalid: " .. table.concat(problems, ", "))
			local c = A.MOVEMENT_CONFIG
			assert(c.Movement.JumpPower == 50, "Roblox default JumpPower")
			assert(c.Energy.JumpCost == 0 and c.Energy.MinToJump == 0, "jumping stays free and ungated")
			assert(c.Movement.SprintSpeed == 1.5 * c.Movement.WalkSpeed, "1.5x sprint")
			assert(c.Movement.ExhaustedSpeed == c.Movement.WalkSpeed, "exhaustion never slows walking")
			assert(c.Energy.RegenPerSecond > 0, "Energy regenerates")
			assert(c.Energy.Max == A.ENERGY_MAX and A.MOVEMENT_STATS[1].max == A.ENERGY_MAX, "max agrees")
			assert(#A.MOVEMENT_REMOTES == 1 and A.MOVEMENT_REMOTES[1] == "SprintIntent", "remote allowlist")
			assert(A.SPEED_FACTOR_ATTRIBUTE == "EldoriaSpeedMult", "attribute name used by the vendor patch")
		end,
	},
	{
		name = "Layer 6 validateMovementConfig rejects unknown, missing, non-finite and out-of-range values",
		run = function(s)
			local A = s.adapter
			local function problemsWith(mutate: (any) -> ()): { string }
				local c = deepCopy(A.MOVEMENT_CONFIG)
				mutate(c)
				return A.validateMovementConfig(c)
			end
			assert(has(A.validateMovementConfig(nil), "not-a-table"), "nil")
			assert(
				has(
					problemsWith(function(c)
						c.Audio = {}
					end),
					"unknown-section:Audio"
				),
				"unknown section"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement = nil
					end),
					"missing-section:Movement"
				),
				"missing section"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement.HipHeight = 2
					end),
					"unknown-field:Movement.HipHeight"
				),
				"unknown field"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Energy.JumpCost = nil
					end),
					"invalid:Energy.JumpCost"
				),
				"missing field"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement.SprintSpeed = 0 / 0
					end),
					"invalid:Movement.SprintSpeed"
				),
				"NaN"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement.WalkSpeed = 20
					end),
					"out-of-range:Movement.WalkSpeed"
				),
				"walk speed must equal the race base"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement.SprintSpeed = 40
					end),
					"out-of-range:Movement.SprintSpeed"
				),
				"sprint too fast"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement.JumpPower = 80
					end),
					"out-of-range:Movement.JumpPower"
				),
				"vendor JumpPower 80 rejected"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Movement.ExhaustedSpeed = 6
					end),
					"out-of-range:Movement.ExhaustedSpeed"
				),
				"vendor crawl speed rejected"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Energy.RegenPerSecond = 0
					end),
					"out-of-range:Energy.RegenPerSecond"
				),
				"Energy must regenerate"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Energy.Max = 50
					end),
					"out-of-range:Energy.Max"
				),
				"max must match the registered stat"
			)
			assert(
				has(
					problemsWith(function(c)
						c.Energy.JumpCost = 5
						c.Energy.MinToJump = 2
					end),
					"jump-gate-below-cost"
				),
				"jump gate below cost"
			)
			assert(#problemsWith(function(c)
				c.Energy.JumpCost = 5
				c.Energy.MinToJump = 5
			end) == 0, "small jump cost with matching gate is allowed")
			-- Pure: validating does not mutate the shipped table.
			A.validateMovementConfig(A.MOVEMENT_CONFIG)
			assert(A.MOVEMENT_CONFIG.Movement.JumpPower == 50, "input not mutated")
		end,
	},
}

return cases
