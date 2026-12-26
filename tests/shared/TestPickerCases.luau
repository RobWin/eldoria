--!strict
-- Studio-only weapon picker: catalogue from the real ItemData, the give plan on a small fake inventory, the server script
-- with fakes and the source guards that keep it off a live server. Lune only: no Studio run, no real equipment.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaTestPicker.server.luau"
local CLIENT = "src/client/EldoriaTestPicker.client.luau"

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

-- Backpack of `capacity` cells (one per stack) and worn slots, with the refusals of the real Port that matter here.
local function newInventory(s: any, capacity: number): any
	local inv: any = { grid = {}, worn = {}, held = nil, published = 0, nextId = 0 }
	local function isStarter(id: string): boolean
		return table.find(s.starters, id) ~= nil
	end
	function inv.put(id: string, count: number?): string
		inv.nextId += 1
		table.insert(inv.grid, { itemId = id, instanceId = "i" .. inv.nextId, count = count or 1 })
		return "i" .. inv.nextId
	end
	function inv.wear(slot: string, id: string)
		inv.nextId += 1
		inv.worn[slot] = { slot = slot, itemId = id, instanceId = "i" .. inv.nextId }
	end
	function inv.count(id: string): number
		local n = 0
		for _, stack in ipairs(inv.grid) do
			n += if stack.itemId == id then stack.count else 0
		end
		return n
	end
	inv.deps = {
		wornPieces = function()
			local out = {}
			for _, slot in ipairs({ "weapon1", "weapon2", "offhand" }) do
				table.insert(out, inv.worn[slot])
			end
			return out
		end,
		stackIds = function()
			local out: any = {}
			for _, stack in ipairs(inv.grid) do
				out[stack.itemId] = out[stack.itemId] or {}
				table.insert(out[stack.itemId], stack.instanceId)
			end
			return out
		end,
		dropWorn = function(_: any, instanceId: string)
			for slot, piece in pairs(inv.worn) do
				if piece.instanceId == instanceId then
					inv.worn[slot] = nil
					return true
				end
			end
			return false
		end,
		dropStack = function(_: any, instanceId: string)
			for index, stack in ipairs(inv.grid) do
				if stack.instanceId == instanceId and not isStarter(stack.itemId) then
					table.remove(inv.grid, index)
					return true
				end
			end
			return false
		end,
		fitCount = function()
			return capacity - #inv.grid
		end,
		owned = function()
			local out: any = {}
			for _, stack in ipairs(inv.grid) do
				out[stack.itemId] = (out[stack.itemId] or 0) + stack.count
			end
			return out
		end,
		addUpTo = function(_: any, id: string, count: number)
			if #inv.grid >= capacity then
				return 0
			end
			inv.put(id, count)
			return count
		end,
		grant = function(_: any, id: string): (boolean, string?)
			if inv.refuse or #inv.grid >= capacity then
				return false, "full"
			end
			inv.put(id)
			return true, nil
		end,
		equip = function(_: any, instanceId: string, slot: string): (boolean, string?)
			local occupant = inv.worn[slot]
			local held = inv.held and s.items[inv.held]
			if inv.noEquip or (slot == "offhand" and held and held.twoHanded) then
				return false, "not_allowed"
			end
			-- swapRoom: free cells the displaced piece needs beyond the one the new piece leaves
			if occupant and inv.swapRoom and capacity - #inv.grid < inv.swapRoom then
				return false, "full"
			end
			for index, stack in ipairs(inv.grid) do
				if stack.instanceId == instanceId then
					table.remove(inv.grid, index)
					if occupant then
						table.insert(
							inv.grid,
							{ itemId = occupant.itemId, instanceId = occupant.instanceId, count = 1 }
						)
					end
					inv.worn[slot] = { slot = slot, itemId = stack.itemId, instanceId = stack.instanceId }
					return true, nil
				end
			end
			return false, "not_found"
		end,
		heldPiece = function()
			for _, slot in ipairs({ "weapon1", "weapon2", "offhand" }) do
				if inv.worn[slot] and inv.worn[slot].itemId == inv.held then
					return inv.worn[slot]
				end
			end
			return nil
		end,
		publish = function()
			inv.published += 1
		end,
		unequipTools = function()
			inv.held = nil
		end,
		hold = function(_: any, piece: any)
			inv.held = piece.itemId
			return true
		end,
	}
	return inv
