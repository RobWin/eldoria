--!strict
-- Unit tests for the pure attack body cue (CreatureCue) plus source-text guards for the factory body
-- joint and the client "Body" rig path. Runtime behaviour is not verified in Studio.
-- Subject: { cue = CreatureCue module, io = { read } }.
type Case = { name: string, run: (any) -> () }

local FACTORY = "src/shared/Eldoria/CreatureFactory.luau"
local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"

local ARCHETYPES = { "biped", "quad", "crawler", "blob", "giant" }
local WINDUPS = { biped = 0.35, quad = 0.40, crawler = 0.30, blob = 0.45, giant = 0.60 }
local FIELDS = { "x", "y", "z", "rx", "ry", "rz" }

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local function sample(cue: any, archetype: any, elapsed: any, windup: any): { [string]: number }
	return cue.Sample(archetype, elapsed, windup, {})
end

local function isZero(c: { [string]: number }): boolean
	for _, f in ipairs(FIELDS) do
		if c[f] ~= 0 then
			return false
		end
	end
	return true
end

local cases: { Case } = {
	{
		name = "CreatureCue is zero before the stamp, after the cue and for unknown archetypes",
		run = function(s)
			for _, a in ipairs(ARCHETYPES) do
				local w = WINDUPS[a]
				local total = w + s.cue.Strike + s.cue.Recover
				assert(math.abs(s.cue.Duration(w) - total) < 1e-9, "Duration " .. a)
				for _, t in ipairs({ -5, -0.001, total, total + 0.001, total + 3 }) do
					assert(
						isZero(sample(s.cue, a, t, w)),
						"non-zero outside the cue for " .. a .. " at " .. t
					)
				end
				assert(isZero(sample(s.cue, a, 0, w)), "start of the wind-up must be zero for " .. a)
			end
			local unknown: { any } = { "dragon", "", 42, false }
			for _, a in ipairs(unknown) do
				assert(isZero(sample(s.cue, a :: any, 0.3, 0.35)), "unknown archetype must be zero")
			end
			assert(isZero(sample(s.cue, nil, 0.3, 0.35)), "nil archetype must be zero")
		end,
	},
	{
		name = "CreatureCue anticipation within the wind-up and forward lunge at windup + 0.06",
		run = function(s)
			for _, a in ipairs(ARCHETYPES) do
				local w = WINDUPS[a]
				local mid = sample(s.cue, a, w * 0.5, w)
				assert(not isZero(mid), "no anticipation for " .. a)
				local strike = sample(s.cue, a, w + 0.06, w)
				assert(strike.z < 0, "no forward lunge (z < 0) for " .. a)
				assert(strike.rx < 0, "no forward pitch (rx < 0) for " .. a)
				if a ~= "blob" then
					assert(mid.rx > 0, "wind-up must pitch the nose up (rx > 0) for " .. a)
				end
				if a == "giant" then
					assert(mid.y > 0, "giant rises in the wind-up")
				else
					assert(mid.y < 0, "dip in the wind-up for " .. a)
				end
			end
			local quad = sample(s.cue, "quad", WINDUPS.quad * 0.99, WINDUPS.quad)
			assert(quad.z > 0, "quad draws back in the wind-up")
		end,
	},
	{
		name = "CreatureCue reaches the specified anticipation and lunge values",
		run = function(s)
			local expected = {
				biped = { y = -0.15, z = 0, rx = 10, lunge = 0.8, srx = -12 },
				quad = { y = -0.35, z = 0.3, rx = 8, lunge = 1.6, srx = -12 },
				crawler = { y = -0.25, z = 0, rx = 12, lunge = 1.0, srx = -12 },
				blob = { y = -0.4, z = 0, rx = 0, lunge = 1.2, srx = -12 },
				giant = { y = 0.4, z = 0, rx = 18, lunge = 0.9, srx = -20 },
			}
			for _, a in ipairs(ARCHETYPES) do
				local w = WINDUPS[a]
				local e = expected[a]
				local wound = sample(s.cue, a, w, w) -- strike start = anticipation pose
				assert(
					math.abs(wound.y - e.y) < 1e-6 and math.abs(wound.z - e.z) < 1e-6,
					"wind-up pose " .. a
				)
				assert(math.abs(wound.rx - e.rx) < 1e-6, "wind-up pitch " .. a)
				local hit = sample(s.cue, a, w + s.cue.Strike, w) -- recover start = lunge pose
				assert(
					math.abs(hit.z + e.lunge) < 1e-6 and math.abs(hit.rx - e.srx) < 1e-6,
					"lunge pose " .. a
				)
			end
		end,
	},
	{
		name = "CreatureCue is continuous (1 ms steps), bounded, finite and deterministic",
		run = function(s)
			for _, a in ipairs(ARCHETYPES) do
				for _, w in ipairs({ WINDUPS[a], 0.35, 0.6, 0.05 }) do
					local total = s.cue.Duration(w)
					local prev = sample(s.cue, a, -0.01, w)
					local t = -0.01
					while t <= total + 0.01 do
						t += 0.001
						local c = sample(s.cue, a, t, w)
						for _, f in ipairs(FIELDS) do
							local v = c[f]
							assert(v == v, "NaN in " .. f)
							local limit = (f == "x" or f == "y" or f == "z") and 2.5 or 30
							assert(math.abs(v) <= limit, "out of bounds " .. f .. " for " .. a)
							local jump = (f == "x" or f == "y" or f == "z") and 0.2 or 5
							assert(
								math.abs(v - prev[f]) <= jump,
								"jump in " .. f .. " for " .. a .. " at " .. t
							)
						end
						prev = c
					end
				end
				local x = sample(s.cue, a, 0.37, 0.4)
				local y = sample(s.cue, a, 0.37, 0.4)
				for _, f in ipairs(FIELDS) do
					assert(x[f] == y[f], "not deterministic")
				end
			end
		end,
	},
	{
		name = "CreatureCue ignores non-finite input and defaults a missing wind-up to 0.35",
		run = function(s)
			for _, bad in ipairs({ 0 / 0, math.huge, -math.huge }) do
				assert(isZero(sample(s.cue, "giant", bad, 0.6)), "non-finite elapsed must be zero")
				local c = sample(s.cue, "giant", 0.3, bad)
				for _, f in ipairs(FIELDS) do
					assert(c[f] == c[f], "NaN with bad windup")
				end
			end
			assert(s.cue.ResolveWindup(nil) == 0.35 and s.cue.ResolveWindup(-1) == 0.35, "default windup")
			local a = sample(s.cue, "biped", 0.2, nil)
			local b = sample(s.cue, "biped", 0.2, 0.35)
			for _, f in ipairs(FIELDS) do
				assert(a[f] == b[f], "nil windup must equal 0.35")
			end
			local out = {}
			assert(s.cue.Sample("biped", 0.2, 0.35, out) == out, "Sample must fill and return out")
		end,
	},
	{
		name = "CreatureFactory builds an invisible root, a Body part and the Root Motor6D",
		run = function(s)
			local src = s.io.read(FACTORY)
			local from = find(src, "function CreatureFactory.BuildEnemy(", 1)
			assert(from, "BuildEnemy missing")
			local body = string.sub(src, from :: number)
			assert(find(body, 'body.Name = "Body"', 1), "Body part missing")
			assert(find(body, "root:Clone()", 1), "Body must be a clone of the root")
			assert(find(body, "root.Transparency = 1", 1), "root must become invisible")
			assert(find(body, 'Instance.new("Motor6D")', 1), "Motor6D missing")
			assert(find(body, 'motor.Name = "Root"', 1), "Root Motor6D name missing")
			assert(
				find(body, "motor.Part0 = root", 1) and find(body, "motor.Part1 = body", 1),
				"Motor6D parts"
			)
			assert(
				find(body, "-(template.RootSize.Y / 2 + template.HipHeight)", 1),
				"ground-level pivot missing"
			)
			assert(find(body, "motor.C0 = pivot", 1) and find(body, "motor.C1 = pivot", 1), "C0 = C1 = pivot")
			assert(find(body, "BreakJointsOnDeath = false", 1), "BreakJointsOnDeath must be false")
			assert(find(body, 'SetAttribute("RigStyle", "Body")', 1), "RigStyle Body missing")
			assert(find(body, "weldAll(model, root, body)", 1), "weldAll must weld to body")
			local motorAt = find(body, 'Instance.new("Motor6D")', 1) :: number
			local weldAt = find(body, "weldAll(model, root, body)", 1) :: number
			assert(motorAt < weldAt, "Body and Motor6D must exist before the welds")
			assert(find(src, "weldTo(body, p)", 1), "weldAll must use body as the weld anchor")
			assert(find(src, "p ~= root and p ~= body", 1), "weldAll must skip root and body")
		end,
	},
	{
		name = "client animation script handles RigStyle Body with CreatureCue and no os.clock",
		run = function(s)
			local client = s.io.read(CLIENT)
			assert(
				find(client, '"Body"', 1) and find(client, '"Parts"', 1),
				"both rig styles must be handled"
			)
			assert(find(client, "CreatureCue.Sample(", 1), "CreatureCue.Sample missing")
			assert(find(client, '"AttackArchetype"', 1) and find(client, '"AttackWindup"', 1), "attributes")
			assert(find(client, "CFrame.identity", 1), "reset to identity missing")
			assert(find(client, "motor.Parent", 1), "motor Parent guard missing")
			assert(not find(client, "os.clock", 1), "os.clock is forbidden")
		end,
	},
}

return cases
