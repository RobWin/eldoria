--!strict
-- Pure entry flow of a realm run: every new character is placed at a spawn zone and then gets a run.
-- All world access is injected. A step after a yield continues only while the same character is still
-- the player's living character, so a respawn, a death or a leave during a yield abandons the old flow.
--
-- ports = {
--   hold(player, character) -> boolean     may yield; keeps the character from falling, false = no root
--   release(player, character) -> ()       undoes hold without moving the character
--   pickPoint() -> any?                    ground point in a spawn zone, nil = nothing usable
--   groundBelow(character) -> any?         terrain point at the character's own place, nil = none
--   stream(player, point) -> ()            may yield; loads the area for the client
--   isCurrent(player, character) -> boolean  present, same character, alive
--   place(player, character, point) -> ()  moves the character and releases it; must not yield
--   whenLoaded(player, fn) -> cancel       runs fn at most once when the load gate says Ready
--   start(player) -> { ok, code }          RunController start
--   delay(seconds, fn) -> cancel
--   refused(player, code) -> ()            tells the player why no run started
--   warn(message) -> ()
-- }

export type RealmEntry = {
	enter: (player: any, character: any) -> (),
	inventoryChanged: (player: any) -> (),
	leave: (player: any) -> (),
}

type Entry = {
	character: any,
	waiting: boolean, -- refused for carried items: try again on the next inventory change
	told: string?, -- last refusal shown for this character
	cancelLoad: (() -> ())?,
	cancelRetry: (() -> ())?,
}

local RealmEntry = {}

local RETRY_SECONDS = 1

function RealmEntry.new(ports: any): RealmEntry
	local entries: { [any]: Entry } = {}

	local function drop(player: any)
		local entry = entries[player]
		entries[player] = nil
		if entry == nil then
			return
		end
		if entry.cancelLoad then
			entry.cancelLoad()
		end
		if entry.cancelRetry then
			entry.cancelRetry()
		end
	end

	local function isLive(player: any, entry: Entry): boolean
		return entries[player] == entry and ports.isCurrent(player, entry.character)
	end

	local function tryStart(player: any, entry: Entry)
		if not isLive(player, entry) then
			return
		end
		entry.waiting = false
		local result = ports.start(player)
		if result.ok or result.code == "already_running" then
			return
		end
		if result.code == "cooldown" then
			if entry.cancelRetry == nil then
				entry.cancelRetry = ports.delay(RETRY_SECONDS, function()
					entry.cancelRetry = nil
					tryStart(player, entry)
				end)
			end
			return
		end
		entry.waiting = result.code == "not_empty" or result.code == "worn_equipment"
		if entry.told ~= result.code then
			entry.told = result.code
			ports.refused(player, result.code)
		end
	end

	local function enter(player: any, character: any)
		drop(player)
		local entry: Entry = {
			character = character,
			waiting = false,
			told = nil,
			cancelLoad = nil,
			cancelRetry = nil,
		}
		entries[player] = entry
		if not ports.hold(player, character) or not isLive(player, entry) then
			ports.release(player, character)
			return
		end
		local okPick, point = pcall(ports.pickPoint)
		-- Without a usable zone the character stands wherever the engine put it, possibly inside the
		-- terrain: lift it to the surface there. No run starts from such a place.
		local lifted = not okPick or point == nil
		if lifted then
			ports.warn("no usable spawn point: " .. (if okPick then "none found" else tostring(point)))
			local okGround, ground = pcall(ports.groundBelow, character)
			point = if okGround then ground else nil
			if point == nil then
				ports.release(player, character)
				ports.refused(player, "no_spawn")
				return
			end
		end
		-- A failed stream request only means a late-loading area; the ground exists on the server.
		local okStream, streamErr = pcall(ports.stream, player, point)
		if not okStream then
			ports.warn("stream request failed: " .. tostring(streamErr))
		end
		if not isLive(player, entry) then
			ports.release(player, character)
			return
		end
		ports.place(player, character, point)
		if lifted then
			ports.refused(player, "no_spawn")
			return
		end
		local cancel = ports.whenLoaded(player, function()
			tryStart(player, entry)
		end)
		if entries[player] == entry then
			entry.cancelLoad = cancel
		else
			cancel()
		end
	end

	local function inventoryChanged(player: any)
		local entry = entries[player]
		if entry ~= nil and entry.waiting then
			tryStart(player, entry)
		end
	end

	return { enter = enter, inventoryChanged = inventoryChanged, leave = drop }
end

return RealmEntry
