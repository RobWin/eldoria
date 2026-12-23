--!strict
-- Pure decisions about which sound belongs to the current situation (no Instances, no services).
-- Presentation only: the inputs are values the server already publishes.
export type Scene = {
	role: string, -- PlaceConfig.Role
	now: number,
	lastThreat: number?, -- time of the last nearby enemy attack or own damage
	weather: string?,
	clock: number, -- Lighting.ClockTime, 0..24
}
export type RunView = { running: boolean, channelling: boolean, alive: boolean }

local SoundDirector = {}

SoundDirector.COMBAT_HOLD = 12 -- seconds the fight music stays after the last threat
SoundDirector.DAWN = 6
SoundDirector.DUSK = 19

function SoundDirector.music(scene: Scene): string
	local threat = scene.lastThreat
	if threat ~= nil and scene.now - threat < SoundDirector.COMBAT_HOLD then
		return "musicCombat"
	end
	return if scene.role == "hub" then "musicHub" else "musicRealm"
end

function SoundDirector.ambience(scene: Scene): string
	if scene.weather == "Rain" or scene.weather == "Storm" then
		return "ambienceRain"
	end
	local day = scene.clock >= SoundDirector.DAWN and scene.clock < SoundDirector.DUSK
	return if day then "ambienceDay" else "ambienceNight"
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
