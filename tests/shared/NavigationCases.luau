--!strict
-- Tests for the navigation modules: heading/bearing math, compass layout, waypoint validation,
-- world<->map transform, mode gating (Hardcore never exposes position or waypoint dot), realm data.
-- Subject: { rules, math, realm, data, read }.
type Case = { name: string, run: (any) -> () }

local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local EXT = { minX = -500, maxX = 500, minZ = -250, maxZ = 750 }

local cases: { Case } = {
	{
		name = "nav math: headings follow N=-Z, E=+X, S=+Z, W=-X",
		run = function(s)
			local m = s.math
			assert(near(m.headingFromLook(0, -1), 0), "north")
			assert(near(m.headingFromLook(1, 0), 90), "east")
			assert(near(m.headingFromLook(0, 1), 180), "south")
			assert(near(m.headingFromLook(-1, 0), 270), "west")
			assert(near(m.headingFromLook(1, -1), 45), "north-east")
			assert(near(m.headingFromLook(-1, -1), 315), "north-west wraps below 360")
			assert(near(m.headingFromLook(0, -1, 10), 10), "offset applied")
			assert(near(m.headingFromLook(0, -1, -10), 350), "negative offset wraps")
		end,
	},
	{
		name = "nav math: zero, tiny and non-finite look vectors give nil",
		run = function(s)
			local m = s.math
			assert(m.headingFromLook(0, 0) == nil, "zero")
			assert(m.headingFromLook(1e-7, 0) == nil, "tiny")
			assert(m.headingFromLook(0 / 0, 1) == nil, "nan")
			assert(m.headingFromLook(math.huge, 1) == nil, "inf")
		end,
	},
	{
		name = "nav math: signedDelta and normalizeDeg wrap at 0/360",
		run = function(s)
			local m = s.math
			assert(near(m.normalizeDeg(-1), 359), "-1")
			assert(near(m.normalizeDeg(360), 0), "360")
			assert(near(m.normalizeDeg(725), 5), "725")
			assert(near(m.signedDelta(350, 10), 20), "350 -> 10 turns right 20")
			assert(near(m.signedDelta(10, 350), -20), "10 -> 350 turns left 20")
			assert(near(m.signedDelta(0, 180), 180), "exactly opposite is +180")
			assert(near(m.signedDelta(90, 90), 0), "same")
		end,
	},
	{
		name = "nav math: bearingTo picks the right direction and rejects coincident points",
		run = function(s)
			local m = s.math
			assert(near(m.bearingTo(0, 0, 0, -100), 0), "target north")
			assert(near(m.bearingTo(0, 0, 100, 0), 90), "target east")
			assert(near(m.bearingTo(10, 10, 10, 110), 180), "target south")
			assert(near(m.bearingTo(0, 0, -5, 0), 270), "target west")
			assert(m.bearingTo(3, 3, 3, 3) == nil, "same point")
			assert(m.bearingTo(0, 0, 0 / 0, 1) == nil, "nan target")
		end,
	},
	{
		name = "nav math: compassMarker offsets, wrap-around and edge clamp",
		run = function(s)
			local m = s.math
			local c = m.compassMarker(0, 0, 90)
			assert(c.visible and near(c.offset, 0), "dead ahead")
			c = m.compassMarker(350, 10, 90)
			assert(c.visible and near(c.offset, 20 / 90), "across north to the right")
			c = m.compassMarker(10, 350, 90)
			assert(c.visible and near(c.offset, -20 / 90), "across north to the left")
			c = m.compassMarker(0, 120, 90)
			assert(not c.visible and c.clamped and c.offset == 1, "right of the field of view clamps right")
			c = m.compassMarker(0, 240, 90)
			assert(not c.visible and c.clamped and c.offset == -1, "left clamps left")
			c = m.compassMarker(0, 90, 90)
			assert(c.visible and near(c.offset, 1), "exactly on the edge is visible")
		end,
	},
	{
		name = "nav math: visibleTicks reuses its table and normalises degrees across 0",
		run = function(s)
			local m = s.math
			local out = {}
			local n = m.visibleTicks(5, 90, 15, out)
			assert(n == 12, "12 ticks of 15 degrees in the window, got " .. n)
			local first = out[1]
			assert(near(first.deg, 285) and near(first.offset, -80 / 90), "first tick 285 near the left edge")
			local found = false
			for i = 1, n do
				if out[i].deg == 0 then
					found = true
					assert(near(out[i].offset, -5 / 90), "north is slightly left of centre")
				end
			end
			assert(found, "north tick present")
			local before = out[1]
			local n2 = m.visibleTicks(100, 90, 15, out)
			assert(out[1] == before, "entries reused (no per-frame allocation)")
			assert(#out == n2, "surplus entries removed")
			assert(
				m.cardinalLabel(0) == "N" and m.cardinalLabel(315) == "NW" and m.cardinalLabel(360) == "N",
				"labels"
			)
			assert(m.cardinalLabel(15) == nil, "no label off the 45 degree grid")
		end,
	},
	{
		name = "nav math: waypoint validation (type, finite, bounds) and clamping",
		run = function(s)
			local m = s.math
			local ok, x, z = m.validateWaypoint(EXT, 10, 20)
			assert(ok and x == 10 and z == 20, "inside")
			local cases2: { { any } } = {
				{ "10", 1, "bad_type" },
				{ 1, nil, "bad_type" },
				{ 0 / 0, 1, "not_finite" },
				{ 1, math.huge, "not_finite" },
				{ 501, 0, "out_of_bounds" },
				{ 0, -251, "out_of_bounds" },
			}
			for _, c in ipairs(cases2) do
				local r, reason = m.validateWaypoint(EXT, c[1], c[2])
				assert(
					r == false and reason == c[3],
					"reject " .. tostring(c[1]) .. "," .. tostring(c[2]) .. " got " .. tostring(reason)
				)
			end
			assert(
				m.validateWaypoint({ minX = 1, maxX = 0, minZ = 0, maxZ = 1 }, 0, 0) == false,
				"inverted extents rejected"
			)
			assert(m.validateWaypoint(nil, 0, 0) == false, "nil extents rejected")
			local cx, cz = m.clampToExtents(EXT, 9999, -9999)
			assert(cx == 500 and cz == -250, "clamp")
		end,
	},
	{
		name = "nav math: worldToMap/mapToWorld round trip, corners and clamping",
		run = function(s)
			local m = s.math
			local u, v = m.worldToMap(EXT, -500, -250)
			assert(u == 0 and v == 0, "north-west corner is the image origin")
			u, v = m.worldToMap(EXT, 500, 750)
			assert(u == 1 and v == 1, "south-east corner")
			u, v = m.worldToMap(EXT, 0, 250)
			assert(near(u, 0.5) and near(v, 0.5), "centre")
			for _, p in ipairs({ { -321.5, 12.25 }, { 499, 749 }, { 0, 0 }, { -500, 750 } }) do
				local mu, mv = m.worldToMap(EXT, p[1], p[2])
				local wx, wz = m.mapToWorld(EXT, mu, mv)
				assert(near(wx, p[1], 1e-6) and near(wz, p[2], 1e-6), "round trip " .. p[1] .. "," .. p[2])
			end
			u, v = m.worldToMap(EXT, 5000, -5000)
			assert(u == 1 and v == 0, "out of range clamps")
			local wx, wz = m.mapToWorld(EXT, 2, -1)
			assert(wx == 500 and wz == -250, "map input clamps")
			assert(m.worldToMap(EXT, 0, -250 - 1) ~= nil, "no error")
			-- north on the map is up: smaller z has smaller v
			local _, vn = m.worldToMap(EXT, 0, -200)
			local _, vs = m.worldToMap(EXT, 0, 700)
			assert(vn < vs, "north is up")
		end,
	},
	{
		name = "nav rules: Normal gives full help, Hardcore gives none of the position or dot features",
		run = function(s)
			local n = s.rules.forMode("normal")
			assert(
				n.mapShowsPlayer and n.compassWaypointDot and n.compass == "full" and n.mapStyle == "terrain",
				"normal"
			)
			local h = s.rules.forMode("hardcore")
			assert(h.mapShowsPlayer == false, "hardcore: no player on the map")
			assert(h.compassWaypointDot == false, "hardcore: no compass dot")
			assert(h.beamAllowed == false, "hardcore: no beam")
			assert(h.distanceAllowed == true, "owner: distance readout in every mode")
			assert(
				h.compass == "heading" and h.mapStyle == "paper" and h.waypointKind == "note",
				"hardcore style"
			)
			assert(
				h.poiMode == "discovered_only" and h.discoverWhileOpen == false,
				"hardcore: discovery only on open"
			)
			assert(h.maxDiscoverRadius <= 40, "hardcore: discovery radius capped")
		end,
	},
	{
		name = "nav rules: unknown, nil and wrongly typed modes fail closed to hardcore; copies are independent",
		run = function(s)
			for _, bad in ipairs({ "Hardcore", "", "easy", 5, true } :: { any }) do
				local r = s.rules.forMode(bad)
				assert(
					r.mapShowsPlayer == false and r.compassWaypointDot == false,
					"fail closed for " .. tostring(bad)
				)
			end
			assert(s.rules.forMode(nil).mapShowsPlayer == false, "nil fails closed")
			local r = s.rules.forMode("hardcore")
			r.mapShowsPlayer = true
			assert(s.rules.forMode("hardcore").mapShowsPlayer == false, "mutating a copy changes nothing")
			assert(
				s.rules.isKnownMode("normal")
					and s.rules.isKnownMode("hardcore")
					and not s.rules.isKnownMode("x"),
				"isKnownMode"
			)
		end,
	},
	{
		name = "nav rules: Hardcore never exposes the beam under any player setting; distance is on in both modes unless switched off",
		run = function(s)
			local h = s.rules.forMode("hardcore")
			for _, settings in ipairs({
				{},
				{ distance = true },
				{ beam = true },
				{ distance = true, beam = true },
			}) do
				local e = s.rules.effective(h, settings)
				assert(e.showBeam == false, "hardcore: beam stays off")
				assert(
					e.showDistance == (settings.distance ~= false),
					"hardcore: distance follows the setting, default on"
				)
			end
			local n = s.rules.forMode("normal")
			local def = s.rules.effective(n, nil)
			assert(
				def.showDistance == true and def.showBeam == false,
				"normal: distance on, beam off by default"
			)
			assert(
				s.rules.effective(n, { distance = false }).showDistance == false,
				"distance can be switched off"
			)
			local on = s.rules.effective(n, { distance = true, beam = true })
			assert(on.showBeam, "normal settings can enable the beam")
			assert(on.showDistance, "distance on")
		end,
	},
	{
		name = "nav rules: server mode has one owner; override only in Studio and only for known ids",
		run = function(s)
			local r = s.rules
			assert(r.resolveServerMode("normal", nil, false) == "normal", "configured")
			assert(r.resolveServerMode("hardcore", nil, false) == "hardcore", "configured hardcore")
			assert(
				r.resolveServerMode("normal", "hardcore", false) == "normal",
				"override ignored outside Studio"
			)
			assert(
				r.resolveServerMode("normal", "hardcore", true) == "hardcore",
				"override honoured in Studio"
			)
			assert(r.resolveServerMode("hardcore", "bogus", true) == "hardcore", "bad override ignored")
			assert(r.resolveServerMode("weird", nil, false) == "hardcore", "unknown configured fails closed")
			assert(r.resolveServerMode(nil, nil, true) == "hardcore", "nil configured fails closed")
		end,
	},
	{
		name = "nav realm: shipped data validates; broken data is rejected",
		run = function(s)
			local ok, err = s.realm.validate(s.data.realms.greenvale, s.math.validExtents)
			assert(ok, "shipped realm valid: " .. tostring(err))
			local good = {
				id = "t",
				extents = EXT,
				gridWidth = 2,
				gridHeight = 2,
				classes = { "gw", "sr" },
				heights = { "05", "AZ" },
				pois = { { id = "a", name = "A", x = 0, z = 0, discovery = "known", radius = 0 } },
			}
			assert(s.realm.validate(good, s.math.validExtents), "good grid")
			local function broken(mutate: (any) -> ()): boolean
				local copy = table.clone(good)
				copy.classes = table.clone(good.classes)
				copy.pois = { table.clone(good.pois[1]) }
				mutate(copy)
				return (s.realm.validate(copy, s.math.validExtents))
			end
			assert(not broken(function(r)
				r.classes[1] = "g"
			end), "short row")
			assert(not broken(function(r)
				r.gridHeight = 3
			end), "row count")
			assert(not broken(function(r)
				r.extents = { minX = 0, maxX = 0, minZ = 0, maxZ = 1 }
			end), "extents")
			assert(not broken(function(r)
				r.pois[1].discovery = "x"
			end), "poi discovery")
			assert(not broken(function(r)
				r.pois[1].x = 0 / 0
			end), "poi nan")
			assert(not broken(function(r)
				r.pois[2] = table.clone(r.pois[1])
			end), "duplicate poi id")
		end,
	},
	{
		name = "nav realm: pixel sampling maps image corners to grid corners; paper style is desaturated",
		run = function(s)
			local realm = {
				gridWidth = 2,
				gridHeight = 2,
				classes = { "gw", "sr" },
				heights = { "00", "00" },
			}
			local R = s.realm
			local r1, g1, b1 = R.pixelColor(realm, "terrain", 0, 0, 100, 100)
			assert(r1 < g1 and g1 > b1, "top-left is grass (green dominant)")
			local r2, _, b2 = R.pixelColor(realm, "terrain", 99, 0, 100, 100)
			assert(b2 > r2, "top-right is water (blue dominant)")
			local r3 = R.pixelColor(realm, "terrain", 99, 99, 100, 100)
			assert(r3 > 0, "bottom-right is rock")
			local pr, pg, pb = R.pixelColor(realm, "paper", 0, 0, 100, 100)
			assert(pr > pg and pg > pb, "paper style stays parchment toned")
			local er, eg, eb = R.pixelColor(
				{ gridWidth = 0, gridHeight = 0, classes = {}, heights = {} },
				"terrain",
				0,
				0,
				10,
				10
			)
			assert(er > 200 and eg > 190 and eb > 150, "empty grid is parchment")
			local buf = buffer.create(4 * 4 * 4)
			R.fillPixels(realm, "terrain", buf, 4, 4, buffer.writeu8)
			assert(buffer.readu8(buf, 3) == 255 and buffer.readu8(buf, 63) == 255, "opaque alpha")
		end,
	},
	{
		name = "nav realm fallback: equal neighbours merge into one run, rows never merge",
		run = function(s)
			local runs = s.realm.mergeRuns({ "a", "a", "b", "a", "a", "a", "a", "b", "b" }, 3)
			-- row 0: a a b ; row 1: a a a ; row 2: a b b
			assert(#runs == 5, "5 runs, got " .. #runs)
			assert(runs[1].x == 0 and runs[1].y == 0 and runs[1].len == 2 and runs[1].value == "a", "run 1")
			assert(runs[2].x == 2 and runs[2].len == 1 and runs[2].value == "b", "run 2")
			assert(runs[3].y == 1 and runs[3].len == 3, "full row is one run")
			assert(runs[4].y == 2 and runs[4].len == 1 and runs[5].len == 2, "last row")
		end,
	},
	{
		name = "nav realm: hasTerrainData is false for an empty or terrain-less grid",
		run = function(s)
			local R = s.realm
			assert(
				not R.hasTerrainData({ gridWidth = 0, gridHeight = 0, classes = {}, heights = {} }),
				"empty"
			)
			local none = { gridWidth = 2, gridHeight = 2, classes = { "ww", "ww" }, heights = { "00", "00" } }
			assert(not R.hasTerrainData(none), "water at the lowest height everywhere: no terrain")
			local land = { gridWidth = 2, gridHeight = 2, classes = { "ww", "wg" }, heights = { "00", "00" } }
			assert(R.hasTerrainData(land), "one land cell is terrain")
			local relief =
				{ gridWidth = 2, gridHeight = 2, classes = { "ww", "ww" }, heights = { "00", "05" } }
			assert(R.hasTerrainData(relief), "water with relief is terrain")
		end,
	},
	{
		name = "nav realm fallback: despeckle removes isolated cells only and keeps 1-wide lines",
		run = function(s)
			local size = 7
			local cls = {}
			for i = 1, size * size do
				cls[i] = "g"
			end
			cls[3 * size + 3 + 1] = "f" -- isolated speck at x=3,y=3
			-- a river one cell wide (x=1, y=1..5), a diagonal road, both of class "w" / "d"
			for y = 1, 5 do
				cls[y * size + 1 + 1] = "w"
			end
			for k = 2, 5 do
				cls[k * size + k + 1 + 1] = "d" -- diagonal from (3,2)...(6,5) clipped by border
			end
			local out = s.realm.despeckle(cls, size)
			assert(out[3 * size + 3 + 1] == "g", "speck replaced by its surroundings")
			for y = 1, 5 do
				assert(out[y * size + 1 + 1] == "w", "river cell survives at y=" .. y)
			end
			for k = 2, 4 do
				assert(out[k * size + k + 1 + 1] == "d", "diagonal road cell survives at " .. k)
			end
			assert(cls[3 * size + 3 + 1] == "f", "input untouched")
		end,
	},
	{
		name = "nav realm fallback: bounded Frame count; a noisy 128 grid falls back to 64 x 64",
		run = function(s)
			local R = s.realm
			local alphabet = R.HEIGHT_ALPHABET
			local classChars = { "g", "f", "s", "d", "r", "n", "a", "l", "w", "o" }
			local seed = 7
			local function pick(n: number): number -- deterministic LCG, 1..n
				seed = (seed * 1103515245 + 12345) % 2147483648
				return seed // 65536 % n + 1
			end
			local realm = { gridWidth = 128, gridHeight = 128, classes = {}, heights = {} }
			for row = 1, 128 do
				local c, h = {}, {}
				for col = 1, 128 do
					c[col] = classChars[pick(#classChars)]
					local i = pick(64)
					h[col] = string.sub(alphabet, i, i)
				end
				realm.classes[row] = table.concat(c)
				realm.heights[row] = table.concat(h)
			end
			local runs, size = R.fallbackRuns(realm, "terrain")
			assert(size == 64, "noise exceeds the cap, 64 x 64 used, got " .. size)
			assert(#runs <= R.FALLBACK_MAX_RUNS, "at most 4096 Frames, got " .. #runs)
			local cells = 0
			for _, run in runs do
				cells += run.len
				assert(
					run.x >= 0 and run.x + run.len <= size and run.y >= 0 and run.y < size,
					"inside the raster"
				)
			end
			assert(cells == size * size, "every cell covered exactly once")
			-- an explicit cap forces the same fallback on a calm grid
			local calm = { gridWidth = 128, gridHeight = 128, classes = {}, heights = {} }
			for row = 1, 128 do
				calm.classes[row] = string.rep("g", 128)
				calm.heights[row] = string.rep("0", 128)
			end
			local calmRuns, calmSize = R.fallbackRuns(calm, "terrain")
			assert(calmSize == 128 and #calmRuns == 128, "calm grid: 128 x 128, one run per row")
			local _, forced = R.fallbackRuns(calm, "terrain", 100)
			assert(forced == 64, "cap exceeded gives 64 x 64")
		end,
	},
	{
		name = "nav realm fallback: height is banded to 8 shades so slopes still merge; roads survive",
		run = function(s)
			local R = s.realm
			local realm = { gridWidth = 128, gridHeight = 4, classes = {}, heights = {} }
			for row = 1, 4 do
				local c, h = {}, {}
				for col = 1, 128 do
					c[col] = "g"
					local i = math.floor((col - 1) / 2) + 1 -- 64 height steps across the row
					h[col] = string.sub(R.HEIGHT_ALPHABET, i, i)
				end
				realm.classes[row] = table.concat(c)
				realm.heights[row] = table.concat(h)
			end
			local runs, size = R.fallbackRuns(realm, "terrain")
			assert(size == 128, "stays 128")
			-- the 4 grid rows spread over 128 raster rows: 8 shades per raster row at most
			local perRow = {}
			for _, run in runs do
				perRow[run.y] = (perRow[run.y] or 0) + 1
			end
			for y = 0, 127 do
				assert(perRow[y] <= 8, "at most 8 runs per row, row " .. y .. " has " .. tostring(perRow[y]))
			end
			-- a 1-wide road through grass keeps its own colour
			local road = { gridWidth = 128, gridHeight = 128, classes = {}, heights = {} }
			for row = 1, 128 do
				local c = {}
				for col = 1, 128 do
					c[col] = if col == 64 then "d" else "g"
				end
				road.classes[row] = table.concat(c)
				road.heights[row] = string.rep("0", 128)
			end
			local roadRuns = R.fallbackRuns(road, "terrain")
			local dirt = R.CLASS_COLORS.d
			local found = 0
			for _, run in roadRuns do
				if run.len == 1 and run.x == 63 and math.abs(run.r - dirt[1] * 0.75) < 2 then
					found += 1
				end
			end
			assert(found == 128, "the road is present in all 128 rows, found " .. found)
		end,
	},
	{
		name = "nav realm: pixel colours blend smoothly between cells, band fill equals full fill, cache follows grid changes",
		run = function(s)
			local R = s.realm
			local realm = { gridWidth = 2, gridHeight = 1, classes = { "gw" }, heights = { "00" } }
			local _, _, bLeft = R.pixelColor(realm, "terrain", 0, 0, 64, 1)
			local _, _, bMid = R.pixelColor(realm, "terrain", 32, 0, 64, 1)
			local _, _, bRight = R.pixelColor(realm, "terrain", 63, 0, 64, 1)
			assert(bLeft < bMid and bMid < bRight, "water/grass border is a gradient, not a step")
			local prev = -1
			for px = 0, 63 do
				local r = R.pixelColor(realm, "terrain", px, 0, 64, 1)
				assert(prev < 0 or math.abs(r - prev) < 12, "no hard jump between neighbouring pixels")
				prev = r
			end
			local full = buffer.create(8 * 8 * 4)
			R.fillPixels(realm, "terrain", full, 8, 8, buffer.writeu8)
			local band = buffer.create(8 * 8 * 4)
			R.fillPixels(realm, "terrain", band, 8, 8, buffer.writeu8, 0, 3)
			R.fillPixels(realm, "terrain", band, 8, 8, buffer.writeu8, 4, 7)
			assert(buffer.tostring(full) == buffer.tostring(band), "two bands give the same image")
			local hill = { gridWidth = 2, gridHeight = 2, classes = { "gg", "gg" }, heights = { "00", "zz" } }
			local flat = { gridWidth = 2, gridHeight = 2, classes = { "gg", "gg" }, heights = { "00", "00" } }
			local hr = R.pixelColor(hill, "terrain", 8, 8, 16, 16)
			local fr = R.pixelColor(flat, "terrain", 8, 8, 16, 16)
			assert(hr ~= fr, "slopes change the shading")
			local before = R.pixelColor(realm, "terrain", 0, 0, 64, 1)
			realm.classes = { "rr" }
			local after = R.pixelColor(realm, "terrain", 0, 0, 64, 1)
			assert(before ~= after, "replaced grid is not served from the old cache")
		end,
	},
	{
		name = "nav realm: discovery uses capped radius, is idempotent; Hardcore hides known POIs until discovered",
		run = function(s)
			local realm = {
				pois = {
					{ id = "hub", name = "Hub", x = 0, z = 0, discovery = "known", radius = 0 },
					{ id = "tower", name = "Tower", x = 100, z = 0, discovery = "discover", radius = 80 },
				},
			}
			local R = s.realm
			local discovered = {}
			local out = {}
			assert(
				R.visiblePois(realm, discovered, "known_and_discovered", out) == 1 and out[1].id == "hub",
				"normal: known only"
			)
			assert(
				R.visiblePois(realm, discovered, "discovered_only", out) == 0,
				"hardcore: nothing before discovery"
			)
			assert(R.discover(realm, discovered, 0, 0, 40) == 0, "too far")
			assert(R.discover(realm, discovered, 30, 0, 40) == 0, "radius 80 is capped to 40, 70 away")
			assert(R.discover(realm, discovered, 65, 0, 40) == 1, "inside the capped radius")
			assert(R.discover(realm, discovered, 65, 0, 40) == 0, "idempotent")
			assert(
				R.visiblePois(realm, discovered, "discovered_only", out) == 1 and out[1].id == "tower",
				"hardcore: discovered only"
			)
			assert(R.visiblePois(realm, discovered, "known_and_discovered", out) == 2, "normal: both")
			local lm = {
				pois = {
					{
						id = "castle",
						name = "Castle",
						x = 0,
						z = 0,
						discovery = "discover",
						radius = 10,
						landmark = true,
					},
				},
			}
			assert(
				R.visiblePois(lm, {}, "discovered_only", out) == 1,
				"landmark flag is visible from the start, even in hardcore"
			)
		end,
	},
	{
		name = "nav realm: Hardcore discovery probe is rate limited; compassOffset matches compassMarker",
		run = function(s)
			local R = s.realm
			assert(R.canDiscoverNow(nil, 5, 30), "first open allowed")
			assert(not R.canDiscoverNow(5, 20, 30), "too soon")
			assert(R.canDiscoverNow(5, 35, 30), "after the interval")
			assert(R.canDiscoverNow(50, 10, 30), "clock going backwards does not lock out")
			for _, p in ipairs({ { 350, 10 }, { 0, 120 }, { 0, 240 }, { 90, 90 } }) do
				local visible, offset = s.math.compassOffset(p[1], p[2], 90)
				local c = s.math.compassMarker(p[1], p[2], 90)
				assert(visible == c.visible and near(offset, c.offset), "same result")
			end
		end,
	},
	{
		name = "nav party: lowest free slot, stable while others leave, full party rejected, appearances unique",
		run = function(s)
			local P = s.party
			local st = P.new()
			assert(
				P.join(st, "a", 10) == 1 and P.join(st, "a", 11) == 2 and P.join(st, "a", 12) == 3,
				"slots 1..3"
			)
			P.leave(st, 11)
			assert(st.slotOfUser[12] == 3, "slot of a remaining member does not change")
			assert(P.join(st, "a", 13) == 2, "lowest free slot reused")
			assert(st.maxSize == 3 and P.PARTY_SIZE == 3, "party size is 3")
			assert(P.join(st, "a", 14) == nil, "fourth member rejected: party is full")
			assert(P.join(st, "a", 15) == nil, "party stays full")
			local wide = P.new({ maxSize = 4 })
			for i = 1, 4 do
				assert(P.join(wide, "w", i) == i, "explicit size 4 still works")
			end
			assert(
				P.join(st, "", 16) == nil
					and P.join(st, 5, 16) == nil
					and P.join(st, string.rep("x", 65), 16) == nil,
				"bad party ids"
			)
			assert(P.join(st, "b", 10) == 1 and st.members.a[1] == nil, "moving parties leaves the old one")
			local seenColor, seenSymbol = {}, {}
			for _, a in ipairs(P.APPEARANCES) do
				local key = table.concat(a.color, ",")
				assert(not seenColor[key] and not seenSymbol[a.symbol], "unique colour and symbol")
				seenColor[key], seenSymbol[a.symbol] = true, true
			end
			assert(
				#P.APPEARANCES == 4 and P.appearance(5) == nil and P.appearance("1") == nil,
				"appearance lookup"
			)
		end,
	},
	{
		name = "nav party: ping validation, party membership, rate limit with a fake clock, one ping per slot",
		run = function(s)
			local P = s.party
			local v = s.math.validateWaypoint
			local st = P.new()
			P.join(st, "a", 1)
			P.join(st, "a", 2)
			P.join(st, "solo-outside", 3)
			P.leave(st, 3)
			local r: any, why: any = P.ping(st, 3, 0, 0, EXT, v, 0)
			assert(r == nil and tostring(why) == "no_party", "not in a party")
			r, why = P.ping(st, 1, 0 / 0, 0, EXT, v, 100)
			assert(r == nil and tostring(why) == "not_finite", "nan rejected")
			r, why = P.ping(st, 1, 0, 0, EXT, v, 100.5)
			assert(
				r == nil and tostring(why) == "rate_limited",
				"a rejected message still counts for the rate limit"
			)
			r, why = P.ping(st, 1, "5", 0, EXT, v, 110)
			assert(r == nil and tostring(why) == "bad_type", "string rejected")
			r, why = P.ping(st, 1, 9999, 0, EXT, v, 120)
			assert(r == nil and tostring(why) == "out_of_bounds", "out of bounds rejected")
			r = P.ping(st, 1, 10, 20, EXT, v, 130)
			assert(r ~= nil and r.slot == 1 and r.x == 10 and r.z == 20, "valid ping")
			assert(
				#r.recipients == 2 and r.recipients[1] == 1 and r.recipients[2] == 2,
				"recipients are the party in slot order"
			)
			r, why = P.ping(st, 1, 11, 21, EXT, v, 131)
			assert(r == nil and tostring(why) == "rate_limited", "inside the interval")
			r = P.ping(st, 1, 11, 21, EXT, v, 132.1)
			assert(
				r ~= nil and st.pings.a[1].x == 11,
				"after the interval; replaces the old ping (one per slot)"
			)
			local n = 0
			for _ in pairs(st.pings.a) do
				n += 1
			end
			assert(n == 1, "one live ping per slot")
			r, why = P.clear(st, 1, 132.2)
			assert(r == nil and tostring(why) == "rate_limited", "clear shares the rate limit")
			r = P.clear(st, 1, 140)
			assert(r ~= nil and st.pings.a == nil, "clear removes the ping")
		end,
	},
	{
		name = "nav party: pings expire, members leaving take their ping, loop condition follows membership",
		run = function(s)
			local P = s.party
			local v = s.math.validateWaypoint
			local st = P.new({ pingLifetime = 60 })
			assert(not P.hasMembers(st), "empty")
			P.join(st, "a", 1)
			P.join(st, "a", 2)
			assert(P.hasMembers(st), "has members")
			P.ping(st, 1, 1, 1, EXT, v, 0)
			P.ping(st, 2, 2, 2, EXT, v, 0)
			assert(#P.expire(st, 59) == 0, "not yet")
			local gone = P.expire(st, 60)
			assert(#gone == 2 and gone[1].partyId == "a", "both expired")
			P.ping(st, 1, 1, 1, EXT, v, 100)
			local partyId, slot = P.leave(st, 1)
			assert(partyId == "a" and slot == 1 and st.pings.a == nil, "leaving removes the ping")
			assert(P.join(st, "a", 9) == 1, "slot free again")
			P.leave(st, 2)
			P.leave(st, 9)
			assert(
				not P.hasMembers(st) and next(st.partyOfUser) == nil and next(st.lastAction) == nil,
				"fully cleaned up"
			)
		end,
	},
	{
		name = "nav party: teammate positions only when the rules allow; Hardcore and unknown rules send none",
		run = function(s)
			local P = s.party
			local st = P.new()
			P.join(st, "a", 1)
			P.join(st, "a", 2)
			local positions = { [1] = { x = 1, z = 2 }, [2] = { x = 3, z = 4 } }
			local normal = P.teamSnapshot(st, "a", positions, s.rules.forMode("normal"))
			assert(
				normal ~= nil and #normal == 2 and normal[2].slot == 2 and normal[2].x == 3,
				"normal sends positions"
			)
			assert(
				P.teamSnapshot(st, "a", positions, s.rules.forMode("hardcore")) == nil,
				"hardcore: no positions"
			)
			assert(P.teamSnapshot(st, "a", positions, nil) == nil, "nil rules fail closed")
			assert(P.teamSnapshot(st, "a", positions, {}) == nil, "empty rules fail closed")
			assert(
				P.teamSnapshot(st, "a", positions, { mapShowsTeammates = "yes" }) == nil,
				"only true allows"
			)
			local partial = P.teamSnapshot(
				st,
				"a",
				{ [1] = { x = 0 / 0, z = 1 }, [2] = positions[2] },
				s.rules.forMode("normal")
			)
			assert(partial ~= nil and #partial == 1 and partial[1].slot == 2, "nan positions dropped")
			local roster = P.roster(st, "a")
			assert(#roster == 2 and roster[1].x == nil, "roster carries no positions")
			assert(
				s.rules.forMode("hardcore").partyPingOnCompass == false
					and s.rules.forMode("normal").partyPingOnCompass == true,
				"compass ping rule"
			)
		end,
	},
	{
		name = "nav guards: Hardcore branches exist in the client; mode is fail-closed and server-owned",
		run = function(s)
			local client = s.read("src/client/EldoriaNavigation.client.luau")
			assert(has(client, "NavigationRules.forMode"), "client resolves rules through forMode")
			assert(has(client, "EldoriaNavMode"), "client reads the server mode attribute")
			-- Narrowed with the run HUD hand-over: the one attribute the client writes is the waypoint.
			assert(not has(client, 'SetAttribute("EldoriaNavMode"'), "client never writes the mode")
			local _, writes = string.gsub(client, "SetAttribute%(", "")
			local _, handOver = string.gsub(client, 'SetAttribute%("EldoriaNavWaypoint"', "")
			assert(writes == 1 and handOver == 1, "client writes only the hand-over attribute")
			assert(has(client, "NavigationPing"), "party ping goes through the NavigationPing remote")
			assert(not has(client, "InventoryCommand"), "navigation client sends nothing else")
			assert(
				has(client, "mapShowsPlayer") and has(client, "compassWaypointDot"),
				"client gates on the rules fields"
			)
			local server = s.read("src/server/NavigationServer.server.luau")
			assert(has(server, "resolveServerMode"), "server resolves the mode through the pure function")
			assert(has(server, "IsStudio()"), "override gated to Studio")
			assert(has(server, "GameMode.CURRENT"), "single mode owner")
			assert(not has(server, "OnServerEvent"), "the mode owner has no remote handler")
			local party = s.read("src/server/NavigationPartyServer.server.luau")
			local remoteCount, at = 0, 1
			while true do
				local found = string.find(party, 'Instance.new("RemoteEvent")', at, true)
				if found == nil then
					break
				end
				remoteCount += 1
				at = found + 1
			end
			assert(remoteCount == 3, "exactly three navigation remotes")
			assert(has(party, "NavigationParty.ping("), "server validates pings through the pure module")
			assert(
				has(party, "teamSnapshot") and has(party, "rulesOf(receiver)"),
				"teammate positions gated by rules"
			)
			assert(has(party, "PlayerRemoving") and has(party, "EldoriaPartyId"), "cleanup and party source")
			assert(
				has(party, "OnServerEvent:Connect") and has(party, "pingRemote.Parent = ReplicatedStorage"),
				"handler before parenting"
			)
			local mapView = s.read("src/client/NavigationMapView.luau")
			local navClient = client
			assert(has(navClient, "pcall(function()"), "bad rebind key cannot abort build")
			assert(has(navClient, "canDiscoverNow"), "hardcore discovery rate limited")
			assert(has(mapView, "mapShowsPlayer"), "map view gates the player arrow")
			assert(has(mapView, "Active = true"), "map surface sinks mouse input")
			assert(has(mapView, "destroy"), "map view has cleanup")
		end,
	},
	{
		name = "nav realm: each place gets its own map data; hub and realms without data get none",
		run = function(s)
			local d = s.data
			assert(d.forPlace("sandbox", nil) == d.realms.greenvale, "sandbox keeps greenvale")
			assert(d.forPlace("sandbox", "Humans") == d.realms.greenvale, "role wins over the name")
			local humans = d.forPlace("realm", "Humans")
			assert(humans ~= nil and humans == d.realms.humans, "Humans realm")
			local e = humans.extents
			assert(e.minX == -8000 and e.maxX == 8000 and e.minZ == -8000 and e.maxZ == 8000, "extents")
			assert(humans.gridWidth == 0 and #humans.classes == 0 and #humans.pois == 0, "no baked data")
			assert(s.realm.validate(humans, s.math.validExtents), "valid")
			assert(d.forPlace("hub", nil) == nil, "hub")
			assert(d.forPlace("hub", "Humans") == nil, "hub with a name")
			for _, name in ipairs({ "Elves", "Dwarves", "Orcs" }) do
				assert(d.forPlace("realm", name) == nil, name)
			end
			assert(d.forPlace("realm", nil) == nil and d.forPlace(nil, nil) == nil, "unknown")
		end,
	},
	{
		name = "nav realm: the combined place has a full 256 x 256 generated grid",
		run = function(s)
			local four = s.data.forPlace("realm", "four")
			assert(four ~= nil and four == s.data.realms.four and four.id == "four", "four realm")
			local e = four.extents
			assert(e.minX == -8000 and e.maxX == 8000 and e.minZ == -8000 and e.maxZ == 8000, "extents")
			assert(four.gridWidth == 256 and four.gridHeight == 256, "grid size")
			assert(#four.classes == 256 and #four.heights == 256, "row count")
			for row = 1, 256 do
				assert(#four.classes[row] == 256 and #four.heights[row] == 256, "row length " .. row)
				assert(not string.find(four.classes[row], "[^gfsdrnalwo]"), "class chars " .. row)
				assert(not string.find(four.heights[row], "[^%w%-_]"), "height chars " .. row)
			end
			assert(s.realm.validate(four, s.math.validExtents), "valid")
			assert(#four.pois > 0, "landmarks")
			for _, poi in ipairs(four.pois) do
				assert(s.math.contains(e, poi.x, poi.z), poi.id .. " lies on the map")
			end
		end,
	},
	{
		name = "nav survey: cell centres are probed, misses are water, heights span the alphabet",
		run = function(s)
			local asked, pauses = {}, 0
			local extents = { minX = 0, maxX = 40, minZ = -20, maxZ = 20 }
			local grid, stats = s.realm.survey(
				extents,
				4,
				2,
				function(x: number, z: number): (number?, string?)
					table.insert(asked, { x, z })
					assert(pauses == #asked, "pause comes before every ray")
					if x == 5 then
						return nil, nil -- no terrain
					end
					if x == 15 then
						return 10, "Grass"
					end
					if x == 25 then
						return 73, "Water"
					end
					return 10, "Plastic"
				end,
				function()
					pauses += 1
				end
			)
			assert(#asked == 8 and asked[1][1] == 5 and asked[1][2] == -10 and asked[8][2] == 10, "centres")
			assert(grid.gridWidth == 4 and grid.gridHeight == 2, "size")
			assert(grid.classes[1] == "wgwo" and grid.classes[2] == "wgwo", grid.classes[1])
			assert(grid.heights[1] == "00_0", grid.heights[1])
			assert(stats.cells == 6 and stats.total == 8, "cells with terrain")
			assert(stats.minX == 15 and stats.maxX == 35 and stats.minZ == -10 and stats.maxZ == 10, "span")
			local empty, none = s.realm.survey(extents, 2, 2, function()
				return nil
			end, function() end)
			assert(empty.classes[1] == "ww" and empty.heights[2] == "00", "all missing")
			assert(none.cells == 0 and none.minX == nil, "no span")
		end,
	},
	{
		name = "nav survey: one shared class table by material name",
		run = function(s)
			local classes = s.realm.CLASS_OF_MATERIAL
			assert(classes.Water == "w" and classes.Grass == "g" and classes.LeafyGrass == "f", "names")
			for material, class in pairs(classes) do
				assert(type(material) == "string" and s.realm.CLASS_COLORS[class] ~= nil, material)
			end
			local script = s.read("scripts/studio/GenerateNavMap.luau")
			assert(has(script, "NavigationRealm.CLASS_OF_MATERIAL"), "generator uses the shared table")
			assert(has(script, "NavigationRealm.HEIGHT_ALPHABET"), "and the shared alphabet")
		end,
	},
	{
		name = "nav survey: the frame budget yields before the first ray and after about the budget",
		run = function(s)
			local now, yields = 0, 0
			local pause = s.realm.budgetedPause(function()
				return now
			end, function()
				yields += 1
				now += 1 -- a frame passes
			end, 0.002)
			pause()
			assert(yields == 1, "yields before the first ray")
			now += 0.001
			pause()
			assert(yields == 1, "inside the budget")
			now += 0.0015
			pause()
			assert(yields == 2, "budget used up")
			pause()
			assert(yields == 2, "new frame, new budget")
		end,
	},
	{
		name = "nav survey: the grid travels as one string and only a valid one is applied",
		run = function(s)
			local R = s.realm
			local rows = table.create(128, string.rep("g", 128))
			local text = R.encodeGrid({ gridWidth = 128, gridHeight = 128, classes = rows, heights = rows })
			assert(#text < 200000, "fits a StringValue: " .. #text)
			local target = {
				id = "humans",
				extents = EXT,
				gridWidth = 0,
				gridHeight = 0,
				classes = {},
				heights = {},
				pois = {},
			}
			for _, bad in ipairs({ "", "nonsense", "2x2\ngg", "2x1\ng\n00", "9999x1\ng\n0", 5 } :: { any }) do
				assert(R.applyGrid(target, bad, s.math.validExtents) == false, "rejects " .. tostring(bad))
				assert(target.gridWidth == 0 and #target.classes == 0, "unchanged")
			end
			assert(R.applyGrid(target, text, s.math.validExtents), "applied")
			assert(target.gridWidth == 128 and target.gridHeight == 128, "size")
			assert(target.classes[128] == rows[1] and target.heights[1] == rows[1], "rows")
		end,
	},
	{
		name = "nav exits: a published point outside the map is reported once",
		run = function(s)
			local report = s.realm.newOutsideReporter(EXT, s.math.contains)
			local out = report({ { x = 0, z = 0 }, { x = 600, z = 0 } })
			assert(#out == 1 and out[1].x == 600, "outside only")
			assert(#report({ { x = 600, z = 0 } }) == 0, "once")
			assert(#report({ { x = 0, z = 800 } }) == 1, "another one")
		end,
	},
	{
		name = "nav exits: a click within the pixel radius snaps to the nearest exit",
		run = function(s)
			local m = s.math
			local points = { { x = 0, z = 250 }, { x = 20, z = 250 }, { x = 900, z = 250 } }
			-- EXT is 1000 x 1000; on a 500 px map one pixel is 2 studs and (0, 250) is the centre.
			assert(m.snapToPoint(EXT, points, 0.5, 0.5, 500, 500, 10) == points[1], "on it")
			assert(m.snapToPoint(EXT, points, 0.5 + 9 / 500, 0.5, 500, 500, 10) == points[2], "nearest")
			assert(m.snapToPoint(EXT, points, 0.5, 0.5 + 9 / 500, 500, 500, 10) == points[1], "within 10 px")
			assert(m.snapToPoint(EXT, points, 0.5, 0.5 + 11 / 500, 500, 500, 10) == nil, "too far")
			assert(m.snapToPoint(EXT, points, 1, 0.5, 500, 500, 10) == nil, "outside the map: never")
			assert(m.snapToPoint(EXT, {}, 0.5, 0.5, 500, 500, 10) == nil, "none")
		end,
	},
	{
		name = "nav guards: hub has no map; server validation and survey use the place's realm",
		run = function(s)
			local lookup = "NavRealmData.forPlace("
			local client = s.read("src/client/EldoriaNavigation.client.luau")
			local none = string.find(client, "if realm == nil then\n\treturn", 1, true)
			local list = string.find(client, "SetCoreGuiEnabled", 1, true)
			local gui = string.find(client, "Instance.new", 1, true)
			assert(
				has(client, lookup) and none ~= nil and none < (list or 0) and none < (gui or 0),
				"client returns first"
			)
			local party = s.read("src/server/NavigationPartyServer.server.luau")
			local back = string.find(party, "if realm == nil then\n\treturn", 1, true)
			local extents = string.find(party, "realm.extents", 1, true)
			assert(has(party, lookup) and back ~= nil and back < (extents or 0), "party server returns first")
			assert(not has(party, "DEFAULT_REALM"), "same realm as the client")
			local survey = s.read("src/server/NavigationSurveyServer.server.luau")
			assert(has(survey, lookup) and has(survey, "realm.gridWidth > 0"), "a baked grid wins")
			assert(has(survey, "GroundProbe.surfaceAt"), "terrain-only probe")
			assert(has(survey, "budgetedPause(os.clock, task.wait, 0.002)"), "spread over frames")
			local set = string.find(survey, "value.Value = ", 1, true)
			local parent = string.find(survey, "value.Parent = ReplicatedStorage", 1, true)
			assert(set ~= nil and parent ~= nil and set < parent, "value before parent")
			assert(has(survey, "newOutsideReporter"), "warns about exits outside the map")
			for _, banned in ipairs({
				"RemoteEvent",
				"LootContainer",
				"EnemyCamp",
				"RealmPlan",
				"RealmLayout",
			}) do
				assert(not has(survey, banned), "publishes terrain only: " .. banned)
			end
			assert(
				not has(s.read("src/server/NavigationServer.server.luau"), "surfaceAt"),
				"not in the mode owner"
			)
			local probe = s.read("src/server/GroundProbe.luau")
			assert(has(probe, "function GroundProbe.surfaceAt"), "probe function")
		end,
	},
	{
		name = "nav guards: compass keeps one fixed frame per tick, runs after the camera, always draws the waypoint dot",
		run = function(s)
			local compass = s.read("src/client/NavigationCompass.luau")
			assert(has(compass, "local SLOTS = 360 // TICK_STEP"), "one slot per tick angle")
			assert(not has(compass, "visibleTicks"), "ticks are not reassigned to pool entries while turning")
			assert(
				has(compass, "dot.Visible = iconId == nil or not icon.IsLoaded"),
				"dot is the icon fallback"
			)
			local client = s.read("src/client/EldoriaNavigation.client.luau")
			assert(
				has(client, "BindToRenderStep(stepName, Enum.RenderPriority.Camera.Value + 1")
					and has(client, "UnbindFromRenderStep(stepName)"),
				"compass reads the camera after the camera script"
			)
			local setIcon = string.find(client, "compass.setIcon(", 1, true)
			local update = string.find(client, "compass.update(", 1, true)
			assert(
				setIcon ~= nil and update ~= nil and setIcon < update,
				"icon is set before the bar updates"
			)
		end,
	},
	{
		name = "nav guards: exits, mouse ownership and the received terrain on the client",
		run = function(s)
			local view = s.read("src/client/NavigationMapView.luau")
			assert(
				has(view, 'CollectionService:AddTag(backdrop, "EldoriaCursorPanel")'),
				"cursor freed by tag"
			)
			assert(not has(view, "MouseBehavior") and not has(view, "RenderStepped"), "one mouse owner")
			assert(has(view, 'name.Text = "Exit"') and has(view, "snapToPoint"), "exit markers and snap")
			assert(has(view, "function self.redraw()"), "redraw")
			local client = s.read("src/client/EldoriaNavigation.client.luau")
			assert(has(client, 'GetAttributeChangedSignal("ExpeditionExtractPoints")'), "parsed on change")
			local _, parses = string.gsub(client, "ExpeditionNav%.parse%(", "")
			assert(parses == 1, "one parse site")
			assert(has(client, 'WaitForChild("NavigationTerrain"'), "waits for the survey")
			assert(has(client, "NavigationRealm.applyGrid("), "validated before use")
			assert(has(client, "not waypointOnExit()"), "no second beam at an exit")
		end,
	},
}

return cases
