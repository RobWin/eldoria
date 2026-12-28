--!strict
-- Tests for src/server/ContainerAccess.luau: the real module on real instances with an injected raycast, plus the wiring
-- of the doors, chests and house containers. No Studio execution: the engine raycast itself is not covered.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- A chest at the back wall of a room (x -8..8, z -6..6) in a turned and moved house; its front looks to +Z.
local function setup(s: any, world: any?): any
	local Vector3, CFrame, Instance = s.roblox.Vector3, s.roblox.CFrame, s.roblox.Instance
	local w: any = { access = s.load(world), frame = CFrame.new(300, 20, -80) * CFrame.Angles(0, 0.8, 0) }
	w.vec = Vector3.new
	function w.body(x: number, y: number, z: number): any
		local character = Instance.new("Model")
		for name, up in { HumanoidRootPart = 0, Head = 1.6 } :: { [string]: number } do
			local part = Instance.new("Part")
			part.Name = name
			part.CFrame = w.frame * CFrame.new(x, y + up, z)
			part.Parent = character
		end
		Instance.new("Humanoid").Parent = character
		return character
	end
	function w.player(x: number, z: number, y: number?): any
		return { Character = w.body(x, y or 3, z) }
	end
	w.chest = Instance.new("Model")
	w.site = {
		frame = w.frame * CFrame.new(0, 1, -5),
		size = Vector3.new(3.2, 2, 2),
		house = { frame = w.frame, room = { x0 = -8, x1 = 8, z0 = -6, z1 = 6, y = 0 } },
	}
	w.wall = Instance.new("Part")
	return w
end

local function free(): any
	return nil
end

