--!strict
-- Tests for the FX kit: FxDefs (data + validation), FxLogic (pure rules), UnderwaterState and source guards for
-- the client modules. The WeatherApplier overlay cases live in WeatherApplierCases.
-- Subject: { defs, logic, loadState: () -> any (fresh UnderwaterState), read: (string) -> string }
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

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "FX kit: " .. name, run = run })
end

local function has(list: { string }, needle: string): boolean
	for _, item in ipairs(list) do
		if string.find(item, needle, 1, true) ~= nil then
			return true
		end
	end
	return false
end

-- FxDefs -------------------------------------------------------------------------------------------------

add("defs validate clean and cover all six categories and sizes", function(s)
	local problems = s.defs.validate()
	expect(#problems == 0, "validate: " .. tostring(problems[1]))
	expect(#s.defs.CATEGORIES == 6, "six categories")
	for _, category in ipairs(s.defs.CATEGORIES) do
		expect(s.defs.budgets[category] ~= nil, "budget " .. category)
	end
	for _, size in ipairs({ "Small", "Medium", "Large" }) do
		expect(s.defs.fire[size] ~= nil and s.defs.smoke[size] ~= nil, "preset " .. size)
	end
	for _, name in ipairs({ "Waterfall", "River", "LavaSurface", "LavaFall" }) do
		expect(s.defs.flow[name] ~= nil, "flow " .. name)
	end
end)

add("defs validation rejects bad data", function(s)
	local function mutate(change: (any) -> ()): { string }
		local copy = deepClone(s.defs)
		change(copy)
		return s.defs.validate(copy)
	end
	expect(
		has(
			mutate(function(d)
				d.tints.Orcs.water.deep.r = 2
			end),
			"tints.Orcs.water.deep"
		),
		"colour above 1"
	)
	expect(
		has(
			mutate(function(d)
				d.tints.Elves = nil
			end),
			"tints.Elves"
		),
		"missing realm tint"
	)
	expect(
		has(
			mutate(function(d)
				d.fire.Large.fallback.flames.rate = 0 / 0
			end),
			"fire.Large.fallback.flames.rate"
		),
		"NaN rate"
	)
	expect(
		has(
			mutate(function(d)
				d.budgets.Fire.maxActive = 0
			end),
			"budgets.Fire"
		),
		"zero budget"
	)
	expect(
		has(
			mutate(function(d)
				d.textures.fire = ""
			end),
			"textures.fire"
		),
		"empty texture"
	)
	expect(
		has(
			mutate(function(d)
				d.sounds.fire = 5
			end),
			"sounds.fire"
		),
		"sound id type"
	)
	expect(
		has(
			mutate(function(d)
				d.flow.Waterfall.layers[1].role = "core"
			end),
			"role core"
		),
		"lava role on water"
	)
	expect(
		has(
			mutate(function(d)
				d.flow.River.layers[1].texture = "nope"
			end),
			"unknown texture key"
		),
		"texture key"
	)
	expect(
		has(
			mutate(function(d)
				d.underwater.Humans.fog.Density = 50
			end),
			"fog.Density"
		),
		"fog range"
	)
	expect(
		has(
			mutate(function(d)
				d.beamWidthAxis = "W"
			end),
			"beamWidthAxis"
		),
		"axis"
	)
	expect(
		has(
			mutate(function(d)
				d.fire.Small.light.range = 500
			end),
			"light"
		),
		"light range"
	)
end)

add("defs: textures are built-in sprites or own uploads and sound ids are empty (hook only)", function(s)
	for _, key in ipairs({ "fire", "smoke", "sparkle" }) do
		expect(
			string.find(s.defs.textures[key], "rbxasset://textures/particles/", 1, true) == 1,
			key .. " built-in"
		)
	end
	expect(string.find(s.defs.textures.fire, "fire_main.dds", 1, true) ~= nil, "fire sprite")
	expect(string.find(s.defs.textures.smoke, "smoke_main.dds", 1, true) ~= nil, "smoke sprite")
	expect(string.find(s.defs.textures.sparkle, "sparkles_main.dds", 1, true) ~= nil, "sparkle sprite")
	for _, key in ipairs({ "waterStreak", "lavaFlow" }) do
		expect(string.match(s.defs.textures[key], "^rbxassetid://%d+$") ~= nil, key .. " uploaded id")
	end
	for key, id in pairs(s.defs.sounds) do
		expect(id == "", "sound " .. key .. " must be empty")
	end
end)

add("defs: realm tints follow the art direction and the hub falls back to Humans", function(s)
	local tints = s.defs.tints
	for _, realm in ipairs({ "Humans", "Elves", "Dwarves", "Orcs" }) do
		expect(tints[realm] ~= nil, realm)
	end
	local function lum(c: any): number
		return c.r + c.g + c.b
	end
	expect(lum(tints.Orcs.water.shallow) < lum(tints.Humans.water.shallow) / 2, "Orc water is ash-black")
	local humans = tints.Humans.water.shallow
	expect(humans.g > humans.r and humans.b > humans.r, "Humans water is blue-green")
	local elves = tints.Elves.water.shallow
	expect(lum(elves) > lum(humans), "Elf water is lighter, silver-teal")
	expect(tints.Dwarves.water.shallow.b > tints.Dwarves.water.shallow.r, "Dwarf water is cold")
	local orc = tints.Orcs.lava.core
	expect(orc.r > 0.9 and orc.g < tints.Humans.lava.core.g, "Orc lava is orange-red")
	expect(s.defs.resolveRealm(nil) == "Humans", "nil -> Humans")
	expect(s.defs.resolveRealm("four") == "Humans", "combined place -> Humans")
	expect(s.defs.resolveRealm("Hub") == "Humans", "unknown -> Humans")
	expect(s.defs.resolveRealm(42) == "Humans", "non-string -> Humans")
	expect(s.defs.resolveRealm("Orcs") == "Orcs", "Orcs stay")
end)

add("defs: sizes scale up (rates, light, distance) and distance helper reads the presets", function(s)
	local d = s.defs
	local function topSize(size: string): number
		local keys = d.fire[size].layers[1].sizeKeys
		return keys[#keys].value
	end
	expect(topSize("Small") < topSize("Medium") and topSize("Medium") < topSize("Large"), "store size S<M<L")
	local function topSpeed(size: string): number
		return d.fire[size].layers[1].speed.max
	end
	expect(
		topSpeed("Small") < topSpeed("Medium") and topSpeed("Medium") < topSpeed("Large"),
		"store speed S<M<L"
	)
	expect(d.fire.Small.fallback.flames.rate < d.fire.Medium.fallback.flames.rate, "flames rate S<M")
	expect(d.fire.Medium.fallback.flames.rate < d.fire.Large.fallback.flames.rate, "flames rate M<L")
	expect(d.fire.Small.light.range < d.fire.Medium.light.range, "light range S<M")
	expect(d.fire.Medium.light.range < d.fire.Large.light.range, "light range M<L")
	expect(d.fire.Small.light.brightness < d.fire.Large.light.brightness, "brightness S<L")
	expect(d.maxDistance("Fire", "Small") == d.fire.Small.maxDistance, "fire distance")
	expect(d.maxDistance("Smoke", "Large") == d.smoke.Large.maxDistance, "smoke distance")
	expect(
		d.maxDistance("Waterfall", "Medium") == d.budgets.Waterfall.maxDistance,
		"waterfall uses the budget"
	)
	expect(d.maxDistance("Nonsense", "Medium") == 0, "unknown category")
	for _, name in ipairs({ "LavaSurface", "LavaFall" }) do
		local flow = d.flow[name]
		expect(
			flow.glow ~= nil and flow.embers ~= nil and flow.smoke ~= nil,
			name .. " has glow, embers, smoke"
		)
	end
	local waterfall = d.flow.Waterfall
	expect(waterfall.foam ~= nil and waterfall.mist ~= nil and waterfall.splash ~= nil, "waterfall emitters")
	expect(waterfall.vertical and not d.flow.River.vertical, "vertical flags")
end)

add("defs: underwater looks exist per realm and the underwater switch is a workspace attribute", function(s)
	for _, realm in ipairs({ "Humans", "Elves", "Dwarves", "Orcs" }) do
		local look = s.defs.underwater[realm]
		expect(look ~= nil and look.fog.Density > 0, realm .. " underwater look")
		expect(s.defs.terrainWater[realm] ~= nil, realm .. " documented terrain water")
	end
	expect(s.defs.underwater.Orcs.brightness < s.defs.underwater.Humans.brightness, "Orc water is darker")
	expect(s.defs.ATTR_UNDERWATER == "EldoriaFxUnderwater", "attribute name")
	expect(s.defs.TAG == "EldoriaFx", "tag name")
	expect(s.defs.underwaterParams.resolution == 4, "voxel resolution")
end)

-- FxLogic: markers ------------------------------------------------------------------------------------

add("logic: only the six prefixes are FX markers", function(s)
	local expected: { [string]: string } = {
		FireAnchor_01 = "Fire",
		SmokeAnchor_A = "Smoke",
		WaterfallAnchor_North = "Waterfall",
		RiverAnchor_1 = "River",
		LavaAnchor_pool = "LavaSurface",
		LavaFallAnchor_2 = "LavaFall",
	}
	for name, category in pairs(expected) do
		local parsed = s.logic.parseMarker(name)
		expect(parsed ~= nil and parsed.category == category, name .. " -> " .. category)
	end
	for _, name in ipairs({
		"LootAnchor_1",
		"FireAnchor",
		"fireanchor_1",
		"Fire_Anchor_1",
		"XFireAnchor_1",
		"",
	}) do
		expect(s.logic.parseMarker(name) == nil, name .. " is ignored")
	end
	expect(s.logic.parseMarker(nil) == nil and s.logic.parseMarker(12) == nil, "non-strings")
	-- LavaFallAnchor_ is not swallowed by LavaAnchor_
	expect(s.logic.parseMarker("LavaFallAnchor_x").category == "LavaFall", "lava fall prefix")
end)

add("logic: size comes from the attribute, then a name segment, else Medium", function(s)
	local function size(name: string, attr: any?): string
		return s.logic.parseMarker(name, attr).size
	end
	expect(size("FireAnchor_01") == "Medium", "default")
	expect(size("FireAnchor_S_01") == "Small", "segment S")
	expect(size("FireAnchor_01_L") == "Large", "trailing segment L")
	expect(size("FireAnchor_M_x") == "Medium", "segment M")
	expect(size("FireAnchor_S_01", "Large") == "Large", "attribute beats the name")
	expect(size("FireAnchor_S_01", "large") == "Large", "attribute is case-insensitive")
	expect(size("FireAnchor_S_01", "Small") == "Small", "long attribute word")
	expect(size("FireAnchor_01", "Huge") == "Medium", "bad attribute falls back")
	expect(size("FireAnchor_L_01", "Huge") == "Large", "bad attribute falls back to the segment")
	expect(size("FireAnchor_Small_Lx") == "Medium", "only whole one-letter segments count")
	expect(size("FireAnchor_01", 5) == "Medium", "non-string attribute")
	expect(s.logic.normalizeSize("M") == "Medium" and s.logic.normalizeSize(nil) == nil, "normalize")
end)

-- FxLogic: selection ------------------------------------------------------------------------------------

local function cand(key: string, category: string, x: number, maxDistance: number?): any
	return { key = key, category = category, x = x, y = 0, z = 0, maxDistance = maxDistance or 100 }
end
local ORIGIN = { x = 0, y = 0, z = 0 }
local function budgets(maxActive: number, hysteresis: number?): any
	local entry = { maxActive = maxActive, hysteresis = hysteresis or 10 }
	return { Fire = entry, Smoke = entry, Waterfall = entry }
end

add("logic select: nearest N per category inside maxDistance, deterministic on ties", function(s)
	local list = {
		cand("c", "Fire", 30),
		cand("a", "Fire", 10),
		cand("b", "Fire", 20),
		cand("far", "Fire", 150),
		cand("s1", "Smoke", 50),
	}
	local picked, added, removed = s.logic.select(list, ORIGIN, {}, budgets(2))
	expect(picked.a and picked.b and not picked.c, "two nearest fires")
	expect(not picked.far, "out of range")
	expect(picked.s1, "smoke has its own budget")
	expect(#added == 3 and added[1] == "a" and added[2] == "b" and added[3] == "s1", "sorted added list")
	expect(#removed == 0, "nothing removed")
	-- ties: same distance, key order decides, input order does not
	local tie1 = { cand("m", "Fire", 10), cand("k", "Fire", -10), cand("z", "Fire", 10) }
	local tie2 = { cand("z", "Fire", 10), cand("k", "Fire", -10), cand("m", "Fire", 10) }
	local p1 = s.logic.select(tie1, ORIGIN, {}, budgets(2))
	local p2 = s.logic.select(tie2, ORIGIN, {}, budgets(2))
	expect(p1.k and p1.m and not p1.z, "key order breaks the tie")
	expect(p2.k and p2.m and not p2.z, "input order does not matter")
end)

add(
	"logic select: hysteresis keeps a selected effect until maxDistance + band and delays entering",
	function(s)
		local limit = 100
		local inside = { cand("f", "Fire", 105, limit) } -- outside the enter distance, inside the exit distance
		local fresh = s.logic.select(inside, ORIGIN, {}, budgets(3, 10))
		expect(not fresh.f, "a new effect needs distance <= maxDistance")
		local held, _, removedHeld = s.logic.select(inside, ORIGIN, { f = true }, budgets(3, 10))
		expect(held.f and #removedHeld == 0, "a selected effect stays inside the band")
		local gone, _, removed = s.logic.select(
			{ cand("f", "Fire", 111, limit) },
			ORIGIN,
			{ f = true },
			budgets(3, 10)
		)
		expect(not gone.f and #removed == 1 and removed[1] == "f", "removed beyond maxDistance + hysteresis")
		-- ranking: an incumbent a little farther than a challenger keeps its slot
		local pair = { cand("old", "Fire", 20), cand("new", "Fire", 15) }
		local kept = s.logic.select(pair, ORIGIN, { old = true }, budgets(1, 10))
		expect(kept.old and not kept.new, "incumbent keeps the slot inside the band")
		local swapped = s.logic.select(
			{ cand("old", "Fire", 40), cand("new", "Fire", 15) },
			ORIGIN,
			{ old = true },
			budgets(1, 10)
		)
		expect(swapped.new and not swapped.old, "a clearly nearer effect takes the slot")
	end
)

add("logic select: bad input is skipped, empty input is empty, unknown category has no budget", function(s)
	local picked = s.logic.select({
		{ key = "n", category = "Fire", x = 0 / 0, y = 0, z = 0, maxDistance = 100 },
		{ key = "i", category = "Fire", x = math.huge, y = 0, z = 0, maxDistance = 100 },
		{ key = "u", category = "Nope", x = 1, y = 0, z = 0, maxDistance = 100 },
		cand("ok", "Fire", 5),
	}, ORIGIN, {}, budgets(5))
	expect(picked.ok and not picked.n and not picked.i and not picked.u, "only the valid candidate")
	local none, added, removed = s.logic.select({}, ORIGIN, {}, budgets(5))
	expect(next(none) == nil and #added == 0 and #removed == 0, "empty")
	local bad = s.logic.select({ cand("a", "Fire", 1) }, { x = 0 / 0, y = 0, z = 0 }, {}, budgets(5))
	expect(next(bad) == nil, "non-finite camera selects nothing")
	local _, _, removedAll = s.logic.select({}, ORIGIN, { a = true, b = true }, budgets(5))
	expect(#removedAll == 2 and removedAll[1] == "a", "everything selected before is removed")
end)

-- FxLogic: flicker, underwater, conversion ---------------------------------------------------------------

add("logic flicker is bounded, smooth, low-frequency and deterministic", function(s)
	local previous = s.logic.flicker(0, 5, 0.3)
	local maxStep = 0
	for step = 1, 4000 do
		local t = step * 0.01
		local value = s.logic.flicker(t, 5, 0.3)
		expect(value >= 0.7 - 1e-9 and value <= 1.3 + 1e-9, "bounded")
		maxStep = math.max(maxStep, math.abs(value - previous))
		previous = value
	end
	expect(maxStep < 0.04, "smooth at 100 Hz sampling: " .. maxStep)
	expect(s.logic.flicker(3.2, 7, 0.25) == s.logic.flicker(3.2, 7, 0.25), "deterministic")
	expect(s.logic.flicker(3.2, 7, 0.25) ~= s.logic.flicker(3.2, 8, 0.25), "seeds differ")
	expect(s.logic.flicker(1, 1, 0) == 1, "zero amplitude is steady")
	local hi = s.logic.flicker(1, 1, 5)
	expect(hi >= 0.05 - 1e-9 and hi <= 1.95 + 1e-9, "amplitude is capped below 1")
	local a, b = s.logic.seedOf("FireAnchor_1#000001"), s.logic.seedOf("FireAnchor_2#000002")
	expect(a >= 0 and a < 1000 and a ~= b, "seeds from keys")
end)

add("logic underwater: camera Y against voxel bottom + liquidOccupancy * 4", function(s)
	local L = s.logic
	expect(L.isUnderwater(10, 8, 1) == true, "full voxel, camera inside")
	expect(L.isUnderwater(11.9, 8, 1) == true, "just under the top of a full voxel")
	expect(L.isUnderwater(12.1, 8, 1) == false, "above a full voxel")
	expect(L.isUnderwater(9.0, 8, 0.5) == true, "half voxel: surface at 10")
	expect(L.isUnderwater(10.5, 8, 0.5) == false, "above the half-voxel surface")
	expect(L.isUnderwater(8.5, 8, 0) == false, "no liquid")
	expect(L.isUnderwater(8.5, 8, 0.0005) == false, "negligible liquid")
	expect(L.isUnderwater(9, 8, 2) == true, "occupancy is clamped to 1")
	expect(L.isUnderwater(0 / 0, 8, 1) == false and L.isUnderwater(9, 8, nil) == false, "bad numbers are dry")
	expect(L.isUnderwater(9, 8, "x") == false, "non-number occupancy")
	expect(L.isUnderwater(12.5, 8, 1, 8) == true, "custom resolution")
end)

add("logic voxel index and bottom", function(s)
	local min = { x = -4, y = 8, z = 0 }
	local size = { x = 2, y = 2, z = 2 }
	local ix, iy, iz = s.logic.voxelIndex({ x = 1, y = 13, z = 2 }, min, 4, size)
	expect(ix == 2 and iy == 2 and iz == 1, "indices " .. tostring(ix) .. tostring(iy) .. tostring(iz))
	expect(s.logic.voxelIndex({ x = -4, y = 8, z = 0 }, min, 4, size) == 1, "min corner is voxel 1")
	local ox = s.logic.voxelIndex({ x = 4, y = 9, z = 1 }, min, 4, size)
	expect(ox == nil, "outside")
	expect(s.logic.voxelIndex({ x = -5, y = 9, z = 1 }, min, 4, size) == nil, "below min")
	expect(s.logic.voxelBottom(8, 4, 2) == 12, "bottom of voxel 2")
end)

add("logic alpha stepping: fade in, fade out, snap, no overshoot", function(s)
	local L = s.logic
	local alpha = 0
	for _ = 1, 100 do
		alpha = L.stepAlpha(alpha, 1, 0.05, 0.5, 1)
	end
	expect(alpha == 1, "reaches 1 and snaps")
	expect(near(L.stepAlpha(0, 1, 0.1, 0.5, 1), 0.2), "fade in rate")
	expect(near(L.stepAlpha(1, 0, 0.1, 0.5, 1), 0.9), "fade out rate")
	expect(L.stepAlpha(0.95, 1, 5, 0.5, 1) == 1, "no overshoot")
	expect(L.stepAlpha(0.3, 0.3, 1, 0.5, 1) == 0.3, "at target stays")
	expect(L.stepAlpha(0.3, 1, 0, 0.5, 1) == 0.3, "dt 0 does not move")
	expect(L.stepAlpha(0.3, 1, 0.1, 0, 1) == 1, "zero fade is instant")
	expect(L.stepAlpha(0.0004, 0, 0.0001, 1, 1) == 0, "tiny remainder snaps")
	expect(near(L.lerp(2, 4, 0.25), 2.5), "lerp")
end)

add("logic anchor conversion: Blender Z-up to Roblox Y-up with an import yaw", function(s)
	local function check(position: any, yaw: number?, x: number, y: number, z: number, label: string)
		local out = s.logic.anchorOffset(position, yaw)
		expect(
			near(out.x, x, 1e-9) and near(out.y, y, 1e-9) and near(out.z, z, 1e-9),
			label .. ": " .. out.x .. "," .. out.y .. "," .. out.z
		)
	end
	check({ x = 1, y = 2, z = 3 }, nil, 1, 3, -2, "no yaw: (x, z, -y)")
	check({ x = 1, y = 2, z = 3 }, 0, 1, 3, -2, "yaw 0")
	check({ x = 1, y = 2, z = 3 }, 180, -1, 3, 2, "yaw 180")
	check({ x = 1, y = 0, z = 0 }, 90, 0, 0, -1, "yaw 90 turns +X to -Z like CFrame.Angles(0, 90, 0)")
	check({ x = 0, y = 0, z = 5 }, 22.29, 0, 5, 0, "height is yaw independent")
	local a = s.logic.anchorOffset({ x = 4, y = -3, z = 1 }, 22.29)
	local b = s.logic.anchorOffset({ x = 4, y = -3, z = 1 }, 0)
	expect(
		near(math.sqrt(a.x * a.x + a.z * a.z), math.sqrt(b.x * b.x + b.z * b.z)),
		"yaw preserves the horizontal length"
	)
	expect(not near(a.x, b.x, 1e-6), "yaw 22.29 changes the offset")
end)

-- UnderwaterState ----------------------------------------------------------------------------------------

add("underwater state: overlay is nil while dry and carries alpha and fog while submerged", function(s)
	local state = s.loadState()
	expect(state.overlay() == nil and state.alpha() == 0 and not state.isSubmerged(), "starts dry")
	local fog = { Density = 0.6, Haze = 2, Glare = 0 }
	state.set(0.5, fog)
	local overlay = state.overlay()
	expect(overlay ~= nil and overlay.alpha == 0.5 and overlay.Atmosphere.Density == 0.6, "overlay")
	expect(state.isSubmerged(), "submerged")
	overlay.Atmosphere.Density = 99
	expect(state.overlay().Atmosphere.Density == 0.6, "overlay is a copy")
	fog.Haze = 9
	expect(state.overlay().Atmosphere.Haze == 2, "fog input is copied")
	state.set(0, nil)
	expect(state.overlay() == nil and not state.isSubmerged(), "dry again")
	state.set(0.7, nil)
	expect(state.overlay() == nil, "no fog, no overlay")
end)

add("underwater state: clamps alpha, ignores bad numbers, notifies only on change", function(s)
	local state = s.loadState()
	local changes, flips = 0, {}
	local off = state.onChanged(function()
		changes += 1
	end)
	state.onSubmergedChanged(function(submerged: boolean)
		table.insert(flips, submerged)
	end)
	local fog = { Density = 0.5, Haze = 2, Glare = 0 }
	state.set(0.4, fog)
	state.set(0.4, { Density = 0.5, Haze = 2, Glare = 0 })
	expect(changes == 1, "equal values do not notify")
	state.set(0.8, fog)
	expect(changes == 2 and #flips == 1 and flips[1] == true, "flip only on entering")
	state.set(7, fog)
	expect(state.alpha() == 1, "alpha clamped to 1")
	state.set(0 / 0, fog)
	expect(state.alpha() == 0 and not state.isSubmerged(), "NaN alpha is dry")
	expect(#flips == 2 and flips[2] == false, "flip on leaving")
	state.set(0.5, { Density = 0 / 0, Haze = 1, Glare = 0 })
	expect(state.overlay() == nil, "invalid fog is not stored")
	off()
	local before = changes
	state.set(1, fog)
	expect(changes == before, "disconnected listener is silent")
end)

add("underwater state: a throwing listener does not block the others", function(s)
	local state = s.loadState()
	local called = 0
	state.onChanged(function()
		error("boom")
	end)
	state.onChanged(function()
		called += 1
	end)
	state.set(1, { Density = 0.5, Haze = 1, Glare = 0 })
	expect(called == 1, "second listener ran")
end)

-- Source guards -------------------------------------------------------------------------------------------

add("source: pure modules have no requires and no engine access", function(s)
	for _, path in ipairs({
		"src/shared/Eldoria/FxDefs.luau",
		"src/shared/Eldoria/FxLogic.luau",
		"src/client/UnderwaterState.luau",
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
		}) do
			expect(string.find(code, needle, 1, true) == nil, path .. " must not contain " .. needle)
		end
		expect(string.find(s.read(path), "--!strict", 1, true) == 1, path .. " is strict")
	end
end)

add(
	"source: EldoriaFx discovers only through the tag, keeps one flicker connection and no per-frame polling",
	function(s)
		local code = strip(s.read("src/client/EldoriaFx.client.luau"))
		expect(string.find(code, "GetTagged", 1, true) ~= nil, "initial scan via GetTagged")
		expect(string.find(code, "GetInstanceAddedSignal", 1, true) ~= nil, "added signal")
		expect(string.find(code, "GetInstanceRemovedSignal", 1, true) ~= nil, "removed signal")
		for _, needle in ipairs({
			"GetDescendants",
			"GetChildren",
			"workspace:FindFirstChild",
			"RenderStepped",
			"PreRender",
			"PreSimulation",
		}) do
			expect(string.find(code, needle, 1, true) == nil, "EldoriaFx must not contain " .. needle)
		end
		local _, heartbeats = string.gsub(code, "Heartbeat:Connect", "")
		expect(heartbeats == 1, "exactly one Heartbeat connection (the flicker)")
		expect(string.find(code, "selectionHz", 1, true) ~= nil, "selection rate comes from FxDefs")
		expect(string.find(code, "markerCount > 0", 1, true) ~= nil, "loop stops without markers")
		expect(string.find(code, "ReducedMotionEnabled", 1, true) ~= nil, "reduced motion")
		expect(string.find(code, "Underwater.start", 1, true) ~= nil, "underwater module started")
		expect(string.find(code, "task.cancel", 1, true) ~= nil, "loop is cancelled on destroy")
	end
)

add("source: every effect part is anchored, invisible, non-colliding and casts no shadow", function(s)
	local common = strip(s.read("src/client/Fx/FxCommon.luau"))
	for _, needle in ipairs({
		"Anchored = true",
		"CanCollide = false",
		"CanQuery = false",
		"CanTouch = false",
		"CastShadow = false",
		"Transparency = 1",
	}) do
		expect(string.find(common, needle, 1, true) ~= nil, "FxCommon.newPart sets " .. needle)
	end
	for _, path in ipairs({
		"src/client/Fx/FireSmoke.luau",
		"src/client/Fx/FlowSheet.luau",
		"src/client/Fx/Underwater.luau",
	}) do
		local code = strip(s.read(path))
		expect(
			string.find(code, 'Instance.new("Part")', 1, true) == nil,
			path .. " creates parts only through FxCommon"
		)
		expect(
			string.find(code, "Heartbeat", 1, true) == nil or path == "src/client/Fx/Underwater.luau",
			path .. " has no frame hook"
		)
		expect(string.find(code, "RenderStepped", 1, true) == nil, path .. " has no RenderStepped")
	end
end)

add(
	"source: flow sheets use native TextureSpeed and the underwater module is gated by the attribute",
	function(s)
		local flow = strip(s.read("src/client/Fx/FlowSheet.luau"))
		expect(string.find(flow, "TextureSpeed", 1, true) ~= nil, "TextureSpeed")
		expect(string.find(flow, "TextureOffset", 1, true) == nil, "no UV scrolling by hand")
		expect(string.find(flow, "Heartbeat", 1, true) == nil, "no frame hook in the flow sheet")
		local under = strip(s.read("src/client/Fx/Underwater.luau"))
		expect(string.find(under, "ATTR_UNDERWATER", 1, true) ~= nil, "attribute gate")
		expect(string.find(under, "ReadVoxelChannels", 1, true) ~= nil, "voxel read")
		expect(string.find(under, "ReverbType.UnderWater", 1, true) ~= nil, "reverb")
		expect(string.find(under, "savedReverb", 1, true) ~= nil, "previous reverb is saved")
		expect(string.find(under, "stepAlpha", 1, true) ~= nil, "alpha stepping")
		local _, heartbeats = string.gsub(under, "Heartbeat:Connect", "")
		expect(heartbeats == 1, "one frame hook, only while blending or submerged")
	end
)

add("source: rain is suppressed under water and the applier root wires the overlay", function(s)
	local rain = strip(s.read("src/client/EldoriaWeatherFX.client.luau"))
	expect(string.find(rain, "UnderwaterState.isSubmerged()", 1, true) ~= nil, "rain checks the state")
	expect(string.find(rain, "onSubmergedChanged", 1, true) ~= nil, "rain refreshes on a flip")
	expect(
		string.find(rain, "SoundDirector.perceivedWeather", 1, true) ~= nil,
		"rain is dry in the sample mood"
	)
	expect(
		string.find(rain, 'GetAttributeChangedSignal("EldoriaSampleMood")', 1, true) ~= nil,
		"rain refreshes when the sample mood flips"
	)
	local root = strip(s.read("src/client/EldoriaWeatherApplier.client.luau"))
	expect(string.find(root, "overlay = UnderwaterState.overlay", 1, true) ~= nil, "overlay dependency")
	expect(string.find(root, "UnderwaterState.onChanged", 1, true) ~= nil, "update while the blend changes")
end)

add("store fire: seven layers per size, seven distinct store textures, valid data", function(s)
	local d = s.defs
	expect(#d.validate() == 0, "defaults valid")
	expect(#d.storeTextureKeys == 7, "seven store texture keys")
	local seen = {}
	for _, key in ipairs(d.storeTextureKeys) do
		expect(d.textures[key] ~= nil and seen[d.textures[key]] == nil, "distinct texture " .. key)
		seen[d.textures[key]] = true
	end
	for _, size in ipairs({ "Small", "Medium", "Large" }) do
		expect(#d.fire[size].layers == 7, size .. " has 7 layers")
		expect(d.fire[size].fallback.flames ~= nil, size .. " fallback")
	end
	expect(
		d.fire.Medium.layers[1].volume.x == 0.001 and d.fire.Medium.layers[6].offsetY == 1.7,
		"medium data"
	)
	expect(
		near(d.fire.Large.layers[6].offsetY, 3.4) and near(d.fire.Small.layers[6].offsetY, 0.85),
		"offsetY scales"
	)
	expect(d.fire.Medium.layers[4].rate == d.fire.Large.layers[4].rate, "rates do not scale")
	expect(d.ATTR_STORE_FIRE == "EldoriaFxStoreFire", "attribute name")
end)

add("store fire: validate rejects bad layers and optional fields", function(s)
	local function problemsOf(mutate: (any) -> ()): { string }
		local d = deepClone(s.defs)
		mutate(d)
		return s.defs.validate(d)
	end
	local function rejects(mutate: (any) -> (), needle: string, label: string)
		expect(has(problemsOf(mutate), needle), label)
	end
	rejects(function(d)
		d.fire.Medium.layers = {}
	end, "fire.Medium.layers", "no layers")
	rejects(function(d)
		for _ = 1, 2 do
			table.insert(d.fire.Medium.layers, d.fire.Medium.layers[1])
		end
	end, "fire.Medium.layers", "eight layers")
	rejects(function(d)
		d.fire.Medium.fallback = nil
	end, "fire.Medium.fallback", "missing fallback")
	rejects(function(d)
		d.fire.Medium.layers[2].sizeKeys[2].value = 0 / 0
	end, "layers[2].sizeKeys", "NaN key")
	rejects(function(d)
		d.fire.Medium.layers[2].sizeKeys[1].time = 0.5
	end, "layers[2].sizeKeys", "first key not at 0")
	rejects(function(d)
		d.fire.Medium.layers[3].transparencyKeys[2].time = 1
	end, "layers[3].transparencyKeys", "times not ascending")
	rejects(function(d)
		d.fire.Medium.layers[3].transparencyKeys[2].value = 2
	end, "layers[3].transparencyKeys", "transparency above 1")
	rejects(function(d)
		d.fire.Medium.layers[4].orientation = "Sideways"
	end, "layers[4].orientation", "unknown orientation")
	rejects(function(d)
		d.fire.Medium.layers[4].shapeStyle = "Cloud"
	end, "layers[4].shapeStyle", "unknown shape style")
	rejects(function(d)
		d.fire.Medium.layers[4].flipbook.layout = "Grid9x9"
	end, "layers[4].flipbook", "unknown flipbook layout")
	rejects(function(d)
		d.fire.Medium.layers[4].flipbook.mode = "Bounce"
	end, "layers[4].flipbook", "unknown flipbook mode")
	rejects(function(d)
		d.fire.Medium.layers[4].flipbook.framerate.min = 40
	end, "layers[4].flipbook.framerate", "framerate min above max")
	rejects(function(d)
		d.fire.Medium.layers[6].volume.y = 0
	end, "layers[6].volume", "volume zero")
	rejects(function(d)
		d.fire.Medium.layers[6].offsetY = math.huge
	end, "layers[6].offsetY", "offsetY infinite")
	rejects(function(d)
		d.fire.Medium.layers[1].timeScale = -1
	end, "layers[1].timeScale", "negative timeScale")
	rejects(function(d)
		d.fire.Medium.layers[1].squash = 5
	end, "layers[1].squash", "squash range")
	rejects(function(d)
		d.fire.Medium.layers[1].lockedToPart = "yes"
	end, "layers[1].lockedToPart", "lockedToPart type")
end)

add("store fire: preload aggregation needs all seven Success", function(s)
	local ids = {}
	for index = 1, 7 do
		table.insert(ids, "rbxassetid://" .. index)
	end
	local function statuses(count: number): { [string]: string }
		local result = {}
		for index = 1, count do
			result[ids[index]] = "Success"
		end
		return result
	end
	expect(s.logic.preloadResult(true, ids, statuses(7)) == "ok", "all seven")
	expect(s.logic.preloadResult(true, ids, statuses(6)) == "failed", "six of seven")
	local failedOne = statuses(7)
	failedOne[ids[3]] = "Failure"
	expect(s.logic.preloadResult(true, ids, failedOne) == "failed", "one failure")
	expect(s.logic.preloadResult(true, ids, {}) == "failed", "callback never called")
	expect(s.logic.preloadResult(false, ids, statuses(7)) == "failed", "pcall error")
	expect(s.logic.preloadResult(true, {}, {}) == "failed", "no expected ids")
	local urlForm = {}
	for index = 1, 7 do
		urlForm["http://www.roblox.com/asset/?id=" .. index] = "Success"
	end
	expect(s.logic.preloadResult(true, ids, urlForm) == "ok", "URL form matches by numeric id")
	urlForm["http://www.roblox.com/asset/?id=4"] = "Failure"
	expect(s.logic.preloadResult(true, ids, urlForm) == "failed", "URL form failure")
	expect(s.logic.assetKey("rbxassetid://12") == "12", "asset key")
end)

add("store fire: look decision (pending, ok, failed, attribute)", function(s)
	local logic = s.logic
	expect(logic.fireLook("pending", nil) == "fallback", "pending")
	expect(logic.fireLook("ok", nil) == "store", "ok, attribute unset")
	expect(logic.fireLook("ok", true) == "store", "ok, attribute true")
	expect(logic.fireLook("failed", nil) == "fallback", "failed")
	expect(logic.fireLook("ok", false) == "fallback", "attribute false")
	expect(logic.fireLook("pending", false) == "fallback", "pending and false")
end)

add("source: store fire keeps the plain emitter default and the guarded preload", function(s)
	local common = strip(s.read("src/client/Fx/FxCommon.luau"))
	expect(
		string.find(common, "NumberSequence.new(spec.size0, spec.size1)", 1, true) ~= nil,
		"plain size kept"
	)
	expect(
		string.find(common, "NumberSequenceKeypoint.new(0.12, spec.transparency0)", 1, true) ~= nil,
		"plain fade-in kept"
	)
	expect(
		string.find(common, "emitter.Rotation = NumberRange.new(0, 360)", 1, true) ~= nil,
		"plain rotation kept"
	)
	for _, field in ipairs({
		"rotation",
		"brightness",
		"timeScale",
		"squash",
		"flipbook",
		"orientation",
		"shapeStyle",
		"lockedToPart",
		"velocityInheritance",
	}) do
		expect(
			string.find(common, "if spec." .. field .. " ~= nil then", 1, true) ~= nil,
			field .. " is optional"
		)
	end
	local root = strip(s.read("src/client/EldoriaFx.client.luau"))
	expect(string.find(root, "PreloadAsync", 1, true) ~= nil, "preload")
	expect(string.find(root, "preloadStarted", 1, true) ~= nil, "preload runs once")
	expect(
		string.find(root, "GetAttributeChangedSignal(FxDefs.ATTR_STORE_FIRE)", 1, true) ~= nil,
		"attribute listener"
	)
	expect(string.find(root, "selected[marker.key] = nil", 1, true) ~= nil, "rebuilt keys leave selected")
	expect(string.find(root, "task.cancel, preloadThread", 1, true) ~= nil, "preload cancelled on destroy")
end)

return cases
