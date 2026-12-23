--[[
	Eldoria navigation - party pings and teammate roster (server authority, wiring only).
	All rules live in the pure Eldoria.NavigationParty (slots, validation, rate limit, expiry, Hardcore gate);
	this script only connects services. Party source: player attribute "EldoriaPartyId" (string, set by the
	future lobby/leader flow); without it a player is solo, except in Studio where players share one test
	party. partyOf() is the seam to replace.
	Remotes (created here, handler connected BEFORE parenting):
	  NavigationPing       client -> server  { x = number, z = number } or { clear = true }  (intent only)
	  NavigationPingEvent  server -> client  { kind = "ping", slot, x, z, expiresIn } | { kind = "clear", slot }
	  NavigationTeam       server -> client  { mine = slot, members = { { slot, userId, x?, z? } } }
	Teammate positions are sent (1 Hz) only when the player's mode rules allow it (never in Hardcore). Pings
	are a deliberate act of a teammate and are sent in every mode. Honest limit: characters replicate anyway,
	so hiding teammate positions in Hardcore is information design, not anti-cheat.
	Runtime behaviour is UNVERIFIED in Studio.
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
			for partyId in pairs(state.members) do
				sendTeam(partyId)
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
