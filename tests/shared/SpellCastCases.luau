--!strict
-- Studio-only spell cast preview: switch, rules, the id -> context table against the REAL SpellFxSpells validators in
-- SpellFxWorld, and the REAL EldoriaSpellCast.server.luau on fakes. The client script runs in BowClientCases.
-- Lune only: nothing is rendered, nothing replicates, no Studio run.
-- Subject: { config, rules, contexts, catalog, healing = HealingUse, items, gate = CooldownGate, readiness, broadcast,
-- roblox, fakes, makeWorld, load, read, listAll }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaSpellCast.server.luau"
local CLIENT = "src/client/EldoriaSpellCast.client.luau"

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function good(s: any, change: { [string]: any }?): any
	local V = s.roblox.Vector3
	local facts: any = {
		spellId = "ember_lance",
		aim = V.new(0, 3, -50),
		origin = V.new(0, 3, 0),
		alive = true,
		loaded = true,
		itemId = "ElderStaff",
		blocking = nil,
		lockUntil = nil,
		serverTime = 100,
	}
	for key, value in pairs(change or {}) do
		facts[key] = value
	end
	return facts
end

-- Facts of a caster in the fake effect world: a real fake Tool, a root part and a character Model.
local function factsIn(s: any, world: any, aim: any): any
	local V = s.roblox.Vector3
	local at = V.new(0, 3, 0)
	local tool = world.newTool(at)
	return {
		owner = 7,
		seed = 12345,
		aim = aim,
		tool = tool,
		tip = world.Core.tipPosition(tool),
		body = world.newPart(at),
		feet = world.newModel(at),
		feetY = 0,
		groundY = 0,
		allies = {},
	}
end

-- ===== server world =====

local function newServer(s: any, isStudio: boolean): any
	local world = s.fakes.newEnvironment()
	local env = world.env
	world.runService.IsStudio = function(): boolean
		return isStudio
	end
	local made: { any } = {}
	env.Instance = {
		new = function(class: string): any
			local inst: any = if class == "Folder"
				then s.fakes.newFolder("Folder")
				else s.fakes.newRemoteEvent()
			table.insert(made, inst)
			return inst
		end,
	}
	env.Random = {
		new = function(): any
			return {
				NextInteger = function(_: any, _low: number, high: number): number
					return high
				end,
			}
		end,
	}
	env.require = s.fakes.makeRequire({
		["Eldoria/SpellCastConfig"] = s.config,
		["Eldoria/SpellCastRules"] = s.rules,
		["Eldoria/CooldownGate"] = s.gate,
		["Eldoria/LoadReadiness"] = s.readiness,
		EldoriaSurvivorCorePort = {
			shotRecipients = function(candidates: any, path: any, shooter: any): any
				return s.broadcast.recipients(candidates, path, s.broadcast.DEFAULT_RADIUS, shooter)
			end,
		},
	}, "spell cast server")
	env.script = s.fakes.node({ "EldoriaSpellCast" })
	s.load(SERVER, env)
	world.made = made
	for _, inst in ipairs(made) do
		world[inst.Name] = inst
	end
	-- A player with a living character; `itemId` is the held Tool.
	function world.join(name: string, position: any, itemId: string?): any
		local player = s.fakes.newPlayer(name)
		player:SetAttribute("EldoriaLoadState", "Ready")
		local character = s.fakes.newCharacter(s.fakes.newHumanoid())
		character.root = { Position = position }
		local find = character.FindFirstChildOfClass
		character.FindFirstChildOfClass = function(self: any, class: string): any
			if class == "Tool" and character.itemId then
				return {
					GetAttribute = function(_: any, key: string): any
						return if key == "_ItemId" then character.itemId else nil
					end,
				}
			end
			return find(self, class)
		end
		character.itemId = itemId
		world.players:join(player)
		world.players:spawn(player, character)
		return player
	end
	function world.receivers(): string
		local names = {}
		for _, sent in ipairs(world.Shown.sentToClients) do
			table.insert(names, sent.player.Name)
		end
		world.last = world.Shown.sentToClients[1]
		world.Shown.sentToClients = {}
		return table.concat(names, " ")
	end
	return world
