--!strict
--[[
	May this player use this container from where he stands? The one answer for opening (EldoriaDoors, models with
	Doorway = false) and for searching and every single grant (LootContainerService). Line of sight from the head for all
	containers; a container in a house also needs the player in its room and on its front side, a hand-placed one
	(PlacedContainers) on its front side.
	Fail closed: a container nobody registered, a missing body part or an odd position is refused.
	The prompts stay visible on the client; whoever is refused gets the message of the reason.
]]

export type Room = { x0: number, x1: number, z0: number, z1: number, y: number }
export type Site = {
	frame: CFrame, -- middle of the closed container
	size: Vector3,
	-- Direction of the front in `frame`. With it the player must stand on that side, in a house or not. Without it only a
	-- house container has a front (+Z), a treasure chest has none.
	front: Vector3?,
	house: { frame: CFrame, room: Room }?, -- room: free floor between the walls, in the frame of the house
}
-- The first solid part on the way, or nil. `ignored`: instances whose descendants do not count.
export type Cast = (origin: Vector3, direction: Vector3, ignored: { Instance }) -> Instance?

local ContainerAccess = {}

ContainerAccess.MESSAGES = {
	sight = "Da ist etwas im Weg. Stell dich direkt davor!",
	outside = "Von außen geht das nicht. Geh hinein und stell dich davor!",
	front = "Stell dich vor die Vorderseite!",
}

local MAX_HEAD_DISTANCE = 6 -- studs between root and head; more is not a body
local MAX_CHARACTERS = 12 -- characters one look may pass
local ROOM_HEIGHT = 12

-- Strong keys on purpose (a weak Instance key can vanish while the part is in the world). Containers are placed once per
-- server start and their number is capped.
local sites: { [Instance]: Site } = {}

function ContainerAccess.register(container: Instance, site: Site)
	sites[container] = site
end

-- A container that is removed from the world (a one-time chest) leaves the registry too.
function ContainerAccess.unregister(container: Instance)
	sites[container] = nil
end

local function worldCast(origin: Vector3, direction: Vector3, ignored: { Instance }): Instance?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local hit = workspace:Raycast(origin, direction, params)
	return if hit then hit.Instance else nil
end

local function characterOf(part: Instance): Instance?
	local at = part.Parent
	while at do
		if at:IsA("Model") and at:FindFirstChildOfClass("Humanoid") then
			return at
		end
		at = at.Parent
	end
	return nil
end

local function sees(from: Vector3, to: Vector3, container: Instance, character: Instance, cast: Cast): boolean
	local ignored = { container, character }
	for _ = 1, MAX_CHARACTERS do
		local hit = cast(from, to - from, ignored)
		if hit == nil then
			return true
		end
		local other = characterOf(hit)
		if other == nil then
			return false
		end
		table.insert(ignored, other)
	end
	return false
end

-- nil = allowed, otherwise the message for the player. `cast` is only for tests.
function ContainerAccess.refusal(player: any, container: Instance, cast: Cast?): string?
	local messages = ContainerAccess.MESSAGES
	local site = sites[container]
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local head = character and character:FindFirstChild("Head")
	if not (site and root and head and root:IsA("BasePart") and head:IsA("BasePart")) then
		return messages.sight
	end
	-- Written so that NaN is refused too.
	if not ((head.CFrame.Position - root.CFrame.Position).Magnitude <= MAX_HEAD_DISTANCE) then
		return messages.sight
	end
	local house = site.house
	if house then
		local at = house.frame:PointToObjectSpace(root.CFrame.Position)
		local room = house.room
		if
			not (
				at.X >= room.x0
				and at.X <= room.x1
				and at.Z >= room.z0
				and at.Z <= room.z1
				and at.Y >= room.y
				and at.Y <= room.y + ROOM_HEIGHT
			)
		then
			return messages.outside
		end
	end
	local front = site.front or (if house then Vector3.new(0, 0, 1) else nil)
	if front then
		local unit, size = front.Unit, site.size
		local depth = math.abs(unit.X) * size.X + math.abs(unit.Y) * size.Y + math.abs(unit.Z) * size.Z
		if not (site.frame:PointToObjectSpace(root.CFrame.Position):Dot(unit) >= depth / 2) then
			return messages.front
		end
	end
	-- The middle or a point below the top: a stool or uneven ground in front does not hide a container.
	for _, height in ipairs({ 0, 0.4 }) do
		local target = site.frame:PointToWorldSpace(Vector3.new(0, site.size.Y * height, 0))
		if sees(head.CFrame.Position, target, container, character, cast or worldCast) then
			return nil
		end
	end
	return messages.sight
end

return ContainerAccess
