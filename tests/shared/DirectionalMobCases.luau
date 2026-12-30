--!strict
-- Directional mobs, Studio-only prototype (docs/DIRECTIONAL-MELEE.md): the real enemy mind in EnemyWorld, the real blow
-- of vendor Mobs with the real IncomingDamage, and the real client arrow on fakes. No Studio execution.
-- Subject: { moves, world, rules, windup, incoming = () -> fresh module, roblox, read, piece }.
type Case = { name: string, run: (any) -> () }

local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"
local CLIENT = "src/client/EldoriaAttackDirection.client.luau"
local TEMPLATES = { "Bandit", "Skeleton", "Orc Raider", "Goblin", "Wolf", "Elf Rogue" }

local function expect(condition: any, message: string)
	assert(condition, message)
end

local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	assert(first, "missing: " .. from)
	local last = string.find(text, to, first, true)
	assert(last, "missing end of: " .. from)
	return string.sub(text, first, last - 1)
end

local function fight(s: any, template: string, seed: number, directional: any): any
	local world = s.world({ seed = seed, directional = directional })
	world.enemy(template, 0, 0, {
		post = { x = 0, y = 0, z = 0, radius = 200, duty = "wander", loop = true },
	})
	world.player(5, 0)
	world.run(60, function() end)
	return world
end

-- The real blow of Mobs on fakes: { Mobs, model, log, land(), player, dealt }.
local function mob(s: any): any
	local V, C = s.roblox.Vector3, s.roblox.CFrame
	local h: any = { log = {}, incoming = s.incoming(), dealt = {} }
	local pending: any = nil
	h.model = { Parent = {} }
	function h.model.SetAttribute(_: any, name: string, value: any)
		table.insert(h.log, name .. "=" .. tostring(value))
	end
	local root = { Position = V.new(0, 3, 0), CFrame = { LookVector = V.new(0, 0, -1) } }
	local humanoid = { Health = 100 }
	function humanoid.TakeDamage(_: any, amount: number)
		table.insert(h.dealt, amount)
	end
	local character: any = {}
	function character.FindFirstChildOfClass(_: any, _class: string): any
		return humanoid
	end
	function character.FindFirstChild(_: any, _name: string): any
		return { Position = V.new(0, 3, -4) }
	end
	h.player = { Character = character }
	local state = {
		model = h.model,
		mobType = "Bandit",
		humanoid = { Health = 50 },
		attackRange = 6,
		attackWindup = 0.35,
		attackReach = 2,
		attackDamage = 10,
	}
	local source = slice(s.read(MOBS), "-- Damage the target and fire", "function Mobs.isStriking(")
	-- Only the look through the world is replaced.
	local before = slice(source, "-- Damage the target and fire", "-- Whether a blow gets from one root")
	local after = string.sub(source, string.find(source, "-- Whether a wind-up lands on", 1, true) :: number)
	h.Mobs =
		s.piece(before .. "local function nothingBetween() return true end\n" .. after .. "\nreturn Mobs", {
			Mobs = {},
			activeMobs = { [h.model] = state },
			mobRoot = function()
				return root
			end,
			playMobAnim = function() end,
			AttackWindup = s.windup,
			IncomingDamage = h.incoming,
			Hooks = {
				run = function(name: string)
					table.insert(h.log, name)
				end,
			},
			Reactions = { run = function() end },
			EventBridge = { fire = function() end },
			Players = {
				GetPlayers = function()
					return { h.player }
				end,
			},
			Workspace = {
				GetServerTimeNow = function()
					return 7
				end,
			},
			task = {
				delay = function(_seconds: number, fn: any, ...: any)
					local args = table.pack(...)
					pending = function()
						fn(table.unpack(args, 1, args.n))
					end
				end,
			},
			Vector3 = V,
			CFrame = {
				lookAt = function()
					return { LookVector = V.new(0, 0, -1) }
				end,
				new = C.new,
			},
		})
	function h.land()
		local run = pending
		pending = nil
		run()
	end
	return h
end

