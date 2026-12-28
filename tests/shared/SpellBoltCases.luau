--!strict
-- Tests for the storm_thread and moon_crescent visuals: SpellBoltDefs (data, caps, validation against the ember texture
-- allowlist), source guards of SpellFxBolts and the REAL SpellFxBolts, SpellFxKit, ScreenFx, SpellFxCore and SpellFxSpells
-- in the fake client world of SpellFxWorld.
-- Subject: { ember, bolts, screen, catalog, defs, makeWorld: () -> world, read: (string) -> string }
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
	table.insert(cases, { name = "Bolt spells: " .. name, run = run })
end

local function spec(s: any, kind: string): any
	local id = if kind == "storm" then "storm_thread" else "moon_crescent"
	return s.bolts.build(kind, s.defs.elements[s.catalog.spells[id].element], s.ember)
end

-- Pure data ---------------------------------------------------------------------------------------------------------------------

add("data: both specs are valid, use only ember sprites and stay within their particle caps", function(s)
	for _, kind in ipairs({ "storm", "moon" }) do
		local built = spec(s, kind)
		local problems =
			s.bolts.validate(kind, built, s.ember, 6, s.textures.textures, s.textures.FLIPBOOK_KEYS)
		expect(#problems == 0, kind .. " valid: " .. tostring(problems[1]))
		local id = if kind == "storm" then "storm_thread" else "moon_crescent"
		local cost = s.catalog.spells[id].budget.cost
		expect(
			s.bolts.particleBudget(built, 6) <= s.bolts.limits[kind].maxParticles
				and s.bolts.limits[kind].maxParticles <= s.catalog.limits.particlesPerCost * cost,
			kind .. " budget within the cap and below 62 x cost"
		)
		expect(s.bolts.timelineEnd(kind) <= s.bolts.limits[kind].maxEnd, kind .. " timeline within the cap")
		for _, item in ipairs(built.emitters) do
			local path = s.ember.textures[item.spec.texture] or s.textures.textures[item.spec.texture]
			expect(path ~= nil, item.name .. " has a known sprite key")
			expect(
				table.find(s.ember.ENGINE_TEXTURES, path) ~= nil
					or path == s.ember.LEGACY_TEXTURE
					or s.textures.textures[item.spec.texture] ~= nil,
				item.name .. " uses an allowlisted sprite"
			)
		end
	end
end)

add("data: invalid specs are reported (texture, NaN, lifetime, phase, host, budget, light)", function(s)
	local function problems(mutate: (any) -> ()): { string }
		local copy = deepClone(spec(s, "moon"))
		mutate(copy)
		return s.bolts.validate("moon", copy, s.ember, 6, s.textures.textures, s.textures.FLIPBOOK_KEYS)
	end
	expect(#problems(function(_) end) == 0, "control is valid")
	expect(#problems(function(c)
		c.emitters[1].spec.texture = "rbxassetid://1"
	end) > 0, "unknown texture key")
	expect(#problems(function(c)
		c.emitters[1].spec.rate = 0 / 0
	end) > 0, "NaN rate")
	expect(#problems(function(c)
		c.emitters[1].spec.lifetime = { min = 0.1, max = 9 }
	end) > 0, "lifetime above the cap")
	expect(#problems(function(c)
		c.emitters[1].phase = "nope"
	end) > 0, "unknown phase")
	expect(#problems(function(c)
		c.emitters[1].host = "nowhere"
	end) > 0, "unknown host")
	expect(#problems(function(c)
		c.emitters[1].spec.rate = 5000
	end) > 0, "budget above the cap")
	expect(#problems(function(c)
		c.lights.body.brightness = 99
	end) > 0, "light above the cap")
	expect(#problems(function(c)
		c.lights.third = { range = 10, brightness = 1 }
	end) > 0, "a third light")
	expect(#s.bolts.validate("none", {}, s.ember, 1) > 0, "unknown kind")
end)

