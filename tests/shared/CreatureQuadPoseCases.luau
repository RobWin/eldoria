--!strict
-- Unit tests for the per-RigKind joint lists, the quadruped gait sampler and the Biped regression
-- goldens (captured from CreaturePose.Sample before the Quad code was added).
-- Subject: { pose = CreaturePose module, io = { read } }.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"
local TOL = 1e-9

local EXPECTED_QUAD = {
	"Root",
	"Neck",
	"Tail1",
	"Tail2",
	"Shoulder_FL",
	"Shoulder_FR",
	"Hip_BL",
	"Hip_BR",
	"Knee_FL",
	"Knee_FR",
	"Knee_BL",
	"Knee_BR",
	"Jaw",
}

-- name -> {args..., rootOffset, then joint x values by name}
local GOLDEN: { { args: { number }, off: number, x: { [string]: number } } } = {
	{
		args = { 1.7, 0.6, 0.3, 4.2 },
		off = -0.002362688408,
		x = {
			Neck = -8.426506573368,
			Shoulder_L = 26.992224790669,
			Shoulder_R = 68.479715045544,
			Hip_L = 26.321088703418,
			Hip_R = -21.258588703418,
			Waist = 0.512759344853,
			Elbow_L = 47.618184323817,
			Elbow_R = 10.122091443917,
			Knee_L = -24.75,
			Knee_R = -13.215320940825,
			Wrist_R = -62.34375,
		},
	},
	{
		args = { 0, 0, 0, 0 },
		off = 0,
		x = { Neck = 0.841470984808, Elbow_L = 0.75, Elbow_R = 0.75 },
	},
	{
		args = { 5.3, 1, 0.7, 9.1 },
		off = -0.055366525297,
		x = {
			Neck = -5,
			Shoulder_L = 29.151744191135,
			Shoulder_R = 27.348255808865,
			Hip_L = 1.932122087753,
			Hip_R = 1.067877912247,
			Elbow_L = 36.829069768896,
			Elbow_R = 26.08066860556,
			Knee_L = -26.37530486606,
			Knee_R = -13,
			Wrist_R = -52.5,
		},
	},
	{
		args = { 2.2, 0.2, 0.95, 1.1 },
		off = 0.001516717574,
		x = {
			Neck = 0.315393996835,
			Shoulder_L = -2.988953179078,
			Shoulder_R = 6.734102706564,
			Hip_L = 5.147939159033,
			Hip_R = -5.029883603477,
			Waist = 0.970195684584,
			Knee_L = -2.903703703704,
			Knee_R = -5.282081079919,
			Wrist_R = -8.239583333333,
		},
	},
	{
		args = { 12.5, 0.8, 0, 3 },
		off = -0.007470545997,
		x = {
			Neck = -0.196490522525,
			Shoulder_L = 1.418550781099,
			Hip_L = -1.538668018548,
			Elbow_R = 32.373375264675,
			Knee_L = -27.959488336886,
			Wrist_R = -28,
		},
	},
}

local function quad(pose: any, walk: any, move: any, attack: any, idle: any): ({ [string]: any }, number)
	local out: { [string]: any } = {}
	local offset = pose.SampleQuad(walk, move, attack, idle, out)
	return out, offset
end

