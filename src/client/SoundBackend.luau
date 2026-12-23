--!strict
-- Engine side of SoundPlayer: AudioPlayer -> Wire -> AudioDeviceOutput for 2D sounds and AudioPlayer -> Wire ->
-- AudioEmitter -> AudioListener for sounds in the world (https://create.roblox.com/docs/audio/objects).
-- Emitters and the listener share an own interaction group, so a default listener of the place cannot play them twice.
-- Runtime behaviour is UNVERIFIED in Studio.
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local GROUP = "Eldoria"
local FULL_VOLUME_STUDS = 8
local ONE_SHOT_LIMIT = 20 -- seconds; frees a voice whose asset never loads and so never ends

local SoundBackend = {}

local function wire(source: Instance, target: Instance, parent: Instance)
	local link = Instance.new("Wire")
	link.SourceInstance = source
	link.TargetInstance = target
	link.Parent = parent
end

function SoundBackend.start(): any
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

	local function spawnVoice(request: any): any
		local source = Instance.new("AudioPlayer")
		source.Asset = request.assetId
		source.Looping = request.loop
		source.PlaybackSpeed = request.speed
		source.Volume = if request.fadeIn > 0 then 0 else request.volume

		local root: Instance = source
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
			source.Parent = attachment
			wire(source, emitter, source)
			root = attachment
		else
			source.Parent = folder
			wire(source, output, source)
		end

		local done = false
		local function finish()
			if not done then
				done = true
				root:Destroy()
				request.onDone()
			end
		end
		if not request.loop then
			source.Ended:Once(finish)
			task.delay(ONE_SHOT_LIMIT, finish)
		end
		source:Play()
		if request.fadeIn > 0 then
			TweenService:Create(source, TweenInfo.new(request.fadeIn), { Volume = request.volume }):Play()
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
				TweenService:Create(source, TweenInfo.new(seconds), { Volume = 0 }):Play()
				task.delay(seconds, finish)
			end,
		}
	end

	return {
		spawn = spawnVoice,
		stop = function()
			cameraChanged:Disconnect()
			listener:Destroy()
			folder:Destroy()
		end,
	}
end

return SoundBackend