local cases: { Case } = {
	{
		name = "container access: in the room in front of it with a free line is allowed",
		run = function(s)
			local w = setup(s)
			w.access.register(w.chest, w.site)
			local player = w.player(1, -2)
			local rays = {}
			local refusal = w.access.refusal(
				player,
				w.chest,
				function(origin: any, direction: any, ignored: any)
					table.insert(
						rays,
						{ origin = origin, to = origin + direction, ignored = table.clone(ignored) }
					)
					return nil
				end
			)
			check(refusal == nil and #rays == 1, "allowed")
			check((rays[1].origin - player.Character.Head.CFrame.Position).Magnitude < 0.01, "from the head")
			check((rays[1].to - w.site.frame.Position).Magnitude < 0.01, "to the container")
			check(
				table.find(rays[1].ignored, w.chest) and table.find(rays[1].ignored, player.Character),
				"container and own body do not count"
			)
		end,
	},
	{
		name = "container access: an unregistered container is refused again (a removed one-time chest)",
		run = function(s)
			local w = setup(s)
			w.access.register(w.chest, w.site)
			local player = w.player(1, -2)
			check(w.access.refusal(player, w.chest, free) == nil, "allowed while registered")
			w.access.unregister(w.chest)
			check(
				w.access.refusal(player, w.chest, free) == w.access.MESSAGES.sight,
				"fail closed afterwards"
			)
		end,
	},
	{
		name = "container access: a wall in between refuses houses and loot chests",
		run = function(s)
			local w = setup(s)
			local function wall(): any
				return w.wall
			end
			w.access.register(w.chest, w.site)
			check(w.access.refusal(w.player(0, -2), w.chest, wall) == w.access.MESSAGES.sight, "house")
			w.access.register(w.chest, { frame = w.site.frame, size = w.site.size })
			check(w.access.refusal(w.player(0, -2), w.chest, wall) == w.access.MESSAGES.sight, "loot chest")
			local calls = 0
			local low = w.access.refusal(w.player(0, -2), w.chest, function(): any
				calls += 1
				return if calls == 1 then w.wall else nil
			end)
			check(low == nil and calls == 2, "something low in front does not hide the top")
		end,
	},
	{
		name = "container access: outside, on another floor or behind it is refused even with a free line",
		run = function(s)
			local w = setup(s)
			w.access.register(w.chest, w.site)
			local said = w.access.MESSAGES
			for _, at in { { 0, -8 }, { 9, -2 }, { -9, -2 }, { 0, 7 }, { 0, -2, -4 }, { 0, -2, 15 } } do
				local refusal = w.access.refusal(w.player(at[1], at[2], at[3]), w.chest, free)
				check(refusal == said.outside, "outside " .. table.concat(at, " "))
			end
			check(w.access.refusal(w.player(3, -5), w.chest, free) == said.front, "beside")
			w.access.register(w.chest, { frame = w.site.frame, size = w.site.size })
			check(w.access.refusal(w.player(0, -8), w.chest, free) == nil, "a loot chest has no front")
		end,
	},
	{
		name = "container access: other characters do not block, a wall behind them does",
		run = function(s)
			local w = setup(s)
			w.access.register(w.chest, w.site)
			local other = w.body(0, 3, -3)
			local function through(behind: any): any
				return function(_origin: any, _direction: any, ignored: any): any
					return if table.find(ignored, other) then behind else other.Head
				end
			end
			check(w.access.refusal(w.player(0, -1), w.chest, through(nil)) == nil, "through a character")
			check(w.access.refusal(w.player(0, -1), w.chest, through(w.wall)) ~= nil, "wall behind him")
			check(w.access.refusal(w.player(0, -1), w.chest, function(): any
				return other.Head
			end) ~= nil, "bounded, then refused")
		end,
	},
	{
		name = "container access: fails closed",
		run = function(s)
			local w = setup(s)
			check(w.access.refusal(w.player(0, -2), w.chest, free) ~= nil, "not registered")
			w.access.register(w.chest, w.site)
			check(w.access.refusal({}, w.chest, free) ~= nil, "no character")
			for _, name in { "Head", "HumanoidRootPart" } do
				local player = w.player(0, -2)
				player.Character[name].Parent = nil
				check(w.access.refusal(player, w.chest, free) ~= nil, "no " .. name)
			end
			for _, bad in { 0 / 0, 40 } do
				local player = w.player(0, -2)
				player.Character.Head.CFrame = s.roblox.CFrame.new(w.vec(bad, bad, bad))
				check(w.access.refusal(player, w.chest, free) ~= nil, "head away from the body")
			end
		end,
	},
	{
		name = "container access: the engine ray skips non-colliding parts, water and the ignored models",
		run = function(s)
			local seen: any = nil
			local result: any = nil
			local w = setup(s, {
				Raycast = function(_self: any, _origin: any, _direction: any, params: any): any
					seen = params
					return result
				end,
			})
			w.access.register(w.chest, w.site)
			check(w.access.refusal(w.player(0, -2), w.chest) == nil, "no hit")
			check(seen.RespectCanCollide and seen.IgnoreWater and seen.FilterType == "Exclude", "params")
			check(table.find(seen.FilterDescendantsInstances, w.chest), "container excluded")
			result = { Instance = w.wall }
			check(w.access.refusal(w.player(0, -2), w.chest) ~= nil, "hit")
		end,
	},
	{
		name = "container access wiring: lids ask before they toggle, doors do not, prompts stay usable",
		run = function(s)
			local doors = s.read("src/server/EldoriaDoors.server.luau")
			local lid = string.find(doors, 'entry.model:GetAttribute("Doorway") == false then', 1, true)
			local ask = string.find(doors, "ContainerAccess.refusal(player, entry.model)", 1, true)
			local tell = string.find(doors, 'Notify:FireClient(player, refusal, "red")', 1, true)
			local toggle = string.find(doors, "Rules.tryToggle(", 1, true)
			check(lid and ask and tell and toggle, "steps")
			check(lid < ask and ask < tell and tell < toggle, "order")
			local houses = s.read("src/server/HouseContainers.luau")
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			check(has(houses, "house = { frame = frame, room = room }"), "house containers know their room")
			local register = string.find(houses, "ContainerAccess.register(model", 1, true)
			local tag = string.find(houses, "model:AddTag(TAG)", 1, true)
			check(register and tag and register < tag, "registered before the doors see it")
			check(
				has(chests, "ContainerAccess.register(chest, { frame = body.CFrame, size = body.Size })"),
				"loot chests: line of sight only"
			)
			for _, text in { doors, houses, chests } do
				check(
					not has(text, "RequiresLineOfSight = true"),
					"the prompt is not hidden by its own container"
				)
			end
		end,
	},
}

return cases
