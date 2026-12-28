--!strict
--[[
	Eldoria - what the mini tutorial shows in the world (issue #443), client presentation only: three flat ">" chevrons on
	the ground ahead of the local character, pointing at the target (guard and chest only, hidden once the target is
	within the attack / open range), a Highlight around the target model and an arrow with the target's name at the screen
	edge while the target is out of view. EldoriaFirstSuccess decides what is shown; this module only draws it.

	Chevrons: each is two bars of anchored Neon Parts that meet at a tip pointing at the target, on a slightly larger dark
	underlay (also two Parts), warm orange, NOT AlwaysOnTop (so the own body hides them correctly). Centres 6, 9 and 12
	studs ahead of the root towards the target (TutorialRules). All twelve Parts are created once per character and only
	moved, recoloured and shown or hidden afterwards; clear() destroys them. A chevron whose tip plus a margin would pass
	the target, and all of them within hideRange(kind), are hidden. The colour pulses outward (about 1.2 s); with
	GuiService.ReducedMotionEnabled it is steady.

	Ground: one RaycastParams per character (Exclude character and guide folder, RespectCanCollide, water counts). Each
	chevron casts a ray down from head height (so roofs and canopies above are not hit) and accepts a hit only in a height
	window around the feet (TutorialRules.groundAccepted); on a miss one more ray from a higher origin (uphill slopes),
	then the chevron lies flat at the estimated feet height, so the guide never disappears while it says "follow". It is
	tilted to the hit normal and lifted a little more on grass. Look and readability are NOT verified in Studio.

	Everything lives in one folder of its own. The highlighted model is never changed or parented to. Without a model (not
	streamed in) the position alone drives the arrows. step() creates no Instance and no table.

	new(player) -> { show(target), step(), clear() }
	target = { position, model?, moving? (BasePart followed), kind ("guard" | "chest"), name, emphasised }
]]

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local TutorialRules = require(Eldoria:WaitForChild("TutorialRules"))

local ORANGE = Color3.fromRGB(255, 150, 60) -- the extraction marker and its chip are cyan, the map beam yellow
local ORANGE_BRIGHT = Color3.fromRGB(255, 205, 130) -- pulse peak
local ORANGE_STUCK = Color3.fromRGB(255, 190, 105) -- emphasised (the player seems stuck): brighter and larger
local ORANGE_STUCK_BRIGHT = Color3.fromRGB(255, 235, 175)
local UNDERLAY = Color3.fromRGB(38, 22, 12)
local UP = Vector3.new(0, 1, 0)
local RAY_DOWN = Vector3.new(0, -12, 0) -- from head height
local RAY_DOWN_HIGH = Vector3.new(0, -20, 0) -- the retry, from a higher origin
local HEAD = 1.5 -- studs above the root part's centre: the ray origin
local RETRY_RISE = 6 -- studs the retry origin is higher
local FEET = 3 -- studs from the root part's centre down to the feet (estimate)
local MIN_NORMAL_Y = 0.3 -- a steeper normal (a wall) is not tilted to
local LIFT, GRASS_LIFT = 0.12, 0.5 -- studs above the ground; extra on grass, which covers a flat part
local UNDER_RISE, BAR_RISE = 0.03, 0.1 -- studs of the underlay and the bar above the lifted ground
local BAR_HEIGHT = 0.1
local CHEVRONS = #TutorialRules.CHEVRON_CENTRES
local ARROW_WIDTH, ARROW_HEIGHT = 130, 62
-- Margins of the arrow's box: clear of the mission card, the run chip and the toasts above and of the hotbar below.
local EDGE_SIDE, EDGE_TOP, EDGE_BOTTOM = 80, 210, 170

export type Target = {
	position: Vector3,
	model: Model?,
	moving: BasePart?,
	kind: string?,
	name: string,
	emphasised: boolean,
}

type View = {
	root: BasePart,
	folder: Folder,
	params: RaycastParams,
	bars: { Part }, -- index (chevron - 1) * 2 + side
	unders: { Part },
	shown: { boolean }, -- by chevron
	scale: number,
	highlight: Highlight,
	gui: ScreenGui,
	arrow: Frame,
	glyph: TextLabel,
	name: TextLabel,
}

local TutorialGuide = {}

local function label(parent: Instance, name: string, y: number, h: number, size: number): TextLabel
	local text = Instance.new("TextLabel")
	text.Name = name
	text.BackgroundTransparency = 1
	text.Position = UDim2.fromOffset(0, y)
	text.Size = UDim2.new(1, 0, 0, h)
	text.Font = Enum.Font.GothamBold
	text.TextColor3 = ORANGE
	text.TextStrokeTransparency = 0.3
	text.TextSize = size
	text.Parent = parent
	return text
end

local function build(player: Player, root: BasePart): View
	local folder = Instance.new("Folder")
	folder.Name = "EldoriaTutorial"

	local function newPart(name: string, parent: Instance): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1 -- hidden until step() shows the chevron
		part.Parent = parent
		return part
	end
	local bars: { Part } = table.create(CHEVRONS * 2)
	local unders: { Part } = table.create(CHEVRONS * 2)
	local shownChevrons: { boolean } = table.create(CHEVRONS, false)
	local barLength, thickness = TutorialRules.barLength(1), TutorialRules.BAR_THICKNESS
	local grow = TutorialRules.UNDERLAY_GROW
	for index = 1, CHEVRONS * 2 do
		local under = newPart("GuideChevronShadow", folder)
		under.Size = Vector3.new(barLength + grow, BAR_HEIGHT, thickness + grow)
		under.Material = Enum.Material.SmoothPlastic
		under.Color = UNDERLAY
		unders[index] = under
		local bar = newPart("GuideChevron", folder)
		bar.Size = Vector3.new(barLength, BAR_HEIGHT, thickness)
		bar.Material = Enum.Material.Neon
		bar.Color = ORANGE
		bars[index] = bar
	end
	-- Built once per character: the character and the guide itself are never hit.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character or root.Parent, folder }
	params.RespectCanCollide = true
	params.IgnoreWater = false

	local highlight = Instance.new("Highlight")
	highlight.FillColor = ORANGE
	highlight.FillTransparency = 0.8
	highlight.OutlineColor = ORANGE
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Enabled = false
	highlight.Parent = folder
	folder.Parent = workspace

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaTutorial"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -1
	gui.Enabled = false
	local arrow = Instance.new("Frame")
	arrow.Name = "EdgeArrow"
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(ARROW_WIDTH, ARROW_HEIGHT)
	arrow.BackgroundTransparency = 1
	arrow.Parent = gui
	local glyph = label(arrow, "Arrow", 0, 40, 38)
	local name = label(arrow, "Name", 40, 22, 16)
	gui.Parent = player:WaitForChild("PlayerGui")

	return {
		root = root,
		folder = folder,
		params = params,
		bars = bars,
		unders = unders,
		shown = shownChevrons,
		scale = 1,
		highlight = highlight,
		gui = gui,
		arrow = arrow,
		glyph = glyph,
		name = name,
	}
