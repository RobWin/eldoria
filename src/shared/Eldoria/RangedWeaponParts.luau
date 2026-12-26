--!strict
-- Prototype geometry of the ranged weapons (pure numbers; no requires, no Roblox services), keyed by ItemData
-- weaponType. EldoriaServer.makeToolInstance builds these parts while a ranged item has neither an approved template
-- nor a code mesh. Deliberately NOT WeaponDefs rows: those are the loot/catalog source and ranged weapons never drop.
-- STATUS: placeholder shapes, checked by numbers only (tests/shared/RangedWeaponPartsCases.luau), never seen in Studio.
--
-- Handle frame (WeaponGrips pitch 0): -Z = shooting direction, +Y = up while the arm points forward, +X = right. Part 1
-- is the Handle at the origin; the fist holds it at z = WeaponGrips gripPosZ. A part's CFrame is
-- Handle * CFrame.new(position) * CFrame.fromEulerAnglesYXZ(rotation in degrees). WeaponGrips.byType has no roll, so
-- the limb and string directions come from the part rotations and positions here.

export type Vec = { x: number, y: number, z: number }
export type Part = {
	name: string,
	size: Vec, -- studs
	position: Vec, -- part centre in the Handle frame, studs
	rotation: Vec, -- Euler YXZ, degrees
	color: { r: number, g: number, b: number }, -- 0..255
	material: string, -- Enum.Material name
}

local DARK_WOOD = { r = 74, g = 48, b = 30 }
local GRIP_WRAP = { r = 48, g = 32, b = 24 }
local LIGHT_STRING = { r = 236, g = 228, b = 205 }

local function part(
	name: string,
	size: Vec,
	position: Vec,
	rotation: Vec?,
	color: any,
	material: string
): Part
	return {
		name = name,
		size = size,
		position = position,
		rotation = rotation or { x = 0, y = 0, z = 0 },
		color = color,
		material = material,
	}
end

local RangedWeaponParts = {}

RangedWeaponParts.byType = {
	-- About 4.1 studs tall and 0.65 deep. Each limb runs from the grip up/down and back toward the archer (+Z), the tips
	-- bend further; the string joins the tips behind the grip.
	bow = {
		part("Handle", { x = 0.25, y = 0.75, z = 0.3 }, { x = 0, y = 0, z = 0 }, nil, GRIP_WRAP, "Wood"),
		part(
			"UpperLimb",
			{ x = 0.2, y = 1.5, z = 0.14 },
			{ x = 0, y = 1, z = 0.15 },
			{ x = 12.1, y = 0, z = 0 },
			DARK_WOOD,
			"Wood"
		),
		part(
			"LowerLimb",
			{ x = 0.2, y = 1.5, z = 0.14 },
			{ x = 0, y = -1, z = 0.15 },
			{ x = -12.1, y = 0, z = 0 },
			DARK_WOOD,
			"Wood"
		),
		part(
			"UpperTip",
			{ x = 0.14, y = 0.4, z = 0.1 },
			{ x = 0, y = 1.85, z = 0.375 },
			{ x = 26.6, y = 0, z = 0 },
			DARK_WOOD,
			"Wood"
		),
		part(
			"LowerTip",
			{ x = 0.14, y = 0.4, z = 0.1 },
			{ x = 0, y = -1.85, z = 0.375 },
			{ x = -26.6, y = 0, z = 0 },
			DARK_WOOD,
			"Wood"
		),
		part(
			"String",
			{ x = 0.05, y = 3.9, z = 0.05 },
			{ x = 0, y = 0, z = 0.45 },
			nil,
			LIGHT_STRING,
			"Fabric"
		),
	},
	-- About 3 studs long and 2.4 wide. The stock is the Handle; the prod limbs run sideways and back from the nose, the
	-- string crosses the stock on top.
	crossbow = {
		part("Handle", { x = 0.3, y = 0.35, z = 2.8 }, { x = 0, y = 0, z = 0 }, nil, DARK_WOOD, "Wood"),
		part("Nose", { x = 0.4, y = 0.4, z = 0.3 }, { x = 0, y = 0.1, z = -1.45 }, nil, GRIP_WRAP, "Wood"),
		part(
			"RightLimb",
			{ x = 1.2, y = 0.16, z = 0.14 },
			{ x = 0.65, y = 0.22, z = -1.2 },
			{ x = 0, y = -20, z = 0 },
			DARK_WOOD,
			"Wood"
		),
		part(
			"LeftLimb",
			{ x = 1.2, y = 0.16, z = 0.14 },
			{ x = -0.65, y = 0.22, z = -1.2 },
			{ x = 0, y = 20, z = 0 },
			DARK_WOOD,
			"Wood"
		),
		part(
			"String",
			{ x = 2.4, y = 0.05, z = 0.05 },
			{ x = 0, y = 0.22, z = -1 },
			nil,
			LIGHT_STRING,
			"Fabric"
		),
	},
} :: { [string]: { Part } }

-- The part list of a ranged weaponType (shared table, do not mutate), or nil for anything else.
function RangedWeaponParts.get(weaponType: any): { Part }?
	return if type(weaponType) == "string" then RangedWeaponParts.byType[weaponType] else nil
end

-- Handle and String of a bow with a mesh: the prototype parts with the string at stringZ, stringLength long. The mesh
-- replaces the limbs (EldoriaServer.buildMeshBow).
function RangedWeaponParts.forMeshBow(stringZ: number, stringLength: number): { Part }
	local parts = {}
	for _, spec in ipairs(RangedWeaponParts.byType.bow) do
		if spec.name == "Handle" then
			table.insert(parts, spec)
		elseif spec.name == "String" then
			local rest = table.clone(spec)
			rest.size = { x = spec.size.x, y = stringLength, z = spec.size.z }
			rest.position = { x = spec.position.x, y = spec.position.y, z = stringZ }
			table.insert(parts, rest)
		end
	end
	return parts
end

return RangedWeaponParts
