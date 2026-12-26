--!strict
-- Unit tests for the pure AnimationRegistry plus source-text guards for the client harvest script.
-- Subject: { registry = AnimationRegistry module, read(path) -> string }.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaHarvest.client.luau"

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function contains(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local keys: { any } = {
	{ time = 0, neutral = true, poses = { RightUpperArm = {}, UpperTorso = {} } },
	{ time = 0.2, poses = { RightUpperArm = { rx = 90 } } },
	{ time = 0.5, neutral = true, poses = { RightUpperArm = {} } },
}
local fakeClip: any = { markers = { GatheringImpact = 0.2, End = 0.6 }, keyframes = keys }

local cases: { Case } = {
	{
		name = "Registry: the three harvest ids carry stable fields and no asset id",
		run = function(s: any)
			local r = s.registry
			eq(#r.ids(), 3, "id count")
			for id, clip in pairs({
				["harvest.chop"] = "HarvestChop",
				["harvest.mine"] = "HarvestMine",
				["harvest.gather"] = "HarvestGather",
			}) do
				local entry = r.get(id)
				eq(entry.id, id, id .. " id")
				eq(entry.clip, clip, id .. " clip")
				eq(entry.robloxAssetId, nil, id .. " asset id")
				eq(entry.loop, false, id .. " loop")
				eq(entry.category, "harvest", id .. " category")
				eq(entry.markers[1], "GatheringImpact", id .. " marker")
				eq(entry.markers[2], "End", id .. " end marker")
				eq(entry.priority, r.HARVEST_PRIORITY, id .. " priority")
				eq(entry.priority < 100, true, id .. " must stay under melee/bow/throw (100)")
				eq(entry.priority > 50, true, id .. " must stay over the movement poses (50)")
			end
			eq(r.get("harvest.chop").weaponType, "axe", "chop weapon")
			eq(r.get("harvest.mine").weaponType, "pickaxe", "mine weapon")
			eq(r.get("nope"), nil, "unknown id")
			eq(r.get(5), nil, "non-string id")
		end,
	},
	{
		name = "Registry: item type -> harvest id, unknown and non-string kinds fall back",
		run = function(s: any)
			local r = s.registry
			eq(r.harvestId("Wood"), "harvest.chop", "Wood")
			eq(r.harvestId("Stone"), "harvest.mine", "Stone")
			eq(r.harvestId("IronOre"), "harvest.mine", "IronOre")
			eq(r.harvestId("Moonpetal"), "harvest.gather", "unknown")
			eq(r.harvestId(""), "harvest.gather", "empty")
			eq(r.harvestId(nil), "harvest.gather", "nil")
			eq(r.harvestId(7), "harvest.gather", "number")
			eq(r.HARVEST_FALLBACK, "harvest.gather", "fallback id")
			eq(r.get(r.harvestId("anything")) ~= nil, true, "fallback is registered")
		end,
	},
	{
		name = "Registry: missing, throwing or malformed clip modules give nil, a good one comes through",
		run = function(s: any)
			local r = s.registry
			eq(
				r.clip("harvest.chop", function(_name: string): any
					return nil
				end),
				nil,
				"missing"
			)
			eq(
				r.clip("harvest.chop", function(_name: string): any
					error("boom")
				end),
				nil,
				"throws"
			)
			eq(
				r.clip("harvest.chop", function(_name: string): any
					return { keyframes = {} }
				end),
				nil,
				"empty keyframes"
			)
			eq(
				r.clip("harvest.chop", function(_name: string): any
					return 5
				end),
				nil,
				"not a table"
			)
			eq(
				r.clip("unknown.id", function(_name: string): any
					return fakeClip
				end),
				nil,
				"unknown id"
			)
			local asked: string? = nil
			local clip = r.clip("harvest.mine", function(name: string): any
				asked = name
				return fakeClip
			end)
			eq(clip, fakeClip, "good clip")
			eq(asked, "HarvestMine", "module name asked")
			-- the default loader without a Roblox script object must not raise
			eq(r.clip("harvest.chop"), nil, "default loader outside Roblox")
		end,
	},
	{
		name = "Registry: clip duration (End marker, else last key) and key parts",
		run = function(s: any)
			local r = s.registry
			eq(r.duration(fakeClip), 0.6, "End marker wins")
			eq(r.duration({ markers = {}, keyframes = fakeClip.keyframes }), 0.5, "last key")
			eq(r.duration({ keyframes = { { time = 0 } } }), 0, "single key")
			local parts = r.parts(fakeClip)
			eq(table.concat(parts, ","), "RightUpperArm,UpperTorso", "parts sorted")
		end,
	},
	{
		name = "Registry: cue plays on a counter CHANGE only, not on the value seen at stream-in or respawn",
		run = function(s: any)
			local r = s.registry
			local late = r.newCue(5)
			eq(r.observeCue(late, 5), false, "same value at stream-in")
			eq(r.observeCue(late, 6), true, "next hit")
			eq(r.observeCue(late, 6), false, "no change")
			local fresh = r.newCue(nil)
			eq(r.observeCue(fresh, nil), false, "nothing yet")
			eq(r.observeCue(fresh, 1), true, "first hit of a new character")
			eq(r.observeCue(fresh, 1000000), true, "large value")
			eq(r.observeCue(fresh, 1), true, "wrap to 1 plays")
			eq(r.observeCue(fresh, 0), false, "zero never plays")
			eq(r.observeCue(fresh, "x"), false, "wrong type never plays")
			eq(r.observeCue(fresh, 0 / 0), false, "NaN never plays")
		end,
	},
	{
		name = "Registry: same id restarts only after 90% of the clip, a different id restarts at once (fake times)",
		run = function(s: any)
			local r = s.registry
			local run = { id = "harvest.chop", startedAt = 100, duration = 1 }
			eq(r.shouldRestart(nil, "harvest.chop", 100), true, "nothing running")
			eq(r.shouldRestart(run, "harvest.mine", 100.1), true, "different id restarts at once")
			eq(r.shouldRestart(run, "harvest.chop", 100.45), false, "hit after 0.45 s is ignored")
			eq(r.shouldRestart(run, "harvest.chop", 100.89), false, "just below 90%")
			eq(r.shouldRestart(run, "harvest.chop", 100.9), true, "at 90%")
			eq(r.shouldRestart(run, "harvest.chop", 105), true, "long after")
			eq(
				r.shouldRestart({ id = "a", startedAt = 0, duration = 0 }, "a", 0),
				true,
				"zero duration never blocks"
			)
			-- a stream of hits every 0.45 s on a 1 s clip: starts at 0, ignores 0.45, restarts at 0.9, ignores 1.35, restarts at 1.8
			local started = 0
			local starts = {}
			local current: any = nil
			for i = 0, 5 do
				local now = i * 0.45
				if r.shouldRestart(current, "harvest.chop", now) then
					current = { id = "harvest.chop", startedAt = now, duration = 1 }
					table.insert(starts, now)
					started += 1
				end
			end
			eq(started, 3, "restarts at 0, 0.9 (>=0.9 of 1 s) and 1.8")
			eq(starts[2], 0.9, "second start time")
		end,
	},
	{
		name = "Registry: blend weight is 0 outside, ramps in and out, stays 1 between, bad input is 0",
		run = function(s: any)
			local r = s.registry
			eq(r.blendWeight(0, 1, 0.1, 0.2), 0, "start")
			eq(
				math.abs(r.blendWeight(0.05, 1, 0.1, 0.2) - 0.5) < 1e-9,
				true,
				"half way in (smoothstep(0.5) = 0.5)"
			)
			eq(r.blendWeight(0.1, 1, 0.1, 0.2), 1, "full after blend in")
			eq(r.blendWeight(0.5, 1, 0.1, 0.2), 1, "middle")
			eq(math.abs(r.blendWeight(0.9, 1, 0.1, 0.2) - 0.5) < 1e-9, true, "half way out")
			eq(r.blendWeight(1, 1, 0.1, 0.2), 0, "end")
			eq(r.blendWeight(2, 1, 0.1, 0.2), 0, "after the end")
			eq(r.blendWeight(-1, 1, 0.1, 0.2), 0, "before the start")
			eq(r.blendWeight(0.5, 0, 0.1, 0.2), 0, "zero duration")
			eq(r.blendWeight(0 / 0, 1, 0.1, 0.2), 0, "NaN elapsed")
			eq(r.blendWeight(0.5, 1, 0, 0), 1, "no blend")
			local overlap = r.blendWeight(0.1, 0.2, 0.2, 0.2)
			eq(overlap > 0 and overlap <= 1, true, "short clip stays within 0..1")
			local previous = 0
			for i = 1, 10 do
				local w = r.blendWeight(i * 0.01, 1, 0.1, 0.2)
				eq(w >= previous, true, "monotonic in")
				previous = w
			end
			eq(r.blendWeight(0.05, 1) > 0, true, "defaults")
		end,
	},
	{
		name = "Harvest client: observes the counter change, uses the shared writer, no prediction or remote",
		run = function(s: any)
			local text: string = s.read(CLIENT)
			eq(contains(text, "AnimationRegistry.observeCue"), true, "uses the cue observer")
			eq(contains(text, "GetAttributeChangedSignal(SEQ_ATTRIBUTE)"), true, "watches the counter")
			eq(contains(text, "CharacterJointWriter.forCharacter"), true, "shared writer")
			eq(contains(text, "addLayer"), true, "one layer")
			eq(contains(text, "entry.priority"), true, "priority from the registry")
			eq(contains(text, "AnimationRegistry.shouldRestart"), true, "cadence rule")
			eq(contains(text, "AnimationRegistry.blendWeight"), true, "blend rule")
			eq(contains(text, "removeLayer"), true, "layer removal")
			eq(contains(text, "CharacterRemoving"), true, "clears on character removal")
			eq(contains(text, "Disconnect"), true, "disconnects")
			eq(contains(text, "FireServer"), false, "sends nothing")
			eq(contains(text, "ToolHarvest"), false, "no ToolHarvest")
			eq(contains(text, 'FindFirstChild("HarvestSwing")'), false, "no HarvestSwing remote")
			eq(contains(text, "Players.LocalPlayer"), false, "no special case for the own character")
			eq(
				contains(text, "draws nothing") and contains(text, "EldoriaHarvestSeq"),
				true,
				"header updated"
			)
		end,
	},
}

return cases
