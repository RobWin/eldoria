--!strict
-- Tests for the ember_lance visual: SpellEmberDefs (data, texture allowlist, caps, timeline), ScreenFxLogic (shake and
-- pulse strength, strongest wins, distance), and the REAL SpellFxEmber, ScreenFx, SpellFxCore and SpellFxSpells against
-- the fake client world of SpellFxWorld (instances, Heartbeat, render steps, clock).
-- Subject: { ember, screen, hitFeedback, catalog, defs, makeWorld: () -> world, read: (string) -> string }
-- Source guards that were extended on purpose: the engine texture allowlist (explicit list below, SpellFxDefs.textures and
-- its "subset of the FX kit" test are untouched) and the part/particle/light caps of one lance.
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, epsilon: number?): boolean
	return math.abs(a - b) <= (epsilon or 1e-9)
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

local function has(list: { string }, needle: string): boolean
	for _, item in ipairs(list) do
		if string.find(item, needle, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function strip(source: string): string
	local out = string.gsub(source, "%-%-%[%[.-%]%]", "")
	out = string.gsub(out, "%-%-[^\n]*", "")
	return out
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "Ember lance: " .. name, run = run })
end

local ALLOWED = {
	"rbxasset://textures/particles/explosion01_core_main.dds",
	"rbxasset://textures/particles/explosion01_shockwave_main.dds",
	"rbxasset://textures/particles/explosion01_smoke_main.dds",
	"rbxasset://textures/particles/explosion01_implosion_main.dds",
	"rbxasset://textures/particles/fire_main.dds",
	"rbxasset://textures/particles/fire_sparks_main.dds",
	"rbxasset://textures/particles/forcefield_vortex_main.dds",
	"rbxasset://textures/particles/forcefield_glow_main.dds",
	"rbxasset://textures/particles/sparkles_main.dds",
}

local function firePalette(s: any): any
	return s.defs.elements.fire
end

-- Pure data -------------------------------------------------------------------------------------------------------------------

