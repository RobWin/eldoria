--!strict
-- Pure waypoint helpers of the expedition HUD, plus a source guard for the HUD that uses them.
-- Subject: { nav, decode, read }.
type Case = { name: string, run: (any) -> () }

local HUD = "src/client/EldoriaExpedition.client.luau"

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local cases: { Case } = {
	{
		name = "expedition nav: parse keeps only finite [x,y,z] points and never raises",
		run = function(s)
			local function parse(json: any): any
				return s.nav.parse(json, s.decode)
			end
			local points = parse("[[1,2,3],[4.5,0,-6]]")
			assert(#points == 2 and points[1].x == 1 and points[1].y == 2 and points[1].z == 3, "first")
			assert(points[2].x == 4.5 and points[2].z == -6, "second")
			for _, bad in ipairs({ "", "nonsense", "{}", "[]", "5", '"x"', "[[1,2]]", '[["1",2,3]]', "[5]" }) do
				assert(#parse(bad) == 0, "nothing from " .. bad)
			end
			assert(#parse(nil) == 0 and #parse(7) == 0, "no attribute")
			assert(#s.nav.parse("x", function()
				return { { 0 / 0, 1, 1 }, { 1, math.huge, 1 }, { 1, 1, 1 } }
			end) == 1, "finite only")
		end,
	},
	{
		name = "expedition nav: nearest is horizontal",
		run = function(s)
			local points = { { x = 100, y = 0, z = 0 }, { x = 0, y = 500, z = 30 } }
			local point, distance = s.nav.nearest(points, 0, 0)
			assert(point == points[2] and distance == 30, "height does not count")
			assert(s.nav.nearest({}, 0, 0) == nil, "none")
		end,
	},
	{
		name = "expedition nav: eight arrows relative to where the camera looks",
		run = function(s)
			local arrow = s.nav.arrow
			-- Camera looking along -Z (Roblox default): +X is to the right.
			local around: { { any } } = {
				{ 0, -10, "↑" },
				{ 10, -10, "↗" },
				{ 10, 0, "→" },
				{ 10, 10, "↘" },
				{ 0, 10, "↓" },
				{ -10, 10, "↙" },
				{ -10, 0, "←" },
				{ -10, -10, "↖" },
			}
			for _, entry in ipairs(around) do
				local got = arrow(entry[1], entry[2], 0, -1)
				assert(got == entry[3], "north " .. entry[3] .. " got " .. got)
			end
			assert(arrow(10, 0, 1, 0) == "↑", "camera turned east")
			assert(arrow(0, -10, 1, 0) == "←", "north is on the left then")
			-- The look vector may point down; only its flat part counts, whatever its length.
			assert(arrow(0, -10, 0, -0.2) == "↑", "length")
			assert(arrow(1, -10, 0, -1) == "↑", "nearest of the eight")
		end,
	},
	{
		name = "expedition HUD: nearest point with arrow and distance, a local beam and a disc of the zone's size",
		run = function(s)
			local hud = s.read(HUD)
			assert(has(hud, '"ExpeditionExtractPoints"'), "reads the published points")
			for _, call in ipairs({ "ExpeditionNav.parse(", "ExpeditionNav.target(", "ExpeditionNav.arrow(" }) do
				assert(has(hud, call), call)
			end
			assert(has(hud, "Config.EXTRACT_RADIUS_STUDS * 2"), "disc diameter = extraction zone")
			assert(
				has(s.read("src/shared/Eldoria/ExpeditionConfig.luau"), "EXTRACT_RADIUS_STUDS = 12,"),
				"24"
			)
			assert(has(hud, "CanCollide = false") and has(hud, "CanQuery = false"), "scenery only")
			assert(has(hud, "task.wait(0.5)"), "twice a second")
		end,
	},
	{
		name = "expedition nav: a waypoint on an exit picks that exit, otherwise the nearest one",
		run = function(s)
			local points = { { x = 10, y = 0, z = 0 }, { x = 100, y = 0, z = 0 } }
			local point, distance = s.nav.target(points, 0, 0, nil, nil, 12)
			assert(point == points[1] and distance == 10, "no waypoint: nearest")
			point, distance = s.nav.target(points, 0, 0, 100, 12, 12)
			assert(point == points[2] and distance == 100, "on the far exit: distance from the player")
			point = s.nav.target(points, 0, 0, 100, 13, 12)
			assert(point == points[1], "beside every exit: nearest")
			assert(s.nav.target({}, 0, 0, 100, 0, 12) == nil, "no run")
			assert(
				s.nav.onPoint(points, 101, 0, 12) == points[2] and s.nav.onPoint(points, 50, 0, 12) == nil,
				"only a point within the radius matches"
			)
		end,
	},
	{
		name = "expedition HUD: follows the map waypoint handed over by the client",
		run = function(s)
			local hud = s.read(HUD)
			assert(has(hud, 'GetAttribute("EldoriaNavWaypoint")'), "reads the hand-over")
			assert(has(hud, '"EldoriaNavWaypoint",\n'), "re-renders when it changes")
			assert(has(hud, "ExpeditionNav.target("), "pure selection")
			assert(not has(hud, "SetAttribute"), "read only")
			for _, path in ipairs({
				"src/server/ExpeditionWorld.luau",
				"src/server/NavigationPartyServer.server.luau",
			}) do
				assert(not has(s.read(path), "EldoriaNavWaypoint"), "the server never reads it")
			end
		end,
	},
}

return cases
