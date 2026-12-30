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
			local play: any, base: any = m.sequenceStep(nil, 7)
			assert(play == false and base == 7, "streamed-in history never plays")
			local play2: any, base2: any = m.sequenceStep(nil, nil)
			assert(play2 == false and base2 == 0, "missing attribute reads as 0")
			local play3: any, base3: any = m.sequenceStep(base2, 1)
			assert(play3 == true and base3 == 1, "first event after a missing attribute plays")
		end,
	},
	{
		name = "hitfeedback sequenceStep: higher plays once, equal does not, lower resets without effect",
		run = function(m)
			local play: any, base: any = m.sequenceStep(3, 4)
			assert(play == true and base == 4, "rise plays")
			local play2: any, base2: any = m.sequenceStep(base, 4)
			assert(play2 == false and base2 == 4, "same value plays nothing")
			local play3: any, base3: any = m.sequenceStep(base2, 9)
			assert(play3 == true and base3 == 9, "a jump plays one effect")
			local play4: any, base4: any = m.sequenceStep(base3, 0)
			assert(play4 == false and base4 == 0, "reset: no effect")
			local play5: any, base5: any = m.sequenceStep(base4, nil)
			assert(play5 == false and base5 == 0, "attribute removed: no effect")
			local play6: any, base6: any = m.sequenceStep(base5, 1)
			assert(play6 == true and base6 == 1, "plays again after the reset")
		end,
	},
	{
		name = "hitfeedback sequenceStep: junk values read as 0 and never play",
		run = function(m)
			local junkValues: { any } = { "5", true, 0 / 0, math.huge, -math.huge, {} }
			for _, junk in ipairs(junkValues) do
				local play, base = m.sequenceStep(2, junk)
				assert(play == false and base == 0, "junk is 0: " .. tostring(junk))
			end
		end,
	},
	{
		name = "hitfeedback attackerView: hit, blocked and guard break; nothing for a miss, a dodge, a refusal or no damage",
		run = function(m)
			local function view(outcome: any, damage: any?): string?
				return m.attackerView({ ok = true, hit = true, outcome = outcome, damage = damage })
			end
			assert(view("hit") == "hit" and view("hit", 3) == "hit", "hit")
			assert(view("hit", 0) == nil, "ForceField")
			assert(view("blocked", 0) == "blocked" and view("guardBreak", 0) == "guardBreak", "blocks deal 0")
			assert(view("blocked", 4) == "partialBlock", "a part came through")
			assert(
				view("blocked") == "blocked" and view("guardBreak", 4) == "guardBreak",
				"break stays a break"
			)
			assert(view("dodged", 0) == nil and view(nil) == nil and view("x") == nil, "dodged and unknown")
			assert(m.attackerView({ ok = true, hit = false }) == nil, "miss")
			assert(m.attackerView({ ok = false, hit = true, outcome = "hit" }) == nil, "refused")
			assert(m.attackerView(nil) == nil and m.attackerView("hit") == nil, "junk")
		end,
	},
	{
		name = "hitfeedback rangedMark: miss, dodge and block of an own shot; never for melee, spells or a landed hit",
		run = function(m)
			for _, source in ipairs({ "bow", "throw" }) do
				local function mark(hit: any, outcome: any?, damage: any?): string?
					return m.rangedMark({
						ok = true,
						source = source,
						hit = hit,
						outcome = outcome,
						damage = damage,
					})
				end
				assert(mark(false) == "combat.miss", source .. ": miss")
				assert(mark(true, "dodged", 0) == "combat.dodged", source .. ": dodge")
				assert(mark(true, "blocked", 0) == "combat.blocked", source .. ": block")
				assert(mark(true, "guardBreak", 0) == "combat.blocked", source .. ": guard break")
				assert(mark(true, "hit") == nil and mark(true, "hit", 5) == nil, source .. ": hit")
				assert(mark(true, "hit", 0) == nil, source .. ": no damage is no miss")
				assert(mark(true) == nil and mark(nil) == nil and mark(true, 5) == nil, source .. ": junk")
				assert(
					m.rangedMark({ ok = false, source = source, hit = false }) == nil,
					source .. ": refused"
				)
			end
			for _, source in ipairs({ "melee", "spell", 1 } :: { any }) do
				assert(m.rangedMark({ ok = true, source = source, hit = false }) == nil, "other source")
				assert(
					m.rangedMark({ ok = true, source = source, hit = true, outcome = "dodged" }) == nil,
					"x"
				)
			end
			assert(m.rangedMark(nil) == nil and m.rangedMark("miss") == nil, "junk")
		end,
	},
	{
		name = "hitfeedback victimView: a block with damage is a partial block, a guard break stays one",
		run = function(m)
			assert(m.victimView({ outcome = "blocked", damage = 0 }) == "blocked", "full")
			assert(m.victimView({ outcome = "blocked", damage = 4 }) == "partialBlock", "partial")
			assert(m.victimView({ outcome = "blocked" }) == "blocked", "no damage field")
			assert(m.victimView({ outcome = "blocked", damage = "4" }) == "blocked", "junk damage")
			assert(m.victimView({ outcome = "guardBreak", damage = 4 }) == "guardBreak", "break")
		end,
	},
	{
		name = "hitfeedback blockCue: a sword guard has its own sound",
		run = function(m)
			assert(m.blockCue("left") == "swordBlock" and m.blockCue("overhead") == "swordBlock", "sword")
			assert(m.blockCue(nil) == "shieldBlock", "shield")
		end,
	},
	{
		name = "hitfeedback victimView: direction only with damage, text for a block and for a guard break",
		run = function(m)
			assert(m.victimView({ outcome = "hit", damage = 4 }) == "hit", "hit")
			assert(m.victimView({ outcome = "hit", damage = 0 }) == nil, "no damage")
			assert(m.victimView({ outcome = "blocked", damage = 0 }) == "blocked", "blocked")
			assert(m.victimView({ outcome = "guardBreak", damage = 0 }) == "guardBreak", "guard break")
			assert(m.victimView({ outcome = "dodged", damage = 0 }) == nil, "dodged")
			assert(m.victimView(nil) == nil and m.victimView({}) == nil, "junk")
		end,
	},
	{
		name = "hitfeedback hitAngle: clockwise from the look direction, whatever the camera heading",
		run = function(m)
			local function near(a: number?, b: number): boolean
				return a ~= nil and math.abs(a - b) < 1e-6
			end
			assert(near(m.hitAngle(0, -1, 0, -9), 0), "ahead")
			assert(near(m.hitAngle(0, -1, 9, 0), 90), "right")
			assert(near(m.hitAngle(0, -1, -9, 0), -90), "left")
			assert(near(math.abs(m.hitAngle(0, -1, 0, 9)), 180), "behind")
			assert(near(m.hitAngle(1, 0, 0, 9), 90), "looking along +X, +Z is right")
			assert(near(m.hitAngle(0, -0.1, 1, -1), 45), "a steep camera keeps the angle")
			assert(m.hitAngle(0, -1, 0, 0) == nil and m.hitAngle(0, 0, 1, 1) == nil, "no direction")
			assert(m.hitAngle(0 / 0, 0, 1, 1) == nil, "NaN")
		end,
	},
	{
		name = "hitfeedback cueLayout: the longest cue fits the screen, at most 60 px, and the rows never overlap",
		run = function(m)
			local cue = m.CUE
			local perPixel = 17 -- the longest cue is 17 times as wide as its text size
			for _, view in ipairs({
				{ w = 1280, h = 720, size = 60, attackY = 518.4 }, -- 72 %
				{ w = 1920, h = 1080, size = 60, attackY = 777.6 },
				{ w = 600, h = 900, size = 33, attackY = 648 }, -- (600 - 2 * 19) / 17
				{ w = 1280, h = 600, size = 60, attackY = 440 }, -- pushed down: 372 + 60 + 8
			}) do
				local name = view.w .. "x" .. view.h
				local layout = m.cueLayout(perPixel, view.w, view.h)
				assert(layout.textSize == view.size, name .. ": text size " .. layout.textSize)
				assert(layout.width == view.size * perPixel + 2 * cue.OUTLINE, name .. ": text plus outline")
				assert(layout.width <= view.w - 2 * cue.SIDE_MARGIN, name .. ": inside the screen")
				assert(math.abs(layout.ownY - 0.62 * view.h) < 1e-6, name .. ": first row")
				assert(math.abs(layout.attackY - view.attackY) < 1e-6, name .. ": second row")
				local gap = layout.attackY - layout.ownY - layout.textSize - 2 * cue.OUTLINE
				assert(gap > 0, name .. ": the outlines do not touch")
			end
			assert(m.cueLayout(perPixel, 10, 10).textSize == 1, "tiny screen: never below 1")
			assert(m.cueLayout(0, 1280, 720).textSize == 60, "nothing measured: the maximum")
		end,
	},
	{
		name = "hitfeedback cueLayout with a boss bar: both rows lift, up to centre + 18, never down",
		run = function(m)
			for _, view in ipairs({
				{ w = 1280, h = 720, boss = 444, ownY = 411, attackY = 483 }, -- own top at 378: attack row covers
				{ w = 1600, h = 900, boss = 624, ownY = 501, attackY = 591 }, -- both clear
				{ w = 1920, h = 1080, boss = 804, ownY = 663, attackY = 771 },
				{ w = 1280, h = 720, boss = 720, ownY = 446.4, attackY = 518.4 }, -- room enough: as without
				{ w = 844, h = 390, boss = 100, ownY = 240, attackY = 295 }, -- 47 px, stops at the limit
				{ w = 568, h = 300, boss = 100, ownY = 186, attackY = 225 }, -- already above the limit: stays
			}) do
				local name = view.w .. "x" .. view.h .. " boss " .. view.boss
				local plain = m.cueLayout(17, view.w, view.h)
				local layout = m.cueLayout(17, view.w, view.h, view.boss)
				assert(layout.textSize == plain.textSize and layout.width == plain.width, name .. ": size")
				assert(math.abs(layout.ownY - view.ownY) < 1e-6, name .. ": own " .. layout.ownY)
				assert(math.abs(layout.attackY - view.attackY) < 1e-6, name .. ": attack " .. layout.attackY)
			end
		end,
	},
	{
		name = "hitfeedback markSize: full size near, shrinks with the distance, never below 28 px or above the layout",
		run = function(m)
			local layout = m.cueLayout(17, 1280, 720)
			for _, entry in ipairs({ { 0, 60 }, { 40, 60 }, { 60, 40 }, { 86, 28 }, { 428, 28 } }) do
				local size, width = m.markSize(layout, entry[1])
				assert(size == entry[2], entry[1] .. " studs: " .. size)
				assert(width == size * 17 + 2 * m.CUE.OUTLINE, entry[1] .. " studs: the box fits the text")
			end
			local small = m.cueLayout(17, 300, 700) -- 15 px on a narrow screen
			assert(m.markSize(small, 0) == 15 and m.markSize(small, 400) == 15, "never larger than near")
		end,
	},
	{
		name = "hitfeedback arrivals: the next drop of the announced victim waits for the shot, once and not forever",
		run = function(m)
			local A, state = m.Arrivals, {}
			assert(A.take(state, "a", 10) == 0, "unannounced")
			A.announce(state, "a", 10, 10.8)
			assert(A.take(state, "b", 10) == 0, "another victim")
			assert(math.abs(A.take(state, "a", 10.1) - 0.7) < 1e-9, "the rest of the flight")
			assert(A.take(state, "a", 10.1) == 0 and next(state) == nil, "used up, nothing kept")
			A.announce(state, "a", 20, 20.1)
			assert(A.take(state, "a", 20.3) == 0, "arrived before the drop was seen: no wait")
			A.announce(state, "a", 30, 31.5)
			assert(A.take(state, "a", 30.6) == 0, "expired: a later hit is not delayed")
			A.announce(state, "a", 40, 41)
			A.announce(state, "a", 40.2, 40.4)
			assert(math.abs(A.take(state, "a", 40.2) - 0.8) < 1e-9, "two shots: in their order")
			assert(math.abs(A.take(state, "a", 40.2) - 0.2) < 1e-9, "second")
		end,
	},
	{
		name = "hitfeedback block claims: the own block shows once in either order, a foreign one stays",
		run = function(m)
			local B, state = m.BlockClaims, {}
			B.claim(state, "a", 10)
			assert(B.raised(state, "a", 10.05) == false, "result first: the counter shows nothing")
			assert(B.raised(state, "a", 10.06) == true and B.release(state, "a"), "somebody else's block")
			assert(B.release(state, "a") == false, "released once")
			assert(B.raised(state, "a", 20) == true, "counter first: wait")
			B.claim(state, "a", 20.05)
			assert(B.release(state, "a") == false, "claimed meanwhile")
			assert(B.raised(state, "a", 20.06) == true, "the claim was used up")
			assert(B.raised(state, "a", 20.07) == true, "two waiting")
			B.claim(state, "a", 20.08)
			assert(
				B.release(state, "a") == true and B.release(state, "a") == false,
				"one of the two is shown"
			)
			B.claim(state, "a", 30)
			assert(B.raised(state, "a", 31) == true, "a claim expires")
			assert(B.release(state, "b") == false, "unknown victim")
		end,
	},
}

return cases
