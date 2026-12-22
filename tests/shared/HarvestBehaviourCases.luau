--!strict
-- BEHAVIOUR tests for the harvest path of the REAL src/server/EldoriaSurvivorCorePort.luau
-- (Port.startHarvesting / adoptNode / harvest), loaded in Lune against tests/shared/RobloxFakes.luau.
-- REAL and SHARED through ONE vendor require map: foundation/Config, Hooks, Reactions, EventBridge,
-- shared/InventoryConfig, HarvestingConfig, InventoryTypes, systems/Inventory, systems/Harvesting, plus the
-- Port's 19 Eldoria modules and EquipmentOwner. FAKES: Registries, Remotes (fake RemoteEvents in a fake
-- SurvivorCoreRemotes folder), vendor ItemData.publish, SurvivalStats, EquipmentVisuals. math.random raises.
-- NOT covered: the respawn timer, prompt and yield bonus (EldoriaServer.server.luau; only the contract "_HP
-- back to 1 is harvestable again" is tested). Prompt mode has no range, line-of-sight, cooldown or ownership
-- check, so none is claimed here. No engine, replication or Studio runtime.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module, Color3 }
type Case = { name: string, run: (any) -> () }

local VENDOR = "src/shared/SurvivorCore/"
local ELDORIA = {
	"SurvivorCoreAdapter",
	"WeaponDefs", -- before ItemData, which requires it and merges its rows
	"ItemData",
	"AchievementDefs",
	"QuestDefs",
	"RaceData",
	"SurvivalDefs",
	"GameMode",
	"GroundBagCore",
	"GridInventory",
	"GridOwner",
	"InventoryGate",
	"InventoryGrants",
	"InventoryProtocol",
	"EnemyAttackProfiles",
	"LoadReadiness",
	"MovementModifiers",
	"DodgeRules",
	"EquipmentCore",
}
local TAG = "Gatherable"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function serialize(value: any): string
	if type(value) ~= "table" then
		return type(value) .. ":" .. tostring(value)
	end
	local parts: { string } = {}
	for k, v in pairs(value) do
		table.insert(parts, tostring(k) .. "=" .. serialize(v))
	end
	table.sort(parts)
	return "{" .. table.concat(parts, ",") .. "}"
end

