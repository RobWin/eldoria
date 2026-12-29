--[[
	Eldoria - the three-hit sword combo of the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md, Combo): the key and
	the small steps forward of the own character. Intent and presentation only.
	The action "combo" (Z, gamepad ButtonX, see InputMap) sends the payload-free ComboIntent while a one-handed sword is
	held. The remote exists only while the server runs the prototype; it is looked up at every press and never waited for.
	The server decides everything and publishes the character attribute EldoriaCombo (ComboRules). Each new step moves the
	own character a little forward with a short LinearVelocity, like the dodge (EldoriaDodge); the server moves no player
	and does not verify the way. The end of the combo stops it. EldoriaCombat holds back other swings meanwhile.
	No animation yet and no touch button (KNOWN GAPS). Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ComboRules = require(Eldoria:WaitForChild("ComboRules"))
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))

local player = Players.LocalPlayer

local FORCE_PER_MASS = 1000 -- as EldoriaDodge

EldoriaInput.on("combo", function()
	local remotes = ReplicatedStorage:FindFirstChild("SurvivorCoreRemotes")
	local remote = remotes and remotes:FindFirstChild("ComboIntent")
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if
		remote
		and tool
		and DirectionalMeleeRules.isOneHandedSword(ItemData.Get(tool:GetAttribute("_ItemId")))
	then
		remote:FireServer()
	end
end)

local lunge = nil -- the LinearVelocity that is active

local function stopLunge()
	if lunge then
		lunge:Destroy()
		lunge = nil
	end
end

local function startLunge(character, speed)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	local attachment = root and root:FindFirstChild("RootAttachment")
	if not attachment or not humanoid or humanoid.Health <= 0 then
		return
	end
	local look = root.CFrame.LookVector
	local length = math.sqrt(look.X * look.X + look.Z * look.Z)
	if length < 0.01 then
		return
	end
	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "EldoriaComboLunge"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane -- X and Z only: gravity stays
	velocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	velocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	velocity.PlaneVelocity = Vector2.new(look.X / length * speed, look.Z / length * speed)
	velocity.ForceLimitsEnabled = true
	velocity.MaxForce = math.max(root.AssemblyMass, 1) * FORCE_PER_MASS
	velocity.Parent = root
	lunge = velocity
	task.delay(ComboRules.LUNGE_SECONDS, function()
		if lunge == velocity then
			stopLunge()
		end
	end)
end

local function onCharacter(character)
	stopLunge()
	character:GetAttributeChangedSignal(ComboRules.ATTRIBUTE):Connect(function()
		if player.Character ~= character then
			return
		end
		stopLunge()
		local packed = ComboRules.unpack(character:GetAttribute(ComboRules.ATTRIBUTE))
		local speed = ComboRules.lungeSpeed(packed, workspace:GetServerTimeNow())
		if speed then
			startLunge(character, speed)
		end
	end)
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	onCharacter(player.Character)
end
