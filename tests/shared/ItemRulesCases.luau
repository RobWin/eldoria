--!strict
-- Lune-only cases for the pure ItemRules module (not mapped into the Studio engine tests).
type Case = { name: string, run: (any) -> () }

local function expect(v: any, msg: string?)
	if not v then
		error(msg or "assertion failed", 2)
	end
end

local function L(...: any): { any }
	return { ... }
end

local function cond(r: any, rarity: string, base: number?): any
	local c, err = r.newCondition(rarity, base or 100)
	expect(c ~= nil, tostring(err))
	return c
end

local function opOf(c: any, id: string): any
	return { id = id, rev = c.rev }
end

local function enchanted(r: any, rarity: string, element: string, charges: number): any
	local c = cond(r, rarity)
	local n, ok, code = r.enchant(c, element, charges, opOf(c, "e"))
	expect(ok, tostring(code))
	return n
end

local function snapshot(c: any): string
	local parts = {
		c.rarity,
		tostring(c.durability),
		tostring(c.maxDurability),
		tostring(c.rev),
		table.concat(c.ops, ","),
	}
	if c.enchant then
		table.insert(parts, c.enchant.element .. c.enchant.charges .. "/" .. c.enchant.maxCharges)
	end
	return table.concat(parts, "|")
end

-- JSON-safety: no functions/NaN/inf, only string keys or array parts.
local function assertJsonSafe(v: any, depth: number?)
	local d = depth or 0
	expect(d < 8, "too deep")
	local t = type(v)
	if t == "number" then
		expect(v == v and v ~= math.huge and v ~= -math.huge, "non-finite number")
	elseif t == "table" then
		for k, child in pairs(v) do
			expect(type(k) == "string" or type(k) == "number", "bad key type")
			assertJsonSafe(child, d + 1)
		end
	else
		expect(t == "string" or t == "boolean", "unserializable " .. t)
	end
end