end

local function setup(s: any, capacity: number): (any, (string) -> (boolean, string))
	local entries = s.picker.byId(s.picker.catalog(s.items, s.starters))
	local inv = newInventory(s, capacity)
	return inv,
		function(id: string): (boolean, string)
			return s.picker.give(inv.deps, entries, "player", entries[id])
		end
end

-- The server script with fakes; `give` calls are recorded.
local function newServer(s: any, isStudio: boolean): any
	local world = s.fakes.newEnvironment()
	local env = world.env
	world.runService.IsStudio = function(): boolean
		return isStudio
	end
	local made: { any } = {}
	env.Instance = {
		new = function(): any
			local remote = s.fakes.newRemoteEvent()
			table.insert(made, remote)
			return remote
		end,
	}
	local spawned, given = {}, {}
	local spawnAnswer = { code = "requested" }
	local storage: any = {
		WaitForChild = function(): any
			return { Invoke = function() end }
		end,
		FindFirstChild = function(_: any, name: string): any
			eq(name, s.picker.SPAWN_FUNCTION, "function name")
			return {
				Invoke = function(_: any, _player: any, action: string): string
					table.insert(spawned, action)
					return spawnAnswer.code
				end,
			}
		end,
	}
	local getService = env.game.GetService
	env.game = {
		GetService = function(self: any, name: string): any
			return if name == "ServerStorage" then storage else getService(self, name)
		end,
	}
	local picker = table.clone(s.picker)
	picker.give = function(_: any, _: any, _: any, entry: any): (boolean, string)
		table.insert(given, entry.id)
		return true, "held"
	end
	world.port = {
		isLoaded = function(): boolean
			return world.loaded ~= false
		end,
		grantsClosed = function(): boolean
			return world.closed == true
		end,
	}
	env.require = s.fakes.makeRequire({
		["Eldoria/TestPicker"] = picker,
		["Eldoria/SurvivorCoreAdapter"] = { STARTER_TOOLS = s.starters },
		["Eldoria/CooldownGate"] = s.gate,
		["Eldoria/ItemData"] = { Items = s.items },
		["Eldoria/RangedWeapon"] = {
			AMMO_ATTRIBUTES = { bow = "EldoriaTestArrow", crossbow = "EldoriaTestBolt" },
		},
		HandTools = {},
		EldoriaSurvivorCorePort = world.port,
	}, "test picker server")
	env.script = s.fakes.node({ "EldoriaTestPicker" })
	s.load(SERVER, env)
	world.made, world.given, world.spawned, world.spawnAnswer = made, given, spawned, spawnAnswer
	if made[1] then
		local player = s.fakes.newPlayer("Tester")
		player.Character = s.fakes.newCharacter(s.fakes.newHumanoid())
		world.players:join(player)
		world.player = player
		function world.ask(id: any): string
			made[1].sentToClients = {}
			made[1]:Fire(player, id)
			return made[1].sentToClients[1].args[2]
		end
	end
	return world
end

