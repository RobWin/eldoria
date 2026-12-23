--!strict
-- Tests for the audio modules: SoundDefs, SoundDirector, SoundPlayer and SoundHub.
-- Subject: { DR, SD, Director, Player, newHub, read } built by tests/run.luau.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "sound " .. name, run = run })
end

local LICENCES = {
	["Creator Store"] = true,
	["CC0"] = true,
	["CC BY 4.0"] = true,
	["OGA-BY"] = true,
	["Sonniss GDC"] = true,
	["Own"] = true,
}

-- Problems of every id the cues use, given the catalog text.
local function catalogProblems(cues: { [string]: any }, catalog: string): { string }
	local rows: { [string]: { string } } = {}
	for line in string.gmatch(catalog, "[^\n]+") do
		local id = string.match(line, "^|.*`rbxassetid://(%d+)`")
		if id ~= nil then
			local cells = {}
			for cell in string.gmatch(line, "|%s*([^|]*)") do
				table.insert(cells, (string.gsub(cell, "%s+$", "")))
			end
			rows[id] = cells
		end
	end
	local problems = {}
	for cueId, cue in pairs(cues) do
		for _, asset in ipairs(cue.ids) do
			local id = string.match(asset, "^rbxassetid://(%d+)$")
			local row = if id ~= nil then rows[id] else nil
			if row == nil then
				table.insert(problems, cueId .. ": no catalog row for " .. asset)
			elseif row[4] == "" or row[6] == "" then
				table.insert(problems, cueId .. ": author or source missing for " .. asset)
			elseif not LICENCES[row[5]] then
				table.insert(problems, cueId .. ": licence not accepted for " .. asset)
			end
		end
	end
	return problems
end