-- The real client script with one enemy: { set(direction, stamp, windup), shown() -> { names }, now, mirrored, expire() }.
local function client(s: any): any
	local h: any = { now = 100, mirrored = 0, delays = {} }
	local boards: { any } = {}
	local changed: any, cancelled: any = nil, nil
	local attributes: any = {}
	local root = { Size = { Y = 2 } }
	function root.FindFirstChild(_: any, name: string): any
		for _, board in ipairs(boards) do
			if board.Name == name and board.Parent == root then
				return board
			end
		end
		return nil
	end
	local model: any = {}
	function model.FindFirstChild(_: any, _name: string): any
		return root
	end
	function model.GetAttribute(_: any, name: string): any
		return attributes[name]
	end
	function model.GetAttributeChangedSignal(_: any, name: string): any
		expect(
			name == "AttackDirectionStamp" or name == "AttackCancelStamp",
			"listens to its own stamp and the cancel: " .. name
		)
		return {
			Connect = function(_: any, fn: any)
				if name == "AttackCancelStamp" then
					cancelled = fn
				else
					changed = fn
				end
			end,
		}
	end
	function h.cancel(stamp: number)
		attributes.AttackCancelStamp = stamp
		cancelled()
	end
	local rules = table.clone(s.rules)
	rules.mirror = function(direction: any): any
		h.mirrored += 1
		return s.rules.mirror(direction)
	end
	local eldoria = {
		WaitForChild = function(_: any, name: string): any
			expect(name == "DirectionalMeleeRules", "requires " .. name)
			return rules
		end,
	}
	local enemies = {
		ChildAdded = { Connect = function() end },
		GetChildren = function()
			return { model }
		end,
	}
	local function plain(...: any): any
		return { ... }
	end
	-- The own character: h.own(name, value) sets one of its attributes.
	local own: any, listeners: any = {}, {}
	local character: any = {
		GetAttribute = function(_: any, name: string): any
			return own[name]
		end,
		GetAttributeChangedSignal = function(_: any, name: string): any
			return {
				Connect = function(_: any, fn: any)
					listeners[name] = fn
				end,
			}
		end,
	}
	function h.own(name: string, value: any)
		own[name] = value
		listeners[name]()
	end
	s.piece(s.read(CLIENT), {
		game = {
			GetService = function(_: any, service: string): any
				if service == "Players" then
					return {
						LocalPlayer = { Character = character, CharacterAdded = { Connect = function() end } },
					}
				end
				return {
					WaitForChild = function()
						return eldoria
					end,
				}
			end,
		},
		workspace = {
			WaitForChild = function()
				return enemies
			end,
			GetServerTimeNow = function()
				return h.now
			end,
		},
		require = function(module: any): any
			return module
		end,
		Instance = {
			new = function(class: string): any
				local made: any = { ClassName = class }
				function made.Destroy(self: any)
					self.Parent = nil
				end
				table.insert(boards, made)
				return made
			end,
		},
		task = {
			delay = function(seconds: number, fn: any, ...: any)
				local args = table.pack(...)
				table.insert(h.delays, seconds)
				h.expire = function()
					fn(table.unpack(args, 1, args.n))
				end
			end,
		},
		Color3 = { fromRGB = plain },
		Vector2 = { new = plain },
		Vector3 = { new = plain },
		UDim2 = { new = plain, fromScale = plain, fromOffset = plain },
	})
	function h.set(direction: any, stamp: any, windup: any)
		attributes.AttackDirection, attributes.AttackDirectionStamp = direction, stamp
		attributes.AttackWindup = windup
		changed()
	end
	-- The arrows on the enemy: { name, x (share of the billboard) }.
	function h.shown(): { any }
		local out = {}
		for _, item in ipairs(boards) do
			local board = item.Parent
			if board and board.ClassName == "BillboardGui" and board.Parent == root and board.Enabled then
				table.insert(out, { name = item.Name, x = item.Position[1] })
			end
		end
		return out
	end
	return h
end

