--!strict
-- Movement 2b (pure): dodge cost, cooldown and i-frames with a fake clock (plain numbers), the vendor
-- DodgeProvider slot, and source guards that both stay pure.
-- Subject: { rules = DodgeRules, loadProvider = () -> DodgeProvider (fresh), read = readFile }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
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
		name = "DodgeRules: DEFAULTS are the planned values and validate clean",
		run = function(s)
			local d = s.rules.DEFAULTS
			expect(d.energyCost == 25 and d.cooldown == 1.6, "cost 25, cooldown 1.6")
			expect(d.iframeSeconds == 0.35 and d.dashDuration == 0.25, "iframes 0.35, dash 0.25")
			expect(d.rollSeconds == 0.45 and d.recoverySeconds == 0.4, "roll 0.45, recovery 0.4")
			expect(d.busySpeedMult == 0.5 and d.regenDelay == 1, "half speed, 1 s without regeneration")
			expect(#s.rules.validate(d) == 0, "defaults valid")
		end,
	},
	{
		name = "DodgeRules: validate rejects bad, unknown, out-of-range and inconsistent fields",
		run = function(s)
			local R = s.rules
			expect(R.validate(nil)[1] == "not-a-table", "not a table")
			local c = table.clone(R.DEFAULTS)
			c.energyCost = 0 / 0
			expect(has(R.validate(c), "invalid:energyCost"), "NaN cost")
			c = table.clone(R.DEFAULTS)
			c.cooldown = math.huge
			expect(has(R.validate(c), "invalid:cooldown"), "inf cooldown")
			c = table.clone(R.DEFAULTS)
			c.energyCost = -1
			expect(has(R.validate(c), "out-of-range:energyCost"), "negative cost")
			c = table.clone(R.DEFAULTS)
			c.speed = 3
			expect(has(R.validate(c), "unknown-field:speed"), "unknown field")
			c = table.clone(R.DEFAULTS)
			c.iframeSeconds = 1.7
			expect(has(R.validate(c), "iframes-exceed-cooldown"), "i-frames longer than cooldown")
			c = table.clone(R.DEFAULTS)
			c.dashDuration = 1.7
			expect(has(R.validate(c), "dash-exceeds-cooldown"), "dash longer than cooldown")
			c = table.clone(R.DEFAULTS)
			c.iframeSeconds = 0.5
			expect(has(R.validate(c), "iframes-exceed-roll"), "getting up must stay vulnerable")
			c = table.clone(R.DEFAULTS)
			c.recoverySeconds = 1.2
			expect(has(R.validate(c), "recovery-exceeds-cooldown"), "recovery longer than cooldown")
			local missing: { [string]: any } = table.clone(R.DEFAULTS)
			missing.dashDuration = nil
			c = missing
			expect(has(R.validate(c), "invalid:dashDuration"), "missing field")
		end,
	},
	{
		name = "DodgeRules: accept starts cooldown and i-frames; i-frames end before the cooldown",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local st = R.newState()
			expect(not R.isInvulnerable(st, 0), "fresh state not invulnerable")
			local ok, reason = R.canDodge(st, 10, 100, d)
			expect(ok == true and reason == nil, "fresh state may dodge")
			R.start(st, 10, d)
			expect(R.isInvulnerable(st, 10), "invulnerable at start")
			expect(R.isInvulnerable(st, 10.34), "invulnerable inside the window")
			expect(not R.isInvulnerable(st, 10.35), "window end is exclusive")
			ok, reason = R.canDodge(st, 11.59, 100, d)
			expect(ok == false and reason == "cooldown", "cooldown refuses")
			ok = R.canDodge(st, 11.6, 100, d)
			expect(ok == true, "cooldown over")
			expect(not R.isInvulnerable(nil, 10), "nil state not invulnerable")
			expect(not R.isInvulnerable(st, 0 / 0), "NaN clock not invulnerable")
		end,
	},
	{
		name = "DodgeRules: busy through roll and recovery with a vulnerable part, regeneration pause after the roll",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local st = R.newState()
			expect(not R.isBusy(st, 0) and R.mayRegen(st, 0), "fresh state is free")
			expect(not R.isBusy(nil, 0) and R.mayRegen(nil, 0), "nil state is free")
			R.start(st, 10, d)
			expect(math.abs(R.busySeconds(d) - 0.85) < 1e-9, "0.45 + 0.4")
			expect(R.isBusy(st, 10) and R.isBusy(st, 10.84), "busy until 0.85 s")
			expect(not R.isBusy(st, 10.86), "free afterwards")
			expect(R.isBusy(st, 10.4) and not R.isInvulnerable(st, 10.4), "busy without i-frames")
			expect(not R.mayRegen(st, 11.44) and R.mayRegen(st, 11.46), "1 s after the end of the roll")
			expect(not R.isBusy(st, 0 / 0) and not R.mayRegen(st, 0 / 0), "NaN clock")
		end,
	},
	{
		name = "DodgeRules: Energy gate; a rejected dodge changes no state and starts no cooldown",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local st = R.newState()
			local ok, reason = R.canDodge(st, 5, 24.9, d)
			expect(ok == false and reason == "energy", "below cost refuses")
			expect(
				st.cooldownUntil == -math.huge and st.iframeUntil == -math.huge,
				"rejection mutates nothing"
			)
			ok = R.canDodge(st, 5, 25, d)
			expect(ok == true, "exactly the cost is enough")
			ok, reason = R.canDodge(st, 5, 0 / 0, d)
			expect(ok == false and reason == "energy", "NaN Energy refuses")
			ok, reason = R.canDodge(st, 0 / 0, 100, d)
			expect(ok == false and reason == "cooldown", "NaN clock refuses")
			-- Cooldown is checked first: during cooldown without Energy the reason is "cooldown".
			R.start(st, 5, d)
			local before = st.cooldownUntil
			ok, reason = R.canDodge(st, 5.5, 0, d)
			expect(ok == false and reason == "cooldown", "cooldown first")
			expect(st.cooldownUntil == before, "rejection does not extend the cooldown")
		end,
	},
	{
		name = "DodgeProvider: empty fails closed; set validates; set(nil) clears",
		run = function(s)
			local P = s.loadProvider()
			local rules, cfg = P.get()
			expect(rules == nil and cfg == nil, "nothing installed")
			P.set(s.rules, s.rules.DEFAULTS)
			rules, cfg = P.get()
			expect(rules == s.rules and cfg == s.rules.DEFAULTS, "installed")
			expect(not pcall(P.set, {}, {}), "missing functions raise")
			expect(not pcall(P.set, s.rules, nil), "missing cfg raises")
			expect(not pcall(P.set, "rules", {}), "non-table raises")
			expect(P.get() == s.rules, "failed set keeps the previous rules")
			P.set(nil)
			expect(P.get() == nil, "cleared")
		end,
	},
	{
		name = "DodgeRules and DodgeProvider source: no requires, no Instances, no services, no clock",
		run = function(s)
			for _, path in ipairs({
				"src/shared/Eldoria/DodgeRules.luau",
				"src/shared/SurvivorCore/systems/DodgeProvider.luau",
			}) do
				local text = s.read(path)
				expect(string.sub(text, 1, 9) == "--!strict", path .. " --!strict")
				for _, needle in ipairs({
					"require(",
					"game:",
					"game.",
					"script.",
					"workspace",
					"Instance.new",
					"GetService",
					":IsA(",
					"os.clock",
					"os.time",
					"tick(",
					"task.",
				}) do
					expect(not string.find(text, needle, 1, true), path .. " must not use " .. needle)
				end
			end
		end,
	},
}

return cases
