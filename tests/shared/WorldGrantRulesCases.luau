--!strict
-- G2b-2b-2: pure WorldGrantRules (fake clock, fake players) plus source guards for the world grant
-- call sites (EldoriaGrantItem bridge, pickups, loot chests, starter chest, enemy loot, tools).
-- Subject: { rules, read, listAll }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PICKUPS = "src/server/EldoriaPickups.server.luau"
local CHESTS = "src/server/EldoriaLootChests.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
-- Retired remote name, split so this guard file does not itself match a repo-wide grep.
local OLD_PICKUP_REMOTE = "EldoriaPickup" .. "Collected"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function slice(text: string, startNeedle: string, endNeedle: string): string
	local a = string.find(text, startNeedle, 1, true)
	check(a, "missing: " .. startNeedle)
	local b = string.find(text, endNeedle, a :: number, true)
	check(b, "missing end after: " .. startNeedle)
	return string.sub(text, a :: number, b :: number)
end

local function count(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local found = string.find(text, needle, at, true)
		if not found then
			return n
		end
		n += 1
		at = found + #needle
	end
end

local cases: { Case } = {
	{
		name = "world grant: normalize fails closed on error, nil, non-boolean and unknown codes",
		run = function(s)
			local r = s.rules
			local ok, code = r.normalize(true, true)
			check(ok == true and code == nil, "true is a grant")
			ok, code = r.normalize(true, false, "full")
			check(ok == false and code == "full", "full is kept")
			ok, code = r.normalize(true, false, "invalid")
			check(ok == false and code == "invalid", "invalid is kept")
			ok, code = r.normalize(false, "boom")
			check(ok == false and code == "unavailable", "pcall error fails closed")
			ok, code = r.normalize(true, nil)
			check(ok == false and code == "unavailable", "nil fails closed")
			ok, code = r.normalize(true, 1)
			check(ok == false and code == "unavailable", "number is not a grant")
			ok, code = r.normalize(true, "true")
			check(ok == false and code == "unavailable", "string is not a grant")
			ok, code = r.normalize(true, false, "weird")
			check(ok == false and code == "unavailable", "unknown code becomes unavailable")
			ok = r.normalize(nil, true)
			check(ok == false, "a non-true pcall flag is never a grant")
		end,
	},
	{
		name = "world grant: validCount accepts integers 1..99 only",
		run = function(s)
			local r = s.rules
			for _, good in ipairs({ 1, 2, 50, 99 }) do
				check(r.validCount(good), "accepts " .. good)
			end
			local bads: { any } = { 0, -1, 100, 1.5, 0 / 0, math.huge, -math.huge, "1", true }
			for _, bad in ipairs(bads) do
				check(not r.validCount(bad), "rejects " .. tostring(bad))
			end
			check(not r.validCount(nil), "rejects nil")
		end,
	},
	{
		name = "world grant: pickup retry window is per (player, part) on a fake clock",
		run = function(s)
			local r = s.rules
			local readyAt = {}
			local a, b, partX, partY = {}, {}, {}, {}
			check(r.canTry(readyAt, a, partX, 10), "first touch allowed")
			r.markRefused(readyAt, a, partX, 10, 1.5)
			check(not r.canTry(readyAt, a, partX, 10), "same instant blocked")
			check(not r.canTry(readyAt, a, partX, 11.49), "inside the window blocked")
			check(r.canTry(readyAt, a, partX, 11.5), "window end allowed")
			check(r.canTry(readyAt, a, partY, 10), "other part not blocked")
			check(r.canTry(readyAt, b, partX, 10), "other player not blocked")
			r.markRefused(readyAt, a, partX, 20)
			check(not r.canTry(readyAt, a, partX, 21.4), "default window is RETRY_SECONDS")
			check(r.canTry(readyAt, a, partX, 20 + r.RETRY_SECONDS), "default window ends")
			r.clearRetry(readyAt, a, partX)
			check(readyAt[a] == nil, "clearing the last key drops the player entry")
			check(r.canTry(readyAt, a, partX, 20), "cleared entry allows a try")
		end,
	},
	{
		name = "world grant: Inventory full notify is throttled to one per 2 s per player",
		run = function(s)
			local r = s.rules
			local readyAt = {}
			local a, b = {}, {}
			local sent = 0
			for t = 0, 5.9, 0.1 do
				if r.allowNotify(readyAt, a, t, 2) then
					sent += 1
				end
			end
			check(sent == 3, "three notices in 6 s, got " .. sent)
			check(r.allowNotify(readyAt, b, 0.5, 2), "other player independent")
			check(r.FULL_NOTIFY_SECONDS == 2, "default interval is 2 s")
			readyAt[a] = nil -- PlayerRemoving
			check(r.allowNotify(readyAt, a, 6.0, 2), "cleared player notifies again")
		end,
	},
	{
		name = "world grant: chest keeps the roll on full, drops it on invalid, clears it on success",
		run = function(s)
			local r = s.rules
			local rolls = 0
			local function roll(): (string, number)
				rolls += 1
				return "Wood", rolls
			end
			local chest = r.newChest()
			-- player A is full: chest stays open, the roll is kept
			local first = r.chestBegin(chest, roll)
			check(first and first.itemId == "Wood" and first.count == 1 and rolls == 1, "first roll")
			check(r.chestBegin(chest, roll) == nil, "busy while a grant is in flight")
			check(r.chestFinish(chest, false, "full") == "kept" and chest.open, "full keeps chest open")
			-- player B in a row gets the SAME roll (no re-roll)
			local second = r.chestBegin(chest, roll)
			check(second == first and rolls == 1, "kept roll is reused, no re-roll")
			check(r.chestFinish(chest, false, "unavailable") == "kept", "unavailable keeps the roll")
			local third = r.chestBegin(chest, roll)
			check(third == first and rolls == 1, "still the same roll")
			check(r.chestFinish(chest, true) == "granted", "success")
			check(not chest.open and chest.pendingRoll == nil and not chest.busy, "closed, roll cleared")
			check(r.chestBegin(chest, roll) == nil and rolls == 1, "closed chest does not roll")
			r.chestRefill(chest)
			local fresh = r.chestBegin(chest, roll)
			check(fresh and fresh.count == 2 and rolls == 2, "refill rolls fresh")
			check(r.chestFinish(chest, false, "invalid") == "dropped", "invalid drops")
			check(chest.open and chest.pendingRoll == nil, "dropped roll, chest open")
			local after = r.chestBegin(chest, roll)
			check(after and after.count == 3 and rolls == 3, "next trigger rolls again")
		end,
	},
	{
		name = "world grant: personal chest, one state and cooldown per player with an injected clock",
		run = function(s)
			local r = s.rules
			local rolls = 0
			local function roll(): (string, number)
				rolls += 1
				return "Wood", rolls
			end
			local p = r.newPersonalChest()
			local a, b = 101, 202
			check(r.personalIsOpen(p, a, 0) and r.personalIsOpen(p, b, 0), "open for everybody")
			local first = r.personalBegin(p, a, 0, roll)
			check(first and first.count == 1, "A rolls")
			check(r.personalBegin(p, a, 0, roll) == nil, "A busy while the grant is in flight")
			local other = r.personalBegin(p, b, 0, roll)
			check(other and other.count == 2, "B rolls its own loot while A is busy")
			check(r.personalFinish(p, a, 1, true, nil, 180) == "granted", "A granted")
			check(not r.personalIsOpen(p, a, 100), "A cooling down")
			check(r.personalBegin(p, a, 100, roll) == nil, "A cannot open during the cooldown")
			check(r.personalFinish(p, b, 1, false, "full", 180) == "kept", "B full keeps the roll")
			check(r.personalIsOpen(p, b, 2), "B's chest stays open")
			-- B leaves: open entry and pending roll are pruned; A's closed entry stays
			r.personalLeave(p, b)
			check(p.entries[b] == nil and p.entries[a] ~= nil, "open entry pruned, closed entry kept")
			local again = r.personalBegin(p, b, 3, roll)
			check(again and again.count == 3, "B rolls fresh after rejoin")
			r.personalFinish(p, b, 3, false, "full", 180)
			-- A leaves and rejoins inside the cooldown: still closed
			r.personalLeave(p, a)
			check(p.entries[a] ~= nil and not r.personalIsOpen(p, a, 150), "closed entry survives a leave")
			check(r.personalBegin(p, a, 150, roll) == nil, "no reopen by rejoining")
			-- refill time passes: opens, and the stale entry is pruned
			check(r.personalIsOpen(p, a, 181), "A refilled after 180 s")
			local refilled = r.personalBegin(p, a, 181, roll)
			check(refilled and refilled.count == 4, "A rolls fresh after the refill")
			r.personalFinish(p, a, 181, false, "invalid", 180)
			check(r.personalIsOpen(p, a, 182), "dropped roll leaves the chest open")
			-- a closed entry of an absent player is pruned once its time has passed
			r.personalBegin(p, 303, 200, roll)
			r.personalFinish(p, 303, 200, true, nil, 180)
			r.personalLeave(p, 303)
			check(p.entries[303] ~= nil, "closed entry kept after leaving")
			r.personalPrune(p, 381)
			check(p.entries[303] == nil, "pruned after the refill time")
			-- leave while in flight: the open entry goes when the grant fails
			local flight = r.personalBegin(p, 404, 400, roll)
			check(flight ~= nil, "404 in flight")
			r.personalLeave(p, 404)
			r.personalFinish(p, 404, 401, false, "unavailable", 180)
			check(p.entries[404] == nil, "left during the grant: pruned after the failed grant")
		end,
	},
	{
		name = "world grant guard: one EldoriaGrantItem bridge, OnInvoke before Parent, handler never yields",
		run = function(s)
			local server = s.read(SERVER)
			check(count(server, 'Name = "EldoriaGrantItem"') == 1, "exactly one EldoriaGrantItem creation")
			local block =
				slice(server, "local grantItemFunc = Instance.new(", "grantItemFunc.Parent = ServerStorage")
			local onInvoke = string.find(block, "grantItemFunc.OnInvoke = function(", 1, true)
			check(onInvoke, "OnInvoke set inside the creation block, before Parent")
			local handler = slice(block, "grantItemFunc.OnInvoke = function(", "\nend\n")
			for _, token in ipairs({
				"wait(",
				"WaitForChild",
				"Invoke(",
				"Async",
				"task.",
				"delay(",
				"spawn(",
				":Wait(",
			}) do
				check(not string.find(handler, token, 1, true), "handler must not yield: " .. token)
			end
			check(string.find(handler, 'player:IsA("Player")', 1, true), "validates the player")
			check(string.find(handler, 'type(itemId) ~= "string"', 1, true), "validates the item id")
			check(string.find(handler, "WorldGrantRules.validCount(count)", 1, true), "validates the count")
			check(string.find(handler, "notifyFull(player)", 1, true), "throttled full notice")
			-- Bridge is created after every boot error() check.
			local lastBoot = 0
			for at in string.gmatch(server, '()error%("%[Eldoria%] SurvivorCore') do
				lastBoot = math.max(lastBoot, at :: any)
			end
			local created = string.find(server, "local grantItemFunc = Instance.new(", 1, true)
			check(lastBoot > 0 and created and created > lastBoot, "bridge after the boot checks")
			-- EldoriaGetInventory, EldoriaGrantItem and EldoriaGetWeaponTooltip.
			check(
				count(server, 'Instance.new("BindableFunction")') == 3,
				"server creates three BindableFunctions"
			)
			check(not string.find(server, "CooldownGate", 1, true), "CooldownGate stays out of EldoriaServer")
		end,
	},
	{
		name = "world grant guard: old bridges gone, only InventoryCommand added, pickups and chests use the bridge",
		run = function(s)
			local remotes = 0
			for _, path in ipairs(s.listAll("src")) do
				local text = s.read(path)
				check(
					not string.find(text, OLD_PICKUP_REMOTE, 1, true),
					path .. " names " .. OLD_PICKUP_REMOTE
				)
				check(not string.find(text, "EldoriaLootBridge", 1, true), path .. " names EldoriaLootBridge")
				-- Navigation party remotes (NavigationPartyServer) are counted by NavigationCases, not here.
				if not string.find(path, "NavigationPartyServer", 1, true) then
					remotes += count(text, 'Instance.new("RemoteEvent")')
				end
				remotes += count(text, 'Instance.new("RemoteFunction")')
				remotes += count(text, 'Instance.new("UnreliableRemoteEvent")')
			end
			for _, path in ipairs(s.listAll("tools")) do
				local text = s.read(path)
				check(
					not string.find(text, OLD_PICKUP_REMOTE, 1, true),
					path .. " names " .. OLD_PICKUP_REMOTE
				)
				check(not string.find(text, "EldoriaLootBridge", 1, true), path .. " names EldoriaLootBridge")
			end
			-- G3b-2B: one of the remotes is the ONE InventoryCommand RemoteEvent in EldoriaServer. WeatherChanged was
			-- removed with the weather state attributes; #2 added the one creation helper in EldoriaSettlement;
			-- the realm exit added its one intent remote in ExpeditionWorld (it grants nothing). WeaponCondition in
			-- EldoriaServer only sends display data to the owner. The two of EldoriaSpellCast exist only in Studio
			-- and only show effects (SpellCastCases). The ninth is the look choice in EldoriaRaceSystem (#338, grants nothing).
			check(
				remotes == 9,
				"remote creation count is 8 (4 + settlement helper + realm exit + 2 spell preview + look), got "
					.. remotes
			)
			for _, path in ipairs({ PICKUPS, CHESTS }) do
				local text = s.read(path)
				check(
					not string.find(text, 'Instance.new("BindableEvent")', 1, true),
					path .. " creates a BindableEvent"
				)
				check(
					not string.find(text, 'Instance.new("RemoteEvent")', 1, true),
					path .. " creates a RemoteEvent"
				)
				check(
					string.find(text, 'ServerStorage:WaitForChild("EldoriaGrantItem", 30)', 1, true),
					path .. " resolves the grant bridge"
				)
				check(
					string.find(text, "WorldGrantRules.normalize(pcall(grantBridge.Invoke", 1, true),
					path .. " pcall"
				)
			end
		end,
	},
	{
		name = "world grant guard: pickup notifies +1 only after success and clears Taken on failure",
		run = function(s)
			local pickups = s.read(PICKUPS)
			local touch = slice(pickups, "part.Touched:Connect(function(other)", "\n\tend)\n")
			check(string.find(touch, "or not grantBridge then", 1, true), "fails closed without the bridge")
			local retry =
				string.find(touch, "WorldGrantRules.canTry(retryAt, player, part, os.clock())", 1, true)
			local taken = string.find(touch, 'part:SetAttribute("Taken", true)', 1, true)
			local invoke = string.find(touch, "pcall(grantBridge.Invoke", 1, true)
			local failure = string.find(touch, "if not ok then", 1, true)
			local plus = string.find(touch, '"+1 "', 1, true)
			check(retry and taken and invoke and failure and plus, "pickup steps present")
			check(retry < taken and taken < invoke and invoke < failure and failure < plus, "pickup order")
			local branch = slice(string.sub(touch, failure :: number), "if not ok then", "\t\t\treturn\n")
			check(string.find(branch, 'part:SetAttribute("Taken", nil)', 1, true), "Taken cleared on failure")
			check(string.find(branch, "WorldGrantRules.markRefused(", 1, true), "retry window on failure")
			local hide = string.find(touch, "part.Transparency = 1", 1, true)
			check(hide and hide > (failure :: number), "part hidden only after success")
			check(string.find(pickups, "retryAt[player] = nil", 1, true), "retry table cleaned on leave")
		end,
	},
	{
		name = "world grant guard: chest Found after Invoke, roll is closure-local; enemy loot and tools gated",
		run = function(s)
			local chests = s.read(CHESTS)
			local invoke = string.find(chests, "pcall(grantBridge.Invoke", 1, true)
			local found = string.find(chests, '"Found "', 1, true)
			check(invoke and found and invoke < found, "Found after Invoke")
			check(not string.find(chests, "SetAttribute", 1, true), "no replicated chest attributes")
			check(
				string.find(
					chests,
					"WorldGrantRules.personalBegin(state, userId, os.clock(), rollLoot)",
					1,
					true
				),
				"roll via state"
			)

			local server = s.read(SERVER)
			-- G2b-2b-3a: enemy loot places what fits and announces only the placed amount.
			local loot = slice(server, "return SurvivorCorePort.addUpTo(killer, lootId, count)", "lootErr")
			local okAt = string.find(loot, "if placed > 0 then", 1, true)
			local looted = string.find(loot, '"Looted " .. placed', 1, true)
			local full = string.find(loot, "notifyFull(killer)", 1, true)
			check(
				okAt and looted and full and okAt < looted and looted < full,
				"Looted only for what was placed"
			)
			check(not string.find(server, "addItem(killer", 1, true), "enemy loot no longer uses addItem")

			local tool = slice(server, "local function wearFromGrid(player, itemId)", "\nend\n")
			check(string.find(tool, "SurvivorCorePort.stackIds(player)[itemId]", 1, true), "grid units only")
			local _, makes = string.gsub(server, "makeToolInstance", "")
			check(makes == 3, "only the reconcile deps make Tools (definition, use, one comment)")

			check(
				string.find(
					server,
					"fits = function(p, id)\n\t\treturn SurvivorCorePort.fitCount(p, id)",
					1,
					true
				),
				"GroundBagService fits wired to Port.fitCount"
			)
			local add = slice(server, "local function addItem(player, itemId, count)", "\nend\n")
			local portAdd = string.find(add, "SurvivorCorePort.add(player, itemId, count)", 1, true)
			local sync = string.find(add, "syncInventory(player)", 1, true)
			local refuse = string.find(add, "return false, code", 1, true)
			check(portAdd and sync and refuse and refuse < sync, "addItem syncs only on success")
			check(string.find(server, "fullReadyAt[player] = nil", 1, true), "throttle cleared on leave")

			local port = s.read(PORT)
			check(count(port, "Port.add(") == 2, "Port.add( still exactly twice in the Port")
		end,
	},
}

return cases
