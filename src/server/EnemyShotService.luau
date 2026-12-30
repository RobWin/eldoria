--!strict
--[[
	EnemyShotService - the Roblox side of EnemyShots. Started by EldoriaServer only with the switches EldoriaEnemyRigs and
	EldoriaEnemyRanged; without them neither the remote nor anything else here exists.
	start(recipients) -> shots for Mobs.setShots; recipients = Port.shotRecipients (who is near enough to see it).
	The remote goes to the clients only; nobody listens to what a client might send.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local EnemyShots = require(script.Parent.EnemyShots)
local Rules = require(ReplicatedStorage.Eldoria.EnemyShotRules)

local EnemyShotService = {}

function EnemyShotService.start(recipients: any): any
	local remote = Instance.new("RemoteEvent")
	remote.Name = Rules.REMOTE
	remote.Parent = ReplicatedStorage

	local solid = RaycastParams.new()
	solid.FilterType = Enum.RaycastFilterType.Exclude
	solid.RespectCanCollide = true
	solid.IgnoreWater = true

	return EnemyShots.new({
		up = Vector3.yAxis,
		warn = warn,
		targets = function(): { any }
			local out: { any } = {}
			local ignore: { Instance } = {}
			local enemies = Workspace:FindFirstChild("Enemies")
			if enemies then
				table.insert(ignore, enemies)
			end
			for _, player in ipairs(Players:GetPlayers()) do
				local character = player.Character
				if character then
					table.insert(ignore, character)
					local humanoid = character:FindFirstChildOfClass("Humanoid")
					local root = character:FindFirstChild("HumanoidRootPart")
					if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
						table.insert(out, { player = player, position = root.Position })
					end
				end
			end
			solid.FilterDescendantsInstances = ignore
			return out
		end,
		ray = function(from: Vector3, to: Vector3): Vector3?
			local hit = Workspace:Raycast(from, to - from, solid)
			return if hit then hit.Position else nil
		end,
		listen = function(step: (number) -> ()): () -> ()
			local connection = RunService.Heartbeat:Connect(step)
			return function()
				connection:Disconnect()
			end
		end,
		show = function(launch: any): { any }
			local kind: any = launch.model and launch.model:GetAttribute("EnemyType")
			launch.element = if launch.kind == "bolt" then Rules.ELEMENTS[kind] else nil
			launch.sentAt = Workspace:GetServerTimeNow()
			local candidates = {}
			for _, player in ipairs(Players:GetPlayers()) do
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				table.insert(candidates, { player = player, position = root and (root :: BasePart).Position })
			end
			local audience = recipients(candidates, launch.path, nil)
			for _, player in ipairs(audience) do
				remote:FireClient(player, launch)
			end
			return audience
		end,
		finish = function(audience: { any }, ending: any)
			for _, player in ipairs(audience) do
				if player.Parent == Players then -- may have left meanwhile
					remote:FireClient(player, ending)
				end
			end
		end,
	})
end

return EnemyShotService