end

-- Height, normal and "grass" of the ground at (x, z) for the feet at feetY. The first ray starts at head height, so roofs
-- and canopies above are not hit; a hit outside the height window around the feet counts as a miss. A miss gets one
-- retry from a higher origin (uphill slopes), then the answer is flat ground at the estimated feet height.
local function sampleGround(
	current: View,
	x: number,
	z: number,
	rootY: number,
	feetY: number
): (number, Vector3, boolean)
	local hit = workspace:Raycast(Vector3.new(x, rootY + HEAD, z), RAY_DOWN, current.params)
	if hit == nil or not TutorialRules.groundAccepted(hit.Position.Y, feetY, TutorialRules.GROUND_ABOVE) then
		hit = workspace:Raycast(Vector3.new(x, rootY + HEAD + RETRY_RISE, z), RAY_DOWN_HIGH, current.params)
		if
			hit ~= nil
			and not TutorialRules.groundAccepted(hit.Position.Y, feetY, TutorialRules.GROUND_ABOVE_RETRY)
		then
			hit = nil
		end
	end
	if hit == nil then
		return feetY, UP, false
	end
	local normal = hit.Normal
	if normal.Y < MIN_NORMAL_Y then
		normal = UP
	end
	return hit.Position.Y,
		normal,
		hit.Material == Enum.Material.Grass or hit.Material == Enum.Material.LeafyGrass
end

-- Size of all bars for the scale (1, or EMPHASIS_SCALE). Only written when the scale changes.
local function applyScale(current: View, scale: number)
	if current.scale == scale then
		return
	end
	current.scale = scale
	local length, thickness = TutorialRules.barLength(scale), TutorialRules.BAR_THICKNESS * scale
	local grow = TutorialRules.UNDERLAY_GROW
	for index = 1, CHEVRONS * 2 do
		current.bars[index].Size = Vector3.new(length, BAR_HEIGHT, thickness)
		current.unders[index].Size = Vector3.new(length + grow, BAR_HEIGHT, thickness + grow)
	end
end

local function setShown(current: View, chevron: number, shown: boolean)
	if current.shown[chevron] == shown then
		return
	end
	current.shown[chevron] = shown
	local transparency = if shown then 0 else 1
	for side = 1, 2 do
		local index = (chevron - 1) * 2 + side
		current.bars[index].Transparency = transparency
		current.unders[index].Transparency = transparency
	end
end

