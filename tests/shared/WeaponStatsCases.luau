--!strict
-- Per-weapon melee stats: src/shared/Eldoria/WeaponStats.luau, the item fields WeaponDefs.toItem makes of it, the REAL
-- vendor Combat.luau (fake environment and clock) and the client send gate (MeleeCombo). Lune only, no Studio.
-- subject = { stats, defs (WeaponDefs), catalog (ItemData), adapter, animations (MeleeAnimations), combo (MeleeCombo),
-- instances (WeaponInstances), rules (ItemRules), newCombat, Vector3, read }.
type Case = { name: string, run: (any) -> () }

local COMBAT = "src/shared/SurvivorCore/systems/Combat.luau"
local SWORD, DAGGER, HAMMER, SPEAR = "SwordHumanArming", "DaggerHuman", "HammerHumanWarhammer", "SpearHuman"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function near(actual: number, expected: number, message: string)
	if math.abs(actual - expected) > 1e-6 then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function registryDefs(s: any): { [string]: any }
	local byId: { [string]: any } = {}
	for _, def in ipairs((s.adapter.toItemDefs(s.catalog.Items))) do
		byId[def.id] = def
	end
	return byId
end

local function model(position: any, toolOf: () -> any): any
	local hum = { Health = 100 }
	local root = { Position = position }
	return {
		PrimaryPart = root,
		GetAttribute = function(): any
			return nil
		end,
		SetAttribute = function() end,
		FindFirstChildOfClass = function(_: any, class: string): any
			return if class == "Humanoid" then hum elseif class == "Tool" then toolOf() else nil
		end,
		FindFirstChild = function(_: any, name: string): any
			return if name == "HumanoidRootPart" then root else nil
		end,
	}
end

-- The real Combat with the registry defs of the real ItemData and one player at the origin.
local function newArena(s: any): any
	local rec = s.newCombat(registryDefs(s))
	rec.module.start({ bow = false })
	local held: any = nil
	local function toolOf(): any
		return held
	end
	local arena: any = { rec = rec }
	local player = { Name = "Tester", Character = model(s.Vector3.new(0, 3, 0), toolOf) }
	arena.player = player
	function arena.hold(itemId: string)
		held = {
			Name = "Tool",
			GetAttribute = function(_: any, key: string): any
				return if key == "_ItemId" then itemId else nil
			end,
		}
	end
	function arena.mobAt(distance: number)
		rec.mobs = {
			model(s.Vector3.new(0, 3, -distance), function(): any
				return nil
			end),
		}
	end
	function arena.respawn()
		player.Character = model(s.Vector3.new(0, 3, 0), toolOf)
	end
	-- One CombatSwing at `at` seconds; true when the server accepted it (it answers every accepted swing).
	local start = rec.now
	function arena.swing(at: number, ...: any): boolean
		rec.now = start + at
		local before = #rec.fired
		rec.handlers.CombatSwing[1](player, ...)
		return #rec.fired > before
	end
	return arena
end

