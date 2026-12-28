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
		name = "camp guards: a held one-time guard answers for itself, releases cleanly and cannot be shared",
		run = function(s)
			local guards = s.load()
			local open = false
			local release = guards.hold("Mission-1", function(): boolean
				return open
			end)
			expect(release ~= nil, "held")
			expect(guards.hold("Mission-1", function(): boolean
				return true
			end) == nil, "one id, one lock")
			expect(guards.hold("", function(): boolean
				return true
			end) == nil, "empty id refused")
			expect(guards.locked("Mission-1"), "locked while not cleared, even without a director")
			open = true
			expect(not guards.locked("Mission-1"), "open")
			guards.register(function(): boolean
				return false
			end)
			expect(
				not guards.locked("Mission-1") and guards.locked("Other"),
				"the director only answers for its own"
			)
			guards.hold("Throws", function(): boolean
				error("boom")
			end)
			expect(guards.locked("Throws"), "a throwing answer stays locked")
			release()
			expect(guards.locked("Mission-1"), "after release the director answers: not cleared")
			expect(guards.hold("Mission-1", function(): boolean
				return true
			end) ~= nil, "the id is free again")
		end,
	},
	{
		name = "camp guards wiring: a chest asks the server before it rolls, with the site fixed at placement",
		run = function(s)
			local service = s.read("src/server/LootContainerService.luau")
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			local houses = s.read("src/server/HouseContainers.luau")
			local function within(text: string, needle: string): number
				local found = string.find(text, needle, 1, true)
				assert(found, needle)
				return found
			end
			local openAt = within(service, "if not state.open then")
			local lockAt = within(service, "if CampGuards.locked(spec.guard) then")
			local rollAt = within(service, "WorldGrantRules.search(state, spec.roll, ")
			expect(openAt < lockAt and lockAt < rollAt, "open check, lock, roll")
			local function at(needle: string): number
				return within(chests, needle)
			end
			local body = string.sub(service, lockAt, (string.find(service, "\n\t\tend\n", lockAt, true)))
			expect(string.find(body, "Die Wachen leben noch. Besiege sie zuerst!", 1, true), "message")
			expect(string.find(body, "\t\t\treturn", 1, true), "refused")
			at("local plan = RealmLayout.get()")
			at("placeRealmChest(marker, RealmLayout.guardOf(plan, marker.instance))")
			expect(not string.find(chests, ".guards", 1, true), "only the accessor decides, also on failure")
			at("makeChest(Vector3.new(pos.x, pos.y, pos.z), guard)")
			at("\t\tguard = guard,\n")
			within(houses, "RealmLayout.guardOfHouse(plan, house, ")
			within(houses, "\t\tguard = guard,\n")
			for _, text in ipairs({ chests, houses, service }) do
				expect(not string.find(text, "GuardSite", 1, true), "RealmLayout alone resolves the site")
				expect(not string.find(text, "plan.guards", 1, true), "only the accessors decide")
			end
		end,
	},
}

return cases
