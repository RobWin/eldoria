--!strict
--[[
	EnemyRangedWeapon - the bow and the staff in the hand of a ranged enemy (switch EldoriaEnemyRanged). Look only, like
	EnemyWeapons: no Tool, no item, no drop. The meshes are the uploaded ones of CodeWeaponMeshes.

	attach(model, template, deps) -> boolean   false: nothing was attached, the enemy gets its melee weapon instead (no
	  ranged type, no such hand, or the mesh has not loaded)
	deps = { mesh = (itemId) -> (part?, entry?), bow = (holder, mesh, entry) -> () builds "Handle" and the rest into it }
]]

local EnemyRangedWeapon = {}

export type Hold = {
	item: string, -- id in CodeWeaponMeshes
	hand: string, -- "Left" or "Right"
	-- Orientation of the Handle (tip or arrow direction = -Z, upper limb = +Y) in the hand, YXZ degrees. Fitted by forward
	-- kinematics to the clips (tools/anim/tests/test_pipeline.py checks it), not seen in Studio.
	pitch: number,
	yaw: number,
	roll: number,
}

-- Upright at the right side while standing, walking and casting; the left hand casts.
local function staff(item: string): Hold
	return { item = item, hand = "Right", pitch = 50, yaw = -20, roll = 0 }
end

EnemyRangedWeapon.BY_TEMPLATE = {
	-- Aimed it leans 30 degrees to the right, or it would cut through the legs when the arm hangs down.
	SkeletonArcher = { item = "Shortbow", hand = "Left", pitch = -90, yaw = 0, roll = 60 },
	OrcShaman = staff("ElderStaff"),
	ShadowCultist = staff("StaffHumanArchmage"),
	Necromancer = staff("StaffHumanArchmage"),
} :: { [string]: Hold }

local function build(holder: any, hold: Hold, deps: any): (any, number, number)
	local mesh, entry = deps.mesh(hold.item)
	if not mesh or not entry then
		return nil, 0, 0
	end
	if entry.bow then
		deps.bow(holder, mesh, entry)
		return holder:FindFirstChild("Handle"), 0, entry.gripPosZ
	end
	mesh.Name = "Handle"
	mesh.Size = Vector3.new(entry.size.x, entry.size.y, entry.size.z)
	mesh.Parent = holder
	return mesh, entry.gripPosY or 0, entry.gripPosZ
end

function EnemyRangedWeapon.attach(model: any, template: string, deps: any): boolean
	local hold = EnemyRangedWeapon.BY_TEMPLATE[template]
	local hand = hold and model:FindFirstChild(hold.hand .. "Hand")
	local anchor = hand and hand:FindFirstChild(hold.hand .. "GripAttachment")
	if not anchor then
		return false
	end
	local holder = Instance.new("Folder")
	holder.Name = "HeldWeapon"
	local ok, attached = pcall(function(): boolean
		local handle, gripY, gripZ = build(holder, hold, deps)
		if not handle then
			return false
		end
		local place = CFrame.new(anchor.CFrame.Position)
			* CFrame.fromEulerAnglesYXZ(math.rad(hold.pitch), math.rad(hold.yaw), math.rad(hold.roll))
		local grip = CFrame.new(0, gripY, gripZ)
		local before, after = handle.CFrame, hand.CFrame * place * grip:Inverse()
		local moved = {}
		for _, part in holder:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(moved, { part = part, frame = before:Inverse() * part.CFrame })
			end
		end
		for _, entry in moved do
			local part = entry.part
			part.CFrame = after * entry.frame
			part.Massless = true
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
		local joint = Instance.new("Weld")
		joint.Name = hold.hand .. "Grip"
		joint.Part0 = hand
		joint.Part1 = handle
		joint.C0 = place
		joint.C1 = grip
		joint.Parent = handle
		return true
	end)
	if not ok or not attached then
		holder:Destroy()
		if not ok then
			warn("[Eldoria] ranged weapon of " .. template .. " not attached: " .. tostring(attached))
		end
		return false
	end
	holder.Parent = model
	return true
end

return EnemyRangedWeapon
