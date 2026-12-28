--[[
	Eldoria – Creature Factory
	Reusable visual templates for all playable races and creatures.
	Follows the Art Direction document (ServerStorage.EldoriaArtDirection):
	stylized medieval high-fantasy, rounded geometry, natural colors,
	modular appearance kept separate from gameplay statistics.

	API:
		CreatureFactory.ApplyRaceAppearance(character, raceId)
			Dresses an R15 player character for the given race.
		CreatureFactory.BuildEnemy(typeId, variant, position)
			Returns a Model with HumanoidRootPart + Humanoid + visuals.
			The caller sets stats, attributes and AI (appearance is stat-free).
]]

local CreatureFactory = {}

-- ========================= HELPERS =========================

local function part(props)
	local p = Instance.new(props.Shape == "Wedge" and "WedgePart" or "Part")
	p.Name = props.Name or "Part"
	p.Size = props.Size
	p.Color = props.Color
	p.Material = props.Material or Enum.Material.SmoothPlastic
	p.CanCollide = props.CanCollide or false
	p.Massless = true
	p.CastShadow = false
	if props.Shape == "Ball" then
		p.Shape = Enum.PartType.Ball
	elseif props.Shape == "Cylinder" then
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(props.Size.Z, props.Size.X, props.Size.Y) -- cylinders lie on X axis
	end
	if props.CFrame then
		p.CFrame = props.CFrame
	end
	if props.Transparency then
		p.Transparency = props.Transparency
	end
	p.Parent = props.Parent
	return p
end

local function weldTo(anchor, p)
	local w = Instance.new("WeldConstraint")
	w.Part0 = anchor
	w.Part1 = p
	w.Parent = p
end

-- Attach a decorative part to a character body part (for R15 player dressing)
local function attach(character, bodyPartName, props)
	local bodyPart = character:FindFirstChild(bodyPartName)
	if not bodyPart then
		return nil
	end
	local p = part(props)
	p.CFrame = bodyPart.CFrame * (props.Offset or CFrame.new())
	p.Parent = character
	weldTo(bodyPart, p)
	return p
end

-- Simple two-tone face: eyes (+ optional mouth)
local function addFace(head, cf, eyeColor, opts)
	opts = opts or {}
	for _, xoff in ipairs({ -0.35, 0.35 }) do
		part({
			Name = "Eye",
			Shape = "Ball",
			Size = Vector3.new(0.3, 0.3, 0.3),
			Color = eyeColor,
			Material = Enum.Material.SmoothPlastic,
			CFrame = cf * CFrame.new(xoff, 0.1, -head.Size.Z / 2 - 0.05),
			Parent = head.Parent,
		})
	end
	if opts.Mouth then
		part({
			Name = "Mouth",
			Size = Vector3.new(0.5, 0.12, 0.12),
			Color = Color3.fromRGB(60, 40, 40),
			Material = Enum.Material.SmoothPlastic,
			CFrame = cf * CFrame.new(0, -0.35, -head.Size.Z / 2 - 0.05),
			Parent = head.Parent,
		})
	end
end

-- Welds every visual part to the animatable Body (flat star of WeldConstraints); the invisible root
-- and the Body itself are skipped (Body is joined to the root by the "Root" Motor6D), and so is every part that
-- joinWeaponArm has already jointed: a rigid weld to Body would lock the weapon arm.
local function weldAll(model, root, body)
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= root and p ~= body then
			if not p:FindFirstChildOfClass("Motor6D") and not p:FindFirstChildOfClass("WeldConstraint") then
				weldTo(body, p)
			end
		end
	end
end

-- Joins the weapon arm to Body by the Motor6D "WeaponArm" (parented to the arm) and welds the built-in weapon parts
-- to the arm. The pivot is the upper end of the arm. The joint frame has the orientation of Body (C1 absorbs the
-- 90 degree roll of the arm cylinder), so a positive X rotation of Transform raises the hanging arm forward (-Z).
-- Rest pose (Transform = identity) = the frames set by the builder. rig: see buildSmallHumanoid.
local function joinWeaponArm(body, rig)
	local arm = rig.arm
	local shoulder = body.CFrame:ToObjectSpace(arm.CFrame).Position + Vector3.new(0, arm.Size.X / 2, 0)
	local joint = Instance.new("Motor6D")
	joint.Name = "WeaponArm"
	joint.Part0 = body
	joint.Part1 = arm
	joint.C0 = CFrame.new(shoulder)
	joint.C1 = arm.CFrame:Inverse() * body.CFrame * joint.C0
	joint.Parent = arm
	for _, weaponPart in ipairs(rig.weaponParts) do
		weldTo(arm, weaponPart)
	end
end

-- ========================= RACE APPEARANCE (R15 PLAYERS) =========================

local HAIR_COLORS = {
	Silver = Color3.fromRGB(200, 205, 210),
	Blonde = Color3.fromRGB(214, 178, 110),
	Brown = Color3.fromRGB(90, 62, 38),
	Black = Color3.fromRGB(35, 30, 28),
	Red = Color3.fromRGB(140, 62, 32),
	Gray = Color3.fromRGB(130, 128, 125),
}

local RACE_LOOKS = {
	Elf = {
		Skin = Color3.fromRGB(238, 219, 198),
		Cloth = Color3.fromRGB(74, 105, 66), -- forest green tunic
		Leather = Color3.fromRGB(94, 70, 46),
		Accent = Color3.fromRGB(196, 160, 84), -- gold
		Hair = { "Silver", "Blonde", "Brown" },
	},
	Dwarf = {
		Skin = Color3.fromRGB(228, 183, 145),
		Cloth = Color3.fromRGB(112, 78, 46), -- brown leather
		Leather = Color3.fromRGB(94, 70, 46),
		Accent = Color3.fromRGB(158, 116, 62), -- bronze
		Hair = { "Brown", "Red", "Gray" },
	},
	Human = {
		Skin = Color3.fromRGB(232, 197, 166),
		Cloth = Color3.fromRGB(70, 90, 130), -- blue tunic
		Leather = Color3.fromRGB(94, 70, 46),
		Accent = Color3.fromRGB(160, 165, 172), -- steel
		Hair = { "Brown", "Black", "Blonde" },
	},
	Orc = {
		Skin = Color3.fromRGB(112, 132, 78), -- olive green
		Cloth = Color3.fromRGB(86, 74, 58), -- rugged leather
		Leather = Color3.fromRGB(70, 58, 46),
		Accent = Color3.fromRGB(110, 112, 118), -- iron
		Hair = { "Black", "Brown" },
	},
}

