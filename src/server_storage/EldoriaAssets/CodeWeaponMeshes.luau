--!strict
--[[
	INTERIM data for weapon visuals built by the server from an uploaded mesh at runtime (no hand-made Studio
	template). Numbers and strings only: no Vector3, no Roblox globals (same pattern as EquipmentVisualDefs).
	Consumed by src/server/CodeWeaponVisual.luau; makeToolInstance in EldoriaServer.server.luau turns it into
	the Handle. Precedence there: Approved Studio template (VisualAssets.GetWeapon) > code mesh > prototype.

	INTERIM until the item-registry decision (PR 72, Blender session) fixes where weapon visuals live; then this
	module moves or is deleted. No new ItemData ids. Meshes of WeaponDefs rows are NOT here (their row holds the id).

	IronSword, Blender longsword v3:
	  - Model asset 70744798453707 (owner's account upload, Approved), the MeshPart inside it has
	    MeshId rbxassetid://140629651417842. Spec commit cb24504 on the unmerged branch feat/weapon-export (the FBX source commit is not recorded)
	    (provenance only).
	  - expectedMeshSize: raw MeshSize measured read-only in Studio, 9.5 x 44.781 x 131.5 (28x the studs size).
	  - size: studs the Handle is scaled to, 0.339 x 1.599 x 4.696. Tip at part-local -Z, flats face X, guard and
	    edge axis Y, no extra rotation.
	  - gripPosZ: grip point (0, 0, +1.491) from the part centre (PivotOffset z 41.75 raw / 28).
	  - ratioTolerance: allowed relative deviation per axis of the loaded MeshSize from expectedMeshSize.

	Bows, crossbows, staffs and shields (owner's uploads 2026-12-25, assets/catalog/roblox-landscape-asset-ids.md, "Ranged
	weapons, staffs and shields"; the three bows and two crossbows were replaced by the toy-style meshes of
	assets/catalog/roblox-weapon-toy-ids.md, numbers from the `wiring` block of their specs): the raw size is 28x the studs size; expectedMeshSizeAlt accepts a load in studs. The look
	of all of them is not verified in Studio.
	  - bow: the mesh is NOT the Handle. The Handle of the prototype stays, invisible, with the prototype grip (gripPosZ is
	    only the same number, not read); the mesh is welded to it at `position` (its -Z tip up, its -Y forward) and one String
	    part stands at stringZ behind the Handle centre, stringLength long. The clients read the string from that part.
	  - weaponType "shield": mesh and size only; EquipmentVisualDefs says where it sits on the forearm. gripPosZ is not read.
	  - weaponType "ammo": copied to ReplicatedStorage.EldoriaAmmoMeshes for the clients (BowArrowView); tip taken to be at -Z.
]]

export type Vec3 = { x: number, y: number, z: number }
export type Bow = { position: Vec3, stringZ: number, stringLength: number }
export type Entry = {
	meshId: string,
	size: Vec3,
	expectedMeshSize: Vec3,
	expectedMeshSizeAlt: Vec3?,
	ratioTolerance: number,
	gripPosY: number?,
	gripPosZ: number,
	weaponType: string,
	bow: Bow?,
}

local CodeWeaponMeshes: { [string]: Entry } = {
	IronSword = {
		meshId = "rbxassetid://140629651417842",
		size = { x = 0.339, y = 1.599, z = 4.696 },
		expectedMeshSize = { x = 9.5, y = 44.781, z = 131.5 },
		ratioTolerance = 0.02,
		gripPosZ = 1.491,
		weaponType = "sword",
	},
	HuntingCrossbow = {
		meshId = "rbxassetid://85559600990099",
		size = { x = 2.6762, y = 0.5265, z = 2.2782 },
		expectedMeshSize = { x = 74.9338, y = 14.7425, z = 63.7897 },
		expectedMeshSizeAlt = { x = 2.6762, y = 0.5265, z = 2.2782 },
		ratioTolerance = 0.02,
		gripPosY = 0.038,
		gripPosZ = 0.411,
		weaponType = "crossbow",
	},
	CrossbowDwarfHeavy = {
		meshId = "rbxassetid://85236081743735",
		size = { x = 3.014, y = 0.5947, z = 2.5496 },
		expectedMeshSize = { x = 84.3927, y = 16.6526, z = 71.3897 },
		expectedMeshSizeAlt = { x = 3.014, y = 0.5947, z = 2.5496 },
		ratioTolerance = 0.02,
		gripPosY = 0.04,
		gripPosZ = 0.453,
		weaponType = "crossbow",
	},
	StaffElfMoonwood = {
		meshId = "rbxassetid://130355314152836",
		size = { x = 0.358, y = 0.419, z = 5.6 },
		expectedMeshSize = { x = 10.024, y = 11.732, z = 156.8 },
		expectedMeshSizeAlt = { x = 0.358, y = 0.419, z = 5.6 },
		ratioTolerance = 0.02,
		gripPosY = -0.078,
		gripPosZ = 0.772,
		weaponType = "staff",
	},
	-- The starting mage staff borrows the Moonwood mesh until it has its own (same size and grip).
	ElderStaff = {
		meshId = "rbxassetid://130355314152836",
		size = { x = 0.358, y = 0.419, z = 5.6 },
		expectedMeshSize = { x = 10.024, y = 11.732, z = 156.8 },
		expectedMeshSizeAlt = { x = 0.358, y = 0.419, z = 5.6 },
		ratioTolerance = 0.02,
		gripPosY = -0.078,
		gripPosZ = 0.772,
		weaponType = "staff",
	},
	StaffHumanArchmage = {
		meshId = "rbxassetid://121975932516852",
		size = { x = 0.991, y = 1.108, z = 6.5 },
		expectedMeshSize = { x = 27.748, y = 31.024, z = 182 },
		expectedMeshSizeAlt = { x = 0.991, y = 1.108, z = 6.5 },
		ratioTolerance = 0.02,
		gripPosY = -0.01,
		gripPosZ = 0.821,
		weaponType = "staff",
	},
	Shortbow = {
		meshId = "rbxassetid://126748859605488",
		size = { x = 0.2768, y = 0.8288, z = 3.3724 },
		expectedMeshSize = { x = 7.75, y = 23.2065, z = 94.4268 },
		expectedMeshSizeAlt = { x = 0.2768, y = 0.8288, z = 3.3724 },
		ratioTolerance = 0.02,
		gripPosZ = 0.2,
		weaponType = "bow",
		bow = { position = { x = -0.0188, y = 0, z = 0.3006 }, stringZ = 0.715, stringLength = 3.1276 },
	},
	BowElfYew = {
		meshId = "rbxassetid://93324688373121",
		size = { x = 0.2554, y = 0.8637, z = 3.8767 },
		expectedMeshSize = { x = 7.15, y = 24.1841, z = 108.547 },
		expectedMeshSizeAlt = { x = 0.2554, y = 0.8637, z = 3.8767 },
		ratioTolerance = 0.02,
		gripPosZ = 0.2,
		weaponType = "bow",
		bow = { position = { x = -0.0188, y = 0, z = 0.3283 }, stringZ = 0.7601, stringLength = 3.6948 },
	},
	BowOrcHorn = {
		meshId = "rbxassetid://76009897685836",
		size = { x = 0.3018, y = 0.8976, z = 3.4908 },
		expectedMeshSize = { x = 8.45, y = 25.1331, z = 97.7434 },
		expectedMeshSizeAlt = { x = 0.3018, y = 0.8976, z = 3.4908 },
		ratioTolerance = 0.02,
		gripPosZ = 0.2,
		weaponType = "bow",
		bow = { position = { x = -0.0205, y = 0, z = 0.3248 }, stringZ = 0.7736, stringLength = 3.2234 },
	},
	ShieldHumanHeater = {
		meshId = "rbxassetid://85699438476338",
		size = { x = 1.51, y = 1.683, z = 1.429 },
		expectedMeshSize = { x = 42.28, y = 47.124, z = 40.012 },
		expectedMeshSizeAlt = { x = 1.51, y = 1.683, z = 1.429 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "shield",
	},
	ShieldElfLeaf = {
		meshId = "rbxassetid://87291644006150",
		size = { x = 1.08, y = 1.996, z = 1.567 },
		expectedMeshSize = { x = 30.24, y = 55.888, z = 43.876 },
		expectedMeshSizeAlt = { x = 1.08, y = 1.996, z = 1.567 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "shield",
	},
	ShieldDwarfIronbound = {
		meshId = "rbxassetid://94363567886959",
		size = { x = 1.91, y = 1.91, z = 1.599 },
		expectedMeshSize = { x = 53.48, y = 53.48, z = 44.772 },
		expectedMeshSizeAlt = { x = 1.91, y = 1.91, z = 1.599 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "shield",
	},
	ShieldOrcScrapwood = {
		meshId = "rbxassetid://126032445661332",
		size = { x = 1.61, y = 1.895, z = 1.624 },
		expectedMeshSize = { x = 45.08, y = 53.06, z = 45.472 },
		expectedMeshSizeAlt = { x = 1.61, y = 1.895, z = 1.624 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "shield",
	},
	Arrow = {
		meshId = "rbxassetid://114388364841356",
		size = { x = 0.117, y = 0.101, z = 2.7 },
		expectedMeshSize = { x = 3.274, y = 2.836, z = 75.6 },
		expectedMeshSizeAlt = { x = 0.117, y = 0.101, z = 2.7 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "ammo",
	},
	WarArrow = {
		meshId = "rbxassetid://94655217487646",
		size = { x = 0.139, y = 0.104, z = 2.7 },
		expectedMeshSize = { x = 3.9, y = 2.919, z = 75.6 },
		expectedMeshSizeAlt = { x = 0.139, y = 0.104, z = 2.7 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "ammo",
	},
	FireArrow = {
		meshId = "rbxassetid://97355501430310",
		size = { x = 0.108, y = 0.112, z = 2.7 },
		expectedMeshSize = { x = 3.014, y = 3.132, z = 75.6 },
		expectedMeshSizeAlt = { x = 0.108, y = 0.112, z = 2.7 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "ammo",
	},
	CrossbowBolt = {
		meshId = "rbxassetid://109647526589690",
		size = { x = 0.136, y = 0.077, z = 1.35 },
		expectedMeshSize = { x = 3.8, y = 2.16, z = 37.8 },
		expectedMeshSizeAlt = { x = 0.136, y = 0.077, z = 1.35 },
		ratioTolerance = 0.02,
		gripPosZ = 0,
		weaponType = "ammo",
	},
}

return CodeWeaponMeshes