local cases: { Case } = {
	{
		name = "weaponstats reach and cooldown: design values pass, others are clamped or defaulted with a reason",
		run = function(s)
			local function reach(value: any, want: number, reason: string?)
				local got, why = s.stats.meleeReach({ weaponType = "sword", damage = 1, reach = value })
				eq(got, want, "reach of " .. tostring(value))
				eq(why, reason, "reach reason of " .. tostring(value))
			end
			local function cooldown(value: any, want: number, reason: string?)
				local got, why = s.stats.meleeCooldown({ weaponType = "sword", damage = 1, cooldown = value })
				eq(got, want, "cooldown of " .. tostring(value))
				eq(why, reason, "cooldown reason of " .. tostring(value))
			end
			for _, value in ipairs({ 3, 7, 9, 9.5, 11, 12 }) do
				reach(value, value, nil)
			end
			reach(2.9, 3, "min")
			reach(-5, 3, "min")
			reach(12.1, 12, "max")
			for _, value in ipairs({ 0.35, 0.45, 0.6, 0.7, 0.85, 0.95, 1.2 }) do
				cooldown(value, value, nil)
			end
			cooldown(0, 0.35, "min")
			cooldown(1.21, 1.2, "max")
			for _, junk in ipairs({ 0 / 0, math.huge, -math.huge, "9", true, {} } :: { any }) do
				reach(junk, 9, "default")
				cooldown(junk, 0.6, "default")
			end
			reach(nil, 9, "default")
			cooldown(nil, 0.6, "default")
			eq(s.stats.DEFAULT_REACH, s.adapter.MELEE_RANGE, "same default reach as the adapter")
			eq(s.stats.DEFAULT_COOLDOWN, s.adapter.MELEE_COOLDOWN, "same default cooldown as the adapter")
			eq(s.stats.DEFAULT_COOLDOWN, s.combo.DEFAULT_COOLDOWN, "same default cooldown as the client")
		end,
	},
	{
		name = "weaponstats class damage index is the design table 7.3; damage is a rounded integer of at least 1",
		run = function(s)
			local want = { dagger = 0.825, sword = 1, axe = 1.167, hammer = 1.583, spear = 1.275 }
			local count = 0
			for class, mult in pairs(s.stats.CLASS_DAMAGE) do
				eq(mult, (want :: any)[class], class)
				count += 1
			end
			eq(count, 5, "five classes")
			for _, class in ipairs(s.defs.TYPES) do
				check(s.stats.CLASS_DAMAGE[class] ~= nil, "no index for " .. class)
			end
			local function damage(class: string, base: number): number
				return s.stats.meleeDamage({ weaponType = class, damage = base })
			end
			eq(damage("dagger", 16), 13, "13.2")
			eq(damage("sword", 16), 16, "sword")
			eq(damage("axe", 16), 19, "18.7")
			eq(damage("hammer", 16), 25, "25.3")
			eq(damage("spear", 16), 20, "20.4")
			eq(damage("dagger", 0.1), 1, "at least 1")
			eq(damage("staff", 16), 16, "an unknown class counts as a sword")
		end,
	},
	{
		name = "weaponstats DPS: all 52 rows stay within 15 percent of a sword of the same quality",
		run = function(s)
			local defs = registryDefs(s)
			local low, high = math.huge, -math.huge
			local ratios: { [string]: number } = {}
			local rows = 0
			for _, row in ipairs(s.defs.rows) do
				rows += 1
				local def = defs[row.id]
				local ratio = (def.weaponDamage / def.weaponCooldown) / (row.damage / 0.6)
				check(math.abs(ratio - 1) <= 0.15, string.format("%s DPS ratio %.3f", row.id, ratio))
				ratios[row.id] = ratio
				low, high = math.min(low, ratio), math.max(high, ratio)
			end
			eq(rows, 52, "rows")
			near(low, 15 / 17, "lowest: -11.8 percent")
			near(ratios[SPEAR], low, "SpearHuman is the lowest")
			near(high, 8 / 7, "highest: +14.3 percent")
			local fourteen = 0
			for _, row in ipairs(s.defs.rows) do
				if row.weaponType == "dagger" and row.damage == 14 then
					fourteen += 1
					near(ratios[row.id], high, row.id .. " is the highest")
				end
			end
			check(fourteen > 0, "there are daggers with base damage 14")
		end,
	},
	{
		name = "weaponstats item fields: toItem, the registry def, the damage fallback and the roll range follow",
		run = function(s)
			local defs = registryDefs(s)
			local want: { [string]: { number } } = { -- Damage, weaponRange, weaponCooldown
				[SWORD] = { 16, 9, 0.6 },
				[DAGGER] = { 13, 7, 0.45 },
				AxeHumanHatchet = { 19, 9, 0.7 },
				[HAMMER] = { 25, 9.5, 0.95 },
				[SPEAR] = { 20, 11, 0.85 },
			}
			local api = s.instances.new({ itemRules = s.rules, rows = s.defs.rows })
			for id, values in pairs(want) do
				local item, def = s.catalog.Get(id), defs[id]
				eq(item.Damage, values[1], id .. " Damage (tooltip line)")
				eq(item.weaponRange, values[2], id .. " weaponRange")
				eq(item.weaponCooldown, values[3], id .. " weaponCooldown")
				eq(def.weaponDamage, values[1], id .. " registry damage")
				eq(def.weaponRange, values[2], id .. " registry range")
				eq(def.weaponCooldown, values[3], id .. " registry cooldown")
				local record = api.deriveRecord(s.defs.byId[id], item, 1, 7, 1)
				local low, high = s.instances.rollRange(values[1])
				check(record.damageRoll >= low and record.damageRoll <= high, id .. " roll")
				local tip = api.tooltip(record, item, s.defs.byId[id])
				check(tip.damageMin == low and tip.damageMax == high, id .. " tooltip range")

				-- Without a resolver the hit deals the definition damage: the class index is applied exactly once.
				local arena = newArena(s)
				arena.hold(id)
				arena.mobAt(4)
				check(arena.swing(0), id .. " swing")
				eq(arena.rec.damaged[1].damage, values[1], id .. " damage of the hit")
			end
			for _, row in ipairs(s.defs.rows) do
				check(s.catalog.Get(row.id).Damage % 1 == 0, row.id .. " integer damage")
			end
			-- No clamp hits a real row.
			for _, row in ipairs(s.defs.rows) do
				local _, reachReason = s.stats.meleeReach(row)
				local _, cooldownReason = s.stats.meleeCooldown(row)
				check(reachReason == nil and cooldownReason == nil, row.id .. " is clamped")
			end
		end,
	},
	{
		name = "weaponstats server cooldown: the weapon that swung sets the wait, a swap neither shortens nor lengthens it",
		run = function(s)
			local arena = newArena(s) -- no mob: every swing here misses and still consumes the cooldown
			local swing, hold = arena.swing, arena.hold
			hold("AxeHumanHatchet") -- 0.7
			check(swing(0), "axe")
			hold(DAGGER) -- 0.45
			check(not swing(0.5), "0.5 s after the axe: past the dagger cooldown, not past the axe's")
			check(not swing(0.69), "0.69 s")
			check(swing(0.71), "dagger after 0.7 s")
			hold(HAMMER) -- 0.95
			check(not swing(1.15), "0.44 s after the dagger")
			check(
				swing(1.17),
				"0.46 s after the dagger: the hammer's own cooldown does not lengthen the wait"
			)
			hold(DAGGER)
			check(not swing(1.65), "hammer to dagger: 0.48 s")
			check(not swing(2.1), "hammer to dagger: 0.93 s")
			check(swing(2.13), "hammer to dagger: 0.96 s")
			hold("IronSword") -- hand-made: 0.6
			check(swing(2.59), "0.46 s after the dagger")
			hold(DAGGER)
			check(not swing(3.18), "0.59 s after the sword")
			check(swing(3.2), "0.61 s after the sword")
			eq(#arena.rec.damaged, 0, "none of them hit")

			-- Refused swings do not move the wait; a respawn keeps it, leaving clears it.
			hold(HAMMER)
			check(swing(10), "hammer")
			for i = 1, 9 do
				check(not swing(10 + i / 10), "spam " .. i)
			end
			arena.respawn()
			check(not swing(10.94), "the wait survives a respawn")
			check(swing(10.96), "spam did not lengthen it")
			arena.rec.playerRemoving:Fire(arena.player)
			check(swing(11), "leaving clears the wait")
		end,
	},
	{
		name = "weaponstats server reach: per weapon, and the client cannot send its own",
		run = function(s)
			local function hits(itemId: string, distance: number, ...: any): boolean
				local arena = newArena(s)
				arena.hold(itemId)
				arena.mobAt(distance)
				check(arena.swing(0, ...), itemId .. " swing accepted")
				return #arena.rec.damaged == 1
			end
			check(hits(HAMMER, 9.5), "hammer at 9.5")
			check(not hits(HAMMER, 9.6), "hammer beyond 9.5")
			check(hits(DAGGER, 7), "dagger at 7")
			check(not hits(DAGGER, 7.5), "dagger at 7.5")
			check(hits(SPEAR, 11), "spear at 11")
			check(not hits(SPEAR, 11.1), "spear beyond 11")
			check(hits("IronSword", 9) and not hits("IronSword", 9.5), "hand-made tools keep 9")
			-- Extra arguments of a manipulated client change nothing.
			local junk = { weaponRange = 100, weaponDamage = 9999, weaponCooldown = 0 }
			check(not hits(DAGGER, 7.5, junk, 9999, 100), "reach sent by the client")
			local arena = newArena(s)
			arena.hold(DAGGER)
			arena.mobAt(5)
			check(arena.swing(0, 9999, junk), "swing")
			eq(arena.rec.damaged[1].damage, 13, "damage sent by the client")
			check(not arena.swing(0.2, 9999, junk), "cooldown sent by the client")
			local source = s.read(COMBAT)
			check(
				string.find(
					source,
					'Remotes.event("CombatSwing").OnServerEvent:Connect(function(player)\n\t\tonMeleeSwing(player)',
					1,
					true
				),
				"CombatSwing takes only the player"
			)
			check(string.find(source, "local function onMeleeSwing(player: Player)", 1, true), "signature")
		end,
	},
	{
		name = "weaponstats client gate: all 52 rows keep the full safety margin and their animations unscaled",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				local item = s.catalog.Get(row.id)
				local kind = s.animations.typeFor(item.weaponType, row.id, item.twoHanded)
				local config = s.animations.getConfig(kind, item.weaponCooldown)
				eq(config.cooldown, row.cooldown, row.id .. " config cooldown")
				local state = s.combo.newState()
				local count = #config.steps
				local decision = s.combo.request(state, kind, config, 50)
				for i = 1, 2 * count do -- the fastest possible clicking, every step after every other one
					local step, start = decision.step, decision.swingAt
					local ready = s.combo.nextReadyAt(state)
					near(ready - decision.sendAt, row.cooldown + 0.05, row.id .. " margin")
					local nextStep = config.steps[step % count + 1]
					local at = ready - nextStep.hitDelay
					check(
						s.combo.request(state, kind, config, at - 0.001).kind ~= "accept",
						row.id .. " early"
					)
					decision = s.combo.request(state, kind, config, at)
					eq(decision.kind, "accept", row.id .. " accepted when ready")
					eq(decision.step, step % count + 1, row.id .. " combo step " .. i)
					local played = config.steps[step]
					check(played.duration <= row.cooldown, row.id .. " animation longer than the cooldown")
					check(decision.swingAt - start >= played.duration, row.id .. " animation cut off")
					eq(s.combo.playbackSpeed(played.duration, played, config), 1, row.id .. " playback")
				end
			end
			-- Hammer: from ready (1.0 s after the last swing) to the combo restart (1.3 s).
			local item = s.catalog.Get(HAMMER)
			local config = s.animations.getConfig("hammer", item.weaponCooldown)
			near(config.resetAfter - (item.weaponCooldown + 0.05), 0.3, "hammer combo window")
		end,
	},
	{
		name = "weaponstats client gate: readyAt is fixed at the send, so a swap sends neither early nor late",
		run = function(s)
			local arena = newArena(s)
			local state = s.combo.newState()
			local function configOf(itemId: string): (any, string)
				local item = s.catalog.Get(itemId)
				return s.animations.getConfig(item.weaponType, item.weaponCooldown), item.weaponType
			end
			-- Clicks every 10 ms until a swing starts; returns its send time and checks it against the real server.
			local now = 0
			local function sendWith(itemId: string): number
				local config, kind = configOf(itemId)
				while true do
					local decision = s.combo.request(state, kind, config, now)
					s.combo.cancel(state) -- the unequip of a swap drops a buffered click
					if decision.kind == "accept" then
						arena.hold(itemId)
						check(arena.swing(decision.sendAt), itemId .. " dropped by the server")
						return decision.sendAt
					end
					now += 0.01
				end
			end
			local order = { SWORD, DAGGER, HAMMER, DAGGER, HAMMER, "IronSword", SPEAR, DAGGER, DAGGER, SWORD }
			local last, lastId = nil, nil
			for _, itemId in ipairs(order) do
				local at = sendWith(itemId)
				if last then
					local gap = at - last - (s.catalog.Get(lastId).weaponCooldown or 0.6)
					check(
						gap >= 0.05 - 1e-6 and gap <= 0.0601,
						string.format("%s to %s: %.3f over the cooldown", tostring(lastId), itemId, gap)
					)
				end
				last, lastId = at, itemId
			end

			-- A tool without an animation records its send with the cooldown of the tool that sent.
			local other = s.combo.newState()
			s.combo.recordSend(other, 10, 0.95)
			near(s.combo.nextReadyAt(other), 11, "hammer send")
			s.combo.recordSend(other, 10.1, 0.45)
			near(s.combo.nextReadyAt(other), 11, "a later send of a faster weapon does not lower it")
			s.combo.recordSend(other, 11, nil)
			near(s.combo.nextReadyAt(other), 11.65, "default")
		end,
	},
	{
		name = "weaponstats travelling records from before the change: a roll outside the new range is dropped and rerolled",
		run = function(s)
			local api = s.instances.new({ itemRules = s.rules, rows = s.defs.rows })
			local player, inv = {}, {} :: { [string]: number }
			local store = api.newStore(12345, s.catalog.Get, {
				projection = function()
					return table.clone(inv)
				end,
				userId = function()
					return 7
				end,
			})
			local function old(damageRoll: number): any
				return { rarity = "Epic", damageRoll = damageRoll, durability = 5 }
			end
			-- Old ranges for base damage 16: 14 to 18 for every class.
			store.importStash(player, {
				[HAMMER] = { old(14), old(18) }, -- now 21 to 29
				[SPEAR] = { old(16), old(17) }, -- now 17 to 23
				[SWORD] = { old(14), old(18) }, -- unchanged
			})
			eq(#store.stashFor(player, HAMMER), 0, "hammer records dropped")
			eq(#store.stashFor(player, SPEAR), 1, "the spear roll that still fits is kept")
			eq(#store.stashFor(player, SWORD), 2, "swords unchanged")
			store.stashGrant(player, HAMMER, 1, function()
				inv[HAMMER] = 1
			end)
			local records = store.recordsFor(player, HAMMER)
			eq(#records, 1, "the unit has a new record")
			local low, high = s.instances.rollRange(s.catalog.Get(HAMMER).Damage)
			check(low == 21 and high == 29, "new range")
			check(records[1].damageRoll >= low and records[1].damageRoll <= high, "new roll")
			eq(records[1].condition.durability, records[1].condition.maxDurability, "as new")
			-- Without a def validate falls back to row.damage, the base without the class index.
			check(api.validate(records[1], s.catalog.Get(HAMMER)), "valid with the definition")
			check(not api.validate(records[1]), "not valid against the plain row damage")
		end,
	},
}

return cases