-- The procedural hair cap, also used for a chosen dwarf hair colour (EldoriaRaceSystem refreshLook).
function CreatureFactory.AttachHair(character, color)
	return attach(character, "Head", {
		Name = "Hair",
		Shape = "Ball",
		Size = Vector3.new(1.15, 0.8, 1.1),
		Color = color,
		Material = Enum.Material.Fabric,
		Offset = CFrame.new(0, 0.32, 0.08),
	})
end

function CreatureFactory.ApplyRaceAppearance(character, raceId)
	local look = RACE_LOOKS[raceId]
	if not look then
		return
	end

	local hairColor = HAIR_COLORS[look.Hair[math.random(#look.Hair)]]

	-- Clean off default avatar clothing / accessories, then recolor the body
	for _, d in ipairs(character:GetDescendants()) do
		if
			d:IsA("Accessory")
			or d:IsA("CharacterMesh")
			or d:IsA("Shirt")
			or d:IsA("Pants")
			or d:IsA("ShirtGraphic")
		then
			d:Destroy()
		elseif
			d:IsA("BasePart")
			and d.Name ~= "HumanoidRootPart"
			and not d:FindFirstAncestorOfClass("Tool") -- a change of race may happen with a tool in hand
		then
			d.Color = look.Skin
			d.Material = Enum.Material.SmoothPlastic
		end
	end
	task.wait() -- let destroyed instances clear before dressing

	local head = character:FindFirstChild("Head")
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if not head or not torso then
		return
	end

	-- Underclothes: shirt and shorts in cloth color, lower legs and feet bare (skin)
	torso.Color = look.Cloth
	for _, legName in ipairs({
		"LowerTorso",
		"LeftUpperLeg",
		"RightUpperLeg",
		"LeftLowerLeg",
		"RightLowerLeg",
		"LeftFoot",
		"RightFoot",
	}) do
		local leg = character:FindFirstChild(legName)
		if leg then
			leg.Color = (legName:find("LowerLeg") or legName:find("Foot")) and look.Skin or look.Cloth
		end
	end
	for _, armName in ipairs({
		"LeftUpperArm",
		"RightUpperArm",
		"LeftLowerArm",
		"RightLowerArm",
		"LeftHand",
		"RightHand",
	}) do
		local arm = character:FindFirstChild(armName)
		if arm then
			arm.Color = look.Skin
		end
	end

	-- Hair cap
	CreatureFactory.AttachHair(character, hairColor)

	if raceId == "Elf" then
		-- Long hair down the back
		attach(character, "Head", {
			Name = "LongHair",
			Size = Vector3.new(0.9, 1.9, 0.5),
			Color = hairColor,
			Material = Enum.Material.Fabric,
			Offset = CFrame.new(0, -0.55, 0.42),
		})
		-- Pointed ears
		for _, side in ipairs({ -1, 1 }) do
			attach(character, "Head", {
				Name = "ElfEar",
				Shape = "Wedge",
				Size = Vector3.new(0.18, 0.55, 0.35),
				Color = look.Skin,
				Material = Enum.Material.SmoothPlastic,
				Offset = CFrame.new(side * 0.62, 0.1, 0.12)
					* CFrame.Angles(0, side * math.rad(90), math.rad(35)),
			})
		end
		-- Elegant cloak
		attach(character, "UpperTorso", {
			Name = "Cloak",
			Size = Vector3.new(1.6, 2.4, 0.25),
			Color = Color3.fromRGB(58, 82, 60),
			Material = Enum.Material.Fabric,
			Offset = CFrame.new(0, -0.35, 0.65),
		})
		-- Golden circlet
		attach(character, "Head", {
			Name = "Circlet",
			Shape = "Cylinder",
			Size = Vector3.new(0.9, 1.22, 1.22),
			Color = look.Accent,
			Material = Enum.Material.Metal,
			Offset = CFrame.new(0, 0.42, 0) * CFrame.Angles(0, 0, math.rad(90)),
		})
	elseif raceId == "Dwarf" then
		-- Thick braided beard
		attach(character, "Head", {
			Name = "Beard",
			Size = Vector3.new(0.95, 1.15, 0.55),
			Color = hairColor,
			Material = Enum.Material.Fabric,
			Offset = CFrame.new(0, -0.62, -0.38),
		})
		-- Beard braid tip
		attach(character, "Head", {
			Name = "BeardBraid",
			Size = Vector3.new(0.3, 0.6, 0.3),
			Color = hairColor,
			Material = Enum.Material.Fabric,
			Offset = CFrame.new(0, -1.35, -0.35),
		})
		-- Iron shoulder pauldrons
		for _, side in ipairs({ -1, 1 }) do
			attach(character, "UpperTorso", {
				Name = "Pauldron",
				Shape = "Ball",
				Size = Vector3.new(1.0, 0.7, 1.0),
				Color = look.Accent,
				Material = Enum.Material.Metal,
				Offset = CFrame.new(side * 0.95, 0.75, 0),
			})
		end
		-- Wide belt with bronze buckle
		attach(character, "UpperTorso", {
			Name = "Belt",
			Size = Vector3.new(1.9, 0.35, 1.3),
			Color = look.Leather,
			Material = Enum.Material.Leather,
			Offset = CFrame.new(0, -1.05, 0),
		})
	elseif raceId == "Human" then
		-- Short practical hair + hood-down cloak + belt
		attach(character, "UpperTorso", {
			Name = "Cloak",
			Size = Vector3.new(1.7, 2.5, 0.28),
			Color = Color3.fromRGB(96, 78, 58),
			Material = Enum.Material.Fabric,
			Offset = CFrame.new(0, -0.4, 0.68),
		})
		attach(character, "UpperTorso", {
			Name = "Belt",
			Size = Vector3.new(1.85, 0.32, 1.25),
			Color = look.Leather,
			Material = Enum.Material.Leather,
			Offset = CFrame.new(0, -1.02, 0),
		})
		-- Steel shoulder guard on one side (asymmetry reads as adventurer)
		attach(character, "UpperTorso", {
			Name = "ShoulderGuard",
			Shape = "Ball",
			Size = Vector3.new(0.95, 0.6, 0.95),
			Color = look.Accent,
			Material = Enum.Material.Metal,
			Offset = CFrame.new(0.95, 0.72, 0),
		})
	elseif raceId == "Orc" then
		-- Pronounced eyebrows
		for _, side in ipairs({ -1, 1 }) do
			attach(character, "Head", {
				Name = "Brow",
				Size = Vector3.new(0.4, 0.14, 0.14),
				Color = hairColor,
				Material = Enum.Material.Fabric,
				Offset = CFrame.new(side * 0.3, 0.22, -0.5),
			})
			-- Small visible tusks pointing up from the lower jaw
			attach(character, "Head", {
				Name = "Tusk",
				Shape = "Cylinder",
				Size = Vector3.new(0.16, 0.16, 0.42),
				Color = Color3.fromRGB(225, 218, 200),
				Material = Enum.Material.SmoothPlastic,
				Offset = CFrame.new(side * 0.28, -0.42, -0.48)
					* CFrame.Angles(0, math.rad(90), 0)
					* CFrame.Angles(math.rad(25), 0, 0),
			})
		end
		-- Dark braided hair
		attach(character, "Head", {
			Name = "Braid",
			Size = Vector3.new(0.35, 1.5, 0.35),
			Color = hairColor,
			Material = Enum.Material.Fabric,
			Offset = CFrame.new(0.35, -0.5, 0.45),
		})
		-- Fur-trimmed iron pauldrons
		for _, side in ipairs({ -1, 1 }) do
			attach(character, "UpperTorso", {
				Name = "FurPauldron",
				Shape = "Ball",
				Size = Vector3.new(1.15, 0.75, 1.15),
				Color = Color3.fromRGB(120, 100, 78),
				Material = Enum.Material.Fabric,
				Offset = CFrame.new(side * 1.0, 0.75, 0),
			})
			attach(character, "UpperTorso", {
				Name = "IronPauldron",
				Shape = "Ball",
				Size = Vector3.new(0.95, 0.6, 0.95),
				Color = look.Accent,
				Material = Enum.Material.Metal,
				Offset = CFrame.new(side * 1.0, 0.5, 0),
			})
		end
	end
end

-- ========================= ENEMY BUILDERS =========================

-- Each builder receives (model, root, variant) and adds all visual parts
-- relative to root. The root part doubles as the torso where sensible.

local function buildQuadruped(model, root, cfg)
	-- cfg: FurColor, BellyColor, HeadColor, Snout, Ears, Tail, Tusks
	root.Color = cfg.FurColor
	root.Material = Enum.Material.Fabric
	local headCF = root.CFrame * CFrame.new(0, root.Size.Y * 0.35, -root.Size.Z / 2 - 0.55)
	local _head = part({
		Name = "Head",
		Shape = "Ball",
		Size = Vector3.new(1.3, 1.2, 1.3),
		Color = cfg.HeadColor,
		Material = Enum.Material.Fabric,
		CFrame = headCF,
		Parent = model,
	})
	-- Snout
	if cfg.Snout then
		part({
			Name = "Snout",
			Shape = "Cylinder",
			Size = Vector3.new(0.55, 0.5, 0.5),
			Color = cfg.BellyColor,
			Material = Enum.Material.Fabric,
			CFrame = headCF * CFrame.new(0, -0.15, -0.75) * CFrame.Angles(0, math.rad(90), 0),
			Parent = model,
		})
		-- Nose
		part({
			Name = "Nose",
			Shape = "Ball",
			Size = Vector3.new(0.3, 0.3, 0.3),
			Color = Color3.fromRGB(40, 32, 30),
			Material = Enum.Material.SmoothPlastic,
			CFrame = headCF * CFrame.new(0, -0.1, -1.05),
			Parent = model,
		})
	end
	-- Ears
	if cfg.Ears then
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Ear",
				Shape = "Wedge",
				Size = Vector3.new(0.2, 0.5, 0.35),
				Color = cfg.FurColor,
				Material = Enum.Material.Fabric,
				CFrame = headCF * CFrame.new(side * 0.45, 0.6, 0) * CFrame.Angles(0, 0, math.rad(-15)),
				Parent = model,
			})
		end
	end
	-- Eyes
	for _, xoff in ipairs({ -0.42, 0.42 }) do
		part({
			Name = "Eye",
			Shape = "Ball",
			Size = Vector3.new(0.28, 0.28, 0.28),
			Color = cfg.EyeColor or Color3.fromRGB(50, 40, 35),
			Material = Enum.Material.SmoothPlastic,
			CFrame = headCF * CFrame.new(xoff, 0.18, -0.58),
			Parent = model,
		})
	end
	-- Tusks (boar)
	if cfg.Tusks then
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Tusk",
				Shape = "Cylinder",
				Size = Vector3.new(0.14, 0.14, 0.4),
				Color = Color3.fromRGB(228, 220, 205),
				Material = Enum.Material.SmoothPlastic,
				CFrame = headCF
					* CFrame.new(side * 0.35, -0.42, -0.6)
					* CFrame.Angles(0, math.rad(90), 0)
					* CFrame.Angles(math.rad(35), 0, 0),
				Parent = model,
			})
		end
	end
	-- Four legs
	for _, leg in ipairs({ { -1, -0.7 }, { 1, -0.7 }, { -1, 0.7 }, { 1, 0.7 } }) do
		part({
			Name = "Leg",
			Shape = "Cylinder",
			Size = Vector3.new(0.55, 0.55, cfg.LegLength),
			Color = cfg.FurColor,
			Material = Enum.Material.Fabric,
			CFrame = root.CFrame * CFrame.new(
				leg[1] * root.Size.X / 2.6,
				-root.Size.Y / 2 - cfg.LegLength / 2 + 0.1,
				leg[2] * root.Size.Z / 2.6
			) * CFrame.Angles(0, 0, math.rad(90)),
			Parent = model,
		})
	end
	-- Tail
	if cfg.Tail then
		part({
			Name = "Tail",
			Shape = "Cylinder",
			Size = Vector3.new(0.3, 0.3, 1.3),
			Color = cfg.FurColor,
			Material = Enum.Material.Fabric,
			CFrame = root.CFrame
				* CFrame.new(0, 0.3, root.Size.Z / 2 + 0.6)
				* CFrame.Angles(0, math.rad(90), 0)
				* CFrame.Angles(math.rad(50), 0, 0),
			Parent = model,
		})
	end
