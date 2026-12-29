--!strict
-- When the mouth has which shape while a voice clip plays: from a track prepared for the line (MouthTracks), else from the
-- loudness of the clip. Pure: no engine globals, so Lune tests it. See docs/MOUTH-MOVEMENT.md.
local MouthMotion = {}

MouthMotion.FLOOR_DB = -30 -- quieter counts as silence
MouthMotion.CEILING_DB = -10 -- as loud as the loudest syllables of the spoken taunts
MouthMotion.CURVE = 1.6 -- above 1: only stressed syllables open the mouth wide
MouthMotion.ATTACK = 0.025 -- seconds; opens fast
MouthMotion.RELEASE = 0.06 -- seconds; closes slower
MouthMotion.STAGES = { 0.12, 0.38, 0.68 } -- lower bounds of the stages 1, 2, 3; below the first one: 0, closed
MouthMotion.HYSTERESIS = 0.05 -- a stage is left only this far below its bound, so the plate does not flicker

-- rms: AudioAnalyzer.RmsLevel; volume: AudioPlayer.Volume of the same clip, so a quiet cue still moves the mouth.
function MouthMotion.target(rms: number, volume: number): number
	if not (rms > 0 and volume > 0) then
		return 0
	end
	local db = 20 * math.log10(rms / volume)
	local span = (db - MouthMotion.FLOOR_DB) / (MouthMotion.CEILING_DB - MouthMotion.FLOOR_DB)
	return math.clamp(span, 0, 1) ^ MouthMotion.CURVE
end

function MouthMotion.new()
	local open, stage = 0, 0
	local self = {}

	-- One frame. Returns openness 0..1 and the stage 0..#STAGES.
	function self.step(rms: number, volume: number, dt: number): (number, number)
		local target = MouthMotion.target(rms, volume)
		local time = if target > open then MouthMotion.ATTACK else MouthMotion.RELEASE
		open += (target - open) * (1 - math.exp(-math.max(dt, 0) / time))
		if target == 0 and open < 0.01 then
			open = 0
		end
		while stage < #MouthMotion.STAGES and open >= MouthMotion.STAGES[stage + 1] do
			stage += 1
		end
		while stage > 0 and open < MouthMotion.STAGES[stage] - MouthMotion.HYSTERESIS do
			stage -= 1
		end
		return open, stage
	end

	return self
end

MouthMotion.STAGE_SHAPES = { "small", "mid", "wide" }
MouthMotion.VOICE = "hero" -- cue ids of the own character's voice start with it (SoundDefs)

-- The shape of a track at a time of the clip; "rest" before its first entry.
function MouthMotion.shapeAt(track: { { any } }, time: number): string
	local shape = "rest"
	for _, step in track do
		if step[1] > time then
			break
		end
		shape = step[2]
	end
	return shape
end

-- trackOf(assetId) -> track?; show(shape) is called on changes only. listen fits SoundBackend.start, step(dt) runs every
-- frame. One clip moves the mouth at a time: the newest, but a grunt does not interrupt a spoken line.
function MouthMotion.driver(trackOf: (string) -> any, show: (string) -> ())
	local current: any = nil
	local shown = "rest"
	local self = {}

	local function set(shape: string)
		if shape ~= shown then
			shown = shape
			show(shape)
		end
	end

	function self.listen(request: any, meter: any): (() -> ())?
		if string.sub(request.cueId, 1, #MouthMotion.VOICE) ~= MouthMotion.VOICE then
			return nil
		end
		local track = trackOf(request.assetId)
		if track == nil and current ~= nil and current.track ~= nil then
			return nil
		end
		local voice = { track = track, meter = meter, motion = MouthMotion.new(), opened = false }
		current = voice
		return function()
			if current == voice then
				current = nil
				set("rest")
			end
		end
	end

	function self.step(dt: number)
		local voice = current
		if voice == nil then
			return
		end
		if voice.track ~= nil then
			local time = voice.meter.time()
			set(if time > 0 then MouthMotion.shapeAt(voice.track, time) else "rest") -- 0: the clip still loads
			return
		end
		local rms, volume = voice.meter.level()
		local _, stage = voice.motion.step(rms, volume, dt)
		voice.opened = voice.opened or stage > 0
		set(MouthMotion.STAGE_SHAPES[stage] or if voice.opened then "closed" else "rest")
	end

	return self
end

return MouthMotion
