--!strict
--[[
	Eldoria - shows the arrows and spell bolts of enemies (docs/ENEMY-AI.md, "Ranged enemies"). Presentation only: the
	server decides every hit and nothing is sent back. Arrows are drawn by BowArrowView, bolts by SpellFx.
	INERT without the remote of EnemyShotRules: the server creates it only with the switch EldoriaEnemyRanged; until then
	this script waits for it and creates nothing. Not run in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Rules = require(Eldoria:WaitForChild("EnemyShotRules")) :: any

local MAX_REACH = 9 -- studs from the start of the shot to the weapon it is shown from

local function start(remote: any)
	local ShotPath = require(Eldoria:WaitForChild("ShotPath")) :: any
	local BowArrowView = require((script :: any).Parent:WaitForChild("BowArrowView")) :: any
	local SpellFx = require((script :: any).Parent:WaitForChild("SpellFx")) :: any
	local arrows = BowArrowView.start()
	-- [id] = { path, element, arrow or bolt }. The server ends every shot it announced, so nothing stays here.
	local shown: { [number]: any } = {}

	-- The bow, or the tip of the staff, while the enemy is loaded here.
	local function weaponOf(message: any, from: Vector3): Vector3?
		local model = message.model
		local holder = typeof(model) == "Instance" and model:FindFirstChild("HeldWeapon")
		local handle = holder and holder:FindFirstChild("Handle")
		local place: Vector3? = nil
		if message.kind == "bolt" then
			place = if holder then SpellFx.tipPosition(holder) else nil
		elseif handle and handle:IsA("BasePart") then
			place = handle.Position
		end
		return if place and (place - from).Magnitude <= MAX_REACH then place else nil
	end

	local function launch(message: any)
		local shot = ShotPath.validate(message)
		if not shot or not Rules.KINDS[message.kind] then
			return
		end
		local late = Workspace:GetServerTimeNow() - (tonumber(message.sentAt) or math.huge)
		local path = Rules.shownPath(shot.path, weaponOf(message, shot.path[1]), late)
		if not path then
			return
		end
		local entry: any = { path = path, element = message.element }
		if message.kind == "arrow" then
			entry.arrow = arrows.show({ path = path, speed = shot.speed, ammoId = "Arrow" })
		else
			entry.bolt = SpellFx.playProjectile(path[1], path[2], message.element, function()
				entry.arrived = true
			end)
		end
		shown[message.id] = entry
	end

	local function finish(message: any)
		local entry = shown[message.id]
		shown[message.id] = nil
		if not entry or entry.arrived or typeof(message.position) ~= "Vector3" then
			return
		end
		if not Rules.endsEarly(entry.path, message.reason, message.position) then
			return -- it arrives there by itself
		end
		if entry.bolt then
			entry.bolt.stop()
			SpellFx.playImpact(message.position, entry.element)
		else
			arrows.clear(entry.arrow)
		end
	end

	remote.OnClientEvent:Connect(function(message: any)
		if type(message) ~= "table" or type(message.id) ~= "number" then
			return
		elseif Rules.REASONS[message.reason] then
			finish(message)
		else
			launch(message)
		end
	end)
end

local existing = ReplicatedStorage:FindFirstChild(Rules.REMOTE)
if existing then
	start(existing)
else
	local connection: RBXScriptConnection
	connection = ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if child.Name == Rules.REMOTE then
			connection:Disconnect()
			start(child)
		end
	end)
end
