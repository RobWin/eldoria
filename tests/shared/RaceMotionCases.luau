--!strict
-- Tests for src/shared/Eldoria/RaceMotion.luau (pure per-race motion tuning data).
-- subject = { motion = RaceMotion, races = RaceData }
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

local function mutated(s: any, mutate: (any) -> ()): { string }
	local copy = deepCopy(s.motion.profiles)
	mutate(copy)
	return s.motion.validate(copy)
end

local cases: { Case } = {
	{
		name = "RaceMotion: shipped profiles validate",
		run = function(s)
			local problems = s.motion.validate()
			assert(#problems == 0, "shipped profiles invalid: " .. table.concat(problems, ", "))
		end,
	},
	{
		name = "RaceMotion: every RaceData race has a profile and the keys match exactly",
		run = function(s)
			local n = 0
			for raceId in pairs(s.races.Races) do
				n += 1
				local profile = s.motion.profiles[raceId]
				assert(profile ~= nil, raceId .. " has no motion profile")
				assert(profile.id == raceId, raceId .. " profile id mismatch")
			end
			assert(n == 4, "expected four races")
			local m = 0
			for raceId in pairs(s.motion.profiles) do
				m += 1
				assert(s.races.Races[raceId] ~= nil, "profile for unknown race " .. raceId)
			end
			assert(m == 4, "expected four profiles")
		end,
	},
	{
		name = "RaceMotion: getProfile falls back to Human for nil, unknown and non-string ids",
		run = function(s)
			local human = s.motion.profiles.Human
			assert(s.motion.getProfile(nil) == human, "nil")
			assert(s.motion.getProfile("Goblin") == human, "unknown")
			assert(s.motion.getProfile(5) == human, "number")
			assert(s.motion.getProfile("") == human, "empty")
			assert(s.motion.getProfile("Orc") == s.motion.profiles.Orc, "known race")
			assert(s.motion.getProfile("Elf").id == "Elf", "Elf id")
		end,
	},
	{
		name = "RaceMotion: validate rejects NaN, infinity, negative and out-of-range values",
		run = function(s)
			assert(
				has(
					mutated(s, function(p)
						p.Elf.walk.bobMult = 0 / 0
					end),
					"invalid:Elf.walk.bobMult"
				),
				"NaN"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Dwarf.run.cadenceMult = math.huge
					end),
					"invalid:Dwarf.run.cadenceMult"
				),
				"inf"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Orc.land.recoverTime = -0.1
					end),
					"out-of-range:Orc.land.recoverTime"
				),
				"negative recoverTime"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Human.combat.swingAmplitudeMult = 9
					end),
					"out-of-range:Human.combat.swingAmplitudeMult"
				),
				"too large"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Elf.walk.cadenceMult = "1"
					end),
					"invalid:Elf.walk.cadenceMult"
				),
				"non-number"
			)
		end,
	},
	{
		name = "RaceMotion: validate rejects a missing race, group, field, bad id, unknown entries and bad tags",
		run = function(s)
			assert(
				has(
					mutated(s, function(p)
						p.Orc = nil
					end),
					"missing-race:Orc"
				),
				"missing race"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Elf.land = nil
					end),
					"missing-group:Elf.land"
				),
				"missing group"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Elf.idle.armHang = nil
					end),
					"invalid:Elf.idle.armHang"
				),
				"missing field"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Dwarf.id = "Gnome"
					end),
					"id-mismatch:Dwarf"
				),
				"id mismatch"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Goblin = deepCopy(p.Human)
						p.Goblin.id = "Goblin"
					end),
					"unknown-race:Goblin"
				),
				"unknown race"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Human.run.jumpMult = 1.2
					end),
					"unknown-field:Human.run.jumpMult"
				),
				"no jump multiplier here"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Human.tags = {}
					end),
					"invalid-tags:Human"
				),
				"empty tags"
			)
			assert(
				has(
					mutated(s, function(p)
						p.Human.tags = { "Bad Tag" }
					end),
					"invalid-tag:Human"
				),
				"bad tag"
			)
			assert(s.motion.validate(5)[1] == "not-a-table", "non-table input")
		end,
	},
	{
		name = "RaceMotion: all shipped values are inside BOUNDS and Human is neutral",
		run = function(s)
			for raceId, profile in pairs(s.motion.profiles) do
				for group, bounds in pairs(s.motion.BOUNDS) do
					for field, range in pairs(bounds) do
						local v = profile[group][field]
						assert(v >= range[1] and v <= range[2], raceId .. "." .. group .. "." .. field)
					end
				end
			end
			local h = s.motion.profiles.Human
			assert(
				h.idle.spineLeanDeg == 0 and h.idle.stanceWidth == 1 and h.idle.armHang == 1,
				"idle neutral"
			)
			assert(h.walk.cadenceMult == 1 and h.walk.strideMult == 1 and h.walk.bobMult == 1, "walk neutral")
			assert(h.walk.armSwingMult == 1 and h.walk.leanDeg == 0, "walk neutral")
			assert(h.run.cadenceMult == 1 and h.run.bobMult == 1 and h.run.armSwingMult == 1, "run neutral")
			assert(h.run.leanDeg == 15, "human run lean 15")
			assert(h.land.crouchDepth == 1 and h.combat.swingAmplitudeMult == 1, "land/combat neutral")
		end,
	},
	{
		name = "RaceMotion: races differ in the documented directions",
		run = function(s)
			local p = s.motion.profiles
			assert(p.Elf.walk.bobMult < p.Human.walk.bobMult and p.Elf.walk.armSwingMult < 1, "elf light")
			assert(p.Elf.land.crouchDepth < p.Human.land.crouchDepth, "elf soft landing")
			assert(p.Dwarf.walk.cadenceMult > 1 and p.Dwarf.walk.strideMult < 1, "dwarf short quick steps")
			assert(p.Dwarf.walk.leanDeg < 0 and p.Dwarf.idle.stanceWidth > 1, "dwarf back lean, wide stance")
			assert(p.Orc.idle.spineLeanDeg == 12 and p.Orc.idle.armHang > 1, "orc hunched, long arms")
			assert(p.Orc.run.leanDeg > p.Human.run.leanDeg, "orc leans harder when running")
			assert(p.Orc.land.crouchDepth > p.Dwarf.land.crouchDepth, "orc heaviest landing")
			assert(
				p.Orc.combat.swingAmplitudeMult > 1 and p.Dwarf.combat.swingAmplitudeMult < 1,
				"swing amplitude"
			)
		end,
	},
}

return cases
