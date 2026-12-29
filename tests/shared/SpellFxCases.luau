--!strict
-- Tests for the spell visuals: SpellFxDefs (data + validation), SpellFxLogic (pure rules) and source guards for
-- the client module SpellFx (presentation only, own folder, one frame connection, no gameplay hooks).
-- Subject: { defs, logic, fxDefs (FxDefs, for the texture subset check), read: (string) -> string }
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

local function strip(source: string): string
	local code = string.gsub(source, "%-%-%[%[.-%]%]", "")
	code = string.gsub(code, "%-%-[^\n]*", "")
	return code
end

local function count(code: string, needle: string): number
	local _, n = string.gsub(code, needle, "")
	return n
end

local function has(list: { string }, needle: string): boolean
	for _, item in ipairs(list) do
		if string.find(item, needle, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "Spell FX: " .. name, run = run })
end

-- Defs ---------------------------------------------------------------------------------------------------------

add("defs validate clean and cover six elements x four kinds", function(s)
	local problems = s.defs.validate()
	expect(#problems == 0, "validate: " .. tostring(problems[1]))
	expect(
		#s.defs.ELEMENTS == 6 and #s.defs.KINDS == 4,
		"six elements (arcane fire frost nature moon storm), four kinds"
	)
	expect(s.defs.elements.moon ~= nil and s.defs.elements.storm ~= nil, "moon and storm have palettes")
	expect(s.defs.DEFAULT_ELEMENT == "arcane", "arcane is the default")
	for _, element in ipairs(s.defs.ELEMENTS) do
		expect(s.defs.elements[element] ~= nil, "palette " .. element)
		for _, kind in ipairs(s.defs.KINDS) do
			expect(s.defs.effects[element][kind] ~= nil, element .. "." .. kind)
		end
	end
	for _, kind in ipairs(s.defs.KINDS) do
		expect(s.defs.budgets[kind] ~= nil, "budget " .. kind)
	end
end)

add("defs: every layer exists (layered emitters, trails, lights)", function(s)
	for _, element in ipairs(s.defs.ELEMENTS) do
		local set = s.defs.effects[element]
		for _, name in ipairs({ "motes", "core", "halo", "wisps" }) do
			expect(set.charge[name] ~= nil, "charge." .. name)
		end
		for _, name in ipairs({ "core", "glow", "sparks", "trailOuter", "trailInner" }) do
			expect(set.projectile[name] ~= nil, "projectile." .. name)
		end
		for _, name in ipairs({ "flash", "burst", "puff", "shock", "sparks" }) do
			expect(set.impact[name] ~= nil, "impact." .. name)
		end
		expect(set.impact.flashSphere ~= nil and set.impact.ring ~= nil, "impact flash sphere and beam ring")
		expect(set.impact.sparks.orientation == "VelocityParallel", "impact sparks are stretched")
		expect(set.charge.orb ~= nil and set.charge.orbit.count >= 1, "charge core ball and orbiting motes")
		expect(set.projectile.orb ~= nil, "projectile head ball")
		expect(set.aura.rings.outer ~= nil and set.aura.rings.inner ~= nil, "aura has two beam rings")
		expect(
			set.aura.rings.outer.speed * set.aura.rings.inner.speed < 0,
			"the aura rings turn in opposite directions"
		)
		expect(
			set.impact.flashSphere.life <= set.impact.lightFade
				and set.impact.ring.life <= set.impact.lightFade,
			"flash sphere and ring end with the impact"
		)
		for _, name in ipairs({ "ring", "motes", "ground" }) do
			expect(set.aura[name] ~= nil, "aura." .. name)
		end
		for _, kind in ipairs(s.defs.KINDS) do
			expect(set[kind].light ~= nil, kind .. " has a light")
		end
	end
end)

add(
	"defs: elements differ visibly: arcane purple-blue, fire warm, frost cold, nature green, moon silver, storm yellow",
	function(s)
		local seen: { [string]: boolean } = {}
		for _, element in ipairs(s.defs.ELEMENTS) do
			local glow = s.defs.elements[element].glow
			local key = string.format("%.2f/%.2f/%.2f", glow.r, glow.g, glow.b)
			expect(not seen[key], "glow colours must differ: " .. element)
			seen[key] = true
		end
		local fire = s.defs.elements.fire.glow
		local frost = s.defs.elements.frost.glow
		local nature = s.defs.elements.nature.glow
		local arcane = s.defs.elements.arcane.glow
		expect(fire.r > fire.b, "fire is warm")
		expect(frost.b > frost.r, "frost is cold")
		expect(nature.g > nature.r and nature.g > nature.b, "nature is green")
		expect(arcane.b > arcane.g, "arcane is violet-blue")
		local moon = s.defs.elements.moon.glow
		local storm = s.defs.elements.storm.glow
		expect(moon.b > moon.r and moon.r > 0.6 and moon.g > 0.6, "moon is pale silver-blue")
		expect(storm.r > storm.b and storm.g > storm.b and storm.g > 0.7, "storm is electric yellow")
		for _, element in ipairs({ "moon", "storm" }) do
			local palette = s.defs.elements[element]
			expect(
				palette.core.r + palette.core.g + palette.core.b <= 2.95,
				element .. " core is not pure white"
			)
		end
	end
)

add("defs: only built-in particle sprites, a subset of the FX kit sprites, no asset ids", function(s)
	local kit: { [string]: boolean } = {}
	for _, value in pairs(s.fxDefs.textures) do
		kit[value] = true
	end
	for key, value in pairs(s.defs.textures) do
		expect(string.find(value, "rbxasset://textures/particles/", 1, true) == 1, key .. " is built in")
		expect(string.find(value, "rbxassetid", 1, true) == nil, key .. " is no asset id")
		expect(kit[value] == true, key .. " is a sprite the FX kit already uses")
	end
end)

add("defs: budgets, flight and reduced motion are bounded and consistent", function(s)
	for _, kind in ipairs(s.defs.KINDS) do
		local b = s.defs.budgets[kind]
		expect(b.maxActive >= 1 and b.maxActive <= 12, kind .. " maxActive is small")
		expect(
			b.maxDistance > 0 and b.hysteresis >= 0 and b.maxDuration > 0 and b.fade > 0,
			kind .. " numbers"
		)
	end
	local f = s.defs.flight
	expect(f.maxRange / f.speed <= f.maxTime, "a full-range flight fits maxTime")
	expect(
		f.maxTime <= s.defs.budgets.projectile.maxDuration,
		"projectile expiry outlasts the longest flight"
	)
	local r = s.defs.reducedMotion
	expect(
		r.rateScale < 1 and r.burstScale < 1 and r.pulseScale == 0 and r.trailScale < 1,
		"reduced motion lowers"
	)
	local a = s.defs.area
	expect(a.minRadius <= a.defaultRadius and a.defaultRadius <= a.maxRadius, "aura radius bounds")
end)

add("defs: validate catches broken data", function(s)
	local function mutate(change: (any) -> ()): { string }
		local clone = deepClone(s.defs)
		change(clone)
		return s.defs.validate(clone)
	end
	expect(
		has(
			mutate(function(d)
				d.textures.sparkle = "rbxassetid://1"
			end),
			"built-in"
		),
		"asset id sprite"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.fire.charge.motes.texture = "nope"
			end),
			"unknown texture"
		),
		"unknown texture key"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.frost.impact.burst.rate = 0 / 0
			end),
			"rate"
		),
		"NaN rate"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.nature.aura.ring.shape = "Cone"
			end),
			"shape"
		),
		"bad shape"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.arcane.charge.wisps.rate = 0
			end),
			"emits nothing"
		),
		"emits nothing"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.arcane.projectile.light.range = 500
			end),
			"range"
		),
		"light range"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.arcane.projectile.trailOuter.lifetime = 9
			end),
			"lifetime"
		),
		"trail lifetime"
	)
	expect(
		has(
			mutate(function(d)
				d.budgets.aura.fade = 0.1
			end),
			"fade must cover"
		),
		"fade shorter than particles"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.fire.impact.ring.life = 5
			end),
			"impact.ring"
		),
		"ring outlasting the impact"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.frost.aura.rings.inner = nil
			end),
			"aura.rings.inner"
		),
		"missing aura ring"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.arcane.charge.orb.size1 = 0 / 0
			end),
			"charge.orb"
		),
		"NaN orb size"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.arcane.impact.sparks.orientation = "Sideways"
			end),
			"orientation"
		),
		"bad orientation"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.fire = nil
			end),
			"effects.fire missing"
		),
		"missing element"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.moon = nil
			end),
			"effects.moon missing"
		),
		"missing moon effects"
	)
	expect(
		has(
			mutate(function(d)
				d.effects.storm.projectile.sparks.rate = 0 / 0
			end),
			"effects.storm.projectile.sparks"
		),
		"broken storm data"
	)
	expect(
		has(
			mutate(function(d)
				d.elements.moon.glow.g = -1
			end),
			"0..1"
		),
		"moon colour channel"
	)
	expect(
		has(
			mutate(function(d)
				d.virtualCap = 0
			end),
			"virtualCap"
		),
		"virtual cap"
	)
	expect(
		has(
			mutate(function(d)
				d.budgets.charge.maxActive = 0
			end),
			"budgets.charge"
		),
		"zero budget"
	)
	expect(
		has(
			mutate(function(d)
				d.flight.maxRange = 10000
			end),
			"maxTime"
		),
		"flight longer than maxTime"
	)
	expect(
		has(
			mutate(function(d)
				d.elements.frost.glow.r = 2
			end),
			"0..1"
		),
		"colour channel"
	)
	expect(
		has(
			mutate(function(d)
				d.reducedMotion.rateScale = 3
			end),
			"reducedMotion"
		),
		"reduced motion scale"
	)
