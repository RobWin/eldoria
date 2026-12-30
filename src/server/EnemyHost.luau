--!strict
--[[
	EnemyHost - the Roblox side of the enemy mind (ADR 0026): answers the ports of EnemyBrain from the running place and
	moves the bodies. No decision is made here. Bodies are models under Workspace.Enemies, player ids are UserIds.
	EnemyHost.new(mobs, directional?, ranged?) returns the brain for Mobs.setBrain; mobs = the vendor Mobs module (blows and
	damage), directional = the switch of the Studio-only directional melee (docs/DIRECTIONAL-MELEE.md),
	ranged = the switch of the enemies that shoot (docs/ENEMY-AI.md).
]]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")

local EnemyBrain = require(script.Parent.EnemyBrain)
local EnemyPersonalities = require(script.Parent.EnemyPersonalities)

local LOOK_AHEAD = 60 -- studs of the straight way that are examined at once
local GROUND_STEP = 5
local MAX_STEP_HEIGHT = 4 -- between two ground samples
local GROUND_BELOW = 40 -- studs below a point in which its ground is looked for
local PATHS_AT_ONCE = 4
local PATHS_WAITING = 24
local SNEAK_LOWER = 1 -- studs below the root at which the sight ray ends for a crouched player
local SEE_THROUGH = 0.9 -- a part at least this transparent and without collision hides nobody
local AGENT = {
	AgentRadius = 2,
	AgentHeight = 5,
	AgentCanJump = true,
	WaypointSpacing = 6,
	Costs = { Water = math.huge },
}

local EnemyHost = {}

local function plain(v: Vector3): any
	return { x = v.X, y = v.Y, z = v.Z }
end

local function vector(p: any): Vector3
	return Vector3.new(p.x, p.y, p.z)
end