add("content builds and every shipped id is catalogued with an accepted licence", function(s)
	local cues, problems = s.SD.build(s.DR)
	assert(cues ~= nil, "content must build: " .. tostring(problems[1] and problems[1].message))
	local missing = catalogProblems(cues, s.read(s.SD.CATALOG))
	assert(#missing == 0, table.concat(missing, "; "))
end)

add("catalog check rejects a missing row, a missing author and a non-commercial licence", function()
	local function count(row: string): number
		return #catalogProblems({ swing = { ids = { "rbxassetid://77" } } }, row)
	end
	assert(count("| swing | `rbxassetid://77` | T | A | CC0 | url |") == 0, "complete row")
	assert(count("| swing | `rbxassetid://78` | T | A | CC0 | url |") == 1, "missing row")
	assert(count("| swing | `rbxassetid://77` | T |  | CC0 | url |") == 1, "missing author")
	assert(count("| swing | `rbxassetid://77` | T | A | CC BY-NC 4.0 | url |") == 1, "non-commercial")
end)

add("every cue a client script plays exists and has the matching kind", function(s)
	local cues = s.SD.build(s.DR)
	local found = 0
	for _, path in ipairs({
		"src/client/EldoriaAudio.client.luau",
		"src/client/EldoriaBow.client.luau",
		"src/client/EldoriaCombat.client.luau",
		"src/client/EldoriaHitFeedback.client.luau",
	}) do
		local text = s.read(path)
		for _, pattern in ipairs({ 'SoundHub%.play%("(%a+)"', 'sounds:play%("(%a+)"' }) do
			for id in string.gmatch(text, pattern) do
				found += 1
				assert(cues[id] ~= nil and not cues[id].loop, path .. " plays unknown cue " .. id)
			end
		end
	end
	assert(found >= 4, "scan found only " .. found .. " cues")
	for _, id in ipairs({ "hitSelf", "hitEnemy", "extractStart", "extractSuccess", "extractCancel" }) do
		assert(cues[id] ~= nil and not cues[id].loop, id)
	end
end)

local function scene(changes: { [string]: any }): any
	local result: { [string]: any } = { role = "realm", now = 100, clock = 12, weather = "Clear" }
	for key, value in pairs(changes) do
		result[key] = value
	end
	return result
end

add("music follows place and recent threat", function(s)
	local music = s.Director.music
	assert(music(scene({ role = "hub" })) == "musicHub", "hub")
	assert(music(scene({})) == "musicRealm", "realm")
	assert(music(scene({ lastThreat = 95 })) == "musicCombat", "fight")
	assert(music(scene({ lastThreat = 100 - s.Director.COMBAT_HOLD })) == "musicRealm", "fight is over")
end)

add("ambience follows weather, then time of day", function(s)
	local ambience = s.Director.ambience
	assert(ambience(scene({})) == "ambienceDay", "day")
	assert(ambience(scene({ clock = 5.9 })) == "ambienceNight", "before dawn")
	assert(ambience(scene({ clock = 19 })) == "ambienceNight", "dusk")
	assert(ambience(scene({ weather = "Storm", clock = 2 })) == "ambienceRain", "storm at night")
end)

add("director only names loop cues that exist", function(s)
	local cues = s.SD.build(s.DR)
	for _, role in ipairs({ "hub", "realm", "sandbox" }) do
		for _, weather in ipairs({ "Clear", "Rain" }) do
			for _, clock in ipairs({ 2, 12 }) do
				for _, threat in ipairs({ -1000, 99 }) do
					local at = scene({ role = role, weather = weather, clock = clock, lastThreat = threat })
					assert(cues[s.Director.music(at)].loop, "music")
					assert(cues[s.Director.ambience(at)].loop, "ambience")
				end
			end
		end
	end
end)

add("run cue tells start, cancel, success and death apart", function(s)
	local function view(running: boolean, channelling: boolean, alive: boolean?): any
		return { running = running, channelling = channelling, alive = alive ~= false }
	end
	local cue = s.Director.runCue
	assert(cue(view(true, false), view(true, true)) == "extractStart", "start")
	assert(cue(view(true, true), view(true, false)) == "extractCancel", "cancel")
	assert(cue(view(true, true), view(false, false)) == "extractSuccess", "success")
	assert(cue(view(true, true), view(false, false, false)) == nil, "death while channelling")
	assert(cue(view(true, false), view(false, false)) == nil, "abort without channel")
	assert(cue(view(true, true), view(true, true)) == nil, "no change")
end)

add("pick covers all variants and never repeats one", function(s)
	local pick = s.Director.pick
	assert(pick(0, nil, 0.5) == 0 and pick(1, 1, 0.9) == 1, "none and single")
	for last = 1, 3 do
		local seen = {}
		for step = 0, 99 do
			local index = pick(3, last, step / 100)
			assert(index >= 1 and index <= 3 and index ~= last, "in range, no repeat")
			seen[index] = true
		end
		local count = 0
		for _ in pairs(seen) do
			count += 1
		end
		assert(count == 2, "both other variants are used")
	end
end)

local function cue(id: string, changes: { [string]: any }?): any
	local result: { [string]: any } = {
		id = id,
		bus = "effects",
		volume = 0.5,
		pitchSpread = 0.1,
		minGap = 0,
		maxVoices = 2,
		loop = false,
		ids = { "a", "b" },
	}
	for key, value in pairs(changes or {}) do
		result[key] = value
	end
	return result
end

local function rig(s: any, cues: { any }): any
	local byId = {}
	for _, entry in ipairs(cues) do
		byId[entry.id] = entry
	end
	local r: any = { time = 0, requests = {}, fades = {} }
	r.player = s.Player.new({
		cues = byId,
		buses = { effects = 0.5, music = 1 },
		pick = s.Director.pick,
		now = function()
			return r.time
		end,
		random = function()
			return 0.5
		end,
		spawn = function(request: any)
			table.insert(r.requests, request)
			return {
				fadeOut = function(seconds: number)
					table.insert(r.fades, { asset = request.assetId, seconds = seconds })
				end,
			}
		end,
	})
	return r
end

add("player applies bus gain and refuses unknown, silent, loop and misplaced cues", function(s)
	local r = rig(s, {
		cue("hit"),
		cue("silent", { ids = {} }),
		cue("song", { loop = true }),
		cue("far", { range = 50 }),
	})
	assert(r.player:play("hit") and r.requests[1].volume == 0.25, "volume x bus")
	assert(r.requests[1].speed == 1 and r.requests[1].position == nil, "neutral roll, 2D")
	assert(not r.player:play("nope") and not r.player:play("silent"), "unknown and silent")
	assert(not r.player:play("song") and not r.player:play("far"), "loop, range without position")
	assert(r.player:play("far", "here"), "positional")
	assert(r.requests[2].position == "here" and r.requests[2].range == 50, "position reaches the backend")
end)

add("player limits rate and voices and frees a voice when it ends", function(s)
	local r = rig(s, { cue("hit", { minGap = 0.1 }) })
	assert(r.player:play("hit"), "first")
	r.time = 0.05
	assert(not r.player:play("hit"), "too soon")
	r.time = 0.2
	assert(r.player:play("hit"), "second voice")
	r.time = 0.4
	assert(not r.player:play("hit"), "voice cap")
	r.requests[1].onDone()
	assert(r.player:play("hit"), "freed voice")
end)

add("loops crossfade once per change, silence fades out, stop ends everything", function(s)
	local calm = cue("calm", { bus = "music", loop = true, ids = { "calm" } })
	local fight = cue("fight", { bus = "music", loop = true, ids = { "fight" } })
	local silent = cue("silent", { bus = "music", loop = true, ids = {} })
	local r = rig(s, { calm, fight, silent })
	r.player:loop("music", "calm")
	r.player:loop("music", "calm")
	assert(#r.requests == 1 and #r.fades == 0, "same loop keeps playing")
	r.player:loop("music", "fight")
	assert(#r.requests == 2 and r.fades[1].asset == "calm", "crossfade")
	assert(r.requests[2].fadeIn == s.Player.CROSSFADE, "fades in")
	r.player:loop("music", "silent")
	assert(#r.requests == 2 and r.fades[2].asset == "fight", "silent cue fades out")
	r.player:loop("music", "calm")
	r.player:stop()
	assert(r.fades[3].asset == "calm" and r.fades[3].seconds == 0, "stop")
	r.player:loop("music", "fight")
	assert(#r.requests == 3 and not r.player:play("calm"), "nothing starts after stop")
end)

add("hub is a no-op until a player is installed and swallows its errors", function(s)
	local hub = s.newHub()
	assert(hub.play("swing") == false, "nothing installed")
	local got
	hub.install({
		play = function(_: any, id: string, position: any)
			got = { id, position }
			return true
		end,
	})
	assert(hub.play("hit", "here") == true and got[1] == "hit" and got[2] == "here", "forwards")
	hub.install({
		play = function()
			error("boom")
		end,
	})
	assert(hub.play("hit") == false, "an audio error never reaches combat code")
end)

return cases
