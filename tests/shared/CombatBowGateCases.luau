--!strict
-- SC-03 slice 1: the bow remotes of the REAL vendor systems/Combat.luau are registered only when
-- Combat.start receives `{ bow = true }` (strict boolean), plus BowRelease rejection behaviour once
-- enabled. The draw state is observed only through behaviour (no test-only accessor). Owned identity and
-- stale draws (death, respawn, unequip policy) are covered by BowDrawCases (slice 3a).
-- Lune only, fake environment: no Studio playtest, no real RemoteEvent or Workspace physics.
-- Slice 2 cases use the registry defs the adapter builds from the real ItemData.
-- Subject: { newCombat = (defs) -> recorder, newArcher = () -> fake player, Vector3 = Lune Vector3, read = readFile, listAll = src file
-- lister, adapter = SurvivorCoreAdapter, items = ItemData.Items }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local BOW = "TestBow"
local ARROW = "TestArrow"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"

-- Cooldown (5 s) far above the draw time (0.2 s): an accepted shot right after a rejected release
-- proves the rejection did not start the cooldown.
local function defs(): { [string]: any }
	return {
		[BOW] = {
			id = BOW,
			weaponKind = "bow",
			weaponDamage = 10,
			weaponDrawTime = 0.2,
			weaponCooldown = 5,
			weaponMaxRange = 40,
			weaponAmmo = ARROW,
		},
		[ARROW] = { id = ARROW },
	}
end

local function has(list: { string }, value: string): boolean
	return table.find(list, value) ~= nil
end

local function handlerCount(rec: any, name: string): number
	local list = rec.handlers[name]
	return if list then #list else 0
end

local function expectBowClosed(rec: any, label: string)
	expect(not has(rec.created, "BowDraw"), label .. ": BowDraw remote must not be created")
	expect(not has(rec.created, "BowRelease"), label .. ": BowRelease remote must not be created")
	expect(not has(rec.created, "BowState"), label .. ": BowState remote must not be created")
	expect(not has(rec.created, "BowShot"), label .. ": BowShot remote must not be created")
	expect(not has(rec.created, "SpearShot"), label .. ": SpearShot remote must not be created")
	expect(handlerCount(rec, "BowDraw") == 0, label .. ": no BowDraw handler")
	expect(handlerCount(rec, "BowRelease") == 0, label .. ": no BowRelease handler")
	expect(has(rec.created, "CombatResult"), label .. ": CombatResult must be created")
	expect(has(rec.created, "IncomingHit"), label .. ": IncomingHit must be created")
	expect(handlerCount(rec, "IncomingHit") == 0, label .. ": IncomingHit is server to client only")
	expect(handlerCount(rec, "CombatSwing") == 1, label .. ": exactly one CombatSwing handler")
end

-- A living player whose character can hold (or drop) a Tool with the given _ItemId.
local function newPlayer(s: any): (any, (string?) -> ())
	local archer = s.newArcher()
	return archer.player, archer.hold
end

