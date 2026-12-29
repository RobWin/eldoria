--!strict
-- Tests for the mage-staff visuals (charge, projectile, impact, aura): SpellStaffDefs (data, caps, validation), source
-- guards and the REAL SpellFxStaff/SpellFx/SpellFxCore/SpellFxKit in the fake world (tests/shared/SpellFxWorld.luau).
-- Subject: { staff, ember, defs, makeWorld: () -> world, read: (string) -> string }
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, epsilon: number?): boolean
	return math.abs(a - b) <= (epsilon or 1e-6)
end

local function strip(source: string): string
	local code = string.gsub(source, "%-%-%[%[.-%]%]", "")
	code = string.gsub(code, "%-%-[^\n]*", "")
	return code
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "Staff FX: " .. name, run = run })
end

local KINDS = { "charge", "projectile", "impact", "aura" }

local function specOf(s: any, element: string, kind: string): any
	return s.staff.build(kind, s.defs.elements[element], s.ember, element)
end

local function validateAll(s: any): { string }
	return s.staff.validate(s.defs.elements, s.ember, s.textures.textures, s.textures.FLIPBOOK_KEYS)
end

local function clean(w: any, label: string)
	expect(w.effectInstances() == 0, label .. ": no instance is left (" .. w.effectInstances() .. ")")
	expect(w.folderCount() == 0 and w.connections() == 0, label .. ": no folder, no connection")
	expect(w.Core.activeCount() == 0, label .. ": the registry is empty")
	expect(w.destroyedWrites == 0, label .. ": nothing was written to a destroyed instance")
	expect(#w.warnings == 0, label .. ": no warning (" .. tostring(w.warnings[1]) .. ")")
	expect(w.ScreenFx.isIdle(), label .. ": the screen effects are idle")
end

local function partsNamed(w: any, name: string): { any }
	local out: { any } = {}
	local folder = w.folder()
	if folder ~= nil then
		for _, inst in ipairs(folder:GetDescendants()) do
			if inst.Name == name then
				table.insert(out, inst)
			end
		end
	end
	return out
end

-- Data ---------------------------------------------------------------------------------------------------------------

add("data: validates clean for six elements x four kinds, every kind is layered", function(s)
	local problems = validateAll(s)
	expect(#problems == 0, "validate: " .. tostring(problems[1]))
	for _, element in ipairs(s.defs.ELEMENTS) do
		for _, kind in ipairs(KINDS) do
			local spec = specOf(s, element, kind)
			local textures: { [string]: boolean } = {}
			for _, item in ipairs(spec.emitters) do
				textures[item.spec.texture] = true
				local key = item.spec.texture
				expect(
					s.ember.textures[key] ~= nil
						or s.textures.textures[key] ~= nil
						or s.ember.ownTextures[key] ~= nil,
					"known sprite key " .. key
				)
			end
			local n = 0
			for _ in pairs(textures) do
				n += 1
			end
			expect(n >= 3 and #spec.emitters >= 5, element .. "." .. kind .. " has layered emitters")
			expect(
				textures.smoke == true or textures.sparkle == true,
				kind .. " keeps a legacy sprite underneath"
			)
			expect(spec.light ~= nil, kind .. " has a light")
		end
		local projectile = specOf(s, element, "projectile")
		expect(
			projectile.trails.outer ~= nil
				and projectile.trails.inner ~= nil
				and projectile.trails.ribbon ~= nil,
			"three trails"
		)
		expect(projectile.orbit.count >= 2, "orbiting motes")
		local impact = specOf(s, element, "impact")
		expect(
			impact.shells.inner ~= nil and impact.ring ~= nil and impact.shellSizes ~= nil,
			"shells and ring"
		)
		for _, key in ipairs({ "inner", "outer" }) do
			local shell = impact.shells[key]
			expect(shell ~= nil, "shell " .. key)
		end
		local aura = specOf(s, element, "aura")
		expect(
			aura.rings.outer.speed * aura.rings.inner.speed < 0,
			"the aura rings turn in opposite directions"
		)
		expect(aura.disc ~= nil, "ground disc")
		local charge = specOf(s, element, "charge")
		expect(charge.orbit.count >= 3 and charge.halo ~= nil, "charge orbit and halo")
	end
	expect(s.staff.shake.peak <= 0.6 and s.staff.colour.peak <= 0.5, "the screen effects stay gentle")
end)

add(
	"data: every element has its own textured layers, flipbooks, a rune circle and a tapered bolt body",
	function(s)
		local runes: { [string]: string } = {}
		local books: { [string]: boolean } = {}
		for _, element in ipairs(s.defs.ELEMENTS) do
			local sharedOrOwn = function(key: string): boolean
				return s.textures.textures[key] ~= nil or s.ember.ownTextures[key] ~= nil
			end
			for _, kind in ipairs(KINDS) do
				local spec = specOf(s, element, kind)
				local textured = 0
				for _, item in ipairs(spec.emitters) do
					local key = item.spec.texture
					if sharedOrOwn(key) then
						textured += 1
						expect(
							item.spec.brightness ~= nil and item.spec.rotation ~= nil,
							item.name .. " is explicit"
						)
						if s.textures.FLIPBOOK_KEYS[key] or s.ember.FLIPBOOK_KEYS[key] then
							expect(item.spec.flipbook ~= nil, item.name .. " has its flipbook")
							books[key] = true
						end
					end
				end
				expect(textured >= 3, element .. "." .. kind .. " has own-textured layers")
			end
			local impact = specOf(s, element, "impact")
			local hasBook = false
			for _, item in ipairs(impact.emitters) do
				hasBook = hasBook or item.spec.flipbook ~= nil
			end
			expect(hasBook, element .. " impact has a flipbook")
			local rune = specOf(s, element, "charge").rune.key
			expect(sharedOrOwn(rune), element .. " rune texture exists")
			expect(specOf(s, element, "impact").rune.key == rune, "one rune per element")
			expect(specOf(s, element, "aura").runes.outer.key == rune, "the aura uses the element rune")
			runes[element] = rune
			local taper = specOf(s, element, "projectile").taper
			expect(taper ~= nil and #taper.layers >= 3 and taper.length > 0, element .. " has a tapered body")
			local glowLayers = 0
			for _, layer in ipairs(taper.layers) do
				if layer.texture ~= "" then
					glowLayers += 1
				end
			end
			expect(glowLayers == 1, "exactly one textured (gated) taper layer")
		end
		-- The element sets differ: frost, nature and moon runes are three different circles, fire has its own.
		expect(
			runes.frost ~= runes.nature and runes.nature ~= runes.moon and runes.fire ~= runes.frost,
			"distinct rune circles"
		)
		local n = 0
		for _ in pairs(books) do
			n += 1
		end
		expect(n >= 4, "several flipbook sheets are in use (" .. n .. ")")
	end
)

add(
	"data: every kind fits its particle cap and a normal sequence fits the legacy account unscaled",
	function(s)
		for _, element in ipairs(s.defs.ELEMENTS) do
			local total = 0
			for _, kind in ipairs(KINDS) do
				local budget = s.staff.particleBudget(specOf(s, element, kind))
				expect(
					budget <= s.staff.limits[kind].maxParticles,
					element .. "." .. kind .. " budget " .. budget
				)
				total += budget
			end
			expect(
				total <= s.defs.maxLegacyParticles,
				element .. " sequence " .. total .. " fits " .. s.defs.maxLegacyParticles
			)
			-- Filling every kind to its budget must exceed the account (so the cap is real, not decorative).
			local full = 0
			for _, kind in ipairs(KINDS) do
				full += s.staff.particleBudget(specOf(s, element, kind)) * s.defs.budgets[kind].maxActive
			end
			expect(full > s.defs.maxLegacyParticles, element .. " full budgets exceed the account")
		end
		for _, kind in ipairs(KINDS) do
			local limit = s.staff.limits[kind]
			expect(limit.maxLights == 1 and limit.maxParts <= 8, kind .. " part and light caps")
		end
	end
)

add("data: validate catches broken data", function(s)
	local saved = s.staff.limits.charge.maxParticles
	s.staff.limits.charge.maxParticles = 10
	local problems = validateAll(s)
	s.staff.limits.charge.maxParticles = saved
	local found = false
	for _, text in ipairs(problems) do
		found = found or string.find(text, "particle budget above the cap", 1, true) ~= nil
	end
	expect(found, "a cap below the budget is reported")
	local life = s.staff.limits.aura.maxParticleLife
	s.staff.limits.aura.maxParticleLife = 0.5
	local lifeProblems = validateAll(s)
	s.staff.limits.aura.maxParticleLife = life
	expect(#lifeProblems > 0, "a particle outliving the cap is reported")
	local shake = s.staff.shake.peak
	s.staff.shake.peak = 5
	local gentle = validateAll(s)
	s.staff.shake.peak = shake
	expect(#gentle > 0, "a violent shake is reported")
	expect(#validateAll(s) == 0, "restored data is clean")
end)

add("data: particle lifetimes end inside the fade of their kind", function(s)
	local tl = s.staff.timeline
	for _, kind in ipairs(KINDS) do
		local fade = s.defs.budgets[kind].fade
		for _, element in ipairs(s.defs.ELEMENTS) do
			local spec = specOf(s, element, kind)
			for _, item in ipairs(spec.emitters) do
				local life = item.spec.lifetime.max
				expect(life <= fade + 1e-9, item.name .. " lives longer than the fade of " .. kind)
				if item.phase == "residue" then
					expect(
						tl.residue + life <= tl.light + fade + 1e-9,
						item.name .. " residue outlives the fade"
					)
				end
			end
			for _, trail in pairs(spec.trails or {}) do
				expect(trail.lifetime <= fade + 1e-9, "trail lifetime inside the fade")
			end
		end
	end
	expect(tl.ring <= tl.light and tl.shellOuter <= tl.light, "shells and ring end with the light")
	expect(tl.light <= s.defs.budgets.impact.maxDuration, "the impact ends before its expiry")
end)

-- World --------------------------------------------------------------------------------------------------------------

add(
	"world: all kinds of all elements play through, stay inside their caps and leave nothing behind",
	function(s)
		for _, reduced in ipairs({ false, true }) do
			for _, element in ipairs(s.defs.ELEMENTS) do
				local w = s.makeWorld()
				w.gui.ReducedMotionEnabled = reduced
				local V = w.Vector3
				local arrived = 0
				local handles = {
					w.SpellFx.playCharge(V.new(0, 5, -20), element),
					w.SpellFx.playProjectile(V.new(6, 5, -20), V.new(6, 5, -50), element, function()
						arrived += 1
					end),
					w.SpellFx.playImpact(V.new(3, 1, -30), element),
					w.SpellFx.playAura(V.new(-6, 0, -30), 8, element),
				}
				for index, handle in ipairs(handles) do
					expect(handle.isActive(), element .. " kind " .. index .. " starts")
				end
				for _, entry in ipairs(w.Core.activeEntries()) do
					local limit = s.staff.limits[entry.kind]
					expect(#entry.parts <= limit.maxParts, entry.kind .. " parts " .. #entry.parts)
					expect(#entry.lights <= limit.maxLights, entry.kind .. " lights " .. #entry.lights)
					local budget = s.staff.particleBudget(specOf(s, element, entry.kind))
					if reduced then
						expect(entry.particles <= budget + 1e-6, entry.kind .. " reduced reserves less")
					else
						expect(
							near(entry.particles, budget),
							entry.kind
								.. " reserves its full budget unscaled: "
								.. entry.particles
								.. " vs "
								.. budget
						)
					end
				end
				expect(
					w.ScreenFx.isIdle() == reduced,
					"the impact shakes and pulses the screen unless motion is reduced"
				)
				w.run(0.8)
				expect(arrived == 1, "the bolt arrived once")
				if reduced then
					expect(w.ScreenFx.isIdle(), "no shake and no colour pulse under reduced motion")
					expect(#partsNamed(w, "StaffFlashOrb") == 0, "no flash ball under reduced motion")
				end
				w.run(0.2)
				for _, handle in ipairs(handles) do
					handle.stop()
				end
				w.run(8)
				clean(w, element .. (if reduced then " reduced" else ""))
			end
		end
	end
)

add(
	"world: rune discs and the tapered bolt body are built, flat, unscrolled and hidden until the texture loads",
	function(s)
		for _, element in ipairs({ "fire", "frost" }) do
			local w = s.makeWorld()
			local V = w.Vector3
			w.SpellFx.playCharge(V.new(0, 5, -20), element)
			w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -50), element, nil)
			w.SpellFx.playAura(V.new(-6, 0, -30), 8, element)
			w.SpellFx.playImpact(V.new(3, 1, -30), element)
			w.step(1 / 30)
			for _, name in ipairs({
				"RuneFlat",
				"RuneStand",
				"RuneImpact",
				"Rune_outer",
				"Rune_inner",
				"BoltBeamGlowBack",
				"BoltBeamGlowFront",
			}) do
				local found = partsNamed(w, name)
				expect(#found >= 1, element .. " builds " .. name)
				for _, beam in ipairs(found) do
					expect(beam.TextureSpeed == 0, name .. " does not scroll")
					if string.find(name, "Rune", 1, true) ~= nil then
						expect(beam.FaceCamera == false, name .. " lies flat")
					end
				end
			end
			expect(#partsNamed(w, "SpellImpact") == 1, "exactly one SpellImpact")
			w.SpellFx.stopAll()
			clean(w, "discs " .. element)
		end
	end
)

add("world: the impact gives ONE shake and ONE colour pulse and cleans them on every exit", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	w.SpellFx.playImpact(V.new(0, 1, -30), "fire")
	expect(
		not w.ScreenFx.isIdle() and w.binds.EldoriaScreenFx ~= nil,
		"the screen step runs after the impact"
	)
	w.SpellFx.stopAll()
	expect(w.ScreenFx.isIdle(), "stopAll resets the shake and the pulse")
	w.run(1)
	w.SpellFx.playImpact(V.new(0, 1, -30), "moon")
	w.run(3)
	expect(w.ScreenFx.isIdle(), "they end on their own")
	clean(w, "screen")
end)

add("world: the charge follows the tip and the tip is the SpellTip attachment, Blade or Handle", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local tool = w.newTool(V.new(0, 5, -10)) -- Handle 1x1x4, tip = centre + (0, 0, -2)
	local handle = w.SpellFx.playCharge(tool, "storm")
	w.run(0.2)
	local host = partsNamed(w, "SpellCharge")[1]
	expect(
		host ~= nil and near(host.CFrame.Position.Z, -12, 1e-4) and near(host.CFrame.Position.Y, 5, 1e-4),
		"starts at the tip"
	)
	local holder = tool.Parent
	local part = tool:FindFirstChild("Handle")
	part.CFrame = w.CFrame.new(V.new(8, 7, -10))
	w.run(0.1)
	expect(
		near(host.CFrame.Position.X, 8, 1e-4) and near(host.CFrame.Position.Y, 7, 1e-4),
		"follows the tip every frame"
	)
	for _, name in ipairs({ "CoreBall", "HaloBall", "OrbitMote1" }) do
		local orb = partsNamed(w, name)[1]
		expect(orb ~= nil and near(orb.CFrame.Position.X, 8, 2.5), name .. " builds up at the tip")
	end
	holder:Destroy()
	w.run(3)
	expect(not handle.isActive(), "gone with the tool")
	clean(w, "tip")
end)

add("world: directions come from tip to target, never from the tool orientation (tilted tool)", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local tool = w.newTool(V.new(0, 5, -10))
	local handle = tool:FindFirstChild("Handle")
	handle.CFrame = w.CFrame.new(V.new(0, 5, -10)) * w.CFrame.Angles(math.pi / 2, 0, 0) -- long axis points up: tip = +2 up
	local tip = w.SpellFx.tipPosition(tool)
	expect(tip ~= nil and near(tip.Y, 7, 1e-4), "the tip of the tilted tool is above its centre")
	local target = V.new(30, 7, -10)
	local arrived = 0
	w.SpellFx.playProjectile(tool, target, "frost", function()
		arrived += 1
	end)
	w.step(0.05)
	local head = partsNamed(w, "SpellProjectile")[1]
	expect(
		head ~= nil and near(head.CFrame.LookVector.X, 1, 1e-4) and near(head.CFrame.LookVector.Y, 0, 1e-4),
		"the head faces tip -> target (+X)"
	)
	w.run(1)
	expect(arrived == 1, "arrived")
	local spray = partsNamed(w, "SprayHost")[1]
	expect(spray ~= nil, "the impact has a spray host")
	local expected = (V.new(-1, 0, 0) + V.new(0, 0.35, 0)).Unit
	expect(
		(spray.CFrame.UpVector - expected).Magnitude < 1e-3,
		"the spray points back along the flight, not along the tool"
	)
	w.SpellFx.stopAll()
	clean(w, "tilted")
end)

add(
	"world: a direction-neutral impact sprays upwards and an evicted or culled bolt still passes its direction",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		w.SpellFx.playImpact(V.new(0, 1, -30), "nature")
		local neutral = partsNamed(w, "SprayHost")[1]
		expect(neutral ~= nil and near(neutral.CFrame.UpVector.Y, 1, 1e-6), "neutral impact: spray up")
		w.SpellFx.stopAll()
		-- an evicted bolt (first of nine, flying along +X)
		local cap = w.Defs.budgets.projectile.maxActive
		w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(40, 5, -20), "fire", nil)
		for index = 1, cap do
			w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -50 - index), "fire", nil)
		end
		w.run(0.8)
		local found = false
		for _, spray in ipairs(partsNamed(w, "SprayHost")) do
			if spray.CFrame.Position.X > 30 then
				found = true
				expect(
					spray.CFrame.UpVector.X < -0.8,
					"the evicted bolt's impact sprays back along its flight"
				)
			end
		end
		expect(found, "the evicted bolt still made its impact")
		w.SpellFx.stopAll()
		-- a bolt culled at the start (beyond the camera distance), flying along +Z towards the camera
		local far = s.makeWorld()
		far.SpellFx.playProjectile(V.new(0, 5, -240), V.new(0, 5, -190), "storm", nil)
		far.run(1)
		local sprays = partsNamed(far, "SprayHost")
		expect(
			#sprays == 1 and sprays[1].CFrame.UpVector.Z < -0.8,
			"the virtual bolt's impact sprays back along its flight"
		)
		far.SpellFx.stopAll()
		clean(far, "culled")
	end
)

add(
	"world: particle account: the unscaled sequence peaks within 1500, a tight account scales bursts and rates",
	function(s)
		for _, element in ipairs({ "fire", "moon" }) do
			local w = s.makeWorld()
			local V = w.Vector3
			w.SpellFx.playCharge(V.new(0, 5, -20), element)
			w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -60), element, nil)
			w.SpellFx.playAura(V.new(-6, 0, -30), 8, element)
			w.run(0.3)
			w.SpellFx.playImpact(V.new(3, 1, -30), element)
			local peak = 0
			for _ = 1, 150 do
				w.step(1 / 30)
				peak = math.max(peak, w.particleBound())
				expect(w.particleBound() <= 1500, "bound " .. w.particleBound())
			end
			expect(peak > 100, "particles flowed (" .. peak .. ")")
			local reserved = 0
			for _, kind in ipairs(KINDS) do
				reserved += s.staff.particleBudget(specOf(s, element, kind))
			end
			expect(
				w.Core.legacyParticles() <= reserved + 1e-6,
				"the account is the sum of the four budgets, unscaled"
			)
			w.SpellFx.stopAll()
			clean(w, "sequence " .. element)
		end
		for _, cap in ipairs({ 60, 1 }) do
			local w = s.makeWorld()
			w.Defs.maxLegacyParticles = cap
			local V = w.Vector3
			w.SpellFx.playImpact(V.new(0, 1, -30), "fire")
			w.SpellFx.playCharge(V.new(0, 5, -20), "fire")
			w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -40), "fire", nil)
			w.SpellFx.playAura(V.new(5, 0, -30), 8, "fire")
			for _ = 1, 120 do
				w.step(1 / 30)
				expect(
					w.particleBound() <= cap + 1e-6,
					"tight account " .. cap .. ": bound " .. w.particleBound()
				)
				expect(w.Core.legacyParticles() <= cap + 1e-6, "the reserved account stays within " .. cap)
			end
			expect(w.emitted <= cap, "the bursts add up to at most the account (" .. w.emitted .. ")")
			w.SpellFx.stopAll()
			clean(w, "tight " .. cap)
		end
	end
)

add("world: evicted bolts release their reserved particles, so live ones keep getting some", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local one = 0
	for index = 1, 20 do
		w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(index, 5, -80), "fire", nil)
		w.step(1 / 30)
		if index == 1 then
			one = w.Core.legacyParticles()
		end
		expect(w.Core.legacyParticles() <= 1500 + 1e-6, "the account stays within 1500")
	end
	expect(one > 0, "the first bolt reserved particles")
	local virtual, live = 0, 0
	for _, entry in ipairs(w.Core.activeEntries()) do
		if entry.group == "legacy" and entry.kind == "projectile" then
			if entry.virtual then
				virtual += 1
				expect(
					entry.particles == 0,
					"an evicted bolt holds no reservation (" .. entry.particles .. ")"
				)
			else
				live += 1
				expect(entry.particles > 0, "a live bolt holds its reservation")
			end
		end
	end
	expect(
		virtual > 0 and live > 0,
		"bolts were evicted (" .. virtual .. ") and live ones remain (" .. live .. ")"
	)
	expect(w.particleBound() > 0, "live bolts have particles")
	w.SpellFx.stopAll()
	clean(w, "evicted bolts")
end)

add("world: the main layers are reserved first when the account is tight", function(s)
	local w = s.makeWorld()
	w.Defs.maxLegacyParticles = 60
	w.SpellFx.playImpact(w.Vector3.new(0, 1, -30), "fire")
	local sparks = 0
	local flash = 0
	for _, burst in ipairs(w.bursts) do
		if burst.emitter.Name == "ImpactSparks" then
			sparks += burst.count
		elseif burst.emitter.Name == "ImpactSprites" then
			flash += burst.count
		end
	end
	expect(sparks >= 30, "the first (main) layer keeps nearly all of its burst (" .. sparks .. ")")
	expect(flash == 0, "the garnish at the end got nothing")
	w.SpellFx.stopAll()
	clean(w, "main first")
end)

add("world: stop and stopAll on every kind clean up at once and twice is harmless", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	for _ = 1, 3 do
		w.SpellFx.playCharge(V.new(0, 5, -20), "arcane")
		w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -60), "arcane", nil)
		w.SpellFx.playImpact(V.new(3, 1, -30), "arcane")
		w.SpellFx.playAura(V.new(-6, 0, -30), 30, "arcane")
		w.run(0.3)
	end
	w.SpellFx.stopAll()
	w.SpellFx.stopAll()
	clean(w, "stopAll")
end)

