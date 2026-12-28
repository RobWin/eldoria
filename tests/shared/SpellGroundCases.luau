--!strict
-- Tests for the shard_rain and thorn_grasp visuals: SpellGroundDefs (data, caps, validation against the ember texture
-- allowlist), source guards of SpellFxGround and the REAL SpellFxGround, SpellFxKit, ScreenFx, SpellFxCore and SpellFxSpells
-- in the fake client world of SpellFxWorld.
-- Subject: { ember, ground, screen, catalog, defs, makeWorld: () -> world, read: (string) -> string }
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
	table.insert(cases, { name = "Ground spells: " .. name, run = run })
end

local IDS = { shard = "shard_rain", thorn = "thorn_grasp" }

local function spec(s: any, kind: string): any
	return s.ground.build(kind, s.defs.elements[s.catalog.spells[IDS[kind]].element], s.ember)
end

-- The worst case of the cast: how many moving-host bursts (landings, vine feet) and over how many seconds.
local function events(s: any, kind: string): (number, number)
	local sp = s.catalog.spells[IDS[kind]]
	if kind == "shard" then
		return sp.params.shards, sp.phases[2].seconds - sp.params.fallTime
	end
	return sp.params.vines, sp.phases[1].seconds * 0.9 * 0.5
end

-- validate with the shared own textures (the ground specs use spell_glow, spell_shard, spell_frost_flipbook, ...)
local function validate(s: any, kind: string, built: any, count: number, window: number): { string }
	return s.ground.validate(
		kind,
		built,
		s.ember,
		count,
		window,
		s.textures.textures,
		s.textures.FLIPBOOK_KEYS
	)
end

-- Pure data ---------------------------------------------------------------------------------------------------------------------

add("data: both specs are valid, use only ember sprites and stay within their particle caps", function(s)
	for _, kind in ipairs({ "shard", "thorn" }) do
		local built = spec(s, kind)
		local count, window = events(s, kind)
		local problems = validate(s, kind, built, count, window)
		expect(#problems == 0, kind .. " valid: " .. tostring(problems[1]))
		local cost = s.catalog.spells[IDS[kind]].budget.cost
		local worst = s.ground.worstBudget(built, count, window)
		expect(
			worst <= s.ground.limits[kind].maxParticles
				and s.ground.limits[kind].maxParticles <= s.catalog.limits.particlesPerCost * cost,
			kind .. " worst-case budget " .. worst .. " within the cap and below 62 x cost"
		)
		expect(s.ground.timelineEnd(kind) <= s.ground.limits[kind].maxEnd, kind .. " timeline within the cap")
		for _, item in ipairs(built.emitters) do
			local shared = s.textures.textures[item.spec.texture]
			local path = s.ember.textures[item.spec.texture]
			expect(path ~= nil or shared ~= nil, item.name .. " has a known sprite key")
			expect(
				shared ~= nil
					or table.find(s.ember.ENGINE_TEXTURES, path) ~= nil
					or path == s.ember.LEGACY_TEXTURE,
				item.name .. " uses an allowlisted sprite"
			)
		end
	end
end)

add(
	"data: overlapping landings are counted (spaced bursts overlap, the bound is not the plain sum)",
	function(s)
		local built = spec(s, "shard")
		local count, window = events(s, "shard")
		local one = s.ground.particleBudget(built, nil)
		local worst = s.ground.worstBudget(built, count, window)
		expect(worst > one, "the worst case counts overlapping impacts (" .. worst .. " > " .. one .. ")")
		expect(worst < one + 14 * 40, "but not every landing at once")
		expect(s.ground.overlapping(14, 1.35, 0.6) == 6, "0.6 s bursts over 0.104 s spacing overlap 6 times")
		expect(s.ground.overlapping(14, 1.35, 99) == 14, "never more than the landings")
		expect(s.ground.overlapping(1, 1, 1) == 1, "one landing")
	end
)

add("data: invalid specs are reported (texture, NaN, lifetime, phase, host, budget, light)", function(s)
	local count, window = events(s, "shard")
	local function problems(mutate: (any) -> ()): { string }
		local copy = deepClone(spec(s, "shard"))
		mutate(copy)
		return validate(s, "shard", copy, count, window)
	end
	expect(#problems(function(_) end) == 0, "control is valid")
	expect(#problems(function(c)
		c.emitters[1].spec.texture = "rbxassetid://1"
	end) > 0, "unknown texture key")
	expect(#problems(function(c)
		c.emitters[1].spec.rate = 0 / 0
	end) > 0, "NaN rate")
	expect(#problems(function(c)
		c.emitters[1].spec.lifetime.max = 99
	end) > 0, "lifetime above the cap")
	expect(#problems(function(c)
		c.emitters[1].phase = "nowhere"
	end) > 0, "unknown phase")
	expect(#problems(function(c)
		c.emitters[1].host = "nowhere"
	end) > 0, "unknown host")
	expect(#problems(function(c)
		for _, item in ipairs(c.emitters) do
			if item.host == "impact" then
				item.spec.burst = 100
			end
		end
	end) > 0, "an impact burst that overflows the cap is reported")
	expect(#problems(function(c)
		c.lights.cloud.brightness = 99
	end) > 0, "light brightness above the cap")
	expect(#problems(function(c)
		c.lights.extra = { range = 10, brightness = 1, color = c.lights.cloud.color, flicker = 0 }
	end) > 0, "more lights than the cap")
	expect(#validate(s, "nowhere", spec(s, "shard"), 1, 1) > 0, "unknown kind")
end)

