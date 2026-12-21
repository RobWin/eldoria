--!strict
--[[
	Eldoria inventory command handler (slice G3b-1 of docs/INVENTORY-DESIGN.md, contract in
	docs/INVENTORY-PROTOCOL.md). Server side, PURE: no top-level game/service access, no requires, no
	remote and no import side effects. Every effect is injected through `deps`; the production
	wiring (the InventoryCommand remote, EldoriaServer) is slice G3b-2 and does not exist yet.

	The handler is FULLY SYNCHRONOUS: nothing between validation and commit can yield, so no other
	command or grant can interleave. A text guard in the tests forbids yielding calls in this file.

	deps (all required unless marked optional):
	  protocol                         Eldoria.InventoryProtocol (validateCommand, encodeReject)
	  layout(player, op) -> (ok, code)                       Port.layout
	  dropStack(player, id, n?) -> (ok, code, basket)        Port.dropStack (basket { itemId, count, extras })
	  restoreDropped(player, basket) -> (ok, code)           Port.restoreDropped
	  revision(player) -> integer                            Port.revision
	  gridSnapshot(player) -> snapshot message?              Port.gridSnapshot
	  spawnDrop(player, basket) -> (ok, cut, bagId)          see InventoryCommands.makeSpawnDrop
	  countDropBags(userId) -> number                        live drop bags of that owner
	  bagCount() -> number                                   all live ground bags
	  maxBags                                                GroundBagCore.MAX_BAGS
	  isAlive(player) -> boolean
	  position(player) -> position?                          server-side root position only
	  destroyTools(player, itemId)                           removes materialized Tools of itemId
	  ledgerCount(player, itemId) -> number                  units of itemId still owned
	  known(itemId) -> boolean                               item catalog check
	  send(player, message)                                  server -> client message
	  resync(player)                                         sends a fresh snapshot
	  spill(player, { [itemId] = count })                    last resort when a restore fails
	  now() -> seconds                                       injected clock (token bucket)
	  warn(text)                                             optional diagnostics sink

	API: InventoryCommands.new(deps) -> { handle(player, raw), forget(player) }. `handle` never
	throws for any `raw`. Loot ops answer `not_allowed` until slice G3c.
]]

local InventoryCommands = {}

-- Token bucket per player: RATE tokens per second, at most BURST stored.
InventoryCommands.RATE = 10
InventoryCommands.BURST = 5
-- Live drop bags one owner may have at the same time.
InventoryCommands.MAX_DROP_BAGS_PER_OWNER = 3

local LAYOUT_OPS = { move = true, rotate = true, merge = true, split = true }
local LOOT_OPS = { lootTake = true, lootTakeAll = true, lootClose = true }

local REQUIRED = {
	"layout",
	"dropStack",
	"restoreDropped",
	"revision",
	"gridSnapshot",
	"spawnDrop",
	"countDropBags",
	"bagCount",
	"isAlive",
	"position",
	"destroyTools",
	"ledgerCount",
	"known",
	"send",
	"resync",
	"spill",
	"now",
}

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isCount(v: any): boolean
	return finite(v) and v >= 1 and v % 1 == 0
end

-- Drop basket { itemId, count } -> ground-bag basket { [itemId] = count }, or nil when malformed.
function InventoryCommands.toBagBasket(basket: any): { [string]: number }?
	if type(basket) ~= "table" then
		return nil
	end
	local itemId, count = basket.itemId, basket.count
	if type(itemId) ~= "string" or itemId == "" or not isCount(count) then
		return nil
	end
	return { [itemId] = count }
end

-- Production adapter for deps.spawnDrop: converts the drop basket and spawns a 'drop' bag at the
-- player's server-side position. Returns (ok, cut, bagId) exactly like GroundBagService:spawnBag.
function InventoryCommands.makeSpawnDrop(bagService: any, positionOf: (any) -> any)
	return function(player: any, basket: any): (boolean, { [string]: number }, number?)
		local bagBasket = InventoryCommands.toBagBasket(basket)
		if bagBasket == nil then
			return false, {}, nil
		end
		local position = positionOf(player)
		if position == nil then
			return false, {}, nil
		end
		return bagService:spawnBag(position, bagBasket, "drop", player.UserId)
	end
end