-- Source guards ------------------------------------------------------------------------------------------------------

add(
	"source: SpellFxStaff is a rig only: no connection, no folder, no instance of its own, no gameplay",
	function(s)
		local raw = s.read("src/client/SpellFxStaff.luau")
		local code = strip(raw)
		expect(string.find(raw, "--!strict", 1, true) == 1, "strict")
		for _, needle in ipairs({
			"Heartbeat",
			":Connect",
			"RunService",
			"Instance.new",
			"FOLDER_NAME",
			":Destroy()",
			"task.",
			"while ",
			"RenderStepped",
			"Tween",
			"RemoteEvent",
			"FireServer",
			"Humanoid",
			"TakeDamage",
			"Touched",
			"Raycast",
			"Damage",
			"Mana",
			"Cooldown",
		}) do
			expect(string.find(code, needle, 1, true) == nil, "SpellFxStaff must not contain " .. needle)
		end
		for _, needle in ipairs({
			"SpellFxCore",
			"SpellFxKit",
			"ScreenFx",
			"SpellStaffDefs",
			"ScreenFx.cancel",
			"Core.addCleanup",
		}) do
			expect(string.find(code, needle, 1, true) ~= nil, "SpellFxStaff uses " .. needle)
		end
		expect(string.find(code, 'WaitForChild("SpellFx")', 1, true) == nil, "no cycle back to SpellFx")
		local defs = strip(s.read("src/shared/Eldoria/SpellStaffDefs.luau"))
		for _, needle in ipairs({
			"require(",
			"game:",
			"workspace",
			"Instance.",
			"task.",
			"Vector3",
			"Color3",
			"CFrame",
		}) do
			expect(string.find(defs, needle, 1, true) == nil, "SpellStaffDefs must not contain " .. needle)
		end
		local facade = strip(s.read("src/client/SpellFx.luau"))
		expect(
			string.find(facade, "Staff.impact(position, element, nil)", 1, true) ~= nil,
			"playImpact is direction-neutral"
		)
		expect(string.find(facade, "Instance.new", 1, true) == nil, "SpellFx creates no instance")
	end
)

