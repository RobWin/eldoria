--!strict
-- Combat feedback (docs/COMBAT-FEEDBACK.md): what the REAL vendor Combat.luau tells attacker and victim, and the REAL
-- EldoriaHitFeedback, EldoriaCombat and MeleeAnimator in the fake client world of BowClientCases. Lune only: nothing
-- replicates, no rendering, no Studio run. The outcomes of the real hook: PortMovementCases.
-- Subject: { newCombat, newArcher, Vector3, path = ShotPath, driver = MeleePoseDriver, client = subject of
-- BowClientCases, cooldownGate }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./BowClientCases") :: any).kit

local SWORD, BOW = "TestSword", "TestBow"

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

-- A started Combat with an attacker and a player 5 studs in front of him. t.order = result and damage in their order.
local function duel(s: any): any
	local defs: { [string]: any } = {
		[SWORD] = {
			id = SWORD,
			weaponKind = "melee",
			weaponDamage = 10,
			weaponCooldown = 0.5,
			weaponRange = 8,
		},
		[BOW] = { id = BOW, weaponKind = "bow", weaponDamage = 10, weaponDrawTime = 0.1, weaponAmmo = "" },
	}
	local rec = s.newCombat(defs)
	rec.start({ bow = true })
	rec.friendlyFire = true
	local attacker, victim = s.newArcher(), s.newArcher()
	local body = victim.player.Character
	body.PrimaryPart.Position = s.Vector3.new(0, 3, -5)
	rec.players = { attacker.player, victim.player }
	rec.playerOf[body] = victim.player
	local t: any = { rec = rec, attacker = attacker, victim = victim, body = body, order = {} }
	function body.humanoid.TakeDamage(self: any, damage: number)
		table.insert(t.order, #rec.fired)
		self.Health -= damage
	end
	function t.swing(): any
		attacker.hold(SWORD)
		rec.advance(1)
		rec.handlers.CombatSwing[1](attacker.player)
		return rec.fired[#rec.fired].payload
	end
	function t.shoot(): any
		attacker.hold(BOW)
		rec.advance(1)
		rec.onRaycast = function(): any
			return {
				Position = s.Vector3.new(0, 3, -4),
				Instance = {
					FindFirstAncestorWhichIsA = function(): any
						return body
					end,
				},
			}
		end
		rec.handlers.BowDraw[1](attacker.player)
		rec.advance(1)
		rec.handlers.BowRelease[1](attacker.player, s.Vector3.new(0, 3, -5), 1)
		rec.onRaycast = nil
		return rec.fired[#rec.fired].payload
	end
	return t
end

-- The fake client world with EldoriaHitFeedback running, its own character, another player and one mob.
local function feedback(s: any): any
	local world = kit.newWorld(s.client)
	local roblox = s.client.roblox
	local env = world.environment
	world.tweens, world.shakes, world.pulses, world.bound = {}, {}, {}, {}
	world.services.Debris = { AddItem = function() end }
	world.services.GuiService = { ReducedMotionEnabled = false }
	-- 0.6 of the text size per character. Only the call that does not yield exists here.
	world.services.TextService = {
		GetTextSize = function(_: any, text: string, size: number, font: any, _frame: any): any
			eq(font, roblox.Enum.Font.GothamBlack, "measured in the font of the label")
			return roblox.Vector2.new(math.ceil((utf8.len(text) :: number) * 0.6 * size), size)
		end,
	}
	world.services.TweenService = {
		Create = function(_: any, target: any): any
			table.insert(world.tweens, target)
			return { Completed = { Once = function() end }, Play = function() end }
		end,
	}
	world.runService.BindToRenderStep = function(_: any, name: string, _priority: number, run: () -> ())
		world.bound[name] = run
	end
	world.runService.UnbindFromRenderStep = function(_: any, name: string)
		world.bound[name] = nil
	end
	world.runService.Heartbeat.Once = function(self: any, run: () -> ())
		local connection: any
		connection = self:Connect(function()
			connection:Disconnect()
			run()
		end)
	end
	for _, name in ipairs({
		"TweenInfo",
		"NumberRange",
		"NumberSequence",
		"NumberSequenceKeypoint",
		"ColorSequence",
		"UDim",
	}) do
		env[name] = roblox[name] or {
			new = function(...: any): any
				return { ... }
			end,
		}
	end
	env.task.spawn = function(run: () -> ())
		run()
	end
	local create = env.Instance.new
	env.Instance.new = function(className: string): any
		local inst = create(className)
		inst.Emit = function() end
		return inst
	end
	local gate = world.instance("ModuleScript", "CooldownGate")
	world.moduleOf[gate] = s.cooldownGate
	world.storage.Eldoria.CooldownGate = gate
	local screen = world.instance("ModuleScript", "ScreenFx")
	world.moduleOf[screen] = {
		shake = function(key: string)
			table.insert(world.shakes, key)
		end,
		pulse = function(...: any)
			table.insert(world.pulses, table.pack(...))
		end,
	}
	screen.Parent = world.scripts

	world.player.LocaleId, world.player.UserId = "de-de", 1
	world.addRemotes({ "CombatResult", "IncomingHit" })
	local enemies = world.instance("Folder", "Enemies")
	enemies.Parent = world.workspace
	local function living(character: any): any
		local humanoid = character:FindFirstChild("Humanoid")
		humanoid.MaxHealth = 100
		humanoid.HealthChanged = s.client.fakes.newSignal()
		local maxHealth = s.client.fakes.newSignal()
		humanoid.GetPropertyChangedSignal = function(): any
			return maxHealth
		end
		humanoid:FindFirstChild("Animator").GetPlayingAnimationTracks = function(): { any }
			return {}
		end
		character:FindFirstChild("HumanoidRootPart").CFrame = roblox.CFrame.new(0, 3, 0)
		character:FindFirstChild("LeftLowerArm").Position = roblox.Vector3.new(0, 3, 0)
		character.IsDescendantOf = function(): boolean
			return true
		end
		return character
	end
	world.me = living(world.newCharacter(roblox.Vector3.new(0, 3, 0)))
	world.player.Character = world.me
	world.mob = living(world.newCharacter(roblox.Vector3.new(0, 3, -30)))
	world.mob:SetAttribute("EnemyType", "Goblin")
	world.mob.Parent = enemies
	for _, name in ipairs({ "UiLayout", "GameMode" }) do
		local node = world.instance("ModuleScript", name)
		local module = s.client.load("src/shared/Eldoria/" .. name .. ".luau", env)
		world.moduleOf[node], world.storage.Eldoria[name], world[name] = module, node, module
	end
	world.run("src/client/EldoriaHitFeedback.client.luau")
	for _, name in ipairs({ "EldoriaHitVignette", "EldoriaSafeArea" }) do
		world.player:FindFirstChild("PlayerGui"):FindFirstChild(name).AbsoluteSize =
			roblox.Vector2.new(1280, 720)
	end
	local _, other = world.join("Other", roblox.Vector3.new(0, 3, -6))
	world.other = living(other)

	function world.send(name: string, payload: any)
		world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild(name).OnClientEvent:Fire(payload)
	end
	function world.hurt(character: any, damage: number)
		local humanoid = character:FindFirstChild("Humanoid")
		humanoid.Health -= damage
		humanoid.HealthChanged:Fire(humanoid.Health)
	end
	-- The text of a block label ("Blocked" = own guard, "AttackBlocked" = the target's) since the last call, "" for none.
	function world.blockText(name: string): string
		local gui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaHitVignette")
		local label = gui:FindFirstChild(name)
		local outline = label:FindFirstChildOfClass("UIStroke")
		eq(outline.Transparency, label.TextTransparency, name .. ": the outline goes with the text")
		local text = if label.TextTransparency == 0 then label.Text else ""
		label.TextTransparency, outline.Transparency = 1, 1 -- the fake tweens change nothing
		return text
	end
	-- The marks at a target created since the last shown().
	function world.marks(): { any }
		local out = {}
		for _, created in ipairs(world.created) do
			local inst: any = created
			if inst.Name == "ShotMarkAnchor" then
				local gui = inst:FindFirstChildOfClass("BillboardGui")
				table.insert(out, {
					at = inst.CFrame.Position,
					gui = gui,
					label = gui:FindFirstChildOfClass("TextLabel"),
				})
			end
		end
		return out
	end
	-- Everything shown since the last call: numbers, marks, shield sparks (*) and sounds.
	function world.shown(): string
		local out = {}
		for _, created in ipairs(world.created) do
			local inst: any = created
			local isText = inst.ClassName == "TextLabel" and inst.Name ~= "Blocked"
			if isText then
				table.insert(out, inst.Text)
			elseif inst.Name == "ShieldFXAnchor" then
				table.insert(out, "*")
			end
		end
		for _, sound in ipairs(world.sounds) do
			table.insert(out, sound.cue)
		end
		table.clear(world.created)
		table.clear(world.sounds)
		return table.concat(out, " ")
	end
	world.shown()
	return world
end

-- Adds the real EldoriaAudio (its content and player are stubs that record cues) and the real bow client to feedback().
local function withBow(s: any, missIds: { string }?): any
	local world = feedback(s)
	local env = world.environment
	env.task.spawn = function(run: (...any) -> (), ...: any)
		coroutine.wrap(run)(...)
	end
	env.task.wait = coroutine.yield -- the loops of the script stop at their first wait
	env.Random = {
		new = function(): any
			return {
				NextNumber = function(): number
					return 0
				end,
			}
		end,
	}
	env.script.Destroying = { Once = function() end }
	world.services.Lighting = { ClockTime = 12 }
	world.instance("Folder", "LootChests").Parent = world.workspace
	local function nothing() end
	local function stub(parent: any, name: string, module: any)
		local node = parent:FindFirstChild(name) or world.instance("ModuleScript", name)
		world.moduleOf[node] = module
		node.Parent = parent
	end
	local eldoria = world.storage.Eldoria
	stub(eldoria, "DefinitionRegistry", {})
	stub(eldoria, "PlaceConfig", { role = nothing })
	stub(eldoria, "SoundDefs", {
		build = function(): any
			return { arrowMiss = { ids = missIds or {} } }
		end,
		ENEMY_VOICES = { Goblin = "goblin" },
		OWN_RANGE = s.client.modules.SoundDefs.OWN_RANGE,
	})
	stub(eldoria, "SoundDirector", {
		music = nothing,
		ambience = nothing,
		wind = nothing,
		bumped = nothing,
		tauntChance = function(): number
			return 0
		end,
		HARD_FALL = 1,
		newSpots = function(): any
			return function(): any
				return {}
			end
		end,
	})
	stub(eldoria, "MouthTracks", { of = nothing })
	stub(eldoria, "MouthMotion", {
		driver = function(): any
			return { listen = nothing, step = nothing }
		end,
	})
	stub(world.scripts, "MouthView", { show = nothing })
	stub(eldoria, "WeatherDefs", { STATE_INSTANCE = "EldoriaWeather", ATTR = {} })
	stub(world.scripts, "SoundBackend", {
		start = function(): any
			return {}
		end,
	})
	stub(world.scripts, "SoundPlayer", {
		new = function(): any
			return {
				play = function(_: any, cue: string, position: any, range: number?): boolean
					table.insert(world.sounds, { cue = cue, position = position, range = range })
					return true
				end,
				loop = nothing,
			}
		end,
	})
	local humanoid = world.me:FindFirstChild("Humanoid")
	humanoid.StateChanged, humanoid.FloorMaterial = s.client.fakes.newSignal(), "Grass"
	world.me:FindFirstChild("HumanoidRootPart").AssemblyLinearVelocity = s.client.roblox.Vector3.zero
	world.run("src/client/EldoriaAudio.client.luau")
	world.addRemotes({ "BowDraw", "BowRelease", "BowState", "BowShot" })
	world.run("src/client/EldoriaBow.client.luau")
	local bow = world.newTool("Shortbow")
	local handle = world.instance("Part", "Handle")
	handle.CFrame = s.client.roblox.CFrame.new(0, 4, -3)
	handle.Parent = bow
	bow.Parent = world.me
	return world
end

local cases: { Case } = {
	{
		name = "Combat feedback server: the CombatResult names victim, outcome and damage and goes out before the damage",
		run = function(s)
			local t = duel(s)
			local result = t.swing()
			assert(result.ok and result.hit and result.source == "melee", "hit")
			eq(result.victim, t.body, "victim")
			eq(result.outcome, "hit", "outcome")
			eq(result.damage, 10, "damage to a player")
			eq(
				table.concat(t.order, ","),
				tostring(#t.rec.fired),
				"the result was sent when the damage landed"
			)
			eq(t.body.humanoid.Health, 90, "damage")
			for _, outcome in ipairs({ "blocked", "guardBreak", "dodged" }) do
				t.rec.outcome = outcome
				local answer = t.swing()
				eq(answer.outcome, outcome, outcome)
				assert(answer.hit == true and answer.damage == 0, outcome .. ": contact without damage")
			end
			eq(t.body.humanoid.Health, 90, "nothing more")
			local hooks = t.rec.hooks
			assert(
				hooks[#hooks].ctx.damage == 0 and hooks[#hooks].ctx.rawDamage == 10,
				"combat:hit as before"
			)
		end,
	},
	{
		name = "Combat feedback server: bow result with path and speed; ForceField = 0; a mob has no damage field",
		run = function(s)
			local t = duel(s)
			local result = t.shoot()
			assert(result.source == "bow" and result.hit and result.damage == 10, "bow hit")
			local fired = t.rec.fired
			eq(fired[#fired - 1].name, "BowShot", "the shot before the result")
			eq(t.order[1], #fired, "the damage after both")
			assert(s.path.duration(result.path, result.speed) > 0, "the client can compute the arrival")

			local find = t.body.FindFirstChildOfClass
			t.body.FindFirstChildOfClass = function(self: any, class: string): any
				return if class == "ForceField" then {} else find(self, class)
			end
			eq(t.swing().damage, 0, "ForceField")
			t.rec.mobs = { t.body }
			local mob = t.swing()
			assert(mob.victim == t.body and mob.outcome == "hit" and mob.damage == nil, "mob: health delta")
			eq(#t.rec.damaged, 1, "through Mobs.damage")
			t.rec.mobs, t.rec.players = {}, { t.attacker.player }
			local miss = t.swing()
			assert(miss.ok and miss.hit == false and miss.victim == nil and miss.outcome == nil, "miss")
		end,
	},
	{
		name = "Combat feedback server: a raising BowShot or CombatResult does not lose the damage of the arrow",
		run = function(s)
			for _, name in ipairs({ "BowShot", "CombatResult" }) do
				local t = duel(s)
				t.rec.raiseOn = name
				t.shoot()
				eq(t.body.humanoid.Health, 90, name .. ": the arrow still hurts")
				eq(#t.order, 1, name .. ": once")
				local other = if name == "BowShot" then "CombatResult" else "BowShot"
				local sent = 0
				for _, entry in ipairs(t.rec.fired) do
					sent += if entry.name == other then 1 else 0
				end
				eq(sent > 0, true, name .. ": the other message still goes out")
			end
		end,
	},
	{
		name = "Combat feedback server: a raising CombatResult does not lose the damage of a melee hit",
		run = function(s)
			local t = duel(s)
			t.rec.raiseOn = "CombatResult"
			t.attacker.hold(SWORD)
			t.rec.advance(1)
			t.rec.handlers.CombatSwing[1](t.attacker.player)
			eq(t.body.humanoid.Health, 90, "the blow still hurts")
			eq(#t.order, 1, "once")
		end,
	},
	{
		name = "Combat feedback server: tellVictim reaches only the living victim, clamped, 0 behind a ForceField",
		run = function(s)
			local t = duel(s)
			local from, victim = s.Vector3.new(0, 3, 0), t.victim.player
			local fired = t.rec.fired
			t.rec.module.tellVictim(victim, 10, 25, "hit", from)
			assert(
				#fired == 1 and fired[1].player == victim and fired[1].name == "IncomingHit",
				"one message"
			)
			local payload = fired[1].payload
			assert(payload.outcome == "hit" and payload.damage == 10 and payload.from == from, "content")
			local find = t.body.FindFirstChildOfClass
			t.body.FindFirstChildOfClass = function(self: any, class: string): any
				return if class == "ForceField" then {} else find(self, class)
			end
			t.rec.module.tellVictim(victim, 10, 10, "hit", nil)
			eq(fired[2].payload.damage, 0, "ForceField")
			t.victim.die()
			t.rec.module.tellVictim(victim, 10, 10, "hit", from)
			victim.Character = nil
			t.rec.module.tellVictim(victim, 10, 10, "hit", from)
			eq(#fired, 2, "nothing for the dead")
		end,
	},
	{
		name = "Shot path: duration is the end of the shown flight, capped, 0 for anything unusable",
		run = function(s)
			local P, V3 = s.path, s.Vector3
			local path = { V3.new(0, 0, 0), V3.new(0, 0, -30), V3.new(0, -40, -30) }
			assert(math.abs(P.duration(path, 100) - 0.7) < 1e-6, "length / speed")
			local _, _, early = P.positionAt(path, 100, 0.69)
			local _, _, done = P.positionAt(path, 100, 0.71)
			assert(early == false and done == true, "the same end as positionAt")
			eq(P.duration(path, 1), P.FLIGHT_CAP, "cap")
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, "9" } :: { any }) do
				eq(P.duration(path, bad), 0, "speed")
			end
			eq(P.duration(nil, 100), 0, "no path")
			eq(P.duration({ 1, 2 }, 100), 0, "no points")
			eq(P.duration({ path[1] }, 100), 0, "one point")
		end,
	},
	{
		name = "Recoil: the clip runs back to the wind-up key and fades out, never forward",
		run = function(s)
			local D = s.driver
			local clip, weight = D.recoil(0.3, 0.1, 0)
			assert(clip == 0.3 and weight == 1, "starts where the swing was")
			local last = clip
			for step = 1, 10 do
				local now, share = D.recoil(0.3, 0.1, D.RECOIL_SECONDS * step / 10)
				assert(now <= last and now >= 0.1 - 1e-9, "back only")
				assert(share <= weight and share >= 0, "fades")
				last, weight = now, share
			end
			assert(math.abs(last - 0.1) < 1e-9 and weight == 0, "over")
			local _, gone = D.recoil(0.3, 0.1, 0 / 0)
			eq(gone, 0, "NaN ends it")
			eq((D.recoil(0.05, 0.1, 0.1)), 0.05, "already before the key: stays")
		end,
	},
	{
		name = "Combat feedback client: melee on a player shows the damage of the result; dodge, ForceField and miss nothing",
		run = function(s)
			local world = feedback(s)
			local function result(outcome: string, damage: number)
				world.send("CombatResult", {
					ok = true,
					source = "melee",
					hit = true,
					victim = world.other,
					outcome = outcome,
					damage = damage,
				})
			end
			result("hit", 12)
			eq(world.shown(), "12 hitEnemy banditHurt", "at once")
			result("dodged", 0)
			result("hit", 0)
			world.send("CombatResult", { ok = true, source = "melee", hit = false })
			world.frame(1)
			eq(world.shown(), "", "nothing")
		end,
	},
	{
		name = "Combat feedback client: a blocked own attack shows one block in either order, no hit; a foreign block its own",
		run = function(s)
			local world = feedback(s)
			local sequence = 0
			local function counter(name: string?)
				sequence += 1
				world.other:SetAttribute(name or "EldoriaBlockSeq", sequence)
			end
			local function result(source: string, outcome: string, path: any?)
				world.send("CombatResult", {
					ok = true,
					source = source,
					hit = true,
					victim = world.other,
					outcome = outcome,
					damage = 0,
					path = path,
					speed = 100,
				})
			end
			result("melee", "blocked")
			counter()
			world.frame(0.3)
			eq(world.shown(), "* shieldBlock", "result first")
			counter()
			result("melee", "blocked")
			world.frame(0.3)
			eq(world.shown(), "* shieldBlock", "counter first")
			result("melee", "guardBreak")
			counter("EldoriaGuardBreakSeq")
			world.frame(0.3)
			eq(world.shown(), "* shieldBreak", "guard break")
			counter()
			eq(world.shown(), "", "a foreign block waits for a claim")
			world.frame(0.11)
			eq(world.shown(), "* shieldBlock", "then it shows")
			local V3 = s.client.roblox.Vector3
			result("bow", "blocked", { V3.new(0, 3, 0), V3.new(0, 3, -50) })
			counter()
			world.frame(0.4)
			eq(world.shown(), "", "the arrow is still flying")
			world.frame(0.2)
			eq(world.shown(), "* Geblockt shieldBlock", "at its arrival")
			world.me:SetAttribute("EldoriaBlockSeq", 1)
			eq(world.shown(), "* shieldBlock", "the own block is never delayed")
		end,
	},
	{
		name = "Combat feedback client: a blocked hit shows block and text without a number, a guard break its own text, on both sides",
		run = function(s)
			local world = feedback(s)
			local function result(outcome: string, damage: number)
				world.send("CombatResult", {
					ok = true,
					source = "melee",
					hit = true,
					victim = world.other,
					outcome = outcome,
					damage = damage,
				})
				local shown = " " .. world.shown() .. " "
				return function(word: string): boolean
					return string.find(shown, " " .. word .. " ", 1, true) ~= nil
				end
			end
			local shows = result("guardBreak", 0)
			assert(shows("shieldBreak") and not shows("hitEnemy"), "break, no number")
			eq(world.blockText("AttackBlocked"), "Deckung durchbrochen!", "break text")
			shows = result("blocked", 0)
			assert(
				shows("shieldBlock") and not shows("hitEnemy") and not shows("0"),
				"a full block has no number"
			)
			eq(world.blockText("AttackBlocked"), "Gegner blockt", "full block")

			local from = s.client.roblox.Vector3.new(9, 3, 0)
			world.send("IncomingHit", { outcome = "blocked", damage = 0, from = from })
			eq(world.blockText("Blocked"), "Geblockt", "victim")
			world.player.LocaleId = "en-us"
			world.send("IncomingHit", { outcome = "blocked", damage = 0, from = from })
			eq(world.blockText("Blocked"), "Blocked", "English")
			result("blocked", 0)
			eq(world.blockText("AttackBlocked"), "Enemy blocked", "English attacker")
		end,
	},
	{
		name = "Combat feedback client: an own shot at a mob shows its damage at the arrival, other damage at once",
		run = function(s)
			local world = feedback(s)
			local V3 = s.client.roblox.Vector3
			world.hurt(world.mob, 7)
			world.frame()
			eq(world.shown(), "7 hitEnemy goblinHurt", "unannounced")
			world.send("CombatResult", {
				ok = true,
				source = "bow",
				hit = true,
				victim = world.mob,
				outcome = "hit",
				path = { V3.new(0, 3, 0), V3.new(0, 3, -50) },
				speed = 100,
			})
			world.hurt(world.mob, 9)
			world.frame()
			world.frame(0.4)
			eq(world.shown(), "", "in flight")
			eq(world.mob:FindFirstChild("Humanoid").Health, 84, "the health itself is not delayed")
			world.frame(0.15)
			eq(world.shown(), "9 hitEnemy goblinHurt", "arrived")
			world.frame(0.1) -- past the throttle per target
			world.hurt(world.mob, 5)
			world.frame()
			eq(world.shown(), "5 hitEnemy goblinHurt", "the next hit is not delayed")
		end,
	},
	{
		name = "Combat feedback client: a confirmed bow miss selects one landing cue at arrival",
		run = function(s)
			local V3 = s.client.roblox.Vector3
			for _, ready in ipairs({ false, true }) do
				local world = withBow(s, if ready then { "fixture" } else {})
				local finish = V3.new(0, 4, -50)
				world.send("CombatResult", {
					ok = true,
					source = "bow",
					hit = false,
					path = { V3.new(0, 4, 0), finish },
					speed = 100,
				})
				world.frame(0.48)
				eq(#world.sounds, 0, "in flight")
				world.frame(0.04)
				eq(#world.sounds, 1, "one sound")
				eq(world.sounds[1].cue, if ready then "arrowMiss" else "arrowHit", "approved or fallback")
				eq(world.sounds[1].position, finish, "at the path end")
				eq(world.sounds[1].range, s.client.modules.SoundDefs.OWN_RANGE, "audible to shooter")
			end
		end,
	},
	{
		name = "Combat feedback client: number and arrowHit of an own arrow come when the shown arrow arrives, in every message order",
		run = function(s)
			local V3 = s.client.roblox.Vector3
			local origin, impact = V3.new(0, 4.5, 0), V3.new(0, 4.5, -50)
			local world = withBow(s)
			local send: { [string]: () -> () } = {
				fired = function()
					world.send("BowState", { state = "fired" })
				end,
				shot = function()
					world.send("BowShot", { path = { origin, impact }, speed = 100 })
				end,
				result = function()
					world.send("CombatResult", {
						ok = true,
						source = "bow",
						hit = true,
						victim = world.mob,
						outcome = "hit",
						path = { origin, V3.new(0, 4.5, -20), impact }, -- not thinned out
						speed = 100,
					})
					world.hurt(world.mob, 9)
				end,
			}
			-- lead: what the effects gain; a shot before "fired" is not the own one, and then nothing gains.
			for _, entry in
				ipairs({
					{ lead = 0.2, "fired", "shot", "result" },
					{ lead = 0.2, "fired", "result", "shot" },
					{ lead = 0.2, "result", "fired", "shot" },
					{ lead = 0, "shot", "fired", "result" },
				} :: { any })
			do
				local label = table.concat(entry, " ")
				world.button(true)
				world.send("BowState", { state = "drawing" })
				world.frame(1)
				world.button(false)
				world.shown()
				world.frame(0.2)
				for _, name in ipairs(entry) do
					send[name]()
				end
				world.frame(0.001) -- the health drop is sampled in the next frame
				world.frame(0.5 - entry.lead - 0.02)
				eq(world.shown(), "", label .. ": in flight")
				world.frame(0.03)
				local shown = string.split(world.shown(), " ")
				table.sort(shown)
				eq(table.concat(shown, " "), "9 arrowHit goblinHurt hitEnemy", label .. ": at the arrival")
				world.frame(1.5)
				eq(world.workspace:FindFirstChild("EldoriaBowShot"), nil, label .. ": no arrow left")
				eq(world.shown(), "", label .. ": once")
			end
		end,
	},
	{
		name = "Combat feedback client: own damage gives number, hit sound and cry, vignette and direction; a block text and kick",
		run = function(s)
			local world = feedback(s)
			local gui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaHitVignette")
			local function direction(): any
				for _, child in ipairs(gui:GetChildren()) do
					if child.Name == "HitDirection" and child.Visible then
						return math.floor(child.Rotation + 0.5)
					end
				end
				return nil
			end
			local V3 = s.client.roblox.Vector3
			-- The fake camera looks along -Z: +X is right.
			world.send("IncomingHit", { outcome = "hit", damage = 8, from = V3.new(9, 3, 0) })
			world.hurt(world.me, 8)
			world.frame()
			eq(world.shown(), "8 heroHurt hitSelf", "one number, one hit sound, one cry")
			local render = world.bound.EldoriaHitFeedback
			render()
			eq(direction(), 90, "from the right")
			eq(table.concat(world.shakes, " "), "EldoriaHitFeedback", "damage shake")
			world.frame(2)
			render()
			eq(direction(), nil, "gone")
			eq(world.bound.EldoriaHitFeedback, nil, "no render step while idle")

			local function incoming(outcome: string)
				world.send("IncomingHit", { outcome = outcome, damage = 0, from = V3.new(9, 3, 0) })
			end
			eq(world.blockText("Blocked"), "", "no text before a block")
			incoming("dodged")
			eq(world.blockText("Blocked"), "", "none for a dodge")
			eq(#world.shakes + #world.pulses, 1, "and no effect")
			incoming("blocked")
			eq(world.blockText("Blocked"), "Geblockt", "text")
			eq(world.shakes[2], "EldoriaBlockKick", "kick")
			eq(#world.pulses, 0, "no pulse for a block")
			incoming("guardBreak")
			eq(world.blockText("Blocked"), "Deine Deckung ist gebrochen!", "a guard break has its own text")
			eq(#world.pulses, 1, "one pulse")
			local pulse = world.pulses[1]
			assert(pulse[1] == "EldoriaGuardBreak" and pulse[3] > 0 and pulse[5] > 0, "key, peak, duration")
			for _, field in ipairs({ "brightness", "contrast", "saturation" }) do
				eq(type(pulse[2][field]), "number", field)
			end
			assert(pulse[2].tint ~= nil, "tint")
			eq(pulse[6], nil, "no origin: full strength")
			eq(pulse[9], true, "exempt: never dropped for a spell")
			eq(#world.shakes, 2, "the kick belongs to the block")
			eq(world.blockText("AttackBlocked"), "", "the label of the attacker stays empty")
			eq(world.shown(), "", "no second spark or sound")
			eq(world.bound.EldoriaHitFeedback, nil, "no direction and no red vignette")
			world.me:SetAttribute("EldoriaGuardBreakSeq", 1)
			eq(world.shown(), "* shieldBreak", "the one sound comes from the counter")
			world.player.LocaleId = "en-us"
			incoming("guardBreak")
			eq(world.blockText("Blocked"), "Your guard is broken!", "English")
		end,
	},
	{
		name = "Combat feedback client: a guard break pulses the screen, but not under reduced motion; the text stays",
		run = function(s)
			local V3 = s.client.roblox.Vector3
			for _, reduced in ipairs({ true, false }) do
				local world = feedback(s)
				world.services.GuiService.ReducedMotionEnabled = reduced
				world.send("IncomingHit", { outcome = "guardBreak", damage = 0, from = V3.new(9, 3, 0) })
				eq(#world.pulses, if reduced then 0 else 1, "pulses, reduced = " .. tostring(reduced))
				eq(
					world.blockText("Blocked"),
					"Deine Deckung ist gebrochen!",
					"text, reduced = " .. tostring(reduced)
				)
			end
		end,
	},
	{
		name = "Combat feedback client: the cue rows move up above the boss bar, never past centre + 18 px, never smaller",
		run = function(s)
			local world = feedback(s)
			local playerGui = world.player:FindFirstChild("PlayerGui")
			local screen = playerGui:FindFirstChild("EldoriaHitVignette")
			local safe = playerGui:FindFirstChild("EldoriaSafeArea")
			local own, attack = screen:FindFirstChild("Blocked"), screen:FindFirstChild("AttackBlocked")
			local V2 = s.client.roblox.Vector2
			world.player.LocaleId = "de-de"
			local perPixel = 0.6 * #"Deine Deckung ist gebrochen!" -- the longest cue
			local views = {
				{ 1920, 1080 },
				{ 1600, 900 },
				{ 1366, 768 },
				{ 1280, 720 },
				{ 1024, 768 },
				{ 1180, 820 },
				{ 932, 430 },
				{ 844, 390 },
				{ 750, 369 },
				{ 667, 375 },
				{ 640, 360 },
				{ 568, 320 },
				{ 600, 900 },
			}
			for _, view in ipairs(views) do
				local w, h = view[1], view[2]
				for _, mode in ipairs({ "mouse", "touch" }) do
					for _, mana in ipairs({ false, true }) do
						for _, survival in ipairs({ false, true }) do
							-- inset: a safe area 20 px below the screen top and 10 px above its bottom
							for _, inset in ipairs({ false, true }) do
								local at = `{w}x{h} {mode} survival={survival} mana={mana} inset={inset}: `
								world.controls.module.mode = function()
									return mode
								end
								world.mana.visible = function()
									return mana
								end
								world.GameMode.CURRENT = if survival then "hardcore" else "normal"
								local top, safeH = 0, h
								if inset then
									top, safeH = 20, h - 30
								end
								screen.AbsoluteSize, safe.AbsoluteSize = V2.new(w, h), V2.new(w, safeH)
								screen.AbsolutePosition, safe.AbsolutePosition =
									V2.new(0, -58), V2.new(0, top - 58)
								world.send("IncomingHit", { outcome = "blocked", damage = 0 })
								local size = math.min(60, math.floor((w - 38) / perPixel))
								eq(own.TextSize, size, at .. "own text size as before")
								eq(attack.TextSize, size, at .. "attack text size as before")
								local half = size / 2 + 3
								local headOwn = 0.62 * h
								local headAttack = math.max(0.72 * h, headOwn + size + 8)
								local ownY, attackY = own.Position.Y.Offset, attack.Position.Y.Offset
								local stack =
									world.UiLayout.bottomStack(w, safeH, mode == "touch", survival, nil, mana)
								local bossTop = top + safeH - stack.transients.boss.top
								-- UDim offsets truncate, so the labels sit on whole pixels
								local shift = math.floor(headOwn) - ownY
								assert(shift >= -1e-6, at .. "never down")
								assert(
									math.abs(math.floor(headAttack) - attackY - shift) <= 1,
									at .. "rows move together"
								)
								assert(
									ownY - half >= math.min(math.floor(headOwn) - half, h / 2 + 18) - 1e-6,
									at .. "not past centre + 18"
								)
								local needed = math.max(0, headAttack + half - bossTop)
								assert(shift <= math.ceil(needed), at .. "only as far as needed")
								if attackY + half > bossTop + 1e-6 then
									assert(ownY - half <= h / 2 + 19, at .. "stops only at the limit")
								end
								if mode == "mouse" and not inset then
									if w == 1280 and h == 720 then
										assert(ownY + half <= bossTop, at .. "own row clears the boss bar")
										if survival and not mana then
											eq(ownY - half, 378, at .. "own row top")
											eq(ownY + half, 444, at .. "own row bottom")
										end
									elseif w == 1600 or w == 1920 then
										assert(ownY + half <= bossTop, at .. "own row clears the boss bar")
										assert(
											attackY + half <= bossTop,
											at .. "attack row clears the boss bar"
										)
									end
								end
							end
						end
					end
				end
			end
			assert(screen.DisplayOrder == 50, "above the HUD GUIs")
		end,
	},
	{
		name = "Combat feedback client: all block texts have one size, fit the screen and never overlap, in both languages",
		run = function(s)
			local world = feedback(s)
			local gui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaHitVignette")
			local own, attack = gui:FindFirstChild("Blocked"), gui:FindFirstChild("AttackBlocked")
			local longest =
				{ ["de-de"] = "Deine Deckung ist gebrochen!", ["en-us"] = "Your guard is broken!" }
			for locale, text in pairs(longest) do
				world.player.LocaleId = locale
				for _, view in ipairs({ { 1280, 720 }, { 1920, 1080 }, { 600, 900 } }) do
					local width, height = view[1], view[2]
					gui.AbsoluteSize = s.client.roblox.Vector2.new(width, height)
					local name = string.format("%s %dx%d", locale, width, height)
					local perPixel = 0.6 * #text
					local expected = math.min(60, math.floor((width - 38) / perPixel))
					for _, outcome in ipairs({ "blocked", "guardBreak" }) do
						world.send("IncomingHit", { outcome = outcome, damage = 0 })
						world.send(
							"CombatResult",
							{ ok = true, source = "melee", hit = true, outcome = outcome, damage = 0 }
						)
						for _, label in ipairs({ own, attack }) do
							eq(label.TextSize, expected, name .. ": text size")
							assert(not label.TextScaled, name .. ": never shrunk by the engine")
							local box = label.Size.X.Offset
							assert(box >= expected * 0.6 * #label.Text + 6, name .. ": text and outline fit")
							assert(box <= width, name .. ": inside the screen")
						end
						eq(own.Size, attack.Size, name .. ": same box")
						local rows = attack.Position.Y.Offset - own.Position.Y.Offset
						assert(rows >= expected + 6, name .. ": rows apart")
					end
				end
			end
		end,
	},
	{
		name = "Combat feedback client: the attacker reads block and guard break on an own label, at the arrival, also without a victim",
		run = function(s)
			local world = feedback(s)
			local V3 = s.client.roblox.Vector3
			local function result(source: string, outcome: string, victim: any?)
				world.send("CombatResult", {
					ok = true,
					source = source,
					hit = true,
					victim = victim,
					outcome = outcome,
					damage = 0,
					path = if source == "melee" then nil else { V3.new(0, 3, 0), V3.new(0, 3, -50) },
					speed = 100,
				})
			end
			for _, victim in ipairs({ world.other, false } :: { any }) do
				local target = victim or nil
				local label = if target then "victim: " else "no victim: "
				local spark = if target then "* " else ""
				result("melee", "blocked", target)
				eq(world.blockText("AttackBlocked"), "Gegner blockt", label .. "melee, at once")
				eq(world.shown(), if target then spark .. "shieldBlock" else "", label .. "spark and sound")
				result("melee", "guardBreak", target)
				eq(world.blockText("AttackBlocked"), "Deckung durchbrochen!", label .. "guard break")
				eq(world.shown(), if target then spark .. "shieldBreak" else "", label .. "break effect")
				for _, source in ipairs({ "bow", "throw" }) do
					result(source, "blocked", target)
					world.frame(0.4)
					eq(world.shown(), "", label .. source .. ": still flying")
					world.frame(0.2)
					eq(
						world.shown(),
						if target then "* Geblockt shieldBlock" else "Geblockt",
						label .. source .. ": marked at the target"
					)
					eq(world.blockText("AttackBlocked"), "", label .. source .. ": not on the screen too")
					result(source, "guardBreak", target)
					world.frame(0.6)
					eq(
						world.shown(),
						if target then "* Geblockt shieldBreak" else "Geblockt",
						label .. source .. ": guard break"
					)
					eq(
						world.blockText("AttackBlocked"),
						"Deckung durchbrochen!",
						label .. source .. ": the open guard is said on the screen"
					)
				end
				result("melee", "dodged", target)
				eq(world.blockText("AttackBlocked"), "", label .. "none for a dodge")
			end
			eq(world.blockText("Blocked"), "", "the label of the own guard stays empty")
			eq(#world.pulses + #world.shakes, 0, "no screen effect for the attacker")
			world.player.LocaleId = "en-us"
			result("melee", "blocked", world.other)
			eq(world.blockText("AttackBlocked"), "Enemy blocked", "English")
			result("melee", "guardBreak", world.other)
			eq(world.blockText("AttackBlocked"), "Guard broken!", "English guard break")
		end,
	},
	{
		name = "Combat feedback client: the cry comes with every landed hit and with nothing else",
		run = function(s)
			local world = feedback(s)
			local function cries(): number
				local count = 0
				for _, sound in ipairs(world.sounds) do
					count += if sound.cue == "heroHurt" then 1 else 0
				end
				world.shown()
				return count
			end
			for hit = 1, 20 do
				world.send("IncomingHit", { outcome = "hit", damage = 1 }) -- a mob without a root has no position
				world.hurt(world.me, 1)
				world.frame(0.4)
				eq(cries(), 1, "hit " .. hit)
			end
			world.hurt(world.me, 3) -- starvation and poison send no message
			world.frame(0.1) -- past the throttle per target
			eq(world.shown(), "3 hitSelf", "starvation")
			local humanoid = world.me:FindFirstChild("Humanoid")
			humanoid.MaxHealth, humanoid.Health = 60, 60
			humanoid.HealthChanged:Fire(60)
			world.frame(0.1)
			eq(world.shown(), "", "a lower maximum")
			for _, outcome in ipairs({ "blocked", "guardBreak", "dodged", "hit" }) do
				world.send("IncomingHit", { outcome = outcome, damage = 0 })
				eq(cries(), 0, outcome .. " without damage")
			end
		end,
	},
	{
		name = "Combat feedback client: 20 hits give 20 grunts; a kill leaves the voice to the death cry, if there is one",
		run = function(s)
			local world = feedback(s)
			for hit = 1, 20 do
				world.hurt(world.mob, 2)
				world.frame(0.35)
				eq(world.shown(), "2 hitEnemy goblinHurt", "hit " .. hit)
			end
			world.hurt(world.mob, 60)
			world.frame(0.1)
			eq(world.shown(), "60 hitEnemy", "killed: goblinDeath sounds instead")
			for enemyType, grunt in pairs({ Wolf = " wolfHurt", Slime = "" }) do
				local other = feedback(s)
				other.mob:SetAttribute("EnemyType", enemyType)
				other.hurt(other.mob, 40)
				other.frame(0.1)
				eq(other.shown(), "40 hitEnemy" .. grunt, enemyType .. " hit")
				other.hurt(other.mob, 60)
				other.frame(0.1)
				eq(other.shown(), "60 hitEnemy" .. grunt, enemyType .. " killed, has no death voice")
			end
		end,
	},
	{
		name = "Combat feedback client: sword and shield sound different on both sides, by the guard at the arrival of the message",
		run = function(s)
			local V3 = s.client.roblox.Vector3
			local GUARD = "EldoriaGuardDir"
			local sequence = 0
			for _, guard in ipairs({ "left", false } :: { any }) do
				local world = feedback(s)
				local cue = if guard then "swordBlock" else "shieldBlock"
				local function block(character: any)
					sequence += 1
					character:SetAttribute("EldoriaBlockSeq", sequence)
				end
				-- The guard is lowered (or another one raised) while the effect still waits.
				local function swap(character: any)
					character:SetAttribute(GUARD, if guard then nil else "left")
				end
				local function result(source: string)
					world.send("CombatResult", {
						ok = true,
						source = source,
						hit = true,
						victim = world.other,
						outcome = "blocked",
						damage = 0,
						path = if source == "melee" then nil else { V3.new(0, 3, 0), V3.new(0, 3, -50) },
						speed = 100,
					})
				end
				world.me:SetAttribute(GUARD, guard or nil)
				block(world.me)
				eq(world.shown(), "* " .. cue, "own guard")
				world.other:SetAttribute(GUARD, guard or nil)
				result("melee")
				eq(world.shown(), "* " .. cue, "own blow")
				block(world.other) -- claimed by the blow
				for _, source in ipairs({ "bow", "throw" }) do
					world.other:SetAttribute(GUARD, guard or nil)
					result(source)
					block(world.other)
					swap(world.other)
					world.frame(0.6)
					eq(world.shown(), "* Geblockt " .. cue, "own " .. source)
				end
				world.other:SetAttribute(GUARD, guard or nil)
				block(world.other)
				swap(world.other)
				world.frame(0.2)
				eq(world.shown(), "* " .. cue, "somebody else's blow")
			end
		end,
	},
	{
		name = "Combat feedback client: an own shot that misses or is dodged is marked where it ends, when it arrives; melee never",
		run = function(s)
			local world = feedback(s)
			local V3 = s.client.roblox.Vector3
			local impact = V3.new(4, 1, -50)
			local function result(source: string, fields: { [string]: any })
				local payload: { [string]: any } =
					{ ok = true, source = source, path = { V3.new(4, 1, 0), impact }, speed = 100 }
				for key, value in pairs(fields) do
					payload[key] = value
				end
				world.send("CombatResult", payload)
			end
			local dodge = { hit = true, outcome = "dodged", damage = 0, victim = world.other }
			for _, source in ipairs({ "bow", "throw" }) do
				result(source, { hit = false })
				world.frame(0.4)
				eq(world.shown(), "", source .. ": still flying")
				world.frame(0.2)
				local mark = world.marks()[1]
				eq(mark.at, impact, source .. ": where it landed")
				assert(
					mark.gui.MaxDistance >= 300 + 128,
					"readable at the longest bow shot and the farthest zoom"
				)
				assert(mark.gui.AlwaysOnTop, "not hidden by what the arrow hit")
				eq(world.shown(), "Daneben", source .. ": miss")
				result(source, dodge)
				world.frame(0.6)
				local at = world.marks()[1].at
				local root = world.other:FindFirstChild("HumanoidRootPart").Position
				assert(at.X == root.X and at.Z == root.Z and at.Y > root.Y, source .. ": above the victim")
				eq(world.shown(), "Ausgewichen", source .. ": dodge")
				result(source, { hit = true, outcome = "hit", damage = 0, victim = world.other })
				result(source, { ok = false, hit = false })
				world.frame(0.6)
				eq(world.shown(), "", source .. ": no damage is no miss, a refusal is no shot")
				result(source, { hit = false, path = {} })
				world.frame(0.6)
				eq(world.shown(), "", source .. ": no place, no mark")
			end
			for _, source in ipairs({ "melee", "spell" }) do
				result(source, { hit = false })
				result(source, dodge)
				world.frame(0.6)
				eq(world.shown(), "", source .. ": no mark")
			end
			-- Near the camera as large as the block texts, smaller from afar, and the box always holds the text.
			world.player.LocaleId = "en-us"
			result("bow", { hit = false })
			result("throw", dodge)
			result("bow", { hit = false, path = { V3.new(4, 1, -200), V3.new(4, 1, -250) } })
			world.frame(0.6)
			world.send("IncomingHit", { outcome = "blocked", damage = 0 })
			local gui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaHitVignette")
			local texts, sizes = {}, {}
			for _, mark in ipairs(world.marks()) do
				table.insert(texts, mark.label.Text)
				local distance = (mark.at - world.workspace.CurrentCamera.CFrame.Position).Magnitude
				sizes[if distance < 40 then "near" elseif distance < 80 then "middle" else "far"] =
					mark.label.TextSize
				local box = mark.gui.Size.X.Offset
				assert(box >= mark.label.TextSize * 0.6 * #mark.label.Text + 6, "text and outline fit")
			end
			table.sort(texts)
			eq(table.concat(texts, " "), "Dodged Miss Miss", "English")
			eq(sizes.near, gui:FindFirstChild("Blocked").TextSize, "near: the size of the block texts")
			assert(sizes.middle < sizes.near and sizes.middle > sizes.far, "shrinks with the distance")
			eq(sizes.far, 28, "still readable from afar")
		end,
	},
	{
		name = "Combat feedback client: only the results of the own attacks are heard from afar, by the last damager at the drop",
		run = function(s)
			local OWN = s.client.modules.SoundDefs.OWN_RANGE
			assert(OWN >= 300 + 128, "the longest bow shot and the farthest zoom")
			local V3 = s.client.roblox.Vector3
			local world = withBow(s)
			-- Every sound since the last call has this range.
			local function heard(cues: string, range: number?, label: string)
				local names = {}
				for _, sound in ipairs(world.sounds) do
					table.insert(names, sound.cue)
					eq(sound.range, range, label .. ": range of " .. sound.cue)
				end
				table.sort(names)
				eq(table.concat(names, " "), cues, label)
				world.shown()
			end
			local function result(source: string, outcome: string, victim: any, damage: number?)
				world.send("CombatResult", {
					ok = true,
					source = source,
					hit = true,
					victim = victim,
					outcome = outcome,
					damage = damage,
					path = if source == "melee" then nil else { V3.new(0, 3, 0), V3.new(0, 3, -50) },
					speed = 100,
				})
			end
			local function mobHit(userId: number?)
				world.mob:SetAttribute("LastDamagerUserId", userId)
				world.hurt(world.mob, 5)
				world.frame(0.1)
			end
			mobHit(nil)
			heard("goblinHurt hitEnemy", nil, "nobody's hit")
			mobHit(2)
			heard("goblinHurt hitEnemy", nil, "somebody else's hit")
			mobHit(1)
			heard("goblinHurt hitEnemy", OWN, "own hit")

			result("bow", "hit", world.mob)
			mobHit(1)
			world.mob:SetAttribute("LastDamagerUserId", 2) -- while the arrow is still flying
			world.frame(0.6)
			heard("arrowHit goblinHurt hitEnemy", OWN, "own arrow at a mob")
			result("throw", "hit", world.other, 9)
			world.frame(0.6)
			heard("banditHurt hitEnemy", OWN, "own spear at a player")

			local counters = { blocked = "EldoriaBlockSeq", guardBreak = "EldoriaGuardBreakSeq" }
			for outcome, cue in pairs({ blocked = "shieldBlock", guardBreak = "shieldBreak" }) do
				result("bow", outcome, world.other, 0)
				world.other:SetAttribute(counters[outcome], 1)
				world.frame(0.6)
				heard(cue, OWN, "own shot, " .. outcome)
				world.other:SetAttribute(counters[outcome], 2)
				world.frame(0.2)
				heard(cue, nil, "somebody else's attack, " .. outcome)
			end
			world.hurt(world.me, 3)
			world.frame(0.1)
			heard("hitSelf", nil, "own damage")

			for userId, range in pairs({ [1] = OWN, [2] = false } :: { any }) do
				world.mob:SetAttribute("LastDamagerUserId", userId)
				world.mob:SetAttribute("Dead", true)
				heard("goblinDeath", range or nil, "killed by " .. userId)
			end
		end,
	},
	{
		name = "Combat feedback client: a blocked sword swing bounces back and ends early; before its hit nothing happens",
		run = function(s)
			local function swing(blocked: boolean, frames: number, damage: number?): (any, any)
				local world = kit.newWorld(s.client)
				world.addRemotes({ "CombatSwing", "CombatResult" })
				world.loadScript("ShieldWatch", "src/client/ShieldWatch.luau")
				world.loadScript("MeleeAnimator", "src/client/MeleeAnimator.luau")
				world.run("src/client/EldoriaCombat.client.luau")
				local character = world.spawn(world.player)
				local tool = world.newTool("IronSword")
				tool.Parent = character
				world.frame()
				tool.Activated:Fire()
				for _ = 1, frames do
					world.frame()
				end
				if blocked then
					world.storage
						:FindFirstChild("SurvivorCoreRemotes")
						:FindFirstChild("CombatResult").OnClientEvent
						:Fire({
							ok = true,
							source = "melee",
							hit = true,
							outcome = "blocked",
							damage = damage or 0,
						})
				end
				return world, character
			end
			local function arm(character: any): any
				return character:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder").Transform
			end
			local world, character = swing(true, 14) -- 0.23 s: past the Hit marker
			local plain, same = swing(false, 14)
			eq(arm(character), arm(same), "the same swing until the answer")
			for _ = 1, 4 do
				world.frame()
				plain.frame()
			end
			assert(arm(character) ~= arm(same), "thrown back")
			for _ = 1, 20 do
				world.frame()
			end
			eq(world.posed(character), false, "over after the recoil")
			local early, earlyBody = swing(true, 2)
			local control, controlBody = swing(false, 2)
			early.frame()
			control.frame()
			eq(arm(earlyBody), arm(controlBody), "a late answer of the last swing leaves the new one alone")
		end,
	},
}

return cases
