--!strict
-- Hit reactions of the Studio-only directional melee prototype (docs/DIRECTIONAL-MELEE.md): the pure rules with a fake
-- clock. The wiring: PortMovementCases, MovementBehaviourCases, DirectionalSwingCases and KnockbackRulesCases.
-- Subject: { rules = HitReaction, knockback = KnockbackRules, moves = EnemyMoves, read }.
type Case = { name: string, run: (any) -> () }

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function row(...: any): any
	return { ... }
end

local cases: { Case } = {
	{
		name = "Hit reaction: pack and unpack keep every kind at epoch-sized times; anything malformed is nil",
		run = function(s)
			local R = s.rules
			for _, kind in ipairs({ "flinch", "heavy", "knockback", "guardbreak" }) do
				local text = R.pack(7, kind, -0.6, 0.8, 1798500000.125, 0.5)
				eq(text, "7|" .. kind .. "|-0.600|0.800|1798500000.125|0.500", "text")
				local got = R.unpack(text)
				eq(got.sequence, 7, "sequence")
				eq(got.kind, kind, "kind")
				eq(got.dirX, -0.6, "x")
				eq(got.dirZ, 0.8, "z")
				eq(got.stamp, 1798500000.125, "stamp")
				eq(got.seconds, 0.5, "seconds")
			end
			assert(
				R.pack(R.MAX_SEQUENCE, "guardbreak", -1, -1, 1798500000.125, R.MAX_SECONDS),
				"the longest fits"
			)
			local nan, inf = 0 / 0, math.huge
			for index, bad in
				ipairs({
					row(-1, "flinch", 0, 0, 1, 1),
					row(1.5, "flinch", 0, 0, 1, 1),
					row(R.MAX_SEQUENCE + 1, "flinch", 0, 0, 1, 1),
					row(1, "stun", 0, 0, 1, 1),
					row(1, "flinch", nan, 0, 1, 1),
					row(1, "flinch", 0, 1.1, 1, 1),
					row(1, "flinch", 0, 0, inf, 1),
					row(1, "flinch", 0, 0, 1, -1),
					row(1, "flinch", 0, 0, 1, R.MAX_SECONDS + 1),
					row("1", "flinch", 0, 0, 1, 1),
				} :: { any })
			do
				eq(R.pack(table.unpack(bad)), nil, "pack " .. index)
			end
			for _, bad in
				ipairs({
					"",
					"1|flinch|0|0|1",
					"1|stun|0|0|1|1",
					"1|flinch|2|0|1|1",
					"1|flinch|0|0|1|11",
					"1|flinch|0|0|1|1|1",
					"-1|flinch|0|0|1|1",
					string.rep("1", 200),
					5,
				} :: { any })
			do
				eq(R.unpack(bad), nil, "unpack " .. tostring(bad))
			end
			eq(R.unpack(nil), nil, "unpack nil")
		end,
	},
	{
		name = "Hit reaction: the direction is a unit vector from the attacker to the victim, 0 when unknown",
		run = function(s)
			local x, z = s.rules.direction(0, 0, 3, -4)
			assert(math.abs(x - 0.6) < 1e-9 and math.abs(z + 0.8) < 1e-9, "unit")
			for _, bad in ipairs({ { 1, 1, 1, 1 }, { 0 / 0, 0, 1, 1 }, { 0, 0, math.huge, 0 } }) do
				x, z = s.rules.direction(table.unpack(bad))
				assert(x == 0 and z == 0, "unknown")
			end
			x, z = s.rules.direction(nil, nil, 1, 1)
			assert(x == 0 and z == 0, "nil")
		end,
	},
	{
		name = "Hit reaction: the sequence rises and wraps; a flinch never replaces a stronger reaction that still runs",
		run = function(s)
			local R = s.rules
			local first = R.following(nil, "flinch", 0, 1, 100, 0.25)
			eq(R.unpack(first).sequence, 1, "first")
			local second = R.following(first, "flinch", 0, 1, 100.1, 0.25)
			eq(R.unpack(second).sequence, 2, "a flinch after a flinch")
			local heavy = R.following(second, "heavy", 0, 1, 100.2, 0.5)
			eq(R.unpack(heavy).sequence, 3, "heavy replaces")
			eq(R.following(heavy, "flinch", 0, 1, 100.6, 0.25), nil, "still staggered")
			eq(
				R.unpack(R.following(heavy, "guardbreak", 0, 1, 100.6, 1)).kind,
				"guardbreak",
				"a strong one does"
			)
			eq(R.unpack(R.following(heavy, "flinch", 0, 1, 100.71, 0.25)).sequence, 4, "over")
			eq(R.unpack(R.following("junk", "flinch", 0, 1, 100, 0.25)).sequence, 1, "junk")
			local last = R.pack(R.MAX_SEQUENCE, "flinch", 0, 1, 100, 0.25)
			eq(R.unpack(R.following(last, "flinch", 0, 1, 101, 0.25)).sequence, 1, "wraps")
		end,
	},
	{
		name = "Hit reaction: a strong hit staggers a player once per 2 s, a flinch in between; blocks and dodges nothing",
		run = function(s)
			local R = s.rules
			eq(R.IMMUNE_SECONDS, 2, "immunity")
			local state = R.newState()
			eq(R.decide(state, 0, "hit", 5, nil), "flinch", "ordinary")
			eq(R.decide(state, 0, "hit", 5, "heavy"), "heavy", "a flinch gives no immunity")
			eq(R.decide(state, 1.99, "hit", 5, "heavy"), "flinch", "immune")
			eq(R.decide(state, 1.99, "hit", 5, "knockback"), "flinch", "immune to both")
			eq(
				R.decide(state, 2, "hit", 5, "knockback"),
				"knockback",
				"2 s after the first, not the last hit"
			)
			eq(R.decide(state, 3, "guardBreak", 0, nil), "guardbreak", "also while immune")
			eq(R.decide(state, 4.9, "hit", 5, "heavy"), "flinch", "immune after a guard break")
			eq(R.decide(state, 5, "hit", 5, "heavy"), "heavy", "over")
			local fresh = R.newState()
			for _, outcome in ipairs({ "blocked", "dodged", "junk" }) do
				eq(R.decide(fresh, 0, outcome, 5, "heavy"), nil, outcome)
			end
			for _, dealt in ipairs({ 0, -1, 0 / 0 }) do
				eq(R.decide(fresh, 0, "hit", dealt, "heavy"), nil, "no damage")
			end
			eq(R.decide(fresh, 0, "hit", 5, "charged"), "flinch", "unknown tier")
			eq(R.decide(fresh, 0, "hit", 5, "heavy"), "heavy", "none of them used the immunity")
		end,
	},
	{
		name = "Hit reaction: an enemy shows a knockback only when pushed, as long as the brain holds it; heavy and charge are strong",
		run = function(s)
			local kind, seconds = s.rules.ofMob(true)
			assert(kind == "knockback" and seconds == s.knockback.SHOVE_SECONDS, "as long as the shove")
			for _, no in ipairs({ false, "true", 1 } :: { any }) do
				eq(s.rules.ofMob(no), "flinch", tostring(no))
			end
			eq(s.rules.ofMob(nil), "flinch", "nil")
			for id, move in pairs(s.moves.byId) do
				eq(move.tier, if id == "heavy" or id == "charge" then "heavy" else nil, id)
			end
			local source = s.read("src/shared/Eldoria/HitReaction.luau")
			for _, word in ipairs({ "GetService", "Instance.new", "os.clock(", "require(" }) do
				eq(string.find(source, word, 1, true), nil, word)
			end
		end,
	},
}

return cases
