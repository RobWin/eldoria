--!strict
-- Visual catalogue of the 13 spell effects of SpellFxSpells (pure data plus validation, no requires, no engine
-- globals, loadable under Lune). VISUAL ONLY: no damage, mana, cooldown, targeting rule or remote lives here and the
-- server never reads it; the real spells belong to issue #34 / FR-134. There are no display names: the UI owns text.
-- A spell has a stable English id, a class group, a category, an element of SpellFxDefs.elements, phases with timings
-- (one phase may be flexible and takes the rest of `duration`), numeric parameters and a budget kind and cost.
-- See docs/FX-KIT.md (section "Spell set").

export type Phase = { name: string, seconds: number? } -- seconds nil = the flexible phase
export type Spell = {
	id: string,
	group: string, -- "mage" | "druid"
	category: string, -- "attack" | "defence" | "heal"
	element: string,
	duration: number, -- hard upper bound of the whole effect in seconds
	phases: { Phase },
	params: { [string]: number },
	budget: { kind: string, cost: number },
}

local SpellCatalog = {}

SpellCatalog.GROUPS = table.freeze({ "mage", "druid" })
SpellCatalog.CATEGORIES = table.freeze({ "attack", "defence", "heal" })
SpellCatalog.BUDGET_KINDS = table.freeze({ "projectile", "beam", "area", "shield", "pool", "support" })

-- Bounds shared by every spell. Per owner at most `maxPerOwner` effects and `maxTotalCost` cost points in total.
SpellCatalog.limits = {
	maxPerOwner = 4,
	maxTotalCost = 24,
	particlesPerCost = 62, -- active particle upper bound per cost point (rate * longest life + bursts); ember_lance 8 * 62 = 496
	maxDuration = 20, -- no spell may outlast this
	fade = 2.4, -- seconds particles and lights may linger after the last visible part is gone (>= longest particle life)
	maxDistance = 130, -- not created beyond this camera distance
	hysteresis = 15, -- a running effect stays visible until maxDistance + hysteresis
	maxPoints = 5, -- storm_thread: path points
	maxTargets = 5, -- grove_bloom: allies
	minLength = 2, -- beam spells: shortest useful span in studs
}

local function phase(name: string, seconds: number?): Phase
	return { name = name, seconds = seconds }
end

local function spell(
	id: string,
	group: string,
	category: string,
	element: string,
	duration: number,
	phases: { Phase },
	params: { [string]: number },
	budgetKind: string,
	cost: number
): Spell
	return {
		id = id,
		group = group,
		category = category,
		element = element,
		duration = duration,
		phases = phases,
		params = params,
		budget = { kind = budgetKind, cost = cost },
	}
end

-- Stable order of the 13 ids (never reorder or rename: ids are the interface).
SpellCatalog.IDS = table.freeze({
	"ember_lance",
	"storm_thread",
	"shard_rain",
	"moon_crescent",
	"thorn_grasp",
	"prism_ward",
	"rime_ring",
	"bark_mantle",
	"leaf_wall",
	"light_thread",
	"dew_blessing",
	"silver_pool",
	"grove_bloom",
})

