--!strict
-- The three-hit sword combo, Studio-only prototype (docs/DIRECTIONAL-MELEE.md, Combo): the pure ComboRules, the REAL vendor
-- Combat with a fake clock, the real enemy mind in EnemyWorld, the real pieces of vendor Mobs and of the creature
-- animation, and the real client scripts in the fake client world. The Energy through Movement and the Port:
-- MovementBehaviourCases and PortMovementCases; the push hook: KnockbackRulesCases. Nothing here ran in Studio.
-- Subject: { combo, rules, moves, knockback, world, newCombat, newArcher, client, looks, selector, Vector3, read, piece }.
type Case = { name: string, run: (any) -> () }

local clientKit = (require("./BowClientCases") :: any).kit

local SWORD, AXE = "TestSword", "TestAxe"
local COST = 15 -- what the faked canPay/pay hooks take, so that asking and paying are seen
local ATTRIBUTE = "EldoriaCombo"
local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"
local CREATURES = "src/client/EldoriaCreatureAnim.client.luau"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function near(actual: any, expected: number, label: string)
	if type(actual) ~= "number" or math.abs(actual - expected) > 1e-6 then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

-- From the first `from` to the next `to`, both included.
local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	assert(first, "missing: " .. from)
	local _, last = string.find(text, to, first, true)
	assert(last, "missing end of: " .. from)
	return string.sub(text, first, last)
end

local function newVictim(rec: any, position: any, size: any?): any
	local hum: any = { Health = 1000 }
	function hum.TakeDamage(self: any, damage: number)
		self.Health -= damage
	end
	return {
		hum = hum,
		PrimaryPart = rec.newRoot(position, size),
		FindFirstChildOfClass = function(_: any, class: string): any
			return if class == "Humanoid" then hum else nil
		end,
	}
end

-- A started Combat; the player holds SWORD at (0, 3, 0), looks along -Z and has 100 Energy; one mob 5 studs in front.
-- A normal swing does 100 damage. t.log = order of the Energy question, the gate and the payment.
local function setup(s: any, withoutCombo: boolean?): any
	local rec = s.newCombat({
		[SWORD] = {
			id = SWORD,
			weaponKind = "melee",
			weaponDamage = 100,
			weaponCooldown = 0.5,
			weaponRange = 8,
		},
		[AXE] = { id = AXE, weaponKind = "melee", weaponDamage = 7, weaponCooldown = 0.5, weaponRange = 8 },
	})
	local archer = s.newArcher()
	local t: any = {
		rec = rec,
		archer = archer,
		player = archer.player,
		energy = 100,
		allow = true,
		identity = "weapon1:a",
		log = {},
		mob = newVictim(rec, s.Vector3.new(0, 3, -5)),
	}
	rec.mobs = { t.mob }
	rec.start({
		directional = {
			rules = s.rules,
			isDirectional = function(itemId: any): boolean
				return itemId == SWORD
			end,
			identity = function(): any
				return t.identity
			end,
			combo = if withoutCombo
				then nil
				else {
					rules = s.combo,
					canPay = function(player: any): boolean
						expect(player == t.player, "the own Energy")
						table.insert(t.log, "ask")
						return t.energy >= COST
					end,
					pay = function(): boolean
						table.insert(t.log, "pay")
						t.energy -= COST
						return true
					end,
				},
		},
	})
	rec.module.setAttackGate(function(): boolean
		table.insert(t.log, "gate")
		return t.allow
	end)
	t.tool = archer.hold(SWORD)
	function t.fire(name: string, ...: any)
		for _, handler in ipairs(rec.handlers[name] or {}) do
			handler(t.player, ...)
		end
	end
	function t.press(...: any)
		t.fire("ComboIntent", ...)
	end
	function t.shown(): any
		return s.combo.unpack(t.player.Character:GetAttribute(ATTRIBUTE))
	end
	function t.step(): number?
		local shown = t.shown()
		return shown and shown.step
	end
	function t.take(): string
		local text = table.concat(t.log, " ")
		table.clear(t.log)
		return text
	end
	-- Advances in small steps, so each timer runs close to its own time.
	function t.run(seconds: number)
		for _ = 1, math.round(seconds / 0.01) do
			rec.advance(0.01)
		end
	end
	return t
end

