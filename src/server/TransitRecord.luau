--!strict
-- Pure rules of the temporary transit record (ADR 0024): what a player's stash looks like while it
-- crosses from one place to another. No Roblox services. Carried inventory and equipment are never in
-- it. The record is written only by servers; the client sees the nonce, never the content.

export type Stash = { [string]: number }
export type Record = {
	v: number,
	userId: number,
	nonce: string,
	destinationPlaceId: number,
	issuedAt: number, -- epoch seconds
	race: string?,
	stash: Stash,
	loot: Stash?, -- the part of the stash that was extracted just now (goes to the backpack)
	claimedBy: string?, -- set = tombstone, never claimable again
}
export type Expected = { userId: number, placeId: number, nonce: string, now: number }

local TransitRecord = {}

TransitRecord.VERSION = 1
TransitRecord.TTL_SECONDS = 300
TransitRecord.MAX_ENTRIES = 256
TransitRecord.MAX_COUNT = 1000000000
TransitRecord.MAX_NONCE_LENGTH = 50
local MAX_ITEM_ID_LENGTH = 64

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

-- A copy of the loot field when it is well formed and part of the stash, else nil. The field is optional and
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

-- Builds a fresh record with its own copy of the stash, or (nil, reason). Unknown items are refused.
function TransitRecord.build(fields: any, isKnownItem: (string) -> boolean): (Record?, string?)
	local reason = TransitRecord.checkStash(fields.stash)
	if reason then
		return nil, reason
	end
	for itemId in pairs(fields.stash) do
		if not isKnownItem(itemId) then
			return nil, "unknown item " .. itemId
		end
	end
	local record: Record = {
		v = TransitRecord.VERSION,
		userId = fields.userId,
		nonce = fields.nonce,
		destinationPlaceId = fields.destinationPlaceId,
		issuedAt = fields.issuedAt,
		race = fields.race,
		stash = table.clone(fields.stash),
		loot = TransitRecord.lootOf(fields.loot, fields.stash),
		claimedBy = nil,
	}
	reason = checkShape(record)
	if reason then
		return nil, reason
	end
	return record, nil
end

-- nil when an arriving player may claim the record, else the refusal code.
function TransitRecord.refusal(record: any, expected: Expected): string?
	if record == nil then
		return "absent"
	end
	if type(record) ~= "table" then
		return "malformed"
	end
	if record.nonce ~= expected.nonce then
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
	if record.destinationPlaceId ~= expected.placeId then
		return "wrong_place"
	end
	if expected.now - record.issuedAt > TransitRecord.TTL_SECONDS then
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
