--!strict
-- Tests for the audio modules: SoundDefs, SoundDirector, SoundPlayer and SoundHub.
-- Subject: { DR, SD, Director, Feedback = HitFeedback, Player, newHub, read } built by tests/run.luau.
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
		for _, pattern in ipairs({ 'SoundHub%.play%("(%a+)"', 'sounds:play%("(%a+)"', '%scue = "(%a+)"' }) do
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
	-- Names that EldoriaHitFeedback gets from a function.
	for _, id in ipairs({ s.Feedback.blockCue("left"), s.Feedback.blockCue(nil) }) do
		assert(cues[id] ~= nil and #cues[id].ids > 0 and cues[id].range ~= nil, id)
	end
	assert(s.Feedback.blockCue("left") ~= s.Feedback.blockCue(nil), "sword and shield differ")
end)

add("a block is louder than an enemy attack, a cry is never skipped by chance", function(s)
	local cues = s.SD.build(s.DR)
	for _, id in ipairs({ "swordBlock", "shieldBlock" }) do
		assert(cues[id].volume >= 2 * cues.enemyAttack.volume, id .. " against the attack")
		assert(cues[id].volume > cues.weaponClash.volume, id .. " against the clash")
	end
	assert(cues.heroHurt.chance == 1, "every hit")
end)