add("data: the screen numbers are small and the flash list names real emitters", function(s)
	for _, kind in ipairs({ "storm", "moon" }) do
		expect(
			s.bolts.shake[kind].peak <= 1 and s.bolts.shake[kind].duration <= 0.5,
			kind .. " shake is small"
		)
		expect(
			s.bolts.colour[kind].peak <= 0.6 and s.bolts.colour[kind].duration <= 0.6,
			kind .. " pulse is short"
		)
		local names = {}
		for _, item in ipairs(spec(s, kind).emitters) do
			names[item.name] = true
		end
		local flashes = 0
		for _, name in ipairs(s.bolts.FLASHES) do
			if names[name] then
				flashes += 1
			end
		end
		expect(flashes >= 3, kind .. " has flash emitters that reduced motion can drop")
	end
end)

-- Source guards -----------------------------------------------------------------------------------------------------------------

add(
	"source: SpellFxBolts is strict, requires Core, Kit and ScreenFx, never Spells or Ember, and has no connection",
	function(s)
		local raw = s.read("src/client/SpellFxBolts.luau")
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
			expect(string.find(code, needle, 1, true) == nil, "SpellFxBolts must not contain " .. needle)
		end
		for _, name in ipairs({ "SpellFxCore", "SpellFxKit", "ScreenFx" }) do
			expect(string.find(code, 'WaitForChild("' .. name .. '")', 1, true) ~= nil, "requires " .. name)
		end
		for _, name in ipairs({ "SpellFxSpells", "SpellFxEmber", "SpellFx" }) do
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
		local spells = strip(s.read("src/client/SpellFxSpells.luau"))
		expect(
			string.find(spells, "Bolts.storm(", 1, true) ~= nil
				and string.find(spells, "Bolts.moon", 1, true) ~= nil,
			"the prepare entry points stay in SpellFxSpells and hand the rig over"
		)
		expect(string.find(spells, "projectileRig", 1, true) == nil, "the old shared projectile rig is gone")
		local kit = strip(s.read("src/client/SpellFxKit.luau"))
		for _, name in ipairs({ "buildEmitters", "emitLate", "screenImpact", "setRate" }) do
			expect(string.find(kit, name, 1, true) ~= nil, "Kit has " .. name)
		end
	end
)

