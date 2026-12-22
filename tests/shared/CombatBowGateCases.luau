--!strict
-- SC-03 slice 1: the bow remotes of the REAL vendor systems/Combat.luau are registered only when
-- Combat.start receives `{ bow = true }` (strict boolean), plus BowRelease rejection behaviour once
-- enabled. drawStart is observed only through behaviour (no test-only accessor). Owned identity and
-- stale draws (death, respawn, unequip policy) are NOT covered here; they are deferred to slice 3.
-- Lune only, fake environment: no Studio playtest, no real RemoteEvent or Workspace physics.
-- Subject: { newCombat = (defs) -> recorder, Vector3 = Lune Vector3, read = readFile }.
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
	expect(handlerCount(rec, "BowDraw") == 0, label .. ": no BowDraw handler")
	expect(handlerCount(rec, "BowRelease") == 0, label .. ": no BowRelease handler")
	expect(has(rec.created, "CombatResult"), label .. ": CombatResult must be created")
	expect(handlerCount(rec, "CombatSwing") == 1, label .. ": exactly one CombatSwing handler")
end

-- A living player whose character can hold (or drop) a Tool with the given _ItemId.
local function newPlayer(V3: any): (any, (string?) -> ())
	local held: any = nil
	local hum = { Health = 100 }
	local root = { Position = V3.new(0, 3, 0), CFrame = { LookVector = V3.new(0, 0, -1) } }
	local character = {}
	function character.FindFirstChildOfClass(_: any, className: string): any
		if className == "Humanoid" then
			return hum
		elseif className == "Tool" then
			return held
		end
		return nil
	end
	function character.FindFirstChild(_: any, name: string): any
		return if name == "HumanoidRootPart" then root else nil
	end
	character.PrimaryPart = root
	local player = { Name = "Tester", Character = character }
	local function hold(itemId: string?)
		if itemId == nil then
			held = nil
			return
		end
		local attrs = { _ItemId = itemId }
		held = {
			Name = itemId,
			GetAttribute = function(_: any, key: string): any
				return (attrs :: any)[key]
			end,
		}
	end
	return player, hold
end

local function fire(rec: any, name: string, ...: any)
	local list = rec.handlers[name]
	expect(list ~= nil and #list == 1, name .. " must have exactly one handler")
	list[1](...)
end

local function bowFired(rec: any): number
	local n = 0
	for _, entry in ipairs(rec.fired) do
		if entry.name == "CombatResult" and entry.payload.source == "bow" then
			n += 1
		end
	end
	return n
end

local cases: { Case } = {
	{
		name = "Combat bow gate: start() and start({ bow = false }) register no bow handlers",
		run = function(s)
			local a = s.newCombat(defs())
			a.module.start()
			expectBowClosed(a, "start()")
			local b = s.newCombat(defs())
			b.module.start({ bow = false })
			expectBowClosed(b, "start({ bow = false })")
			local c = s.newCombat(defs())
			c.module.start({})
			expectBowClosed(c, "start({})")
		end,
	},
	{
		name = "Combat bow gate: start({ bow = true }) registers BowDraw and BowRelease once",
		run = function(s)
			local rec = s.newCombat(defs())
			rec.module.start({ bow = true })
			expect(handlerCount(rec, "BowDraw") == 1, "one BowDraw handler")
			expect(handlerCount(rec, "BowRelease") == 1, "one BowRelease handler")
			expect(handlerCount(rec, "CombatSwing") == 1, "melee stays registered")
			expect(has(rec.created, "CombatResult"), "CombatResult stays registered")
		end,
	},
	{
		name = "Combat bow gate: non-boolean truthy bow options stay closed",
		run = function(s)
			for _, value in ipairs({ "true", 1, "yes" } :: { any }) do
				local rec = s.newCombat(defs())
				rec.module.start({ bow = value })
				expectBowClosed(rec, "bow = " .. tostring(value) .. " (" .. typeof(value) .. ")")
			end
		end,
	},
	{
		name = "Combat bow gate: first start wins; a later start({ bow = true }) stays closed and is idempotent",
		run = function(s)
			local rec = s.newCombat(defs())
			rec.module.start()
			rec.module.start({ bow = true })
			expectBowClosed(rec, "start() then start({ bow = true })")
			expect(#rec.created == 2, "no extra remote created by the second start")

			local twice = s.newCombat(defs())
			twice.module.start({ bow = true })
			twice.module.start({ bow = true })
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
			rec.module.start({ bow = true })
			local player, hold = newPlayer(V3)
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
		name = "Combat bow gate: the port boots Combat with the bow closed (SC-03 source guard)",
		run = function(s)
			local port = s.read(PORT)
			expect(
				string.find(port, "combat.start({ bow = false })", 1, true) ~= nil,
				"port must pass bow = false"
			)
			expect(string.find(port, "bow = true", 1, true) == nil, "port must not enable the bow yet")
			expect(
				string.find(port, "combat.start()", 1, true) == nil,
				"port must not call combat.start() bare"
			)
		end,
	},
}

return cases