function InventoryCommands.new(deps: any)
	assert(type(deps) == "table", "deps required")
	for _, name in REQUIRED do
		assert(type(deps[name]) == "function", "InventoryCommands dependency missing: " .. name)
	end
	local protocol = deps.protocol
	assert(type(protocol) == "table", "InventoryCommands dependency missing: protocol")
	assert(type(protocol.validateCommand) == "function", "protocol.validateCommand required")
	assert(type(protocol.encodeReject) == "function", "protocol.encodeReject required")
	assert(
		type(deps.maxBags) == "number" and deps.maxBags >= 1,
		"InventoryCommands dependency missing: maxBags"
	)

	local buckets: { [any]: { tokens: number, at: number } } = {}

	local function report(text: string)
		if type(deps.warn) == "function" then
			pcall(deps.warn, "[Eldoria] " .. text)
		end
	end

	local function currentRevision(player: any): number
		local ok, rev = pcall(deps.revision, player)
		if ok and finite(rev) and rev >= 0 then
			return rev
		end
		return 0
	end

	local function reject(player: any, code: any)
		local message = protocol.encodeReject(
			if type(code) == "string" then code else "unavailable",
			currentRevision(player)
		)
		local ok, err = pcall(deps.send, player, message)
		if not ok then
			report("inventory reject could not be sent: " .. tostring(err))
		end
	end

	local function resync(player: any)
		local ok, err = pcall(deps.resync, player)
		if not ok then
			report("inventory resync failed: " .. tostring(err))
		end
	end

	-- Token bucket with the injected clock. A broken clock never refills (fail closed).
	local function take(player: any): boolean
		local okNow, now = pcall(deps.now)
		local bucket = buckets[player]
		if bucket == nil then
			bucket = { tokens = InventoryCommands.BURST, at = if okNow and finite(now) then now else 0 }
			buckets[player] = bucket
		elseif okNow and finite(now) and now > bucket.at then
			bucket.tokens =
				math.min(InventoryCommands.BURST, bucket.tokens + (now - bucket.at) * InventoryCommands.RATE)
			bucket.at = now
		end
		if bucket.tokens >= 1 then
			bucket.tokens -= 1
			return true
		end
		return false
	end

	-- Calls a dependency that answers a boolean; a raise counts as false (fail closed).
	local function yes(fn: (...any) -> any, ...: any): boolean
		local ok, result = pcall(fn, ...)
		return ok and result == true
	end

	local function numberOf(fn: (...any) -> any, ...: any): number?
		local ok, result = pcall(fn, ...)
		if ok and finite(result) then
			return result
		end
		return nil
	end

	-- Item id of the stack `instanceId` in the player's current snapshot, or nil.
	local function stackItem(player: any, instanceId: string): (string?, string?)
		local ok, snapshot = pcall(deps.gridSnapshot, player)
		if not ok or type(snapshot) ~= "table" or type(snapshot.stacks) ~= "table" then
			return nil, "unavailable"
		end
		for _, stack in snapshot.stacks do
			if type(stack) == "table" and stack.instanceId == instanceId then
				if type(stack.itemId) == "string" then
					return stack.itemId, nil
				end
				return nil, "unavailable"
			end
		end
		return nil, "not_found"
	end

	-- Puts { [itemId] = count } back; anything that cannot be restored is spilled. True when all of
	-- it went back into the inventory.
	local function restoreOrSpill(player: any, entries: { [string]: number }): boolean
		local clean = true
		for itemId, count in entries do
			local okCall, ok, code =
				pcall(deps.restoreDropped, player, { itemId = itemId, count = count, extras = {} })
			if not okCall or ok ~= true then
				clean = false
				report(
					string.format(
						"drop restore of %s x%s failed (%s); spilling it",
						tostring(itemId),
						tostring(count),
						tostring(if okCall then code else ok)
					)
				)
				local okSpill, err = pcall(deps.spill, player, { [itemId] = count })
				if not okSpill then
					report("drop spill failed: " .. tostring(err))
				end
			end
		end
		return clean
	end

	local function drop(player: any, cmd: any)
		if not yes(deps.isAlive, player) then
			reject(player, "not_allowed")
			return
		end
		local okPos, position = pcall(deps.position, player)
		if not okPos or position == nil then
			reject(player, "unavailable")
			return
		end
		local itemId, lookupCode = stackItem(player, cmd.id)
		if itemId == nil then
			reject(player, lookupCode)
			return
		end
		-- Unknown items are refused up front: a bag would drop them and a restore would refuse them.
		if not yes(deps.known, itemId) then
			reject(player, "not_allowed")
			return
		end
		local okUser, userId = pcall(function()
			return player.UserId
		end)
		local own = numberOf(deps.countDropBags, if okUser then userId else nil)
		local all = numberOf(deps.bagCount)
		if own == nil or all == nil then
			reject(player, "unavailable")
			return
		end
		if own >= InventoryCommands.MAX_DROP_BAGS_PER_OWNER then
			reject(player, "not_allowed")
			return
		end
		-- A drop must never evict anyone's bags: refuse while the global cap is reached.
		if all >= deps.maxBags then
			reject(player, "not_allowed")
			return
		end

		local okDrop, dropped, code, basket = pcall(deps.dropStack, player, cmd.id, cmd.n)
		if not okDrop or dropped ~= true then
			if not okDrop then
				report("dropStack raised: " .. tostring(dropped))
			end
			reject(player, if okDrop then code else "unavailable")
			resync(player)
			return
		end
		local bagBasket = InventoryCommands.toBagBasket(basket)
		if bagBasket == nil then
			report("dropStack returned a malformed basket")
			reject(player, "unavailable")
			resync(player)
			return
		end

		local okSpawn, spawned, cut, bagId = pcall(deps.spawnDrop, player, basket)
		local cutEmpty = type(cut) == "table" and next(cut) == nil
		if okSpawn and spawned == true and bagId ~= nil and cutEmpty then
			-- Tools are destroyed only after the bag exists, and only when no unit is left.
			local left = numberOf(deps.ledgerCount, player, basket.itemId)
			if left == 0 then
				local okTools, err = pcall(deps.destroyTools, player, basket.itemId)
				if not okTools then
					report("drop could not destroy tools: " .. tostring(err))
				end
			end
			resync(player)
			return
		end

		-- Restore rule: when NO bag exists (failure, raise, refused, or ok without a bag id), the
		-- WHOLE dropped basket goes back. When a bag exists but entries were cut, only the cut goes
		-- back: the bag already holds the rest.
		local restore: { [string]: number } = bagBasket
		if okSpawn and spawned == true and bagId ~= nil then
			restore = {}
			if type(cut) == "table" then
				for id, n in cut do
					if type(id) == "string" and isCount(n) then
						restore[id] = n
					else
						report("drop spawn returned a malformed cut entry")
					end
				end
			end
		elseif not okSpawn then
			report("drop spawn raised: " .. tostring(spawned))
		end
		if not restoreOrSpill(player, restore) then
			report("drop failed and could not be restored completely")
		end
		reject(player, "unavailable")
		resync(player)
	end

	local function dispatch(player: any, raw: any)
		local cmd, code = protocol.validateCommand(raw)
		if cmd == nil then
			reject(player, code or "bad_request")
			return
		end
		if not take(player) then
			reject(player, "rate_limited")
			return
		end
		if LOOT_OPS[cmd.op] then
			-- G3c: the loot viewer is not wired yet.
			reject(player, "not_allowed")
			return
		end
		if cmd.rev ~= currentRevision(player) then
			reject(player, "stale")
			resync(player)
			return
		end
		if LAYOUT_OPS[cmd.op] then
			local op = { kind = cmd.op, id = cmd.id, x = cmd.x, y = cmd.y, rot = cmd.rot, n = cmd.n }
			local okCall, ok, layoutCode = pcall(deps.layout, player, op)
			if not okCall or ok ~= true then
				if not okCall then
					report("layout raised: " .. tostring(ok))
				end
				reject(player, if okCall then layoutCode else "unavailable")
			end
			resync(player)
			return
		end
		if cmd.op == "drop" then
			drop(player, cmd)
			return
		end
		reject(player, "bad_request")
	end

	local commands = {}

	function commands.handle(player: any, raw: any)
		local ok, err = pcall(dispatch, player, raw)
		if not ok then
			report("inventory command failed: " .. tostring(err))
			pcall(reject, player, "unavailable")
		end
	end

	function commands.forget(player: any)
		buckets[player] = nil
	end

	return commands
end

return InventoryCommands