end

local function buildSmallHumanoid(model, root, cfg)
	-- cfg: Skin, Cloth, Armor, HeadSize, EyeColor, plus feature flags
	-- Returns the head and, only with cfg.Weapon, the weapon rig { arm = right (+X) arm, weaponParts = { part } };
	-- the template passes the rig on to BuildEnemy.
	local rightArm
	local weaponParts = {}
	root.Color = cfg.Cloth
	root.Material = cfg.ClothMaterial or Enum.Material.Fabric
	local headCF = root.CFrame * CFrame.new(0, root.Size.Y / 2 + cfg.HeadSize.Y / 2 - 0.15, 0)
	local head = part({
		Name = "Head",
		Shape = "Ball",
		Size = cfg.HeadSize,
		Color = cfg.Skin,
		Material = Enum.Material.SmoothPlastic,
		CFrame = headCF,
		Parent = model,
	})
	addFace(head, headCF, cfg.EyeColor or Color3.fromRGB(45, 40, 38), { Mouth = cfg.Mouth })
	-- Arms
	for _, side in ipairs({ -1, 1 }) do
		rightArm = part({ -- the last side is the right one
			Name = "Arm",
			Shape = "Cylinder",
			Size = Vector3.new(0.45, 0.45, root.Size.Y * 0.8),
			Color = cfg.Skin,
			Material = Enum.Material.SmoothPlastic,
			CFrame = root.CFrame
				* CFrame.new(side * (root.Size.X / 2 + 0.25), 0, 0)
				* CFrame.Angles(0, 0, math.rad(90)),
			Parent = model,
		})
	end
	-- Legs
	for _, side in ipairs({ -1, 1 }) do
		part({
			Name = "Leg",
			Shape = "Cylinder",
			Size = Vector3.new(0.5, 0.5, cfg.LegLength),
			Color = cfg.Skin,
			Material = Enum.Material.SmoothPlastic,
			CFrame = root.CFrame
				* CFrame.new(side * root.Size.X / 3.2, -root.Size.Y / 2 - cfg.LegLength / 2 + 0.1, 0)
				* CFrame.Angles(0, 0, math.rad(90)),
			Parent = model,
		})
	end
	if cfg.PointyEars then
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Ear",
				Shape = "Wedge",
				Size = Vector3.new(0.15, 0.45, 0.3),
				Color = cfg.Skin,
				Material = Enum.Material.SmoothPlastic,
				CFrame = headCF
					* CFrame.new(side * cfg.HeadSize.X / 2, 0.1, 0.05)
					* CFrame.Angles(0, side * math.rad(90), math.rad(30)),
				Parent = model,
			})
		end
	end
	if cfg.Hood then
		part({
			Name = "Hood",
			Shape = "Ball",
			Size = cfg.HeadSize + Vector3.new(0.35, 0.35, 0.35),
			Color = cfg.HoodColor or Color3.fromRGB(80, 70, 55),
			Material = Enum.Material.Fabric,
			CFrame = headCF * CFrame.new(0, 0.15, 0.3),
			Parent = model,
		})
	end
	if cfg.Weapon == "Dagger" then
		table.insert(
			weaponParts,
			part({
				Name = "Dagger",
				Size = Vector3.new(0.12, 0.8, 0.25),
				Color = Color3.fromRGB(120, 110, 95),
				Material = Enum.Material.Metal,
				CFrame = root.CFrame
					* CFrame.new(root.Size.X / 2 + 0.55, -0.1, -0.5)
					* CFrame.Angles(math.rad(15), 0, 0),
				Parent = model,
			})
		)
	elseif cfg.Weapon == "Sword" then
		table.insert(
			weaponParts,
			part({
				Name = "SwordBlade",
				Size = Vector3.new(0.16, 1.4, 0.4),
				Color = Color3.fromRGB(150, 155, 160),
				Material = Enum.Material.Metal,
				CFrame = root.CFrame
					* CFrame.new(root.Size.X / 2 + 0.6, 0.3, -0.5)
					* CFrame.Angles(math.rad(20), 0, 0),
				Parent = model,
			})
		)
		table.insert(
			weaponParts,
			part({
				Name = "SwordHilt",
				Size = Vector3.new(0.3, 0.35, 0.12),
				Color = Color3.fromRGB(70, 55, 40),
				Material = Enum.Material.Wood,
				CFrame = root.CFrame * CFrame.new(root.Size.X / 2 + 0.6, -0.45, -0.5),
				Parent = model,
			})
		)
	elseif cfg.Weapon == "Pickaxe" then
		table.insert(
			weaponParts,
			part({
				Name = "PickHandle",
				Shape = "Cylinder",
				Size = Vector3.new(0.14, 0.14, 1.2),
				Color = Color3.fromRGB(100, 75, 50),
				Material = Enum.Material.Wood,
				CFrame = root.CFrame
					* CFrame.new(root.Size.X / 2 + 0.55, 0, -0.4)
					* CFrame.Angles(0, 0, math.rad(35)),
				Parent = model,
			})
		)
		table.insert(
			weaponParts,
			part({
				Name = "PickHead",
				Size = Vector3.new(0.5, 0.16, 0.16),
				Color = Color3.fromRGB(120, 118, 115),
				Material = Enum.Material.Metal,
				CFrame = root.CFrame
					* CFrame.new(root.Size.X / 2 + 0.55, 0.6, -0.4)
					* CFrame.Angles(0, 0, math.rad(35)),
				Parent = model,
			})
		)
	end
	if cfg.Shield then
		part({
			Name = "Shield",
			Shape = "Cylinder",
			Size = Vector3.new(0.18, 1.1, 1.1),
			Color = cfg.ShieldColor or Color3.fromRGB(105, 80, 52),
			Material = Enum.Material.Wood,
			CFrame = root.CFrame
				* CFrame.new(-root.Size.X / 2 - 0.45, 0, -0.2)
				* CFrame.Angles(0, math.rad(90), 0),
			Parent = model,
		})
	end
	return head, if cfg.Weapon then { arm = rightArm, weaponParts = weaponParts } else nil
