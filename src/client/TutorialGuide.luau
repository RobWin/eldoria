--!strict
--[[
	Eldoria - what the mini tutorial shows in the world (issue #443), client presentation only: one small orange arrow on
	the ground at knee height a few studs ahead of the local character, pointing at the target (guard and chest only,
	hidden once the target is within the attack / open range), a Highlight around the target model and an arrow with the
	target's name at the screen edge while the target is out of view. EldoriaFirstSuccess decides what is shown; this
	module only draws it.

	The ground arrow is ONE transparent, anchored, non-colliding, non-queryable, non-touching Part with an AlwaysOnTop
	SurfaceGui on its Top face. On a Top face the canvas runs: right = +X of the part, top edge = -Z of the part, which is
	its LookVector (front). The glyph is an upward "triangle" (tip at the canvas top edge) and the Part is placed with
	CFrame.lookAt(position, target at the same height), so the tip points at the target. Not yet verified in Studio.

	Everything lives in one folder of its own and is destroyed by clear(). The highlighted model is never changed or
	parented to. Without a model (not streamed in) the position alone drives the arrows. step() creates no Instance.

	new(player) -> { show(target), step(), clear() }
	target = { position, model?, moving? (BasePart followed), kind ("guard" | "chest"), name, emphasised }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local TutorialRules = require(Eldoria:WaitForChild("TutorialRules"))

local ORANGE = Color3.fromRGB(255, 150, 60) -- the extraction marker and its chip are cyan, the map beam yellow
local ORANGE_BRIGHT = Color3.fromRGB(255, 205, 130) -- the ground arrow when the player seems stuck
local GROUND_SIZE, GROUND_SIZE_EMPHASISED = 2.5, 3.6 -- studs
local KNEE = 1.5 -- studs below the root part's centre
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
	ground: Part,
	groundGui: SurfaceGui,
	groundGlyph: TextLabel,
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

	local ground = Instance.new("Part")
	ground.Name = "GroundArrow"
	ground.Size = Vector3.new(GROUND_SIZE, 0.1, GROUND_SIZE)
	ground.Transparency = 1
	ground.Anchored = true
	ground.CanCollide = false
	ground.CanQuery = false
	ground.CanTouch = false
	ground.Parent = folder
	local groundGui = Instance.new("SurfaceGui")
	groundGui.Face = Enum.NormalId.Top
	groundGui.AlwaysOnTop = true
	groundGui.LightInfluence = 0
	groundGui.CanvasSize = Vector2.new(100, 100)
	groundGui.Enabled = false
	groundGui.Adornee = ground
	groundGui.Parent = ground
	local groundGlyph = Instance.new("TextLabel")
	groundGlyph.Name = "Tip"
	groundGlyph.BackgroundTransparency = 1
	groundGlyph.Size = UDim2.fromScale(1, 1)
	groundGlyph.Font = Enum.Font.GothamBold
	groundGlyph.Text = "\u{25B2}" -- tip up = canvas top edge = the Part's LookVector
	groundGlyph.TextScaled = true
	groundGlyph.TextColor3 = ORANGE
	groundGlyph.TextStrokeTransparency = 0.2
	groundGlyph.Parent = groundGui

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
		ground = ground,
		groundGui = groundGui,
		groundGlyph = groundGlyph,
		highlight = highlight,
		gui = gui,
		arrow = arrow,
		glyph = glyph,
		name = name,
	}
end

function TutorialGuide.new(player: Player)
	local self = {}
	local view: View? = nil
	local moving: BasePart? = nil
	local arrowX, arrowY = 0, 0
	local goal = Vector3.zero -- where the target is (the followed part's position while there is one)
	local hideRange: number? = nil -- ground studs within which the ground arrow gives way; nil = no ground arrow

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
		local shown, ahead, side = false, 0, 0
		if range then
			shown, ahead, side =
				TutorialRules.arrowOffset(position.X - rootPosition.X, position.Z - rootPosition.Z, range)
		end
		if shown then
			local at = Vector3.new(rootPosition.X + ahead, rootPosition.Y - KNEE, rootPosition.Z + side)
			current.ground.CFrame = CFrame.lookAt(at, Vector3.new(position.X, at.Y, position.Z))
		end
		if current.groundGui.Enabled ~= shown then
			current.groundGui.Enabled = shown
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
		local size = if target.emphasised then GROUND_SIZE_EMPHASISED else GROUND_SIZE
		if shown.ground.Size.X ~= size then
			shown.ground.Size = Vector3.new(size, 0.1, size)
			shown.groundGlyph.TextColor3 = if target.emphasised then ORANGE_BRIGHT else ORANGE
		end
		shown.name.Text = target.name
		self.step()
	end

	return self
end

return TutorialGuide
