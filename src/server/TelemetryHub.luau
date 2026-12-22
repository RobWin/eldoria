--!strict
-- Telemetry hub (issue #19, ADR 0023 amendment 3): the holder gameplay code calls into. No work
-- on require. install(telemetry) builds the pure TelemetryGameplay mapping around the injected
-- telemetry object; uninstall drops it. Every function here never yields and never throws, and is
-- a no-op while nothing is installed, so a gameplay hook can never break or delay a commit.
-- Callers invoke the functions AFTER the authoritative outcome is committed.
local TelemetryGameplay = require(script.Parent.TelemetryGameplay)

local TelemetryHub = {}

local current: TelemetryGameplay.Gameplay? = nil

function TelemetryHub.install(telemetry: TelemetryGameplay.Telemetry)
	current = TelemetryGameplay.create(telemetry)
end

function TelemetryHub.uninstall()
	current = nil
end

function TelemetryHub.isInstalled(): boolean
	return current ~= nil
end

function TelemetryHub.joined(player: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.joined, player)
	end
end

function TelemetryHub.died(player: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.died, player)
	end
end

function TelemetryHub.enemyKilled(player: any, enemyId: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.enemyKilled, player, enemyId)
	end
end

function TelemetryHub.harvested(player: any, itemId: any, granted: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.harvested, player, itemId, granted)
	end
end

function TelemetryHub.crafted(player: any, recipeId: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.crafted, player, recipeId)
	end
end

function TelemetryHub.consumed(player: any, itemId: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.consumed, player, itemId)
	end
end

function TelemetryHub.looted(player: any, itemId: any, source: any, amount: any)
	local gameplay = current
	if gameplay then
		pcall(gameplay.looted, player, itemId, source, amount)
	end
end

return TelemetryHub
