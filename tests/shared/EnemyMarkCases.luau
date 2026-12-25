--!strict
-- Tests for enemy marks (#345): rules in NavigationParty (fake clock, fake probe), the real EnemyMarkProbe on
-- fake Instances, badge layout and source guards. Subject: the navigation subject (party, markProbe, read).
type Case = { name: string, run: (any) -> () }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- A probe that accepts everything unless told otherwise; counts the sight checks.
local function fakeProbe(overrides: any?): any
	local o = overrides or {}
	local probe = { rays = 0 }
	return setmetatable({
		classify = function(target: any): string
			return if o.kind then o.kind else (if target.dead then "dead" else "ok")
		end,
		distance = function(): number?
			if o.noCharacter then
				return nil
			end
			return o.distance or 50
		end,
		visible = function(): boolean
			probe.rays += 1
			return not o.hidden
		end,
	}, { __index = probe })
end

local function party(s: any, options: any?): any
	local state = s.party.new(options)
	s.party.join(state, "a", 1)
	s.party.join(state, "a", 2)
	return state
end

local function alive(target: any): boolean
	return not target.dead and not target.gone
end

-- ===== fake Instances for EnemyMarkProbe =====
local function vec(x: number, y: number, z: number): any
	return setmetatable({ x = x, y = y, z = z }, {
		__sub = function(a: any, b: any): any
			local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
			return { Magnitude = math.sqrt(dx * dx + dy * dy + dz * dz) }
		end,
	})
end

local function part(position: any): any
	return {
		Position = position,
		IsA = function(_, class: string): boolean
			return class == "BasePart"
		end,
	}
end

local function body(parent: any, position: any, health: number): any
	local children: any = { HumanoidRootPart = part(position), Head = part(position) }
	local model: any = { Parent = parent, children = children, attributes = {}, class = "Model" }
	model.humanoid = { Health = health }
	function model.IsA(self: any, class: string): boolean
		return self.class == class
	end
	function model.FindFirstChild(self: any, name: string): any
		return self.children[name]
	end
	function model.FindFirstChildOfClass(self: any, class: string): any
		return if class == "Humanoid" then self.humanoid else nil
	end
	function model.GetAttribute(self: any, name: string): any
		return self.attributes[name]
	end
	return model
end

local function world(blocked: ((any, any, any) -> boolean)?): any
	local folder = {}
	local me, friend = body({}, vec(0, 0, 0), 100), body({}, vec(5, 0, 0), 100)
	local deps = {
		isInstance = function(value: any): boolean
			return type(value) == "table" and value.class ~= nil
		end,
		enemies = function(): any
			return folder
		end,
		characters = function(): any
			return { me, friend }
		end,
		blocked = blocked or function(): boolean
			return false
		end,
	}
	return { folder = folder, me = me, friend = friend, deps = deps }
end

-- Parts along +X as { x, CanCollide, Transparency }; a cast hits the nearest part that is not excluded.
local function spec(x: number, collide: boolean, transparency: number): any
	return { x :: any, collide, transparency }
end

local function line(s: any, specs: { any }): (any, { number })
	local parts = {}
	for _, entry in ipairs(specs) do
		table.insert(parts, {
			x = entry[1],
			CanCollide = entry[2],
			Transparency = entry[3],
			IsA = function(_, class: string): boolean
				return class == "BasePart"
			end,
		})
	end
	local count = { 0 }
	local function cast(origin: any, direction: any, excluded: { any }): any
		count[1] += 1
		local best: any = nil
		for _, p in ipairs(parts) do
			local inside = p.x > origin.X and p.x <= origin.X + direction.X
			if inside and not table.find(excluded, p) and (best == nil or p.x < best.x) then
				best = p
			end
		end
		return if best then { Instance = best, Position = s.v3.new(best.x, 0, 0) } else nil
	end
	return cast, count
end

local cases: { Case } = {
	{
		name = "sight ray: a harvested node (many invisible parts) and an invisible enemy part do not block",
		run = function(s)
			local specs: { any } = {}
			for index = 1, 10 do
				table.insert(specs, spec(index, false, 1))
			end
			table.insert(specs, spec(12, false, 0.95)) -- a part of an enemy rig
			local cast = line(s, specs)
			local from, to = s.v3.new(0, 0, 0), s.v3.new(20, 0, 0)
			assert(s.sight.clear(cast, from, to, {}), "clear through 11 invisible parts")
			local ignore = {}
			assert(s.sight.clear(cast, from, to, ignore) and #ignore == 0, "the ignore list is not changed")
		end,
	},
	{
		name = "sight ray: solid, visible or colliding parts block, also a wall right behind an invisible part",
		run = function(s)
			local from, to = s.v3.new(0, 0, 0), s.v3.new(20, 0, 0)
			local function clear(specs: { any }): boolean
				return s.sight.clear((line(s, specs)), from, to, {})
			end
			assert(not clear({ spec(5, true, 0) }), "wall")
			assert(not clear({ spec(5, false, 0.5) }), "visible part without collision")
			assert(not clear({ spec(5, true, 1) }), "invisible but colliding")
			assert(
				not clear({ spec(5, false, 1), spec(5.05, true, 0) }),
				"wall right behind an invisible part"
			)
			assert(
				not clear({ spec(5, false, 1), spec(6, false, 1), spec(6.05, true, 0) }),
				"wall behind two"
			)
			assert(clear({ spec(19.95, false, 1) }), "an invisible part at the very end: 0.1 or less remains")
			assert(
				not clear({ spec(19.5, false, 1), spec(20, true, 0) }),
				"wall at the target is still found"
			)
		end,
	},
	{
		name = "sight ray: at most 16 casts, then fail closed",
		run = function(s)
			local specs: { any } = {}
			for index = 1, 40 do
				table.insert(specs, spec(index, false, 1))
			end
			local cast, count = line(s, specs)
			assert(not s.sight.clear(cast, s.v3.new(0, 0, 0), s.v3.new(100, 0, 0), {}), "too many parts")
			assert(count[1] == 16, "bounded at 16 casts, got " .. count[1])
			local few: { any } = {}
			for index = 1, 15 do
				table.insert(few, spec(index, false, 1))
			end
			assert(s.sight.clear((line(s, few)), s.v3.new(0, 0, 0), s.v3.new(100, 0, 0), {}), "15 parts pass")
			local noPosition = function(): any
				return {
					Instance = {
						IsA = function(): boolean
							return true
						end,
						CanCollide = false,
						Transparency = 1,
					},
				}
			end
			assert(not s.sight.clear(noPosition, s.v3.new(0, 0, 0), s.v3.new(5, 0, 0), {}), "no position")
		end,
	},
	{
		name = "sight ray guard: server probe and both client rays use the shared helper",
		run = function(s)
			local server = s.read("src/server/NavigationPartyServer.server.luau")
			assert(has(server, "SightRay.clear("), "server ray")
			assert(not has(server, "workspace:Raycast(from, to - from"), "no plain server ray")
			local badges = s.read("src/client/EnemyMarkBadges.luau")
			local _, uses = string.gsub(badges, "deps%.SightRay%.clear%(", "")
			assert(uses == 2, "both client rays, got " .. uses)
			local _, casts = string.gsub(badges, "workspace:Raycast%(", "")
			assert(casts == 2, "no further plain ray")
			assert(has(badges, "table.insert(ignore, enemies)"), "second ray ignores the enemies")
			local aim = string.find(badges, "aimed = model", 1, true)
			assert(
				aim ~= nil and aim < (string.find(badges, "return hit\n", 1, true) or 0),
				"enemy check before see-through"
			)
			assert(
				has(server, "Enemies") and has(s.read("src/server/EnemyMarkProbe.luau"), "deps.enemies()"),
				"enemies ignored"
			)
			assert(has(s.read("src/client/EldoriaNavigation.client.luau"), "SightRay = require("), "injected")
		end,
	},
	{
		name = "enemy mark: a member's mark reaches the party snapshot with slot and race",
		run = function(s)
			local P, st, orc = s.party, party(s), {}
			local partyId, why = P.mark(st, 2, orc, "Elf", fakeProbe(), 0)
			assert(partyId == "a" and why == nil, "accepted")
			local marks = P.marksOf(st, "a")
			assert(
				#marks == 1 and marks[1].slot == 2 and marks[1].enemy == orc and marks[1].race == "Elf",
				"entry"
			)
			assert(P.isMarked(st, orc) and not P.isMarked(st, {}), "marked")
			P.mark(st, 1, orc, 5, fakeProbe(), 0)
			assert(P.marksOf(st, "a")[1].race == nil, "a race that is no string is dropped")
			assert(#P.marksOf(st, "b") == 0, "other parties see nothing")
		end,
	},
	{
		name = "enemy mark: rejects leave no mark (non-member, not an enemy, dead, range, NaN, no character, unseen)",
		run = function(s)
			local P = s.party
			local function rejected(userId: number, target: any, overrides: any?, reason: string)
				local st = party(s)
				local probe = fakeProbe(overrides)
				local partyId, why = P.mark(st, userId, target, "Orc", probe, 0)
				assert(partyId == nil and why == reason, reason .. " expected, got " .. tostring(why))
				assert(next(st.marks) == nil, "no mark after " .. reason)
				assert(probe.rays == (if reason == "unseen" then 1 else 0), "the ray runs last")
			end
			rejected(9, {}, nil, "no_party")
			rejected(1, nil, nil, "not_enemy")
			rejected(1, {}, { kind = "not_enemy" }, "not_enemy")
			rejected(1, { dead = true }, nil, "dead")
			rejected(1, {}, { distance = 120.1 }, "out_of_range")
			rejected(1, {}, { distance = 0 / 0 }, "out_of_range")
			rejected(1, {}, { noCharacter = true }, "out_of_range")
			rejected(1, {}, { hidden = true }, "unseen")
			local st = party(s)
			assert(P.mark(st, 1, {}, nil, fakeProbe({ distance = 120 }), 0) == "a", "the range itself counts")
		end,
	},
	{
		name = "enemy mark: own rate limit, not shared with waypoint pings; a rejected mark counts",
		run = function(s)
			local P, st = s.party, party(s)
			local extents = { minX = -10, maxX = 10, minZ = -10, maxZ = 10 }
			local first, second = {}, {}
			assert(P.ping(st, 1, 0, 0, extents, s.math.validateWaypoint, 10) ~= nil, "ping")
			assert(P.mark(st, 1, first, nil, fakeProbe({ hidden = true }), 10) == nil, "unseen")
			local partyId, why = P.mark(st, 1, first, nil, fakeProbe(), 10.4)
			assert(partyId == nil and why == "rate_limited", "the rejected one counted")
			assert(P.mark(st, 1, first, nil, fakeProbe(), 10.5) == "a", "after the interval, ping or not")
			partyId, why = P.mark(st, 1, second, nil, fakeProbe(), 10.6)
			assert(why == "rate_limited" and P.marksOf(st, "a")[1].enemy == first, "no extra mark")
			assert(P.mark(st, 2, second, nil, fakeProbe(), 10.6) == "a", "per player")
			assert(P.clear(st, 1, 12) ~= nil, "marks do not use up the ping interval")
		end,
	},
	{
		name = "enemy mark: the same enemy again removes it, another one replaces it, several players share one",
		run = function(s)
			local P, st, orc, troll = s.party, party(s), {}, {}
			P.mark(st, 1, orc, "Human", fakeProbe(), 0)
			P.mark(st, 2, orc, "Dwarf", fakeProbe(), 0)
			local group = P.groupMarks(P.marksOf(st, "a"))[orc]
			assert(#group == 2 and group[1].slot == 1 and group[2].slot == 2, "both, in slot order")
			P.mark(st, 1, troll, "Human", fakeProbe(), 1)
			local marks = P.marksOf(st, "a")
			assert(#marks == 2 and marks[1].enemy == troll and marks[2].enemy == orc, "one per player")
			assert(P.mark(st, 1, troll, nil, fakeProbe({ hidden = true }), 2) == "a", "removable unseen")
			assert(not P.isMarked(st, troll) and P.isMarked(st, orc), "only the own one")
		end,
	},
	{
		name = "enemy mark: a partner's attack keeps it; death and despawn end it for everybody",
		run = function(s)
			local P, st = s.party, party(s)
			local orc: any, troll: any = { health = 100 }, {}
			P.mark(st, 1, orc, nil, fakeProbe(), 0)
			P.mark(st, 2, troll, nil, fakeProbe(), 0)
			orc.health = 10 -- the partner hits it
			assert(#P.pruneMarks(st, alive, 5) == 0 and P.isMarked(st, orc), "stays")
			assert(P.marksOf(st, "a")[1].slot == 1, "and the partner has not marked it")
			orc.dead = true
			local changed = P.pruneMarks(st, alive, 6)
			assert(#changed == 1 and changed[1] == "a" and not P.isMarked(st, orc), "dead")
			assert(P.isMarked(st, troll), "the other one stays")
			troll.gone = true
			assert(#P.pruneMarks(st, alive, 7) == 1 and next(st.marks) == nil, "despawned, nothing left")
			assert(#P.marksOf(st, "a") == 0, "the snapshot is empty, not nil")
		end,
	},
	{
		name = "enemy mark: leaving or changing the party ends it; the safety cap is the only expiry",
		run = function(s)
			local P, st, orc = s.party, party(s, { markLifetime = 600 }), {}
			P.mark(st, 1, orc, nil, fakeProbe(), 0)
			P.mark(st, 2, orc, nil, fakeProbe(), 0)
			P.leave(st, 1)
			assert(#P.marksOf(st, "a") == 1 and st.lastMark[1] == nil, "leave")
			P.join(st, "b", 2)
			assert(next(st.marks) == nil, "party change")
			P.mark(st, 2, orc, nil, fakeProbe(), 10)
			assert(#P.pruneMarks(st, alive, 609) == 0, "still there after ten minutes minus a second")
			assert(P.pruneMarks(st, alive, 610)[1] == "b" and next(st.marks) == nil, "cap")
		end,
	},
	{
		name = "enemy mark probe: only living direct children of the enemies folder",
		run = function(s)
			local w = world()
			local classify = s.markProbe.classify
			local orc = body(w.folder, vec(10, 0, 0), 50)
			assert(classify(w.deps, orc) == "ok", "living enemy")
			for _, bad in ipairs({ 5, "orc", true, {}, w.friend, body(orc, vec(0, 0, 0), 50) } :: { any }) do
				assert(classify(w.deps, bad) == "not_enemy", "rejects " .. tostring(bad))
			end
			local folderPart = body(w.folder, vec(0, 0, 0), 50)
			folderPart.class = "Part"
			assert(classify(w.deps, folderPart) == "not_enemy", "no model")
			orc.humanoid.Health = 0
			assert(classify(w.deps, orc) == "dead", "health 0")
			orc.humanoid.Health = 50
			orc.attributes.Dead = true
			assert(classify(w.deps, orc) == "dead", "Dead attribute")
			orc.attributes.Dead = nil
			orc.children.HumanoidRootPart = nil
			assert(classify(w.deps, orc) == "not_enemy", "no body")
			w.deps.enemies = function(): any
				return nil
			end
			assert(classify(w.deps, body(nil, vec(0, 0, 0), 50)) == "not_enemy", "no folder")
		end,
	},
	{
		name = "enemy mark probe: distance from a living character, sight ignores characters and enemies",
		run = function(s)
			local ignored: any = nil
			local wall = "none"
			local w = world(function(_from: any, to: any, ignore: any): boolean
				ignored = ignore
				return wall == "high" or (wall == "low" and to.y < 3)
			end)
			local orc = body(w.folder, vec(30, 0, 40), 50)
			orc.children.Head = part(vec(30, 5, 40))
			local probe = s.markProbe.new(w.deps, w.me)
			assert(probe.distance(orc) == 50, "distance")
			assert(probe.visible(orc), "free sight")
			assert(
				table.find(ignored, w.me) and table.find(ignored, w.friend) and table.find(ignored, w.folder),
				"characters and enemies are no obstacle"
			)
			wall = "low"
			assert(probe.visible(orc), "the head looks over a low wall")
			wall = "high"
			assert(not probe.visible(orc), "wall")
			w.me.humanoid.Health = 0
			assert(s.markProbe.new(w.deps, w.me).distance(orc) == nil, "a dead player marks nothing")
			assert(s.markProbe.new(w.deps, nil).distance(orc) == nil, "no character")
			local st = party(s)
			local _, why = s.party.mark(st, 1, orc, nil, s.markProbe.new(w.deps, w.friend), 0)
			assert(why == "unseen", "rules and probe fit together")
		end,
	},
	{
		name = "enemy mark: aim tolerance takes the nearest enemies inside the radius only",
		run = function(s)
			local near = s.party.nearAim({
				{ target = "far", x = 141, y = 100 },
				{ target = "second", x = 100, y = 130 },
				{ target = "first", x = 110, y = 100 },
			}, 100, 100, 40)
			assert(#near == 2 and near[1] == "first" and near[2] == "second", "sorted, limited")
		end,
	},
	{
		name = "enemy mark: badges sit side by side without overlap, bottom edge on the anchor",
		run = function(s)
			local P = s.party
			for count = 1, 4 do
				local layout = P.badgeLayout(count)
				assert(#layout.centers == count, "one place per player")
				for index = 2, count do
					local step = layout.centers[index] - layout.centers[index - 1]
					assert(step >= P.BADGE_SIZE + 6, "rings of 3 pixels do not overlap")
				end
				assert(layout.centers[count] + P.BADGE_SIZE / 2 + 3 <= layout.width, "inside the row")
				assert(layout.sizeOffsetY == 0.5, "bottom edge on the point")
			end
		end,
	},
	{
		name = "enemy mark: badge anchor sits 0.5 stud over humanoid, troll and quadruped tops",
		run = function(s)
			local P = s.party
			assert(P.NAMEPLATE_HEIGHT == nil, "nameplate lift removed")
			assert(math.abs(P.badgeOffsetY(2, 1.5, 1, 4) - 2.5) < 1e-9, "humanoid: head top 2")
			assert(math.abs(P.badgeOffsetY(4, 3.5, 2, 7) - 5) < 1e-9, "troll: head top 4.5")
			assert(math.abs(P.badgeOffsetY(2, 0.5, 1, 3) - 1.5) < 1e-9, "quadruped: root top wins")
		end,
	},
	{
		name = "enemy mark: badge anchor without Head, without bar and clamped under the bar",
		run = function(s)
			local P = s.party
			assert(math.abs(P.badgeOffsetY(2, nil, nil, nil) - 1.5) < 1e-9, "headless, no bar: default 4")
			assert(
				math.abs(P.badgeOffsetY(3, nil, nil, 6) - 3) < 1e-9,
				"headless: bar minus 2 minus half root"
			)
			assert(math.abs(P.badgeOffsetY(2, 5, 2, 5) - 3.6) < 1e-9, "clamped to bar - 1.4")
			assert(math.abs(P.badgeOffsetY(2, 5, 2, nil) - 6.5) < 1e-9, "no bar: no clamp")
			local badges = s.read("src/client/EnemyMarkBadges.luau")
			assert(has(badges, "NavigationParty.badgeOffsetY("), "client uses the function")
			assert(has(badges, "Vector3.new(0, height, 0)"), "one fixed anchor")
			assert(has(badges, '"head" else "nohead"'), "a streamed-in Head redraws")
		end,
	},
	{
		name = "enemy mark: row goes beside the health bar when it would cover it, with hysteresis",
		run = function(s)
			local P = s.party
			-- fov 70, viewport 1000, depth 10: pxPerStud = 1000 / (2 * 10 * tan(35 deg)) = 71.4
			local bar = { y = 4, w = 90, h = 12 }
			-- limit = 28 + 6 + 2 = 36 px = 0.504 studs; release at 42 px = 0.588 studs
			assert(P.badgeBeside(false, 10, 70, 1000, 2.5, 28, bar) == false, "far under the bar: low")
			assert(P.badgeBeside(false, 10, 70, 1000, 3.6, 28, bar) == true, "0.4 stud gap: beside")
			assert(
				P.badgeBeside(true, 10, 70, 1000, 3.5, 28, bar) == true,
				"0.5 stud, inside the band: stays"
			)
			assert(P.badgeBeside(false, 10, 70, 1000, 3.5, 28, bar) == true, "0.5 stud: beside")
			assert(P.badgeBeside(false, 10, 70, 1000, 3.46, 28, bar) == false, "0.54 stud: not yet beside")
			assert(P.badgeBeside(true, 10, 70, 1000, 3.46, 28, bar) == true, "0.54 stud: held by hysteresis")
			assert(P.badgeBeside(true, 10, 70, 1000, 3.3, 28, bar) == false, "0.7 stud: back low")
			-- near the enemy the same studs are many pixels: low; far away they are few: beside
			assert(P.badgeBeside(false, 2, 70, 1000, 2.5, 28, bar) == false, "near: low")
			assert(P.badgeBeside(false, 60, 70, 1000, 2.5, 28, bar) == true, "far: beside")
			local boss = { y = 6, w = 140, h = 14 }
			assert(P.badgeBeside(false, 10, 70, 1000, 5.5, 28, boss) == true, "boss: limit 37 px")
			assert(P.badgeBeside(false, 10, 70, 1000, 5.45, 28, boss) == false, "boss: 39 px, still low")
		end,
	},
	{
		name = "enemy mark: no bar, hidden bar and depth <= 0 keep or restore the low spot",
		run = function(s)
			local P = s.party
			local bar = { y = 4, w = 90, h = 12 }
			assert(P.badgeBeside(true, 10, 70, 1000, 3.6, 28, nil) == false, "no visible bar: low")
			assert(P.badgeBeside(true, 0, 70, 1000, 2.5, 28, bar) == true, "depth 0 keeps beside")
			assert(P.badgeBeside(false, -5, 70, 1000, 3.6, 28, bar) == false, "negative depth keeps low")
			assert(P.barVisible(true, 50, 60) == true, "within MaxDistance")
			assert(P.barVisible(true, 60, 60) == true, "exactly MaxDistance")
			assert(P.barVisible(true, 61, 60) == false, "beyond MaxDistance")
			assert(P.barVisible(false, 10, 60) == false, "disabled bar")
			local x, y, sy = P.badgeBesideSpot(4, 90, 100)
			assert(x == 4 and sy == 0 and math.abs(y - 1.01) < 1e-9, "player bar: 0.5 + 51/100")
			local _, bossX = P.badgeBesideSpot(6, 140, 100)
			assert(math.abs(bossX - 1.26) < 1e-9, "boss bar: 0.5 + 76/100")
			local badges = s.read("src/client/EnemyMarkBadges.luau")
			assert(has(badges, "NavigationParty.badgeBeside("), "client uses the rule")
			assert(has(badges, "NavigationParty.barVisible("), "client checks bar visibility")
			assert(has(badges, "task.wait(0.1)"), "10 Hz")
			assert(has(badges, "next(shown) ~= nil"), "loop only while marks exist")
			assert(has(badges, "loopRunning = false\n\t\tself.render(nil)"), "destroy stops the loop")
		end,
	},
	{
		name = "enemy mark guards: middle mouse intent, server rules, snapshots in the loop, badges outside build",
		run = function(s)
			local client = s.read("src/client/EldoriaNavigation.client.luau")
			assert(has(client, "KeyCode.MouseMiddleButton"), "middle mouse")
			assert(has(client, "if mapView.isOpen() or pingRemote == nil"), "ignored on the open map")
			assert(has(client, '{ kind = "mark", enemy = enemy }'), "intent only")
			local created = string.find(client, "EnemyMarkBadges.create(", 1, true)
			local build = string.find(client, "local function build()", 1, true)
			assert(created ~= nil and build ~= nil and created < build, "badges survive a mode change")
			local server = s.read("src/server/NavigationPartyServer.server.luau")
			assert(has(server, "NavigationParty.mark("), "pure rules decide")
			assert(has(server, "markRange = config.markRangeStuds"), "range from the config")
			assert(has(server, "markInterval = config.markIntervalSeconds"), "rate from the config")
			assert(has(server, "markLifetime = config.markLifetimeSeconds"), "cap from the config")
			assert(has(server, "sendTeam(partyId)\n\t\t\t\tsendMarks(partyId)"), "resent in the 1 Hz loop")
			assert(has(server, 'GetAttributeChangedSignal("Dead")'), "death is seen at once")
		end,
	},
}

return cases