local function find(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local cases: { Case } = {
	{
		name = "Rigs lists: Biped is the Goblin list, Quad has the 13 names in order, no duplicates",
		run = function(s)
			local pose = s.pose
			assert(pose.Rigs.Biped == pose.Joints, "Biped list must be the Goblin Joints")
			assert(#pose.Joints == 13 and pose.Joints[1] == "Root", "Biped keeps 13 joints, Root first")
			local quadJoints = pose.Rigs.Quad
			assert(#quadJoints == #EXPECTED_QUAD, "Quad count")
			local seen: { [string]: boolean } = {}
			for i, name in ipairs(EXPECTED_QUAD) do
				assert(quadJoints[i] == name, "Quad joint " .. i .. " expected " .. name)
				assert(not seen[name], "duplicate " .. name)
				seen[name] = true
			end
			local seenBiped: { [string]: boolean } = {}
			for _, name in ipairs(pose.Joints) do
				assert(not seenBiped[name], "duplicate Biped " .. name)
				seenBiped[name] = true
			end
		end,
	},
	{
		name = "JointsFor falls back to Biped for nil, unknown and non-string kinds",
		run = function(s)
			local pose = s.pose
			assert(pose.JointsFor("Quad") == pose.Rigs.Quad, "Quad")
			assert(pose.JointsFor("Biped") == pose.Joints, "Biped")
			for _, kind in ipairs({ "Dragon", "", "quad" }) do
				assert(pose.JointsFor(kind) == pose.Joints, "unknown " .. kind)
			end
			assert(pose.JointsFor(nil) == pose.Joints, "nil")
			assert(pose.JointsFor(7) == pose.Joints, "number")
		end,
	},
	{
		name = "Biped Sample is unchanged (golden regression, 1e-9)",
		run = function(s)
			for _, g in ipairs(GOLDEN) do
				local out: { [string]: any } = {}
				local a = g.args
				local offset = s.pose.Sample(a[1], a[2], a[3], a[4], out)
				assert(math.abs(offset - g.off) < TOL, "rootOffset drifted")
				for name, x in pairs(g.x) do
					assert(math.abs(out[name].x - x) < TOL, "golden drift at " .. name)
				end
				local viaKind: { [string]: any } = {}
				local o2 = s.pose.SampleKind(nil, a[1], a[2], a[3], a[4], viaKind)
				assert(o2 == offset, "SampleKind(nil) must equal Sample")
				for name, v in pairs(out) do
					assert(viaKind[name].x == v.x, "SampleKind(nil) differs at " .. name)
				end
			end
		end,
	},
	{
		name = "SampleKind dispatches Quad and falls back to Biped for unknown kinds",
		run = function(s)
			local q: { [string]: any } = {}
			s.pose.SampleKind("Quad", 1, 1, 0, 0, q)
			assert(q.Shoulder_FL ~= nil and q.Shoulder_L == nil, "Quad dispatch")
			local b: { [string]: any } = {}
			s.pose.SampleKind("Dragon", 1, 1, 0, 0, b)
			assert(b.Shoulder_L ~= nil and b.Shoulder_FL == nil, "unknown -> Biped")
		end,
	},
	{
		name = "Quad fills exactly the 13 joints every call, no stale keys",
		run = function(s)
			local out: { [string]: any } = { Stale = { x = 9, y = 9, z = 9 } }
			s.pose.SampleQuad(1, 1, 0, 0, out)
			s.pose.SampleQuad(2, 0.5, 0.3, 1, out)
			local count = 0
			local allowed: { [string]: boolean } = {}
			for _, name in ipairs(EXPECTED_QUAD) do
				allowed[name] = true
				assert(out[name] ~= nil, "missing " .. name)
			end
			for name in pairs(out) do
				if name ~= "Stale" then
					count += 1
					assert(allowed[name], "unknown joint " .. name)
				end
			end
			assert(count == #EXPECTED_QUAD, "count")
		end,
	},
	{
		name = "Quad rest: no walk and no attack stays near identity",
		run = function(s)
			for ti = 0, 40 do
				local out, offset = quad(s.pose, 0, 0, 0, ti * 0.4)
				assert(math.abs(offset) <= 0.03, "idle bob")
				for name, a in pairs(out) do
					assert(math.abs(a.x) <= 3, "idle x too large at " .. name)
					assert(a.z == 0, "z must stay 0 at " .. name)
					if name == "Tail1" or name == "Tail2" then
						assert(math.abs(a.y) <= 15, "tail sway bound")
					else
						assert(a.y == 0, "y must stay 0 at " .. name)
					end
				end
				assert(out.Root.x == 0 and out.Knee_FL.x == 0 and out.Hip_BL.x == 0, "legs rest")
			end
		end,
	},
	{
		name = "Quad gait: diagonal pairs match, opposite pairs half a cycle apart, knees flex forward only",
		run = function(s)
			for i = 0, 48 do
				local p = i * math.pi / 24
				local o = quad(s.pose, p, 1, 0, 0)
				assert(math.abs(o.Shoulder_FL.x - o.Hip_BR.x * 28 / 30) < 1e-6, "FL pairs with BR")
				assert(math.abs(o.Shoulder_FR.x - o.Hip_BL.x * 28 / 30) < 1e-6, "FR pairs with BL")
				assert(math.abs(o.Shoulder_FL.x + o.Shoulder_FR.x) < 1e-6, "front shoulders opposite")
				assert(math.abs(o.Hip_BL.x + o.Hip_BR.x) < 1e-6, "hips opposite")
				assert(math.abs(o.Knee_FL.x - o.Knee_BR.x) < 1e-9, "knee FL = BR")
				assert(math.abs(o.Knee_FR.x - o.Knee_BL.x) < 1e-9, "knee FR = BL")
				local shifted = quad(s.pose, p + math.pi, 1, 0, 0)
				assert(math.abs(o.Shoulder_FL.x - shifted.Shoulder_FR.x) < 1e-6, "half-cycle relation")
				assert(math.abs(o.Knee_FL.x - shifted.Knee_FR.x) < 1e-6, "knee half-cycle relation")
				for _, k in ipairs({ "Knee_FL", "Knee_FR", "Knee_BL", "Knee_BR" }) do
					assert(o[k].x <= 0, "knee must not hyperextend " .. k)
				end
				-- Knees flex only while the same leg swings forward (hip/shoulder velocity > 0 <=> cos > 0).
				if math.cos(p) <= 0 then
					assert(o.Knee_FL.x == 0 and o.Knee_BR.x == 0, "no flex on the back swing")
				end
			end
		end,
	},
	{
		name = "Quad tail: Tail2 lags Tail1 and both rotate about Y",
		run = function(s)
			local lagged = false
			for i = 1, 40 do
				local o = quad(s.pose, i * 0.31, 1, 0, 0)
				assert(o.Tail1.x == 0 and o.Tail1.z == 0 and o.Tail2.x == 0 and o.Tail2.z == 0, "Y only")
				if math.abs(o.Tail1.y - o.Tail2.y * 14 / 10) > 1e-3 then
					lagged = true
				end
			end
			assert(lagged, "Tail2 must not equal Tail1 (lag)")
		end,
	},
	{
		name = "Quad attack: lunge peaks at QuadAttackPeak, phase 0 and 1 equal the base pose",
		run = function(s)
			assert(s.pose.QuadAttackPeak == 0.5, "peak constant")
			for _, mb in ipairs({ 0, 0.5, 1 }) do
				local base = quad(s.pose, 0.9, mb, 0, 2)
				local at1 = quad(s.pose, 0.9, mb, 1, 2)
				for name, v in pairs(base) do
					assert(math.abs(v.x - at1[name].x) < TOL, "attack(1) differs " .. name)
				end
				local peak = quad(s.pose, 0.9, mb, s.pose.QuadAttackPeak, 2)
				assert(math.abs(peak.Neck.x + 22) < 1e-6, "neck down at the peak")
				assert(math.abs(peak.Shoulder_FL.x - 34) < 1e-6, "front shoulders reach")
				assert(math.abs(peak.Shoulder_FR.x - 34) < 1e-6, "front shoulders reach")
			end
		end,
	},
	{
		name = "Quad outputs are bounded and NaN-free over a sweep",
		run = function(s)
			for pi = 0, 24 do
				for _, mb in ipairs({ 0, 0.3, 1 }) do
					for ai = 0, 10 do
						local out, offset = quad(s.pose, pi * math.pi / 6, mb, ai / 10, pi * 0.37)
						assert(offset == offset and math.abs(offset) <= 0.1, "bob offset")
						for name, a in pairs(out) do
							for _, v in ipairs({ a.x, a.y, a.z }) do
								assert(v == v and math.abs(v) <= 60, "angle out of range at " .. name)
							end
							if
								string.find(name, "Shoulder", 1, true) or string.find(name, "Hip", 1, true)
							then
								assert(math.abs(a.x) <= 34 + 1e-9, "shoulder/hip <= 34 at " .. name)
							end
						end
					end
				end
			end
		end,
	},
	{
		name = "Quad sanitises NaN, infinite, negative and huge inputs on all four arguments",
		run = function(s)
			local nan = 0 / 0
			local inf = math.huge
			local values: { any } = { nan, inf, -inf, -5, 1e300, -1e300, 1e9, "x", nil }
			for _, w in ipairs(values) do
				for _, m in ipairs(values) do
					for _, a in ipairs(values) do
						for _, t in ipairs(values) do
							local out, offset = quad(s.pose, w, m, a, t)
							assert(offset == offset and math.abs(offset) <= 0.1, "bob offset")
							for name, v in pairs(out) do
								for _, n in ipairs({ v.x, v.y, v.z }) do
									assert(n == n and math.abs(n) <= 60, "bad value at " .. name)
								end
							end
						end
					end
				end
			end
		end,
	},
	{
		name = "AttackDuration: per-kind minimum and tail, bad windups count as 0",
		run = function(s)
			local pose = s.pose
			assert(math.abs(pose.AttackDuration("Biped", 0.1) - 0.52) < 1e-9, "biped formula")
			assert(math.abs(pose.AttackDuration("Biped", 1) - 1.42) < 1e-9, "biped long")
			assert(math.abs(pose.AttackDuration("Quad", 1) - 1.35) < 1e-9, "quad long")
			assert(pose.AttackDuration("Quad", 0) == 0.5, "quad minimum")
			local badWindups: { any } = { 0 / 0, -3, "x" }
			for _, bad in ipairs(badWindups) do
				assert(pose.AttackDuration("Biped", bad) == 0.45, "biped bad windup")
				assert(pose.AttackDuration("Quad", bad) == 0.5, "quad bad windup")
			end
			assert(pose.AttackDuration("Biped", nil) == 0.45, "nil windup")
			assert(pose.AttackDuration(nil, 1) == pose.AttackDuration("Biped", 1), "nil kind is Biped")
			assert(pose.AttackDuration("Dragon", 1) == pose.AttackDuration("Biped", 1), "unknown is Biped")
		end,
	},
	{
		name = "client script reads RigKind and resolves joints by kind with Parts and Body kept",
		run = function(s)
			local client = s.io.read(CLIENT)
			assert(find(client, '"RigKind"'), "RigKind read missing")
			assert(find(client, "JointsFor"), "kind joint list missing")
			assert(find(client, "SampleKind"), "SampleKind dispatch missing")
			assert(find(client, "AttackDuration"), "per-kind attack duration missing")
			assert(find(client, '"Parts"') and find(client, '"Body"'), "rig styles must stay")
		end,
	},
}

return cases