add("source: files are registered and documented", function(s)
	local inventory = s.read("scripts/validate-source-inventory.luau")
	for _, path in ipairs({
		"src/shared/Eldoria/SpellBoltDefs.luau",
		"src/client/SpellFxBolts.luau",
		"tests/shared/SpellBoltCases.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	for _, needle in ipairs({ "SpellFxBolts", "SpellBoltDefs", "storm_thread", "moon_crescent" }) do
		expect(string.find(doc, needle, 1, true) ~= nil, "docs/FX-KIT.md mentions " .. needle)
	end
	local arch = s.read("docs/ARCHITECTURE.md")
	expect(
		string.find(arch, "src/client/SpellFxBolts.luau", 1, true) ~= nil
			and string.find(arch, "src/shared/Eldoria/SpellBoltDefs.luau", 1, true) ~= nil,
		"ARCHITECTURE.md BB-073 lists the files"
	)
	local bb = s.read("sys42/spec/wiki/building-blocks/BB-073-client-fx-kit-fire-water-lava-underwater.md")
	expect(string.find(bb, "SpellFxBolts", 1, true) ~= nil, "BB-073 lists SpellFxBolts")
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

local function stormContext(w: any, extra: any?): any
	local V = w.Vector3
	local ctx: any = {
		from = V.new(0, 5, -30),
		points = { V.new(10, 6, -35), V.new(-5, 4, -45), V.new(8, 5, -55) },
		seed = 4,
	}
	for key, value in pairs(extra or {}) do
		ctx[key] = value
	end
	return ctx
end

local function moonContext(w: any, state: any, extra: any?): any
	local V = w.Vector3
	local ctx: any = {
		from = V.new(0, 5, -30),
		to = V.new(30, 5, -60),
		seed = 4,
		onArrive = function()
			state.arrivedAt = w.clock.now
		end,
	}
	for key, value in pairs(extra or {}) do
		ctx[key] = value
	end
	return ctx
end

local function runToImpact(w: any, state: any): boolean
	for _ = 1, 600 do
		w.step(1 / 60)
		if state.arrivedAt ~= nil then
			return true
		end
	end
	return false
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

add("world storm: all four phases, forks, crackle, a flash at every hop, and a complete cleanup", function(s)
	for _, reduced in ipairs({ false, true }) do
		local w = s.makeWorld()
		w.gui.ReducedMotionEnabled = reduced
		local handle = w.Spells.playSpell("storm_thread", stormContext(w))
		expect(handle.isActive() and w.connections() == 1, "starts with one frame connection")
		expect(findPart(w, "StormAnchor") ~= nil and findPart(w, "StormHop2") ~= nil, "anchor and hop hosts")
		expect(findPart(w, "Fork1") ~= nil, "forks exist")
		expect(findPart(w, "StormHalo") ~= nil and findPart(w, "StormImpact") ~= nil, "halo and impact host")
		expect(
			(reduced and (w.created.StormReleaseFlash or 0) == 0 and (w.created.StormFlashOrb or 0) == 0)
				or (
					not reduced
					and (w.created.StormReleaseFlash or 0) == 1
					and (w.created.StormFlashOrb or 0) == 1
				),
			"flash balls only without reduced motion"
		)
		w.run(1.0, 1 / 60)
		for index = 2, 4 do
			expect(
				emitsOf(w, "HopFlash", "StormHop" .. index) >= (if reduced then 0 else 1) or reduced,
				"hop flash " .. index
			)
			expect(emitsOf(w, "HopSparks", "StormHop" .. index) >= 1, "hop sparks " .. index)
		end
		expect(emitsOf(w, "ReleaseSparks", "StormAnchor") == 1, "one release burst at the tip")
		expect(emitsOf(w, "CrackleSparks", "StormCrackle") >= 3, "crackle sparks along the path")
		expect(emitsOf(w, "ImpactSparks", "StormImpact") == 1, "one final hit")
		w.run(6)
		expect(not handle.isActive(), "ends on its own")
		expectClean(w, "storm run" .. (if reduced then " (reduced)" else ""))
	end
end)

add(
	"world storm: the build-up gathers at the tip before the bolts, then one shake and one pulse at the final hit",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local base = w.CFrame.new(V.new(0, 10, 0))
		w.Spells.playSpell("storm_thread", stormContext(w))
		local tipAt = V.new(0, 5, -30)
		local sawSuck, widest = false, 0
		local shakeBefore, shakeAfter = 0, 0
		local pulses = 0
		for frame = 1, 90 do
			w.camera.CFrame = base
			w.step(1 / 60)
			local age = frame / 60
			local suck = findPart(w, "StormAnchor") and findPart(w, "StormAnchor"):FindFirstChild("StormSuck")
			if age < 0.25 then
				expect(suck ~= nil and suck.Rate > 0, "particles gather during the charge")
				sawSuck = true
				expect((findPart(w, "StormAnchor").CFrame.Position - tipAt).Magnitude < 1e-6, "at the tip")
				local beam = findPart(w, "BoltCoreBack")
				expect(beam == nil or beam.Width0 == 0, "no bolt before the release")
				widest = math.max(widest, findPart(w, "Node1").Size.X)
			end
			local shift = (w.camera.CFrame.Position - base.Position).Magnitude
			if age < 0.4 then
				shakeBefore = math.max(shakeBefore, shift)
				expect(w.binds.EldoriaScreenFx == nil, "no screen step before the final hit")
			else
				shakeAfter = math.max(shakeAfter, shift)
			end
			local cc = w.lighting:FindFirstChild("EldoriaScreenFxColor")
			if cc ~= nil then
				pulses += 1
			end
		end
		expect(sawSuck and widest > 0.5, "the core swells (" .. widest .. ")")
		expect(shakeBefore == 0, "no camera movement before the final hit")
		expect(
			shakeAfter > 0 and shakeAfter <= s.bolts.shake.storm.peak * math.sqrt(2) + 1e-6,
			"one small shake after it"
		)
		expect(pulses > 0, "and a colour pulse")
		w.run(6)
		expectClean(w, "storm screen")
	end
)

add(
	"world storm: starts at the tip of a tilted tool (Blade before Handle; SpellTip is the first lookup of Core.tipPosition)",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local tool = w.newTool(V.new(0, 5, -30))
		local handle = tool:FindFirstChild("Handle")
		handle.CFrame = w.CFrame.new(V.new(0, 5, -30)) * w.CFrame.Angles(0.9, 0.5, 0.3)
		local tip = w.Core.tipPosition(tool)
		expect((tip - V.new(0, 5, -30)).Magnitude > 0.5, "the tilt moved the tip off the handle centre")
		w.Spells.playSpell("storm_thread", stormContext(w, { from = tool }))
		w.step(1 / 60)
		expect(
			(findPart(w, "StormAnchor").CFrame.Position - tip).Magnitude < 1e-6,
			"the build-up sits at the tip"
		)
		local blade = w.newPart(V.new(0, 5, -30), V.new(1, 1, 3))
		blade.Name = "Blade"
		blade.Parent = tool
		blade.CFrame = w.CFrame.new(V.new(3, 5, -30)) * w.CFrame.Angles(0, 0.7, 0.4)
		local bladeTip = w.Core.tipPosition(tool)
		expect((bladeTip - tip).Magnitude > 0.5, "a Blade wins over the Handle")
		w.Spells.stopAll()
		expect(w.Core.activeCount() == 0, "stopped")
	end
)

add("world storm: caps - one bolt set, 2 lights, particle bound below 62 x cost with five points", function(s)
	for _, reduced in ipairs({ false, true }) do
		local w = s.makeWorld()
		w.gui.ReducedMotionEnabled = reduced
		local V = w.Vector3
		local handle = w.Spells.playSpell("storm_thread", {
			from = V.new(0, 5, -30),
			points = {
				V.new(10, 6, -35),
				V.new(-5, 4, -45),
				V.new(8, 5, -55),
				V.new(0, 5, -65),
				V.new(12, 5, -75),
			},
			seed = 9,
		})
		local peak, maxLights = 0, 0
		while handle.isActive() do
			w.step(1 / 30)
			peak = math.max(peak, w.particleBound())
			local lights = 0
			for _, inst in ipairs(if w.folder() ~= nil then w.folder():GetDescendants() else {}) do
				if inst.ClassName == "PointLight" then
					lights += 1
				end
			end
			maxLights = math.max(maxLights, lights)
		end
		expect(
			peak > 20 and peak <= 62 * s.catalog.spells.storm_thread.budget.cost,
			"particle bound " .. peak
		)
		expect(maxLights == 2, "two lights (" .. maxLights .. ")")
		w.run(4)
		expectClean(w, "storm caps")
	end
end)

add("world storm: stop, stopAll and eviction at the final hit leave no shake or colour behind", function(s)
	for _, how in ipairs({ "stop", "stopAll" }) do
		local w = s.makeWorld()
		local handle = w.Spells.playSpell("storm_thread", stormContext(w))
		w.run(0.5, 1 / 60)
		expect(w.binds.EldoriaScreenFx ~= nil, "the shake is running")
		if how == "stop" then
			handle.stop()
		else
			w.Spells.stopAll()
		end
		expect(
			next(w.binds) == nil and w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil,
			how .. " resets at once"
		)
		w.run(1)
		expectClean(w, "storm " .. how)
	end
end)

add(
	"world moon: crescent, orbiting motes, ribbons and mist in flight; impact on its own anchor; clean ending",
	function(s)
		for _, reduced in ipairs({ false, true }) do
			local w = s.makeWorld()
			w.gui.ReducedMotionEnabled = reduced
			local state = { arrivedAt = nil }
			local handle = w.Spells.playSpell("moon_crescent", moonContext(w, state))
			expect(handle.isActive() and w.connections() == 1, "starts")
			w.run(0.5, 1 / 60)
			expect(
				findPart(w, "Crescent1") ~= nil
					and findPart(w, "CrescentGlowDisc") ~= nil
					and findPart(w, "CrescentDisc") ~= nil,
				"two crescent layers"
			)
			expect(
				findPart(w, "MoonImpact") ~= nil and findPart(w, "SpellBurst") == nil,
				"own impact host, no old burst"
			)
			expect(findPart(w, "MoonMote1") ~= nil, "orbiting motes")
			expect((findPart(w, "MoonMote3") == nil) == reduced, "fewer motes with reduced motion")
			expect(findPart(w, "SpellBody"):FindFirstChild("Horn1") ~= nil, "a ribbon from each horn")
			expect(findPart(w, "SpellBody"):FindFirstChild("MoonMist") ~= nil, "moonlit mist")
			local mote = findPart(w, "MoonMote1")
			local first = mote.CFrame.Position
			w.step(1 / 30)
			expect((mote.CFrame.Position - first).Magnitude > 0.01 or reduced, "the motes orbit")
			expect(runToImpact(w, state), "arrives")
			w.run(6)
			expect(not handle.isActive(), "ends on its own")
			expectClean(w, "moon run" .. (if reduced then " (reduced)" else ""))
		end
	end
)

add(
	"world moon: cast build-up at the tip, release flash, then flight; direction comes from the target, not the tool",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local state = { arrivedAt = nil }
		local tool = w.newTool(V.new(0, 5, -30))
		local handle = tool:FindFirstChild("Handle")
		handle.CFrame = w.CFrame.new(V.new(0, 5, -30)) * w.CFrame.Angles(1.1, -0.6, 0.4)
		local tip = w.Core.tipPosition(tool)
		local ctx = moonContext(w, state, { from = tool })
		w.Spells.playSpell("moon_crescent", ctx)
		w.run(0.15, 1 / 60)
		local gather = findPart(w, "Gather")
		expect((gather.CFrame.Position - tip).Magnitude < 1e-6, "the gathering sits at the tool tip")
		expect(
			findPart(w, "SpellBody"):FindFirstChild("MoonSuck") == nil,
			"gathering motes are on the gather part"
		)
		expect(gather:FindFirstChild("MoonSuck").Rate > 0, "particles gather during the cast")
		local core = findPart(w, "MoonCore")
		expect(core.Transparency < 1 and core.Size.X > 0.3, "the core swells")
		local direction = (V.new(30, 5, -60) - tip).Unit
		local look = findPart(w, "SpellBody").CFrame.LookVector
		expect(
			look:Dot(direction) > 0.999,
			"faces the target from the tip, not along the tool (" .. look:Dot(direction) .. ")"
		)
		expect(emitsOf(w, "MoonFlash", "SpellBody") == 0, "no release flash before the release")
		w.run(0.3, 1 / 60)
		expect(emitsOf(w, "MoonRecoil", "SpellBody") == 1, "the release burst fired once")
		w.Spells.stopAll()
		expectClean(w, "moon tool")
	end
)

add(
	"world moon: the impact is soft - faint short shells, a ring, one shake and one pulse, nothing opaque",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local base = w.CFrame.new(V.new(0, 10, 0))
		local state = { arrivedAt = nil }
		w.Spells.playSpell("moon_crescent", moonContext(w, state))
		local faintest, widest, shakeBefore, shakeAfter = 1, 0, 0, 0
		local arrivedAt: number? = nil
		for _ = 1, 600 do
			w.camera.CFrame = base
			w.step(1 / 60)
			local shift = (w.camera.CFrame.Position - base.Position).Magnitude
			if state.arrivedAt == nil then
				shakeBefore = math.max(shakeBefore, shift)
			else
				arrivedAt = arrivedAt or w.clock.now
				shakeAfter = math.max(shakeAfter, shift)
				for _, name in ipairs({ "MoonShellInner", "MoonShellOuter" }) do
					local part = findPart(w, name)
					if part ~= nil and part.Transparency < 1 then
						faintest = math.min(faintest, part.Transparency)
						widest = math.max(widest, part.Size.X)
					end
				end
				if w.clock.now - (arrivedAt :: number) > 0.8 then
					break
				end
			end
		end
		expect(shakeBefore == 0, "the camera is still before the impact")
		expect(
			shakeAfter > 0 and shakeAfter <= s.bolts.shake.moon.peak * math.sqrt(2) + 1e-6,
			"one small shake"
		)
		expect(
			faintest >= 0.8 and widest <= 9,
			"shells faint (" .. faintest .. ") and small (" .. widest .. ")"
		)
		expect(findPart(w, "MoonRing") ~= nil, "a ring")
		w.run(6)
		expectClean(w, "moon impact")
	end
)

add(
	"world moon: reduced motion has no shake, no pulse and no flash; a distant impact does not shake",
	function(s)
		local w = s.makeWorld()
		w.gui.ReducedMotionEnabled = true
		local base = w.camera.CFrame
		local state = { arrivedAt = nil }
		w.Spells.playSpell("moon_crescent", moonContext(w, state))
		for _ = 1, 400 do
			w.camera.CFrame = base
			w.step(1 / 60)
			expect(
				w.binds.EldoriaScreenFx == nil and w.camera.CFrame.Position == base.Position,
				"never a screen effect"
			)
		end
		expect(state.arrivedAt ~= nil, "still arrives")
		expect(
			(w.created.MoonFlashOrb or 0) == 0 and (w.created.EldoriaScreenFxColor or 0) == 0,
			"no flash ball, no colour"
		)
		w.run(6)
		expectClean(w, "moon reduced")
		local far = s.makeWorld()
		far.camera.CFrame = far.CFrame.new(far.Vector3.new(900, 10, 900))
		local farState = { arrivedAt = nil }
		far.Spells.playSpell("moon_crescent", moonContext(far, farState))
		local shift = 0
		local at = far.camera.CFrame
		for _ = 1, 400 do
			far.camera.CFrame = at
			far.step(1 / 60)
			shift = math.max(shift, (far.camera.CFrame.Position - at.Position).Magnitude)
		end
		expect(farState.arrivedAt ~= nil and shift == 0, "no shake far away")
		far.run(6)
		expectClean(far, "moon far")
	end
)

add("world moon: stop and an evicted flight reset the screen effects and still arrive once", function(s)
	local w = s.makeWorld()
	local state = { arrivedAt = nil }
	local handle = w.Spells.playSpell("moon_crescent", moonContext(w, state, { owner = 2 }))
	expect(runToImpact(w, state), "arrives")
	w.step(1 / 60)
	expect(w.binds.EldoriaScreenFx ~= nil, "the shake runs")
	handle.stop()
	expect(next(w.binds) == nil and w.lighting:FindFirstChild("EldoriaScreenFxColor") == nil, "reset at once")
	w.run(1)
	expectClean(w, "moon stop")
	local arrived = 0
	local V = w.Vector3
	w.Spells.playSpell("moon_crescent", {
		owner = 2,
		from = V.new(0, 5, -30),
		to = V.new(30, 5, -60),
		onArrive = function()
			arrived += 1
		end,
	})
	w.run(0.15)
	for owner = 3, 12 do
		w.Spells.playSpell(
			"moon_crescent",
			{ owner = owner, from = V.new(0, 5, -30), to = V.new(30, 5, -60) }
		)
	end
	w.run(8)
	expect(arrived == 1, "arrival ran once (" .. arrived .. ")")
	expectClean(w, "moon evicted")
end)

-- Restyle: pure helpers, own textures, ground rune, release timing ----------------------------------------------------------

add("data: runeGround, withTipExtend and fadeSince are total and bounded", function(s)
	local b = s.bolts
	expect(b.runeGround(0, 3) == 0, "ground under the tip is kept")
	expect(b.runeGround(nil, 3) == nil and b.runeGround(0 / 0, 3) == nil, "nil and NaN give none")
	expect(b.runeGround(5, 3) == nil, "ground above the tip gives none")
	expect(b.runeGround(-20, 3) == nil, "ground far below the tip gives none")
	expect(b.runeGround(0, 0 / 0) == nil, "NaN tip height gives none")
	local shape = { midFrac = 0.5, tipExtend = 0, flickerWidth = 0.1, flickerAlpha = 0.1 }
	expect(b.withTipExtend(shape, 2).tipExtend == 2 and shape.tipExtend == 0, "copy with the extension")
	expect(
		b.withTipExtend(shape, -1).tipExtend == 0 and b.withTipExtend(shape, 0 / 0).tipExtend == 0,
		"bad is 0"
	)
	expect(b.fadeSince(0, 1) == 0 and b.fadeSince(2, 1) == 1 and b.fadeSince(-1, 1) == 0, "clamped")
	expect(b.fadeSince(1, 0) == 1 and b.fadeSince(0 / 0, 1) == 1, "degenerate input is finished")
end)

add(
	"data: the restyle uses shared textures, flipbook arcs, rune discs and keeps moon emitters[1] plain",
	function(s)
		local storm, moon = spec(s, "storm"), spec(s, "moon")
		local arcs = 0
		for _, item in ipairs(storm.emitters) do
			if item.spec.texture == "spell_arc_flipbook" then
				arcs += 1
				expect(
					item.spec.flipbook ~= nil and item.spec.flipbook.layout == "Grid4x4",
					item.name .. " flipbook"
				)
			end
		end
		expect(arcs >= 4, "storm has arc flipbooks (" .. arcs .. ")")
		expect(
			s.ember.textures[moon.emitters[1].spec.texture] ~= nil and moon.emitters[1].spec.flipbook == nil,
			"moon emitters[1] stays a plain engine sprite"
		)
		expect(
			s.textures.RUNE_KEYS[storm.runeDiscs.feet.texture]
				and s.textures.RUNE_KEYS[moon.runeDiscs.feet.texture],
			"runes"
		)
		expect(moon.crescent.sharp.texture == "spell_crescent", "crescent blade texture")
		local bad = deepClone(moon)
		bad.runeDiscs.feet.texture = "nope"
		expect(
			#s.bolts.validate("moon", bad, s.ember, 6, s.textures.textures, s.textures.FLIPBOOK_KEYS) > 0,
			"unknown disc texture is reported"
		)
	end
)

local function partCount(w: any, class: string): number
	local n = 0
	for _, inst in ipairs(if w.folder() ~= nil then w.folder():GetDescendants() else {}) do
		if inst.ClassName == class then
			n += 1
		end
	end
	return n
end

add(
	"world storm: the rig receives groundY - the rune circle lies on it, stays where cast and fades out",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local tool = w.newTool(V.new(0, 5, -30))
		local handle = w.Spells.playSpell("storm_thread", stormContext(w, { from = tool, groundY = 1 }))
		w.run(0.1, 1 / 60)
		local feet = findPart(w, "StormRuneFeet")
		expect(feet ~= nil, "ground rune exists with a usable groundY")
		local first = feet.CFrame.Position
		expect(math.abs(first.Y - 1) < 0.2, "on the ground height (" .. first.Y .. ")")
		tool:FindFirstChild("Handle").CFrame = w.CFrame.new(V.new(8, 5, -22))
		w.run(0.1, 1 / 60)
		local later = feet.CFrame.Position
		expect(
			(V.new(later.X, 0, later.Z) - V.new(first.X, 0, first.Z)).Magnitude < 1e-6,
			"never follows the tip"
		)
		w.run(2, 1 / 60)
		local beam = findPart(w, "StormRuneFeetDisc")
		expect(beam == nil or beam.Transparency.Keypoints[1].Value >= 0.999, "faded out")
		handle.stop()
		w.run(1)
		expectClean(w, "storm ground rune")
		local none = s.makeWorld()
		none.Spells.playSpell("storm_thread", stormContext(none, { groundY = 40 }))
		none.run(0.1, 1 / 60)
		expect(
			findPart(none, "StormRuneFeet") == nil,
			"an unusable groundY gives no ground rune, only the tip sigil"
		)
		expect(findPart(none, "StormRuneTip") ~= nil, "tip sigil")
		none.Spells.stopAll()
	end
)

add(
	"world moon: the rig receives groundY - latched rune circle, blade discs, trail taper; none without it",
	function(s)
		local w = s.makeWorld()
		local state = { arrivedAt = nil }
		w.Spells.playSpell("moon_crescent", moonContext(w, state, { groundY = 1 }))
		w.run(0.1, 1 / 60)
		local feet = findPart(w, "MoonRuneFeet")
		expect(feet ~= nil and math.abs(feet.CFrame.Position.Y - 1) < 0.2, "ground rune on groundY")
		local at = feet.CFrame.Position
		w.run(0.1, 1 / 60)
		expect((feet.CFrame.Position - at).Magnitude < 1e-6 or feet.CFrame.Position.Y == at.Y, "latched")
		expect(findPart(w, "BladeCoreBack") ~= nil and findPart(w, "CrescentDisc") ~= nil, "blade and trail")
		expect(runToImpact(w, state), "arrives")
		w.run(6)
		expectClean(w, "moon ground rune")
		local none = s.makeWorld()
		none.Spells.playSpell("moon_crescent", moonContext(none, { arrivedAt = nil }))
		none.run(0.1, 1 / 60)
		expect(
			findPart(none, "MoonRuneFeet") == nil and findPart(none, "MoonRuneTipDisc") ~= nil,
			"tip sigil only"
		)
		none.Spells.stopAll()
	end
)

add(
	"world: release comes exactly at the first phase of the catalogue (storm 0.3 s, moon 0.3 s), textured beams are gated",
	function(s)
		local w = s.makeWorld()
		w.contentMode = "Pending"
		w.Spells.playSpell("storm_thread", stormContext(w))
		local before = s.catalog.spells.storm_thread.phases[1].seconds - 0.05
		w.run(before, 1 / 60)
		expect(emitsOf(w, "ReleaseSparks", "StormAnchor") == 0, "no release before the charge ends")
		w.run(0.12, 1 / 60)
		expect(emitsOf(w, "ReleaseSparks", "StormAnchor") == 1, "released right after it")
		local glow = findPart(w, "BoltGlowFront")
		expect(
			glow ~= nil and glow.Transparency.Keypoints[1].Value == 1,
			"textured beam hidden while loading"
		)
		w.finishLoads("Success")
		w.run(0.1, 1 / 60)
		expect(partCount(w, "Beam") > 0, "beams exist")
		w.Spells.stopAll()
		local m = s.makeWorld()
		m.Spells.playSpell("moon_crescent", moonContext(m, { arrivedAt = nil }))
		m.run(s.catalog.spells.moon_crescent.phases[1].seconds - 0.05, 1 / 60)
		expect(emitsOf(m, "MoonRecoil", "SpellBody") == 0, "moon: no release in the windup")
		m.run(0.12, 1 / 60)
		expect(emitsOf(m, "MoonRecoil", "SpellBody") == 1, "moon: released at the end of the windup")
		m.Spells.stopAll()
	end
)

return cases
