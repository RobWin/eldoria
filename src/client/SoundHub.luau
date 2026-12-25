--!strict
-- Entry point for client scripts that want a sound: SoundHub.play("swing"). It forwards to the player installed by
-- EldoriaAudio (the only owner of audio instances) and does nothing until then. Fire and forget, never throws.
local SoundHub = {}

local installed: any = nil

function SoundHub.install(player: any?)
	installed = player
end

-- range: see SoundPlayer.play
function SoundHub.play(cueId: string, position: any?, range: number?): boolean
	if installed == nil then
		return false
	end
	local ok, played = pcall(installed.play, installed, cueId, position, range)
	return ok and played == true
end

return SoundHub
