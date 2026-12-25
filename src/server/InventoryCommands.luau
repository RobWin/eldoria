--!strict
--[[
	Eldoria inventory command handler (slice G3b-1 of docs/INVENTORY-DESIGN.md, contract in
	docs/INVENTORY-PROTOCOL.md). Server side, PURE: no top-level game/service access, no requires, no
	remote and no import side effects. Every effect is injected through `deps`; the production
	wiring (the InventoryCommand remote) lives in EldoriaServer (slice G3b-2B).

	The handler is FULLY SYNCHRONOUS: nothing between validation and commit can yield, so no other
	command or grant can interleave. A text guard in the tests forbids yielding calls in this file.

	deps (all required unless marked optional):
	  protocol                         Eldoria.InventoryProtocol (validateCommand, encodeReject)
	  layout(player, op) -> (ok, code)                       Port.layout
	  dropStack(player, id, n?) -> (ok, code, basket)        Port.dropStack (basket { itemId, count, extras })
	  dropWorn(player, id) -> (ok, code, basket)             optional, Port.dropWorn: one worn piece
	  restoreDropped(player, basket) -> (ok, code)           Port.restoreDropped
	  revision(player) -> integer                            Port.revision
	  gridSnapshot(player) -> snapshot message?              Port.gridSnapshot
	  spawnDrop(player, basket, at?, kind, details?) -> (ok, cut, bagId)   see InventoryCommands.makeSpawnDrop
	  countDropBags(userId, kind) -> number                  live bags of that owner and kind, "drop" or "thrown" (cap check,
	                                                         and recount after a raising spawn)
	  bagCount() -> number                                   all live ground bags
	  maxBags                                                GroundBagCore.MAX_BAGS
	  isAlive(player) -> boolean
	  position(player) -> position?                          server-side root position only
	  destroyTools(player, itemId)                           the Tools follow what is still worn
	  ledgerCount(player, itemId) -> number                  units of itemId still owned
	  known(itemId) -> boolean                               item catalog check
	  send(player, message)                                  server -> client message
	  resync(player)                                         sends a fresh snapshot
	  spill(player, { [itemId] = count })                    last resort when a restore fails
	  now() -> seconds                                       injected clock (token bucket)
	  warn(text)                                             optional diagnostics sink
	  lootTake(player, bagId, itemId, n?) -> code            optional (G3c-2) GroundBagService:takeEntry
	                                                         (n nil = whole entry, else exactly n units)
	  lootTakeAll(player, bagId) -> code                     optional (G3c-2) GroundBagService:takeAll
	  lootClose(player, bagId)                               optional (G3c-2) GroundBagService:closeViewer
	  equip(player, id, slot?) -> (ok, code, limboBasket)    optional (S2b-2b) Port.equip
	  unequip(player, slot) -> (ok, code, limboBasket)       optional (S2b-2b) Port.unequip

	Equipment ops (S2b-2b) carry a rev: after the stale check they call the dep under pcall; a
	non-ok code is forwarded only when it is in protocol.REJECT_CODES (else 'unavailable'); a raise
	or a missing dep answers 'unavailable'; a non-empty limbo basket goes to `spill`; ALWAYS one
	resync.

	API: InventoryCommands.new(deps) -> { handle(player, raw), forget(player), canDropWorn(player, instanceId),
	dropWornAt(player, instanceId, position, details?) }. The last two are for server code (a thrown spear), take no
	rate-limit token, answer (ok, code) and send no reject; see their comments. `handle` never
	throws for any `raw`. Loot ops (G3c-2) carry no rev and trigger no extra resync: a take answers
	nothing on 'ok' (the service pushes), otherwise a reject from LOOT_CODES ('unavailable' for an
	unknown code, a raise or a missing dep); lootClose is never rejected and ALWAYS answers
	{t='lootClosed', bagId} from this handler. Every command (also a
	malformed one) costs a rate-limit token; an empty bucket answers ONE rate_limited reject per
	empty period and drops further commands silently (G3b-2A).
]]

local InventoryCommands = {}

