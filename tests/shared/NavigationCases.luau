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
		name = "nav guards: Hardcore branches exist in the client; mode is fail-closed and server-owned",
		run = function(s)
			local client = s.read("src/client/EldoriaNavigation.client.luau")
			assert(has(client, "NavigationRules.forMode"), "client resolves rules through forMode")
			assert(has(client, "EldoriaNavMode"), "client reads the server mode attribute")
			assert(not has(client, "SetAttribute"), "client never writes the mode")
			assert(not has(client, "FireServer"), "no remote from the navigation client")
			assert(
				has(client, "mapShowsPlayer") and has(client, "compassWaypointDot"),
				"client gates on the rules fields"
			)
			local server = s.read("src/server/NavigationServer.server.luau")
			assert(has(server, "resolveServerMode"), "server resolves the mode through the pure function")
			assert(has(server, "IsStudio()"), "override gated to Studio")
			assert(has(server, "GameMode.CURRENT"), "single mode owner")
			assert(not has(server, "OnServerEvent"), "no remote handler yet")
			local mapView = s.read("src/client/NavigationMapView.luau")
			local navClient = client
			assert(has(navClient, "pcall(function()"), "bad rebind key cannot abort build")
			assert(has(navClient, "canDiscoverNow"), "hardcore discovery rate limited")
			assert(has(mapView, "mapShowsPlayer"), "map view gates the player arrow")
			assert(has(mapView, "Active = true"), "map surface sinks mouse input")
			assert(has(mapView, "destroy"), "map view has cleanup")
		end,
	},
}

return cases
