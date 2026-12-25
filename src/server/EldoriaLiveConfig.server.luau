--[[
	Eldoria - live-config composition root (epic #1, ADR 0023 amendment 4).

	Installs the LiveConfig holder around the real ConfigService (server only), prefetches the
	per-player snapshot when a player joins (never inside a gameplay call) and releases it on leave.
	Gameplay code reads values lazily through LiveConfig.getGlobal / getPlayer. A missing or failing
	ConfigService only means the code defaults apply. Publishing configs and experiments is done by the
	owner in Creator Hub; nothing here creates or changes them.
	Not executed in Lune or Studio so far (UNVERIFIED); the holder is tested with a fake port.
]]

local Players = game:GetService("Players")

local LiveConfig = require(script.Parent.LiveConfig)

local okService, service = pcall(function()
	return game:GetService("ConfigService")
end)

if okService and service ~= nil then
	LiveConfig.install({
		getGlobalAsync = function()
			return service:GetConfigAsync()
		end,
		getPlayerAsync = function(player)
			return service:GetConfigForPlayerAsync(player)
		end,
		spawn = function(fn)
			task.spawn(fn)
		end,
	})
else
	warn("[Eldoria] live config: ConfigService unavailable; code defaults apply.")
end

Players.PlayerAdded:Connect(LiveConfig.prefetch)
Players.PlayerRemoving:Connect(LiveConfig.release)
for _, player in ipairs(Players:GetPlayers()) do
	LiveConfig.prefetch(player)
end

game:BindToClose(LiveConfig.uninstall)
