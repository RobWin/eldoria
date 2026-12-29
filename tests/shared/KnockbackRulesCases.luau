--!strict
-- Knockback: how far which weapon pushes (KnockbackRules), and the way of a hit from the hook of the server script through
-- the Port and vendor Mobs to the enemy's brain, with the real source pieces on fakes. What the brain does with a push:
-- EnemyMindCases. Subject: { load, items, read, piece = (source, environment) -> result }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- From the first `from` to the next `to`, both included.
local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	expect(first, "not found: " .. from)
	local _, last = string.find(text, to, first :: number, true)
	expect(last, "no end of: " .. from)
	return string.sub(text, first :: number, last :: number)
end

-- The hook of the server script on fakes: hit(ctx) returns the pushes it asked for.
local function hook(s: any): (any) -> { any }
	local block = slice(s.read(SERVER), "-- Knockback: a melee hit", "\nend\n")
	local registered: { any } = {}
	local pushes: { any } = {}
	s.piece(block, {
		SurvivorCorePort = {
			onCombatHit = function(fn: any): boolean
				table.insert(registered, fn)
				return true
			end,
			pushEnemy = function(victim: any, from: any, studs: any, force: any)
				table.insert(pushes, { victim = victim, from = from, studs = studs, force = force })
				return victim == "goblin"
			end,
		},
		ItemData = s.items,
		KnockbackRules = s.load(),
		type = type,
		warn = function(text: any)
			error(text)
		end,
	})
	expect(#registered == 1, "one hook")
	return function(ctx: any): { any }
		table.clear(pushes)
		registered[1](ctx)
		return table.clone(pushes)
	end
end

local function attacker(root: any): any
	local character: any = {}
	function character.FindFirstChild(_self: any, name: string): any
		return if name == "HumanoidRootPart" then root else nil
	end
	return { Character = character }
end

local cases: { Case } = {
	{
		name = "knockback rules: studs per weapon type, nothing for bows, staffs and unknown ones, a throw is stronger",
		run = function(s)
			local K = s.load()
			for weaponType, studs in pairs({
				dagger = 1.5,
				sword = 2,
				spear = 2,
				axe = 2.5,
				hammer = 4,
				bow = 0,
				crossbow = 0,
				staff = 0,
				pickaxe = 0,
			}) do
				expect(K.studs(weaponType, "melee") == studs, weaponType)
			end
			expect(K.studs(nil, "melee") == 0 and K.studs(nil, "throw") == 0 and K.studs(5, "melee") == 0)
			expect(K.studs("spear", "throw") == 3 and K.studs("spear", "melee") == 2, "a throw is stronger")
			expect(K.studs("sword", "throw") == 0, "only spears are thrown")
			for _, source in ipairs({ "bow", "spell", "" }) do
				expect(K.studs("hammer", source) == 0, "source " .. source)
			end
			expect(K.studs("hammer", nil) == 0, "no source")
		end,
	},
	{
		name = "knockback rules: never above the cap, off with one switch, limits that fit together",
		run = function(s)
			local K = s.load()
			K.MELEE.hammer = 50
			expect(K.studs("hammer", "melee") == K.MAX_STUDS and K.MAX_STUDS == 4, "cap")
			for _, list in ipairs({ s.load().MELEE, s.load().THROWN }) do
				for weaponType, studs in pairs(list) do
					expect(studs >= K.MIN_STUDS and studs <= K.MAX_STUDS, weaponType .. " within the limits")
				end
			end
			expect(K.MAX_STUDS / K.SPEED <= K.SHOVE_SECONDS, "the longest push fits into its time")
			expect(K.IMMUNE_SECONDS >= 1, "the quickest weapons must not hold an enemy in place")
			expect(s.load().ENABLED == true, "on")
			K.ENABLED = false
			expect(K.studs("hammer", "melee") == 0 and K.studs("spear", "throw") == 0, "off")
		end,
	},
	{
		name = "knockback hook: a hit on a surviving enemy pushes it away from the attacker, by the weapon's type",
		run = function(s)
			local hit = hook(s)
			local root = { Position = "place of the attacker" }
			local function ctx(weapon: any, source: string, left: any, by: any): any
				return {
					attacker = by or attacker(root),
					victim = "goblin",
					weapon = weapon,
					source = source,
					victimHpLeft = left,
				}
			end
			local swing = hit(ctx("SwordHumanArming", "melee", 5))
			expect(#swing == 1 and swing[1].victim == "goblin" and swing[1].studs == 2, "sword")
			expect(swing[1].from == root.Position, "from the attacker")
			for _, victim in ipairs({ "goblin", "troll" }) do
				local seen = ctx("SwordHumanArming", "melee", 5)
				seen.victim = victim
				hit(seen)
				expect(seen.shoved == (victim == "goblin"), "Combat learns whether it was pushed")
			end
			expect(swing[1].force == false, "an ordinary hit respects the immunity")
			for step = 1, 3 do
				local blow = ctx("SwordHumanArming", "melee", 5)
				blow.comboStep, blow.comboLast = step, step == 3
				local pushes = hit(blow)
				expect(#pushes == (if step == 3 then 1 else 0), "combo blow " .. step)
				expect(step < 3 or (pushes[1].force == true and pushes[1].studs == 2), "the last one always")
				expect(blow.shoved == (if step == 3 then true else nil), "shoved " .. step)
			end
			expect(hit(ctx("SpearHuman", "throw", 5))[1].studs == 3, "thrown spear")
			expect(hit(ctx("SpearHuman", "melee", 5))[1].studs == 2, "spear thrust")
			expect(hit(ctx("HammerOrcMaul", "melee", 5))[1].studs == 4, "hammer")
			expect(#hit(ctx("SwordHumanArming", "melee", 0)) == 0, "not on a killing blow")
			expect(#hit(ctx("SwordHumanArming", "melee", nil)) == 0, "unknown health")
			expect(#hit(ctx("SwordHumanArming", "melee", 0 / 0)) == 0, "NaN health")
			expect(#hit(ctx("SwordHumanArming", "bow", 5)) == 0, "no push by arrows")
			expect(
				#hit(ctx("NoSuchItem", "melee", 5)) == 0 and #hit(ctx("Wood", "melee", 5)) == 0,
				"no weapon"
			)
			expect(#hit(ctx("SwordHumanArming", "melee", 5, { Character = nil })) == 0, "no character")
			expect(#hit(ctx("SwordHumanArming", "melee", 5, attacker(nil))) == 0, "no root")
		end,
	},
	{
		name = "knockback in Mobs: only a living hostile mob, and a mistake of the brain stops no hit",
		run = function(s)
			local mobs = s.read(MOBS)
			local source = "local Mobs, brain, activeMobs, warn = ...\n"
				.. slice(mobs, "local function think(", "\nend\n")
				.. slice(mobs, "function Mobs.push(", "\nend\n")
				.. "return Mobs"
			local asked, warnings = {}, 0
			local broken = false
			local answer: any = true
			local active: { [any]: any } = {}
			local module = s.piece("return function(...)\n" .. source .. "\nend", {
				pcall = pcall,
				tostring = tostring,
			})(
				{},
				{
					push = function(model: any, from: any, studs: any)
						if broken then
							error("mistake")
						end
						table.insert(asked, { model = model, from = from, studs = studs })
						return answer
					end,
				},
				active,
				function()
					warnings += 1
				end
			)
			local function mob(name: string, faction: string, health: number, dead: boolean?): boolean
				active[name] = { faction = faction, humanoid = { Health = health }, dead = dead == true }
				return module.push(name, "from", 2)
			end
			expect(mob("orc", "hostile", 10) == true, "pushed")
			expect(
				#asked == 1 and asked[1].model == "orc" and asked[1].from == "from" and asked[1].studs == 2
			)
			expect(mob("deer", "passive", 10) == false, "deer")
			expect(mob("cow", "neutral", 10) == false, "cow")
			expect(mob("dying", "hostile", 0) == false, "dying")
			expect(mob("dead", "hostile", 10, true) == false, "dead")
			expect(module.push("player", "from", 2) == false, "player")
			expect(#asked == 1, "nobody else")
			for _, no in ipairs({ false, "yes" } :: { any }) do
				answer = no
				expect(module.push("orc", "from", 2) == false, "the brain refused")
			end
			broken = true
			expect(module.push("orc", "from", 2) == false, "a mistake is not a push")
			expect(warnings == 1, "reported, not thrown")
		end,
	},
	{
		name = "knockback wiring: its own hook after the wear hook, no yield, one way from Port to brain, damage untouched",
		run = function(s)
			local server, port, mobs = s.read(SERVER), s.read(PORT), s.read(MOBS)
			local block = slice(server, "-- Knockback: a melee hit", "\nend\n")
			expect(has(block, "if\n\tnot SurvivorCorePort.onCombatHit(function(ctx)"), "on its own")
			expect(not has(block, "weaponStore"), "works without weapon records")
			expect(has(block, "ctx.victimHpLeft > 0"), "not on a killing blow")
			for _, word in ipairs({ "task.", "wait(", "WaitForChild", "InvokeClient", "Async" }) do
				expect(not has(block, word), "must not yield: " .. word)
			end
			local wear = string.find(server, "weaponStore.wearHit(ctx)", 1, true) :: number
			expect(wear < string.find(server, block, 1, true) :: number, "after the wear hook")
			expect(has(port, "function Port.pushEnemy(model, from, studs, force)"), "port")
			expect(has(port, "return Mobs.push(model, from, studs, force) == true"), "port to Mobs")
			expect(has(mobs, 'think("push", model, from, studs, force == true)'), "through think")
			expect(has(mobs, "function Mobs.damage(model: Model, amount: number, source: Player?): boolean"))
			local host = s.read("src/server/EnemyHost.luau")
			expect(
				has(
					host,
					"push = function(model: Model, from: Vector3, studs: number, force: boolean?): boolean"
				)
					and has(host, "return brain.push(model, plain(from), studs, force)")
					and has(host, "interrupt = brain.interrupt,"),
				"the host exposes it"
			)
			for _, word in ipairs({ "ApplyImpulse", "LinearVelocity.new", '"LinearVelocity"' }) do
				expect(not has(host, word) and not has(mobs, word), "the brain moves the body: " .. word)
			end
		end,
	},
}

return cases