add(
	"data: the spec is valid and the texture allowlist is the explicit list (plus the legacy smoke underlay)",
	function(s)
		local spec = s.ember.build(firePalette(s))
		expect(#s.ember.validate(spec) == 0, "valid: " .. tostring(s.ember.validate(spec)[1]))
		expect(#s.ember.ENGINE_TEXTURES == #ALLOWED, "allowlist length")
		for _, path in ipairs(ALLOWED) do
			expect(table.find(s.ember.ENGINE_TEXTURES, path) ~= nil, path .. " is on the allowlist")
		end
		for key, value in pairs(s.ember.textures) do
			expect(string.find(value, "rbxasset://textures/particles/", 1, true) == 1, key .. " is built in")
			expect(string.find(value, "rbxassetid", 1, true) == nil, key .. " is no asset id")
			expect(
				table.find(ALLOWED, value) ~= nil or value == s.ember.LEGACY_TEXTURE,
				key .. " is allowlisted or the legacy sprite"
			)
		end
		-- a layer under every engine sprite: the three legacy sprites are still used
		local used: { [string]: boolean } = {}
		for _, item in ipairs(spec.emitters) do
			used[item.spec.texture] = true
		end
		expect(used.flame and used.sparkle and used.smoke, "the legacy sprites stay layered underneath")
		-- the legacy kit sprites are unchanged
		for _, value in pairs(s.defs.textures) do
			expect(string.find(value, "explosion01", 1, true) == nil, "SpellFxDefs.textures is untouched")
		end
	end
)

add("data: validate catches a foreign texture, a long particle, a big budget and a late timeline", function(s)
	local function problems(change: (any) -> ()): { string }
		local spec = deepClone(s.ember.build(firePalette(s)))
		change(spec)
		return s.ember.validate(spec)
	end
	expect(
		has(
			problems(function(spec)
				spec.emitters[1].spec.texture = "nope"
			end),
			"unknown texture"
		),
		"unknown texture key"
	)
	expect(
		has(
			problems(function(spec)
				spec.emitters[1].spec.lifetime.max = 3
			end),
			"lifetime above"
		),
		"particle life above 2.4 s"
	)
	expect(
		has(
			problems(function(spec)
				spec.emitters[1].spec.rate = 5000
			end),
			"particle budget"
		),
		"too many particles"
	)
	expect(
		has(
			problems(function(spec)
				spec.emitters[2].spec.drag = -1
			end),
			"drag"
		),
		"negative drag"
	)
	local saved = s.ember.timeline.scorchEnd
	s.ember.timeline.scorchEnd = 2.7
	local late = s.ember.validate(s.ember.build(firePalette(s)))
	s.ember.timeline.scorchEnd = saved
	expect(has(late, "burst phase"), "a timeline longer than the burst phase")
	expect(#s.ember.validate(s.ember.build(firePalette(s))) == 0, "restored")
end)

add(
	"data: caps - at most 500 particles, 30 parts, 2 lights; the timeline fits the 2.8 s burst phase",
	function(s)
		local spec = s.ember.build(firePalette(s))
		local limits = s.ember.limits
		expect(s.ember.particleBudget(spec) <= 500, "particle budget " .. s.ember.particleBudget(spec))
		expect(
			limits.maxParticles == 500 and limits.maxParts == 30 and limits.maxLights == 2,
			"caps are 500/30/2"
		)
		local lights = 0
		for _ in pairs(spec.lights) do
			lights += 1
		end
		expect(lights == 2, "two lights")
		for _, item in ipairs(spec.emitters) do
			expect(item.spec.lifetime.max <= 2.4, item.name .. " lives at most 2.4 s")
			expect(
				item.spec.lightInfluence == 0 or item.spec.lightEmission < 0.5,
				item.name .. " fire does not take scene light"
			)
		end
		local burst = s.catalog.spells.ember_lance.phases[3]
		expect(
			burst.name == "burst" and burst.seconds == limits.burstSeconds,
			"the catalogue burst phase is 2.8 s"
		)
		expect(
			s.ember.timelineEnd() <= limits.maxEndOfBurst and limits.maxEndOfBurst < burst.seconds,
			"timeline fits"
		)
		expect(spec.debris.maxLife <= s.ember.timeline.debrisMax, "debris ends inside the timeline")
		expect(
			s.ember.shake.impact.duration < burst.seconds and s.ember.colour.duration < burst.seconds,
			"shake and colour fit"
		)
		expect(spec.debris.count + 22 <= limits.maxParts, "debris keeps the parts under the cap")
	end
)

add("data: catalogue - 80 studs/s fits the duration, the cost lets at most 3 run at once", function(s)
	local row = s.catalog.spells.ember_lance
	expect(row.params.speed >= 70 and row.params.speed <= 90, "70..90 studs/s")
	expect(row.phases[1].seconds <= 0.6 and row.phases[1].seconds >= 0.5, "cast 0.5..0.6 s")
	local fixed = row.phases[1].seconds + row.phases[3].seconds + row.params.maxRange / row.params.speed
	expect(fixed <= row.duration, "the longest flight fits the duration")
	local limits = s.catalog.limits
	expect(math.floor(limits.maxTotalCost / row.budget.cost) == 3, "three lances fill the budget")
	expect(#s.catalog.validate(s.defs.elements) == 0, "the catalogue is valid")
end)

add("screen logic: shake decays like HitFeedback, scales with distance, strongest wins", function(s)
	local L = s.screen
	for _, elapsed in ipairs({ 0, 0.05, 0.1, 0.2, 0.22, 0.3 }) do
		expect(
			near(
				L.shakeStrength(0.6, elapsed, 0.22, nil, 0, 0),
				s.hitFeedback.shakeAmplitude(0.6, elapsed, 0.22)
			),
			"same curve as HitFeedback at " .. elapsed
		)
	end
	expect(L.shakeStrength(1, 0, 0.5, 10, 25, 110) == 1, "full strength within near")
	expect(near(L.shakeStrength(1, 0, 0.5, 67.5, 25, 110), 0.5), "half way is half")
	expect(
		L.shakeStrength(1, 0, 0.5, 110, 25, 110) == 0 and L.shakeStrength(1, 0, 0.5, 500, 25, 110) == 0,
		"none beyond far"
	)
	expect(L.shakeStrength(1, 0.5, 0.5, nil, 0, 0) == 0, "none after the duration")
	expect(
		L.shakeStrength(0 / 0, 0, 0.5, nil, 0, 0) == 0 and L.shakeStrength(1, 0, -1, nil, 0, 0) == 0,
		"bad numbers are 0"
	)
	local requests = {
		{ peak = 0.3, start = 0, duration = 1, near = 0, far = 0 },
		{ peak = 0.9, start = 0, duration = 1, near = 0, far = 0 },
		{ peak = 0.5, start = 0, duration = 1, near = 0, far = 0 },
	}
	local value, at = L.strongest(requests, "shake", 0, nil)
	expect(value == 0.9 and at == 2, "the strongest wins, no sum")
	local far =
		{ { peak = 5, start = 0, duration = 1, origin = { x = 500, y = 0, z = 0 }, near = 10, far = 50 } }
	expect(L.strongest(far, "shake", 0, { x = 0, y = 0, z = 0 }) == 0, "a far origin shakes nothing")
	expect(L.strongest({}, "shake", 0, nil) == 0, "no request is 0")
	expect(
		L.pulseAlpha(0, 0.05, 0.6) == 0 and L.pulseAlpha(0.05, 0.05, 0.6) == 1,
		"the pulse rises to 1 in the attack"
	)
	expect(L.pulseAlpha(0.6, 0.05, 0.6) == 0 and L.pulseAlpha(0.3, 0.05, 0.6) < 1, "and falls to 0")
	expect(L.pulseAlpha(-1, 0.05, 0.6) == 0 and L.pulseAlpha(0 / 0, 0.05, 0.6) == 0, "bad times are 0")
end)

add("data: own textures - a separate catalogued map, flipbook and brightness on every own layer", function(s)
	local own = s.ember.ownTextures
	local catalog = s.read("assets/catalog/roblox-asset-ids.md")
	local notices = s.read("THIRD-PARTY-NOTICES.md")
	local count = 0
	for key, value in pairs(own) do
		count += 1
		local id = string.match(value, "^rbxassetid://(%d+)$")
		expect(id ~= nil, key .. " is an rbxassetid")
		expect(string.find(catalog, id :: string, 1, true) ~= nil, key .. " id is in the asset catalog")
		expect(string.find(notices, id :: string, 1, true) ~= nil, key .. " id is in THIRD-PARTY-NOTICES.md")
		expect(s.ember.textures[key] == nil, key .. " is not in the built-in map the other spells use")
	end
	expect(count == 7, "seven own textures")
	for _, value in pairs(s.ember.textures) do
		expect(string.find(value, "rbxassetid", 1, true) == nil, "the built-in map has no asset id")
	end
	local spec = s.ember.build(firePalette(s))
	expect(#s.ember.validate(spec) == 0, "valid: " .. tostring(s.ember.validate(spec)[1]))
	local usedOwn, engineFallback = {}, {}
	for _, item in ipairs(spec.emitters) do
		local sp = item.spec
		if own[sp.texture] ~= nil then
			usedOwn[sp.texture] = true
			expect(
				sp.brightness ~= nil and sp.brightness > 0 and sp.brightness <= 4,
				item.name .. " brightness"
			)
			expect(sp.rotation ~= nil, item.name .. " has an explicit rotation")
			expect(
				(sp.flipbook ~= nil) == (s.ember.FLIPBOOK_KEYS[sp.texture] == true),
				item.name .. " flipbook only on the sheets"
			)
			if sp.flipbook ~= nil then
				expect(
					sp.flipbook.layout == "Grid4x4" and sp.flipbook.mode == "OneShot",
					item.name .. " is a Grid4x4 OneShot flipbook"
				)
			end
		else
			engineFallback[sp.texture] = true
			expect(
				sp.flipbook == nil and sp.brightness == nil,
				item.name .. " engine layers have no flipbook"
			)
		end
	end
	for _, key in ipairs({ "flameBook", "fireBook", "smokeBook", "glowTex", "sparkTex", "ringTex" }) do
		expect(usedOwn[key] == true, key .. " is used by an emitter")
	end
	expect(own.runeTex ~= nil and usedOwn.runeTex == nil, "the rune sheet is only a Beam disc texture")
	for _, key in ipairs({ "flame", "glow", "sparkle", "smoke", "shockwave", "core", "implosion" }) do
		expect(engineFallback[key] == true, "an engine layer stays underneath: " .. key)
	end
	for _, name in ipairs({ "Fireball", "FlameBody", "ShockSprite", "DustRing", "HeadGlow", "CastGlow" }) do
		local found = false
		for _, item in ipairs(spec.emitters) do
			found = found or item.name == name
		end
		expect(found, name .. " (engine fallback) is still there")
	end
	expect(s.ember.particleBudget(spec) <= 496, "within 62 x cost 8 (" .. s.ember.particleBudget(spec) .. ")")
	local function problems(change: (any) -> ()): { string }
		local copy = deepClone(s.ember.build(firePalette(s)))
		change(copy)
		return s.ember.validate(copy)
	end
	local function findItem(copy: any, name: string): any
		for _, item in ipairs(copy.emitters) do
			if item.name == name then
				return item.spec
			end
		end
		error("no " .. name)
	end
	expect(
		has(
			problems(function(c)
				findItem(c, "FlameTongue").flipbook = nil
			end),
			"flipbook"
		),
		"a sheet without a flipbook"
	)
	expect(
		has(
			problems(function(c)
				findItem(c, "FlameTongue").brightness = nil
			end),
			"brightness"
		),
		"an own layer without brightness"
	)
	expect(
		has(
			problems(function(c)
				findItem(c, "FlameTongue").rotation = nil
			end),
			"rotation"
		),
		"an own layer without a rotation"
	)
	expect(
		has(
			problems(function(c)
				findItem(c, "EmberSparks").flipbook = findItem(c, "FlameTongue").flipbook
			end),
			"single-image"
		),
		"a flipbook on a single image"
	)
	expect(
		has(
			problems(function(c)
				findItem(c, "FlameBody").brightness = 2
			end),
			"only for own textures"
		),
		"brightness on an engine layer"
	)
	-- the shared checker without the own map rejects an own key (the other spells never pass it)
	local item =
		{ name = "x", phase = "cast", host = "body", spec = findItem(deepClone(spec), "EmberSparks") }
	local list: { string } = {}
	s.ember.emitterProblems(item, s.ember.PHASES, s.ember.HOSTS, s.ember.limits, list)
	expect(has(list, "unknown texture"), "without the own map an own key is unknown")
end)

-- Source guards -----------------------------------------------------------------------------------------------------------------

add("source: one render-step owner after the camera, translation only, shared with HitFeedback", function(s)
	local raw = s.read("src/client/ScreenFx.luau")
	local code = strip(raw)
	expect(string.find(raw, "--!strict", 1, true) == 1, "strict")
	expect(string.find(code, "BindToRenderStep", 1, true) ~= nil, "a render step")
	expect(
		string.find(code, "Enum.RenderPriority.Camera.Value + 2", 1, true) ~= nil,
		"after the camera and MouseAim (Camera + 1)"
	)
	expect(string.find(code, "UnbindFromRenderStep", 1, true) ~= nil, "unbinds when idle")
	for _, needle in ipairs({
		"FieldOfView",
		"CameraOffset",
		"Heartbeat",
		"Raycast",
		"task.",
		"while ",
		"RenderStepped",
		"Remote",
		"Damage",
	}) do
		expect(string.find(code, needle, 1, true) == nil, "ScreenFx must not contain " .. needle)
	end
	expect(
		select(2, string.gsub(code, 'Instance%.new%("ColorCorrectionEffect"%)', "")) == 1,
		"one colour effect, created by us"
	)
	expect(string.find(code, "FindFirstChild", 1, true) == nil, "never touches an existing effect")
	expect(
		string.find(code, "UnderwaterState.isSubmerged", 1, true) ~= nil,
		"off while the camera is submerged"
	)
	local hit = strip(s.read("src/client/EldoriaHitFeedback.client.luau"))
	expect(string.find(hit, "ScreenFx.shake", 1, true) ~= nil, "HitFeedback uses the shared shake owner")
	expect(string.find(hit, "cam.CFrame", 1, true) == nil, "HitFeedback no longer writes the camera itself")
end)

add(
	"source: the ember rig has no connection, no raycast, no camera property and keeps its cleanup",
	function(s)
		local raw = s.read("src/client/SpellFxEmber.luau")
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
			expect(string.find(code, needle, 1, true) == nil, "SpellFxEmber must not contain " .. needle)
		end
		expect(
			string.find(code, "Core.addCleanup", 1, true) ~= nil
				and string.find(code, "ScreenFx.cancel", 1, true) ~= nil,
			"cleanup"
		)
		expect(
			string.find(code, "EmberDefs.textures", 1, true) ~= nil,
			"sprites come from the allowlisted map"
		)
		local spells = strip(s.read("src/client/SpellFxSpells.luau"))
		expect(string.find(spells, "Ember.rig", 1, true) ~= nil, "ember_lance has its own rig")
		expect(
			string.find(spells, "prepareProjectile(ctx, spell, Bolts.moon)", 1, true) ~= nil,
			"moon_crescent has its own rig (SpellFxBolts), the old shared rig is gone"
		)
		expect(string.find(spells, "projectileRig", 1, true) == nil, "no shared projectile rig is left")
	end
)

add("source: files are registered", function(s)
	local inventory = s.read("scripts/validate-source-inventory.luau")
	for _, path in ipairs({
		"src/shared/Eldoria/SpellEmberDefs.luau",
		"src/shared/Eldoria/ScreenFxLogic.luau",
		"src/client/ScreenFx.luau",
		"src/client/SpellFxEmber.luau",
		"tests/shared/SpellEmberCases.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	for _, needle in ipairs({
		"ember_lance",
		"ScreenFx",
		"SpellEmberDefs",
		"groundY",
		"UNDOCUMENTED",
		"ColorCorrection",
	}) do
		expect(string.find(doc, needle, 1, true) ~= nil, "docs/FX-KIT.md mentions " .. needle)
	end
end)

-- Fake world --------------------------------------------------------------------------------------------------------------------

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

local function newLance(w: any, extra: any?): (any, { arrivedAt: number? })
	local V = w.Vector3
	local state: { arrivedAt: number? } = { arrivedAt = nil }
	local ctx: any = {
		from = V.new(0, 5, -30),
		to = V.new(0, 5, -70),
		onArrive = function()
			state.arrivedAt = w.clock.now
		end,
	}
	for key, value in pairs(extra or {}) do
		ctx[key] = value
	end
	return w.Spells.playSpell("ember_lance", ctx), state
end

-- Steps frames until the lance has arrived (the impact); false when it never does.
local function runToImpact(w: any, state: { arrivedAt: number? }): boolean
	for _ = 1, 600 do
		w.step(1 / 60)
		if state.arrivedAt ~= nil then
			return true
		end
	end
	return false
end

local function findPart(w: any, name: string): any
	return w.folder() and w.folder():FindFirstChild(name, true)
end

add("world: the lance runs all phases, creates only its own instances and cleans up completely", function(s)
	for _, reduced in ipairs({ false, true }) do
		local w = s.makeWorld()
		w.gui.ReducedMotionEnabled = reduced
		local handle, state = newLance(w, { seed = 7 })
		expect(handle.isActive(), "starts")
		expect(w.connections() == 1, "one frame connection")
		expect(
			findPart(w, "EmberImpact") ~= nil and findPart(w, "SpellBurst") == nil,
			"own rig, not the shared burst"
		)
		expect(findPart(w, "LanceFinA") == nil, "no legacy fins")
		expect(runToImpact(w, state), "arrives")
		w.run(8)
		expect(not handle.isActive(), "ends on its own")
		expectClean(w, "full run" .. (if reduced then " (reduced)" else ""))
	end
end)

add("world: caps - parts, lights, particle sources of one lance", function(s)
	local w = s.makeWorld()
	local _, state = newLance(w, { groundY = 0, seed = 3 })
	local maxParts, maxLights = 0, 0
	for _ = 1, 600 do
		w.step(1 / 60)
		local parts, lights = 0, 0
		for _, inst in ipairs(w.folder():GetDescendants()) do
			if inst.ClassName == "Part" then
				parts += 1
			elseif inst.ClassName == "PointLight" then
				lights += 1
			end
		end
		maxParts, maxLights = math.max(maxParts, parts), math.max(maxLights, lights)
		if state.arrivedAt ~= nil and w.clock.now - state.arrivedAt > 1 then
			break
		end
	end
	expect(maxParts >= 15 and maxParts <= 30, "parts within the cap (" .. maxParts .. ")")
	expect(maxLights == 2, "exactly two lights (" .. maxLights .. ")")
	local ember = s.ember.build(firePalette(s))
	expect(s.ember.particleBudget(ember) <= 500, "particle budget within the cap")
	w.Spells.stopAll()
	expectClean(w, "caps")
end)

add(
	"world: own flipbooks, textures and flat rune discs are created with the engine fallbacks beside them",
	function(s)
		local w = s.makeWorld()
		local _, state = newLance(w, { groundY = 0, seed = 2 })
		local own = s.ember.ownTextures
		local seenTexture, emitters, engine = {}, 0, 0
		local discs, flat = 0, 0
		local function scan()
			for _, inst in ipairs(w.folder():GetDescendants()) do
				if inst.ClassName == "ParticleEmitter" then
					emitters += 1
					if
						inst.Texture == own.flameBook
						or inst.Texture == own.fireBook
						or inst.Texture == own.smokeBook
					then
						seenTexture[inst.Texture] = true
						expect(
							inst.FlipbookLayout == w.Enum.ParticleFlipbookLayout.Grid4x4
								and inst.FlipbookMode == w.Enum.ParticleFlipbookMode.OneShot,
							inst.Name .. " is a Grid4x4 OneShot flipbook"
						)
					else
						expect(inst.Texture ~= nil and inst.Texture ~= "", inst.Name .. " has a texture")
						if string.find(inst.Texture, "rbxasset://", 1, true) == 1 then
							engine += 1
						else
							seenTexture[inst.Texture] = true
						end
					end
				elseif inst.ClassName == "Beam" and inst.Texture == own.runeTex then
					discs += 1
					expect(inst.FaceCamera == false and inst.LightInfluence == 0, "a flat, unlit disc")
					flat += 1
				end
			end
		end
		runToImpact(w, state)
		w.run(0.2)
		scan()
		expect(engine >= 10, "engine fallback emitters are still there (" .. engine .. ")")
		for _, key in ipairs({ "flameBook", "fireBook", "smokeBook", "glowTex", "sparkTex", "ringTex" }) do
			expect(seenTexture[own[key]] == true, key .. " reached an emitter")
		end
		expect(
			discs >= 3 and flat == discs,
			"rune discs at the feet, the tip and the scorch (" .. discs .. ")"
		)
		local shockDisc = findPart(w, "EmberShock")
		expect(shockDisc ~= nil, "the shock ring part exists")
		w.Spells.stopAll()
		expectClean(w, "own textures")
		-- without ground context: only the feet sigil, no tip rune and no scorch rune
		local none = s.makeWorld()
		local _, state2 = newLance(none, { seed = 2 })
		runToImpact(none, state2)
		local runes = 0
		for _, inst in ipairs(none.folder():GetDescendants()) do
			if inst.ClassName == "Beam" and inst.Texture == own.runeTex then
				runes += 1
			end
		end
		expect(runes == 1, "one rune beam without a ground (" .. runes .. ")")
		none.Spells.stopAll()
		expectClean(none, "own textures, no ground")
	end
)

-- World vectors of a disc: the line between its attachments (length) and the attachments' Y axis (the Beam's width axis).
local function discAxes(beam: any): (any, any)
	local a, c = beam.Attachment0, beam.Attachment1
	local length = c.CFrame.Position - a.CFrame.Position
	return length, a.CFrame.YVector
end

add(
	"world: ground discs lie in the XZ plane, the tip rune faces along the shot (length and width axis in the plane)",
	function(s)
		local w = s.makeWorld()
		local _, state = newLance(w, { groundY = 0, seed = 6 })
		w.run(0.3)
		local feet = findPart(w, "RuneFeetDisc")
		local tip = findPart(w, "RuneTipDisc")
		expect(feet ~= nil and tip ~= nil, "feet and tip discs exist")
		local length, width = discAxes(feet)
		expect(
			math.abs(length.Y) < 1e-6 and math.abs(width.Y) < 1e-6,
			"the feet rune is flat: both axes horizontal"
		)
		expect(
			length.Magnitude > 1 and math.abs(length:Dot(width)) < 1e-6,
			"with a real length, width perpendicular"
		)
		length, width = discAxes(tip)
		expect(
			math.abs(length.Z) < 1e-6 and math.abs(width.Z) < 1e-6,
			"the tip rune lies across the facing axis (body local Z is the shot)"
		)
		expect(
			length.Magnitude > 0.3 and math.abs(length:Dot(width)) < 1e-6,
			"tip: length and width perpendicular"
		)
		expect(runToImpact(w, state), "arrives")
		w.run(0.15)
		for _, name in ipairs({ "ShockDisc", "ScorchRune" }) do
			local disc = findPart(w, name)
			expect(disc ~= nil, name .. " exists")
			length, width = discAxes(disc)
			expect(
				math.abs(length.Y) < 1e-6 and math.abs(width.Y) < 1e-6,
				name .. " is flat on the ground plane"
			)
		end
		w.Spells.stopAll()
		expectClean(w, "flat discs")
	end
)

local function alphaOf(beam: any): number
	return beam.Transparency.Keypoints[1].Value
end

add(
	"world: ground runes stay where the cast began; the tip rune is gone at the release; fade ends fully clear",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local tool = w.newTool(V.new(0, 5, -30))
		local handle = tool:FindFirstChild("Handle")
		local _, state = newLance(w, { groundY = 0, seed = 5, from = tool })
		w.step(1 / 60)
		local outer, inner = findPart(w, "RuneOuter"), findPart(w, "RuneInner")
		local feet, tip = findPart(w, "RuneFeetDisc"), findPart(w, "RuneTipDisc")
		local latched = outer.CFrame.Position
		local latchedInner = inner.CFrame.Position
		for index = 1, 20 do
			handle.CFrame = w.CFrame.new(V.new(index * 0.3, 5, -30 + index * 0.2))
			w.step(1 / 60)
		end
		expect(
			(outer.CFrame.Position - latched).Magnitude < 1e-6,
			"windup: the outer ring ignores the moving tip"
		)
		expect(
			(inner.CFrame.Position - latchedInner).Magnitude < 1e-6,
			"windup: the inner ring ignores the moving tip"
		)
		for _, disc in ipairs({ feet, tip }) do
			expect(disc.TextureSpeed == 0, disc.Name .. ": TextureSpeed 0 (no scrolling)")
		end
		local tipSeen = alphaOf(tip) < 1
		expect(tipSeen, "the tip rune is visible during the windup")
		w.run(0.3) -- 21 frames so far, past the 0.55 s windup: in flight
		expect(
			(outer.CFrame.Position - latched).Magnitude < 1e-6,
			"flight: the outer ring stays at the latched point"
		)
		expect(
			(inner.CFrame.Position - latchedInner).Magnitude < 1e-6,
			"flight: the inner ring stays latched"
		)
		expect(alphaOf(tip) == 1, "the tip rune is hidden in flight")
		for _ = 1, 30 do
			w.step(1 / 60)
			expect(alphaOf(tip) == 1, "the tip rune never shows again")
		end
		w.run(0.4)
		expect(alphaOf(feet) == 1, "after the fade the feet disc is clear")
		for _, ring in ipairs({ outer, inner }) do
			for _, beam in ipairs(ring:GetChildren()) do
				if beam.ClassName == "Beam" then
					expect(
						alphaOf(beam) == 1,
						ring.Name .. " " .. beam.Name .. " is fully transparent after the fade"
					)
				end
			end
		end
		expect(runToImpact(w, state), "arrives")
		w.Spells.stopAll()
		expectClean(w, "latched runes")
	end
)

add("world: without groundY the muzzle sigil follows the tip; lance glow beams do not scroll", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local tool = w.newTool(V.new(0, 5, -30))
	local handle = tool:FindFirstChild("Handle")
	newLance(w, { seed = 5, from = tool })
	w.step(1 / 60)
	local outer = findPart(w, "RuneOuter")
	local before = outer.CFrame.Position
	handle.CFrame = w.CFrame.new(V.new(6, 9, -30))
	w.step(1 / 60)
	expect((outer.CFrame.Position - before).Magnitude > 1, "the muzzle sigil follows the tip")
	expect(findPart(w, "RuneTipDisc") == nil, "no tip rune without a ground")
	local glow = findPart(w, "LanceGlowFront")
	expect(glow ~= nil and glow.TextureSpeed == 0, "the textured lance beam has TextureSpeed 0")
	w.Spells.stopAll()
end)

-- Textured beams stay invisible until their image has loaded (else they show as solid squares); shell and core never wait.
local function expectTexturedState(w: any, visible: boolean, label: string)
	for _, name in ipairs({ "LanceGlowBack", "LanceGlowFront", "RuneFeetDisc", "RuneTipDisc" }) do
		local beam = findPart(w, name)
		expect(beam ~= nil, label .. ": " .. name .. " exists")
		expect((alphaOf(beam) < 1) == visible, label .. ": " .. name .. " visible == " .. tostring(visible))
	end
	for _, name in ipairs({ "LanceShellBack", "LanceShellFront", "LanceCoreBack", "LanceCoreFront" }) do
		expect(alphaOf(findPart(w, name)) < 1, label .. ": " .. name .. " is not gated")
	end
end

add("world: textured beams wait for the preload (pending), then show", function(s)
	local w = s.makeWorld()
	w.contentMode = "Pending"
	newLance(w, { groundY = 0, seed = 5 })
	for _ = 1, 5 do
		w.step(1 / 60)
	end
	expectTexturedState(w, false, "pending")
	w.finishLoads("Success")
	w.step(1 / 60)
	expectTexturedState(w, true, "loaded")
	w.Spells.stopAll()
	expectClean(w, "pending preload")
end)

add("world: textured beams stay invisible when the preload fails; shell and core still show", function(s)
	local w = s.makeWorld()
	w.contentMode = "Failure"
	local _, state = newLance(w, { groundY = 0, seed = 5 })
	for _ = 1, 5 do
		w.step(1 / 60)
	end
	expectTexturedState(w, false, "failed")
	expect(runToImpact(w, state), "arrives")
	w.Spells.stopAll()
	expectClean(w, "failed preload")
end)

add("world: every texture id is preloaded once and the temporary instances are destroyed", function(s)
	local w = s.makeWorld()
	newLance(w, { groundY = 0, seed = 5 })
	w.step(1 / 60)
	newLance(w, { groundY = 0, seed = 6 })
	w.step(1 / 60)
	expect((w.created.Decal or 0) == #(function()
		local ids = {}
		for _, id in pairs(s.ember.ownTextures) do
			table.insert(ids, id)
		end
		return ids
	end)(), "one temporary Decal per own texture, no retry")
	expect(w.Textures.isReady(s.ember.ownTextures.glowTex), "the glow texture is ready")
	w.Spells.stopAll()
	expectClean(w, "preload once")
end)

add(
	"lance length: starts short, charges below the body gap, continuous at release, capped in flight",
	function(s)
		local l = s.ember.lance
		local full = 8
		expect(s.ember.lanceLength(0, nil, full) == l.minLength, "starts short")
		expect(s.ember.lanceLength(1, nil, full) == l.chargeLength, "charge ends at the charge length")
		expect(l.chargeLength < full, "the charge is shorter than the lance")
		expect(
			s.ember.lanceLength(1, 0, full) == s.ember.lanceLength(1, nil, full),
			"continuous at the release"
		)
		local previous = 0
		for step = 0, 40 do
			local travelled = step * 0.5
			local length = s.ember.lanceLength(1, travelled, full)
			expect(length >= previous and length <= full, "never shrinks, never above the catalogue length")
			expect(
				length - travelled <= l.chargeLength + 1e-9,
				"tail never farther behind the source than the charge"
			)
			previous = length
		end
	end
)

local function lanceBeams(w: any): { any }
	local found = {}
	for _, inst in ipairs(w.folder():GetDescendants()) do
		if inst.ClassName == "Beam" and string.sub(inst.Name, 1, 5) == "Lance" then
			table.insert(found, inst)
		end
	end
	return found
end

add(
	"world: the lance is tapered beams, short while charging, tail capped to the charge length, hidden at impact",
	function(s)
		for _, reduced in ipairs({ false, true }) do
			local w = s.makeWorld()
			w.gui.ReducedMotionEnabled = reduced
			local _, state = newLance(w, { seed = 4 })
			expect(findPart(w, "LanceCore") == nil and findPart(w, "LanceShell") == nil, "no block parts")
			local cap = s.ember.lance.chargeLength
			local sawTextured, sawPlain, flightSeen = false, false, false
			local trailCount = 0
			for _ = 1, 30 do -- charging: the tail stays inside the charge length, i.e. in front of the caster's body
				w.step(1 / 60)
				local tail = findPart(w, "LanceTail")
				expect(
					tail ~= nil and tail.Position.Z <= cap + 1e-6,
					"charging: the tail stays within the charge length"
				)
				for _, inst in ipairs(w.folder():GetDescendants()) do
					if inst.ClassName == "Trail" then
						trailCount += 1
						expect(inst.Enabled == false, inst.Name .. " stays disabled during the charge")
					end
				end
			end
			expect(trailCount >= 4, "the lance has its trails (" .. trailCount .. ")")
			w.run(0.3) -- past the windup (0.55 s), in flight
			for _, inst in ipairs(w.folder():GetDescendants()) do
				if inst.ClassName == "Trail" then
					expect(inst.Enabled == true, inst.Name .. " is enabled in flight")
				end
			end
			local widths = {}
			for _ = 1, 8 do
				w.step(1 / 60)
				local beam = lanceBeams(w)[1]
				table.insert(widths, beam.Width0 + beam.Width1)
			end
			local steady = true
			for _, value in ipairs(widths) do
				steady = steady and value == widths[1]
			end
			expect(steady == reduced, "the width flickers per frame, and stays steady under reduced motion")
			for _ = 1, 600 do
				w.step(1 / 60)
				local beams = lanceBeams(w)
				local body = findPart(w, "SpellBody")
				local tail = findPart(w, "LanceTail")
				if body ~= nil and tail ~= nil and #beams > 0 then
					local travelled = (body.CFrame.Position - w.Vector3.new(0, 5, -30)).Magnitude
					expect(
						tail.Position.Z - travelled <= cap + 1e-6,
						"in flight the tail is never farther behind the source than the charge length"
					)
					if state.arrivedAt == nil and #beams == 6 then
						for _, beam in ipairs(beams) do
							if string.find(beam.Name, "Back", 1, true) then
								expect(beam.Width0 == 0, beam.Name .. " is a point at the tail")
							else
								expect(beam.Width1 == 0, beam.Name .. " is a point at the tip")
							end
							if beam.Texture ~= "" then
								sawTextured = true
							else
								sawPlain = true
							end
							expect(beam.FaceCamera, "readable from every side")
						end
					end
				end
				if state.arrivedAt ~= nil then
					flightSeen = true
					break
				end
			end
			expect(#lanceBeams(w) == 6, "six lance beams")
			expect(
				sawTextured and sawPlain and flightSeen,
				"textured and untextured layers, run to the impact"
			)
			for _, beam in ipairs(lanceBeams(w)) do
				expect(beam.Transparency.Keypoints[1].Value == 1, "hidden with Transparency, not Enabled")
			end
			w.Spells.stopAll()
			expectClean(w, "lance beams")
		end
	end
)

add(
	"world: shake and colour pulse run on ONE render step after the camera, only at impact, and end on their own",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local base = w.CFrame.new(V.new(0, 10, 0))
		local _, state = newLance(w)
		local cameraPriority = w.Enum.RenderPriority.Camera.Value
		local sawBind, moved, maxShift = false, 0, 0
		for _ = 1, 600 do
			w.camera.CFrame = base
			w.step(1 / 60)
			local bind = w.binds.EldoriaScreenFx
			if bind ~= nil then
				sawBind = true
				expect(bind.priority > cameraPriority + 1, "after the camera and MouseAim (Camera + 1)")
				local shift = (w.camera.CFrame.Position - base.Position).Magnitude
				if shift > 0 then
					moved += 1
				end
				maxShift = math.max(maxShift, shift)
			end
			local cc = w.lighting:FindFirstChild("EldoriaScreenFxColor")
			if cc ~= nil then
				expect(cc.Enabled == true, "the colour pulse is on above water")
				expect(cc.Brightness >= 0 and cc.Brightness <= 0.07 + 1e-9, "brightness is bounded")
			end
			if state.arrivedAt ~= nil and w.clock.now - state.arrivedAt > 1.2 then
				break
			end
		end
		expect(sawBind and moved > 5, "the camera shakes after the impact")
		expect(
			maxShift <= 1.0 * math.sqrt(2) + 1e-6,
			"translation only and bounded by the peak (" .. maxShift .. ")"
		)
		expect(next(w.binds) == nil, "the render step unbound itself when idle")
		expect(
			w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil,
			"the colour effect is removed when idle"
		)
		w.run(8)
		expectClean(w, "shake lifecycle")
	end
)

add("world: a distant impact does not shake and the colour pulse stays off", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	w.camera.CFrame = w.CFrame.new(V.new(900, 10, 900))
	local _, state = newLance(w)
	local base = w.camera.CFrame
	local shift = 0
	for _ = 1, 400 do
		w.camera.CFrame = base
		w.step(1 / 60)
		shift = math.max(shift, (w.camera.CFrame.Position - base.Position).Magnitude)
		local cc = w.lighting:FindFirstChild("EldoriaScreenFxColor")
		expect(cc == nil or cc.Brightness == 0, "no colour pulse far away")
	end
	expect(state.arrivedAt ~= nil and shift == 0, "no camera movement far away (" .. shift .. ")")
	w.run(8)
	expectClean(w, "far")
end)

add("world: reduced motion has no shake, no pulse and no flash", function(s)
	local w = s.makeWorld()
	w.gui.ReducedMotionEnabled = true
	local _, state = newLance(w)
	local base = w.camera.CFrame
	for _ = 1, 400 do
		w.camera.CFrame = base
		w.step(1 / 60)
		expect(w.binds.EldoriaScreenFx == nil, "never a screen render step")
		expect(w.camera.CFrame.Position == base.Position, "the camera never moves")
	end
	expect(state.arrivedAt ~= nil, "it still arrives")
	expect(
		(w.created.EldoriaScreenFxColor or 0) == 0 and (w.created.ColorCorrectionEffect or 0) == 0,
		"no colour effect was created"
	)
	expect((w.created.EmberFlash or 0) == 0, "no flash ball")
	w.run(8)
	expectClean(w, "reduced")
end)

local function atImpact(s: any): (any, any, any)
	local w = s.makeWorld()
	local handle, state = newLance(w, { seed = 5, owner = 2 })
	expect(runToImpact(w, state), "arrives")
	w.step(1 / 60)
	expect(
		w.binds.EldoriaScreenFx ~= nil and w.lighting:FindFirstChild("EldoriaScreenFxColor") ~= nil,
		"shake and colour are active"
	)
	return w, handle, state
end

add("world: shake and colour reset on stop", function(s)
	local w, handle = atImpact(s)
	handle.stop()
	expect(next(w.binds) == nil and w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil, "reset at once")
	w.run(1)
	expectClean(w, "stop")
end)

add("world: shake and colour reset on stopAll", function(s)
	local w = atImpact(s)
	w.Spells.stopAll()
	expect(next(w.binds) == nil and w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil, "reset at once")
	expectClean(w, "stopAll")
end)

add("world: shake and colour reset when the effect is evicted by the budget", function(s)
	local w = atImpact(s)
	local V = w.Vector3
	for owner = 2, 5 do
		w.Spells.playSpell("ember_lance", { owner = owner, from = V.new(0, 5, -30), to = V.new(0, 5, -70) })
	end
	expect(
		w.ScreenFx.isIdle() and next(w.binds) == nil,
		"the evicted lance in its burst left no shake behind"
	)
	expect(w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil, "and no colour")
	w.Spells.stopAll()
	expectClean(w, "eviction")
end)

add(
	"world: an evicted flying lance becomes virtual, still arrives once and leaves nothing on screen",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local arrived = 0
		w.Spells.playSpell("ember_lance", {
			owner = 2,
			from = V.new(0, 5, -30),
			to = V.new(0, 5, -70),
			onArrive = function()
				arrived += 1
			end,
		})
		w.run(0.2)
		for owner = 3, 6 do
			w.Spells.playSpell(
				"ember_lance",
				{ owner = owner, from = V.new(0, 5, -30), to = V.new(0, 5, -70) }
			)
		end
		w.run(8)
		expect(arrived == 1, "arrival ran once (" .. arrived .. ")")
		expectClean(w, "evicted flight")
	end
)

add("world: the core runs the cleanups on step failure, expiry and eviction, each once", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local function entry(): any
		local e = w.Core.newEntry(
			"spell",
			V.new(0, 5, -30),
			{ group = "spell", owner = 9, cost = 1, duration = 5, fade = 1 }
		)
		return e
	end
	local counts = { failure = 0, expiry = 0, evict = 0 }
	local failing = entry()
	w.Core.addCleanup(failing, function()
		counts.failure += 1
	end)
	failing.step = function()
		error("boom")
	end
	w.Core.register(failing, true)
	local expiring = entry()
	expiring.expiresAt = w.clock.now + 0.1
	w.Core.addCleanup(expiring, function()
		counts.expiry += 1
	end)
	w.Core.register(expiring, true)
	local bolt = entry()
	bolt.virtualStep = function()
		return false
	end
	bolt.arrive = function() end
	w.Core.addCleanup(bolt, function()
		counts.evict += 1
	end)
	w.Core.register(bolt, true)
	w.Core.evict(bolt)
	expect(counts.evict == 1, "eviction runs the cleanup")
	w.step(0.05)
	expect(counts.failure == 1 and failing.removed, "a failing step runs the cleanup and removes the entry")
	w.run(0.3)
	expect(counts.expiry == 1, "expiry (release) runs the cleanup")
	w.Core.destroyEntry(expiring)
	w.Core.destroyEntry(bolt)
	w.Core.stopAll()
	expect(counts.failure == 1 and counts.expiry == 1 and counts.evict == 1, "each exactly once")
	w.warnings = {}
end)

add("world: no colour pulse while the camera is submerged, and it returns above water", function(s)
	local w = s.makeWorld()
	w.Underwater.set(1, { Density = 0.4, Haze = 1, Glare = 0 })
	local _, state = newLance(w)
	expect(runToImpact(w, state), "arrives")
	w.step(1 / 60)
	local cc = w.lighting:FindFirstChild("EldoriaScreenFxColor")
	expect(cc ~= nil and cc.Enabled == false, "the colour effect is disabled underwater")
	w.Underwater.set(0, nil)
	w.step(1 / 60)
	cc = w.lighting:FindFirstChild("EldoriaScreenFxColor")
	expect(cc == nil or cc.Enabled == true, "enabled again above water")
	w.Spells.stopAll()
	expectClean(w, "underwater")
end)

add(
	"world: debris, shells and scorch finish inside the burst phase; scorch and floor only with groundY",
	function(s)
		local w = s.makeWorld()
		local _, state = newLance(w, { groundY = 0, seed = 11 })
		expect(findPart(w, "EmberScorch") ~= nil, "scorch with ground context")
		expect(runToImpact(w, state), "arrives")
		local at = state.arrivedAt :: number
		local lowest = math.huge
		while w.clock.now - at < s.ember.limits.maxEndOfBurst do
			w.step(1 / 60)
			for index = 1, 8 do
				local piece = findPart(w, "EmberDebris" .. index)
				if piece ~= nil and piece.Transparency < 1 then
					lowest = math.min(lowest, piece.CFrame.Position.Y)
				end
			end
		end
		w.step(1 / 30)
		for _, name in ipairs({
			"EmberScorch",
			"EmberFlash",
			"EmberShellInner",
			"EmberShellOuter",
			"EmberDebris1",
			"EmberDebris4",
			"EmberDebris8",
		}) do
			local part = findPart(w, name)
			expect(part == nil or part.Transparency == 1, name .. " is hidden inside the burst phase")
		end
		expect(lowest >= 0, "debris never goes below the ground (" .. lowest .. ")")
		expect(w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil, "the colour pulse is over")
		w.run(8)
		expectClean(w, "burst phase")
		local none = s.makeWorld()
		newLance(none, { seed = 11 })
		expect(
			findPart(none, "EmberScorch") == nil and (none.created.EmberScorch or 0) == 0,
			"no scorch without ground context"
		)
		newLance(none, { groundY = 0 / 0 })
		newLance(none, { groundY = 500 })
		expect((none.created.EmberScorch or 0) == 0, "a NaN or impossible ground is ignored")
		none.Spells.stopAll()
		expectClean(none, "no ground")
	end
)

add(
	"world: moon_crescent keeps its silver crescent look, now with its own rig and none of the ember parts",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		w.Spells.playSpell("moon_crescent", { from = V.new(0, 5, -30), to = V.new(30, 5, -60) })
		w.run(0.2)
		expect(
			findPart(w, "MoonImpact") ~= nil and findPart(w, "Crescent1") ~= nil,
			"crescent keeps its crescent blocks and has its own impact host"
		)
		expect(
			findPart(w, "EmberImpact") == nil
				and (w.created.EmberImpact or 0) == 0
				and findPart(w, "SpellBurst") == nil,
			"and none of the ember parts or the old shared burst"
		)
		w.run(8)
		expectClean(w, "crescent")
	end
)

-- Screen effect slots and the lance without a recoil shake --------------------------------------------------------------

add("data and world: the lance has no recoil shake; the camera only moves from the impact on", function(s)
	expect(s.ember.shake.recoil == nil and s.ember.shake.impact ~= nil, "impact is the only shake")
	local code = strip(s.read("src/client/SpellFxEmber.luau"))
	expect(string.find(code, "shake.recoil", 1, true) == nil, "SpellFxEmber has no recoil shake")
	local w = s.makeWorld()
	local base = w.camera.CFrame
	local _, state = newLance(w)
	for _ = 1, 600 do
		w.camera.CFrame = base
		w.step(1 / 60)
		if state.arrivedAt ~= nil then
			break
		end
		expect(w.binds.EldoriaScreenFx == nil, "no screen step before the impact")
		expect(w.camera.CFrame.Position == base.Position, "the camera is still before the impact")
	end
	expect(state.arrivedAt ~= nil, "arrives")
	w.Spells.stopAll()
	expectClean(w, "no recoil")
end)

add("screen slots: below the minimum strength at the camera takes no slot", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local look = { tint = w.Color3.new(1, 0.8, 0.6), brightness = 0.07, contrast = 0.1, saturation = 0.1 }
	w.ScreenFx.shake("weak", s.screen.MIN_SHAKE * 0.5, 0.5, nil, 0, 0)
	w.ScreenFx.shake("far", 5, 0.5, V.new(900, 10, 900), 25, 110)
	w.ScreenFx.pulse("weak", look, s.screen.MIN_PULSE * 0.5, 0.05, 0.6, nil, 0, 0)
	w.ScreenFx.pulse("far", look, 0.8, 0.05, 0.6, V.new(900, 10, 900), 30, 90)
	expect(w.ScreenFx.isIdle() and next(w.binds) == nil, "nothing was taken")
	w.ScreenFx.shake("ok", 0.5, 0.5, nil, 0, 0)
	expect(not w.ScreenFx.isIdle(), "a strong enough one is taken")
	w.ScreenFx.stopAll()
	expect(w.ScreenFx.isIdle(), "idle again")
end)

add(
	"screen slots: a spell shake once per 0.5 s, a pulse once per 1 s, no request replaces another",
	function(s)
		local w = s.makeWorld()
		local look = { tint = w.Color3.new(1, 0.8, 0.6), brightness = 0.07, contrast = 0.1, saturation = 0.1 }
		local F = w.ScreenFx
		F.shake("a", 0.6, 1, nil, 0, 0)
		w.clock:advance(0.05)
		F.shake("b", 0.6, 1, nil, 0, 0)
		F.cancel("a")
		expect(F.isIdle(), "the second shake inside 0.5 s was dropped")
		w.clock:advance(0.6)
		F.shake("a", 0.2, 1, nil, 0, 0)
		w.clock:advance(0.1)
		F.shake("b", 1.0, 1, nil, 0, 0)
		F.cancel("a")
		expect(F.isIdle(), "a much stronger shake inside the gap is dropped too, nothing is replaced")
		w.clock:advance(0.6)
		F.shake("a", 1.0, 1, nil, 0, 0)
		w.clock:advance(0.1)
		F.shake("b", 0.2, 1, nil, 0, 0)
		F.cancel("a")
		expect(F.isIdle(), "a weaker one does not replace the stronger one")
		w.clock:advance(0.6)
		F.shake("a", 0.6, 1, nil, 0, 0)
		w.clock:advance(0.55)
		F.shake("b", 0.6, 1, nil, 0, 0)
		F.cancel("a")
		expect(not F.isIdle(), "after 0.5 s the next shake is taken")
		F.stopAll()
		F.pulse("a", look, 0.6, 0.05, 2, nil, 0, 0)
		w.clock:advance(0.1)
		F.pulse("b", look, 0.6, 0.05, 2, nil, 0, 0)
		F.cancel("a")
		expect(F.isIdle(), "the second pulse inside 1 s was dropped")
		F.pulse("a", look, 0.6, 0.05, 2, nil, 0, 0)
		w.clock:advance(1.1)
		F.pulse("b", look, 0.6, 0.05, 2, nil, 0, 0)
		F.cancel("a")
		expect(not F.isIdle(), "after 1 s the next pulse is taken")
		F.stopAll()
		expect(F.isIdle(), "stopAll clears everything")
	end
)

add("screen slots: equal or rising spell requests every 0.1 s are limited by the gap alone", function(s)
	-- pure rule with a fake clock: 20 requests, one per 0.1 s
	local function accepted(gap: number): { number }
		local times, last = {}, -math.huge
		for index = 0, 19 do
			local now = index * 0.1
			if s.screen.gapOpen(last, now, gap) then
				last = now
				table.insert(times, now)
			end
		end
		return times
	end
	expect(#accepted(s.screen.SHAKE_GAP) == 4, "shake: 4 of 20 accepted in 2 s, not 20")
	expect(#accepted(s.screen.PULSE_GAP) == 2, "pulse: 2 of 20 accepted in 2 s, not 10")
	-- real ScreenFx: five requests at 0.1 s steps (equal, then rising) leave exactly the first one
	local w = s.makeWorld()
	local look = { tint = w.Color3.new(1, 0.8, 0.6), brightness = 0.07, contrast = 0.1, saturation = 0.1 }
	local F = w.ScreenFx
	for index = 1, 4 do
		F.shake("s" .. index, 0.6, 5, nil, 0, 0)
		w.clock:advance(0.1)
	end
	F.cancel("s1")
	expect(F.isIdle(), "equal shakes every 0.1 s: only the first was accepted")
	F.stopAll()
	for index = 1, 4 do
		F.shake("r" .. index, 0.4 * index, 5, nil, 0, 0)
		w.clock:advance(0.1)
	end
	F.cancel("r1")
	expect(F.isIdle(), "rising shakes every 0.1 s: only the first was accepted")
	F.stopAll()
	for index = 1, 9 do
		F.pulse("p" .. index, look, 0.3 + 0.05 * index, 0.05, 5, nil, 0, 0)
		w.clock:advance(0.1)
	end
	F.cancel("p1")
	expect(F.isIdle(), "rising pulses every 0.1 s: only the first was accepted")
	F.stopAll()
end)

add("screen slots: HitFeedback requests are exempt and never dropped by the request limit", function(s)
	local w = s.makeWorld()
	local F = w.ScreenFx
	F.shake("hit", 0.01, 0.2, nil, 0, 0, true)
	expect(not F.isIdle(), "an exempt request ignores the minimum")
	F.shake("hit", 0.01, 0.2, nil, 0, 0, true)
	F.cancel("hit")
	expect(F.isIdle(), "the same key replaced itself")
	F.shake("spell", 0.6, 5, nil, 0, 0)
	for index = 1, 24 do
		F.shake("h" .. index, 0.3, 5, nil, 0, 0, true)
	end
	for index = 1, 23 do
		F.cancel("h" .. index)
	end
	expect(not F.isIdle(), "the newest exempt request was kept")
	F.cancel("h24")
	expect(F.isIdle(), "the full list evicted the spell request, not an exempt one")
	for index = 1, 30 do
		F.shake("e" .. index, 0.3, 5, nil, 0, 0, true)
	end
	F.shake("late", 0.6, 5, nil, 0, 0)
	for index = 1, 30 do
		F.cancel("e" .. index)
	end
	expect(F.isIdle(), "a spell request cannot push exempt ones out, and is dropped when full of them")
	F.stopAll()
end)

add(
	"world: the impact shells are small, brief and highly transparent; the shock ring is thick and short",
	function(s)
		local w = s.makeWorld()
		local _, state = newLance(w, { groundY = 0, seed = 4 })
		expect(runToImpact(w, state), "arrives")
		local at = state.arrivedAt :: number
		local widest, faintest, lastSeen = 0, 1, 0
		while w.clock.now - at < 0.8 do
			w.step(1 / 60)
			for _, name in ipairs({ "EmberShellInner", "EmberShellOuter" }) do
				local part = findPart(w, name)
				if part ~= nil and part.Transparency < 1 then
					widest = math.max(widest, part.Size.X)
					faintest = math.min(faintest, part.Transparency)
					lastSeen = w.clock.now - at
				end
			end
		end
		expect(faintest >= 0.75, "the shells start highly transparent (" .. faintest .. ")")
		expect(widest <= 11, "and stay small (" .. widest .. ")")
		expect(
			lastSeen <= s.ember.timeline.shellOuter + 0.05,
			"and are gone within " .. s.ember.timeline.shellOuter
		)
		expect(s.ember.timeline.shockwave <= 0.5, "the shock ring fades fast")
		local ring = s.ember.build(firePalette(s)).shockRing
		expect(ring.radius1 <= 20 and ring.width >= 2, "smaller and thicker ring")
		w.run(8)
		expectClean(w, "shells")
	end
)

return cases
