--!strict
-- Tests for src/server/CampGuards.luau (pure) and a source guard for the locked chests. No Studio execution.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local cases: { Case } = {
	{
		name = "camp guards: unguarded loot is open, guarded loot is locked until the camp is cleared",
		run = function(s)
			local guards = s.load()
			expect(not guards.locked(nil) and not guards.locked(""), "never guarded")
			expect(guards.locked("Wreck"), "nothing registered: closed")
			local open: { [string]: boolean } = {}
			local asked = 0
			guards.register(function(id: string): boolean
				asked += 1
				return open[id] == true
			end)
			expect(not guards.locked(nil) and asked == 0, "no question for unguarded loot")
			expect(guards.locked("Wreck"), "not cleared")
			open.Wreck = true
			expect(not guards.locked("Wreck") and guards.locked("Mound"), "per site")
			open.Wreck = false
			expect(guards.locked("Wreck"), "asked every time: locked again after a respawn")
		end,
	},
	{
		name = "camp guards wiring: a chest asks the server before it rolls, with the site fixed at placement",
		run = function(s)
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			local function at(needle: string): number
				local found = string.find(chests, needle, 1, true)
				assert(found, needle)
				return found
			end
			local openAt = at("if not WorldGrantRules.personalIsOpen(state, player.UserId, os.clock()) then")
			local lockAt = at("if CampGuards.locked(guard) then")
			local rollAt = at("WorldGrantRules.personalBegin(state, userId, os.clock(), rollLoot)")
			expect(openAt < lockAt and lockAt < rollAt, "open check, lock, roll")
			local body = string.sub(chests, lockAt, (string.find(chests, "\n\t\tend\n", lockAt, true)))
			expect(string.find(body, "Die Wachen leben noch. Besiege sie zuerst!", 1, true), "message")
			expect(string.find(body, "\t\t\treturn", 1, true), "refused")
			at("local plan = RealmLayout.get()")
			at("placeRealmChest(marker, RealmLayout.guardOf(plan, marker.instance))")
			expect(not string.find(chests, ".guards", 1, true), "only the accessor decides, also on failure")
			at("makeChest(Vector3.new(pos.x, pos.y, pos.z), guard)")
			expect(not string.find(chests, "GuardSite", 1, true), "RealmLayout alone resolves the site")
		end,
	},
}

return cases