end

-- ========================= ENEMY TEMPLATES =========================

local GRAY_FUR = Color3.fromRGB(118, 112, 104)
local BROWN_FUR = Color3.fromRGB(122, 92, 62)

local ENEMY_TEMPLATES = {}

ENEMY_TEMPLATES.Wolf = {
	RootSize = Vector3.new(2.2, 2.0, 4.6),
	HipHeight = 1.3,
	Build = function(model, root, variant)
		local fur = variant == "Brown" and BROWN_FUR or GRAY_FUR
		buildQuadruped(model, root, {
			FurColor = fur,
			BellyColor = Color3.fromRGB(160, 150, 138),
			HeadColor = fur,
			Snout = true,
			Ears = true,
			Tail = true,
			LegLength = 1.3,
		})
	end,
}

ENEMY_TEMPLATES.WildBoar = {
	RootSize = Vector3.new(2.4, 1.9, 4.0),
	HipHeight = 1.0,
	Build = function(model, root, variant)
		local fur = variant == "Dark" and Color3.fromRGB(88, 66, 48) or Color3.fromRGB(122, 92, 62)
		buildQuadruped(model, root, {
			FurColor = fur,
			BellyColor = Color3.fromRGB(150, 130, 105),
			HeadColor = fur,
			Snout = true,
			Ears = true,
			Tail = true,
			Tusks = true,
			LegLength = 1.0,
		})
	end,
}

