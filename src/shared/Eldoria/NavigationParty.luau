--!strict
--[[
	Eldoria navigation party logic: pure, no Instances, no requires (validator injected).
	Owns party slots, pings, rate limiting, expiry and the Hardcore gate for teammate positions, so the
	server script only wires services around it and every rule is testable with a fake clock.
	Slots 1..4: lowest free slot, kept until the member leaves (no recolouring when others join/leave).
	One live ping per slot (a new ping replaces the old one). Every ping/clear message passes the same
	per-user rate limit first.
]]

export type Appearance = { slot: number, name: string, color: { number }, symbol: string }

export type Ping = { x: number, z: number, expiresAt: number }

export type State = {
	maxSize: number,
	pingInterval: number,
	pingLifetime: number,
	partyOfUser: { [number]: string },
	slotOfUser: { [number]: number },
	members: { [string]: { [number]: number } }, -- partyId -> slot -> userId
	pings: { [string]: { [number]: Ping } }, -- partyId -> slot -> ping
	lastAction: { [number]: number },
}

local NavigationParty = {}

-- Colour AND symbol so identity does not rely on colour vision. Symbols are shape ids drawn by the UI.
NavigationParty.APPEARANCES = {
	{ slot = 1, name = "Red circle", color = { 230, 70, 60 }, symbol = "circle" },
	{ slot = 2, name = "Blue triangle", color = { 70, 140, 235 }, symbol = "triangle" },
	{ slot = 3, name = "Green square", color = { 90, 200, 100 }, symbol = "square" },
	{ slot = 4, name = "Yellow diamond", color = { 240, 205, 60 }, symbol = "diamond" },
} :: { Appearance }

NavigationParty.MAX_PARTY_ID_LENGTH = 64

