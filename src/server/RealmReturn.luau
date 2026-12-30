--!strict
-- Pure owner of a player's secured stash inside a realm, and of the way back to the hub. The stash is
-- what arrived from the hub plus what was extracted here; nobody can use it in a realm. When a run ends
-- by extraction, timeout or abort, or when a player without a run asks for it, the player returns to the
-- hub with it, and no new run starts meanwhile. A death alone returns nobody: the next run starts here.
--
-- Loadout: the part of the arrived stash that the player carried at the gate. It goes into the backpack
-- once, as soon as lootReady says so (the kit is there and a run exists) and before any return; only what
-- the inventory shows as arrived leaves the stash, the rest stays in it. Units that were worn at the gate go
-- first and straight into their empty slots; one that cannot be put on stays in the backpack.
--
-- ports (only depart may yield):
--   extracted(player) -> { [itemId] = count }   totals of the ExpeditionStash
--   projection(player), grant(player, itemId, count), lootReady(player)   optional, loadout delivery
--   importWeapons(player, weapons), exportWeapons(player), clearWeapons(player)   optional
--   order(basket) -> ids (optional)             delivery order; without it alphabetical
--   equipped(player) -> { [slot] = itemId }     optional, which of the extracted units were worn
--   worn(player) -> { [slot] = itemId } or nil, equipArrived(player, slot, itemId)   optional, worn equipment
--   mode() -> "normal" | "hardcore"             the GameMode of the death drain; only "normal" keeps worn pieces
--   packWorn(key, payload) -> answer            optional, the grantor of the ExpeditionStash: takes the pieces of
--                                               `worn` off into the stash, or changes nothing
--   dropExtracted(player) -> ()
--   canTravel(player) -> boolean                false in a Studio realm that was opened directly
--   isLoaded(player) -> boolean                 load state Ready; no departure before that
--   depart(player) -> (accepted, code)          persistent Transit departure to the hub
--   delay(seconds, fn) -> cancel
--   tell(player, message, color) -> ()          message: a string, or { key, args } of the Loc catalog

export type Stash = { [string]: number }

local RealmReturn = {}

RealmReturn.RESULT_SECONDS = 4 -- time to read the result of the run
RealmReturn.RETRY_SECONDS = 3
RealmReturn.STAGES = { "campfire", "tent", "house" } -- hideout stages in order; pinned to Hideout.STAGES by a test
RealmReturn.MAX_WORKBENCH = 3 -- highest workbench level; pinned to Settlement.MAX_LEVEL by a test
-- Grant key of the gear worn on the way home: this and the run id, or a fresh GUID without a run. No run id
-- (a GUID) starts like that.
RealmReturn.WORN_KEY_PREFIX = "worn:"