-- Token bucket per player: RATE tokens per second, at most BURST stored.
InventoryCommands.RATE = 10
InventoryCommands.BURST = 5
-- Live drop bags one owner may have at the same time.
InventoryCommands.MAX_DROP_BAGS_PER_OWNER = 3
-- Thrown spears count on their own, so spears that lie around never block an ordinary drop, nor the other way round.
InventoryCommands.MAX_THROWN_BAGS_PER_OWNER = 3

local LAYOUT_OPS = { move = true, rotate = true, merge = true, split = true }
local LOOT_OPS = { lootTake = true, lootTakeAll = true, lootClose = true }
-- Reject codes a loot take may answer (a subset of the closed protocol set). Anything else,
-- including 'busy' (reserved, never emitted today) and a raised error, becomes 'unavailable'.
local LOOT_CODES =
	{ not_found = true, not_allowed = true, out_of_range = true, full = true, unavailable = true }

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

-- Production adapter for deps.spawnDrop: converts the drop basket and spawns a bag of `kind` ('drop', or
-- 'thrown' with its `details`) at `at` (a position of server code, never of a client), else at the
-- player's server-side position. Returns (ok, cut, bagId) exactly like GroundBagService:spawnBag.
--
-- CONTRACT (G3b-2A): GroundBagService:spawnBag raises only BEFORE it mutates any state. A raise
-- therefore means "no bag exists" and the handler restores the WHOLE dropped basket. The handler
-- does not trust this blindly: it compares deps.countDropBags(userId) before and after the spawn;
-- when the spawn raised but the owner's drop-bag count grew (or the count is unreadable), a bag
-- may exist, so it warns "UNKNOWN loss", restores NOTHING (no duplication) and rejects unavailable.
function InventoryCommands.makeSpawnDrop(bagService: any, positionOf: (any) -> any)
	return function(
		player: any,
		basket: any,
		at: any,
		kind: string,
		details: any
	): (boolean, { [string]: number }, number?)
		local bagBasket = InventoryCommands.toBagBasket(basket)
		if bagBasket == nil then
			return false, {}, nil
		end
		local position = if at ~= nil then at else positionOf(player)
		if position == nil then
			return false, {}, nil
		end
		return bagService:spawnBag(position, bagBasket, kind, player.UserId, details)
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

	local buckets: { [any]: { tokens: number, at: number, limited: boolean } } = {}
	local closeAnswered: { [any]: boolean } = {} -- one lootClosed answer per empty-bucket period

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

	-- Token bucket with the injected clock. A broken clock never refills (fail closed). Answers
	-- "ok" when a token was taken, "limited" for the FIRST refusal of an empty-bucket period (one
	-- rate_limited reject) and "silent" for every further refusal until a token is available again.
	local function take(player: any): string
		local okNow, now = pcall(deps.now)
		local bucket = buckets[player]
		if bucket == nil then
			bucket = {
				tokens = InventoryCommands.BURST,
				at = if okNow and finite(now) then now else 0,
				limited = false,
			}
			buckets[player] = bucket
		elseif okNow and finite(now) and now > bucket.at then
			bucket.tokens =
				math.min(InventoryCommands.BURST, bucket.tokens + (now - bucket.at) * InventoryCommands.RATE)
			bucket.at = now
		end
		if bucket.tokens >= 1 then
			bucket.tokens -= 1
			-- Refilled: a later empty period answers one rate_limited reject again.
			bucket.limited = false
			return "ok"
		end
		if bucket.limited then
			return "silent"
		end
		bucket.limited = true
		return "limited"
	end

	-- Safe text of any value: tostring may raise through a metatable.
	local function text(v: any): string
		local ok, s = pcall(tostring, v)
		return if ok and type(s) == "string" then s else "?"
	end

	local function field(t: any, key: string): string
		local ok, v = pcall(function()
			return t[key]
		end)
		return if ok then text(v) else "?"
	end

	local function who(player: any): string
		return field(player, "Name") .. " (" .. field(player, "UserId") .. ")"
	end

	local function rawBasket(basket: any): string
		if type(basket) ~= "table" then
			return text(basket)
		end
		return string.format(
			"{ itemId = %s, count = %s, extras = %s }",
			field(basket, "itemId"),
			field(basket, "count"),
			field(basket, "extras")
		)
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

	-- Where a dropped unit comes from: the snapshot list that names it and the removal. The client command knows
	-- only the grid; a worn piece leaves this way only when it is thrown. `kind` = the bag it becomes, `cap` = how many of
	-- those one owner may have.
	type Source =
		{ list: string, kind: string, cap: number, remove: (player: any, id: any, n: any) -> ...any }
	local GRID: Source = {
		list = "stacks",
		kind = "drop",
		cap = InventoryCommands.MAX_DROP_BAGS_PER_OWNER,
		remove = deps.dropStack,
	}
	local WORN: Source = {
		list = "equipment",
		kind = "thrown",
		cap = InventoryCommands.MAX_THROWN_BAGS_PER_OWNER,
		remove = function(player: any, id: any): ...any
			if type(deps.dropWorn) ~= "function" then
				return false, "unavailable", nil
			end
			return deps.dropWorn(player, id)
		end,
	}

	-- Item id of `instanceId` in that list of the player's current snapshot, or nil.
	local function stackItem(player: any, source: Source, instanceId: string): (string?, string?)
		local ok, snapshot = pcall(deps.gridSnapshot, player)
		if not ok or type(snapshot) ~= "table" or type(snapshot[source.list]) ~= "table" then
			return nil, "unavailable"
		end
		for _, stack in snapshot[source.list] do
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

	-- S2b-2b equip / unequip (see the header). Never throws.
	local function equipOp(player: any, cmd: any)
		local fn = if cmd.op == "equip" then deps.equip else deps.unequip
		if type(fn) ~= "function" then
			reject(player, "unavailable")
			resync(player)
			return
		end
		local okCall: boolean, ok: any, code: any, limbo: any
		if cmd.op == "equip" then
			okCall, ok, code, limbo = pcall(fn, player, cmd.id, cmd.slot)
		else
			okCall, ok, code, limbo = pcall(fn, player, cmd.slot)
		end
		if not okCall then
			report(cmd.op .. " raised: " .. text(ok))
			reject(player, "unavailable")
		else
			if type(limbo) == "table" and next(limbo) ~= nil then
				local basket: { [string]: number } = {}
				for id, n in limbo do
					if type(id) == "string" and isCount(n) then
						basket[id] = n
					else
						report(cmd.op .. " returned a malformed limbo entry")
					end
				end
				if next(basket) ~= nil then
					local okSpill, err = pcall(deps.spill, player, basket)
					if not okSpill then
						report(cmd.op .. " limbo spill failed: " .. text(err))
					end
				end
			end
			if ok ~= true then
				local codes = protocol.REJECT_CODES
				local known = type(code) == "string" and type(codes) == "table" and codes[code] == true
				reject(player, if known then code else "unavailable")
			end
		end
		resync(player)
	end

	local dropUnits: (
		player: any,
		source: Source,
		stackId: any,
		units: any,
		at: any,
		checkOnly: boolean?,
		details: any?
	) -> (boolean, string?, boolean, number?)

	-- The client command.
	local function drop(player: any, cmd: any)
		local ok, code, touched = dropUnits(player, GRID, cmd.id, cmd.n, nil)
		if not ok then
			reject(player, code)
		end
		if touched then
			resync(player)
		end
	end

	--[[
		The drop itself, for the client command and for server code. Returns (ok, code, touched, bagId); `touched` = the
		inventory may have changed, so the caller must resync. `at` = where the bag goes, nil = at the player.
		`checkOnly` stops before the first change: the bag caps, the lookup and the position were then fine. A worn piece that
		EquipmentOwner.takeWorn refuses (a starter piece, extras) is refused only at the removal itself.
	]]
	function dropUnits(
		player: any,
		source: Source,
		stackId: any,
		units: any,
		at: any,
		checkOnly: boolean?,
		details: any?
	): (boolean, string?, boolean, number?)
		if not yes(deps.isAlive, player) then
			return false, "not_allowed", false
		end
		if at == nil then
			local okPos, position = pcall(deps.position, player)
			if not okPos or position == nil then
				return false, "unavailable", false
			end
		end
		local itemId, lookupCode = stackItem(player, source, stackId)
		if itemId == nil then
			return false, lookupCode, false
		end
		-- Unknown items are refused up front: a bag would drop them and a restore would refuse them.
		if not yes(deps.known, itemId) then
			return false, "not_allowed", false
		end
		local okUser, userId = pcall(function()
			return player.UserId
		end)
		local own = numberOf(deps.countDropBags, if okUser then userId else nil, source.kind)
		local all = numberOf(deps.bagCount)
		if own == nil or all == nil then
			return false, "unavailable", false
		end
		if own >= source.cap then
			return false, "not_allowed", false
		end
		-- A drop must never evict anyone's bags: refuse while the global cap is reached.
		if all >= deps.maxBags then
			return false, "not_allowed", false
		end

		if checkOnly then
			if source == WORN and type(deps.dropWorn) ~= "function" then
				return false, "unavailable", false
			end
			return true, nil, false
		end
		local okDrop, dropped, code, basket = pcall(source.remove, player, stackId, units)
		if not okDrop or dropped ~= true then
			if not okDrop then
				report("dropStack raised: " .. tostring(dropped))
			end
			return false, if okDrop then code else "unavailable", true
		end
		local okBasket, bagBasket = pcall(InventoryCommands.toBagBasket, basket)
		if not okBasket or bagBasket == nil then
			-- Items were removed but nothing can be restored from this basket: never throw, say so.
			report(
				string.format(
					"UNKNOWN loss: dropStack ok with a malformed basket; player %s, instanceId %s, basket %s",
					who(player),
					text(stackId),
					rawBasket(basket)
				)
			)
			return false, "unavailable", true
		end

		local okSpawn, spawned, cut, bagId = pcall(deps.spawnDrop, player, basket, at, source.kind, details)
		local cutEmpty = type(cut) == "table" and next(cut) == nil
		if okSpawn and spawned == true and bagId ~= nil and cutEmpty then
			-- Tools are destroyed only after the bag exists, and only when no unit is left. An
			-- unreadable ledger keeps the Tools (no destroy).
			local left = numberOf(deps.ledgerCount, player, basket.itemId)
			if left == nil then
				report("ledgerCount unavailable after drop: " .. who(player) .. ", " .. text(basket.itemId))
			elseif left == 0 then
				local okTools, err = pcall(deps.destroyTools, player, basket.itemId)
				if not okTools then
					report("drop could not destroy tools: " .. tostring(err))
				end
			end
			return true, nil, true, bagId
		end

		-- Defensive check of the makeSpawnDrop contract: a raising spawn must not have left a bag.
		if not okSpawn then
			local after = numberOf(deps.countDropBags, if okUser then userId else nil, source.kind)
			if after == nil or after > own then
				report(
					string.format(
						"UNKNOWN loss: drop spawn raised (%s) but a bag may exist (drop bags %s -> %s); "
							.. "player %s, instanceId %s, basket %s; not restored",
						text(spawned),
						text(own),
						text(after),
						who(player),
						text(stackId),
						rawBasket(basket)
					)
				)
				return false, "unavailable", true
			end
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
		return false, "unavailable", true
	end

	-- lootClose is NEVER rejected: the dep detaches only a matching viewer, and this handler ALWAYS
	-- answers {t='lootClosed', bagId} (also to a non-viewer or for a stale bagId), so a client
	-- waiting on "Closing..." always gets its answer. GroundBagService:closeViewer stays silent.
	local function lootClose(player: any, cmd: any)
		if type(deps.lootClose) == "function" then
			local ok, err = pcall(deps.lootClose, player, cmd.bagId)
			if not ok then
				report("lootClose raised: " .. tostring(err))
			end
		end
		local message = if type(protocol.encodeLootClosed) == "function"
			then protocol.encodeLootClosed(cmd.bagId)
			else { t = "lootClosed", bagId = cmd.bagId }
		local ok, err = pcall(deps.send, player, message)
		if not ok then
			report("lootClosed could not be sent: " .. tostring(err))
		end
	end

	-- lootTake / lootTakeAll: the service answers a code and sends its own pushes (resync, loot,
	-- lootClosed). 'ok' sends nothing more; any other code is rejected, mapped into LOOT_CODES.
	local function lootTake(player: any, cmd: any)
		local fn = if cmd.op == "lootTake" then deps.lootTake else deps.lootTakeAll
		if type(fn) ~= "function" then
			reject(player, "unavailable")
			return
		end
		local okCall: boolean, code: any
		if cmd.op == "lootTake" then
			-- cmd.n is nil (whole entry) or a validated integer 1..MAX_COUNT (exactly n units).
			okCall, code = pcall(fn, player, cmd.bagId, cmd.itemId, cmd.n)
		else
			okCall, code = pcall(fn, player, cmd.bagId)
		end
		if not okCall then
			report(cmd.op .. " raised: " .. tostring(code))
			reject(player, "unavailable")
			return
		end
		if code == "ok" then
			return
		end
		reject(player, if type(code) == "string" and LOOT_CODES[code] then code else "unavailable")
	end

	local function loot(player: any, cmd: any)
		if cmd.op == "lootClose" then
			lootClose(player, cmd)
		else
			lootTake(player, cmd)
		end
	end

	local function dispatch(player: any, raw: any)
		-- The token is taken BEFORE validation: a malformed-payload flood costs tokens too.
		local admitted = take(player)
		if admitted == "ok" then
			closeAnswered[player] = nil
		else
			-- A well-formed lootClose is answered ONCE per empty-bucket period: the client waits on
			-- lootClosed ("Closing...") and would otherwise hang until the user presses close again.
			-- Further closes in the same period stay silent, so this cannot amplify a flood.
			if not closeAnswered[player] then
				local closeCmd = protocol.validateCommand(raw)
				if closeCmd ~= nil and closeCmd.op == "lootClose" then
					closeAnswered[player] = true
					lootClose(player, closeCmd)
					return
				end
			end
			if admitted == "limited" then
				reject(player, "rate_limited")
			end
			return
		end
		local cmd, code = protocol.validateCommand(raw)
		if cmd == nil then
			reject(player, code or "bad_request")
			return
		end
		if LOOT_OPS[cmd.op] then
			-- Loot ops carry no rev: they are checked against live bag state (no stale check).
			loot(player, cmd)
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
		if cmd.op == "equip" or cmd.op == "unequip" then
			equipOp(player, cmd)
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

	-- Whether dropWornAt would get past every check that comes before the first change. Changes nothing.
	function commands.canDropWorn(player: any, instanceId: any): (boolean, string?)
		local okCall, ok, code = pcall(dropUnits, player, WORN, instanceId, 1, nil, true)
		if not okCall then
			report("drop check failed: " .. tostring(ok))
			return false, "unavailable"
		end
		return ok, code
	end

	-- Lays the worn piece `instanceId` down as a "thrown" bag at `position` (server code only: a client position is never
	-- accepted here); `details` goes to the bag. Third result: the bag id. The same path as the drop command, with its caps, restore and spill; a restore puts the piece
	-- into the grid, not back into its slot. Always resyncs; the caller reports a refusal.
	function commands.dropWornAt(
		player: any,
		instanceId: any,
		position: any,
		details: any?
	): (boolean, string?, number?)
		local okCall, ok, code = true, false, "unavailable" :: string?
		local bagId: number? = nil
		if position ~= nil then
			local _touched
			okCall, ok, code, _touched, bagId =
				pcall(dropUnits, player, WORN, instanceId, 1, position, false, details)
		end
		resync(player)
		if not okCall then
			report("drop failed: " .. tostring(ok))
			return false, "unavailable"
		end
		return ok, code, bagId
	end

	-- Drops the player's bucket, including its rate_limited flag.
	function commands.forget(player: any)
		buckets[player] = nil
		closeAnswered[player] = nil
	end

	return commands
end

return InventoryCommands
