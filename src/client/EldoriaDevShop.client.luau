--!strict
-- Studio-only TEST SHOP client glue (docs/PLAYTEST-SHOP.md). Acts only in Studio. Sends intent only: an entry key or a mode.
local RunService = game:GetService("RunService")

if not RunService:IsStudio() then
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local remote = ReplicatedStorage:WaitForChild("DevShopRemote", 10) :: RemoteFunction?
if not remote then
	warn("[DevShop] DevShopRemote fehlt; der Test-Shop bleibt aus.")
	return
end
local UiKit = require(script.Parent:WaitForChild("UiKit", 10)) :: any
local Presentation = require(script.Parent:WaitForChild("DevShopPresentation", 10)) :: any
local View = require(script.Parent:WaitForChild("DevShopView", 10)) :: any

-- The server drops calls closer together than 0.15 s.
local RETRY_DELAY = 0.3

local busy = false
local view: any = nil

local function invoke(request: { [string]: string }): (boolean, any)
	return pcall(function(): any
		return (remote :: RemoteFunction):InvokeServer(request)
	end)
end

local function send(request: { [string]: string })
	if busy then
		return
	end
	busy = true
	view.setBusy(true)
	local ok, reply = invoke(request)
	if ok and type(reply) == "table" and reply.reason == "rate limited" and request.action == "view" then
		task.wait(RETRY_DELAY)
		ok, reply = invoke(request)
	end
	if not ok or type(reply) ~= "table" then
		view.failed(request, tostring(reply))
		if request.action == "buy" then
			task.wait(RETRY_DELAY)
			local fetched, refreshed = invoke({ action = "view" })
			if fetched and type(refreshed) == "table" and refreshed.view then
				view.render(refreshed.view)
			end
		end
	else
		view.replied(request, reply)
	end
	busy = false
	view.setBusy(false)
end

view = View.new({
	parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui"),
	kit = UiKit,
	presentation = Presentation,
	send = send,
	input = require(script.Parent:WaitForChild("EldoriaInput", 10)),
})

UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.P then
		view.toggle()
	end
end)
