--!strict
-- What the moves of an enemy look like (CreatureMoves), which move Mobs publishes, and the combos of the mind: data,
-- limits of a turn and its pauses, with the real modules in EnemyWorld. No Studio execution.
-- Subject: { looks, cue, pose, moves, personalities, world, profiles, roblox, read, piece }.
type Case = { name: string, run: (any) -> () }

local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"
local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"
local SHOWN = { "strike", "quick", "heavy", "sweep", "charge" }

local function expect(condition: any, message: string)
	assert(condition, message)
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	assert(first, "missing: " .. from)
	local last = string.find(text, to, first, true)
	assert(last, "missing end of: " .. from)
	return string.sub(text, first, last - 1)
end

local function parts(s: any, move: any, elapsed: number, windup: number): any
	local pose = {}
	s.pose.Sample(0, 0, 0, 0, pose)
	s.looks.ApplyPose(move, elapsed, windup, pose)
	return pose
end

-- Root offset and weapon arm of a Body rig as one list of numbers.
local function body(s: any, move: any, elapsed: number, windup: number): any
	local cue = s.cue.Sample("biped", elapsed, windup)
	s.looks.AdjustCue(move, elapsed, windup, cue)
	local shoulder, wrist = s.cue.SampleArm("swing", elapsed, windup, 60)
	cue.shoulder, cue.wrist, cue.yaw = s.looks.AdjustArm(move, elapsed, windup, shoulder, wrist)
	return cue
end

local function poseGap(a: any, b: any): number
	local gap = 0
	for name, angles in pairs(a) do
		for _, axis in ipairs({ "x", "y", "z" }) do
			gap = math.max(gap, math.abs(angles[axis] - b[name][axis]))
		end
	end
	return gap
end

local function gapOf(a: any, b: any): number
	local gap = 0
	for key, value in pairs(a) do
		gap = math.max(gap, math.abs(value - b[key]))
	end
	return gap
end

-- Mobs from its wind-up on, on fakes. Returns Mobs, the mob, a log of what the clients get, and how to end a blow.
local function mobs(s: any): (any, any, { string }, () -> ())
	local log: { string } = {}
	local V, C = s.roblox.Vector3, s.roblox.CFrame
	local model: any = {}
	function model.SetAttribute(_self: any, name: string, value: any)
		table.insert(log, name .. "=" .. tostring(value))
	end
	local root = { Position = V.new(0, 0, 0), CFrame = C.new(0, 0, 0) }
	local state: any = { model = model, attackWindup = 0.35, attackReach = 2, attackDamage = 10 }
	local function noop() end
	local source = slice(s.read(MOBS), "-- What the clients may know of a move.", "function Mobs.isStriking(")
	local Mobs = s.piece(source .. "\nreturn Mobs", {
		Mobs = {},
		activeMobs = { [model] = state },
		mobRoot = function()
			return root
		end,
		playMobAnim = noop,
		resolveWindup = noop,
		task = { delay = noop },
		Hooks = {
			run = function(name: string)
				table.insert(log, name)
			end,
		},
		Vector3 = V,
		CFrame = C,
	})
	return Mobs, model, log, function()
		state.winding = false
	end
end

local function playerAt(s: any): any
	local root = { Position = s.roblox.Vector3.new(4, 0, 0) }
	return {
		Character = {
			FindFirstChild = function()
				return root
			end,
		},
	}
end

-- Every turn of one enemy in front of a player: { blows = { { at, ended, move } }, over }. `ended` is the exact moment
-- the blow is decided, `over` the step in which the enemy may act again.
local function turns(
	s: any,
	template: string,
	personality: any,
	seed: number,
	x: number,
	seconds: number
): any
	local world = s.world({ seed = seed })
	local enemy = world.enemy(template, 0, 0, {
		post = { x = 0, y = 0, z = 0, radius = 200, duty = "wander", loop = true },
	})
	enemy.agent.base, enemy.agent.personality = personality, personality
	world.player(x, 0)
	local out, turn, counted = {}, nil :: any, 0
	world.run(seconds, function()
		-- What happened in the step before.
		while counted < #world.blows do
			counted += 1
			local blow = world.blows[counted]
			turn = turn or { blows = {} }
			table.insert(
				turn.blows,
				{ at = blow.at, ended = blow.at + (blow.move.windup or 0.35), move = blow.move }
			)
		end
		if turn and not enemy.agent.committed then
			turn.over = world.now - 0.2
			table.insert(out, turn)
			turn = nil
		end
	end)
	return out
