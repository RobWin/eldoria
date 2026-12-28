--!strict
-- Pure decisions about which sound belongs to the current situation (no Instances, no services).
-- Presentation only: the inputs are values the server already publishes.
export type Scene = {
	role: string, -- PlaceConfig.Role
	weather: string?,
	clock: number, -- Lighting.ClockTime, 0..24
}
export type RunView = { running: boolean, channelling: boolean, alive: boolean }

local SoundDirector = {}

SoundDirector.DAWN = 6
SoundDirector.DUSK = 19

local function isDay(scene: Scene): boolean
	return scene.clock >= SoundDirector.DAWN and scene.clock < SoundDirector.DUSK
end

-- Music plays in the hub only. A run lives from nature, weather and enemies (owner decision, 2026-12-23).
function SoundDirector.music(scene: Scene): string?
	return if scene.role == "hub" then "musicHub" else nil
end

function SoundDirector.ambience(scene: Scene): string
	if scene.weather == "Storm" then
		return "ambienceStorm"
	elseif scene.weather == "Rain" then
		return "ambienceRain"
	elseif not isDay(scene) then
		return "ambienceNight"
	end
	return if scene.role == "hub" then "ambienceDay" else "ambienceForest"
end

-- The wind loop is a leaf rustle that sounds like rain, so it plays only with bad weather: strong in a storm, light in
-- rain. In Clear, Cloudy, Fog (and without weather state) there is no wind loop.
function SoundDirector.wind(scene: Scene): string?
	if scene.weather == "Storm" then
		return "windStrong"
	elseif scene.weather == "Rain" then
		return "windLight"
	end
	return nil
end

-- What the client treats as the weather. While the sunny sample mood (player attribute EldoriaSampleMood, set by
-- EldoriaFirstSuccess near the start area) is active, rain and storm are dry for this client: no rain or storm loop,
-- no thunder, no rain particles. The server weather is not changed.
function SoundDirector.perceivedWeather(weather: string?, sampleMood: boolean): string?
	if sampleMood and (weather == "Rain" or weather == "Storm") then
		return "Clear"
	end
	return weather
end

-- Single sounds around the player. gap = seconds between two of them, distance = studs from the player.
-- "enemyIdle" is no cue: the caller lets a living enemy nearby speak instead.
export type Spot = {
	id: string,
	gap: { number },
	distance: { number },
	height: number,
	active: (Scene) -> boolean,
}

local function dry(scene: Scene): boolean
	return scene.weather ~= "Rain" and scene.weather ~= "Storm"
end
local function outside(scene: Scene): boolean
	return scene.role ~= "hub"
end

local function spot(
	id: string,
	gap: { number },
	distance: { number },
	height: number,
	active: (Scene) -> boolean
): Spot
	return { id = id, gap = gap, distance = distance, height = height, active = active }
end

SoundDirector.SPOTS = {
	spot("raven", { 25, 60 }, { 40, 100 }, 25, function(scene)
		return outside(scene) and dry(scene) and isDay(scene)
	end),
	spot("hawk", { 70, 150 }, { 60, 120 }, 60, function(scene)
		return outside(scene) and isDay(scene) and scene.weather == "Clear"
	end),
	spot("wings", { 40, 100 }, { 15, 40 }, 12, function(scene)
		return outside(scene) and dry(scene)
	end),
	spot("owl", { 25, 60 }, { 40, 100 }, 20, function(scene)
		return outside(scene) and dry(scene) and not isDay(scene)
	end),
	-- Far away on purpose: a wolf that can attack growls, it never howls.
	spot("wolfHowl", { 80, 180 }, { 180, 260 }, 0, function(scene)
		return outside(scene) and dry(scene) and not isDay(scene)
	end),
	spot("rustle", { 20, 50 }, { 15, 40 }, 0, outside),
	spot("thunderFar", { 12, 30 }, { 0, 0 }, 0, function(scene)
		return scene.weather == "Storm"
	end),
	spot("thunderNear", { 35, 80 }, { 0, 0 }, 0, function(scene)
		return scene.weather == "Storm"
	end),
	spot("enemyIdle", { 5, 12 }, { 0, 0 }, 0, outside),
} :: { Spot }

