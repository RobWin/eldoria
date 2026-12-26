--!strict
--[[
	Studio-only weapon picker (docs/WEAPON-ITEM-DESIGN.md, "Weapon picker"): what can be picked and how a pick is given.
	Pure: every effect is injected. Wiring: src/server/EldoriaTestPicker.server.luau (checks every request again) and
	src/client/EldoriaTestPicker.client.luau (panel, sends only an id). The catalogue comes from ItemData, so no item is
	named here. Before the grant a pick DELETES copies of the same id from the backpack and, when there is no room, other
	catalogue weapons and shields there (also if the grant is then refused): test sessions only. The piece in the hand
	and the worn pieces stay until the new one is equipped.
	REMOVE the picker before issue #12 enables save writes.
]]

export type Entry = { id: string, kind: string, group: string, twoHanded: boolean, unused: boolean }
type Piece = { slot: string, instanceId: string, itemId: string }
export type Deps = {
	wornPieces: (player: any) -> { Piece },
	stackIds: (player: any) -> { [string]: { string } },
	dropWorn: (player: any, instanceId: string) -> (boolean, string?),
	dropStack: (player: any, instanceId: string, count: number) -> (boolean, string?),
	fitCount: (player: any, itemId: string) -> number,
	owned: (player: any) -> { [string]: number },
	addUpTo: (player: any, itemId: string, count: number) -> number,
	-- Atomic swap with a backpack stack; on false nothing changed (code "full": the displaced piece does not fit).
	equip: (player: any, instanceId: string, slot: string) -> (boolean, string?),
	heldPiece: (player: any) -> Piece?, -- the worn piece whose Tool is in the hand
	-- Canonical all-or-nothing grant that also updates the client.
	grant: (player: any, itemId: string, count: number) -> (boolean, string?),
	publish: (player: any) -> (), -- sends the current inventory and lets the Tools follow
	unequipTools: (player: any) -> (),
	hold: (player: any, piece: Piece) -> boolean, -- takes the Tool of a worn piece into the hand
}

local TestPicker = {}

TestPicker.REMOTE = "EldoriaTestPicker" -- client -> server: (id); server -> client: (ok, code, id)
TestPicker.SPAWN_FUNCTION = "EldoriaTestSpawnEnemy" -- ServerStorage BindableFunction: (player, action) -> code
TestPicker.KEY = "U" -- Enum.KeyCode name
TestPicker.MIN_INTERVAL = 0.3
TestPicker.MAX_ID_LENGTH = 64
TestPicker.AMMO_COUNT = 99
TestPicker.ACTIONS = table.freeze({ "dummy", "attacker", "clear" })
TestPicker.GROUPS = table.freeze({
	"sword",
	"axe",
	"hammer",
	"spear",
	"dagger",
	"staff",
	"bow",
	"crossbow",
	"shield",
	"ammo",
})
-- Every answer of the server; the texts are Loc "picker.<code>".
TestPicker.CODES = table.freeze({
	"held",
	"in_backpack",
	"ammo_added",
	"requested",
	"unknown_item",
	"too_fast",
	"not_loaded",
	"dead",
	"closed",
	"full",
	"refused",
	"limit",
})

-- isStudio = RunService:IsStudio(). Strict boolean: a live server never gets the picker.
function TestPicker.isEnabled(isStudio: any): boolean
	return isStudio == true
end

-- Every weapon, shield and ammunition of `items` except the starter tools, by group and then id.
function TestPicker.catalog(items: { [string]: any }, starters: { string }): { Entry }
	local usedAmmo: { [string]: boolean } = {}
	for _, item in pairs(items) do
		if item.weaponAmmo ~= nil then
			usedAmmo[item.weaponAmmo] = true
		end
	end
	local out: { Entry } = {}
	for id, item in pairs(items) do
		local kind, group = nil, nil
		if table.find(starters, id) then
			kind = nil
		elseif item.Type == "Tool" and item.equipSlot == "weapon" then
			kind, group = "weapon", item.weaponType
		elseif item.canBlock == true then
			kind, group = "shield", "shield"
		elseif item.Type == "Ammo" then
			kind, group = "ammo", "ammo"
		end
		if kind and group then
			table.insert(out, {
				id = id,
				kind = kind,
				group = group,
				twoHanded = item.twoHanded == true,
				unused = kind == "ammo" and not usedAmmo[id] and item.ammoFor == nil, -- no weapon shoots it yet
			})
		end
	end
	table.sort(out, function(a, b)
		if a.group ~= b.group then
			return (table.find(TestPicker.GROUPS, a.group) or 99)
				< (table.find(TestPicker.GROUPS, b.group) or 99)
		end
		return a.id < b.id
	end)
	return out
end

function TestPicker.byId(catalog: { Entry }): { [string]: Entry }
	local out = {}
	for _, entry in ipairs(catalog) do
		out[entry.id] = entry
	end
	return out
