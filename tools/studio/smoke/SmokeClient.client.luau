--[[
	Studio smoke test, client half (docs/TEST-STRATEGY.md, "Studio smoke test"). Not part of the game: only
	scripts/build-smoke-project.luau maps it. Plays a short session with simulated mouse and keyboard input
	and compares the UI with the server state.

	Output: "[SMOKE] PASS <name>", "[SMOKE] FAIL <name>: <why>" and at the end
	"[SMOKE] SUMMARY pass=N fail=M expected=E". The run is good only with fail=0 and pass=E.
	Each step is one check. A failed step does not stop the run, but later steps may fail because of it.
]]
local RunService = game:GetService("RunService")
if not RunService:IsStudio() or game.PlaceId ~= 0 or game.GameId ~= 0 then
	warn("[SMOKE] refused: only in Studio and in a place that was never published")
	return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("EldoriaSmokeConfig"))
local errors = Config.collectErrors()

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local HealingUse = require(Eldoria:WaitForChild("HealingUse"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local RaceData = require(Eldoria:WaitForChild("RaceData"))

local player = Players.LocalPlayer

local STEP_TIMEOUT = 60 -- backstop; every wait below has its own shorter limit
local RACE = "Human"
local HELM, CHEST = "LeatherCap", "LeatherJerkin"
local WEAPON = "OldSword" -- starter kit, worn in weapon1
local GRID_WEAPON = "IronSword"
local HEAL_ITEM = "HealingSalve"
local HEALTH_AFTER_HIT = 40
local INTERRUPT_DAMAGE = 10
local NO_REGEN_SECONDS = 4
-- ----- steps -----

local passed, failed = 0, 0

local function step(name, run)
	local done, ok, why = false, false, nil
	local thread = task.spawn(function()
		ok, why = pcall(run)
		done = true
	end)
	local deadline = os.clock() + STEP_TIMEOUT
	while not done and os.clock() < deadline do
		task.wait(0.05)
	end
	if not done then
		pcall(task.cancel, thread)
		ok, why = false, "no result after " .. STEP_TIMEOUT .. " s"
	end
	if ok then
		passed += 1
		print("[SMOKE] PASS " .. name)
	else
		failed += 1
		warn("[SMOKE] FAIL " .. name .. ": " .. tostring(why))
	end
end

-- Returns the first truthy result of probe, or raises after `seconds`.
local function waitFor(seconds, what, probe)
	local deadline = os.clock() + seconds
	repeat
		local result = probe()
		if result then
			return result
		end
		task.wait(0.1)
	until os.clock() >= deadline
	error(what .. " not within " .. seconds .. " s", 0)
end

local function expect(condition, why)
	if not condition then
		error(why, 0)
	end
end

local function near(a, b)
	return math.abs(a - b) < 0.5
end

-- ----- server -----

local function server(operation, ...)
	local remote = waitFor(20, "RemoteFunction " .. Config.REMOTE_NAME, function()
		return ReplicatedStorage:FindFirstChild(Config.REMOTE_NAME)
	end)
	local arguments = table.pack(...)
	local reply = nil
	task.spawn(function()
		reply = table.pack(pcall(function()
			return remote:InvokeServer(operation, table.unpack(arguments, 1, arguments.n))
		end))
	end)
	waitFor(10, "server answer to " .. operation, function()
		return reply ~= nil
	end)
	expect(reply[1], "server call " .. operation .. " failed: " .. tostring(reply[2]))
	expect(reply[2], "server refused " .. operation .. ": " .. tostring(reply[3]))
	return reply[3]
end

local function countOf(state, itemId)
	return state.items[itemId] or 0
end

local function wornIn(state, slot)
	for _, entry in if state.grid then state.grid.equipment else {} do
		if entry.slot == slot then
			return entry.itemId
		end
	end
	return nil
end

local function waitForServer(seconds, what, probe)
	return waitFor(seconds, what, function()
		local state = server("state")
		return if probe(state) then state else nil
	end)
end

-- ----- input -----

local virtualInput = nil

local function input()
	if not virtualInput then
		virtualInput = UserInputService:CreateVirtualInput()
		-- Same origin as GuiObject.AbsolutePosition.
		virtualInput.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end
	return virtualInput
end

local function pressKey(keyCode)
	input():SendKey(true, keyCode)
	task.wait(0.05)
	input():SendKey(false, keyCode)
end

local function clickAt(position, times)
	-- EldoriaMovement locks the cursor until a panel is open; a locked press would land in the centre.
	waitFor(3, "free mouse cursor", function()
		return UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter
	end)
	input():SendMousePosition(position)
	task.wait(0.05)
	for _ = 1, times do
		input():SendMouseButton(position, Enum.UserInputType.MouseButton1, true)
		task.wait(0.03)
		input():SendMouseButton(position, Enum.UserInputType.MouseButton1, false)
		task.wait(0.03)
	end
end

-- A player can only click what is shown and inside the window.
local function expectClickable(object, position, what)
	local current = object
	while current and current:IsA("GuiObject") do
		expect(current.Visible, what .. " is hidden")
		current = current.Parent
	end
	expect(current and current:IsA("ScreenGui") and current.Enabled, what .. " is not on the screen")
	local view = current.AbsoluteSize
	expect(
		position.X >= 0 and position.Y >= 0 and position.X <= view.X and position.Y <= view.Y,
		string.format("%s is outside the %d x %d window; enlarge the viewport", what, view.X, view.Y)
	)
end

local function click(object, what)
	local position = object.AbsolutePosition + object.AbsoluteSize / 2
	expectClickable(object, position, what)
	clickAt(position, 1)
end

-- ----- game UI -----

local function descendant(guiName, ...)
	local current = player:FindFirstChildOfClass("PlayerGui")
	current = current and current:FindFirstChild(guiName)
	for _, name in { ... } do
		current = current and current:FindFirstChild(name, true)
	end
	return current
end

local function inventoryPanel()
	return descendant("EldoriaUI", "InventoryGridPanel")
end

local function equipmentPanel()
	return descendant("EldoriaUI", "EquipmentPanel")
end

local function isShown(panel)
	return panel ~= nil and panel.Visible
end

-- The card of the race is the button "Card_<Race>" of the race selection; "ContinueButton" confirms the pick.
local function raceCard()
	local gui = descendant("EldoriaRaceSelect")
	return gui and gui:FindFirstChild("Card_" .. RACE, true)
end

local function continueButton()
	local gui = descendant("EldoriaRaceSelect")
	return gui and gui:FindFirstChild("ContinueButton", true)
end

-- Double-clicks the stack of itemId in the grid, at the cell the server reports.
local function doubleClickStack(itemId)
	local grid = server("state").grid
	expect(grid, "the server has no inventory grid for the player")
	local stack = nil
	for _, candidate in grid.stacks do
		if candidate.itemId == itemId then
			stack = candidate
			break
		end
	end
	expect(stack, itemId .. " is not in the inventory grid")
	expect(isShown(inventoryPanel()), "the inventory panel is closed")
	-- "Hit" is the one button above all cells.
	local hit = descendant("EldoriaUI", "InventoryGridPanel", "Grid", "Hit")
	expect(hit, "the inventory grid has no click layer")
	local cell = Vector2.new((stack.x + 0.5) / grid.w, (stack.y + 0.5) / grid.h)
	local position = hit.AbsolutePosition + hit.AbsoluteSize * cell
	expectClickable(hit, position, itemId)
	clickAt(position, 2)
end

local function clickWornSlot(slot)
	expect(isShown(equipmentPanel()), "the equipment panel is closed")
	expect(wornIn(server("state"), slot), "nothing is worn in " .. slot)
	click(descendant("EldoriaUI", "EquipmentPanel", "Slot_" .. slot), "slot " .. slot)
	waitForServer(5, "empty slot " .. slot .. " on the server", function(state)
		return wornIn(state, slot) == nil
	end)
end

-- The number behind a label of the stats text, or nil for "-". The first number is the current value;
-- a preview of a change may follow it.
local function statValue(label)
	local stats = descendant("EldoriaUI", "EquipmentPanel", "Stats")
	return stats and tonumber(string.match(stats.Text, label .. " ([%d%.]+)"))
end

local function waitForStat(label, expected)
	waitFor(5, "stats text " .. label .. " " .. tostring(expected), function()
		return statValue(label) == expected
	end)
end

local function healAttribute()
	return player.Character and player.Character:GetAttribute(HealingUse.ITEM_ATTRIBUTE)
end

local function pressHeal()
	expect(not isShown(inventoryPanel()), "the inventory is still open")
	pressKey(Enum.KeyCode[HealingUse.KEY_NAME])
	return waitFor(3, "running heal after the key " .. HealingUse.KEY_NAME, healAttribute)
end

-- The hotbar is told its slots by the server; the test needs the slot of the weapon in hand.
local selectedSlot = 0
task.spawn(function()
	local remotes = Eldoria:WaitForChild("HotbarRemotes", 60)
	local stateRemote = remotes and remotes:WaitForChild("HotbarState", 60)
	if stateRemote then
		stateRemote.OnClientEvent:Connect(function(state)
			selectedSlot = state.selected
		end)
	end
end)

-- VirtualInput refuses the number keys (bound to a CoreGui action), so click the slot.
local function clickHotbar(slot)
	click(descendant("EldoriaHotbar", "Slot" .. slot, "Hit"), "hotbar slot " .. slot)
end

-- ----- run: keep Config.EXPECTED_CHECKS equal to the number of steps -----

local camera = Workspace.CurrentCamera
print("[SMOKE] START viewport " .. tostring(camera and camera.ViewportSize))

step("profile load state is Ready", function()
	waitFor(45, "EldoriaLoadState Ready", function()
		return player:GetAttribute("EldoriaLoadState") == "Ready"
	end)
end)

step("race selection is shown", function()
	waitFor(20, "race card " .. RACE, function()
		local card = raceCard()
		return card and isShown(card.Parent)
	end)
	-- The window starts at 1 x 1 and the cards move while it grows: click only when they stand still.
	local last, since = nil, os.clock()
	waitFor(30, "resting race cards in a window of at least 800 px", function()
		local card = raceCard()
		local view = Workspace.CurrentCamera
		local position = card and card.AbsolutePosition
		if position ~= last or not view or view.ViewportSize.X < 800 then
			last, since = position, os.clock()
		end
		return os.clock() - since >= 1.5
	end)
end)

step("race card picks, Continue chooses the race", function()
	local card = raceCard()
	expect(card, "no card for " .. RACE)
	click(card, "race card " .. RACE)
	waitFor(5, "race card " .. RACE .. " picked", function()
		return card:GetAttribute("Selected") == true
	end)
	-- A card only picks: the server must not have a race yet, and the screen stays.
	expect(server("state").race ~= RACE, "the card click alone chose the race")
	expect(descendant("EldoriaRaceSelect") ~= nil, "the screen closed on the card click")
	local confirm = continueButton()
	expect(confirm, "no Continue button")
	click(confirm, "Continue")
	waitForServer(10, "race " .. RACE .. " on the server", function(state)
		return state.race == RACE
	end)
	waitFor(5, "closed race selection", function()
		return descendant("EldoriaRaceSelect") == nil
	end)
	-- Set last, after the body was rebuilt and the health was filled.
	waitFor(20, "finished race appearance", function()
		return player.Character and player.Character:GetAttribute("EldoriaAppearanceRev")
	end)
end)

step("starter sword and axe are worn, the pickaxe is in the inventory", function()
	waitForServer(15, "starter tools", function(state)
		return wornIn(state, "weapon1") == WEAPON
			and wornIn(state, "tool") == "StoneAxe"
			and countOf(state, WEAPON) == 0
			and countOf(state, "StoneAxe") == 0
			and countOf(state, "StonePickaxe") == 1
	end)
end)

step("test items are granted", function()
	for _, itemId in { HELM, CHEST, HEAL_ITEM, GRID_WEAPON } do
		local before = countOf(server("state"), itemId)
		server("grant", itemId, 1)
		local after = countOf(server("state"), itemId)
		expect(after == before + 1, itemId .. " count is " .. after .. " instead of " .. before + 1)
	end
end)

step("key B opens the inventory grid", function()
	expect(not isShown(inventoryPanel()), "the inventory is already open")
	pressKey(Enum.KeyCode.B)
	waitFor(5, "visible inventory grid", function()
		return isShown(inventoryPanel())
	end)
	waitFor(5, "the same number of stacks as on the server", function()
		local stacks = descendant("EldoriaUI", "InventoryGridPanel", "Stacks")
		local grid = server("state").grid
		return stacks and grid and #stacks:GetChildren() == #grid.stacks
	end)
end)

step("equipment panel opens with the inventory", function()
	waitFor(5, "visible equipment panel", function()
		return isShown(equipmentPanel())
	end)
	expect(statValue("Defense") == 0, "stats text does not start at Defense 0")
	expect(statValue("Attack") == nil, "stats text shows an attack without a weapon")
end)

step("double-click equips the helm", function()
	doubleClickStack(HELM)
	waitForServer(5, HELM .. " worn on the server", function(state)
		return wornIn(state, "head") == HELM and countOf(state, HELM) == 0
	end)
end)

step("double-click equips the chest armor", function()
	doubleClickStack(CHEST)
	waitForServer(5, CHEST .. " worn on the server", function(state)
		return wornIn(state, "chest") == CHEST and countOf(state, CHEST) == 0
	end)
end)

step("stats text shows the worn armor", function()
	waitForStat("Defense", ItemData.Get(HELM).armor + ItemData.Get(CHEST).armor)
end)

step("double-click wears a weapon from the inventory, not in the hand", function()
	doubleClickStack(GRID_WEAPON)
	local state = waitForServer(5, GRID_WEAPON .. " worn on the server", function(candidate)
		return wornIn(candidate, "weapon2") == GRID_WEAPON and countOf(candidate, GRID_WEAPON) == 0
	end)
	expect(state.held == nil, "a weapon is in hand")
end)

step("click on hotbar slot 1 draws the worn weapon", function()
	expect(server("state").held == nil, "a weapon is already in hand")
	clickHotbar(1)
	waitForServer(5, WEAPON .. " in hand on the server", function(state)
		return state.held == WEAPON
	end)
end)

step("stats text shows the weapon damage", function()
	waitForStat("Attack", math.floor(ItemData.Get(WEAPON).Damage * RaceData.Get(RACE).DamageMult + 0.5))
end)

step("click on the head slot takes the helm off", function()
	clickWornSlot("head")
	expect(countOf(server("state"), HELM) == 1, HELM .. " did not return to the inventory")
end)

step("click on the chest slot takes the armor off", function()
	clickWornSlot("chest")
	expect(countOf(server("state"), CHEST) == 1, CHEST .. " did not return to the inventory")
end)

step("click on the hotbar slot puts the weapon away", function()
	expect(server("state").held == WEAPON, WEAPON .. " is not in hand")
	local slot = waitFor(3, "selected hotbar slot", function()
		return selectedSlot > 0 and selectedSlot
	end)
	clickHotbar(slot)
	waitForServer(5, "empty hand on the server", function(state)
		return state.held == nil
	end)
end)

step("stats text is back at the start values", function()
	waitForStat("Defense", 0)
	waitForStat("Attack", nil)
end)

step("key B closes both panels", function()
	expect(isShown(inventoryPanel()), "the inventory is not open")
	pressKey(Enum.KeyCode.B)
	waitFor(5, "closed panels", function()
		return not isShown(inventoryPanel()) and not isShown(equipmentPanel())
	end)
end)

step("health does not refill by itself", function()
	server("setHealth", HEALTH_AFTER_HIT)
	local deadline = os.clock() + NO_REGEN_SECONDS
	repeat
		task.wait(0.5)
		local health = server("state").health
		expect(near(health, HEALTH_AFTER_HIT), "health went from " .. HEALTH_AFTER_HIT .. " to " .. health)
	until os.clock() >= deadline
end)

-- Before the completed heal, which starts the shared cooldown.
step("damage interrupts the heal and keeps the item", function()
	server("setHealth", HEALTH_AFTER_HIT)
	local before = server("state")
	local itemId = pressHeal()
	local hurt = server("damage", INTERRUPT_DAMAGE)
	waitFor(2, "stopped heal", function()
		return healAttribute() == nil
	end)
	task.wait(ItemData.Get(itemId).healSeconds + 0.5) -- a timer that still ran would heal now
	local after = server("state")
	expect(near(after.health, hurt), "health is " .. after.health .. " instead of " .. hurt)
	expect(countOf(after, itemId) == countOf(before, itemId), itemId .. " was consumed")
	expect(player:GetAttribute(HealingUse.READY_ATTRIBUTE) == nil, "the cooldown started")
end)

step("a completed heal restores health and uses the item", function()
	local before = server("state")
	local itemId = pressHeal()
	local def = ItemData.Get(itemId)
	local expected = HealingUse.healed(before.health, before.maxHealth, def.healFraction)
	expect(expected > before.health + 1, "the player is already at full health")
	local after = waitForServer(def.healSeconds + 3, "health " .. expected, function(state)
		return near(state.health, expected)
	end)
	expect(countOf(after, itemId) == countOf(before, itemId) - 1, "not exactly one " .. itemId .. " was used")
end)

step("no script errors on server or client", function()
	task.wait(1)
	local found = {}
	for _, message in server("errors") do
		table.insert(found, "server: " .. message)
	end
	for _, message in errors do
		table.insert(found, "client: " .. message)
	end
	for _, message in found do
		print("[SMOKE] INFO error on " .. message)
	end
	expect(#found == 0, #found .. " error(s), first on " .. tostring(found[1]))
end)

if passed + failed ~= Config.EXPECTED_CHECKS then
	failed += 1
	warn("[SMOKE] FAIL check count: EXPECTED_CHECKS does not match the number of steps")
end
pcall(server, "finish")
local summary =
	string.format("[SMOKE] SUMMARY pass=%d fail=%d expected=%d", passed, failed, Config.EXPECTED_CHECKS)
if failed == 0 then
	print(summary)
else
	warn(summary)
end