add(
	"every voiced enemy and a player grunt, a killed one only without a death voice, the rest is silent",
	function(s)
		local cues, hurtCue = s.SD.build(s.DR), s.SD.hurtCue
		for enemyType, voice in pairs(s.SD.ENEMY_VOICES) do
			local id = hurtCue(enemyType, false)
			assert(id == voice .. "Hurt" and cues[id] ~= nil, enemyType)
			assert(cues[id].range ~= nil and #cues[id].ids > 0 and cues[id].chance == nil, id)
			local death = cues[voice .. "Death"]
			assert(hurtCue(enemyType, true) == (if death then nil else id), enemyType .. " killed")
		end
		assert(hurtCue("Goblin", true) == nil and hurtCue("Wolf", true) == "wolfHurt", "both kinds exist")
		assert(hurtCue(nil, false) == "banditHurt" and hurtCue(nil, true) == "banditHurt", "a player")
		for _, enemyType in ipairs({
			"Slime",
			"Mushroom",
			"StoneCreature",
			"FireImp",
			"YoungWyvern",
			"ForestGuardian",
		}) do
			assert(hurtCue(enemyType, false) == nil and hurtCue(enemyType, true) == nil, enemyType)
		end
	end
)

local function scene(changes: { [string]: any }): any
	local result: { [string]: any } = { role = "realm", now = 100, clock = 12, weather = "Clear" }
	for key, value in pairs(changes) do
		result[key] = value
	end
	return result
end

add("music plays in the hub only", function(s)
	assert(s.Director.music(scene({ role = "hub" })) == "musicHub", "hub")
	assert(s.Director.music(scene({})) == nil, "a run has no music")
	assert(s.Director.music(scene({ role = "sandbox" })) == nil, "sandbox")
end)

add("ambience follows weather, then time of day, then place", function(s)
	local ambience = s.Director.ambience
	assert(ambience(scene({})) == "ambienceForest", "day in a realm")
	assert(ambience(scene({ role = "hub" })) == "ambienceDay", "day in the hub")
	assert(ambience(scene({ clock = 5.9 })) == "ambienceNight", "before dawn")
	assert(ambience(scene({ clock = 19 })) == "ambienceNight", "dusk")
	assert(ambience(scene({ weather = "Rain" })) == "ambienceRain", "rain")
	assert(ambience(scene({ weather = "Storm", clock = 2 })) == "ambienceStorm", "storm at night")
	assert(s.Director.wind(scene({ weather = "Storm" })) == "windStrong", "storm wind")
	assert(s.Director.wind(scene({})) == "windLight", "wind")
end)

add("director only names loop cues that exist", function(s)
	local cues = s.SD.build(s.DR)
	for _, role in ipairs({ "hub", "realm", "sandbox" }) do
		for _, weather in ipairs({ "Clear", "Cloudy", "Rain", "Storm", "Fog" }) do
			for _, clock in ipairs({ 2, 12 }) do
				local at = scene({ role = role, weather = weather, clock = clock })
				local music = s.Director.music(at)
				assert(music == nil or cues[music].loop, "music")
				assert(cues[s.Director.ambience(at)].loop, "ambience")
				assert(cues[s.Director.wind(at)].loop, "wind")
			end
		end
	end
end)

add("every spot is a one-shot cue that can be heard at its distance", function(s)
	local cues = s.SD.build(s.DR)
	for _, spot in ipairs(s.Director.SPOTS) do
		if spot.id ~= "enemyIdle" then
			local entry = cues[spot.id]
			assert(entry ~= nil and not entry.loop and #entry.ids > 0, spot.id)
			local far = math.sqrt(spot.distance[2] ^ 2 + spot.height ^ 2)
			assert(entry.range == nil or far < entry.range, spot.id .. " is out of earshot")
		end
	end
end)

add("spots wait one gap, repeat, and stop when the scene changes", function(s)
	local due = s.Director.newSpots(function()
		return 0
	end)
	local function has(now: number, at: any, id: string): boolean
		for _, spot in ipairs(due(now, at)) do
			if spot.id == id then
				return true
			end
		end
		return false
	end
	local storm, clear = scene({ weather = "Storm" }), scene({})
	assert(not has(0, storm, "thunderFar"), "no thunder at the first moment")
	assert(not has(11, storm, "thunderFar") and has(12, storm, "thunderFar"), "after the gap")
	assert(not has(13, storm, "thunderFar") and has(24, storm, "thunderFar"), "repeats")
	assert(not has(40, clear, "thunderFar"), "no thunder without a storm")
	assert(not has(41, storm, "thunderFar"), "a new storm waits again")
end)

add("animals follow place, time and weather", function(s)
	local function active(id: string, at: any): boolean
		for _, spot in ipairs(s.Director.SPOTS) do
			if spot.id == id then
				return spot.active(at)
			end
		end
		error("no spot " .. id)
	end
	local night = scene({ clock = 1 })
	assert(active("raven", scene({})) and not active("raven", night), "raven by day")
	assert(active("owl", night) and not active("owl", scene({})), "owl at night")
	assert(
		active("wolfHowl", night) and not active("wolfHowl", scene({ clock = 1, weather = "Rain" })),
		"howl"
	)
	assert(not active("owl", scene({ clock = 1, role = "hub" })), "no wild animals in the hub")
	assert(not active("enemyIdle", scene({ role = "hub" })), "no enemies in the hub")
	assert(active("thunderNear", scene({ role = "hub", weather = "Storm" })), "thunder everywhere")
end)

add("every enemy voice names cues that exist and carry a range", function(s)
	local cues = s.SD.build(s.DR)
	for enemyType, voice in pairs(s.SD.ENEMY_VOICES) do
		assert(cues[voice .. "Attack"] ~= nil, enemyType .. " has no attack voice")
		for _, kind in ipairs({ "Idle", "Attack", "Death" }) do
			local entry = cues[voice .. kind]
			assert(entry == nil or (entry.range ~= nil and not entry.loop), voice .. kind)
		end
	end
	for _, enemyType in ipairs({ "Goblin", "Kobold", "Bandit", "Wolf", "WildBoar", "Skeleton", "GiantRat" }) do
		assert(s.SD.ENEMY_VOICES[enemyType] ~= nil, enemyType .. " of the realm camps is silent")
	end
end)

add("bump needs speed, push and ground", function(s)
	local bumped = s.Director.bumped
	assert(bumped(16, 0, true, true), "ran into a wall")
	assert(not bumped(16, 0, false, true), "stopped on purpose")
	assert(not bumped(16, 0, true, false), "in the air")
	assert(not bumped(5, 0, true, true), "too slow")
	assert(not bumped(16, 10, true, true), "slides along")
end)

add("taunt follows an own kill after the fight", function(s)
	local may = s.Director.mayTaunt
	assert(may(true, 100, 99, 0), "last enemy down")
	assert(not may(true, 100, 99, 1), "still fighting another one")
	assert(may(true, 100, 95, 1), "the other one is calm")
	assert(not may(false, 100, nil, 0), "someone else's kill")
	assert(not may(true, 100, nil, 0, 80) and may(true, 105, nil, 0, 80), "one gap for all kinds of taunts")
end)

add("taunt speaks the player's language and laughs without recordings", function(s)
	local function all(): boolean
		return true
	end
	local cue = s.Director.tauntCue
	assert(cue("de-de", 0.5, all) == "heroTauntGerman" and cue("DE", 0.5, all) == "heroTauntGerman", "German")
	assert(cue("en-us", 0.5, all) == "heroTauntEnglish", "English")
	assert(cue("fr-fr", 0.5, all) == "heroTauntEnglish", "everything else is English")
	assert(cue("de-de", 0.1, all) == "heroTaunt", "sometimes a laugh")
	assert(cue("de-de", 0.9, function()
		return false
	end) == "heroTaunt", "no recordings yet")
	local cues = s.SD.build(s.DR)
	for _, id in ipairs({ "heroTaunt", "heroTauntGerman", "heroTauntEnglish" }) do
		assert(cues[id] ~= nil and not cues[id].loop, id)
	end
end)

add("weapons clash only against an armed enemy that is swinging", function(s)
	local clashes = s.Director.clashes
	assert(clashes(true, 10, 9.5), "swinging")
	assert(
		not clashes(false, 10, 9.5) and not clashes(true, 10, 9) and not clashes(true, 10, nil),
		"otherwise"
	)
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

local function rig(s: any, cues: { any }, roll: number?): any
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
			return roll or 0.5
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

add("player skips a cue by its chance without starting the cooldown", function(s)
	local rare = cue("rare", { chance = 0.35, minGap = 25 })
	local quiet = rig(s, { rare })
	assert(not quiet.player:play("rare") and #quiet.requests == 0, "roll 0.5 is above the chance")
	local loud = rig(s, { rare }, 0.2)
	assert(loud.player:play("rare"), "roll 0.2 is below the chance")
	loud.time = 24
	assert(not loud.player:play("rare"), "cooldown")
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

-- Length of the clips in whole seconds, as the Creator Store lists them (looked up 2026-12-25).
local CLIP_SECONDS: { [string]: number } = {
	["9125652466"] = 1, -- heroHurt
	["9125652956"] = 1,
	["9125652133"] = 1,
	["9114625192"] = 1, -- goblinHurt
	["9114623727"] = 1,
	["9120791804"] = 2, -- wolfHurt
	["9117358258"] = 1, -- boarHurt
	["9117357588"] = 1,
	["9118058248"] = 1, -- ratHurt
	["9118056709"] = 2,
	["9118059660"] = 2,
	["9125652949"] = 1, -- banditHurt
	["9125652443"] = 1,
	["9125652427"] = 1,
	["9113542363"] = 1, -- skeletonHurt
	["9113542386"] = 1,
	["9113542208"] = 1,
	["9125475729"] = 1, -- spiderHurt
	["9113991080"] = 2,
}
local ONE_SHOT_LIMIT = 20 -- SoundBackend frees a voice after this time at the latest

-- How many of 20 hits, `spacing` seconds apart, sound with the shipped cue. A voice is free only when its clip has ended.
-- ends = false: no clip ever loads, so only the limit frees a voice.
local function heard(s: any, entry: any, spacing: number, ends: boolean): number
	local now, playing = 0, {}
	local roll = 0
	local player = s.Player.new({
		cues = { [entry.id] = entry },
		buses = s.SD.BUSES,
		pick = s.Director.pick,
		now = function()
			return now
		end,
		random = function() -- 0, 0.37, 0.74, 0.11, ...: every variant and pitch, always the same
			roll = (roll + 0.37) % 1
			return roll
		end,
		spawn = function(request: any)
			local id = string.match(request.assetId, "%d+") :: string
			local seconds = assert(CLIP_SECONDS[id], "length of " .. id .. " unknown") / request.speed
			table.insert(playing, {
				endsAt = now + (if ends then math.min(seconds, ONE_SHOT_LIMIT) else ONE_SHOT_LIMIT),
				onDone = request.onDone,
			})
			return { fadeOut = function() end }
		end,
	})
	local count = 0
	for hit = 1, 20 do
		now = 100 + hit * spacing
		for index = #playing, 1, -1 do
			if playing[index].endsAt <= now then
				local voice: any = table.remove(playing, index)
				voice.onDone()
			end
		end
		count += if player:play(entry.id, "here") then 1 else 0
	end
	return count
end

add("20 hits in a row give 20 cries and 20 grunts with clips of their real length", function(s)
	local cues = s.SD.build(s.DR)
	-- Own cry: one enemy (1.2 s, SurvivorCoreAdapter.ENEMY_ATTACK_COOLDOWN), three at once, a quick dagger.
	for _, spacing in ipairs({ 1.2, 0.4, 0.45 }) do
		local count = heard(s, cues.heroHurt, spacing, true)
		assert(count == 20, string.format("heroHurt every %.2f s: %d of 20", spacing, count))
	end
	-- Grunt: the fastest weapon allowed (0.35 s, WeaponStats.MIN_COOLDOWN) and two attackers with a dagger.
	local grunts: { [string]: boolean } = { banditHurt = true }
	for enemyType in pairs(s.SD.ENEMY_VOICES) do
		grunts[s.SD.hurtCue(enemyType, false)] = true
	end
	for id in pairs(grunts) do
		for _, spacing in ipairs({ 0.35, 0.45 / 2 }) do
			local longest = 0
			for _, asset in ipairs(cues[id].ids) do
				longest = math.max(longest, CLIP_SECONDS[string.match(asset, "%d+") :: string])
			end
			if spacing == 0.35 or longest <= 1 then
				local count = heard(s, cues[id], spacing, true)
				assert(count == 20, string.format("%s every %.3f s: %d of 20", id, spacing, count))
			end
		end
	end
	-- The rig does notice missing voices: with one voice, and with clips that never load.
	local single = table.clone(cues.heroHurt)
	single.maxVoices = 1
	assert(heard(s, single, 0.4, true) < 20, "one voice is too few")
	assert(heard(s, cues.heroHurt, 0.4, false) == 3, "clips that never load block their voices")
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
