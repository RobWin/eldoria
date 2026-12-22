--!strict
-- BEHAVIOUR tests (slice 2) for the REAL src/server/EldoriaSurvivorCorePort.luau: Port.startMovement, the
-- single IncomingDamage hook (i-frames, then armor filled in by Port.startEquipment) and the hit-slow Hooks
-- listeners. Loaded in Lune against tests/shared/RobloxFakes.luau with a fake clock (os.clock).
-- REAL and SHARED through ONE vendor require map: foundation/Config, foundation/Hooks, systems/Movement,
-- LoadGate, SpeedModifier, DodgeProvider, IncomingDamage, shared/MovementConfig, systems/Inventory,
-- systems/Crafting, the Port's 19 Eldoria modules (incl. MovementModifiers, DodgeRules, EquipmentCore) and
-- src/server/EquipmentOwner.luau. FAKES (start only): Mobs (+ damage), Combat, Harvesting, Progression,
-- Achievements, Quests; config-section stubs (MobsConfig, CombatConfig, HarvestingConfig,
-- AchievementsConfig, QuestsConfig, InventoryConfig defining their sections in the real Config); a
-- SurvivalStats store (getDefinition reads Registries.Stats; Energy values); Remotes creating fake
-- RemoteEvents inside a fake SurvivorCoreRemotes folder; EventBridge/ItemData/RecipeData no-ops;
-- EquipmentVisuals stub. The real Port start chain (start, combat, crafting, harvesting, progression,
-- onInventoryChanged, quests, survival) runs against these fakes before startMovement.
-- NOT covered: real vendor Mobs/Combat hit resolution (the hooks are fired directly with vendor-shaped ctx),
-- engine Humanoid/TakeDamage, replication, Studio runtime.
-- subject = { fakes = RobloxFakes, load(path, env?) -> module, Color3 }
type Case = { name: string, run: (any) -> () }

local PORT = "src/server/EldoriaSurvivorCorePort.luau"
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
local HIT_SLOW = 0.7 -- MovementModifiers.DEFAULTS.hitSlowMult
local RAW = 103 -- LeatherCap armor 3: 103 * (1 - 0.8 * 3 / 103) = 100.6 (EquipmentCore default formula)
local MITIGATED = 100.6

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: any, b: number): boolean
	return type(a) == "number" and math.abs(a - b) <= 1e-9
end

