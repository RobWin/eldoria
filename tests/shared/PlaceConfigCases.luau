--!strict
-- Tests for src/shared/Eldoria/PlaceConfig.luau (pure place-role lookup).
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local UNIVERSE = 10791440766
local HUB = 139294693100935
local OLD_HUB = 88476492267325
local REALMS = {
	Humans = 75514499572181,
	Elves = 125591122962083,
	Dwarves = 116380495773514,
	Orcs = 70528221358250,
	four = 76842038277632,
}

local cases: { Case } = {
	{
		name = "placeconfig: hub, the four realms and the combined place are known by place and universe id",
		run = function(p)
			expect(p.role(HUB, UNIVERSE) == "hub" and p.HUB_PLACE_ID == HUB, "new hub and return target")
			expect(p.role(OLD_HUB, UNIVERSE) == "hub" and p.realmOf(OLD_HUB) == nil, "old hub still hub")
			expect(p.boot(OLD_HUB, UNIVERSE).role == "hub" and p.boot(HUB, UNIVERSE).transit == true)
			for name, id in pairs(REALMS) do
				expect(p.role(id, UNIVERSE) == "realm", name)
				expect(p.realmOf(id) == name and p.REALMS[name] == id, name)
			end
			expect(p.realmOf(HUB) == nil and p.realmOf(1) == nil and p.realmOf(nil) == nil)
		end,
	},
	{
		name = "placeconfig: unknown places, foreign universes and unsaved files are the sandbox",
		run = function(p)
			for _, ids in ipairs({
				{ 0, 0 },
				{ 1, UNIVERSE },
				{ HUB, 0 },
				{ OLD_HUB, 0 },
				{ REALMS.Elves, 42 },
			}) do
				expect(p.role(ids[1], ids[2]) == "sandbox")
			end
			expect(p.role(nil, nil) == "sandbox")
			expect(p.role(tostring(HUB), UNIVERSE) == "sandbox", "a string is not a place id")
		end,
	},
	{
		name = "placeconfig: the sandbox boots everything it always did",
		run = function(p)
			local boot = p.boot(0, 0)
			expect(boot.role == "sandbox" and boot.lootChests == "greenvale" and not boot.starterKitOnly)
			for _, key in ipairs({
				"settlementChest",
				"prototype",
				"greenvaleEnemies",
				"savedInventory",
				"savedPosition",
				"pickups",
			}) do
				expect(boot[key] == true, key)
			end
			expect(not boot.transit and not boot.openDeposits, "nothing travels from or to the sandbox")
			expect(boot.healthRegen == false, "only items heal")
			expect(boot.fallDamage == true and boot.drowning == true, "a deep fall and water hurt")
		end,
	},
	{
		name = "placeconfig: hub keeps only the settlement chest, a realm only its own chests",
		run = function(p)
			local hub, realm = p.boot(HUB, UNIVERSE), p.boot(REALMS.Orcs, UNIVERSE)
			expect(hub.settlementChest and hub.lootChests == "none" and hub.openDeposits)
			expect(hub.healthRegen == true and realm.healthRegen == false, "health refills in the hub only")
			expect(hub.drowning == false and realm.drowning == true, "nobody drowns in the hub")
			expect(hub.fallDamage == false and realm.fallDamage == true, "no fall damage in the hub")
			expect(not realm.settlementChest and realm.lootChests == "realm" and not realm.openDeposits)
			for _, boot in ipairs({ hub, realm }) do
				expect(boot.starterKitOnly and not boot.prototype and not boot.greenvaleEnemies)
				expect(not boot.savedPosition and table.isfrozen(boot))
				-- A saved inventory would come back on every hub join, next to the stash that travelled.
				expect(not boot.savedInventory and not boot.pickups and boot.transit)
			end
		end,
	},
	{
		name = "placeconfig: the combined place boots like every realm and favours no people",
		run = function(p)
			expect(p.realmOf(76842038277632) == "four")
			expect(p.boot(REALMS.four, UNIVERSE) == p.boot(REALMS.Humans, UNIVERSE), "same boot flags")
			expect(p.weaponPeopleOf(REALMS.four) == nil, "no weapon people")
			expect(p.weaponPeopleOf(REALMS.Humans) == "human", "single realms keep theirs")
			expect(p.role(REALMS.four, 0) == "sandbox", "foreign universe")
		end,
	},
	{
		name = "placeconfig: a gate leads only to the place listed for its realm name",
		run = function(p)
			for name, id in pairs(REALMS) do
				expect(p.gateDestination(name, id) == id, name)
			end
			expect(p.gateDestination("Elves", REALMS.Orcs) == nil, "name and place must match")
			expect(p.gateDestination("Hub", HUB) == nil and p.gateDestination("Elves", 1) == nil)
			expect(p.gateDestination(nil, REALMS.Elves) == nil and p.gateDestination("Elves", nil) == nil)
			expect(p.gateDestination("Elves", tostring(REALMS.Elves)) == nil, "a string is not a place id")
		end,
	},
	{
		name = "placeconfig: a gate label is its display name, else the realm name",
		run = function(p)
			expect(p.gateLabel("four", "Vier Reiche") == "Vier Reiche", "display name wins")
			expect(
				p.gateLabel("four", "") == "four" and p.gateLabel("four", nil) == "four",
				"empty or missing"
			)
			expect(
				p.gateLabel("Elves", 5) == "Elves" and p.gateLabel("Elves", true) == "Elves",
				"not a string"
			)
		end,
	},
	{
		name = "placeconfig: the run slice is on in a realm, off in the hub, and follows the flag elsewhere",
		run = function(p)
			expect(p.runSliceEnabled("realm", false) and p.runSliceEnabled("realm", nil))
			expect(not p.runSliceEnabled("hub", true))
			expect(p.runSliceEnabled("sandbox", true) and not p.runSliceEnabled("sandbox", false))
			expect(not p.runSliceEnabled(nil, false) and not p.runSliceEnabled("sandbox", "yes"))
		end,
	},
}

return cases
