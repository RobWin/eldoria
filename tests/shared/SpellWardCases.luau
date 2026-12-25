--!strict
-- Tests for the prism_ward, rime_ring, bark_mantle and leaf_wall visuals: SpellWardDefs (data, caps, validation against the
-- ember texture allowlist), source guards of SpellFxWards and the REAL SpellFxWards, SpellFxKit, ScreenFx, SpellFxCore and
-- SpellFxSpells in the fake client world of SpellFxWorld.
-- Subject: { ember, wards, catalog, defs, makeWorld: () -> world, read: (string) -> string }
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
	table.insert(cases, { name = "Ward spells: " .. name, run = run })
end

local IDS = { prism = "prism_ward", rime = "rime_ring", bark = "bark_mantle", leaf = "leaf_wall" }
local KINDS = { "prism", "rime", "bark", "leaf" }
local VEIL = { prism_ward = "WardVeil", bark_mantle = "MantleVeil", leaf_wall = "WallVeil" }

local function spec(s: any, kind: string): any
	return s.wards.build(kind, s.defs.elements[s.catalog.spells[IDS[kind]].element], s.ember)
end

-- The worst case of the cast: how many per-spike bursts (rime) and over how many seconds.
local function events(s: any, kind: string): (number, number)
	if kind == "rime" then
		local sp = s.catalog.spells.rime_ring
		return sp.params.spikes, sp.phases[1].seconds * (1 - s.wards.formAt.rime) * 0.6
	end
	return 1, 1
end

local function interval(s: any, kind: string): number?
	local hit = s.wards.hit[kind]
	return if hit ~= nil then hit.minInterval else nil
end

-- Pure data ---------------------------------------------------------------------------------------------------------------------