local cases: { Case } = {
	{
		name = "test picker: strict Studio switch",
		run = function(s)
			eq(s.picker.isEnabled(true), true, "Studio")
			for _, value in ipairs({ false, 1, "true", {} } :: { any }) do
				eq(s.picker.isEnabled(value), false, tostring(value))
			end
			eq(s.picker.isEnabled(nil), false, "nil")
		end,
	},
	{
		name = "test picker: catalogue holds every weapon, shield and ammo of ItemData and no starter tool",
		run = function(s)
			local catalog = s.picker.catalog(s.items, s.starters)
			local entries = s.picker.byId(catalog)
			local expected, unused = 0, {}
			for id, item in pairs(s.items) do
				local wanted = not table.find(s.starters, id)
					and (
						(item.Type == "Tool" and item.equipSlot == "weapon")
						or item.canBlock
						or item.Type == "Ammo"
					)
				eq(entries[id] ~= nil, wanted == true, id)
				expected += if wanted then 1 else 0
			end
			eq(#catalog, expected, "entries")
			for _, entry in ipairs(catalog) do
				assert(table.find(s.picker.GROUPS, entry.group), entry.id .. " has a tab")
				if entry.unused then
					table.insert(unused, entry.id)
				end
			end
			eq(#unused, 0, "a weapon type is named by every ammunition")
			for _, id in ipairs({ "BowElfYew", "BowOrcHorn", "CrossbowDwarfHeavy", "StaffElfMoonwood" }) do
				eq(entries[id].kind, "weapon", id)
				eq(entries[id].twoHanded, true, id .. " two-handed")
			end
			eq(entries.ShieldOrcScrapwood.kind, "shield", "shield")
		end,
	},
	{
		name = "test picker: requests are known ids only; every answer and label has a text",
		run = function(s)
			local entries = s.picker.byId(s.picker.catalog(s.items, s.starters))
			for _, id in ipairs({ "WoodenShield", "dummy", "attacker", "clear" }) do
				eq(s.picker.isRequest(entries, id), true, id)
			end
			for _, id in ipairs({ "Wood", "OldSword", "", string.rep("a", 65), 5, {}, true } :: { any }) do
				eq(s.picker.isRequest(entries, id), false, tostring(id))
			end
			eq(s.picker.isRequest(entries, nil), false, "nil")
			for prefix, list in
				pairs({ [""] = s.picker.CODES, group_ = s.picker.GROUPS, action_ = s.picker.ACTIONS } :: any)
			do
				for _, key in ipairs(list) do
					assert(s.loc.CATALOG["picker." .. prefix .. key], "text " .. prefix .. key)
				end
			end
		end,
	},
	{
		name = "test picker: a weapon replaces weapon2 and is held; a two-handed one takes the shield off",
		run = function(s)
			local inv, give = setup(s, 5)
			inv.wear("weapon1", "OldSword")
			inv.wear("weapon2", "SpearHuman")
			inv.wear("offhand", "WoodenShield")
			eq(select(2, give("IronSword")), "held", "one-handed")
			eq(inv.worn.weapon2.itemId, "IronSword", "worn")
			eq(inv.held, "IronSword", "in the hand")
			eq(inv.worn.offhand.itemId, "WoodenShield", "the shield stays")
			eq(#inv.grid, 0, "the old weapon is gone, not in the backpack")
			eq(select(2, give("StaffElfMoonwood")), "held", "two-handed")
			eq(inv.worn.offhand, nil, "the shield is off")
			eq(inv.held, "StaffElfMoonwood", "staff in the hand")
			eq(inv.worn.weapon1.itemId, "OldSword", "weapon1 untouched")
			assert(inv.published >= 2, "published")
		end,
	},
	{
		name = "test picker: a starter tool in weapon2 survives in the backpack",
		run = function(s)
			local inv, give = setup(s, 3)
			inv.wear("weapon2", s.starters[1])
			eq(select(2, give("IronSword")), "held", "code")
			eq(inv.count(s.starters[1]), 1, "kept")
		end,
	},
	{
		name = "test picker: a shield goes into the offhand; with a two-handed weapon2 the hand takes weapon1",
		run = function(s)
			local inv, give = setup(s, 3)
			inv.wear("weapon1", "OldSword")
			inv.wear("weapon2", "ElderStaff")
			inv.held = "ElderStaff"
			eq(select(2, give("ShieldElfLeaf")), "held", "code")
			eq(inv.worn.offhand.itemId, "ShieldElfLeaf", "worn")
			eq(inv.held, "OldSword", "weapon1 in the hand")
			inv.wear("weapon2", "IronSword")
			eq(select(2, give("ShieldHumanHeater")), "held", "again")
			eq(inv.worn.offhand.itemId, "ShieldHumanHeater", "replaced")
			eq(inv.held, "IronSword", "a one-handed weapon2 is held")
		end,
	},
	{
		name = "test picker: a full backpack loses only catalogue weapons and shields, one by one in id order",
		run = function(s)
			local inv, give = setup(s, 4)
			for _, id in ipairs({ "Wood", "OldSword", "WoodenShield", "AxeOrcWar" }) do
				inv.put(id)
			end
			eq(select(2, give("IronSword")), "held", "code")
			eq(inv.count("AxeOrcWar"), 0, "first id deleted")
			eq(inv.count("WoodenShield"), 1, "no more than needed")
			eq(inv.count("Wood") + inv.count("OldSword"), 2, "others stay")

			local stuck, giveStuck = setup(s, 2)
			stuck.put("Wood")
			stuck.put("OldSword")
			stuck.wear("weapon2", "SpearHuman")
			local ok, code = giveStuck("IronSword")
			eq(ok, false, "refused")
			eq(code, "full", "code")
			eq(#stuck.grid, 2, "nothing deleted")
			eq(stuck.worn.weapon2.itemId, "SpearHuman", "the worn weapon stays")
		end,
	},
	{
		name = "test picker: a refused grant keeps the worn weapon; a refused equip leaves the item in the backpack",
		run = function(s)
			local inv, give = setup(s, 3)
			inv.wear("weapon2", "SpearHuman")
			inv.refuse = true
			eq(select(2, give("IronSword")), "refused", "grant")
			eq(inv.worn.weapon2.itemId, "SpearHuman", "kept")
			eq(inv.published, 1, "published")
			inv.refuse, inv.noEquip = nil, true
			eq(select(2, give("IronSword")), "in_backpack", "equip")
			eq(inv.count("IronSword"), 1, "one copy")
			eq(select(2, give("IronSword")), "in_backpack", "again")
			eq(inv.count("IronSword"), 1, "still one copy")
		end,
	},
	{
		name = "test picker: full, refused grant and a failed equip keep the piece in hand",
		run = function(s)
			for _, fail in ipairs({ "full", "refused", "equip" }) do
				for _, id in ipairs({ "IronSword", "ShieldElfLeaf" }) do
					local inv, give = setup(s, if fail == "full" then 1 else 4)
					inv.wear("weapon2", "ElderStaff")
					inv.wear("offhand", "WoodenShield")
					inv.held = "ElderStaff"
					inv.put("Wood")
					inv.refuse, inv.noEquip = fail == "refused", fail == "equip"
					local label = fail .. " " .. id
					eq(select(2, give(id)), if fail == "equip" then "in_backpack" else fail, label)
					eq(inv.held, "ElderStaff", label .. " held")
					eq(inv.worn.weapon2.itemId, "ElderStaff", label .. " worn")
					eq(inv.worn.offhand.itemId, "WoodenShield", label .. " shield")
				end
			end
		end,
	},
	{
		name = "test picker: a swap without room for the displaced piece evicts and tries again",
		run = function(s)
			local inv, give = setup(s, 3)
			inv.wear("weapon2", "ElderStaff")
			inv.put("AxeOrcWar")
			inv.put("Wood")
			inv.swapRoom = 1
			eq(select(2, give("IronSword")), "held", "code")
			eq(inv.worn.weapon2.itemId, "IronSword", "worn")
			eq(inv.count("ElderStaff") + inv.count("AxeOrcWar"), 0, "displaced dropped, room made")
			eq(inv.count("Wood"), 1, "others stay")
		end,
	},
	{
		name = "test picker: ammunition is filled up to 99, never beyond",
		run = function(s)
			local inv, give = setup(s, 3)
			inv.put("Arrow", 40)
			eq(select(2, give("Arrow")), "ammo_added", "code")
			eq(inv.count("Arrow"), 99, "filled")
			give("Arrow")
			eq(inv.count("Arrow"), 99, "stays")
			eq(inv.held, nil, "nothing in the hand")
		end,
	},
	{
		name = "test picker server: a live server creates nothing",
		run = function(s)
			local world = newServer(s, false)
			eq(#world.made, 0, "instances")
			eq(world.players.PlayerRemoving:connectionCount(), 0, "connections")
		end,
	},
	{
		name = "test picker server: checks id, rate, load state, life and the grant gate before a grant",
		run = function(s)
			local world = newServer(s, true)
			eq(world.made[1].Name, s.picker.REMOTE, "one remote")
			for _, id in ipairs({ "Wood", "OldSword", 5, {}, string.rep("x", 100) } :: { any }) do
				eq(world.ask(id), "unknown_item", tostring(id))
			end
			eq(world.ask("IronSword"), "held", "accepted")
			eq(world.ask("IronSword"), "too_fast", "rate")
			local function later(id: string): string
				world.clock:advance(1)
				return world.ask(id)
			end
			world.loaded = false
			eq(later("IronSword"), "not_loaded", "loading")
			world.loaded, world.closed = true, true
			eq(later("IronSword"), "closed", "travelling")
			world.closed = false
			eq(later("dummy"), "requested", "enemy")
			eq(table.concat(world.spawned, " "), "dummy", "function")
			world.spawnAnswer.code = "limit"
			eq(later("attacker"), "limit", "the answer of the spawn is passed on")
			world.player.Character.humanoid.Health = 0
			eq(later("IronSword"), "dead", "dead")
			eq(table.concat(world.given, " "), "IronSword", "one grant in all")
			eq(world.player:GetAttribute("EldoriaTestArrow"), nil, "no ammunition chosen")
			world.player.Character.humanoid.Health = 100
			eq(later("WarArrow"), "held", "ammunition")
			eq(world.player:GetAttribute("EldoriaTestArrow"), "WarArrow", "chosen")
			eq(later("CrossbowBolt"), "held", "bolt")
			eq(world.player:GetAttribute("EldoriaTestBolt"), "CrossbowBolt", "bolt chosen")
			later("IronSword")
			eq(world.player:GetAttribute("EldoriaTestArrow"), "WarArrow", "a bolt or weapon keeps the arrow")
		end,
	},
	{
		name = "test picker guard: Studio check before any side effect, on both sides and for the enemies",
		run = function(s)
			local source = s.read(SERVER)
			local at = string.find(
				source,
				"if not TestPicker.isEnabled(RunService:IsStudio()) then\n\treturn\nend\n",
				1,
				true
			) :: number
			assert(at, "server guard")
			for _, needle in ipairs({
				":Connect(",
				"Instance.new",
				"Port",
				"ServerStorage",
				":Invoke",
				"task.",
			}) do
				local first = string.find(source, needle, 1, true)
				assert(first == nil or first > at, needle .. " before the server guard")
			end
			local client = s.read(CLIENT)
			local clientAt =
				string.find(client, "if not RunService:IsStudio() then\n\treturn\nend\n", 1, true) :: number
			assert(clientAt, "client guard")
			for _, needle in ipairs({ ":Connect(", "Instance.new", "require(", "WaitForChild" }) do
				assert(
					(string.find(client, needle, 1, true) :: number) > clientAt,
					needle .. " before the client guard"
				)
			end
			local main = s.read("src/server/EldoriaServer.server.luau")
			local gate =
				string.find(main, 'if game:GetService("RunService"):IsStudio() then\n', 1, true) :: number
			local event = string.find(main, '"' .. s.picker.SPAWN_FUNCTION .. '"', 1, true) :: number
			assert(gate and event and gate < event, "enemy event behind the Studio check")
			eq(string.find(string.sub(main, gate, event), "\nend\n", 1, true), nil, "inside that block")
			local readers = {}
			for _, path in ipairs(s.listAll("src")) do
				local normal = string.gsub(path, "\\", "/")
				if
					string.find(normal, "%.luau$")
					and not string.find(normal, "TestPicker", 1, true)
					and (
						string.find(s.read(path), "TestPicker", 1, true)
						and not string.find(normal, "/Loc.luau", 1, true)
						and not string.find(normal, "/EldoriaServer.server.luau", 1, true)
						and not string.find(normal, "/EldoriaSurvivorCorePort.luau", 1, true)
					)
				then
					table.insert(readers, normal)
				end
			end
			eq(table.concat(readers, ", "), "", "no other reader")
		end,
	},
}

return cases
