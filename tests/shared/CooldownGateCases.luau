--!strict
-- Tests for src/shared/Eldoria/CooldownGate.luau (swing cooldown that survives weapon swaps).
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "cooldowngate blocks until ready and is per key",
		run = function(gate)
			local g = gate.new(0.6)
			assert(gate.tryAcquire(g, "p1", 10), "first swing allowed")
			assert(not gate.tryAcquire(g, "p1", 10.3), "blocked inside cooldown")
			assert(gate.tryAcquire(g, "p2", 10.3), "other player independent")
			assert(gate.tryAcquire(g, "p1", 10.6), "allowed when cooldown elapsed")
		end,
	},
	{
		name = "cooldowngate persists when the weapon changes (equip swap exploit)",
		run = function(gate)
			local g = gate.new(0.6)
			-- Keyed by player, not by tool: swapping tools at t=0.1 must not reset the cooldown.
			assert(gate.tryAcquire(g, "p1", 0), "swing with sword")
			assert(not gate.tryAcquire(g, "p1", 0.1), "swing with axe right after equip is blocked")
			gate.forget(g, "p1")
			assert(gate.tryAcquire(g, "p1", 0.2), "forget clears state on leave")
		end,
	},
}

return cases