-- Fresh world + Port per case. opts.spy = true wraps LoadGate/SpeedModifier/DodgeProvider/IncomingDamage
-- .set and Movement.start so every call is logged in h.log (order) without changing behaviour.
local function harness(s: any, opts: any?): any
	local F = s.fakes
	local spy = opts ~= nil and opts.spy == true
	local noop = function() end
	local remotesFolder = F.newFolder("SurvivorCoreRemotes")
	local world = F.newEnvironment(
		nil,
		{ SurvivorCoreRecipeData = true, ["SurvivorCore/Templates"] = true },
		{ SurvivorCoreRemotes = remotesFolder }
	)
	local h: any = {
		warnings = {},
		log = {},
		world = world,
		clock = world.clock,
		players = world.players,
		remotes = remotesFolder,
		energy = {},
	}
	local function load(path: string, extra: any?): any
		local env = table.clone(world.env)
		env.Color3 = s.Color3
		env.warn = function(...: any)
			table.insert(h.warnings, table.concat({ ... }, " "))
		end
		env.print = noop
		for k, v in pairs(extra or {}) do
			env[k] = v
		end
		return s.load(path, env)
	end
	-- vendor: ONE require map, keys relative to the SurvivorCore root; the Port sees the same objects under
	-- "SurvivorCore/<key>".
	local vendor: { [string]: any } = {}
	local function loadVendor(rel: string): any
		local parts = string.split(rel, "/")
		return load(VENDOR .. rel .. ".luau", {
			script = F.node(parts),
			require = F.makeRequire(vendor, "vendor " .. rel),
		})
	end
	local function logged(name: string, real: any): any
		if not spy then
			return real
		end
		return setmetatable({
			set = function(...: any)
				table.insert(h.log, name .. ".set")
				return real.set(...)
			end,
		}, { __index = real })
	end
	local config = loadVendor("foundation/Config")
	vendor["foundation/Config"] = config
	vendor["foundation/Hooks"] = loadVendor("foundation/Hooks")
	vendor["foundation/EventBridge"] = { fire = noop }
	-- Config-section stubs: the sections exist (the Port overrides some of them), the modules are empty.
	for _, name in ipairs({ "Mobs", "Combat", "Harvesting", "Achievements", "Quests" }) do
		config.defineSection(name, {})
		vendor["shared/" .. name .. "Config"] = {}
	end
	config.defineSection(
		"Inventory",
		{ BasePocketSlots = 5, BasePocketWeight = 5, HotbarSize = 9, UseCooldownSeconds = 0 }
	)
	vendor["shared/InventoryConfig"] = {
		get = function(): any
			return config.get("Inventory")
		end,
	}
	vendor["shared/CraftingConfig"] = {
		get = function(): any
			return {}
		end,
	}
	vendor["shared/ItemData"] = { publish = noop }
	vendor["shared/RecipeData"] = { publish = noop }
	vendor["shared/InventoryTypes"] = loadVendor("shared/InventoryTypes")
	vendor["shared/Remotes"] = {
		event = function(name: string): any
			local existing = remotesFolder:FindFirstChild(name)
			if existing then
				return existing
			end
			return remotesFolder:add(F.newRemoteEvent(name))
		end,
	}
	local function registry(): any
		local defs: { [string]: any } = {}
		return {
			register = function(def: any)
				-- Items/Recipes/Quests key by id; other defs (achievements) by name or position.
				local key = def.id or def.name or def.key or tostring(def)
				defs[key] = def
			end,
			get = function(id: string): any
				return defs[id]
			end,
			getAll = function(): any
				return defs
			end,
		}
	end
	local stats: { any } = {}
	local registries = {
		Items = registry(),
		Recipes = registry(),
		Achievements = registry(),
		Quests = registry(),
		Stats = {
			register = function(def: any)
				table.insert(stats, def)
			end,
			getAll = function(): { any }
				return table.clone(stats)
			end,
		},
	}
	vendor["registries"] = registries
	local function statDef(name: string): any
		for _, def in ipairs(stats) do
			if def.name == name then
				return def
			end
		end
		return nil
	end
	vendor["systems/SurvivalStats"] = {
		start = noop,
		getDefinition = statDef,
		resetPlayer = function(player: any)
			h.energy[player] = 100
		end,
		getValue = function(player: any, name: string): any
			if name == "Energy" then
				return h.energy[player]
			end
			return nil
		end,
		adjust = function(player: any, name: string, delta: number): any
			if name ~= "Energy" then
				return nil
			end
			h.energy[player] = math.clamp((h.energy[player] or 0) + delta, 0, 100)
			return h.energy[player]
		end,
	}
	for _, name in ipairs({ "Combat", "Harvesting", "Progression", "Achievements", "Quests" }) do
		vendor["systems/" .. name] = { start = noop }
	end
	vendor["systems/Combat"].setAttackGate = function(fn: any)
		h.attackGate = fn
	end
	vendor["systems/Mobs"] = { start = noop, damage = noop }
	vendor["systems/LoadGate"] = logged("LoadGate", loadVendor("systems/LoadGate"))
	vendor["systems/SpeedModifier"] = logged("SpeedModifier", loadVendor("systems/SpeedModifier"))
	vendor["systems/DodgeProvider"] = logged("DodgeProvider", loadVendor("systems/DodgeProvider"))
	vendor["systems/IncomingDamage"] = logged("IncomingDamage", loadVendor("systems/IncomingDamage"))
	vendor["shared/MovementConfig"] = loadVendor("shared/MovementConfig")
	vendor["systems/Inventory"] = loadVendor("systems/Inventory")
	local craftGame = {
		GetService = function(_self: any, name: string): any
			if name == "TweenService" then
				return {}
			end
			return world.env.game:GetService(name)
		end,
	}
	vendor["systems/Crafting"] = load(VENDOR .. "systems/Crafting.luau", {
		game = craftGame,
		script = F.node({ "systems", "Crafting" }),
		require = F.makeRequire(vendor, "vendor systems/Crafting"),
	})
	local realMovement = loadVendor("systems/Movement")
	vendor["systems/Movement"] = if spy
		then setmetatable({
			start = function(...: any)
				table.insert(h.log, "Movement.start")
				return realMovement.start(...)
			end,
		}, { __index = realMovement })
		else realMovement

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
	h.port = load(PORT, {
		script = F.node({ "ServerScriptService", "EldoriaSurvivorCorePort" }),
		require = F.makeRequire(map, "Port"),
	})
	h.vendor = vendor
	h.hooks = vendor["foundation/Hooks"]
	h.movement = vendor["systems/Movement"]
	h.speed = vendor["systems/SpeedModifier"]
	h.damage = vendor["systems/IncomingDamage"]

	local function step(name: string, ok: any)
		expect(ok == true, "Port." .. name .. " failed: " .. table.concat(h.warnings, " | "))
	end
	-- The real Port start chain up to survival (survivalStarted), against the fakes above.
	function h.startChain()
		step("start", h.port.start())
		step("startCombat", h.port.startCombat())
		step("startCrafting", h.port.startCrafting())
		step("startHarvesting", h.port.startHarvesting())
		step("startProgression", h.port.startProgression(noop))
		step("onInventoryChanged", h.port.onInventoryChanged(noop))
		step("startQuests", h.port.startQuests(noop))
		step("startSurvival", h.port.startSurvival())
	end
	function h.startMovement()
		step("startMovement", h.port.startMovement())
	end
	function h.startEquipment()
		step(
			"startEquipment",
			h.port.startEquipment({
				isAlive = function()
					return true
				end,
				heldWeaponId = function()
					return nil
				end,
				mode = function()
					return "normal"
				end,
				isStarter = function()
					return false
				end,
				warn = function(msg: any)
					table.insert(h.warnings, tostring(msg))
				end,
			})
		)
	end
	-- Joined, spawned, profile "Ready", full Energy.
	function h.join(name: string): (any, any, any)
		local player = F.newPlayer(name)
		h.players:join(player)
		local humanoid = F.newHumanoid()
		local character = F.newCharacter(humanoid)
		h.players:spawn(player, character)
		player:SetAttribute("EldoriaLoadState", "Ready")
		h.energy[player] = 100
		return player, humanoid, character
	end
	function h.mult(player: any, humanoid: any): number
		local mult = h.speed.get(player, humanoid, h.clock.now)
		return mult
	end
	function h.dodge(player: any)
		remotesFolder:FindFirstChild("DodgeIntent"):Fire(player)
	end
	return h