local function rootOf(model: Model): BasePart
	return (model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")) :: BasePart
end

local function humanoidOf(model: Model): Humanoid
	return model:FindFirstChildOfClass("Humanoid") :: Humanoid
end

-- False once the enemy was removed or lost its parts, which can happen while a path request yields.
local function standing(model: Model): boolean
	return model.Parent ~= nil
		and model:FindFirstChildOfClass("Humanoid") ~= nil
		and (model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")) ~= nil
end

-- Height of the root above the ground on which this body stands.
local function rootHeight(model: Model): number
	return humanoidOf(model).HipHeight + rootOf(model).Size.Y / 2
end

-- What an enemy does at its camp: a walker on a route walks, the others get the duties of their kind in turn.
local function dutyOf(info: any): string
	if info.post.route then
		return if #info.post.round >= 2 then "patrol" else "sentry"
	end
	local duties = EnemyPersonalities.get(info.template, info.boss).duties
	return duties[(info.post.index - 1) % #duties + 1]
end

function EnemyHost.new(mobs: any, directional: boolean?, ranged: boolean?): any
	-- Creatures and characters never count as obstacles, neither for sight nor for the way.
	local function filter(solidOnly: boolean): RaycastParams
		local ignore: { Instance } = {}
		local enemies = workspace:FindFirstChild("Enemies")
		if enemies then
			table.insert(ignore, enemies)
		end
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character then
				table.insert(ignore, player.Character)
			end
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = ignore
		params.RespectCanCollide = solidOnly
		params.IgnoreWater = false
		return params
	end

	-- Read once per moment, not once per enemy.
	local playersAt, playersNow = -1, {} :: { any }
	local sightParams, wayParams = filter(false), filter(true)
	local function players(): { any }
		local now = os.clock()
		if now - playersAt < 0.05 then
			return playersNow
		end
		playersAt, playersNow = now, {}
		sightParams, wayParams = filter(false), filter(true)
		for _, player in ipairs(Players:GetPlayers()) do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if character and humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
				local velocity, look = root.AssemblyLinearVelocity, root.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				flat = if flat.Magnitude > 0.01 then flat.Unit else Vector3.zero
				table.insert(playersNow, {
					id = player.UserId,
					x = root.Position.X,
					y = root.Position.Y,
					z = root.Position.Z,
					-- Without the race factor: a quick race is not heard sprinting when it walks.
					speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
						/ math.max(tonumber(humanoid:GetAttribute("EldoriaSpeedMult")) or 1, 0.1),
					lookX = flat.X,
					lookZ = flat.Z,
					blocking = character:GetAttribute("EldoriaBlocking") == true,
					-- Written by the server; the model is only posed crouched on the client.
					sneaking = character:GetAttribute("EldoriaSneaking") == true,
				})
			end
		end
		return playersNow
	end

	-- Nothing solid between the two points.
	local function open(from: Vector3, target: Vector3): boolean
		for _ = 1, 4 do
			local hit = workspace:Raycast(from, target - from, sightParams)
			if not hit then
				return true
			end
			local part = hit.Instance
			-- Markers and zones are invisible parts; they must not hide a player.
			if not part:IsA("BasePart") or part.CanCollide or part.Transparency < SEE_THROUGH then
				return false
			end
			from = hit.Position + (target - from).Unit * 0.1
		end
		return false
	end

	local function sees(model: Model, id: number): boolean
		local player = Players:GetPlayerByUserId(id)
		local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			return false
		end
		local sneaking = player.Character:GetAttribute("EldoriaSneaking") == true
		local aim = root.Position - Vector3.new(0, if sneaking then SNEAK_LOWER else 0, 0)
		return open(rootOf(model).Position + Vector3.new(0, 1, 0), aim)
	end

	-- Cannot a body like this one be seen from the target when it stands at `point` (a standing height of its root)?
	-- Head and both sides must be covered: one open ray and it is not hidden.
	local extents: { [Model]: Vector3 } = setmetatable({}, { __mode = "k" }) :: any
	local function hides(model: Model, point: any, target: any): boolean
		local size = extents[model]
		if not size then
			size = model:GetExtentsSize()
			extents[model] = size
		end
		local eye = Vector3.new(target.x, target.y + 1.5, target.z)
		local spot = vector(point)
		local across = Vector3.new(eye.Z - spot.Z, 0, spot.X - eye.X)
		if across.Magnitude < 0.1 then
			return false
		end
		local side = across.Unit * math.max(1, size.X / 2)
		local head = Vector3.new(spot.X, spot.Y - rootHeight(model) + size.Y - 0.5, spot.Z)
		return not (open(eye, head) or open(eye, spot + side) or open(eye, spot - side))
	end

	-- A dry and even straight way without a wall, as far as LOOK_AHEAD.
	local function clear(_model: Model, from: any, to: any): boolean
		local start, goal = vector(from), vector(to)
		local flat = Vector3.new(goal.X - start.X, 0, goal.Z - start.Z)
		local length = math.min(flat.Magnitude, LOOK_AHEAD)
		if length < 0.5 then
			return true
		end
		local direction = flat.Unit
		local before: Vector3? = nil
		for index = 0, math.ceil(length / GROUND_STEP) do
			local at = start + direction * math.min(index * GROUND_STEP, length)
			local top = if before then before.Y + 6 else start.Y + 1
			local ground = workspace:Raycast(Vector3.new(at.X, top, at.Z), Vector3.new(0, -16, 0), wayParams)
			if not ground or ground.Material == Enum.Material.Water then
				return false
			end
			if before then
				if math.abs(ground.Position.Y - before.Y) > MAX_STEP_HEIGHT then
					return false
				end
				-- Knee-high along the ground from sample to sample, so a slope is no wall and a fence is one.
				local knee = before + Vector3.new(0, 1.8, 0)
				if workspace:Raycast(knee, ground.Position + Vector3.new(0, 1.8, 0) - knee, wayParams) then
					return false
				end
			end
			before = ground.Position
		end
		return true
	end

	-- Below the point; for a point inside a hillside, below the height of the enemy.
	local function ground(model: Model, point: any): number?
		local down = Vector3.new(0, -GROUND_BELOW, 0)
		local hit = workspace:Raycast(Vector3.new(point.x, point.y + 3, point.z), down, wayParams)
			or workspace:Raycast(Vector3.new(point.x, rootOf(model).Position.Y + 3, point.z), down, wayParams)
		return if hit then hit.Position.Y + rootHeight(model) else nil
	end

	local running, waiting = 0, {} :: { () -> () }
	local function nextPath(): ()
		if running < PATHS_AT_ONCE and #waiting > 0 then
			running += 1
			local job = table.remove(waiting, 1) :: () -> ()
			task.spawn(function()
				local ok, problem = pcall(job)
				if not ok then
					warn("[EnemyHost] path: " .. tostring(problem))
				end
				running -= 1 -- also after an error, or nobody would ever get a path again
				nextPath()
			end)
		end
	end
	local function path(model: Model, from: any, to: any, done: ({ any }?) -> ())
		if #waiting >= PATHS_WAITING then
			done(nil)
			return
		end
		table.insert(waiting, function()
			if not standing(model) then
				return
			end
			local route = PathfindingService:CreatePath(AGENT)
			local ok = pcall(route.ComputeAsync, route, vector(from), vector(to))
			if not standing(model) then
				return -- removed while computing; its navigator drops the unanswered request itself
			end
			if not ok or route.Status ~= Enum.PathStatus.Success then
				done(nil)
				return
			end
			local points, height = {}, rootHeight(model)
			for index, waypoint in ipairs(route:GetWaypoints()) do
				if index > 1 then -- the first one is where it stands
					local point = plain(waypoint.Position)
					point.y += height -- the root of this body when it stands there
					point.jump = waypoint.Action == Enum.PathWaypointAction.Jump
					table.insert(points, point)
				end
			end
			done(points)
		end)
		nextPath()
	end

	-- Turning towards something else than the walking direction. The server owns the enemy's physics.
	local function look(model: Model, point: any)
		local root, humanoid = rootOf(model), humanoidOf(model)
		local align = root:FindFirstChild("EnemyLook") :: AlignOrientation?
		if not point then
			if align and align.Enabled then
				align.Enabled = false
				humanoid.AutoRotate = true
			end
			return
		end
		local flat = Vector3.new(point.x - root.Position.X, 0, point.z - root.Position.Z)
		if flat.Magnitude < 0.5 then
			return
		end
		if not align then
			local attachment = Instance.new("Attachment")
			attachment.Name = "EnemyLookAttachment"
			attachment.Parent = root
			local created = Instance.new("AlignOrientation")
			created.Name = "EnemyLook"
			created.Mode = Enum.OrientationAlignmentMode.OneAttachment
			created.Attachment0 = attachment
			created.MaxTorque = math.huge
			created.Responsiveness = 20
			created.Enabled = false
			created.Parent = root
			align = created
		end
		local turn = align :: AlignOrientation
		turn.CFrame = CFrame.lookAt(Vector3.zero, flat)
		turn.Enabled = true
		humanoid.AutoRotate = false
	end

	local brain = EnemyBrain.new({
		now = os.clock,
		random = math.random,
		players = players,
		position = function(model: Model): any
			return plain(rootOf(model).Position)
		end,
		facing = function(model: Model): (number, number)
			local v = rootOf(model).CFrame.LookVector
			local length = math.sqrt(v.X * v.X + v.Z * v.Z)
			if length < 0.01 then
				return 0, 0
			end
			return v.X / length, v.Z / length
		end,
		health = function(model: Model): number
			local humanoid = humanoidOf(model)
			return humanoid.Health / math.max(humanoid.MaxHealth, 1)
		end,
		sees = sees,
		hides = hides,
		clear = clear,
		ground = ground,
		path = path,
		directional = directional == true,
		ranged = ranged == true,
		walk = function(model: Model, point: any, speed: number, jump: boolean)
			local humanoid = humanoidOf(model)
			humanoid.WalkSpeed = speed
			if jump then
				humanoid.Jump = true
			end
			humanoid:MoveTo(vector(point))
		end,
		halt = function(model: Model)
			humanoidOf(model):MoveTo(rootOf(model).Position)
		end,
		look = look,
		strike = function(model: Model, id: number, move: any, direction: string?): boolean
			local player = Players:GetPlayerByUserId(id)
			return player ~= nil and mobs.strike(model, player, move, direction)
		end,
		striking = function(model: Model): boolean
			return mobs.isStriking(model)
		end,
		feint = function(model: Model, id: number, move: any, direction: string?)
			local player = Players:GetPlayerByUserId(id)
			if player then
				mobs.feint(model, player, move.windup, direction)
			end
		end,
		-- Shown by the client (EldoriaEnemyBarks); replicates, holds no secret.
		say = function(model: Model, bark: string)
			model:SetAttribute("Bark", bark)
			model:SetAttribute("BarkStamp", workspace:GetServerTimeNow())
		end,
		warp = function(model: Model, point: any)
			local root = rootOf(model)
			local height = rootHeight(model) + 0.5
			model:PivotTo(model:GetPivot() + (vector(point) + Vector3.new(0, height, 0) - root.Position))
			root.AssemblyLinearVelocity = Vector3.zero
		end,
	})

	return {
		-- mind: { template, boss?, sight, walkSpeed, group?, post? }; post as in EnemyBrain, plus index and route.
		adopt = function(model: Model, mind: any)
			if type(mind) ~= "table" then
				return
			end
			if mind.post then
				mind.post = table.clone(mind.post)
				mind.post.duty = dutyOf(mind)
				mind.post.spot = plain(rootOf(model).Position)
			end
			model:SetAttribute("Voice", EnemyPersonalities.get(mind.template, mind.boss).voice)
			brain.adopt(model, mind)
		end,
		step = brain.step,
		struck = function(model: Model, source: Player?)
			brain.struck(model, if source then source.UserId else nil)
		end,
		-- Knockback: away from `from`, the place of the attacker. True when it moves. force: despite the immunity.
		push = function(model: Model, from: Vector3, studs: number, force: boolean?): boolean
			return brain.push(model, plain(from), studs, force)
		end,
		interrupt = brain.interrupt,
		forget = brain.forget,
	}
end

return EnemyHost