local cases: { Case } = {
	{
		name = "rarity table is sane and monotone",
		run = function(r)
			local sum, last = 0, nil
			for i, e in ipairs(r.Rarities) do
				sum += e.dropWeight
				if last then
					expect(e.dropWeight < last.dropWeight, "rarer drops less")
					expect(
						e.statMult > last.statMult and e.durabilityMult > last.durabilityMult,
						"rarer is better"
					)
					expect(
						e.valueMult > last.valueMult and e.maxCharges > last.maxCharges,
						"rarer is worth more"
					)
				end
				expect(r.rarity(e.name) == e, "lookup " .. i)
				last = e
			end
			expect(math.abs(sum - 100) < 1e-9, "weights sum to 100")
			expect(r.Rarities[1].name == "Common" and r.Rarities[5].name == "Legendary")
			expect(r.rarity("Mythic") == nil and r.rarity(nil) == nil and r.rarity(5) == nil)
		end,
	},
	{
		name = "rollRarity boundaries and invalid input",
		run = function(r)
			expect(r.rollRarity(0) == "Common")
			expect(r.rollRarity(0.59) == "Common")
			expect(r.rollRarity(0.61) == "Uncommon")
			expect(r.rollRarity(0.84) == "Uncommon")
			expect(r.rollRarity(0.86) == "Rare")
			expect(r.rollRarity(0.96) == "Epic")
			expect(r.rollRarity(0.9999) == "Legendary")
			-- Invalid input never rolls upward.
			for _, bad in ipairs(L(1, 2, -0.1, 0 / 0, math.huge, -math.huge)) do
				expect(r.rollRarity(bad) == "Common", "bad u " .. tostring(bad))
			end
			expect(
				r.rollRarity("0.99") == "Common"
					and r.rollRarity(nil) == "Common"
					and r.rollRarity({}) == "Common"
			)
			-- Custom weights: only Legendary has weight.
			expect(r.rollRarity(0.5, { 0, 0, 0, 0, 1 }) == "Legendary")
			-- Invalid weights fall back to the defaults.
			for _, badWeights in
				ipairs(L({ 1 }, { 0, 0, 0, 0, 0 }, { -1, 1, 1, 1, 1 }, { 0 / 0, 1, 1, 1, 1 }, "x"))
			do
				expect(r.rollRarity(0.9999, badWeights) == "Legendary", "fallback")
				expect(r.rollRarity(0.1, badWeights) == "Common", "fallback low")
			end
		end,
	},
	{
		name = "rollRarity distribution over a fake rng sweep",
		run = function(r)
			local counts: { [string]: number } = {}
			local n = 10000
			for i = 0, n - 1 do
				local name = r.rollRarity(i / n)
				counts[name] = (counts[name] or 0) + 1
			end
			expect(counts.Common == 6000, "common " .. tostring(counts.Common))
			expect(counts.Uncommon == 2500, "uncommon " .. tostring(counts.Uncommon))
			expect(counts.Rare == 1100, "rare " .. tostring(counts.Rare))
			expect(counts.Epic == 350, "epic " .. tostring(counts.Epic))
			expect(counts.Legendary == 50, "legendary " .. tostring(counts.Legendary))
		end,
	},
	{
		name = "scaled stats and durability use rarity multipliers",
		run = function(r)
			expect(r.scaledStat(10, "Common") == 10 and r.scaledStat(10, "Legendary") == 20)
			expect(r.scaledStat(10, "Uncommon") == 12, "11.5 rounds half up")
			expect(
				r.scaledStat(0 / 0, "Rare") == 0
					and r.scaledStat(-5, "Rare") == 0
					and r.scaledStat(math.huge, "Rare") >= 0
			)
			expect(r.scaledStat(10, "Bogus") == 10, "unknown rarity is Common")
			expect(r.maxDurability(100, "Common") == 100 and r.maxDurability(100, "Legendary") == 300)
			expect(r.maxDurability(0, "Common") == 1 and r.maxDurability(-4, "Epic") == 1)
			expect(r.maxDurability(0 / 0, "Epic") == 1 and r.maxDurability(math.huge, "Epic") >= 1)
			local c, err = r.newCondition("Rare", 100)
			expect(c and err == nil and c.durability == 170 and c.maxDurability == 170 and c.rev == 0)
			expect(
				c.enchant == nil and #c.ops == 0 and c.broken == nil and c.itemId == nil,
				"no identity, no broken flag"
			)
			local bad: any, why: any = r.newCondition("Nope", 100)
			expect(bad == nil and why == "unknown-rarity")
			bad, why = r.newCondition("Common", 0 / 0)
			expect(bad == nil and why == "invalid-durability")
			bad, why = r.newCondition("Common", 0)
			expect(bad == nil and why == "invalid-durability")
		end,
	},
	{
		name = "validate rejects malformed conditions and mutators answer invalid-state",
		run = function(r)
			local c = cond(r, "Rare")
			expect(r.validate(c))
			local bads: { any } = {}
			local function variant(f: (any) -> ())
				local v = cond(r, "Rare")
				f(v)
				table.insert(bads, v)
			end
			variant(function(v)
				v.rarity = "Nope"
			end)
			variant(function(v)
				v.durability = 1.5
			end)
			variant(function(v)
				v.durability = -1
			end)
			variant(function(v)
				v.durability = v.maxDurability + 1
			end)
			variant(function(v)
				v.maxDurability = 0
			end)
			variant(function(v)
				v.rev = 0 / 0
			end)
			variant(function(v)
				v.ops = "x"
			end)
			variant(function(v)
				v.ops = { 1 }
			end)
			variant(function(v)
				local o = {}
				for i = 1, 17 do
					o[i] = "repair:" .. i
				end
				v.ops = o
			end)
			variant(function(v)
				v.enchant = { element = "Plasma", charges = 1, maxCharges = 5 }
			end)
			variant(function(v)
				v.enchant = { element = "Fire", charges = 11, maxCharges = 10 }
			end)
			variant(function(v)
				v.enchant = { element = "Fire", charges = 1, maxCharges = 99 }
			end)
			table.insert(bads, "text")
			table.insert(bads, 5)
			for i, bad in ipairs(bads) do
				local ok, errs = r.validate(bad)
				expect(not ok and #errs > 0, "validate variant " .. i)
				local _, applied, code = r.applyWear(bad, 1)
				expect(not applied and code == "invalid-state", "wear variant " .. i)
				_, applied, code = r.spendCharge(bad, { id = "a", rev = 0 })
				expect(not applied and code == "invalid-state", "spend variant " .. i)
				_, applied, code = r.enchant(bad, "Fire", 1, { id = "a", rev = 0 })
				expect(not applied and code == "invalid-state", "enchant variant " .. i)
				_, applied, code = r.recharge(bad, "Fire", 1, { id = "a", rev = 0 })
				expect(not applied and code == "invalid-state", "recharge variant " .. i)
				_, applied, code = r.applyRepair(bad, {}, 10, { id = "a", rev = 0 })
				expect(not applied and code == "invalid-state", "repair variant " .. i)
				expect(r.repairQuote(bad, "gold", 10) == nil)
				expect(r.value(10, bad) == nil)
				expect(r.effectiveStatMult(bad) == r.BROKEN_STAT_MULT, "fail closed")
			end
		end,
	},
	{
		name = "wear reduces durability, bumps rev, never mutates input and never destroys",
		run = function(r)
			local c = cond(r, "Common", 10)
			local before = snapshot(c)
			local n, ok, code, effect = r.applyWear(c, 3)
			expect(ok and code == nil and n.durability == 7 and n.rev == 1, "worn")
			expect(effect.worn == 3 and effect.broke == 0)
			expect(snapshot(c) == before, "input untouched")
			expect(n ~= c and n.ops ~= c.ops)
			expect(r.effectiveStatMult(n) == 1 and not r.isBroken(n))
			-- Wear through zero: clamps, flags broke once, then already-broken.
			local broke, ok2, _, e2 = r.applyWear(n, 50)
			expect(ok2 and broke.durability == 0 and e2.worn == 7 and e2.broke == 1 and broke.rev == 2)
			expect(r.isBroken(broke) and r.effectiveStatMult(broke) == 0.5)
			expect(r.validate(broke), "broken item still valid (never destroyed)")
			local again, ok3, code3, e3 = r.applyWear(broke, 5)
			expect(
				ok3
					and code3 == "already-broken"
					and again.rev == broke.rev
					and e3.worn == 0
					and e3.broke == 0
			)
			expect(snapshot(again) == snapshot(broke))
			-- Amount is floored and capped at MAX_WEAR.
			local big = cond(r, "Legendary", 1000)
			local capped, _, _, e4 = r.applyWear(big, 1e9)
			expect(e4.worn == r.MAX_WEAR and capped.durability == big.durability - r.MAX_WEAR)
			local floored, _, _, e5 = r.applyWear(big, 2.9)
			expect(e5.worn == 2 and floored.durability == big.durability - 2)
			expect(r.WEAR.hit == 1 and r.WEAR.blocked == 2 and r.WEAR.harvest == 1 and r.WEAR.struck == 1)
		end,
	},
	{
		name = "wear rejects invalid amounts without a rev bump",
		run = function(r)
			local c = cond(r, "Common", 10)
			for _, bad in ipairs(L(0, -1, 0.5, 0 / 0, math.huge, -math.huge, "3", false)) do
				local n, ok, code, effect = r.applyWear(c, bad)
				expect(not ok and code == "invalid-amount" and effect == nil, "amount " .. tostring(bad))
				expect(n == c and n.rev == 0, "unchanged")
			end
			local n, ok, code = r.applyWear(c, nil)
			expect(n == c and not ok and code == "invalid-amount")
		end,
	},
	{
		name = "rarer items wear slower in relative terms but still wear",
		run = function(r)
			local last = 0
			for _, e in ipairs(r.Rarities) do
				local c = cond(r, e.name, 100)
				local n = r.applyWear(c, 10)
				expect(n.durability < n.maxDurability, "still wears")
				local lostFraction = 10 / c.maxDurability
				if last > 0 then
					expect(lostFraction < last, "rarer loses a smaller fraction per hit")
				end
				last = lostFraction
			end
		end,
	},
	{
		name = "value scales with rarity and durability and validates its input",
		run = function(r)
			local c = cond(r, "Common", 10)
			expect(r.value(100, c) == 100)
			local half = r.applyWear(c, 5)
			expect(r.value(100, half) == 75, "floor(100*1*(10+5)/20)")
			local zero = r.applyWear(c, 10)
			expect(r.value(100, zero) == 50)
			expect(r.value(100, cond(r, "Legendary", 10)) == 3000)
			expect(r.value(0, c) == 0)
			for _, bad in ipairs(L(-1, 1.5, 0 / 0, math.huge, "5", 1e12)) do
				local v, code = r.value(bad, c)
				expect(v == nil and code == "invalid-value", "value " .. tostring(bad))
			end
			local common = r.value(100, cond(r, "Common", 100))
			local last = common
			for _, name in ipairs(L("Uncommon", "Rare", "Epic", "Legendary")) do
				local v = r.value(100, cond(r, name, 100))
				expect(v > last, "rarer is worth more")
				last = v
			end
		end,
	},
	{
		name = "repair quote gold and kit",
		run = function(r)
			local c = cond(r, "Rare", 10) -- max 17
			local worn = r.applyWear(c, 8) -- dur 9, rev 1
			local q, err = r.repairQuote(worn, "gold", 100)
			expect(q and err == nil and q.method == "gold" and q.restores == 8 and q.kits == 0 and q.rev == 1)
			expect(q.gold == math.max(1, math.ceil(100 * 5 * 8 / 34)), "gold formula")
			local kit = r.repairQuote(worn, "kit", 100)
			expect(kit and kit.kits == 1 and kit.gold == 0 and kit.restores == math.min(8, 9))
			local _: any, why: any = r.repairQuote(c, "gold", 100)
			expect(why == "not-damaged")
			_, why = r.repairQuote(worn, "magic", 100)
			expect(why == "invalid-method")
			for _, bad in ipairs(L(-1, 0.5, 0 / 0, math.huge, "x")) do
				local nilq, code = r.repairQuote(worn, "gold", bad)
				expect(nilq == nil and code == "invalid-value")
			end
			-- Free items still cost at least 1 gold.
			local free = r.repairQuote(worn, "gold", 0)
			expect(free and free.gold == 1)
		end,
	},
	{
		name = "FR-111 invariant: gold repair never undercuts the value restored",
		run = function(r)
			local violations, checked = 0, 0
			for _, e in ipairs(r.Rarities) do
				for baseValue = 0, 60 do
					for max = 1, 12 do
						for dur = 0, max do
							local c =
								{ rarity = e.name, durability = dur, maxDurability = max, rev = 0, ops = {} }
							local full =
								{ rarity = e.name, durability = max, maxDurability = max, rev = 0, ops = {} }
							local vCur, vFull = r.value(baseValue, c), r.value(baseValue, full)
							checked += 1
							if dur < max then
								local q = r.repairQuote(c, "gold", baseValue)
								if q == nil or q.gold < vFull - vCur then
									violations += 1
								end
							end
						end
					end
				end
			end
			expect(checked > 0 and violations == 0, "violations: " .. violations)
		end,
	},
	{
		name = "repair applies once, replay is a no-op, rejected repair changes nothing",
		run = function(r)
			local c = cond(r, "Common", 10)
			local worn = r.applyWear(c, 6) -- rev 1, dur 4
			local q = r.repairQuote(worn, "gold", 40)
			local repaired, ok, code, effect = r.applyRepair(worn, q, 40, { id = "rep1", rev = worn.rev })
			expect(ok and code == nil and repaired.durability == 10 and repaired.rev == 2, "repaired")
			expect(effect.restored == 6 and effect.gold == q.gold and effect.kits == 0, "cost reported once")
			expect(worn.durability == 4 and worn.rev == 1, "input untouched")
			-- Replay of the same op against the new state: same call returns "replayed" with zero effect.
			local rep, rok, rcode, reffect = r.applyRepair(repaired, q, 40, { id = "rep1", rev = worn.rev })
			expect(rok and rcode == "replayed" and rep == repaired, "replayed returns the state unchanged")
			expect(reffect.restored == 0 and reffect.gold == 0 and reffect.kits == 0, "no second cost")
			-- Same id under another kind conflicts.
			local sc, sok, scode = r.spendCharge(repaired, { id = "rep1", rev = repaired.rev })
			expect(not sok and scode == "op-id-conflict" and sc == repaired)
			-- Not damaged any more.
			local nd, nok, ncode = r.applyRepair(repaired, q, 40, { id = "rep2", rev = repaired.rev })
			expect(not nok and ncode == "not-damaged" and nd == repaired)
			-- Rejections: stale quote, stale revision, malformed quote, bad op, bad value.
			local worn2 = r.applyWear(repaired, 3)
			local stale = r.repairQuote(worn2, "gold", 40)
			local w3 = r.applyWear(worn2, 1)
			local sq, sqok, sqcode = r.applyRepair(w3, stale, 40, { id = "x1", rev = w3.rev })
			expect(not sqok and sqcode == "stale-quote" and sq == w3)
			local sr, srok, srcode = r.applyRepair(w3, stale, 40, { id = "x2", rev = w3.rev - 1 })
			expect(not srok and srcode == "stale-revision" and sr == w3)
			local fresh = r.repairQuote(w3, "gold", 40)
			local _, _, iq = r.applyRepair(w3, { method = "gold" }, 40, { id = "x3", rev = w3.rev })
			expect(iq == "invalid-quote")
			_, _, iq = r.applyRepair(w3, nil, 40, { id = "x3", rev = w3.rev })
			expect(iq == "invalid-quote")
			local _, _, io = r.applyRepair(w3, fresh, 40, { id = "", rev = w3.rev })
			expect(io == "invalid-op")
			_, _, io = r.applyRepair(w3, fresh, 40, { id = string.rep("a", 65), rev = w3.rev })
			expect(io == "invalid-op")
			_, _, io = r.applyRepair(w3, fresh, 40, { id = "a", rev = 0 / 0 })
			expect(io == "invalid-op")
			_, _, io = r.applyRepair(w3, fresh, 40, nil)
			expect(io == "invalid-op")
			local _, _, iv = r.applyRepair(w3, fresh, -1, { id = "a", rev = w3.rev })
			expect(iv == "invalid-value")
			-- A tampered cheaper quote is rejected.
			local cheap = { method = "gold", rev = fresh.rev, restores = fresh.restores, gold = 0, kits = 0 }
			local tn, tok, tcode = r.applyRepair(w3, cheap, 40, { id = "x4", rev = w3.rev })
			expect(not tok and tcode == "stale-quote" and tn == w3)
		end,
	},
	{
		name = "kit repair restores at most half of max and never exceeds max",
		run = function(r)
			local c = cond(r, "Common", 10)
			local badly = r.applyWear(c, 9) -- dur 1
			local q = r.repairQuote(badly, "kit", 40)
			expect(q.restores == 5 and q.kits == 1)
			local n, ok, _, effect = r.applyRepair(badly, q, 40, opOf(badly, "k1"))
			expect(ok and n.durability == 6 and effect.kits == 1 and effect.gold == 0)
			local slight = r.applyWear(c, 2)
			local q2 = r.repairQuote(slight, "kit", 40)
			expect(q2.restores == 2)
			local n2 = r.applyRepair(slight, q2, 40, opOf(slight, "k2"))
			expect(n2.durability == n2.maxDurability, "capped at max")
			for _, e in ipairs(r.Rarities) do
				local x = cond(r, e.name, 7)
				local broken = r.applyWear(x, r.MAX_WEAR)
				local gq = r.repairQuote(broken, "gold", 10)
				local fixed = r.applyRepair(broken, gq, 10, opOf(broken, "g"))
				expect(fixed.durability <= fixed.maxDurability and fixed.maxDurability == x.maxDurability)
			end
		end,
	},
	{
		name = "op cap: 17 ops evict the first; replaying it is stale and changes nothing",
		run = function(r)
			local c = cond(r, "Common", 1000)
			local worn = r.applyWear(c, 100)
			local state = r.applyWear(worn, 100)
			local firstOp: any = nil
			local firstRev = 0
			for i = 1, 17 do
				local q = r.repairQuote(state, "kit", 10)
				local op = { id = "op" .. i, rev = state.rev }
				if i == 1 then
					firstOp, firstRev = op, state.rev
				end
				local n, ok, code = r.applyRepair(state, q, 10, op)
				expect(ok, tostring(code))
				expect(#n.ops <= r.OPS_CAP, "cap held")
				state = n
				-- Wear so there is always something to repair, and re-read rev.
				state = r.applyWear(state, 100)
			end
			expect(#state.ops == r.OPS_CAP)
			expect(state.ops[1] ~= "repair:op1", "first op evicted")
			local before = snapshot(state)
			expect(firstOp.rev == firstRev)
			local q = r.repairQuote(state, "kit", 10)
			local n, ok, code = r.applyRepair(state, q, 10, firstOp)
			expect(not ok and code == "stale-revision" and n == state, "evicted replay rejected")
			expect(snapshot(state) == before, "state unchanged")
			expect(r.validate(state))
		end,
	},
	{
		name = "enchant: tier gate, element set, charge range, no double enchant",
		run = function(r)
			local common = cond(r, "Common")
			local n, ok, code = r.enchant(common, "Fire", 1, opOf(common, "a"))
			expect(not ok and code == "rarity-cannot-enchant" and n == common)
			local unc = cond(r, "Uncommon")
			local e1, ok1, _, effect = r.enchant(unc, "Fire", 4, opOf(unc, "a"))
			expect(
				ok1
					and e1.enchant.element == "Fire"
					and e1.enchant.charges == 4
					and e1.enchant.maxCharges == 6
			)
			expect(
				effect.charges == 4 and e1.rev == 1 and unc.enchant == nil and unc.rev == 0,
				"input untouched"
			)
			local _, ok2, code2 = r.enchant(e1, "Frost", 2, opOf(e1, "b"))
			expect(not ok2 and code2 == "already-enchanted")
			for _, bad in ipairs(L(0, 7, -1)) do
				local _, okb, codeb = r.enchant(unc, "Fire", bad, opOf(unc, "c"))
				expect(not okb and codeb == "invalid-charges", "charges " .. bad)
			end
			for _, bad in ipairs(L(1.5, 0 / 0, math.huge, "3")) do
				local _, okb, codeb = r.enchant(unc, "Fire", bad, opOf(unc, "c"))
				expect(not okb and codeb == "invalid-charges")
			end
			for _, bad in ipairs(L("Plasma", "fire", 3)) do
				local _, okb, codeb = r.enchant(unc, bad, 2, opOf(unc, "c"))
				expect(not okb and codeb == "invalid-element")
			end
			for _, element in ipairs(r.ELEMENTS) do
				local _, oke = r.enchant(unc, element, 1, opOf(unc, "d"))
				expect(oke, element)
			end
			expect(#r.ELEMENTS == 6)
			-- Replay.
			local rep, rok, rcode, reff = r.enchant(e1, "Fire", 4, { id = "a", rev = 0 })
			expect(rok and rcode == "replayed" and rep == e1 and reff.charges == 0)
		end,
	},
	{
		name = "spendCharge is exact, idempotent, never negative, inactive at zero",
		run = function(r)
			local w = enchanted(r, "Uncommon", "Fire", 2)
			local a, ok, code, effect = r.spendCharge(w, opOf(w, "s1"))
			expect(ok and code == nil and a.enchant.charges == 1 and effect.spent == 1 and a.rev == w.rev + 1)
			expect(w.enchant.charges == 2, "input untouched")
			-- Replay of s1 at the old revision: replayed, still 1 charge, zero effect.
			local rep, rok, rcode, reff = r.spendCharge(a, { id = "s1", rev = w.rev })
			expect(rok and rcode == "replayed" and rep.enchant.charges == 1 and reff.spent == 0)
			-- Replay with the current revision is also just replayed.
			rep, rok, rcode = r.spendCharge(a, { id = "s1", rev = a.rev })
			expect(rok and rcode == "replayed" and rep.enchant.charges == 1)
			local b, okb = r.spendCharge(a, opOf(a, "s2"))
			expect(okb and b.enchant.charges == 0 and b.enchant ~= nil, "enchant stays at zero")
			local c, okc, codec = r.spendCharge(b, opOf(b, "s3"))
			expect(not okc and codec == "no-charges" and c == b and c.enchant.charges == 0)
			-- Stale revision and id conflict.
			local sr, sok, scode = r.spendCharge(a, { id = "s9", rev = 0 })
			expect(not sok and scode == "stale-revision" and sr == a)
			local conflict, cok, ccode = r.recharge(a, "Fire", 1, { id = "s1", rev = a.rev })
			expect(not cok and ccode == "op-id-conflict" and conflict == a)
			-- Non-enchanted and broken.
			local plain = cond(r, "Rare")
			local _, pok, pcode = r.spendCharge(plain, opOf(plain, "p"))
			expect(not pok and pcode == "no-enchant")
			local small = enchanted(r, "Uncommon", "Fire", 2)
			small.durability = 0
			local _, bok, bcode = r.spendCharge(small, opOf(small, "bk"))
			expect(not bok and bcode == "broken")
			-- No refund API exists.
			expect(r.refundCharge == nil and r.restoreCharge == nil)
		end,
	},
	{
		name = "recharge: element mismatch, overflow, full, idempotent",
		run = function(r)
			local w = enchanted(r, "Uncommon", "Fire", 5) -- max 6
			local s1 = r.spendCharge(w, opOf(w, "s1"))
			local s2 = r.spendCharge(s1, opOf(s1, "s2")) -- 3 charges
			local wrong, wok, wcode = r.recharge(s2, "Frost", 2, opOf(s2, "g0"))
			expect(not wok and wcode == "element-mismatch" and wrong == s2)
			local g1, ok1, _, eff1 = r.recharge(s2, "Fire", 2, opOf(s2, "g1"))
			expect(ok1 and g1.enchant.charges == 5 and eff1.restored == 2 and eff1.gemsConsumed == 1)
			expect(s2.enchant.charges == 3, "input untouched")
			local rep, rok, rcode, reff = r.recharge(g1, "Fire", 2, { id = "g1", rev = s2.rev })
			expect(
				rok
					and rcode == "replayed"
					and rep.enchant.charges == 5
					and reff.restored == 0
					and reff.gemsConsumed == 0
			)
			-- Overflow: a big gem fills to max and the whole gem is consumed.
			local g2, ok2, _, eff2 = r.recharge(g1, "Fire", 5, opOf(g1, "g2"))
			expect(ok2 and g2.enchant.charges == 6 and eff2.restored == 1 and eff2.gemsConsumed == 1)
			local full, fok, fcode = r.recharge(g2, "Fire", 1, opOf(g2, "g3"))
			expect(not fok and fcode == "already-full" and full == g2)
			local plain = cond(r, "Rare")
			local _, pok, pcode = r.recharge(plain, "Fire", 1, opOf(plain, "g4"))
			expect(not pok and pcode == "no-enchant")
			for _, bad in ipairs(L(0, -1, 1.5, 0 / 0, math.huge)) do
				local _, bok, bcode = r.recharge(s2, "Fire", bad, opOf(s2, "g5"))
				expect(not bok and bcode == "invalid-charges")
			end
			local _, eok, ecode = r.recharge(s2, "Plasma", 1, opOf(s2, "g6"))
			expect(not eok and ecode == "invalid-element")
			-- A spent-then-replayed op cannot restore charges: spend, then replay spend, charges stay low.
			local spent = r.spendCharge(g2, opOf(g2, "z1"))
			local replayed = r.spendCharge(spent, { id = "z1", rev = g2.rev })
			expect(replayed.enchant.charges == spent.enchant.charges)
		end,
	},
	{
		name = "state stays JSON-safe and deterministic across a mixed sequence",
		run = function(r)
			local function runSequence(): any
				local c = cond(r, "Epic", 50)
				local steps = 0
				local function step(n: any, ok: boolean, code: string?)
					expect(ok, tostring(code))
					steps += 1
					expect(r.validate(n), "valid after step " .. steps)
					assertJsonSafe(n)
					return n
				end
				local n, ok, code = r.enchant(c, "Storm", 10, opOf(c, "a"))
				c = step(n, ok, code)
				n, ok, code = r.applyWear(c, 7)
				c = step(n, ok, code)
				n, ok, code = r.spendCharge(c, opOf(c, "b"))
				c = step(n, ok, code)
				local q = r.repairQuote(c, "gold", 77)
				n, ok, code = r.applyRepair(c, q, 77, opOf(c, "c"))
				c = step(n, ok, code)
				n, ok, code = r.recharge(c, "Storm", 3, opOf(c, "d"))
				c = step(n, ok, code)
				return c
			end
			local a, b = runSequence(), runSequence()
			expect(snapshot(a) == snapshot(b), "deterministic")
			expect(a.rev == 5 and a.enchant.charges == 12 and #a.ops == 4, snapshot(a))
			expect(
				a.ops[1] == "enchant:a"
					and a.ops[2] == "spend:b"
					and a.ops[3] == "repair:c"
					and a.ops[4] == "recharge:d"
			)
		end,
	},
}

return cases