local cases: { Case } = {
	{
		name = "Directional mobs: every move lists real attack directions, a charge comes from the middle only",
		run = function(s)
			for id, move in pairs(s.moves.byId) do
				local seen: any = {}
				expect(#move.directions > 0, id .. ": no direction")
				for _, direction in ipairs(move.directions) do
					expect(s.rules.isDirection(direction), id .. ": " .. tostring(direction))
				end
				for step = 0, 100 do
					seen[s.moves.directionOf(move, step / 100)] = true
				end
				for _, direction in ipairs(move.directions) do
					expect(seen[direction], id .. " never comes from " .. direction)
				end
			end
			local charge = s.moves.byId.charge.directions
			expect(#charge == 1 and charge[1] == "middle", "charge")
		end,
	},
	{
		name = "Directional mobs: off = no direction and no chance used up, whatever is not exactly true",
		run = function(s)
			local real = s.moves.directionOf
			s.moves.directionOf = function(): any
				error("asked for a direction")
			end
			local ok, problem = pcall(function(): any
				local blows, feints = 0, 0
				for _, template in ipairs(TEMPLATES) do
					for _, switch in ipairs({ false, "true", 1 } :: { any }) do
						local world = fight(s, template, 3, switch)
						blows += #world.blows
						feints += #world.feints
						for _, blow in ipairs(world.blows) do
							expect(blow.direction == nil, template .. ": blow")
						end
						for _, feint in ipairs(world.feints) do
							expect(feint.direction == nil, template .. ": feint")
						end
					end
				end
				expect(blows > 50 and feints > 0, "blows " .. blows .. ", feints " .. feints)
				return nil
			end)
			s.moves.directionOf = real
			expect(ok, tostring(problem))
		end,
	},
	{
		name = "Directional mobs: on = every blow, combo blow and feint chooses an allowed direction; the shared rows stay",
		run = function(s)
			local rows: any = {}
			for id, move in pairs(s.moves.byId) do
				rows[id] = table.clone(move)
			end
			local seen: any, mixedTurn, otherSide = {}, false, false
			for _, template in ipairs(TEMPLATES) do
				for seed = 1, 4 do
					local world = fight(s, template, seed, true)
					local last: any = nil
					for _, blow in ipairs(world.blows) do
						expect(
							table.find(blow.move.directions, blow.direction),
							blow.move.id .. ": not allowed"
						)
						seen[blow.direction] = true
						if last and blow.at - last.at < 1.5 and blow.direction ~= last.direction then
							mixedTurn = true
						end
						last = blow
					end
					for _, feint in ipairs(world.feints) do
						expect(table.find(feint.move.directions, feint.direction), "feint")
						for _, blow in ipairs(world.blows) do
							if blow.at > feint.at then
								otherSide = otherSide or blow.direction ~= feint.direction
								break
							end
						end
					end
				end
			end
			expect(seen.left and seen.right and seen.middle, "all three")
			expect(mixedTurn, "a combo chooses per blow")
			expect(otherSide, "the real blow may use another direction than the feint")
			for id, move in pairs(s.moves.byId) do
				for key, value in pairs(move) do
					expect(rows[id][key] == value, id .. "." .. key .. " was written")
				end
			end
		end,
	},
	{
		name = "Directional mobs: Mobs shows direction, then stamp, then begins; the damage hook receives the direction",
		run = function(s)
			for _, direction in ipairs({ "left", "right", "middle", "none" }) do
				for _, sweep in ipairs({ false, true }) do
					local h = mob(s)
					local wanted: string? = if direction == "none" then nil else direction
					local got: any = nil
					h.incoming.set(function(...: any)
						got = table.pack(...)
						return got[2]
					end)
					expect(
						h.Mobs.strike(
							h.model,
							h.player,
							{ id = "quick", sweep = sweep, tier = if sweep then "heavy" else nil },
							wanted
						),
						"begins"
					)
					local shown = table.find(h.log, "AttackDirection=" .. direction)
					local stamp = table.find(h.log, "AttackDirectionStamp=7")
					local lasts = table.find(h.log, "AttackWindup=0.35")
					local hook = table.find(h.log, "mob:windup")
					if wanted then
						expect(
							shown
								and stamp
								and lasts
								and hook
								and lasts < stamp
								and shown < stamp
								and stamp < hook,
							table.concat(h.log, " ")
						)
					else
						expect(
							table.concat(h.log, " ") == "AttackWindup=0.35 AttackMove=quick mob:windup",
							"off: " .. table.concat(h.log, " ")
						)
					end
					h.land()
					expect(got and got[3] == "mob" and got[5] == wanted and got[6] == h.model, "the hook")
					expect(got[7] == (if sweep then "heavy" else nil), "the tier of the move")
					expect(#h.dealt == 1 and h.dealt[1] == 10, "damage")
				end
			end
		end,
	},
	{
		name = "Directional mobs: a feint shows its direction exactly like a strike",
		run = function(s)
			local fake, real = mob(s), mob(s)
			fake.Mobs.feint(fake.model, fake.player, 0.35, "left")
			real.Mobs.strike(real.model, real.player, { id = "strike", windup = 0.35 }, "left")
			local text = table.concat(fake.log, " ")
			expect(text == table.concat(real.log, " "), text)
			expect(string.find(text, "AttackDirection=left", 1, true), text)
		end,
	},
	{
		name = "Directional mobs: the arrow shows the side the blow arrives at, from Rules.mirror, until the blow is decided",
		run = function(s)
			local h = client(s)
			local x = { left = 0.2, right = 0.8, middle = 0.5 }
			for index, direction in ipairs(s.rules.DIRECTIONS) do
				h.now = 100 + index
				h.set(direction, h.now - 0.1, 0.6)
				local shown = h.shown()
				expect(#shown == 1, "one arrow, the old one is gone")
				expect(s.rules.mirror(direction) == shown[1].name, direction .. ": " .. shown[1].name)
				expect(shown[1].x == x[shown[1].name], "on that side of the screen")
				expect(h.mirrored == index, "Rules.mirror once per blow")
				expect(math.abs(h.delays[#h.delays] - 0.5) < 1e-6, "the rest of the wind-up")
			end
			h.expire()
			expect(#h.shown() == 0, "gone when the blow is decided")
			h.set("left", h.now - 1, 0.6)
			expect(#h.shown() == 0, "too late")
			for _, junk in ipairs({ "front", "overhead", 1, false } :: { any }) do
				h.set(junk, h.now, 0.6)
				expect(#h.shown() == 0, "junk: " .. tostring(junk))
			end
			h.set("left", nil, 0.6)
			h.set("left", h.now, nil)
			expect(#h.shown() == 0, "without a time")
			h.set("left", h.now, 0.6)
			expect(#h.shown() == 1, "shown")
			h.cancel(h.now + 0.1)
			expect(#h.shown() == 0, "interrupted")
			h.set("left", h.now + 0.1, 0.6)
			expect(#h.shown() == 0, "a blow up to the cancel")
			h.set("left", h.now + 0.2, 0.6)
			expect(#h.shown() == 1, "the next blow")
		end,
	},
	{
		name = "Directional mobs: the arrow hides while the own guard is up and comes back for the rest of the wind-up",
		run = function(s)
			for name, up in pairs({ EldoriaGuardDir = "front", EldoriaBlocking = true } :: { [string]: any }) do
				local h = client(s)
				h.set("left", h.now, 0.6)
				expect(#h.shown() == 1, "shown")
				h.own(name, up)
				expect(#h.shown() == 0, name .. ": hidden")
				h.set("right", h.now + 0.1, 0.6)
				expect(#h.shown() == 0, name .. ": a new blow too")
				h.own(name, if up == true then false else nil)
				expect(#h.shown() == 1 and h.shown()[1].name == "left", name .. ": back")
				h.expire()
				expect(#h.shown() == 0, "decided")
			end
		end,
	},
	{
		name = "Directional mobs: the switch reaches the mind through the Port and the EnemyHost (source text)",
		run = function(s)
			local port, host =
				s.read("src/server/EldoriaSurvivorCorePort.luau"), s.read("src/server/EnemyHost.luau")
			for _, needle in ipairs({
				"directional = directional == true",
				"mobs.strike(model, player, move, direction)",
				"mobs.feint(model, player, move.windup, direction)",
			}) do
				expect(string.find(host, needle, 1, true), needle)
			end
			expect(string.find(port, "Mobs.setBrain(create(Mobs, directionalMelee))", 1, true), "Port")
		end,
	},
}

return cases
