--[[
	Eldoria enemy marks (#345) - what the server checks about a marked enemy: is it a living direct child of
	Workspace.Enemies, how far away is it, is a world block in between. Rules live in NavigationParty.mark.
	The world comes in through deps, so the checks run in Lune. Characters and enemies never count as
	obstacles, and invisible parts without collision are seen through (shared/SightRay, the see-through rule
	of EnemyHost); EnemyHost itself still has its own 4-step loop.
]]

local EnemyMarkProbe = {}

export type Deps = {
	isInstance: (value: any) -> boolean,
	enemies: () -> Instance?,
	characters: () -> { Instance },
	blocked: (from: Vector3, to: Vector3, ignore: { Instance }) -> boolean,
}

local function rootOf(model: any): any
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root ~= nil and root:IsA("BasePart") then root else nil
end

local function living(model: any): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and not model:GetAttribute("Dead")
end

-- "ok", "not_enemy" or "dead". Accepts any client value.
function EnemyMarkProbe.classify(deps: Deps, target: any): string
	local folder = deps.enemies()
	if folder == nil or not deps.isInstance(target) or not target:IsA("Model") or target.Parent ~= folder then
		return "not_enemy"
	end
	if rootOf(target) == nil or target:FindFirstChildOfClass("Humanoid") == nil then
		return "not_enemy"
	end
	return if living(target) then "ok" else "dead"
end

-- The probe for one player's character (nil or dead: every target is out of range).
function EnemyMarkProbe.new(deps: Deps, character: any): any
	local origin = if character ~= nil and living(character) then rootOf(character) else nil
	return {
		classify = function(target: any): string
			return EnemyMarkProbe.classify(deps, target)
		end,
		distance = function(target: any): number?
			return if origin ~= nil then (rootOf(target).Position - origin.Position).Magnitude else nil
		end,
		visible = function(target: any): boolean
			local ignore = deps.characters()
			table.insert(ignore, deps.enemies() :: Instance)
			local eye = (character:FindFirstChild("Head") or origin).Position
			-- Body or head is enough: an enemy behind a low wall is still seen.
			local head = target:FindFirstChild("Head")
			return not deps.blocked(eye, rootOf(target).Position, ignore)
				or (head ~= nil and head:IsA("BasePart") and not deps.blocked(eye, head.Position, ignore))
		end,
	}
end

return EnemyMarkProbe
