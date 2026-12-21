--!strict
-- Unit tests for the pure creature pose sampler plus source-text guards for the client animation
-- script and the server attack hook. Runtime behaviour is checked in Studio (not yet done).
-- Subject: { pose = CreaturePose module, io = { read } }.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"

-- Copied from the Goblin spec on purpose (the spec file is untracked and not read by tests).
local EXPECTED_JOINTS = {
	"Root",
	"Neck",
	"Shoulder_L",
	"Shoulder_R",
	"Hip_L",
	"Hip_R",
	"Waist",
	"Elbow_L",
	"Elbow_R",
	"Knee_L",
	"Knee_R",
	"Wrist_R",
	"Forearm_L",
}

local TOL = 1e-9

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local function sample(
	pose: any,
	walk: number,
	move: number,
	attack: number,
	idle: number
): ({ [string]: any }, number)
	local out: { [string]: any } = {}
	local offset = pose.Sample(walk, move, attack, idle, out)
	return out, offset
end

local function forEachSample(
	pose: any,
	fn: (
		out: { [string]: any },
		offset: number,
		p: number,
		mb: number,
		a: number
	) -> ()
)
	for pi = 0, 24 do
		local p = pi * math.pi / 6
		for _, mb in ipairs({ 0, 0.3, 1 }) do
			for ai = 0, 10 do
				local a = ai / 10
				local out, offset = sample(pose, p, mb, a, pi * 0.37)
				fn(out, offset, p, mb, a)
			end
		end
	end
end

