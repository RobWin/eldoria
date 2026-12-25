--!strict
-- Studio-only bow test kit (docs/RANGED-ANIMATION.md section 9, slice 3b): kit list, switch, grant rules on the
-- real LoadReadiness.drive with a fake scheduler, grid fit on the real vendor Inventory and gate, source guards.
-- Lune only: no real Player, signal or BindableFunction.
-- Subject: { places, travel, kit, ranged, readiness, items, starters, grants, gate, owner, grid, newVendor, read, listAll }.
type Case = { name: string, run: (any) -> () }

local SCRIPT = "src/server/EldoriaBowTestKit.server.luau"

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

-- One fake player with a load state; reply(itemId) -> ok, code scripts the grant bridge.
local function world(s: any, state: string?): any
	local w: any = {
		player = {},
		state = state,
		handlers = {},
		granted = {},
		calls = 0,
		timers = {},
		cancelled = 0,
		warnings = {},
		reply = function(): (boolean, string?)
			return true, nil
		end,
	}
	w.granter = s.kit.newGranter({
		drive = function(_player: any, apply: () -> ()): () -> ()
			return s.readiness.drive(function(handler: () -> ())
				w.handlers[handler] = true
				return function()
					w.handlers[handler] = nil
				end
			end, function()
				return w.state
			end, function(current: any)
				return s.readiness.starterKitAction(current, false)
			end, apply)
		end,
		grant = function(_player: any, itemId: string, count: number): (boolean, string?)
			w.calls += 1
			local ok, code = w.reply(itemId)
			if ok then
				w.granted[itemId] = (w.granted[itemId] or 0) + count
			end
			return ok, code
		end,
		delay = function(seconds: number, fn: () -> ()): any
			local timer = { seconds = seconds, fn = fn }
			table.insert(w.timers, timer)
			return timer
		end,
		cancel = function(timer: any)
			local at = table.find(w.timers, timer)
			expect(at, "only a pending timer is cancelled")
			table.remove(w.timers, at)
			w.cancelled += 1
		end,
		warn = function(message: string)
			table.insert(w.warnings, message)
		end,
	})
	function w.setState(new: string)
		w.state = new
		for handler in pairs(table.clone(w.handlers)) do
			handler()
		end
	end
	-- Runs the pending timer; false when there is none.
	function w.tick(): boolean
		local timer = table.remove(w.timers, 1)
		if not timer then
			return false
		end
		eq(timer.seconds, 0.5, "retry spacing")
		timer.fn()
		return true
	end
	return w
end

local function expectFullKit(s: any, w: any, label: string)
	local n = 0
	for _, entry in ipairs(s.kit.KIT) do
		eq(w.granted[entry.itemId], entry.count, label .. " " .. entry.itemId)
		n += 1
	end
	for _ in pairs(w.granted) do
		n -= 1
	end
	eq(n, 0, label .. " nothing else")
end

