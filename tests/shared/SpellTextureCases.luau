--!strict
-- Tests for the shared spell texture foundation: SpellTextureDefs (19 own textures, flipbook keys), the optional trailing
-- parameters of SpellEmberDefs.emitterProblems and the validate functions of the Bolt/Ground/Ward/Heal/Staff defs, the
-- shared groundY rule (SpellFxLogic.groundHeight, SpellCastContexts) and the SpellFxKit helpers.
-- Subject: the ember subject of tests/run.luau plus { textures, logic, contexts }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function has(list: { string }, needle: string): boolean
	for _, item in ipairs(list) do
		if string.find(item, needle, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function deepClone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, item in pairs(value) do
		copy[key] = deepClone(item)
	end
	return copy
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "Spell textures: " .. name, run = run })
end

local function count(map: { [any]: any }): number
	local n = 0
	for _ in pairs(map) do
		n += 1
	end
	return n
end

add(
	"data: 19 unique rbxassetids, flipbooks and runes are subsets, no key clashes with the ember maps",
	function(s)
		local t = s.textures
		expect(count(t.textures) == 19, "19 textures")
		local seen: { [string]: boolean } = {}
		for key, id in pairs(t.textures) do
			expect(string.match(id, "^rbxassetid://%d+$") ~= nil, key .. " is an rbxassetid")
			expect(not seen[id], key .. " id is unique")
			seen[id] = true
			expect(string.sub(key, 1, 6) == "spell_", key .. " is a file stem")
		end
		expect(count(t.FLIPBOOK_KEYS) == 4, "four flipbooks")
		for key in pairs(t.FLIPBOOK_KEYS) do
			expect(t.textures[key] ~= nil, key .. " flipbook is a texture")
		end
		for key in pairs(t.RUNE_KEYS) do
			expect(t.textures[key] ~= nil and not t.FLIPBOOK_KEYS[key], key .. " rune is a single image")
		end
		expect(#t.ids() == 19, "ids() lists every id")
		local problems: { string } = {}
		s.ember.sharedProblems(t.textures, t.FLIPBOOK_KEYS, problems)
		expect(#problems == 0, "valid map: " .. tostring(problems[1]))
		for _, id in pairs(s.ember.ownTextures) do
			expect(not seen[id], "no id shared with the ember set")
		end
		expect(s.ember.ownTextures.runeTex == "rbxassetid://89916287911667", "ember rune v2")
	end
)

add("data: sharedProblems rejects clashes with both ember maps, bad ids and stray flipbook keys", function(s)
	local function check(shared: any, books: any): { string }
		local list: { string } = {}
		s.ember.sharedProblems(shared, books, list)
		return list
	end
	expect(has(check({ glow = "rbxassetid://1" }, {}), "built-in"), "clash with a built-in key")
	expect(has(check({ glowTex = "rbxassetid://1" }, {}), "ember own"), "clash with an ember own key")
	expect(has(check({ a = "rbxasset://x" }, {}), "rbxassetid"), "not an rbxassetid")
	expect(has(check({ a = "rbxassetid://1" }, { b = true }), "not a shared texture"), "stray flipbook key")
end)

add(
	"data: emitterProblems and every validate accept shared textures through optional trailing parameters",
	function(s)
		local t = s.textures
		local base = s.bolts.build("moon", s.defs.elements[s.catalog.spells.moon_crescent.element], s.ember)
		local function with(key: string): any
			local copy = deepClone(base)
			local item = copy.emitters[1]
			item.spec.texture = key
			item.spec.brightness = 1
			item.spec.rotation = { min = 0, max = 0 }
			if t.FLIPBOOK_KEYS[key] then
				item.spec.flipbook = { layout = "Grid4x4", mode = "Loop", framerate = { min = 8, max = 8 } }
			end
			return copy
		end
		for _, key in ipairs({ "spell_glow", "spell_arc_flipbook" }) do
			local ok = s.bolts.validate("moon", with(key), s.ember, 6, t.textures, t.FLIPBOOK_KEYS)
			expect(#ok == 0, key .. " valid with the shared map: " .. tostring(ok[1]))
			expect(
				has(s.bolts.validate("moon", with(key), s.ember, 6), "unknown texture"),
				key .. " unknown without it"
			)
		end
		-- a flipbook key still needs its flipbook, a single image must not have one
		local noBook = with("spell_arc_flipbook")
		noBook.emitters[1].spec.flipbook = nil
		expect(
			has(s.bolts.validate("moon", noBook, s.ember, 6, t.textures, t.FLIPBOOK_KEYS), "Grid4x4"),
			"flipbook needed"
		)
		local book = with("spell_glow")
		book.emitters[1].spec.flipbook =
			{ layout = "Grid4x4", mode = "Loop", framerate = { min = 8, max = 8 } }
		expect(
			has(s.bolts.validate("moon", book, s.ember, 6, t.textures, t.FLIPBOOK_KEYS), "single-image"),
			"no flipbook"
		)
		-- the other four defs pass the map on and skip the built-in allowlist re-check for shared keys
		local ground = s.ground.build("shard", s.defs.elements[s.catalog.spells.shard_rain.element], s.ember)
		ground.emitters[1].spec.texture, ground.emitters[1].spec.brightness = "spell_shard", 1
		ground.emitters[1].spec.rotation = { min = 0, max = 0 }
		local gp = s.ground.validate("shard", ground, s.ember, 8, 1, t.textures, t.FLIPBOOK_KEYS)
		expect(not has(gp, "texture"), "ground accepts a shared key: " .. tostring(gp[1]))
		local ward = s.wards.build("prism", s.defs.elements[s.catalog.spells.prism_ward.element], s.ember)
		ward.emitters[1].spec.texture, ward.emitters[1].spec.brightness = "spell_star", 1
		ward.emitters[1].spec.rotation = { min = 0, max = 0 }
		local wp = s.wards.validate("prism", ward, s.ember, 1, 1, t.textures, t.FLIPBOOK_KEYS)
		expect(not has(wp, "texture"), "ward accepts a shared key: " .. tostring(wp[1]))
		local heal = s.heals.build("pool", s.defs.elements[s.catalog.spells.silver_pool.element], s.ember)
		heal.emitters[1].spec.texture, heal.emitters[1].spec.brightness = "spell_droplet", 1
		heal.emitters[1].spec.rotation = { min = 0, max = 0 }
		local hp = s.heals.validate("pool", heal, s.ember, 1, t.textures, t.FLIPBOOK_KEYS)
		expect(not has(hp, "texture"), "heal accepts a shared key: " .. tostring(hp[1]))
		expect(
			#s.staff.validate(s.defs.elements, s.ember, t.textures, t.FLIPBOOK_KEYS) == 0,
			"staff valid with the map"
		)
		-- a clashing map is reported by every validate
		local bad = { glow = "rbxassetid://1" }
		expect(has(s.bolts.validate("moon", base, s.ember, 6, bad, {}), "clashes"), "bolt reports a clash")
		expect(has(s.staff.validate(s.defs.elements, s.ember, bad, {}), "clashes"), "staff reports a clash")
	end
)

add("rule: SpellFxLogic.groundHeight is the one groundY rule", function(s)
	local g = s.logic.groundHeight
	expect(g(0, 0) == 0, "level")
	expect(g(1.9, 0) == 1.9 and g(2.1, 0) == nil, "at most 2 over the target")
	expect(
		g(nil, 0) == nil and g(0 / 0, 0) == nil and g(math.huge, 0) == nil and g("1", 0) == nil,
		"not finite"
	)
	expect(g(1e5, 1e6) == nil, "absurd height")
	expect(g(0, 0, 20, 6) == nil and g(0, 0, 5, 6) == 0, "caster step")
	expect(g(0, 0, nil, 6) == 0, "no caster ground, no step check")
end)

add("rule: SpellCastContexts hands groundY to every spell with the same rule", function(s)
	local V3 = s.roblox.Vector3.new
	local function facts(change: any): any
		local f: any = {
			owner = 1,
			seed = 2,
			aim = V3(0, 0, -30),
			tip = V3(0, 3, 0),
			body = { Name = "Root" },
			feet = { Name = "Feet" },
			feetY = 0,
			groundY = 0,
		}
		for key, value in pairs(change) do
			f[key] = value
		end
		return f
	end
	for _, id in ipairs({
		"ember_lance",
		"moon_crescent",
		"storm_thread",
		"light_thread",
		"shard_rain",
		"thorn_grasp",
		"rime_ring",
		"leaf_wall",
		"silver_pool",
	}) do
		local context = s.contexts.build(id, facts({}))
		expect(context ~= nil and context.groundY == 0, id .. " gets groundY on level ground")
		local hill = s.contexts.build(id, facts({ feetY = 20 }))
		expect(hill ~= nil and hill.groundY == nil, id .. " leaves it out on a hill")
		local high = s.contexts.build(id, facts({ groundY = 9, feetY = 9 }))
		expect(high ~= nil and high.groundY == nil, id .. " leaves it out above the target")
	end
	for _, id in ipairs({ "prism_ward", "bark_mantle", "dew_blessing", "grove_bloom" }) do
		local context = s.contexts.build(id, facts({}))
		expect(context ~= nil and context.groundY == 0, id .. " gets the caster's ground")
		local none = s.contexts.build(id, facts({ feetY = false }))
		expect(none ~= nil and none.groundY == nil, id .. " without a caster ground")
	end
end)

add(
	"world: the Kit gates textures on the preload, latches the ground circle and builds discs and tapers",
	function(s)
		local world = s.makeWorld()
		local V3 = s.roblox.Vector3.new
		local kit = world.Kit
		expect(kit.gate("", 0.25) == 0.25, "untextured is never gated")
		local id = world.TextureDefs.textures.spell_glow
		expect(kit.gate(id, 0.25) == 1, "a texture that is not ready stays invisible")
		local map = kit.spriteMap({ a = "x" })
		expect(map.a == "x" and map.spell_glow == id, "spriteMap merges the shared textures into a copy")
		local latch = kit.newLatch()
		local first = V3(1, 2, 3)
		expect(
			kit.latch(latch, first) == first and kit.latch(latch, V3(9, 9, 9)) == first,
			"latched at the first position"
		)
		local frame = kit.groundFrame(first, 5, 0)
		expect(
			math.abs(frame.Position.X - 1) < 1e-6 and math.abs(frame.Position.Z - 3) < 1e-6,
			"on the latched spot"
		)
		expect(frame.Position.Y > 5 and frame.Position.Y < 5.2, "just above the ground")
	end
)

return cases
