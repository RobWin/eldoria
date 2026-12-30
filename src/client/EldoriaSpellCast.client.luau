--[[
	Eldoria - Studio-only spell cast preview, client side (docs/CASTING-ANIMATION.md, "Cast preview").
	With a staff (SpellCastRules.STAFFS) in hand the actions "castSpell" (Q) and "special" (gamepad)
	cast the selected spell and "nextSpell" (T) selects the next one (keys: InputMap). The client sends the spell id and
	an aim point; it shows a cast only when the server broadcasts it, for its own character as for every other.
	VISUAL ONLY: no damage, mana or item use.

	INERT without the remote folder EldoriaSpellCast: the server creates it only in Studio. Until then this script only
	listens for the folder and creates nothing.

	Pose: one MeleeAnimator per caster character plays the generic staff cast through the shared CharacterJointWriter;
	every catalogue spell has its own cast pose (SpellPoseData); the generic staff cast is only the fallback for an unknown id.
	A melee swing always wins: a cast shown during a swing gets no pose (the effect still plays), and a swing that starts
	during a cast pose ends the pose. The cast pose does not use the weapon trail, so ending it cannot cut the swing's.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local POSE_TYPE, POSE_STEP = "staff", 1
local GROUND_DEPTH = 200 -- studs below the aim point searched for the ground of a placed spell
local IMPACT_DEPTH = 12 -- ember_lance: ground this close under the impact gets the scorch
local ALLY_AIM_RADIUS = 8 -- light_thread: a player this close to the aim point is the target
local ALLY_RADIUS = 20 -- grove_bloom: players this close to the caster bloom too

local function noop() end

local function start(folder, Eldoria, SpellCastRules)
	local Players = game:GetService("Players")
	local UserInputService = game:GetService("UserInputService")
	local Workspace = game:GetService("Workspace")

	local BowAim = require(Eldoria:WaitForChild("BowAim"))
	local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
	local SpellCastContexts = require(Eldoria:WaitForChild("SpellCastContexts"))
	local SpellCatalog = require(Eldoria:WaitForChild("SpellCatalog"))
	local SpellPoseData = require(Eldoria:WaitForChild("SpellPoseData"))
	local SwingObserver = require(Eldoria:WaitForChild("SwingObserver"))
	local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
	local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
	local UiLayout = require(Eldoria:WaitForChild("UiLayout"))
	local CharacterJointWriter = require(script.Parent:WaitForChild("CharacterJointWriter"))
	local MeleeAnimator = require(script.Parent:WaitForChild("MeleeAnimator"))
	local SpellFxCore = require(script.Parent:WaitForChild("SpellFxCore"))
	local SpellFxSpells = require(script.Parent:WaitForChild("SpellFxSpells"))
	local SpellFxTextures = require(script.Parent:WaitForChild("SpellFxTextures"))
	local SpellEmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
	local SpellTextureDefs = require(Eldoria:WaitForChild("SpellTextureDefs"))

	-- Start loading the ember_lance images and the shared spell images now, so the first cast does not show solid squares.
	local ownIds = {}
	for _, id in pairs(SpellEmberDefs.ownTextures) do
		table.insert(ownIds, id)
	end
	for _, id in ipairs(SpellTextureDefs.ids()) do
		table.insert(ownIds, id)
	end
	SpellFxTextures.preload(ownIds)

	local castRemote = folder:WaitForChild(SpellCastRules.CAST_REMOTE)
	local shownRemote = folder:WaitForChild(SpellCastRules.SHOWN_REMOTE)
	local player = Players.LocalPlayer

	-- ========================= Characters =========================

	-- Root of a living character in the world, else nil (dead, streamed out, not spawned).
	local function livingRoot(character)
		local humanoid = character and character.Parent and character:FindFirstChildOfClass("Humanoid")
		return if humanoid and humanoid.Health > 0 then character:FindFirstChild("HumanoidRootPart") else nil
	end

	local function staffOf(character)
		local tool = character and character:FindFirstChildOfClass("Tool")
		return if tool and SpellCastRules.isStaff(tool:GetAttribute("_ItemId")) then tool else nil
	end

	local function locked(character)
		return SpellCastRules.isLocked(
			character:GetAttribute(BLOCKING_ATTRIBUTE),
			character:GetAttribute(ACTION_LOCK_ATTRIBUTE),
			Workspace:GetServerTimeNow()
		)
	end

	-- What a ground anchor follows: a Model anchor stands at the soles, a part anchor at its underside.
	local function feetOf(character, root)
		return if character.PrimaryPart then character else root
	end

	-- First hit below `point` that belongs to no character or creature.
	local function groundBelow(point, depth)
		local ignored = {}
		for _, other in ipairs(Players:GetPlayers()) do
			table.insert(ignored, other.Character)
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		for _ = 1, 8 do
			params.FilterDescendantsInstances = ignored
			local hit = Workspace:Raycast(point + Vector3.new(0, 1, 0), Vector3.new(0, -depth - 1, 0), params)
			if not hit then
				return nil
			end
			local model = hit.Instance:FindFirstAncestorWhichIsA("Model")
			if not model or not model:FindFirstChildOfClass("Humanoid") then
				return hit.Position
			end
			table.insert(ignored, model)
		end
		return nil
	end

	-- ========================= Pose =========================

	local sessions = {} -- [character] = { caster, animator, connections }

	local function endSession(character)
		local session = sessions[character]
		if session then
			sessions[character] = nil
			for _, connection in ipairs(session.connections) do
				connection:Disconnect()
			end
			session.animator:destroy()
		end
	end

	local function sessionFor(caster, character)
		local session = sessions[character]
		if session then
			return session
		end
		local animator = MeleeAnimator.new(character, noop, noop, nil, {
			report = noop,
			isMoving = function()
				local root = character:FindFirstChild("HumanoidRootPart")
				local velocity = root and root.AssemblyLinearVelocity
				local move = velocity and MovementPose.remoteMove(velocity.X, velocity.Z)
				return move ~= nil and (move.x ~= 0 or move.z ~= 0)
			end,
		})
		local function cancelWhenLocked()
			if locked(character) then
				animator:cancel()
			end
		end
		session = { caster = caster, animator = animator, connections = {} }
		session.connections = {
			character:GetAttributeChangedSignal(ACTION_LOCK_ATTRIBUTE):Connect(cancelWhenLocked),
			character:GetAttributeChangedSignal(BLOCKING_ATTRIBUTE):Connect(cancelWhenLocked),
			character:GetAttributeChangedSignal(SwingObserver.SEQ_ATTRIBUTE):Connect(function()
				animator:cancel() -- a melee swing wins
			end),
			character.ChildRemoved:Connect(function(child)
				if child:IsA("Tool") then
					animator:cancel()
				end
			end),
			character.AncestryChanged:Connect(function()
				if character.Parent == nil then
					endSession(character) -- removed or streamed out; the next cast starts a new session
				end
			end),
			caster.CharacterRemoving:Connect(function(removed)
				if removed == character then
					endSession(character)
				end
			end),
		}
		sessions[character] = session
		return session
	end

	-- Death is checked every frame by MeleeAnimator.
	local function playPose(caster, character, root, tool, spellId)
		local camera = Workspace.CurrentCamera
		if
			locked(character)
			or not camera
			or not SwingObserver.inRange((root.Position - camera.CFrame.Position).Magnitude)
		then
			return
		end
		local animator = sessionFor(caster, character).animator
		animator:cancel() -- the previous cast; what the writer still reports as a swing is a melee swing
		local writer = CharacterJointWriter.forCharacter(character)
		if writer:swing() ~= nil then
			return
		end
		-- A spell with a clip of its own (SpellPoseData) plays it; every other spell keeps the generic staff cast.
		local spellStep = SpellPoseData.stepFor(spellId)
		if spellStep then
			animator:playRemote(tool, SpellPoseData.WEAPON_TYPE, spellStep, writer)
		else
			animator:playRemote(tool, POSE_TYPE, POSE_STEP, writer)
		end
		animator.trail = nil -- the trail belongs to melee swings
	end

	-- ========================= Showing a cast =========================

	-- Other living players around `position`, nearest first: { character, root, distance }.
	local function playersNear(position, radius, except)
		local near = {}
		for _, other in ipairs(Players:GetPlayers()) do
			local root = other ~= except and livingRoot(other.Character)
			local distance = root and (root.Position - position).Magnitude
			if distance and distance <= radius then
				table.insert(near, { character = other.Character, root = root, distance = distance })
			end
		end
		table.sort(near, function(a, b)
			return a.distance < b.distance
		end)
		return near
	end

	shownRemote.OnClientEvent:Connect(function(message)
		if not SpellCastRules.isShown(message) then
			return
		end
		local facts = { owner = message.userId, seed = message.seed, aim = message.aim }
		local caster = Players:GetPlayerByUserId(message.userId)
		local character = caster and caster.Character
		local root = livingRoot(character)
		if root then
			local tool = staffOf(character)
			local tip = tool and SpellFxCore.tipPosition(tool)
			facts.tool = if tip then tool else nil
			facts.tip = tip or root.Position
			facts.body = root
			facts.feet = feetOf(character, root)
			local under = groundBelow(root.Position, IMPACT_DEPTH)
			facts.feetY = under and under.Y
			local impact = groundBelow(message.aim, IMPACT_DEPTH)
			facts.groundY = impact and impact.Y
			local ally = playersNear(message.aim, ALLY_AIM_RADIUS, caster)[1]
			facts.ally = ally and { part = ally.root, position = ally.root.Position }
			facts.allies = {}
			for _, near in ipairs(playersNear(root.Position, ALLY_RADIUS, caster)) do
				table.insert(facts.allies, feetOf(near.character, near.root))
			end
			if tool then
				playPose(caster, character, root, tool, message.spellId)
			end
		end
		local context = SpellCastContexts.build(message.spellId, facts)
		if context then
			SpellFxSpells.playSpell(message.spellId, context)
		end
	end)

	Players.PlayerRemoving:Connect(function(other)
		for character, session in pairs(table.clone(sessions)) do
			if session.caster == other then
				endSession(character)
			end
		end
	end)

	-- ========================= Own input =========================

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaSpellName"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- same as the other HUD GUIs
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.4
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true -- the shared row of a short screen is narrow
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 22
	limit.Parent = label
	label.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	local selected = SpellCatalog.IDS[1]
	local shownCount = 0
	local readyAt = 0

	local GameMode = require(Eldoria:WaitForChild("GameMode"))
	local survival = GameMode.rules(GameMode.CURRENT).survival

	-- Above the vitals at the bottom centre (UiLayout.bottomStack).
	local function placeName()
		local viewW = gui.AbsoluteSize.X
		local touch = EldoriaInput.mode() == "touch"
		local rect =
			UiLayout.bottomStack(viewW, gui.AbsoluteSize.Y, touch, survival, nil, ManaHud.visible()).transients.spell
		label.Position = UDim2.new(0.5, rect.left - viewW / 2, 1, -rect.top)
		label.Size = UDim2.fromOffset(rect.right - rect.left, rect.top - rect.bottom)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeName) -- 0 on the first frame
	ManaHud.onChanged(placeName)

	local function showName()
		placeName()
		label.Text = SpellCastRules.displayName(selected)
		gui.Enabled = true
		shownCount += 1
		local mine = shownCount
		task.delay(SpellCastRules.NAME_SECONDS, function()
			if mine == shownCount then
				gui.Enabled = false
			end
		end)
	end

	-- World point under the screen centre, at most `range` from the root; nil when it cannot be computed.
	local function aimPoint(character, root, range)
		local camera = Workspace.CurrentCamera
		if not camera then
			return nil
		end
		local size = camera.ViewportSize
		local ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
		local from, span = BowAim.cast(ray.Origin, ray.Direction, root.Position, range)
		if not from then
			return nil
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		local hit = Workspace:Raycast(from, span, params)
		local point = BowAim.point(from, span, hit and hit.Position)
		return point and SpellCastRules.clampAim(root.Position, point, range)
	end

	local function cast(character, root)
		if os.clock() < readyAt then
			return
		end
		local mode, range = SpellCastRules.AIM[selected], SpellCastRules.range(selected)
		local aim = if mode == "self" then root.Position else aimPoint(character, root, range)
		if aim and mode == "ground" then
			-- No ground below (over a chasm): the spell stands at the aim point itself.
			aim = SpellCastRules.clampAim(root.Position, groundBelow(aim, GROUND_DEPTH) or aim, range)
		end
		if aim then
			readyAt = os.clock() + SpellCastRules.CLIENT_INTERVAL
			castRemote:FireServer(selected, aim)
		end
	end

	-- The own living character with a staff that may aim now, and its root; else nil.
	local function ready()
		local character = player.Character
		local root = livingRoot(character)
		if not root or not staffOf(character) or UserInputService:GetFocusedTextBox() then
			return nil, nil
		elseif not EldoriaInput.aimReady() then
			return nil, nil
		end
		return character, root
	end

	local function castSelected()
		local character, root = ready()
		if character and not locked(character) then
			cast(character, root)
		end
	end

	EldoriaInput.on("castSpell", castSelected)
	EldoriaInput.on("special", castSelected)
	EldoriaInput.on("nextSpell", function()
		if ready() then
			selected = SpellCastRules.nextSpell(selected)
			showName()
		end
	end)
end

-- ========================= Waiting for the remotes (never yields) =========================

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local SpellCastRules = require(Eldoria:WaitForChild("SpellCastRules"))

local existing = ReplicatedStorage:FindFirstChild(SpellCastRules.FOLDER)
if existing then
	start(existing, Eldoria, SpellCastRules)
else
	local connection
	connection = ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == SpellCastRules.FOLDER then
			connection:Disconnect()
			start(child, Eldoria, SpellCastRules)
		end
	end)
end
