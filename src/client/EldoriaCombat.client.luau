--[[
	Eldoria – SurvivorCore Layer 2 melee input (client presentation only).
	Always active: SurvivorCore Combat is the permanent melee path (no feature flags).
	The client only REQUESTS a swing: on Tool.Activated of an equipped Eldoria
	Tool (one that carries the server-set _ItemId attribute) it fires SurvivorCore's CombatSwing
	remote. The server (vendor systems/Combat.luau) validates the weapon, cooldown, range and line
	of sight and decides the hit. Hit feedback (flash, numbers, vignette, hitstop) lives in
EldoriaHitFeedback.client.luau.
	While the server refuses attacks (character attributes EldoriaActionLockUntil, server time: roll,
	recovery, guard break; EldoriaBlocking: shield up) and while the own spear throw runs (EldoriaThrowing, set only on this client by EldoriaSpearThrow) a click neither animates nor sends, and a buffered or pending swing is dropped.
	A throw starts the server's swing time, so its answer (CombatResult, source "throw") is recorded here like an own swing.
	Directional melee prototype (docs/DIRECTIONAL-MELEE.md): when the server created the MeleeIntent remote, a click with a
	one-handed sword sends MeleeIntent without arguments and never CombatSwing; without the remote nothing changes. The server
	counts the direction (right, left, overhead); the click shows the one predicted from its last published swing, corrected once when the server answers with another.
	While the server shows a combo of this player (EldoriaCombo, ComboRules; same prototype) a click neither animates nor sends, and its end is
	recorded like an own swing: the server starts the swing time there. The key of the combo is in EldoriaCombo.client.luau.
	Ranged tools (RangedWeapon.isRanged) are left to EldoriaBow.client.luau: no swing, no slash.
	Vendor client modules (CombatInput, ToolEquip) stay unmapped. Verified against the real SurvivorCore in a scratch place with placeholder animations; first run 405e866 plus patch, fresh re-run on the committed content 2026-12-20 (unpatched), see docs/MELEE-ANIMATION.md; the WaitForChild fallback branch and the race itself were not exercised.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

-- Created by the server (vendor shared/Remotes.luau); absent if the server port failed to start.
local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local swingRemote = remotes and remotes:WaitForChild("CombatSwing", 30)
local resultRemote = remotes and remotes:WaitForChild("CombatResult", 30)
if not swingRemote or not resultRemote then
	warn("[Eldoria] SurvivorCore combat remotes not found – melee input disabled.")
	return
end

local ComboRules = require(ReplicatedStorage.Eldoria.ComboRules)
local DirectionalMeleeRules = require(ReplicatedStorage.Eldoria.DirectionalMeleeRules)
local DirectionalSwing = require(ReplicatedStorage.Eldoria.DirectionalSwing)
local HitFeedback = require(ReplicatedStorage.Eldoria.HitFeedback)
local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local MeleeAnimations = require(ReplicatedStorage.Eldoria.MeleeAnimations)
local MeleeCombo = require(ReplicatedStorage.Eldoria.MeleeCombo)
local MeleePathReport = require(ReplicatedStorage.Eldoria.MeleePathReport)
local MeleePoseData = require(ReplicatedStorage.Eldoria.MeleePoseData)
local RangedWeapon = require(ReplicatedStorage.Eldoria.RangedWeapon)
local SpearThrow = require(ReplicatedStorage.Eldoria.SpearThrow)
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
-- The sibling ModuleScript may not exist yet when this script starts (load-order race seen in the
-- integration run: "MeleeAnimator is not a valid member of PlayerScripts"). Wait for it; without
-- it fall back to the pre-controller path (default slash, immediate send).
local MeleeAnimator = nil
local animatorModule = script.Parent:WaitForChild("MeleeAnimator", 10)
if animatorModule then
	MeleeAnimator = require(animatorModule)
else
	warn("[Eldoria] MeleeAnimator not found; melee animation controller disabled, using default slash")
end
-- The per-character joint writer (sibling ModuleScript, same race). Without it MeleeAnimator gets nil and
-- skips the procedural swing (soft fail: authored tracks or the default slash still work).
local CharacterJointWriter = nil
local writerModule = script.Parent:WaitForChild("CharacterJointWriter", 10)
if writerModule then
	CharacterJointWriter = require(writerModule)
else
	warn("[Eldoria] CharacterJointWriter not found; procedural melee swing disabled")
end

local player = Players.LocalPlayer
local wired = setmetatable({}, { __mode = "k" }) -- [tool] = true
local animators = setmetatable({}, { __mode = "k" }) -- [character] = MeleeAnimator
local pathState = setmetatable({}, { __mode = "k" }) -- [character] = last logged swing path category

-- Swing path log (docs/MELEE-ANIMATION.md): the fallbacks that bypass MeleeAnimator's own report. One line per
-- character, again only when the category changes. An animator that already reported this click is not repeated.
local function reportDefaultSlash(tool, weaponType, animator)
	if animator and animator.reported then
		return
	end
	local reason = if MeleeAnimator == nil then "no-animator-module" else "swing-false"
	local character = player.Character
	local category = MeleePathReport.category(reason)
	if character and MeleePathReport.shouldLog(pathState, character, category) then
		print(MeleePathReport.describe({
			category = category,
			weaponType = weaponType,
			poseRev = MeleePoseData.POSE_REV,
			visual = tool:GetAttribute("EldoriaVisualStatus"),
			gripPitch = MeleePathReport.gripPitch(tool.Grip),
		}))
	end
end

-- Swing animation: the default Animate script plays "toolslash" when a toolanim
-- StringValue appears on the Tool (client-local presentation only).
local function playDefaultSlash(tool)
	local anim = Instance.new("StringValue")
	anim.Name = "toolanim"
	anim.Value = "Slash"
	anim.Parent = tool
end

local function playSwingSound()
	SoundHub.play("swing")
end

local function fireSwing()
	swingRemote:FireServer()
	playSwingSound()
end

-- Mirror of the server's attack gate (the server decides; this only avoids a swing it would refuse).
local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir" -- the raised sword guard of the directional prototype
local THROWING_ATTRIBUTE = "EldoriaThrowing" -- client-local, the server never sees it
local function attackLocked(character)
	if not character then
		return false
	end
	local lockUntil = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
	return character:GetAttribute(BLOCKING_ATTRIBUTE) == true
		or character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE) ~= nil
		or character:GetAttribute(THROWING_ATTRIBUTE) == true
		or (type(lockUntil) == "number" and workspace:GetServerTimeNow() < lockUntil)
end

-- ===== Directional melee (prototype) =====

-- The MeleeIntent remote when `item` swings through it. Asked at every use, never waited for: it exists only while the
-- server runs the prototype.
local function intentRemoteFor(item)
	return if DirectionalMeleeRules.isOneHandedSword(item) then remotes:FindFirstChild("MeleeIntent") else nil
end

-- Whether an attack may start at all: the window has the focus, the character lives and nothing is open. With the mouse
-- also the cursor lock. Looked at once per frame, so the click that brings the focus or the lock back does not attack.
local gateStarted = false
local focused = true
local gateOpen = false -- as of the last frame

local function updateGate()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	gateOpen = focused
		and humanoid ~= nil
		and humanoid.Health > 0
		and (EldoriaInput.mode() ~= "mouse" or EldoriaInput.aimReady())
end

local function startAttackGate()
	if gateStarted then
		return
	end
	gateStarted = true
	UserInputService.WindowFocusReleased:Connect(function()
		focused = false
		gateOpen = false
	end)
	UserInputService.WindowFocused:Connect(function()
		focused = true
	end)
	RunService.RenderStepped:Connect(updateGate)
	updateGate()
end

local function attackAllowed()
	return gateOpen
		and EldoriaInput.aimReady()
		-- Not while a button is selected with the gamepad: the engine still activates the Tool then.
		and (EldoriaInput.mode() == "mouse" or EldoriaInput.gameplayAllowed())
end

-- The server's swing time of a directional weapon: its cooldown, at least wind-up plus recovery.
local function swingTime(item)
	return DirectionalMeleeRules.nextSwingTime(0, item and item.weaponCooldown or MeleeCombo.DEFAULT_COOLDOWN)
end

local function comboRuns(character)
	return character ~= nil and ComboRules.isActive(character:GetAttribute(ComboRules.ATTRIBUTE))
end

-- Records the swing time that begins with the end of the own combo. The sword may be gone from the hand by then.
local function watchCombo(character)
	local item = nil -- of the running combo
	character:GetAttributeChangedSignal(ComboRules.ATTRIBUTE):Connect(function()
		local animator = animators[character]
		if comboRuns(character) then
			local tool = character:FindFirstChildOfClass("Tool")
			item = item or (tool and ItemData.Get(tool:GetAttribute("_ItemId")))
		else
			if animator then
				animator:recordSend(swingTime(item))
			end
			item = nil
		end
	end)
end

-- The last swing the server published for a character; readyAt in server time. EldoriaDirSwing itself is gone at the landing.
local lastSwings = setmetatable({}, { __mode = "k" }) -- [character] = { direction, readyAt }

local function rememberSwing(character, swing)
	local tool = character:FindFirstChildOfClass("Tool")
	local item = tool and ItemData.Get(tool:GetAttribute("_ItemId"))
	lastSwings[character] = { direction = swing.direction, readyAt = swing.startTime + swingTime(item) }
end

-- The server's rule on the server's last swing: no counter here that could drift.
local function predictedDirection(character)
	local last = lastSwings[character]
	return DirectionalMeleeRules.nextAttack(
		last and last.direction,
		last and last.readyAt,
		workspace:GetServerTimeNow()
	)
end

-- The server accepted a swing with this direction. Changes the clip only when the click predicted another one.
local function correctSwing(character, swing)
	local animator = animators[character]
	local tool = character:FindFirstChildOfClass("Tool")
	local item = tool and ItemData.Get(tool:GetAttribute("_ItemId"))
	if animator and DirectionalMeleeRules.isOneHandedSword(item) and not attackLocked(character) then
		local elapsed = math.max(0, workspace:GetServerTimeNow() - swing.startTime)
		animator:correctDirectional(tool, swing.direction, elapsed)
	end
end

-- One click, trigger pull or tap. With a closed gate or inside the swing time nothing happens.
local function directionalSwing(tool, item, intentRemote)
	startAttackGate()
	local character = player.Character
	local animator = animators[character]
	if not attackAllowed() or (animator and os.clock() < MeleeCombo.nextReadyAt(animator.state)) then
		return
	end
	local direction = predictedDirection(character)
	intentRemote:FireServer()
	if animator then
		animator:recordSend(swingTime(item))
		if
			animator:playDirectional(
				tool,
				direction,
				0,
				DirectionalMeleeRules.WINDUP,
				animator.jointWriter,
				playSwingSound
			)
		then
			return
		end
	end
	-- A body without the pose joints has no strike to time the sound with.
	reportDefaultSlash(tool, DirectionalSwing.WEAPON_TYPE, animator)
	playDefaultSlash(tool)
	playSwingSound()
end

local function wireTool(tool)
	-- Drawing the sword starts the attack gate, so the first click finds it open.
	if tool:IsA("Tool") and intentRemoteFor(ItemData.Get(tool:GetAttribute("_ItemId"))) then
		startAttackGate()
	end
	if wired[tool] or not tool:IsA("Tool") then
		return
	end
	wired[tool] = true
	-- Unequip drops a buffered click, a pending delayed send and the playing track.
	tool.Unequipped:Connect(function()
		local animator = animators[player.Character]
		if animator then
			animator:cancel()
		end
	end)
	-- The ONE Activated listener. Weapons with a configured animation id or procedural pose (sword/axe in
	-- MeleeAnimations) go through MeleeAnimator (no default slash); everything else keeps the original behaviour.
	tool.Activated:Connect(function()
		local itemId = tool:GetAttribute("_ItemId")
		if itemId == nil or attackLocked(player.Character) then
			return
		end
		if comboRuns(player.Character) then
			return
		end
		local item = ItemData.Get(itemId)
		if item and RangedWeapon.isRanged(item.weaponType) then
			return -- no swing and no slash: EldoriaBow owns the input of ranged tools
		end
		local intentRemote = intentRemoteFor(item)
		if intentRemote then
			directionalSwing(tool, item, intentRemote)
			return -- the server refuses CombatSwing for this weapon
		end
		local animator = animators[player.Character]
		-- The same item field the server registers; nil (hand-made tools) means the shared default.
		local cooldown = item and item.weaponCooldown
		local animationType =
			MeleeAnimations.typeFor(item and item.weaponType, itemId, item and item.twoHanded)
		if animator and animator:swing(tool, animationType, cooldown) then
			return
		end
		reportDefaultSlash(tool, animationType, animator)
		playDefaultSlash(tool)
		if animator then
			animator:recordSend(cooldown) -- server cooldown is per player across all tools
		end
		fireSwing()
	end)
end

local function onCharacter(character)
	local previous = animators[character]
	if previous then
		previous:destroy()
	end
	-- Shared with the crouch/roll layers; the writer module ends it when the character is removed.
	local writer = CharacterJointWriter and CharacterJointWriter.forCharacter(character)
	if MeleeAnimator then
		animators[character] = MeleeAnimator.new(character, fireSwing, playDefaultSlash, writer)
	end
	for _, attribute in ipairs({
		ACTION_LOCK_ATTRIBUTE,
		BLOCKING_ATTRIBUTE,
		GUARD_DIRECTION_ATTRIBUTE,
		THROWING_ATTRIBUTE,
	}) do
		character:GetAttributeChangedSignal(attribute):Connect(function()
			local animator = animators[character]
			if animator and attackLocked(character) then
				animator:cancel()
			end
		end)
	end
	watchCombo(character)
	-- The server started a directional swing or ended it during its wind-up.
	local directional = DirectionalSwing.newState(character:GetAttribute(DirectionalSwing.ATTRIBUTE))
	if directional.current then
		rememberSwing(character, directional.current)
	end
	character:GetAttributeChangedSignal(DirectionalSwing.ATTRIBUTE):Connect(function()
		local value = character:GetAttribute(DirectionalSwing.ATTRIBUTE)
		local animator = animators[character]
		local event, swing = DirectionalSwing.observe(directional, value, workspace:GetServerTimeNow())
		if event == "start" then
			rememberSwing(character, swing)
			correctSwing(character, swing)
		elseif event == "cancel" and animator then
			animator:cancelDirectional()
		end
	end)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Connect(function()
			local animator = animators[character]
			if animator then
				animator:cancel()
			end
		end)
	end
	character.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			local animator = animators[character]
			animators[character] = nil
			if animator then
				animator:destroy()
			end
		end
	end)
	for _, child in ipairs(character:GetChildren()) do
		wireTool(child)
	end
	character.ChildAdded:Connect(wireTool)
end

-- A blocked melee hit throws the own weapon back, a partly blocked one ("partialBlock") cuts through and swings on; sparks, sound and numbers are EldoriaHitFeedback's.
resultRemote.OnClientEvent:Connect(function(payload)
	local view = HitFeedback.attackerView(payload)
	local animator = animators[player.Character]
	if animator and (view == "blocked" or view == "guardBreak") and payload.source == "melee" then
		animator:recoil()
	end
end)

-- An accepted throw and one whose spear could not land ("not_thrown") both cost the shared swing time on the server.
resultRemote.OnClientEvent:Connect(function(result)
	if type(result) ~= "table" or result.source ~= "throw" then
		return
	end
	local animator = animators[player.Character]
	if animator and (result.ok == true or result.reason == "not_thrown") then
		animator:recordSend(SpearThrow.COOLDOWN)
	end
end)

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	onCharacter(player.Character)
end
