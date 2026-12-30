--[[
	Eldoria - weapon-drawn guard stance and swing character per race (client presentation only, every player's character).
	Transforms do not replicate, so each client poses all characters itself from the replicated held Tool and the
	character attribute RaceId (missing or unknown = Human). Nothing is sent and no gameplay value is changed: hit timing,
	range, cooldown and combo stay with SurvivorCore Combat and MeleeAnimations.

	Layers on the character's one CharacterJointWriter while a weapon is held:
	- guard (RaceGuard.ORDER 40): torso, head and arms from RaceGuard. MeleeAnimator starts and ends a swing in it
	  (writer:guard()). Crouch, swing, cast, block and roll lie above and win. With a bow or crossbow it is the ready
	  stance (RaceGuard.bow); the draw of EldoriaBow lies above, starts from it and returns to it.
	- character (105): the race lean of RaceMotion.swingOffset over the running melee swing, UpperTorso only.
	- shield (120): the left arm of RaceGuard.shield while a shield is worn (ShieldWatch) and the weapon is one-handed. It
	  lies over the swing, so the shield is held through the whole combo, and does not swing with the run cycle either.
	  A weapon without it gets the arm at once: its pose moves into the guard layer (foldShield), under swing and draw.
	EldoriaMovementPose takes the combat legs of the race from here (writer:stance()) and solves them with the crouch.
	The guard fades out while EldoriaSneaking is set and on unequip; death drops it (the writer keeps the last pose). While
	running, a free left arm mostly follows the run cycle. Beyond SwingObserver.MAX_DISTANCE nothing is written.
	- haft hand (HaftHand.ORDER 125): with a two-handed axe, hammer or sword the left arm is solved to the haft from the
	  finished right arm of this frame (writer:composed), in the guard and in every swing. It has its own eased weight
	  (haftStep, once per frame) and crossfades from the arm it showed last when the solution changes; on unequip, a swap
	  to a one-handed weapon or a harvest or spear throw clip (writer tags) it fades out holding that arm. Lies under the
	  block (150).
	Events choose the stance (Tool, RaceId, EldoriaSneaking); the layer step only blends and removes itself when faded.
	Non-R15 bodies are skipped. Lune-tested with fakes, not run in Studio. See docs/MELEE-ANIMATION.md (Race guard).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local MeleePoseDriver = require(Eldoria:WaitForChild("MeleePoseDriver"))
local HaftHand = require(Eldoria:WaitForChild("HaftHand"))
local MovementPose = require(Eldoria:WaitForChild("MovementPose"))
local RaceGuard = require(Eldoria:WaitForChild("RaceGuard"))
local RaceMotion = require(Eldoria:WaitForChild("RaceMotion"))
local SwingObserver = require(Eldoria:WaitForChild("SwingObserver"))
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
local shieldModule = script.Parent:WaitForChild("ShieldWatch", 10)
if not (writerModule and shieldModule) then
	warn("[Eldoria] CharacterJointWriter or ShieldWatch not found; race guard stances disabled")
	return
end
local CharacterJointWriter = require(writerModule)
local ShieldWatch = require(shieldModule)

local RACE_ATTRIBUTE = "RaceId"
local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local ITEM_ATTRIBUTE = "_ItemId"
local GRIP_TURN_ATTRIBUTE = "EldoriaGripTurn" -- of the Tool: extra grip pitch of the race, degrees (RaceToolGrip)
local WEIGHT_TIME = 0.09 -- smoothing time constants, seconds
local MOVE_TIME = 0.12
local FOLD_TIME = 0.15 -- the whole way of the left arm from the shield pose to the next weapon, seconds (a fixed duration)
local HAFT_YIELD_TIME = 0.1 -- the haft hand fades out and back in this fast around a harvest or spear throw clip
local RETRY_DELAY = 0.25
local SHIELD_ARM = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }

local SHIELD_ARM_PARTS = {}
for _, key in ipairs(SHIELD_ARM) do
	SHIELD_ARM_PARTS[key] = true
end
local GUARDED = {} -- [part name] = true
local requests = {}
for _, part in ipairs(RaceGuard.PARTS) do
	GUARDED[part.key] = true
	table.insert(requests, { key = part.key, part = part.key, joint = part.joint, optional = part.optional })
end

local sessions = {} -- [player] = session of the current character
local playerConnections = {} -- [player] = { RBXScriptConnection }

-- ========================= Body and stance =========================

local function livingRoot(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	return if character.Parent and humanoid and humanoid.Health > 0 then root else nil
end

-- False once a joint was replaced (ApplyDescriptionResetAsync) or streamed out.
local function intact(character, joints)
	for _, joint in pairs(joints) do
		if not joint:IsDescendantOf(character) then
			return false
		end
	end
	return true
end

local function jointTargets(poses)
	local targets = {}
	for key, pose in pairs(poses) do
		targets[key] = MovementPose.limb(pose)
	end
	return targets
end

-- { targets = { [part] = CFrame }, race, free, legs, shield } of the held weapon, or nil: no guard (no weapon with one,
-- sneaking). shield: targets of the shield arm, nil without a shield, with a two-handed weapon and with a bow.
local function stanceOf(character, shielded)
	local tool = character:FindFirstChildOfClass("Tool")
	local itemId = tool and tool:GetAttribute(ITEM_ATTRIBUTE)
	if not itemId or character:GetAttribute(SNEAK_ATTRIBUTE) == true then
		return nil
	end
	local race = character:GetAttribute(RACE_ATTRIBUTE)
	local item = ItemData.Get(itemId)
	-- SwingObserver gives nil for ranged weapons (they never swing), so a bow goes by the type of its item.
	local bow = if item then RaceGuard.bow(race, item.weaponType) else nil
	local weaponType = if bow then item.weaponType else SwingObserver.weaponType(itemId, item)
	local guard = bow or RaceGuard.get(race, weaponType)
	if not guard then
		return nil
	end
	local arm = if shielded then RaceGuard.shield(race, weaponType) else nil
	local targets = jointTargets(guard)
	local gripTurn = tool:GetAttribute(GRIP_TURN_ATTRIBUTE)
	if gripTurn and targets.RightHand then
		targets.RightHand *= CFrame.Angles(math.rad(gripTurn), 0, 0) -- the blade stays where the guard was made for
	end
	return {
		haft = if HaftHand.applies(weaponType) then weaponType else nil, -- two-handed: the left hand follows the haft
		targets = targets,
		shield = if arm then jointTargets(arm) else nil,
		race = race,
		free = if RaceGuard.TWO_HANDED[weaponType] then 0 else RaceGuard.BOWS[weaponType] or 1,
		legs = RaceGuard.legs(race, weaponType),
	}
end

local function visible(session, root)
	if session.player == Players.LocalPlayer then
		return true
	end
	local camera = Workspace.CurrentCamera
	return camera ~= nil and SwingObserver.inRange((root.Position - camera.CFrame.Position).Magnitude)
end

-- ========================= Guard =========================

local refresh

local function stopGuard(session)
	local guard = session.guard
	session.guard = nil
	if guard then
		guard.writer:removeLayer(guard.haftLayer)
		guard.writer:removeLayer(guard.shieldLayer)
		guard.writer:removeLayer(guard.character)
		guard.writer:removeLayer(guard.layer)
	end
end

local function stopRetry(session)
	if session.retryConnection then
		session.retryConnection:Disconnect()
		session.retryConnection = nil
	end
	if session.retryTask then
		task.cancel(session.retryTask)
		session.retryTask = nil
	end
end

-- The body is incomplete while a weapon is held: try again after new descendants arrived (debounced, no polling).
local function awaitBody(session)
	if session.retryConnection then
		return
	end
	session.retryConnection = session.character.DescendantAdded:Connect(function()
		if session.retryTask then
			return
		end
		session.retryTask = task.delay(RETRY_DELAY, function()
			session.retryTask = nil
			refresh(session)
		end)
	end)
end

-- Value of the guard for a part, blending from the former stance after a change of race or weapon.
local function targetOf(guard, key)
	local target = guard.stance.targets[key]
	if not guard.former then
		return target
	end
	local mix = guard.mix
	if guard.fold and SHIELD_ARM_PARTS[key] then
		mix = guard.fold * guard.fold * (3 - 2 * guard.fold)
	end
	return guard.former[key]:Lerp(target, mix)
end

-- The same for the shield arm. It keeps its last value while it fades out.
local function shieldOf(guard, key)
	local target = guard.shield[key]
	return if guard.formerShield then guard.formerShield[key]:Lerp(target, guard.mix) else target
end

-- The shield layer lies over the draw and the left-hand keys of a swing, so it must not fade out over them. Moves the
-- shown shield arm into `former` of the guard layer. free = 0 keeps its full weight there also while running; from there
-- it goes to the value of the new stance in FOLD_TIME (guard.fold, 0..1): its way is much longer than the one of the
-- weapon arm, so with the same smoothing it would trail behind the weapon. A half faded shield arm gives the matching share.
local function foldShield(guard, former)
	local open = 1 - guard.shieldWeight
	local held = 1 - open * (1 - RaceGuard.partWeight(SHIELD_ARM[1], 1, guard.moving, guard.free)) -- both layers
	for _, key in ipairs(SHIELD_ARM) do
		former[key] = former[key]:Lerp(shieldOf(guard, key), guard.shieldWeight / held)
	end
	guard.free *= open
	guard.shield, guard.formerShield, guard.shieldWeight = nil, nil, 0
	guard.fold = 0
end

-- The way back: a left arm that the guard layer holds (folded, or on a haft) goes on in the shield layer from its pose.
local function unfoldShield(guard, former, arm)
	guard.shield, guard.shieldWeight, guard.free = arm, 1 - guard.free, 1
	guard.formerShield, guard.fold = nil, nil
	if guard.shieldWeight > 0 then
		guard.formerShield = {}
		for _, key in ipairs(SHIELD_ARM) do
			guard.formerShield[key] = former[key]
		end
	end
end

local function guardFrame(session, guard)
	if session.guard ~= guard then
		return
	end
	local character = session.character
	local root = livingRoot(character)
	if not root then
		stopGuard(session)
		return
	end
	if not intact(character, guard.joints) then
		stopGuard(session)
		refresh(session, guard.weight, { weight = guard.haftWeight, shown = guard.haftShown }) -- the haft hand fades on
		return
	end
	local now = os.clock()
	local dt = now - guard.clock
	guard.clock = now
	guard.weight = MovementPose.approach(guard.weight, if session.stance then 1 else 0, dt, WEIGHT_TIME)
	if not session.stance and guard.weight <= 0 and guard.haftWeight <= 0 then
		stopGuard(session)
		return
	end
	guard.visible = visible(session, root)
	if not guard.visible then
		return
	end
	local velocity = root.AssemblyLinearVelocity
	local move = MovementPose.remoteMove(velocity.X, velocity.Z)
	local moving = move.x ~= 0 or move.z ~= 0
	guard.moving = MovementPose.approach(guard.moving, if moving then 1 else 0, dt, MOVE_TIME)
	-- Without a stance the shown pose is held while it fades: the next weapon may take over from it.
	if session.stance then
		guard.free = MovementPose.approach(guard.free, guard.stance.free, dt, WEIGHT_TIME)
	end
	guard.shieldWeight = MovementPose.approach(
		guard.shieldWeight,
		if guard.shield and guard.stance.shield then 1 else 0,
		dt,
		WEIGHT_TIME
	)
	if guard.former and session.stance then
		guard.mix = MovementPose.approach(guard.mix, 1, dt, WEIGHT_TIME)
		guard.fold = guard.fold and math.min(guard.fold + math.max(dt, 0) / FOLD_TIME, 1)
		if guard.mix >= 1 and (guard.fold or 1) >= 1 then
			guard.former, guard.formerShield, guard.fold = nil, nil, nil
		end
	end
end

-- Steps after the melee layer (100), so the swing's elapsed time is the one of this frame.
local function characterFrame(guard)
	guard.lean = nil
	local swing = guard.writer:swing()
	if not guard.visible or not swing or not swing.markers or swing.ownsBody then
		return -- a clip that owns the body has its own lean
	end
	local side = MeleePoseDriver.swingSide(swing.weaponType, swing.stepIndex, swing.variant)
	local lean, twist = RaceMotion.swingOffset(guard.stance.race, swing.markers, swing.elapsed, side)
	if lean ~= 0 or twist ~= 0 then
		local weight = guard.weight * (swing.fade or 1) -- fade: a cancelled directional swing
		guard.lean = CFrame.fromEulerAnglesYXZ(-math.rad(lean * weight), math.rad(twist * weight), 0)
	end
end

-- Joint frames in the parent and in the driven part.
local function jointFrames(joint)
	if joint:IsA("Motor6D") then
		return joint.C0, joint.C1
	elseif joint.Attachment0 and joint.Attachment1 then
		return joint.Attachment0.CFrame, joint.Attachment1.CFrame
	end
	return nil, nil
end

-- HaftHand.rig of this body and Tool (re-measured when the Tool or its grip changes), or nil: the left arm keeps the guard.
local function measureHaft(guard)
	local character, tool = guard.character_, guard.tool
	local rightHand, leftHand = character:FindFirstChild("RightHand"), character:FindFirstChild("LeftHand")
	local leftGrip = leftHand and leftHand:FindFirstChild("LeftGripAttachment")
	if not (tool and rightHand and leftGrip) then
		return nil
	end
	local weld = rightHand:FindFirstChild("RightGrip")
	local rightGrip, toolGrip
	if weld and weld:IsA("Weld") then
		rightGrip, toolGrip = weld.C0, weld.C1
	else
		local attachment = rightHand:FindFirstChild("RightGripAttachment")
		rightGrip, toolGrip = attachment and attachment.CFrame, tool.Grip
	end
	if not (rightGrip and toolGrip) then
		return nil
	end
	local key = { tool, rightGrip, toolGrip, leftGrip.CFrame }
	-- (the key holds the Tool only while it is held: refresh clears it on unequip)
	local known = guard.haftKey
	if known and known[1] == key[1] and known[2] == key[2] and known[3] == key[3] and known[4] == key[4] then
		return guard.haftRig or nil
	end
	local bones = {}
	for part, joint in pairs(guard.joints) do
		local c0, c1 = jointFrames(joint)
		if c0 and c1 then
			bones[part] = { c0 = c0, c1 = c1 }
		end
	end
	local head = character:FindFirstChild("Head")
	guard.haftKey = key
	guard.haftRig = HaftHand.rig({
		joints = bones,
		headSize = if head then head.Size else Vector3.one,
		leftGrip = leftGrip.CFrame,
		rightGrip = rightGrip,
		toolGrip = toolGrip,
		stringZ = 0,
		leftHand = leftHand.Size,
		rightHand = rightHand.Size,
	}) or false
	return guard.haftRig or nil
end

-- Forgets what the haft hand showed (only CFrames and numbers are kept in the guard, never a Tool).
local function resetHaft(guard)
	guard.haftShown, guard.haftFrom, guard.haftMix = nil, nil, 1
	guard.haftRigNow, guard.haftTypeNow, guard.haftLiveRig, guard.haftLiveType, guard.haftAt =
		nil, nil, nil, nil, nil
end

-- Once per frame, before the joints: the weight of the haft hand layer (own, eased) and whether the live solution exists.
-- It exists while a two-handed weapon is held, its body is measured and no harvest or throw clip runs.
local function haftStep(session, guard)
	guard.haft = nil
	local now = os.clock()
	local dt = math.max(now - guard.haftClock, 0)
	guard.haftClock = now
	if not guard.visible then
		guard.haftAt = nil -- the grip starts again where the nominal one is when it is seen again
		guard.haftRigNow, guard.haftTypeNow = nil, nil
		if not session.stance then
			guard.haftWeight = 0
			resetHaft(guard)
		end
		return
	end
	local writer = guard.writer
	local yielding = writer:tagged("harvest") or writer:tagged("throw")
	local weaponType = if session.stance and not yielding then guard.stance.haft else nil
	local rig = weaponType and measureHaft(guard) or nil
	guard.haftRigNow, guard.haftTypeNow = rig, if rig then weaponType else nil
	if yielding then
		guard.haftQuick = true
	end
	guard.haftWeight = MovementPose.approach(
		guard.haftWeight,
		if rig then 1 else 0,
		dt,
		if guard.haftQuick then HAFT_YIELD_TIME else WEIGHT_TIME
	)
	if not yielding and (guard.haftWeight >= 1 or guard.haftWeight <= 0) then
		guard.haftQuick = false
	end
	guard.haftDt = dt
	if guard.haftWeight <= 0 then
		resetHaft(guard)
		return
	end
	if guard.haftFrom then
		guard.haftMix = MovementPose.approach(guard.haftMix, 1, dt, WEIGHT_TIME)
		if guard.haftMix >= 1 then
			guard.haftFrom = nil
		end
	end
end

-- The left arm the haft hand shows this frame ({ [part] = CFrame }) or nil; once per frame (the step clears it). The live
-- solution when there is one; where it changes (other weapon, re-measured body, a new guard after replaced joints, back after
-- a harvest) it crossfades from the arm shown the frame before; with none it holds that arm while the weight fades out.
local function haftPose(guard)
	if guard.haft ~= nil then
		return guard.haft or nil
	end
	guard.haft = false
	local rig, weaponType = guard.haftRigNow, guard.haftTypeNow
	local live = nil
	if rig and weaponType then
		if guard.haftLiveRig ~= rig or guard.haftLiveType ~= weaponType then
			guard.haftLiveRig, guard.haftLiveType, guard.haftAt = rig, weaponType, nil
			if guard.haftShown then
				guard.haftFrom, guard.haftMix = guard.haftShown, 0
			end
		end
		local joints, writer = guard.joints, guard.writer
		live = HaftHand.solve(rig, weaponType, {
			RightUpperArm = writer:composed(joints.RightUpperArm),
			RightLowerArm = writer:composed(joints.RightLowerArm),
			RightHand = writer:composed(joints.RightHand),
		}, guard.haftAt, guard.haftDt)
		guard.haftAt = if live then live.at else nil
	else
		guard.haftLiveRig, guard.haftLiveType, guard.haftAt = nil, nil, nil
	end
	local shown = guard.haftShown
	if live then
		shown = {}
		for _, key in ipairs(SHIELD_ARM) do
			local value = live[key]
			if guard.haftFrom then
				value = guard.haftFrom[key]:Lerp(value, guard.haftMix)
			end
			shown[key] = value
		end
		guard.haftShown = shown
	end
	guard.haft = shown or false
	return shown
end

local function startGuard(session, weight, carry)
	local character = session.character
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		stopRetry(session)
		return
	end
	local root = livingRoot(character)
	local writer = CharacterJointWriter.forCharacter(character)
	local joints = root and writer:resolve(requests)
	if not joints then
		awaitBody(session)
		return
	end
	stopRetry(session)
	local guard = {
		writer = writer,
		joints = joints,
		stance = session.stance,
		tool = character:FindFirstChildOfClass("Tool"),
		character_ = character,
		haft = nil, -- this frame's shown haft arm (haftPose)
		haftWeight = if carry and carry.weight then carry.weight else 0, -- own eased weight of the haft hand layer
		haftShown = if carry then carry.shown else nil, -- last shown { LeftUpperArm, LeftLowerArm, LeftHand } (CFrames only)
		haftMix = 1,
		haftClock = os.clock(),
		former = nil,
		mix = 1,
		weight = weight,
		moving = 0,
		free = session.stance.free,
		visible = visible(session, root),
		clock = os.clock(),
		lean = nil,
		shield = session.stance.shield,
		formerShield = nil,
		fold = nil, -- 0..1 while the left arm leaves the shield pose (foldShield)
		shieldWeight = if session.stance.shield then 1 else 0, -- of the guard's own weight
	}
	session.guard = guard
	guard.layer = writer:addLayer({
		order = RaceGuard.ORDER,
		joints = joints,
		guard = function()
			return if guard.visible then GUARDED else nil
		end,
		stance = function()
			return if guard.visible and session.stance then session.stance.legs else nil
		end,
		step = function()
			guardFrame(session, guard)
		end,
		skip = function()
			return not guard.visible or guard.weight <= 0
		end,
		apply = function(key, below)
			local partWeight = RaceGuard.partWeight(key, guard.weight, guard.moving, guard.free)
			local target = targetOf(guard, key)
			if RaceGuard.isAdditive(key) then
				return CFrame.new():Lerp(target, partWeight) * below
			end
			return below:Lerp(target, partWeight)
		end,
	})
	guard.character = writer:addLayer({
		order = RaceGuard.CHARACTER_ORDER,
		joints = { UpperTorso = joints.UpperTorso },
		step = function()
			characterFrame(guard)
		end,
		skip = function()
			return guard.lean == nil
		end,
		apply = function(_, below)
			return below * guard.lean
		end,
	})
	guard.haftLayer = writer:addLayer({
		order = HaftHand.ORDER,
		joints = {
			LeftUpperArm = joints.LeftUpperArm,
			LeftLowerArm = joints.LeftLowerArm,
			LeftHand = joints.LeftHand,
		},
		step = function()
			haftStep(session, guard)
		end,
		skip = function()
			return not guard.visible or guard.haftWeight <= 0
		end,
		apply = function(key, below)
			local shown = haftPose(guard)
			if not shown then
				return below
			end
			return below:Lerp(shown[key], guard.haftWeight)
		end,
	})
	guard.shieldLayer = writer:addLayer({
		order = RaceGuard.SHIELD_ORDER,
		joints = {
			LeftUpperArm = joints.LeftUpperArm,
			LeftLowerArm = joints.LeftLowerArm,
			LeftHand = joints.LeftHand,
		},
		skip = function()
			return not guard.visible or guard.weight * guard.shieldWeight <= 0
		end,
		apply = function(key, below)
			local shown = below:Lerp(shieldOf(guard, key), guard.weight * guard.shieldWeight)
			local swing = guard.writer:swing()
			if swing and swing.ownsBody and swing.ownArm > 0 and swing.targets[key] then
				return shown:Lerp(swing.targets[key], swing.ownArm)
			end
			return shown
		end,
	})
end

-- Chooses the stance again after an event. A running guard blends to the new stance or fades out by itself.
function refresh(session, weight, carry)
	local character = session.character
	session.stance = if character.Parent then stanceOf(character, session.shield.equipped) else nil
	local guard, stance = session.guard, session.stance
	if not stance then
		stopRetry(session)
	end
	if not guard then
		if stance then
			startGuard(session, weight or 0, carry)
		end
		return
	end
	local tool = character:FindFirstChildOfClass("Tool")
	-- Over a running swing of the same weapon the shield arm fades in its own layer (sneaking, shield taken off).
	local swinging = tool ~= nil and tool == guard.tool and guard.writer:swing() ~= nil
	guard.tool = tool
	if tool == nil then
		guard.haftKey, guard.haftRig = nil, nil -- no Tool reference is kept after unequip
	end
	local shielded = guard.shield ~= nil and guard.shieldWeight > 0
	if not stance and (swinging or not shielded) then
		return
	end
	local former = {}
	for key in pairs(GUARDED) do
		former[key] = targetOf(guard, key)
	end
	-- Another change before the left arm has arrived: it starts again from the shown pose, as fast as before.
	guard.fold = if guard.fold and guard.fold < 1 then 0 else nil
	local arm = if stance then stance.shield else nil
	if shielded and (arm or swinging) then
		local shown = {}
		for key in pairs(guard.shield) do
			shown[key] = shieldOf(guard, key)
		end
		guard.formerShield, guard.shield = shown, arm or shown
	elseif shielded then
		foldShield(guard, former)
	elseif arm then
		unfoldShield(guard, former, arm)
	else
		guard.shield, guard.formerShield = nil, nil
	end
	guard.former, guard.mix = former, 0
	guard.stance = stance or guard.stance
end

-- ========================= Lifecycle =========================

-- Follows the grip turn of the held Tool: the server sets it when the race arrives after the Tool.
local function watchGrip(session)
	local tool = session.character:FindFirstChildOfClass("Tool")
	if session.gripTool == tool then
		return
	end
	if session.gripConnection then
		session.gripConnection:Disconnect()
	end
	session.gripTool = tool
	session.gripConnection = tool
		and tool:GetAttributeChangedSignal(GRIP_TURN_ATTRIBUTE):Connect(function()
			refresh(session)
		end)
end

local function endSession(player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end
	table.clear(session.connections)
	if session.gripConnection then
		session.gripConnection:Disconnect()
		session.gripConnection, session.gripTool = nil, nil
	end
	session.shield.disconnect()
	stopRetry(session)
	stopGuard(session)
end

local function onCharacter(player, character)
	local previous = sessions[player]
	if previous and previous.character == character then
		return
	end
	endSession(player)
	local session = { player = player, character = character, stance = nil, guard = nil }
	sessions[player] = session
	session.shield = ShieldWatch.watch(character, function()
		refresh(session)
	end)
	local function onTool(child)
		if child:IsA("Tool") then
			watchGrip(session)
			refresh(session)
		end
	end
	session.connections = {
		character:GetAttributeChangedSignal(RACE_ATTRIBUTE):Connect(function()
			refresh(session)
		end),
		character:GetAttributeChangedSignal(SNEAK_ATTRIBUTE):Connect(function()
			refresh(session)
		end),
		character.ChildAdded:Connect(onTool),
		character.ChildRemoved:Connect(onTool),
		-- Streaming can take the model out and bring the same one back; the session lives until the character changes.
		character.AncestryChanged:Connect(function()
			if character.Parent == nil then
				stopRetry(session)
				stopGuard(session)
			else
				refresh(session)
			end
		end),
	}
	watchGrip(session)
	refresh(session)
end

local function onPlayer(player)
	if playerConnections[player] then
		return
	end
	playerConnections[player] = {
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end),
		player.CharacterRemoving:Connect(function(character)
			local session = sessions[player]
			if session and session.character == character then
				endSession(player)
			end
		end),
	}
	if player.Character then
		onCharacter(player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(player)
	for _, connection in ipairs(playerConnections[player] or {}) do
		connection:Disconnect()
	end
	playerConnections[player] = nil
	endSession(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end
