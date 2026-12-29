--!strict
-- Hostile wolf clip choice (EnemyWolfClip) with the real clip constants, plus source guards of the client.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"

local function near(a: number?, b: number): boolean
	return a ~= nil and math.abs(a - b) < 1e-9
end

local cases: { Case } = {
	{
		name = "enemy wolf: the pounce contact falls on AttackWindup (charge 0.3, strike 0.4, missing, zero)",
		run = function(s)
			local m = s.choice
			local contact = s.clips.POUNCE_CONTACT.Wolf
			local duration = s.clips.CLIPS.Wolf.pounce.duration
			for _, windup in { 0.3, 0.4, 0.6 } do
				assert(near(m.PounceTime(0, windup, contact, duration), 0), "starts at the start")
				assert(near(m.PounceTime(windup, windup, contact, duration), contact), `contact {windup}`)
				assert(near(m.PounceTime(windup / 2, windup, contact, duration), contact / 2), "mapped")
				local over = windup + duration - contact
				assert(m.PounceTime(over + 1e-6, windup, contact, duration) == nil, "over")
			end
			for _, windup: any in { "none" :: any, -1, 0 / 0, math.huge } do
				assert(near(m.PounceTime(contact, windup, contact, duration), contact), "unusable windup")
			end
			assert(near(m.PounceTime(contact, nil, contact, duration), contact), "missing windup")
			assert(near(m.PounceTime(0, 0, contact, duration), contact), "zero windup starts at contact")
			assert(m.PounceTime(-0.1, 0.4, contact, duration) == nil, "stamp in the future")
			assert(m.PounceTime(nil, 0.4, contact, duration) == nil, "no stamp")
		end,
	},
	{
		name = "enemy wolf: death beats pounce beats run beats gait; run has hysteresis",
		run = function(s)
			local choose = s.choice.Choose
			assert(choose(true, 0.1, 0.4, 26, true, 0.4, 0.9) == "death", "death")
			assert(choose(false, 0.1, 0.4, 26, true, 0.4, 0.9) == "pounce", "pounce")
			assert(choose(false, 5, 0.4, 20.8, false, 0.4, 0.9) == "run", "chase after the pounce")
			assert(choose(false, nil, nil, 8, false, 0.4, 0.9) == nil, "patrol")
			assert(choose(false, nil, nil, 26, false, 0.4, 0.9) == "run", "dash")
			assert(choose(false, nil, nil, 13, false, 0.4, 0.9) == nil, "below the on threshold")
			assert(choose(false, nil, nil, 13, true, 0.4, 0.9) == "run", "kept")
			assert(choose(false, nil, nil, 11.9, true, 0.4, 0.9) == nil, "dropped")
		end,
	},
	{
		name = "enemy wolf: run phase follows distance with a rate cap; the death lift fades with the topple",
		run = function(s)
			local m = s.choice
			local run = s.clips.CLIPS.Wolf.run
			assert(near(m.RunTime(0, 16, 0.1, run.duration, run.travel), 0.1), "one loop per 8 studs")
			assert(near(m.RunTime(0, 100, 0.1, run.duration, run.travel), 0.2), "capped at 2")
			assert(near(m.RunTime(0.45, 16, 0.1, run.duration, run.travel), 0.05), "wraps")
			assert(m.LiftWeight(0) == 1 and m.LiftWeight(0.4) == 0 and m.LiftWeight(9) == 0, "ends")
			assert(near(m.LiftWeight(0.2), 0.75), "eases in like the roll")
			assert(s.clips.DEATH_HOLD.Wolf < s.clips.CLIPS.Wolf.death.duration, "hold inside the clip")
		end,
	},
	{
		name = "enemy wolf: the client gates on Parts and EnemyType and falls back without the modules",
		run = function(s)
			local client = s.read(CLIENT)
			local function has(text: string)
				assert(string.find(client, text, 1, true), "missing: " .. text)
			end
			has('state.style == RIG_PARTS and state.model:GetAttribute("EnemyType") == "Wolf"')
			has("choice.Choose(")
			has("dead and state.style ~= RIG_BODY and not isWolf(state)")
			assert(not string.find(client, "if not manifestModule then return", 1, true), "no early return")
		end,
	},
	{
		name = "enemy wolf: the hit reaction is latched before the wolf return and added to Root and Neck",
		run = function(s)
			local client = s.read(CLIENT)
			local from = string.find(client, "local function stepParts(", 1, true) :: number
			local parts = string.sub(client, from, string.find(client, "\nend\n", from, true) :: number)
			local latch = string.find(parts, "latchReaction(state, root, now)", 1, true) :: number
			local wolfReturn = string.find(parts, "stepWolf(", 1, true) :: number
			assert(latch < wolfReturn, "latched before the wolf early return")
			assert(select(2, string.gsub(parts, "latchReaction%(", "")) == 1, "latched once")
			local at = string.find(client, "local function stepWolf(", 1, true) :: number
			local wolfBody = string.sub(client, at, string.find(client, "\nend\n", at, true) :: number)
			assert(
				string.find(wolfBody, "HitImpulse.sample(state.impulse, now)", 1, true),
				"sampled in stepWolf"
			)
			assert(string.find(wolfBody, 'joint == "Neck"', 1, true), "Neck written every frame")
			assert(string.find(wolfBody, "flinching = false", 1, true), "no flinch for a corpse")
			assert(
				select(2, string.gsub(client, 'GetAttribute%("AttackStamp"%)', "")) == 1,
				"AttackStamp read once"
			)
		end,
	},
}

return cases