end)

-- Logic --------------------------------------------------------------------------------------------------------

add("logic: element fallback is case-insensitive and defaults to arcane", function(s)
	local known = s.defs.elements
	local default = s.defs.DEFAULT_ELEMENT
	expect(s.logic.resolveElement("fire", known, default) == "fire", "known")
	expect(s.logic.resolveElement("Frost", known, default) == "frost", "case-insensitive")
	local badValues: { any } = { "void", "", 5, true }
	for _, bad in ipairs(badValues) do
		expect(s.logic.resolveElement(bad, known, default) == "arcane", "unknown " .. tostring(bad))
	end
	expect(s.logic.resolveElement(nil, known, default) == "arcane", "nil")
end)

add("logic: sanitising rejects NaN, infinity and non-numbers", function(s)
	local l = s.logic
	expect(l.sanitize(5, 1, 10, 3) == 5, "inside")
	expect(l.sanitize(50, 1, 10, 3) == 10 and l.sanitize(-5, 1, 10, 3) == 1, "clamped")
	expect(l.sanitize(0 / 0, 1, 10, 3) == 3, "NaN -> fallback")
	expect(l.sanitize(math.huge, 1, 10, 3) == 3, "inf -> fallback")
	expect(l.sanitize("7", 1, 10, 3) == 3, "string -> fallback")
	expect(l.sanitize(nil, 1, 10, 99) == 10, "fallback is clamped too")
	local a = s.defs.area
	expect(l.sanitizeRadius(nil, a) == a.defaultRadius, "default radius")
	expect(
		l.sanitizeRadius(1000, a) == a.maxRadius and l.sanitizeRadius(0, a) == a.minRadius,
		"radius bounds"
	)
	expect(l.sanitizeRadius(0 / 0, a) == a.defaultRadius, "NaN radius")
	expect(l.cleanVec({ x = 1, y = 2, z = 3 }) ~= nil, "vec ok")
	expect(l.cleanVec({ x = 1, y = 0 / 0, z = 3 }) == nil, "vec NaN")
	expect(l.cleanVec({ x = 1, y = 2 }) == nil and l.cleanVec(5) == nil, "vec malformed")
end)