local cases: { Case } = {
	{
		name = "Joints list matches the Goblin joint names",
		run = function(s)
			local joints = s.pose.Joints
			assert(#joints == #EXPECTED_JOINTS, "joint count")
			for i, name in ipairs(EXPECTED_JOINTS) do
				assert(joints[i] == name, "joint " .. i .. " expected " .. name)
			end
		end,
	},
	{
		name = "no walk and no attack stays near rest with idle breathing within 3 degrees",
		run = function(s)
			for ti = 0, 40 do
				local out, offset = sample(s.pose, 0, 0, 0, ti * 0.4)
				for name, a in pairs(out) do
					assert(math.abs(a.x) <= 3 and a.y == 0 and a.z == 0, "idle too large at " .. name)
				end
				assert(math.abs(offset) <= 0.03, "idle bob too large")
				assert(out.Forearm_L.x == 0 and out.Root.x == 0, "Forearm_L/Root stay at rest")
			end
		end,
	},
	{
		name = "sampling is deterministic",
		run = function(s)
			local a, oa = sample(s.pose, 1.7, 0.6, 0.3, 4.2)
			local b, ob = sample(s.pose, 1.7, 0.6, 0.3, 4.2)
			assert(oa == ob, "offset differs")
			for name, v in pairs(a) do
				assert(v.x == b[name].x and v.y == b[name].y and v.z == b[name].z, "angles differ " .. name)
			end
		end,
	},
	{
		name = "legs are half a cycle apart",
		run = function(s)
			for pi = 0, 24 do
				local p = pi * math.pi / 12
				local a = sample(s.pose, p, 1, 0, 0)
				local b = sample(s.pose, p + math.pi, 1, 0, 0)
				assert(math.abs(a.Hip_L.x - b.Hip_R.x) < 1e-6, "Hip_L(p) ~= Hip_R(p+pi)")
				assert(math.abs(a.Knee_L.x - b.Knee_R.x) < 1e-6, "Knee_L(p) ~= Knee_R(p+pi)")
				assert(math.abs(a.Hip_L.x + a.Hip_R.x) < 1e-6, "hips must be opposite")
			end
		end,
	},
	{
		name = "walk keeps knees bent backwards, elbows bent forward, Waist and Forearm_L at rest",
		run = function(s)
			for pi = 0, 48 do
				local out = sample(s.pose, pi * math.pi / 24, 1, 0, 0)
				assert(out.Knee_L.x <= 0 and out.Knee_R.x <= 0, "knee must not hyperextend")
				assert(out.Elbow_L.x >= 0 and out.Elbow_R.x >= 0, "elbow must not hyperextend")
				assert(out.Waist.x == 0 and out.Forearm_L.x == 0, "Waist/Forearm_L rest in walk")
				assert(math.abs(out.Wrist_R.x + 35) < 1e-6, "Wrist_R follows the spec walk angle")
				assert(math.abs(out.Hip_L.x) <= 32 and math.abs(out.Hip_R.x) <= 32, "hip amplitude")
			end
		end,
	},
	{
		name = "attack phase 0 and 1 equal the base pose and the swing differs in between",
		run = function(s)
			for _, mb in ipairs({ 0, 0.5, 1 }) do
				local base = sample(s.pose, 0.9, mb, 0, 2)
				local at0 = sample(s.pose, 0.9, mb, 0, 2)
				local at1 = sample(s.pose, 0.9, mb, 1, 2)
				for name, v in pairs(base) do
					assert(math.abs(v.x - at0[name].x) < TOL, "attack(0) differs " .. name)
					assert(math.abs(v.x - at1[name].x) < TOL, "attack(1) differs " .. name)
				end
				local peak = sample(s.pose, 0.9, mb, s.pose.AttackPeak, 2)
				assert(math.abs(peak.Shoulder_R.x - 78) < 1e-6, "peak Shoulder_R must reach the spec angle")
				assert(math.abs(peak.Wrist_R.x + 70) < 1e-6, "peak Wrist_R must reach the spec angle")
			end
		end,
	},
	{
		name = "angles bounded, only known joints, no NaN",
		run = function(s)
			local allowed: { [string]: boolean } = {}
			for _, name in ipairs(EXPECTED_JOINTS) do
				allowed[name] = true
			end
			forEachSample(s.pose, function(out, offset)
				assert(offset == offset and math.abs(offset) <= 0.1, "bob offset")
				local count = 0
				for name, a in pairs(out) do
					count += 1
					assert(allowed[name], "unknown joint " .. name)
					for _, v in ipairs({ a.x, a.y, a.z }) do
						assert(v == v and math.abs(v) <= 120, "angle out of range at " .. name)
					end
				end
				assert(count == #EXPECTED_JOINTS, "every joint must be produced")
			end)
			local out = sample(s.pose, 0, 1, 0.5, 0)
			for _, v in pairs(out) do
				assert(v.x == v.x, "NaN")
			end
			local nanOut = sample(s.pose, 0, 1, 0 / 0, 0)
			assert(nanOut.Shoulder_R.x == nanOut.Shoulder_R.x, "NaN attackPhase must be ignored")
		end,
	},
	{
		name = "client animation script uses PreSimulation, server time, RigStyle and AttackStamp",
		run = function(s)
			local client = s.io.read(CLIENT)
			assert(find(client, "PreSimulation", 1) or find(client, "Stepped", 1), "frame hook missing")
			assert(find(client, "GetServerTimeNow", 1), "server time missing")
			assert(find(client, "RigStyle", 1), "RigStyle gate missing")
			assert(find(client, "AttackStamp", 1), "AttackStamp missing")
			assert(find(client, 'WaitForChild("Enemies", 60)', 1), "Enemies wait missing")
			assert(not find(client, "os.clock", 1), "os.clock is forbidden")
			assert(not find(client, "AssemblyLinearVelocity", 1), "speed comes from position delta")
		end,
	},
	{
		name = "server hook stamps attacks with server time inside startCombat",
		run = function(s)
			local port = s.io.read(PORT)
			local from = find(port, "function Port.startCombat()", 1)
			local to = find(port, "function Port.startCrafting()", from or 1)
			assert(from and to, "startCombat/startCrafting boundaries missing")
			local body = string.sub(port, from, to)
			assert(find(body, "require(root.foundation.Hooks)", 1), "local Hooks require missing")
			assert(find(body, '"mob:windup"', 1), "mob:windup hook missing")
			assert(not find(body, 'hooks.on("mob:attack"', 1), "AttackStamp must not be set at impact")
			assert(find(body, '"AttackStamp"', 1), "AttackStamp missing")
			assert(find(body, "GetServerTimeNow", 1), "GetServerTimeNow missing")
			assert(find(body, '"RigStyle") == "Parts"', 1), "RigStyle gate missing")
			assert(find(body, '"RigStyle") == "Body"', 1), "RigStyle Body alternative missing")
		end,
	},
}

return cases
