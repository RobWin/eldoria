--!strict
-- Vendor LoadGate (SurvivorCore systems/LoadGate) plus source-text guards for the bow ammo spend.
-- Lune only; no Studio run. The bow-ammo path is latent today (Adapter.weaponFields gives no weaponAmmo).
-- Subject: { load = () -> module, read = readFile }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local COMBAT = "src/shared/SurvivorCore/systems/Combat.luau"
local MODULE = "src/shared/SurvivorCore/systems/LoadGate.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"

local cases: { Case } = {
	{
		name = "LoadGate: no predicate refuses (fail closed)",
		run = function(s)
			local m = s.load()
			expect(m.allows({}) == false, "no fn must refuse")
			expect(m.allows(nil) == false, "nil player without fn must refuse")
		end,
	},
	{
		name = "LoadGate: true allows, false refuses, receives the player",
		run = function(s)
			local m = s.load()
			local seen = nil
			local p = {}
			m.set(function(player: any)
				seen = player
				return true
			end)
			expect(m.allows(p) == true, "true allows")
			expect(seen == p, "player passed through")
			m.set(function()
				return false
			end)
			expect(m.allows(p) == false, "false refuses")
		end,
	},
	{
		name = "LoadGate: throwing and non-true results refuse",
		run = function(s)
			local m = s.load()
			m.set(function(): any
				error("boom")
			end)
			expect(m.allows({}) == false, "throwing fn refuses")
			for _, bad in { "yes", 1, {}, "true" } :: { any } do
				m.set(function(): any
					return bad
				end)
				expect(m.allows({}) == false, "non-true result refused: " .. tostring(bad))
			end
			m.set(function(): any
				return nil
			end)
			expect(m.allows({}) == false, "nil result refuses")
		end,
	},
	{
		name = "LoadGate: set(nil) resets to refuse; non-function raises",
		run = function(s)
			local m = s.load()
			m.set(function()
				return true
			end)
			expect(m.allows({}) == true, "allowed while set")
			m.set(nil)
			expect(m.allows({}) == false, "reset refuses")
			expect(not pcall(m.set, "nope"), "string raises")
			expect(not pcall(m.set, 5), "number raises")
		end,
	},
	{
		name = "LoadGate: module is require-free",
		run = function(s)
			expect(not string.find(s.read(MODULE), "require(", 1, true), "LoadGate must not require anything")
		end,
	},
	{
		name = "LoadGate: Combat spends bow ammo only after LoadGate.allows; ammo-free bow ungated",
		run = function(s)
			local combat = s.read(COMBAT)
			expect(
				string.find(combat, "local LoadGate = require(script.Parent.LoadGate)", 1, true),
				"Combat requires LoadGate"
			)
			local allowsAt = string.find(combat, "LoadGate.allows(player)", 1, true)
			local removeAt = string.find(combat, "Inventory.remove(player, ammo, 1)", 1, true)
			assert(allowsAt ~= nil and removeAt ~= nil, "both calls present")
			expect(allowsAt < removeAt, "gate check must precede the ammo spend")
			local ammoAt = string.find(combat, 'if ammo ~= "" then', 1, true)
			expect(ammoAt ~= nil and ammoAt < allowsAt, "gate only inside the ammo branch")
			expect(
				string.find(combat, 'source = "bow", reason = "unavailable"', 1, true),
				"refusal reports unavailable"
			)
			local _, n = string.gsub(combat, "Inventory%.remove%(", "")
			expect(n == 1, "Combat has exactly one Inventory.remove call, got " .. tostring(n))
		end,
	},
	{
		name = "LoadGate: startCombat installs Port.isLoaded before combat.start()",
		run = function(s)
			local port = s.read(PORT)
			local fnAt = string.find(port, "function Port.startCombat()", 1, true)
			expect(fnAt ~= nil, "startCombat present")
			local setAt = string.find(port, "systems.LoadGate).set(Port.isLoaded)", fnAt, true)
			local startAt = string.find(port, "combat.start()", fnAt, true)
			expect(setAt ~= nil and startAt ~= nil, "install and start present")
			expect(setAt < startAt, "gate installed before combat.start()")
		end,
	},
	{
		name = "LoadGate: Port keeps exactly two Port.add( texts",
		run = function(s)
			local port = s.read(PORT)
			local _, n = string.gsub(port, "Port%.add%(", "")
			expect(n == 2, "Port.add( count must stay 2, got " .. tostring(n))
		end,
	},
}

return cases