add("logic: clampTarget pulls far targets back to the range", function(s)
	local l = s.logic
	local from = { x = 0, y = 0, z = 0 }
	local near1, d1, c1 = l.clampTarget(from, { x = 30, y = 0, z = 40 }, 100)
	expect(near1 ~= nil and near(d1, 50) and not c1, "inside the range is untouched")
	local far, d2, c2 = l.clampTarget(from, { x = 300, y = 0, z = 400 }, 100)
	expect(far ~= nil and c2 and near(d2, 100), "far target is clamped")
	expect(far ~= nil and near(far.x, 60) and near(far.z, 80), "clamped along the line")
	expect(l.clampTarget(from, { x = 0 / 0, y = 0, z = 0 }, 100) == nil, "NaN target")
	expect(l.clampTarget({ x = math.huge, y = 0, z = 0 }, from, 100) == nil, "infinite origin")
	expect(l.clampTarget(from, from, 0) == nil, "zero range")
	local same, d3 = l.clampTarget(from, from, 100)
	expect(same ~= nil and d3 == 0, "zero length flight is allowed")
end)

add("logic: flight time and position", function(s)
	local l = s.logic
	expect(near(l.flightTime(60, 60, 0.05, 4), 1), "60 studs at 60/s is 1 s")
	expect(l.flightTime(0, 60, 0.05, 4) == 0.05, "min time")
	expect(l.flightTime(10000, 60, 0.05, 4) == 4, "max time")
	expect(l.flightTime(0 / 0, 60, 0.05, 4) == 0.05, "NaN distance")
	expect(l.flightTime(10, 0, 0.05, 4) == 4, "zero speed")
	local from, to = { x = 0, y = 0, z = 0 }, { x = 10, y = 20, z = -30 }
	local mid = l.flightPosition(from, to, 0.5, 1)
	expect(near(mid.x, 5) and near(mid.y, 10) and near(mid.z, -15), "midpoint")
	local past = l.flightPosition(from, to, 9, 1)
	expect(past.x == 10 and past.y == 20 and past.z == -30, "clamped at the end")
	local before = l.flightPosition(from, to, -3, 1)
	expect(before.x == 0 and before.y == 0, "clamped at the start")
	local bad = l.flightPosition(from, to, 0 / 0, 1)
	expect(bad.x == 10, "NaN elapsed counts as arrived")
	local zero = l.flightPosition(from, to, 0.2, 0)
	expect(zero.x == 10, "zero duration is the end")
end)

