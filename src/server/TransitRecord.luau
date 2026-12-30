--!strict
-- Pure rules of the temporary transit record (ADR 0024): what a player's stash looks like while it
-- crosses from one place to another. No Roblox services. Carried items and worn equipment are packed into
-- the stash before a departure and marked as `loadout`; `equipped` only says which of those units were worn.
-- The record is written only by servers; the client sees the nonce, never the content.

export type Stash = { [string]: number }
export type Equipped = { [string]: string }
export type Look = { [string]: string } -- [slot] = option id of the chosen look, for the record's race
-- Rolled weapons and shields; a shield has the damageRoll 1.
export type Weapons = { [string]: { { rarity: string, damageRoll: number, durability: number } } }
export type Record = {
	v: number,
	userId: number,
	nonce: string,
	destinationPlaceId: number,
	issuedAt: number, -- epoch seconds
	race: string?,
	stash: Stash,
	loot: Stash?, -- the part of the stash that was extracted just now (goes to the backpack in the hub)
	loadout: Stash?, -- the part that was carried at the gate (goes to the backpack in a realm)
	weapons: Weapons?, -- per item the records of the stashed units, oldest first; loot or loadout are the last
	equipped: Equipped?, -- [slot] = item id: units of the loot or loadout that were worn (a hint, never extra units)
	stage: string?, -- hideout stage (campfire, tent, house); absent = none
	workbench: number?, -- settlement workbench level above 1; absent = 1
	look: Look?, -- chosen character look; absent = none
	claimedBy: string?, -- set = tombstone, never claimable again
}
export type Expected = { userId: number, placeId: number?, nonce: string?, now: number }

local TransitRecord = {}

TransitRecord.VERSION = 1
TransitRecord.TTL_SECONDS = 300 -- a trip record and every tombstone
TransitRecord.RECOVERY_TTL_SECONDS = 1800 -- an unclaimed recovery record
TransitRecord.MAX_ENTRIES = 256
TransitRecord.MAX_COUNT = 1000000000
TransitRecord.MAX_NONCE_LENGTH = 50
TransitRecord.MAX_WEAPONS = 128
TransitRecord.MAX_SHIELDS = 32 -- apart from the weapons (WeaponInstances.MAX_SHIELD_RECORDS)
TransitRecord.MAX_EQUIPPED = 16
TransitRecord.MAX_LOOK_ENTRIES = 10 -- a race has at most 9 LookData slots (Human)
TransitRecord.MAX_LOOK_LENGTH = 32
TransitRecord.STAGES = table.freeze({ "campfire", "tent", "house" }) -- pinned to Hideout.STAGES by a test
TransitRecord.MAX_WORKBENCH = 3 -- pinned to Settlement.MAX_LEVEL by a test
local MAX_RARITY_LENGTH = 16
local MAX_ITEM_ID_LENGTH = 64
local MAX_SLOT_LENGTH = 16

local function isInteger(value: any, min: number, max: number): boolean
	return type(value) == "number" and value == value and value >= min and value <= max and value % 1 == 0
end

