--!strict
--[[
	Character values for the stats view next to the inventory. Pure: no Instances, no services, no requires; the
	equipment core, the SurvivorCore adapter and the item defs are injected. Presentation only, the server decides.

	attack  = adapter.scaleDamage(damage, DamageMult); damage is the best held record the server sent
	          (WeaponCondition entry 1), else the definition Damage. nil with no weapon in hand.
	defense = core.totalArmor; reduction = what core.mitigate takes from a hit.
	health  = Humanoid.MaxHealth; stamina = adapter.ENERGY_MAX; speed = adapter.BASE_WALK_SPEED * WalkSpeedMult.
]]

export type Context = {
	core: any,
	adapter: any,
	defs: any,
	equipment: any, -- { { slot, instanceId, itemId } } (server snapshot)
	heldItemId: string?,
	conditions: ((itemId: string) -> { any })?, -- best-first entries with `damage`
	damageMult: any,
	maxHealth: number?,
	walkSpeedMult: number?,
}
export type Stats = {
	attack: number?,
	defense: number,
	reduction: number,
	health: number?,
	stamina: number,
	speed: number?,
}
export type Delta = { attack: number?, defense: number? }

local CharacterStats = {}

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function defOf(ctx: Context, itemId: any): any
	local def = if type(ctx.defs) == "table" and type(itemId) == "string" then ctx.defs[itemId] else nil
	return if type(def) == "table" then def else nil
end

local function stateOf(equipment: any): any
	local slots: { [string]: any } = {}
	if type(equipment) == "table" then
		for _, e in ipairs(equipment) do
			if type(e) == "table" and type(e.slot) == "string" and type(e.itemId) == "string" then
				slots[e.slot] = { instanceId = e.instanceId, itemId = e.itemId, extras = {} }
			end
		end
	end
	return { slots = slots }
end

local function attackOf(ctx: Context, itemId: any): number?
	local def = defOf(ctx, itemId)
	if def == nil or def.Type ~= "Tool" then
		return nil
	end
	local damage = def.Damage
	local entries = if ctx.conditions then ctx.conditions(itemId) else nil
	local best = if entries then entries[1] else nil
	if best ~= nil and finite(best.damage) then
		damage = best.damage
	end
	if not finite(damage) then
		return nil
	end
	return ctx.adapter.scaleDamage(damage, ctx.damageMult)
end

function CharacterStats.compute(ctx: Context): Stats
	local defense = ctx.core.totalArmor(stateOf(ctx.equipment), ctx.defs)
	local speed = nil
	if finite(ctx.walkSpeedMult) then
		speed = ctx.adapter.BASE_WALK_SPEED * (ctx.walkSpeedMult :: number)
	end
	return {
		attack = attackOf(ctx, ctx.heldItemId),
		defense = defense,
		reduction = math.clamp(1 - ctx.core.mitigate(100, defense) / 100, 0, 1),
		health = ctx.maxHealth,
		stamina = ctx.adapter.ENERGY_MAX,
		speed = speed,
	}
end

-- What taking `itemId` would change. nil for items that change nothing here or that the server would refuse
-- (two-handed weapon and shield).
function CharacterStats.compare(ctx: Context, itemId: any): Delta?
	local def = defOf(ctx, itemId)
	if def == nil then
		return nil
	end
	local state = stateOf(ctx.equipment)
	if def.Type == "Armor" then
		local plan = ctx.core.planEquip(
			state,
			ctx.defs,
			{ instanceId = "preview", itemId = itemId },
			nil,
			{ heldWeaponId = ctx.heldItemId }
		)
		if not plan then
			return nil
		end
		return {
			defense = ctx.core.totalArmor(plan.state, ctx.defs) - ctx.core.totalArmor(state, ctx.defs),
		}
	end
	if not ctx.core.weaponConflict(state, ctx.defs, itemId) then
		return nil
	end
	local attack = attackOf(ctx, itemId)
	if attack == nil then
		return nil
	end
	return { attack = attack - (attackOf(ctx, ctx.heldItemId) or 0) }
end

return CharacterStats