add("logic: area rate scaling is bounded", function(s)
	local l = s.logic
	expect(l.areaRateScale(8, 8, "area") == 1 and l.areaRateScale(8, 8, "radius") == 1, "reference radius")
	expect(
		near(l.areaRateScale(16, 8, "radius"), 2) and near(l.areaRateScale(16, 8, "area"), 4),
		"double radius"
	)
	expect(l.areaRateScale(1000, 8, "area") == 6, "capped above")
	expect(l.areaRateScale(0.1, 8, "area") == 0.25, "capped below")
	expect(l.areaRateScale(16, 8, nil) == 1 and l.areaRateScale(16, 8, "none") == 1, "no scaling")
	expect(l.areaRateScale(0 / 0, 8, "area") == 1 and l.areaRateScale(8, 0, "area") == 1, "bad numbers")
end)

add("logic: cull visibility has hysteresis and tolerates a missing camera", function(s)
	local l = s.logic
	expect(l.cullVisible(100, 160, 15, false), "inside")
	expect(not l.cullVisible(170, 160, 15, false), "outside, hidden stays hidden")
	expect(
		l.cullVisible(170, 160, 15, true),
		"outside the limit but inside the hysteresis band, visible stays"
	)
	expect(not l.cullVisible(176, 160, 15, true), "beyond the band")
	expect(l.cullVisible(0 / 0, 160, 15, false), "no camera distance counts as visible")
end)

add("logic: pulse stays inside its amplitude and fade factor runs 1 to 0", function(s)
	local l = s.logic
	for i = 0, 200 do
		local p = l.pulse(i * 0.037, 3, 0.3)
		expect(p >= 0.7 - 1e-9 and p <= 1.3 + 1e-9, "pulse bound at " .. i)
	end
	expect(l.pulse(1.5, 3, 0) == 1, "zero amplitude is constant")
	expect(l.pulse(0 / 0, 3, 0.3) == 1, "NaN time")
	expect(l.pulse(1, 3, 5) >= 0, "amplitude is capped so the light never goes negative")
	expect(l.fadeFactor(0, 1) == 1 and near(l.fadeFactor(0.25, 1), 0.75) and l.fadeFactor(2, 1) == 0, "fade")
	expect(l.fadeFactor(0, 0) == 0 and l.fadeFactor(0 / 0, 1) == 0, "bad fade")
end)

