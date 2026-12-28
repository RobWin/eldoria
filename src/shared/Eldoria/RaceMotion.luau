--!strict
--[[
	Eldoria - RaceMotion: pure per-race locomotion/presentation tuning data.

	Scope: data only (no Instances, no side effects, no gameplay stats, NO jump multiplier: JumpMult lives
	in RaceData and is applied server-side through the Humanoid attribute EldoriaJumpMult). Client scripts
	consume only the combat follow-through fields so far; the other consumers (runtime joint offsets, PR3
	uploaded animations) come later. See docs/RACE-MOTION.md.

	Field groups, each marked with the PR that would consume it:
	  idle   - runtime (PR2): upper-body joint offsets on top of the Animator pose.
	  walk   - runtime (PR2): playback speed / amplitude multipliers and torso lean.
	  run    - runtime (PR2): same as walk.
	  land   - runtime (PR2): landing crouch depth and recovery time. Upper body only (no Root/leg offsets).
	  combat - follow*Deg: runtime (PR2b, used by EldoriaRaceGuard.client through swingOffset): extra UpperTorso turn in
	           the follow-through of a swing. followLeanDeg positive = forward; followTwistDeg positive = further the
	           way the swing went. swingAmplitudeMult: scale of the weapon arm sweep (MeleePoseDriver.sweep, one-handed plain clips, clamped 0.85 - 1.15). Cooldown/damage stay server rules.
	  tags   - upload (PR3): free labels for picking an uploaded animation set per race.

	PROVENANCE. Sourced facts (what the design intent is built on):
	  - The Fellowship of the Ring production notes describe distinct stunt-fighting styles per race.
	  - Tolkien Gateway: elves are light of foot, dwarves are stout and hardy.
	  - Roblox DevForum (community-sourced, not official): the default Animate script scales playback
	    speed with walkSpeed / 16.
	  Everything else, in particular every NUMBER below, is own synthesis: tuning guesses that are
	  unverified in Studio and not derived from measurements. Treat them as starting values.

	Units: *Mult fields are dimensionless multipliers (1 = the neutral Human value); *Deg are degrees
	(positive = forward lean); recoverTime is seconds.
]]

export type Idle = { spineLeanDeg: number, stanceWidth: number, armHang: number }
export type Walk = {
	cadenceMult: number,
	strideMult: number,
	bobMult: number,
	armSwingMult: number,
	leanDeg: number,
}
export type Run = { cadenceMult: number, bobMult: number, armSwingMult: number, leanDeg: number }
export type Land = { crouchDepth: number, recoverTime: number }
export type Combat = { swingAmplitudeMult: number, followLeanDeg: number, followTwistDeg: number }
export type Profile = {
	id: string,
	idle: Idle,
	walk: Walk,
	run: Run,
	land: Land,
	combat: Combat,
	tags: { string },
}

local RaceMotion = {}

-- Keys are exactly the RaceData.Races keys.
RaceMotion.RACE_IDS = { "Human", "Elf", "Dwarf", "Orc" }
RaceMotion.FALLBACK_RACE = "Human"

RaceMotion.profiles = {
	Human = {
		id = "Human",
		idle = { spineLeanDeg = 0, stanceWidth = 1.0, armHang = 1.0 },
		walk = { cadenceMult = 1.0, strideMult = 1.0, bobMult = 1.0, armSwingMult = 1.0, leanDeg = 0 },
		run = { cadenceMult = 1.0, bobMult = 1.0, armSwingMult = 1.0, leanDeg = 15 },
		land = { crouchDepth = 1.0, recoverTime = 0.2 },
		combat = { swingAmplitudeMult = 1.0, followLeanDeg = 0, followTwistDeg = 0 },
		tags = { "balanced" },
	},
	Elf = {
		id = "Elf",
		idle = { spineLeanDeg = 0, stanceWidth = 0.9, armHang = 1.0 },
		walk = { cadenceMult = 0.9, strideMult = 1.1, bobMult = 0.5, armSwingMult = 0.6, leanDeg = 2 },
		run = { cadenceMult = 1.0, bobMult = 0.6, armSwingMult = 0.7, leanDeg = 12 },
		land = { crouchDepth = 0.3, recoverTime = 0.15 },
		combat = { swingAmplitudeMult = 1.03, followLeanDeg = -8, followTwistDeg = 8 },
		tags = { "upright", "light" },
	},
	Dwarf = {
		id = "Dwarf",
		idle = { spineLeanDeg = 0, stanceWidth = 1.4, armHang = 1.0 },
		walk = { cadenceMult = 1.15, strideMult = 0.8, bobMult = 1.2, armSwingMult = 1.3, leanDeg = -2 },
		run = { cadenceMult = 1.3, bobMult = 1.3, armSwingMult = 1.3, leanDeg = 10 },
		land = { crouchDepth = 1.2, recoverTime = 0.3 },
		combat = { swingAmplitudeMult = 0.995, followLeanDeg = 7, followTwistDeg = -5 },
		tags = { "stout", "heavy" },
	},
	Orc = {
		id = "Orc",
		idle = { spineLeanDeg = 12, stanceWidth = 1.15, armHang = 1.4 },
		walk = { cadenceMult = 0.95, strideMult = 1.0, bobMult = 1.2, armSwingMult = 1.4, leanDeg = 9 },
		run = { cadenceMult = 0.95, bobMult = 1.1, armSwingMult = 1.4, leanDeg = 20 },
		land = { crouchDepth = 1.5, recoverTime = 0.4 },
		combat = { swingAmplitudeMult = 1.12, followLeanDeg = 9, followTwistDeg = 11 },
		tags = { "hunched", "brutal" },
	},
} :: { [string]: Profile }