add("data: the screen numbers are small and the flash list names real emitters", function(s)
	for _, kind in ipairs({ "shard", "thorn" }) do
		expect(
			s.ground.shake[kind].peak <= 1 and s.ground.shake[kind].duration <= 0.5,
			kind .. " shake is small"
		)
		expect(
			s.ground.colour[kind].peak <= 0.6 and s.ground.colour[kind].duration <= 0.6,
			kind .. " pulse is short"
		)
		local names = {}
		for _, item in ipairs(spec(s, kind).emitters) do
			names[item.name] = true
		end
		local flashes = 0
		for _, name in ipairs(s.ground.FLASHES) do
			if names[name] then
				flashes += 1
			end
		end
		expect(flashes >= 2, kind .. " has flash emitters that reduced motion can drop")
	end
end)

-- Source guards -----------------------------------------------------------------------------------------------------------------

add(
	"source: SpellFxGround is strict, requires Core, Kit and ScreenFx, never Spells, Ember or Bolts, and has no connection",
	function(s)
		local raw = s.read("src/client/SpellFxGround.luau")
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
			expect(string.find(code, needle, 1, true) == nil, "SpellFxGround must not contain " .. needle)
		end
		for _, name in ipairs({ "SpellFxCore", "SpellFxKit", "ScreenFx" }) do
			expect(string.find(code, 'WaitForChild("' .. name .. '")', 1, true) ~= nil, "requires " .. name)
		end
		for _, name in ipairs({ "SpellFxSpells", "SpellFxEmber", "SpellFxBolts", "SpellFx" }) do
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
		local spells = strip(s.read("src/client/SpellFxSpells.luau"))
		expect(
			string.find(spells, "Ground.shard", 1, true) ~= nil
				and string.find(spells, "Ground.thorn", 1, true) ~= nil,
			"the prepare entry points stay in SpellFxSpells and hand the rig over"
		)
		expect(
			string.find(spells, 'Shard" .. i', 1, true) == nil,
			"the old shard solids are gone from SpellFxSpells"
		)
		local kit = strip(s.read("src/client/SpellFxKit.luau"))
		expect(string.find(kit, "newImpact", 1, true) ~= nil, "Kit has newImpact")
		local bolts = strip(s.read("src/client/SpellFxBolts.luau"))
		expect(
			string.find(bolts, "local function newImpact", 1, true) == nil
				and string.find(bolts, "Kit.newImpact", 1, true) ~= nil,
			"Bolts uses the Kit impact"
		)
	end
)

