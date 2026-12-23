--!strict
-- Studio-only TEST SHOP server (docs/PLAYTEST-SHOP.md). Mapped only by shop-playtest.project.json.
-- No persistence, no marketplace, no HTTP. State lives in memory per player.
local RunService = game:GetService("RunService")

if not RunService:IsStudio() or game.PlaceId ~= 0 then
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local modules = ServerScriptService:WaitForChild("DevShopModules")
local DevShopSession = require(modules:WaitForChild("DevShopSession")) :: any
local PolicyGate = require(modules:WaitForChild("PolicyGate")) :: any
local ProductCatalog = require(modules:WaitForChild("ProductCatalog")) :: any
local ReceiptLedger = require(modules:WaitForChild("ReceiptLedger")) :: any

local MIN_INTERVAL = 0.15

local sessions: { [Player]: any } = {}
local lastCall: { [Player]: number } = {}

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
	local session = sessions[player]
	if not session then
		session = DevShopSession.new({
			policyGate = PolicyGate,
			catalog = ProductCatalog,
			ledger = ReceiptLedger,
			playerId = player.UserId,
		})
		sessions[player] = session
	end
	return session.handle(request)
end

Players.PlayerRemoving:Connect(function(player)
	sessions[player] = nil
	lastCall[player] = nil
end)

remote.Parent = ReplicatedStorage
