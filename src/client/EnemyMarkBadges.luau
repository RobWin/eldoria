--[[
	Eldoria enemy marks (#345) - client presentation: finds the enemy the player aims at and draws the badges
	of the party's marks. Nothing here decides anything: the server validates each mark and sends snapshots.
	pick(range)   the living enemy under the cursor (or the screen centre while the mouse is locked), else the
	              nearest one within TOLERANCE_PIXELS of it that no world block hides.
	render(marks) draws one snapshot { { slot, enemy, race? } }: per enemy one BillboardGui with a race icon
	              ringed in the slot colour per marking player. An enemy that streams in again gets its badge
	              back with the next snapshot (1 Hz).
	The row hangs 0.5 stud over the enemy's top (NavigationParty.badgeOffsetY). The new height and the see-through
	rule are not run in Studio.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local EnemyMarkBadges = {}

local TOLERANCE_PIXELS = 40
local RING_PIXELS = 3

-- deps: { NavigationParty, NavigationIcons, NavigationShapes, SightRay }
function EnemyMarkBadges.create(playerGui: Instance, deps)
	local NavigationParty = deps.NavigationParty
	local self = {}
	local shown = {} -- [enemy] = { gui, signature }

	local function livingRoot(model): BasePart?
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local root = model:FindFirstChild("HumanoidRootPart")
		if humanoid == nil or humanoid.Health <= 0 or model:GetAttribute("Dead") then
			return nil
		end
		return if root ~= nil and root:IsA("BasePart") then root else nil
	end

	local function aimPoint(camera: Camera): Vector2
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			return camera.ViewportSize / 2
		end
		return UserInputService:GetMouseLocation()
	end

	function self.pick(range: number): Model?
		local camera = workspace.CurrentCamera
		local enemies = workspace:FindFirstChild("Enemies")
		local character = Players.LocalPlayer.Character
		local own = character and character:FindFirstChild("HumanoidRootPart")
		if camera == nil or enemies == nil or own == nil then
			return nil
		end
		local ignore = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character ~= nil then
				table.insert(ignore, player.Character)
			end
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = ignore

		local aim = aimPoint(camera)
		local ray = camera:ViewportPointToRay(aim.X, aim.Y)
		local reach = (ray.Origin - own.Position).Magnitude + range
		-- A hit on a living enemy ends the ray BEFORE the see-through rule (enemy rigs have invisible parts);
		-- invisible non-colliding world parts are stepped through by SightRay.
		local aimed: Model? = nil
		deps.SightRay.clear(function(origin, direction, excluded)
			params.FilterDescendantsInstances = excluded
			local hit = workspace:Raycast(origin, direction, params)
			local model: Instance? = hit and hit.Instance
			while model ~= nil and model.Parent ~= enemies do
				model = model.Parent
			end
			if model ~= nil and model:IsA("Model") and livingRoot(model) ~= nil then
				aimed = model
				return { Instance = workspace, Position = origin } -- not see-through: ends the loop
			end
			return hit
		end, ray.Origin, ray.Origin + ray.Direction * reach, ignore)
		if aimed ~= nil then
			return aimed
		end

		local candidates = {}
		for _, enemy in ipairs(enemies:GetChildren()) do
			local root = if enemy:IsA("Model") then livingRoot(enemy) else nil
			if root ~= nil and (root.Position - own.Position).Magnitude <= range then
				local point = camera:WorldToViewportPoint(root.Position)
				if point.Z > 0 then
					table.insert(candidates, { target = enemy, x = point.X, y = point.Y })
				end
			end
		end
		table.insert(ignore, enemies)
		params.FilterDescendantsInstances = ignore
		for _, enemy in ipairs(NavigationParty.nearAim(candidates, aim.X, aim.Y, TOLERANCE_PIXELS)) do
			local root = livingRoot(enemy) :: BasePart
			local from = camera.CFrame.Position
			local free = deps.SightRay.clear(function(origin, direction, excluded)
				params.FilterDescendantsInstances = excluded
				return workspace:Raycast(origin, direction, params)
			end, from, root.Position, ignore)
			if free then
				return enemy
			end
		end
		return nil
	end

	local function drawBadge(parent: Instance, mark, x: number)
		local appearance = NavigationParty.appearance(mark.slot)
		local size = NavigationParty.BADGE_SIZE
		local badge = Instance.new("Frame")
		badge.Name = "Mark" .. mark.slot
		badge.AnchorPoint = Vector2.new(0.5, 0.5)
		badge.Position = UDim2.new(0, x, 0.5, 0)
		badge.Size = UDim2.fromOffset(size, size)
		badge.BackgroundColor3 = Color3.fromRGB(25, 22, 20)
		badge.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = badge
		local ring = Instance.new("UIStroke")
		ring.Color = Color3.fromRGB(appearance.color[1], appearance.color[2], appearance.color[3])
		ring.Thickness = RING_PIXELS
		ring.Parent = badge
		local asset = deps.NavigationIcons.assetFor(mark.race)
		if asset ~= nil then
			local icon = Instance.new("ImageLabel")
			icon.Name = "Race"
			icon.BackgroundTransparency = 1
			icon.AnchorPoint = Vector2.new(0.5, 0.5)
			icon.Position = UDim2.fromScale(0.5, 0.5)
			icon.Size = UDim2.fromOffset(size - 4, size - 4)
			icon.Image = asset
			icon.Parent = badge
		else
			local symbol = deps.NavigationShapes.create(badge, appearance, size // 2)
			symbol.Position = UDim2.fromScale(0.5, 0.5)
			symbol.Visible = true
		end
		badge.Parent = parent
	end

	local function draw(root: BasePart, marks): (BillboardGui, number, any)
		local layout = NavigationParty.badgeLayout(#marks)
		local healthBar = root:FindFirstChild("HealthBar")
		local barY = if healthBar and healthBar:IsA("BillboardGui") then healthBar.StudsOffset.Y else nil
		local head = if root.Parent ~= nil then root.Parent:FindFirstChild("Head") else nil
		local headPart = if head ~= nil and head:IsA("BasePart") then head else nil
		local headCentreY = if headPart ~= nil then headPart.Position.Y - root.Position.Y else nil
		local height =
			NavigationParty.badgeOffsetY(root.Size.Y, headCentreY, headPart and headPart.Size.Y, barY)
		local gui = Instance.new("BillboardGui")
		gui.Name = "EldoriaEnemyMarks"
		gui.ResetOnSpawn = false
		gui.AlwaysOnTop = true
		gui.Size = UDim2.fromOffset(layout.width, layout.height)
		gui.StudsOffset = Vector3.new(0, height, 0) -- 0.5 stud over the enemy's top
		gui.SizeOffset = Vector2.new(0, layout.sizeOffsetY)
		for index, mark in ipairs(marks) do
			drawBadge(gui, mark, layout.centers[index])
		end
		gui.Adornee = root
		gui.Parent = playerGui
		return gui, height, layout
	end

	-- ~10 Hz while marks exist: a row that would cover the enemy's HealthBar moves to the right of it.
	local function updatePlacement(entry)
		local gui, root = entry.gui, entry.gui.Adornee
		local camera = workspace.CurrentCamera
		if camera == nil or root == nil or not root:IsA("BasePart") then
			return
		end
		local healthBar = root:FindFirstChild("HealthBar")
		local bar = nil
		if healthBar ~= nil and healthBar:IsA("BillboardGui") then
			local distance = (camera.CFrame.Position - root.Position).Magnitude
			if NavigationParty.barVisible(healthBar.Enabled, distance, healthBar.MaxDistance) then
				bar =
					{ y = healthBar.StudsOffset.Y, w = healthBar.Size.X.Offset, h = healthBar.Size.Y.Offset }
			end
		end
		local depth = camera:WorldToViewportPoint(root.Position).Z
		entry.beside = NavigationParty.badgeBeside(
			entry.beside,
			depth,
			camera.FieldOfView,
			camera.ViewportSize.Y,
			entry.lowY,
			entry.rowHeight,
			bar
		)
		if entry.beside and bar ~= nil then
			local y, x, sy = NavigationParty.badgeBesideSpot(bar.y, bar.w, entry.rowWidth)
			gui.StudsOffset = Vector3.new(0, y, 0)
			gui.SizeOffset = Vector2.new(x, sy)
		else
			gui.StudsOffset = Vector3.new(0, entry.lowY, 0)
			gui.SizeOffset = Vector2.new(0, entry.sizeOffsetY)
		end
	end

	local loopRunning = false
	local function startLoop()
		if loopRunning then
			return
		end
		loopRunning = true
		task.spawn(function()
			while loopRunning and next(shown) ~= nil do
				for _, entry in pairs(shown) do
					updatePlacement(entry)
				end
				task.wait(0.1)
			end
			loopRunning = false
		end)
	end

	function self.render(marks: any)
		local entries = {}
		for _, mark in ipairs(if type(marks) == "table" then marks else {}) do
			if
				type(mark) == "table"
				and NavigationParty.appearance(mark.slot) ~= nil
				and typeof(mark.enemy) == "Instance" -- nil while the enemy is not streamed in
			then
				table.insert(entries, mark)
			end
		end
		local groups = NavigationParty.groupMarks(entries)
		for enemy, entry in pairs(shown) do
			if groups[enemy] == nil then
				entry.gui:Destroy()
				shown[enemy] = nil
			end
		end
		for enemy, group in pairs(groups) do
			local parts = {}
			for _, mark in ipairs(group) do
				table.insert(parts, mark.slot .. ":" .. tostring(mark.race))
			end
			-- A Head that streams in later changes the signature and so redraws the row.
			table.insert(parts, if enemy:FindFirstChild("Head") ~= nil then "head" else "nohead")
			local signature = table.concat(parts, ",")
			local root = livingRoot(enemy)
			local entry = shown[enemy]
			if entry ~= nil and (entry.signature ~= signature or entry.gui.Adornee ~= root) then
				entry.gui:Destroy()
				shown[enemy] = nil
				entry = nil
			end
			if entry == nil and root ~= nil then
				local gui, lowY, layout = draw(root, group)
				shown[enemy] = {
					gui = gui,
					signature = signature,
					beside = false,
					lowY = lowY,
					rowHeight = layout.height,
					rowWidth = layout.width,
					sizeOffsetY = layout.sizeOffsetY,
				}
			end
		end
		if next(shown) ~= nil then
			startLoop()
		end
	end

	function self.destroy()
		loopRunning = false
		self.render(nil)
	end

	return self
end

return EnemyMarkBadges
