--!strict
-- The enemy mind (ADR 0026): senses, decisions, tactics, groups and way finding, the real modules in a small fake
-- world (EnemyWorld). Subject: { brain, tree, geometry, moves, personalities, senses, utility, squad, navigator,
-- knockback, world = (options) -> EnemyWorld, templates, bosses, read }. The Roblox side (EnemyHost) is only guarded as source text.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function dist(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function camp(radius: number?, extra: any?): any
	local post: any = { x = 0, y = 0, z = 0, radius = radius or 90, duty = "wander", loop = true }
	for key, value in pairs(extra or {}) do
		post[key] = value
	end
	return post
end

-- Three bandits around the middle, one camp.
local function bandits(world: any, count: number?): { any }
	local out = {}
	for index = 1, count or 3 do
		table.insert(
			out,
			world.enemy(
				"Bandit",
				index * 6 - 12,
				index * 5 - 10,
				{ group = "camp", post = camp(), sight = 45 }
			)
		)
	end
	return out
end

local SENSES = { fov = 120, near = 8, hearing = 24, memory = 5, reaction = 0.5 }

local function eye(): any
	return { x = 0, z = 0, lookX = 1, lookZ = 0 }
end

local function sighting(x: number, z: number, visible: boolean, speed: number?): any
	return { id = "p", x = x, y = 0, z = z, visible = visible, speed = speed or 0 }
end

-- A rock without a way up, and the way around it.
local BLOCK = { minX = -5, maxX = 5, minZ = -5, maxZ = 5, y = 10 }

local function aroundBlock(from: any, to: any): { any }
	local corners = {
		{ x = 7, y = 0, z = 7 },
		{ x = -7, y = 0, z = 7 },
		{ x = -7, y = 0, z = -7 },
		{ x = 7, y = 0, z = -7 },
	}
	local function free(a: any, b: any): boolean
		for index = 0, 40 do
			local x, z = a.x + (b.x - a.x) * index / 40, a.z + (b.z - a.z) * index / 40
			if math.abs(x) <= 5 and math.abs(z) <= 5 then
				return false
			end
		end
		return true
	end
	-- Corner by corner, one way round or the other; the shorter one wins.
	local best, bestLength = { to }, math.huge
	for first = 1, 4 do
		for _, turn in ipairs({ 1, -1 }) do
			local points, at, length = {}, from, 0
			for count = 0, 3 do
				local corner = corners[(first - 1 + count * turn) % 4 + 1]
				if not free(at, corner) then
					break
				end
				length += dist(at, corner)
				table.insert(points, corner)
				at = corner
				if free(at, to) then
					length += dist(at, to)
					if length < bestLength then
						best, bestLength = table.clone(points), length
						table.insert(best, to)
					end
					break
				end
			end
		end
	end
	return best
end

-- The rock, and a wall beside it that hides whoever stands behind it from somebody on the rock.
local WALL = { minX = 6, maxX = 7, minZ = -14, maxZ = 1.5 }

local function coverOptions(seed: number): any
	return { seed = seed * 41, block = BLOCK, walls = { WALL }, path = aroundBlock, pathSeconds = 0.2 }
end

local function wallBetween(a: any, b: any): boolean
	for index = 0, 40 do
		local x, z = a.x + (b.x - a.x) * index / 40, a.z + (b.z - a.z) * index / 40
		if x >= WALL.minX and x <= WALL.maxX and z >= WALL.minZ and z <= WALL.maxZ then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "behaviour tree: sequences resume, guards interrupt, halt runs once, waits use the board's clock",
		run = function(s)
			local T = s.tree
			local log = {}
			local work = T.action({
				enter = function()
					table.insert(log, "enter")
				end,
				tick = function(board)
					return if board.now >= 5 then "success" else "running"
				end,
				halt = function()
					table.insert(log, "halt")
				end,
			})
			local tree = T.guard(
				function(board)
					return board.open
				end,
				T.sequence({
					T.wait(function()
						return 2
					end),
					work,
				})
			)
			local board = { now = 0, open = true }
			local context = T.start(tree, board)
			expect(T.tick(context) == "running" and #log == 0, "waits first")
			board.now = 2
			expect(T.tick(context) == "running" and #log == 1, "the wait is over")
			expect(T.tick(context) == "running" and #log == 1, "entered once")
			board.open = false
			expect(T.tick(context) == "failure" and log[2] == "halt", "guard interrupts")
			T.stop(context)
			expect(#log == 2, "halted once")
			board.open, board.now = true, 10
			T.tick(context)
			board.now = 12
			expect(T.tick(context) == "success", "starts from the beginning again")
		end,
	},
	{
		name = "fairness: every blow is announced and leaves the enemy open; the pick follows distance and chance",
		run = function(s)
			local M = s.moves
			for id, move in pairs(M.byId) do
				expect(move.id == id)
				-- A move without its own wind-up uses EnemyAttackProfiles, whose own test demands at least 0.25 s.
				expect(move.windup == nil or move.windup >= M.MIN_WARNING, id .. " wind-up")
				expect(move.recover >= M.MIN_RECOVER, id .. " recover")
				expect(move.damage > 0 and move.damage <= 1.5, id .. " damage")
				if move.damage > 1 then
					expect(
						(move.windup or 0) + (move.tell or 0) >= 0.75,
						id .. ": strong blows are slow ones"
					)
				end
			end
			expect(M.pick({ charge = 1 }, 4, 0.5) == nil, "too near for a charge")
			expect(M.pick({ charge = 1, quick = 1 }, 15, 0.9).id == "charge")
			expect(M.pick({ quick = 1, strike = 3 }, 3, 0).id == "quick")
			expect(M.pick({ quick = 1, strike = 3 }, 3, 0.9).id == "strike")
		end,
	},
	{
		name = "personalities: every enemy type and boss has a valid one, and no two of the realm are alike",
		run = function(s)
			local P = s.personalities
			local realm = {}
			local function check(name: string, p: any)
				for drive, value in pairs(p.drives) do
					expect(value >= 0 and value <= 1, name .. " " .. drive)
				end
				expect(
					p.senses.fov > 0 and p.senses.fov <= 360 and p.senses.reaction >= 0.3,
					name .. " senses"
				)
				expect(p.combo >= 0 and p.combo < 1 and p.flees >= 0 and p.flees < 1, name)
				expect(#p.duties > 0, name .. " duties")
				for _, duty in ipairs(p.duties) do
					expect(duty == "wander" or duty == "sentry" or duty == "patrol", name .. " " .. duty)
				end
				local near = false
				for move in pairs(p.moves) do
					expect(s.moves.byId[move], name .. ": unknown move " .. move)
					near = near or s.moves.byId[move].from == 0
				end
				expect(near, name .. " can hit somebody next to it")
			end
			for _, template in ipairs(s.templates) do
				expect(P.byTemplate[template], "no personality for " .. template)
				check(template, P.get(template))
			end
			for name in pairs(s.bosses) do
				local boss = P.byBoss[name]
				expect(boss and boss.boss and #boss.phases >= 2, "boss " .. name)
				local below = 1
				for index, phase in ipairs(boss.phases) do
					expect(phase.below < below, name .. ": phases in falling order")
					below = phase.below
					check(name .. index, P.inPhase(boss, index))
				end
				expect(P.get("Goblin", name) == boss, "by boss name first")
			end
			for _, template in ipairs({
				"Bandit",
				"Goblin",
				"Kobold",
				"Wolf",
				"WildBoar",
				"Skeleton",
				"GiantRat",
				"OrcRaider",
				"DwarfOutlaw",
				"ElfRogue",
				"Zombie",
				"SkeletonArcher",
				"OrcShaman",
				"ShadowCultist",
				"Necromancer",
				"AxeKnight",
			}) do
				local d = P.get(template).drives
				local key = string.format(
					"%g %g %g %g %g",
					d.aggression,
					d.patience,
					d.caution,
					d.courage,
					d.teamwork
				)
				expect(realm[key] == nil, template .. " is like " .. tostring(realm[key]))
				realm[key] = template
			end
			expect(P.get("Nobody") == P.default)
			local base = P.byBoss["Bandit Captain"]
			expect(P.inPhase(base, 0) == base and P.inPhase(base, 1).moves ~= base.moves)
			expect(base.drives.aggression == 0.65, "phases do not change the original")
		end,
	},
	{
		name = "senses: needs time to be sure, sees only ahead, hears runners, is quicker up close",
		run = function(s)
			local S = s.senses
			local function secondsToKnow(x: number, z: number, speed: number?, visible: boolean?): number?
				local beliefs: { [any]: any } = {}
				for step = 1, 40 do
					local seen = sighting(x, z, visible ~= false, speed)
					if #S.update(beliefs, SENSES, 45, eye(), { seen }, step * 0.1, 0.1, false) > 0 then
						return step * 0.1
					end
				end
				return nil
			end
			local near, far = secondsToKnow(12, 0), secondsToKnow(44, 0)
			expect(near and far and near < far and near >= 0.3, "reaction by distance")
			expect(secondsToKnow(-20, 0) == nil, "standing behind it")
			expect(secondsToKnow(-6, 0) ~= nil, "right behind it")
			expect(secondsToKnow(50, 0) == nil, "beyond its sight")
			expect(secondsToKnow(20, 0, 25, false) == nil, "a noise alone is never sure")
			local beliefs: { [any]: any } = {}
			for step = 1, 10 do
				S.update(beliefs, SENSES, 45, eye(), { sighting(-20, 0, true, 24) }, step * 0.1, 0.1, false)
			end
			expect(beliefs.p and beliefs.p.sure >= S.SUSPICIOUS, "but it makes suspicious")
			expect(S.loudness(8) == 0 and S.loudness(24) == 1, "sneaking is silent, sprinting is loud")
		end,
	},
	{
		name = "senses: from behind a sprinter is noticed much farther away than a walker, by every enemy that hears",
		run = function(s)
			-- Comes from far behind at this speed (decisions every 0.2 s); the distance at which it gets suspicious.
			local function noticedAt(personality: any, speed: number): number
				local beliefs: { [any]: any } = {}
				local x = -80
				for step = 1, 200 do
					x += speed * 0.2
					local seen = sighting(x, 0, true, speed)
					s.senses.update(beliefs, personality.senses, 45, eye(), { seen }, step * 0.2, 0.2, false)
					if beliefs.p and beliefs.p.sure >= s.senses.SUSPICIOUS then
						return -x
					end
				end
				return 0
			end
			local bandit = s.personalities.byTemplate.Bandit
			local walking, sprinting = noticedAt(bandit, 16), noticedAt(bandit, 24)
			expect(walking <= bandit.senses.near + 5, "walking: " .. walking)
			expect(sprinting >= bandit.senses.hearing - 5, "sprinting: " .. sprinting)
			expect(sprinting >= walking * 1.8, "clearly apart")
			expect(noticedAt(bandit, 8) <= bandit.senses.near, "sneaking")
			for name, personality in pairs(s.personalities.byTemplate) do
				if personality.senses.hearing >= 1.8 * personality.senses.near then
					expect(noticedAt(personality, 24) > noticedAt(personality, 16) + 3, name)
				end
			end
		end,
	},
	{
		name = "senses: a sneaker is noticed much later than a walker, but only while the enemy does not know him",
		run = function(s)
			local S = s.senses
			local bandit = s.personalities.byTemplate.Bandit
			-- Comes straight at the enemy (from behind: it looks away from him) at this speed; the distance at which it
			-- gets suspicious. Decisions every 0.2 s.
			local function noticedAt(
				personality: any,
				speed: number,
				sneaking: boolean,
				behind: boolean,
				alert: boolean?
			): number
				local beliefs: { [any]: any } = {}
				local x = 80
				for step = 1, 400 do
					x -= speed * 0.2
					local seen = sighting(if behind then -x else x, 0, true, speed)
					seen.sneaking = sneaking
					S.update(beliefs, personality.senses, 45, eye(), { seen }, step * 0.2, 0.2, alert == true)
					if beliefs.p and beliefs.p.sure >= S.SUSPICIOUS then
						return x
					end
				end
				return 0
			end
			local behindSneak, behindWalk =
				noticedAt(bandit, 8, true, true), noticedAt(bandit, 16, false, true)
			local behindSprint = noticedAt(bandit, 24, false, true)
			local frontSneak, frontWalk =
				noticedAt(bandit, 8, true, false), noticedAt(bandit, 16, false, false)
			expect(behindWalk < behindSprint, "a sprinter is heard farther away than a walker")
			expect(behindSneak < 0.6 * behindWalk, "from behind: " .. behindSneak .. " / " .. behindWalk)
			expect(behindSneak <= bandit.senses.near * S.SNEAK_NEAR + 2, "from behind, near range only")
			expect(frontSneak <= 45 * S.SNEAK_SIGHT and frontWalk > 45 * S.SNEAK_SIGHT, "from the front")
			-- A sneaker at 0.8 of the sight range is not seen at all, a walker is.
			local function sureAfter(
				distance: number,
				sneaking: boolean,
				seconds: number,
				known: boolean?
			): number
				local beliefs: { [any]: any } = {}
				if known then
					beliefs.p =
						{ x = distance, y = 0, z = 0, sure = 1, known = true, visible = true, seenAt = 0 }
				end
				for step = 1, seconds * 10 do
					local seen = sighting(distance, 0, true, 0)
					seen.sneaking = sneaking
					S.update(beliefs, bandit.senses, 45, eye(), { seen }, step * 0.1, 0.1, false)
				end
				return if beliefs.p then beliefs.p.sure else 0
			end
			expect(sureAfter(36, true, 5) == 0, "a sneaker at 0.8 of the sight is not seen")
			expect(sureAfter(36, false, 5) > 0, "a walker at 0.8 of the sight is")
			expect(
				sureAfter(20, true, 0.5) < sureAfter(20, false, 0.5),
				"inside both ranges sneaking takes longer"
			)
			expect(sureAfter(20, true, 0.5) > 0, "and he is seen there")
			-- Known: crouching is no vanishing trick.
			expect(
				sureAfter(40, true, 1, true) == 1 and sureAfter(40, false, 1, true) == 1,
				"known stays known"
			)
			local beliefs: { [any]: any } = {}
			S.told(beliefs, "p", { x = 40, y = 0, z = 0 }, 0)
			local seen = sighting(40, 0, true, 0)
			seen.sneaking = true
			S.update(beliefs, bandit.senses, 45, eye(), { seen }, 1, 0.1, true)
			expect(beliefs.p and beliefs.p.visible, "a known player who crouches stays visible")
			-- Suspicious but not known, enemy alert: still reduced.
			expect(
				noticedAt(bandit, 8, true, true, true) < 0.6 * noticedAt(bandit, 16, false, true, true),
				"alert"
			)
			local suspicious: { [any]: any } = {}
			suspicious.p = { x = 36, y = 0, z = 0, sure = 0.5, known = false, visible = false, seenAt = 0 }
			local far = sighting(36, 0, true, 0)
			far.sneaking = true
			S.update(suspicious, bandit.senses, 45, eye(), { far }, 1, 0.1, true)
			expect(not suspicious.p or not suspicious.p.visible, "a suspicious sneaker is still reduced")
			-- Whatever the character: sneaking <= walking, and walking <= sprinting where it hears (as the test above).
			for name, personality in pairs(s.personalities.byTemplate) do
				local sneak = noticedAt(personality, 8, true, true)
				local walk = noticedAt(personality, 16, false, true)
				local sprint = noticedAt(personality, 24, false, true)
				expect(sneak <= walk, name .. string.format(": sneaking %.1f, walking %.1f", sneak, walk))
				if personality.senses.hearing >= 1.8 * personality.senses.near then
					expect(
						walk <= sprint,
						name .. string.format(": walking %.1f, sprinting %.1f", walk, sprint)
					)
				end
			end
		end,
	},
	{
		name = "fairness: out of sight an enemy knows the last place only, and forgets it",
		run = function(s)
			local S = s.senses
			local beliefs: { [any]: any } = {}
			for step = 1, 10 do
				S.update(beliefs, SENSES, 45, eye(), { sighting(15, 0, true) }, step * 0.1, 0.1, true)
			end
			expect(beliefs.p.known)
			for step = 1, 40 do
				-- The player walks on behind a wall.
				S.update(
					beliefs,
					SENSES,
					45,
					eye(),
					{ sighting(15 + step, 30, false, 5) },
					1 + step * 0.1,
					0.1,
					true
				)
			end
			expect(beliefs.p.known and not beliefs.p.visible and beliefs.p.x == 15 and beliefs.p.z == 0)
			S.update(beliefs, SENSES, 45, eye(), { sighting(60, 30, false) }, 6.2, 0.1, true)
			expect(beliefs.p == nil, "memory ends")
			S.hit(beliefs, "p", { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 }, 7)
			expect(
				beliefs.p.x == S.HIT_GUESS and not beliefs.p.known,
				"a hit tells the direction, not the place"
			)
			S.told(beliefs, "p", { x = 9, y = 0, z = 9 }, 8)
			S.told(beliefs, "p", { x = 1, y = 0, z = 1 }, 7.5)
			expect(beliefs.p.known and beliefs.p.x == 9, "older news do not replace newer ones")
		end,
	},
	{
		name = "decisions: a raised shield invites a flank, fear needs a reason, chance never picks an unscored goal",
		run = function(s)
			local U = s.utility
			local bandit, skeleton = s.personalities.get("Bandit"), s.personalities.get("Skeleton")
			local function facts(change: any): any
				local f: any = {
					suspicious = false,
					known = true,
					visible = true,
					outside = false,
					watched = 0,
					distance = 10,
					health = 1,
					comrades = 2,
					morale = 1,
					token = true,
					noWay = false,
					underFire = false,
					flankRole = true,
					behind = false,
					blocking = false,
					sinceStrike = 10,
					sinceHurt = 10,
				}
				for key, value in pairs(change) do
					f[key] = value
				end
				return f
			end
			local open, shield = U.score(facts({}), bandit), U.score(facts({ blocking = true }), bandit)
			expect(shield.flank > open.flank and shield.strike < open.strike, "block")
			expect(shield.flank > shield.strike and open.strike > open.circle, "the better goal wins")
			expect(
				U.score(facts({ blocking = true, behind = true }), bandit).strike > open.strike,
				"from behind"
			)
			expect(U.score(facts({ token = false }), bandit).strike == nil, "not without a turn")
			local noWay = U.score(facts({ noWay = true }), bandit)
			expect(noWay.strike == nil and noWay.circle and noWay.flank, "no way: it prowls instead")
			local fire = U.score(facts({ underFire = true, noWay = true }), bandit)
			expect(
				fire.cover and fire.cover > 1.1 and fire.strike == nil and fire.circle == nil,
				"under fire: cover only"
			)
			expect(open.flee == nil and U.score(facts({ health = 0.1 }), bandit).flee ~= nil)
			expect(
				U.score(facts({ health = 0.01, morale = 0 }), skeleton).flee == nil,
				"the dead do not fear"
			)
			expect(
				U.score(facts({ visible = false }), bandit).strike == nil,
				"nobody hits what it cannot see"
			)
			expect(U.score(facts({ known = false }), bandit).strike == nil)
			local quiet = U.score(facts({ known = false, visible = false }), bandit)
			expect(U.choose(quiet, "strike", function()
				return 1
			end) == "duty")
		end,
	},
	{
		name = "groups: at most two attack one player, the one who waited longest is next, unused turns expire",
		run = function(s)
			local Q = s.squad
			local turns = Q.newTurns()
			expect(turns.request("p", "a", 1, 0, 2) and turns.request("p", "b", 1, 0, 2))
			expect(not turns.request("p", "c", 1, 0.5, 2) and not turns.request("p", "d", 1, 0.2, 2), "full")
			expect(turns.request("p", "a", 1.2, 0, 2), "keeps its turn")
			expect(turns.request("q", "e", 1, 0, 2), "another player")
			turns.release("a")
			expect(
				not turns.request("p", "c", 1.3, 0.5, 2) and turns.request("p", "d", 1.4, 0.2, 2),
				"d waited longer"
			)
			expect(turns.request("p", "c", 1 + Q.TURN_SECONDS + 0.1, 0.5, 2), "b never used its turn")
			expect(Q.slotAngle("encircle", 3, 4) == 180 and Q.slotAngle("solo", 3, 4) == 0)
			expect(Q.slotAngle("pincer", 1, 3) == 0 and Q.isFlank(Q.slotAngle("pincer", 2, 3)))
			expect(Q.slotAngle("pincer", 2, 3) == -Q.slotAngle("pincer", 3, 3), "both sides")
			expect(not Q.isFlank(Q.slotAngle("line", 5, 5)), "a line stays in front")
		end,
	},
	{
		name = "way finding: straight when free, a path around a wall, stuck and failing ways, old answers ignored",
		run = function(s)
			local free, answer, asked = true, nil :: any, 0
			local pending: any = nil
			local nav = s.navigator.new({
				clear = function()
					return free
				end,
				path = function(_from: any, _to: any, done: any)
					asked += 1
					pending = done
					if answer then
						done(answer)
					end
				end,
			})
			local from, goal = { x = 0, y = 0, z = 0 }, { x = 40, y = 0, z = 0 }
			local point, _, state = nav.step(from, goal, 0)
			expect(point == goal and state == "moving" and asked == 0, "free")
			free = false
			nav.step(from, goal, 1)
			expect(asked == 1)
			local late = pending
			answer = { { x = 0, y = 0, z = 10 }, { x = 40, y = 0, z = 10, jump = true }, goal }
			nav.reset()
			point = nav.step(from, goal, 2)
			expect(asked == 2)
			late({ { x = -99, y = 0, z = 0 } })
			point = nav.step(from, goal, 2.2)
			expect(point.z == 10 and point.x == 0, "the first point of the new path, not the late one")
			local _, jump = nav.step({ x = 0, y = 0, z = 9 }, goal, 2.4)
			expect(jump, "next point, with a jump")
			expect(select(3, nav.step({ x = 39, y = 0, z = 0 }, goal, 3)) == "arrived")
			-- Free to see, but it does not get on: a path after all.
			free, asked = true, 0
			for step = 1, 12 do
				nav.step(from, goal, 10 + step * 0.2)
			end
			expect(asked >= 1, "stuck")
			-- No way at all: it says so, and asks less and less often.
			free, answer, asked = false, {}, 0
			nav.reset()
			for step = 1, 100 do
				point, jump, state = nav.step(from, goal, 20 + step * 0.2)
			end
			expect(state == "blocked" and asked >= 3 and asked <= 6, "bounded, got " .. asked)
		end,
	},
	{
		name = 'way finding: after a failed way a later answer counts, though the caller gives up at every "blocked"',
		run = function(s)
			local pending: any = nil
			local asked, works = 0, false
			local nav = s.navigator.new({
				clear = function()
					return false
				end,
				path = function(_from: any, _to: any, done: any)
					asked += 1
					pending = {
						at = asked,
						done = done,
						points = if works then { { x = 0, y = 0, z = 10 } } else nil,
					}
				end,
			})
			local from, goal = { x = 0, y = 0, z = 0 }, { x = 40, y = 0, z = 0 }
			local now, age = 0, 0
			local function tick(to: any): string
				now += 0.2
				local waiting = pending
				local _, _, state = nav.step(from, to, now)
				if state == "blocked" then
					nav.reset() -- as agent.stand() does
				end
				-- The service answers two ticks after the question.
				age = if waiting and waiting == pending then age + 1 else 0
				if pending and age >= 2 then
					pending.done(pending.points)
					pending = nil
				end
				return state
			end
			for _ = 1, 20 do
				tick(goal)
			end
			expect(asked >= 2, "asks again")
			works = true
			local got = false
			for _ = 1, 60 do
				tick(goal)
				got = got or nav.step(from, goal, now) ~= nil
			end
			expect(got, "the way that exists now is walked")
			-- A failure for one place does not delay the question for another one.
			works, pending = false, nil
			nav.reset()
			for _ = 1, 40 do
				tick(goal)
			end
			local before = asked
			for _ = 1, 6 do
				tick({ x = 0, y = 0, z = 300 })
			end
			expect(asked > before, "another goal is asked for soon")
		end,
	},
	{
		name = "way finding: a jump is walked to and passed only once up there, a point on another floor is not passed",
		run = function(s)
			local nav = s.navigator.new({
				clear = function()
					return false
				end,
				path = function(_from: any, _to: any, done: any)
					done({
						{ x = 1, y = 0, z = 0 },
						{ x = 2.6, y = 6, z = 0, jump = true },
						{ x = 8, y = 7, z = 0 },
						{ x = 10, y = 0, z = 0 },
						{ x = 20, y = 7, z = 0 },
					})
				end,
			})
			local goal = { x = 20, y = 7, z = 0 }
			local point, jump, state = nav.step({ x = 0, y = 0, z = 0 }, goal, 1)
			expect(point and point.x == 2.6 and jump and state == "moving", "the jump comes first")
			point, jump = nav.step({ x = 2.4, y = 3, z = 0 }, goal, 1.2)
			expect(point.x == 2.6 and jump, "still in the air")
			point, jump = nav.step({ x = 2.6, y = 5.5, z = 0 }, goal, 1.4)
			expect(point.x == 8 and not jump, "up there")
			point = nav.step({ x = 9, y = 7, z = 0 }, goal, 1.6)
			expect(point.x == 10, "the floor below is not reached from above")
			point = nav.step({ x = 10, y = 1, z = 0 }, goal, 1.8)
			expect(point.x == 20)
		end,
	},
	{
		name = "way finding: right below an unreachable goal it ends blocked, never moving for good",
		run = function(s)
			-- foot: the service answers with a path to the foot of the rock instead of none.
			for _, foot in ipairs({ false, true }) do
				for _, late in ipairs({ false, true }) do
					for _, x in ipairs({ 0, 6 }) do
						local label = `foot {foot}, late {late}, from {x}`
						local answers: { any } = {}
						local asked, now = 0, 0
						local nav = s.navigator.new({
							clear = function()
								return false
							end,
							path = function(_from: any, _to: any, done: any)
								asked += 1
								local points = if foot then { { x = 2, y = 0, z = 0 } } else nil
								if late then
									table.insert(answers, { at = now + 0.4, done = done, points = points })
								else
									done(points)
								end
							end,
						})
						local from = { x = x, y = 0, z = 0 }
						local goal = { x = 0, y = 10, z = 0 }
						local blocked, longest, moving = 0, 0, 0
						for step = 1, 200 do
							now = step * 0.2
							while answers[1] and now >= answers[1].at do
								local answer = table.remove(answers, 1) :: any
								answer.done(answer.points)
							end
							local point, _, state = nav.step(from, goal, now)
							expect(state ~= "arrived", label)
							if point then
								expect(point ~= goal, label .. ": not straight at it")
								from = { x = math.max(from.x - 2, point.x), y = 0, z = 0 }
							end
							moving = if state == "moving" then moving + 0.2 else 0
							blocked += if state == "blocked" then 1 else 0
							if step > 25 then
								longest = math.max(longest, moving)
							end
						end
						expect(blocked > 100, label .. ": blocked, got " .. blocked)
						expect(longest <= (if late then 0.6 else 0.01), label .. ": moving for " .. longest)
						expect(asked >= 4 and asked <= 9, label .. ": asked " .. asked)
					end
				end
			end
		end,
	},
	{
		name = "way finding: a way up beside the goal is kept, and a goal that comes down is another goal",
		run = function(s)
			local asked, works, free = 0, true, true
			local nav = s.navigator.new({
				clear = function()
					return free
				end,
				path = function(_from: any, to: any, done: any)
					asked += 1
					done(if works then { { x = 12, y = 0, z = 0 }, { x = 12, y = 10, z = 12 }, to } else nil)
				end,
			})
			local goal = { x = 0, y = 10, z = 0 }
			for step = 0, 10 do
				local point = nav.step({ x = step, y = 0, z = 0 }, goal, 1 + step * 0.2)
				expect(point and (point.x == 12), "to the ramp, at step " .. step)
			end
			expect(asked == 1, "asked once, got " .. asked)
			-- No way up; then the goal jumps down beside the rock.
			nav.reset()
			works = false
			local from = { x = 1, y = 0, z = 0 }
			local _, _, state = nav.step(from, goal, 10)
			expect(state == "blocked")
			local down = { x = 6, y = 0, z = 0 }
			local point = nav.step(from, down, 10.2)
			expect(point == down, "straight to it")
			free, works = false, false
			for step = 1, 40 do
				nav.step(from, { x = 6, y = 10, z = 0 }, 20 + step * 0.2)
			end
			works = true
			local before, got = asked, nil :: any
			for step = 1, 5 do
				got = got or nav.step(from, down, 28 + step * 0.2)
			end
			expect(asked > before and got, "the failures up there do not count down here")
		end,
	},
	{
		name = "way finding: a goal that moved on is looked for again; after being stuck corners are walked out",
		run = function(s)
			local asked, corner = 0, { x = 10, y = 0, z = 0 }
			local nav = s.navigator.new({
				clear = function()
					return false
				end,
				path = function(_from: any, to: any, done: any)
					asked += 1
					done({ corner, { x = to.x, y = 0, z = to.z } })
				end,
			})
			local from = { x = 0, y = 0, z = 0 }
			expect(nav.step(from, { x = 10, y = 0, z = 10 }, 1).x == 10)
			local moved = { x = 10, y = 0, z = 15 }
			nav.step({ x = 10, y = 0, z = 2 }, moved, 1.6)
			local _, _, state = nav.step({ x = 10, y = 0, z = 10 }, moved, 2)
			expect(state == "moving" and asked == 1, "the old place is reached")
			local point
			corner = { x = 10, y = 0, z = 11 }
			point, _, state = nav.step({ x = 10, y = 0, z = 10 }, moved, 2.2)
			expect(asked == 2 and state == "moving" and point.z == 15, "asked for the new place")
			corner = { x = 10, y = 0, z = 0 }

			-- Stuck: 2 studs before the corner is near enough at first, afterwards not.
			local goal = { x = 10, y = 0, z = 40 }
			nav.reset()
			from = { x = 8, y = 0, z = 0 }
			point = nav.step(from, goal, 10)
			expect(point.z == 40, "cuts the corner")
			for step = 1, 12 do
				point = nav.step(from, goal, 10 + step * 0.2) or point
			end
			expect(point.x == 10 and point.z == 0, "walks to the corner itself")
			expect(nav.step({ x = 9, y = 0, z = 0 }, goal, 12.6).z == 40, "and on from there")
		end,
	},
	{
		name = "way finding: stuck twice at the same point is a failed way",
		run = function(s)
			local asked = 0
			local nav = s.navigator.new({
				clear = function()
					return false
				end,
				path = function(_from: any, to: any, done: any)
					asked += 1
					done({ { x = 6, y = 6, z = 0, jump = true }, to })
				end,
			})
			local from, goal = { x = 4, y = 0, z = 0 }, { x = 20, y = 6, z = 0 }
			local blockedAt = nil :: number?
			local states = 0
			for step = 1, 100 do
				local _, _, state = nav.step(from, goal, step * 0.2)
				if state == "blocked" then
					blockedAt = blockedAt or step * 0.2
					states += 1
				end
			end
			expect(blockedAt and blockedAt > 2 and blockedAt < 5, "blocked at " .. tostring(blockedAt))
			expect(states > 5 and asked <= 8, `waits longer each time, {states} blocked, asked {asked}`)
		end,
	},
	{
		name = "enemy mind: a wall appears passable only later: it gets home although the first ways failed",
		run = function(s)
			local world: any = nil
			world = s.world({
				seed = 8,
				walls = { { minX = 10, maxX = 11, minZ = -40, maxZ = 40 } },
				pathSeconds = 0.5,
				path = function(_from: any, to: any): any
					if world.now < 112 then
						return nil
					end
					return { { x = 14, y = 0, z = 46 }, { x = 5, y = 0, z = 46 }, to }
				end,
			})
			local guard = world.enemy("Skeleton", 0, 0, { post = camp(90, { duty = "sentry" }) })
			guard.x = 30
			world.run(12)
			expect(guard.x > 10, "no way yet")
			world.run(35)
			expect(dist(guard, { x = 0, z = 0 }) < 5, "home, got " .. guard.x .. ", " .. guard.z)
			expect(world.warps == 0, "on foot")
		end,
	},
	{
		name = "enemy mind: a player ahead is noticed, the shout warns the camp; a guard killed before it warned nobody",
		run = function(s)
			local world = s.world({ seed = 3 })
			local camp3 = bandits(world)
			-- The others cannot see the player.
			camp3[1].x, camp3[1].z = 20, 0
			for index = 2, 3 do
				camp3[index].lookX = -1
			end
			world.player(50, 0)
			world.run(3)
			for index = 1, 3 do
				local target = camp3[index].agent.target
				expect(target and target.known, "bandit " .. index .. " knows")
			end
			expect(world.said("alarm") >= 1)

			local silent =
				s.world({ seed = 3, walls = { { minX = 10, maxX = 11, minZ = -200, maxZ = 200 } } })
			local scout = silent.enemy("Bandit", 20, 0, { group = "camp", post = camp() })
			local sleeper = silent.enemy("Bandit", -20, 0, { group = "camp", post = camp() })
			silent.player(45, 0)
			for _ = 1, 20 do
				silent.run(0.2)
				if scout.agent.target and scout.agent.target.known then
					break
				end
			end
			expect(scout.agent.target.known, "the scout saw somebody")
			silent.run(0.4)
			silent.kill(scout)
			silent.run(4)
			expect(sleeper.agent.target == nil and sleeper.agent.goal == "duty", "nobody was warned")
		end,
	},
	{
		name = "enemy mind: in 60 fights never more than two ordinary enemies attack at once, and only somebody they see",
		run = function(s)
			local goals: { [string]: boolean } = {}
			local openings: { [string]: boolean } = {}
			for seed = 1, 60 do
				local world = s.world({ seed = seed * 7919 })
				local group = bandits(world, 4)
				local player = world.player(38, 6)
				world.run(25, function(dt)
					player.x += math.cos(world.now * 0.7) * 6 * dt
					player.z += math.sin(world.now * 0.9) * 6 * dt
					local attacking = 0
					for _, body in ipairs(group) do
						goals[body.agent.goal] = true
						attacking += if body.agent.goal == "strike" then 1 else 0
					end
					expect(attacking <= 2, "at once: " .. attacking)
				end)
				local first = {}
				for index, blow in ipairs(world.blows) do
					if index <= 5 then
						table.insert(first, blow.move.id)
					end
				end
				expect(#world.blows >= 3, "seed " .. seed .. ": a fight takes place, got " .. #world.blows)
				openings[table.concat(first, " ")] = true
			end
			for _, goal in ipairs({ "strike", "circle", "flank", "withdraw" }) do
				expect(goals[goal], "never seen: " .. goal)
			end
			local different = 0
			for _ in pairs(openings) do
				different += 1
			end
			expect(different >= 25, "fights differ, got " .. different .. " openings")
		end,
	},
	{
		name = "enemy mind: bandits take the player from two sides, skeletons stay in front",
		run = function(s)
			-- Widest angle between two attackers, seen from the player, averaged over the fight.
			local function spread(template: string): number
				local sum, count = 0, 0
				for seed = 1, 10 do
					local world = s.world({ seed = seed * 131 })
					local group = {}
					for index = 1, 3 do
						group[index] = world.enemy(
							template,
							0,
							index * 4 - 8,
							{ group = "camp", post = camp(120), sight = 60 }
						)
					end
					local player = world.player(30, 0)
					world.run(6)
					world.run(15, function()
						local widest = 0
						for a = 1, 3 do
							for b = a + 1, 3 do
								local ax, az = s.geometry.direction(player, group[a])
								local bx, bz = s.geometry.direction(player, group[b])
								widest = math.max(widest, s.geometry.angle(ax, az, bx, bz))
							end
						end
						sum += widest
						count += 1
					end)
				end
				return sum / count
			end
			local pincer, line = spread("Bandit"), spread("Skeleton")
			expect(pincer > 95, "bandits spread out, got " .. pincer)
			expect(line < pincer - 20, "skeletons do not, got " .. line)
		end,
	},
	{
		name = "enemy mind: it defends its area, turns back at the border and returns to its post",
		run = function(s)
			local world = s.world({ seed = 11 })
			local guard = world.enemy("Skeleton", 0, 0, { post = camp(50), sight = 45, walkSpeed = 14 })
			local player = world.player(14, 0)
			local farthest = 0
			world.run(30, function(dt)
				player.x += if guard.agent.target then 9 * dt else 0 -- lures it away
				farthest = math.max(farthest, dist(guard, { x = 0, z = 0 }))
			end)
			expect(farthest > 20, "it follows, got " .. farthest)
			expect(farthest <= 50 + 8, "but not far beyond its area, got " .. farthest)
			world.run(25)
			expect(guard.agent.goal == "duty" and dist(guard, { x = 0, z = 0 }) < 25, "home again")
		end,
	},
	{
		name = "enemy mind: at its border a wolf fights who stands beside it and walks off from who stays beyond it",
		run = function(s)
			local function scene(gap: number): (number, number)
				local world = s.world({ seed = 21 })
				local wolf = world.enemy("Wolf", 45, 0, { post = camp(50), sight = 45, walkSpeed = 14 })
				world.player(52 + gap, 0, { lookX = -1 })
				local idle, longest = 0, 0
				world.run(40, function(dt)
					idle = if wolf.agent.goal == "hold" then idle + dt else 0
					longest = math.max(longest, idle)
				end)
				return longest, #world.blows
			end
			for _, gap in ipairs({ 2, 8, 12 }) do
				local idle, blows = scene(gap)
				expect(blows > 0, "beside it: no attack at " .. gap)
				expect(idle <= 6, "idle for " .. idle)
			end
			local idle = scene(30)
			expect(idle > 0 and idle <= 6, "it watches for a while, got " .. idle)
		end,
	},
	{
		name = "fairness: a blow follows whoever walks around the enemy, but never lands behind its back",
		run = function(s)
			local function hits(speed: number): (number, number)
				local landed, count = 0, 0
				for seed = 1, 12 do
					local world = s.world({ seed = seed * 77 })
					local bandit = world.enemy("StoneCreature", 0, 0, { post = camp(200) })
					local player = world.player(5, 0)
					local angle = 0
					world.run(20, function(dt)
						angle += speed / 5 * dt
						player.x, player.z = bandit.x + 5 * math.cos(angle), bandit.z + 5 * math.sin(angle)
					end)
					for _, blow in ipairs(world.blows) do
						count += 1
						landed += if blow.lands then 1 else 0
					end
				end
				return landed, count
			end
			local still, all = hits(0)
			expect(all >= 20 and still / all > 0.95, "standing in front: " .. still .. " of " .. all)
			local walking, walked = hits(8)
			expect(walking / walked > 0.9, "it turns with somebody walking: " .. walking .. " of " .. walked)
			local inArc = s.windup.inArc
			expect(inArc(1, 0, 5, 0, 120) and inArc(1, 0, 5, 8, 120), "ahead")
			expect(not inArc(1, 0, 5, 9, 120) and not inArc(1, 0, -5, 0, 120), "beside and behind")
			expect(inArc(1, 0, 0, 5, 180) and not inArc(1, 0, -1, 5, 180), "a sweep: the half circle")
			expect(inArc(1, 0, -1, 0, 120), "inside its body")
			expect(not inArc(0, 0, 5, 0, 120) and not inArc(1, 0, 0 / 0, 5, 120), "no direction, no hit")
		end,
	},
	{
		name = "enemy mind: below a player it cannot reach it strikes no air and never stands still",
		run = function(s)
			for _, template in ipairs({ "Bandit", "Skeleton", "Wolf" }) do
				for _, late in ipairs({ false, true }) do
					for seed = 1, 6 do
						local world = s.world({
							seed = seed * 313,
							block = BLOCK,
							path = aroundBlock,
							pathSeconds = if late then 0.4 else nil,
						})
						local enemy = world.enemy(template, 7, seed - 3, { post = camp(90), sight = 45 })
						enemy.lookX = -1
						world.player(0, 0, { y = 10 })
						local label = `{template}, late {late}, seed {seed}`
						local spot, still, longest = { x = enemy.x, z = enemy.z }, 0, 0
						world.run(60, function(dt)
							local target = enemy.agent.target
							if dist(enemy, spot) > 1 or not (target and target.visible) then
								spot, still = { x = enemy.x, z = enemy.z }, 0
							end
							still += dt
							longest = math.max(longest, still)
						end)
						expect(
							enemy.agent.target and enemy.agent.target.visible,
							label .. ": sees the player"
						)
						expect(#world.blows == 0, label .. ": blows " .. #world.blows)
						expect(longest <= 5, label .. ": on one spot for " .. longest)
					end
				end
			end
		end,
	},
	{
		name = "enemy mind: somebody hidden up there is searched for a while only; who comes down is attacked again",
		run = function(s)
			for seed = 1, 6 do
				local world =
					s.world({ seed = seed * 57, block = BLOCK, path = aroundBlock, pathSeconds = 0.2 })
				-- It remembers very long: what ends the search is the search itself. Its post looks towards the rock.
				local enemy = world.enemy(
					"Skeleton",
					14,
					0,
					{ post = camp(90, { x = 28, duty = "sentry" }), sight = 45 }
				)
				enemy.agent.personality = table.clone(enemy.agent.personality)
				enemy.agent.personality.senses = table.clone(enemy.agent.personality.senses)
				enemy.agent.personality.senses.memory = 200
				enemy.lookX = -1
				local player = world.player(0, 0, { y = 10 })
				world.run(10)
				expect(enemy.agent.target and enemy.agent.target.known, "seen")
				player.hidden = true
				world.run(50)
				expect(enemy.agent.goal == "duty", `seed {seed}: still {enemy.agent.goal}`)
				expect(dist(enemy, { x = 14, z = 0 }) < 5, "back at its post")
				player.hidden = false
				world.run(10)
				expect(#world.blows == 0, "still out of reach")
				player.x, player.y = 9, 0
				world.run(15)
				expect(#world.blows > 0, `seed {seed}: attacks on the ground`)
			end
		end,
	},
	{
		name = "enemy mind: an arrow from the dark is answered by a look in that direction, not by knowledge",
		run = function(s)
			local world = s.world({ seed = 5 })
			local bandit = world.enemy("Bandit", 0, 0, { post = camp(90), sight = 45 })
			bandit.lookX = -1
			local archer = world.player(150, 0)
			world.run(1)
			world.brain.struck(bandit, archer.id)
			world.run(0.4)
			expect(bandit.agent.goal == "investigate" and not bandit.agent.target.known)
			expect(bandit.agent.target.x <= 31, "it guesses")
			world.run(5)
			expect(bandit.x > 12, "it walks towards the shot, got " .. bandit.x)
		end,
	},
	{
		name = "enemy mind: a wounded lone goblin runs, a skeleton in the same place does not",
		run = function(s)
			local function flees(template: string): boolean
				local world = s.world({ seed = 21 })
				local enemy = world.enemy(template, 0, 0, { post = camp(90), sight = 45 })
				world.player(15, 0)
				world.run(3)
				enemy.health = 0.15
				local ran = false
				world.run(4, function()
					ran = ran or enemy.agent.goal == "flee"
				end)
				return ran
			end
			expect(flees("Goblin") and not flees("Skeleton"))
		end,
	},
	{
		name = "enemy mind: a patrol walks its way in a column, there and back, and goes on when its leader falls",
		run = function(s)
			local world = s.world({ seed = 8 })
			local round = { { x = 0, y = 0, z = 0 }, { x = 60, y = 0, z = 0 }, { x = 60, y = 0, z = 60 } }
			local group = {}
			for index = 1, 3 do
				group[index] = world.enemy(
					"Bandit",
					-index * 4,
					0,
					{ group = "road", post = camp(90, { duty = "patrol", round = round, loop = false }) }
				)
			end
			local reached: { [number]: boolean } = {}
			local apart, samples = 0, 0
			local function watch()
				for index, point in ipairs(round) do
					reached[index] = reached[index] or dist(world.bodies[1], point) < 5
				end
				apart += dist(world.bodies[1], world.bodies[#world.bodies])
				samples += 1
			end
			world.run(40, watch)
			expect(reached[1] and reached[2] and reached[3], "the whole way")
			expect(apart / samples < 22, "together, got " .. apart / samples)
			world.kill(group[1])
			reached = {}
			world.run(60, watch)
			expect(reached[1] and reached[3], "the next one leads, and back again")
		end,
	},
	{
		name = "enemy mind: a boss changes at its thresholds, rallies its camp and never runs",
		run = function(s)
			local world = s.world({ seed = 13 })
			local boss = world.enemy(
				"Bandit",
				0,
				0,
				{ boss = "Bandit Captain", group = "camp", post = camp(), sight = 45, walkSpeed = 12 }
			)
			bandits(world, 2)
			world.player(20, 0)
			world.run(4)
			expect(boss.agent.phase == 0 and world.said("phase") == 0)
			boss.health = 0.5
			world.run(0.2)
			expect(boss.agent.phase == 1 and world.said("phase") == 1)
			expect(boss.agent.group.rallyUntil > world.now, "rally")
			boss.health = 0.1
			local fled = false
			world.run(20, function()
				fled = fled or boss.agent.goal == "flee"
			end)
			expect(boss.agent.phase == 2 and world.said("phase") == 2 and not fled)
			-- From full to nearly nothing in one blow: still only one announcement.
			local other = s.world({ seed = 13 })
			local knight = other.enemy("Skeleton", 0, 0, { boss = "Grave Knight", post = camp() })
			other.run(1)
			knight.health = 0.05
			other.run(1)
			expect(knight.agent.phase == 2 and other.said("phase") == 1)
		end,
	},
	{
		name = "enemy mind: whoever steps aside is not hit by a charge",
		run = function(s)
			local function hits(dodge: boolean): (number, number)
				local landed, charges = 0, 0
				for seed = 1, 40 do
					local world = s.world({ seed = seed * 977 })
					local boar =
						world.enemy("WildBoar", 0, 0, { post = camp(200), sight = 45, walkSpeed = 14 })
					local player = world.player(28, 0)
					world.run(20, function(dt)
						if dodge and boar.agent.committed and boar.agent.move.dash then
							local dx, dz = s.geometry.direction(boar, player)
							player.x -= dz * 16 * dt
							player.z += dx * 16 * dt
						elseif not boar.agent.committed and dist(boar, player) < 12 then
							local dx, dz = s.geometry.direction(boar, player)
							player.x += dx * 16 * dt
							player.z += dz * 16 * dt
						end
					end)
					for _, blow in ipairs(world.blows) do
						if blow.move.id == "charge" then
							charges += 1
							landed += if blow.lands then 1 else 0
						end
					end
				end
				return landed, charges
			end
			local hitStanding, standing = hits(false)
			local hitDodging, dodging = hits(true)
			expect(standing >= 10 and dodging >= 10, "charges: " .. standing .. ", " .. dodging)
			expect(
				hitDodging / dodging < 0.35,
				"dodged, but " .. hitDodging .. " of " .. dodging .. " landed"
			)
			expect(hitStanding / standing > hitDodging / dodging, "standing still is worse")
		end,
	},
	{
		name = "enemy mind: without a way home it is put back, but never in front of a player; nothing is left behind",
		run = function(s)
			local world = s.world({ seed = 4, walls = { { minX = 10, maxX = 11, minZ = -500, maxZ = 500 } } })
			local lost = world.enemy("Skeleton", 0, 0, { post = camp(30, { duty = "sentry" }) })
			lost.x = 60
			local player = world.player(130, 0, { hidden = true })
			world.run(40)
			expect(world.warps == 0 and lost.x > 30, "a player is near")
			player.x = 900
			world.run(40)
			expect(world.warps == 1 and lost.x == 0)
			world.brain.forget(lost, false)
			expect(world.brain.agentOf(lost) == nil)
			world.brain.step(lost)
			world.brain.struck(lost, 1)
		end,
	},
	{
		name = "enemy mind: shot from a rock it cannot climb it takes cover",
		run = function(s)
			for seed = 1, 5 do
				local world = s.world(coverOptions(seed))
				local enemy = world.enemy("Bandit", 12, 6, { post = camp(90), sight = 45 })
				enemy.lookX = -1
				local player = world.player(0, 0, { y = 10 })
				local hidden, total = 0, 0
				local before = ""
				world.run(25, function()
					world.shoot(player, enemy)
					local agent = enemy.agent
					if before == "cover" and agent.goal ~= "cover" and wallBetween(player, enemy) then
						expect(world.now - agent.coverSince >= 2.4, `seed {seed}: left its cover too early`)
					end
					before = agent.goal
					if world.now - 100 > 5 then
						total += 1
						hidden += if wallBetween(player, enemy) then 1 else 0
					end
				end)
				expect(hidden / total > 0.5, `seed {seed}: hidden {hidden} of {total}`)
				expect(#world.blows == 0, `seed {seed}: it struck at what it cannot reach`)
				expect(world.shots <= 12, `seed {seed}: shot {world.shots} times`)
				local group = enemy.agent.group
				expect(group.shotAt[player.id] ~= nil, "the group knows who shot")
				player.alive = false
				world.run(2)
				expect(group.shotAt[player.id] == nil and group.perches[player.id] == nil, "gone, forgotten")
			end
		end,
	},
	{
		name = "enemy mind: the shooter walks about on the rock and jumps, the cover holds",
		run = function(s)
			local world = s.world(coverOptions(3))
			local enemy = world.enemy("Bandit", 12, 6, { post = camp(90), sight = 45 })
			enemy.lookX = -1
			local player = world.player(0, 0, { y = 10 })
			local hidden, total = 0, 0
			world.run(30, function()
				local phase = (world.now - 100) % 6
				player.x = if phase < 3 then -4 else 4
				player.z = if phase < 3 then -4 else 4
				player.y = if phase > 4.5 then 12 else 10 -- a jump changes nothing
				world.shoot(player, enemy)
				if world.now - 100 > 8 then
					total += 1
					hidden += if wallBetween(player, enemy) then 1 else 0
				end
			end)
			expect(hidden / total > 0.5, `hidden {hidden} of {total}`)
			expect(#world.blows == 0, "no blow at the rock")
		end,
	},
	{
		name = "enemy mind: two enemies shot at hide, at different places, though one failed first",
		run = function(s)
			local world = s.world(coverOptions(7))
			local first = world.enemy("Bandit", 12, 6, { group = "camp", post = camp(90), sight = 45 })
			local second = world.enemy("Bandit", 12, 8, { group = "camp", post = camp(90), sight = 45 })
			first.lookX, second.lookX = -1, -1
			local player = world.player(0, 0, { y = 10 })
			local closest = math.huge
			world.run(20, function()
				world.shoot(player, first)
				world.shoot(player, second)
				if world.now - 100 > 8 and first.agent.coverAt and second.agent.coverAt then
					closest = math.min(closest, dist(first.agent.coverAt, second.agent.coverAt))
				end
			end)
			expect(wallBetween(player, first) and wallBetween(player, second), "both hide")
			expect(closest >= 4, "different places, closest " .. closest)
		end,
	},
	{
		name = "enemy mind: slimes and mushrooms, who forget in 2 or 3 s, still hide, also when the last hit was 4 s ago",
		run = function(s)
			for _, template in ipairs({ "Slime", "Mushroom" }) do
				local world = s.world(coverOptions(11))
				local enemy = world.enemy(template, 12, 6, { post = camp(90), sight = 45 })
				enemy.lookX = -1
				local player = world.player(0, 0, { y = 10 })
				world.run(6, function()
					world.shoot(player, enemy)
				end)
				local hit = world.now
				world.run(1)
				player.x = 3 -- nobody sees it any more
				player.hidden = true
				world.run(4 - (world.now - hit))
				expect(
					enemy.agent.target ~= nil and enemy.agent.target.known,
					template .. " still knows where the shots came from"
				)
				expect(wallBetween(player, enemy) and #world.blows == 0, template .. " hides")
			end
		end,
	},
	{
		name = "enemy mind: with nothing to hide behind it backs off, never beyond the area",
		run = function(s)
			local world = s.world({ seed = 5, block = BLOCK, path = aroundBlock })
			local enemy = world.enemy("Bandit", 12, 2, { post = camp(40, { x = 12, z = 2 }), sight = 45 })
			enemy.lookX = -1
			local player = world.player(0, 0, { y = 10 })
			local before = dist(enemy, player)
			local farthest = 0
			world.run(20, function()
				world.shoot(player, enemy)
				farthest = math.max(farthest, dist(enemy, { x = 12, z = 2 }))
			end)
			expect(dist(enemy, player) > before + 15, "it moved well away from the shooter")
			expect(farthest <= 40 * 1.3 + 1, "inside the area, got " .. farthest)
			expect(#world.blows == 0)
		end,
	},
	{
		name = "enemy mind: whoever comes down from the rock is attacked, and a reachable shooter is charged, not hidden from",
		run = function(s)
			local world = s.world(coverOptions(2))
			local enemy = world.enemy("Bandit", 12, 6, { post = camp(90), sight = 45 })
			enemy.lookX = -1
			local player = world.player(0, 0, { y = 10 })
			world.run(12, function()
				world.shoot(player, enemy)
			end)
			player.x, player.z, player.y = 14, 5, 0
			local covered = false
			world.run(20, function()
				world.shoot(player, enemy)
				covered = covered or enemy.agent.goal == "cover"
			end)
			expect(#world.blows > 0, "attacked once it is down")
			expect(not covered, "never hides from somebody it can reach")
		end,
	},
	{
		name = "enemy mind: nobody shoots, nobody takes cover; a hit by somebody else than the target changes nothing",
		run = function(s)
			local world = s.world(coverOptions(4))
			local enemy = world.enemy("Bandit", 12, 6, { post = camp(90), sight = 45 })
			enemy.lookX = -1
			local player = world.player(0, 0, { y = 10 })
			world.player(40, 40)
			local covered = false
			world.run(20, function()
				covered = covered or enemy.agent.goal == "cover"
			end)
			expect(not covered, "not shot at")
			world.run(1)
			world.brain.struck(enemy, 2) -- the other player, who is not its target
			world.run(10, function()
				covered = covered or enemy.agent.goal == "cover"
			end)
			expect(not covered and player.alive, "hit by somebody else")
		end,
	},
	{
		name = "enemy mind: the unreachable place is forgotten after 25 s and a shot then makes it no cover",
		run = function(s)
			-- What it does first after the shot: "cover" or "strike" (an approach that may fail and then makes it hide).
			local function afterwards(wait: number): string?
				local world = s.world(coverOptions(6))
				local enemy = world.enemy("Bandit", 12, 6, { post = camp(90), sight = 45 })
				enemy.agent.personality = table.clone(enemy.agent.personality)
				enemy.agent.personality.senses = table.clone(enemy.agent.personality.senses)
				enemy.agent.personality.senses.memory = 200 -- it still knows after a long wait
				enemy.lookX = -1
				local player = world.player(0, 0, { y = 10 })
				world.run(10)
				expect(next(enemy.agent.group.perches) ~= nil, "it found out there is no way")
				player.hidden = true
				world.run(wait)
				player.hidden = false
				world.brain.struck(enemy, player.id)
				local first = nil :: string?
				world.run(1, function()
					local goal = enemy.agent.goal
					first = first or if goal == "cover" or goal == "strike" then goal else nil
				end)
				return first
			end
			expect(afterwards(3) == "cover", "soon after, a shot means cover")
			expect(afterwards(40) == "strike", "40 s later it tries to reach the player again")
		end,
	},
	{
		name = "knockback: pushed away from the attacker facing it, then it stops and goes on with what it did",
		run = function(s)
			local K = s.knockback
			local world = s.world({ seed = 3 })
			-- Walks its round along z; the push goes across, to -x.
			local post =
				camp(90, { duty = "patrol", round = { { x = 0, y = 0, z = 60 }, { x = 0, y = 0, z = -60 } } })
			local walker = world.enemy("Bandit", 0, 0, { group = "camp", post = post })
			world.run(1)
			local z, halts = walker.z, walker.halts
			expect(walker.goal ~= nil and math.abs(walker.x) < 0.01 and math.abs(z) > 1, "on its way")
			expect(world.brain.push(walker, { x = 5, y = 0, z = z }, 3) == true)
			expect(walker.speed == K.SPEED, "speed")
			world.run(0.2)
			expect(
				math.abs(walker.x + 3) < 0.01 and math.abs(walker.z - z) < 0.01,
				"3 studs away: " .. walker.x
			)
			expect(walker.lookX > 0.99, "slides backwards, facing the attacker")
			expect(walker.halts == halts, "still being pushed")
			world.run(0.2)
			expect(walker.halts == halts + 1, "stops once")
			expect(walker.lookPoint == nil and walker.speed < K.SPEED, "looks and walks as before")
			world.run(1)
			expect(math.abs(walker.z) > math.abs(z) + 2, "goes on with its round")
			world.run(40)
			expect(walker.agent.goal == "duty" and world.warps == 0 and dist(walker, post) < 65)
			-- One that just stands there may turn again afterwards (nil = look where it walks).
			local idler = world.enemy("Wolf", 200, 0, { post = camp(90, { x = 200 }) })
			idler.agent.restUntil = math.huge
			expect(world.brain.push(idler, { x = 205, y = 0, z = 0 }, 3) and idler.lookPoint ~= nil)
			world.run(0.4)
			expect(idler.lookPoint == nil and idler.goal == nil, "free to turn, and it stands")
		end,
	},
	{
		name = "knockback: a wall, a ledge or water behind it halves the way or stops it, with two studs to spare",
		run = function(s)
			local K = s.knockback
			-- Studs it is moved by a push of `studs` when the obstacle begins `gap` studs behind it.
			local function moved(kind: string, gap: number, studs: number): number
				local box = { minX = -40, maxX = -gap, minZ = -40, maxZ = 40 }
				local world = s.world({ [kind] = { box } })
				local body = world.enemy("Bandit", 0, 0, { post = camp(90, { duty = "sentry" }) })
				local pushed = world.brain.push(body, { x = 4, y = 0, z = 0 }, studs)
				world.run(0.2)
				expect(pushed == (body.x < 0), "the answer fits")
				expect(-body.x + K.MARGIN < gap or not pushed, "room behind it")
				if not pushed then
					expect(body.goal == nil and world.brain.push(body, { x = -4, y = 0, z = 0 }, studs))
				end
				return -math.min(body.x, 0)
			end
			for _, kind in ipairs({ "walls", "pits" }) do
				expect(math.abs(moved(kind, 6.5, 4) - 4) < 0.01, kind .. ": room for all of it")
				expect(math.abs(moved(kind, 5, 4) - 2) < 0.01, kind .. ": half")
				expect(moved(kind, 3, 4) == 0, kind .. ": none, and no immunity from it")
				expect(moved(kind, 2.5, 2) == 0, kind .. ": the margin counts")
				expect(moved(kind, 3, 1.5) == 0, kind .. ": half of a dagger's push is too short")
			end
		end,
	},
	{
		name = "knockback: never out of its area, but back towards it",
		run = function(s)
			local function moved(x: number, from: number): number
				local world = s.world()
				local body = world.enemy("Bandit", x, 0, { post = camp(20, { duty = "sentry" }) })
				world.brain.push(body, { x = from, y = 0, z = 0 }, 2)
				world.run(0.2)
				return body.x - x
			end
			local edge = 20 * 1.3
			expect(math.abs(moved(edge - 3, 0) - 2) < 0.01, "inside")
			expect(math.abs(moved(edge - 1.5, 0) - 1) < 0.01, "half of it fits")
			expect(moved(edge - 0.5, 0) == 0, "not over the border")
			expect(moved(edge + 4, 0) == 0, "not farther out")
			expect(math.abs(moved(edge + 4, 60) + 2) < 0.01, "back inwards")
		end,
	},
	{
		name = "knockback: once a second, scaled by the character, never a boss or the forest guardian",
		run = function(s)
			local K, P = s.knockback, s.personalities
			local world = s.world()
			local body = world.enemy("Bandit", 0, 0, { post = camp(90, { duty = "sentry" }) })
			local from = { x = 4, y = 0, z = 0 }
			expect(world.brain.push(body, from, 2) and not world.brain.push(body, from, 2), "no stacking")
			world.run(0.8)
			local x = body.x
			expect(not world.brain.push(body, from, 2), "0.8 s later")
			world.run(0.2 * 2)
			expect(math.abs(body.x - x) < 0.01 and world.brain.push(body, from, 2), "1.2 s later")
			local function moved(template: string, studs: number, boss: string?): number
				local other = s.world()
				local enemy =
					other.enemy(template, 0, 0, { boss = boss, post = camp(90, { duty = "sentry" }) })
				local pushed = other.brain.push(enemy, from, studs)
				other.run(0.2)
				expect(pushed == (enemy.x ~= 0))
				return -enemy.x
			end
			expect(math.abs(moved("Bandit", 50) - K.MAX_STUDS) < 0.01, "cap")
			expect(
				moved("Bandit", 0.9) == 0 and moved("Bandit", 0) == 0 and moved("Bandit", -3) == 0,
				"too short"
			)
			expect(
				math.abs(moved("StoneCreature", 4) - 1.6) < 0.01 and moved("StoneCreature", 2) == 0,
				"stone"
			)
			expect(math.abs(moved("YoungWyvern", 4) - 2) < 0.01, "wyvern")
			expect(moved("ForestGuardian", 4) == 0, "forest guardian")
			for name in pairs(s.bosses) do
				expect(moved("Bandit", 4, name) == 0, name)
				expect(P.inPhase(P.byBoss[name], 2).boss, name .. " in every phase")
			end
			for name, personality in pairs(P.byTemplate) do
				expect(personality.knock >= 0 and personality.knock <= 1, name)
			end
			expect(P.default.knock == 1)
		end,
	},
	{
		name = "knockback: not while a blow is coming or during a dash, but while it stands open afterwards",
		run = function(s)
			-- The moments of a fight in which a push was tried.
			local function fight(template: string, seed: number, x: number, seen: any)
				local world = s.world({ seed = seed })
				local body = world.enemy(template, 0, 0, { post = camp(200) })
				local player = world.player(x, 0)
				local ended, wasStriking, openAt = -math.huge, false, nil
				world.run(12, function()
					if wasStriking and not body.striking then
						ended = world.now
					end
					wasStriking = body.striking ~= nil
					local agent = body.agent
					local dashing = body.goal ~= nil and body.speed == s.moves.byId.charge.dash
					if body.striking or dashing or (agent.windUpEnds and world.now < agent.windUpEnds) then
						local goal = body.goal
						expect(not world.brain.push(body, player, 3), template .. ": a begun blow goes on")
						expect(body.goal == goal, "nothing changed")
						local kind = if body.striking then "blow" elseif dashing then "dash" else "tell"
						seen[kind] = (seen[kind] or 0) + 1
					elseif agent.committed and world.now - ended < 0.35 and openAt == nil then
						openAt = world.now
						expect(world.brain.push(body, player, 3), template .. ": open after the blow")
						seen.open = (seen.open or 0) + 1
					end
				end)
			end
			local seen: any = {}
			for seed = 1, 8 do
				fight("Bandit", seed, 8, seen)
				fight("WildBoar", seed, 18, seen)
			end
			for _, kind in ipairs({ "blow", "dash", "tell", "open" }) do
				expect((seen[kind] or 0) >= 3, kind .. ": " .. tostring(seen[kind]))
			end
		end,
	},
	{
		name = "knockback: no blow and no decision while it is pushed",
		run = function(s)
			for seed = 1, 6 do
				local world = s.world({ seed = seed })
				local body = world.enemy("OrcRaider", 0, 0, { post = camp(200) })
				local player = world.player(5, 0)
				local pushedAt, count = -math.huge, 0
				world.run(15, function()
					if world.brain.push(body, player, 2) then
						pushedAt = world.now
						count += 1
					elseif world.now - pushedAt < s.knockback.SHOVE_SECONDS then
						expect(not body.striking and body.speed == s.knockback.SPEED, "busy sliding")
					end
				end)
				expect(count >= 5, "pushes: " .. count)
			end
		end,
	},
	{
		name = "knockback: at the same place it goes backwards; bad numbers and unknown bodies change nothing",
		run = function(s)
			local world = s.world()
			local body = world.enemy("Bandit", 0, 0, { post = camp(90, { duty = "sentry" }) })
			local brain = world.brain
			local nan = 0 / 0
			for _, from in
				ipairs({
					{ x = nan, y = 0, z = 0 },
					{ x = 0, y = 0, z = nan },
					{ x = math.huge, y = 0, z = 0 },
					{ x = 0, y = 0, z = -math.huge },
					{},
				} :: { any })
			do
				expect(brain.push(body, from, 2) == false, "place")
			end
			expect(brain.push(body, nil, 2) == false and brain.push(body, "x", 2) == false)
			for _, studs in ipairs({ nan, math.huge, -math.huge, "2" } :: { any }) do
				expect(brain.push(body, { x = 4, y = 0, z = 0 }, studs) == false, "studs")
			end
			expect(brain.push(body, { x = 4, y = 0, z = 0 }, nil) == false)
			expect(brain.push({}, { x = 4, y = 0, z = 0 }, 2) == false, "unknown body")
			body.lookX, body.lookZ = 0, 0
			expect(brain.push(body, { x = 0, y = 3, z = 0 }, 2) == false, "no direction at all")
			expect(body.goal == nil and body.x == 0, "nothing changed")
			body.lookX, body.lookZ = 0, 1
			expect(brain.push(body, { x = 0, y = 3, z = 0 }, 2) == true)
			world.run(0.2)
			expect(math.abs(body.z + 2) < 0.01 and body.x == 0 and body.lookZ > 0.99, "backwards")
		end,
	},
	{
		name = "knockback: an enemy hit as fast as the quickest weapons can still lands its blows",
		run = function(s)
			for _, template in ipairs({ "Bandit", "OrcRaider", "Skeleton", "Goblin", "Wolf" }) do
				for _, every in ipairs({ 0.45, 0.6 }) do
					local landed, pushes = 0, 0
					for seed = 1, 4 do
						local world = s.world({ seed = seed * 7 })
						local body = world.enemy(template, 0, 0, { post = camp(400) })
						local player = world.player(6, 0)
						local nextHit = world.now + 1
						world.run(25, function(dt)
							-- Stays at it: follows up to sword range.
							local gap = dist(player, body)
							if gap > 5 then
								local step = math.min(16 * dt, gap - 5)
								player.x += (body.x - player.x) / gap * step
								player.z += (body.z - player.z) / gap * step
							end
							if world.now >= nextHit and gap <= 9 then
								nextHit += every
								world.brain.struck(body, player.id)
								if world.brain.push(body, player, 2) then
									pushes += 1
								end
							end
						end)
						for _, blow in ipairs(world.blows) do
							landed += if blow.lands then 1 else 0
						end
					end
					local label = template .. " hit every " .. every .. " s: " .. landed .. " blows"
					expect(pushes >= 20, label .. ", pushes " .. pushes)
					-- Without any push about 40 to 65 land in these 100 s; without the immunity only about 30.
					expect(landed >= 36, label)
				end
			end
		end,
	},
	{
		name = "knockback: an enemy that dies or is put away while it is pushed leaves nothing behind",
		run = function(s)
			for _, died in ipairs({ true, false }) do
				local world = s.world()
				local body = world.enemy("Bandit", 0, 0, { group = "camp", post = camp() })
				local comrade = world.enemy("Bandit", 10, 0, { group = "camp", post = camp() })
				local from = { x = 4, y = 0, z = 0 }
				expect(world.brain.push(body, from, 2))
				world.brain.forget(body, died)
				world.brain.step(body)
				expect(not world.brain.push(body, from, 2) and world.brain.agentOf(body) == nil)
				world.run(1)
				expect(#comrade.agent.group.members == 1)
				-- The same body again, e.g. a camp that wakes up: no push and no immunity left over.
				world.brain.adopt(body, { template = "Bandit", sight = 45, walkSpeed = 12, post = camp() })
				expect(world.brain.push(body, from, 2))
			end
		end,
	},
	{
		name = "enemy mind wiring: only the host touches Roblox, blows stay in Mobs, the mind is installed at boot",
		run = function(s)
			local function has(text: string, needle: string): boolean
				return string.find(text, needle, 1, true) ~= nil
			end
			for _, name in ipairs(s.pureFiles) do
				local text = s.read("src/server/" .. name .. ".luau")
				for _, word in ipairs({
					"game:",
					"workspace",
					"Instance.new",
					"Vector3",
					"os.clock",
					"math.random",
					"task.",
				}) do
					expect(not has(text, word), name .. " must stay pure: " .. word)
				end
			end
			local host = s.read("src/server/EnemyHost.luau")
			expect(
				not has(host, "TakeDamage") and has(host, "mobs.strike(model, player, move, direction)"),
				"damage in Mobs only"
			)
			expect(
				has(host, 'sneaking = character:GetAttribute("EldoriaSneaking") == true')
					and has(host, "if sneaking then SNEAK_LOWER else 0"),
				"a crouched player is read from the server attribute and seen along a lowered ray"
			)
			expect(has(host, "pcall(route.ComputeAsync"), "a failing path service is no error")
			-- ComputeAsync yields; the enemy may be gone afterwards, so check before the next rootHeight(model).
			local computed = string.find(host, "pcall(route.ComputeAsync", 1, true)
			local guard = computed and string.find(host, "if not standing(model) then", computed, true)
			local height = computed and string.find(host, "rootHeight(model)", computed, true)
			expect(guard and height and guard < height, "path re-checks the enemy after ComputeAsync")
			local server = s.read("src/server/EldoriaServer.server.luau")
			local mind = string.find(server, "SurvivorCorePort.setEnemyMind(", 1, true)
			local maker = string.find(server, "local function makeEnemy(", 1, true)
			expect(mind and maker and mind < maker, "installed before the first enemy")
			local mobs = s.read("src/shared/SurvivorCore/systems/Mobs.luau")
			expect(has(mobs, "pcall(brain[what], ...)"), "a mistake of the mind stops no hit and no death")
			-- Every bark the mind can say has words for at least one voice, and every voice has an alarm.
			for _, voice in ipairs({ "human", "goblin", "undead", "orc", "dwarf", "elf" }) do
				expect(s.loc.CATALOG["enemy." .. voice .. ".alarm1"], voice)
			end
			local sources = s.read("src/server/EnemyBrain.luau") .. s.read("src/server/EnemyTactics.luau")
			for bark in string.gmatch(sources, 'say%("(%a+)"') do
				expect(s.loc.CATALOG["enemy.human." .. bark .. "1"], "no words for " .. bark)
			end
		end,
	},
}

return cases