ENEMY_TEMPLATES.Goblin = {
	RootSize = Vector3.new(1.9, 2.0, 1.3),
	HipHeight = 1.4,
	Build = function(model, root, variant)
		local skin = variant == "Olive" and Color3.fromRGB(110, 125, 75) or Color3.fromRGB(95, 130, 70)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = skin,
			Cloth = Color3.fromRGB(96, 82, 58),
			LegLength = 1.4,
			HeadSize = Vector3.new(1.35, 1.25, 1.3),
			PointyEars = true,
			EyeColor = Color3.fromRGB(200, 170, 60),
			Mouth = true,
			Weapon = "Dagger",
			Shield = true,
		})
		return weaponRig
	end,
}

ENEMY_TEMPLATES.Bandit = {
	RootSize = Vector3.new(2.1, 2.5, 1.3),
	HipHeight = 2.0,
	Build = function(model, root, variant)
		local hoodColor = variant == "Gray" and Color3.fromRGB(85, 85, 88) or Color3.fromRGB(92, 74, 52)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = Color3.fromRGB(224, 188, 155),
			Cloth = Color3.fromRGB(84, 70, 52),
			LegLength = 2.0,
			HeadSize = Vector3.new(1.3, 1.3, 1.3),
			Hood = true,
			HoodColor = hoodColor,
			Weapon = "Sword",
		})
		return weaponRig
	end,
}

ENEMY_TEMPLATES.Skeleton = {
	RootSize = Vector3.new(1.6, 2.4, 1.0),
	HipHeight = 2.0,
	Build = function(model, root, variant)
		local bone = variant == "Bleached" and Color3.fromRGB(228, 224, 210) or Color3.fromRGB(205, 198, 180)
		root.Color = bone
		root.Material = Enum.Material.SmoothPlastic
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = bone,
			Cloth = bone,
			ClothMaterial = Enum.Material.SmoothPlastic,
			LegLength = 2.0,
			HeadSize = Vector3.new(1.25, 1.25, 1.25),
			EyeColor = Color3.fromRGB(70, 66, 60),
			Weapon = "Sword",
			Shield = true,
			ShieldColor = Color3.fromRGB(90, 82, 66),
		})
		-- Rib detail on the torso
		for i = 0, 2 do
			part({
				Name = "Rib",
				Size = Vector3.new(1.7, 0.14, 0.14),
				Color = Color3.fromRGB(180, 174, 158),
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame * CFrame.new(0, 0.7 - i * 0.5, -root.Size.Z / 2 - 0.05),
				Parent = model,
			})
		end
		return weaponRig
	end,
}

ENEMY_TEMPLATES.CaveSpider = {
	RootSize = Vector3.new(2.6, 1.6, 3.4),
	HipHeight = 1.1,
	Build = function(model, root, variant)
		local shell = variant == "Purple" and Color3.fromRGB(78, 58, 92) or Color3.fromRGB(72, 54, 40)
		root.Color = shell
		root.Material = Enum.Material.SmoothPlastic
		local headCF = root.CFrame * CFrame.new(0, 0.1, -root.Size.Z / 2 - 0.55)
		part({
			Name = "Head",
			Shape = "Ball",
			Size = Vector3.new(1.1, 0.9, 1.0),
			Color = shell,
			Material = Enum.Material.SmoothPlastic,
			CFrame = headCF,
			Parent = model,
		})
		-- Cluster of glowing eyes
		for _, pos in ipairs({ { -0.35, 0.15 }, { 0.35, 0.15 }, { -0.2, -0.1 }, { 0.2, -0.1 } }) do
			part({
				Name = "Eye",
				Shape = "Ball",
				Size = Vector3.new(0.18, 0.18, 0.18),
				Color = Color3.fromRGB(220, 70, 60),
				Material = Enum.Material.Neon,
				CFrame = headCF * CFrame.new(pos[1], pos[2], -0.5),
				Parent = model,
			})
		end
		-- Eight legs splayed to the sides
		for i = -3, 4 do
			local side = (i % 2 == 0) and -1 or 1
			local z = -1.2 + (i > 3 and 1.6 or math.floor(i / 2) * 0.9)
			part({
				Name = "Leg",
				Shape = "Cylinder",
				Size = Vector3.new(0.22, 0.22, 2.0),
				Color = shell,
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame
					* CFrame.new(side * 1.6, -0.1, z)
					* CFrame.Angles(0, 0, math.rad(90) + side * math.rad(30)),
				Parent = model,
			})
		end
	end,
}

ENEMY_TEMPLATES.GiantRat = {
	RootSize = Vector3.new(1.8, 1.4, 3.0),
	HipHeight = 0.8,
	Build = function(model, root, variant)
		local fur = variant == "Brown" and Color3.fromRGB(105, 82, 58) or Color3.fromRGB(98, 95, 92)
		buildQuadruped(model, root, {
			FurColor = fur,
			BellyColor = Color3.fromRGB(150, 138, 120),
			HeadColor = fur,
			Snout = true,
			Ears = true,
			Tail = true,
			LegLength = 0.8,
			EyeColor = Color3.fromRGB(190, 60, 50),
		})
		-- Long thin rat tail replaces the default stub
		local tail = model:FindFirstChild("Tail")
		if tail then
			tail.Size = Vector3.new(0.18, 0.18, 2.2)
			tail.Color = Color3.fromRGB(200, 175, 160)
			tail.Material = Enum.Material.SmoothPlastic
		end
	end,
}

ENEMY_TEMPLATES.Slime = {
	RootSize = Vector3.new(2.0, 1.8, 2.0),
	HipHeight = 0.4,
	Build = function(model, root, variant)
		local color = variant == "Blue" and Color3.fromRGB(90, 160, 200) or Color3.fromRGB(110, 190, 110)
		root.Shape = Enum.PartType.Ball
		root.Color = color
		root.Material = Enum.Material.Glass
		root.Transparency = 0.45
		-- Visible inner core
		part({
			Name = "Core",
			Shape = "Ball",
			Size = Vector3.new(0.8, 0.8, 0.8),
			Color = Color3.fromRGB(255, 255, 255),
			Material = Enum.Material.Neon,
			Transparency = 0.3,
			CFrame = root.CFrame * CFrame.new(0, 0, 0),
			Parent = model,
		})
		-- Simple eyes on the front
		for _, xoff in ipairs({ -0.35, 0.35 }) do
			part({
				Name = "Eye",
				Shape = "Ball",
				Size = Vector3.new(0.25, 0.25, 0.25),
				Color = Color3.fromRGB(35, 40, 35),
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame * CFrame.new(xoff, 0.2, -0.85),
				Parent = model,
			})
		end
	end,
}

