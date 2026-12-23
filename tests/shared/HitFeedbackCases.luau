--!strict
-- Tests for src/shared/Eldoria/HitFeedback.luau (pure client hit-feedback maths).
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "hitfeedback formats damage as integer with minimum 1",
		run = function(m)
			assert(m.formatDamage(12.4) == "12", "rounds down")
			assert(m.formatDamage(12.5) == "13", "rounds half up")
			assert(m.formatDamage(0.2) == "1", "min 1")
			assert(m.formatDamage(0) == "1", "zero shows 1")
		end,
	},
	{
		name = "hitfeedback intensity is damage over max health and clamped",
		run = function(m)
			assert(m.intensity(25, 100) == 0.25, "ratio")
			assert(m.intensity(500, 100) == 1, "clamped high")
			assert(m.intensity(-5, 100) == 0, "clamped low")
			assert(m.intensity(10, 0) == 0, "invalid max health")
		end,
	},
	{
		name = "hitfeedback shake decays to zero over duration",
		run = function(m)
			assert(m.shakeAmplitude(1, 0, 0.2) == 1, "full at start")
			local mid = m.shakeAmplitude(1, 0.1, 0.2)
			assert(mid > 0 and mid < 1, "partial in the middle")
			assert(m.shakeAmplitude(1, 0.15, 0.2) < mid, "monotonic decay")
			assert(m.shakeAmplitude(1, 0.2, 0.2) == 0, "zero at end")
			assert(m.shakeAmplitude(1, 1, 0.2) == 0, "zero after end")
			assert(m.shakeAmplitude(1, 0, 0) == 0, "zero duration")
		end,
	},
	{
		name = "hitfeedback vignette scales with intensity and fades out",
		run = function(m)
			assert(m.vignetteAlpha(0, 0, 1, 0.2, 0.6) == 0.2, "min alpha at zero intensity")
			assert(math.abs(m.vignetteAlpha(1, 0, 1, 0.2, 0.6) - 0.6) < 1e-9, "max alpha at full intensity")
			assert(math.abs(m.vignetteAlpha(1, 0.5, 1, 0.2, 0.6) - 0.3) < 1e-9, "linear fade")
			assert(m.vignetteAlpha(1, 1, 1, 0.2, 0.6) == 0, "gone at end")
		end,
	},
	{
		name = "hitfeedback tracker ignores first sample",
		run = function(m)
			local damage, state = m.HealthTracker.sample(nil, 80, 100)
			assert(damage == 0, "no damage on first sample")
			assert(state.health == 80 and state.maxHealth == 100, "baseline stored")
		end,
	},
	{
		name = "hitfeedback tracker reports damage and ignores heals",
		run = function(m)
			local damage, state = m.HealthTracker.sample({ health = 100, maxHealth = 100 }, 70, 100)
			assert(damage == 30, "drop is damage")
			local healed, state2 = m.HealthTracker.sample(state, 90, 100)
			assert(healed == 0, "heal is not damage")
			local same = m.HealthTracker.sample(state2, 90, 100)
			assert(same == 0, "unchanged is not damage")
		end,
	},
	{
		name = "hitfeedback tracker counts the killing blow",
		run = function(m)
			local damage, state = m.HealthTracker.sample({ health = 12, maxHealth = 100 }, 0, 100)
			assert(damage == 12, "lethal damage counts")
			assert(state.health == 0, "state updated")
		end,
	},
	{
		name = "hitfeedback tracker rebaselines when max health changes (race apply)",
		run = function(m)
			local damage, state = m.HealthTracker.sample({ health = 100, maxHealth = 100 }, 80, 80)
			assert(damage == 0, "max health change is not damage")
			assert(state.maxHealth == 80 and state.health == 80, "new baseline")
			local hit = m.HealthTracker.sample(state, 60, 80)
			assert(hit == 20, "damage works again after rebaseline")
		end,
	},
	{
		name = "hitfeedback sequenceStep: first read is a silent baseline, missing attribute is 0",
		run = function(m)
			local play, base = m.sequenceStep(nil, 7)
			assert(play == false and base == 7, "streamed-in history never plays")
			play, base = m.sequenceStep(nil, nil)
			assert(play == false and base == 0, "missing attribute reads as 0")
			play, base = m.sequenceStep(base, 1)
			assert(play == true and base == 1, "first event after a missing attribute plays")
		end,
	},
	{
		name = "hitfeedback sequenceStep: higher plays once, equal does not, lower resets without effect",
		run = function(m)
			local play, base = m.sequenceStep(3, 4)
			assert(play == true and base == 4, "rise plays")
			play, base = m.sequenceStep(base, 4)
			assert(play == false and base == 4, "same value plays nothing")
			play, base = m.sequenceStep(base, 9)
			assert(play == true and base == 9, "a jump plays one effect")
			play, base = m.sequenceStep(base, 0)
			assert(play == false and base == 0, "reset: no effect")
			play, base = m.sequenceStep(base, nil)
			assert(play == false and base == 0, "attribute removed: no effect")
			play, base = m.sequenceStep(base, 1)
			assert(play == true and base == 1, "plays again after the reset")
		end,
	},
	{
		name = "hitfeedback sequenceStep: junk values read as 0 and never play",
		run = function(m)
			for _, junk in ipairs({ "5", true, 0 / 0, math.huge, -math.huge, {} }) do
				local play, base = m.sequenceStep(2, junk)
				assert(play == false and base == 0, "junk is 0: " .. tostring(junk))
			end
		end,
	},
}

return cases
