--!strict
--[[
	Eldoria - Hub hideout builder (server, slice C; session-only). Builds the anchored parts of the recipes of
	ReplicatedStorage.Eldoria.HideoutBuild on the land plot of a player.

	  HideoutBuilder.new(deps) -> builder
	    deps.plotPosition(plotId) -> Vector3? (plot centre), deps.plotGround(plotId) -> number? (top of the plot part),
	    deps.openStash(player, position) called when the OWNER uses the prompt of the stash chest in range,
	    deps.warn(text)
	  builder.changed(player, stage, plotId)   the settlement session's change hook; never yields, never raises
	  builder.stashPositionOf(player) -> Vector3? (only the owner has one)
	  builder.landingOf(player) -> CFrame? (fixed point in front of the building, looking at it)
	  builder.plotOf(player) -> plot id?
	  builder.stop()                           removes every building

	One building per plot and per player. A removal (stage "none" or no plot) comes before the plot is given on; an
	upgrade replaces the building, after players standing in the new footprint were moved to the landing point.
	Ground: the plot part top, else a ray ignoring characters and the old building.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local HideoutBuild = require(Eldoria:WaitForChild("HideoutBuild")) :: any
local HideoutRules = require(script.Parent.HideoutRules)

local HideoutBuilder = {}

HideoutBuilder.USE_DISTANCE = 14
HideoutBuilder.PROMPT_DISTANCE = 10
local MOVE_MARGIN = 3 -- players this close to the footprint are moved before the new building appears
local MOVE_HEIGHT = 60 -- and only up to this height above the ground
local ATTRIBUTE = "EldoriaHideoutPlot" -- the client shows its "go to my hideout" button while this is set

function HideoutBuilder.new(deps: any)
	local self = {}
	local byPlot: { [string]: any } = {} -- [plot id] = { owner, stage, model, stashPart, origin }
	local byPlayer: { [Player]: string } = {}

	local function groundY(plotId: string, position: Vector3, ignore: { Instance }): number
		local top = deps.plotGround(plotId)
		if type(top) == "number" then
			return top
		end
		local list = table.clone(ignore)
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character then
				table.insert(list, player.Character)
			end
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = list
		local hit = workspace:Raycast(position + Vector3.new(0, 80, 0), Vector3.new(0, -240, 0), params)
		return if hit then hit.Position.Y else position.Y
	end

	local function colorOf(rgb: { number }): Color3
		return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	end

	local function landingAt(origin: Vector3): CFrame
		local x, y, z = HideoutBuild.landing()
		local spot = origin + Vector3.new(x, y, z)
		return CFrame.lookAt(spot, Vector3.new(origin.X, spot.Y, origin.Z))
	end

	-- Anyone near the new footprint goes to the landing point (before the parts exist, so nobody is inside a wall).
	local function clearFootprint(stage: string, origin: Vector3)
		local target = landingAt(origin) + Vector3.new(0, 3.5, 0)
		for _, other in ipairs(Players:GetPlayers()) do
			local root = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local d = root.Position - origin
				if
					HideoutBuild.contains(stage, d.X, d.Z, MOVE_MARGIN)
					and d.Y > -20
					and d.Y < MOVE_HEIGHT
				then
					(other.Character :: Model):PivotTo(target)
				end
			end
		end
	end

	local function remove(plotId: string)
		local building = byPlot[plotId]
		if building == nil then
			return
		end
		byPlot[plotId] = nil
		if byPlayer[building.owner] == plotId then
			byPlayer[building.owner] = nil
		end
		if building.owner.Parent == Players then
			building.owner:SetAttribute(ATTRIBUTE, nil)
		end
		building.model:Destroy()
	end

	local function build(player: Player, stage: string, plotId: string, previous: any)
		local recipe = HideoutBuild.recipe(stage)
		local center = deps.plotPosition(plotId)
		if recipe == nil or center == nil then
			deps.warn(
				"[Eldoria] hideout: no recipe or plot position for "
					.. tostring(stage)
					.. " "
					.. tostring(plotId)
			)
			return
		end
		local ignore = {}
		if previous then
			table.insert(ignore, previous.model)
		end
		local origin = Vector3.new(center.X, groundY(plotId, center, ignore), center.Z)
		clearFootprint(stage, origin)
		if previous then
			previous.model:Destroy()
		end

		local model = Instance.new("Model")
		model.Name = "Hideout_" .. tostring(player.UserId)
		model:SetAttribute("HideoutOwnerUserId", player.UserId)
		model:SetAttribute("HideoutStage", stage)
		local parts: { [string]: BasePart } = {}
		for _, def in ipairs(recipe.parts) do
			local part: Part = Instance.new("Part")
			part.Name = def.name
			part.Anchored = true
			part.CanTouch = false
			part.TopSurface = Enum.SurfaceType.Smooth
			part.BottomSurface = Enum.SurfaceType.Smooth
			part.CanCollide = def.collide ~= false
			part.Shape = Enum.PartType[def.shape]
			part.Material = Enum.Material[def.material]
			part.Color = colorOf(def.color)
			part.Transparency = def.transparency or 0
			part.Size = Vector3.new(def.size[1], def.size[2], def.size[3])
			part.CFrame = CFrame.new(origin + Vector3.new(def.offset[1], def.offset[2], def.offset[3]))
				* CFrame.Angles(0, def.rotY or 0, 0)
				* CFrame.Angles(def.tilt or 0, 0, 0)
			if def.fire then
				local fire = Instance.new("Fire")
				fire.Heat = 6
				fire.Size = 7
				fire.Parent = part
			end
			part.Parent = model
			parts[def.name] = part
		end
		for _, light in ipairs(recipe.lights) do
			local host = parts[light.part]
			if host then
				local pointLight = Instance.new("PointLight")
				pointLight.Color = colorOf(light.color)
				pointLight.Brightness = light.brightness
				pointLight.Range = light.range
				pointLight.Shadows = false
				pointLight.Parent = host
			end
		end

		local building =
			{ owner = player, stage = stage, model = model, stashPart = parts.Stash, origin = origin }
		local stashPart = parts.Stash
		if stashPart then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Open"
			prompt.ObjectText = "Hideout stash"
			prompt.HoldDuration = 0.5
			prompt.RequiresLineOfSight = false
			prompt.MaxActivationDistance = HideoutBuilder.PROMPT_DISTANCE
			prompt.Parent = stashPart
			prompt.Triggered:Connect(function(user)
				-- The server decides: only the owner, only close to the chest, only while the building stands.
				local root = user.Character and user.Character:FindFirstChild("HumanoidRootPart")
				if
					not HideoutRules.canUseStash({
						user = user,
						owner = building.owner,
						standing = byPlot[plotId] == building,
						distance = if root ~= nil and root:IsA("BasePart")
							then (root.Position - stashPart.Position).Magnitude
							else nil,
						maxDistance = HideoutBuilder.USE_DISTANCE,
					})
				then
					return
				end
				local ok, err = pcall(deps.openStash, user, stashPart.Position)
				if not ok then
					deps.warn("[Eldoria] hideout: stash open failed: " .. tostring(err))
				end
			end)
		end
		byPlot[plotId] = building
		byPlayer[player] = plotId
		model.Parent = workspace
		player:SetAttribute(ATTRIBUTE, plotId)
	end

	local function apply(player: Player, stage: any, plotId: any)
		local owned = byPlayer[player]
		local wanted = if stage ~= "none"
				and type(plotId) == "string"
				and HideoutBuild.recipe(stage) ~= nil
			then plotId
			else nil
		-- The player's old building goes first when it is no longer wanted (another plot, no stage, no plot).
		if owned ~= nil and owned ~= wanted then
			remove(owned)
		end
		if wanted == nil then
			return
		end
		local existing = byPlot[wanted]
		if existing ~= nil and existing.owner ~= player then
			-- The session announces a removal before it hands a plot on; a leftover is removed rather than shared.
			deps.warn("[Eldoria] hideout: plot " .. wanted .. " still had another owner; removed")
			remove(wanted)
			existing = nil
		end
		if existing ~= nil and existing.stage == stage and existing.model.Parent ~= nil then
			return
		end
		build(player, stage, wanted, existing)
	end

	function self.changed(player: Player, stage: any, plotId: any)
		local ok, err = pcall(apply, player, stage, plotId)
		if not ok then
			deps.warn("[Eldoria] hideout: building failed: " .. tostring(err))
		end
	end

	function self.stashPositionOf(player: Player): Vector3?
		local plotId = byPlayer[player]
		local building = if plotId then byPlot[plotId] else nil
		if building and building.stashPart and building.stashPart.Parent ~= nil then
			return building.stashPart.Position
		end
		return nil
	end

	function self.landingOf(player: Player): CFrame?
		local plotId = byPlayer[player]
		local building = if plotId then byPlot[plotId] else nil
		return if building then landingAt(building.origin) + Vector3.new(0, 3.5, 0) else nil
	end

	function self.plotOf(player: Player): string?
		return byPlayer[player]
	end

	function self.stop()
		for plotId in pairs(table.clone(byPlot)) do
			remove(plotId)
		end
	end

	return self
end

return HideoutBuilder