end

local cases: { Case } = {
	{
		name = "spell cast: own strict Studio-only switch, read by the server script alone, guard before any side effect",
		run = function(s)
			eq(s.config.isEnabled(true), true, "Studio")
			for _, value in ipairs({ false, 1, "true", {} } :: { any }) do
				eq(s.config.isEnabled(value), false, tostring(value))
			end
			eq(s.config.isEnabled(nil), false, "nil")
			local readers = {}
			for _, path in ipairs(s.listAll("src")) do
				local normal = string.gsub(path, "\\", "/")
				if
					string.find(normal, "%.luau$")
					and not string.find(normal, "/SpellCastConfig.luau", 1, true)
					and string.find(s.read(path), "SpellCastConfig", 1, true)
				then
					table.insert(readers, normal)
				end
			end
			eq(#readers, 1, "readers: " .. table.concat(readers, ", "))
			assert(string.find(readers[1], SERVER, 1, true), "the server script")
			local source = s.read(SERVER)
			local guard =
				string.find(source, "SpellCastConfig.isEnabled(RunService:IsStudio())", 1, true) :: number
			for _, needle in ipairs({ "Instance.new", ":Connect(", "Players" }) do
				assert(
					(string.find(source, needle, 1, true) :: number) > guard,
					needle .. " before the guard"
				)
			end
			eq(string.find(source, "BowConfig", 1, true), nil, "not the bow switch")
		end,
	},
	{
		name = "spell cast: preview scripts touch no damage, mana, item or swing path",
		run = function(s)
			for _, path in ipairs({ SERVER, CLIENT }) do
				local source = s.read(path)
				for _, needle in ipairs({
					"TakeDamage",
					"CombatSwing",
					"SurvivorCoreRemotes",
					"Inventory",
					"SoundHub",
					"Health =",
					"Health -=",
				}) do
					eq(string.find(source, needle, 1, true), nil, path .. " uses " .. needle)
				end
			end
			eq(
				string.find(s.read("src/client/EldoriaCombat.client.luau"), "playRemote", 1, true),
				nil,
				"combat"
			)
		end,
	},
	{
		name = "spell cast: aim mode, range and context builder for exactly the 13 catalogue ids",
		run = function(s)
			eq(#s.catalog.IDS, 13, "ids")
			for _, id in ipairs(s.catalog.IDS) do
				local mode, range = s.rules.AIM[id], s.rules.range(id)
				assert(mode == "point" or mode == "ground" or mode == "self", id .. " aim mode")
				assert(range > 0 and range <= 130, id .. " range")
				assert(s.contexts.BUILD[id], id .. " builder")
			end
			for _, map in ipairs({ s.rules.AIM, s.contexts.BUILD }) do
				for id in pairs(map) do
					assert(table.find(s.catalog.IDS, id), "unknown id " .. id)
				end
			end
			eq(s.rules.range("ember_lance"), 120, "lance")
			eq(s.rules.range("storm_thread"), 120, "storm")
			eq(s.rules.range("light_thread"), 55, "thread")
			for _, bad in ipairs({ "nope", 1, {}, "" } :: { any }) do
				eq(s.rules.range(bad), nil, tostring(bad))
			end
		end,
	},
	{
		name = "spell cast: keys are free of the quick heal, selection cycles through all spells, readable names",
		run = function(s)
			local cast, next = s.rules.CAST_KEY, s.rules.NEXT_KEY
			assert(cast ~= next, "two keys")
			assert(cast ~= s.healing.KEY_NAME and next ~= s.healing.KEY_NAME, "not the heal key")
			local id, seen = s.catalog.IDS[1], {}
			for _ = 1, 13 do
				assert(not seen[id], id .. " twice")
				seen[id] = true
				id = s.rules.nextSpell(id)
			end
			eq(id, s.catalog.IDS[1], "back at the start")
			eq(s.rules.displayName("ember_lance"), "Ember Lance", "name")
		end,
	},
	{
		name = "spell cast: the server refuses bad ids, aims, states and tools",
		run = function(s)
			local V, rules = s.roblox.Vector3, s.rules
			eq(rules.refusal(good(s)), nil, "accepted")
			local nan = 0 / 0
			for _, row in
				ipairs({
					{ change = { spellId = "nope" } :: any, reason = "unknown_spell" },
					{ change = { spellId = 3 } :: any, reason = "unknown_spell" },
					{ change = { aim = "x" } :: any, reason = "bad_aim" },
					{ change = { aim = { X = 0, Y = 0, Z = 0 } } :: any, reason = "bad_aim" },
					{ change = { aim = V.new(nan, 0, 0) } :: any, reason = "bad_aim" },
					{ change = { aim = V.new(0, math.huge, 0) } :: any, reason = "bad_aim" },
					{ change = { aim = V.new(2e6, 0, 0) } :: any, reason = "bad_aim" },
					{ change = { loaded = false } :: any, reason = "not_loaded" },
					{ change = { alive = false } :: any, reason = "dead" },
					{ change = { itemId = "IronSword" } :: any, reason = "no_staff" },
					{ change = { blocking = true } :: any, reason = "locked" },
					{ change = { lockUntil = 100.5 } :: any, reason = "locked" },
					{ change = { aim = V.new(0, 3, -131) } :: any, reason = "out_of_range" },
					{
						change = { spellId = "light_thread", aim = V.new(0, 3, -66) } :: any,
						reason = "out_of_range",
					},
					{
						change = { spellId = "prism_ward", aim = V.new(0, 3, -16) } :: any,
						reason = "out_of_range",
					},
				} :: { any })
			do
				eq(rules.refusal(good(s, row.change)), row.reason, row.reason)
			end
			local noOrigin = good(s)
			noOrigin.origin = nil
			eq(rules.refusal(noOrigin), "dead", "no character")
			local noAim = good(s)
			noAim.aim = nil
			eq(rules.refusal(noAim), "bad_aim", "nil aim")
			eq(rules.refusal(good(s, { lockUntil = 99 })), nil, "an old lock")
			eq(rules.refusal(good(s, { aim = V.new(0, 3, -129) })), nil, "inside the slack")
			local staffs = 0
			for id, item in pairs(s.items) do
				local staff = item.weaponType == "staff"
				eq(rules.isStaff(id), staff, id)
				if staff then
					staffs += 1
					eq(rules.refusal(good(s, { itemId = id })), nil, id .. " casts")
				end
			end
			eq(staffs, 3, "staffs")
			eq(rules.isStaff(nil), false, "no item")
			assert(table.isfrozen(rules.STAFFS), "frozen")
		end,
	},
	{
		name = "spell cast: clampAim keeps near points and pulls far ones to the range",
		run = function(s)
			local V = s.roblox.Vector3
			local origin = V.new(1, 2, 3)
			local near = V.new(1, 2, -7)
			eq(s.rules.clampAim(origin, near, 60), near, "near")
			local far = s.rules.clampAim(origin, V.new(1, 2, -997), 60)
			assert(math.abs((far - origin).Magnitude - 60) < 1e-3, "at the range")
			eq(s.rules.clampAim(origin, origin, 60), origin, "no distance")
		end,
	},
	{
		name = "spell cast: a client drops malformed broadcasts",
		run = function(s)
			local aim = s.roblox.Vector3.new(0, 0, 0)
			local function shown(change: any): boolean
				local message: any = { userId = -1, spellId = "rime_ring", aim = aim, seed = 5 }
				for key, value in pairs(change) do
					message[key] = value
				end
				return s.rules.isShown(message)
			end
			eq(shown({}), true, "good, also a Studio test player")
			eq(shown({ seed = s.rules.MAX_SEED }), true, "largest seed")
			for _, change in
				ipairs({
					{ userId = "x" },
					{ spellId = "nope" },
					{ aim = 1 },
					{ seed = 2 ^ 31 },
					{ seed = 0.5 },
					{ seed = -1 },
				} :: { any })
			do
				eq(shown(change), false, next(change) :: any)
			end
			eq(s.rules.isShown(nil), false, "nil")
		end,
	},
	{
		name = "spell cast: every spell shows a visible effect through the real validators, near, mid, far and tool-less",
		run = function(s)
			local V = s.roblox.Vector3
			for _, id in ipairs(s.catalog.IDS) do
				for _, distance in ipairs({ 0, 1, 20, s.rules.range(id) + s.rules.RANGE_SLACK }) do
					for _, held in ipairs({ true, false }) do
						local label = string.format("%s at %d, tool %s", id, distance, tostring(held))
						local world = s.makeWorld()
						local facts = factsIn(s, world, V.new(0, 0.5, -distance))
						if not held then
							facts.tool, facts.tip = nil, V.new(0, 3, 0)
						end
						local context = s.contexts.build(id, facts)
						eq(context.owner, 7, label .. " owner")
						eq(context.seed, 12345, label .. " seed")
						local handle = world.Spells.playSpell(id, context)
						eq(handle.isActive(), true, label .. " active")
						world.run(0.5)
						assert(world.effectInstances() > 1, label .. " has instances")
						eq(#world.warnings, 0, label .. " warnings")
						world.Spells.stopAll()
					end
				end
			end
		end,
	},
	{
		name = "spell cast: aim exactly at the staff tip still gives a flight, beam or bolt",
		run = function(s)
			for _, id in ipairs({ "ember_lance", "moon_crescent", "storm_thread", "light_thread" }) do
				local world = s.makeWorld()
				local facts = factsIn(s, world, s.roblox.Vector3.zero)
				facts.aim = facts.tip
				local handle = world.Spells.playSpell(id, s.contexts.build(id, facts))
				eq(handle.isActive(), true, id)
			end
		end,
	},
	{
		name = "spell cast: storm_thread hops at most 5 times inside its reach, same path for the same seed",
		run = function(s)
			local V = s.roblox.Vector3
			for _, distance in ipairs({ 3, 30, 118, 500 }) do
				local facts = { owner = 1, seed = 3, aim = V.new(0, 3, -distance), tip = V.new(0, 3, 0) }
				local points = s.contexts.build("storm_thread", facts).points
				local again = s.contexts.build("storm_thread", facts).points
				assert(#points >= 1 and #points <= 5, distance .. ": " .. #points .. " points")
				for index, point in ipairs(points) do
					assert((point - facts.tip).Magnitude <= 120, distance .. " inside the reach")
					eq(point, again[index], distance .. " repeatable")
				end
			end
		end,
	},
	{
		name = "spell cast: ember_lance gets groundY on level ground only",
		run = function(s)
			local V = s.roblox.Vector3
			local function groundY(change: any): number?
				local facts: any = {
					owner = 1,
					seed = 1,
					aim = V.new(0, 1, -40),
					tip = V.new(0, 5, 0),
					groundY = 0,
					feetY = 0,
				}
				for key, value in pairs(change) do
					facts[key] = value
				end
				return s.contexts.build("ember_lance", facts).groundY
			end
			eq(groundY({}), 0, "level")
			eq(groundY({ feetY = 20 }), nil, "caster on a hill")
			eq(groundY({ groundY = 9, feetY = 9 }), nil, "ground above the target")
		end,
	},
	{
		name = "spell cast: light_thread takes an ally in range, grove_bloom at most five targets",
		run = function(s)
			local V = s.roblox.Vector3
			local facts: any =
				{ owner = 1, seed = 1, aim = V.new(0, 3, -20), tip = V.new(0, 3, 0), feet = "me" }
			facts.ally = { part = "ally", position = V.new(0, 3, -22) }
			eq(s.contexts.build("light_thread", facts).target, "ally", "ally")
			facts.ally = { part = "ally", position = V.new(0, 3, -60) }
			eq(s.contexts.build("light_thread", facts).target, facts.aim, "ally too far: the aim point")
			facts.ally = { part = "ally", position = V.new(0, 3, -1) }
			eq(s.contexts.build("light_thread", facts).target, facts.aim, "ally too near: the aim point")
			facts.allies = { "a", "b", "c", "d", "e", "f" }
			eq(table.concat(s.contexts.build("grove_bloom", facts).targets, " "), "me a b c d", "bloom")
		end,
	},
	{
		name = "spell cast: without a visible caster only placed spells are shown, nothing raises",
		run = function(s)
			for _, id in ipairs(s.catalog.IDS) do
				local world = s.makeWorld()
				local facts = { owner = 1, seed = 1, aim = s.roblox.Vector3.new(0, 0, -10) }
				local context = s.contexts.build(id, facts)
				eq(context ~= nil, s.rules.AIM[id] == "ground", id)
				if context then
					eq(world.Spells.playSpell(id, context).isActive(), true, id .. " shown")
				end
			end
			eq(s.contexts.build("nope", { owner = 1, seed = 1 }), nil, "unknown id")
		end,
	},
	{
		name = "spell cast server: a live server creates nothing",
		run = function(s)
			local world = newServer(s, false)
			eq(#world.made, 0, "instances")
			eq(world.players.PlayerRemoving:connectionCount(), 0, "connections")
		end,
	},
	{
		name = "spell cast server: broadcasts caster, spell, aim and seed to near players, nothing on a refusal",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newServer(s, true)
			eq(world.EldoriaSpellCast ~= nil and world.EldoriaSpellCast.Parent ~= nil, true, "own folder")
			local mage = world.join("Mage", V.new(0, 3, 0), "ElderStaff")
			world.join("Near", V.new(100, 3, 0))
			world.join("Far", V.new(900, 3, 0))
			local aim = V.new(0, 3, -50)
			world.Cast:Fire(mage, "ember_lance", aim, "extra")
			eq(world.receivers(), "Mage Near", "receivers")
			local message = world.last.args[1]
			eq(message.userId, mage.UserId, "caster")
			eq(message.spellId, "ember_lance", "spell")
			eq(message.aim, aim, "aim")
			eq(s.rules.isShown(message), true, "a client accepts it")
			for _, args in ipairs({ {}, { "ember_lance" }, { "nope", aim }, { {}, {} } } :: { any }) do
				world.clock:advance(5)
				world.Cast:Fire(mage, args[1], args[2])
				eq(world.receivers(), "", "refused")
			end
			mage.Character.itemId = "IronSword"
			world.Cast:Fire(mage, "ember_lance", aim)
			eq(world.receivers(), "", "no staff in hand")
			mage.Character.itemId = "ElderStaff"
			mage.Character:SetAttribute("EldoriaBlocking", true)
			world.Cast:Fire(mage, "ember_lance", aim)
			eq(world.receivers(), "", "blocking")
			mage.Character:SetAttribute("EldoriaBlocking", nil)
			mage:SetAttribute("EldoriaLoadState", "Loading")
			world.Cast:Fire(mage, "ember_lance", aim)
			eq(world.receivers(), "", "not loaded")
			mage:SetAttribute("EldoriaLoadState", "Ready")
			mage.Character.humanoid.Health = 0
			world.Cast:Fire(mage, "ember_lance", aim)
			eq(world.receivers(), "", "dead")
			mage.Character = nil
			world.Cast:Fire(mage, "ember_lance", aim)
			eq(world.receivers(), "", "no character")
		end,
	},
	{
		name = "spell cast server: one cast per 1.5 s and player, a refusal costs nothing, leaving clears the state",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newServer(s, true)
			local mage = world.join("Mage", V.new(0, 3, 0), "ElderStaff")
			local other = world.join("Other", V.new(0, 3, 0), "ElderStaff")
			local aim = V.new(0, 3, -20)
			local function try(player: any): boolean
				world.Cast:Fire(player, "shard_rain", aim)
				return world.receivers() ~= ""
			end
			world.Cast:Fire(mage, "nope", aim)
			eq(try(mage), true, "a refusal does not start the limit")
			eq(try(mage), false, "at once")
			eq(try(other), true, "per player")
			world.clock:advance(1.4)
			eq(try(mage), false, "after 1.4 s")
			world.clock:advance(0.2)
			eq(try(mage), true, "after 1.6 s")
			world.players:leave(mage)
			world.players:join(mage)
			eq(try(mage), true, "the limit of a player who left is gone")
		end,
	},
}

return cases
