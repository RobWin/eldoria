--!strict
-- Incoming-damage hook (SurvivorCore systems/IncomingDamage) plus source-text guards for its callers.
-- Armor reduces only damage a player receives. Runtime behaviour is not verified in a Studio playtest.
-- Subject: { hook = fresh-loadable module, load = () -> module, read = readFile }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function count(text: string, needle: string): number
	local n, from = 0, 1
	while true do
		local i = string.find(text, needle, from, true)
		if i == nil then
			return n
		end
		n += 1
		from = i + #needle
	end
end

local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"
local COMBAT = "src/shared/SurvivorCore/systems/Combat.luau"
local MODULE = "src/shared/SurvivorCore/systems/IncomingDamage.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"

local cases: { Case } = {
	{
		name = "IncomingDamage: no hook is identity; set(nil) resets",
		run = function(s)
			local m = s.load()
			expect(m.apply({}, 10, "mob") == 10, "identity")
			m.set(function()
				return 1
			end)
			expect(m.apply({}, 10, "mob") == 1, "hook active")
			m.set(nil)
			expect(m.apply({}, 10, "mob") == 10, "reset to identity")
		end,
	},
	{
		name = "IncomingDamage: the hook receives player, raw, source, attacker position, direction and mob (nil when unknown)",
		run = function(s)
			local m = s.load()
			local player, position = {}, {}
			local seen: any = nil
			m.set(function(...: any)
				seen = table.pack(...)
				return 0
			end)
			expect(m.apply(player, 10, "mob", position) == 0, "hook result")
			expect(seen[1] == player and seen[2] == 10 and seen[3] == "mob", "player, raw, source")
			expect(seen[4] == position, "attacker position")
			m.apply(player, 10, "mob")
			expect(seen[4] == nil, "unknown attacker")
			expect(seen[5] == nil, "no direction")
			m.apply(player, 10, "melee", position, "overhead")
			expect(seen[4] == position and seen[5] == "overhead", "attack direction as the 5th argument")
			expect(seen[6] == nil, "no mob")
			local mob = {}
			m.apply(player, 10, "mob", position, nil, mob)
			expect(seen[5] == nil and seen[6] == mob and seen[7] == nil, "the mob as the 6th argument")
			m.apply(player, 10, "mob", position, nil, mob, "heavy")
			expect(seen[7] == "heavy", "the tier as the 7th argument")
			-- Both callers pass the ATTACKER's position, never the victim's.
			expect(
				count(
					s.read(MOBS),
					'local source, from = "mob", root and root.Position\n\tif shot then\n\t\tsource, from = shot.source, shot.origin\n\tend\n\tlocal dealt = IncomingDamage.apply(target, attackDamage, source, from, direction, s.model, tier)'
				) == 1,
				"Mobs"
			)
			local combat = s.read(COMBAT)
			expect(count(combat, "local attackerRoot = playerRoot(attacker)") == 1, "Combat attacker root")
			expect(
				count(combat, "IncomingDamage.apply(victim, damage, source, from, direction, nil, tier)") == 1,
				"Combat"
			)
		end,
	},
	{
		name = "IncomingDamage: result is clamped to [0, raw]",
		run = function(s)
			local m = s.load()
			m.set(function()
				return -5
			end)
			expect(m.apply({}, 10, "x") == 0, "below zero -> 0")
			m.set(function()
				return 99
			end)
			expect(m.apply({}, 10, "x") == 10, "above raw -> raw")
			m.set(function(_: any, raw: number)
				return raw * 0.5
			end)
			expect(m.apply({}, 10, "x") == 5, "in range kept")
		end,
	},
	{
		name = "IncomingDamage: NaN, inf, non-number and raising hooks return raw",
		run = function(s)
			local m = s.load()
			for _, bad in { 0 / 0, math.huge, -math.huge, "7", true } :: { any } do
				m.set(function(): any
					return bad
				end)
				expect(m.apply({}, 10, "x") == 10, "bad result " .. tostring(bad))
			end
			m.set(function(): any
				error("boom")
			end)
			expect(m.apply({}, 10, "x") == 10, "raising hook")
		end,
	},
	{
		name = "IncomingDamage: the outcome is passed on; unknown answers and every fallback to raw are a hit",
		run = function(s)
			local m = s.load()
			local amount: any, answer: any = 0, nil
			local function both(raw: any): string
				local dealt, outcome = m.apply({}, raw, "x")
				return tostring(dealt) .. " " .. tostring(outcome)
			end
			expect(both(10) == "10 hit", "no hook")
			m.set(function(): (any, any)
				return amount, answer
			end)
			for _, outcome in ipairs({ "hit", "blocked", "guardBreak", "dodged" }) do
				answer = outcome
				expect(both(10) == "0 " .. outcome, outcome)
			end
			for _, bad in ipairs({ "x", 5, true, {} } :: { any }) do
				answer = bad
				expect(both(10) == "0 hit", "unknown answer")
			end
			answer = nil
			expect(both(10) == "0 hit", "a hook with one result")
			amount, answer = "7", "blocked"
			expect(both(10) == "10 hit", "an unusable number deals raw, so it was a hit")
			amount = 0
			expect(both(0) == "0 hit" and both(-3) == "-3 hit", "raw that skips the hook")
			m.set(function()
				error("boom")
			end)
			expect(both(10) == "10 hit", "raising hook")
		end,
	},
	{
		name = "IncomingDamage: invalid raw and nil player skip the hook",
		run = function(s)
			local m = s.load()
			local calls = 0
			m.set(function()
				calls += 1
				return 1
			end)
			expect(m.apply({}, 0, "x") == 0, "zero raw")
			expect(m.apply({}, -3, "x") == -3, "negative raw")
			expect(m.apply({}, math.huge, "x") == math.huge, "inf raw")
			local nan = m.apply({}, 0 / 0, "x")
			expect(nan ~= nan, "nan raw returned")
			expect(m.apply({}, "9", "x") == "9", "non-number raw")
			expect(m.apply(nil, 10, "x") == 10, "nil player")
			expect(calls == 0, "hook never called for invalid input")
		end,
	},
	{
		name = "IncomingDamage: set rejects anything but a function or nil",
		run = function(s)
			local m = s.load()
			for _, bad in { 5, "f", {}, true } :: { any } do
				expect(not pcall(m.set, bad), "set(" .. tostring(bad) .. ") must raise")
			end
		end,
	},
	{
		name = "S3 guards: one apply in landHit before TakeDamage, one in Combat player branch, none in Mobs.damage",
		run = function(s)
			local mobs = s.read(MOBS)
			local landStart = string.find(mobs, "local function landHit", 1, true)
			local landEnd = string.find(mobs, "local function cancelWindup", 1, true)
			expect(landStart ~= nil and landEnd ~= nil, "landHit located")
			local land = string.sub(mobs, landStart :: number, (landEnd :: number) - 1)
			expect(count(land, "IncomingDamage.apply(") == 1, "exactly one apply in landHit")
			expect(
				(string.find(land, "IncomingDamage.apply(", 1, true) :: number)
					< string.find(land, "hum:TakeDamage(", 1, true) :: number,
				"apply before TakeDamage"
			)
			expect(count(land, "hum:TakeDamage(dealt)") == 1, "TakeDamage uses dealt")
			expect(count(mobs, "IncomingDamage.apply(") == 1, "one apply in Mobs")
			local dmgStart = string.find(mobs, "function Mobs.damage", 1, true)
			expect(dmgStart ~= nil, "Mobs.damage located")
			local nextFn = string.find(mobs, "\nfunction Mobs.", (dmgStart :: number) + 1, true) or #mobs
			expect(
				not string.find(string.sub(mobs, dmgStart :: number, nextFn), "IncomingDamage", 1, true),
				"Mobs.damage has no apply"
			)
			local combat = s.read(COMBAT)
			expect(count(combat, "IncomingDamage.apply(") == 1, "exactly one apply in Combat")
			expect(count(combat, "IncomingDamage.apply(victim,") == 1, "player branch only")
			expect(count(combat, "Mobs.damage(hit.model, hit.raw, attacker)") == 1, "mob branch: raw damage")
			expect(count(combat, "hit.hum:TakeDamage(hit.dealt)") == 1, "player branch: mitigated damage")
			expect(count(combat, "TakeDamage(") == 1, "one place that damages")
			expect(not string.find(combat, "wrapDamage", 1, true), "Combat names no wrapDamage")
		end,
	},
	{
		name = "S3 + Movement 2b guards: module is require-free, Port sets the hook once inside startMovement (i-frames before armor), startEquipment only fills armorMitigation, no save writes",
		run = function(s)
			local mod = s.read(MODULE)
			expect(string.sub(mod, 1, 9) == "--!strict", "--!strict")
			for _, needle in { "require(", "game:", "game.", "script.", "script,", "task.", "wait(", "\r" } do
				expect(not string.find(mod, needle, 1, true), "IncomingDamage contains " .. needle)
			end
			local port = s.read(PORT)
			expect(count(port, "IncomingDamage).set(") == 1, "one set in the Port")
			local function fnBody(header: string): string
				local a = string.find(port, header, 1, true)
				expect(a ~= nil, "missing " .. header)
				local b = string.find(port, "\nfunction Port.", (a :: number) + 1, true) or #port
				return string.sub(port, a :: number, b)
			end
			-- Movement 2b: the single hook lives in startMovement (which boots BEFORE startEquipment and
			-- halts the server when it fails); i-frames return 0 before armor runs.
			local movement = fnBody("function Port.startMovement()")
			expect(
				count(
					movement,
					"require(root.systems.IncomingDamage).set(function(player, raw, src, attackerPosition, direction, ...)"
				) == 1,
				"set inside startMovement"
			)
			local hookAt = string.find(movement, "IncomingDamage).set(", 1, true) :: number
			local dodgeAt = string.find(
				movement,
				'if movement.isDodging(player) then\n\t\t\t\ttellVictim(player, raw, 0, "dodged", attackerPosition)\n\t\t\t\treturn 0, "dodged"\n',
				hookAt,
				true
			)
			local armorAt = string.find(movement, "local dealt = armorMitigation(player, raw)", hookAt, true)
			local startAt = string.find(movement, "movement.start()", 1, true)
			local blockAt = string.find(
				movement,
				"local guard, broke, through = movement.tryBlock(player, raw, attackerPosition, direction, src)\n\t\t\tif guard then\n",
				hookAt,
				true
			)
			-- The shield wear in between is in a pcall and has no way out of its own: the block always ends in this return.
			local blockEnd = string.find(
				movement,
				"\n\t\t\t\treturn passed, outcome\n\t\t\tend\n\t\t\tlocal dealt = armorMitigation(player, raw)",
				blockAt,
				true
			)
			-- The victim's message has its own pcall: a raise in the hook would deal the raw damage.
			expect(count(movement, "pcall(Combat.tellVictim,") == 1, "guarded message")
			expect(count(movement, "Combat.tellVictim") == 2, "named only there and in its comment")
			expect(blockEnd ~= nil, "a blocked hit returns what passed the guard")
			expect(
				count(string.sub(movement, blockAt :: number, blockEnd :: number), "return") == 0,
				"no other return in the block branch"
			)
			expect(
				dodgeAt ~= nil
					and blockAt ~= nil
					and armorAt ~= nil
					and dodgeAt < blockAt
					and blockAt < armorAt,
				"dodging, then the shield block, return before armor"
			)
			expect(startAt ~= nil and hookAt < startAt, "hook installed before Movement.start")
			-- startEquipment only fills the armor half (byte-identical mitigation) and resets it on failure.
			local equip = fnBody("function Port.startEquipment")
			expect(not string.find(equip, "IncomingDamage", 1, true), "startEquipment never touches the slot")
			expect(
				string.find(
					equip,
					"armorMitigation = function(p, raw)\n\t\t\tif not ready(p) or owned == nil then\n\t\t\t\treturn raw\n\t\t\tend\n\t\t\treturn core.mitigate(raw, owned.totalArmor(p))\n\t\tend",
					1,
					true
				) ~= nil,
				"armor mitigation unchanged"
			)
			expect(
				string.find(equip, "equipment = nil\n\t\tarmorMitigation = noArmor", 1, true) ~= nil,
				"failed startEquipment resets armor to identity"
			)
			expect(count(port, "armorMitigation = ") == 3, "declare, fill, reset only")
			expect(
				string.find(
					port,
					"local function noArmor(_p, raw)\n\treturn raw\nend\nlocal armorMitigation = noArmor",
					1,
					true
				) ~= nil,
				"identity until equipment starts"
			)
			local server = s.read("src/server/EldoriaServer.server.luau")
			local _, binds = string.gsub(server, 'Instance.new%("BindableFunction"%)', "")
			-- The fourth is the Studio-only test enemy spawn of the weapon picker.
			expect(binds == 4, "four BindableFunctions")
			for _, text in { mod, s.read(MOBS), s.read(COMBAT), port } do
				for _, banned in { "SetAsync", "UpdateAsync", "RemoveAsync" } do
					expect(not string.find(text, banned, 1, true), "save write " .. banned)
				end
			end
		end,
	},
}

return cases
