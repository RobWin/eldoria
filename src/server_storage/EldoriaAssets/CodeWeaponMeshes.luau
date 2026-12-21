--!strict
--[[
	INTERIM data for weapon visuals built by the server from an uploaded mesh at runtime (no hand-made Studio
	template). Numbers and strings only: no Vector3, no Roblox globals (same pattern as EquipmentVisualDefs).
	Consumed by src/server/CodeWeaponVisual.luau; makeToolInstance in EldoriaServer.server.luau turns it into
	the Handle. Precedence there: Approved Studio template (VisualAssets.GetWeapon) > code mesh > prototype.

	INTERIM until the item-registry decision (PR 72, Blender session) fixes where weapon visuals live; then this
	module moves or is deleted. No new ItemData id: IronSword only.

	IronSword, Blender longsword v3:
	  - Model asset 70744798453707 (owner's account upload, Approved), the MeshPart inside it has
	    MeshId rbxassetid://140629651417842. Spec commit cb24504 on the unmerged branch feat/weapon-export (the FBX source commit is not recorded)
	    (provenance only).
	  - expectedMeshSize: raw MeshSize measured read-only in Studio, 9.5 x 44.781 x 131.5 (28x the studs size).
	  - size: studs the Handle is scaled to, 0.339 x 1.599 x 4.696. Tip at part-local -Z, flats face X, guard and
	    edge axis Y, no extra rotation.
	  - gripPosZ: grip point (0, 0, +1.491) from the part centre (PivotOffset z 41.75 raw / 28).
	  - ratioTolerance: allowed relative deviation per axis of the loaded MeshSize from expectedMeshSize.
]]

export type Vec3 = { x: number, y: number, z: number }
export type Entry = {
	meshId: string,
	size: Vec3,
	expectedMeshSize: Vec3,
	ratioTolerance: number,
	gripPosZ: number,
	weaponType: string,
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
}

return CodeWeaponMeshes