function TutorialGuide.new(player: Player)
	local self = {}
	local view: View? = nil
	local moving: BasePart? = nil
	local arrowX, arrowY = 0, 0
	local emphasised = false
	local goal = Vector3.zero -- where the target is (the followed part's position while there is one)
	local hideRange: number? = nil -- ground studs within which the chevrons give way; nil = no chevrons

	function self.clear()
		local old = view
		view = nil
		moving = nil
		if old then
			old.folder:Destroy()
			old.gui:Destroy()
		end
	end

	-- Once per frame while something is shown: no Instance and no table is made here.
	function self.step()
		local current = view
		if current == nil then
			return
		end
		local camera = workspace.CurrentCamera
		if current.root.Parent == nil or camera == nil then
			self.clear() -- the character is gone; show() builds it again for the next one
			return
		end
		local followed = moving
		if followed and followed.Parent then
			goal = followed.Position
		end
		local position = goal
		local rootPosition = current.root.Position
		local range = hideRange
		local dx, dz = position.X - rootPosition.X, position.Z - rootPosition.Z
		local distance = math.sqrt(dx * dx + dz * dz)
		local scale = current.scale
		local feetY = rootPosition.Y - FEET
		local steady = GuiService.ReducedMotionEnabled
		local clock = os.clock()
		for chevron = 1, CHEVRONS do
			local shown = range ~= nil and TutorialRules.chevronShown(chevron, distance, range, scale)
			setShown(current, chevron, shown)
			if shown then
				local cx, cz = TutorialRules.chevronCentre(dx, dz, chevron)
				local x, z = rootPosition.X + cx, rootPosition.Z + cz
				local y, normal, grass = sampleGround(current, x, z, rootPosition.Y, feetY)
				local lift = LIFT + (if grass then GRASS_LIFT else 0)
				local level = if steady
					then TutorialRules.STEADY_LEVEL
					else TutorialRules.pulse(clock, chevron)
				local colour = if emphasised
					then ORANGE_STUCK:Lerp(ORANGE_STUCK_BRIGHT, level)
					else ORANGE:Lerp(ORANGE_BRIGHT, level)
				for side = 1, 2 do
					local ox, oz, ax, az =
						TutorialRules.chevronBar(dx, dz, if side == 1 then 1 else -1, scale)
					-- The bar's centre on the plane through the hit with that normal, then along the plane.
					local oy = -(normal.X * ox + normal.Z * oz) / normal.Y
					local base = Vector3.new(x + ox, y + oy, z + oz)
					-- In the plane, keeping the horizontal heading (ax, az): y solves normal . along = 0.
					local axis = Vector3.new(ax, -(normal.X * ax + normal.Z * az) / normal.Y, az).Unit
					local across = axis:Cross(normal)
					local index = (chevron - 1) * 2 + side
					current.unders[index].CFrame =
						CFrame.fromMatrix(base + normal * (lift + UNDER_RISE), axis, normal, across)
					local bar = current.bars[index]
					bar.CFrame = CFrame.fromMatrix(base + normal * (lift + BAR_RISE), axis, normal, across)
					bar.Color = colour
				end
			end
		end
		local _, onScreen = camera:WorldToViewportPoint(position)
		if onScreen then
			current.gui.Enabled = false
			return
		end
		local offset = position - rootPosition
		local look = camera.CFrame.LookVector
		local glyph = ExpeditionNav.arrow(offset.X, offset.Z, look.X, look.Z)
		if current.glyph.Text ~= glyph then
			current.glyph.Text = glyph
		end
		local size = current.gui.AbsoluteSize
		local x, y = TutorialRules.edgePoint(
			offset.X,
			offset.Z,
			look.X,
			look.Z,
			size.X,
			size.Y,
			EDGE_SIDE,
			EDGE_TOP,
			EDGE_BOTTOM
		)
		x, y = math.round(x), math.round(y)
		if x ~= arrowX or y ~= arrowY then
			arrowX, arrowY = x, y
			current.arrow.Position = UDim2.fromOffset(x, y)
		end
		current.gui.Enabled = true
	end

	function self.show(target: Target)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") then
			self.clear()
			return
		end
		local current = view
		if current == nil or current.root ~= root then
			self.clear()
			current = build(player, root)
			view = current
			arrowX, arrowY = -1, -1 -- the new arrow has no position yet
		end
		local shown = current :: View
		moving = target.moving
		goal = if target.moving then target.moving.Position else target.position
		hideRange = TutorialRules.hideRange(target.kind)
		shown.highlight.Adornee = target.model
		shown.highlight.Enabled = target.model ~= nil
		emphasised = target.emphasised
		applyScale(shown, if emphasised then TutorialRules.EMPHASIS_SCALE else 1)
		shown.name.Text = target.name
		self.step()
	end

	return self
end

return TutorialGuide