local function harness(s: any): any
	local F = s.fakes
	local noop = function() end
	local remotes = F.newFolder("SurvivorCoreRemotes")
	local world = F.newEnvironment(nil, nil, { SurvivorCoreRemotes = remotes })
	local h: any = {
		warnings = {},
		events = {}, -- "<channel>:<event>" -> list of { player, ctx }
		clock = world.clock,
		players = world.players,
		remotes = remotes,
		tags = world.collectionService,
		nodes = F.newFolder("Workspace"),
	}
	local fakeMath = setmetatable({
		random = function()
			error("math.random must not be used: Eldoria stamps _YieldMin == _YieldMax")
		end,
	}, { __index = math })
	local function load(path: string, extra: any?): any
		local env = table.clone(world.env)
		env.Color3 = s.Color3
		env.math = fakeMath
		env.warn = function(...: any)
			table.insert(h.warnings, table.concat({ ... }, " "))
		end
		env.print = noop
		for k, v in pairs(extra or {}) do
			env[k] = v
		end
		return s.load(path, env)
	end

	local items: { [string]: any } = {}
	local vendor: { [string]: any } = {
		registries = {
			Items = {
				register = function(def: any)
					items[def.id] = def
				end,
				get = function(id: string): any
					return items[id]
				end,
				getAll = function(): any
					return items
				end,
			},
		},
		["shared/ItemData"] = { publish = noop },
		["systems/SurvivalStats"] = {},
		["shared/Remotes"] = {
			event = function(name: string): any
				return remotes:FindFirstChild(name) or remotes:add(F.newRemoteEvent(name))
			end,
		},
	}
	-- Dependency order; every module is loaded once and shared by the vendor modules and the Port.
	for _, rel in ipairs({
		"foundation/Config",
		"foundation/Hooks",
		"foundation/Reactions",
		"foundation/EventBridge",
		"shared/InventoryTypes",
		"shared/InventoryConfig",
		"shared/HarvestingConfig",
		"systems/Inventory",
		"systems/Harvesting",
	}) do
		vendor[rel] = load(VENDOR .. rel .. ".luau", {
			script = F.node(string.split(rel, "/")),
			require = F.makeRequire(vendor, "vendor " .. rel),
		})
	end

	local map: { [string]: any } = {}
	for _, name in ipairs(ELDORIA) do
		map["Eldoria/" .. name] = load("src/shared/Eldoria/" .. name .. ".luau", {
			script = F.node({ "Eldoria", name }),
			require = F.makeRequire(map, "Eldoria " .. name),
		})
	end
	for key, module in pairs(vendor) do
		map["SurvivorCore/" .. key] = module
	end
	map["ServerScriptService/EquipmentOwner"] = load("src/server/EquipmentOwner.luau")
	map["ServerScriptService/EquipmentVisuals"] = {
		start = function(): any
			return { markDirty = noop }
		end,
	}
	h.port = load("src/server/EldoriaSurvivorCorePort.luau", {
		script = F.node({ "ServerScriptService", "EldoriaSurvivorCorePort" }),
		require = F.makeRequire(map, "Port"),
	})
	h.config = vendor["foundation/Config"]
	h.hooks = vendor["foundation/Hooks"]
	h.inventory = vendor["systems/Inventory"]
	h.harvesting = vendor["systems/Harvesting"]

	local function record(key: string, player: any, ctx: any)
		h.events[key] = h.events[key] or {}
		table.insert(h.events[key], { player = player, ctx = ctx })
	end
	for _, event in ipairs({ "hit", "depleted", "blocked" }) do
		vendor["foundation/Hooks"].on("gather:" .. event, function(ctx: any)
			record("hook:" .. event, ctx.player, ctx)
		end)
		vendor["foundation/Reactions"].on("Wood", event, function(ctx: any)
			record("reaction:" .. event, ctx.player, ctx)
		end)
	end
	vendor["foundation/EventBridge"].onFire(function(eventType: string, player: any, ctx: any)
		local event = string.match(eventType, "^gather:(.+)$")
		if event then
			record("bus:" .. event, player, ctx)
		end
	end)

	function h.start()
		expect(h.port.start() == true, "Port.start failed: " .. table.concat(h.warnings, " | "))
	end
	function h.startHarvesting()
		expect(
			h.port.startHarvesting() == true,
			"Port.startHarvesting failed: " .. table.concat(h.warnings, " | ")
		)
	end
	-- Joined, spawned, empty inventory applied by the load path, then "Ready".
	function h.join(name: string): (any, any)
		local player = F.newPlayer(name)
		h.players:join(player)
		local humanoid = F.newHumanoid()
		h.players:spawn(player, F.newCharacter(humanoid))
		h.port.replace(player, {})
		player:SetAttribute("EldoriaLoadState", "Ready")
		return player, humanoid
	end
	-- Parented ResourceNode as authored in the world (not adopted).
	function h.rawNode(itemType: any, yield: any): any
		local node = h.nodes:add(F.newModel("Node"))
		if itemType ~= nil then
			node:SetAttribute("ItemType", itemType)
		end
		if yield ~= nil then
			node:SetAttribute("YieldAmount", yield)
		end
		return node
	end
	function h.node(yield: number): any
		local node = h.rawNode("Wood", yield)
		local ok, reason = h.port.adoptNode(node)
		expect(ok == true, "adoptNode failed: " .. tostring(reason))
		return node
	end
	function h.wood(player: any): number
		return h.inventory.getQty(player, "Wood")
	end
	function h.count(key: string): number
		return #(h.events[key] or {})
	end
	-- Number of recorded gather events (all channels) plus HarvestResult messages.
	function h.signals(): number
		local total = #h.results()
		for _, list in pairs(h.events) do
			total += #list
		end
		return total
	end
	function h.results(): { any }
		local remote = h.remotes:FindFirstChild("HarvestResult")
		return if remote then remote.sentToClients else {}
	end
	-- Everything a refused harvest must leave untouched (EldoriaLoadState itself excluded).
	function h.playerPrint(player: any): string
		local attrs = player:GetAttributes()
		attrs.EldoriaLoadState = nil
		return serialize({
			snap = h.port.gridSnapshot(player),
			rev = h.port.revision(player),
			proj = h.port.projection(player),
			attrs = attrs,
		})
	end
	function h.nodePrint(node: any): string
		return serialize({
			attrs = node:GetAttributes(),
			parented = node.Parent == h.nodes,
			hasParent = node.Parent ~= nil,
			tagged = h.tags:HasTag(node, TAG),
			destroyed = node.destroyCount,
		})
	end
	-- Runs one Port.harvest that must be refused: (false, 0, code), nothing changed, nothing signalled.
	function h.refused(node: any, player: any, code: string?, label: string)
		local playerBefore, nodeBefore = h.playerPrint(player), h.nodePrint(node)
		local signals = h.signals()
		local hit, granted, got = h.port.harvest(node, player)
		expect(hit == false and granted == 0, label .. ": must answer false, 0")
		expect(got == code, label .. ": code " .. tostring(code) .. " expected, got " .. tostring(got))
		expect(h.playerPrint(player) == playerBefore, label .. ": player state must not change")
		expect(h.nodePrint(node) == nodeBefore, label .. ": node must not change")
		expect(h.signals() == signals, label .. ": no gather event or HarvestResult expected")
	end
	function h.accepted(node: any, player: any, amount: number, label: string)
		local before = h.wood(player)
		local hit, granted = h.port.harvest(node, player)
		expect(hit == true and granted == amount, label .. ": must answer true, " .. amount)
		expect(h.wood(player) == before + amount, label .. ": inventory must grow by " .. amount)
		expect(node:GetAttribute("_HP") == 0, label .. ": node must be depleted")
	end
	return h