local cases: { Case } = {
	{
		name = "ranged weapon rule: bow and crossbow only, strict",
		run = function(s)
			eq(s.ranged.isRanged("bow"), true, "bow")
			eq(s.ranged.isRanged("crossbow"), true, "crossbow")
			for _, other in ipairs({ "sword", "Bow", "", 1, true, {} } :: { any }) do
				eq(s.ranged.isRanged(other), false, tostring(other))
			end
			eq(s.ranged.isRanged(nil), false, "nil")
		end,
	},
	{
		name = "bow test kit: granted in Studio only, never on a live server",
		run = function(s)
			eq(s.kit.shouldGrant(true), true, "Studio")
			eq(s.kit.shouldGrant(false), false, "live server")
			eq(s.kit.shouldGrant(nil), false, "nil")
		end,
	},
	{
		name = "bow test kit: exact list of real items, one stack each",
		run = function(s)
			local expected: { [string]: number } = {
				Shortbow = 1,
				HuntingCrossbow = 1,
				WoodenShield = 1,
				SpearHuman = 1,
				ElderStaff = 1,
				Arrow = 40,
				WarArrow = 40,
				FireArrow = 40,
				CrossbowBolt = 40,
			}
			eq(#s.kit.KIT, 9, "entries")
			for _, entry in ipairs(s.kit.KIT) do
				eq(entry.count, expected[entry.itemId], entry.itemId)
				expected[entry.itemId] = nil
				local def = s.items[entry.itemId]
				expect(def ~= nil and entry.count <= def.maxStack, entry.itemId .. " fits one stack")
			end
			expect(next(expected) == nil, "no entry missing or duplicated")
			expect(table.isfrozen(s.kit) and table.isfrozen(s.kit.KIT), "frozen")
		end,
	},
	{
		name = "bow test kit: waits for Ready, grants once, repeated watch and later state changes grant nothing",
		run = function(s)
			local w = world(s, nil)
			w.granter.watch(w.player)
			w.setState("Loading")
			eq(w.calls, 0, "nothing before Ready")
			w.setState("Ready")
			expectFullKit(s, w, "first grant")
			w.granter.watch(w.player)
			w.setState("Loading")
			w.setState("Ready")
			eq(w.calls, 9, "one call per entry in the whole session")
			eq(next(w.handlers), nil, "the state listener is gone")
			eq(#w.warnings + #w.timers, 0, "no warning, no timer")

			local late = world(s, "Ready")
			late.granter.watch(late.player)
			expectFullKit(s, late, "already Ready")
		end,
	},
	{
		name = "bow test kit: a Failed load grants nothing, even if the state changes later",
		run = function(s)
			local w = world(s, "Loading")
			w.granter.watch(w.player)
			w.setState("Failed")
			w.setState("Ready")
			eq(w.calls, 0, "no grant")
			eq(next(w.handlers), nil, "listener dropped")
		end,
	},
	{
		name = "bow test kit: unavailable is retried at the same entry, nothing is granted twice",
		run = function(s)
			local w = world(s, "Ready")
			local refusals = 3
			w.reply = function(itemId: string): (boolean, string?)
				if itemId == "Arrow" and refusals > 0 then
					refusals -= 1
					return false, "unavailable"
				end
				return true, nil
			end
			w.granter.watch(w.player)
			eq(w.granted.Shortbow, 1, "entries before the refusal")
			eq(w.granted.WarArrow, nil, "entries after it wait")
			for _ = 1, 3 do
				expect(w.tick(), "a retry is pending")
			end
			eq(w.tick(), false, "no further retry")
			expectFullKit(s, w, "after retries")
			eq(w.calls, 12, "9 grants and 3 refusals")
			eq(#w.warnings, 0, "no warning")
		end,
	},
	{
		name = "bow test kit: gives up after 10 unavailable answers with one warning",
		run = function(s)
			local w = world(s, "Ready")
			w.reply = function(): (boolean, string?)
				return false, "unavailable"
			end
			w.granter.watch(w.player)
			local guard = 0
			while w.tick() do
				guard += 1
				expect(guard < 50, "the retry is bounded")
			end
			eq(w.calls, 10, "tries")
			eq(#w.warnings, 1, "one warning")
		end,
	},
	{
		name = "bow test kit: full and other failures are not retried, warn once and keep the other entries",
		run = function(s)
			for _, code in ipairs({ "full", "invalid", "error: x" }) do
				local w = world(s, "Ready")
				w.reply = function(itemId: string): (boolean, string?)
					if itemId == "Shortbow" or itemId == "HuntingCrossbow" then
						return false, code
					end
					return true, nil
				end
				w.granter.watch(w.player)
				eq(w.calls, 9, code .. ": one call per entry")
				eq(#w.timers, 0, code .. ": no retry")
				eq(#w.warnings, 1, code .. ": one warning")
				expect(string.find(w.warnings[1], "Shortbow (" .. code .. ")", 1, true), code .. " named")
				eq(w.granted.CrossbowBolt, 40, code .. ": the rest is granted")
			end
		end,
	},
	{
		name = "bow test kit: leaving cancels the retry and the state listener; a rejoin is a new session",
		run = function(s)
			local w = world(s, "Ready")
			w.reply = function(): (boolean, string?)
				return false, "unavailable"
			end
			w.granter.watch(w.player)
			eq(#w.timers, 1, "retry pending")
			w.granter.release(w.player)
			eq(#w.timers, 0, "retry cancelled")
			eq(w.cancelled, 1, "through cancel")
			w.granter.release(w.player) -- idempotent

			local waiting = world(s, "Loading")
			waiting.granter.watch(waiting.player)
			waiting.granter.release(waiting.player)
			waiting.setState("Ready")
			eq(waiting.calls, 0, "no grant after leaving")
			waiting.granter.watch(waiting.player)
			expectFullKit(s, waiting, "new session")
		end,
	},
	{
		name = "bow test kit: fits the 10x6 grid next to the starter tools in either order (real Inventory and gate)",
		run = function(s)
			for _, kitFirst in ipairs({ true, false }) do
				local inventory, newPlayer = s.newVendor()
				local counter = 0
				local gate = s.gate.new({
					gridOwner = s.owner,
					gridInventory = s.grid,
					defs = function(itemId: string)
						return s.items[itemId]
					end,
					newId = function(): string
						counter += 1
						return "g" .. counter
					end,
					width = s.gate.DEFAULT_WIDTH,
					height = s.gate.DEFAULT_HEIGHT,
				})
				eq(s.gate.DEFAULT_WIDTH * s.gate.DEFAULT_HEIGHT, 60, "grid size")
				inventory.setCapacityGate(gate)
				local grants = s.grants.new({
					inventory = inventory,
					gate = gate,
					itemKnown = function(itemId: string): boolean
						return s.items[itemId] ~= nil
					end,
					warn = function() end,
				})
				local player = newPlayer(64)
				local function starters()
					for _, itemId in ipairs(s.starters) do
						local ok, code = grants.add(player, itemId, 1)
						expect(ok, "starter " .. itemId .. " refused: " .. tostring(code))
					end
				end
				if not kitFirst then
					starters()
				end
				for _, entry in ipairs(s.kit.KIT) do
					local ok, code = grants.add(player, entry.itemId, entry.count)
					expect(ok, entry.itemId .. " refused: " .. tostring(code))
				end
				if kitFirst then
					starters()
				end
				for _, entry in ipairs(s.kit.KIT) do
					eq(inventory.getQty(player, entry.itemId), entry.count, "ledger " .. entry.itemId)
				end
			end
		end,
	},
	{
		name = "bow test kit: sandbox always, hub and realm only for a join without a transit nonce",
		run = function(s)
			for _, row in
				ipairs({
					{ "sandbox", true, true },
					{ "hub", true, false },
					{ "realm", true, false },
					{ "unknown", false, false },
					{ "Hub", false, false },
					{ "", false, false },
					{ 1, false, false },
				} :: { { any } })
			do
				local label = tostring(row[1])
				eq(s.kit.grantsFor(row[1], nil), row[2], label .. " fresh join")
				eq(s.kit.grantsFor(row[1], "nonce"), row[3], label .. " arrival")
				eq(s.kit.grantsInRole(row[1]), row[2], label .. " place")
			end
			eq(s.kit.grantsFor(nil, nil), false, "no role, fresh join")
			eq(s.kit.grantsFor(nil, "nonce"), false, "no role, arrival")
			eq(s.kit.grantsInRole(nil), false, "no role")

			-- The real place table: every place of the universe and any other place.
			local places = s.places
			local ids = { places.HUB_PLACE_ID }
			for _, id in pairs(places.REALMS) do
				table.insert(ids, id)
			end
			eq(#ids, 6, "hub, four realms and the combined place")
			for _, id in ipairs(ids) do
				local role = places.role(id, places.UNIVERSE_ID)
				eq(s.kit.grantsFor(role, nil), true, id .. " fresh join")
				eq(s.kit.grantsFor(role, "nonce"), false, id .. " arrival")
				eq(places.boot(id, places.UNIVERSE_ID).transit, true, id .. " has a nonce to read")
			end
			eq(places.boot(0, 0).transit, false, "the sandbox reads no nonce")
			eq(s.kit.grantsFor(places.role(0, 0), nil), true, "unsaved Studio file")
		end,
	},
	{
		name = "bow test kit: in a Studio realm it is granted exactly when there is no way back (TravelRules)",
		run = function(s)
			-- Both rules ask the same question: did this player arrive through a departure?
			for _, nonce in ipairs({ false, "nonce" } :: { any }) do
				local joinNonce = if nonce == false then nil else nonce
				eq(
					s.kit.grantsFor("realm", joinNonce),
					not s.travel.canTeleport(true, false, joinNonce),
					"realm, nonce " .. tostring(joinNonce)
				)
			end
		end,
	},
	{
		name = "bow test kit guard: Studio, then role, then transit; every watch behind the nonce rule",
		run = function(s)
			local source = s.read(SCRIPT)
			local studioAt = string.find(source, "BowTestKit.shouldGrant(RunService:IsStudio())", 1, true)
			local roleAt = string.find(
				source,
				"local role = PlaceConfig.role(game.PlaceId, game.GameId)\n"
					.. "if not BowTestKit.grantsInRole(role) then\n\treturn\nend\n",
				1,
				true
			)
			local transitAt = string.find(
				source,
				"local TransitWorld = if PlaceConfig.boot(game.PlaceId, game.GameId).transit\n"
					.. "\tthen require(script.Parent.TransitWorld)\n\telse nil\n",
				1,
				true
			)
			local bridgeAt = string.find(source, "EldoriaGrantItem", 1, true)
			expect(
				studioAt
					and roleAt
					and transitAt
					and bridgeAt
					and studioAt < roleAt
					and roleAt < transitAt
					and transitAt < bridgeAt,
				"Studio guard, then the role guard, then the transit and the wiring"
			)
			expect(
				string.find(
					source,
					"local function onPlayerAdded(player)\n"
						.. "\tlocal joinNonce = if TransitWorld then TransitWorld.joinNonce(player) else nil\n"
						.. "\tif BowTestKit.grantsFor(role, joinNonce) then\n\t\tgranter.watch(player)\n\tend\nend\n",
					1,
					true
				),
				"the nonce rule decides per player"
			)
			local _, watches = string.gsub(source, "granter%.watch", "")
			eq(watches, 1, "no other way to a watch")
			-- Transit stays with its owners: nothing but joinNonce, and no run, realm or gate module.
			for member in string.gmatch(source, "TransitWorld[%.:]([%w_]+)") do
				eq(member, "joinNonce", "TransitWorld member")
			end
			for _, needle in ipairs({
				".get(",
				"RunController",
				"ExpeditionWorld",
				"RealmEntry",
				"RealmReturn",
				"HubGates",
				"SettlementSession",
			}) do
				expect(not string.find(source, needle, 1, true), "the kit script must not use " .. needle)
			end
		end,
	},
	{
		name = "bow test kit guard: Studio check before any side effect, canonical bridge, no spawn hook, one reader",
		run = function(s)
			local source = s.read(SCRIPT)
			local at = 1
			for _, needle in ipairs({
				"if not BowTestKit.shouldGrant(RunService:IsStudio()) then\n\treturn\nend\n",
				'ServerStorage:WaitForChild("EldoriaGrantItem", 30)',
				"pcall(grantBridge.Invoke, grantBridge, player, itemId, count)",
				"Players.PlayerRemoving:Connect(granter.release)",
				"Players.PlayerAdded:Connect(onPlayerAdded)",
				"for _, player in ipairs(Players:GetPlayers()) do\n\tonPlayerAdded(player)\nend\n",
			}) do
				local found = string.find(source, needle, at, true)
				expect(found, "missing or out of order: " .. needle)
				at = (found :: number) + #needle
			end
			local guard = string.find(source, "if not BowTestKit.shouldGrant(", 1, true) :: number
			for _, needle in ipairs({
				":Connect(",
				"Instance.new",
				"task.",
				":Invoke",
				"SetAttribute",
				"newGranter",
				"TransitWorld",
			}) do
				local first = string.find(source, needle, 1, true)
				expect(first == nil or first > guard, needle .. " before the Studio guard")
			end
			for _, needle in ipairs({ "CharacterAdded", "EldoriaEquipTool", "SurvivorCorePort", "systems" }) do
				expect(not string.find(source, needle, 1, true), "the kit script must not use " .. needle)
			end
			local readers = {}
			for _, path in ipairs(s.listAll("src")) do
				local normal = string.gsub(path, "\\", "/")
				if
					string.find(normal, "%.luau$")
					and not string.find(normal, "Eldoria/BowTestKit.luau", 1, true)
					and string.find(s.read(path), "BowTestKit", 1, true)
				then
					table.insert(readers, normal)
				end
			end
			eq(#readers, 1, "readers: " .. table.concat(readers, ", "))
			expect(string.find(readers[1], SCRIPT, 1, true), "the only reader is the server script")
		end,
	},
}

return cases
