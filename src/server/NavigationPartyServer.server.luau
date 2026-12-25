--[[
	Eldoria navigation - party pings and teammate roster (server authority, wiring only).
	All rules live in the pure Eldoria.NavigationParty (slots, validation, rate limit, expiry, Hardcore gate);
	this script only connects services. Party source: player attribute "EldoriaPartyId" (string, set by the
	future lobby/leader flow); without it a player is solo, except in Studio where players share one test
	party. partyOf() is the seam to replace.
	Remotes (created here, handler connected BEFORE parenting):
	  NavigationPing       client -> server  { x = number, z = number } or { clear = true }  (intent only)
	                       or { kind = "mark", enemy = Model } (enemy mark, #345; the same enemy again removes it)
	  NavigationPingEvent  server -> client  { kind = "ping", slot, x, z, expiresIn } | { kind = "clear", slot }
	                       | { kind = "marks", marks = { { slot, enemy, race? } } } (full snapshot, on every change
	                       and at 1 Hz, also when empty: an enemy that is not streamed in arrives as nil)
	  NavigationTeam       server -> client  { mine = slot, members = { { slot, userId, x?, z? } } }
	Teammate positions are sent (1 Hz) only when the player's mode rules allow it (never in Hardcore). Pings
	are a deliberate act of a teammate and are sent in every mode. Honest limit: characters replicate anyway,
	so hiding teammate positions in Hardcore is information design, not anti-cheat.
	Runtime behaviour is only partly verified in Studio (see docs/NAVIGATION-DESIGN.md for what has not run).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local NavigationParty = require(Eldoria:WaitForChild("NavigationParty"))
local NavigationMath = require(Eldoria:WaitForChild("NavigationMath"))
local NavigationRules = require(Eldoria:WaitForChild("NavigationRules"))
local NavRealmData = require(Eldoria:WaitForChild("NavRealmData"))
local PartyConfig = require(Eldoria:WaitForChild("PartyConfig"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local SightRay = require(Eldoria:WaitForChild("SightRay"))
local EnemyMarkProbe = require(script.Parent:WaitForChild("EnemyMarkProbe"))

local realm =
	NavRealmData.forPlace(PlaceConfig.role(game.PlaceId, game.GameId), PlaceConfig.realmOf(game.PlaceId))
if realm == nil then
	return -- hub and realms without map data: no map, no pings
end
local extents = realm.extents
-- Party rules are configuration (PartyConfig); a Studio-only Workspace attribute override is not wired yet.
local config, configProblems = PartyConfig.resolve(nil)
for _, problem in ipairs(configProblems) do
	warn("[Eldoria] party config: " .. problem)
end
local state = NavigationParty.new({
	maxSize = config.partySize,
	pingInterval = config.pingIntervalSeconds,
	pingLifetime = config.pingLifetimeSeconds,
	markRange = config.markRangeStuds,
	markInterval = config.markIntervalSeconds,
	markLifetime = config.markLifetimeSeconds,
})
local TICK_SECONDS = 1

local pingEvent = Instance.new("RemoteEvent")
pingEvent.Name = "NavigationPingEvent"
pingEvent.Parent = ReplicatedStorage
local teamEvent = Instance.new("RemoteEvent")
teamEvent.Name = "NavigationTeam"
teamEvent.Parent = ReplicatedStorage

local connections: { [Player]: { RBXScriptConnection } } = {}
local loop: thread? = nil

local function partyOf(player: Player): string?
	local id = player:GetAttribute("EldoriaPartyId")
	if NavigationParty.validPartyId(id) then
		return id :: string
	end
	if RunService:IsStudio() then
		return "studio-test-party"
	end
	return nil
end

local function playerById(userId: number): Player?
	return Players:GetPlayerByUserId(userId)
end

local function rulesOf(player: Player)
	return NavigationRules.forMode(player:GetAttribute("EldoriaNavMode")) -- missing -> hardcore
end

local function sendTo(recipients: { number }, event: RemoteEvent, payload: any)
	for _, userId in ipairs(recipients) do
		local p = playerById(userId)
		if p ~= nil then
			event:FireClient(p, payload)
		end
	end
end

local function rootPosition(player: Player): { x: number, z: number }?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return { x = root.Position.X, z = root.Position.Z }
	end
	return nil
end

-- Sends each member the roster; positions only when that member's rules allow teammates on the map.
local function sendTeam(partyId: string)
	local roster = NavigationParty.roster(state, partyId)
	local positions = {}
	for _, member in ipairs(roster) do
		local p = playerById(member.userId)
		local pos = if p ~= nil then rootPosition(p) else nil
		if pos ~= nil then
			positions[member.userId] = pos
		end
	end
	for _, member in ipairs(roster) do
		local receiver = playerById(member.userId)
		if receiver ~= nil then
			local snapshot = NavigationParty.teamSnapshot(state, partyId, positions, rulesOf(receiver))
			local members = snapshot or roster -- roster entries carry no position
			teamEvent:FireClient(receiver, { mine = member.slot, members = members })
		end
	end
end

-- ===== enemy marks (#345) =====
local markDeps = {
	isInstance = function(value: any): boolean
		return typeof(value) == "Instance"
	end,
	enemies = function(): Instance?
		return workspace:FindFirstChild("Enemies")
	end,
	characters = function(): { Instance }
		local out = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character ~= nil then
				table.insert(out, player.Character)
			end
		end
		return out
	end,
	blocked = function(from: Vector3, to: Vector3, ignore: { Instance }): boolean
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		return not SightRay.clear(function(origin, direction, excluded)
			params.FilterDescendantsInstances = excluded
			return workspace:Raycast(origin, direction, params)
		end, from, to, ignore)
	end,
}
local watched: { [Instance]: { RBXScriptConnection } } = {} -- marked enemies: their end is seen at once

local function sendMarks(partyId: string)
	sendTo(
		NavigationParty.recipients(state, partyId),
		pingEvent,
		{ kind = "marks", marks = NavigationParty.marksOf(state, partyId) }
	)
end

local function unwatchUnmarked()
	for enemy, list in pairs(watched) do
		if not NavigationParty.isMarked(state, enemy) then
			for _, connection in ipairs(list) do
				connection:Disconnect()
			end
			watched[enemy] = nil
		end
	end
end

local function pruneMarks()
	local changed = NavigationParty.pruneMarks(state, function(enemy: any): boolean
		return EnemyMarkProbe.classify(markDeps, enemy) == "ok"
	end, os.clock())
	for _, partyId in ipairs(changed) do
		sendMarks(partyId)
	end
	unwatchUnmarked()
end

local function watch(enemy: Instance)
	if watched[enemy] ~= nil or not NavigationParty.isMarked(state, enemy) then
		return
	end
	local list = {
		enemy:GetAttributeChangedSignal("Dead"):Connect(pruneMarks),
		enemy.AncestryChanged:Connect(pruneMarks),
	}
	local humanoid = enemy:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		table.insert(list, humanoid.Died:Connect(pruneMarks))
	end
	watched[enemy] = list
end

local function handleMark(player: Player, enemy: any)
	local character = player.Character
	local partyId = NavigationParty.mark(
		state,
		player.UserId,
		enemy,
		if character ~= nil then character:GetAttribute("RaceId") else nil,
		EnemyMarkProbe.new(markDeps, character),
		os.clock()
	)
	if partyId ~= nil then
		watch(enemy)
		unwatchUnmarked()
		sendMarks(partyId)
	end
end

local function stopLoopIfUnused()
	if loop ~= nil and not NavigationParty.hasMembers(state) then
		task.cancel(loop)
		loop = nil
	end
end

local function startLoop()
	if loop ~= nil then
		return
	end
	loop = task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for _, cleared in ipairs(NavigationParty.expire(state, os.clock())) do
				sendTo(cleared.recipients, pingEvent, { kind = "clear", slot = cleared.slot })
			end
			pruneMarks()
			for partyId in pairs(state.members) do
				sendTeam(partyId)
				sendMarks(partyId)
			end
		end
	end)
end

local function leaveParty(player: Player)
	local partyId, slot = NavigationParty.leave(state, player.UserId)
	if partyId ~= nil and slot ~= nil then
		-- The mover forgets the old party's pings, roster and slot (also when no new party follows).
		if player.Parent ~= nil then
			pingEvent:FireClient(player, { kind = "reset", slot = 1 })
			teamEvent:FireClient(player, { mine = 0, members = {} })
		end
		sendTo(NavigationParty.recipients(state, partyId), pingEvent, { kind = "clear", slot = slot })
		sendTeam(partyId)
		sendMarks(partyId)
		unwatchUnmarked()
	end
	stopLoopIfUnused()
end

local function joinParty(player: Player)
	leaveParty(player)
	local partyId = partyOf(player)
	if partyId ~= nil and NavigationParty.join(state, partyId, player.UserId) ~= nil then
		sendTeam(partyId)
		for _, live in ipairs(NavigationParty.livePings(state, partyId, os.clock())) do
			pingEvent:FireClient(
				player,
				{ kind = "ping", slot = live.slot, x = live.x, z = live.z, expiresIn = live.expiresIn }
			)
		end
		startLoop()
	end
end

local pingRemote = Instance.new("RemoteEvent")
pingRemote.Name = "NavigationPing"
pingRemote.OnServerEvent:Connect(function(player: Player, raw: any)
	local ok, err = pcall(function()
		if type(raw) ~= "table" then
			return
		end
		if raw.kind == "mark" then
			handleMark(player, raw.enemy)
			return
		end
		local now = os.clock()
		if raw.clear == true then
			local result = NavigationParty.clear(state, player.UserId, now)
			if result ~= nil then
				sendTo(result.recipients, pingEvent, { kind = "clear", slot = result.slot })
			end
			return
		end
		local result = NavigationParty.ping(
			state,
			player.UserId,
			raw.x,
			raw.z,
			extents,
			NavigationMath.validateWaypoint,
			now
		)
		if result ~= nil then
			sendTo(result.recipients, pingEvent, {
				kind = "ping",
				slot = result.slot,
				x = result.x,
				z = result.z,
				expiresIn = result.expiresIn,
			})
		end
	end)
	if not ok then
		warn("[Eldoria] navigation ping failed: " .. tostring(err))
	end
end)
pingRemote.Parent = ReplicatedStorage

local function onPlayerAdded(player: Player)
	connections[player] = {
		player:GetAttributeChangedSignal("EldoriaPartyId"):Connect(function()
			joinParty(player)
		end),
	}
	joinParty(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player: Player)
	for _, c in ipairs(connections[player] or {}) do
		c:Disconnect()
	end
	connections[player] = nil
	leaveParty(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end
