--!strict
-- Unit tests for the pure creature body motion (CreatureMotion) plus source-text guards for the client
-- and server wiring. Runtime behaviour is not verified in Studio.
-- Subject: { motion = CreatureMotion module, io = { read } }.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"
local SERVER = "src/server/EldoriaServer.server.luau"
local DT = 1 / 60

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local function newOut(): any
	return { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 }
end

-- Runs n frames with a constant speed/health/cue and returns the last pose.
local function run(m: any, st: any, kind: string, n: number, speed: number, health: number, cue: any?): any
	local out = newOut()
	for _ = 1, n do
		m.Step(st, kind, DT, speed, health, cue, out)
	end
	return out
end

local function near(a: number, b: number, tol: number): boolean
	return math.abs(a - b) <= tol
end

local cases: { Case } = {
	{
		name = "idle breathes and sways, stays small and never dips below 0",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			local out = newOut()
			local maxY, maxRz = 0, 0
			for _ = 1, 600 do
				m.Step(st, "biped", DT, 0, 100, nil, out)
				assert(out.y >= 0, "idle y >= 0")
				maxY = math.max(maxY, out.y)
				maxRz = math.max(maxRz, math.abs(out.rz))
			end
			assert(maxY > 0.01 and maxY < 0.1, "breathing visible but small: " .. maxY)
			assert(maxRz > 0.3 and maxRz < 3, "sway visible but small: " .. maxRz)
		end,
	},
	{
		name = "walk adds bob, forward lean and roll; phase follows distance",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			local out = newOut()
			local maxY = 0
			for _ = 1, 120 do
				m.Step(st, "biped", DT, 6, 100, nil, out)
				maxY = math.max(maxY, out.y)
			end
			assert(maxY > 0.08, "walk bob larger than idle: " .. maxY)
			assert(out.rx < -3, "forward lean (-rx): " .. out.rx)
			local a = m.NewState(0)
			local b = m.NewState(0)
			run(m, a, "biped", 60, 3, 100)
			run(m, b, "biped", 30, 6, 100)
			assert(near(a.phase, b.phase, 1e-9), "same distance, same phase")
		end,
	},
	{
		name = "hit flinch follows a health drop, is bounded and returns to rest",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			local base = run(m, st, "biped", 30, 0, 100)
			local out = newOut()
			m.Step(st, "biped", DT, 0, 80, nil, out)
			local peak = 0
			for _ = 1, 10 do
				m.Step(st, "biped", DT, 0, 80, nil, out)
				peak = math.max(peak, out.rx - base.rx)
			end
			assert(peak > 2 and peak < 12, "flinch pitch back, bounded: " .. peak)
			run(m, st, "biped", 120, 0, 80)
			assert(st.hitValue < 1e-6 and st.hitEnergy == 0, "flinch decays")
			-- healing does not flinch
			local before = st.hitEnergy
			m.Step(st, "biped", DT, 0, 100, nil, out)
			assert(st.hitEnergy == before, "heal is no hit")
		end,
	},
	{
		name = "death topples in about 1 s, stays down, never sinks, no reset",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			run(m, st, "biped", 10, 0, 100)
			local out = newOut()
			local prev = 0
			for i = 1, 60 do
				m.Step(st, "biped", DT, 0, 0, nil, out)
				assert(out.y >= 0, "no sinking")
				assert(out.rx <= prev + 1e-9, "monotone topple")
				prev = out.rx
				if i == 30 then
					assert(out.rx < -20 and out.rx > -80, "mid topple: " .. out.rx)
				end
			end
			assert(out.rx < -85, "down after 1 s: " .. out.rx)
			local final = out.rx
			for _ = 1, 300 do
				m.Step(st, "biped", DT, 5, 0, nil, out)
			end
			assert(near(out.rx, final, 1e-9), "stays down, speed ignored")
			-- health back above 0 does not revive
			m.Step(st, "biped", DT, 0, 50, nil, out)
			assert(near(out.rx, final, 1e-9) and st.dead, "latched")
		end,
	},
	{
		name = "priority: death overrides an active attack cue",
		run = function(s)
			local m = s.motion
			local cue = { x = 0, y = 0.4, z = -0.8, rx = -12, ry = 0, rz = 0 }
			local st = m.NewState(0)
			run(m, st, "biped", 5, 0, 100, cue)
			local out = run(m, st, "biped", 80, 0, 0, cue)
			assert(near(out.z, 0, 1e-6) and near(out.y, 0, 1e-6), "cue faded out")
			assert(out.rx < -85, "topple wins")
		end,
	},
	{
		name = "attack cue is added over damped walk and blends without a jump",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			local out = newOut()
			for _ = 1, 60 do
				m.Step(st, "biped", DT, 6, 100, nil, out)
			end
			local cue = { x = 0, y = 0, z = -0.8, rx = 0, ry = 0, rz = 0 }
			local before = out.z
			m.Step(st, "biped", DT, 6, 100, cue, out)
			assert(near(out.z, before - 0.8, 1e-6), "cue z added")
			local leanNoCue = run(m, m.NewState(0), "biped", 60, 6, 100).rx
			local st2 = m.NewState(0)
			run(m, st2, "biped", 60, 6, 100)
			local zero = { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 }
			local leanCue = run(m, st2, "biped", 60, 6, 100, zero).rx
			assert(math.abs(leanCue) < math.abs(leanNoCue), "base damped during attack")
		end,
	},
	{
		name = "blend weights are smooth: no frame step above a small bound",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			local out = newOut()
			local last = newOut()
			for i = 1, 240 do
				local speed = if i > 60 and i < 150 then 6 else 0
				local hp = if i < 120 then 100 else 90
				local cue = if i > 180 then { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 } else nil
				m.Step(st, "biped", DT, speed, hp, cue, out)
				if i > 1 then
					assert(math.abs(out.rx - last.rx) < 3, "rx jump at frame " .. i)
					assert(math.abs(out.y - last.y) < 0.1, "y jump at frame " .. i)
				end
				last.rx, last.y = out.rx, out.y
			end
		end,
	},
	{
		name = "quadrupeds: smaller bob, side roll on death instead of pitch",
		run = function(s)
			local m = s.motion
			assert(m.KindFor("Wolf", nil) == "quad" and m.KindFor("GiantRat", nil) == "quad", "kind by type")
			assert(m.KindFor("WildBoar", nil) == "quad" and m.KindFor("Goblin", "biped") == "biped", "boar")
			assert(m.KindFor(nil, "quad") == "quad" and m.KindFor(nil, nil) == "biped", "kind by archetype")
			local function maxBob(kind: string): number
				local st = m.NewState(0)
				local out = newOut()
				local top = 0
				for _ = 1, 120 do
					m.Step(st, kind, DT, 6, 100, nil, out)
					top = math.max(top, out.y)
				end
				return top
			end
			assert(maxBob("quad") < maxBob("biped"), "quad bob smaller")
			local out = run(m, m.NewState(0), "quad", 90, 0, 0)
			assert(out.rz > 80 and near(out.rx, 0, 1e-9), "side roll, no pitch: " .. out.rz)
			assert(out.y >= 0, "no sinking")
		end,
	},
	{
		name = "non-finite input is ignored and output stays finite; no allocation of the out table",
		run = function(s)
			local m = s.motion
			local st = m.NewState(0)
			local out = newOut()
			local ret = m.Step(st, "nope", 0 / 0, math.huge, 0 / 0, nil, out)
			assert(ret == out, "fills and returns out")
			for _, f in ipairs({ "x", "y", "z", "rx", "ry", "rz" }) do
				local v = out[f]
				assert(v == v and math.abs(v) < 1e6, "finite " .. f)
			end
			assert(not st.dead, "NaN health is not death")
		end,
	},
	{
		name = "source guards: client composes one Body write; server anchors the corpse",
		run = function(s)
			local client = s.io.read(CLIENT)
			assert(find(client, "CreatureMotion.Step(", 1), "client uses CreatureMotion.Step")
			assert(find(client, "CreatureCue.Sample(", 1), "attack cue kept")
			local body = client:sub(find(client, "local function stepBody(", 1) :: number)
			body = body:sub(1, find(body, '-- "Parts" rig', 1) :: number)
			local _, writes = string.gsub(body, "motor%.Transform =", "")
			assert(writes == 1, "stepBody: exactly one Transform write")
			assert(find(client, "state.style ~= RIG_BODY", 1), "dead Body rigs stay tracked")
			local server = s.io.read(SERVER)
			local died = server:sub(find(server, "humanoid.Died:Connect(function()", 1) :: number)
			local anchor = find(died, "root.Anchored = true", 1)
			local killer = find(died, "if killer then", 1)
			assert(anchor and killer and anchor < killer, "anchor before and outside the killer block")
			assert(find(died, "root.AssemblyLinearVelocity = Vector3.zero", 1), "velocity zeroed")
		end,
	},
}

return cases