-- Returns due(now, scene) -> the spots to play now. A spot that becomes active waits one gap first, so entering
-- the night or a storm does not start everything at once.
function SoundDirector.newSpots(random: () -> number): (number, Scene) -> { Spot }
	local nextAt: { [string]: number } = {}
	return function(now: number, scene: Scene): { Spot }
		local result = {}
		for _, entry in ipairs(SoundDirector.SPOTS) do
			local at = nextAt[entry.id]
			if not entry.active(scene) then
				nextAt[entry.id] = nil
			elseif at == nil or now >= at then
				nextAt[entry.id] = now + entry.gap[1] + (entry.gap[2] - entry.gap[1]) * random()
				if at ~= nil then
					table.insert(result, entry)
				end
			end
		end
		return result
	end
end

-- ---------- voice of the own character ----------
SoundDirector.BUMP_FROM = 12 -- studs per second before the collision
SoundDirector.BUMP_TO = 3
SoundDirector.HARD_FALL = 60 -- studs per second at touchdown, about 9 studs of height at default gravity
SoundDirector.CALM_SECONDS = 4
SoundDirector.CLASH_SECONDS = 0.8
SoundDirector.TAUNT_GAP = 25 -- seconds between two taunts, spoken or laughed
SoundDirector.LAUGH_SHARE = 0.25

-- Ran into something: still pushing forward, but the speed of the last sample is gone.
function SoundDirector.bumped(lastSpeed: number, speed: number, pushing: boolean, grounded: boolean): boolean
	return pushing and grounded and lastSpeed >= SoundDirector.BUMP_FROM and speed <= SoundDirector.BUMP_TO
end

-- Mocks only an own kill that ended the fight: with another enemy near, it must be quiet for a while.
function SoundDirector.mayTaunt(
	ownKill: boolean,
	now: number,
	lastThreat: number?,
	enemiesNear: number,
	lastTaunt: number?
): boolean
	return ownKill
		and (lastTaunt == nil or now - lastTaunt >= SoundDirector.TAUNT_GAP)
		and (enemiesNear == 0 or lastThreat == nil or now - lastThreat >= SoundDirector.CALM_SECONDS)
end

-- The taunt cue for Player.LocaleId and a roll in [0, 1): spoken in the player's language (German or English), at
-- times a laugh. `spoken(cueId)` tells whether the cue has recordings; without them it is always a laugh.
function SoundDirector.tauntCue(localeId: string, roll: number, spoken: (string) -> boolean): string
	local german = string.sub(string.lower(localeId), 1, 2) == "de"
	local line = if german then "heroTauntGerman" else "heroTauntEnglish"
	return if roll >= SoundDirector.LAUGH_SHARE and spoken(line) then line else "heroTaunt"
end

-- Steel on steel: the own blow lands while an armed enemy is swinging. There is no parry; this is sound only.
function SoundDirector.clashes(armed: boolean, now: number, attackedAt: number?): boolean
	return armed and attackedAt ~= nil and now - attackedAt <= SoundDirector.CLASH_SECONDS
end

-- Cue for a change of the published run state, or nil. The run ends together with the channel only on a
-- successful extraction (or a death, which the health tells apart).
function SoundDirector.runCue(before: RunView, after: RunView): string?
	if after.channelling and not before.channelling then
		return "extractStart"
	end
	if before.channelling and not after.channelling then
		if after.running then
			return "extractCancel"
		end
		return if after.alive then "extractSuccess" else nil
	end
	return nil
end

-- Variant index 1..count for a roll in [0, 1); never the same variant twice in a row. 0 when there is none.
function SoundDirector.pick(count: number, last: number?, roll: number): number
	if count <= 1 then
		return count
	end
	if last == nil or last < 1 or last > count then
		return math.clamp(math.floor(roll * count) + 1, 1, count)
	end
	local index = math.clamp(math.floor(roll * (count - 1)) + 1, 1, count - 1)
	return if index >= last then index + 1 else index
end

return table.freeze(SoundDirector)