add("logic: tip offset is the local -Z end face", function(s)
	local l = s.logic
	local staff = l.tipOffset({ x = 1, y = 1, z = 4 })
	expect(staff ~= nil and staff.z == -2 and staff.x == 0 and staff.y == 0, "handle 1x1x4")
	local blade = l.tipOffset({ x = 0.6, y = 0.6, z = 2 })
	expect(blade ~= nil and blade.z == -1, "blade 0.6x0.6x2")
	expect(l.tipOffset({ x = 1, y = 1, z = 0 }) == nil, "flat part")
	expect(l.tipOffset({ x = 1, y = 1, z = 0 / 0 }) == nil, "NaN size")
	expect(l.tipOffset(nil) == nil, "nil")
end)

add("logic: admit evicts the oldest entries, ties by id", function(s)
	local l = s.logic
	local entries = {
		{ id = 3, startedAt = 30 },
		{ id = 1, startedAt = 10 },
		{ id = 2, startedAt = 20 },
	}
	expect(#l.admit(entries, 4) == 0, "room left")
	local one = l.admit(entries, 3)
	expect(#one == 1 and one[1] == 1, "oldest is evicted for one more")
	local two = l.admit(entries, 2)
	expect(#two == 2 and two[1] == 1 and two[2] == 2, "two oldest in order")
	local tie = l.admit({ { id = 9, startedAt = 5 }, { id = 4, startedAt = 5 } }, 2)
	expect(#tie == 1 and tie[1] == 4, "ties break by lower id")
	local all = l.admit(entries, 1)
	expect(#all == 3, "never more than the list")
	expect(#l.admit({}, 2) == 0, "empty list")
	local bad = l.admit(entries, 0 / 0)
	expect(#bad == 3, "NaN budget behaves as 1")
	expect(entries[1].id == 3, "input is not reordered")
end)

-- Source guards ------------------------------------------------------------------------------------------------

add("source: the pure spell modules have no requires and no engine access", function(s)
	for _, path in ipairs({
		"src/shared/Eldoria/SpellFxDefs.luau",
		"src/shared/Eldoria/SpellFxLogic.luau",
		"src/shared/Eldoria/SpellCatalog.luau",
		"src/shared/Eldoria/SpellLayout.luau",
		"src/shared/Eldoria/SpellBudget.luau",
	}) do
		local code = strip(s.read(path))
		for _, needle in ipairs({
			"require(",
			"game:",
			"game.",
			"workspace",
			"Instance.",
			"task.",
			"Vector3",
			"Color3",
			"CFrame",
		}) do
			expect(string.find(code, needle, 1, true) == nil, path .. " must not contain " .. needle)
		end
		expect(string.find(s.read(path), "--!strict", 1, true) == 1, path .. " is strict")
	end
end)

local FORBIDDEN = {
	"RemoteEvent",
	"RemoteFunction",
	"FireServer",
	"InvokeServer",
	"UserInputService",
	"ContextActionService",
	"Humanoid",
	"TakeDamage",
	"Touched",
	"Raycast",
	"WorldRoot",
	"Mana",
	"Cooldown",
	"Damage",
}

add("source: SpellFxCore owns the folder, the registry and the ONE frame connection", function(s)
	local raw = s.read("src/client/SpellFxCore.luau")
	local code = strip(raw)
	expect(string.find(raw, "--!strict", 1, true) == 1, "strict")
	expect(string.find(code, "EldoriaFxLocal", 1, true) == nil, "must not use the EldoriaFx kit folder")
	expect(string.find(code, "FOLDER_NAME", 1, true) ~= nil, "folder name comes from the defs")
	expect(count(code, 'Instance%.new%("Folder"%)') == 1, "one folder creation site")
	expect(count(code, "Heartbeat:Connect") == 1, "exactly one Heartbeat connection")
	expect(
		count(code, "RunService") >= 1 and string.find(code, "RenderStepped", 1, true) == nil,
		"no RenderStepped"
	)
	expect(string.find(code, "task.", 1, true) == nil, "no tasks or threads")
	expect(string.find(code, "while ", 1, true) == nil, "no polling loops")
	expect(string.find(code, ":Disconnect()", 1, true) ~= nil, "the connection is dropped")
	expect(string.find(code, ":Destroy()", 1, true) ~= nil, "instances are destroyed")
	expect(string.find(code, "ReducedMotionEnabled", 1, true) ~= nil, "reduced motion")
	expect(string.find(code, "FxCommon.newPart", 1, true) ~= nil, "parts come from FxCommon")
	expect(string.find(code, "FxCommon.newEmitter", 1, true) ~= nil, "emitters come from FxCommon")
	expect(string.find(code, 'Instance.new("Part")', 1, true) == nil, "no raw parts")
	expect(string.find(code, 'Instance.new("Trail")', 1, true) ~= nil, "the projectile has a Trail")
	expect(
		string.find(code, "SpellTip", 1, true) ~= nil or string.find(code, "TIP_ATTACHMENT", 1, true) ~= nil,
		"tip"
	)
	expect(string.find(code, "stopAll", 1, true) ~= nil, "stopAll exists")
	for _, needle in ipairs(FORBIDDEN) do
		expect(string.find(code, needle, 1, true) == nil, "SpellFxCore must not contain " .. needle)
	end
end)

add("source: SpellFx and SpellFxSpells own no connection, no folder and create no instance", function(s)
	for _, path in ipairs({
		"src/client/SpellFx.luau",
		"src/client/SpellFxSpells.luau",
		"src/client/SpellFxKit.luau",
		"src/client/SpellFxStaff.luau",
	}) do
		local raw = s.read(path)
		local code = strip(raw)
		expect(string.find(raw, "--!strict", 1, true) == 1, path .. " is strict")
		expect(
			count(code, "Heartbeat") == 0 and count(code, ":Connect") == 0,
			path .. " has zero frame connections"
		)
		expect(string.find(code, "RunService", 1, true) == nil, path .. " does not touch RunService")
		expect(string.find(code, "Instance.new", 1, true) == nil, path .. " creates no instance itself")
		expect(string.find(code, "FOLDER_NAME", 1, true) == nil, path .. " does not own the folder")
		expect(string.find(code, ":Destroy()", 1, true) == nil, path .. " destroys through the core")
		expect(string.find(code, "task.", 1, true) == nil, path .. " has no tasks or threads")
		expect(string.find(code, "while ", 1, true) == nil, path .. " has no polling loops")
		expect(string.find(code, "SpellFxCore", 1, true) ~= nil, path .. " uses the shared core")
		-- The kit and the staff rig hold helpers/rigs only: the registry (SpellFxCore) and SpellFx own stopAll.
		expect(
			path == "src/client/SpellFxKit.luau"
				or path == "src/client/SpellFxStaff.luau"
				or string.find(code, "stopAll", 1, true) ~= nil,
			path .. " has stopAll"
		)
		expect(
			string.find(code, "RenderStepped", 1, true) == nil and string.find(code, "Tween", 1, true) == nil,
			path .. " has no render step and no tweens"
		)
		for _, needle in ipairs(FORBIDDEN) do
			expect(string.find(code, needle, 1, true) == nil, path .. " must not contain " .. needle)
		end
	end
	local spells = strip(s.read("src/client/SpellFxSpells.luau"))
	expect(
		string.find(spells, "SpellFx.play", 1, true) == nil
			and string.find(spells, 'require(script.Parent:WaitForChild("SpellFx"))', 1, true) == nil,
		"spells never call the public SpellFx.play functions"
	)
	expect(string.find(spells, "playSpell", 1, true) ~= nil, "playSpell exists")
	local kit = strip(s.read("src/client/SpellFxKit.luau"))
	for _, name in ipairs({ "SpellFxSpells", "SpellFxEmber", "SpellFx" }) do
		expect(
			string.find(kit, 'WaitForChild("' .. name .. '")', 1, true) == nil,
			"Kit requires neither Spells, Ember nor SpellFx: " .. name
		)
	end
end)

add("source: rings are flat beams and every new part lives in the effect's container", function(s)
	local code = strip(s.read("src/client/SpellFxCore.luau"))
	expect(string.find(code, 'Instance.new("Beam")', 1, true) ~= nil, "rings are built from Beams")
	expect(string.find(code, "FaceCamera = false", 1, true) ~= nil, "ring beams do not face the camera")
	expect(string.find(code, "LightEmission = 1", 1, true) ~= nil, "ring beams glow")
	expect(string.find(code, "Enum.Material.Neon", 1, true) ~= nil, "neon core balls")
	expect(string.find(code, "Enum.ParticleOrientation.VelocityParallel", 1, true) ~= nil, "stretched sparks")
	expect(
		string.find(code, "TweenService", 1, true) == nil and string.find(code, "Tween", 1, true) == nil,
		"no tweens"
	)
	expect(count(code, "addPart%(") >= 3, "balls and rings are made by addPart (FxCommon.newPart)")
	expect(
		count(code, "Instance%.new%(") == 12,
		"only folder, ring attachment/beam, beam-line attachments/beam, trail attachments and trail, the shared attachment helper, disc beam and taper beam"
	)
end)

add("source: nothing is created or started when a spell module is required", function(s)
	for _, entry in ipairs({
		{ "src/client/SpellFxCore.luau", "Core" },
		{ "src/client/SpellFx.luau", "SpellFx" },
		{ "src/client/SpellFxSpells.luau", "SpellFxSpells" },
		{ "src/client/SpellFxKit.luau", "Kit" },
		{ "src/client/SpellFxBolts.luau", "SpellFxBolts" },
		{ "src/client/SpellFxGround.luau", "SpellFxGround" },
		{ "src/client/SpellFxWards.luau", "SpellFxWards" },
		{ "src/client/SpellFxHeals.luau", "SpellFxHeals" },
		{ "src/client/SpellFxStaff.luau", "SpellFxStaff" },
		{ "src/client/SpellFxEmber.luau", "SpellFxEmber" },
	}) do
		local path, name = entry[1], entry[2]
		local code = strip(s.read(path))
		-- Top-level statements are tab-free. Only local declarations, function definitions and the return may appear.
		for line in string.gmatch(code, "[^\n]+") do
			local first = string.sub(line, 1, 1)
			if first ~= "\t" and first ~= " " and first ~= "}" and first ~= ")" then
				local ok = string.find(line, "^local ") ~= nil
					or string.find(line, "^function ") ~= nil
					or string.find(line, "^export type ") ~= nil
					or string.find(line, "^type ") ~= nil
					or string.find(line, "^end") ~= nil
					or string.find(line, "^return " .. name .. "$") ~= nil
					or string.find(line, "^onHeartbeat = function") ~= nil
					or string.find(line, "^%-%-!strict") ~= nil
				expect(ok, path .. ": unexpected top-level statement: " .. line)
				expect(
					string.find(line, "^local .*Instance%.new") == nil
						and string.find(line, "^local .*:Connect") == nil,
					"top-level local must not create instances or connections: " .. line
				)
			end
		end
	end
	local core = strip(s.read("src/client/SpellFxCore.luau"))
	expect(string.find(core, "local folder: Folder? = nil", 1, true) ~= nil, "the folder starts empty")
	expect(
		string.find(core, "local heartbeat: RBXScriptConnection? = nil", 1, true) ~= nil,
		"no connection yet"
	)
end)

add("source: files are registered and the effect set is documented", function(s)
	local inventory = s.read("scripts/validate-source-inventory.luau")
	for _, path in ipairs({
		"src/shared/Eldoria/SpellFxDefs.luau",
		"src/shared/Eldoria/SpellFxLogic.luau",
		"src/shared/Eldoria/SpellCatalog.luau",
		"src/shared/Eldoria/SpellLayout.luau",
		"src/shared/Eldoria/SpellBudget.luau",
		"src/client/SpellFx.luau",
		"src/client/SpellFxCore.luau",
		"src/client/SpellFxSpells.luau",
		"src/client/SpellFxKit.luau",
		"src/client/SpellFxStaff.luau",
		"tests/shared/SpellFxCases.luau",
		"tests/shared/SpellSetCases.luau",
		"tests/shared/SpellFxWorld.luau",
	}) do
		expect(
			string.find(inventory, '"' .. path .. '"', 1, true) ~= nil,
			path .. " is in the source inventory"
		)
	end
	local doc = s.read("docs/FX-KIT.md")
	for _, needle in ipairs({
		"Spell visuals",
		"playCharge",
		"playProjectile",
		"playImpact",
		"playAura",
		"FR-022",
		"BB-034",
		"playSpell",
		"SpellFxCore",
		"moon",
		"storm",
		"FR-134",
	}) do
		expect(string.find(doc, needle, 1, true) ~= nil, "docs/FX-KIT.md mentions " .. needle)
	end
	local catalog = s.read("src/shared/Eldoria/SpellCatalog.luau")
	for id in string.gmatch(catalog, '\n\t"([a-z_]+)",') do
		expect(string.find(doc, id, 1, true) ~= nil, "docs/FX-KIT.md documents the spell " .. id)
	end
end)

return cases