ENEMY_TEMPLATES.Mushroom = {
	RootSize = Vector3.new(1.4, 1.6, 1.4),
	HipHeight = 0.7,
	Build = function(model, root, variant)
		local capColor = variant == "Brown" and Color3.fromRGB(130, 95, 62) or Color3.fromRGB(180, 70, 60)
		root.Color = Color3.fromRGB(222, 210, 185) -- pale stem
		root.Material = Enum.Material.SmoothPlastic
		-- Spotted cap
		local cap = part({
			Name = "Cap",
			Shape = "Ball",
			Size = Vector3.new(2.0, 1.5, 2.0),
			Color = capColor,
			Material = Enum.Material.SmoothPlastic,
			CFrame = root.CFrame * CFrame.new(0, root.Size.Y / 2 + 0.4, 0),
			Parent = model,
		})
		for _, spot in ipairs({
			{ -0.5, 0.5, -0.6 },
			{ 0.55, 0.6, -0.4 },
			{ 0, 0.75, 0.5 },
			{ -0.4, 0.4, 0.7 },
		}) do
			part({
				Name = "Spot",
				Shape = "Ball",
				Size = Vector3.new(0.28, 0.28, 0.28),
				Color = Color3.fromRGB(238, 230, 215),
				Material = Enum.Material.SmoothPlastic,
				CFrame = cap.CFrame * CFrame.new(spot[1], spot[2], spot[3]),
				Parent = model,
			})
		end
		-- Expressive face
		for _, xoff in ipairs({ -0.3, 0.3 }) do
			part({
				Name = "Eye",
				Shape = "Ball",
				Size = Vector3.new(0.24, 0.24, 0.24),
				Color = Color3.fromRGB(40, 35, 32),
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame * CFrame.new(xoff, 0.15, -root.Size.Z / 2 - 0.05),
				Parent = model,
			})
		end
		-- Little feet
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Foot",
				Shape = "Ball",
				Size = Vector3.new(0.4, 0.3, 0.5),
				Color = Color3.fromRGB(222, 210, 185),
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame * CFrame.new(side * 0.4, -root.Size.Y / 2 - 0.1, -0.1),
				Parent = model,
			})
		end
	end,
}

ENEMY_TEMPLATES.StoneCreature = {
	RootSize = Vector3.new(1.8, 1.9, 1.5),
	HipHeight = 0.9,
	Build = function(model, root, variant)
		local rock = variant == "Slate" and Color3.fromRGB(105, 110, 118) or Color3.fromRGB(128, 124, 118)
		root.Color = rock
		root.Material = Enum.Material.Slate
		-- Boulder head with mossy top
		part({
			Name = "Head",
			Shape = "Ball",
			Size = Vector3.new(1.4, 1.2, 1.3),
			Color = rock,
			Material = Enum.Material.Slate,
			CFrame = root.CFrame * CFrame.new(0, root.Size.Y / 2 + 0.5, 0),
			Parent = model,
		})
		part({
			Name = "Moss",
			Shape = "Ball",
			Size = Vector3.new(1.0, 0.5, 1.0),
			Color = Color3.fromRGB(95, 135, 80),
			Material = Enum.Material.Grass,
			CFrame = root.CFrame * CFrame.new(0, root.Size.Y / 2 + 1.0, 0),
			Parent = model,
		})
		-- Subtle glowing eyes
		for _, xoff in ipairs({ -0.32, 0.32 }) do
			part({
				Name = "Eye",
				Shape = "Ball",
				Size = Vector3.new(0.22, 0.22, 0.22),
				Color = Color3.fromRGB(120, 210, 170),
				Material = Enum.Material.Neon,
				CFrame = root.CFrame * CFrame.new(xoff, root.Size.Y / 2 + 0.5, -0.68),
				Parent = model,
			})
		end
		-- Chunky stone arms
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Arm",
				Shape = "Ball",
				Size = Vector3.new(0.7, 0.7, 0.7),
				Color = rock,
				Material = Enum.Material.Slate,
				CFrame = root.CFrame * CFrame.new(side * 1.25, 0.2, 0),
				Parent = model,
			})
		end
		-- Stumpy legs
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Leg",
				Shape = "Cylinder",
				Size = Vector3.new(0.6, 0.6, 0.9),
				Color = rock,
				Material = Enum.Material.Slate,
				CFrame = root.CFrame
					* CFrame.new(side * 0.5, -root.Size.Y / 2 - 0.35, 0)
					* CFrame.Angles(0, 0, math.rad(90)),
				Parent = model,
			})
		end
	end,
}

ENEMY_TEMPLATES.Kobold = {
	RootSize = Vector3.new(1.7, 1.8, 1.2),
	HipHeight = 1.3,
	Build = function(model, root, variant)
		local scales = variant == "Green" and Color3.fromRGB(100, 135, 85) or Color3.fromRGB(125, 100, 70)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = scales,
			Cloth = Color3.fromRGB(98, 84, 58),
			LegLength = 1.3,
			HeadSize = Vector3.new(1.2, 1.1, 1.3),
			PointyEars = true,
			EyeColor = Color3.fromRGB(220, 170, 60),
			Weapon = "Pickaxe",
		})
		-- Reptilian tail
		part({
			Name = "Tail",
			Shape = "Cylinder",
			Size = Vector3.new(0.3, 0.3, 1.6),
			Color = scales,
			Material = Enum.Material.SmoothPlastic,
			CFrame = root.CFrame
				* CFrame.new(0, -0.2, root.Size.Z / 2 + 0.75)
				* CFrame.Angles(0, math.rad(90), 0)
				* CFrame.Angles(math.rad(60), 0, 0),
			Parent = model,
		})
		return weaponRig
	end,
}

