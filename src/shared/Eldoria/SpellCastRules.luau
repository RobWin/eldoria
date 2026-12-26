--!strict
-- Pure rules of the Studio-only spell cast preview (docs/CASTING-ANIMATION.md, "Cast preview"): remote names, keys, how
-- each spell is aimed, what the server accepts and what a client accepts from the server. VISUAL ONLY: no damage, mana,
-- item use or real cooldown; MIN_INTERVAL is a flood limit, not game balance (ADR-0009 stays open).
-- No services. Vector3 values come from the caller; only their fields and operators are used.

local SpellCatalog = require(script.Parent.SpellCatalog)

local SpellCastRules = {}

-- ReplicatedStorage folder of its own: the Port destroys unknown remotes in SurvivorCoreRemotes.
SpellCastRules.FOLDER = "EldoriaSpellCast"
SpellCastRules.CAST_REMOTE = "Cast" -- client -> server: (spellId, aimPoint)
SpellCastRules.SHOWN_REMOTE = "Shown" -- server -> client: { userId, spellId, aim, seed }

SpellCastRules.CAST_KEY = "Q" -- Enum.KeyCode names
SpellCastRules.NEXT_KEY = "T"
SpellCastRules.NAME_SECONDS = 1.5 -- how long the name of the selected spell is shown

-- Items that cast.
SpellCastRules.STAFFS = table.freeze({
	ElderStaff = true,
	StaffElfMoonwood = true,
	StaffHumanArchmage = true,
}) :: { [string]: boolean }
SpellCastRules.MIN_INTERVAL = 1.5 -- seconds between accepted casts of a player
SpellCastRules.CLIENT_INTERVAL = 1.6 -- the client waits a little longer, so network jitter does not lose a cast
SpellCastRules.RANGE_SLACK = 10 -- studs a moving caster may be ahead of the server's position
SpellCastRules.GROUND_RANGE = 60 -- spells without a catalogue range that are placed on the ground
SpellCastRules.SELF_RANGE = 5 -- spells on the caster: the client sends its own position
SpellCastRules.MAX_SEED = 2 ^ 31 - 1

local MAX_COORDINATE = 1e6

-- "point": what the screen centre hits. "ground": the ground under that point. "self": the caster.
SpellCastRules.AIM = table.freeze({
	ember_lance = "point",
	storm_thread = "point",
	shard_rain = "ground",
	moon_crescent = "point",
	thorn_grasp = "ground",
	prism_ward = "self",
	rime_ring = "ground",
	bark_mantle = "self",
	leaf_wall = "ground",
	light_thread = "point",
	dew_blessing = "self",
	silver_pool = "ground",
	grove_bloom = "self",
}) :: { [string]: string }

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function SpellCastRules.isStaff(itemId: any): boolean
	return type(itemId) == "string" and SpellCastRules.STAFFS[itemId] == true
end

function SpellCastRules.isPoint(value: any): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end
	for _, number in ipairs({ value.X, value.Y, value.Z }) do
		if not finite(number) or math.abs(number) >= MAX_COORDINATE then
			return false
		end
	end
	return true
end

-- Greatest distance from the caster to the aim point; nil for an unknown spell.
function SpellCastRules.range(spellId: any): number?
	local spell = if type(spellId) == "string" then SpellCatalog.spells[spellId] else nil
	if spell == nil then
		return nil
	end
	local mode = SpellCastRules.AIM[spellId]
	if mode == "self" then
		return SpellCastRules.SELF_RANGE
	elseif mode == "ground" then
		return SpellCastRules.GROUND_RANGE
	end
	return spell.params.maxRange or spell.params.reach
end

-- `aim` pulled back onto the line from `origin` when it is farther than `range`.
function SpellCastRules.clampAim(origin: any, aim: any, range: number): any
	local offset = aim - origin
	local distance = offset.Magnitude
	return if distance > range then origin + offset * (range / distance) else aim
end

function SpellCastRules.nextSpell(spellId: string): string
	local index = table.find(SpellCatalog.IDS, spellId) or 0
	return SpellCatalog.IDS[index % #SpellCatalog.IDS + 1]
end

-- "ember_lance" -> "Ember Lance". Preview label only; the real spells get their names from the UI texts.
function SpellCastRules.displayName(spellId: string): string
	local words = {}
	for word in string.gmatch(spellId, "[^_]+") do
		table.insert(words, string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2))
	end
	return table.concat(words, " ")
end

-- EldoriaBlocking / EldoriaActionLockUntil of a character: raised shield, roll, guard break.
function SpellCastRules.isLocked(blocking: any, lockUntil: any, serverTime: number): boolean
	return blocking == true or (type(lockUntil) == "number" and serverTime < lockUntil)
end

export type Facts = {
	spellId: any, -- from the client
	aim: any, -- from the client
	origin: any, -- server position of the caster's root, nil without a character
	alive: boolean,
	loaded: boolean,
	itemId: any, -- _ItemId of the held Tool
	blocking: any,
	lockUntil: any,
	serverTime: number,
}

-- nil = accepted (the caller then takes the rate limit), else the reason of the refusal.
function SpellCastRules.refusal(facts: Facts): string?
	local range = SpellCastRules.range(facts.spellId)
	if range == nil then
		return "unknown_spell"
	end
	if not SpellCastRules.isPoint(facts.aim) then
		return "bad_aim"
	end
	if not facts.loaded then
		return "not_loaded"
	end
	if not facts.alive or not SpellCastRules.isPoint(facts.origin) then
		return "dead"
	end
	if not SpellCastRules.isStaff(facts.itemId) then
		return "no_staff"
	end
	if SpellCastRules.isLocked(facts.blocking, facts.lockUntil, facts.serverTime) then
		return "locked"
	end
	if (facts.aim - facts.origin).Magnitude > range + SpellCastRules.RANGE_SLACK then
		return "out_of_range"
	end
	return nil
end

-- Client side check of a broadcast.
function SpellCastRules.isShown(message: any): boolean
	return type(message) == "table"
		and finite(message.userId)
		and SpellCastRules.range(message.spellId) ~= nil
		and SpellCastRules.isPoint(message.aim)
		and finite(message.seed)
		and message.seed % 1 == 0
		and message.seed >= 0
		and message.seed <= SpellCastRules.MAX_SEED
end

return table.freeze(SpellCastRules)
