--!strict
-- B3: shots become visible to nearby players. The pure vendor ShotBroadcast (who and what), its use by the REAL vendor
-- Combat.luau, and the pure client maths ShotPath. The client view itself is covered in BowClientCases. Lune only: no
-- replication, no Studio run.
-- Subject: { broadcast = ShotBroadcast, path = ShotPath, defaults = CombatConfig.DEFAULTS, newCombat, newArcher,
-- Vector3 = Lune Vector3, read = readFile }.
type Case = { name: string, run: (any) -> () }

local NAN = 0 / 0

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(actual: number, wanted: number, message: string)
	-- Written so that NaN fails.
	if not (math.abs(actual - wanted) <= 1e-3) then
		error(`{message}: got {actual}, wanted {wanted}`, 2)
	end
end

local function nearPoint(actual: any, x: number, y: number, z: number, message: string)
	near(actual.X, x, message .. " X")
	near(actual.Y, y, message .. " Y")
	near(actual.Z, z, message .. " Z")
end

-- `count` waypoints one stud apart along -Z.
local function line(s: any, count: number): { any }
	local path = {}
	for index = 1, count do
		path[index] = s.Vector3.new(0, 0, 1 - index)
	end
	return path
end

local BOW, AMMO = "TestBow", "TestAmmo"

-- A started Combat with an archer; everybody in `players` is what Players:GetPlayers answers.
local function setup(s: any, options: any?, ammoSpeed: number?): any
	local defs: { [string]: any } = {
		[BOW] = {
			id = BOW,
			weaponKind = "bow",
			weaponDrawTime = 0.2,
			weaponCooldown = 1,
			weaponProjectileSpeed = 180,
			weaponMaxRange = 300,
			weaponAmmo = AMMO,
		},
		[AMMO] = { id = AMMO, ammoSpeed = ammoSpeed },
	}
	local rec = s.newCombat(defs)
	rec.module.start(options or { bow = true })
	local archer = s.newArcher()
	archer.hold(BOW)
	rec.players = { archer.player }
	local t = { rec = rec, archer = archer }
	function t.join(position: any): any
		local other = s.newArcher()
		other.player.Character.PrimaryPart.Position = position
		table.insert(rec.players, other.player)
		return other
	end
	function t.draw()
		rec.advance(2) -- past the cooldown
		rec.handlers.BowDraw[1](archer.player)
	end
	function t.release(target: any?)
		rec.advance(0.2)
		rec.handlers.BowRelease[1](archer.player, target or s.Vector3.new(0, 3, -200), 1)
	end
	function t.shoot()
		t.draw()
		t.release()
	end
	-- Everything sent under `name`, in order.
	function t.sent(name: string): { any }
		local out = {}
		for _, entry in ipairs(rec.fired) do
			if entry.name == name then
				table.insert(out, entry)
			end
		end
		return out
	end
	return t
end

local function receives(t: any, player: any): number
	local n = 0
	for _, entry in ipairs(t.sent("BowShot")) do
		if entry.player == player then
			n += 1
		end
	end
	return n
end

