--!strict
-- Shield block (Combat 3), pure half: BlockRules with a fake clock (plain numbers), the vendor BlockProvider
-- slot, source guards, and the client script EldoriaBlock run against fakes. The server behaviour through
-- the real Movement, Port and equipment is in PortMovementCases.
-- Subject: { rules = BlockRules, loadProvider = () -> BlockProvider (fresh), read = readFile, fakes =
-- RobloxFakes, load(path, env) -> module }.
type Case = { name: string, run: (any) -> () }

local InputFakes = require("./InputFakes") :: any

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function noop() end

-- Runs the real client script; client.sent lists every BlockIntent payload.
local function newClient(s: any): any
	local F = s.fakes
	local client: any = { sent = {}, textBox = nil }
	local remote = F.newRemoteEvent("BlockIntent")
	function remote.FireServer(_: any, ...: any)
		table.insert(client.sent, table.pack(...))
	end
	local folder = F.newFolder("SurvivorCoreRemotes")
	folder:add(remote)
	local world = F.newEnvironment(nil, nil, { SurvivorCoreRemotes = folder })
	client.world = world
	client.player = F.newPlayer("Local")
	world.players.LocalPlayer = client.player
	local input: any = {
		GetFocusedTextBox = function(): any
			return client.textBox
		end,
	}
	for _, name in ipairs({ "InputBegan", "InputEnded", "WindowFocusReleased", "TextBoxFocused" }) do
		input[name] = F.newSignal()
	end
	client.input = input
	local env = table.clone(world.env)
	env.Enum = {
		UserInputType = { MouseButton1 = "MB1", MouseButton2 = "MB2", Keyboard = "KB", Gamepad1 = "GP" },
		KeyCode = { Unknown = "Unknown" },
	}
	env.game = {
		GetService = function(_: any, name: string): any
			return if name == "UserInputService" then input else world.env.game:GetService(name)
		end,
	}
	-- The input layer itself is tested in InputMapCases; here only its panel rule and the action "block".
	client.pad = InputFakes.stub({
		panelOpen = function(): boolean
			for _, panel in ipairs(world.collectionService:GetTagged("EldoriaCursorPanel")) do
				if panel.Visible then
					return true
				end
			end
			return false
		end,
	})
	env.script = { Parent = F.treeNode({}) }
	env.require = F.makeRequire({ EldoriaInput = client.pad }, "Block")
	env.warn = noop
	s.load("src/client/EldoriaBlock.client.luau", env)
	client.mouse = { UserInputType = "MB2", KeyCode = "Unknown" }
	function client.expectSent(values: { boolean }, label: string)
		expect(#client.sent == #values, label .. ": sent " .. #client.sent)
		for index, value in ipairs(values) do
			expect(client.sent[index].n == 1 and client.sent[index][1] == value, label .. " #" .. index)
		end
	end
	return client
end

local cases: { Case } = {
	{
		name = "BlockRules: DEFAULTS are the planned values; validate rejects bad, unknown and out-of-range fields",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			expect(d.raiseSeconds == 0.15 and d.arcDegrees == 120, "raise 0.15 s, arc 120")
			expect(
				d.energyPerDamage == 1 and d.breakSeconds == 1 and d.speedMult == 0.5,
				"cost, break, speed"
			)
			expect(d.minRaiseEnergy == 20, "20 Energy to raise")
			expect(#R.validate(d) == 0, "defaults valid")
			expect(R.validate(nil)[1] == "not-a-table", "not a table")
			for _, change in
				ipairs({
					{ "arcDegrees", 361 :: any, "out-of-range:arcDegrees" },
					{ "raiseSeconds", (0 / 0) :: any, "invalid:raiseSeconds" },
					{ "breakSeconds", "1", "invalid:breakSeconds" },
					{ "minRaiseEnergy", 101 :: any, "out-of-range:minRaiseEnergy" },
					{ "minRaiseEnergy", -1 :: any, "out-of-range:minRaiseEnergy" },
					{ "parry", 1 :: any, "unknown-field:parry" },
				} :: { any })
			do
				local c: any = table.clone(d)
				c[change[1]] = change[2]
				local problems = R.validate(c)
				expect(#problems == 1 and problems[1] == change[3], change[3])
			end
		end,
	},
	{
		name = "BlockRules: protects only after the raise time; lowering ends it; raising twice does not restart it",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local st = R.newState()
			expect(not R.isRaised(st) and not R.protects(st, 1e9), "fresh state is lowered")
			expect(not R.isRaised(nil) and not R.protects(nil, 0) and not R.isBroken(nil, 0), "nil state")
			R.raise(st, 10, d)
			expect(R.isRaised(st) and not R.protects(st, 10.14), "still raising")
			R.raise(st, 10.1, d)
			expect(R.protects(st, 10.16), "protects after 0.15 s")
			expect(not R.protects(st, 0 / 0), "NaN clock")
			R.lower(st)
			expect(not R.isRaised(st) and not R.protects(st, 11), "lowered")
			R.raise(st, 11, d)
			expect(not R.protects(st, 11.1), "the raise time starts again")
		end,
	},
	{
		name = "BlockRules: raise attempts are rate limited",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local st = R.newState()
			expect(R.takeAttempt(st, 10, d), "first")
			expect(not R.takeAttempt(st, 10.2, d), "too early")
			expect(R.takeAttempt(st, 10.25, d), "a refused attempt does not extend the wait")
			expect(not R.takeAttempt(st, 0 / 0, d), "NaN clock")
		end,
	},
	{
		name = "BlockRules: 120 degree frontal arc, horizontal only, unknown direction is not covered",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local function at(degrees: number, distance: number): boolean
				local a = math.rad(degrees)
				-- facing -Z, turned by `degrees` around the victim
				return R.inArc(0, -1, math.sin(a) * distance, -math.cos(a) * distance, d)
			end
			for _, degrees in ipairs({ 0, 30, -59, 59, 60, -60 } :: { number }) do
				expect(at(degrees, 0.5) and at(degrees, 50), "covered at " .. degrees)
			end
			for _, degrees in ipairs({ 61, -61, 90, 180 } :: { number }) do
				expect(not at(degrees, 0.5) and not at(degrees, 50), "open at " .. degrees)
			end
			expect(not R.inArc(0, -1, 0, 0, d), "attacker exactly above")
			expect(not R.inArc(0, 0, 0, -1, d), "no facing")
			expect(not R.inArc(0, -1, 0 / 0, 1, d) and not R.inArc(0, -1, math.huge, 1, d), "non-finite")
		end,
	},
	{
		name = "BlockRules: a blocked hit costs its raw damage; using up the Energy breaks the guard for 1 s",
		run = function(s)
			local R, d = s.rules, s.rules.DEFAULTS
			local st = R.newState()
			R.raise(st, 10, d)
			local cost, broke = R.absorb(st, 11, 30, 18, d)
			expect(cost == 18 and broke == false and R.isRaised(st), "guard holds")
			expect(not R.isBroken(st, 11), "not broken")
			cost, broke = R.absorb(st, 12, 12, 12, d)
			expect(cost == 12 and broke == true, "exactly 0 left breaks")
			expect(not R.isRaised(st) and R.isBroken(st, 12.99) and not R.isBroken(st, 13), "down for 1 s")
		end,
	},
	{
		name = "BlockProvider: empty and failing answers fail closed; set validates; set(nil) clears",
		run = function(s)
			local P = s.loadProvider()
			expect(P.get() == nil and P.hasShield({}) == false, "nothing installed")
			local answer: any = true
			P.set(s.rules, s.rules.DEFAULTS, function(): any
				return answer
			end)
			local rules, cfg = P.get()
			expect(rules == s.rules and cfg == s.rules.DEFAULTS and P.hasShield({}), "installed")
			answer = "yes"
			expect(P.hasShield({}) == false, "only exactly true")
			expect(not pcall(P.set, {}, {}, noop), "missing functions raise")
			expect(not pcall(P.set, s.rules, s.rules.DEFAULTS, nil), "missing hasShield raises")
			expect(P.get() == s.rules, "failed set keeps the previous rules")
			P.set(s.rules, s.rules.DEFAULTS, function()
				error("owner bug")
			end)
			expect(P.hasShield({}) == false, "error = no shield")
			P.set(nil)
			expect(P.get() == nil and P.hasShield({}) == false, "cleared")
		end,
	},
	{
		name = "BlockProvider.setDirectional: guard fails closed, needs a kind and an identity; off = the shield question",
		run = function(s)
			local P = s.loadProvider()
			expect(P.guard({}) == nil and P.directionalRules() == nil, "nothing installed")
			P.set(s.rules, s.rules.DEFAULTS, function()
				return true
			end)
			local kind, key = P.guard({})
			expect(kind == "shield" and key == "shield", "off: hasShield alone")
			local rules: any = {}
			expect(not pcall(P.setDirectional, rules, noop), "missing functions raise")
			for _, name in ipairs({
				"newState",
				"raise",
				"lower",
				"protects",
				"mirror",
				"guardThrough",
			}) do
				rules[name] = noop
			end
			expect(not pcall(P.setDirectional, rules, nil), "missing guard raises")
			local answer: any = { "sword", "weapon1:a" }
			P.setDirectional(rules, function(): (any, any)
				return answer[1], answer[2]
			end)
			kind, key = P.guard({})
			expect(kind == "sword" and key == "sword:weapon1:a" and P.directionalRules() == rules, "sword")
			for _, bad in
				ipairs({ {}, { "sword" }, { "axe", "weapon1:a" }, { "shield", 1 :: any } } :: { any })
			do
				answer = bad
				expect(P.guard({}) == nil, "malformed answer")
			end
			P.setDirectional(rules, function()
				error("owner bug")
			end)
			expect(P.guard({}) == nil, "error = no guard, the shield question is not asked")
			expect(P.attackDirection({}) == nil, "nothing to ask")
			expect(not pcall(P.setDirectional, rules, noop, "left"), "malformed attack function raises")
			local attack: any = "left"
			P.setDirectional(rules, noop, function(): any
				return attack
			end)
			expect(P.attackDirection({}) == "left", "attack direction")
			attack = 1
			expect(P.attackDirection({}) == nil, "malformed direction")
			P.setDirectional(rules, noop, function()
				error("owner bug")
			end)
			expect(P.attackDirection({}) == nil, "error = no direction")
			P.setDirectional(nil)
			expect(P.guard({}) == "shield" and P.directionalRules() == nil, "cleared")
			expect(P.attackDirection({}) == nil, "cleared too")
		end,
	},
	{
		name = "BlockRules: a free block never breaks, also at 0 Energy; a paid one still does",
		run = function(s)
			local R = s.rules
			local cfg = table.clone(R.DEFAULTS)
			cfg.energyPerDamage, cfg.minRaiseEnergy = 0, 0
			expect(#R.validate(cfg) == 0, "valid")
			local state = R.newState()
			R.raise(state, 0, cfg)
			local cost, broke = R.absorb(state, 1, 0, 1000, cfg)
			expect(cost == 0 and broke == false and R.isRaised(state), "free")
			expect(not R.isBroken(state, 1), "not broken")
			cost, broke = R.absorb(state, 1, 0, 0, R.DEFAULTS)
			expect(cost == 0 and broke == true, "legacy rule unchanged at 0 Energy")
		end,
	},
	{
		name = "BlockRules and BlockProvider source: no requires, no Instances, no services, no clock",
		run = function(s)
			for _, path in ipairs({
				"src/shared/Eldoria/BlockRules.luau",
				"src/shared/SurvivorCore/systems/BlockProvider.luau",
			}) do
				local text = s.read(path)
				expect(string.sub(text, 1, 9) == "--!strict", path .. " --!strict")
				for _, needle in ipairs({
					"require(",
					"game:",
					"script.",
					"workspace",
					"Instance.new",
					"GetService",
					"os.clock",
					"task.",
				}) do
					expect(not string.find(text, needle, 1, true), path .. " must not use " .. needle)
				end
			end
		end,
	},
	{
		name = "EldoriaBlock client: right mouse or L2 held sends one boolean per change",
		run = function(s)
			local c = newClient(s)
			c.input.InputBegan:Fire({ UserInputType = "MB1", KeyCode = "Unknown" }, false)
			c.input.InputBegan:Fire(c.mouse, true) -- processed by the UI
			c.textBox = {}
			c.input.InputBegan:Fire(c.mouse, false) -- typing
			c.textBox = nil
			c.expectSent({}, "ignored presses")
			c.input.InputBegan:Fire(c.mouse, false)
			c.pad.press("block")
			c.input.InputEnded:Fire(c.mouse)
			c.expectSent({ true }, "still held by the trigger")
			c.pad.release("block")
			c.pad.release("block", true)
			c.expectSent({ true, false }, "released once")
			expect(c.world.runService.Heartbeat:connectionCount() == 0, "no watch while released")
		end,
	},
	{
		name = "EldoriaBlock client: focus loss, text box, open panel, death and respawn release; a new press is needed",
		run = function(s)
			local F = s.fakes
			local c = newClient(s)
			local panel = {
				Visible = false,
				IsA = function(): boolean
					return true
				end,
			}
			c.world.collectionService:AddTag(panel, "EldoriaCursorPanel")
			local humanoid = F.newHumanoid()
			c.world.players:spawn(c.player, F.newCharacter(humanoid))
			local expected = {}
			local function check(label: string, release: () -> ())
				c.input.InputBegan:Fire(c.mouse, false)
				table.insert(expected, true)
				c.world.runService:step(0.1)
				c.expectSent(expected, label .. " held")
				release()
				table.insert(expected, false)
				c.expectSent(expected, label)
				c.world.runService:step(0.1)
				c.input.InputEnded:Fire(c.mouse)
				c.expectSent(expected, label .. " stays released")
			end
			check("focus", function()
				c.input.WindowFocusReleased:Fire()
			end)
			check("text box", function()
				c.input.TextBoxFocused:Fire()
			end)
			check("panel", function()
				panel.Visible = true
				c.world.runService:step(0.1)
			end)
			c.input.InputBegan:Fire(c.mouse, false)
			c.expectSent(expected, "no block with an open panel")
			panel.Visible = false
			check("death", function()
				humanoid:kill()
			end)
			check("respawn", function()
				c.world.players:spawn(c.player, F.newCharacter(F.newHumanoid()))
			end)
		end,
	},
}

return cases