function TransitRecord.isNonce(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= TransitRecord.MAX_NONCE_LENGTH
end

-- nil when the stash is well formed, else a reason.
function TransitRecord.checkStash(stash: any): string?
	if type(stash) ~= "table" then
		return "stash is not a table"
	end
	local entries = 0
	for itemId, count in pairs(stash) do
		entries += 1
		if entries > TransitRecord.MAX_ENTRIES then
			return "too many entries"
		end
		if type(itemId) ~= "string" or #itemId == 0 or #itemId > MAX_ITEM_ID_LENGTH then
			return "invalid item id"
		end
		if not isInteger(count, 1, TransitRecord.MAX_COUNT) then
			return "invalid count of " .. itemId
		end
	end
	return nil
end

local function checkShape(record: any): string?
	if
		record.v ~= TransitRecord.VERSION
		or not isInteger(record.userId, -2 ^ 53, 2 ^ 53)
		or not TransitRecord.isNonce(record.nonce)
		or not isInteger(record.destinationPlaceId, 1, 2 ^ 53)
		or type(record.issuedAt) ~= "number"
		or record.issuedAt ~= record.issuedAt
		or (record.race ~= nil and type(record.race) ~= "string")
	then
		return "malformed fields"
	end
	return TransitRecord.checkStash(record.stash)
end

-- A copy of the loot (or loadout) field when it is well formed and part of the stash, else nil. The field is optional and
-- only says where the items go on arrival, so a bad one is ignored and never refuses the stash.
function TransitRecord.lootOf(loot: any, stash: Stash): Stash?
	if loot == nil or TransitRecord.checkStash(loot) ~= nil or next(loot) == nil then
		return nil
	end
	for itemId, count in pairs(loot) do
		if count > (stash[itemId] or 0) then
			return nil
		end
	end
	return table.clone(loot)
end

-- A bounded copy of the weapon field: only items of the stash, at most as many records as units (the newest), only the
-- three fields. Bad entries are dropped (the unit arrives and rolls fresh); the field never refuses the stash.
-- What a value may be is checked by the receiving weapon store. Shields (isShield) have their own limit: the ids are
-- sorted, so with a shared one a full load of weapons would cut them first.
function TransitRecord.weaponsOf(
	weapons: any,
	stash: Stash,
	isShield: ((itemId: string) -> boolean)?
): Weapons?
	if type(weapons) ~= "table" then
		return nil
	end
	local out: Weapons = {}
	local ids: { string } = {}
	for itemId in pairs(stash) do
		table.insert(ids, itemId)
	end
	table.sort(ids)
	local room = { [false] = TransitRecord.MAX_WEAPONS, [true] = TransitRecord.MAX_SHIELDS }
	for _, itemId in ipairs(ids) do
		local shields = isShield ~= nil and isShield(itemId)
		local list = weapons[itemId]
		if type(list) == "table" then
			local copy = {}
			-- From the newest: the last entries are the loot or loadout.
			for index = #list, math.max(1, #list - TransitRecord.MAX_WEAPONS + 1), -1 do
				local entry = list[index]
				if room[shields] <= 0 or #copy >= stash[itemId] then
					break
				end
				if
					type(entry) == "table"
					and type(entry.rarity) == "string"
					and #entry.rarity <= MAX_RARITY_LENGTH
					and isInteger(entry.damageRoll, 1, 10000)
					and isInteger(entry.durability, 0, 100000)
				then
					table.insert(copy, 1, {
						rarity = entry.rarity,
						damageRoll = entry.damageRoll,
						durability = entry.durability,
					})
					room[shields] -= 1
				end
			end
			if #copy > 0 then
				out[itemId] = copy
			end
		end
	end
	return if next(out) then out else nil
end

-- A copy of the equipped hint: per slot only an item that fits it, and over all slots at most the units that
-- `carried` (the loot or loadout) holds. Bad entries are dropped (that unit goes to the backpack); the field
-- never refuses the stash and never adds a unit. Without `fitsSlot` nothing is accepted.
function TransitRecord.equippedOf(
	equipped: any,
	carried: Stash?,
	fitsSlot: ((itemId: string, slot: string) -> boolean)?
): Equipped?
	if type(equipped) ~= "table" or carried == nil or fitsSlot == nil then
		return nil
	end
	local slots: { string } = {}
	local entries = 0
	for slot in pairs(equipped) do
		entries += 1
		if entries > TransitRecord.MAX_EQUIPPED then
			return nil
		end
		if type(slot) == "string" and #slot <= MAX_SLOT_LENGTH then
			table.insert(slots, slot)
		end
	end
	table.sort(slots)
	local out: Equipped = {}
	local used: Stash = {}
	for _, slot in ipairs(slots) do
		local itemId = equipped[slot]
		if type(itemId) == "string" then
			local count = (used[itemId] or 0) + 1
			if count <= (carried[itemId] or 0) and fitsSlot(itemId, slot) then
				used[itemId] = count
				out[slot] = itemId
			end
		end
	end
	return if next(out) then out else nil
end

-- The stage when it is a known one, else nil. The field is optional and never refuses the stash.
function TransitRecord.stageOf(stage: any): string?
	if type(stage) == "string" and table.find(TransitRecord.STAGES :: { any }, stage) then
		return stage
	end
	return nil
end

-- The workbench level when it is a known one above 1, else nil. The field is optional and never refuses the stash.
function TransitRecord.workbenchOf(level: any): number?
	return if isInteger(level, 2, TransitRecord.MAX_WORKBENCH) then level else nil
end

-- A bounded copy of the chosen look, else nil. The field is optional and never refuses the stash: anything out of
-- bounds drops it whole. Which slots and options exist is checked where it is applied (PlayerLooks.seed).
function TransitRecord.lookOf(look: any): Look?
	if type(look) ~= "table" then
		return nil
	end
	local out: Look = {}
	local entries = 0
	for slot, optionId in pairs(look) do
		entries += 1
		if
			entries > TransitRecord.MAX_LOOK_ENTRIES
			or type(slot) ~= "string"
			or #slot > TransitRecord.MAX_LOOK_LENGTH
			or type(optionId) ~= "string"
			or #optionId > TransitRecord.MAX_LOOK_LENGTH
		then
			return nil
		end
		out[slot] = optionId
	end
	return if next(out) then out else nil
end

-- Builds a fresh record with its own copy of the stash, or (nil, reason). Unknown items are refused.
function TransitRecord.build(
	fields: any,
	isKnownItem: (string) -> boolean,
	fitsSlot: ((itemId: string, slot: string) -> boolean)?,
	isShield: ((itemId: string) -> boolean)?
): (Record?, string?)
	local reason = TransitRecord.checkStash(fields.stash)
	if reason then
		return nil, reason
	end
	for itemId in pairs(fields.stash) do
		if not isKnownItem(itemId) then
			return nil, "unknown item " .. itemId
		end
	end
	local loot = TransitRecord.lootOf(fields.loot, fields.stash)
	local loadout = TransitRecord.lootOf(fields.loadout, fields.stash)
	local record: Record = {
		v = TransitRecord.VERSION,
		userId = fields.userId,
		nonce = fields.nonce,
		destinationPlaceId = fields.destinationPlaceId,
		issuedAt = fields.issuedAt,
		race = fields.race,
		stash = table.clone(fields.stash),
		loot = loot,
		loadout = loadout,
		weapons = TransitRecord.weaponsOf(fields.weapons, fields.stash, isShield),
		equipped = TransitRecord.equippedOf(fields.equipped, loot or loadout, fitsSlot),
		stage = TransitRecord.stageOf(fields.stage),
		workbench = TransitRecord.workbenchOf(fields.workbench),
		look = TransitRecord.lookOf(fields.look),
		claimedBy = nil,
	}
	reason = checkShape(record)
	if reason then
		return nil, reason
	end
	return record, nil
end

local function expired(record: any, now: number, ttl: number): boolean
	return now - record.issuedAt > ttl
end

-- What the value under a key means for a write of `nonce`, which was created at `createdAt` (not the time of a retry):
--   "taken"      this nonce was claimed already, its tombstone stays
--   "superseded" a record or tombstone of another nonce is newer than this nonce: final, never retry
--   nil          the write may replace the value
-- With `keep` ({ now, ttl }, the recovery key) also:
--   "same"       this nonce is stored already
--   "occupied"   an unclaimed record of another nonce that is still valid; it is never replaced
function TransitRecord.writeRefusal(
	current: any,
	nonce: string,
	createdAt: number,
	keep: { now: number, ttl: number }?
): string?
	if type(current) ~= "table" then
		return nil
	end
	if current.nonce == nonce then
		if current.claimedBy ~= nil then
			return "taken"
		end
		return if keep then "same" else nil
	end
	if type(current.issuedAt) == "number" and current.issuedAt > createdAt then
		return "superseded"
	end
	if
		keep
		and current.claimedBy == nil
		and checkShape(current) == nil
		and not expired(current, keep.now, keep.ttl)
	then
		return "occupied"
	end
	return nil
end

-- nil when an arriving player may claim the record, else the refusal code. Without expected.nonce any nonce is
-- accepted (the record is then selected by its key and the user id alone), without expected.placeId any place.
function TransitRecord.refusal(record: any, expected: Expected, ttl: number?): string?
	if record == nil then
		return "absent"
	end
	if type(record) ~= "table" then
		return "malformed"
	end
	if expected.nonce ~= nil and record.nonce ~= expected.nonce then
		return "wrong_nonce"
	end
	if record.claimedBy ~= nil then
		return "already_claimed"
	end
	if checkShape(record) ~= nil then
		return "malformed"
	end
	if record.userId ~= expected.userId then
		return "wrong_user"
	end
	if expected.placeId ~= nil and record.destinationPlaceId ~= expected.placeId then
		return "wrong_place"
	end
	if expired(record, expected.now, ttl or TransitRecord.TTL_SECONDS) then
		return "expired"
	end
	return nil
end

-- Splits a claimed stash into items this server knows and items it does not (version skew).
function TransitRecord.partition(stash: Stash, isKnownItem: (string) -> boolean): (Stash, Stash)
	local known: Stash, unknown: Stash = {}, {}
	for itemId, count in pairs(stash) do
		(if isKnownItem(itemId) then known else unknown)[itemId] = count
	end
	return known, unknown
end

return TransitRecord
