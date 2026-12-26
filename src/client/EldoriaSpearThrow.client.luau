--[[
	Eldoria - spear throw client (input intent, a dot, the throw pose and the flying spears, docs/RANGED-ANIMATION.md
	sections 13 - 15). Key X with a one-handed spear in the hand starts the wind-up (ThrowPoseView); at the release, RELEASE
	seconds later, SpearThrow(point) is sent once: the world point under the screen centre at that moment. The server
	(vendor systems/Combat.luau) decides everything else, also whether the spear leaves the inventory.

	The send does not depend on the pose: a body without the joints throws after the same time. Whatever ends the throw
	before the release (Tool gone, death, shield, action lock, free cursor, text box) sends nothing.

	After the send the throw pose holds at the release and the spear stays in the hand until the own SpearShot arrives: then
	the follow-through plays and the spear in the hand is hidden, on this client only, in the same moment as the flying one
	appears. CombatResult closes the throw: accepted = hidden until the Tool leaves the character (it may have left before),
	also without a SpearShot; refused, or neither within ANSWER_TIMEOUT = the spear is shown and the pose fades. Death and
	putting the Tool away show it too. There is no request id, so an answer later than that is ignored here. From X to the
	answer the character attribute EldoriaThrowing (set by this client only, never replicated) keeps EldoriaCombat from swinging.

	Spears in flight (SpearShot, throws of all nearby players and the own ones) are drawn by SpearFlightView; this script
	only connects it, plays the hit sound where one lands and clears the view when the own character goes away. The
	message names the thrower: the spear leaves that hand, and another player's character shows the throw from its wind-up on.
	The own spear leaves the hand as it is when the message arrives, still in the release pose.
	A Tool destroyed before the SpearShot leaves a local copy of the spear in the hand until the throw is answered.
	The flying spear has the real mesh of the item when this client has seen it in a hand (WeaponVisualCache).

	INERT without the remotes: SpearThrow and SpearShot exist only where the bow is enabled (Studio test runs). Until
	they and CombatResult are there this script only listens for new children and loads nothing.

	Nothing is started while a text box has the focus, with a free cursor (the rule of EldoriaMovement: Alt, a tagged panel,
	no mouse) and while EldoriaBlocking, EldoriaGuardDir (sword guard) or EldoriaActionLockUntil refuse attacks, nor during a melee swing.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local REMOTES_FOLDER = "SurvivorCoreRemotes"
local THROW_KEY = Enum.KeyCode.X
local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir"
local THROWING_ATTRIBUTE = "EldoriaThrowing"
local CURSOR_TAG = "EldoriaCursorPanel"
local ANSWER_TIMEOUT = 0.6 -- seconds from the send

local function start(throwRemote, shotRemote, resultRemote)
	local CollectionService = game:GetService("CollectionService")
	local Players = game:GetService("Players")
	local UserInputService = game:GetService("UserInputService")
	local Workspace = game:GetService("Workspace")

	local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
	local BowAim = require(Eldoria:WaitForChild("BowAim"))
	local ItemData = require(Eldoria:WaitForChild("ItemData"))
	local MouseAim = require(Eldoria:WaitForChild("MouseAim"))
	local SoundDefs = require(Eldoria:WaitForChild("SoundDefs"))
	local SpearThrow = require(Eldoria:WaitForChild("SpearThrow"))
	local ThrowPoseData = require(Eldoria:WaitForChild("ThrowPoseData"))
	local CharacterJointWriter = require(script.Parent:WaitForChild("CharacterJointWriter"))
	local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
	local SpearFlightView = require(script.Parent:WaitForChild("SpearFlightView"))
	local ThrowPoseView = require(script.Parent:WaitForChild("ThrowPoseView"))
	local WeaponVisualCache = require(script.Parent:WaitForChild("WeaponVisualCache"))

	local RELEASE = ThrowPoseData.markers().Release
	local player = Players.LocalPlayer
	local poses = ThrowPoseView.new()
	WeaponVisualCache.watch(Players)

	-- The living own character with a throwable spear in the hand and that Tool, else nil.
	local function thrower()
		local character = player.Character
		local humanoid = character and character.Parent and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return nil, nil
		end
		local tool = character:FindFirstChildOfClass("Tool")
		local itemId = tool and tool:GetAttribute("_ItemId")
		if itemId and SpearThrow.canThrow(ItemData.Get(itemId)) then
			return character, tool
		end
		return nil, nil
	end

	-- A blocked spear has the sound of the shield (EldoriaHitFeedback) instead. The thrower hears his own from afar.
	local flights = SpearFlightView.start(function(impact, blocked, userId)
		if not blocked then
			SoundHub.play("arrowHit", impact, if userId == player.UserId then SoundDefs.OWN_RANGE else nil)
		end
	end, WeaponVisualCache.get)

	-- The character named by the message, or nil: gone, not streamed in, or no usable id.
	local function characterOf(userId)
		if type(userId) ~= "number" or userId % 1 ~= 0 then -- NaN and infinity have no remainder of 0
			return nil
		end
		local other = Players:GetPlayerByUserId(userId)
		local character = other and other.Character
		return if character and character.Parent then character else nil
	end

	-- ========================= The own throw =========================

	local current = nil -- { character, tool, sent, shot }: from X to the answer
	local awaited = nil -- the sent throw whose SpearShot has not arrived, also after its timeout
	local hiddenTool = nil -- the released spear, invisible on this client while it is still in the hand
	local readyAt = 0 -- os.clock() when the swing time of the last throw is over

	-- A LocalTransparencyModifier does not replicate, and nothing else here writes it on a Tool.
	local function setHidden(tool, hidden)
		for _, part in ipairs(tool:GetDescendants()) do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = if hidden then 1 else 0
			end
		end
	end

	local function showTool()
		local tool = hiddenTool
		if tool then
			hiddenTool = nil
			setHidden(tool, false)
		end
	end

	local function hideTool(tool)
		showTool()
		hiddenTool = tool
		setHidden(tool, true)
	end

	-- The spear has left the hand: hidden while the Tool is still on the character.
	local function letGo(throw)
		if throw.tool.Parent == throw.character then
			hideTool(throw.tool)
		end
	end

	-- The server destroys a thrown Tool before its SpearShot arrives. Until then a copy of the spear stays in the hand.
	local ghost = nil

	local function dropGhost()
		if ghost then
			ghost:Destroy()
			ghost = nil
		end
	end

	-- `child` has left `character`: a destroyed Tool (no parent, so not moved to the Backpack) of the sent, open throw.
	local function holdGhost(character, child)
		local throw = current
		if not throw or not throw.sent or throw.shot or throw.tool ~= child or child.Parent ~= nil then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local hand = character:FindFirstChild("RightHand")
		local anchor = hand and hand:FindFirstChild("RightGripAttachment")
		if ghost or not humanoid or humanoid.Health <= 0 or not anchor then
			return
		end
		ghost = WeaponVisualCache.get(throw.itemId)
		if not ghost then
			return
		end
		ghost.Name = "ThrownSpearCopy"
		ghost.Anchored = false -- the cached copy is anchored; welded like that it would freeze the character
		local weld = Instance.new("Weld")
		weld.Part0 = hand
		weld.Part1 = ghost
		weld.C0 = anchor.CFrame
		weld.C1 = throw.grip
		weld.Parent = ghost
		ghost.Parent = character
	end

	-- Closes the throw. Accepted: the follow-through (a no-op when it already runs) and no spear in the hand until the Tool
	-- leaves the character. Otherwise the spear is back at once, also when no pose is left to fade.
	local function finish(accepted)
		local throw = current
		if throw then
			current = nil
			dropGhost()
			throw.character:SetAttribute(THROWING_ATTRIBUTE, nil)
			if accepted then
				poses.accept(throw.character)
				letGo(throw)
			else
				showTool()
				poses.fade(throw.character)
			end
		end
	end

	-- The server has thrown the own spear. True when that is the open throw, so the hand is where the spear leaves it.
	local function thrown(character)
		local throw = awaited
		if not throw or throw.character ~= character then
			return false
		end
		awaited = nil
		dropGhost()
		if not current or current.sent then -- not into the wind-up of the next throw
			poses.accept(character)
		end
		letGo(throw)
		if current ~= throw then
			return false
		end
		throw.shot = true
		return true
	end

	shotRemote.OnClientEvent:Connect(function(payload)
		local character = if type(payload) == "table" then characterOf(payload.userId) else nil
		local hand = character and character:FindFirstChild("RightHand")
		local released = character ~= nil and character == player.Character and thrown(character)
		flights.show(payload, hand and hand.Position, released)
		if character and character ~= player.Character then
			poses.start(character, true)
		end
	end)

	resultRemote.OnClientEvent:Connect(function(result)
		if type(result) ~= "table" or result.source ~= "throw" or not current or not current.sent then
			return
		end
		if result.ok == true or result.reason == "not_thrown" then -- both cost the swing time
			readyAt = os.clock() + SpearThrow.COOLDOWN
		end
		if result.ok ~= true then
			awaited = nil -- a refused throw has no SpearShot
		end
		finish(result.ok == true)
	end)

	-- Mirror of the server's attack gate.
	local function locked(character)
		local lockUntil = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
		return character:GetAttribute(BLOCKING_ATTRIBUTE) == true
			or character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= nil
			or (type(lockUntil) == "number" and Workspace:GetServerTimeNow() < lockUntil)
	end

	-- ========================= Dot =========================

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaSpearDot"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- the aim ray uses the viewport centre
	gui.DisplayOrder = 4
	gui.Enabled = false
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(4, 4)
	dot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	dot.BackgroundTransparency = 0.3
	dot.BorderSizePixel = 0
	dot.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	local characterConnections = {}

	-- The wind-up ends with its reason to throw; after the send only the answer counts.
	local function cancelWindup()
		if current and not current.sent then
			finish(false)
		end
	end

	local function refresh()
		local character, tool = thrower()
		gui.Enabled = character ~= nil
		if current and (current.character ~= character or current.tool ~= tool) then
			cancelWindup()
		end
		if hiddenTool and hiddenTool ~= tool then -- it left the hand, or the thrower died
			showTool()
		end
	end

	local function onCharacter(character)
		for _, connection in ipairs(characterConnections) do
			connection:Disconnect()
		end
		table.clear(characterConnections)
		if character then
			local diedConnected = false
			local function changed()
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				if humanoid and not diedConnected then
					diedConnected = true
					table.insert(
						characterConnections,
						humanoid.Died:Connect(function()
							dropGhost()
							refresh()
						end)
					)
				end
				refresh()
			end
			table.insert(characterConnections, character.ChildAdded:Connect(changed))
			table.insert(characterConnections, character.ChildRemoved:Connect(changed))
			table.insert(
				characterConnections,
				character.ChildRemoved:Connect(function(child)
					holdGhost(character, child)
				end)
			)
			for _, attribute in ipairs({
				ACTION_LOCK_ATTRIBUTE,
				BLOCKING_ATTRIBUTE,
				GUARD_DIRECTION_ATTRIBUTE,
			}) do
				table.insert(
					characterConnections,
					character:GetAttributeChangedSignal(attribute):Connect(function()
						if locked(character) then
							cancelWindup()
						end
					end)
				)
			end
			changed()
		else
			refresh()
		end
	end
	player.CharacterAdded:Connect(onCharacter)
	player.CharacterRemoving:Connect(function(character)
		flights.clear()
		awaited = nil
		finish(false)
		showTool()
		poses.stop(character)
		onCharacter(nil)
		gui.Enabled = false -- the leaving character may still be player.Character
	end)
	onCharacter(player.Character)

	-- ========================= Throw =========================

	-- The cursor-unlock rule of EldoriaMovement: with a free cursor there is no aim.
	local function cursorLocked()
		local last = UserInputService:GetLastInputType()
		local usesMouse = last ~= Enum.UserInputType.Touch
			and not string.find(last.Name, "Gamepad", 1, true)
			and UserInputService.MouseEnabled
		local flags = {}
		for _, instance in ipairs(CollectionService:GetTagged(CURSOR_TAG)) do
			if instance:IsA("GuiObject") then
				table.insert(flags, instance.Visible)
			end
		end
		return MouseAim.shouldLockCursor(
			usesMouse,
			UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt),
			MouseAim.anyVisible(flags)
		)
	end

	-- World point under the screen centre, or nil when it cannot be computed.
	local function aimPoint(character)
		local camera = Workspace.CurrentCamera
		local root = character:FindFirstChild("HumanoidRootPart")
		if not camera or not root then
			return nil
		end
		local size = camera.ViewportSize
		local ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
		local from, span = BowAim.cast(ray.Origin, ray.Direction, root.Position, SpearThrow.AIM_RANGE)
		if not from then
			return nil
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		local hit = Workspace:Raycast(from, span, params)
		return BowAim.point(from, span, hit and hit.Position)
	end

	-- The character and Tool a throw may be started or released with now, else nil.
	local function ready()
		local character, tool = thrower()
		if
			not character
			or locked(character)
			or UserInputService:GetFocusedTextBox()
			or not cursorLocked()
		then
			return nil, nil
		end
		return character, tool
	end

	local function release(throw)
		if current ~= throw then
			return -- cancelled, perhaps already the next one
		end
		local character, tool = ready()
		local point = if character == throw.character and tool == throw.tool then aimPoint(character) else nil
		if not point then
			finish(false)
			return
		end
		throw.sent = true
		throw.itemId = tool:GetAttribute("_ItemId") -- read while the Tool exists
		throw.grip = tool.Grip
		awaited = throw
		throwRemote:FireServer(point) -- pose and spear stay as they are until the server's SpearShot
		task.delay(ANSWER_TIMEOUT, function()
			if current == throw then
				if throw.shot then -- thrown, only the answer is missing
					readyAt = os.clock() + SpearThrow.COOLDOWN
				end
				finish(throw.shot == true)
			end
		end)
	end

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if input.KeyCode ~= THROW_KEY or gameProcessed or current or os.clock() + RELEASE < readyAt then
			return
		end
		local character, tool = ready()
		-- A running swing has its own request to the server under way.
		if not character or CharacterJointWriter.forCharacter(character):swing() then
			return
		end
		local throw = { character = character, tool = tool, sent = false }
		current = throw
		character:SetAttribute(THROWING_ATTRIBUTE, true) -- drops a buffered click and refuses new ones
		poses.start(character)
		task.delay(RELEASE, function()
			release(throw)
		end)
	end)
end

-- ========================= Waiting for the remotes (never yields) =========================

local function watchFolder(folder)
	local connection = nil
	local started = false
	local function check()
		local throw = folder:FindFirstChild("SpearThrow")
		local shot = folder:FindFirstChild("SpearShot")
		local result = folder:FindFirstChild("CombatResult")
		if throw and shot and result and not started then
			started = true
			if connection then
				connection:Disconnect()
			end
			start(throw, shot, result)
		end
	end
	connection = folder.ChildAdded:Connect(check)
	check()
end

local folder = ReplicatedStorage:FindFirstChild(REMOTES_FOLDER)
if folder then
	watchFolder(folder)
else
	local connection
	connection = ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == REMOTES_FOLDER then
			connection:Disconnect()
			watchFolder(child)
		end
	end)
end
