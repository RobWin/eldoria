--[[
	Eldoria – openable door and shutter animation (client presentation only).

	For each Model tagged "EldoriaOpenable" (docs/OPENABLES.md) the Leaf parts swing around their "Hinge"
	attachment (or slide along its Z axis, attribute SlideDistance) when the server's "Open" attribute changes. On join or stream-in the current state is applied
	without a tween. A new change cancels the running tween; tag removal disconnects everything. No remotes.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local TAG = "EldoriaOpenable"
local DEFAULT_ANGLE = 90
local DEFAULT_SECONDS = 0.4

type Leaf = { part: BasePart, closed: CFrame, hinge: CFrame, sign: number, slide: number? }
type Bound = { model: Model, leaves: { Leaf }, tweens: { Tween }, connection: RBXScriptConnection }

local bound: { [Model]: Bound } = {}

local function openedCFrame(leaf: Leaf, angle: number): CFrame
	local pivot = leaf.closed * leaf.hinge
	if leaf.slide then
		return pivot * CFrame.new(0, 0, leaf.slide) * leaf.hinge:Inverse()
	end
	return pivot * CFrame.Angles(0, math.rad(angle * leaf.sign), 0) * leaf.hinge:Inverse()
end

local function cancel(entry: Bound)
	for _, tween in ipairs(entry.tweens) do
		tween:Cancel()
	end
	table.clear(entry.tweens)
end

local function apply(entry: Bound, animate: boolean)
	cancel(entry)
	local open = entry.model:GetAttribute("Open") == true
	local angle = tonumber(entry.model:GetAttribute("OpenAngle")) or DEFAULT_ANGLE
	local seconds = tonumber(entry.model:GetAttribute("OpenSeconds")) or DEFAULT_SECONDS
	for _, leaf in ipairs(entry.leaves) do
		if leaf.part.Parent == nil then
			continue
		end
		local target = if open then openedCFrame(leaf, angle) else leaf.closed
		if animate and seconds > 0 then
			local tween = TweenService:Create(
				leaf.part,
				TweenInfo.new(seconds, Enum.EasingStyle.Quad),
				{ CFrame = target }
			)
			table.insert(entry.tweens, tween)
			tween:Play()
		else
			leaf.part.CFrame = target
		end
	end
end

local function collect(model: Model): { Leaf }
	local found = {}
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant.Name:sub(1, 4) == "Leaf" then
			local attachment = descendant:FindFirstChild("Hinge")
			local sign = descendant:GetAttribute("HingeSign")
			table.insert(found, {
				part = descendant,
				closed = descendant.CFrame,
				hinge = if attachment and attachment:IsA("Attachment")
					then attachment.CFrame
					else CFrame.new(),
				sign = if sign == -1 then -1 else 1,
				slide = tonumber(descendant:GetAttribute("SlideDistance")),
			})
		end
	end
	return found
end

local function bind(instance: Instance)
	if not instance:IsA("Model") or bound[instance] then
		return
	end
	local model = instance
	local entry: Bound = {
		model = model,
		leaves = collect(model),
		tweens = {},
		connection = model:GetAttributeChangedSignal("Open"):Connect(function()
			apply(bound[model], true)
		end),
	}
	bound[model] = entry
	apply(entry, false)
end

local function unbind(instance: Instance)
	local entry = bound[instance :: Model]
	if entry == nil then
		return
	end
	bound[instance :: Model] = nil
	entry.connection:Disconnect()
	cancel(entry)
	-- A streamed-out leaf can come back with the pose the client left it in; the next
	-- bind reads that pose as "closed", so put it back first.
	for _, leaf in ipairs(entry.leaves) do
		leaf.part.CFrame = leaf.closed
	end
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(bind)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(unbind)
for _, instance in ipairs(CollectionService:GetTagged(TAG)) do
	bind(instance)
end
