--!strict
-- Directional melee prototype, slice 2 (docs/DIRECTIONAL-MELEE.md): MeleeIntent, wind-up, cancels and landing of the REAL
-- vendor systems/Combat.luau with the REAL DirectionalMeleeRules. The Port's classifier and worn identity are fakes here
-- (the real ones: PortMovementCases). Lune only: fake clock, characters and Tools; nothing here ran in Studio.
-- Subject: { newCombat, newArcher, rules = DirectionalMeleeRules, Vector3 }.
type Case = { name: string, run: (any) -> () }

local SWORD = "TestSword"
local SLOW = "TestSlowSword"
local AXE = "TestAxe"
local BOW = "TestBow"
local ATTRIBUTE = "EldoriaDirSwing"
local SEQ = "EldoriaSwingSeq"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function newVictim(rec: any, position: any, size: any?): any
	local hum: any = { Health = 100 }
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

-- A started Combat, a player holding SWORD at (0, 3, 0) looking along -Z and one mob 5 studs in front.
-- t.log = the order of gate, resolver and identity calls; t.allow / t.identity = the answers.
local function setup(s: any, options: any?): any
	local defs: { [string]: any } = {
		[SWORD] = {
			id = SWORD,
			weaponKind = "melee",
			weaponDamage = 10,
			weaponCooldown = 0.5,
			weaponRange = 8,
		},
		[SLOW] = { id = SLOW, weaponKind = "melee", weaponDamage = 10, weaponCooldown = 2, weaponRange = 8 },
		[AXE] = { id = AXE, weaponKind = "melee", weaponDamage = 7, weaponCooldown = 0.5, weaponRange = 8 },
		[BOW] = { id = BOW, weaponKind = "bow", weaponDamage = 10, weaponDrawTime = 1, weaponAmmo = "" },
	}
	local rec = s.newCombat(defs)
	local archer = s.newArcher()
	local t: any = {
		rec = rec,
		archer = archer,
		player = archer.player,
		log = {},
		allow = true,
		identity = "weapon1:a",
		damage = 20,
		mob = newVictim(rec, s.Vector3.new(0, 3, -5)),
	}
	rec.mobs = { t.mob }
	rec.start(options or {
		bow = true,
		directional = {
			rules = s.rules,
			isDirectional = function(itemId: any): boolean
				return itemId == SWORD or itemId == SLOW
			end,
			identity = function(player: any, tool: any, _itemId: any): any
				expect(player == t.player and tool == t.player.Character.tool, "the held Tool")
				table.insert(t.log, "identity")
				if t.identity == "raise" then
					error("identity")
				end
				return t.identity
			end,
		},
	})
	rec.module.setAttackGate(function(player: any, action: string): boolean
		expect(player == t.player, "gate player")
		table.insert(t.log, "gate:" .. action)
		return t.allow
	end)
	rec.module.setWeaponResolver(function(): any
		table.insert(t.log, "resolve")
		return t.damage
	end)
	t.tool = archer.hold(SWORD)
	function t.fire(name: string, ...: any)
		for _, handler in ipairs(rec.handlers[name] or {}) do
			handler(t.player, ...)
		end
	end
	function t.intent(...: any)
		t.fire("MeleeIntent", ...)
	end
	-- One intent and the direction the server published for it, or nil when it was refused.
	function t.swing(...: any): string?
		local before = t.attribute()
		t.intent(...)
		local packed = s.rules.unpack(t.attribute())
		return if packed and t.attribute() ~= before then packed.direction else nil
	end
	function t.attribute(): any
		return t.player.Character:GetAttribute(ATTRIBUTE)
	end
	function t.take(): string
		local text = table.concat(t.log, " ")
		table.clear(t.log)
		return text
	end
	return t
end

