--!strict
-- BEHAVIOUR tests for the harvest path of the REAL src/server/EldoriaSurvivorCorePort.luau
-- (Port.startHarvesting / adoptNode / harvest), loaded in Lune against tests/shared/RobloxFakes.luau.
-- REAL and SHARED through ONE vendor require map: foundation/Config, Hooks, Reactions, EventBridge,
-- shared/InventoryConfig, HarvestingConfig, InventoryTypes, systems/Inventory, systems/Harvesting, plus the
-- Port's 21 Eldoria modules and EquipmentOwner. FAKES: Registries, Remotes (fake RemoteEvents in a fake
-- SurvivorCoreRemotes folder), vendor ItemData.publish, SurvivalStats, EquipmentVisuals. math.random raises.
-- The "Node service" cases run the REAL src/server/ResourceNodeService.luau (prompt handler, range check,
-- refusal notices, deplete/respawn) on top of that Port, with fake prompts, parts and timers.
-- NOT covered: the production wiring in EldoriaServer.server.luau (text guard only). Port.harvest itself has no
-- range, line-of-sight, cooldown or ownership check. No engine, replication or Studio runtime.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module, Color3, read(path) -> string }
type Case = { name: string, run: (any) -> () }

local VENDOR = "src/shared/SurvivorCore/"
local ELDORIA = {
	"RangedWeapon", -- before SurvivorCoreAdapter, which requires it
	"SurvivorCoreAdapter",
	"BowConfig",
	"WeaponDefs", -- before ItemData, which requires it and merges its rows
	"WeaponStats", -- before ItemData, which passes it to WeaponDefs.toItem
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
	"ItemLedger",
	"InventoryGrants",
	"InventoryProtocol",
	"EnemyAttackProfiles",
	"LoadReadiness",
	"MovementModifiers",
	"DodgeRules",
	"BlockRules",
	"DirectionalMeleeConfig",
	"DirectionalMeleeRules", -- after BlockRules, which it requires
	"ComboRules",
	"HitReaction",
	"EquipmentCore",
	"FirstSuccessConfig",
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
		serverStorage = world.env.game:GetService("ServerStorage"),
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
	for _, name in ipairs({ "EquipmentOwner", "LedgerStore", "LedgerGridOps", "ItemRules" }) do
		map["ServerScriptService/" .. name] = load("src/server/" .. name .. ".luau")
	end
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

local NOTICE = {
	loading = "Your inventory is not ready yet. Try again in a moment.",
	dead = "You cannot harvest right now.",
	range = "You are too far away.",
	depleted = "This resource is depleted.",
}

-- The real ResourceNodeService on the real Port. n.root(player, position) places the character.
local function nodeService(s: any): any
	local F = s.fakes
	local h = started(s)
	local rules = s.load("src/shared/Eldoria/WorldGrantRules.luau")
	local n: any = {
		h = h,
		notices = {}, -- { player, text, color }
		fullNotices = {}, -- players
		harvested = {}, -- { player, itemType, granted }
		resyncs = 0,
		timers = {}, -- { seconds, fn }
		warnings = {},
		loaded = {}, -- [player] = true: the session inventory exists
		roots = {}, -- [player] = position
		yields = 0, -- setYield calls
		harvests = 0, -- Port.harvest calls
	}
	local module = s.load("src/server/ResourceNodeService.luau")
	n.module = module
	n.service = module.new({
		adoptNode = h.port.adoptNode,
		hasInventory = function(player: any): boolean
			return n.loaded[player] == true
		end,
		harvestYield = function(base: any, toolBonus: any, raceBonus: any): number
			return (base or 1) + (toolBonus or 0) + (raceBonus or 0)
		end,
		setYield = function(node: any, amount: any)
			n.yields += 1
			h.port.setYield(node, amount)
		end,
		harvest = function(node: any, player: any): (boolean, number, string?)
			n.harvests += 1
			return h.port.harvest(node, player)
		end,
		resync = function(_player: any)
			n.resyncs += 1
		end,
		harvested = function(player: any, itemType: string, granted: number)
			table.insert(n.harvested, { player = player, itemType = itemType, granted = granted })
		end,
		itemName = function(itemType: string): string
			return "<" .. itemType .. ">"
		end,
		notify = function(player: any, text: string, color: string)
			table.insert(n.notices, { player = player, text = text, color = color })
		end,
		notifyFull = function(player: any)
			table.insert(n.fullNotices, player)
		end,
		allowNotify = rules.allowNotify,
		now = h.clock.read,
		delay = function(seconds: number, fn: () -> ())
			table.insert(n.timers, { seconds = seconds, fn = fn })
		end,
		isAlive = function(player: any): boolean
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			return humanoid ~= nil and humanoid.Health > 0
		end,
		rootPosition = function(player: any): any
			return n.roots[player]
		end,
		warn = function(text: string)
			table.insert(n.warnings, text)
		end,
	})
	function n.join(name: string): (any, any)
		local player, humanoid = h.join(name)
		n.loaded[player] = true
		n.roots[player] = { X = 0, Y = 0, Z = 0 }
		return player, humanoid
	end
	function n.part(transparency: number, canCollide: boolean, class: string?): any
		return {
			Transparency = transparency,
			CanCollide = canCollide,
			IsA = function(_self: any, wanted: string): boolean
				return wanted == (class or "BasePart")
			end,
		}
	end
	-- Prompt parents. An Attachment's Position is relative to its part, so it differs from WorldPosition.
	function n.anchor(class: string, position: any): any
		local anchor: any = {
			IsA = function(_self: any, wanted: string): boolean
				return wanted == class
			end,
		}
		if class == "Attachment" then
			anchor.Position = { X = 0, Y = 0, Z = 0 }
			anchor.WorldPosition = position
		elseif class == "BasePart" then
			anchor.Position = position
		end
		return anchor
	end
	-- Authored ResourceNode as in the world: no PrimaryPart, the prompt (range 10) nested under a trunk part
	-- at the origin, descendants `parts`. Not wired yet.
	function n.rawNode(yield: number, parts: { any }?): (any, any)
		local node = h.rawNode("Wood", yield)
		local prompt: any = { Enabled = true, MaxActivationDistance = 10, Triggered = F.newSignal() }
		prompt.Parent = n.anchor("BasePart", { X = 0, Y = 0, Z = 0 })
		node.Destroying = F.newSignal()
		node.PrimaryPart = nil
		-- As in the engine: direct children only, any further argument is ignored.
		function node.FindFirstChildOfClass(self: any, class: string): any
			return if class == "ProximityPrompt" and prompt.Parent == self then prompt else nil
		end
		function node.FindFirstChildWhichIsA(self: any, class: string, recursive: boolean?): any
			local reachable = recursive == true or prompt.Parent == self
			return if class == "ProximityPrompt" and reachable then prompt else nil
		end
		function node.GetDescendants(_self: any): { any }
			return table.clone(parts or {})
		end
		function node.GetFullName(_self: any): string
			return "Workspace.Node"
		end
		return node, prompt
	end
	function n.node(yield: number, parts: { any }?): (any, any)
		local node, prompt = n.rawNode(yield, parts)
		expect(n.service:setupNode(node) == true, "setupNode must wire the node")
		return node, prompt
	end
	-- Triggers a prompt that must be refused with exactly one `text` notice (nil = no notice at all).
	function n.refused(node: any, prompt: any, player: any, text: string?, label: string)
		local playerBefore, nodeBefore = h.playerPrint(player), h.nodePrint(node)
		local signals, timers, enabled = h.signals(), #n.timers, prompt.Enabled
		local notices, full, resyncs, sent = #n.notices, #n.fullNotices, n.resyncs, #n.harvested
		local yields, harvests = n.yields, n.harvests
		prompt.Triggered:Fire(player)
		expect(h.playerPrint(player) == playerBefore, label .. ": player state must not change")
		expect(h.nodePrint(node) == nodeBefore, label .. ": node must not change")
		expect(h.signals() == signals, label .. ": no gather event expected")
		expect(#n.timers == timers and prompt.Enabled == enabled, label .. ": no depletion expected")
		expect(n.resyncs == resyncs and #n.harvested == sent, label .. ": no sync or telemetry expected")
		expect(#n.fullNotices == full, label .. ": no full notice expected")
		expect(n.yields == yields and n.harvests == harvests, label .. ": must stop before setYield/harvest")
		expect(#n.notices == notices + (if text then 1 else 0), label .. ": wrong number of notices")
		if text then
			local notice = n.notices[#n.notices]
			expect(notice.player == player and notice.text == text, label .. ": wrong notice " .. notice.text)
		end
	end
	function n.accepted(node: any, prompt: any, player: any, amount: number, label: string)
		local before, notices, sent = h.wood(player), #n.notices, #n.harvested
		local resyncs, timers = n.resyncs, #n.timers
		prompt.Triggered:Fire(player)
		expect(h.wood(player) == before + amount, label .. ": inventory must grow by " .. amount)
		expect(#n.notices == notices + 1, label .. ": one notice expected")
		expect(n.notices[#n.notices].text == "+" .. amount .. " <Wood>", label .. ": wrong success notice")
		expect(#n.harvested == sent + 1 and n.harvested[sent + 1].granted == amount, label .. ": telemetry")
		expect(n.resyncs == resyncs + 1, label .. ": one inventory sync expected")
		expect(#n.timers == timers + 1, label .. ": exactly one respawn timer expected")
		expect(node:GetAttribute("_HP") == 0 and prompt.Enabled == false, label .. ": must be depleted")
	end
	return n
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
		name = "Harvest anim cue: switch off (default) sets no character attribute; on sets type then counter once per accepted hit",
		run = function(s: any)
			local h = started(s)
			local player, _ = h.join("Cutter")
			local character = player.Character
			expect(character ~= nil, "fake player must have a character")
			-- default off: accepted hit, nothing on the character
			h.accepted(h.node(1), player, 1, "off")
			expect(
				next(character:GetAttributes()) == nil,
				"no character attribute while the switch is off: " .. serialize(character:GetAttributes())
			)
			-- a non-true value is off as well
			h.serverStorage:SetAttribute("EldoriaHarvestAnims", "yes")
			h.accepted(h.node(1), player, 1, "not true")
			expect(next(character:GetAttributes()) == nil, "only the boolean true switches on")
			-- on: type first, then the counter; counts per accepted hit
			h.serverStorage:SetAttribute("EldoriaHarvestAnims", true)
			local atSeq: { string } = {}
			character:GetAttributeChangedSignal("EldoriaHarvestSeq"):Connect(function()
				table.insert(
					atSeq,
					tostring(character:GetAttribute("EldoriaHarvestSeq"))
						.. ":"
						.. tostring(character:GetAttribute("EldoriaHarvestType"))
				)
			end)
			h.accepted(h.node(1), player, 1, "on 1")
			h.accepted(h.node(1), player, 1, "on 2")
			expect(character:GetAttribute("EldoriaHarvestSeq") == 2, "counter must be 2")
			expect(character:GetAttribute("EldoriaHarvestType") == "Wood", "type must be the node item type")
			expect(
				table.concat(atSeq, ",") == "1:Wood,2:Wood",
				"the type must already be set when the counter changes: " .. table.concat(atSeq, ",")
			)
			expect(character:GetAttribute("EldoriaSwingSeq") == nil, "EldoriaSwingSeq must not be touched")
		end,
	},
	{
		name = "Harvest anim cue: refused or missed hits and other players set nothing; switch is read from ServerStorage only",
		run = function(s: any)
			local h = started(s)
			h.serverStorage:SetAttribute("EldoriaHarvestAnims", true)
			local player = h.join("Cutter")
			local bystander = h.join("Bystander")
			-- depleted node: the vendor refuses the hit
			local node = h.node(1)
			h.accepted(node, player, 1, "first")
			local seq = player.Character:GetAttribute("EldoriaHarvestSeq")
			h.refused(node, player, nil, "depleted")
			expect(player.Character:GetAttribute("EldoriaHarvestSeq") == seq, "a refused hit must not count")
			-- unloaded player: refused before the vendor
			local late = h.join("Late")
			late:SetAttribute("EldoriaLoadState", "Loading")
			h.refused(h.node(1), late, "unavailable", "unloaded")
			expect(next(late.Character:GetAttributes()) == nil, "an unloaded player gets no cue")
			expect(
				next(bystander.Character:GetAttributes()) == nil,
				"another player's character is untouched"
			)
			-- a player attribute is not the switch
			h.serverStorage:SetAttribute("EldoriaHarvestAnims", nil)
			player:SetAttribute("EldoriaHarvestAnims", true)
			h.accepted(h.node(1), player, 1, "player attribute")
			expect(player.Character:GetAttribute("EldoriaHarvestSeq") == seq, "off again: counter unchanged")
		end,
	},
	{
		name = "Harvest anim cue: unknown item types still count; the attribute names match AnimationRegistry; Port is the only writer",
		run = function(s: any)
			local h = started(s)
			h.serverStorage:SetAttribute("EldoriaHarvestAnims", true)
			local player = h.join("Cutter")
			local node = h.node(1)
			node:SetAttribute("_Resource", "Moonpetal")
			expect(h.port.announceHarvest(node, player) == true, "announce must report true when on")
			expect(player.Character:GetAttribute("EldoriaHarvestType") == "Moonpetal", "type passed through")
			expect(player.Character:GetAttribute("EldoriaHarvestSeq") == 1, "counter 1")
			player.Character:SetAttribute("EldoriaHarvestSeq", 1000000)
			h.port.announceHarvest(node, player)
			expect(player.Character:GetAttribute("EldoriaHarvestSeq") == 1, "the counter wraps to 1, never 0")
			local registry = s.load("src/shared/Eldoria/AnimationRegistry.luau")
			expect(registry.HARVEST_TYPE_ATTRIBUTE == "EldoriaHarvestType", "type name mirrored")
			expect(registry.HARVEST_SEQ_ATTRIBUTE == "EldoriaHarvestSeq", "seq name mirrored")
			local portText = s.read("src/server/EldoriaSurvivorCorePort.luau")
			expect(
				string.find(portText, '"EldoriaHarvestType"', 1, true) ~= nil
					and string.find(portText, '"EldoriaHarvestSeq"', 1, true) ~= nil
					and string.find(portText, '"EldoriaHarvestAnims"', 1, true) ~= nil,
				"Port must carry the three names"
			)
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
	{
		name = "Node service: 30 studs is refused with a notice; range + 4 is the inclusive limit",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Ranger")
			local node, prompt = n.node(2)
			n.roots[player] = { X = 30, Y = 0, Z = 0 }
			n.refused(node, prompt, player, NOTICE.range, "30 studs")
			n.h.clock:advance(2)
			n.roots[player] = { X = 0, Y = 14.01, Z = 0 }
			n.refused(node, prompt, player, NOTICE.range, "14.01 studs")
			n.roots[player] = { X = 0, Y = 0, Z = 14 }
			n.accepted(node, prompt, player, 2, "exactly 14 studs")
		end,
	},
	{
		name = "Node service: the range is measured to the prompt's parent at trigger time, not to the node",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Climber")
			local far = { X = 100, Y = 0, Z = 0 }

			-- Tall tree: pivot and PrimaryPart 60 studs up, prompt on the trunk.
			local tree, treePrompt = n.node(1)
			local top = { Position = { X = 0, Y = 60, Z = 0 } }
			tree.PrimaryPart = top
			function tree.GetPivot(_self: any): any
				return top
			end
			n.roots[player] = { X = 0, Y = 60, Z = 0 }
			n.refused(tree, treePrompt, player, NOTICE.range, "at the pivot, 60 studs above the trunk")
			n.roots[player] = { X = 5, Y = 0, Z = 0 }
			n.accepted(tree, treePrompt, player, 1, "at the trunk of a tall tree")

			-- Every supported parent, set after setupNode: refused from the origin, accepted next to it.
			for _, class in ipairs({ "BasePart", "Attachment", "Model" }) do
				local node, prompt = n.node(1)
				if class == "Model" then
					prompt.Parent = s.fakes.newModel("PromptHolder", far)
				else
					prompt.Parent = n.anchor(class, far)
				end
				n.h.clock:advance(2)
				n.roots[player] = { X = 0, Y = 0, Z = 0 }
				n.refused(node, prompt, player, NOTICE.range, class .. " 100 studs away")
				n.roots[player] = { X = 95, Y = 0, Z = 0 }
				n.accepted(node, prompt, player, 1, "next to the " .. class)
			end

			-- No usable position: refused.
			local node, prompt = n.node(1)
			local trunk = prompt.Parent
			n.roots[player] = { X = 0, Y = 0, Z = 0 }
			n.h.clock:advance(2)
			prompt.Parent = nil
			n.refused(node, prompt, player, NOTICE.range, "prompt without a parent")
			n.h.clock:advance(2)
			prompt.Parent = n.anchor("Folder", nil)
			n.refused(node, prompt, player, NOTICE.range, "parent without a position")
			prompt.Parent = trunk
			n.accepted(node, prompt, player, 1, "control: back on the trunk")
		end,
	},
	{
		name = "Node service: a prompt nested under a part is wired, a direct child too, no prompt is skipped",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Finder")
			local nested, nestedPrompt = n.rawNode(1)
			expect(
				nested:FindFirstChildOfClass("ProximityPrompt", true) == nil,
				"the fake must model the non-recursive FindFirstChildOfClass"
			)
			expect(n.service:setupNode(nested) == true, "a nested prompt must be wired")
			expect(nestedPrompt.Triggered:connectionCount() == 1, "nested: one handler")
			n.accepted(nested, nestedPrompt, player, 1, "nested prompt")

			local direct, directPrompt = n.rawNode(1)
			directPrompt.Parent = direct
			expect(n.service:setupNode(direct) == true, "a direct prompt must be wired")
			n.accepted(direct, directPrompt, player, 1, "direct prompt, measured to the model pivot")

			local empty = n.rawNode(1)
			function empty.FindFirstChildWhichIsA(_self: any, _class: string, _recursive: boolean?): any
				return nil
			end
			local before = n.h.nodePrint(empty)
			expect(n.service:setupNode(empty) == false, "a node without a prompt must be skipped")
			expect(n.h.nodePrint(empty) == before, "a node without a prompt must not be adopted")
		end,
	},
	{
		name = "Node service: NaN and infinite positions or prompt distances are out of range",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Broken")
			local node, prompt = n.node(1)
			for _, bad in ipairs({ 0 / 0, math.huge, -math.huge }) do
				for _, axis in ipairs({ "X", "Y", "Z" }) do
					local position: any = { X = 0, Y = 0, Z = 0 }
					position[axis] = bad
					n.roots[player] = position
					n.h.clock:advance(2)
					n.refused(node, prompt, player, NOTICE.range, axis .. " = " .. tostring(bad))
				end
			end
			n.roots[player] = { X = 0, Y = 0, Z = 0 }
			for _, bad in ipairs({ 0 / 0, math.huge }) do
				prompt.MaxActivationDistance = bad
				n.h.clock:advance(2)
				n.refused(node, prompt, player, NOTICE.range, "prompt distance " .. tostring(bad))
			end
			prompt.MaxActivationDistance = 10
			local trunk = prompt.Parent
			prompt.Parent = n.anchor("BasePart", { X = 0 / 0, Y = 0, Z = 0 })
			n.h.clock:advance(2)
			n.refused(node, prompt, player, NOTICE.range, "NaN prompt position")
			prompt.Parent = trunk
			n.accepted(node, prompt, player, 1, "control: finite")
		end,
	},
	{
		name = "Node service: dead player, no character and no root are refused with a notice",
		run = function(s: any)
			local n = nodeService(s)
			local player, humanoid = n.join("Ghost")
			local node, prompt = n.node(1)
			humanoid.Health = 0
			n.refused(node, prompt, player, NOTICE.dead, "dead")
			humanoid.Health = 100
			n.h.clock:advance(2)
			local character = player.Character
			player.Character = nil
			n.refused(node, prompt, player, NOTICE.dead, "no character")
			player.Character = character
			n.h.clock:advance(2)
			n.roots[player] = nil
			n.refused(node, prompt, player, NOTICE.dead, "no root")
			n.roots[player] = { X = 0, Y = 0, Z = 0 }
			n.accepted(node, prompt, player, 1, "control: alive with a root")
		end,
	},
	{
		name = "Node service: a full inventory uses the shared full notice and leaves node and grid unchanged",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Loaded")
			local h = n.h
			expect(h.port.add(player, "Wood", h.port.fitCount(player, "Wood")) == true, "fill the grid")
			local part = n.part(0, true)
			local node, prompt = n.node(1, { part })
			local before, nodeBefore = h.playerPrint(player), h.nodePrint(node)
			prompt.Triggered:Fire(player)
			expect(#n.fullNotices == 1 and n.fullNotices[1] == player, "one full notice for the player")
			expect(#n.notices == 0 and n.resyncs == 0 and #n.harvested == 0, "nothing else may happen")
			expect(h.playerPrint(player) == before, "player must not change")
			expect(h.nodePrint(node) == nodeBefore and node:GetAttribute("_HP") == 1, "node must not change")
			expect(prompt.Enabled and part.Transparency == 0 and #n.timers == 0, "node must stay visible")
			expect(h.port.remove(player, "Wood", 1) == true, "make room")
			n.accepted(node, prompt, player, 1, "control: with room")
		end,
	},
	{
		name = "Node service: loading refusals (no inventory yet, load gate) and a depleted node tell the player",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Early")
			local other = n.join("Late")
			local node, prompt = n.node(1)
			n.loaded[player] = nil
			n.refused(node, prompt, player, NOTICE.loading, "no session inventory")
			n.loaded[player] = true
			n.h.clock:advance(2)
			-- The Port's load gate answers 'unavailable': same notice, nothing granted.
			player:SetAttribute("EldoriaLoadState", "Loading")
			prompt.Triggered:Fire(player)
			expect(n.notices[#n.notices].text == NOTICE.loading, "the load gate must give the loading notice")
			expect(
				n.h.wood(player) == 0 and node:GetAttribute("_HP") == 1,
				"the load gate must grant nothing"
			)
			player:SetAttribute("EldoriaLoadState", "Ready")
			n.accepted(node, prompt, player, 1, "control: loaded")
			n.refused(node, prompt, other, NOTICE.depleted, "second player on the depleted node")
		end,
	},
	{
		name = "Node service: notices are throttled per player and reason (2 s) and cleared on leave",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Spammer")
			local other = n.join("Neighbour")
			local node, prompt = n.node(1)
			n.roots[player] = { X = 30, Y = 0, Z = 0 }
			n.roots[other] = { X = 30, Y = 0, Z = 0 }
			n.refused(node, prompt, player, NOTICE.range, "first")
			n.refused(node, prompt, player, nil, "repeat at once")
			n.refused(node, prompt, other, NOTICE.range, "another player")
			n.loaded[player] = nil
			n.refused(node, prompt, player, NOTICE.loading, "another reason")
			n.loaded[player] = true
			n.h.clock:advance(1.9)
			n.refused(node, prompt, player, nil, "1.9 s")
			n.h.clock:advance(0.1)
			n.refused(node, prompt, player, NOTICE.range, "2 s")
			n.refused(node, prompt, other, NOTICE.range, "another player, 2 s")
			n.service:forgetPlayer(player)
			for reason, readyAt in pairs(n.service.noticeAt) do
				expect(readyAt[player] == nil, reason .. ": throttle must be cleared on leave")
			end
			n.refused(node, prompt, player, NOTICE.range, "after leave")
			n.refused(node, prompt, other, nil, "the other player's throttle is kept")
		end,
	},
	{
		name = "Node service: respawn restores each part's authored transparency and collision, not before the timer",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Lumberjack")
			local solid, glass, ghost = n.part(0, true), n.part(0.5, true), n.part(1, false)
			local script = n.part(0.25, true, "Script") -- not a BasePart: never touched
			local node, prompt = n.node(1, { solid, glass, ghost, script })
			node:SetAttribute("RespawnSeconds", 7)
			-- Changed after setup: the state just before hiding counts.
			solid.Transparency = 0.1
			for cycle = 1, 2 do
				local label = "cycle " .. cycle
				n.accepted(node, prompt, player, 1, label)
				expect(#n.timers == 1 and n.timers[1].seconds == 7, label .. ": one timer of RespawnSeconds")
				for _, part in ipairs({ solid, glass, ghost }) do
					expect(part.Transparency == 1 and part.CanCollide == false, label .. ": must be hidden")
				end
				n.h.clock:advance(2)
				n.refused(node, prompt, player, NOTICE.depleted, label .. ": before the timer")
				expect(solid.Transparency == 1 and prompt.Enabled == false, label .. ": still hidden")

				local timer = table.remove(n.timers, 1)
				timer.fn()
				expect(solid.Transparency == 0.1 and solid.CanCollide == true, label .. ": solid part")
				expect(glass.Transparency == 0.5 and glass.CanCollide == true, label .. ": 0.5 part")
				expect(ghost.Transparency == 1 and ghost.CanCollide == false, label .. ": hidden part")
				expect(script.Transparency == 0.25 and script.CanCollide == true, label .. ": non-part")
				expect(prompt.Enabled == true and node:GetAttribute("_HP") == 1, label .. ": harvestable")
				expect(#n.timers == 0, label .. ": no second timer")
			end
			-- Without RespawnSeconds the default is 60 s.
			local default, defaultPrompt = n.node(1)
			n.accepted(default, defaultPrompt, player, 1, "default respawn")
			expect(n.timers[1].seconds == 60, "the default respawn is 60 s")
		end,
	},
	{
		name = "Node service: a second setupNode is a no-op: one handler, no early _HP reset, one re-enable",
		run = function(s: any)
			local n = nodeService(s)
			local player = n.join("Twice")
			local node, prompt = n.rawNode(1)
			local enables = 0
			local store = prompt
			prompt = setmetatable({}, {
				__index = store,
				__newindex = function(_: any, key: string, value: any)
					if key == "Enabled" and value == true then
						enables += 1
					end
					store[key] = value
				end,
			}) :: any
			function node.FindFirstChildWhichIsA(_self: any, _class: string, recursive: boolean?): any
				return if recursive then prompt else nil
			end
			expect(n.service:setupNode(node) == true, "first setup")
			expect(n.service:setupNode(node) == false, "second setup must be refused")
			expect(prompt.Triggered:connectionCount() == 1, "one Triggered handler")
			n.accepted(node, prompt, player, 1, "harvest")
			expect(n.service:setupNode(node) == false, "setup while depleted must be refused")
			expect(node:GetAttribute("_HP") == 0, "setup while depleted must not refill the node")
			expect(enables == 0, "not enabled before the timer")
			n.timers[1].fn()
			expect(enables == 1, "enabled exactly once, got " .. enables)
			node.Destroying:Fire()
			expect(next(n.service.nodes) == nil, "a destroyed node must be forgotten")
		end,
	},
	{
		name = "Node service: invalid nodes are skipped with a warning; missing deps fail; server wiring guard",
		run = function(s: any)
			local n = nodeService(s)
			local bad, badPrompt = n.rawNode(0)
			expect(n.service:setupNode(bad) == false, "yield 0 must be skipped")
			expect(#n.warnings == 1, "one warning")
			expect(
				n.warnings[1] == "[Eldoria] ResourceNode Workspace.Node skipped: invalid YieldAmount",
				"wrong warning: " .. n.warnings[1]
			)
			expect(badPrompt.Triggered:connectionCount() == 0, "a skipped node gets no handler")
			expect(not pcall(n.module.new, {}), "missing deps must raise")

			local server = s.read("src/server/EldoriaServer.server.luau")
			for _, needle in ipairs({
				"require(script.Parent.ResourceNodeService).new({",
				"notifyFull = notifyFull,",
				"allowNotify = WorldGrantRules.allowNotify,",
				"resourceNodes:setupNode(node)",
				"resourceNodes:forgetPlayer(player)",
			}) do
				expect(string.find(server, needle, 1, true) ~= nil, "server wiring missing: " .. needle)
			end
			expect(not string.find(server, "CanCollide = true", 1, true), "no forced collision in the server")
			-- isAlive and rootPosition, looked up inside the service wiring only.
			local first = string.find(server, "require(script.Parent.ResourceNodeService).new({", 1, true)
			local last = string.find(server, "\n})", first, true)
			expect(first ~= nil and last ~= nil, "service wiring block not found")
			local wiring = string.sub(server, first :: number, last :: number)
			for _, needle in ipairs({ "isAlive = ", "Health > 0", "rootPosition = ", '"HumanoidRootPart"' }) do
				expect(string.find(wiring, needle, 1, true) ~= nil, "service wiring missing: " .. needle)
			end
		end,
	},
}

return cases
