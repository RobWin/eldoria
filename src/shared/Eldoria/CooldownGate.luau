--!strict
-- Pure per-key cooldown gate (no Roblox services). The server keys it by player so a cooldown
-- survives weapon swaps; it also serves as the per-player remote rate limiter of the hotbar.

export type Gate = { cooldown: number, readyAt: { [any]: number } }

local CooldownGate = {}

function CooldownGate.new(cooldown: number): Gate
	return { cooldown = cooldown, readyAt = {} }
end

-- Returns true and starts the cooldown when `key` is ready at time `now`; false otherwise.
function CooldownGate.tryAcquire(gate: Gate, key: any, now: number): boolean
	local ready = gate.readyAt[key]
	if ready ~= nil and ready > now then
		return false
	end
	gate.readyAt[key] = now + gate.cooldown
	return true
end

function CooldownGate.forget(gate: Gate, key: any)
	gate.readyAt[key] = nil
end

return CooldownGate
