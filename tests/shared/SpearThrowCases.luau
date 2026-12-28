--!strict
-- Thrown spears (docs/RANGED-ANIMATION.md section 13). Three layers: the pure rules (SpearThrow), the REAL vendor
-- systems/Combat.luau with a recording provider, and a world of the real vendor Inventory, grid, grants, EquipmentOwner,
-- HandTools, weapon records, ground bags and InventoryCommands, joined by Port.dropWorn cut out of the Port and by
-- spillPosition and the provider block cut out of EldoriaServer. Weapons in hand are worn, never in the grid.
-- Lune only: fake clock, characters, Tools and a scene of planes and one box; nothing here ran in Studio.
-- Subject: { spear, path = ShotPath, newCombat, newArcher, newVendor, Vector3, adapter, items = ItemData, gate, owner, grid, grants,
-- equip = EquipmentOwner, equipCore = EquipmentCore, hands = HandTools, commands, service, core, protocol, instances,
-- rules, defs, roblox, read, listAll, load }.
type Case = { name: string, run: (any) -> () }

local SPEAR = "SpearHuman"
local HALBERD = "SpearHalberd"
local SWORD = "SwordHumanArming"
local BOW = "Shortbow"
local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"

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

local function registryDefs(s: any): { [string]: any }
	local byId: { [string]: any } = {}
	for _, def in ipairs((s.adapter.toItemDefs(s.items.Items))) do
		byId[def.id] = def
	end
	return byId
end

-- A model with a Humanoid at `position` (a box of 2 x 6 x 2 studs for the scene below).
local function newVictim(position: any): any
	local hum: any = { Health = 100 }
	function hum.TakeDamage(self: any, damage: number)
		self.Health -= damage
	end
	return {
		hum = hum,
		position = position,
		FindFirstChildOfClass = function(_: any, class: string): any
			return if class == "Humanoid" then hum else nil
		end,
	}
end

--[[
	The scene both raycasts see: ground at y = 0 (scene.ground), a wall at z = scene.wall, one victim box and
	scene.thrower, which only the ray to the ground can meet (`ignore` = its exclude list; the flight has none here).
	Answers like a RaycastResult; the ancestor Model of ground and wall has no Humanoid.
]]
local function newScene(s: any): any
	local scene: any = { ground = true, wall = nil, victim = nil, thrower = nil, rays = {} }
	local house = {
		FindFirstChildOfClass = function(): any
			return nil
		end,
	}
	local function hitOf(model: any, position: any): any
		return {
			Position = position,
			Instance = {
				FindFirstAncestorWhichIsA = function(): any
					return model
				end,
			},
		}
	end
	function scene.cast(from: any, segment: any, ignore: any): any
		table.insert(scene.rays, { from = from, segment = segment })
		local best, model = 2, nil :: any
		if scene.ground and segment.Y < 0 and from.Y >= 0 and from.Y + segment.Y <= 0 then
			best, model = -from.Y / segment.Y, house
		end
		if scene.wall and segment.Z < 0 and from.Z > scene.wall and from.Z + segment.Z <= scene.wall then
			local t = (scene.wall - from.Z) / segment.Z
			if t < best then
				best, model = t, house
			end
		end
		local function body(target: any, position: any)
			for i = 0, 40 do
				local d = from + segment * (i / 40) - position
				if i / 40 < best and math.abs(d.X) <= 1 and math.abs(d.Y) <= 3 and math.abs(d.Z) <= 1 then
					best, model = i / 40, target
					break
				end
			end
		end
		if scene.victim and not (ignore and table.find(ignore, scene.victim)) then
			body(scene.victim, scene.victim.position)
		end
		if scene.thrower and ignore and not table.find(ignore, scene.thrower) then
			body(scene.thrower, scene.thrower.PrimaryPart.Position)
		end
		return if best <= 1 then hitOf(model, from + segment * best) else nil
	end
	expect(s.Vector3, "Vector3")
	return scene
end