local function fire(rec: any, name: string, ...: any)
	local list = rec.handlers[name]
	expect(list ~= nil and #list == 1, name .. " must have exactly one handler")
	list[1](...)
end

local function resultsFrom(rec: any, source: string): number
	local n = 0
	for _, entry in ipairs(rec.fired) do
		if entry.name == "CombatResult" and entry.payload.source == source then
			n += 1
		end
	end
	return n
end

local function bowFired(rec: any): number
	return resultsFrom(rec, "bow")
end

-- id -> registry def, as the port registers them from the real ItemData.
local function registryDefs(s: any): { [string]: any }
	local byId: { [string]: any } = {}
	for _, def in ipairs((s.adapter.toItemDefs(s.items))) do
		byId[def.id] = def
	end
	return byId
end

local cases: { Case } = {
	{
		name = "Combat bow gate: start() and start({ bow = false }) register no bow handlers",
		run = function(s)
			local a = s.newCombat(defs())
			a.start()
			expectBowClosed(a, "start()")
			local b = s.newCombat(defs())
			b.start({ bow = false })
			expectBowClosed(b, "start({ bow = false })")
			local c = s.newCombat(defs())
			c.start({})
			expectBowClosed(c, "start({})")
		end,
	},
	{
		name = "Combat bow gate: start({ bow = true }) registers BowDraw and BowRelease once",
		run = function(s)
			local rec = s.newCombat(defs())
			rec.start({ bow = true })
			expect(has(rec.created, "BowState"), "BowState is created")
			expect(handlerCount(rec, "BowState") == 0, "BowState is server to client only")
			expect(has(rec.created, "BowShot"), "BowShot is created at the start, before any shot")
			expect(handlerCount(rec, "BowShot") == 0, "BowShot is server to client only")
			expect(handlerCount(rec, "BowDraw") == 1, "one BowDraw handler")
			expect(handlerCount(rec, "BowRelease") == 1, "one BowRelease handler")
			expect(handlerCount(rec, "CombatSwing") == 1, "melee stays registered")
			expect(has(rec.created, "CombatResult"), "CombatResult stays registered")
		end,
	},
	{
		name = "Combat attack gate: only exactly true lets a swing or shot through; a refusal starts no cooldown",
		run = function(s)
			local V3 = s.Vector3
			local rec = s.newCombat({
				TestSword = { id = "TestSword", weaponKind = "melee", weaponCooldown = 5 },
				[BOW] = defs()[BOW],
			})
			rec.start({ bow = true })
			local player, hold = newPlayer(s)
			hold("TestSword")
			for _, answer in ipairs({ false, "yes", 1 } :: { any }) do
				rec.module.setAttackGate(function(): any
					return answer
				end)
				fire(rec, "CombatSwing", player)
			end
			rec.module.setAttackGate(function(): any
				return nil
			end)
			fire(rec, "CombatSwing", player)
			rec.module.setAttackGate(function(): any
				error("gate bug")
			end)
			fire(rec, "CombatSwing", player)
			expect(resultsFrom(rec, "melee") == 0, "refused swings answer nothing")
			hold(BOW)
			fire(rec, "BowDraw", player)
			rec.now += 1
			fire(rec, "BowRelease", player, V3.new(0, 3, -20))
			expect(bowFired(rec) == 0 and #rec.removed == 0, "refused shot spends no arrow")
			hold("TestSword")
			rec.module.setAttackGate(function(asked: any): any
				return asked == player
			end)
			fire(rec, "CombatSwing", player)
			expect(resultsFrom(rec, "melee") == 1, "allowed at once: no cooldown was started")
			rec.now += 10
			rec.module.setAttackGate(nil)
			fire(rec, "CombatSwing", player)
			expect(resultsFrom(rec, "melee") == 2, "no gate: allowed")
			expect(not pcall(rec.module.setAttackGate, true), "only a function or nil")
		end,
	},
	{
		name = "Combat bow gate: non-boolean truthy bow options stay closed",
		run = function(s)
			for _, value in ipairs({ "true", 1, "yes" } :: { any }) do
				local rec = s.newCombat(defs())
				rec.start({ bow = value })
				expectBowClosed(rec, "bow = " .. tostring(value) .. " (" .. typeof(value) .. ")")
			end
		end,
	},
	{
		name = "Combat bow gate: first start wins; a later start({ bow = true }) stays closed and is idempotent",
		run = function(s)
			local rec = s.newCombat(defs())
			rec.start()
			rec.start({ bow = true })
			expectBowClosed(rec, "start() then start({ bow = true })")
			-- CombatResult, IncomingHit, CombatSwing
			expect(#rec.created == 3, "no extra remote created by the second start")

			local twice = s.newCombat(defs())
			twice.start({ bow = true })
			twice.start({ bow = true })
			expect(handlerCount(twice, "BowDraw") == 1, "double start: one BowDraw handler")
			expect(handlerCount(twice, "BowRelease") == 1, "double start: one BowRelease handler")
			expect(handlerCount(twice, "CombatSwing") == 1, "double start: one CombatSwing handler")
		end,
	},
	{
		name = "Combat bow gate: rejected releases spend no ammo and no cooldown; accepted shot spends once",
		run = function(s)
			local V3 = s.Vector3
			local rec = s.newCombat(defs())
			rec.start({ bow = true })
			local player, hold = newPlayer(s)
			local aim = V3.new(0, 3, -30)

			-- No bow held: the draw is ignored, so the release has nothing to spend.
			hold(nil)
			fire(rec, "BowDraw", player)
			rec.now += 0.3
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 0, "no bow held: no ammo removed")

			-- Wrong item held (no weapon def): same.
			hold("NotAWeapon")
			fire(rec, "BowDraw", player)
			rec.now += 0.3
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 0, "non-weapon held: no ammo removed")

			-- Drawn with the bow, then unequipped before release: rejected, draw cleared.
			hold(BOW)
			fire(rec, "BowDraw", player)
			rec.now += 0.3
			hold(nil)
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 0, "unequipped at release: no ammo removed")
			hold(BOW)
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 0, "the unequipped release cleared the draw")

			-- Malformed targetPoint values, each after a fresh draw (a malformed release clears it).
			local malformed: { { label: string, value: any } } = {
				{ label = "nil", value = nil },
				{ label = "NaN", value = V3.new(0 / 0, 0, 0) },
				{ label = "+inf", value = V3.new(math.huge, 0, 0) },
				{ label = "-inf", value = V3.new(0, -math.huge, 0) },
				{ label = "1e7", value = V3.new(1e7, 0, 0) },
				{ label = "string", value = "0,3,-30" },
				{ label = "table", value = { X = 0, Y = 3, Z = -30 } },
			}
			for _, entry in ipairs(malformed) do
				fire(rec, "BowDraw", player)
				rec.now += 0.3
				fire(rec, "BowRelease", player, entry.value, 1)
				expect(#rec.removed == 0, "malformed " .. entry.label .. ": no ammo removed")
			end
			-- The last malformed release cleared the draw: a valid release without a new draw is refused.
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 0, "release after a malformed release needs a new draw")
			expect(bowFired(rec) == 0, "rejected releases send no bow result")
			expect(rec.raycasts == 0, "rejected releases simulate no arrow")

			-- Positive control, immediately after the rejections (well inside the 5 s cooldown).
			fire(rec, "BowDraw", player)
			rec.now += 0.25 -- past the 0.2 s draw time
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 1, "accepted shot removes ammo exactly once")
			local spent = rec.removed[1]
			expect(
				spent.player == player and spent.itemId == ARROW and spent.qty == 1,
				"one arrow of the bow's ammo"
			)
			expect(bowFired(rec) == 1, "accepted shot sends one bow result")
			local result = rec.fired[#rec.fired].payload
			expect(result.ok == true and result.hit == false, "accepted shot reported as a miss")
			expect(rec.raycasts > 0, "accepted shot simulates the arrow")

			-- The accepted shot DID start the cooldown: a second full draw inside it spends nothing,
			-- so the control above is not vacuous.
			fire(rec, "BowDraw", player)
			rec.now += 0.25
			fire(rec, "BowRelease", player, aim, 1)
			expect(#rec.removed == 1, "a shot inside the cooldown spends no ammo")
		end,
	},
	{
		name = "Combat bow gate: CombatSwing with a bow is dropped before the melee cooldown starts",
		run = function(s)
			local byId = registryDefs(s)
			expect(byId.Shortbow.weaponKind == "bow", "the real Shortbow is a bow def")
			local MELEE = "SlowMelee"
			byId[MELEE] =
				{ id = MELEE, weaponKind = "melee", weaponDamage = 5, weaponRange = 9, weaponCooldown = 60 }
			local rec = s.newCombat(byId)
			rec.start({ bow = false })
			local player, hold = newPlayer(s)

			hold("Shortbow")
			fire(rec, "CombatSwing", player)
			expect(#rec.fired == 0, "a bow swing yields no CombatResult")

			-- Same instant, 60 s cooldown: accepted only if the bow swing did not set nextSwingAt.
			hold(MELEE)
			fire(rec, "CombatSwing", player)
			expect(resultsFrom(rec, "melee") == 1 and #rec.fired == 1, "the melee swing is accepted")
			-- Control: the accepted swing DID start the cooldown, so the check above is not vacuous.
			fire(rec, "CombatSwing", player)
			expect(#rec.fired == 1, "a second melee swing inside the cooldown is dropped")
		end,
	},
	{
		name = "Combat bow gate: the ItemData Shortbow spends one Arrow per shot once the gate is open",
		run = function(s)
			local rec = s.newCombat(registryDefs(s))
			rec.start({ bow = true })
			local player, hold = newPlayer(s)
			hold("Shortbow")
			fire(rec, "BowDraw", player)
			rec.now += 1
			fire(rec, "BowRelease", player, s.Vector3.new(0, 3, -30), 1)
			expect(#rec.removed == 1, "one spend")
			expect(rec.removed[1].itemId == "Arrow" and rec.removed[1].qty == 1, "one Arrow")
			expect(bowFired(rec) == 1, "one bow result")
		end,
	},
	{
		-- Shield block and bow share the right mouse button: two-handed (no offhand shield) keeps them apart.
		name = "Combat bow gate: every ranged item is two-handed, so no shield is worn with it",
		run = function(s)
			local ranged = 0
			for id, item in pairs(s.items) do
				if s.ranged.isRanged(item.weaponType) then
					ranged += 1
					expect(item.twoHanded == true, id .. " is ranged and must be twoHanded")
				end
			end
			expect(ranged >= 2, "Shortbow and HuntingCrossbow are checked")
		end,
	},
	{
		name = "Combat bow gate: bows and ammo have no source but the Studio test kit (no starter, loot, pickup or shop)",
		run = function(s)
			local scanned = 0
			local ids = { "Shortbow", "HuntingCrossbow", "Arrow", "WarArrow", "FireArrow", "CrossbowBolt" }
			-- Server and shared code only: the client cannot grant, and its UI parts use the word "Arrow".
			local paths: { string } = {}
			for _, root in ipairs({ "src/server", "src/server_storage", "src/shared/Eldoria" }) do
				for _, path in ipairs(s.listAll(root)) do
					table.insert(paths, path)
				end
			end
			for _, path in ipairs(paths) do
				local normal = string.gsub(path, "\\", "/")
				if
					string.find(normal, "%.luau$")
					and not string.find(normal, "Eldoria/ItemData.luau", 1, true)
					and not string.find(normal, "Eldoria/ItemIcons.luau", 1, true)
					and not string.find(normal, "Eldoria/ItemIconImages.luau", 1, true)
					-- Mesh data keyed by item id: looks, no source of items.
					and not string.find(normal, "EldoriaAssets/CodeWeaponMeshes.luau", 1, true)
					-- The bow in the hand of a skeleton archer: a look without Tool, item and drop.
					and not string.find(normal, "server/EnemyRangedWeapon.luau", 1, true)
					-- The Studio-only kit list; its guard and its only reader are pinned in BowTestKitCases.
					and not string.find(normal, "Eldoria/BowTestKit.luau", 1, true)
				then
					scanned += 1
					local source = s.read(path)
					for _, id in ipairs(ids) do
						expect(
							string.find(source, "%f[%w_]" .. id .. "%f[^%w_]") == nil,
							normal .. " names " .. id
						)
					end
				end
			end
			expect(scanned > 50, "the scan covers the source tree, got " .. scanned)
			for _, id in ipairs(s.adapter.STARTER_TOOLS) do
				expect(table.find(ids, id) == nil, "not a starter tool")
			end
		end,
	},
	{
		name = "Combat bow gate: the ItemData HuntingCrossbow fires as a bow and spends one CrossbowBolt",
		run = function(s)
			local rec = s.newCombat(registryDefs(s))
			rec.start({ bow = true })
			local player, hold = newPlayer(s)
			hold("HuntingCrossbow")
			fire(rec, "BowDraw", player)
			rec.now += 2
			fire(rec, "BowRelease", player, s.Vector3.new(0, 3, -30), 1)
			expect(#rec.removed == 1, "one spend")
			expect(rec.removed[1].itemId == "CrossbowBolt" and rec.removed[1].qty == 1, "one bolt")
			expect(bowFired(rec) == 1, "one bow result")
		end,
	},
	{
		name = "Combat bow gate: the port opens the bow only through BowConfig and IsStudio (SC-03 source guard)",
		run = function(s)
			local port = s.read(PORT)
			expect(
				string.find(port, "local bowEnabled = BowConfig.isEnabled(RunService:IsStudio())", 1, true)
					~= nil,
				"port must ask BowConfig with IsStudio"
			)
			local _, starts = string.gsub(port, "combat%.start%(", "")
			expect(starts == 1, "exactly one combat.start call")
			local startAt = string.find(port, "combat.start({", 1, true)
			expect(startAt ~= nil, "combat.start call present")
			local call = string.sub(port, startAt :: number, (startAt :: number) + 160)
			expect(string.find(call, "bow = bowEnabled,", 1, true) ~= nil, "port must pass the switch")
			expect(
				string.find(call, "return Port.isWorn(player, itemId)", 1, true) ~= nil,
				"port must allow a worn bow only"
			)
			expect(string.find(port, "present == bowEnabled", 1, true) ~= nil, "remotes checked both ways")
			expect(
				string.find(
					port,
					'{ "BowDraw", "BowRelease", "BowState", "BowShot", "SpearThrow", "SpearShot" }',
					1,
					true
				) ~= nil,
				"all four bow remotes and both spear remotes are checked"
			)
			expect(string.find(port, "bow = true", 1, true) == nil, "port must not hard-enable the bow")
			expect(
				string.find(port, "combat.start()", 1, true) == nil,
				"port must not call combat.start() bare"
			)
		end,
	},
}

return cases