local function expectNoSwing(t: any, label: string)
	eq(t.attribute(), nil, label .. ": attribute")
	eq(#t.rec.timers, 0, label .. ": timers")
	t.rec.advance(0.7)
	eq(#t.rec.damaged, 0, label .. ": damage")
end

local cases: { Case } = {
	{
		name = "Directional swing: off = no MeleeIntent, swords keep the legacy swing; a malformed option raises",
		run = function(s)
			local t = setup(s, {})
			eq(table.find(t.rec.created, "MeleeIntent"), nil, "no remote")
			t.fire("CombatSwing")
			eq(#t.rec.damaged, 1, "legacy swing lands at once")
			eq(t.player.Character:GetAttribute(SEQ), 1, "legacy counter")
			eq(t.attribute(), nil, "no directional attribute")
			eq(t.take(), "gate:swing resolve", "legacy order, no identity question")
			t.rec.module.cancelSwing(t.player)
			for _, bad in ipairs({ true, {}, { rules = s.rules } } :: { any }) do
				expect(not pcall(s.newCombat({}).start, { directional = bad }), "malformed option")
			end
		end,
	},
	{
		name = "Directional swing: accepted, published, lands once after the wind-up with the damage of the landing",
		run = function(s)
			local t = setup(s)
			t.intent()
			eq(t.take(), "identity gate:swing", "the gate is last, nothing is resolved yet")
			local packed = s.rules.unpack(t.attribute())
			expect(packed.sequence == 1 and packed.direction == "right", "attribute")
			expect(packed.startTime == t.rec.now + 5000 and packed.windup == s.rules.WINDUP, "server time")
			t.rec.advance(0.5)
			eq(#t.rec.damaged, 0, "still winding up")
			t.damage = 31
			t.rec.advance(0.11)
			eq(t.take(), "identity gate:swing resolve", "checked again, gate last, then one resolve")
			eq(#t.rec.damaged, 1, "one hit")
			eq(t.rec.damaged[1].damage, 31, "damage resolved at the landing")
			eq(t.attribute(), nil, "cleared")
			eq(t.player.Character:GetAttribute(SEQ), nil, "EldoriaSwingSeq is not raised")
			local result = t.rec.fired[#t.rec.fired]
			expect(result.name == "CombatResult" and result.payload.hit == true, "result")
			t.rec.advance(5)
			eq(#t.rec.damaged, 1, "never twice")
			eq(t.tool.Unequipped.count(), 0, "listeners gone")
			t.intent()
			eq(s.rules.unpack(t.attribute()).sequence, 2, "next sequence")
		end,
	},
	{
		name = "Directional swing: mobHit hears a damaging hit on a living mob after the hooks, and whether it was pushed",
		run = function(s)
			local heard: { any } = {}
			local raises = false
			local given: any = {
				rules = s.rules,
				isDirectional = function(itemId: any): boolean
					return itemId == SWORD
				end,
				identity = function(): any
					return "weapon1:a"
				end,
				mobHit = function(model: any, from: any, shoved: any)
					table.insert(heard, { model = model, from = from, shoved = shoved })
					if raises then
						error("mobHit")
					end
				end,
			}
			local t = setup(s, { directional = given })
			local loss, push = 10, nil :: any
			t.rec.onHook = function(name: string, ctx: any)
				if name == "combat:hit" then
					t.mob.hum.Health -= loss -- the fake Mobs.damage takes none
					ctx.shoved = push
				end
			end
			local function swing()
				table.clear(heard)
				t.intent()
				t.rec.advance(3)
			end
			swing()
			expect(#heard == 1 and heard[1].model == t.mob and heard[1].shoved == false, "not pushed")
			expect(heard[1].from == t.player.Character.PrimaryPart.Position, "the attacker's place")
			push = true
			swing()
			expect(#heard == 1 and heard[1].shoved == true, "pushed")
			raises = true
			swing()
			eq(#t.rec.damaged, 3, "a mistake loses no hit")
			raises = false
			loss = 0
			swing()
			eq(#heard, 0, "no damage")
			loss = 1000
			swing()
			eq(#heard, 0, "killed")
			given.mobHit = true
			expect(not pcall(s.newCombat({}).start, { directional = given }), "malformed")
		end,
	},
	{
		name = "Directional swing: every refusal comes before the gate and costs nothing",
		run = function(s)
			local t = setup(s)
			t.archer.hold(AXE)
			t.intent()
			t.archer.hold(BOW)
			t.intent()
			t.archer.hold(nil)
			t.intent()
			eq(t.take(), "", "not a directional weapon")
			t.archer.holdTool(t.tool)
			for _, identity in ipairs({ "none", "raise" }) do
				t.identity = if identity == "none" then nil else identity
				t.intent()
				eq(t.take(), "identity", "not worn: " .. identity)
			end
			t.identity = "weapon1:a"
			t.player.Character.humanoid.Health = 0
			t.intent()
			eq(t.take(), "", "dead")
			t.player.Character.humanoid.Health = 100
			t.allow = false
			t.intent()
			eq(t.take(), "identity gate:swing", "refused by the gate")
			expectNoSwing(t, "refused")
			t.allow = true
			t.intent()
			expect(t.attribute() ~= nil, "no refusal started the swing time")
		end,
	},
	{
		name = "Directional swing: one pending swing; the swing time is at least wind-up plus recovery",
		run = function(s)
			local t = setup(s)
			t.intent()
			t.take()
			local before = t.attribute()
			t.intent()
			expect(t.take() == "" and t.attribute() == before, "a second intent changes nothing")
			t.rec.advance(0.61)
			t.take()
			t.rec.advance(0.33) -- 0.94 s: over the weapon's 0.5 s, below 0.95 s
			t.intent()
			eq(t.take(), "", "still recovering")
			t.rec.advance(0.02)
			t.intent()
			expect(t.attribute() ~= nil, "ready again")
			local slow = setup(s)
			slow.archer.hold(SLOW)
			slow.intent()
			slow.rec.advance(1.9)
			slow.take()
			slow.intent()
			eq(slow.take(), "", "a longer weapon cooldown counts")
			slow.rec.advance(0.2)
			slow.intent()
			expect(slow.attribute() ~= nil, "after 2 s")
		end,
	},
	{
		name = "Directional swing: the swing time is shared with legacy melee and throws, both ways",
		run = function(s)
			local t = setup(s)
			t.intent()
			t.rec.module.cancelSwing(t.player)
			t.archer.hold(AXE)
			t.fire("CombatSwing")
			eq(#t.rec.damaged, 0, "legacy swing waits; the cancel gave nothing back")
			t.rec.advance(0.96)
			t.fire("CombatSwing")
			eq(#t.rec.damaged, 1, "legacy swing")
			t.archer.holdTool(t.tool)
			t.take()
			t.intent()
			eq(t.take(), "", "directional waits for the axe")
		end,
	},
	{
		name = "Directional swing: CombatSwing with a directional sword is refused before the gate; other weapons work",
		run = function(s)
			local t = setup(s)
			t.fire("CombatSwing")
			expect(t.take() == "" and #t.rec.damaged == 0, "no gate, no damage")
			eq(t.player.Character:GetAttribute(SEQ), nil, "no counter")
			t.archer.hold(AXE)
			t.fire("CombatSwing")
			expect(t.take() == "gate:swing resolve" and #t.rec.damaged == 1, "axe")
		end,
	},
	{
		name = "Directional swing: cancelDraw, cancelSwing, death, unequip, respawn and leaving end it without a refund",
		run = function(s)
			local ways: { [string]: (any) -> () } = {
				cancelDraw = function(t)
					t.rec.module.cancelDraw(t.player, "dodged")
				end,
				cancelSwing = function(t)
					t.rec.module.cancelSwing(t.player)
				end,
				death = function(t)
					t.archer.die()
				end,
				unequip = function(t)
					t.archer.hold(nil)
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
				t.intent()
				t.rec.advance(0.3)
				t.take()
				act(t)
				eq(character:GetAttribute(ATTRIBUTE), nil, label .. ": old character")
				eq(t.tool.Unequipped.count(), 0, label .. ": listeners")
				expectNoSwing(t, label)
				eq(t.take(), "", label .. ": no gate and no resolve (no wear)")
				t.rec.module.cancelDraw(t.player, "again")
			end
			local t = setup(s)
			t.intent()
			t.rec.module.cancelSwing(t.player)
			t.take()
			t.rec.advance(0.9)
			t.intent()
			eq(t.take(), "", "no refund")
			t.rec.advance(0.06)
			t.intent()
			expect(t.attribute() ~= nil, "swing time over")
		end,
	},
	{
		name = "Directional swing: cancelSwing leaves a bow draw alone, cancelDraw ends it",
		run = function(s)
			local t = setup(s)
			t.archer.hold(BOW)
			t.fire("BowDraw")
			local function drawing(): boolean
				return t.player.Character:GetAttribute("EldoriaBowDrawStart") ~= nil
			end
			expect(drawing(), "drawing")
			t.rec.module.cancelSwing(t.player)
			expect(drawing(), "still drawing")
			t.rec.module.cancelDraw(t.player, "dodged")
			expect(not drawing(), "ended")
		end,
	},
	{
		name = "Directional swing: the landing checks character, life, Tool, worn piece and gate without any signal",
		run = function(s)
			local changes: { [string]: (any) -> () } = {
				character = function(t)
					local character = t.archer.respawn(true)
					character.tool = t.tool
				end,
				life = function(t)
					t.archer.die(true)
				end,
				tool = function(t)
					t.archer.hold(SWORD, true)
				end,
				noTool = function(t)
					t.archer.hold(nil, true)
				end,
				identity = function(t)
					t.identity = "weapon1:b"
				end,
				notWorn = function(t)
					t.identity = nil
				end,
				gate = function(t)
					t.allow = false
				end,
			}
			for label, change in pairs(changes) do
				local t = setup(s)
				local character = t.player.Character
				t.intent()
				t.take()
				change(t)
				t.rec.advance(0.61)
				eq(#t.rec.damaged, 0, label .. ": no damage")
				local log = t.take()
				eq(string.find(log, "resolve", 1, true), nil, label .. ": no wear")
				eq(string.find(log, "gate", 1, true) ~= nil, label == "gate", label .. ": gate last")
				eq(character:GetAttribute(ATTRIBUTE), nil, label .. ": cleared")
			end
		end,
	},
	{
		name = "Directional swing: only targets in the front cone; one behind never hides one in front",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local behind, side = newVictim(t.rec, V.new(0, 3, 2)), newVictim(t.rec, V.new(3, 3, 0))
			t.rec.mobs = { behind, side, t.mob }
			t.intent()
			t.rec.advance(0.61)
			expect(#t.rec.damaged == 1 and t.rec.damaged[1].model == t.mob, "the farther one in front")
			t.rec.mobs = { behind, side }
			t.rec.advance(1)
			t.take()
			t.intent()
			t.rec.advance(0.61)
			eq(#t.rec.damaged, 1, "nobody in front")
			eq(t.rec.fired[#t.rec.fired].payload.hit, false, "miss reported")
			eq(t.take(), "identity gate:swing identity gate:swing resolve", "a miss resolves once too")
			-- The facing of the landing counts, not that of the start.
			t.rec.advance(1)
			t.intent()
			t.player.Character.PrimaryPart.CFrame = { LookVector = V.new(0, 0, 1) }
			t.rec.advance(0.61)
			expect(#t.rec.damaged == 2 and t.rec.damaged[2].model == behind, "turned around")
			-- The nearest point of the box counts here too: the centre is 72 degrees to the side.
			local wide = setup(s)
			wide.rec.mobs = { newVictim(wide.rec, V.new(3, 3, -1), V.new(5, 2, 1)) }
			wide.intent()
			wide.rec.advance(0.61)
			eq(#wide.rec.damaged, 1, "a wide body reaches into the arc")
		end,
	},
	{
		name = "Directional swing: a raising CombatResult does not lose the damage of the landing",
		run = function(s)
			local t = setup(s)
			t.rec.raiseOn = "CombatResult"
			t.intent()
			t.rec.advance(0.61)
			eq(#t.rec.damaged, 1, "the blow still hurts")
			eq(t.attribute(), nil, "and the swing is over")
		end,
	},
	{
		name = "Directional swing: a player victim gets the direction through the incoming-damage hook; legacy hits do not",
		run = function(s)
			local t = setup(s)
			local other = { Name = "Other", Character = t.mob }
			t.rec.mobs = {}
			t.rec.players = { t.player, other }
			t.rec.playerOf[t.mob] = other
			t.intent()
			t.rec.advance(0.61)
			eq(#t.rec.incoming, 0, "no friendly fire")
			t.rec.friendlyFire = true
			t.rec.advance(1)
			t.intent()
			t.rec.advance(0.61)
			local hit = t.rec.incoming[1]
			expect(hit.victim == other and hit.damage == 20 and hit.source == "melee", "hook")
			expect(hit.direction == "left" and hit.from ~= nil, "direction")
			eq(t.mob.hum.Health, 80, "damage")
			t.rec.advance(1)
			t.archer.hold(AXE)
			t.fire("CombatSwing")
			expect(#t.rec.incoming == 2 and t.rec.incoming[2].direction == nil, "axe: no direction")
		end,
	},
	{
		name = "Attack cycle: right, left, middle and again, counted by the server; whatever the client sends is ignored",
		run = function(s)
			local t = setup(s)
			local sent: { any } = { "middle", "right", "left", 0 / 0, { direction = "left" }, true, "" }
			for index, want in ipairs({ "right", "left", "middle", "right", "left", "middle", "right" }) do
				eq(t.swing(sent[index], "left", 7), want, "swing " .. index)
				eq(t.swing("left"), nil, "refused while it is pending")
				t.rec.advance(0.61)
				eq(t.swing("left"), nil, "refused while it recovers")
				t.rec.advance(0.35)
			end
		end,
	},
	{
		name = "Attack cycle: a refused intent does not count, a cancelled swing does",
		run = function(s)
			local t = setup(s)
			eq(t.swing(), "right", "first")
			t.rec.advance(0.96)
			t.allow = false
			eq(t.swing(), nil, "gate")
			t.allow = true
			t.identity = nil
			eq(t.swing(), nil, "not worn")
			t.identity = "weapon1:a"
			t.archer.hold(AXE)
			eq(t.swing(), nil, "axe")
			t.archer.holdTool(t.tool)
			eq(t.swing(), "left", "the refusals did not count")
			t.rec.advance(0.2)
			t.rec.module.cancelSwing(t.player)
			t.rec.advance(0.76)
			eq(t.swing(), "middle", "the cancelled one did")
		end,
	},
	{
		name = "Attack cycle: starts again 1.2 s after the earliest next swing, for a slow weapon later",
		run = function(s)
			for weapon, ready in pairs({ [SWORD] = s.rules.nextSwingTime(0, 0.5), [SLOW] = 2 }) do
				for _, row in ipairs({ { -0.01, "left" }, { 0.01, "right" } } :: { { any } }) do
					local t = setup(s)
					t.archer.hold(weapon)
					eq(t.swing(), "right", weapon .. " first")
					t.rec.advance(ready + s.rules.CYCLE_PAUSE + row[1])
					eq(t.swing(), row[2], string.format("%s %+.2f s", weapon, row[1]))
				end
			end
		end,
	},
	{
		name = "Attack cycle: a new character starts at right, and so does a player who left",
		run = function(s)
			local t = setup(s)
			eq(t.swing(), "right", "first")
			t.rec.advance(0.96)
			t.archer.respawn()
			t.archer.holdTool(t.tool)
			eq(t.swing(), "right", "new character inside the pause")
			t.rec.advance(0.96)
			eq(t.swing(), "left", "and on from there")
			t.rec.playerRemoving:Fire(t.player)
			eq(t.swing(), "right", "nothing is kept after leaving")
		end,
	},
}

return cases