ENEMY_TEMPLATES.FireImp = {
	RootSize = Vector3.new(1.5, 1.6, 1.1),
	HipHeight = 1.1,
	Build = function(model, root, variant)
		local skin = variant == "Ember" and Color3.fromRGB(150, 78, 52) or Color3.fromRGB(105, 62, 55)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = skin,
			Cloth = Color3.fromRGB(70, 50, 45),
			LegLength = 1.1,
			HeadSize = Vector3.new(1.15, 1.1, 1.15),
			PointyEars = true,
			EyeColor = Color3.fromRGB(255, 170, 60),
			Mouth = true,
			Weapon = "Dagger",
		})
		-- Horns
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Horn",
				Shape = "Cylinder",
				Size = Vector3.new(0.14, 0.14, 0.45),
				Color = Color3.fromRGB(45, 38, 36),
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame
					* CFrame.new(side * 0.35, root.Size.Y / 2 + 0.75, 0)
					* CFrame.Angles(0, math.rad(90), 0)
					* CFrame.Angles(math.rad(-30), 0, 0),
				Parent = model,
			})
		end
		-- Subtle ember particles
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = "rbxassetid://243098098"
		emitter.Rate = 4
		emitter.Lifetime = NumberRange.new(0.6, 1.2)
		emitter.Speed = NumberRange.new(1, 2)
		emitter.Size = NumberSequence.new(0.25)
		emitter.Color = ColorSequence.new(Color3.fromRGB(255, 140, 60))
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.Parent = root
		return weaponRig
	end,
}

ENEMY_TEMPLATES.YoungWyvern = {
	RootSize = Vector3.new(2.0, 1.8, 4.2),
	HipHeight = 1.2,
	Build = function(model, root, variant)
		local hide = variant == "Slate" and Color3.fromRGB(95, 110, 125) or Color3.fromRGB(95, 130, 90)
		buildQuadruped(model, root, {
			FurColor = hide,
			BellyColor = Color3.fromRGB(170, 175, 180),
			HeadColor = hide,
			Snout = true,
			Ears = false,
			Tail = true,
			LegLength = 1.2,
			EyeColor = Color3.fromRGB(220, 170, 60),
		})
		root.Material = Enum.Material.SmoothPlastic
		-- Wings: flat beveled panels on the back
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Wing",
				Size = Vector3.new(2.6, 0.16, 1.8),
				Color = hide,
				Material = Enum.Material.SmoothPlastic,
				CFrame = root.CFrame
					* CFrame.new(side * 1.6, 0.7, 0.4)
					* CFrame.Angles(0, 0, side * math.rad(25)),
				Parent = model,
			})
			part({
				Name = "WingMembrane",
				Size = Vector3.new(2.2, 0.12, 1.4),
				Color = Color3.fromRGB(160, 150, 145),
				Material = Enum.Material.Fabric,
				CFrame = root.CFrame
					* CFrame.new(side * 1.3, 0.45, 0.2)
					* CFrame.Angles(0, 0, side * math.rad(25)),
				Parent = model,
			})
		end
		-- Head horns
		local head = model:FindFirstChild("Head")
		if head then
			for _, side in ipairs({ -1, 1 }) do
				part({
					Name = "Horn",
					Shape = "Cylinder",
					Size = Vector3.new(0.12, 0.12, 0.5),
					Color = Color3.fromRGB(225, 218, 200),
					Material = Enum.Material.SmoothPlastic,
					CFrame = head.CFrame
						* CFrame.new(side * 0.35, 0.55, 0.1)
						* CFrame.Angles(0, math.rad(90), 0)
						* CFrame.Angles(math.rad(-25), 0, 0),
					Parent = model,
				})
			end
		end
	end,
}

ENEMY_TEMPLATES.ForestGuardian = {
	RootSize = Vector3.new(3.6, 7.2, 2.6),
	HipHeight = 2.8,
	Build = function(model, root, variant)
		local bark = variant == "Elder" and Color3.fromRGB(70, 52, 40) or Color3.fromRGB(88, 66, 48)
		root.Color = bark
		root.Material = Enum.Material.Wood
		-- Wooden head with soft glowing eyes
		local headCF = root.CFrame * CFrame.new(0, root.Size.Y / 2 + 1.1, 0)
		part({
			Name = "Head",
			Shape = "Ball",
			Size = Vector3.new(2.0, 2.2, 2.0),
			Color = bark,
			Material = Enum.Material.Wood,
			CFrame = headCF,
			Parent = model,
		})
		for _, xoff in ipairs({ -0.45, 0.45 }) do
			part({
				Name = "Eye",
				Shape = "Ball",
				Size = Vector3.new(0.4, 0.4, 0.4),
				Color = Color3.fromRGB(120, 220, 150),
				Material = Enum.Material.Neon,
				CFrame = headCF * CFrame.new(xoff, 0.2, -0.95),
				Parent = model,
			})
		end
		-- Leafy crown
		part({
			Name = "LeafCrown",
			Shape = "Ball",
			Size = Vector3.new(2.6, 1.4, 2.6),
			Color = Color3.fromRGB(70, 120, 60),
			Material = Enum.Material.Grass,
			CFrame = headCF * CFrame.new(0, 1.3, 0),
			Parent = model,
		})
		-- Moss shoulders
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "MossShoulder",
				Shape = "Ball",
				Size = Vector3.new(1.8, 1.2, 1.8),
				Color = Color3.fromRGB(85, 130, 70),
				Material = Enum.Material.Grass,
				CFrame = root.CFrame * CFrame.new(side * 2.2, root.Size.Y / 2 - 0.3, 0),
				Parent = model,
			})
			-- Root arms
			part({
				Name = "Arm",
				Shape = "Cylinder",
				Size = Vector3.new(0.9, 0.9, 4.2),
				Color = bark,
				Material = Enum.Material.Wood,
				CFrame = root.CFrame * CFrame.new(side * 2.4, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)),
				Parent = model,
			})
			-- Claw hand
			part({
				Name = "Claw",
				Shape = "Ball",
				Size = Vector3.new(1.0, 1.0, 1.0),
				Color = bark,
				Material = Enum.Material.Wood,
				CFrame = root.CFrame * CFrame.new(side * 2.4, 0.2, -2.3),
				Parent = model,
			})
		end
		-- Thick root legs
		for _, side in ipairs({ -1, 1 }) do
			part({
				Name = "Leg",
				Shape = "Cylinder",
				Size = Vector3.new(1.1, 1.1, 2.8),
				Color = bark,
				Material = Enum.Material.Wood,
				CFrame = root.CFrame
					* CFrame.new(side * 1.1, -root.Size.Y / 2 - 1.3, 0)
					* CFrame.Angles(0, 0, math.rad(90)),
				Parent = model,
			})
		end
		-- Twisting root details on the torso
		for i = 0, 2 do
			part({
				Name = "RootVine",
				Shape = "Cylinder",
				Size = Vector3.new(0.35, 0.35, 3.0),
				Color = Color3.fromRGB(75, 58, 44),
				Material = Enum.Material.Wood,
				CFrame = root.CFrame
					* CFrame.new(-0.8 + i * 0.8, 0.5 - i * 0.7, -root.Size.Z / 2 - 0.1)
					* CFrame.Angles(math.rad(i * 25 - 25), 0, 0),
				Parent = model,
			})
		end
	end,
}