add("source: the core reserves deferred bursts and the kit applies the same scale", function(s)
	local core = strip(s.read("src/client/SpellFxCore.luau"))
	expect(
		string.find(core, "deferred", 1, true) ~= nil and string.find(core, "spec.fires", 1, true) ~= nil,
		"Core reserves deferred emitters"
	)
	local kit = strip(s.read("src/client/SpellFxKit.luau"))
	expect(
		string.find(kit, "item.legacy", 1, true) ~= nil and string.find(kit, "* factor", 1, true) ~= nil,
		"Kit applies the legacy factor"
	)
end)

add("source: files are registered and documented", function(s)
	local inventory = s.read("scripts/validate-source-inventory.luau")
	for _, path in ipairs({
		"src/shared/Eldoria/SpellStaffDefs.luau",
		"src/client/SpellFxStaff.luau",
		"tests/shared/SpellStaffCases.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	expect(
		string.find(doc, "SpellFxStaff", 1, true) ~= nil
			and string.find(doc, "SpellStaffDefs", 1, true) ~= nil,
		"docs/FX-KIT.md documents the staff rig"
	)
	local architecture = s.read("docs/ARCHITECTURE.md")
	expect(
		string.find(architecture, "SpellFxStaff", 1, true) ~= nil,
		"docs/ARCHITECTURE.md mentions SpellFxStaff"
	)
	local bb = s.read("sys42/spec/wiki/building-blocks/BB-073-client-fx-kit-fire-water-lava-underwater.md")
	expect(string.find(bb, "SpellFxStaff", 1, true) ~= nil, "BB-073 mentions SpellFxStaff")
end)

return cases
