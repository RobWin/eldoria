--!strict
-- Studio-only TEST SHOP cape on the avatar (docs/PLAYTEST-SHOP.md). Cosmetic only, display only: it
-- writes nothing back and no rule depends on it.
-- Plain welded Parts in one Folder under the character, NOT an Accessory: EldoriaRaceSystem destroys
-- Accessories and direct child parts named in its REMOVABLE_PARTS, so these names must stay clear of
-- that list (a test derives the list from the race code). The race code also recolours every BasePart,
-- hence the caller rebuilds on spawn and on every change of the character attribute EldoriaAppearanceRev.
-- The part table is plain data; Instances are only touched inside build/remove.

export type PartSpec = {
	name: string,
	width: number, -- fraction of the torso width
	height: number,
	depth: number,
	y: number, -- centre, relative to the torso centre
	gap: number, -- distance behind the torso's back face
	color: { number },
}

local DevShopCape = {}

DevShopCape.FOLDER = "DevShopCape"

DevShopCape.PARTS = {
	{
		name = "TestCapeCollar",
		width = 1.05,
		height = 0.35,
		depth = 0.3,
		y = 0.65,
		gap = 0,
		color = { 120, 35, 38 },
	},
	{
		name = "TestCapeBody",
		width = 0.95,
		height = 2.6,
		depth = 0.12,
		y = -0.75,
		gap = 0.12,
		color = { 150, 45, 45 },
	},
	{
		name = "TestCapeHem",
		width = 1.0,
		height = 0.2,
		depth = 0.14,
		y = -2.1,
		gap = 0.14,
		color = { 180, 60, 55 },
	},
} :: { PartSpec }

local function torsoOf(character: Instance): BasePart?
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if torso ~= nil and torso:IsA("BasePart") then
		return torso
	end
	return nil
end

function DevShopCape.remove(character: Instance)
	local old = character:FindFirstChild(DevShopCape.FOLDER)
	if old ~= nil then
		old:Destroy()
	end
end

-- Rebuilds from scratch (never skips as "unchanged"): visible false only removes.
function DevShopCape.refresh(character: Instance, visible: boolean): boolean
	DevShopCape.remove(character)
	if not visible then
		return false
	end
	local torso = torsoOf(character)
	if torso == nil then
		return false
	end
	local folder = Instance.new("Folder")
	folder.Name = DevShopCape.FOLDER
	for _, spec in DevShopCape.PARTS do
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Size = Vector3.new(torso.Size.X * spec.width, spec.height, spec.depth)
		part.Color = Color3.fromRGB(spec.color[1], spec.color[2], spec.color[3])
		part.Material = Enum.Material.Fabric
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		-- The character's back is +Z in torso space.
		local offset = CFrame.new(0, spec.y, torso.Size.Z / 2 + spec.gap + spec.depth / 2)
		part.CFrame = torso.CFrame * offset
		local weld = Instance.new("Weld")
		weld.Part0 = torso
		weld.Part1 = part
		weld.C0 = offset
		weld.Parent = part
		part.Parent = folder
	end
	folder.Parent = character
	return true
end

return DevShopCape
