--!strict
-- Tests for the light_thread, dew_blessing, silver_pool and grove_bloom visuals: SpellHealDefs (data, caps, validation against
-- the ember texture allowlist), source guards of SpellFxHeals and the REAL SpellFxHeals, SpellFxKit, ScreenFx, SpellFxCore and
-- SpellFxSpells in the fake client world of SpellFxWorld.
-- Subject: { ember, heals, catalog, defs, makeWorld: () -> world, read: (string) -> string }
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function strip(source: string): string
	local out = string.gsub(source, "%-%-%[%[.-%]%]", "")
	out = string.gsub(out, "%-%-[^\n]*", "")
	return out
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
	table.insert(cases, { name = "Heal spells: " .. name, run = run })
end

local IDS = { thread = "light_thread", dew = "dew_blessing", pool = "silver_pool", bloom = "grove_bloom" }
local KINDS = { "thread", "dew", "pool", "bloom" }

local function spec(s: any, kind: string): any
	return s.heals.build(kind, s.defs.elements[s.catalog.spells[IDS[kind]].element], s.ember)
end

-- validate against the shared own textures too (the restyled emitters use them)
local function problemsOf(s: any, kind: string, built: any): { string }
	local count = if kind == "bloom" then s.catalog.limits.maxTargets else 1
	return s.heals.validate(kind, built, s.ember, count, s.textures.textures, s.textures.FLIPBOOK_KEYS)
end

local function allies(s: any, kind: string): number
	return if kind == "bloom" then s.catalog.limits.maxTargets else 1
end

local function interval(s: any, kind: string): number?
	local hit = s.heals.hit[kind]
	return if hit ~= nil then hit.minInterval else nil
end

-- Pure data ---------------------------------------------------------------------------------------------------------------------

