--!strict
--[[
	Eldoria - what the mini tutorial shows in the world (issue #443), client presentation only: a beam from the local
	character to the target, a Highlight around the target model and an arrow with the target's name at the screen edge
	while the target is out of view. EldoriaFirstSuccess decides what is shown; this module only draws it.

	Everything lives in one folder of its own (plus one Attachment in the character's root part) and is destroyed by
	clear(). The highlighted model is never changed or parented to. Without a model (not streamed in) the position alone
	drives the beam and the arrow.

	new(player) -> { show(target), step(), clear() }
	target = { position, model?, moving? (BasePart followed by the beam), name, emphasised }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local TutorialRules = require(Eldoria:WaitForChild("TutorialRules"))

local ORANGE = Color3.fromRGB(255, 150, 60) -- the extraction marker and its chip are cyan, the map beam yellow
local BEAM_WIDTH, BEAM_WIDTH_EMPHASISED = 0.35, 0.8
local ARROW_WIDTH, ARROW_HEIGHT = 130, 62
-- Margins of the arrow's box: clear of the mission card, the run chip and the toasts above and of the hotbar below.
local EDGE_SIDE, EDGE_TOP, EDGE_BOTTOM = 80, 210, 170

export type Target = {
	position: Vector3,
	model: Model?,
	moving: BasePart?,
	name: string,
	emphasised: boolean,
}

type View = {
	root: BasePart,
	folder: Folder,
	origin: Attachment,
	spot: Part,
	beam: Beam,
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

	local spot = Instance.new("Part")
	spot.Name = "Target"
	spot.Size = Vector3.one
	spot.Transparency = 1
	spot.Anchored = true
	spot.CanCollide = false
	spot.CanQuery = false
	spot.CanTouch = false
	spot.Parent = folder
	local goal = Instance.new("Attachment")
	goal.Parent = spot
	local origin = Instance.new("Attachment")
	origin.Name = "EldoriaTutorialBeam"
	origin.Position = Vector3.new(0, -1, 0)
	origin.Parent = root

	local beam = Instance.new("Beam")
	beam.Attachment0 = origin
	beam.Attachment1 = goal
	beam.Color = ColorSequence.new(ORANGE)
	beam.FaceCamera = true
	beam.LightEmission = 0.8
	beam.Segments = 1
	beam.Transparency = NumberSequence.new(0.35)
	beam.Parent = folder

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
		origin = origin,
		spot = spot,
		beam = beam,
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

	function self.clear()
		local old = view
		view = nil
		moving = nil
		if old then
			old.origin:Destroy()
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
			current.spot.Position = followed.Position
		end
		local position = current.spot.Position
		local _, onScreen = camera:WorldToViewportPoint(position)
		if onScreen then
			current.gui.Enabled = false
			return
		end
		local offset = position - current.root.Position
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
		shown.spot.Position = if target.moving then target.moving.Position else target.position
		shown.highlight.Adornee = target.model
		shown.highlight.Enabled = target.model ~= nil
		local width = if target.emphasised then BEAM_WIDTH_EMPHASISED else BEAM_WIDTH
		shown.beam.Width0 = width
		shown.beam.Width1 = width
		shown.name.Text = target.name
		self.step()
	end

	return self
end

return TutorialGuide
