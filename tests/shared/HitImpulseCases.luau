--!strict
-- Unit tests for the pure hit impulse (HitImpulse), its place in CreatureMotion and source guards for the client.
-- Subject: { impulse = HitImpulse, motion = CreatureMotion, read }. Not verified in Studio.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"
local DT = 1 / 60

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

-- A reaction from the front of an enemy that looks along -Z, unless the direction is given.
local function reaction(sequence: number, kind: string, dirX: number?, dirZ: number?, stamp: number?): any
	return {
		sequence = sequence,
		kind = kind,
		dirX = dirX or 0,
		dirZ = dirZ or 1,
		stamp = stamp or 100,
		seconds = 0.25,
	}
end

local function start(s: any, r: any): any
	local state = s.impulse.newState()
	assert(s.impulse.observe(state, r, 0, -1, 100), "starts")
	return state
end

local function copy(a: any): any
	return { x = a.x, y = a.y, z = a.z }
end

local cases: { Case } = {
	{
		name = "leans away from the blow, side hits twist, relative to the facing",
		run = function(s)
			local front = start(s, reaction(1, "flinch"))
			local torso, head = s.impulse.sample(front, 100.08)
			assert(torso.x > 5 and near(torso.y, 0) and near(torso.z, 0), "from the front: back")
			assert(head.x > 0 and head.x < torso.x, "head follows")
			local back = start(s, reaction(1, "flinch", 0, -1))
			assert(s.impulse.sample(back, 100.08).x < -5, "from behind: forwards")
			-- pushed towards +X, the right of an enemy looking along -Z
			local side = start(s, reaction(1, "flinch", 1, 0))
			local t = s.impulse.sample(side, 100.08)
			assert(near(t.x, 0) and t.y < -3 and t.z < -3, "lean and twist to the right")
			-- the same world blow on an enemy that looks along +X comes from behind
			local turned = s.impulse.newState()
			assert(s.impulse.observe(turned, reaction(1, "flinch", 1, 0), 1, 0, 100))
			assert(s.impulse.sample(turned, 100.08).x < -5, "facing counts")
			local unknown = start(s, reaction(1, "flinch", 0, 0))
			assert(s.impulse.sample(unknown, 100.08).x > 5, "no direction: as from the front")
		end,
	},
	{
		name = "knockback is strongest; in and out within 0.3 to 0.7 s",
		run = function(s)
			local m = s.impulse
			local peak = {}
			for _, kind in ipairs({ "flinch", "heavy", "knockback", "guardbreak" }) do
				local seconds = m.SECONDS[kind]
				assert(seconds >= 0.3 and seconds <= 0.7, "length " .. kind)
				local state = start(s, reaction(1, kind))
				assert(near(m.sample(state, 100).x, 0), "starts at rest")
				peak[kind] = m.sample(state, 100 + m.EASE_IN).x
				local late = m.sample(state, 100 + seconds - 0.05).x
				assert(late > 0 and late < peak[kind] / 4, "eases out " .. kind)
				local torso, _, active = m.sample(state, 100 + seconds + 0.001)
				assert(not active and torso.x == 0, "over " .. kind)
			end
			assert(peak.knockback > peak.guardbreak and peak.knockback > peak.heavy, "knockback strongest")
			assert(peak.heavy > peak.flinch and peak.knockback < 30, "bounded, still standing")
		end,
	},
	{
		name = "time runs from the first sight; stale, seen and unknown reactions do nothing",
		run = function(s)
			local m = s.impulse
			local state = m.newState()
			-- the client sees it 0.4 s after the hit: the impulse still begins at rest
			assert(m.observe(state, reaction(1, "flinch"), 0, -1, 100.4))
			assert(near(m.sample(state, 100.4).x, 0) and m.sample(state, 100.48).x > 5, "from first sight")
			assert(not m.observe(state, reaction(1, "flinch"), 0, -1, 100.5), "same sequence")
			local old = m.newState()
			assert(not m.observe(old, reaction(1, "flinch"), 0, -1, 100 + m.STALE_SECONDS + 0.1), "stale")
			assert(not select(3, m.sample(old, 101.2)), "nothing shown")
			assert(not m.observe(old, nil, 0, -1, 100), "no reaction")
			assert(not m.observe(old, reaction(2, "nope"), 0, -1, 100), "unknown kind")
		end,
	},
	{
		name = "a new sequence starts from what is shown, never from 0",
		run = function(s)
			local m = s.impulse
			local state = start(s, reaction(1, "knockback"))
			local shown = copy(m.sample(state, 100.1))
			assert(m.observe(state, reaction(2, "flinch", 1, 0), 0, -1, 100.1))
			local first = m.sample(state, 100.1)
			assert(near(first.x, shown.x) and near(first.y, shown.y) and near(first.z, shown.z), "no snap")
			local after = m.sample(state, 100.1 + m.EASE_IN)
			assert(near(after.x, 0) and after.y < 0, "then the new one")
		end,
	},
	{
		name = "Body motion adds the offset and fades it with death",
		run = function(s)
			local motion = s.motion
			local function step(state: any, health: number, impulse: any): any
				local out = { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 }
				return motion.Step(state, "biped", DT, 0, health, nil, out, impulse)
			end
			local offset = { x = 10, y = -4, z = -3 }
			local plain = step(motion.NewState(0), 100, nil)
			local added = step(motion.NewState(0), 100, offset)
			assert(
				near(added.rx - plain.rx, 10) and near(added.ry, -4) and near(added.rz - plain.rz, -3),
				"added"
			)
			local dead = motion.NewState(0)
			for _ = 1, 90 do
				step(dead, 0, offset)
			end
			local a = step(dead, 0, offset)
			assert(near(a.ry, 0) and near(a.rz, 0) and near(a.rx, -88), "gone in the corpse")
		end,
	},
	{
		name = "one hit, one flinch: health before or after the reaction; spells keep theirs",
		run = function(s)
			local motion = s.motion
			local out = { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 }
			local function step(state: any, health: number)
				motion.Step(state, "biped", DT, 0, health, nil, out)
			end
			local first = motion.NewState(0)
			step(first, 100)
			step(first, 80)
			assert(first.hitEnergy > 0, "health flinch starts")
			motion.Reacted(first)
			step(first, 80)
			assert(first.hitEnergy == 0 and first.hitValue == 0, "health first: cleared")
			step(first, 70)
			assert(first.hitEnergy > 0, "the next spell hit flinches")
			local later = motion.NewState(0)
			step(later, 100)
			motion.Reacted(later)
			step(later, 100)
			step(later, 80)
			assert(later.hitEnergy == 0, "health later: skipped")
			step(later, 60)
			assert(later.hitEnergy > 0, "only one drop is skipped")
			local quiet = motion.NewState(0)
			step(quiet, 100)
			motion.Reacted(quiet)
			for _ = 1, 60 do
				step(quiet, 100)
			end
			step(quiet, 80)
			assert(quiet.hitEnergy > 0, "the skip runs out")
		end,
	},
	{
		name = "client adds the offset at the write, never into the kept pose",
		run = function(s)
			local client = s.read(CLIENT)
			local from = string.find(client, "local function stepParts(", 1, true) :: number
			local parts = string.sub(client, from, string.find(client, "\nend\n", from, true) :: number)
			local mixed = string.find(parts, "CreatureMoves.MixPose(", 1, true) :: number
			local added = string.find(parts, "HitImpulse.sample(", 1, true) :: number
			assert(mixed < added, "after the pose is mixed")
			assert(string.find(parts, "rotation *= CFrame.Angles(", 1, true), "added to the rotation")
			assert(not string.find(parts, "state.pose[joints[i]] =", 1, true), "pose untouched")
			assert(string.find(client, "CreatureMotion.Reacted(state.motion)", 1, true), "Body dedupe")
		end,
	},
}

return cases
