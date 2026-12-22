--!strict
-- Studio-only TEST SHOP panel (docs/PLAYTEST-SHOP.md). Sends intent only: an entry key or a mode.
local RunService = game:GetService("RunService")

if not RunService:IsStudio() or game.PlaceId ~= 0 then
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

local POLICY_ORDER = { "allowed", "restricted", "lookupFails" }
local POLICY_TEXT: { [string]: string } = {
	allowed = "erlaubt",
	restricted = "eingeschraenkt",
	lookupFails = "Abfrage schlaegt fehl",
}
local STORE_ORDER = { "committed", "unknownLanded", "unknownLost" }
local STORE_TEXT: { [string]: string } = {
	committed = "bestaetigt",
	unknownLanded = "unbekannt, Schreiben angekommen",
	unknownLost = "unbekannt, Schreiben verloren",
}
local REASON_TEXT: { [string]: string } = {
	ok = "verfuegbar",
	["invalid entry"] = "abgelehnt: ungueltiger Eintrag",
	["sale not allowed"] = "Verkauf nicht erlaubt",
	["already owned"] = "bereits im Besitz",
	["no receipt"] = "noch kein Beleg",
	["rate limited"] = "zu schnell geklickt",
}

local gui = Instance.new("ScreenGui")
gui.Name = "DevShopGui"
gui.ResetOnSpawn = false
gui.Parent = (Players.LocalPlayer :: Player):WaitForChild("PlayerGui")

local function button(parent: Instance, text: string, position: UDim2, size: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Text = text
	b.Position = position
	b.Size = size
	b.BackgroundColor3 = Color3.fromRGB(58, 50, 41)
	b.BorderColor3 = Color3.fromRGB(200, 170, 90)
	b.TextColor3 = Color3.fromRGB(235, 228, 215)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 13
	b.TextWrapped = true
	b.ZIndex = 5
	b.Parent = parent
	return b
end

local function text(parent: Instance, position: UDim2, size: UDim2): TextLabel
	local l = Instance.new("TextLabel")
	l.Text = ""
	l.Position = position
	l.Size = size
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.fromRGB(235, 228, 215)
	l.Font = Enum.Font.Gotham
	l.TextSize = 13
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.ZIndex = 5
	l.Parent = parent
	return l
end

local panel, content = UiKit.panel({
	parent = gui,
	name = "DevShop",
	title = "TEST-SHOP - keine Robux, nichts wird gespeichert",
	size = UDim2.fromOffset(640, 520),
	position = UDim2.fromScale(0.5, 0.5),
	anchorPoint = Vector2.new(0.5, 0.5),
	visible = false,
})

local rows: { { label: TextLabel, buy: TextButton, key: string? } } = {}
for index = 1, 4 do
	local y = 8 + (index - 1) * 52
	rows[index] = {
		label = text(content, UDim2.fromOffset(10, y), UDim2.fromOffset(500, 50)),
		buy = button(content, "Kaufen (simuliert)", UDim2.fromOffset(520, y), UDim2.fromOffset(110, 40)),
	}
end

local replayButton =
	button(content, "Letzten Beleg wiederholen", UDim2.fromOffset(10, 222), UDim2.fromOffset(200, 40))
local policyButton = button(content, "Policy", UDim2.fromOffset(220, 222), UDim2.fromOffset(200, 40))
local storeButton = button(content, "Store", UDim2.fromOffset(430, 222), UDim2.fromOffset(200, 40))
local status = text(content, UDim2.fromOffset(10, 272), UDim2.fromOffset(620, 60))
local logLabel = text(content, UDim2.fromOffset(10, 336), UDim2.fromOffset(620, 148))

local current: any = nil

local function render(view: any, reason: string)
	current = view
	for index, row in rows do
		local entry = view.entries[index]
		row.key = entry.key
		local price = if entry.price then string.format("TEST-Preis %d", entry.price) else "kein Preis"
		local detail = if entry.problems ~= "" then " (" .. entry.problems .. ")" else ""
		row.label.Text = string.format(
			"%s [%s]\n%s - %s%s | Besitz: %d | Anwendungen: %d",
			entry.benefit,
			entry.productClass,
			price,
			REASON_TEXT[entry.reason] or entry.reason,
			detail,
			entry.owned,
			entry.uses
		)
		row.buy.AutoButtonColor = entry.available
		row.buy.TextTransparency = if entry.available then 0 else 0.5
	end
	policyButton.Text = "Policy: " .. POLICY_TEXT[view.policyMode]
	storeButton.Text = "Store: " .. STORE_TEXT[view.storeMode]
	status.Text = string.format(
		"Letzte Antwort: %s\nBeleg: %s | Store: %s | Ledger: %s\nGutschriften: %d | verarbeitete Belege: %d",
		if reason == "ok" then "ok" else (REASON_TEXT[reason] or reason),
		view.lastPurchaseId,
		view.lastStore,
		view.lastLedger,
		view.grantCount,
		view.processedCount
	)
	logLabel.Text = "Protokoll:\n" .. table.concat(view.log, "\n")
end

local busy = false
local function send(request: { [string]: string })
	if busy then
		return
	end
	busy = true
	local ok, reply = pcall(function(): any
		return (remote :: RemoteFunction):InvokeServer(request)
	end)
	busy = false
	if not ok then
		status.Text = "Serverfehler: " .. tostring(reply)
	elseif reply.view then
		render(reply.view, reply.reason)
	else
		status.Text = "Letzte Antwort: " .. (REASON_TEXT[reply.reason] or reply.reason)
	end
end

local function nextMode(order: { string }, mode: string): string
	return order[(table.find(order, mode) or 0) % #order + 1]
end

for _, row in rows do
	row.buy.Activated:Connect(function()
		if row.key then
			send({ action = "buy", key = row.key })
		end
	end)
end
replayButton.Activated:Connect(function()
	send({ action = "replay" })
end)
policyButton.Activated:Connect(function()
	if current then
		send({ action = "setPolicy", mode = nextMode(POLICY_ORDER, current.policyMode) })
	end
end)
storeButton.Activated:Connect(function()
	if current then
		send({ action = "setStore", mode = nextMode(STORE_ORDER, current.storeMode) })
	end
end)

local function toggle()
	panel.Visible = not panel.Visible
	if panel.Visible then
		send({ action = "view" })
	end
end

local openButton = button(gui, "Test-Shop (P)", UDim2.new(0, 12, 1, -52), UDim2.fromOffset(140, 40))
openButton.Activated:Connect(toggle)
UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.P then
		toggle()
	end
end)