function RealmReturn.new(ports: any): any
	local self: any = {}
	local arrived: { [any]: Stash } = {}
	local imported: { [any]: { [string]: boolean } } = {}
	local returning: { [any]: { cancel: (() -> ())?, told: boolean? } } = {}
	local loadout: { [any]: Stash } = {} -- still to be put into the backpack
	local equipped: { [any]: { [string]: string } } = {} -- [slot] = item id: which of it goes into a slot
	local stages: { [any]: string } = {} -- hideout stage; belongs to the player: kept by release, cleared by leave
	local workbenches: { [any]: number } = {} -- settlement workbench level above 1; kept and cleared like the stage

	local function add(into: Stash, from: Stash)
		for itemId, count in pairs(from) do
			into[itemId] = (into[itemId] or 0) + count
		end
	end

	-- Transit holder. Nothing changes the content between the end of a run and the return, so freeze
	-- only has to copy it.
	-- The extracted counts travel a second time as `loot`: the hub puts them into the backpack.
	function self.freeze(player: any): (Stash, string?, any)
		local loot: Stash = {}
		add(loot, ports.extracted(player))
		local stash: Stash = {}
		add(stash, arrived[player] or {})
		add(stash, loot)
		local weapons = if ports.exportWeapons then ports.exportWeapons(player) else nil
		local worn = if ports.equipped then ports.equipped(player) else {}
		return stash,
			nil,
			{
				loot = if next(loot) then loot else nil,
				weapons = weapons,
				equipped = if next(worn) then worn else nil,
				stage = stages[player],
				workbench = workbenches[player],
			}
	end

	function self.release(player: any, travelled: boolean)
		if travelled then
			arrived[player] = nil
			loadout[player] = nil
			equipped[player] = nil
			ports.dropExtracted(player)
			if ports.clearWeapons then
				ports.clearWeapons(player)
			end
		end
	end

	-- Moves up to `wanted` units out of the stash into the backpack. Returns the units that arrived.
	local function hand(player: any, itemId: string, wanted: number): number
		local stash = arrived[player]
		local count = math.min(wanted, stash and stash[itemId] or 0)
		if count <= 0 then
			return 0
		end
		local before = ports.projection(player)[itemId] or 0
		local ok, err = pcall(ports.grant, player, itemId, count)
		local moved = math.clamp((ports.projection(player)[itemId] or 0) - before, 0, count)
		stash[itemId] = if stash[itemId] > moved then stash[itemId] - moved else nil
		if not ok then
			ports.tell(player, "Part of your gear could not be handed out: " .. tostring(err), "red")
		end
		return moved
	end

	-- The units that were worn: into the backpack one by one and from there into their empty slots. `rest` loses
	-- them; a refused item is taken off it completely. Returns true when a unit was refused.
	local function handWorn(player: any, slots: { [string]: string }, rest: Stash): boolean
		if ports.worn == nil then
			return false
		end
		local names: { string } = {}
		for slot in pairs(slots) do
			table.insert(names, slot)
		end
		table.sort(names)
		local refused = false
		for _, slot in ipairs(names) do
			local itemId = slots[slot]
			local worn = ports.worn(player)
			if worn == nil or worn[slot] ~= nil or (rest[itemId] or 0) < 1 then
				continue
			end
			if hand(player, itemId, 1) == 1 then
				rest[itemId] -= 1
				pcall(ports.equipArrived, player, slot, itemId)
			else
				rest[itemId] = 0
				refused = true
			end
		end
		return refused
	end

	-- Puts the loadout into the backpack. Call after anything that may make the player ready.
	function self.deliver(player: any)
		local wanted = loadout[player]
		if wanted == nil or returning[player] ~= nil or ports.grant == nil then
			return
		end
		if not (ports.lootReady(player) and ports.isLoaded(player)) then
			return
		end
		local slots = equipped[player] or {}
		loadout[player] = nil -- tried once: nothing can deliver it a second time
		equipped[player] = nil
		-- The inventory's own order (large first) keeps the grid from fragmenting.
		local ordered, ids = false, nil
		if ports.order then
			ordered, ids = pcall(ports.order, wanted)
		end
		if not ordered or type(ids) ~= "table" then
			ids = {}
			for itemId in pairs(wanted) do
				table.insert(ids, itemId)
			end
			table.sort(ids)
		end
		local rest = table.clone(wanted)
		local short = handWorn(player, slots, rest)
		for _, itemId in ipairs(ids) do
			local stash = arrived[player]
			local count = math.min(rest[itemId], stash and stash[itemId] or 0)
			if hand(player, itemId, count) < count then
				short = true
			end
		end
		if short then
			ports.tell(
				player,
				"Not all of your gear fits into your backpack. The rest stays in your travelling chest.",
				"yellow"
			)
		end
	end

	function self.import(player: any, stash: Stash, id: string, extras: any): boolean
		local seen = imported[player] or {}
		imported[player] = seen
		if not seen[id] then
			seen[id] = true
			arrived[player] = arrived[player] or {}
			add(arrived[player], stash)
			if extras and extras.weapons and ports.importWeapons then
				ports.importWeapons(player, extras.weapons)
			end
			local stage = if extras then extras.stage else nil
			if
				type(stage) == "string"
				and table.find(RealmReturn.STAGES :: { any }, stage)
				and (
					stages[player] == nil
					or table.find(RealmReturn.STAGES :: { any }, stage) :: number
						> table.find(RealmReturn.STAGES :: { any }, stages[player]) :: number
				)
			then
				stages[player] = stage -- the higher one stays
			end
			local workbench = if extras then extras.workbench else nil
			if
				type(workbench) == "number"
				and workbench % 1 == 0
				and workbench <= RealmReturn.MAX_WORKBENCH
				and workbench > (workbenches[player] or 1)
			then
				workbenches[player] = workbench -- the higher one stays
			end
			if extras and extras.loadout then
				loadout[player] = loadout[player] or {}
				add(loadout[player], extras.loadout)
				equipped[player] = equipped[player] or {}
				for slot, itemId in pairs(extras.equipped or {}) do
					equipped[player][slot] = itemId
				end
			end
		end
		self.deliver(player)
		return true
	end

	function self.isReturning(player: any): boolean
		return returning[player] ~= nil
	end

	-- Normal mode: what is still worn goes into the stash, once per id. Never raises.
	local function packWorn(player: any, packId: string)
		if ports.packWorn == nil then
			return
		end
		local ok, packed = pcall(function(): boolean
			if ports.mode() ~= "normal" then
				return true
			end
			local worn = ports.worn(player)
			if worn == nil then
				return false
			end
			local counts: Stash = {}
			for _, itemId in pairs(worn) do
				counts[itemId] = (counts[itemId] or 0) + 1
			end
			if next(counts) == nil then
				return true
			end
			local lots = {}
			for itemId, count in pairs(counts) do
				table.insert(lots, { lotId = itemId, qty = count })
			end
			local key = RealmReturn.WORN_KEY_PREFIX .. packId
			local answer = ports.packWorn(key, { runId = key, ownerId = player, lots = lots })
			return answer == "committed" or answer == "duplicate"
		end)
		if not (ok and packed) then
			pcall(
				ports.tell,
				player,
				"The gear you wear could not be packed. It does not come with you to the hub.",
				"red"
			)
		end
	end
	self.packWorn = packWorn -- also for a player who leaves (RealmLeave), only while not returning

	-- packId: names the packing of the worn gear (timeout, abort, a request without a run). nil packs nothing: an
	-- extraction has taken it already, and a realm without markers has no stash.
	function self.runEnded(player: any, packId: string?)
		if returning[player] ~= nil then
			return
		end
		if not ports.canTravel(player) then
			ports.tell(player, { key = "travel.no_way_back" }, "yellow")
			return
		end
		-- Only on a way home that exists, and before `returning` closes the grant gate a rollback needs.
		if packId ~= nil then
			packWorn(player, packId)
		end
		local entry: { cancel: (() -> ())?, told: boolean? } = { cancel = nil }
		returning[player] = entry
		ports.tell(player, { key = "travel.returning" }, "green")
		local function go()
			entry.cancel = nil
			if returning[player] ~= entry then
				return
			end
			local accepted, code = false, "not_loaded"
			if ports.isLoaded(player) then
				accepted, code = ports.depart(player)
			end
			if accepted or returning[player] ~= entry then
				return
			end
			if code == "invalid" then
				-- The same stash gives the same answer: say it once. A new request may try again.
				returning[player] = nil
				ports.tell(
					player,
					"Your secured loot cannot be sent to the hub. Nothing was sent; it is kept only as long as you stay here.",
					"red"
				)
				return
			end
			if code == "studio" and not entry.told then
				entry.told = true
				ports.tell(
					player,
					"The way back to the hub is unavailable right now. It is tried again while you stay here.",
					"yellow"
				)
			end
			entry.cancel = ports.delay(RealmReturn.RETRY_SECONDS, go)
		end
		entry.cancel = ports.delay(RealmReturn.RESULT_SECONDS, go)
	end

	function self.leave(player: any)
		local entry = returning[player]
		if entry and entry.cancel then
			entry.cancel()
		end
		returning[player] = nil
		arrived[player] = nil
		imported[player] = nil
		loadout[player] = nil
		equipped[player] = nil
		stages[player] = nil
		workbenches[player] = nil
	end

	return self
end

return RealmReturn
