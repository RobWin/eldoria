--!strict
-- Tests for the directional melee prototype slice 1 (pure): DirectionalMeleeConfig, DirectionalMeleeRules (with the real
-- BlockRules) and DirectionIntent, all on injected fake time.
-- subject = { config = DirectionalMeleeConfig, rules = DirectionalMeleeRules, intent = DirectionIntent, block = BlockRules,
-- read = readFile }
type Case = { name: string, run: (any) -> () }

local function eq(actual: any, expected: any, label: string)
	assert(
		actual == expected,
		string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
	)
end

local NAN = 0 / 0
local INF = math.huge

local cases: { Case } = {
	{
		name = "directionalmelee config: enabled only in Studio with override == true",
		run = function(s)
			local C = s.config
			eq(C.isEnabled(true, true), true, "studio + true")
			eq(C.isEnabled(true, nil), false, "no override")
			eq(C.isEnabled(true, false), false, "false")
			eq(C.isEnabled(false, true), false, "not studio")
			eq(C.isEnabled(nil, true), false, "nil studio")
			eq(C.isEnabled(true, 1), false, "truthy number")
			eq(C.isEnabled(true, "true"), false, "string")
			eq(C.isEnabled(1, true), false, "studio must be exactly true")
		end,
	},
	{
		name = "directionalmelee rules: directions validate, mirror swaps the sides only",
		run = function(s)
			local R = s.rules
			for _, d in ipairs({ "left", "right", "middle" }) do
				eq(R.isDirection(d) and R.isGuard(d), true, d)
			end
			eq(#R.DIRECTIONS, 3, "three")
			eq(R.isGuard("front"), true, "front is a guard")
			eq(R.pack(1, "front", 1, 1), nil, "front is never packed as an attack")
			eq(R.unpack("1|front|1.000|0.600"), nil, "nor read as one")
			local invalid: { any } = { "front", "overhead", "thrust", "up", "", "LEFT", 1, true }
			for _, bad in ipairs(invalid) do
				eq(R.isDirection(bad), false, tostring(bad))
				eq(R.mirror(bad), nil, "mirror " .. tostring(bad))
			end
			eq(R.isDirection(nil) or R.isGuard(nil) or R.isGuard("up") or R.isGuard({}), false, "no guard")
			eq(R.mirror("right"), "left", "right")
			eq(R.mirror("left"), "right", "left")
			eq(R.mirror("middle"), "middle", "middle")
		end,
	},
	{
		name = "directionalmelee rules: clipFor: middle is the thrust of a spear, else the overhead; front only as a guard",
		run = function(s)
			local R = s.rules
			for _, kind in ipairs({ "sword", "axe", "hammer" }) do
				eq(R.clipFor("middle", kind), "overhead", kind)
				eq(R.guardClipFor("front", kind), "overhead", kind .. " front")
			end
			eq(R.clipFor("middle", "spear"), "thrust", "spear")
			for _, key in ipairs(R.POSES) do
				eq(R.clipFor(key, "sword"), key, "own clip " .. key)
				eq(R.guardClipFor(key, "sword"), key, "own guard " .. key)
			end
			eq(R.clipFor("front", "sword"), nil, "front is no attack")
			for _, bad in ipairs({ "up", 1, {}, true } :: { any }) do
				eq(R.clipFor(bad, "sword") or R.guardClipFor(bad, "sword"), nil, tostring(bad))
			end
			eq(R.guardClipFor(nil, "sword"), nil, "nil")
		end,
	},
	{
		name = "directionalmelee rules: guard front lets half of every melee hit through, never stops a shot",
		run = function(s)
			local R = s.rules
			eq(R.FRONT_THROUGH, 0.5, "share")
			for _, source in ipairs({ "melee", "mob" }) do
				eq(R.guardThrough(nil, "front", source), 0.5, source .. " without a direction")
				for _, attack in ipairs(R.DIRECTIONS) do
					eq(R.guardThrough(attack, "front", source), 0.5, source .. " " .. attack)
				end
				eq(R.guardThrough(nil, "middle", source), 1, source .. ": a side stops only its direction")
			end
			for _, source in ipairs({ "bow", "throw", "spell", 1, {} } :: { any }) do
				eq(R.guardThrough(nil, "front", source), 1, "passes: " .. tostring(source))
			end
			eq(R.guardThrough(nil, "front", nil), 1, "no source")
			eq(R.guardThrough("right", "left", "melee"), 0, "match")
			eq(R.guardThrough("right", "right", "melee"), 1, "mismatch")
			eq(R.newState().direction, "front", "a new guard is front")
		end,
	},
	{
		name = "directionalmelee rules: sword blocks only with the mirrored guard",
		run = function(s)
			local R = s.rules
			for _, attack in ipairs(R.DIRECTIONS) do
				for _, guard in ipairs(R.DIRECTIONS) do
					eq(
						R.blocks(attack, guard, false, true),
						guard == R.mirror(attack),
						attack .. " vs " .. guard
					)
				end
			end
			eq(R.blocks("right", "left", false, true), true, "right stopped by left")
			eq(R.blocks("right", "right", false, true), false, "right not stopped by right")
			eq(R.blocks("bogus", "left", false, true), false, "bad attack")
			eq(R.blocks("left", nil, false, true), false, "no guard direction")
		end,
	},
	{
		name = "directionalmelee rules: shield rule parameterised by SHIELD_COVERS_ALL_DIRECTIONS",
		run = function(s)
			local R = s.rules
			eq(R.SHIELD_COVERS_ALL_DIRECTIONS, true, "default")
			for _, attack in ipairs(R.DIRECTIONS) do
				for _, guard in ipairs(R.DIRECTIONS) do
					eq(R.blocks(attack, guard, true, true), true, "covers all " .. attack .. guard)
					eq(
						R.blocks(attack, guard, true, false),
						guard == R.mirror(attack),
						"needs match " .. attack .. guard
					)
				end
			end
			eq(R.blocks("bogus", "left", true, true), false, "invalid attack never blocked")
		end,
	},
	{
		name = "directionalmelee rules: constants and BlockRules defaults untouched",
		run = function(s)
			local R = s.rules
			eq(R.WINDUP, 0.6, "windup")
			eq(R.GUARD_RAISE, 0.05, "raise")
			eq(R.MIN_GUARD_CHANGE_INTERVAL, 0.1, "interval")
			eq(s.block.DEFAULTS.raiseSeconds, 0.15, "BlockRules raise")
			eq(s.block.DEFAULTS.arcDegrees, 120, "BlockRules arc")
			eq(#s.block.validate(s.block.DEFAULTS), 0, "BlockRules still valid")
		end,
	},
	{
		name = "directionalmelee rules: guard raise delay, no restart on repeat, change restarts",
		run = function(s)
			local R = s.rules
			local g = R.newState("left")
			eq(R.protectingDirection(g, 0), nil, "lowered")
			R.raise(g, 10, "left")
			eq(R.protectingDirection(g, 10.04), nil, "still raising")
			eq(R.protectingDirection(g, 10.05), "left", "protects")
			R.wish(g, 10.2, "left") -- repeat: no restart
			eq(R.protectingDirection(g, 10.2), "left", "still protecting")
			R.raise(g, 10.3, "left") -- raise while raised: no restart
			eq(R.protectingDirection(g, 10.3), "left", "no restart by raise")
			R.wish(g, 10.4, "right") -- unthrottled change: applied, raise restarts
			eq(R.protectingDirection(g, 10.44), nil, "restarted")
			eq(R.protectingDirection(g, 10.46), "right", "new direction")
			R.lower(g)
			eq(R.protectingDirection(g, 11), nil, "lowered again")
			R.wish(g, NAN, "left")
			R.wish(g, 11, "bogus")
			eq(g.direction, "right", "bad input ignored")
		end,
	},
	{
		name = "directionalmelee rules: throttled change is latched, latest wins, due time applies late queries",
		run = function(s)
			local R = s.rules
			local g = R.newState("left")
			R.raise(g, 0, "left")
			R.wish(g, 1, "right") -- applied at 1 (last change was -inf)
			eq(g.direction, "right", "applied")
			R.wish(g, 1.03, "middle") -- throttled until 1.1
			R.wish(g, 1.06, "front") -- latest wins
			eq(R.protectingDirection(g, 1.08), "right", "old direction protects until due")
			-- queried late: the change took effect AT 1.1, so its raise ended at 1.15
			eq(R.protectingDirection(g, 1.12), nil, "raising after the due time")
			eq(R.protectingDirection(g, 5), "front", "latest wish")
			eq(g.lastChangeAt, 1.1, "applied at the due time, not the query time")
			eq(g.pending, nil, "latch cleared")
		end,
	},
	{
		name = "directionalmelee rules: A -> B -> A clears the latch",
		run = function(s)
			local R = s.rules
			local g = R.newState("left")
			R.raise(g, 0, "left")
			R.wish(g, 1, "right")
			R.wish(g, 1.02, "left") -- throttled
			eq(g.pending, "left", "latched")
			R.wish(g, 1.04, "right") -- back to current
			eq(g.pending, nil, "cleared")
			eq(R.protectingDirection(g, 3), "right", "stays")
			eq(g.lastChangeAt, 1, "no extra change")
		end,
	},
	{
		name = "directionalmelee rules: throttle survives lowering; raising with a new direction while throttled",
		run = function(s)
			local R = s.rules
			local g = R.newState("left")
			R.raise(g, 0, "left")
			R.wish(g, 1, "right") -- change at 1, throttled until 1.1
			R.lower(g)
			R.raise(g, 1.04, "middle") -- raise again while throttled: latched
			eq(g.pending, "middle", "latched across lower/raise")
			eq(R.protectingDirection(g, 1.09), "right", "old direction shown until due")
			eq(R.protectingDirection(g, 1.12), nil, "change applied at 1.1, raising until 1.15")
			eq(R.protectingDirection(g, 1.16), "middle", "new direction")
			-- a latched change survives lowering too
			local h = R.newState("left")
			R.raise(h, 0, "left")
			R.wish(h, 1, "right")
			R.wish(h, 1.05, "middle")
			R.lower(h)
			R.raise(h, 2, "middle")
			eq(R.protectingDirection(h, 2.05), "middle", "applied during the lowered time")
		end,
	},
	{
		name = "directionalmelee rules: overdue latch settles before raise, raise delay is not bypassed",
		run = function(s)
			local R = s.rules
			for _, raiseDir in ipairs({ "middle", "front" }) do -- same as the latched, and a different one
				local g = R.newState("left")
				R.raise(g, 0, "left")
				R.wish(g, 1, "right")
				R.wish(g, 1.05, "middle") -- latched, due 1.1
				R.lower(g)
				R.raise(g, 2, raiseDir)
				eq(R.protectingDirection(g, 2), nil, "no protection at 2 " .. raiseDir)
				eq(R.protectingDirection(g, 2.04), nil, "no protection at 2.04 " .. raiseDir)
				eq(R.protectingDirection(g, 2.05), raiseDir, "protects at 2.05 " .. raiseDir)
			end
		end,
	},
	{
		name = "directionalmelee rules: raise with invalid direction or time changes nothing",
		run = function(s)
			local R = s.rules
			local g = R.newState("left")
			R.wish(g, 1, "right")
			R.wish(g, 1.05, "middle") -- latched
			local invalid: { any } = { "up", "", 1, true }
			for _, bad in ipairs(invalid) do
				R.raise(g, 2, bad)
			end
			R.raise(g, 2, nil)
			R.raise(g, NAN, "left")
			eq(g.raised, false, "raised")
			eq(g.protectsAt, math.huge, "protectsAt")
			eq(g.pending, "middle", "pending")
			eq(g.direction, "right", "direction")
		end,
	},
	{
		name = "directionalmelee rules: next swing time, front cone",
		run = function(s)
			local R = s.rules
			eq(R.nextSwingTime(10, 0.5), 10.95, "windup floor")
			eq(R.nextSwingTime(10, 2), 12, "weapon cooldown")
			eq(R.nextSwingTime(NAN, 1), nil, "NaN now")
			eq(R.nextSwingTime(1, INF), nil, "inf cooldown")
			eq(R.inFrontCone(0, -1, 0, -1), true, "straight ahead")
			eq(R.inFrontCone(0, -1, math.sin(math.rad(60)), -math.cos(math.rad(60))), true, "edge inclusive")
			eq(R.inFrontCone(0, -1, math.sin(math.rad(61)), -math.cos(math.rad(61))), false, "just outside")
			eq(R.inFrontCone(0, -1, 0, 1), false, "behind")
			eq(R.inFrontCone(0, 0, 0, -1), false, "zero look")
			eq(R.inFrontCone(NAN, -1, 0, -1), false, "NaN")
			eq(R.inFrontCone(0, -1, INF, 0), false, "inf")
		end,
	},
	{
		name = "directionalmelee rules: pack/unpack keeps precision at epoch times and rejects bad strings",
		run = function(s)
			local R = s.rules
			local text = R.pack(7, "middle", 1767225600.123, 0.6)
			eq(text, "7|middle|1767225600.123|0.600", "text")
			local u = R.unpack(text)
			assert(u ~= nil, "unpack")
			eq(u.sequence, 7, "sequence")
			eq(u.direction, "middle", "direction")
			assert(math.abs(u.startTime - 1767225600.123) < 0.0005, "start precision")
			eq(u.windup, 0.6, "windup")
			eq(R.pack(-1, "left", 1, 0.6), nil, "negative sequence")
			eq(R.pack(1.5, "left", 1, 0.6), nil, "fractional sequence")
			eq(R.pack(1, "up", 1, 0.6), nil, "bad direction")
			eq(R.pack(1, "left", NAN, 0.6), nil, "NaN start")
			eq(R.pack(1, "left", 1, INF), nil, "inf windup")
			eq(R.pack(1, "left", 1, -0.1), nil, "negative windup")
			eq(R.pack(R.MAX_SEQUENCE, "left", 1, 0.6), "9007199254740992|left|1.000|0.600", "max sequence")
			eq(R.pack(R.MAX_SEQUENCE * 2, "left", 1, 0.6), nil, "sequence over bound")
			eq(R.pack(1, "left", 1, R.MAX_WINDUP), "1|left|1.000|60.000", "max windup")
			eq(R.pack(1, "left", 1, R.MAX_WINDUP + 1), nil, "windup over bound")
			local maxSeq = R.unpack("9007199254740992|left|1.0|0.6")
			assert(maxSeq ~= nil and maxSeq.sequence == R.MAX_SEQUENCE, "unpack max sequence")
			eq(R.unpack("18014398509481984|left|1.0|0.6"), nil, "unpack sequence over bound")
			assert(R.unpack("1|left|1.0|60") ~= nil, "unpack max windup")
			eq(R.unpack("1|left|1.0|61"), nil, "unpack windup over bound")
			for _, bad in ipairs({
				"1|left|nan|0.6",
				"1|left|inf|0.6",
				"1|left|1.0|inf",
				"1|up|1.0|0.6",
				"1|left|1.0|0.6|9",
				"1|left|1.0",
				"x|left|1.0|0.6",
				"",
				"1|left|1.0|0.6 ",
				"1|left|" .. string.rep("9", 70) .. "|0.6",
			}) do
				eq(R.unpack(bad), nil, "reject " .. bad)
			end
			eq(R.unpack(nil), nil, "nil")
			eq(R.unpack(5), nil, "number")
			eq(R.unpack("1|left|" .. string.rep("9", 400) .. "|0.6"), nil, "overlong")
		end,
	},
	{
		name = "directionintent: dominant axis, Roblox convention (positive Y is down)",
		run = function(s)
			local D = s.intent
			local i = D.new()
			eq(D.current(i, 0), "right", "initial")
			eq(D.add(i, -20, 3, 1), "left", "left")
			D.reset(i)
			eq(D.add(i, 2, -30, 1), "middle", "up")
			D.reset(i)
			eq(D.add(i, 2, 30, 1), "middle", "down")
			eq(D.add(i, 40, 0, 5), "right", "right")
		end,
	},
	{
		name = "directionintent: window sums deltas, old samples drop, last direction is kept",
		run = function(s)
			local D = s.intent
			local i = D.new()
			eq(D.add(i, -4, 0, 1), "right", "below dead zone")
			eq(D.add(i, -4, 0, 1.1), "left", "summed inside the window")
			eq(D.current(i, 1.2), "left", "window not over")
			eq(D.current(i, 2), "left", "nothing recent keeps the last")
			eq(#i.samples, 0, "samples dropped")
			eq(D.add(i, 4, 0, 3), "left", "old part dropped, new below dead zone")
			D.reset(i)
			eq(D.current(i, 3), "right", "reset")
		end,
	},
	{
		name = "directionintent: recent is nil without fresh movement beyond the dead zone",
		run = function(s)
			local D = s.intent
			local i = D.new()
			eq(D.recent(i, 0), nil, "no movement")
			D.add(i, 3, 0, 1)
			eq(D.recent(i, 1), nil, "below the dead zone")
			D.add(i, -30, 0, 1.05)
			eq(D.recent(i, 1.1), "left", "moved")
			eq(D.recent(i, 1.3), nil, "over")
			eq(D.current(i, 1.3), "left", "the attack direction stays")
			eq(D.recent(i, NAN), nil, "NaN")
		end,
	},
	{
		name = "directionintent: dead zone and hysteresis, bad input ignored",
		run = function(s)
			local D = s.intent
			local i = D.new()
			eq(D.add(i, 5, 0, 1), "right", "dead zone")
			eq(D.add(i, -30, 0, 2), "left", "left")
			-- vertical must beat horizontal by the hysteresis factor to leave the axis
			eq(D.add(i, -20, 22, 3), "left", "22 vs 20 not enough")
			eq(D.add(i, 0, 40, 4), "middle", "clearly vertical")
			eq(D.add(i, 22, 20, 5), "middle", "slightly horizontal stays vertical")
			eq(D.add(i, 40, 0, 6), "right", "clearly horizontal")
			eq(D.add(i, NAN, 10, 7), "right", "NaN dx")
			eq(D.add(i, 10, INF, 7), "right", "inf dy")
			eq(D.add(i, 10, 10, NAN), "right", "NaN time")
			eq(D.add(i, -50, 0, 5.5), "right", "time backwards ignored")
			eq(D.current(i, NAN), "right", "NaN query")
		end,
	},
	{
		name = "directionalmelee sources: no Instances or services in the pure modules",
		run = function(s)
			for _, path in ipairs({
				"src/shared/Eldoria/DirectionalMeleeConfig.luau",
				"src/shared/Eldoria/DirectionalMeleeRules.luau",
				"src/shared/Eldoria/DirectionIntent.luau",
			}) do
				local source = s.read(path)
				eq(string.find(source, "GetService", 1, true), nil, path .. " GetService")
				eq(string.find(source, "Instance.new", 1, true), nil, path .. " Instance.new")
				eq(string.find(source, "os.clock", 1, true), nil, path .. " clock")
				eq(string.find(source, "tick()", 1, true), nil, path .. " tick")
			end
		end,
	},
}

return cases
