--!strict
-- Tests for the audio modules: SoundDefs, SoundDirector, SoundPlayer, SoundHub and SoundBackend on fake Instances.
-- Subject: { DR, SD, Director, Feedback = HitFeedback, Player, newHub, loadBackend, read } built by tests/run.luau.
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
		assert(cues[id].volume >= 1.5 * cues.enemyAttack.volume, id .. " against the attack")
		assert(cues[id].volume > cues.weaponClash.volume, id .. " against the clash")
	end
	assert(cues.heroHurt.chance == 1, "every hit")
	assert(cues.ratHurt.volume >= 1.5 * cues.goblinHurt.volume, "the quiet clips of the rat")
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
	assert(s.Director.wind(scene({ weather = "Rain" })) == "windLight", "rain keeps the light wind")
end)

add("no wind loop in nice weather (the leaf rustle sounds like rain)", function(s)
	for _, weather in ipairs({ "Clear", "Cloudy", "Fog" }) do
		for _, clock in ipairs({ 2, 12 }) do
			assert(s.Director.wind(scene({ weather = weather, clock = clock })) == nil, weather)
		end
	end
	assert(s.Director.wind(scene({ weather = nil })) == nil, "no weather state")
	assert(s.Director.wind(scene({ weather = "Storm" })) == "windStrong", "storm unchanged")
end)