add("data: all four specs are valid, use only ember sprites and stay within their particle caps", function(s)
	for _, kind in ipairs(KINDS) do
		local built = spec(s, kind)
		local problems = problemsOf(s, kind, built)
		expect(#problems == 0, kind .. " valid: " .. tostring(problems[1]))
		local cost = s.catalog.spells[IDS[kind]].budget.cost
		local worst = s.heals.worstBudget(built, interval(s, kind), allies(s, kind))
		expect(
			worst <= s.heals.limits[kind].maxParticles
				and s.heals.limits[kind].maxParticles <= s.catalog.limits.particlesPerCost * cost,
			kind .. " worst-case budget " .. worst .. " within the cap and below 62 x cost"
		)
		expect(s.heals.timelineEnd(kind) <= s.heals.limits[kind].maxEnd, kind .. " timeline within the cap")
		for _, item in ipairs(built.emitters) do
			local shared = s.textures.textures[item.spec.texture]
			local path = s.ember.textures[item.spec.texture] or shared
			expect(path ~= nil, item.name .. " has a known sprite key")
			expect(
				shared ~= nil
					or table.find(s.ember.ENGINE_TEXTURES, path) ~= nil
					or path == s.ember.LEGACY_TEXTURE,
				item.name .. " uses an allowlisted or shared sprite"
			)
		end
	end
end)

add(
	"data: only silver_pool has hit data and hit emitters; nothing shakes; one gentle colour pulse each",
	function(s)
		for _, kind in ipairs(KINDS) do
			local hitEmitters = 0
			for _, item in ipairs(spec(s, kind).emitters) do
				if item.phase == "hit" then
					hitEmitters += 1
				end
			end
			expect((s.heals.hit[kind] ~= nil) == (kind == "pool"), kind .. " hit data only for the pool")
			expect((hitEmitters > 0) == (kind == "pool"), kind .. " hit emitters only where hit() exists")
			local colour = s.heals.colour[kind]
			expect(
				colour ~= nil and colour.peak <= 0.3 and colour.duration <= 0.7,
				kind .. " one gentle colour pulse"
			)
			local names = {}
			for _, item in ipairs(spec(s, kind).emitters) do
				names[item.name] = true
			end
			local flashes = 0
			for _, name in ipairs(s.heals.FLASHES) do
				if names[name] then
					flashes += 1
				end
			end
			expect(flashes >= 2, kind .. " has flash emitters that reduced motion can drop")
		end
		expect((s.heals :: any).shake == nil, "the heals have no shake data")
	end
)

add("data: hit bursts and per-ally emitters are counted in the particle bound", function(s)
	local pool = spec(s, "pool")
	local plain = s.heals.worstBudget(pool, nil, 1)
	local counted = s.heals.worstBudget(pool, interval(s, "pool"), 1)
	expect(counted > plain, "the pool counts the overlapping hit bursts")
	expect(s.heals.worstBudget(pool, 0.05, 1) > counted, "the budget grows when hits may come faster")
	expect(s.heals.hitCopies(0.5, 0.25) == 3, "0.5 s bursts every 0.25 s overlap 3 times")
	local bloom = spec(s, "bloom")
	expect(
		s.heals.worstBudget(bloom, nil, 5) > s.heals.worstBudget(bloom, nil, 1),
		"the emitters of every ally are counted"
	)
	expect(
		s.heals.worstBudget(bloom, nil, 5) <= s.heals.limits.bloom.maxParticles,
		"five allies stay within the cap"
	)
end)

add(
	"data: invalid specs are reported (texture, NaN, lifetime, phase, host, hit, light, budget, shake, colour)",
	function(s)
		local function problems(kind: string, mutate: (any) -> ()): { string }
			local copy = deepClone(spec(s, kind))
			mutate(copy)
			return problemsOf(s, kind, copy)
		end
		expect(#problems("pool", function(_) end) == 0, "control is valid")
		expect(#problems("pool", function(c)
			c.emitters[1].spec.texture = "rbxassetid://1"
		end) > 0, "unknown texture key")
		expect(#problems("pool", function(c)
			c.emitters[1].spec.rate = 0 / 0
		end) > 0, "NaN rate")
		expect(#problems("pool", function(c)
			c.emitters[1].spec.lifetime.max = 99
		end) > 0, "lifetime above the cap")
		expect(#problems("pool", function(c)
			c.emitters[1].phase = "nowhere"
		end) > 0, "unknown phase")
		expect(#problems("pool", function(c)
			c.emitters[1].host = "nowhere"
		end) > 0, "unknown host")
		expect(#problems("pool", function(c)
			for _, item in ipairs(c.emitters) do
				if item.phase == "hit" then
					item.spec.burst = 100
				end
			end
		end) > 0, "a hit burst that overflows the cap is reported")
		expect(#problems("bloom", function(c)
			for _, item in ipairs(c.emitters) do
				if item.host == "ally" and item.phase == "aura" then
					item.spec.rate = 80
				end
			end
		end) > 0, "a per-ally rate that overflows the cap with five allies is reported")
		expect(#problems("dew", function(c)
			c.emitters[1].phase = "hit"
			c.emitters[1].host = "body"
		end) > 0, "a hit emitter on a heal without hit() is reported")
		expect(#problems("pool", function(c)
			c.lights.field.brightness = 99
		end) > 0, "light brightness above the cap")
		expect(#problems("pool", function(c)
			c.lights.extra = { range = 10, brightness = 1, color = c.lights.field.color, flicker = 0 }
		end) > 0, "more lights than the cap")
		expect(#problemsOf(s, "nowhere", spec(s, "pool")) > 0, "unknown kind")
		local saved = s.heals.hit.pool.minInterval
		s.heals.hit.pool.minInterval = 0.01
		local tooFast = problemsOf(s, "pool", spec(s, "pool"))
		s.heals.hit.pool.minInterval = saved
		expect(#tooFast > 0, "a minimum hit interval below 0.15 s is reported")
		local colour = s.heals.colour.pool
		local peak = colour.peak
		colour.peak = 0.9
		local loud = problemsOf(s, "pool", spec(s, "pool"))
		colour.peak = peak
		expect(#loud > 0, "a loud colour pulse is reported");
		(s.heals :: any).shake = { pool = { peak = 0.3 } }
		local shaken = problemsOf(s, "pool", spec(s, "pool"));
		(s.heals :: any).shake = nil
		expect(#shaken > 0, "a shake on a heal is reported")
	end
)

-- Source guards -----------------------------------------------------------------------------------------------------------------

add(
	"source: SpellFxHeals is strict, requires Core, Kit and ScreenFx, never another rig, and has no connection",
	function(s)
		local raw = s.read("src/client/SpellFxHeals.luau")
		local code = strip(raw)
		expect(string.find(raw, "--!strict", 1, true) == 1, "strict")
		for _, needle in ipairs({
			"Heartbeat",
			":Connect",
			"RunService",
			"Raycast",
			"FieldOfView",
			"CameraOffset",
			"CurrentCamera",
			"task.",
			"while ",
			"Tween",
			"RemoteEvent",
			"FireServer",
			"Humanoid",
			"Damage",
			"Cooldown",
			"Mana",
			"ScreenFx.shake",
			"screenImpact",
		}) do
			expect(string.find(code, needle, 1, true) == nil, "SpellFxHeals must not contain " .. needle)
		end
		for _, name in ipairs({ "SpellFxCore", "SpellFxKit", "ScreenFx" }) do
			expect(string.find(code, 'WaitForChild("' .. name .. '")', 1, true) ~= nil, "requires " .. name)
		end
		for _, name in ipairs({
			"SpellFxSpells",
			"SpellFxEmber",
			"SpellFxBolts",
			"SpellFxGround",
			"SpellFxWards",
			"SpellFx",
		}) do
			expect(
				string.find(code, 'WaitForChild("' .. name .. '")', 1, true) == nil,
				"must not require " .. name
			)
		end
		expect(
			string.find(code, "Core.addCleanup", 1, true) ~= nil
				and string.find(code, "ScreenFx.cancel", 1, true) ~= nil,
			"cleanup"
		)
		expect(
			string.find(code, "EmberDefs.textures", 1, true) ~= nil,
			"sprites come from the ember allowlisted map"
		)
		expect(string.find(code, "rbxasset", 1, true) == nil, "no texture path of its own")
		local _, pulses = string.gsub(code, "formationPulse%(b, key, ", "")
		expect(pulses == 4, "one colour pulse per rig, not per ally (" .. pulses .. ")")
		local spells = strip(s.read("src/client/SpellFxSpells.luau"))
		for _, call in ipairs({ "Heals.thread", "Heals.dew", "Heals.pool", "Heals.bloom" }) do
			expect(
				string.find(spells, call, 1, true) ~= nil,
				"the prepare entry points hand over to " .. call
			)
		end
		for _, old in ipairs({
			'"Drop" .. i',
			'"Petal" .. index',
			'"PoolDisc"',
			'"BloomRing" .. index',
			'"Soft"',
			"buildSilverPool",
		}) do
			expect(
				string.find(spells, old, 1, true) == nil,
				"the old look is gone from SpellFxSpells: " .. old
			)
		end
		expect(
			string.find(
				spells,
				"HITTABLE: { [string]: boolean } = { prism_ward = true, bark_mantle = true, silver_pool = true }",
				1,
				true
			) ~= nil,
			"hit() stays on prism_ward, bark_mantle and silver_pool only"
		)
	end
)

add("source: files are registered and documented", function(s)
	local inventory = s.read("scripts/validate-source-inventory.luau")
	for _, path in ipairs({
		"src/shared/Eldoria/SpellHealDefs.luau",
		"src/client/SpellFxHeals.luau",
		"tests/shared/SpellHealCases.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	for _, needle in ipairs({
		"SpellFxHeals",
		"SpellHealDefs",
		"light_thread",
		"dew_blessing",
		"silver_pool",
		"grove_bloom",
	}) do
		expect(string.find(doc, needle, 1, true) ~= nil, "docs/FX-KIT.md mentions " .. needle)
	end
	local arch = s.read("docs/ARCHITECTURE.md")
	expect(
		string.find(arch, "src/client/SpellFxHeals.luau", 1, true) ~= nil
			and string.find(arch, "src/shared/Eldoria/SpellHealDefs.luau", 1, true) ~= nil,
		"ARCHITECTURE.md BB-073 lists the files"
	)
	local bb = s.read("sys42/spec/wiki/building-blocks/BB-073-client-fx-kit-fire-water-lava-underwater.md")
	expect(string.find(bb, "SpellFxHeals", 1, true) ~= nil, "BB-073 lists SpellFxHeals")
	local run = s.read("tests/run.luau")
	expect(string.find(run, "SpellHealCases", 1, true) ~= nil, "tests/run.luau runs the cases")
end)

-- Fake world -------------------------------------------------------------------------------------------------------------------

local function expectClean(w: any, label: string)
	expect(w.effectInstances() == 0, label .. ": no instance is left (" .. w.effectInstances() .. ")")
	expect(w.folderCount() == 0, label .. ": the folder is gone")
	expect(w.connections() == 0, label .. ": no frame connection is left")
	expect(w.Core.activeCount() == 0, label .. ": the registry is empty")
	expect(next(w.binds) == nil, label .. ": no render step is left")
	expect(w.ScreenFx.isIdle(), label .. ": the screen effects are idle")
	expect(w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil, label .. ": no colour effect")
	expect(w.destroyedWrites == 0, label .. ": nothing was written to a destroyed instance")
	expect(#w.warnings == 0, label .. ": no warning (" .. tostring(w.warnings[1]) .. ")")
end

local function findPart(w: any, name: string): any
	return w.folder() and w.folder():FindFirstChild(name, true)
end

local function context(w: any, id: string, extra: any?): any
	local V = w.Vector3
	local ctx: any = { seed = 4 }
	if id == "light_thread" then
		ctx.from = V.new(0, 5, -30)
		ctx.target = V.new(14, 4, -30)
	elseif id == "dew_blessing" then
		ctx.target = V.new(0, 4, -30)
	elseif id == "silver_pool" then
		ctx.center = V.new(0, 0, -30)
	else
		ctx.targets =
			{ V.new(-6, 0, -30), V.new(0, 0, -33), V.new(6, 0, -30), V.new(-3, 0, -36), V.new(3, 0, -36) }
	end
	for key, value in pairs(extra or {}) do
		ctx[key] = value
	end
	return ctx
end

local function emitsOf(w: any, name: string, host: string): number
	local n = 0
	for _, burst in ipairs(w.bursts) do
		local emitter = burst.emitter
		if emitter.Name == name and emitter.Parent ~= nil and emitter.Parent.Name == host then
			n += 1
		end
	end
	return n
end

local function countClass(w: any, className: string): number
	local n = 0
	for _, inst in ipairs(if w.folder() ~= nil then w.folder():GetDescendants() else {}) do
		if inst.ClassName == className then
			n += 1
		end
	end
	return n
end

local function newSeen(): any
	return { peak = 0, parts = 0, lights = 0, shake = false, colour = false, emits = {} }
end

local function track(w: any, seen: any)
	seen.peak = math.max(seen.peak, w.particleBound())
	seen.parts = math.max(seen.parts, countClass(w, "Part"))
	seen.lights = math.max(seen.lights, countClass(w, "PointLight"))
	local at = w.camera.CFrame.Position -- a shake is seen as the camera leaving its start (0, 10, 0)
	seen.shake = seen.shake or at.X ~= 0 or at.Y ~= 10 or at.Z ~= 0
	seen.colour = seen.colour or w.lighting:FindFirstChild("EldoriaScreenFxColor") ~= nil
	local counts: { [string]: number } = {}
	for _, burst in ipairs(w.bursts) do
		local emitter = burst.emitter
		if emitter.Parent ~= nil then
			local key = emitter.Name .. "@" .. emitter.Parent.Name
			counts[key] = (counts[key] or 0) + 1
		end
	end
	for key, n in pairs(counts) do
		seen.emits[key] = math.max(seen.emits[key] or 0, n)
	end
end

local function emitted(seen: any, name: string, host: string): number
	return seen.emits[name .. "@" .. host] or 0
end

local function advance(w: any, seen: any, seconds: number)
	local passed = 0
	while passed < seconds do
		w.step(1 / 60)
		passed += 1 / 60
		track(w, seen)
	end
end

local function playThrough(w: any, handle: any, limit: number, each: ((number) -> ())?, before: any?): any
	local seen = before or newSeen()
	local passed = 0
	while handle.isActive() and passed < limit do
		w.step(1 / 30)
		passed += 1 / 30
		if each ~= nil then
			each(passed)
		end
		track(w, seen)
	end
	return seen
end

add(
	"world thread: a braided beam, motes, ripple and rising ring; one formation, one colour pulse, no shake",
	function(s)
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("light_thread", context(w, "light_thread"))
		expect(handle.isActive() and handle.hit == nil, "plays and has no hit()")
		local seen = newSeen()
		advance(w, seen, 0.2)
		expect(findPart(w, "CastCore") ~= nil, "the core swells at the tip")
		advance(w, seen, 1.2)
		for _, name in ipairs({
			"ThreadAnchor",
			"ThreadMid",
			"AllyGlow",
			"Mote1",
			"Mote9",
			"AllyRipple",
			"AllyRise",
		}) do
			expect(findPart(w, name) ~= nil, name .. " exists")
		end
		for _, name in ipairs({
			"ThreadHaloBack",
			"ThreadCoreFront",
			"StrandA",
			"StrandB",
			"ThreadBody",
			"ThreadRune",
		}) do
			expect(w.folder():FindFirstChild(name, true) ~= nil, "beam " .. name .. " exists")
		end
		seen = playThrough(w, handle, 12, nil, seen)
		expect(seen.colour and not seen.shake, "one colour pulse and no shake")
		expect(emitted(seen, "ReleaseFlash", "ThreadAnchor") == 1, "one release flash at the tip")
		expect(emitted(seen, "FormShock", "AllyGlow") == 1, "one landing shock")
		expect(emitted(seen, "LetGoSparks", "AllyGlow") == 1, "one let-go burst")
		w.run(3)
		expectClean(w, "thread")
	end
)

add("world thread: the beam follows both ends and ends when they drift too far apart", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local from = w.newPart(V.new(0, 5, -30))
	local target = w.newPart(V.new(15, 4, -30))
	local handle = w.Spells.playSpell("light_thread", { from = from, target = target })
	w.run(1.2, 1 / 60)
	from.Position = V.new(-6, 5, -30)
	target.Position = V.new(20, 4, -34)
	w.run(0.3, 1 / 60)
	expect(findPart(w, "ThreadAnchor").CFrame.Position.X < -4, "the tip follows the source")
	expect(findPart(w, "AllyGlow").CFrame.Position.X > 15, "the glow follows the ally")
	expect(math.abs(findPart(w, "Mote1").CFrame.Position.X - 7) < 20, "the motes ride the moved beam")
	target.Position = V.new(500, 4, -30)
	w.run(4, 1 / 30)
	expect(not handle.isActive(), "the thread ends when the ally is far away")
	w.run(3)
	expectClean(w, "thread follow")
end)

add(
	"world dew: drops, disc, rings, motes and leaves; an optional tip builds up; follows the target",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local handle = w.Spells.playSpell("dew_blessing", context(w, "dew_blessing"))
		expect(handle.isActive() and handle.hit == nil, "plays and has no hit()")
		local seen = newSeen()
		advance(w, seen, 1.5)
		expect(findPart(w, "CastCore") == nil, "no caster tip without a source")
		for _, name in ipairs({
			"DewCenter",
			"DewCrown",
			"Drop1",
			"Drop10",
			"DewRune",
			"DewRing",
			"DewRise",
			"DewMote1",
			"DewLeaf1",
		}) do
			expect(findPart(w, name) ~= nil, name .. " exists")
		end
		seen = playThrough(w, handle, 14, nil, seen)
		expect(seen.colour and not seen.shake, "one colour pulse and no shake")
		expect(emitted(seen, "FormShock", "DewCenter") == 1, "one formation shock")
		expect(emitted(seen, "FadeSparkles", "DewCenter") == 1, "one fade burst")
		w.run(3)
		expectClean(w, "dew")
		for _, from in ipairs({ "vector", "tool" }) do
			local w2 = s.makeWorld()
			local source = if from == "tool" then w2.newTool(V.new(2, 5, -25)) else V.new(2, 5, -25)
			local h2 = w2.Spells.playSpell("dew_blessing", context(w2, "dew_blessing", { from = source }))
			w2.run(0.15, 1 / 60)
			expect(findPart(w2, "CastCore") ~= nil, "the core swells at the tip (" .. from .. ")")
			local through = playThrough(w2, h2, 14)
			expect(emitted(through, "ReleaseFlash", "DewGather") == 1, "one release flash")
			w2.run(3)
			expectClean(w2, "dew tip " .. from)
		end
		local w3 = s.makeWorld()
		local part = w3.newPart(V.new(0, 4, -30))
		local moving = w3.Spells.playSpell("dew_blessing", { target = part, from = "nonsense" })
		expect(moving.isActive(), "an unusable from is ignored, the spell still plays")
		w3.run(1.2, 1 / 60)
		local before = findPart(w3, "DewCenter").CFrame.Position
		part.Position = w3.Vector3.new(12, 4, -30)
		w3.run(0.3, 1 / 60)
		expect(findPart(w3, "DewCenter").CFrame.Position.X > before.X + 10, "the host moved with the target")
		expect(
			findPart(w3, "DewCenter"):FindFirstChild("SpellLight") ~= nil,
			"the light sits on the followed host"
		)
		moving.stop()
		w3.run(1)
		expectClean(w3, "dew follow")
	end
)

add("world pool: disc, core, rim, ripples, petals and motes; hit() reacts; the pool drains", function(s)
	local w = s.makeWorld()
	local handle =
		w.Spells.playSpell("silver_pool", context(w, "silver_pool", { from = w.Vector3.new(1, 5, -26) }))
	expect(handle.isActive() and handle.hit ~= nil, "plays and offers hit()")
	local seen = newSeen()
	advance(w, seen, 1.6)
	for _, name in ipairs({
		"PoolField",
		"PoolHit",
		"CastCore",
		"PoolRune",
		"PoolWater",
		"PoolRim",
		"RippleA",
		"RippleB",
		"HitRipple",
		"MoonPetal1",
		"PoolMote1",
		"PoolForm",
	}) do
		expect(findPart(w, name) ~= nil, name .. " exists")
	end
	local hit = handle.hit :: () -> ()
	hit()
	advance(w, seen, 0.1)
	expect(emitsOf(w, "HitDroplets", "PoolHit") == 1, "a hit throws droplets")
	seen = playThrough(w, handle, 20, nil, seen)
	expect(seen.colour and not seen.shake, "one colour pulse and no shake")
	expect(emitted(seen, "FormShock", "PoolField") == 1, "one formation shock")
	expect(emitted(seen, "DrainGlints", "PoolField") == 1, "one drain burst")
	w.run(3)
	expectClean(w, "pool")
end)

add(
	"world pool: rapid hit() calls are rate limited, counted in the particle bound and stay clean",
	function(s)
		local w = s.makeWorld()
		local radius = s.catalog.spells.silver_pool.params.maxRadius
		local handle = w.Spells.playSpell("silver_pool", context(w, "silver_pool", { radius = radius }))
		w.run(2.5, 1 / 60)
		expect(emitsOf(w, "HitDroplets", "PoolHit") == 0, "no hit burst before the first hit")
		local hit = handle.hit :: () -> ()
		local peak = 0
		local frames = 120
		for _ = 1, frames do
			hit()
			w.step(1 / 60)
			peak = math.max(peak, w.particleBound())
		end
		local seconds = frames / 60
		local bursts = emitsOf(w, "HitDroplets", "PoolHit")
		local most = math.floor(seconds / s.heals.hit.pool.minInterval) + 1
		expect(bursts >= 2, "the pool reacts to hits (" .. bursts .. " bursts)")
		expect(
			bursts <= most,
			"rate limited: " .. bursts .. " bursts in " .. seconds .. " s, at most " .. most
		)
		local cost = s.catalog.spells.silver_pool.budget.cost
		expect(
			peak <= s.heals.limits.pool.maxParticles and peak <= s.catalog.limits.particlesPerCost * cost,
			"particle bound while hit rapidly: " .. peak
		)
		handle.stop()
		w.run(2)
		expectClean(w, "pool rapid hits")
	end
)

add("world pool: hits before the formation and during the drain start no burst", function(s)
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("silver_pool", context(w, "silver_pool"))
	local hit = handle.hit :: () -> ()
	w.run(0.1, 1 / 60)
	hit()
	w.run(0.1, 1 / 60)
	expect(emitsOf(w, "HitDroplets", "PoolHit") == 0, "a hit while the pool is still filling does nothing")
	local finish = handle.finish :: () -> ()
	w.run(2, 1 / 60)
	finish()
	w.run(0.3, 1 / 60)
	hit()
	w.run(0.1, 1 / 60)
	expect(emitsOf(w, "HitDroplets", "PoolHit") == 0, "a hit during the drain does nothing")
	w.run(6)
	expectClean(w, "pool early hits")
end)

add("world bloom: a flower per ally, one colour pulse, pollen, a gentle ending", function(s)
	local w = s.makeWorld()
	local handle =
		w.Spells.playSpell("grove_bloom", context(w, "grove_bloom", { from = w.Vector3.new(0, 5, -25) }))
	expect(handle.isActive() and handle.hit == nil, "plays and has no hit()")
	local seen = newSeen()
	advance(w, seen, 1.6)
	for _, name in ipairs({
		"BloomGather",
		"CastCore",
		"BloomAlly1",
		"BloomAlly5",
		"Petal1_1",
		"Petal5_6",
		"PetalIn1_1",
		"Pistil1",
		"BloomLeaf1_1",
		"BloomMote1_1",
		"BloomRune3",
		"BloomRipple2",
	}) do
		expect(findPart(w, name) ~= nil, name .. " exists")
	end
	seen = playThrough(w, handle, 14, nil, seen)
	expect(seen.colour and not seen.shake, "one colour pulse and no shake")
	expect(emitted(seen, "ReleaseFlash", "BloomGather") == 1, "one release flash")
	for index = 1, 5 do
		expect(emitted(seen, "FormShock", "BloomAlly" .. index) == 1, "one formation shock at ally " .. index)
		expect(emitted(seen, "CloseSparks", "BloomAlly" .. index) == 1, "one closing burst at ally " .. index)
	end
	w.run(3)
	expectClean(w, "bloom")
	-- without a tip the spell still plays; an unusable one is ignored
	for _, from in ipairs({ "none", "nonsense" }) do
		local w2 = s.makeWorld()
		local h2 = w2.Spells.playSpell(
			"grove_bloom",
			context(w2, "grove_bloom", { from = if from == "none" then nil else from })
		)
		expect(h2.isActive(), "plays with from = " .. from)
		w2.Spells.stopAll()
	end
end)

add("world bloom: one target disappearing in the middle closes only its flower", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local parts = { w.newPart(V.new(-5, 4, -30)), w.newPart(V.new(0, 4, -33)), w.newPart(V.new(5, 4, -30)) }
	local handle = w.Spells.playSpell("grove_bloom", { targets = parts, seed = 4 })
	w.run(1.6, 1 / 60)
	expect(findPart(w, "Petal2_1").Transparency < 1, "the second flower is open")
	parts[2]:Destroy()
	w.run(0.8, 1 / 60)
	expect(findPart(w, "Petal2_1").Transparency >= 0.999, "the flower of the lost target closed")
	expect(
		findPart(w, "Petal1_1").Transparency < 1 and findPart(w, "Petal3_1").Transparency < 1,
		"the others stay open"
	)
	expect(handle.isActive(), "the cast goes on for the remaining targets")
	local seen = playThrough(w, handle, 14)
	expect(seen.parts > 0, "frames were tracked")
	w.run(3)
	expectClean(w, "bloom lost target")
	-- every target gone ends the cast
	local w2 = s.makeWorld()
	local only = w2.newPart(V.new(0, 4, -30))
	local h2 = w2.Spells.playSpell("grove_bloom", { targets = { only } })
	w2.run(1, 1 / 60)
	only:Destroy()
	w2.run(14, 1 / 30)
	expect(not h2.isActive(), "the cast ends with its only target")
	expectClean(w2, "bloom all lost")
end)

add("world: reduced motion has no shake, no pulse and no flashes, and a clean ending", function(s)
	for _, id in ipairs({ "light_thread", "dew_blessing", "silver_pool", "grove_bloom" }) do
		local w = s.makeWorld()
		w.gui.ReducedMotionEnabled = true
		local handle = w.Spells.playSpell(id, context(w, id, { from = w.Vector3.new(2, 5, -25) }))
		local seen = playThrough(w, handle, 16)
		expect(not seen.shake and not seen.colour, id .. ": no shake and no pulse")
		for _, item in ipairs(s.heals.FLASHES) do
			for _, burst in ipairs(w.bursts) do
				expect(burst.emitter.Name ~= item, id .. ": the flash " .. item .. " stays off")
			end
		end
		expect(#w.bursts > 0, id .. ": the other bursts still fire")
		w.run(3)
		expectClean(w, id .. " reduced")
	end
end)

add(
	"world: caps at the largest radius and five targets - parts, lights and particles stay below the cap and 62 x cost",
	function(s)
		for _, id in ipairs({ "light_thread", "dew_blessing", "silver_pool", "grove_bloom" }) do
			local kind = if id == "light_thread"
				then "thread"
				elseif id == "dew_blessing" then "dew"
				elseif id == "silver_pool" then "pool"
				else "bloom"
			for _, reduced in ipairs({ false, true }) do
				local w = s.makeWorld()
				w.gui.ReducedMotionEnabled = reduced
				local limits = s.heals.limits[kind]
				local cost = s.catalog.spells[id].budget.cost
				local radius = if id == "silver_pool" then s.catalog.spells[id].params.maxRadius else 5
				local ctx = context(w, id, { radius = radius, from = w.Vector3.new(0, 5, -25) })
				if id == "grove_bloom" then
					local parts = {}
					for i = 1, 7 do -- two more than the limit: the extra ones are ignored
						table.insert(parts, w.newPart(w.Vector3.new(-9 + i * 2.5, 4, -30 - i)))
					end
					ctx.targets = parts
				end
				local handle = w.Spells.playSpell(id, ctx)
				local hit = handle.hit
				local seen = playThrough(w, handle, 20, function(passed: number)
					if hit ~= nil and passed > 2.2 then
						hit()
					end
				end)
				expect(seen.peak > 15, id .. " emits particles (" .. seen.peak .. ")")
				expect(
					seen.peak <= limits.maxParticles and seen.peak <= s.catalog.limits.particlesPerCost * cost,
					id .. " particle bound " .. seen.peak
				)
				expect(
					seen.parts <= limits.maxParts,
					id .. " parts " .. seen.parts .. " above " .. limits.maxParts
				)
				expect(seen.lights <= limits.maxLights, id .. " lights " .. seen.lights)
				if id == "grove_bloom" then
					expect(seen.parts > 60, "five real flowers were built (" .. seen.parts .. " parts)")
				end
				w.run(3)
				expectClean(w, id .. " caps")
			end
		end
	end
)

add(
	"world: every heal has helical ribbons (trails), a fountain burst and a glow core; reduced motion keeps one ribbon",
	function(s)
		local rows = {
			{ "light_thread", "AllyRibbon", "AllyCore", "AllyGlow" },
			{ "dew_blessing", "DewRibbon", "DewCore", "DewCenter" },
			{ "silver_pool", "PoolRibbon", "PoolGlowCore", "PoolCenter" },
			{ "grove_bloom", "BloomRibbon1_", "Pistil1", "BloomAlly1" },
		}
		for _, row in ipairs(rows) do
			local id, ribbon, core, host = row[1], row[2], row[3], row[4]
			for _, reduced in ipairs({ false, true }) do
				local w = s.makeWorld()
				w.gui.ReducedMotionEnabled = reduced
				local handle = w.Spells.playSpell(id, context(w, id))
				local seen = newSeen()
				advance(w, seen, 2.2)
				local trail = w.folder():FindFirstChild(ribbon .. "1Trail", true)
				expect(trail ~= nil and trail:IsA("Trail"), id .. " has a ribbon trail")
				expect(trail.Enabled, id .. " ribbon trail runs while the heal holds")
				expect(findPart(w, ribbon .. "1").Transparency == 1, id .. " the carrier is invisible")
				expect(findPart(w, core) ~= nil, id .. " has a glow core")
				expect(
					(w.folder():FindFirstChild(ribbon .. "2Trail", true) ~= nil) == not reduced,
					id .. " several ribbons, one under reduced motion"
				)
				expect(emitted(seen, "FormFountain", host) >= 1, id .. " a fountain of glints at the release")
				local fountain = w.folder():FindFirstChild("FormFountain", true)
				expect(
					fountain ~= nil and fountain.Speed.Max >= 7,
					id .. " the fountain glints fly upward fast"
				)
				playThrough(w, handle, 20, nil, seen)
				w.run(3)
				expectClean(w, id .. " ribbons cleaned up")
			end
		end
	end
)

local PULSE_AT = { light_thread = 0.7, dew_blessing = 0.8, silver_pool = 1.2, grove_bloom = 1.1 }

add("world: stop, stopAll and eviction in the middle leave no colour behind", function(s)
	for _, id in ipairs({ "light_thread", "dew_blessing", "silver_pool", "grove_bloom" }) do
		for _, how in ipairs({ "stop", "stopAll" }) do
			local w = s.makeWorld()
			local handle = w.Spells.playSpell(id, context(w, id))
			w.run(PULSE_AT[id], 1 / 60) -- shortly after the formation moment
			expect(
				w.lighting:FindFirstChild("EldoriaScreenFxColor") ~= nil,
				id .. ": the colour pulse is running"
			)
			if how == "stop" then
				handle.stop()
			else
				w.Spells.stopAll()
			end
			expect(
				next(w.binds) == nil and w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil,
				id .. " " .. how .. " resets at once"
			)
			w.run(1)
			expectClean(w, id .. " " .. how)
		end
	end
end)

add(
	"world: a followed anchor that is destroyed ends the cast without writes to destroyed instances",
	function(s)
		for _, id in ipairs({ "dew_blessing", "silver_pool" }) do
			local w = s.makeWorld()
			local part = w.newPart(w.Vector3.new(0, 3, -30))
			local ctx = if id == "dew_blessing" then { target = part } else { center = part }
			local handle = w.Spells.playSpell(id, ctx)
			w.run(0.5, 1 / 60)
			part:Destroy()
			w.run(14, 1 / 30)
			expect(not handle.isActive(), id .. " ends with its anchor")
			expectClean(w, id .. " anchor")
		end
	end
)

-- Restyle: pure rules, texture skins, ground circles, release timing ------------------------------------------------------

add("pure: ground circle alpha, size, groundOf, flight and bolt tail rules", function(s)
	local h = s.heals
	expect(h.runeAlpha(0, 0) == 1, "hidden before the charge")
	expect(math.abs(h.runeAlpha(1, 0) - h.RUNE_ALPHA) < 1e-9, "fully shown after the charge")
	expect(h.runeAlpha(1, 1) == 1 and h.runeAlpha(0.5, 1) == 1, "gone with the close")
	expect(h.runeAlpha(0.5, 0) < h.runeAlpha(0.2, 0), "it grows more visible with the charge")
	expect(h.runeAlpha(5, -3) == h.runeAlpha(1, 0) and h.runeAlpha(-2, 0) == 1, "inputs are clamped")
	expect(
		h.runeHalf(6, 1) == 3 and h.runeHalf(6, 0) < h.runeHalf(6, 1),
		"the circle opens during the charge"
	)
	expect(h.runeHalf(0, 0) > 0, "never a zero size")
	expect(
		h.runeDiameter("thread", 9) == 6 and h.runeDiameter("pool", 10) == 10 * h.runes.pool.scale,
		"diameter"
	)
	expect(h.groundOf(-1, 0) == -1, "a fitting groundY is used")
	expect(
		h.groundOf(nil, 3) == 3 and h.groundOf(0 / 0, 3) == 3 and h.groundOf(math.huge, 3) == 3,
		"else the own height"
	)
	expect(h.groundOf(-40, 0) == 0 and h.groundOf(30, 0) == 0, "a groundY far from the point is ignored")
	expect(h.flight(0, 0.2) == 0 and h.flight(0.1, 0.2) == 0.5 and h.flight(9, 0.2) == 1, "flight progress")
	expect(h.flight(0, 0) == 1, "no flight: arrived at once")
	expect(h.boltTail(1) == 1 and h.boltTail(50) == h.BOLT_TAIL and h.boltTail(-1) == 0, "bolt tail")
	for _, kind in ipairs(KINDS) do
		expect(h.travel[kind] > 0 and h.travel[kind] <= 0.25, kind .. " flight is short")
		expect(s.textures.RUNE_KEYS[h.runes[kind].texture] == true, kind .. " uses a rune circle texture")
	end
end)

add(
	"data: skins use shared textures only, sheets have flipbooks, the first pool emitter stays a plain sprite",
	function(s)
		for _, kind in ipairs(KINDS) do
			local named: { [string]: boolean } = {}
			for _, item in ipairs(spec(s, kind).emitters) do
				named[item.name] = true
				local texture = item.spec.texture
				if s.textures.textures[texture] ~= nil then
					expect(
						item.spec.brightness ~= nil and item.spec.rotation ~= nil,
						item.name .. " sets brightness and rotation"
					)
					expect(
						(item.spec.flipbook ~= nil) == (s.textures.FLIPBOOK_KEYS[texture] == true),
						item.name .. " flipbook only on a sheet"
					)
				end
			end
			for name in pairs(s.heals.skins[kind]) do
				expect(named[name], kind .. " skin names an existing emitter: " .. name)
			end
		end
		local first = spec(s, "pool").emitters[1]
		expect(
			first.spec.flipbook == nil and s.ember.textures[first.spec.texture] ~= nil,
			"emitters[1] of the pool is plain"
		)
		local own = 0
		for _, kind in ipairs(KINDS) do
			for _, item in ipairs(spec(s, kind).emitters) do
				if s.textures.textures[item.spec.texture] ~= nil then
					own += 1
				end
			end
		end
		expect(own >= 30, "most layers are the own textures (" .. own .. ")")
	end
)

local GATHER = {
	light_thread = "ThreadAnchor",
	dew_blessing = "DewGather",
	silver_pool = "PoolGather",
	grove_bloom = "BloomGather",
}
local FORM_AT = {
	light_thread = "AllyGlow",
	dew_blessing = "DewCenter",
	silver_pool = "PoolField",
	grove_bloom = "BloomAlly1",
}

add(
	"world: the release leaves the tip exactly at the end of the first phase, the landing follows the flight",
	function(s)
		for _, id in ipairs({ "light_thread", "dew_blessing", "silver_pool", "grove_bloom" }) do
			for _, withTip in ipairs({ true, false }) do
				if id ~= "light_thread" or withTip then
					local w = s.makeWorld()
					local first = s.catalog.spells[id].phases[1].seconds
					local kind = if id == "light_thread"
						then "thread"
						elseif id == "dew_blessing" then "dew"
						elseif id == "silver_pool" then "pool"
						else "bloom"
					local ctx = context(w, id, if withTip then { from = w.Vector3.new(0, 5, -26) } else nil)
					local handle = w.Spells.playSpell(id, ctx)
					local released, landed: number? = nil, nil
					local t = 0
					while t < first + 0.6 and handle.isActive() do
						w.step(1 / 120)
						t += 1 / 120
						if released == nil and emitsOf(w, "ReleaseFlash", GATHER[id]) > 0 then
							released = t
						end
						if landed == nil and emitsOf(w, "FormShock", FORM_AT[id]) > 0 then
							landed = t
						end
					end
					local label = id .. (if withTip then " with" else " without") .. " a tip"
					expect(
						released ~= nil and math.abs((released :: number) - first) < 0.04,
						label .. ": released at " .. tostring(released) .. " not " .. first
					)
					local flight = if withTip then s.heals.travel[kind] else 0
					expect(
						landed ~= nil and math.abs((landed :: number) - (first + flight)) < 0.05,
						label .. ": lands " .. tostring(landed) .. " expected " .. (first + flight)
					)
					handle.stop()
					w.run(3)
					expectClean(w, label)
				end
			end
		end
	end
)

local RUNE_HOST = {
	light_thread = "ThreadRune",
	dew_blessing = "DewRune",
	silver_pool = "PoolRune",
	grove_bloom = "BloomRune1",
}

add(
	"world: the ground circle sits at groundY, stays put when the target moves, and is gone at the end",
	function(s)
		for _, id in ipairs({ "light_thread", "dew_blessing", "silver_pool", "grove_bloom" }) do
			local w = s.makeWorld()
			local V = w.Vector3
			local part = w.newPart(V.new(0, 4, -30))
			local ctx: any = { seed = 4, groundY = 2.5 }
			if id == "light_thread" then
				ctx.from = V.new(0, 5, -26)
				ctx.target = part
			elseif id == "dew_blessing" then
				ctx.target = part
			elseif id == "silver_pool" then
				ctx.center = part
			else
				ctx.targets = { part }
			end
			local handle = w.Spells.playSpell(id, ctx)
			w.run(0.3, 1 / 60)
			local host = findPart(w, RUNE_HOST[id])
			expect(host ~= nil, id .. " has a circle host")
			local at = host.CFrame.Position
			expect(math.abs(at.Y - (2.5 + 0.15)) < 1e-3, id .. " the circle lies at groundY (" .. at.Y .. ")")
			part.Position = V.new(14, 4, -30)
			w.run(1.2, 1 / 60)
			local later = findPart(w, RUNE_HOST[id]).CFrame.Position
			expect((later - at).Magnitude < 1e-3, id .. " the circle stays where the cast began")
			expect(math.abs(later.X) < 1, id .. " and does not follow the target (" .. later.X .. ")")
			handle.stop()
			w.run(2)
			expectClean(w, id .. " circle")
		end
		-- without a usable groundY the circle uses the target's own height
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("silver_pool", context(w, "silver_pool", { groundY = 90 }))
		w.run(0.3, 1 / 60)
		expect(
			math.abs(findPart(w, "PoolRune").CFrame.Position.Y - 0.15) < 1e-3,
			"an absurd groundY is ignored"
		)
		handle.stop()
		w.run(2)
		expectClean(w, "circle without groundY")
	end
)

return cases