-- Figure peoples: shown only while their FigureLibrary model is not loaded. The variant (a preset id) is unused.
ENEMY_TEMPLATES.OrcRaider = {
	RootSize = Vector3.new(2.3, 2.6, 1.4),
	HipHeight = 2.0,
	Build = function(model, root)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = Color3.fromRGB(105, 130, 80),
			Cloth = Color3.fromRGB(70, 58, 46),
			LegLength = 2.0,
			HeadSize = Vector3.new(1.4, 1.3, 1.3),
			PointyEars = true,
			Mouth = true,
			Weapon = "Sword",
		})
		return weaponRig
	end,
}

ENEMY_TEMPLATES.DwarfOutlaw = {
	RootSize = Vector3.new(2.2, 2.0, 1.4),
	HipHeight = 1.4,
	Build = function(model, root)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = Color3.fromRGB(215, 170, 135),
			Cloth = Color3.fromRGB(96, 62, 44),
			LegLength = 1.4,
			HeadSize = Vector3.new(1.4, 1.4, 1.3),
			Weapon = "Sword",
		})
		return weaponRig
	end,
}

ENEMY_TEMPLATES.ElfRogue = {
	RootSize = Vector3.new(1.8, 2.5, 1.1),
	HipHeight = 2.2,
	Build = function(model, root)
		local _, weaponRig = buildSmallHumanoid(model, root, {
			Skin = Color3.fromRGB(230, 200, 170),
			Cloth = Color3.fromRGB(62, 82, 55),
			LegLength = 2.2,
			HeadSize = Vector3.new(1.2, 1.3, 1.2),
			PointyEars = true,
			Hood = true,
			HoodColor = Color3.fromRGB(58, 76, 50),
			Weapon = "Sword",
		})
		return weaponRig
	end,
}

-- Large figures: fallback only while the rig of EnemyRigBuilder is not there. No weapon, the variant is unused.
local function bigBrute(hipHeight: number, size: Vector3, head: Vector3, skin: Color3, cloth: Color3)
	return {
		RootSize = size,
		HipHeight = hipHeight,
		Build = function(model, root)
			buildSmallHumanoid(model, root, {
				Skin = skin,
				Cloth = cloth,
				LegLength = hipHeight,
				HeadSize = head,
				Mouth = true,
			})
		end,
	}
end

ENEMY_TEMPLATES.CaveTroll = bigBrute(
	3.6,
	Vector3.new(4.6, 3.6, 2.2),
	Vector3.new(1.6, 1.4, 1.7),
	Color3.fromRGB(112, 122, 104),
	Color3.fromRGB(74, 64, 52)
)
ENEMY_TEMPLATES.Minotaur = bigBrute(
	4.0,
	Vector3.new(4.6, 3.3, 2.0),
	Vector3.new(1.7, 1.5, 2.0),
	Color3.fromRGB(116, 82, 60),
	Color3.fromRGB(56, 40, 32)
)

-- ========================= PUBLIC BUILD API =========================

function CreatureFactory.BuildEnemy(typeId, variant, position)
	local template = ENEMY_TEMPLATES[typeId]
	if not template then
		return nil
	end
	variant = variant or (math.random() < 0.5 and 1 or 2)
	local variantName = (type(variant) == "number") and (variant == 1 and "A" or "B") or variant
	-- map numeric pick to the template's first/second variant name
	if type(variant) == "number" then
		local names = ({
			Wolf = { "Gray", "Brown" },
			WildBoar = { "Brown", "Dark" },
			Goblin = { "Green", "Olive" },
			Bandit = { "Brown", "Gray" },
			Skeleton = { "Aged", "Bleached" },
			CaveSpider = { "DarkBrown", "Purple" },
			GiantRat = { "Gray", "Brown" },
			Slime = { "Green", "Blue" },
			Mushroom = { "Red", "Brown" },
			StoneCreature = { "Granite", "Slate" },
			Kobold = { "Brown", "Green" },
			FireImp = { "Basalt", "Ember" },
			YoungWyvern = { "Green", "Slate" },
			ForestGuardian = { "BarkMoss", "Elder" },
		})[typeId]
		if names then
			variantName = names[variant]
		end
	end

	local model = Instance.new("Model")
	model.Name = typeId

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = template.RootSize
	root.Material = Enum.Material.SmoothPlastic
	root.CFrame = CFrame.new(position + Vector3.new(0, template.HipHeight + template.RootSize.Y / 2, 0))
	root.Parent = model

	local weaponRig = template.Build(model, root, variantName) -- nil for creatures without a weapon

	-- Animatable body: the visible torso becomes "Body", a clone of the built root (shape, colour,
	-- material, transparency and children such as the FireImp ember emitter move with it). The
	-- HumanoidRootPart stays as the invisible physics root; a single Motor6D "Root" joins them and
	-- the client drives its Transform (CreatureCue). C0 = C1 put the pivot at ground level (root
	-- bottom minus HipHeight), so the rest pose is unchanged and rotations pivot at the feet.
	local body = root:Clone()
	body.Name = "Body"
	body.CFrame = root.CFrame
	body.CanCollide = false
	body.CanTouch = false
	body.CanQuery = true
	body.Massless = true
	body.Parent = model
	for _, child in ipairs(root:GetChildren()) do
		child:Destroy()
	end
	root.Transparency = 1

	local pivot = CFrame.new(0, -(template.RootSize.Y / 2 + template.HipHeight), 0)
	local motor = Instance.new("Motor6D")
	motor.Name = "Root"
	motor.Part0 = root
	motor.Part1 = body
	motor.C0 = pivot
	motor.C1 = pivot
	motor.Parent = body

	if weaponRig then
		joinWeaponArm(body, weaponRig)
	end
	weldAll(model, root, body)

	local humanoid = Instance.new("Humanoid")
	humanoid.HipHeight = template.HipHeight
	-- Keep the Root Motor6D alive until the server destroys the model (3 s after death).
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = model

	model:SetAttribute("RigStyle", "Body")
	model:SetAttribute("EnemyType", typeId)
	model:SetAttribute("Variant", variantName)
	return model
end

function CreatureFactory.GetTemplate(typeId)
	return ENEMY_TEMPLATES[typeId]
end

function CreatureFactory.ListTemplates()
	local list = {}
	for id in pairs(ENEMY_TEMPLATES) do
		table.insert(list, id)
	end
	table.sort(list)
	return list
end

return CreatureFactory