end

-- Whether `id` from a client names an entry or an enemy action.
function TestPicker.isRequest(entries: { [string]: Entry }, id: any): boolean
	return type(id) == "string"
		and #id <= TestPicker.MAX_ID_LENGTH
		and (entries[id] ~= nil or table.find(TestPicker.ACTIONS, id) ~= nil)
end

local function wornIn(deps: Deps, player: any, slot: string): Piece?
	for _, piece in ipairs(deps.wornPieces(player)) do
		if piece.slot == slot then
			return piece
		end
	end
	return nil
end

-- Deletes one weapon or shield of the catalogue from the backpack (sorted by id); false when none is left.
local function evictOne(deps: Deps, entries: { [string]: Entry }, player: any, keep: string?): boolean
	local stacks = deps.stackIds(player)
	local ids = {}
	for id in pairs(stacks) do
		local entry = entries[id]
		if entry and entry.kind ~= "ammo" and id ~= keep then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		for _, instanceId in ipairs(stacks[id]) do
			if deps.dropStack(player, instanceId, 1) then
				return true
			end
		end
	end
	return false
end

local function makeRoom(deps: Deps, entries: { [string]: Entry }, player: any, itemId: string): boolean
	while deps.fitCount(player, itemId) < 1 do
		if not evictOne(deps, entries, player, nil) then
			return false
		end
	end
	return true
end

local function clearSlot(deps: Deps, entries: { [string]: Entry }, player: any, slot: string)
	local piece = wornIn(deps, player, slot)
	-- Not in the catalogue = a starter tool: it stays, equipArrived moves it into the backpack.
	if piece and entries[piece.itemId] then
		deps.dropWorn(player, piece.instanceId)
	end
end

-- Gives one entry: ammunition is filled up, a weapon goes into weapon2 and the hand, a shield into the offhand.
-- Never yields. Returns (ok, code of CODES).
function TestPicker.give(
	deps: Deps,
	entries: { [string]: Entry },
	player: any,
	entry: Entry
): (boolean, string)
	local id = entry.id
	if entry.kind == "ammo" then
		local missing = TestPicker.AMMO_COUNT - (deps.owned(player)[id] or 0)
		if missing <= 0 then
			return true, "ammo_added"
		end
		makeRoom(deps, entries, player, id)
		local placed = deps.addUpTo(player, id, missing)
		deps.publish(player)
		return placed > 0, if placed > 0 then "ammo_added" else "full"
	end

	local slot = if entry.kind == "shield" then "offhand" else "weapon2"
	-- Copies of the same id in the backpack are replaced by the new, undamaged one.
	for _, instanceId in ipairs(deps.stackIds(player)[id] or {}) do
		deps.dropStack(player, instanceId, 1)
	end
	if not makeRoom(deps, entries, player, id) then
		deps.publish(player)
		return false, "full"
	end
	local before = deps.stackIds(player)[id] or {} -- copies that could not be deleted
	if not deps.grant(player, id, 1) then
		deps.publish(player)
		return false, "refused"
	end
	local granted: string? = nil
	for _, instanceId in ipairs(deps.stackIds(player)[id] or {}) do
		if not table.find(before, instanceId) then
			granted = instanceId
		end
	end
	local held = deps.heldPiece(player)
	-- A held two-handed weapon blocks the offhand: lowered for the try, taken up again if it fails.
	local lowered = slot == "offhand"
		and held ~= nil
		and entries[held.itemId] ~= nil
		and entries[held.itemId].twoHanded
	if lowered then
		deps.unequipTools(player)
	end
	local displaced = wornIn(deps, player, slot)
	local equipped, why = false, nil
	if granted then
		equipped, why = deps.equip(player, granted, slot)
		while not equipped and why == "full" and evictOne(deps, entries, player, id) do
			equipped, why = deps.equip(player, granted, slot) -- the displaced piece needs the room
		end
	end
	if not equipped then
		if lowered and held then
			deps.hold(player, held)
		end
		deps.publish(player)
		return true, "in_backpack"
	end
	-- The displaced piece is in the backpack now. Not in the catalogue = a starter tool: it stays there.
	if displaced and entries[displaced.itemId] then
		deps.dropStack(player, displaced.instanceId, 1)
	end
	if entry.twoHanded then
		clearSlot(deps, entries, player, "offhand")
	end
	deps.unequipTools(player)
	deps.publish(player)

	local piece = wornIn(deps, player, "weapon2")
	if entry.kind == "shield" and piece and entries[piece.itemId] and entries[piece.itemId].twoHanded then
		piece = wornIn(deps, player, "weapon1")
		if piece and entries[piece.itemId] and entries[piece.itemId].twoHanded then
			piece = nil
		end
	end
	if piece then
		deps.hold(player, piece)
	end
	return true, "held"
end

return table.freeze(TestPicker)