add("data: all four specs are valid, use only ember sprites and stay within their particle caps", function(s)
	for _, kind in ipairs(KINDS) do
		local built = spec(s, kind)
		local count, window = events(s, kind)
		local problems = s.wards.validate(kind, built, s.ember, count, window)
		expect(#problems == 0, kind .. " valid: " .. tostring(problems[1]))
		local cost = s.catalog.spells[IDS[kind]].budget.cost
		local worst = s.wards.worstBudget(built, interval(s, kind), count, window)
		expect(
			worst <= s.wards.limits[kind].maxParticles
				and s.wards.limits[kind].maxParticles <= s.catalog.limits.particlesPerCost * cost,
			kind .. " worst-case budget " .. worst .. " within the cap and below 62 x cost"
		)
		expect(s.wards.timelineEnd(kind) <= s.wards.limits[kind].maxEnd, kind .. " timeline within the cap")
		for _, item in ipairs(built.emitters) do
			local path = s.ember.textures[item.spec.texture]
			expect(path ~= nil, item.name .. " has a known sprite key")
			expect(
				table.find(s.ember.ENGINE_TEXTURES, path) ~= nil or path == s.ember.LEGACY_TEXTURE,
				item.name .. " uses an allowlisted sprite"
			)
		end
		expect(built.layers.bubble == nil or built.layers.bubble >= 0.85, kind .. " veil stays faint")
	end
end)

add(
	"data: only prism_ward and bark_mantle have hit data and hit emitters; only rime_ring has a shake",
	function(s)
		for _, kind in ipairs(KINDS) do
			local withHit = kind == "prism" or kind == "bark"
			expect((s.wards.hit[kind] ~= nil) == withHit, kind .. " hit data only for the two target shields")
			local hitEmitters = 0
			for _, item in ipairs(spec(s, kind).emitters) do
				if item.phase == "hit" then
					hitEmitters += 1
				end
			end
			expect((hitEmitters > 0) == withHit, kind .. " hit emitters only where hit() exists")
			expect((s.wards.shake[kind] ~= nil) == (kind == "rime"), kind .. " shake only for rime_ring")
			expect(
				s.wards.colour[kind] ~= nil
					and s.wards.colour[kind].peak <= 0.4
					and s.wards.colour[kind].duration <= 0.6,
				kind .. " one gentle colour pulse"
			)
			if s.wards.shake[kind] ~= nil then
				expect(
					s.wards.shake[kind].peak <= 1 and s.wards.shake[kind].duration <= 0.5,
					kind .. " shake is small"
				)
			end
			local names = {}
			for _, item in ipairs(spec(s, kind).emitters) do
				names[item.name] = true
			end
			local flashes = 0
			for _, name in ipairs(s.wards.FLASHES) do
				if names[name] then
					flashes += 1
				end
			end
			expect(flashes >= 2, kind .. " has flash emitters that reduced motion can drop")
		end
	end
)

add("data: hit bursts and spike bursts are counted in the particle bound", function(s)
	for _, kind in ipairs({ "prism", "bark" }) do
		local built = spec(s, kind)
		local plain = s.wards.worstBudget(built, nil, 1, 1)
		local counted = s.wards.worstBudget(built, interval(s, kind), 1, 1)
		expect(
			counted > plain,
			kind .. " counts the overlapping hit bursts (" .. counted .. " > " .. plain .. ")"
		)
		-- a shorter minimum interval would allow more bursts at once and cost more
		local fast = s.wards.worstBudget(built, 0.05, 1, 1)
		expect(fast > counted, kind .. " budget grows when hits may come faster")
	end
	local rime = spec(s, "rime")
	local count, window = events(s, "rime")
	expect(
		s.wards.worstBudget(rime, nil, count, window) > s.wards.worstBudget(rime, nil, 1, window),
		"overlapping spike bursts are counted"
	)
	expect(s.wards.hitCopies(0.5, 0.25) == 3, "0.5 s bursts every 0.25 s overlap 3 times")
	expect(s.wards.overlapping(12, 0.27, 0.55) == 12, "spikes spaced closely all overlap")
	expect(s.wards.overlapping(1, 1, 1) == 1, "one event")
end)

add(
	"data: invalid specs are reported (texture, NaN, lifetime, phase, host, hit, shake, veil, budget, light)",
	function(s)
		local function problems(kind: string, mutate: (any) -> ()): { string }
			local copy = deepClone(spec(s, kind))
			mutate(copy)
			local count, window = events(s, kind)
			return s.wards.validate(kind, copy, s.ember, count, window)
		end
		expect(#problems("prism", function(_) end) == 0, "control is valid")
		expect(#problems("prism", function(c)
			c.emitters[1].spec.texture = "rbxassetid://1"
		end) > 0, "unknown texture key")
		expect(#problems("prism", function(c)
			c.emitters[1].spec.rate = 0 / 0
		end) > 0, "NaN rate")
		expect(#problems("prism", function(c)
			c.emitters[1].spec.lifetime.max = 99
		end) > 0, "lifetime above the cap")
		expect(#problems("prism", function(c)
			c.emitters[1].phase = "nowhere"
		end) > 0, "unknown phase")
		expect(#problems("prism", function(c)
			c.emitters[1].host = "nowhere"
		end) > 0, "unknown host")
		expect(#problems("prism", function(c)
			for _, item in ipairs(c.emitters) do
				if item.phase == "hit" then
					item.spec.burst = 100
				end
			end
		end) > 0, "a hit burst that overflows the cap is reported")
		expect(#problems("rime", function(c)
			for _, item in ipairs(c.emitters) do
				if item.phase == "spike" then
					item.spec.burst = 100
				end
			end
		end) > 0, "a spike burst that overflows the cap is reported")
		expect(#problems("leaf", function(c)
			c.emitters[1].phase = "hit"
			c.emitters[1].host = "wall"
		end) > 0, "a hit emitter on a ward without hit() is reported")
		expect(#problems("prism", function(c)
			c.lights.body.brightness = 99
		end) > 0, "light brightness above the cap")
		expect(#problems("prism", function(c)
			c.lights.extra = { range = 10, brightness = 1, color = c.lights.body.color, flicker = 0 }
		end) > 0, "more lights than the cap")
		expect(#problems("prism", function(c)
			c.layers.bubble = 0.3
		end) > 0, "a near-opaque veil is reported")
		expect(#s.wards.validate("nowhere", spec(s, "prism"), s.ember, 1, 1) > 0, "unknown kind")
		-- the module-level numbers are checked too
		local saved = s.wards.hit.prism.minInterval
		s.wards.hit.prism.minInterval = 0.01
		local tooFast = s.wards.validate("prism", spec(s, "prism"), s.ember, 1, 1)
		s.wards.hit.prism.minInterval = saved
		expect(#tooFast > 0, "a minimum hit interval below 0.15 s is reported")
		local shake = s.wards.shake
		shake.prism = { peak = 0.3, duration = 0.3, near = 25, far = 100 }
		local shaken = s.wards.validate("prism", spec(s, "prism"), s.ember, 1, 1)
		shake.prism = nil
		expect(#shaken > 0, "a shake on a ward other than rime_ring is reported")
	end
)

-- Source guards -----------------------------------------------------------------------------------------------------------------

add(
	"source: SpellFxWards is strict, requires Core, Kit and ScreenFx, never another rig, and has no connection",
	function(s)
		local raw = s.read("src/client/SpellFxWards.luau")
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
		}) do
			expect(string.find(code, needle, 1, true) == nil, "SpellFxWards must not contain " .. needle)
		end
		for _, name in ipairs({ "SpellFxCore", "SpellFxKit", "ScreenFx" }) do
			expect(string.find(code, 'WaitForChild("' .. name .. '")', 1, true) ~= nil, "requires " .. name)
		end
		for _, name in ipairs({
			"SpellFxSpells",
			"SpellFxEmber",
			"SpellFxBolts",
			"SpellFxGround",
			"SpellFxHeals",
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
		expect(
			string.find(code, "local function newImpact", 1, true) == nil,
			"newImpact lives in the Kit only"
		)
		local _, hitUses = string.gsub(code, "newHits%(", "")
		expect(hitUses == 3, "hit handling exists once and is used by the two target shields only")
		local spells = strip(s.read("src/client/SpellFxSpells.luau"))
		for _, call in ipairs({ "Wards.prism", "Wards.rime", "Wards.bark", "Wards.leaf" }) do
			expect(
				string.find(spells, call, 1, true) ~= nil,
				"the prepare entry points hand over to " .. call
			)
		end
		for _, old in ipairs({
			'"Pane" .. i',
			'"Plate" .. i',
			'"Spike" .. i',
			'"WallBase"',
			"buildPrismWard",
			"prepareShield",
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
		"src/shared/Eldoria/SpellWardDefs.luau",
		"src/client/SpellFxWards.luau",
		"tests/shared/SpellWardCases.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	for _, needle in ipairs({
		"SpellFxWards",
		"SpellWardDefs",
		"prism_ward",
		"rime_ring",
		"bark_mantle",
		"leaf_wall",
	}) do
		expect(string.find(doc, needle, 1, true) ~= nil, "docs/FX-KIT.md mentions " .. needle)
	end
	local arch = s.read("docs/ARCHITECTURE.md")
	expect(
		string.find(arch, "src/client/SpellFxWards.luau", 1, true) ~= nil
			and string.find(arch, "src/shared/Eldoria/SpellWardDefs.luau", 1, true) ~= nil,
		"ARCHITECTURE.md BB-073 lists the files"
	)
	local bb = s.read("sys42/spec/wiki/building-blocks/BB-073-client-fx-kit-fire-water-lava-underwater.md")
	expect(string.find(bb, "SpellFxWards", 1, true) ~= nil, "BB-073 lists SpellFxWards")
	local run = s.read("tests/run.luau")
	expect(string.find(run, "SpellWardCases", 1, true) ~= nil, "tests/run.luau runs the cases")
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
	if id == "prism_ward" or id == "bark_mantle" then
		ctx.target = V.new(0, 4, -30)
	else
		ctx.center = V.new(0, 0, -30)
	end
	for key, value in pairs(extra or {}) do
		ctx[key] = value
	end
	return ctx
end

-- Emit calls of the emitter `name` hosted by the part `host`.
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

-- Plays to the end; returns { peak, parts, lights, shake, colour, veil } (veil = the faintest check: lowest veil transparency).
local function newSeen(): any
	return { peak = 0, parts = 0, lights = 0, shake = false, colour = false, veil = 1, emits = {} }
end

-- One frame of bookkeeping: particle bound, parts, lights, the screen effects, the veil and the Emit calls per emitter
-- (counted while the emitter lives: it is destroyed with the effect).
local function track(w: any, seen: any, id: string?)
	seen.peak = math.max(seen.peak, w.particleBound())
	seen.parts = math.max(seen.parts, countClass(w, "Part"))
	seen.lights = math.max(seen.lights, countClass(w, "PointLight"))
	-- the render step also drives the colour pulse: a shake is seen as the camera leaving its start (0, 10, 0)
	local at = w.camera.CFrame.Position
	seen.shake = seen.shake or at.X ~= 0 or at.Y ~= 10 or at.Z ~= 0
	seen.colour = seen.colour or w.lighting:FindFirstChild("EldoriaScreenFxColor") ~= nil
	local veil = if id ~= nil and VEIL[id] ~= nil then findPart(w, VEIL[id]) else nil
	if veil ~= nil then
		seen.veil = math.min(seen.veil, veil.Transparency)
	end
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

-- Frames of 1/60 s with bookkeeping.
local function advance(w: any, seen: any, seconds: number, id: string?)
	local passed = 0
	while passed < seconds do
		w.step(1 / 60)
		passed += 1 / 60
		track(w, seen, id)
	end
end

local function playThrough(
	w: any,
	handle: any,
	limit: number,
	id: string?,
	each: ((number) -> ())?,
	before: any?
): any
	local seen = before or newSeen()
	local passed = 0
	while handle.isActive() and passed < limit do
		w.step(1 / 30)
		passed += 1 / 30
		if each ~= nil then
			each(passed)
		end
		track(w, seen, id)
	end
	return seen
end

add(
	"world prism: panes, rims, veil, rings and motes; one formation, a shatter, one colour pulse and no shake",
	function(s)
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("prism_ward", context(w, "prism_ward"))
		expect(handle.isActive() and handle.hit ~= nil, "plays and offers hit()")
		local seen = newSeen()
		advance(w, seen, 0.2, "prism_ward")
		expect(findPart(w, "CastCore") == nil, "no caster tip without a source")
		advance(w, seen, 1.2, "prism_ward")
		for _, name in ipairs({
			"WardCenter",
			"WardHit",
			"Pane1",
			"PaneRim1",
			"WardVeil",
			"WardRingA",
			"WardMote1",
		}) do
			expect(findPart(w, name) ~= nil, name .. " exists")
		end
		expect(findPart(w, "Pane1").Transparency < 1, "the panes are visible once formed")
		seen = playThrough(w, handle, 12, "prism_ward", nil, seen)
		expect(seen.colour and not seen.shake, "one colour pulse and no shake")
		expect(seen.veil >= 0.8, "the veil never gets close to opaque (" .. seen.veil .. ")")
		expect(emitted(seen, "ReleaseFlash", "WardGather") == 1, "one release flash")
		expect(emitted(seen, "FormShock", "WardCenter") == 1, "one formation shock")
		expect(emitted(seen, "ShatterShards", "WardCenter") == 1, "one shatter burst")
		w.run(3)
		expectClean(w, "prism")
	end
)

add("world prism: a caster tip builds up the cast, swells a core and releases it once", function(s)
	for _, from in ipairs({ "vector", "tool" }) do
		local w = s.makeWorld()
		local V = w.Vector3
		local source = if from == "tool" then w.newTool(V.new(2, 5, -25)) else V.new(2, 5, -25)
		local handle = w.Spells.playSpell("prism_ward", context(w, "prism_ward", { from = source }))
		w.run(0.15, 1 / 60)
		expect(findPart(w, "CastCore") ~= nil, "the core swells at the tip (" .. from .. ")")
		playThrough(w, handle, 12)
		expect(emitsOf(w, "ReleaseFlash", "WardGather") == 1, "one release flash")
		expect(emitsOf(w, "ReleaseSparks", "WardGather") == 1, "one release burst")
		w.run(3)
		expectClean(w, "prism tip " .. from)
	end
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("prism_ward", context(w, "prism_ward", { from = "nonsense" }))
	expect(handle.isActive(), "an unusable from is ignored, the ward still plays")
	w.Spells.stopAll()
end)

add("world prism: the hosts, lights and motes follow a moving target", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local part = w.newPart(V.new(0, 4, -30))
	local handle = w.Spells.playSpell("prism_ward", { target = part })
	w.run(1.5, 1 / 60)
	local before = findPart(w, "WardCenter").CFrame.Position
	part.Position = V.new(12, 4, -30)
	w.run(0.3, 1 / 60)
	local after = findPart(w, "WardCenter").CFrame.Position
	expect(after.X > before.X + 10, "the host moved with the target")
	local mote = findPart(w, "WardMote1")
	expect(math.abs(mote.CFrame.Position.X - 12) < 10, "the motes orbit the new position")
	local light = findPart(w, "WardCenter"):FindFirstChild("SpellLight")
	expect(light ~= nil, "the light sits on the followed host")
	handle.stop()
	w.run(1)
	expectClean(w, "prism follow")
end)

add(
	"world rime: spikes with cores and shards, a burst at every base, ONE shake and ONE colour pulse",
	function(s)
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("rime_ring", context(w, "rime_ring"))
		expect(handle.isActive() and handle.hit == nil, "plays and has no hit()")
		local before = newSeen()
		advance(w, before, 1.3)
		for _, name in ipairs({
			"RimeField",
			"RimeEdge",
			"RimeDisc",
			"Spike1",
			"SpikeCore1",
			"SpikeShard1",
			"RimePulse",
		}) do
			expect(findPart(w, name) ~= nil, name .. " exists")
		end
		local spikes = s.catalog.spells.rime_ring.params.spikes
		local seen = playThrough(w, handle, 12, nil, nil, before)
		expect(
			emitted(seen, "SpikeChips", "RimeEdge") == spikes,
			"one chip burst per spike, got " .. emitted(seen, "SpikeChips", "RimeEdge")
		)
		expect(emitted(seen, "SpikeFrost", "RimeEdge") == spikes, "one frost burst per spike")
		expect(emitted(seen, "FormShock", "RimeCenter") == 1, "one formation shock")
		expect(seen.shake and seen.colour, "one shake and one colour pulse")
		w.run(3)
		expectClean(w, "rime")
	end
)

add("world rime: the ring stays at its fixed point when the anchor part moves", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local part = w.newPart(V.new(0, 3, -30))
	local handle = w.Spells.playSpell("rime_ring", { center = part, from = V.new(2, 5, -25) })
	w.run(0.5, 1 / 60)
	expect(findPart(w, "CastCore") ~= nil, "the tip build-up runs")
	local at = findPart(w, "RimeField").CFrame.Position
	part.Position = V.new(20, 3, -30)
	w.run(0.5, 1 / 60)
	expect(findPart(w, "RimeField").CFrame.Position.X == at.X, "fixed at the cast point")
	handle.stop()
	w.run(1)
	expectClean(w, "rime fixed")
end)

add("world bark: plates, flecks, motes and veil; no shake; hit() throws leaves and chips", function(s)
	local w = s.makeWorld()
	local handle =
		w.Spells.playSpell("bark_mantle", context(w, "bark_mantle", { from = w.Vector3.new(1, 5, -26) }))
	expect(handle.isActive() and handle.hit ~= nil, "plays and offers hit()")
	local before = newSeen()
	advance(w, before, 1.6)
	for _, name in ipairs({
		"MantleCenter",
		"MantleHit",
		"Plate1",
		"Sap1",
		"Fleck1",
		"MantleMote1",
		"MantleVeil",
		"MantleRing",
	}) do
		expect(findPart(w, name) ~= nil, name .. " exists")
	end
	local handleHit = handle.hit :: () -> ()
	handleHit()
	advance(w, before, 0.1)
	expect(emitsOf(w, "HitLeaves", "MantleHit") == 1, "a hit throws leaves")
	expect(emitsOf(w, "HitChips", "MantleHit") == 1, "a hit throws chips")
	local seen = playThrough(w, handle, 12, "bark_mantle", nil, before)
	expect(seen.colour and not seen.shake, "one colour pulse and no shake")
	expect(seen.veil >= 0.8, "the veil stays faint (" .. seen.veil .. ")")
	expect(emitted(seen, "ShatterBark", "MantleCenter") == 1, "one break burst")
	w.run(3)
	expectClean(w, "bark")
end)

add("world leaf: swirling leaves, stems, motes, veil and rings; no shake; no hit()", function(s)
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("leaf_wall", context(w, "leaf_wall"))
	expect(handle.isActive() and handle.hit == nil, "plays and has no hit()")
	local before = newSeen()
	advance(w, before, 1.5)
	for _, name in ipairs({
		"LeafWallHost",
		"Leaf1",
		"Leaf28",
		"Fleck1",
		"Stem1",
		"WallMote1",
		"WallVeil",
		"WallPulse",
	}) do
		expect(findPart(w, name) ~= nil, name .. " exists")
	end
	local seen = playThrough(w, handle, 12, "leaf_wall", nil, before)
	expect(seen.colour and not seen.shake, "one colour pulse and no shake")
	expect(seen.veil >= 0.9, "the veil stays faint (" .. seen.veil .. ")")
	expect(emitted(seen, "FadeLeaves", "LeafWallHost") == 1, "one fade burst")
	w.run(3)
	expectClean(w, "leaf")
end)

add("world: rapid hit() calls are rate limited, counted in the particle bound and stay clean", function(s)
	for _, id in ipairs({ "prism_ward", "bark_mantle" }) do
		local kind = if id == "prism_ward" then "prism" else "bark"
		local host = if id == "prism_ward" then "WardHit" else "MantleHit"
		local sparks = if id == "prism_ward" then "HitSparks" else "HitLeaves"
		local w = s.makeWorld()
		local radius = s.catalog.spells[id].params.maxRadius
		local handle = w.Spells.playSpell(id, context(w, id, { radius = radius }))
		w.run(1.6, 1 / 60)
		expect(emitsOf(w, sparks, host) == 0, "no hit burst before the first hit")
		local hit = handle.hit :: () -> ()
		local peak = 0
		local frames = 120
		for _ = 1, frames do
			hit()
			w.step(1 / 60)
			peak = math.max(peak, w.particleBound())
		end
		local seconds = frames / 60
		local bursts = emitsOf(w, sparks, host)
		local most = math.floor(seconds / s.wards.hit[kind].minInterval) + 1
		expect(bursts >= 2, id .. " reacts to hits (" .. bursts .. " bursts)")
		expect(
			bursts <= most,
			id .. " rate limited: " .. bursts .. " bursts in " .. seconds .. " s, at most " .. most
		)
		local cost = s.catalog.spells[id].budget.cost
		expect(
			peak <= s.wards.limits[kind].maxParticles and peak <= s.catalog.limits.particlesPerCost * cost,
			id .. " particle bound while hit rapidly: " .. peak
		)
		handle.stop()
		w.run(2)
		expectClean(w, id .. " rapid hits")
	end
end)

add("world: hits before the formation and during the outro start no burst", function(s)
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("prism_ward", context(w, "prism_ward"))
	local hit = handle.hit :: () -> ()
	w.run(0.1, 1 / 60)
	hit()
	w.run(0.1, 1 / 60)
	expect(emitsOf(w, "HitSparks", "WardHit") == 0, "a hit while the ward is still forming does nothing")
	local finish = handle.finish :: () -> ()
	w.run(1.5, 1 / 60)
	finish()
	w.run(0.2, 1 / 60)
	hit()
	w.run(0.1, 1 / 60)
	expect(emitsOf(w, "HitSparks", "WardHit") == 0, "a hit during the shatter does nothing")
	w.run(3)
	expectClean(w, "prism early hits")
end)

add("world: reduced motion has no shake, no pulse and no flashes, and a clean ending", function(s)
	for _, id in ipairs({ "prism_ward", "rime_ring", "bark_mantle", "leaf_wall" }) do
		local w = s.makeWorld()
		w.gui.ReducedMotionEnabled = true
		local handle = w.Spells.playSpell(id, context(w, id, { from = w.Vector3.new(2, 5, -25) }))
		local seen = playThrough(w, handle, 14)
		expect(not seen.shake and not seen.colour, id .. ": no shake and no pulse")
		expect(
			emitsOf(w, "ReleaseFlash", if id == "prism_ward" then "WardGather" else "x") == 0,
			id .. ": no release flash"
		)
		for _, item in ipairs(s.wards.FLASHES) do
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
	"world: caps at the largest radius - parts, lights and particles stay below the cap and 62 x cost",
	function(s)
		for _, id in ipairs({ "prism_ward", "rime_ring", "bark_mantle", "leaf_wall" }) do
			local kind = if id == "prism_ward"
				then "prism"
				elseif id == "rime_ring" then "rime"
				elseif id == "bark_mantle" then "bark"
				else "leaf"
			for _, reduced in ipairs({ false, true }) do
				local w = s.makeWorld()
				w.gui.ReducedMotionEnabled = reduced
				local limits = s.wards.limits[kind]
				local cost = s.catalog.spells[id].budget.cost
				local handle = w.Spells.playSpell(
					id,
					context(
						w,
						id,
						{ radius = s.catalog.spells[id].params.maxRadius, from = w.Vector3.new(0, 5, -25) }
					)
				)
				local hit = handle.hit
				local seen = playThrough(w, handle, 20, id, function(passed: number)
					if hit ~= nil and passed > 1.2 then
						hit()
					end
				end)
				expect(seen.peak > 20, id .. " emits particles (" .. seen.peak .. ")")
				expect(
					seen.peak <= limits.maxParticles and seen.peak <= s.catalog.limits.particlesPerCost * cost,
					id .. " particle bound " .. seen.peak
				)
				expect(
					seen.parts <= limits.maxParts,
					id .. " parts " .. seen.parts .. " above " .. limits.maxParts
				)
				expect(seen.lights <= limits.maxLights, id .. " lights " .. seen.lights)
				w.run(3)
				expectClean(w, id .. " caps")
			end
		end
	end
)

add("world: stop, stopAll and eviction in the middle leave no shake or colour behind", function(s)
	for _, id in ipairs({ "prism_ward", "rime_ring", "bark_mantle", "leaf_wall" }) do
		for _, how in ipairs({ "stop", "stopAll" }) do
			local w = s.makeWorld()
			local handle = w.Spells.playSpell(id, context(w, id))
			w.run(0.7, 1 / 60)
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
		for _, id in ipairs({ "prism_ward", "rime_ring", "bark_mantle", "leaf_wall" }) do
			local w = s.makeWorld()
			local part = w.newPart(w.Vector3.new(0, 3, -30))
			local ctx = if id == "prism_ward" or id == "bark_mantle"
				then { target = part }
				else { center = part }
			local handle = w.Spells.playSpell(id, ctx)
			w.run(0.5, 1 / 60)
			part:Destroy()
			w.run(14, 1 / 30)
			expect(not handle.isActive(), id .. " ends with its anchor")
			expectClean(w, id .. " anchor")
		end
	end
)

return cases