-- Combat with a recording provider: t.prepared and t.commits; t.plan and t.commitResult are the answers.
local function setup(s: any, options: any?): any
	local rec = s.newCombat(registryDefs(s))
	rec.module.start(options or { throw = true })
	local archer = s.newArcher()
	local t: any = {
		rec = rec,
		archer = archer,
		player = archer.player,
		tool = archer.hold(SPEAR),
		scene = newScene(s),
		prepared = {},
		commits = {},
		plan = { stackId = "g1", damage = 12 },
		reason = nil,
		commitResult = true,
	}
	rec.onRaycast = function(from: any, segment: any): any
		return t.scene.cast(from, segment)
	end
	rec.module.setThrowProvider({
		rules = s.spear,
		prepare = function(player: any, itemId: string, tool: any): any
			table.insert(t.prepared, { player = player, itemId = itemId, tool = tool })
			if t.plan == "raise" then
				error("prepare")
			end
			return t.plan, t.reason
		end,
		commit = function(player: any, stackId: any, impact: any, from: any, victim: any): any
			table.insert(t.commits, {
				player = player,
				stackId = stackId,
				impact = impact,
				from = from,
				victim = victim,
				damagedBefore = #rec.damaged,
			})
			if t.commitResult == "raise" then
				error("commit")
			end
			return t.commitResult
		end,
	})
	t.aim = s.Vector3.new(0, 0, -30)
	function t.throw(point: any)
		rec.handlers.SpearThrow[1](archer.player, point)
	end
	function t.swing()
		rec.handlers.CombatSwing[1](archer.player)
	end
	-- "ok", "hit" or the reason of the last throw answer.
	function t.last(): string
		for i = #rec.fired, 1, -1 do
			local entry = rec.fired[i]
			if entry.name == "CombatResult" and entry.payload.source == "throw" then
				eq(entry.player, archer.player, "the answer goes to the thrower")
				if not entry.payload.ok then
					return entry.payload.reason
				end
				return if entry.payload.hit then "hit" else "ok"
			end
		end
		return "none"
	end
	-- Positive control right after refusals: also proves that they did not start the swing time.
	function t.control(label: string)
		local before = #t.commits
		rec.now += 0.11
		t.throw(t.aim)
		eq(#t.commits, before + 1, label .. ": the control throw is accepted (" .. t.last() .. ")")
	end
	return t
end

-- The SpearShot messages so far, of one player or of all.
local function shots(t: any, player: any?): { any }
	local out = {}
	for _, entry in ipairs(t.rec.fired) do
		if entry.name == "SpearShot" and (player == nil or entry.player == player) then
			table.insert(out, entry)
		end
	end
	return out
end

local function slice(text: string, first: string, last: string): string
	local from = string.find(text, first, 1, true)
	expect(from, "missing " .. first)
	local to = string.find(text, last, (from :: number) + #first, true)
	expect(to, "missing " .. last .. " after " .. first)
	return string.sub(text, from :: number, (to :: number) - 1)
end

local function providerSource(s: any): string
	return slice(
		s.read(SERVER),
		"do\n\tlocal SpearThrow = require(ReplicatedStorage.Eldoria.SpearThrow)",
		"-- OnServerEvent is connected BEFORE"
	)
end

--[[
	The joined world; `stock` lies in the grid at first. w.wear(slot) wears the first grid stack of an item, w.hold(slot)
	takes its Tool into the hand, w.sync() = the inventory sync. w.throw() throws at w.aim after the swing time.
	w.advance(seconds) = clock and bag timers, w.take(bagId) = open the loot window and take the spear.
	w.count() = units owned (grid and worn), w.grid() = in the grid only, w.bags() = the live thrown bags, w.asked = the
	actions the attack gate was asked for. `overrides` replace InventoryCommands deps.
]]
local function newWorld(s: any, stock: { [string]: number }, overrides: any?): any
	local inv, newPlayer = s.newVendor()
	local nextId = 0
	local gate = s.gate.new({
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = s.items.Get,
		newId = function(): string
			nextId += 1
			return "g" .. nextId
		end,
	})
	inv.setCapacityGate(gate)
	local grants = s.grants.new({
		inventory = inv,
		gate = gate,
		itemKnown = function(itemId: string): boolean
			return s.items.Get(itemId) ~= nil
		end,
	})
	local rec = s.newCombat(registryDefs(s))
	local archer = s.newArcher()
	local player = newPlayer(64)
	player.UserId = 7
	player.Character = archer.player.Character
	player.CharacterAdded = archer.player.CharacterAdded
	local w: any = {
		rec = rec,
		player = player,
		archer = archer,
		grants = grants,
		scene = newScene(s),
		loaded = true,
		away = false,
		sent = 0,
		warns = {},
		visuals = {},
		asked = {},
		provider = nil :: any,
		aim = s.Vector3.new(0, 0, -30),
	}
	rec.onRaycast = function(from: any, segment: any): any
		return w.scene.cast(from, segment)
	end
	local function stackIds(): { [string]: { string } }
		local out: { [string]: { string } } = {}
		for _, stack in ipairs(gate.view(player).stacks) do
			out[stack.itemId] = out[stack.itemId] or {}
			table.insert(out[stack.itemId], stack.instanceId)
		end
		return out
	end
	w.stackIds = stackIds
	local rules = assert(s.instances.new({ itemRules = s.rules, rows = s.defs.rows }))
	local function yes(): boolean
		return true
	end
	local equip = s.equip.new({
		gate = gate,
		commit = inv.commitPlanned,
		defs = s.items.Items,
		equipmentCore = s.equipCore.create(nil),
		isLoaded = function(): boolean
			return w.loaded
		end,
		isAlive = yes,
		heldWeaponId = function() end,
		mode = function(): string
			return "normal"
		end,
		isStarter = function(entry: any): boolean
			return table.find(s.adapter.STARTER_TOOLS, entry.itemId) ~= nil
		end,
		warn = function(text: string)
			table.insert(w.warns, text)
		end,
	})
	w.equip = equip
	-- As the host in EldoriaServer: the grid plus the worn pieces.
	local store = rules.newStore(987654321012, s.items.Get, {
		projection = function(): (any, any)
			local counts, ids = gate.totals(player), stackIds()
			for _, piece in ipairs(equip.view(player)) do
				counts[piece.itemId] = (counts[piece.itemId] or 0) + 1
				ids[piece.itemId] = ids[piece.itemId] or {}
				table.insert(ids[piece.itemId], piece.instanceId)
			end
			return counts, ids
		end,
		worn = equip.view,
		userId = function(): number
			return 7
		end,
	})
	w.store = store
	w.rules = rules

	local noop = function() end
	local function no(): boolean
		return false
	end
	local timers: { any } = {}
	local service = s.service.new({
		core = s.core,
		addUpTo = function(): number
			return 0
		end,
		drainForDeath = function(): any
			return {}
		end,
		notify = noop,
		resync = noop,
		now = function(): number
			return rec.now
		end,
		delay = function(seconds: number, run: any): any
			local timer = { at = rec.now + seconds, run = run }
			table.insert(timers, timer)
			return timer
		end,
		cancel = function(timer: any)
			timer.run = nil
		end,
		makeVisual = function(
			position: any,
			kind: any,
			_: any,
			_: any,
			_: any,
			basket: any,
			details: any
		): any
			local visual: any = {
				x = position.x,
				y = position.y,
				z = position.z,
				kind = kind,
				itemId = next(basket),
				details = details,
				shown = false,
				Destroy = noop,
			}
			function visual.reveal()
				visual.shown = true
			end
			table.insert(w.visuals, visual)
			return visual
		end,
		isAlive = yes,
		rootPosition = function(): any
			return w.at or w.visuals[#w.visuals]
		end,
		send = noop,
		addBasket = function(p: any, basket: any): (boolean, any)
			local ok, code = grants.addBasket(p, basket)
			w.sync()
			return ok, code
		end,
		adoptRecord = store.adopt,
		itemKnown = function(id: string): boolean
			return s.items.Get(id) ~= nil
		end,
		isInventoryEmpty = no,
		tryAcquire = yes,
		forgetCooldown = noop,
		warn = noop,
	})
	w.service = service
	function w.advance(seconds: number)
		rec.now += seconds
		for _, timer in ipairs(table.clone(timers)) do
			if timer.run and timer.at <= rec.now then
				local run = timer.run
				timer.run = nil
				run()
			end
		end
	end
	function w.take(bagId: number): string
		service:openViewer(player, bagId)
		return service:takeEntry(player, bagId, SPEAR)
	end

	-- spillPosition and the provider of the real server file.
	local function plain(v: any): any
		return if v == nil or type(v) == "table" then v else { x = v.X, y = v.Y, z = v.Z }
	end
	local server = s.read(SERVER)
	-- The worn half of the Port (Port.dropWorn on the EquipmentOwner and the records).
	local port = s.load(
		"local Port = {}\n"
			.. slice(s.read(PORT), "function Port.dropWorn(", "function Port.restoreDropped(")
			.. "Port.isLoaded = isLoaded\nreturn Port",
		{
			equipment = equip,
			weaponRecords = store,
			ready = yes,
			isLoaded = function(): boolean
				return w.loaded
			end,
			LoadReadiness = { refusalCode = "unavailable" },
		}
	)
	-- The Tools, kept by the real HandTools.
	local tools: { any } = {}
	function w.sync()
		store.align(player)
		s.hands.reconcile({
			worn = equip.view,
			tools = function(): { any }
				return table.clone(tools)
			end,
			canHold = yes,
			make = function(_: any, piece: any)
				local tool = archer.newTool(piece.itemId)
				tool:SetAttribute(s.hands.SLOT_ATTRIBUTE, piece.slot)
				tool:SetAttribute(s.hands.INSTANCE_ATTRIBUTE, piece.instanceId)
				function tool.Destroy()
					table.remove(tools, table.find(tools, tool))
					if player.Character.tool == tool then
						archer.holdTool(nil)
					end
				end
				table.insert(tools, tool)
			end,
		}, player)
	end
	function w.hold(slot: string): any
		for _, tool in ipairs(tools) do
			if tool:GetAttribute(s.hands.SLOT_ATTRIBUTE) == slot then
				archer.holdTool(tool)
				return tool
			end
		end
		error("no Tool for " .. slot)
	end
	function w.worn(slot: string): string?
		for _, piece in ipairs(equip.view(player)) do
			if piece.slot == slot then
				return piece.instanceId
			end
		end
		return nil
	end
	-- `at` = which grid stack of the item (default: the first).
	function w.wear(slot: string, itemId: string?, at: number?): string
		local id = stackIds()[itemId or SPEAR][at or 1]
		local ok, code = equip.equip(player, id, slot)
		expect(ok, "wear: " .. tostring(code))
		w.sync()
		return id
	end
	local function owned(_: any, itemId: string): number
		local n = inv.getQty(player, itemId)
		for _, piece in ipairs(equip.view(player)) do
			n += if piece.itemId == itemId then 1 else 0
		end
		return n
	end
	local position = { x = 0, y = 0, z = 0 }
	local deps: any = {
		protocol = s.protocol,
		layout = gate.layout,
		dropStack = function(p: any, id: string, n: any): (any, any, any)
			return store.releaseStack(p, id, function(): (any, any, any)
				return grants.dropStack(p, id, n)
			end)
		end,
		restoreDropped = grants.restoreDropped,
		revision = gate.revision,
		gridSnapshot = function(p: any): any
			local view = gate.view(p)
			return s.protocol.encodeSnapshot(
				gate.revision(p),
				view.width,
				view.height,
				view.stacks,
				equip.view(p)
			)
		end,
		dropWorn = port.dropWorn,
		spawnDrop = s.commands.makeSpawnDrop(service, function(): any
			return position
		end),
		countDropBags = function(userId: any, kind: any): number
			return service:countLive(userId, kind)
		end,
		bagCount = function(): number
			return service:count()
		end,
		maxBags = s.core.MAX_BAGS,
		isAlive = yes,
		position = function(): any
			return position
		end,
		destroyTools = w.sync,
		ledgerCount = owned,
		known = function(itemId: string): boolean
			return s.items.Get(itemId) ~= nil
		end,
		send = function()
			w.sent += 1
		end,
		resync = w.sync,
		spill = noop,
		now = function(): number
			return rec.now
		end,
		warn = function(text: string)
			table.insert(w.warns, text)
		end,
	}
	for key, value in pairs(overrides or {}) do
		deps[key] = value
	end
	local installed = 0
	s.load(
		slice(server, "local function spillPosition(", "local function isKnownItem") .. providerSource(s),
		{
			require = function(target: any): any
				eq(target, "SpearThrow module", "only SpearThrow is required")
				return s.spear
			end,
			ReplicatedStorage = { Eldoria = { SpearThrow = "SpearThrow module" } },
			ItemData = s.items,
			Vector3 = s.Vector3,
			RaycastParams = {
				new = function(): any
					return {}
				end,
			},
			bagFolder = "bag folder",
			workspace = {
				FallenPartsDestroyHeight = -500,
				Raycast = function(_: any, from: any, segment: any, params: any): any
					return w.scene.cast(from, segment, params.FilterDescendantsInstances)
				end,
				FindFirstChildWhichIsA = function(): any
					return { Position = { x = 900, y = 0, z = 900 } }
				end,
			},
			Adapter = {
				bagPosition = function(a: any, b: any, c: any, floor: any): any
					return s.adapter.bagPosition(plain(a), plain(b), plain(c), floor)
				end,
			},
			weaponStore = store,
			weaponRules = rules,
			HandTools = s.hands,
			inventoryCommands = s.commands.new(deps),
			groundBags = service,
			warn = function(text: string)
				error(text)
			end,
			SurvivorCorePort = {
				setThrowProvider = function(provider: any): boolean
					installed += 1
					w.provider = provider
					rec.module.setThrowProvider(provider)
					return true
				end,
				isLoaded = function(): boolean
					return w.loaded
				end,
				grantsClosed = function(): boolean
					return w.away
				end,
				wornPieces = equip.view,
			},
		}
	)
	eq(installed, 1, "the provider is installed once")

	rec.module.start({
		throw = true,
		owns = function(p: any, itemId: string): boolean -- as Port.isWorn
			for _, piece in ipairs(equip.view(p)) do
				if piece.itemId == itemId then
					return true
				end
			end
			return false
		end,
	})
	rec.module.setAttackGate(function(_: any, action: string): boolean
		table.insert(w.asked, action)
		return true
	end)
	expect(grants.addBasket(player, stock), "the stock fits")
	w.sync()
	function w.count(itemId: string?): number
		return owned(player, itemId or SPEAR)
	end
	function w.grid(itemId: string?): number
		return inv.getQty(player, itemId or SPEAR)
	end
	-- Wears a grid spear in weapon1 and takes it into the hand.
	function w.ready(at: number?): string
		local id = w.wear("weapon1", SPEAR, at)
		w.hold("weapon1")
		return id
	end
	function w.bags(): number
		return service:countLive(7, "thrown")
	end
	function w.records(): { any }
		return store.recordsFor(player, SPEAR)
	end
	function w.fire()
		rec.handlers.SpearThrow[1](player, w.aim)
	end
	function w.throw(): string
		rec.now += s.spear.COOLDOWN + 0.01
		w.fire()
		return w.last()
	end
	function w.last(): string
		local payload = rec.fired[#rec.fired].payload
		eq(payload.source, "throw", "a throw answer")
		if not payload.ok then
			return payload.reason
		end
		return if payload.hit then "hit" else "ok"
	end
	return w
end

-- Forces rarity and roll so that `record` is clearly the best or the worst.
local function forge(s: any, record: any, rarity: string)
	record.rarity = rarity
	record.condition = (s.rules.newCondition(rarity, s.defs.byId[record.itemId].baseDurability))
end

local cases: { Case } = {
	{
		name = "Spear throw rules: every one-handed spear, never the halberd or another weapon; frozen placeholders",
		run = function(s)
			local spears = 0
			for id, item in pairs(s.items.Items) do
				local wanted = item.weaponType == "spear" and id ~= HALBERD
				eq(s.spear.canThrow(item), wanted, id)
				spears += if wanted then 1 else 0
			end
			eq(spears, 7, "one-handed spears")
			for _, junk in ipairs({ "spear", 1, true, {}, { weaponType = "Spear" } } :: { any }) do
				eq(s.spear.canThrow(junk), false, "junk")
			end
			eq(s.spear.canThrow(nil), false, "nil")
			expect(table.isfrozen(s.spear), "frozen")
			expect(s.spear.MAX_ARC > s.spear.AIM_RANGE, "most throws land inside the arc cap")
			eq(s.spear.damage(16), 16, "factor 1")
			eq(s.spear.damage(0.2), 1, "at least 1")
		end,
	},
	{
		name = "Spear throw rules: the ground search starts one stud back, never before the previous waypoint",
		run = function(s)
			local V = s.Vector3
			local origin = s.spear.landingOrigin(V.new(0, 5, 0), V.new(0, 5, -10))
			expect((origin - V.new(0, 5, -9)).Magnitude < 1e-4, "one stud in front of the wall")
			eq(s.spear.landingOrigin(V.new(0, 5, 0), V.new(0, 5, -0.5)), V.new(0, 5, 0), "short segment")
			eq(s.spear.landingOrigin(V.new(1, 5, 0), V.new(1, 5, 0)), V.new(1, 5, 0), "no flight at all")
		end,
	},
	{
		name = "Spear throw gate: the remote exists only for throw == true; the bow switch alone does not open it",
		run = function(s)
			for _, options in
				ipairs(
					{ {}, { throw = false }, { throw = "true" }, { throw = 1 }, { bow = true } } :: { any }
				)
			do
				local rec = s.newCombat({})
				rec.module.start(options)
				expect(not table.find(rec.created, "SpearThrow"), "closed")
				expect(rec.handlers.SpearThrow == nil, "no handler")
				expect(not table.find(rec.created, "SpearShot"), "no flight remote either")
			end
			local bare = s.newCombat({})
			bare.module.start()
			bare.module.start({ throw = true })
			expect(not table.find(bare.created, "SpearThrow"), "the first start wins")
			local open = s.newCombat({})
			open.module.start({ throw = true })
			open.module.start({ throw = true })
			eq(#open.handlers.SpearThrow, 1, "one handler")
			expect(table.find(open.created, "SpearShot"), "the flight remote exists before any throw")
			eq(open.handlers.SpearShot, nil, "server to client only")
			expect(not table.find(open.created, "BowDraw"), "a throw switch opens no bow")
			for _, bad in ipairs({ true, {}, { rules = {} }, { rules = {}, prepare = print } } :: { any }) do
				expect(not pcall(open.module.setThrowProvider, bad), "malformed provider")
			end
		end,
	},
	{
		name = "Spear throw: without a provider nothing happens",
		run = function(s)
			local t = setup(s)
			t.rec.module.setThrowProvider(nil)
			t.throw(t.aim)
			expect(#t.rec.fired == 0 and t.rec.raycasts == 0 and #t.commits == 0, "nothing")
		end,
	},
	{
		name = "Spear throw: malformed and non-finite points are refused at no cost",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local bad: { any } = {
				V.new(0 / 0, 0, 0),
				V.new(0, math.huge, 0),
				V.new(0, 0, -math.huge),
				V.new(1e7, 0, 0),
				"0,3,-30",
				{ X = 0, Y = 3, Z = -30 },
				30,
			}
			for i = 1, #bad + 1 do -- the last one is nil
				t.rec.now += 0.11
				t.throw(bad[i])
				eq(t.last(), "invalid_aim", "point " .. i)
			end
			expect(#t.prepared == 0 and t.rec.raycasts == 0 and #t.commits == 0, "no work done")
			t.control("bad points")
		end,
	},
	{
		name = "Spear throw: the arc passes through a point in range; a far point flies direct and ends at the arc cap",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			t.scene.ground = false
			local target = V.new(10, 6, -40)
			t.throw(target)
			local closest = math.huge
			for _, ray in ipairs(t.scene.rays) do
				local at =
					math.clamp((target - ray.from):Dot(ray.segment) / ray.segment:Dot(ray.segment), 0, 1)
				closest = math.min(closest, (target - (ray.from + ray.segment * at)).Magnitude)
			end
			expect(closest < 0.3, "misses the point by " .. closest)
			t.rec.now += 10
			table.clear(t.scene.rays)
			t.throw(V.new(0, 4.5, -5000))
			local first = t.scene.rays[1].segment.Unit
			expect(first.Z < -0.99 and first.Y < 0, "straight at it, gravity below: no lob")
			local length = 0
			for _, ray in ipairs(t.scene.rays) do
				length += ray.segment.Magnitude
			end
			local last = t.scene.rays[#t.scene.rays].segment.Magnitude
			expect(length >= s.spear.MAX_ARC and length - last < s.spear.MAX_ARC, "arc cap, got " .. length)
			eq(#t.commits, 2, "both were flown")
			-- An aim point exactly at the launch point has no direction: along the view.
			t.rec.now += 10
			table.clear(t.scene.rays)
			t.throw(V.new(0, 4.5, 0))
			expect(t.scene.rays[1].segment.Unit.Z < -0.99, "look direction")
		end,
	},
	{
		name = "Spear throw: dead, locked, wrong Tool, foreign identity and not owned are refused at no cost",
		run = function(s)
			local t = setup(s)
			local function refused(reason: string)
				t.rec.now += 0.11
				t.throw(t.aim)
				eq(t.last(), reason, "refusal")
				expect(#t.commits == 0 and t.rec.raycasts == 0, reason .. ": nothing flew")
			end
			t.player.Character.humanoid.Health = 0
			refused("dead")
			t.player.Character.humanoid.Health = 100
			local asked = {}
			t.rec.module.setAttackGate(function(_: any, action: string): any
				table.insert(asked, action)
				return false
			end)
			refused("attack_locked") -- blocking, rolling, guard broken
			eq(table.concat(asked, ","), "throw", "the gate is asked for a throw")
			expect(
				#t.prepared == 1 and t.prepared[1].tool == t.tool,
				"after the plan, which gets the held Tool"
			)
			t.rec.module.setAttackGate(nil)
			t.archer.hold(nil)
			refused("no_weapon")
			t.archer.hold(BOW)
			refused("no_weapon")
			local tool = t.archer.hold(SPEAR)
			tool:SetAttribute("_ItemId", nil) -- the name alone is no identity
			refused("not_owned")
			t.archer.hold(SPEAR)
			t.rec.notOwned[SPEAR] = true
			refused("not_owned")
			t.rec.notOwned[SPEAR] = nil
			eq(#t.prepared, 1, "the other refusals never asked the provider")
			t.control("refusals")
		end,
	},
	{
		name = "Spear throw: the injected ledger decides, also without the bow; an error refuses",
		run = function(s)
			local answer: any = false
			local t = setup(s, {
				throw = true,
				owns = function(): any
					if answer == "raise" then
						error("ledger")
					end
					return answer
				end,
			})
			for _, value in ipairs({ false, 1, "raise" } :: { any }) do
				answer = value
				t.rec.now += 0.11
				t.throw(t.aim)
				eq(t.last(), "not_owned", "refused")
			end
			answer = true
			t.control("ledger")
		end,
	},
	{
		name = "Spear throw: one swing time for throw and melee, in both directions; a replay is refused",
		run = function(s)
			local t = setup(s)
			local function swings(): number
				local n = 0
				for _, entry in ipairs(t.rec.fired) do
					n += if entry.payload.source == "melee" then 1 else 0
				end
				return n
			end
			t.throw(t.aim)
			t.rec.now += 0.2
			t.throw(t.aim)
			eq(t.last(), "cooldown", "replay")
			t.swing()
			eq(swings(), 0, "no swing right after a throw")
			t.rec.now += s.spear.COOLDOWN - 0.21
			t.swing()
			eq(swings(), 0, "still waiting")
			t.rec.now += 0.02
			t.swing()
			eq(swings(), 1, "swing after the throw time")
			t.rec.now += 0.2
			t.throw(t.aim)
			eq(t.last(), "cooldown", "no throw right after a swing")
			eq(#t.commits, 1, "one throw")
			t.rec.now += 1 -- the melee cooldown of the spear
			t.throw(t.aim)
			eq(#t.commits, 2, "throw after the swing time")
		end,
	},
	{
		name = "Spear throw: a flood is answered once per 0.1 s; leaving forgets the player",
		run = function(s)
			local t = setup(s)
			for _ = 1, 100 do
				t.throw(nil)
			end
			eq(#t.rec.fired, 1, "one answer")
			t.rec.playerRemoving:Fire(t.player)
			t.throw(t.aim)
			eq(#t.commits, 1, "no old attempt time")
			t.rec.playerRemoving:Fire(t.player)
			t.throw(t.aim)
			eq(#t.commits, 2, "no old swing time")
		end,
	},
	{
		name = "Spear throw: a refused, raising or malformed plan costs nothing",
		run = function(s)
			local t = setup(s)
			local asked = 0 -- an allowing gate ends a healing use, so a refused plan must not reach it
			t.rec.module.setAttackGate(function(): boolean
				asked += 1
				return true
			end)
			t.plan, t.reason = nil, "not_throwable"
			t.throw(t.aim)
			eq(t.last(), "not_throwable", "the reason is passed on")
			t.reason = nil
			for _, plan in
				ipairs({
					"raise",
					"yes",
					{ stackId = "g1" },
					{ stackId = "g1", damage = 0 / 0 },
					{ stackId = "g1", damage = 0 },
					{ stackId = "g1", damage = 1e9 },
				} :: { any })
			do
				t.plan = plan
				t.rec.now += 0.11
				t.throw(t.aim)
				eq(t.last(), "unavailable", "bad plan")
			end
			expect(t.rec.raycasts == 0 and #t.commits == 0, "nothing flew")
			eq(asked, 0, "the gate was never asked")
			t.plan = { stackId = "g1", damage = 12 }
			t.control("bad plans")
			eq(asked, 1, "asked for the accepted throw")
			t.commitResult = false
			t.rec.now += 2
			t.throw(t.aim)
			expect(t.last() == "not_thrown" and asked == 2, "a failed commit has asked it already")
		end,
	},
	{
		name = "Spear throw: a hit goes through the damage path of the mobs once, after the item left; a failed commit deals none",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local mob = newVictim(V.new(0, 3, -20))
			t.scene.victim = mob
			t.rec.mobs = { mob }
			t.aim = V.new(0, 3, -20)
			for _, result in ipairs({ false, "raise", 1 } :: { any }) do
				t.commitResult = result
				t.rec.now += 2
				t.throw(t.aim)
				eq(t.last(), "not_thrown", "commit failed")
			end
			expect(#t.rec.damaged == 0 and #t.rec.hooks == 0, "no damage, no hit event")
			t.rec.now += 0.2
			t.commitResult = true
			t.throw(t.aim)
			eq(t.last(), "cooldown", "the failed throw kept its swing time")
			t.rec.now += 2
			t.throw(t.aim)
			eq(t.last(), "hit", "hit")
			eq(#t.rec.damaged, 1, "one hit")
			local dealt = t.rec.damaged[1]
			expect(dealt.model == mob and dealt.damage == 12 and dealt.player == t.player, "planned damage")
			local commit = t.commits[#t.commits]
			expect(commit.damagedBefore == 0 and commit.victim == mob, "commit first, with the victim")
			eq(commit.stackId, "g1", "the planned stack")
			eq(#t.rec.hooks, 1, "one hit event")
			local ctx = t.rec.hooks[1].ctx
			expect(ctx.source == "throw" and ctx.weapon == SPEAR and ctx.attacker == t.player, "hit context")
			local path = t.rec.fired[#t.rec.fired].payload.path
			expect(#path >= 2 and path[#path] == commit.impact, "the path ends at the impact")
			mob.hum.Health = 0
			t.rec.now += 2
			t.throw(t.aim)
			eq(t.last(), "ok", "a dead body takes no damage")
			eq(#t.rec.damaged, 1, "still one")
		end,
	},
	{
		name = "Spear throw: a raising SpearShot or CombatResult does not lose the damage of the spear",
		run = function(s)
			local V = s.Vector3
			for _, name in ipairs({ "SpearShot", "CombatResult" }) do
				local t = setup(s)
				local mob = newVictim(V.new(0, 3, -20))
				t.scene.victim, t.rec.mobs, t.aim = mob, { mob }, V.new(0, 3, -20)
				t.rec.players = { t.player }
				t.rec.raiseOn = name
				t.throw(t.aim)
				eq(#t.commits, 1, name .. ": thrown once")
				eq(#t.rec.damaged, 1, name .. ": the spear still hurts, once")
			end
		end,
	},
	{
		name = "Spear throw: players are hit only with FriendlyFire, then through the incoming-damage hook",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local victim = newVictim(V.new(0, 3, -20))
			local other = { Name = "Other", Character = victim }
			t.rec.playerOf[victim] = other
			t.scene.victim = victim
			t.aim = V.new(0, 3, -20)
			t.throw(t.aim)
			eq(t.last(), "ok", "no hit")
			expect(victim.hum.Health == 100 and #t.rec.incoming == 0, "untouched")
			eq(#t.commits, 1, "the spear is thrown all the same")
			t.rec.friendlyFire = true
			t.rec.now += 2
			t.throw(t.aim)
			eq(t.last(), "hit", "with friendly fire")
			eq(victim.hum.Health, 88, "damage")
			local hook = t.rec.incoming[1]
			expect(hook.victim == other and hook.source == "throw", "block, i-frames and armor see it")
			t.rec.playerOf[victim] = t.player
			t.rec.now += 2
			t.throw(t.aim)
			eq(t.last(), "ok", "never the thrower")
			-- Something with a Humanoid that is neither a mob nor a player.
			t.rec.playerOf[victim] = nil
			t.rec.now += 2
			t.throw(t.aim)
			eq(t.last(), "ok", "neither mob nor player")
			eq(victim.hum.Health, 88, "one hit only")
		end,
	},
	{
		name = "Spear flight: an accepted throw sends one SpearShot per recipient, after the commit, before result and damage",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local function join(position: any): any
				local other = s.newArcher()
				other.player.Character.PrimaryPart.Position = position
				table.insert(t.rec.players, other.player)
				return other
			end
			t.player.UserId = -1 -- a test player of Studio
			t.rec.players = { t.player }
			local close, far = join(V.new(50, 3, 0)), join(V.new(0, 3, 900))
			local dead, edge = join(V.new(20, 3, 0)), join(V.new(0, 3, -265))
			dead.die()
			-- With friendly fire the damage runs through the victim here: every message goes out before it, so that the
			-- thrower's client knows the arrival time before it sees the health drop.
			local victim = newVictim(V.new(0, 3, -20))
			local sentAtDamage = -1
			local takeDamage = victim.hum.TakeDamage
			function victim.hum.TakeDamage(self: any, damage: number)
				sentAtDamage = #shots(t)
				eq(t.rec.fired[#t.rec.fired].name, "CombatResult", "the result before the damage")
				takeDamage(self, damage)
			end
			t.rec.playerOf[victim] = { Name = "Other", Character = victim }
			t.rec.friendlyFire = true
			t.scene.victim, t.aim = victim, V.new(0, 3, -20)
			t.throw(t.aim)
			eq(t.last(), "hit", "hit")
			eq(sentAtDamage, 3, "damage last")
			eq(victim.hum.Health < 100, true, "and it lands")
			eq(#shots(t), 3, "three recipients")
			eq(#shots(t, t.player), 1, "the thrower, once")
			eq(#shots(t, close.player), 1, "a near player, once")
			eq(#shots(t, edge.player), 1, "a player near the impact only")
			eq(#shots(t, far.player) + #shots(t, dead.player), 0, "not the far and the dead")
			local fired = t.rec.fired
			eq(fired[#fired].name, "CombatResult", "the result is the last message")
			local payload, result = shots(t)[1].payload, fired[#fired].payload
			local keys = {}
			for key in pairs(payload) do
				table.insert(keys, key)
			end
			table.sort(keys)
			eq(table.concat(keys, ","), "blocked,itemId,path,speed,userId", "nothing else")
			eq(payload.userId, -1, "names the thrower, for the throw pose")
			eq(payload.blocked, false, "an open hit")
			for _, shot in ipairs(shots(t)) do
				eq(shot.payload.userId, -1, "to every recipient")
			end
			expect(payload.itemId == SPEAR and payload.speed == s.spear.SPEED, "item and flight speed")
			eq(payload.path[1], result.path[1], "starts where the spear started")
			eq(payload.path[#payload.path], t.commits[1].impact, "ends at the impact")
			expect(s.path.validate(payload) ~= nil, "the client accepts it")
			-- A flight far beyond the arc cap of the rules is thinned out to 48 points; the radius of the bow counts.
			local rules = table.clone(s.spear)
			rules.MAX_ARC = 1000
			t.rec.module.setThrowProvider({
				rules = rules,
				prepare = function(): any
					return t.plan
				end,
				commit = function(): boolean
					return true
				end,
			})
			t.scene.victim = nil
			t.rec.bowConfig.ShotBroadcastRadius = 10
			t.rec.now += 2
			t.scene.ground = false
			t.throw(V.new(0, 4.5, -5000))
			eq(t.last(), "ok", "second throw")
			expect(#t.rec.fired[#t.rec.fired].payload.path > s.path.MAX_POINTS, "a long path")
			eq(#shots(t), 4, "radius 10: the thrower only")
			local long = shots(t)[4]
			expect(long.player == t.player and #long.payload.path == s.path.MAX_POINTS, "bounded points")
			expect(s.path.validate(long.payload) ~= nil, "accepted too")
		end,
	},
	{
		name = "Spear flight: blocked is true for a block and a guard break only, the same for all, and changes no damage",
		run = function(s)
			local V = s.Vector3
			local t = setup(s)
			local other = s.newArcher()
			other.player.Character.PrimaryPart.Position = V.new(20, 3, 0)
			t.rec.players = { t.player, other.player }
			t.rec.friendlyFire = true
			local victim = newVictim(V.new(0, 3, -20))
			t.rec.playerOf[victim] = { Name = "Other", Character = victim }
			t.aim = V.new(0, 3, -20)
			local function throw(label: string, outcome: string?, wanted: boolean, health: number)
				t.rec.outcome = outcome
				t.rec.now += 2
				local before = #shots(t)
				t.throw(t.aim)
				local sent = shots(t)
				eq(#sent, before + 2, label .. ": both players")
				eq(sent[#sent].payload.blocked, wanted, label .. ": blocked")
				eq(sent[#sent - 1].payload.blocked, wanted, label .. ": blocked for the other one")
				eq(t.rec.fired[#t.rec.fired].payload.outcome, outcome, label .. ": the result as before")
				eq(victim.hum.Health, health, label .. ": health")
			end
			t.scene.victim = victim
			throw("hit", "hit", false, 88)
			throw("blocked", "blocked", true, 88)
			throw("guard break", "guardBreak", true, 88)
			throw("dodged", "dodged", false, 88)
			t.scene.victim = nil
			throw("miss", nil, false, 88)
		end,
	},
	{
		name = "Spear flight: a refused throw and a failed commit send no SpearShot",
		run = function(s)
			local t = setup(s)
			t.rec.players = { t.player }
			local function silent(reason: string, on: () -> (), off: () -> (), point: any?)
				on()
				t.rec.now += 2
				t.throw(point or t.aim)
				eq(t.last(), reason, "refusal")
				eq(#shots(t), 0, reason .. ": nothing sent")
				off()
			end
			local none = function() end
			silent("invalid_aim", none, none, s.Vector3.new(0 / 0, 0, 0))
			silent("dead", function()
				t.player.Character.humanoid.Health = 0
			end, function()
				t.player.Character.humanoid.Health = 100
			end)
			silent("no_weapon", function()
				t.archer.hold(nil)
			end, function()
				t.archer.hold(SPEAR)
			end)
			silent("not_owned", function()
				t.rec.notOwned[SPEAR] = true
			end, function()
				t.rec.notOwned[SPEAR] = nil
			end)
			-- The bag limits and "leaving" are refusals of prepare.
			silent("not_allowed", function()
				t.plan, t.reason = nil, "not_allowed"
			end, function()
				t.plan, t.reason = { stackId = "g1", damage = 12 }, nil
			end)
			silent("attack_locked", function()
				t.rec.module.setAttackGate(function(): boolean
					return false
				end)
			end, function()
				t.rec.module.setAttackGate(nil)
			end)
			for _, result in ipairs({ false, "raise" } :: { any }) do
				silent("not_thrown", function()
					t.commitResult = result
				end, function()
					t.commitResult = true
				end)
			end
			t.rec.now += 2
			t.throw(t.aim)
			eq(#shots(t), 1, "control: the accepted throw")
			t.rec.now += 0.2
			t.throw(t.aim)
			eq(t.last(), "cooldown", "replay")
			eq(#shots(t), 1, "exactly once")
		end,
	},
	{
		name = "Spear throw world: the held Common spear leaves, not the better one in the grid, with its own damage and wear",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 2 })
			local id = w.ready()
			local common = w.store.activeFor(w.player, SPEAR, id)
			local records = w.records()
			local epic = if records[1] == common then records[2] else records[1]
			forge(s, common, "Common")
			forge(s, epic, "Epic")
			eq(w.store.bestFor(w.player, SPEAR), epic, "the grid holds the better one")
			local item = s.items.Get(SPEAR)
			local wanted = w.rules.resolve(common, item).damage
			expect(wanted ~= w.rules.resolve(epic, item).damage, "the damage tells them apart")
			local mob = newVictim(s.Vector3.new(0, 3, -20))
			w.scene.victim, w.rec.mobs, w.aim = mob, { mob }, s.Vector3.new(0, 3, -20)
			eq(w.throw(), "hit", "first throw")
			eq(w.rec.damaged[1].damage, wanted, "the damage of the Common one")
			expect(
				w.worn("weapon1") == nil and w.grid() == 1,
				"the slot is empty, the spare stays in the grid"
			)
			expect(w.records()[1] == epic and #w.records() == 1, "the Epic record stayed")
			expect(w.bags() == 1 and w.service:contents(1)[SPEAR] == 1, "one bag with one spear")
			local at = w.visuals[1]
			expect(at.y == 0.5 and math.abs(at.z + 19) < 2.5, "on the ground below the victim")
			eq(w.player.Character.tool, nil, "the Tool left the hand")
			eq(w.sent, 0, "no reject message")
			eq(table.concat(w.asked, ","), "throw", "one attack")
			-- The hit event reaches the thrown record, although it already left the player.
			local full, spare = common.condition.durability, epic.condition.durability
			w.store.wearHit(w.rec.hooks[1].ctx)
			eq(common.condition.durability, full - s.rules.WEAR.hit, "the thrown one wears")
			eq(epic.condition.durability, spare, "the other does not")
			-- Replays: first the swing time, then the empty hand.
			w.rec.now += 0.2
			w.fire()
			eq(w.last(), "no_weapon", "replay")
			eq(w.throw(), "no_weapon", "the grid spear is not in the hand")
			expect(w.bags() == 1 and #w.rec.damaged == 1, "nothing more happened")
			-- Picked up again: the same worn weapon, in the grid.
			w.advance(1.5)
			eq(w.take(1), "ok", "pickup")
			expect(w.grid() == 2 and w.worn("weapon1") == nil, "into the grid, not into the hand")
			expect(table.find(w.records(), common), "the thrown record is back")
			eq(common.condition.durability, full - s.rules.WEAR.hit, "with its wear")
		end,
	},
	{
		name = "Spear throw world: of two worn spears only the one in the hand leaves, from either slot",
		run = function(s)
			for _, slot in ipairs({ "weapon1", "weapon2" }) do
				local other = if slot == "weapon1" then "weapon2" else "weapon1"
				local w = newWorld(s, { [SPEAR] = 2 })
				w.wear("weapon1")
				w.wear("weapon2")
				local kept = w.worn(other)
				local record = w.store.activeFor(w.player, SPEAR, w.worn(slot))
				w.hold(slot)
				eq(w.throw(), "ok", slot)
				expect(w.worn(slot) == nil and w.worn(other) == kept, slot .. ": only this one")
				expect(w.bags() == 1 and w.count() == 1, "one spear left")
				expect(#w.records() == 1 and w.records()[1] ~= record, "its record left with it")
				eq(w.player.Character.tool, nil, "its Tool too")
				w.hold(other)
				w.rec.now += 0.2
				w.fire()
				eq(w.last(), "cooldown", "the other one meets the swing time")
				eq(w.throw(), "ok", "and is thrown after it")
				expect(w.count() == 0 and w.bags() == 2 and #w.records() == 0, "both are out")
			end
		end,
	},
	{
		name = "Spear throw world: a spear that lies in the grid only and a stale Tool are not_owned",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 3 })
			local function refused(label: string, spears: number)
				eq(w.throw(), "not_owned", label)
				expect(
					w.count() == spears and w.bags() == 0 and w.rec.raycasts == 0,
					label .. ": nothing moved"
				)
				eq(#w.asked, 0, label .. ": the gate was not asked")
			end
			w.archer.hold(SPEAR)
			refused("nothing worn", 3)
			-- Another spear is worn, so the item alone would pass; the Tool names no worn piece.
			local worn = w.wear("weapon2")
			local tool = w.archer.hold(SPEAR)
			refused("a Tool without a piece", 3)
			tool:SetAttribute(s.hands.SLOT_ATTRIBUTE, "weapon1")
			tool:SetAttribute(s.hands.INSTANCE_ATTRIBUTE, w.stackIds()[SPEAR][1])
			refused("a Tool of a grid spear", 3)
			-- The worn piece was swapped, but the old Tool is still in the hand.
			w.hold("weapon2")
			expect(w.equip.equip(w.player, w.stackIds()[SPEAR][1], "weapon2"), "swap without a sync")
			expect(w.worn("weapon2") ~= worn, "another piece")
			refused("a stale Tool", 3)
			w.sync()
			w.hold("weapon2")
			eq(w.throw(), "ok", "control")
		end,
	},
	{
		name = "Spear throw world: halberd, sword, leaving and an unloaded profile are refused without any change",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 1, [HALBERD] = 1, [SWORD] = 1 })
			for _, id in ipairs({ HALBERD, SWORD }) do
				w.wear("weapon2", id)
				w.hold("weapon2")
				eq(w.throw(), "not_throwable", id)
			end
			w.ready()
			w.away = true
			eq(w.throw(), "away", "leaving or travelling")
			w.away = false
			w.loaded = false
			eq(w.throw(), "unavailable", "not loaded")
			w.loaded = true
			expect(w.count() == 1 and w.count(HALBERD) == 1 and w.count(SWORD) == 1, "nothing moved")
			expect(w.bags() == 0 and w.rec.raycasts == 0 and #w.asked == 0, "nothing flew, no healing ended")
			eq(w.throw(), "ok", "control")
		end,
	},
	{
		name = "Spear throw world: three own thrown spears (ordinary drops do not count) or 40 bags in all refuse the throw before the flight and before the gate",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 4 })
			for i = 1, 3 do
				w.ready()
				eq(w.throw(), "ok", "throw " .. i)
				w.service:spawnBag({ x = i, y = 0, z = 0 }, { Wood = 1 }, "drop", 7)
			end
			w.ready()
			local rays = w.rec.raycasts
			eq(w.throw(), "not_allowed", "fourth")
			expect(w.count() == 1 and w.bags() == 3 and w.rec.raycasts == rays, "nothing happened")
			eq(#w.asked, 3, "the gate was not asked: a healing use goes on")
			w.rec.now += 0.11
			w.fire()
			eq(w.last(), "not_allowed", "and no swing time started")
			local full = newWorld(s, { [SPEAR] = 1 })
			for i = 1, s.core.MAX_BAGS do
				full.service:spawnBag({ x = i, y = 0, z = 0 }, { Wood = 1 }, "drop", 1000 + i)
			end
			full.ready()
			eq(full.throw(), "not_allowed", "global cap")
			expect(full.count() == 1 and full.service:count() == s.core.MAX_BAGS, "no bag evicted")
			eq(#full.asked, 0, "the gate was not asked")
		end,
	},
	{
		name = "Spear throw world: a wall drops the spear at its foot; without ground below it stays in the hand",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 2 })
			w.ready()
			w.scene.wall = -20
			w.aim = s.Vector3.new(0, 6, -20)
			eq(w.throw(), "ok", "wall")
			local at = w.visuals[1]
			expect(at.y == 0.5 and at.z > -20 and at.z < -18.5, "in front of the wall, got " .. at.z)
			w.scene.ground, w.scene.wall = false, nil
			local mob = newVictim(s.Vector3.new(0, 3, -20))
			w.scene.victim, w.rec.mobs, w.aim = mob, { mob }, s.Vector3.new(0, 3, -20)
			local id = w.ready()
			eq(w.throw(), "not_thrown", "nothing below the impact")
			expect(w.worn("weapon1") == id and w.player.Character.tool ~= nil, "still in the hand")
			expect(w.bags() == 1 and #w.rec.damaged == 0, "no bag, no damage")
		end,
	},
	{
		name = "Spear throw world: the bag lies on the ground, never on the victim or on the thrower",
		run = function(s)
			local V = s.Vector3
			local w = newWorld(s, { [SPEAR] = 2 })
			local mob = newVictim(V.new(0, 3, -20))
			w.scene.victim = mob
			-- From above onto the top of the victim (6 studs high).
			expect(w.provider.commit(w.player, w.ready(), V.new(0, 6, -20), V.new(0, 10, -20), mob), "landed")
			local at = w.visuals[1]
			expect(at.y == 0.5 and at.z == -20, "below the victim, got y = " .. at.y)
			-- At the own feet: the search starts inside the thrower.
			w.scene.thrower = w.player.Character
			expect(w.provider.commit(w.player, w.ready(), V.new(0, 0, -0.5), V.new(0, 4.5, 0), nil), "landed")
			at = w.visuals[2]
			expect(at.y == 0.5 and math.abs(at.z) < 1, "at the feet, got y = " .. at.y)
		end,
	},
	{
		name = "Spear throw world: the spear shows and can be taken only after its flight; its record lies in the bag alone",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 2 })
			local id = w.ready()
			local thrown = w.store.activeFor(w.player, SPEAR, id)
			thrown.condition.durability = 33
			eq(w.throw(), "ok", "throw")
			local visual, bag = w.visuals[1], w.service.bags[1]
			expect(
				visual.kind == "thrown" and visual.itemId == SPEAR and not visual.shown,
				"hidden in flight"
			)
			expect(visual.details.direction.Z < 0, "the direction of the flight")
			local flight = visual.details.flightTime
			expect(flight > 0.2 and flight < 1.5, "flight time " .. tostring(flight))
			local path = w.rec.fired[#w.rec.fired].payload.path
			expect(
				math.abs(flight - s.path.duration(path, s.spear.SPEED)) < 1e-6,
				"as long as the shown flight"
			)
			expect(bag.record == thrown, "the record lies in the bag")
			eq(w.take(1), "not_allowed", "no window, no pickup in flight")
			w.service.viewerOf[w.player] = 1
			eq(w.service:takeEntry(w.player, 1, SPEAR), "unavailable", "not even with a forged window")
			w.advance(flight - 0.05)
			expect(not visual.shown and w.service:openViewer(w.player, 1) == "unavailable", "still flying")
			w.advance(0.1)
			expect(visual.shown, "landed")
			-- What comes back from loose is not this record.
			expect(w.grants.addBasket(w.player, { [SPEAR] = 1 }), "another spear")
			w.sync()
			expect(not table.find(w.records(), thrown), "it is in the bag only")
			eq(w.take(1), "ok", "taken")
			expect(table.find(w.records(), thrown) and thrown.condition.durability == 33, "with its state")
			expect(w.take(1) == "not_found" and w.bags() == 0, "once")
			eq(w.count(), 3, "three spears")
		end,
	},
	{
		name = "Spear throw world: a spear without a record (cap) leaves a bag without one, and its hit wears nothing",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 1 })
			w.ready()
			local pool = w.records()
			-- As beyond the cap: the unit has no record and gets none.
			local held = pool[1]
			local swing = w.store.swing
			function w.store.swing(player: any, itemId: string): any
				return swing(player, itemId, "no such piece")
			end
			local mob = newVictim(s.Vector3.new(0, 3, -20))
			w.scene.victim, w.rec.mobs, w.aim = mob, { mob }, s.Vector3.new(0, 3, -20)
			eq(w.throw(), "hit", "thrown")
			eq(w.rec.damaged[1].damage, s.items.Get(SPEAR).Damage, "definition damage")
			eq(w.service.bags[1].record, nil, "no record in the bag")
			local full = held.condition.durability
			w.store.wearHit(w.rec.hooks[1].ctx)
			eq(held.condition.durability, full, "no wear")
			w.advance(1.5)
			eq(w.take(1), "ok", "it can be picked up all the same")
			eq(w.count(), 1, "one spear")
		end,
	},
	{
		name = "Spear throw rules: the stuck spear points down along the flight, with its point in the ground",
		run = function(s)
			local pose = s.spear.stuckPose(0, -7, 4.8)
			expect(math.abs(pose.x ^ 2 + pose.y ^ 2 + pose.z ^ 2 - 1) < 1e-9, "unit direction")
			expect(pose.y < -0.8 and pose.z < 0 and pose.x == 0, "down and forward")
			expect(pose.back > 0 and pose.back < 2.4, "the point is below the ground")
			for _, bad in ipairs({ 0, 0 / 0, math.huge, "x" } :: { any }) do
				local fallback = s.spear.stuckPose(bad, 0, 4.8)
				expect(fallback.x == 0 and fallback.y < -0.8 and fallback.z < 0, "unusable direction")
			end
		end,
	},
	{
		name = "Spear throw visual: the real bag visual sticks the spear into the ground, hidden until reveal; a bag as fallback",
		run = function(s)
			local V, C = s.Vector3, s.roblox.CFrame
			local function newInstance(class: string): any
				local children, listeners = {}, {}
				local item: any = { class = class, CFrame = C.new() }
				local methods: any = {
					IsA = function(_: any, name: string): boolean
						return name == class or (name == "BasePart" and class == "Part")
					end,
					GetDescendants = function(): any
						return children
					end,
					SetAttribute = function() end,
					Destroy = function(self: any)
						for _, fn in ipairs(listeners) do
							fn()
						end
						self.gone = true
					end,
					add = function(child: any)
						table.insert(children, child)
					end,
				}
				methods.Triggered = {
					Connect = function() end,
				}
				methods.Destroying = {
					Connect = function(_: any, fn: any)
						table.insert(listeners, fn)
					end,
				}
				return setmetatable(item, { __index = methods })
			end
			local enum: any = setmetatable({}, {
				__index = function(): any
					return setmetatable({}, {
						__index = function(_: any, key: string): string
							return key
						end,
					})
				end,
			})
			local handle, fails, prompt, warned = nil :: any, false, nil :: any, 0
			local make = s.load(
				slice(
					s.read(SERVER),
					"local function makeBagVisual(",
					"local groundBags = GroundBagService.new("
				) .. "\nreturn makeBagVisual",
				{
					Instance = {
						new = function(class: string): any
							local item = newInstance(class)
							prompt = if class == "ProximityPrompt" then item else prompt
							return item
						end,
					},
					Vector3 = V,
					CFrame = C,
					Color3 = s.roblox.Color3,
					Enum = enum,
					BAG_OPEN_VIA_PROMPT = true,
					ItemData = s.items,
					WeaponDefs = s.defs,
					ReplicatedStorage = { Eldoria = { SpearThrow = "SpearThrow module" } },
					require = function(): any
						return s.spear
					end,
					bagFolder = "bag folder",
					warn = function()
						warned += 1
					end,
					buildEnemyWeapon = function(holder: any): any
						if fails then
							return nil
						end
						handle = newInstance("Part")
						holder.add(handle)
						return handle
					end,
				}
			)
			local gone = 0
			local handlers = {
				onTrigger = function() end,
				onGone = function()
					gone += 1
				end,
			}
			-- The ground is at y = 0, so the bag position is 0.5 above it.
			local function build(): any
				return make({ x = 3, y = 0.5, z = -8 }, "thrown", handlers, 7, 1, { [SPEAR] = 1 }, {
					flightTime = 1,
					direction = V.new(0, -1, -5),
				})
			end
			local visual = build()
			local part = prompt.Parent
			expect(part.Parent == nil, "not in the world during the flight")
			eq(prompt.ObjectText, s.items.Get(SPEAR).Name, "the prompt names the spear")
			visual:reveal()
			eq(part.Parent, "bag folder", "shown")
			eq(part.Transparency, 1, "no bag around it")
			expect(handle.Anchored and not handle.CanCollide and not handle.CanQuery, "only a look")
			local half = s.defs.byId[SPEAR].lengthStuds / 2
			local tip = (handle.CFrame * C.new(0, 0, -half)).Position
			local butt = (handle.CFrame * C.new(0, 0, half)).Position
			expect(tip.Y < 0 and tip.Y > -1, "the point is in the ground: " .. tip.Y)
			local headLength = s.defs.prototypeParts(s.defs.byId[SPEAR])[2].size.z
			local headCentre = (handle.CFrame * C.new(0, 0, -(half - headLength / 2))).Position
			expect(headCentre.Y > 0, "the head shows above the ground: " .. headCentre.Y)
			expect(butt.Y > 3 and butt.Z > tip.Z, "the shaft stands, leaning back to the thrower")
			expect(math.abs(tip.X - 3) < 0.01 and math.abs(tip.Z + 8) < 0.5, "at the impact")
			visual:Destroy()
			expect(part.gone and gone == 1, "destroyed")
			fails = true
			visual = build()
			part = prompt.Parent
			visual:reveal()
			expect(part.Parent == "bag folder" and part.Transparency == nil and warned == 1, "the bag look")
			local plain = make({ x = 0, y = 0.5, z = 0 }, "drop", handlers)
			eq(plain.Parent, "bag folder", "an ordinary bag shows at once")
		end,
	},
	{
		name = "Spear throw world: a failed bag puts the same spear into the grid and deals no damage",
		run = function(s)
			local w = newWorld(s, { [SPEAR] = 2 }, {
				spawnDrop = function(): (any, any, any)
					return false, {}, nil
				end,
			})
			w.ready()
			local records = w.records()
			local mob = newVictim(s.Vector3.new(0, 3, -20))
			w.scene.victim, w.rec.mobs, w.aim = mob, { mob }, s.Vector3.new(0, 3, -20)
			eq(w.throw(), "not_thrown", "no bag")
			eq(#w.rec.damaged, 0, "no damage")
			local after = w.records()
			expect(#after == 2, "both records")
			for _, record in ipairs(records) do
				expect(table.find(after, record), "the same records")
			end
			expect(w.grid() == 2 and w.worn("weapon1") == nil, "both spears in the grid, none in the hand")
			eq(w.player.Character.tool, nil, "no Tool either")
		end,
	},
	{
		name = "Spear throw wiring: provider after the inventory commands, no yields, server-side checks; the port shares the switch",
		run = function(s)
			local server = s.read(SERVER)
			local block = providerSource(s)
			local commandsAt =
				string.find(server, "local inventoryCommands = InventoryCommands.new(", 1, true)
			local blockAt = string.find(server, "SurvivorCorePort.setThrowProvider(", 1, true)
			expect(commandsAt and blockAt and commandsAt < blockAt, "after the inventory commands")
			for _, needle in ipairs({ "task.", "wait(", ":Wait(", "WaitForChild", "spawn(", "Async" }) do
				expect(not string.find(block, needle, 1, true), "the provider must not contain " .. needle)
			end
			-- grantsClosed means "leaving or travelling": pin the gate it reads.
			local gate = slice(server, "SurvivorCorePort.setGrantGate(", "\nend)")
			expect(
				string.find(gate, "expeditionWorld.isLeaving(p)", 1, true)
					and string.find(gate, "hubTransit.isTravelling(p)", 1, true),
				"grant gate"
			)
			local port = s.read(PORT)
			expect(string.find(port, "throw = bowEnabled,", 1, true), "the same switch as the bow")
			expect(
				string.find(port, '"BowShot", "SpearThrow", "SpearShot" }', 1, true),
				"remotes checked both ways"
			)
			local _, hard = string.gsub(port, "throw = true", "")
			eq(hard, 0, "never hard-enabled")
			local bound = {}
			for _, path in ipairs(s.listAll("src")) do
				if
					string.find(path, "%.luau$")
					and string.find(s.read(path), 'EldoriaInput.on("throwSpear"', 1, true)
				then
					table.insert(bound, path)
				end
			end
			eq(#bound, 1, "one script throws on X (InputMap): " .. table.concat(bound, ", "))
		end,
	},
}

return cases