local cases: { Case } = {
	{
		name = "Shot broadcast: a long path is cut to the cap, keeps both ends and the order; a short one is copied",
		run = function(s)
			local B = s.broadcast
			for _, count in ipairs({ 49, 50, 95, 96, 480, 4801 }) do
				local path = line(s, count)
				local out = B.downsample(path, B.MAX_POINTS)
				expect(#out == B.MAX_POINTS, `{count} points: {#out} left`)
				expect(out[1] == path[1] and out[#out] == path[count], `{count} points: both ends stay`)
				for index = 2, #out do
					expect(out[index].Z < out[index - 1].Z, `{count} points: order at {index}`)
				end
			end
			for _, count in ipairs({ 2, 47, 48 }) do
				local path = line(s, count)
				local out = B.downsample(path, B.MAX_POINTS)
				expect(#out == count and out ~= path, `{count} points: an unchanged copy`)
				for index, point in ipairs(path) do
					expect(out[index] == point, `{count} points: point {index}`)
				end
			end
		end,
	},
	{
		name = "Shot broadcast: the payload holds path and speed only; an unusable shot gives none",
		run = function(s)
			local B, V3 = s.broadcast, s.Vector3
			local payload = B.payload(line(s, 200), 120)
			local keys = {}
			for key in pairs(payload) do
				table.insert(keys, key)
			end
			table.sort(keys)
			expect(table.concat(keys, ",") == "path,speed", "only path and speed")
			expect(#payload.path == 48 and payload.speed == 120, "bounded path, given speed")
			expect(s.path.validate(payload) ~= nil, "the client accepts what the server builds")
			expect(B.payload({}, 100) == nil and B.payload(line(s, 1), 100) == nil, "fewer than two points")
			for _, speed in ipairs({ 0, -1, NAN, math.huge, "100", false } :: { any }) do
				expect(B.payload(line(s, 3), speed) == nil, `speed {speed}`)
			end
			for _, bad in ipairs({ NAN, math.huge, -math.huge }) do
				local path = line(s, 100)
				path[2] = V3.new(0, bad, 0) -- a point the downsampling would drop
				expect(B.payload(path, 100) == nil, `coordinate {bad}`)
			end
		end,
	},
	{
		name = "Shot broadcast: near the start OR the impact, always the shooter; not the far, the dead and the middle",
		run = function(s)
			local B, V3 = s.broadcast, s.Vector3
			local path = { V3.new(0, 0, 0), V3.new(0, 0, -500), V3.new(0, 0, -1000) }
			local function who(candidates: { any }, radius: number, shooter: any): string
				return table.concat(B.recipients(candidates, path, radius, shooter), " ")
			end
			local all = {
				{ player = "shooter", position = V3.new(0, 0, 0) },
				{ player = "start", position = V3.new(100, 0, 0) },
				{ player = "startEdge", position = V3.new(0, 250, 0) },
				{ player = "startOut", position = V3.new(0, 250.5, 0) },
				{ player = "middle", position = V3.new(0, 0, -500) },
				{ player = "impact", position = V3.new(0, 0, -1200) },
				{ player = "far", position = V3.new(0, 0, -1300) },
				{ player = "dead", position = nil },
				{ player = "nan", position = V3.new(NAN, 0, 0) },
			}
			expect(who(all, 250, "shooter") == "shooter start startEdge impact", who(all, 250, "shooter"))
			expect(who(all, 0, "shooter") == "shooter", "radius 0: the shooter only")
			expect(
				who({ { player = "shooter" } }, 250, "shooter") == "shooter",
				"a shooter without a position"
			)
			expect(who({}, 250, "shooter") == "", "empty player list")
			expect(#B.recipients(all, {}, 250, "nobody") == 0, "empty path")
		end,
	},
	{
		name = "Shot broadcast: the radius is a finite number >= 0, else 250, which is also the config default",
		run = function(s)
			local B = s.broadcast
			expect(s.defaults.Bow.ShotBroadcastRadius == 250 and B.DEFAULT_RADIUS == 250, "default 250")
			expect(B.radius(0) == 0 and B.radius(80) == 80, "usable values")
			for _, bad in ipairs({ -1, NAN, math.huge, "80", true, {} } :: { any }) do
				expect(B.radius(bad) == 250, "unusable value of type " .. type(bad))
			end
			expect(B.radius(nil) == 250, "absent")
			local source = s.read("src/shared/SurvivorCore/systems/ShotBroadcast.luau")
			for _, needle in ipairs({ "require(", "game:", "game.", "script.", "orkspace", "Instance." }) do
				expect(string.find(source, needle, 1, true) == nil, "pure: no " .. needle)
			end
		end,
	},
	{
		name = "Bow shot in Combat: one accepted shot sends one BowShot per recipient, before the CombatResult",
		run = function(s)
			local V3 = s.Vector3
			local t = setup(s)
			local close, far = t.join(V3.new(50, 3, 0)), t.join(V3.new(0, 3, 900))
			local dead, gone = t.join(V3.new(20, 3, 0)), t.join(V3.new(20, 3, 0))
			dead.die()
			gone.player.Character = nil
			t.shoot()
			expect(receives(t, t.archer.player) == 1, "the shooter, once")
			expect(receives(t, close.player) == 1, "a near player, once")
			expect(receives(t, far.player) == 0, "not a far player")
			expect(
				receives(t, dead.player) == 0 and receives(t, gone.player) == 0,
				"nobody without a living body"
			)
			local fired = t.rec.fired
			expect(fired[#fired].name == "CombatResult", "the result is the last message")
			expect(#t.sent("CombatResult") == 1, "one result")
			expect(#t.rec.removed == 1, "one arrow spent")
			local payload, result = t.sent("BowShot")[1].payload, fired[#fired].payload
			expect(payload.path[1] == result.path[1], "starts where the arrow started")
			expect(payload.path[#payload.path] == result.path[#result.path], "ends where the arrow ended")
			near(payload.speed, 180, "full draw speed")
			expect(result.speed == payload.speed, "the result carries the speed too, for the arrival time")
			expect(
				result.hit == false and result.victim == nil and result.outcome == nil,
				"a miss names nobody"
			)
			expect(payload.player == nil and payload.shooter == nil and payload.ammo == nil, "names nobody")
			expect(s.path.validate(payload) ~= nil, "the client accepts it")
			-- Close to the impact only.
			local impact = result.path[#result.path]
			local watcher = t.join(impact + V3.new(0, 0, -200))
			expect(
				(watcher.player.Character.PrimaryPart.Position - payload.path[1]).Magnitude > 250,
				"far off"
			)
			t.shoot()
			expect(receives(t, watcher.player) == 1, "a player near the impact")
			expect(receives(t, t.archer.player) == 2 and receives(t, close.player) == 2, "second shot")
			t.rec.bowConfig.ShotBroadcastRadius = 10
			t.shoot()
			expect(receives(t, t.archer.player) == 3 and receives(t, close.player) == 2, "configured radius")
		end,
	},
	{
		name = "Bow shot in Combat: the sent speed is the flight speed; an empty server still answers the shooter",
		run = function(s)
			local t = setup(s)
			t.draw()
			t.rec.advance(-0.1) -- with the 0.2 of the release: half of the draw time
			t.release()
			near(t.sent("BowShot")[1].payload.speed, 180 * (0.3 + 0.7 * 0.5), "half draw")
			t.rec.players = {}
			t.shoot()
			expect(#t.sent("BowShot") == 1, "nobody to send to")
			expect(#t.sent("CombatResult") == 2, "the result still arrives")
		end,
	},
	{
		name = "Bow shot in Combat: the client's launch speed equals the server's for every draw and ammo speed",
		run = function(s)
			expect(s.path.MIN_DRAW_SCALE == s.defaults.Bow.MinDrawDamageMult, "same share at no draw")
			for _, ammoSpeed in ipairs({ 0, 0.5, 1.4 }) do
				for _, held in ipairs({ 0, 0.05, 0.1, 0.17, 0.2, 3 }) do
					local t = setup(s, nil, ammoSpeed)
					t.draw()
					t.rec.advance(held - 0.2) -- with the 0.2 of the release
					t.release()
					near(
						t.sent("BowShot")[1].payload.speed,
						s.path.launchSpeed(180, ammoSpeed, held, 0.2),
						`{held} s, ammo {ammoSpeed}`
					)
				end
			end
			expect(s.path.launchSpeed(nil, nil, 1, 1) == 0, "no speed")
		end,
	},
	{
		name = "Bow shot in Combat: every refused release sends no BowShot",
		run = function(s)
			local function silent(label: string, act: (t: any) -> ())
				local t = setup(s)
				act(t)
				expect(#t.sent("BowShot") == 0, label .. ": no BowShot")
				-- Positive control: the same archer can still shoot.
				t.rec.removeResult, t.rec.loaded = true, true
				t.rec.notOwned = {}
				t.rec.module.setAttackGate(nil)
				t.archer.hold(BOW)
				t.shoot()
				expect(#t.sent("BowShot") == 1, label .. ": control shot")
			end
			silent("no draw", function(t)
				t.release()
			end)
			silent("bad aim", function(t)
				t.draw()
				t.release(s.Vector3.new(NAN, 0, 0))
			end)
			silent("no ammo", function(t)
				t.rec.removeResult = false
				t.shoot()
				expect(t.sent("CombatResult")[1].payload.reason == "ammo", "refused for the ammo")
			end)
			silent("profile not loaded", function(t)
				t.rec.loaded = false
				t.shoot()
				expect(t.sent("CombatResult")[1].payload.reason == "unavailable", "refused by the load gate")
			end)
			silent("not owned", function(t)
				t.draw()
				t.rec.notOwned[BOW] = true
				t.release()
			end)
			silent("attack gate", function(t)
				t.draw()
				t.rec.module.setAttackGate(function()
					return false
				end)
				t.release()
			end)
			silent("unequipped", function(t)
				t.draw()
				t.archer.hold(nil)
				t.release()
			end)
			-- The cooldown, after an accepted shot.
			local t = setup(s)
			t.shoot()
			t.rec.handlers.BowDraw[1](t.archer.player)
			t.release()
			expect(#t.sent("BowShot") == 1 and #t.rec.removed == 1, "inside the cooldown: no second BowShot")
		end,
	},
	{
		name = "Bow shot in Combat: closed bow = no remote and nothing sent; open = created at the start, no handler",
		run = function(s)
			for _, options in ipairs({ {}, { bow = false }, { bow = "true" }, { bow = 1 } } :: { any }) do
				local t = setup(s, options)
				expect(table.find(t.rec.created, "BowShot") == nil, "no remote")
				t.rec.handlers.CombatSwing[1](t.archer.player)
				expect(#t.sent("BowShot") == 0, "nothing sent")
			end
			local t = setup(s)
			expect(table.find(t.rec.created, "BowShot") ~= nil, "created before any shot")
			local before = #t.rec.created
			t.shoot()
			expect(#t.rec.created == before, "the shot creates nothing")
			expect(t.rec.handlers.BowShot == nil, "no client to server handler")
		end,
	},
	{
		name = "Shot path: validate copies a good payload and refuses everything else",
		run = function(s)
			local P, V3 = s.path, s.Vector3
			local path = line(s, 48)
			local good = P.validate({ path = path, speed = 100, shooter = "x" })
			expect(good ~= nil and good.path ~= path and #good.path == 48, "a copy of the path")
			expect(good.speed == 100 and good.shooter == nil, "known fields only")
			local a, b = V3.new(0, 0, 0), V3.new(0, 0, -10)
			local bad: { [string]: any } = {
				number = 5,
				string = "path",
				empty = {},
				["path is no table"] = { path = "x", speed = 100 },
				["no point"] = { path = {}, speed = 100 },
				["one point"] = { path = { a }, speed = 100 },
				["too many points"] = { path = line(s, 49), speed = 100 },
				["keys instead of a list"] = { path = { x = a, y = b }, speed = 100 },
				["no speed"] = { path = { a, b } },
				["speed 0"] = { path = { a, b }, speed = 0 },
				["negative speed"] = { path = { a, b }, speed = -5 },
				["NaN speed"] = { path = { a, b }, speed = NAN },
				["infinite speed"] = { path = { a, b }, speed = math.huge },
				["text speed"] = { path = { a, b }, speed = "100" },
				["table point"] = { path = { a, { X = 0, Y = 0, Z = 0 } }, speed = 100 },
				["text point"] = { path = { a, "b" }, speed = 100 },
				["NaN point"] = { path = { a, V3.new(0, NAN, 0) }, speed = 100 },
				["infinite point"] = { path = { a, V3.new(math.huge, 0, 0) }, speed = 100 },
				["absurd point"] = { path = { a, V3.new(0, 0, -2e6) }, speed = 100 },
			}
			for label, payload in pairs(bad) do
				expect(P.validate(payload) == nil, label)
			end
			expect(P.validate(nil) == nil, "nil")
		end,
	},
	{
		name = "Shot path: start, middle, corner and end; the direction is the one of the current segment",
		run = function(s)
			local P, V3 = s.path, s.Vector3
			-- 30 studs along -Z, a repeated point, then 10 studs down: 40 studs at 80 studs/s = 0.5 s.
			local path = { V3.new(0, 10, 0), V3.new(0, 10, -30), V3.new(0, 10, -30), V3.new(0, 0, -30) }
			local position, direction, done = P.positionAt(path, 80, 0)
			expect(position == path[1] and done == false, "the first frame stands on the first point")
			nearPoint(direction, 0, 0, -1, "first direction")
			position, direction, done = P.positionAt(path, 80, 0.25)
			nearPoint(position, 0, 10, -20, "half time")
			nearPoint(direction, 0, 0, -1, "half time direction")
			expect(done == false, "still flying")
			position, direction, done = P.positionAt(path, 80, 0.4375)
			nearPoint(position, 0, 5, -30, "after the corner")
			nearPoint(direction, 0, -1, 0, "after the corner direction")
			for _, t in ipairs({ 0.5, 0.6, 1e9 }) do
				position, direction, done = P.positionAt(path, 80, t)
				expect(position == path[4] and done == true, `t {t}: on the last point`)
				nearPoint(direction, 0, -1, 0, "last direction")
			end
			position, direction, done = P.positionAt(path, 80, -1)
			expect(position == path[1] and done == false, "a negative time is the start")
		end,
	},
	{
		name = "Shot path: a flight longer than 1.5 s is shown in 1.5 s and still ends at the impact",
		run = function(s)
			local P, V3 = s.path, s.Vector3
			expect(P.FLIGHT_CAP == 1.5, "cap")
			local path = { V3.new(0, 0, 0), V3.new(0, 0, -300) }
			local position, direction, done = P.positionAt(path, 100, 0.75) -- really 3 s
			nearPoint(position, 0, 0, -150, "half of the cap = half of the path")
			expect(done == false, "flying")
			position, direction, done = P.positionAt(path, 100, 1.499)
			expect(done == false and position.Z < -299, "just before the cap")
			position, direction, done = P.positionAt(path, 100, 1.5)
			expect(done == true and position == path[2], "at the cap")
			nearPoint(direction, 0, 0, -1, "direction at the cap")
			position, direction, done = P.positionAt(path, 100, 0.5, 0.5)
			expect(done == true, "a given cap counts")
			for _, bad in ipairs({ 0, -1, NAN, math.huge, "1" } :: { any }) do
				position, direction, done = P.positionAt(path, 100, 0.75, bad)
				expect(done == false, "an unusable cap falls back to 1.5 s")
				nearPoint(position, 0, 0, -150, "fallback cap")
			end
		end,
	},
	{
		name = "Shot path: input it cannot use ends the shot at once, never NaN; distance to the nearest waypoint",
		run = function(s)
			local P, V3 = s.path, s.Vector3
			local a, b = V3.new(1, 2, 3), V3.new(1, 2, -7)
			local position, direction, done = P.positionAt({ a, a, a }, 100, 0)
			expect(position == a and direction == nil and done == true, "a path without length")
			for _, speed in ipairs({ 0, -1, NAN, math.huge, "x" } :: { any }) do
				position, direction, done = P.positionAt({ a, b }, speed, 0)
				expect(position == b and done == true, `speed {speed}`)
			end
			for _, t in ipairs({ NAN, math.huge, -math.huge, "x" } :: { any }) do
				position, direction, done = P.positionAt({ a, b }, 100, t)
				expect(position == b and done == true, `time {t}`)
			end
			position, direction, done = P.positionAt({ a, V3.new(NAN, 0, 0) }, 100, 0)
			expect(direction == nil and done == true, "a NaN point")
			position, direction, done = P.positionAt({}, 100, 0)
			expect(direction == nil and done == true, "an empty path")
			near(P.nearestDistance({ a, b }, V3.new(1, 2, -10)), 3, "nearest waypoint")
			expect(P.nearestDistance({}, a) == math.huge, "no waypoint")
			-- Every frame of a bent path is finite and never goes back.
			local path = {}
			for index = 1, 48 do
				path[index] = V3.new(index * 7.3, 30 - (index - 20) ^ 2 / 15, math.sin(index))
			end
			local lastX = -math.huge
			for frame = 0, 100 do
				position, direction = P.positionAt(path, 260, frame * 1.5 / 100)
				expect(position.X >= lastX and position.Y == position.Y, `frame {frame}`)
				near(direction.Magnitude, 1, `frame {frame}: unit direction`)
				lastX = position.X
			end
		end,
	},
}

return cases
