--!strict
-- Client sound player: limits, variants and loop crossfades. No requires and no engine globals; the engine part is
-- the injected `spawn` (SoundBackend), so Lune tests it with fakes.
-- deps = {
--   cues, buses, pick (SoundDirector.pick),
--   now    = () -> number
--   random = () -> number in [0, 1)
--   spawn  = (request) -> Voice?   request = { assetId, volume, speed, loop, fadeIn, position?, range?, onDone }
-- }
-- Voice = { fadeOut = (seconds) -> () }   onDone fires exactly once, when a one-shot voice is gone.
export type SoundPlayer = {
	play: (self: SoundPlayer, cueId: string, position: any?) -> boolean,
	loop: (self: SoundPlayer, channel: string, cueId: string?) -> (),
	stop: (self: SoundPlayer) -> (),
}

local SoundPlayer = {}

SoundPlayer.CROSSFADE = 3 -- seconds

function SoundPlayer.new(deps: any): SoundPlayer
	local lastStart: { [string]: number } = {}
	local lastVariant: { [string]: number } = {}
	local voices: { [string]: number } = {}
	local loops: { [string]: { cueId: string, voice: any } } = {}
	local stopped = false

	local function start(cue: any, position: any?, fadeIn: number, onDone: () -> ()): any?
		local index = deps.pick(#cue.ids, lastVariant[cue.id], deps.random())
		if index == 0 then
			return nil
		end
		lastVariant[cue.id] = index
		return deps.spawn({
			assetId = cue.ids[index],
			volume = cue.volume * deps.buses[cue.bus],
			speed = 1 + (deps.random() * 2 - 1) * cue.pitchSpread,
			loop = cue.loop,
			fadeIn = fadeIn,
			position = if cue.range ~= nil then position else nil,
			range = cue.range,
			onDone = onDone,
		})
	end

	local self = {}

	function self.play(_: any, cueId: string, position: any?): boolean
		local cue = deps.cues[cueId]
		if stopped or cue == nil or cue.loop or #cue.ids == 0 then
			return false
		end
		if cue.range ~= nil and position == nil then
			return false
		end
		local now = deps.now()
		local last = lastStart[cueId]
		if (last ~= nil and now - last < cue.minGap) or (voices[cueId] or 0) >= cue.maxVoices then
			return false
		end
		if cue.chance ~= nil and deps.random() >= cue.chance then
			return false
		end
		lastStart[cueId] = now
		voices[cueId] = (voices[cueId] or 0) + 1
		start(cue, position, 0, function()
			voices[cueId] -= 1
		end)
		return true
	end

	-- Makes cueId the only loop of the channel; nil or a silent cue fades the channel out.
	function self.loop(_: any, channel: string, cueId: string?)
		local cue = if cueId ~= nil and not stopped then deps.cues[cueId] else nil
		if cue ~= nil and (not cue.loop or #cue.ids == 0) then
			cue = nil
		end
		local current = loops[channel]
		if current ~= nil then
			if cue ~= nil and current.cueId == cue.id then
				return
			end
			loops[channel] = nil
			current.voice.fadeOut(SoundPlayer.CROSSFADE)
		end
		if cue ~= nil then
			local voice = start(cue, nil, SoundPlayer.CROSSFADE, function() end)
			if voice ~= nil then
				loops[channel] = { cueId = cue.id, voice = voice }
			end
		end
	end

	function self.stop(_: any)
		stopped = true
		for channel, entry in pairs(loops) do
			loops[channel] = nil
			entry.voice.fadeOut(0)
		end
	end

	return self :: any
end

return SoundPlayer
