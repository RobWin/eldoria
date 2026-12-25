--!strict
--[[
	Eldoria navigation party logic: pure, no Instances, no requires (validator injected).
	Owns party slots, pings, rate limiting, expiry and the Hardcore gate for teammate positions, so the
	server script only wires services around it and every rule is testable with a fake clock.
	Slots 1..4: lowest free slot, kept until the member leaves (no recolouring when others join/leave).
	One live ping per slot (a new ping replaces the old one). Every ping/clear message passes the same
	per-user rate limit first.
	One enemy mark per slot (#345) with its own rate limit; it ends with the enemy, the member or the
	safety cap. The enemy itself is an opaque key here, the server injects a probe that knows the world.
]]

export type Appearance = { slot: number, name: string, color: { number }, symbol: string }

export type Ping = { x: number, z: number, expiresAt: number }

export type Mark = { target: any, race: string?, expiresAt: number }

export type State = {
	markRange: number,
	markInterval: number,
	markLifetime: number,
	marks: { [string]: { [number]: Mark } }, -- partyId -> slot -> mark
	lastMark: { [number]: number },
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

export type Options = {
	maxSize: number?,
	pingInterval: number?,
	pingLifetime: number?,
	markRange: number?,
	markInterval: number?,
	markLifetime: number?,
}

function NavigationParty.new(options: Options?): State
	local o: Options = options or {}
	return {
		markRange = o.markRange or 120,
		markInterval = o.markInterval or 0.5,
		markLifetime = o.markLifetime or 600,
		marks = {},
		lastMark = {},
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

local function dropMark(state: State, partyId: string, slot: number)
	local marks = state.marks[partyId]
	if marks ~= nil then
		marks[slot] = nil
		if next(marks) == nil then
			state.marks[partyId] = nil
		end
	end
end

-- Removes a user (and their ping and enemy mark). Returns partyId and slot they had, or nil.
function NavigationParty.leave(state: State, userId: number): (string?, number?)
	local partyId = state.partyOfUser[userId]
	local slot = state.slotOfUser[userId]
	state.lastAction[userId] = nil
	state.lastMark[userId] = nil
	if partyId == nil or slot == nil then
		return nil, nil
	end
	dropMark(state, partyId, slot)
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

-- What the server knows about a target. classify: "ok", or the reject reason ("not_enemy", "dead").
export type MarkProbe = {
	classify: (target: any) -> string,
	distance: (target: any) -> number?, -- from the marking player; nil without a living character
	visible: (target: any) -> boolean, -- no world block between the player and the target
}

-- Marks an enemy, or removes the mark when it is the sender's current one. Returns the party to update,
-- or nil plus a reason. A rejected message still counts for the rate limit; the ray runs last.
function NavigationParty.mark(
	state: State,
	userId: number,
	target: any,
	race: any,
	probe: MarkProbe,
	now: number
): (string?, string?)
	local partyId = state.partyOfUser[userId]
	if partyId == nil then
		return nil, "no_party"
	end
	local last = state.lastMark[userId]
	if last ~= nil and now >= last and now - last < state.markInterval then
		return nil, "rate_limited"
	end
	state.lastMark[userId] = now
	if target == nil then
		return nil, "not_enemy"
	end
	local slot = state.slotOfUser[userId]
	local marks = state.marks[partyId]
	if marks ~= nil and marks[slot] ~= nil and marks[slot].target == target then
		dropMark(state, partyId, slot)
		return partyId, nil
	end
	local kind = probe.classify(target)
	if kind ~= "ok" then
		return nil, kind
	end
	local distance = probe.distance(target)
	if distance == nil or not (distance <= state.markRange) then -- also rejects NaN
		return nil, "out_of_range"
	end
	if not probe.visible(target) then
		return nil, "unseen"
	end
	if marks == nil then
		marks = {}
		state.marks[partyId] = marks
	end
	marks[slot] = {
		target = target,
		race = if type(race) == "string" then race else nil,
		expiresAt = now + state.markLifetime,
	}
	return partyId, nil
end

-- Drops marks whose target is gone or whose safety cap is over; returns the parties that changed.
function NavigationParty.pruneMarks(state: State, alive: (any) -> boolean, now: number): { string }
	local changed = {}
	for partyId, marks in pairs(state.marks) do
		local dropped = false
		for slot, mark in pairs(marks) do
			if mark.expiresAt <= now or not alive(mark.target) then
				marks[slot] = nil
				dropped = true
			end
		end
		if dropped then
			table.insert(changed, partyId)
		end
		if next(marks) == nil then
			state.marks[partyId] = nil
		end
	end
	return changed
end

function NavigationParty.isMarked(state: State, target: any): boolean
	for _, marks in pairs(state.marks) do
		for _, mark in pairs(marks) do
			if mark.target == target then
				return true
			end
		end
	end
	return false
end

export type MarkEntry = { slot: number, enemy: any, race: string? }

-- All marks of a party in slot order (the full snapshot; empty when there are none).
function NavigationParty.marksOf(state: State, partyId: string): { MarkEntry }
	local out = {}
	local marks = state.marks[partyId]
	if marks ~= nil then
		for slot = 1, state.maxSize do
			local mark = marks[slot]
			if mark ~= nil then
				table.insert(out, { slot = slot, enemy = mark.target, race = mark.race })
			end
		end
	end
	return out
end

-- Client: a snapshot grouped per enemy, entries in snapshot (slot) order.
function NavigationParty.groupMarks(entries: { MarkEntry }): { [any]: { MarkEntry } }
	local out: { [any]: { MarkEntry } } = {}
	for _, entry in ipairs(entries) do
		local group = out[entry.enemy] or {}
		table.insert(group, entry)
		out[entry.enemy] = group
	end
	return out
end

-- Client: targets within `tolerance` pixels of the aim point, nearest first.
function NavigationParty.nearAim(
	candidates: { { target: any, x: number, y: number } },
	x: number,
	y: number,
	tolerance: number
): { any }
	local near = {}
	for _, candidate in ipairs(candidates) do
		local gap = math.sqrt((candidate.x - x) ^ 2 + (candidate.y - y) ^ 2)
		if gap <= tolerance then
			table.insert(near, { target = candidate.target, gap = gap })
		end
	end
	table.sort(near, function(a, b)
		return a.gap < b.gap
	end)
	local out = {}
	for _, entry in ipairs(near) do
		table.insert(out, entry.target)
	end
	return out
end

-- Badge row in pixels, hung 0.5 stud over the top of the enemy (its bottom edge on the anchor point).
NavigationParty.BADGE_SIZE = 22
local BADGE_GAP, BADGE_PAD = 6, 3

-- Anchor height in studs relative to the root part centre. rootSizeY: root part height. headCentreY/headSizeY:
-- Head centre relative to the root centre and its height (nil without a Head). barY: StudsOffset.Y of the
-- enemy HealthBar BillboardGui (nil without one); the row never goes higher than 1.4 studs under it.
function NavigationParty.badgeOffsetY(
	rootSizeY: number,
	headCentreY: number?,
	headSizeY: number?,
	barY: number?
): number
	local top
	if headCentreY ~= nil and headSizeY ~= nil then
		top = math.max(rootSizeY / 2, headCentreY + headSizeY / 2)
	else
		top = math.max(rootSizeY / 2, (barY or 4) - 2 - rootSizeY / 2)
	end
	local offset = top + 0.5
	if barY ~= nil then
		offset = math.min(offset, barY - 1.4)
	end
	return offset
end

export type BadgeLayout = { width: number, height: number, sizeOffsetY: number, centers: { number } }

function NavigationParty.badgeLayout(count: number): BadgeLayout
	local size = NavigationParty.BADGE_SIZE
	local height = size + 2 * BADGE_PAD
	local centers = {}
	for index = 1, count do
		centers[index] = BADGE_PAD + size / 2 + (index - 1) * (size + BADGE_GAP)
	end
	return {
		width = count * size + math.max(count - 1, 0) * BADGE_GAP + 2 * BADGE_PAD,
		height = height,
		-- BillboardGui.SizeOffset counts in own sizes: 0.5 puts the bottom edge on the point.
		sizeOffsetY = 0.5,
		centers = centers,
	}
end

-- Client: is the enemy HealthBar shown? enabled flag and camera distance within the bar's MaxDistance.
function NavigationParty.barVisible(enabled: boolean, distance: number, maxDistance: number): boolean
	return enabled == true and distance <= maxDistance
end

local BESIDE_MARGIN_PX, BESIDE_HYSTERESIS_PX, BESIDE_SIDE_GAP_PX = 2, 6, 6

-- Client: should the row sit beside the bar (true) or at its low spot (false)? depth: camera-space depth of
-- the enemy root (WorldToViewportPoint Z); <= 0 keeps wasBeside. rowY/bar.y: StudsOffset.Y of row and bar;
-- bar = { y, w, h } in studs/pixels, nil when no visible bar (low spot). Moves beside when the pixel gap
-- between the row's bottom and the bar's centre is under rowH + barH/2 + 2, back only at 6 px more.
function NavigationParty.badgeBeside(
	wasBeside: boolean,
	depth: number,
	fovDegrees: number,
	viewportHeight: number,
	rowY: number,
	rowHeight: number,
	bar: { y: number, w: number, h: number }?
): boolean
	if bar == nil then
		return false
	end
	if depth ~= depth or depth <= 0 or fovDegrees <= 0 or fovDegrees >= 180 or viewportHeight <= 0 then
		return wasBeside
	end
	local pxPerStud = viewportHeight / (2 * depth * math.tan(math.rad(fovDegrees) / 2))
	local gapPx = (bar.y - rowY) * pxPerStud
	local limit = rowHeight + bar.h / 2 + BESIDE_MARGIN_PX
	if wasBeside then
		return gapPx < limit + BESIDE_HYSTERESIS_PX
	end
	return gapPx < limit
end

-- Beside spot: StudsOffset.Y and SizeOffset (x, y) of the row; vertically centred on the bar, its left edge
-- 6 px right of the bar's right edge.
function NavigationParty.badgeBesideSpot(
	barY: number,
	barWidth: number,
	rowWidth: number
): (number, number, number)
	return barY, 0.5 + (barWidth / 2 + BESIDE_SIDE_GAP_PX) / rowWidth, 0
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
