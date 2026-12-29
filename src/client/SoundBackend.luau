--!strict
-- Engine side of SoundPlayer: AudioPlayer -> Wire -> AudioDeviceOutput for 2D sounds and AudioPlayer -> Wire ->
-- AudioEmitter -> AudioListener for sounds in the world (https://create.roblox.com/docs/audio/objects).
-- Emitters and the listener share an own interaction group, so a default listener of the place cannot play them twice.
-- A new AudioPlayer loads its clip first and starts late (0.15 - 0.45 s in Studio). So the players of one-shot sounds are
-- kept per clip and used again: one per clip of the effects bus from the start, more when voices overlap. Attachment,
-- emitter and wire belong to one use; a loop has a player of its own.
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local GROUP = "Eldoria"
local FULL_VOLUME_STUDS = 8
local ONE_SHOT_LIMIT = 20 -- seconds; frees a voice whose asset never loads and so never ends

local SoundBackend = {}

local function wire(source: Instance, target: Instance, parent: Instance): Instance
	local link = Instance.new("Wire")
	link.SourceInstance = source
	link.TargetInstance = target
	link.Parent = parent
	return link
end

-- cues = result of SoundDefs.build
-- onVoice(request, meter) -> stop?   optional, called for every one-shot sound that starts; stop runs once when it ends.
--   meter.time()  -> seconds of the clip that have played, 0 while it still loads
--   meter.level() -> loudness (RMS) and volume of the clip; the first call creates its AudioAnalyzer
function SoundBackend.start(cues: any, onVoice: ((any, any) -> (() -> ())?)?): any
	local folder = Instance.new("Folder")
	folder.Name = "EldoriaAudio"
	local output = Instance.new("AudioDeviceOutput")
	output.Parent = folder
	local listener = Instance.new("AudioListener")
	listener.AudioInteractionGroup = GROUP
	wire(listener, output, folder)
	folder.Parent = SoundService

	local function followCamera()
		listener.Parent = workspace.CurrentCamera
	end
	followCamera()
	local cameraChanged = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(followCamera)

	local idle: { [string]: { any } } = {} -- [assetId] = its players that are not in use
	local running: { [() -> ()]: boolean } = {} -- finish of every voice

	local function newPlayer(assetId: string): any
		local source = Instance.new("AudioPlayer")
		source.Asset = assetId
		source.Parent = folder
		return source
	end

	local loading = {}
	for _, cue in pairs(cues) do
		if cue.bus == "effects" and not cue.loop then
			for _, assetId in ipairs(cue.ids) do
				if idle[assetId] == nil then -- cues share clips
					local source = newPlayer(assetId)
					idle[assetId] = { source }
					table.insert(loading, source)
				end
			end
		end
	end
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, loading) -- yields; without it the players still load
	end)

	local function acquire(assetId: string): any
		local free = idle[assetId]
		return if free ~= nil and #free > 0 then table.remove(free) else newPlayer(assetId)
	end

	local function release(source: any, assetId: string)
		source:Stop()
		idle[assetId] = idle[assetId] or {}
		table.insert(idle[assetId], source)
	end

	local function spawnVoice(request: any): any
		local source = if request.loop then newPlayer(request.assetId) else acquire(request.assetId)
		source.Looping = request.loop
		source.PlaybackSpeed = request.speed
		source.Volume = if request.fadeIn > 0 then 0 else request.volume
		source.TimePosition = 0

		local link: Instance -- everything that belongs to this use only
		if request.position ~= nil then
			local attachment = Instance.new("Attachment")
			attachment.Name = "EldoriaSound"
			attachment.Parent = workspace.Terrain
			attachment.WorldPosition = request.position
			local emitter = Instance.new("AudioEmitter")
			emitter.AudioInteractionGroup = GROUP
			emitter:SetDistanceAttenuation({
				[0] = 1,
				[FULL_VOLUME_STUDS] = 1,
				[request.range / 2] = 0.3,
				[request.range] = 0,
			})
			emitter.Parent = attachment
			wire(source, emitter, attachment)
			link = attachment
		else
			link = wire(source, output, folder)
		end

		local fade: any = nil
		local function fadeTo(volume: number, seconds: number)
			if fade ~= nil then
				fade:Cancel()
			end
			fade = TweenService:Create(source, TweenInfo.new(seconds), { Volume = volume })
			fade:Play()
		end

		-- Ends this use only: once done, its timer and its Ended cannot reach the next use of the player.
		local done = false
		local ended: any = nil
		local analyzer: any = nil
		local analyzerWire: any = nil
		local stopListener: (() -> ())? = nil
		local function finish()
			if done then
				return
			end
			done = true
			running[finish] = nil
			if ended ~= nil then
				ended:Disconnect()
			end
			if fade ~= nil then
				fade:Cancel()
			end
			link:Destroy()
			if stopListener ~= nil then
				stopListener()
			end
			if analyzer ~= nil then
				analyzerWire:Destroy()
				analyzer:Destroy()
			end
			if request.loop then
				source:Destroy()
			else
				release(source, request.assetId)
			end
			request.onDone()
		end
		running[finish] = true
		if not request.loop then
			ended = source.Ended:Once(finish)
			task.delay(ONE_SHOT_LIMIT, finish)
		end
		source:Play()
		if onVoice ~= nil and not request.loop then
			stopListener = onVoice(request, {
				time = function(): number
					return source.TimePosition
				end,
				level = function(): (number, number)
					if analyzer == nil then
						analyzer = Instance.new("AudioAnalyzer")
						analyzer.Parent = folder
						analyzerWire = wire(source, analyzer, folder)
					end
					return analyzer.RmsLevel, source.Volume
				end,
			})
		end
		if request.fadeIn > 0 then
			fadeTo(request.volume, request.fadeIn)
		end
		return {
			fadeOut = function(seconds: number)
				if done then
					return
				end
				if seconds <= 0 then
					finish()
					return
				end
				fadeTo(0, seconds)
				task.delay(seconds, finish)
			end,
		}
	end

	return {
		spawn = spawnVoice,
		stop = function()
			for finish in pairs(table.clone(running)) do
				finish()
			end
			cameraChanged:Disconnect()
			listener:Destroy()
			folder:Destroy()
		end,
	}
end

return SoundBackend