-- Owner decision 2026-12-22: parties have 3 members (strangers fill missing seats, see #162). The appearance
-- table keeps 4 entries so a later size change does not recolour anyone.
NavigationParty.PARTY_SIZE = 3

function NavigationParty.new(
	options: { maxSize: number?, pingInterval: number?, pingLifetime: number? }?
): State
	local o: { maxSize: number?, pingInterval: number?, pingLifetime: number? } = options or {}
	return {
		maxSize = math.min(o.maxSize or NavigationParty.PARTY_SIZE, #NavigationParty.APPEARANCES),
		pingInterval = o.pingInterval or 2,
		pingLifetime = o.pingLifetime or 60,
		partyOfUser = {},
		slotOfUser = {},
		members = {},
		pings = {},
		lastAction = {},
	}
end

function NavigationParty.appearance(slot: any): Appearance?
	if type(slot) ~= "number" then
		return nil
	end
	return NavigationParty.APPEARANCES[slot]
end

function NavigationParty.validPartyId(id: any): boolean
	return type(id) == "string" and #id > 0 and #id <= NavigationParty.MAX_PARTY_ID_LENGTH
end

-- Adds a user to a party in the lowest free slot. Returns the slot, or nil (invalid id, party full).
-- A user already in a party is moved (the old membership is removed first).
function NavigationParty.join(state: State, partyId: any, userId: number): number?
	if not NavigationParty.validPartyId(partyId) then
		return nil
	end
	NavigationParty.leave(state, userId)
	local party = state.members[partyId]
	if party == nil then
		party = {}
		state.members[partyId] = party
	end
	for slot = 1, state.maxSize do
		if party[slot] == nil then
			party[slot] = userId
			state.partyOfUser[userId] = partyId
			state.slotOfUser[userId] = slot
			return slot
		end
	end
	return nil
end

-- Removes a user (and their ping). Returns partyId and slot they had, or nil.
function NavigationParty.leave(state: State, userId: number): (string?, number?)
	local partyId = state.partyOfUser[userId]
	local slot = state.slotOfUser[userId]
	state.lastAction[userId] = nil
	if partyId == nil or slot == nil then
		return nil, nil
	end
	local party = state.members[partyId]
	if party ~= nil then
		party[slot] = nil
		if next(party) == nil then
			state.members[partyId] = nil
		end
	end
	local pings = state.pings[partyId]
	if pings ~= nil then
		pings[slot] = nil
		if next(pings) == nil then
			state.pings[partyId] = nil
		end
	end
	state.partyOfUser[userId] = nil
	state.slotOfUser[userId] = nil
	return partyId, slot
end

-- User ids of a party in slot order.
function NavigationParty.recipients(state: State, partyId: string): { number }
	local out = {}
	local party = state.members[partyId]
	if party ~= nil then
		for slot = 1, state.maxSize do
			if party[slot] ~= nil then
				table.insert(out, party[slot])
			end
		end
	end
	return out
end

-- Shared gate for every client message: must be in a party and past the per-user interval.
local function gate(state: State, userId: number, now: number): (boolean, string?)
	if state.partyOfUser[userId] == nil then
		return false, "no_party"
	end
	local last = state.lastAction[userId]
	if last ~= nil and now >= last and now - last < state.pingInterval then
		return false, "rate_limited"
	end
	state.lastAction[userId] = now
	return true, nil
end

export type PingResult = {
	partyId: string,
	slot: number,
	x: number,
	z: number,
	recipients: { number },
	expiresIn: number,
}

-- Validates and stores a ping. validate(extents, x, z) -> ok, x, z, matches NavigationMath.validateWaypoint.
-- Returns the result to broadcast, or false plus a reason code.
function NavigationParty.ping(
	state: State,
	userId: number,
	x: any,
	z: any,
	extents: any,
	validate: (any, any, any) -> (boolean, any, any),
	now: number
): (PingResult?, string?)
	local ok, reason = gate(state, userId, now)
	if not ok then
		return nil, reason
	end
	local valid, vx, vz = validate(extents, x, z)
	if not valid then
		return nil, tostring(vx)
	end
	local partyId = state.partyOfUser[userId] :: string
	local slot = state.slotOfUser[userId]
	local pings = state.pings[partyId]
	if pings == nil then
		pings = {}
		state.pings[partyId] = pings
	end
	pings[slot] = { x = vx, z = vz, expiresAt = now + state.pingLifetime }
	return {
		partyId = partyId,
		slot = slot,
		x = vx,
		z = vz,
		recipients = NavigationParty.recipients(state, partyId),
		expiresIn = state.pingLifetime,
	},
		nil
end

export type ClearResult = { partyId: string, slot: number, recipients: { number } }

-- Clears the sender's own ping (same gate as ping).
function NavigationParty.clear(state: State, userId: number, now: number): (ClearResult?, string?)
	local ok, reason = gate(state, userId, now)
	if not ok then
		return nil, reason
	end
	local partyId = state.partyOfUser[userId] :: string
	local slot = state.slotOfUser[userId]
	local pings = state.pings[partyId]
	if pings ~= nil then
		pings[slot] = nil
		if next(pings) == nil then
			state.pings[partyId] = nil
		end
	end
	return { partyId = partyId, slot = slot, recipients = NavigationParty.recipients(state, partyId) }, nil
end

-- Removes expired pings; returns one entry per removal so the server can broadcast clears.
function NavigationParty.expire(state: State, now: number): { ClearResult }
	local out = {}
	for partyId, pings in pairs(state.pings) do
		for slot, ping in pairs(pings) do
			if ping.expiresAt <= now then
				pings[slot] = nil
				table.insert(out, {
					partyId = partyId,
					slot = slot,
					recipients = NavigationParty.recipients(state, partyId),
				})
			end
		end
		if next(pings) == nil then
			state.pings[partyId] = nil
		end
	end
	return out
end

-- Live pings of a party as { { slot, x, z, expiresIn } } (for a member who joins late).
function NavigationParty.livePings(
	state: State,
	partyId: string,
	now: number
): { { slot: number, x: number, z: number, expiresIn: number } }
	local out = {}
	local pings = state.pings[partyId]
	if pings ~= nil then
		for slot = 1, state.maxSize do
			local ping = pings[slot]
			if ping ~= nil and ping.expiresAt > now then
				table.insert(out, { slot = slot, x = ping.x, z = ping.z, expiresIn = ping.expiresAt - now })
			end
		end
	end
	return out
end

-- True while any party has members (the server runs its 1 Hz loop only then).
function NavigationParty.hasMembers(state: State): boolean
	return next(state.members) ~= nil
end

-- Teammate position snapshot for one party, or nil when the mode forbids it (fail closed: only a rules
-- table with mapShowsTeammates == true allows positions). positions: { [userId] = { x, z } }.
function NavigationParty.teamSnapshot(
	state: State,
	partyId: string,
	positions: { [number]: { x: number, z: number } },
	rules: any
): { { slot: number, userId: number, x: number, z: number } }?
	if type(rules) ~= "table" or rules.mapShowsTeammates ~= true then
		return nil
	end
	local out = {}
	local party = state.members[partyId]
	if party == nil then
		return out
	end
	for slot = 1, state.maxSize do
		local userId = party[slot]
		local pos = if userId ~= nil then positions[userId] else nil
		if userId ~= nil and pos ~= nil and pos.x == pos.x and pos.z == pos.z then
			table.insert(out, { slot = slot, userId = userId, x = pos.x, z = pos.z })
		end
	end
	return out
end

-- Roster without positions: { { slot, userId } } (safe in every mode).
function NavigationParty.roster(state: State, partyId: string): { { slot: number, userId: number } }
	local out = {}
	local party = state.members[partyId]
	if party ~= nil then
		for slot = 1, state.maxSize do
			if party[slot] ~= nil then
				table.insert(out, { slot = slot, userId = party[slot] })
			end
		end
	end
	return out
end

return NavigationParty