-- The victim of `setup` as another player, with friendly fire.
local function asPlayer(t: any): any
	local other = { Name = "Other", Character = t.mob }
	t.rec.mobs = {}
	t.rec.players = { t.player, other }
	t.rec.playerOf[t.mob] = other
	t.rec.friendlyFire = true
	return other
end

-- The real client scripts with the own character holding `itemId`.
local function client(s: any, itemId: string, off: boolean?): (any, any, any)
	local world = clientKit.newWorld(s.client)
	world.addRemotes({ "CombatSwing", "CombatResult" })
	if not off then
		world.addRemotes({ "MeleeIntent", "ComboIntent" })
	end
	world.loadScript("ShieldWatch", "src/client/ShieldWatch.luau")
	world.loadScript("MeleeAnimator", "src/client/MeleeAnimator.luau")
	-- What only the lunge needs of the engine.
	world.environment.Enum = {
		ActuatorRelativeTo = { World = "World" },
		VelocityConstraintMode = { Plane = "Plane" },
	}
	world.run("src/client/EldoriaCombo.client.luau")
	world.environment.Enum = s.client.roblox.Enum
	world.run("src/client/EldoriaCombat.client.luau")
	local character = world.spawn(world.player)
	local root = character:FindFirstChild("HumanoidRootPart")
	root.CFrame = { LookVector = s.Vector3.new(0, -0.6, -0.8) }
	root.AssemblyMass = 10
	world.instance("Attachment", "RootAttachment").Parent = root
	local tool = world.newTool(itemId)
	tool.Parent = character
	world.frame()
	function world.names(): string
		local names = {}
		for _, call in ipairs(world.sent) do
			table.insert(names, call.name)
			eq(call.args.n, 0, call.name .. " arguments")
		end
		world.sent = {}
		return table.concat(names, " ")
	end
	function world.lunge(): any
		return root:FindFirstChild("EldoriaComboLunge")
	end
	function world.show(sequence: number, step: number, late: number?)
		local now = world.workspace.GetServerTimeNow()
		character:SetAttribute(ATTRIBUTE, s.combo.pack(sequence, step, now - (late or 0)))
	end
	return world, character, tool
end