-- Inclusive { min, max } per numeric field, by group.
RaceMotion.BOUNDS = {
	idle = { spineLeanDeg = { -20, 30 }, stanceWidth = { 0.5, 2 }, armHang = { 0.5, 2 } },
	walk = {
		cadenceMult = { 0.5, 2 },
		strideMult = { 0.5, 2 },
		bobMult = { 0, 2 },
		armSwingMult = { 0, 2 },
		leanDeg = { -10, 30 },
	},
	run = { cadenceMult = { 0.5, 2 }, bobMult = { 0, 2 }, armSwingMult = { 0, 2 }, leanDeg = { -10, 40 } },
	land = { crouchDepth = { 0, 2 }, recoverTime = { 0.05, 1 } },
	combat = {
		swingAmplitudeMult = { 0.5, 1.5 },
		followLeanDeg = { -12, 12 },
		followTwistDeg = { -15, 15 },
	},
} :: { [string]: { [string]: { number } } }

local GROUPS = { "idle", "walk", "run", "land", "combat" }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function groupProblems(raceId: string, profile: any, group: string, out: { string })
	local data = profile[group]
	local bounds = RaceMotion.BOUNDS[group]
	if type(data) ~= "table" then
		table.insert(out, "missing-group:" .. raceId .. "." .. group)
		return
	end
	for field, range in pairs(bounds) do
		local value = data[field]
		local path = raceId .. "." .. group .. "." .. field
		if not isFinite(value) then
			table.insert(out, "invalid:" .. path)
		elseif value < range[1] or value > range[2] then
			table.insert(out, "out-of-range:" .. path)
		end
	end
	for field in pairs(data) do
		if bounds[field] == nil then
			table.insert(out, "unknown-field:" .. raceId .. "." .. group .. "." .. tostring(field))
		end
	end
end

-- Validates a profiles table (default: the shipped one). Returns a sorted list of problems, empty = valid:
-- all RACE_IDS present, no unknown race, id == key, every group present, finite numbers inside BOUNDS,
-- no unknown fields, tags a non-empty list of lowercase identifier strings. Pure.
function RaceMotion.validate(profiles: any?): { string }
	local source: any = if profiles == nil then RaceMotion.profiles else profiles
	local out: { string } = {}
	if type(source) ~= "table" then
		return { "not-a-table" }
	end
	local known: { [string]: boolean } = {}
	for _, raceId in ipairs(RaceMotion.RACE_IDS) do
		known[raceId] = true
		if type(source[raceId]) ~= "table" then
			table.insert(out, "missing-race:" .. raceId)
		end
	end
	for key, profile in pairs(source) do
		local raceId = tostring(key)
		if not known[raceId] then
			table.insert(out, "unknown-race:" .. raceId)
		elseif type(profile) == "table" then
			if profile.id ~= raceId then
				table.insert(out, "id-mismatch:" .. raceId)
			end
			for _, group in ipairs(GROUPS) do
				groupProblems(raceId, profile, group, out)
			end
			local tags = profile.tags
			if type(tags) ~= "table" or #tags == 0 then
				table.insert(out, "invalid-tags:" .. raceId)
			else
				for _, tag in ipairs(tags) do
					if type(tag) ~= "string" or not string.match(tag, "^[a-z][a-z0-9_]*$") then
						table.insert(out, "invalid-tag:" .. raceId)
					end
				end
			end
			for field in pairs(profile) do
				if field ~= "id" and field ~= "tags" and RaceMotion.BOUNDS[field] == nil then
					table.insert(out, "unknown-group:" .. raceId .. "." .. tostring(field))
				end
			end
		end
	end
	table.sort(out)
	return out
end

-- Profile for a RaceId string; nil, non-strings and unknown races fall back to Human. Pure.
function RaceMotion.getProfile(raceId: any): Profile
	if type(raceId) == "string" then
		local profile = RaceMotion.profiles[raceId]
		if profile ~= nil then
			return profile
		end
	end
	return RaceMotion.profiles[RaceMotion.FALLBACK_RACE]
end

-- Part of the follow-through that shows, reversed, as anticipation in the wind-up (which lasts only 0.06 - 0.09 s).
RaceMotion.WINDUP_SHARE = -0.3

-- Smooth bump: 0 at both ends and outside, 1 in the middle; flat at the ends.
local function bump(t: number, from: number, to: number): number
	if not (t > from and t < to) then
		return 0
	end
	return math.sin(math.pi * (t - from) / (to - from)) ^ 2
end

-- Extra UpperTorso turn of a race `elapsed` seconds into a swing: lean (positive forward) and twist (positive left), in
-- degrees. side: MeleePoseDriver.swingSide. Exactly 0 at the start, from TrailOn to TrailOff (the strike keeps the tuned
-- path) and at End. Pure.
function RaceMotion.swingOffset(
	raceId: any,
	markers: { TrailOn: number, TrailOff: number, End: number },
	elapsed: number,
	side: number
): (number, number)
	local combat = RaceMotion.getProfile(raceId).combat
	local share = bump(elapsed, markers.TrailOff, markers.End)
		+ RaceMotion.WINDUP_SHARE * bump(elapsed, 0, markers.TrailOn)
	return combat.followLeanDeg * share, combat.followTwistDeg * share * side
end

return RaceMotion
