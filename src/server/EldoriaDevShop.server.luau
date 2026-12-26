--!strict
-- Studio-only TEST SHOP server (docs/PLAYTEST-SHOP.md). Does nothing outside Studio and then creates
-- no remote. No MarketplaceService, no ProcessReceipt, no DataStore, no persistence: the state lives in
-- memory per player. The real PolicyService is read (cached per player) and feeds PolicyGate.
local RunService = game:GetService("RunService")

if not RunService:IsStudio() then
	return
end

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local container = script.Parent :: Instance
local DevShopSession = require(container:WaitForChild("DevShopSession")) :: any
local DevShopPolicy = require(container:WaitForChild("DevShopPolicy")) :: any
local DevShopCape = require(container:WaitForChild("DevShopCape")) :: any
local PolicyGate = require(container:WaitForChild("PolicyGate")) :: any
local ProductCatalog = require(container:WaitForChild("ProductCatalog")) :: any
local ReceiptLedger = require(container:WaitForChild("ReceiptLedger")) :: any

local MIN_INTERVAL = 0.15

type State = { session: any, info: any, capeShown: boolean? }

local states: { [Player]: State } = {}
local lastCall: { [Player]: number } = {}
local characterConns: { [Player]: { RBXScriptConnection } } = {}

local policies = DevShopPolicy.new({
	fetch = function(player: Player): any
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end,
	isPresent = function(player: Player): boolean
		return player.Parent == Players
	end,
})

-- Cape on the avatar ---------------------------------------------------------------------------------

local function refreshCape(player: Player)
	local character = player.Character
	if character == nil then
		return
	end
	local state = states[player]
	local visible = state ~= nil and state.session.capeVisible()
	DevShopCape.refresh(character, visible)
end

local function disconnectCharacter(player: Player)
	local list = characterConns[player]
	characterConns[player] = nil
	if list then
		for _, connection in list do
			connection:Disconnect()
		end
	end
end

local function bindCharacter(player: Player, character: Model)
	disconnectCharacter(player)
	local list: { RBXScriptConnection } = {}
	characterConns[player] = list
	-- EldoriaRaceSystem bumps the revision last, after it has recoloured and cleaned the character.
	table.insert(
		list,
		character:GetAttributeChangedSignal("EldoriaAppearanceRev"):Connect(function()
			refreshCape(player)
		end)
	)
	table.insert(
		list,
		character.Destroying:Connect(function()
			if player.Character == character or player.Character == nil then
				disconnectCharacter(player)
			end
		end)
	)
	refreshCape(player)
end

local function track(player: Player)
	player.CharacterAdded:Connect(function(character)
		bindCharacter(player, character)
	end)
	if player.Character then
		bindCharacter(player, player.Character)
	end
end

-- Remote ----------------------------------------------------------------------------------------------

local remote = Instance.new("RemoteFunction")
remote.Name = "DevShopRemote"

-- Type and whitelist validation of the request happens in DevShopSession.handle.
remote.OnServerInvoke = function(player: Player, request: unknown, ...: unknown): any
	local now = os.clock()
	if now - (lastCall[player] or -math.huge) < MIN_INTERVAL then
		return { ok = false, reason = "rate limited" }
	end
	lastCall[player] = now
	if select("#", ...) > 0 or player.Parent ~= Players then
		return { ok = false, reason = "invalid request" }
	end

	-- The only yield. A failed lookup is not cached and is retried on a later request; meanwhile the
	-- session sees no policy info and sells nothing new.
	local info, why = policies:resolve(player)
	if player.Parent ~= Players or why == "gone" then
		return { ok = false, reason = "invalid request" }
	end
	if why == "busy" then
		return { ok = false, reason = "rate limited" }
	end

	local state = states[player]
	if state == nil then
		local created: State = { session = nil, info = nil }
		created.session = DevShopSession.new({
			policyGate = PolicyGate,
			catalog = ProductCatalog,
			ledger = ReceiptLedger,
			playerId = player.UserId,
			realPolicy = function(): any
				return created.info
			end,
		})
		states[player] = created
		state = created
	end
	state.info = info
	-- No yield from here on: the pending check, the policy decision and the receipt run in one step.
	local reply = state.session.handle(request)
	local visible = state.session.capeVisible()
	if state.capeShown ~= visible then
		state.capeShown = visible
		refreshCape(player)
	end
	return reply
end

Players.PlayerAdded:Connect(track)
for _, player in Players:GetPlayers() do
	track(player)
end

Players.PlayerRemoving:Connect(function(player)
	disconnectCharacter(player)
	policies:forget(player)
	states[player] = nil
	lastCall[player] = nil
end)

remote.Parent = ReplicatedStorage