add("source: files are registered and documented", function(s)
	local inventory = s.read("scripts/validate-source-inventory.luau")
	for _, path in ipairs({
		"src/shared/Eldoria/SpellGroundDefs.luau",
		"src/client/SpellFxGround.luau",
		"tests/shared/SpellGroundCases.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	for _, needle in ipairs({ "SpellFxGround", "SpellGroundDefs", "shard_rain", "thorn_grasp" }) do
		expect(string.find(doc, needle, 1, true) ~= nil, "docs/FX-KIT.md mentions " .. needle)
	end
	local arch = s.read("docs/ARCHITECTURE.md")
	expect(
		string.find(arch, "src/client/SpellFxGround.luau", 1, true) ~= nil
			and string.find(arch, "src/shared/Eldoria/SpellGroundDefs.luau", 1, true) ~= nil,
		"ARCHITECTURE.md BB-073 lists the files"
	)
	local bb = s.read("sys42/spec/wiki/building-blocks/BB-073-client-fx-kit-fire-water-lava-underwater.md")
	expect(string.find(bb, "SpellFxGround", 1, true) ~= nil, "BB-073 lists SpellFxGround")
	local run = s.read("tests/run.luau")
	expect(string.find(run, "SpellGroundCases", 1, true) ~= nil, "tests/run.luau runs the cases")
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
	local ctx: any = { center = V.new(0, 0, -30), seed = 4 }
	if id == "thorn_grasp" then
		ctx.seed = 5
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

-- Plays to the end; returns { peakBound, peakParts, peakLights, sawShake, sawColour }.
local function playThrough(w: any, handle: any, limit: number): any
	local seen = { peak = 0, parts = 0, lights = 0, shake = false, colour = false }
	local passed = 0
	while handle.isActive() and passed < limit do
		w.step(1 / 30)
		passed += 1 / 30
		seen.peak = math.max(seen.peak, w.particleBound())
		seen.parts = math.max(seen.parts, countClass(w, "Part"))
		seen.lights = math.max(seen.lights, countClass(w, "PointLight"))
		seen.shake = seen.shake or w.binds.EldoriaScreenFx ~= nil
		seen.colour = seen.colour or w.lighting:FindFirstChild("EldoriaScreenFxColor") ~= nil
	end
	return seen
end

add(
	"world shard: telegraph disc, cloud, shards with trails, one burst per landing, frost marks, clean ending",
	function(s)
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("shard_rain", context(w, "shard_rain"))
		expect(handle.isActive(), "plays")
		w.run(0.3, 1 / 60)
		for _, name in ipairs({
			"FrostCloud",
			"ShardField",
			"ShardImpact",
			"ShardRune",
		}) do
			expect(findPart(w, name) ~= nil, name .. " exists in the telegraph")
		end
		expect(
			findPart(w, "CloudBody") == nil and findPart(w, "CloudPuff1") == nil,
			"the cloud is particles only (no flat ball parts)"
		)
		expect(findPart(w, "CastCore") == nil, "no caster tip without a source")
		local shards = s.catalog.spells.shard_rain.params.shards
		expect(countClass(w, "Trail") == shards, "one trail per shard")
		local seen = playThrough(w, handle, 2.9)
		expect(emitsOf(w, "ShardChips", "ShardImpact") == shards, "one chip burst per landing")
		expect(emitsOf(w, "ShardFlash", "ShardImpact") == shards, "one flash per landing")
		expect(emitsOf(w, "ShardMist", "ShardImpact") == shards, "one mist burst per landing")
		expect(seen.shake and seen.colour, "one shake and one colour pulse")
		w.run(3)
		expectClean(w, "shard")
	end
)

add("world shard: the caster tip builds up the cast and releases it once", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local handle = w.Spells.playSpell("shard_rain", context(w, "shard_rain", { from = V.new(2, 5, -25) }))
	w.run(0.4, 1 / 60)
	expect(findPart(w, "CastCore") ~= nil, "the core swells at the tip")
	expect(findPart(w, "ShardGather") ~= nil, "the gather host exists")
	playThrough(w, handle, 2.8)
	expect(emitsOf(w, "ReleaseFlash", "ShardGather") == 1, "one release flash")
	expect(emitsOf(w, "ReleaseFlakes", "ShardGather") == 1, "one release burst")
	w.run(3)
	expectClean(w, "shard tip")
end)

add("world shard: reduced motion has no shake, no pulse and no flashes, and a clean ending", function(s)
	local w = s.makeWorld()
	w.gui.ReducedMotionEnabled = true
	local handle =
		w.Spells.playSpell("shard_rain", context(w, "shard_rain", { from = w.Vector3.new(2, 5, -25) }))
	local seen = playThrough(w, handle, 3.2)
	expect(not seen.shake and not seen.colour, "no shake and no pulse")
	expect(emitsOf(w, "ShardFlash", "ShardImpact") == 0, "no landing flash")
	expect(emitsOf(w, "ReleaseFlash", "ShardGather") == 0, "no release flash")
	expect(emitsOf(w, "ShardChips", "ShardImpact") > 0, "the chips still burst")
	w.run(3)
	expectClean(w, "shard reduced")
end)

add(
	"world thorn: cracks, thick tapered vines with thorns and leaves, a burst at every foot, crumble, clean ending",
	function(s)
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("thorn_grasp", context(w, "thorn_grasp"))
		expect(handle.isActive(), "plays")
		w.run(0.3, 1 / 60)
		for _, name in ipairs({
			"ThornField",
			"ThornCenter",
			"ThornRune",
			"Vine1_1",
			"Thorn1_2",
			"Leaf1_1",
			"Clod1",
		}) do
			expect(findPart(w, name) ~= nil, name .. " exists")
		end
		expect(countClass(w, "Beam") >= 12 + 4, "two crack pieces per vine plus the rings")
		local vines = s.catalog.spells.thorn_grasp.params.vines
		local seen = playThrough(w, handle, 4.6)
		expect(emitsOf(w, "SoilBurst", "ThornVineHost") == vines, "a soil burst at every foot")
		expect(emitsOf(w, "DebrisSpray", "ThornVineHost") == vines, "a debris spray at every foot")
		expect(emitsOf(w, "CrumbleBits", "ThornVineHost") == vines, "every vine crumbles once")
		expect(emitsOf(w, "EruptShock", "ThornCenter") == 1, "one green pulse sprite")
		expect(seen.shake and seen.colour, "one shake and one colour pulse")
		w.run(3)
		expectClean(w, "thorn")
	end
)

add("world thorn: the first vine is thicker at the foot than at the tip", function(s)
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("thorn_grasp", context(w, "thorn_grasp"))
	for _ = 1, 120 do
		w.step(1 / 60)
	end
	local foot, tip = findPart(w, "Vine1_1"), findPart(w, "Vine1_5")
	expect(foot ~= nil and tip ~= nil, "segments exist")
	-- round vines: the cylinder axis is X, its thickness Y
	expect(foot.Size.Y > tip.Size.Y * 1.5, "tapered: " .. foot.Size.Y .. " vs " .. tip.Size.Y)
	expect(foot.Size.Y >= 0.6, "thick at the foot (" .. foot.Size.Y .. ")")
	handle.stop()
	w.run(1)
	expectClean(w, "thorn taper")
end)

add("world thorn: reduced motion drops shake, pulse and flashes", function(s)
	local w = s.makeWorld()
	w.gui.ReducedMotionEnabled = true
	local handle =
		w.Spells.playSpell("thorn_grasp", context(w, "thorn_grasp", { from = w.Vector3.new(1, 5, -26) }))
	local seen = playThrough(w, handle, 4.9)
	expect(not seen.shake and not seen.colour, "no shake and no pulse")
	expect(emitsOf(w, "EruptFlash", "ThornCenter") == 0, "no eruption flash")
	expect(emitsOf(w, "ReleaseFlash", "ThornGather") == 0, "no release flash")
	w.run(3)
	expectClean(w, "thorn reduced")
end)

add(
	"world: caps at the largest radius - parts, lights and particles stay below the cap and 62 x cost",
	function(s)
		for _, id in ipairs({ "shard_rain", "thorn_grasp" }) do
			local kind = if id == "shard_rain" then "shard" else "thorn"
			for _, reduced in ipairs({ false, true }) do
				local w = s.makeWorld()
				w.gui.ReducedMotionEnabled = reduced
				local limits = s.ground.limits[kind]
				local cost = s.catalog.spells[id].budget.cost
				local handle = w.Spells.playSpell(
					id,
					context(
						w,
						id,
						{ radius = s.catalog.spells[id].params.maxRadius, from = w.Vector3.new(0, 5, -25) }
					)
				)
				local seen = playThrough(w, handle, 20)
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
	for _, id in ipairs({ "shard_rain", "thorn_grasp" }) do
		for _, how in ipairs({ "stop", "stopAll" }) do
			local w = s.makeWorld()
			local handle = w.Spells.playSpell(id, context(w, id))
			local limit = if id == "shard_rain" then 1.0 else 0.9 -- the thorn pulse is at the release (0.7 s)
			w.run(limit, 1 / 60)
			expect(w.binds.EldoriaScreenFx ~= nil, id .. ": the shake is running")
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
		for _, id in ipairs({ "shard_rain", "thorn_grasp" }) do
			local w = s.makeWorld()
			local part = w.newPart(w.Vector3.new(0, 3, -30))
			local handle = w.Spells.playSpell(id, { center = part })
			w.run(0.4, 1 / 60)
			part:Destroy()
			w.run(12, 1 / 30)
			expect(not handle.isActive(), id .. " ends with its anchor")
			expectClean(w, id .. " anchor")
		end
	end
)

-- Restyle: pure rules, own textures, rune circles, release timing ------------------------------------------------------------

add("pure: charge, rise, rune size, transparencies and the ground height rule", function(s)
	local g = s.ground
	expect(g.chargeProgress(0, 0.9) == 0 and g.chargeProgress(0.45, 0.9) == 0.5, "charge runs 0..1")
	expect(g.chargeProgress(2, 0.9) == 1 and g.chargeProgress(-1, 0.9) == 0, "charge is clamped")
	expect(g.chargeProgress(0.1, 0) == 1, "no first phase: already charged")
	expect(g.riseProgress(0.5, 0.7, 0.63) == 0, "nothing rises before the release")
	expect(math.abs(g.riseProgress(0.7 + 0.315, 0.7, 0.63) - 0.5) < 1e-9, "half way through the rise")
	expect(g.riseProgress(9, 0.7, 0.63) == 1, "risen")
	expect(g.riseProgress(0.8, 0.7, 0) == 1 and g.riseProgress(0.6, 0.7, 0) == 0, "zero window is a step")
	expect(g.runeHalf("shard", 7) == 7 * g.rune.shard.reach, "the rune covers the radius (x reach)")
	expect(g.runeHalf("thorn", 0.2) == 1, "never below one stud")
	local base = g.rune.shard.transparency
	expect(math.abs(g.runeTransparency(base, 1, 0) - base) < 1e-9, "full charge shows the base")
	expect(g.runeTransparency(base, 0, 0) > 0.9, "faint at the start of the charge")
	expect(g.runeTransparency(base, 1, 1) == 1, "gone at the end")
	expect(
		g.casterTransparency(base, 1, nil, 0.4) == g.runeTransparency(base, 1, 0),
		"caster rune while charging"
	)
	expect(
		g.casterTransparency(base, 1, 0.4, 0.4) == 1 and g.casterTransparency(base, 1, 9, 0.4) == 1,
		"caster rune fades out"
	)
	expect(g.casterTransparency(base, 1, 0, 0) == 1, "zero fade is instant")
	expect(g.groundHeightFor(5, -1) == -1, "groundY wins")
	expect(g.groundHeightFor(5, nil) == 5, "no groundY: the point's own height")
	expect(g.groundHeightFor(5, 0 / 0) == 5, "NaN groundY is ignored")
	expect(g.RISE_FRACTION > 0 and g.RISE_FRACTION <= 1, "rise window fraction")
end)

add("data: own textures, flipbooks and the frozen first emitter of shard_rain", function(s)
	local shard, thorn = spec(s, "shard"), spec(s, "thorn")
	local first = shard.emitters[1]
	expect(
		first.name == "FrostSuck"
			and first.spec.flipbook == nil
			and s.textures.textures[first.spec.texture] == nil,
		"emitters[1] of shard_rain stays an engine, non-flipbook emitter"
	)
	local books, own = 0, 0
	for _, built in ipairs({ shard, thorn }) do
		for _, item in ipairs(built.emitters) do
			local key = item.spec.texture
			if s.textures.textures[key] ~= nil then
				own += 1
				expect(
					item.spec.brightness ~= nil and item.spec.rotation ~= nil,
					item.name .. " brightness and rotation"
				)
				expect(
					(s.textures.FLIPBOOK_KEYS[key] == true) == (item.spec.flipbook ~= nil),
					item.name .. " flipbook only on a sheet"
				)
				if item.spec.flipbook ~= nil then
					books += 1
				end
			end
		end
	end
	expect(
		books >= 1 and own >= 8,
		"uses the shared sprites (" .. own .. ") and a flipbook (" .. books .. ")"
	)
	local names = {}
	for _, item in ipairs(shard.emitters) do
		names[item.name] = item.spec.texture
	end
	expect(
		names.ShardBook == "spell_frost_flipbook" and names.ShardSplinters == "spell_shard",
		"ice burst textures"
	)
	expect(names.ShardChips == "spell_spark", "splinter streaks use the spark")
	local leaf, vine = false, false
	for _, item in ipairs(thorn.emitters) do
		leaf = leaf or item.spec.texture == "spell_leaf"
		vine = vine or item.spec.texture == "spell_vine"
	end
	expect(leaf and vine, "thorn_grasp throws leaves and curls tendrils")
	for _, kind in ipairs({ "shard", "thorn" }) do
		expect(
			s.textures.RUNE_KEYS[s.ground.rune[kind].texture] == true,
			kind .. " rune circle is a rune texture"
		)
		expect(
			#validate(s, kind, spec(s, kind), events(s, kind)) == 0,
			kind .. " validates with the shared maps"
		)
	end
	local bad = deepClone(shard)
	bad.emitters[2].spec.brightness = nil
	local count, window = events(s, "shard")
	expect(#validate(s, "shard", bad, count, window) > 0, "an own texture without brightness is reported")
end)

add("source: SpellFxGround uses the kit helpers for runes, latch, ground frame and tapers", function(s)
	local code = strip(s.read("src/client/SpellFxGround.luau"))
	for _, needle in ipairs({
		"Kit.addDisc",
		"Kit.newLatch",
		"Kit.latch",
		"Kit.groundFrame",
		"Kit.poseFlat",
		"Kit.discAlpha",
		"Kit.addTaper",
		"Kit.placeTaper",
		"Kit.hideTaper",
		"Kit.spriteMap",
		"groundHeightFor",
	}) do
		expect(string.find(code, needle, 1, true) ~= nil, "uses " .. needle)
	end
	expect(string.find(code, 'addBeamLine(entry, "CastThread"', 1, true) == nil, "the cast thread is a taper")
end)

local function runeAt(w: any, name: string): any
	local part = findPart(w, name)
	expect(part ~= nil, name .. " exists")
	return part.CFrame.Position
end

add(
	"world shard: the frost rune lies at groundY, stays put and fades out; release at the end of the first phase",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local handle = w.Spells.playSpell(
			"shard_rain",
			context(w, "shard_rain", { from = V.new(2, 5, -25), groundY = -0.5 })
		)
		w.run(0.2, 1 / 60)
		local first = runeAt(w, "ShardRune")
		expect(
			math.abs(first.Y - (-0.5 + 0.15)) < 1e-6,
			"the target rune lies on groundY (" .. first.Y .. ")"
		)
		expect(math.abs(first.X) < 1e-6 and math.abs(first.Z - -30) < 1e-6, "at the target x/z")
		local feet = runeAt(w, "CasterRune")
		expect(math.abs(feet.Y - (-0.5 + 0.15)) < 1e-6, "the caster rune lies on groundY too")
		expect(math.abs(feet.X - 2) < 1e-6 and math.abs(feet.Z - -25) < 1e-6, "under the staff tip")
		expect(findPart(w, "CastThread") ~= nil, "a tapered thread from the tip")
		w.run(0.6, 1 / 60) -- t = 0.8: still charging
		expect(emitsOf(w, "ReleaseFlash", "ShardGather") == 0, "no release before the end of the first phase")
		expect(emitsOf(w, "ShardChips", "ShardImpact") == 0, "nothing has landed yet")
		w.run(0.2, 1 / 60) -- t = 1.0: the release at 0.9 has happened
		expect(emitsOf(w, "ReleaseFlash", "ShardGather") == 1, "one release flash right after 0.9 s")
		w.run(1.0, 1 / 60)
		local later = runeAt(w, "ShardRune")
		expect((later - first).Magnitude < 1e-6, "the rune never travels")
		expect((runeAt(w, "CasterRune") - feet).Magnitude < 1e-6, "the caster rune never travels")
		handle.stop()
		w.run(1)
		expectClean(w, "shard rune")
	end
)

add("world shard: without a groundY the rune lies at the point's own height", function(s)
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("shard_rain", context(w, "shard_rain"))
	w.run(0.2, 1 / 60)
	expect(math.abs(runeAt(w, "ShardRune").Y - 0.15) < 1e-6, "ground height of the point + the lift")
	expect(findPart(w, "CasterRune") == nil and findPart(w, "CastThread") == nil, "no caster without a tip")
	handle.stop()
	w.run(1)
	expectClean(w, "shard rune plain")
end)

add(
	"world thorn: charge first (rune, cracks, tip), release exactly at 0.7 s, then the vines rise",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local handle = w.Spells.playSpell(
			"thorn_grasp",
			context(w, "thorn_grasp", { from = V.new(1, 5, -26), groundY = -0.5 })
		)
		w.run(0.3, 1 / 60)
		local rune = runeAt(w, "ThornRune")
		expect(math.abs(rune.Y - (-0.5 + 0.15)) < 1e-6, "the nature rune lies on groundY (" .. rune.Y .. ")")
		expect(
			findPart(w, "CasterRune") ~= nil and findPart(w, "CastThread") ~= nil,
			"caster rune and thread"
		)
		w.run(0.35, 1 / 60) -- t = 0.65
		expect(emitsOf(w, "ReleaseFlash", "ThornGather") == 0, "no release during the charge")
		expect(emitsOf(w, "EruptShock", "ThornCenter") == 0, "no eruption during the charge")
		expect(findPart(w, "Vine1_1").Transparency == 1, "the vines have not risen yet")
		expect(w.binds.EldoriaScreenFx == nil, "no shake before the release")
		w.run(0.15, 1 / 60) -- t = 0.8
		expect(emitsOf(w, "ReleaseFlash", "ThornGather") == 1, "one release flash at 0.7 s")
		expect(emitsOf(w, "EruptShock", "ThornCenter") == 1, "the green pulse at the release")
		expect(w.binds.EldoriaScreenFx ~= nil, "the one shake starts at the release")
		w.run(1.0, 1 / 60) -- t = 1.8: the vines stand
		expect(findPart(w, "Vine1_1").Transparency < 1, "the vines have risen")
		expect((runeAt(w, "ThornRune") - rune).Magnitude < 1e-6, "the rune never travels")
		handle.stop()
		w.run(1)
		expectClean(w, "thorn charge")
	end
)

return cases