end

local function started(s: any): any
	local h = harness(s)
	h.start()
	h.startHarvesting()
	return h
end

local cases: { Case } = {
	{
		name = "Harvest: refused before startHarvesting; boot is idempotent, no HarvestSwing, cooldown 0, no HP bar",
		run = function(s: any)
			local h = harness(s)
			expect(h.port.startHarvesting() == false, "startHarvesting must refuse before Port.start")
			h.start()
			local player = h.join("Early")
			local node = h.rawNode("Wood", 1)
			local before = h.nodePrint(node)
			local ok, reason = h.port.adoptNode(node)
			expect(ok == false and reason == "harvesting not started", "adoptNode must refuse before boot")
			expect(h.nodePrint(node) == before, "refused adoptNode must write nothing")
			h.refused(node, player, nil, "before startHarvesting")

			h.startHarvesting()
			local result = h.remotes:FindFirstChild("HarvestResult")
			expect(result ~= nil and result:IsA("RemoteEvent"), "HarvestResult must exist after boot")
			expect(h.port.startHarvesting() == true, "second startHarvesting must answer true")
			expect(h.remotes:FindFirstChild("HarvestResult") == result, "HarvestResult must not be recreated")
			expect(h.remotes:FindFirstChild("HarvestSwing") == nil, "HarvestSwing must be absent")
			expect(h.config.get("Harvesting.SwingCooldown") == 0, "SwingCooldown must be 0")
			expect(h.config.get("Harvesting.ShowHealthBar") == false, "the vendor HP bar must be off")
			-- Positive control: the same node and player now work.
			expect(h.port.adoptNode(node) == true, "adoptNode must work after boot")
			h.accepted(node, player, 1, "after boot")
		end,
	},
	{
		name = "Harvest: adoptNode stamps exactly the vendor attributes and tag; invalid nodes stay untouched",
		run = function(s: any)
			local h = started(s)
			local node = h.rawNode("Wood", 3)
			expect(h.port.adoptNode(node) == true, "valid node must be adopted")
			expect(serialize(node:GetAttributes()) == serialize({
				ItemType = "Wood",
				YieldAmount = 3,
				_ItemId = "Wood",
				_Resource = "Wood",
				_RequireTool = "",
				_YieldMin = 3,
				_YieldMax = 3,
				_HP = 1,
				_MaxHP = 1,
				_DestroyOnDeplete = false,
			}), "unexpected attributes: " .. serialize(node:GetAttributes()))
			expect(h.tags:HasTag(node, TAG), "node must be tagged Gatherable")
			local default = h.rawNode("Wood", nil)
			expect(h.port.adoptNode(default) == true, "a node without YieldAmount must be adopted")
			expect(default:GetAttribute("_YieldMax") == 1, "the default yield is 1")

			for _, bad in
				ipairs({
					{ yield = 1, reason = "missing ItemType" },
					{ item = "NoSuchItem", yield = 1, reason = "unknown ItemType NoSuchItem" },
					{ item = "Wood", yield = 0, reason = "invalid YieldAmount" },
					{ item = "Wood", yield = 1.5, reason = "invalid YieldAmount" },
				} :: { any })
			do
				local rejected = h.rawNode(bad.item, bad.yield)
				local before = h.nodePrint(rejected)
				local ok, reason = h.port.adoptNode(rejected)
				expect(
					ok == false and reason == bad.reason,
					bad.reason .. " expected, got " .. tostring(reason)
				)
				expect(h.nodePrint(rejected) == before, bad.reason .. ": nothing may be written or tagged")
			end
		end,
	},
	{
		name = "Harvest: load gate nil/Loading/Failed refuses 'unavailable' without any change; Ready succeeds",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Gated")
			for _, state in ipairs({ "nil", "Loading", "Failed" }) do
				local node = h.node(2)
				player:SetAttribute("EldoriaLoadState", if state == "nil" then nil else state)
				h.refused(node, player, "unavailable", "state " .. state)
				player:SetAttribute("EldoriaLoadState", "Ready")
				h.accepted(node, player, 2, "control after " .. state)
			end
		end,
	},
	{
		name = "Harvest: success grants the yield once, depletes but keeps the node, signals only the harvester",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Harvester")
			local other = h.join("Bystander")
			local otherBefore = h.playerPrint(other)
			local revision = h.port.revision(player)
			local node = h.node(3)
			h.accepted(node, player, 3, "yield 3")
			expect(h.port.projection(player).Wood == 3, "projection must show 3 Wood")
			local inGrid = 0
			for _, stack in ipairs(h.port.gridSnapshot(player).stacks) do
				expect(stack.itemId == "Wood", "only Wood may be in the grid")
				inGrid += stack.quantity
			end
			expect(inGrid == 3, "grid must hold 3 Wood, got " .. inGrid)
			expect(h.port.revision(player) > revision, "the grid revision must be bumped")
			expect(
				node.Parent == h.nodes and node.destroyCount == 0,
				"the depleted node must stay in the world"
			)

			for _, channel in ipairs({ "hook", "reaction", "bus" }) do
				for _, event in ipairs({ "hit", "depleted" }) do
					local key = channel .. ":" .. event
					expect(h.count(key) == 1, key .. " must fire exactly once, got " .. h.count(key))
					expect(h.events[key][1].player == player, key .. " must name the harvester")
				end
				expect(h.count(channel .. ":blocked") == 0, channel .. ":blocked must not fire")
			end
			local ctx = h.events["bus:hit"][1].ctx
			expect(ctx.item == "Wood" and ctx.granted == 3 and ctx.hpLeft == 0, "gather:hit payload wrong")
			expect(ctx.instance == node, "gather:hit must name the node")
			local results = h.results()
			expect(#results == 1 and results[1].player == player, "one HarvestResult, to the harvester only")
			expect(
				serialize(results[1].args[1])
					== serialize({ ok = true, resource = "Wood", granted = 3, hpLeft = 0 }),
				"HarvestResult payload wrong"
			)
			expect(h.playerPrint(other) == otherBefore, "the bystander must not change")
		end,
	},
	{
		name = "Harvest: granted is the measured inventory change, not the node yield",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Measured")
			-- A gather:hit listener that takes 1 Wood back makes the measured change differ from the yield.
			local off = h.hooks.on("gather:hit", function(ctx: any)
				expect(h.port.remove(ctx.player, "Wood", 1) == true, "listener must remove 1 Wood")
			end)
			local hit, granted = h.port.harvest(h.node(3), player)
			expect(hit == true and granted == 2, "yield 3 minus 1 must report 2, got " .. tostring(granted))
			expect(h.wood(player) == 2, "inventory must hold 2 Wood")
			off()
			h.accepted(h.node(3), player, 3, "control: without the listener")
		end,
	},
	{
		name = "Harvest: Port refuses 'full' before the vendor when the whole yield does not fit; a fitting yield works",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Packed")
			local fit = h.port.fitCount(player, "Wood")
			expect(fit > 1 and h.port.add(player, "Wood", fit - 1) == true, "fill leaving room for 1")
			expect(h.port.fitCount(player, "Wood") == 1, "room for exactly 1 Wood expected")
			-- h.refused also proves that no HarvestResult/gather:blocked came from the vendor.
			h.refused(h.node(2), player, "full", "yield 2 with room for 1")
			h.accepted(h.node(1), player, 1, "yield 1 with room for 1")
		end,
	},
	{
		name = "Harvest: vendor tryHarvest on a full grid blocks the hit (reason 'full') and keeps the node HP",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Full")
			expect(h.port.add(player, "Wood", h.port.fitCount(player, "Wood")) == true, "fill the grid")
			local node = h.node(1)
			local playerBefore, nodeBefore = h.playerPrint(player), h.nodePrint(node)
			expect(
				h.harvesting.tryHarvest(node, player, "prompt") == false,
				"a full grid must refuse the hit"
			)
			expect(h.playerPrint(player) == playerBefore, "player must not change")
			expect(h.nodePrint(node) == nodeBefore and node:GetAttribute("_HP") == 1, "node must keep its HP")
			for _, channel in ipairs({ "hook", "reaction", "bus" }) do
				local key = channel .. ":blocked"
				expect(h.count(key) == 1, key .. " must fire exactly once")
				expect(h.events[key][1].ctx.reason == "full", key .. " must carry reason 'full'")
				expect(h.count(channel .. ":hit") == 0, channel .. ":hit must not fire")
			end
			local results = h.results()
			expect(#results == 1 and results[1].player == player, "one HarvestResult for the player")
			expect(
				serialize(results[1].args[1]) == serialize({ ok = false, reason = "full", resource = "Wood" }),
				"HarvestResult must report 'full'"
			)
			-- Positive control: with room again the same direct call lands.
			expect(h.port.remove(player, "Wood", 1) == true, "make room")
			expect(h.harvesting.tryHarvest(node, player, "prompt") == true, "control: the hit must land")
			expect(node:GetAttribute("_HP") == 0, "control: node depleted")
		end,
	},
	{
		name = "Harvest: a depleted node gives nothing to anyone until _HP is set back to 1",
		run = function(s: any)
			local h = started(s)
			local first = h.join("First")
			local second = h.join("Second")
			local node = h.node(2)
			h.accepted(node, first, 2, "first harvest")
			h.refused(node, first, nil, "same player, depleted")
			h.refused(node, second, nil, "second player, depleted")
			node:SetAttribute("_HP", 1) -- what the EldoriaServer restore does; its timer is not tested here
			h.accepted(node, second, 2, "after _HP = 1")
			h.refused(node, first, nil, "depleted again")
		end,
	},
	{
		name = "Harvest: no cooldown between two nodes; an overridden SwingCooldown 0.45 is honoured per player",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Quick")
			local other = h.join("Other")
			h.accepted(h.node(1), player, 1, "first node")
			h.accepted(h.node(1), player, 1, "second node at the same clock time")
			-- Vendor behaviour with a cooldown (not Eldoria's configuration).
			h.config.override("Harvesting", { SwingCooldown = 0.45 })
			local node = h.node(1)
			h.refused(node, player, nil, "within the cooldown")
			h.accepted(h.node(1), other, 1, "another player is not throttled")
			h.clock:advance(0.44)
			h.refused(node, player, nil, "0.44 s")
			h.clock:advance(0.02)
			h.accepted(node, player, 1, "0.46 s")
		end,
	},
	{
		name = "Harvest: dead player, no character, untagged or unparented node are refused (each with a control)",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.join("Edge")

			local node = h.node(1)
			humanoid.Health = 0
			h.refused(node, player, nil, "dead player")
			humanoid.Health = 100
			h.accepted(node, player, 1, "control: alive")

			node = h.node(1)
			local character = player.Character
			player.Character = nil
			h.refused(node, player, nil, "no character")
			player.Character = character
			h.accepted(node, player, 1, "control: character back")

			-- Fully stamped but never tagged.
			local stamped = h.node(1)
			node = h.rawNode(nil, nil)
			for key, value in pairs(stamped:GetAttributes()) do
				node:SetAttribute(key, value)
			end
			h.refused(node, player, nil, "untagged node")
			h.tags:AddTag(node, TAG)
			h.accepted(node, player, 1, "control: tagged")

			node = h.node(1)
			node.Parent = nil
			h.refused(node, player, nil, "unparented node")
			node.Parent = h.nodes
			h.accepted(node, player, 1, "control: parented")
		end,
	},
}

return cases