local cases: { Case } = {
	{
		name = "Combo rules: three blows in order, damage of one heavy blow, held until just after the next one",
		run = function(s)
			local C = s.combo
			eq(C.count(), 3, "blows")
			local total, last = 0, 0
			for step = 1, 3 do
				expect(C.HITS[step] > last, "in order")
				last = C.HITS[step]
				expect(s.rules.isDirection(C.DIRECTIONS[step]), "an attack direction")
				total += C.DAMAGE[step]
				near(C.waitFor(step, 0.1), C.HITS[step] - 0.1, "wait")
				eq(C.waitFor(step, 9), 0, "late")
				eq(C.tierOf(step), if step == 3 then "heavy" else nil, "tier")
				eq(C.isLast(step), step == 3, "last")
				if step < 3 then
					local gap = C.HITS[step + 1] - C.HITS[step]
					expect(C.holdSeconds(step) > gap and C.holdSeconds(step) < gap + 0.3, "just after")
				end
			end
			eq(table.concat(C.DIRECTIONS, " "), "right left middle", "directions")
			near(total, s.moves.byId.heavy.damage, "one heavy blow")
			expect(C.holdSeconds(3) > s.knockback.SHOVE_SECONDS, "longer than the push")
			eq(C.damageOf(1, 100), 40, "share")
			eq(C.damageOf(1, 1), 1, "never nothing")
			expect(C.COOLDOWN > last, "cooldown")
		end,
	},
	{
		name = "Combo rules: the attribute round-trips, junk is refused, a stale step gives no lunge",
		run = function(s)
			local C = s.combo
			local packed = C.unpack(C.pack(7, 2, 1700000000.125))
			expect(packed.sequence == 7 and packed.step == 2, "numbers")
			near(packed.stamp, 1700000000.125, "stamp")
			expect(C.isActive(C.pack(1, 1, 5)) and not C.isActive(C.pack(1, 0, 5)), "active")
			for _, bad in
				ipairs(
					{ "", "1|4|5", "1|2", "1|2|x", "-1|2|5", "1|2|5|6", 5, {}, string.rep("1", 60) } :: { any }
				)
			do
				eq(C.unpack(bad), nil, tostring(bad))
				eq(C.isActive(bad), false, tostring(bad))
			end
			eq(C.unpack(nil), nil, "nil")
			for _, bad in ipairs({
				{ -1, 1, 1 },
				{ 1.5, 1, 1 },
				{ 1, 4, 1 },
				{ 1, -1, 1 },
				{ 1, 1, 0 / 0 },
				{ 1, 1, math.huge },
			}) do
				eq(C.pack(bad[1], bad[2], bad[3]), nil, "pack")
			end
			for step = 1, 3 do
				near(
					C.lungeSpeed({ sequence = 1, step = step, stamp = 10 }, 10.1) * C.LUNGE_SECONDS,
					C.LUNGE_STUDS[step],
					"studs"
				)
			end
			eq(C.lungeSpeed({ sequence = 1, step = 0, stamp = 10 }, 10), nil, "ended")
			eq(C.lungeSpeed({ sequence = 1, step = 1, stamp = 10 }, 10.6), nil, "too late")
			eq(C.lungeSpeed(nil, 10), nil, "nothing")
		end,
	},
	{
		name = "Combo: without the option there is no remote and a sword swings as before; a malformed option raises",
		run = function(s)
			local t = setup(s, true)
			eq(table.find(t.rec.created, "ComboIntent"), nil, "no remote")
			expect(table.find(t.rec.created, "MeleeIntent"), "the swing stays")
			t.fire("MeleeIntent")
			t.run(0.62)
			eq(#t.rec.damaged, 1, "swing")
			eq(t.rec.damaged[1].damage, 100, "full damage")
			eq(#t.rec.interrupts, 0, "an ordinary swing interrupts nobody")
			eq(t.rec.hooks[1].ctx.comboStep, nil, "no step")
			local off = s.newCombat({})
			off.start({})
			eq(table.find(off.created, "ComboIntent"), nil, "prototype off")
			for _, bad in ipairs({ true, {}, { rules = s.combo } } :: { any }) do
				local given = { rules = s.rules, isDirectional = print, identity = print, combo = bad }
				expect(not pcall(s.newCombat({}).start, { directional = given }), "malformed")
			end
		end,
	},
	{
		name = "Combo: three blows at their times, a share of the damage each, published step by step, Energy once",
		run = function(s)
			local C = s.combo
			local t = setup(s)
			t.press("left", 5) -- whatever is sent along is ignored
			eq(t.take(), "ask gate pay", "Energy is checked before the gate and spent after it")
			eq(C.ENERGY, 0, "free in the prototype; the hook still asks and pays once")
			eq(t.energy, 100 - COST, "Energy")
			eq(t.step(), 1, "first step at once")
			near(t.shown().stamp, t.rec.now + 5000, "server time")
			local started = t.rec.now
			for step = 1, 3 do
				t.run(started + C.HITS[step] - 0.02 - t.rec.now)
				eq(#t.rec.damaged, step - 1, "not yet: " .. step)
				eq(t.step(), step, "on its way")
				t.run(0.04)
				eq(#t.rec.damaged, step, "blow " .. step)
				eq(t.rec.damaged[step].damage, C.damageOf(step, 100), "damage " .. step)
				local held = t.rec.interrupts[step]
				expect(
					held.model == t.mob and held.damagedBefore == step - 1,
					"interrupted before the damage"
				)
				near(held.seconds, C.holdSeconds(step), "held")
				local ctx = t.rec.hooks[step].ctx
				expect(ctx.comboStep == step and ctx.comboLast == (step == 3), "the hook knows the step")
			end
			eq(t.step(), 0, "ended")
			eq(t.shown().sequence, 1, "sequence")
			eq(t.energy, 100 - COST, "Energy once")
			eq(t.tool.Unequipped.count(), 0, "listeners gone")
			eq(#t.rec.timers, 0, "timers gone")
			t.run(3)
			eq(#t.rec.damaged, 3, "never more")
		end,
	},
	{
		name = "Combo: every refusal costs nothing; without Energy the gate is not even asked",
		run = function(s)
			local C = s.combo
			local t = setup(s)
			local function refused(label: string, log: string)
				t.take()
				t.rec.advance(C.ATTEMPT_INTERVAL + 0.01)
				t.press()
				eq(t.take(), log, label)
				eq(t.shown(), nil, label .. ": nothing published")
				eq(t.energy >= 100 or t.energy == COST - 1, true, label .. ": Energy")
			end
			t.energy = COST - 1
			refused("Energy", "ask")
			t.energy = 100
			t.allow = false
			refused("gate", "ask gate")
			t.allow = true
			t.identity = nil
			refused("not worn", "")
			t.identity = "weapon1:a"
			t.archer.hold(AXE)
			refused("axe", "")
			t.archer.hold(nil)
			refused("empty hand", "")
			t.archer.holdTool(t.tool)
			t.player.Character.humanoid.Health = 0
			refused("dead", "")
			t.player.Character.humanoid.Health = 100
			t.fire("MeleeIntent")
			refused("swing on its way", "")
			t.rec.module.cancelSwing(t.player)
			refused("swing time", "")
			t.rec.advance(2)
			t.press()
			eq(t.step(), 1, "no refusal started the cooldown")
		end,
	},
	{
		name = "Combo: requests are rate limited, also refused ones",
		run = function(s)
			local t = setup(s)
			t.energy = 0
			for _ = 1, 20 do
				t.press()
			end
			eq(t.take(), "ask", "one look")
			t.energy = 100
			t.press()
			eq(t.shown(), nil, "still waiting")
			t.rec.advance(s.combo.ATTEMPT_INTERVAL + 0.01)
			t.press()
			eq(t.step(), 1, "then")
		end,
	},
	{
		name = "Combo: 10 s from the start to the next one, also after a cancel and a respawn; leaving forgets it",
		run = function(s)
			local C = s.combo
			local t = setup(s)
			t.press()
			t.run(0.1)
			t.rec.module.cancelSwing(t.player)
			t.archer.respawn()
			t.archer.holdTool(t.tool)
			t.rec.advance(C.COOLDOWN - 0.2)
			t.press()
			eq(t.shown(), nil, "9.9 s")
			t.rec.advance(0.3)
			t.press()
			eq(t.step(), 1, "10.2 s")
			eq(t.shown().sequence, 2, "the sequence goes on")
			t.rec.playerRemoving:Fire(t.player)
			eq(#t.rec.timers, 0, "left")
			t.press()
			eq(t.shown().sequence, 1, "a new visit")
		end,
	},
	{
		name = "Combo: it does not count in the attack cycle; after a full one the pause is over, after a short one it goes on",
		run = function(s)
			local ready = s.rules.nextSwingTime(0, 0.5)
			for _, row in ipairs({ { 1.62, "right" }, { 0.1, "left" } } :: { { any } }) do
				local t = setup(s)
				local function swing(): string?
					t.fire("MeleeIntent")
					local packed = s.rules.unpack(t.player.Character:GetAttribute("EldoriaDirSwing"))
					return packed and packed.direction
				end
				eq(swing(), "right", "first")
				t.run(ready + 0.01)
				t.press()
				expect(t.step() == 1, "combo runs")
				t.run(row[1])
				t.rec.module.cancelSwing(t.player)
				t.run(ready + 0.01)
				eq(swing(), row[2], "after " .. row[1] .. " s of combo")
			end
		end,
	},
	{
		name = "Combo: no other attack while it runs; the normal swing time counts from its end, however it ends",
		run = function(s)
			local t = setup(s)
			local swing = s.rules.nextSwingTime(0, 0.5)
			local function swings(): boolean
				t.fire("MeleeIntent")
				local begun = t.player.Character:GetAttribute("EldoriaDirSwing") ~= nil
				t.rec.module.cancelSwing(t.player)
				return begun
			end
			t.press()
			for _ = 1, 15 do
				t.run(0.1)
				t.fire("MeleeIntent")
				eq(t.player.Character:GetAttribute("EldoriaDirSwing"), nil, "no swing meanwhile")
			end
			t.run(0.12)
			eq(t.step(), 0, "through")
			t.run(swing - 0.05)
			expect(not swings(), "just before")
			t.run(0.06)
			expect(swings(), "after the swing time")
			t.rec.advance(s.combo.COOLDOWN)
			t.press()
			t.run(0.1)
			t.rec.module.cancelSwing(t.player)
			t.archer.hold(AXE)
			local before = #t.rec.damaged
			t.run(swing - 0.05)
			t.fire("CombatSwing")
			eq(#t.rec.damaged, before, "the axe waits too")
			t.run(0.06)
			t.fire("CombatSwing")
			eq(#t.rec.damaged, before + 1, "not until the planned end of the combo")
		end,
	},
	{
		name = "Combo: block, dodge or stagger, death, weapon change, respawn and leaving end it after the first blow",
		run = function(s)
			local ways: { [string]: (any) -> () } = {
				block = function(t)
					t.rec.module.cancelSwing(t.player)
				end,
				dodge = function(t)
					t.rec.module.cancelDraw(t.player, "dodged")
				end,
				stagger = function(t)
					t.rec.module.cancelDraw(t.player, "staggered")
				end,
				death = function(t)
					t.archer.die()
				end,
				weapon = function(t)
					t.archer.hold(AXE)
				end,
				respawn = function(t)
					t.archer.respawn()
				end,
				leave = function(t)
					t.rec.playerRemoving:Fire(t.player)
				end,
			}
			for label, act in pairs(ways) do
				local t = setup(s)
				local character = t.player.Character
				t.press()
				t.run(0.5)
				eq(#t.rec.damaged, 1, label .. ": first blow")
				act(t)
				eq(
					s.combo.unpack(character:GetAttribute(ATTRIBUTE)).step,
					0,
					label .. ": ended for the clients"
				)
				eq(t.tool.Unequipped.count(), 0, label .. ": listeners")
				eq(#t.rec.timers, 0, label .. ": timers")
				t.run(2)
				eq(#t.rec.damaged, 1, label .. ": no further blow")
			end
		end,
	},
	{
		name = "Combo: every blow checks character, life, Tool, worn piece and gate without any signal",
		run = function(s)
			local changes: { [string]: (any) -> () } = {
				character = function(t)
					t.archer.respawn(true).tool = t.tool
				end,
				life = function(t)
					t.archer.die(true)
				end,
				tool = function(t)
					t.archer.hold(SWORD, true)
				end,
				identity = function(t)
					t.identity = "weapon1:b"
				end,
				gate = function(t)
					t.allow = false
				end,
			}
			for label, change in pairs(changes) do
				local t = setup(s)
				local character = t.player.Character
				t.press()
				t.run(0.5)
				change(t)
				t.run(2)
				eq(#t.rec.damaged, 1, label)
				eq(s.combo.unpack(character:GetAttribute(ATTRIBUTE)).step, 0, label .. ": ended")
			end
		end,
	},
	{
		name = "Combo: the first target stays the target, with 2 studs grace; out of reach or behind is only a miss",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local other = newVictim(t.rec, V.new(0, 3, -7))
			t.rec.mobs = { t.mob, other }
			t.press()
			t.run(0.4)
			other.PrimaryPart.Position = V.new(0, 3, -2) -- nearer now
			t.mob.PrimaryPart.Position = V.new(0, 3, -9.9) -- the sword reaches 8
			t.run(0.5)
			eq(#t.rec.damaged, 2, "grace")
			eq(t.rec.damaged[2].model, t.mob, "the same one")
			t.mob.PrimaryPart.Position = V.new(0, 3, -10.1)
			t.run(1)
			eq(#t.rec.damaged, 2, "too far")
			eq(t.rec.fired[#t.rec.fired].payload.hit, false, "miss reported")

			local turned = setup(s)
			turned.press()
			turned.run(0.4)
			turned.mob.PrimaryPart.Position = V.new(0, 3, 4)
			turned.run(0.5)
			eq(#turned.rec.damaged, 1, "behind")
			eq(turned.step(), 3, "goes on")
			turned.mob.PrimaryPart.Position = V.new(0, 3, -4)
			turned.run(0.8)
			eq(#turned.rec.damaged, 2, "the last blow")

			-- The nearest point of the box counts here too: the centre is 72 degrees to the side.
			local wide = setup(s)
			wide.rec.mobs = { newVictim(wide.rec, V.new(3, 3, -1), V.new(5, 2, 1)) }
			wide.press()
			wide.run(0.4)
			eq(#wide.rec.damaged, 1, "a wide body reaches into the arc")

			local late = setup(s)
			late.mob.PrimaryPart.Position = V.new(0, 3, -9)
			late.press()
			late.run(0.4)
			eq(#late.rec.damaged, 0, "no grace before anybody was hit")
			late.mob.PrimaryPart.Position = V.new(0, 3, -7)
			late.run(0.5)
			eq(#late.rec.damaged, 1, "the first hit may be the second blow")
		end,
	},
	{
		name = "Combo: it ends when its target dies, by the blow itself or by somebody else",
		run = function(s)
			local t = setup(s)
			t.rec.mobs = { t.mob, newVictim(t.rec, s.Vector3.new(0, 3, -6)) }
			t.rec.onHook = function(name: string)
				if name == "combat:hit" then
					t.mob.hum.Health = 0
				end
			end
			t.press()
			t.run(0.4)
			expect(#t.rec.damaged == 1 and t.step() == 0, "by the blow: at once")
			t.run(2)
			eq(#t.rec.damaged, 1, "nobody else is hit")
			local other = setup(s)
			other.press()
			other.run(0.4)
			other.mob.hum.Health = 0
			other.run(0.5)
			expect(#other.rec.damaged == 1 and other.step() == 0, "by somebody else")
		end,
	},
	{
		name = "Combo: a player gets each blow with its direction, only the last one is heavy; a guard stops blow by blow",
		run = function(s)
			local t = setup(s)
			local victim = asPlayer(t)
			t.rec.onIncoming = function(
				_: any,
				damage: number,
				_: any,
				_: any,
				direction: any
			): (number, string?)
				if direction == "right" then
					return 0, "blocked"
				end
				return damage, "hit"
			end
			t.press()
			t.run(1.7)
			eq(#t.rec.incoming, 3, "a blocked blow does not end it")
			for step, hit in ipairs(t.rec.incoming) do
				expect(hit.victim == victim and hit.source == "melee" and hit.from ~= nil, "hook")
				eq(hit.direction, s.combo.DIRECTIONS[step], "direction " .. step)
				eq(hit.tier, if step == 3 then "heavy" else nil, "tier " .. step)
				eq(hit.attacker, nil, "attacker is for mobs")
			end
			eq(t.mob.hum.Health, 1000 - s.combo.damageOf(2, 100) - s.combo.damageOf(3, 100), "damage")
			eq(#t.rec.interrupts, 0, "only mobs are held")
			eq(t.rec.fired[1].payload.outcome, "blocked", "the attacker learns it")
		end,
	},
	{
		name = "Combo: a raising hook or message leaves no combo open",
		run = function(s)
			local t = setup(s)
			t.rec.onHook = function()
				error("hook")
			end
			t.press()
			t.run(0.4)
			eq(t.step(), 0, "ended")
			eq(#t.rec.timers, 0, "no timer")
			local told = setup(s)
			told.rec.raiseOn = "CombatResult"
			told.press()
			told.run(1.7)
			eq(#told.rec.damaged, 3, "a failed message loses no blow")
		end,
	},
	{
		name = "Combo interrupt: the mind drops a begun blow at once, stands until the hold ends and then fights on",
		run = function(s)
			local caught = 0
			for seed = 1, 6 do
				local world = s.world({ seed = seed })
				local body = world.enemy("Bandit", 0, 0, {
					post = { x = 0, y = 0, z = 0, radius = 200, duty = "wander", loop = true },
				})
				world.player(6, 0)
				local heldUntil, blowsThen, x = nil :: number?, 0, 0
				world.run(30, function()
					if heldUntil == nil and body.striking then
						expect(world.brain.interrupt(body, 0.9) == true, "interrupted")
						body.striking = nil -- Mobs.interrupt
						expect(not body.agent.committed and body.agent.plan == nil, "no plan at once")
						expect(body.goal == nil, "stands at once")
						heldUntil, blowsThen, x = world.now + 0.9, #world.blows, body.x
						-- A shorter one does not end it.
						expect(world.brain.interrupt(body, 0.1) == true, "again")
						expect(
							world.brain.push(body, { x = 6, y = 0, z = 0 }, 1) == true,
							"can be pushed now"
						)
						x = body.x
					elseif heldUntil and world.now < heldUntil - 1e-6 then
						eq(#world.blows, blowsThen, "no blow while held")
						expect(math.abs(body.x - x) <= 1 + 1e-6, "only the push moves it")
					end
				end)
				if heldUntil then
					caught += 1
					expect(#world.blows > blowsThen, "fights on")
				end
			end
			expect(caught >= 4, "interrupted fights: " .. caught)
		end,
	},
	{
		name = "Combo interrupt: never a boss, unknown body or junk; a forced push ignores the immunity, not the boss",
		run = function(s)
			local world = s.world()
			local post = { x = 0, y = 0, z = 0, radius = 90, duty = "sentry" }
			local bandit = world.enemy("Bandit", 0, 0, { post = post })
			local boss = world.enemy("Bandit", 30, 0, { post = post, boss = "Bandit Captain" })
			expect(boss.agent.personality.boss, "a boss")
			local from = { x = 4, y = 0, z = 0 }
			expect(not world.brain.interrupt(boss, 1), "boss")
			expect(not world.brain.push(boss, from, 3, true), "boss, forced")
			expect(not world.brain.interrupt({}, 1), "unknown")
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, "1" } :: { any }) do
				expect(not world.brain.interrupt(bandit, bad), "junk " .. tostring(bad))
			end
			expect(world.brain.push(bandit, from, 2), "first push")
			world.run(0.4)
			expect(not world.brain.push(bandit, from, 2), "immune")
			expect(not world.brain.push(bandit, from, 2, 1 :: any), "only true forces")
			expect(world.brain.push(bandit, from, 2, true), "forced")
			expect(not world.brain.push(bandit, from, 0.5, true), "still too short")
		end,
	},
	{
		name = "Combo interrupt in Mobs: the wind-up never lands, its attributes go, the cancel comes last, AttackStamp stays",
		run = function(s)
			local source = s.read(MOBS)
			local answer: any, log, asked = true, {}, 0
			local model: any = {}
			function model.SetAttribute(_: any, name: string, value: any)
				table.insert(log, name .. "=" .. tostring(value))
			end
			local state: any = {
				winding = true,
				windToken = 4,
				faction = "hostile",
				humanoid = { Health = 10 },
				dead = false,
			}
			local module = s.piece(
				slice(source, "local function cancelWindup(", "\nend\n")
					.. slice(source, "function Mobs.interrupt(", "\nend\n")
					.. "return Mobs",
				{
					Mobs = {},
					activeMobs = { [model] = state },
					think = function(what: string, body: any, seconds: any): any
						expect(what == "interrupt" and body == model and seconds == 0.7, "the brain is asked")
						asked += 1
						return answer
					end,
					Workspace = {
						GetServerTimeNow = function(): number
							return 7
						end,
					},
				}
			)
			for _, no in ipairs({ false, "nil" } :: { any }) do
				answer = no
				expect(module.interrupt(model, 0.7) == false, "refused, as for a boss")
				expect(#log == 0 and state.winding and state.windToken == 4, "the blow goes on")
			end
			answer = true
			expect(module.interrupt(model, 0.7) == true, "interrupted")
			expect(not state.winding and state.windToken == 5, "the delayed blow is stale")
			eq(
				table.concat(log, " "),
				"AttackWindup=nil AttackMove=nil AttackDirection=nil AttackDirectionStamp=nil AttackCancelStamp=7",
				"attributes"
			)
			local before = asked
			for _, change in
				ipairs(
					{ { "faction", "passive" }, { "faction", "neutral" }, { "dead", true } :: { any } } :: { any }
				)
			do
				local old = state[change[1]]
				state[change[1]] = change[2]
				expect(module.interrupt(model, 0.7) == false, tostring(change[2]))
				state[change[1]] = old
			end
			state.humanoid.Health = 0
			expect(
				module.interrupt(model, 0.7) == false and module.interrupt({}, 0.7) == false,
				"dying, unknown"
			)
			eq(asked, before, "nobody asked")
		end,
	},
	{
		name = "Combo interrupt on the client: the creature animation and the clips drop the blow until the next stamp",
		run = function(s)
			local source = s.read(CREATURES)
			local latch = s.piece(
				slice(source, "local function keepShown(", "\nend\n")
					.. slice(source, "local function latchBlow(", "\nend\n")
					.. "return latchBlow",
				{ CreatureMoves = s.looks }
			)
			local attributes: any = { AttackStamp = 10, AttackWindup = 0.8, AttackMove = "heavy" }
			local state: any = {
				model = {
					GetAttribute = function(_: any, name: string): any
						return attributes[name]
					end,
				},
				stampSeen = -math.huge,
				cancelled = false,
				cue = { x = 3 },
				arm = { shoulder = 4 },
				pose = {},
				fromCue = {},
				fromArm = {},
				fromPose = {},
			}
			near(latch(state, 10.2), 0.2, "running")
			eq(state.move, "heavy", "move")
			attributes.AttackCancelStamp, attributes.AttackWindup, attributes.AttackMove = 10.3, nil, nil
			state.cue.x = 5
			local elapsed, share = latch(state, 10.3)
			expect(elapsed == nil and share == 0, "gone, fading from what was shown")
			expect(state.move == nil and state.windup == nil and state.fromCue.x == 5, "nothing left of it")
			elapsed, share = latch(state, 11)
			expect(elapsed == nil and share == 1, "faded")
			attributes.AttackStamp, attributes.AttackWindup, attributes.AttackMove = 12, 0.35, "quick"
			near(latch(state, 12.1), 0.1, "the next blow")
			expect(state.move == "quick" and not state.cancelled, "shown again")

			local clips = {
				MovementIdle = { duration = 1 },
				EnemyAttack = { duration = 1, markers = { Impact = 0.5 } },
				EnemyHit = { duration = 0.5 },
			}
			local S = s.selector
			local clip = S.newState()
			local function shown(now: number, health: number, stamp: number, cancel: number?): any
				return S.step(clip, clips, {
					now = now,
					dt = 0.01,
					speed = 0,
					scale = 1,
					health = health,
					attackStamp = stamp,
					attackWindup = 0.8,
					attackCancel = cancel,
				}).clip
			end
			eq(shown(10.1, 50, 10), "EnemyAttack", "attack")
			eq(shown(10.2, 40, 10, 10.2), "EnemyHit", "interrupted: the hit shows")
			eq(shown(11, 40, 10, 10.2), "MovementIdle", "and no attack after it")
			eq(shown(12.1, 40, 12, 10.2), "EnemyAttack", "the next blow")
		end,
	},
	{
		name = "Combo client: Z and square send the empty ComboIntent, only with a one-handed sword and the remote",
		run = function(s)
			local world, character, tool = client(s, "IronSword")
			world.controls.tap("Z")
			eq(world.names(), "ComboIntent", "Z")
			world.controls.prefer("Gamepad")
			world.controls.tap("ButtonX")
			eq(world.names(), "ComboIntent", "square")
			tool.Parent = nil
			world.controls.tap("Z")
			eq(world.names(), "", "empty hand")
			world.newTool("StoneAxe").Parent = character
			world.controls.tap("Z")
			eq(world.names(), "", "axe")
			local off = client(s, "IronSword", true)
			off.controls.tap("Z")
			eq(off.names(), "", "prototype off")
		end,
	},
	{
		name = "Combo client: a click neither sends nor swings during a combo; its end starts the swing time",
		run = function(s)
			local world, _, tool = client(s, "IronSword")
			local writes = #world.sounds
			world.show(1, 1)
			for step = 1, 3 do
				world.show(1, step)
				tool.Activated:Fire()
				for _ = 1, 40 do
					world.frame()
				end
			end
			expect(world.names() == "" and #world.sounds == writes, "nothing sent, no swing")
			world.show(1, 0)
			tool.Activated:Fire()
			world.frame(0.9)
			tool.Activated:Fire()
			eq(world.names(), "", "the swing time counts from the end")
			world.frame(0.2)
			tool.Activated:Fire()
			eq(world.names(), "MeleeIntent", "then")
		end,
	},
	{
		name = "Combo client: each step moves the own character a little forward, the end or a new life stops it",
		run = function(s)
			local C = s.combo
			local world, character = client(s, "IronSword")
			eq(world.lunge(), nil, "nothing at first")
			for step = 1, 3 do
				world.show(1, step)
				local lunge = world.lunge()
				expect(lunge and lunge.VelocityConstraintMode == "Plane", "step " .. step)
				near(lunge.PlaneVelocity.X, 0, "straight on")
				near(
					lunge.PlaneVelocity.Y,
					-C.LUNGE_STUDS[step] / C.LUNGE_SECONDS,
					"level, although it looks down"
				)
				world.frame(C.LUNGE_SECONDS + 0.01)
				eq(world.lunge(), nil, "over")
			end
			world.show(2, 1)
			world.show(2, 0)
			eq(world.lunge(), nil, "ended")
			world.show(3, 1, 0.6)
			eq(world.lunge(), nil, "seen too late")
			world.show(4, 1)
			world.show(4, 2)
			world.frame(0.1)
			expect(world.lunge() ~= nil, "one at a time")
			world.frame(0.11)
			eq(world.lunge(), nil, "gone")
			character:FindFirstChild("Humanoid").Health = 0
			world.show(5, 1)
			eq(world.lunge(), nil, "dead")
			local source = s.read("src/shared/SurvivorCore/systems/Combat.luau")
			expect(not string.find(source, "LinearVelocity", 1, true), "the server moves nobody")
		end,
	},
}

return cases