end

local function started(s: any): any
	local h = harness(s)
	h.startChain()
	h.startMovement()
	return h
end

local cases: { Case } = {
	{
		name = "PortMovement: real start chain reaches startMovement; allowlisted remotes stay, idempotent",
		run = function(s: any)
			local h = started(s)
			for _, name in ipairs({ "SprintIntent", "StanceIntent", "DodgeIntent" }) do
				local remote = h.remotes:FindFirstChild(name)
				expect(remote ~= nil and remote:IsA("RemoteEvent"), name .. " must be present")
			end
			expect(h.port.startMovement() == true, "second startMovement must answer true")
		end,
	},
	{
		name = "PortMovement: startMovement before startSurvival answers false (no vendor Movement start)",
		run = function(s: any)
			local h = harness(s, { spy = true })
			expect(h.port.start() == true, "start")
			expect(h.port.startMovement() == false, "startMovement must refuse before survival")
			expect(table.find(h.log, "Movement.start") == nil, "Movement.start must not run")
			-- Positive control: the full chain then starts Movement.
			h.startChain()
			h.startMovement()
			expect(table.find(h.log, "Movement.start") ~= nil, "control: Movement.start must run")
		end,
	},
	{
		name = "PortMovement: DodgeProvider/SpeedModifier/LoadGate installed BEFORE Movement.start; one IncomingDamage.set",
		run = function(s: any)
			local h = harness(s, { spy = true })
			h.startChain()
			h.startMovement()
			h.startEquipment()
			local at = table.find(h.log, "Movement.start")
			expect(at ~= nil, "Movement.start must be called: " .. table.concat(h.log, ","))
			for _, name in ipairs({
				"LoadGate.set",
				"SpeedModifier.set",
				"DodgeProvider.set",
				"IncomingDamage.set",
			}) do
				local i = table.find(h.log, name)
				expect(
					i ~= nil and i < (at :: number),
					name .. " must precede Movement.start: " .. table.concat(h.log, ",")
				)
			end
			local count = 0
			for _, entry in ipairs(h.log) do
				if entry == "IncomingDamage.set" then
					count += 1
				end
			end
			expect(count == 1, "exactly one IncomingDamage.set caller, got " .. count)
		end,
	},
	{
		name = "PortMovement: IncomingDamage is 0 while dodging, identity before startEquipment",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Dodger")
			expect(h.movement.isDodging(player) == false, "not dodging before the intent")
			expect(h.damage.apply(player, RAW) == RAW, "no dodge, no equipment: identity")
			h.dodge(player)
			expect(h.movement.isDodging(player) == true, "accepted dodge must give i-frames")
			expect(h.damage.apply(player, RAW) == 0, "dodging: damage must be 0")
			expect(h.attackGate(player) == false, "the Port's Combat gate refuses attacks while rolling")
			h.clock:advance(0.36) -- iframeSeconds 0.35
			expect(h.movement.isDodging(player) == false, "i-frames end after 0.35 s")
			expect(h.damage.apply(player, RAW) == RAW, "after i-frames: identity again")
			expect(h.attackGate(player) == false, "vulnerable, but still unable to attack while recovering")
			h.clock:advance(0.5) -- 0.86 s: roll 0.45 + recovery 0.4 are over
			expect(h.attackGate(player) == true, "attacks allowed again")
		end,
	},
	{
		name = "PortMovement: startEquipment AFTER startMovement fills the armor half (literal 103 -> 100.6)",
		run = function(s: any)
			local h = started(s)
			local player = h.join("Armored")
			local bare = h.join("Bare")
			h.startEquipment()
			player:SetAttribute("EldoriaLoadState", "Loading")
			h.port.replace(player, { LeatherCap = 1 })
			player:SetAttribute("EldoriaLoadState", "Ready")
			local cap = nil
			for _, stack in ipairs(h.port.gridSnapshot(player).stacks) do
				if stack.itemId == "LeatherCap" then
					cap = stack
				end
			end
			expect(cap ~= nil, "LeatherCap stack expected")
			local ok, code = h.port.equip(player, cap.instanceId, nil)
			expect(ok == true, "equip failed: " .. tostring(code))
			expect(h.movement.isDodging(player) == false, "not dodging")
			local dealt = h.damage.apply(player, RAW)
			expect(near(dealt, MITIGATED), "armor 3: 103 must become 100.6, got " .. tostring(dealt))
			expect(h.damage.apply(bare, RAW) == RAW, "a player without a ledger/armor takes raw damage")
			-- I-frames still win over armor.
			h.dodge(player)
			expect(h.movement.isDodging(player) == true, "dodge accepted")
			expect(h.damage.apply(player, RAW) == 0, "dodging armored player: 0")
			h.clock:advance(0.36)
			expect(h.movement.isDodging(player) == false, "i-frames over")
			expect(near(h.damage.apply(player, RAW), MITIGATED), "armor again after the i-frames")
		end,
	},
	{
		name = "PortMovement: mob:attack with damage > 0 on a live player slows to 0.7 for 0.6 s",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.join("Hit")
			expect(near(h.mult(player, humanoid), 1), "no hit: 1")
			h.hooks.run("mob:attack", { instance = {}, player = player, damage = 10, rawDamage = 10 })
			expect(
				near(h.mult(player, humanoid), HIT_SLOW),
				"hit: 0.7, got " .. tostring(h.mult(player, humanoid))
			)
			h.clock:advance(0.5)
			expect(near(h.mult(player, humanoid), HIT_SLOW), "still slowed at 0.5 s")
			h.clock:advance(0.11)
			expect(near(h.mult(player, humanoid), 1), "back to 1 after 0.6 s")
		end,
	},
	{
		name = "PortMovement: combat:hit slows the victim's player, not the attacker",
		run = function(s: any)
			local h = started(s)
			local attacker, attackerHum = h.join("Attacker")
			local victim, victimHum, victimChar = h.join("Victim")
			h.hooks.run("combat:hit", { attacker = attacker, victim = victimChar, damage = 5, rawDamage = 5 })
			expect(near(h.mult(victim, victimHum), HIT_SLOW), "victim: 0.7")
			expect(near(h.mult(attacker, attackerHum), 1), "attacker must not be slowed")
			h.clock:advance(0.61)
			expect(near(h.mult(victim, victimHum), 1), "victim back to 1 after 0.6 s")
		end,
	},
	{
		name = "PortMovement: hit-slow ignores damage 0, dead player, non-player target, missing humanoid (with controls)",
		run = function(s: any)
			local h = started(s)
			local F = s.fakes
			local player, humanoid, character = h.join("Target")
			local function attack(target: any, damage: any)
				h.hooks.run("mob:attack", { instance = {}, player = target, damage = damage, rawDamage = 10 })
			end
			-- Positive control first.
			attack(player, 10)
			expect(near(h.mult(player, humanoid), HIT_SLOW), "control: 0.7")
			h.clock:advance(0.61)
			expect(near(h.mult(player, humanoid), 1), "control: back to 1")
			-- damage 0 (a dodged hit), negative and non-number damage, on both hooks.
			for _, damage in ipairs({ 0, -5, "10" } :: { any }) do
				attack(player, damage)
				h.hooks.run("combat:hit", { attacker = nil, victim = character, damage = damage })
				expect(near(h.mult(player, humanoid), 1), "damage " .. tostring(damage) .. " must be ignored")
			end
			-- Dead player (Health 0): ignored; read with Health restored so the limp does not mask it.
			humanoid.Health = 0
			attack(player, 10)
			h.hooks.run("combat:hit", { victim = character, damage = 10 })
			humanoid.Health = 100
			expect(near(h.mult(player, humanoid), 1), "a dead target must be ignored")
			-- Non-player targets: an NPC model on combat:hit, a model / plain table on mob:attack.
			local npc = F.newCharacter(F.newHumanoid())
			h.hooks.run("combat:hit", { attacker = player, victim = npc, damage = 10 })
			attack(npc, 10)
			attack({ Name = "NotAPlayer" }, 10)
			expect(near(h.mult(player, humanoid), 1), "non-player targets must be ignored")
			-- Missing humanoid: the character has no Humanoid at hit time.
			player.Character = F.newCharacter(nil)
			attack(player, 10)
			player.Character = character
			expect(near(h.mult(player, humanoid), 1), "a character without a Humanoid must be ignored")
			-- Positive control last: the same player is still slowed by a real hit, then recovers.
			attack(player, 10)
			expect(near(h.mult(player, humanoid), HIT_SLOW), "final control: 0.7")
			h.clock:advance(0.61)
			expect(near(h.mult(player, humanoid), 1), "final control: back to 1 after 0.6 s")
		end,
	},
	{
		name = "PortMovement: respawn clears the hit-slow (control player stays slowed)",
		run = function(s: any)
			local h = started(s)
			local F = s.fakes
			local player, humanoid = h.join("Respawner")
			local other, otherHum = h.join("Control")
			h.hooks.run("mob:attack", { player = player, damage = 10 })
			h.hooks.run("mob:attack", { player = other, damage = 10 })
			expect(near(h.mult(player, humanoid), HIT_SLOW), "slowed before respawn")
			local newHum = F.newHumanoid()
			h.players:spawn(player, F.newCharacter(newHum))
			expect(near(h.mult(player, newHum), 1), "respawn must clear the hit-slow")
			expect(near(h.mult(other, otherHum), HIT_SLOW), "control: the other player is still slowed")
		end,
	},
	{
		name = "PortMovement: PlayerRemoving clears the hit-slow (control player stays slowed)",
		run = function(s: any)
			local h = started(s)
			local player, humanoid = h.join("Leaver")
			local other, otherHum = h.join("Stayer")
			h.hooks.run("mob:attack", { player = player, damage = 10 })
			h.hooks.run("mob:attack", { player = other, damage = 10 })
			expect(near(h.mult(player, humanoid), HIT_SLOW), "slowed before leaving")
			h.players:leave(player)
			expect(near(h.mult(player, humanoid), 1), "PlayerRemoving must clear the hit-slow")
			expect(near(h.mult(other, otherHum), HIT_SLOW), "control: the other player is still slowed")
		end,
	},
}

return cases
