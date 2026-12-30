--!strict
-- G2b-2b-2: pure WorldGrantRules (fake clock, fake players) plus source guards for the world grant
-- call sites (EldoriaGrantItem bridge, pickups, loot chests, starter chest, enemy loot, tools).
-- Subject: { rules, read, listAll }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PICKUPS = "src/server/EldoriaPickups.server.luau"
local CHESTS = "src/server/EldoriaLootChests.server.luau"
local SERVICE = "src/server/LootContainerService.luau"
local HOUSES = "src/server/HouseContainers.luau"
local PLACED = "src/server/PlacedContainers.luau"
local CONTAINER_USE = "src/server/ContainerUse.luau"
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
			local function roll(): { any }
				rolls += 1
				return { { itemId = "Wood", count = rolls } }
			end
			local asked: { any } = {}
			local function answer(ok: boolean, code: string?): (any) -> (boolean, string?)
				return function(one: any): (boolean, string?)
					table.insert(asked, one)
					return ok, code
				end
			end
			local chest = r.newContainer()
			-- player A is full: chest stays open, the roll is kept
			local nested: any = nil
			local result = r.search(chest, roll, function(one: any): (boolean, string?)
				nested = r.search(chest, roll, answer(true))
				return answer(false, "full")(one)
			end)
			check(asked[1].itemId == "Wood" and asked[1].count == 1 and rolls == 1, "first roll")
			check(nested.outcome == "busy" and #asked == 1, "busy while a grant is in flight")
			check(result.outcome == "kept" and chest.open and not chest.busy, "full keeps chest open")
			-- player B in a row gets the SAME roll (no re-roll)
			check(
				r.search(chest, roll, answer(false, "unavailable")).outcome == "kept",
				"unavailable keeps the roll"
			)
			check(asked[2] == asked[1] and rolls == 1, "kept roll is reused, no re-roll")
			result = r.search(chest, roll, answer(true))
			check(asked[3] == asked[1] and rolls == 1, "still the same roll")
			check(result.outcome == "granted" and result.granted[1] == asked[1], "success")
			check(not chest.open and chest.pending == nil and not chest.busy, "closed, roll cleared")
			check(r.search(chest, roll, answer(true)).outcome == "closed", "closed")
			check(rolls == 1 and #asked == 3, "closed chest does not roll and grants nothing")
			r.refill(chest)
			result = r.search(chest, roll, answer(false, "invalid"))
			check(asked[4].count == 2 and rolls == 2, "refill rolls fresh")
			check(result.outcome == "dropped" and result.dropped[1] == asked[4], "invalid drops")
			check(chest.open and chest.pending == nil, "dropped roll, chest open")
			r.search(chest, roll, answer(true))
			check(asked[5].count == 3 and rolls == 3, "next trigger rolls again")
		end,
	},
	{
		name = "world grant: an empty container closes until the refill, without a grant and without a new roll",
		run = function(s)
			local r = s.rules
			local rolls, grants = 0, 0
			local function roll(): { any }
				rolls += 1
				return {}
			end
			local function grant(): boolean
				grants += 1
				return true
			end
			local box = r.newContainer()
			check(r.search(box, roll, grant).outcome == "empty" and not box.open, "empty closes it")
			for _ = 1, 5 do
				check(r.search(box, roll, grant).outcome == "closed", "stays closed")
			end
			check(rolls == 1 and grants == 0, "one roll, the bridge is never asked")
			r.refill(box)
			check(r.search(box, roll, grant).outcome == "empty" and rolls == 2, "a refill rolls once more")
		end,
	},
	{
		name = "world grant: a partial grant leaves only the rest; the rest never comes with a second helping",
		run = function(s)
			local r = s.rules
			local rolls = 0
			local content = { { itemId = "Wood", count = 3 }, { itemId = "Herb", count = 1 } }
			local function roll(): { any }
				rolls += 1
				return content
			end
			local given: { string } = {}
			local refused: { [string]: string } = { Wood = "full" }
			local function grant(one: any): (boolean, string?)
				if refused[one.itemId] then
					return false, refused[one.itemId]
				end
				table.insert(given, one.itemId)
				return true, nil
			end
			local box = r.newContainer()
			local result = r.search(box, roll, grant)
			check(result.outcome == "granted" and #result.granted == 1, "the second roll fits")
			check(box.open and #box.pending == 1 and box.pending[1].itemId == "Wood", "only the rest is left")
			check(#content == 2, "the list of the caller is not changed")
			check(r.search(box, roll, grant).outcome == "kept", "still full")
			refused = {}
			result = r.search(box, roll, grant)
			check(result.outcome == "granted" and not box.open and box.pending == nil, "the rest closes it")
			check(table.concat(given, ",") == "Herb,Wood" and rolls == 1, "each roll exactly once")
			-- The rest is dropped as invalid after something was granted: closed, not rolled again.
			r.refill(box)
			refused = { Wood = "full" }
			r.search(box, roll, grant)
			refused = { Wood = "invalid" }
			check(r.search(box, roll, grant).outcome == "dropped" and not box.open, "paid already: closed")
			check(rolls == 2 and #given == 3, "no second helping")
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
				-- The fourth is the Studio-only test enemy spawn of the weapon picker (it answers "limit").
				count(server, 'Instance.new("BindableFunction")') == 4,
				"server creates four BindableFunctions"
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
			-- and only show effects (SpellCastCases). The ninth is the look choice in EldoriaRaceSystem (#338, grants nothing). The tenth is the Studio-only test shop RemoteFunction (EldoriaDevShop). The eleventh is the Studio-only weapon picker (EldoriaTestPicker, TestPickerCases).
			-- The twelfth is the tutorial switch (TutorialSetting: one boolean, grants nothing, TutorialCases).
			-- The thirteenth is the Studio-only combat test corner (EldoriaArenaServer, ArenaCases).
			-- The fourteenth shows the shots of enemies (EnemyShotService, server to client, only with a switch, EnemyShotCases).
			check(
				remotes == 14,
				"remote creation count is 14 (4 + settlement helper + realm exit + 2 spell preview + look + Studio test shop + picker + tutorial switch + Studio test corner + enemy shots), got "
					.. remotes
			)
			for _, path in ipairs({ PICKUPS, SERVICE }) do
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
			-- Chests, house containers and hand-placed ones have no way to an item but the service; the latter two
			-- reach it through ContainerUse.
			for path, link in
				{
					[CHESTS] = "LootContainerService.attach({",
					[CONTAINER_USE] = "LootContainerService.attach({",
					[HOUSES] = "ContainerUse.makeUsable({",
					[PLACED] = "ContainerUse.makeUsable({",
				}
			do
				local text = s.read(path)
				check(string.find(text, link, 1, true), path .. " uses the service")
				for _, banned in ipairs({
					'Instance.new("BindableEvent")',
					'Instance.new("RemoteEvent")',
					"EldoriaGrantItem",
					"Invoke",
					"WorldGrantRules",
					".Triggered",
				}) do
					check(not string.find(text, banned, 1, true), path .. " must not contain " .. banned)
				end
			end
			check(
				string.find(s.read(CHESTS), "LootContainerService.start()", 1, true),
				"the service is started"
			)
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
			local service = s.read(SERVICE)
			local invoke = string.find(service, "pcall(grantBridge.Invoke", 1, true)
			local found = string.find(service, '"loot.found"', 1, true)
			check(invoke and found and invoke < found, "Found after Invoke")
			for _, path in ipairs({ CHESTS, SERVICE }) do
				check(
					not string.find(s.read(path), "SetAttribute", 1, true),
					"no replicated chest attributes"
				)
			end
			-- A house container publishes how it opens, never what it holds.
			local allowed = { Open = 1, OpenAngle = 1, OpenSeconds = 1, Range = 1, Label = 1, Doorway = 1 }
			allowed.HingeSign, allowed.SlideDistance = 1, 1
			for name in string.gmatch(s.read(HOUSES), 'SetAttribute%("(%w+)"') do
				check(allowed[name], "attribute " .. name .. " of a house container")
			end
			check(
				string.find(service, "WorldGrantRules.search(state, spec.roll, ", 1, true),
				"roll via state"
			)
			check(string.find(s.read(CHESTS), "local itemId, count = rollLoot()", 1, true), "chest roll")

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
			local add = slice(server, "local function addItem(player, itemId, count, chest)", "\nend\n")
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
