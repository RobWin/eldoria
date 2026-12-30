--!strict
-- Tests for the directional melee prototype slice 1 (pure): DirectionalMeleeConfig, DirectionalMeleeRules (with the real
-- BlockRules), all on injected fake time.
-- subject = { config = DirectionalMeleeConfig, rules = DirectionalMeleeRules, block = BlockRules,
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
				eq(R.isDirection(d), true, d)
			end
			eq(#R.DIRECTIONS, 3, "three")
			eq(R.pack(1, "front", 1, 1), nil, "front is never packed as an attack")
			eq(R.unpack("1|front|1.000|0.600"), nil, "nor read as one")
			local invalid: { any } = { "front", "overhead", "thrust", "up", "", "LEFT", 1, true }
			for _, bad in ipairs(invalid) do
				eq(R.isDirection(bad), false, tostring(bad))
				eq(R.mirror(bad), nil, "mirror " .. tostring(bad))
			end
			eq(R.isDirection(nil) or R.isDirection({}), false, "no direction")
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
		name = "directionalmelee rules: the guard stops every melee hit completely, never stops a shot",
		run = function(s)
			local R = s.rules
			eq(R.FRONT_THROUGH, nil, "no share any more")
			for _, source in ipairs({ "melee", "mob" }) do
				eq(R.guardStops(source), true, source)
			end
			for _, source in ipairs({ "bow", "throw", "other", "", 1, {}, false } :: { any }) do
				eq(R.guardStops(source), false, "passes: " .. tostring(source))
			end
			eq(R.guardStops(nil), false, "no source")
			eq(R.mirror("left"), "right", "left")
			eq(R.mirror("right"), "left", "right")
			eq(R.mirror("middle"), "middle", "middle")
			for _, bad in ipairs({ "front", "up", 1, {}, false } :: { any }) do
				eq(R.mirror(bad), nil, "no side: " .. tostring(bad))
			end
			eq(R.mirror(nil), nil, "nil")
		end,
	},
	{
		name = "directionalmelee rules: constants and BlockRules defaults untouched",
		run = function(s)
			local R = s.rules
			eq(R.WINDUP, 0.6, "windup")
			eq(R.GUARD_RAISE, 0.05, "raise")
			eq(s.block.DEFAULTS.raiseSeconds, 0.15, "BlockRules raise")
			eq(s.block.DEFAULTS.arcDegrees, 120, "BlockRules arc")
			eq(#s.block.validate(s.block.DEFAULTS), 0, "BlockRules still valid")
		end,
	},
	{
		name = "directionalmelee rules: guard raise delay, no restart on repeat, bad time ignored",
		run = function(s)
			local R = s.rules
			local g = R.newState()
			eq(R.protects(g, 0) or R.protects(nil, 0), false, "lowered")
			R.raise(g, NAN)
			eq(g.raised, false, "no time, no raise")
			R.raise(g, 10)
			eq(R.protects(g, 10.04), false, "still raising")
			eq(R.protects(g, 10.05), true, "protects")
			eq(R.protects(g, NAN), false, "bad time")
			R.raise(g, 10.06)
			eq(R.protects(g, 10.06), true, "no restart")
			R.lower(g)
			eq(R.protects(g, 11), false, "lowered again")
			R.raise(g, 12)
			eq(R.protects(g, 12.04), false, "a new raise has its own delay")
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
		name = "directionalmelee: right, left, middle and again; right after the pause, without a last swing and for junk",
		run = function(s)
			local R = s.rules
			eq(R.CYCLE_PAUSE, 1.2, "pause")
			eq(R.nextAttack(nil, nil, 5), "right", "first")
			eq(R.nextAttack("right", 10, 10), "left", "after right")
			eq(R.nextAttack("left", 10, 10), "middle", "after left")
			eq(R.nextAttack("middle", 10, 10), "right", "after middle")
			eq(R.nextAttack("right", 10, 9), "left", "a clock that is behind")
			eq(R.nextAttack("right", 0, R.CYCLE_PAUSE), "left", "exactly the pause")
			eq(R.nextAttack("right", 0, R.CYCLE_PAUSE + 0.001), "right", "just over it")
			eq(R.nextAttack("left", 0, R.CYCLE_PAUSE + 0.001), "right", "from left too")
			for _, junk in ipairs({ "up", "front", 1, true, {} } :: { any }) do
				eq(R.nextAttack(junk, 10, 10), "right", "no direction: " .. tostring(junk))
			end
			for _, junk in ipairs({ 0 / 0, math.huge, -math.huge, "10", {} } :: { any }) do
				eq(R.nextAttack("right", junk, 10), "right", "bad ready time")
				eq(R.nextAttack("right", 10, junk), "right", "bad time")
			end
			eq(R.nextAttack("right", nil, 10), "right", "no ready time")
		end,
	},
	{
		name = "directionalmelee sources: no Instances or services in the pure modules",
		run = function(s)
			for _, path in ipairs({
				"src/shared/Eldoria/DirectionalMeleeConfig.luau",
				"src/shared/Eldoria/DirectionalMeleeRules.luau",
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
