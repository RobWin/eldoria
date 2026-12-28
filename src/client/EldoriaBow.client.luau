--[[
	Eldoria - bow client (slice 3d: input intent and presentation only).
	Hold the left mouse button (gamepad: the action "bowDraw", R2, see InputMap) with a ranged Tool to draw,
	release to shoot at the screen centre. A tap shoots too, weakly
	and without waiting for the server's "drawing". The client sends
	BowDraw and BowRelease(targetPoint) and never decides a hit; vendor systems/Combat.luau does. The rules for what is
	sent are the pure module BowIntent, the aim maths BowAim, the pose RangedPose.

	INERT without the remotes: BowDraw, BowRelease, BowState and BowShot exist only when the server enabled the bow
	(Studio test runs). Until all four are there this script only listens for new children and loads nothing.

	A cancel (release without a target, free on the server) is sent on unequip, death, respawn, lost focus, a free
	cursor (Alt, a tagged panel; gamepad and touch: only a tagged panel, see MouseAim.aimReady) and while EldoriaBlocking or
	EldoriaActionLockUntil refuse attacks.

	Poses go through the one CharacterJointWriter per character; its own frame drives them. LAYER_ORDER equals the melee
	swing: over the crouched upper body (50), under block (150) and roll (200). A character holds one Tool, so the two
	never run together. The ready stance of the race lies below (EldoriaRaceGuard, 40): a draw starts from what is below this
	layer and fades back to it, and every change of state continues from the pose really shown.
	Joint Transforms do not replicate: other players' draws are posed here from the server's character attribute
	EldoriaBowDrawStart, within RangedPose.REMOTE_RADIUS and REMOTE_CAP. It clears for a shot and for a cancel alike, so a cancelled draw of another player also shows the recoil.
	The keys fit the default block body only, so each bow draw is fitted to the measured body (BowIK); a body that cannot
	be measured keeps the keys. The own fitted draw also follows the pitch of the camera; that of other players is not
	replicated, they aim level.
	Arrows in flight (BowShot, shots of all nearby players) are drawn by BowArrowView. With the bow the own arrow leaves the
	string at the release, before the server answered; the own BowShot then takes it over (ShotLead says which one that
	is). A refusal, 1 s without an answer or a new body removes it. With an empty quiver (last SyncInventory, fed by EldoriaClient's first listener through BowAmmo; the bow connects none itself) the release is
	sent all the same, but nothing is predicted: no arrow, also none on the string, and the sound waits for "fired", as in the local cooldown.
	The press, or else a refusal "ammo", then asks for the HUD note (BowAmmo.warnEmpty).
	The drawn string and the arrow on it are drawn by BowStringView; this script only says when they are held.
	EldoriaMovement alone turns the character.
	Runtime behaviour is UNVERIFIED in Studio. See docs/RANGED-ANIMATION.md.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local REMOTES_FOLDER = "SurvivorCoreRemotes"
local DRAW_ATTRIBUTE = "EldoriaBowDrawStart"
local RACE_ATTRIBUTE = "RaceId"
local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local LAYER_ORDER = 100
local CAMERA_OFFSET = Vector3.new(2, 0.5, 0) -- over the right shoulder; value of the vendor CombatInput
local NOCKED_REACH = 10 -- studs from the start of another player's shot to the arrow on the string it is taken for
local RETICLE_CLEAR, RETICLE_DIM = 0.15, 0.6 -- transparency
local RETICLE_OPEN, RETICLE_CLOSED = 9, 5 -- pixels from the dot to the middle of a line: at rest and at full draw

-- Ammunition as the server last told it, from the load of this script on. Presentation only: the server spends and refuses.
-- The bow connects no SyncInventory listener (it could swallow the queued join sync): BowAmmo is fed by EldoriaClient.
local ammoSource = nil -- BowAmmo, set at the start
local ammoZeros = {} -- [itemId] = true: a refusal "ammo", own table, cleared by the next sync
local ammoZerosRevision = 0

-- True only when the weapon needs ammunition and none is left. The projection leaves out items at 0.
local function outOfAmmo(ammoId)
	if type(ammoId) ~= "string" or ammoId == "" or not ammoSource then
		return false
	end
	if ammoZerosRevision ~= ammoSource.revision() then
		ammoZeros, ammoZerosRevision = {}, ammoSource.revision()
	end
	if ammoZeros[ammoId] then
		return true
	end
	local count = ammoSource.count(ammoId)
	if count == nil then
		return ammoSource.known()
	end
	return count <= 0
end

local function start(drawRemote, releaseRemote, stateRemote, shotRemote)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local Workspace = game:GetService("Workspace")

	local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
	local BowAim = require(Eldoria:WaitForChild("BowAim"))
	local BowIK = require(Eldoria:WaitForChild("BowIK"))
	local BowIntent = require(Eldoria:WaitForChild("BowIntent"))
	local ItemData = require(Eldoria:WaitForChild("ItemData"))
	local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
	local PoseSample = require(Eldoria:WaitForChild("PoseSample"))
	local RangedPose = require(Eldoria:WaitForChild("RangedPose"))
	local RangedPoseData = require(Eldoria:WaitForChild("RangedPoseData"))
	local RangedWeapon = require(Eldoria:WaitForChild("RangedWeapon"))
	local ShotPath = require(Eldoria:WaitForChild("ShotPath"))
	local BowAmmo = require(script.Parent:WaitForChild("BowAmmo"))
	local BowArrowView = require(script.Parent:WaitForChild("BowArrowView"))
	local BowStringView = require(script.Parent:WaitForChild("BowStringView"))
	local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
	local CharacterJointWriter = require(script.Parent:WaitForChild("CharacterJointWriter"))
	local ShotLead = require(script.Parent:WaitForChild("ShotLead"))
	local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
	ammoSource = BowAmmo

	local player = Players.LocalPlayer

	local function livingHumanoid(character)
		local humanoid = character and character.Parent and character:FindFirstChildOfClass("Humanoid")
		return if humanoid and humanoid.Health > 0 then humanoid else nil
	end

	-- The Tool the character holds and its ItemData row, or nil when that is not a ranged weapon.
	local function rangedTool(character)
		local tool = character:FindFirstChildOfClass("Tool")
		local itemId = tool and tool:GetAttribute("_ItemId")
		local item = itemId and ItemData.Get(itemId)
		if item and RangedWeapon.isRanged(item.weaponType) then
			return tool, item
		end
		return nil, nil
	end

	-- ========================= Pose (own and other characters) =========================

	local poses = {} -- [character] = running pose
	local bowString = BowStringView.start()
	local closeReticle -- (draw fraction), below

	local function toCFrame(pose)
		return CFrame.new(pose.x, pose.y, pose.z)
			* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
	end

	-- Joint frames in the parent and in the driven part, or nil.
	local function jointFrames(joint)
		if joint:IsA("Motor6D") then
			return joint.C0, joint.C1
		elseif joint.Attachment0 and joint.Attachment1 then
			return joint.Attachment0.CFrame, joint.Attachment1.CFrame
		end
		return nil, nil
	end

	local fitRequests = { { key = "LowerTorso", part = "LowerTorso", joint = "Root" } }
	for _, part in ipairs(MovementPose.PARTS) do
		if table.find(BowIK.PARTS, part.key) then
			table.insert(fitRequests, { key = part.key, part = part.key, joint = part.joint })
		end
	end

	-- What BowIK needs of this body and Tool: { rig, draw, root = joint of the pelvis }, or nil: the keys stay as they are
	-- (crossbow, a bow without Handle and String, a body that is incomplete or not R15). Measured for every
	-- draw, because scales, avatar and grip may have changed since the last one.
	local function measureFit(character, tool, weaponType, writer)
		local data = RangedPoseData.get(weaponType)
		local rightHand, leftHand =
			character:FindFirstChild("RightHand"), character:FindFirstChild("LeftHand")
		local head = character:FindFirstChild("Head")
		local leftGrip = leftHand and leftHand:FindFirstChild("LeftGripAttachment")
		if not (data and data.draw.solve and rightHand and head and leftGrip) then
			return nil
		end
		local handle, rest = tool:FindFirstChild("Handle"), tool:FindFirstChild("String")
		if not (handle and rest) then
			return nil
		end
		-- The weld is what really holds the bow; without it (not made yet) the frames it will be made from.
		local rightGrip, toolGrip
		local weld = rightHand:FindFirstChild("RightGrip")
		if weld and weld:IsA("Weld") then
			rightGrip, toolGrip = weld.C0, weld.C1
		else
			local attachment = rightHand:FindFirstChild("RightGripAttachment")
			rightGrip, toolGrip = attachment and attachment.CFrame, tool.Grip
		end
		local joints = writer:resolve(fitRequests)
		if not (rightGrip and toolGrip and joints) then
			return nil
		end
		local bones = {}
		for key, joint in pairs(joints) do
			local c0, c1 = jointFrames(joint)
			bones[key] = { c0 = c0, c1 = c1 }
		end
		local rig = BowIK.rig({
			joints = bones,
			headSize = head.Size,
			leftGrip = leftGrip.CFrame,
			rightGrip = rightGrip,
			toolGrip = toolGrip,
			stringZ = handle.CFrame:ToObjectSpace(rest.CFrame).Position.Z,
			leftHand = leftHand.Size,
			rightHand = rightHand.Size,
		})
		return if rig then { rig = rig, draw = data.draw, root = joints.LowerTorso } else nil
	end

	-- The hold goes on with the draw and its blend. Every other state continues from the pose of the last frame.
	local function enterState(pose, state)
		local now = os.clock()
		if state ~= "holding" then
			pose.from = if next(pose.shown) then table.clone(pose.shown) else nil
			pose.shownAt = now
			if state == "releasing" and not pose.from then
				state = "idle" -- released before its first frame: nothing to recoil from
			end
		end
		pose.state = state
		pose.startedAt = now
		if state == "releasing" or state == "idle" then
			bowString.hide(pose.character) -- at once, not in the next frame
		end
	end

	local function poseEvent(character, event)
		local pose = poses[character]
		if pose then
			local state
			state, pose.pending = RangedPose.transition(pose.state, pose.pending, event)
			if state ~= pose.state then
				enterState(pose, state)
			end
		end
	end

	local function stopPose(character)
		local pose = poses[character]
		if pose then
			poses[character] = nil
			bowString.hide(character)
			pose.writer:removeLayer(pose.layer)
			if not pose.remote then
				closeReticle(0)
			end
		end
	end

	local function cameraDistance(character)
		local root = character:FindFirstChild("HumanoidRootPart")
		local camera = Workspace.CurrentCamera
		return if root and camera then (root.Position - camera.CFrame.Position).Magnitude else math.huge
	end

	local function poseFrame(character, pose, writing)
		if
			not livingHumanoid(character)
			or (pose.remote and not RangedPose.allowsRemote(0, cameraDistance(character)))
		then
			stopPose(character)
			return
		end
		local now = os.clock()
		local state = RangedPose.settle(pose.weaponType, pose.state, now - pose.startedAt, pose.drawTime)
		if state ~= pose.state then
			enterState(pose, state)
		end
		-- A draw seen late (network, streaming) starts in the middle, so it is blended in on its own clock.
		local result = RangedPose.evaluate(
			pose.weaponType,
			pose.state,
			now - pose.startedAt,
			pose.drawTime,
			pose.from,
			now - pose.shownAt
		)
		if pose.state == "idle" and #result.samples == 0 then
			stopPose(character)
			return
		end
		local fraction = RangedPose.drawFraction(pose.state, now - pose.startedAt, pose.drawTime)
		if not pose.remote then
			local camera = Workspace.CurrentCamera
			if camera then
				pose.pitch = BowIK.followPitch(pose.pitch, camera.CFrame.LookVector, now - pose.pitchedAt)
			end
			pose.pitchedAt = now
			closeReticle(fraction or 0)
		end
		if pose.fit and fraction then
			local pelvis = pose.writer:animated(pose.fit.root)
			BowIK.fit(pose.fit.rig, result, pose.fit.draw, fraction, pelvis, pose.pitch)
		end
		-- An arm that is not posed this frame (writing = false) holds no string.
		if
			writing
			and RangedPose.strung(
				pose.weaponType,
				pose.state,
				now - pose.startedAt,
				pose.drawTime,
				now - pose.shownAt
			)
		then
			local bare = not pose.remote and outOfAmmo(pose.ammo)
			bowString.show(character, pose.tool, pose.fit and pose.fit.rig.arrow, bare, pose.ammo)
		else
			bowString.hide(character)
		end
		pose.weight = result.weight
		table.clear(pose.samples)
		for _, sample in ipairs(result.samples) do
			pose.samples[sample.part] = sample
		end
	end

	-- What this player shoots with the item, by the rule of the server (RangedWeapon.ammoOf).
	local function ammoOf(owner, item)
		local attribute = item and RangedWeapon.AMMO_ATTRIBUTES[item.weaponType]
		return RangedWeapon.ammoOf(
			ItemData.Items,
			item,
			owner and attribute and owner:GetAttribute(attribute)
		)
	end

	-- Starts a confirmed draw that began `elapsed` seconds ago; returns the pose, or nil without pose data or joints.
	local function beginDraw(character, tool, item, elapsed, remote)
		local pose = poses[character]
		local weaponType = RangedPoseData.forRace(item.weaponType, character:GetAttribute(RACE_ATTRIBUTE))
		if not pose then
			local data = RangedPoseData.get(weaponType)
			if not data then
				return nil
			end
			local used = RangedPoseData.partsUsed(data)
			local requests = {}
			for _, part in ipairs(MovementPose.PARTS) do
				if table.find(used, part.key) then
					table.insert(
						requests,
						{ key = part.key, part = part.key, joint = part.joint, optional = part.key == "Head" }
					)
				end
			end
			local writer = CharacterJointWriter.forCharacter(character)
			local joints = writer:resolve(requests)
			if not joints then
				return nil
			end
			local now = os.clock()
			local new = {
				character = character,
				writer = writer,
				weaponType = weaponType,
				remote = remote,
				state = "idle",
				pending = false,
				startedAt = now,
				shownAt = now, -- when the blend into the present state began on this client
				drawTime = item.weaponDrawTime,
				pitch = 0, -- degrees, from level into the aim of the camera; stays 0 for other players
				pitchedAt = now,
				from = nil,
				weight = 0,
				samples = {}, -- [part] = sample of this frame
				shown = {}, -- [part] = pose this layer gave last
			}
			new.layer = writer:addLayer({
				order = LAYER_ORDER,
				joints = joints,
				step = function(writing)
					poseFrame(character, new, writing)
				end,
				skip = function(part)
					return new.samples[part] == nil
				end,
				apply = function(part, below)
					local under = PoseSample.fromComponents(below:GetComponents())
					local shown = RangedPose.resolve(new.samples[part], new.weight, under)
					new.shown[part] = shown
					return toCFrame(shown)
				end,
			})
			if not new.layer then
				return nil
			end
			pose = new
			poses[character] = pose
		end
		pose.tool, pose.weaponType, pose.drawTime = tool, weaponType, item.weaponDrawTime
		pose.ammo = ammoOf(Players:GetPlayerFromCharacter(character), item)
		pose.fit = measureFit(character, tool, weaponType, pose.writer)
		-- The pose starts a draw only for an answer to a press; the server's confirmation stands for both.
		poseEvent(character, "press")
		poseEvent(character, "ack")
		pose.startedAt -= elapsed
		return pose
	end

	-- ========================= Reticle and camera =========================

	local reticle = Instance.new("ScreenGui")
	reticle.Name = "EldoriaBowReticle"
	reticle.ResetOnSpawn = false
	reticle.IgnoreGuiInset = true -- the aim ray uses the viewport centre
	reticle.DisplayOrder = 4
	reticle.Enabled = false
	local marks = {}
	for _, spec in ipairs({ { 0, 0, 2, 2 }, { -1, 0, 8, 1 }, { 1, 0, 8, 1 }, { 0, -1, 1, 8 }, { 0, 1, 1, 8 } }) do
		local mark = Instance.new("Frame")
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Size = UDim2.fromOffset(spec[3], spec[4])
		mark.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		mark.BackgroundTransparency = RETICLE_CLEAR
		mark.BorderSizePixel = 0
		mark.Parent = reticle
		table.insert(marks, { frame = mark, x = spec[1], y = spec[2] })
	end
	local spread = nil
	-- The lines close in on the dot with the draw (0 = at rest, 1 = full draw).
	function closeReticle(fraction)
		local now = math.round(RETICLE_OPEN + (RETICLE_CLOSED - RETICLE_OPEN) * fraction)
		if now ~= spread then
			spread = now
			for _, mark in ipairs(marks) do
				mark.frame.Position = UDim2.new(0.5, mark.x * now, 0.5, mark.y * now)
			end
		end
	end
	closeReticle(0)
	reticle.Parent = player:WaitForChild("PlayerGui")

	-- ========================= Own bow =========================

	local intent = BowIntent.new()
	local current = { character = nil, humanoid = nil, tool = nil, item = nil }
	local characterConnections = {}
	local cooldownUntil = 0
	local arrows = BowArrowView.start()
	local drawSentAt = 0 -- when BowDraw was sent; the server counts the draw from its arrival, not from the answer
	local shotAmmo = nil -- ammo id of the last release
	local soundOwed = false -- the last release was silent (empty quiver or local cooldown): "fired" plays its sound
	local predicted = nil -- own arrow in flight that waits for its BowShot
	local watch = nil -- connected only while the button is held or a request is open
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	-- Starts with "fired", so it ends up to a round trip after the server's: a release in it may still be accepted.
	local function cooling()
		return os.clock() < cooldownUntil
	end

	local function refreshReticle()
		reticle.Enabled = current.tool ~= nil
		local dim = intent.phase ~= "idle" or cooling()
		for _, mark in ipairs(marks) do
			mark.frame.BackgroundTransparency = if dim then RETICLE_DIM else RETICLE_CLEAR
		end
	end

	local function eligible()
		local character, tool = current.character, current.tool
		if not tool or tool.Parent ~= character or not livingHumanoid(character) then
			return false
		end
		local lockUntil = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
		if
			character:GetAttribute(BLOCKING_ATTRIBUTE) == true
			or (type(lockUntil) == "number" and Workspace:GetServerTimeNow() < lockUntil)
		then
			return false -- mirror of the server's attack gate
		end
		return EldoriaInput.aimReady()
	end

	-- World point under the screen centre, or nil when it cannot be computed (the server then ends the draw for free).
	local function aimPoint()
		local camera = Workspace.CurrentCamera
		local root = current.character and current.character:FindFirstChild("HumanoidRootPart")
		if not camera or not root then
			return nil
		end
		local size = camera.ViewportSize
		local ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
		local from, span = BowAim.cast(
			ray.Origin,
			ray.Direction,
			root.Position,
			current.item and current.item.weaponMaxRange
		)
		if not from then
			return nil
		end
		local hit = Workspace:Raycast(from, span, rayParams)
		return BowAim.point(from, span, hit and hit.Position)
	end

	local function dropPrediction()
		ShotLead.drop()
		arrows.clear(predicted)
		predicted = nil
		soundOwed = false
	end

	-- Where the arrow leaves the bow: from the string, else (short draw) from over the grip. nil without a bow model.
	local function nockFrame(character, tool)
		local frame = bowString.nocked(character)
		local handle = tool:FindFirstChild("Handle")
		if frame or not handle then
			return frame
		end
		local fit = poses[character] and poses[character].fit
		return handle.CFrame * CFrame.new(0, fit and fit.rig.arrow or 0, 0)
	end

	-- The own arrow leaves at once; the server's path replaces its flight later. Call it before the pose hides the arrow.
	-- empty: no arrow is shown, but the release still counts as the own shot.
	local function predictShot(aim, empty)
		dropPrediction()
		local character, tool, item = current.character, current.tool, current.item
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (aim and root and tool) then
			return
		end
		local from = if not empty
				and item.weaponType == "bow"
				and not cooling()
			then nockFrame(character, tool)
			else nil
		if from then
			local ammoId = ammoOf(player, item)
			local ammo = ItemData.Get(ammoId)
			local hit = Workspace:Raycast(from.Position, aim - from.Position, rayParams)
			predicted = arrows.predict(
				from,
				if hit then hit.Position else aim,
				ShotPath.launchSpeed(
					item.weaponProjectileSpeed,
					ammo and ammo.ammoSpeed,
					os.clock() - drawSentAt,
					item.weaponDrawTime
				),
				ShotLead.SECONDS,
				ammoId
			)
		end
		ShotLead.released(root.Position + Vector3.new(0, 1.5, 0), predicted ~= nil) -- the origin of the server
	end

	local function run(command)
		if command == "draw" then
			drawSentAt = os.clock()
			drawRemote:FireServer()
			local ammoId = ammoOf(player, current.item)
			if outOfAmmo(ammoId) then
				BowAmmo.warnEmpty(ammoId)
			end
		elseif command == "fire" then
			local aim = aimPoint()
			releaseRemote:FireServer(aim)
			shotAmmo = ammoOf(player, current.item)
			local empty = outOfAmmo(shotAmmo)
			predictShot(aim, empty)
			soundOwed = empty or cooling()
			if not soundOwed then
				SoundHub.play("bowRelease")
			end
			poseEvent(current.character, "release")
		elseif command == "abort" then
			releaseRemote:FireServer()
			poseEvent(current.character, "cancel")
		elseif command == "begin" then
			beginDraw(current.character, current.tool, current.item, 0, false)
		end
		refreshReticle()
	end

	local function cancel()
		local command = BowIntent.cancel(intent, os.clock())
		if current.character then
			poseEvent(current.character, "cancel") -- also the recoil of a shot just sent
		end
		run(command)
	end

	local function startWatch()
		if watch then
			return
		end
		watch = RunService.Heartbeat:Connect(function()
			if intent.held and not eligible() then
				cancel()
				EldoriaInput.interrupt("bowDraw")
			end
			local before = intent.phase
			BowIntent.tick(intent, os.clock())
			if intent.phase ~= before then
				soundOwed = false -- given up without an answer
				refreshReticle()
			end
			if intent.phase == "idle" and not intent.held then
				watch:Disconnect()
				watch = nil
			end
		end)
	end

	-- Follows the held Tool and the life of the character; any change ends the draw of the old Tool.
	local function refreshTool()
		local character = current.character
		local humanoid = livingHumanoid(character)
		if humanoid and humanoid ~= current.humanoid then
			current.humanoid = humanoid
			table.insert(characterConnections, humanoid.Died:Connect(refreshTool))
		end
		local tool, item
		if humanoid then
			tool, item = rangedTool(character)
		end
		if tool == current.tool then
			return
		end
		cancel()
		current.tool, current.item = tool, item
		if current.humanoid then
			current.humanoid.CameraOffset = if tool then CAMERA_OFFSET else Vector3.zero
		end
		refreshReticle()
	end

	local function onOwnCharacter(character)
		local old = current.character
		if old == character then
			return
		end
		for _, connection in ipairs(characterConnections) do
			connection:Disconnect()
		end
		table.clear(characterConnections)
		cancel()
		dropPrediction()
		if old then
			stopPose(old)
			bowString.forget(old) -- never the arrow of another player
		end
		if current.humanoid then
			current.humanoid.CameraOffset = Vector3.zero
		end
		current.character, current.humanoid, current.tool, current.item = character, nil, nil, nil
		if character then
			rayParams.FilterDescendantsInstances = { character }
			table.insert(characterConnections, character.ChildAdded:Connect(refreshTool))
			table.insert(characterConnections, character.ChildRemoved:Connect(refreshTool))
			refreshTool()
		end
		refreshReticle()
	end

	local function press()
		if not current.tool or UserInputService:GetFocusedTextBox() then
			return
		end
		run(BowIntent.press(intent, eligible(), os.clock()))
		if intent.held then
			startWatch()
		end
	end
	local function lift()
		run(BowIntent.lift(intent, eligible(), os.clock(), cooling()))
	end

	-- The mouse button is not an input action: its clicks on the UI must be told apart (gameProcessed).
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not gameProcessed then
			press()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			lift()
		end
	end)
	EldoriaInput.on("bowDraw", function()
		press()
		if not intent.held then
			EldoriaInput.interrupt("bowDraw") -- refused: the latch of the touch button must not stay on
		end
	end, function(interrupted)
		if interrupted then
			cancel() -- a menu or panel took the button: no shot
		else
			lift()
		end
	end)
	UserInputService.WindowFocusReleased:Connect(cancel)
	UserInputService.TextBoxFocused:Connect(cancel)

	stateRemote.OnClientEvent:Connect(function(message)
		local state = type(message) == "table" and message.state
		if state == "cancelled" and message.reason == "ammo" and shotAmmo then
			outOfAmmo(shotAmmo) -- drops zeros of an older sync first
			ammoZeros[shotAmmo] = true
			BowAmmo.warnEmpty(shotAmmo)
		end
		run(BowIntent.answer(intent, state, eligible(), os.clock()))
		if intent.phase ~= "idle" then
			startWatch()
		end
		-- One rule for the touch latch: it stays on exactly while the intent still holds a draw. A "rejected" during
		-- an open draw keeps it; once the request is over (or the draw can no longer be kept) the latch is ended.
		if EldoriaInput.isHeld("bowDraw") and (not intent.held or intent.phase == "idle") then
			EldoriaInput.interrupt("bowDraw")
		end
		if state == "cancelled" or state == "rejected" then
			dropPrediction()
		end
		if state == "cancelled" then
			poseEvent(current.character, "cancel")
		elseif state == "fired" then
			ShotLead.accepted()
			if soundOwed then
				soundOwed = false
				SoundHub.play("bowRelease")
			end
			poseEvent(current.character, "release") -- already released unless the draw was still shown
			local cooldown = current.item and current.item.weaponCooldown or 0
			cooldownUntil = os.clock() + cooldown
			refreshReticle()
			task.delay(cooldown, refreshReticle)
		end
	end)

	shotRemote.OnClientEvent:Connect(function(payload)
		local shot = ShotPath.validate(payload)
		if not shot then
			return
		end
		local lead, own = ShotLead.of(shot.path, shot.speed)
		if own then
			arrows.show(payload, lead, nil, predicted)
			predicted = nil
		else
			arrows.show(payload, 0, bowString.takeNearest(shot.path[1], NOCKED_REACH, current.character))
		end
	end)

	player.CharacterAdded:Connect(onOwnCharacter)
	player.CharacterRemoving:Connect(function(character)
		if character == current.character then
			onOwnCharacter(nil)
		end
	end)
	onOwnCharacter(player.Character)

	-- ========================= Other players =========================

	local others = {} -- [player] = { own = connections, character = connections, model = character }

	local function updateRemote(character)
		local drawStart = character:GetAttribute(DRAW_ATTRIBUTE)
		local pose = poses[character]
		local tool, item = rangedTool(character)
		if pose and pose.drawStart ~= drawStart then
			poseEvent(character, if item then "release" else "cancel")
		end
		if
			type(drawStart) ~= "number"
			or (pose and pose.drawStart == drawStart)
			or not item
			or not livingHumanoid(character)
		then
			return
		end
		local active = 0
		for other, running in pairs(poses) do
			if running.remote and other ~= character then
				active += 1
			end
		end
		if RangedPose.allowsRemote(active, cameraDistance(character)) then
			local elapsed = math.max(0, Workspace:GetServerTimeNow() - drawStart)
			pose = beginDraw(character, tool, item, elapsed, true)
			if pose then
				pose.drawStart = drawStart
			end
		end
	end

	local function disconnectAll(connections)
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		table.clear(connections)
	end

	local function dropOther(entry)
		disconnectAll(entry.character)
		if entry.model then
			stopPose(entry.model)
			entry.model = nil
		end
	end

	local function onOtherCharacter(entry, character)
		dropOther(entry)
		entry.model = character
		local function update()
			if character.Parent == nil then
				stopPose(character) -- streamed out or removed
			else
				updateRemote(character)
			end
		end
		entry.character = {
			character:GetAttributeChangedSignal(DRAW_ATTRIBUTE):Connect(update),
			character.AncestryChanged:Connect(update),
		}
		update()
	end

	local function onPlayer(other)
		if other == player or others[other] then
			return
		end
		local entry = { own = {}, character = {}, model = nil }
		others[other] = entry
		entry.own = {
			other.CharacterAdded:Connect(function(character)
				onOtherCharacter(entry, character)
			end),
			other.CharacterRemoving:Connect(function()
				dropOther(entry)
			end),
		}
		if other.Character then
			onOtherCharacter(entry, other.Character)
		end
	end

	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(other)
		local entry = others[other]
		if entry then
			others[other] = nil
			disconnectAll(entry.own)
			dropOther(entry)
		end
	end)
	for _, other in ipairs(Players:GetPlayers()) do
		onPlayer(other)
	end
end

-- ========================= Ammunition and waiting for the remotes (never yields) =========================

local function watchFolder(folder)
	local connection = nil
	local started = false
	local function check()
		local draw = folder:FindFirstChild("BowDraw")
		local release = folder:FindFirstChild("BowRelease")
		local state = folder:FindFirstChild("BowState")
		local shot = folder:FindFirstChild("BowShot")
		if draw and release and state and shot and not started then
			started = true
			if connection then
				connection:Disconnect()
			end
			start(draw, release, state, shot)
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