SpellCatalog.spells = {
	-- Heavy fire lance: 0.55 s cast with rune rings, fast flight (80 studs/s), 2.8 s burst (fire, smoke, debris, shake).
	ember_lance = spell(
		"ember_lance",
		"mage",
		"attack",
		"fire",
		5.5,
		{ phase("windup", 0.55), phase("flight"), phase("burst", 2.8) },
		{ speed = 80, maxRange = 120, minFlight = 0.15, length = 8, width = 0.9 },
		"projectile",
		8 -- three lances fill the budget (24)
	),
	-- Storm beam: 0.3 s charge at the caster's tip, then jagged bolts hopping across the given points, re-jittered several
	-- times a second, with forks, crackle and a flash at every hop.
	storm_thread = spell(
		"storm_thread",
		"mage",
		"attack",
		"storm",
		2.3,
		{ phase("charge", 0.3), phase("strike", 0.12), phase("hold"), phase("fade", 0.35) },
		{ segmentsPerLeg = 4, amplitude = 0.9, interval = 0.07, width = 0.6, nodeSize = 0.5, reach = 120 },
		"beam",
		4
	),
	-- Ground telegraph, then ice shards fall one after another with small impacts.
	shard_rain = spell(
		"shard_rain",
		"mage",
		"attack",
		"frost",
		3.4,
		{ phase("telegraph", 0.9), phase("fall", 1.7), phase("melt", 0.7) },
		{ radius = 7, minRadius = 3, maxRadius = 14, shards = 14, height = 24, fallTime = 0.35, length = 2.4 },
		"area",
		5
	),
	-- Crescent-shaped silver projectile flying convex edge first; `spin` is unused (the visual does not rotate).
	moon_crescent = spell(
		"moon_crescent",
		"druid",
		"attack",
		"moon",
		5,
		{ phase("windup", 0.3), phase("flight"), phase("burst", 0.7) },
		{
			speed = 52,
			maxRange = 130,
			minFlight = 0.1,
			radius = 1.5,
			arcDegrees = 210,
			blocks = 7,
			spin = 2.2,
		},
		"projectile",
		3
	),
	-- Thorned vines erupting around a point, holding, then retreating.
	thorn_grasp = spell(
		"thorn_grasp",
		"druid",
		"attack",
		"nature",
		5,
		{ phase("erupt", 0.7), phase("hold"), phase("retreat", 0.8) },
		{ radius = 5, minRadius = 2, maxRadius = 12, vines = 6, height = 4.5 },
		"area",
		5
	),
	-- Orbiting faceted panes around a target; hit() flashes them; the panes break away at the end.
	prism_ward = spell(
		"prism_ward",
		"mage",
		"defence",
		"arcane",
		10,
		{ phase("form", 0.6), phase("hold"), phase("break", 0.85) },
		{ radius = 3.2, minRadius = 2, maxRadius = 6, panes = 6, speed = 0.9 },
		"shield",
		4
	),
	-- Expanding ground ring with frost spikes on the rim.
	rime_ring = spell(
		"rime_ring",
		"mage",
		"defence",
		"frost",
		8,
		{ phase("expand", 0.7), phase("hold"), phase("fade", 0.9) },
		{ radius = 7, minRadius = 3, maxRadius = 16, spikes = 12 },
		"area",
		4
	),
	-- Bark plates around the body; hit() jolts them; they fall away at the end.
	bark_mantle = spell(
		"bark_mantle",
		"druid",
		"defence",
		"nature",
		10,
		{ phase("grow", 0.7), phase("hold"), phase("break", 0.95) },
		{ radius = 2.6, minRadius = 1.8, maxRadius = 5, plates = 5, speed = 0.55 },
		"shield",
		4
	),
	-- Swirling wall of thin leaf-like parts (no leaf sprite exists) around a point.
	leaf_wall = spell(
		"leaf_wall",
		"druid",
		"defence",
		"nature",
		9,
		{ phase("rise", 0.9), phase("hold"), phase("fade", 0.9) },
		{ radius = 4.5, minRadius = 2.5, maxRadius = 12, height = 7, leaves = 28, speed = 1.3 },
		"area",
		5
	),
	-- Soft beam from the caster to an ally.
	light_thread = spell(
		"light_thread",
		"mage",
		"heal",
		"arcane",
		6,
		{ phase("connect", 0.4), phase("hold"), phase("release", 0.5) },
		{ maxRange = 55, width = 0.4, motes = 4 },
		"beam",
		3
	),
	-- Green droplets rising on a target over time.
	dew_blessing = spell(
		"dew_blessing",
		"druid",
		"heal",
		"nature",
		7,
		{ phase("begin", 0.5), phase("hold"), phase("end", 0.9) },
		{ radius = 1.7, height = 5, drops = 10, life = 1.7 },
		"support",
		3
	),
	-- Healing pool on the ground with ripples.
	silver_pool = spell(
		"silver_pool",
		"druid",
		"heal",
		"moon",
		12,
		{ phase("fill", 0.9), phase("hold"), phase("drain", 1.2) },
		{ radius = 6, minRadius = 2.5, maxRadius = 14, ripplePeriod = 1.8 },
		"pool",
		4
	),
	-- Bloom ring plus motes on several allies.
	grove_bloom = spell(
		"grove_bloom",
		"druid",
		"heal",
		"nature",
		6,
		{ phase("open", 0.8), phase("hold"), phase("close", 0.9) },
		{ radius = 2.6, petals = 6, motes = 3 },
		"support",
		5
	),
}

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Returns a list of problems (empty when valid). `elements` is a table keyed by element name (SpellFxDefs.elements);
-- `catalog` defaults to this module so a test can validate a clone.
function SpellCatalog.validate(elements: any, catalog: any?): { string }
	local c: any = catalog or SpellCatalog
	local problems: { string } = {}
	local limits = c.limits
	if type(limits) ~= "table" then
		return { "limits missing" }
	end
	for _, field in ipairs({
		"maxPerOwner",
		"maxTotalCost",
		"maxDuration",
		"fade",
		"maxDistance",
		"hysteresis",
	}) do
		if not finite(limits[field]) or limits[field] <= 0 then
			table.insert(problems, "limits." .. field .. " must be a finite number > 0")
		end
	end
	for _, field in ipairs({ "maxPoints", "maxTargets", "minLength" }) do
		if not finite(limits[field]) or limits[field] < 1 then
			table.insert(problems, "limits." .. field .. " must be a finite number >= 1")
		end
	end
	local seen: { [string]: boolean } = {}
	for _, id in ipairs(c.IDS) do
		if seen[id] then
			table.insert(problems, id .. ": listed twice")
		end
		seen[id] = true
		local s = c.spells[id]
		if type(s) ~= "table" then
			table.insert(problems, id .. ": missing")
			continue
		end
		if s.id ~= id or string.match(id, "^[a-z][a-z_]*$") == nil then
			table.insert(problems, id .. ": id must match its key and be lower_snake_case English")
		end
		if not table.find(c.GROUPS, s.group) then
			table.insert(problems, id .. ": unknown group")
		end
		if not table.find(c.CATEGORIES, s.category) then
			table.insert(problems, id .. ": unknown category")
		end
		if type(s.element) ~= "string" or type(elements) ~= "table" or elements[s.element] == nil then
			table.insert(problems, id .. ": unknown element")
		end
		if not finite(s.duration) or s.duration <= 0 or s.duration > limits.maxDuration then
			table.insert(problems, id .. ": duration must be in (0, limits.maxDuration]")
		end
		local fixed, flexible = 0, 0
		if type(s.phases) ~= "table" or #s.phases == 0 then
			table.insert(problems, id .. ": phases missing")
		else
			local names: { [string]: boolean } = {}
			for _, p in ipairs(s.phases) do
				if type(p.name) ~= "string" or names[p.name] then
					table.insert(problems, id .. ": phase names must be unique strings")
				else
					names[p.name] = true
				end
				if p.seconds == nil then
					flexible += 1
				elseif not finite(p.seconds) or p.seconds <= 0 then
					table.insert(problems, id .. ": phase " .. tostring(p.name) .. " seconds must be > 0")
				else
					fixed += p.seconds
				end
			end
			if flexible > 1 then
				table.insert(problems, id .. ": at most one flexible phase")
			end
		end
		local params = s.params
		if type(params) ~= "table" then
			table.insert(problems, id .. ": params missing")
		else
			for key, value in pairs(params) do
				if not finite(value) then
					table.insert(problems, id .. ": params." .. tostring(key) .. " must be finite")
				end
			end
			if finite(params.speed) and finite(params.maxRange) and params.speed > 0 then
				fixed += params.maxRange / params.speed -- the flexible flight phase at its longest
			end
			if params.minRadius ~= nil and params.maxRadius ~= nil and params.radius ~= nil then
				if params.minRadius > params.radius or params.radius > params.maxRadius then
					table.insert(problems, id .. ": radius must lie inside minRadius..maxRadius")
				end
			end
		end
		if finite(s.duration) and fixed > s.duration + 1e-9 then
			table.insert(problems, id .. ": phases (with the longest flight) exceed duration")
		end
		local budget = s.budget
		if
			type(budget) ~= "table"
			or not table.find(c.BUDGET_KINDS, budget.kind)
			or not finite(budget.cost)
			or budget.cost < 1
			or budget.cost > limits.maxTotalCost
		then
			table.insert(problems, id .. ": budget needs a known kind and a cost in 1..maxTotalCost")
		end
	end
	for id in pairs(c.spells) do
		if not table.find(c.IDS, id) then
			table.insert(problems, tostring(id) .. ": in spells but not in IDS")
		end
	end
	return problems
end

return SpellCatalog