end

local function checkTurn(s: any, turn: any, label: string)
	local M = s.moves
	local damage = 0
	for index, blow in ipairs(turn.blows) do
		damage += blow.move.damage
		local before = turn.blows[index - 1]
		if before then
			expect(blow.at - before.ended >= 0.35 - 1e-6, label .. ": pause " .. blow.at - before.ended)
			expect(not blow.move.dash and not blow.move.feint, label .. ": follow-up " .. blow.move.id)
		end
	end
	expect(#turn.blows <= 3 and #turn.blows <= M.MAX_BLOWS, label .. ": blows " .. #turn.blows)
	expect(damage <= 2.5 + 1e-6, label .. ": damage " .. damage)
	local last = turn.blows[#turn.blows]
	expect(
		turn.over - last.ended >= last.move.recover - 1e-6,
		label .. ": open for " .. turn.over - last.ended
	)
end

-- An enemy that always goes on with this combo after this opener.
local function always(personality: any, opener: string, combo: any): any
	local out = table.clone(personality)
	out.moves = { [opener] = 1 }
	out.combo = 1
	out.combos = if combo then { combo } else nil
	out.flees = 0
	out.phases = {}
	return out
end

local function everyPersonality(s: any, each: (string, any) -> ())
	local P = s.personalities
	for name, personality in pairs(P.byTemplate) do
		each(name, personality)
	end
	for name, boss in pairs(P.byBoss) do
		for index = 1, #boss.phases + 1 do
			local phase = index - 1
			each(name .. " " .. phase, P.inPhase(boss, phase))
		end
	end
end

local cases: { Case } = {
	{
		name = "creature moves: at every key moment the five moves are clearly different, on both kinds of rig",
		run = function(s)
			for _, windup in ipairs({ 0.3, 0.8 }) do
				for i, a in ipairs(SHOWN) do
					for j = i + 1, #SHOWN do
						local b = SHOWN[j]
						local label = a .. "/" .. b .. " at " .. windup
						local drawn = windup * s.cue.DrawFraction
						expect(
							poseGap(parts(s, a, drawn, windup), parts(s, b, drawn, windup)) >= 25,
							label .. ": drawn (Parts)"
						)
						expect(
							gapOf(body(s, a, drawn, windup), body(s, b, drawn, windup)) >= 12,
							label .. ": drawn (Body)"
						)
						expect(
							poseGap(parts(s, a, windup, windup), parts(s, b, windup, windup)) >= 10,
							label .. ": hit (Parts)"
						)
					end
				end
			end
		end,
	},
	{
		name = "creature moves: the hit frame is the end of the wind-up, nothing jumps, and it ends in the rest pose",
		run = function(s)
			local L = s.looks
			for _, windup in ipairs({ 0.3, 0.35, 0.95 }) do
				local d, h, f = L.Weights(windup, windup)
				expect(d == 0 and h == 1 and f == 0, "hit frame at the end of the wind-up")
				local duration = s.cue.Duration(windup)
				for _, move in ipairs(SHOWN) do
					local hit = parts(s, move, windup, windup)
					for name, frames in pairs(L.Looks[move].joints) do
						expect(table.find(s.pose.Joints, name), move .. ": joint " .. name)
						expect(math.abs(hit[name].x - frames.hit.x) < 1e-6, move .. ": hit " .. name)
					end
					local arm = body(s, move, windup, windup)
					expect(
						math.abs(arm.shoulder - 60) < 1e-6 and math.abs(arm.yaw) < 1e-6,
						move .. ": weapon in front"
					)
					local lastPose, lastBody = parts(s, move, 0, windup), body(s, move, 0, windup)
					expect(poseGap(lastPose, parts(s, nil, 0, windup)) == 0, move .. ": starts at rest")
					for index = 1, 1000 do
						local elapsed = duration * index / 1000
						local pose, whole = parts(s, move, elapsed, windup), body(s, move, elapsed, windup)
						expect(poseGap(pose, lastPose) < 5 and gapOf(whole, lastBody) < 5, move .. ": jump")
						lastPose, lastBody = pose, whole
					end
					expect(poseGap(lastPose, parts(s, nil, 0, windup)) < 1e-6, move .. ": ends at rest")
					expect(gapOf(lastBody, body(s, nil, 0, windup)) < 1e-6, move .. ": ends at rest (Body)")
				end
			end
			for _, bad in ipairs({ -1, 0, 0 / 0, math.huge, "x" } :: { any }) do
				local d, h, f = L.Weights(bad, 0.35)
				expect(d == 0 and h == 0 and f == 0, "no pose at " .. tostring(bad))
			end
		end,
	},
	{
		name = "creature moves: an unknown or missing move changes nothing, and nothing is called a feint",
		run = function(s)
			for _, move in ipairs({ "feint", "nonsense", 3, false } :: { any }) do
				expect(not s.looks.Has(move), tostring(move))
				for _, elapsed in ipairs({ 0.2, 0.35, 0.5 }) do
					expect(
						poseGap(parts(s, move, elapsed, 0.35), parts(s, nil, 0, 0.35)) == 0,
						"pose of " .. tostring(move)
					)
					local plain = s.cue.Sample("biped", elapsed, 0.35)
					plain.shoulder, plain.wrist = s.cue.SampleArm("swing", elapsed, 0.35, 60)
					plain.yaw = 0
					expect(gapOf(body(s, move, elapsed, 0.35), plain) == 0, "cue of " .. tostring(move))
					expect(
						gapOf(body(s, "strike", elapsed, 0.35), plain) < 1e-9,
						"a strike is the cue as it is"
					)
				end
			end
			for id, move in pairs(s.moves.byId) do
				expect(move.feint or s.looks.Has(id), "no look for " .. id)
			end
		end,
	},
	{
		name = "creature moves: a blow that begins during the end of the last one takes over without a jump",
		run = function(s)
			local L = s.looks
			local windup, restart = 0.3, 0.3 + s.moves.MIN_RECOVER
			expect(restart < s.cue.Duration(windup), "the last blow is still visible: this test is needed")
			expect(
				L.RestartWeight(-1) == 0 and L.RestartWeight(0) == 0 and L.RestartWeight(9) == 1,
				"borders"
			)
			expect(L.RestartSeconds < s.moves.MIN_WARNING * s.cue.DrawFraction, "over before the draw ends")
			for _, first in ipairs(SHOWN) do
				for _, second in ipairs(SHOWN) do
					for _, seen in ipairs({ 0, 0.1 }) do -- the client hears of it later than it began
						local from = {}
						L.CopyPose(parts(s, first, restart, windup), from)
						local fromBody = body(s, first, restart, windup)
						local lastPose, lastBody = from, fromBody
						for index = 0, 100 do
							local t = index * 0.003
							local pose, whole =
								parts(s, second, seen + t, windup), body(s, second, seen + t, windup)
							L.MixPose(pose, from, L.RestartWeight(t))
							L.Mix(whole, fromBody, L.RestartWeight(t))
							expect(
								poseGap(pose, lastPose) < 9 and gapOf(whole, lastBody) < 9,
								first .. " -> " .. second .. ": jump at " .. t
							)
							lastPose, lastBody = pose, whole
						end
					end
				end
			end
			local client = s.read(CLIENT)
			local latch = slice(client, "local function latchBlow(", "\nend\n")
			expect(has(latch, "if stamp ~= state.stamp then"), "read when the stamp changes")
			for _, name in ipairs({ "AttackStamp", "AttackMove" }) do
				local _, reads = string.gsub(client, 'GetAttribute%("' .. name .. '"', "")
				expect(reads == 1 and has(latch, name), name .. " is read in latchBlow only")
			end
		end,
	},
	{
		name = "attack move: Mobs publishes it before the hook that stamps the blow, and never says feint",
		run = function(s)
			local player = playerAt(s)
			for id, move in pairs(s.moves.byId) do
				local Mobs, model, log = mobs(s)
				expect(Mobs.strike(model, player, move), id .. " begins")
				local shown = if id == "feint" then "strike" else id
				local published = table.find(log, "AttackMove=" .. shown)
				local hook = table.find(log, "mob:windup")
				expect(published and hook and published < hook, id .. ": " .. table.concat(log, " "))
			end
			-- The fake and the real blow of a feint look like strikes with the same wind-up.
			local feint = s.moves.byId.feint
			local Mobs, model, log = mobs(s)
			Mobs.feint(model, player, feint.windup)
			local fake = table.concat(log, " ")
			table.clear(log)
			expect(Mobs.strike(model, player, feint), "the real blow")
			local real = table.concat(log, " ")
			local Plain, plainModel, plainLog = mobs(s)
			Plain.strike(plainModel, player, { id = "strike", windup = feint.windup })
			expect(fake == real and real == table.concat(plainLog, " "), fake .. " / " .. real)
			expect(not has(fake, "feint"), "secret")
			-- A move without an id clears the old one: today's swing.
			local Bare, bareModel, bareLog, ended = mobs(s)
			Bare.strike(bareModel, player, { id = "heavy" })
			ended()
			Bare.strike(bareModel, player, {})
			expect(table.find(bareLog, "AttackMove=nil"), "cleared")
			local _, stamps = string.gsub(s.read(MOBS), '"AttackStamp"', "")
			expect(stamps == 0, "the port alone stamps")
		end,
	},
	{
		name = "combos: only known moves that can follow a blow, and every combo in the data can be played out",
		run = function(s)
			local M = s.moves
			local function combo(...: any): any
				return { { weight = 1, moves = { ... } } }
			end
			expect(M.problem({ strike = 1 }, nil) == nil, "moves alone")
			expect(M.problem({ strike = 1 }, combo("quick", "strike")) == nil, "a good combo")
			for _, bad in
				ipairs({
					{},
					combo(),
					combo("nonsense"),
					combo("charge"),
					combo("feint"),
					combo("quick", "quick", "quick"),
					combo("heavy", "sweep"),
					{ { weight = 0, moves = { "quick" } } },
					{ { weight = 0 / 0, moves = { "quick" } } },
					{ { moves = { "quick" } } },
					{ { weight = 1 } },
					"quick",
				} :: { any })
			do
				expect(M.problem({ strike = 1 }, bad) ~= nil, "a bad combo passed")
			end
			expect(M.problem({ stirke = 1 }, nil) ~= nil, "unknown move key")
			expect(M.problem({ strike = -1 }, nil) ~= nil, "bad weight of a move")
			local count = 0
			everyPersonality(s, function(name, p)
				expect(M.problem(p.moves, p.combos) == nil, name)
				for index, entry in ipairs(p.combos or {}) do
					count += 1
					local whole = false
					for opener in pairs(p.moves) do
						local damage = M.byId[opener].damage
						for _, id in ipairs(entry.moves) do
							damage += M.byId[id].damage
						end
						whole = whole or damage <= M.MAX_TURN_DAMAGE + 1e-6
					end
					expect(whole, name .. ": combo " .. index .. " never comes to its end")
				end
			end)
			expect(count >= 12, "combos: " .. count)
			for _, name in ipairs({
				"Bandit",
				"OrcRaider",
				"DwarfOutlaw",
				"ElfRogue",
				"Goblin",
				"Skeleton",
				"Zombie",
				"SkeletonArcher",
				"OrcShaman",
				"ShadowCultist",
				"Necromancer",
				"AxeKnight",
			}) do
				local p = s.personalities.byTemplate[name]
				expect(p.combos and #p.combos >= 2 and p.combo > 0, name .. " has combos")
			end
			local two = { { weight = 1, moves = { "quick" } }, { weight = 3, moves = { "heavy" } } }
			expect(M.pickCombo(two, 0) == two[1] and M.pickCombo(two, 0.2) == two[1], "by weight")
			expect(M.pickCombo(two, 0.3) == two[2] and M.pickCombo(two, 1) == two[2], "by weight")
			-- Phases may change them; without a change they stay.
			local base = table.clone(s.personalities.byTemplate.Bandit)
			base.phases = { { below = 0.5, combos = two }, { below = 0.2 } } :: { any }
			expect(s.personalities.inPhase(base, 1).combos == two, "changed by a phase")
			expect(s.personalities.inPhase(base, 2).combos == two, "kept by the next one")
			expect(base.combos ~= two, "the original stays")
		end,
	},
	{
		name = "combos: whatever opens, in every phase, a turn keeps its limits, its pauses and its open end",
		run = function(s)
			local played, full = 0, 0
			everyPersonality(s, function(name, p)
				local template = string.match(name, "^%a+$") or "Bandit"
				for opener in pairs(p.moves) do
					local x = if s.moves.byId[opener].dash then 16 else 4
					for index, combo in ipairs(p.combos or { false :: any }) do
						local label = name .. " " .. opener .. " " .. index
						local seen = turns(s, template, always(p, opener, combo), 3, x, 12)
						for _, turn in ipairs(seen) do
							checkTurn(s, turn, label)
							played += if #turn.blows > 1 then 1 else 0
							full += if #turn.blows == 3 then 1 else 0
						end
					end
				end
			end)
			expect(played >= 60 and full >= 8, "too little seen: " .. played .. ", " .. full)
		end,
	},
	{
		name = "combos: in ordinary fights they happen, keep the limits, and never more than two turns in a row",
		run = function(s)
			local long = 0
			for name, p in pairs(s.personalities.byTemplate) do
				for seed = 1, 6 do
					local row = 0
					for _, turn in ipairs(turns(s, name, p, seed * 11, 5, 25)) do
						checkTurn(s, turn, name)
						row = if #turn.blows > 1 then row + 1 else 0
						expect(row <= 2, name .. ": combos in a row")
						long += if p.combos and #turn.blows > 1 then 1 else 0
					end
				end
			end
			expect(long >= 10, "combos seen: " .. long)
		end,
	},
	{
		name = "combos: refused, out of reach, behind its back, pushed or without a target it ends and stands open",
		run = function(s)
			local combo = { weight = 1, moves = { "quick", "strike" } }
			-- What happens right after the first blow has been decided.
			local ends: { [string]: (any, any, any) -> () } = {
				refused = function(_world, enemy, _player)
					enemy.agent.strike = function()
						return false
					end
				end,
				away = function(_world, _enemy, player)
					player.x = 30
				end,
				behind = function(_world, enemy, _player)
					enemy.agent.look = function() end
					enemy.lookPoint = nil
					enemy.lookX, enemy.lookZ = -enemy.lookX, -enemy.lookZ
				end,
				pushed = function(world, enemy, player)
					expect(world.brain.push(enemy, player, 2), "pushed while it stands open")
				end,
				gone = function(_world, _enemy, player)
					player.alive = false
				end,
				nothing = function() end,
			}
			for name, act in pairs(ends) do
				local world = s.world({ seed = 5 })
				local enemy = world.enemy("Bandit", 0, 0, {
					post = { x = 0, y = 0, z = 0, radius = 200, duty = "wander", loop = true },
				})
				local p = always(s.personalities.byTemplate.Bandit, "quick", combo)
				enemy.agent.base, enemy.agent.personality = p, p
				local player = world.player(4, 0)
				local done, over = false, nil :: number?
				world.run(12, function()
					if not done and #world.blows == 1 and not enemy.striking then
						done = true
						act(world, enemy, player)
					elseif done and not over and not enemy.agent.committed then
						over = world.now - 0.2
						-- Only this turn counts.
						local count = #world.blows
						expect(count == (if name == "nothing" then 3 else 1), name .. ": blows " .. count)
						local last = world.blows[count]
						expect(
							over - last.at - (last.move.windup or 0.35) >= last.move.recover - 1e-6,
							name .. ": stands open"
						)
					end
				end)
				expect(done and over, name .. ": the turn came to its end")
			end
		end,
	},
}

return cases