add("the sunny sample mood treats rain and storm as dry, nothing else changes", function(s)
	local perceived = s.Director.perceivedWeather
	assert(perceived("Rain", true) == "Clear" and perceived("Storm", true) == "Clear", "dry in the mood")
	assert(perceived("Rain", false) == "Rain" and perceived("Storm", false) == "Storm", "unchanged outside")
	assert(perceived("Fog", true) == "Fog" and perceived("Cloudy", true) == "Cloudy", "other states stay")
	assert(perceived(nil, true) == nil, "no state")
	local at = scene({ weather = perceived("Storm", true), clock = 2 })
	assert(s.Director.ambience(at) == "ambienceNight", "no storm loop")
	assert(s.Director.wind(at) == nil, "no storm wind")
	local due = s.Director.newSpots(function()
		return 0.5
	end)
	due(0, at)
	for _, spot in ipairs(due(1000, at)) do
		assert(spot.id ~= "thunderFar" and spot.id ~= "thunderNear", "no thunder")
	end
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
				local wind = s.Director.wind(at)
				assert(wind == nil or cues[wind].loop, "wind")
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
	for _, enemyType in ipairs({
		"Goblin",
		"Kobold",
		"Bandit",
		"Wolf",
		"WildBoar",
		"Skeleton",
		"GiantRat",
		"OrcRaider",
		"DwarfOutlaw",
		"ElfRogue",
	}) do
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

add("taunt is for a boss always, for a leader or a cleared camp sometimes, for others never", function(s)
	local chance, sometimes = s.Director.tauntChance, s.Director.TAUNT_SOMETIMES
	assert(sometimes > 0.3 and sometimes < 0.4, "about every third time")
	assert(chance("Boss", false) == 1 and chance("Boss", true) == 1, "boss")
	assert(chance("Elite", false) == sometimes and chance("Elite", true) == sometimes, "leader")
	assert(chance("Normal", true) == sometimes and chance("Veteran", true) == sometimes, "camp cleared")
	for _, rank in ipairs({ "Normal", "Veteran", "Unknown" }) do
		assert(chance(rank, false) == 0, rank)
	end
	assert(chance(nil, nil) == 0, "no rank")
	local cues = s.SD.build(s.DR)
	assert(cues.heroTaunt.chance == 1 and cues.heroTauntOrcGerman.chance == 1, "the cue does not roll again")
end)

add(
	"taunt waits until no enemy attacks, keeps a minute between two and is dropped when it comes too late",
	function(s)
		local step = s.Director.tauntStep
		assert(step(100.5, 100, nil, 0) == "wait", "the enemy falls first")
		assert(step(101, 100, 99, 0) == "speak", "last enemy down")
		assert(step(101, 100, 99, 1) == "wait", "still fighting another one")
		assert(step(104, 100, 99, 1) == "speak", "the other one is calm")
		assert(
			step(101, 100, nil, 0, 50) == "wait" and step(110, 100, nil, 0, 50) == "speak",
			"a minute of pause"
		)
		assert(step(121, 100, nil, 0) == "drop", "too late")
	end
)

add("taunt has one voice per race, speaks the player's language and laughs without recordings", function(s)
	local function all(): boolean
		return true
	end
	local cue = s.Director.tauntCue
	local cues = s.SD.build(s.DR)
	for _, race in ipairs({ "Human", "Elf", "Dwarf", "Orc" }) do
		assert(cue(race, "de-de", all) == "heroTaunt" .. race .. "German", race .. " German")
		assert(cue(race, "en-us", all) == "heroTaunt" .. race .. "English", race .. " English")
		for _, language in ipairs({ "German", "English" }) do
			local id = "heroTaunt" .. race .. language
			assert(cues[id] ~= nil and not cues[id].loop, id)
		end
	end
	assert(cue("Orc", "DE", all) == "heroTauntOrcGerman", "locale case")
	assert(cue("Orc", "fr-fr", all) == "heroTauntOrcEnglish", "everything else is English")
	assert(cue(nil, "de-de", all) == "heroTauntHumanGerman", "no race yet")
	assert(cue("Goblin", "de-de", all) == "heroTauntHumanGerman", "unknown race")
	assert(cue("Elf", "de-de", function()
		return false
	end) == "heroTaunt" and cues.heroTaunt ~= nil, "no recordings yet")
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
	assert(r.player:play("far", "here", 450) and r.requests[3].range == 450, "range of this play")
	assert(r.player:play("hit", "here", 450) and r.requests[4].range == nil, "a 2D cue stays 2D")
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
	local got: any
	hub.install({
		play = function(_: any, id: string, position: any, range: number?)
			got = { id, position, range } :: { any }
			return true
		end,
	})
	assert(hub.play("hit", "here", 450) == true, "played")
	assert(got[1] == "hit" and got[2] == "here" and got[3] == 450, "forwards")
	hub.install({
		play = function()
			error("boom")
		end,
	})
	assert(hub.play("hit") == false, "an audio error never reaches combat code")
end)

-- SoundBackend with the cues on fake Instances. b.made = all Instances; an Instance is gone when it or a parent is
-- destroyed. b.timers = task.delay calls, run by hand.
local function newBackend(s: any, cues: any, onVoice: any?): any
	local b: any = { made = {}, timers = {}, tweens = {}, preloaded = {} }
	local function instance(className: string): any
		local inst: any = { ClassName = className, handlers = {}, plays = 0, playing = false }
		function inst.Destroy(self: any)
			self.destroyed, self.playing = true, false
		end
		function inst.SetDistanceAttenuation(self: any, curve: any)
			self.curve = curve
		end
		function inst.Play(self: any)
			self.playing = true
			self.plays += 1
		end
		function inst.Stop(self: any)
			self.playing = false
		end
		inst.Ended = {
			Once = function(_: any, run: () -> ()): any
				inst.handlers[run] = true
				return {
					Disconnect = function()
						inst.handlers[run] = nil
					end,
				}
			end,
		}
		table.insert(b.made, inst)
		return inst
	end
	local services: { [string]: any } = {
		SoundService = instance("SoundService"),
		ContentProvider = {
			PreloadAsync = function(_: any, list: { any })
				b.preloaded = list
			end,
		},
		TweenService = {
			Create = function(_: any, target: any, _info: any, goal: any): any
				local tween: any = { target = target, goal = goal, cancelled = false, Play = function() end }
				function tween.Cancel(self: any)
					self.cancelled = true
				end
				table.insert(b.tweens, tween)
				return tween
			end,
		},
	}
	local module = s.loadBackend({
		game = {
			GetService = function(_: any, name: string): any
				return assert(services[name], name)
			end,
		},
		workspace = {
			Terrain = instance("Terrain"),
			CurrentCamera = instance("Camera"),
			GetPropertyChangedSignal = function(): any
				return {
					Connect = function(): any
						return { Disconnect = function() end }
					end,
				}
			end,
		},
		Instance = { new = instance },
		TweenInfo = { new = function() end },
		task = {
			spawn = function(run: () -> ())
				run()
			end,
			delay = function(_: number, run: () -> ())
				table.insert(b.timers, run)
			end,
		},
	})
	-- The Instances of a class that are still there.
	function b.alive(className: string): { any }
		local out = {}
		for _, inst in ipairs(b.made) do
			local at = inst
			while at ~= nil and not at.destroyed do
				at = at.Parent
			end
			if at == nil and inst.ClassName == className then
				table.insert(out, inst)
			end
		end
		return out
	end
	-- The playing AudioPlayers, in the order of their creation.
	function b.playing(): { any }
		local out = {}
		for _, source in ipairs(b.alive("AudioPlayer")) do
			if source.playing then
				table.insert(out, source)
			end
		end
		return out
	end
	-- The clip of a player has reached its end.
	function b.finish(source: any)
		source.playing, source.TimePosition = false, 1.5
		for run in pairs(table.clone(source.handlers)) do
			source.handlers[run] = nil
			run()
		end
	end
	b.ended = 0
	function b.voice(changes: { [string]: any }?): any
		local request: { [string]: any } = {
			assetId = "a",
			volume = 0.5,
			speed = 1,
			loop = false,
			fadeIn = 0,
			onDone = function()
				b.ended += 1
			end,
		}
		for key, value in pairs(changes or {}) do
			request[key] = value
		end
		return b.backend.spawn(request)
	end
	b.backend = module.start(cues, onVoice)
	return b
end

add(
	"backend tells a listener about every one-shot voice; the analyzer exists only on demand and goes with it",
	function(s)
		local heardIds, meter, stops = {}, nil :: any, 0
		local b = newBackend(s, {}, function(request: any, given: any): any
			table.insert(heardIds, request.assetId)
			meter = given
			return function()
				stops += 1
			end
		end)
		b.voice({ assetId = "wind", loop = true })
		assert(#heardIds == 0, "no loops")
		b.voice({ assetId = "line" })
		assert(#heardIds == 1 and heardIds[1] == "line", "one-shot")
		local source = b.playing()[2]
		source.TimePosition = 0.4
		assert(meter.time() == 0.4 and #b.alive("AudioAnalyzer") == 0, "time only")
		local wires = #b.alive("Wire")
		meter.level()
		local analyzer = b.alive("AudioAnalyzer")[1]
		analyzer.RmsLevel = 0.2
		local rms, volume = meter.level()
		assert(rms == 0.2 and volume == 0.5 and #b.alive("AudioAnalyzer") == 1, "one analyzer")
		assert(#b.alive("Wire") == wires + 1, "wired")
		b.finish(source)
		assert(stops == 1 and #b.alive("AudioAnalyzer") == 0 and #b.alive("Wire") == wires - 1, "all gone")
	end
)

add("backend loads one player per effect clip at the start and grows to the voices that overlap", function(s)
	local cues = s.SD.build(s.DR)
	local clips, count = {}, 0
	for _, entry in pairs(cues) do
		if entry.bus == "effects" then
			for _, id in ipairs(entry.ids) do
				count += if clips[id] then 0 else 1
				clips[id] = true
			end
		end
	end
	local shipped = newBackend(s, cues)
	local sources = shipped.alive("AudioPlayer")
	assert(
		#sources == count and #shipped.preloaded == count and count > 0,
		"one per clip, also of shared ones"
	)
	for _, source in ipairs(sources) do
		assert(clips[source.Asset] and not source.playing, "silent, effects only")
	end

	local b = newBackend(s, { hit = cue("hit", { ids = { "a" } }) })
	local first = b.alive("AudioPlayer")[1]
	b.voice({ position = "here", range = 50 })
	assert(#b.alive("AudioPlayer") == 1 and first.playing, "the loaded player")
	b.voice({ position = "there", range = 450 })
	b.voice()
	assert(#b.alive("AudioPlayer") == 3 and #b.playing() == 3, "overlapping voices have own players")
	local emitters = b.alive("AudioEmitter")
	assert(#emitters == 2 and emitters[1].curve[50] == 0 and emitters[2].curve[450] == 0, "own ranges")
	assert(#b.alive("Wire") == 4, "listener and three voices")
	b.finish(first)
	assert(b.ended == 1 and #b.playing() == 2 and #b.alive("AudioEmitter") == 1, "one end ends one voice")
	for _, source in ipairs(b.playing()) do
		b.finish(source)
	end
	assert(b.ended == 3 and #b.alive("Wire") == 1 and #b.alive("Attachment") == 0, "nothing of a use stays")
	for _ = 1, 3 do
		b.voice()
	end
	assert(#b.alive("AudioPlayer") == 3 and #b.playing() == 3, "all three are used again")
end)

add("backend resets a reused player, and the old timer, end and fade cannot reach the new use", function(s)
	local b = newBackend(s, { hit = cue("hit", { ids = { "a" } }) })
	local source = b.alive("AudioPlayer")[1]
	local old = b.voice({ volume = 0.2, speed = 0.9 })
	old.fadeOut(5)
	local oldEnd: any = next(source.handlers)
	b.finish(source)
	assert(b.tweens[1].cancelled, "the fade ends with its voice")
	b.voice({ volume = 1.4, speed = 1.05 })
	assert(source.plays == 2 and source.playing and #b.alive("AudioPlayer") == 1, "used again")
	assert(
		source.TimePosition == 0 and source.Volume == 1.4 and source.PlaybackSpeed == 1.05,
		"from the start"
	)
	b.timers[1]() -- the limit of the first use
	b.timers[2]() -- the end of its fade
	oldEnd()
	old.fadeOut(0)
	assert(source.playing and b.ended == 1 and #b.alive("Wire") == 2, "the new use goes on")
	b.timers[3]()
	assert(not source.playing and b.ended == 2, "its own limit frees a voice that never ends")
	b.timers[3]()
	b.voice()
	b.voice()
	assert(#b.alive("AudioPlayer") == 2 and #b.playing() == 2, "it was given back once")
end)

add("backend gives a loop its own player, and stop leaves nothing", function(s)
	local b = newBackend(s, { hit = cue("hit", { ids = { "a" } }) })
	local song = b.voice({ assetId = "song", loop = true, fadeIn = 3 })
	local source = b.playing()[1]
	assert(source.Looping and source.Volume == 0 and b.tweens[1].goal.Volume == 0.5, "fades in")
	assert(#b.timers == 0, "no limit for a loop")
	song.fadeOut(3)
	assert(b.tweens[1].cancelled and b.tweens[2].goal.Volume == 0, "fades out")
	b.timers[1]()
	assert(source.destroyed and b.ended == 1, "gone")
	b.voice({ position = "here", range = 50 })
	b.voice({ assetId = "song", loop = true })
	b.backend.stop()
	assert(b.ended == 3, "every voice is done")
	for _, className in ipairs({
		"AudioPlayer",
		"Wire",
		"Attachment",
		"AudioEmitter",
		"AudioListener",
		"Folder",
	}) do
		assert(#b.alive(className) == 0, className .. " stays")
	end
end)

return cases
