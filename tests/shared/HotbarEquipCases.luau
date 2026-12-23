--!strict
-- Executes src/server/EldoriaHotbar.server.luau on Lune against fake remotes, bridges, Port and Tools
-- and sends Equip intents (Studio UNVERIFIED). Subject: { modules, fakes, load }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function world(s: any): any
	local F = s.fakes
	local hotbar = F.newFolder("HotbarRemotes")
	local remotes: { [string]: any } = {}
	for _, name in { "SelectSlot", "AssignSlot", "CycleSlot", "RequestState", "EquipItem", "HotbarState" } do
		remotes[name] = hotbar:add(F.newRemoteEvent(name))
	end
	local notify = F.newRemoteEvent("Notify")
	local w = F.newEnvironment(nil, nil, {
		["Eldoria/HotbarRemotes"] = hotbar,
		["Eldoria/Remotes/Notify"] = notify,
	})

	local t: any = { equips = 0, unequips = 0, refused = {}, noBridge = {}, notify = notify }
	local held: { any } = {}
	local backpack: { any } = {}
	local function move(tool: any, to: { any })
		for _, list in { held, backpack } do
			local at = table.find(list, tool)
			if at then
				table.remove(list, at)
			end
		end
		table.insert(to, tool)
	end
	local function newTool(itemId: string): any
		local tool: any = {}
		function tool.IsA(_self: any, class: string): boolean
			return class == "Tool"
		end
		function tool.GetAttribute(_self: any, key: string): any
			return if key == "ItemId" then itemId else nil
		end
		return tool
	end

	local humanoid = F.newHumanoid()
	function humanoid.UnequipTools(_self: any)
		t.unequips += 1
		while held[1] do
			move(held[1], backpack)
		end
	end
	function humanoid.EquipTool(_self: any, tool: any)
		t.equips += 1
		while held[1] do
			move(held[1], backpack)
		end
		move(tool, held)
	end
	local character = F.newCharacter(humanoid)
	character.GetChildren = function()
		return table.clone(held)
	end
	local findHumanoid = character.FindFirstChildOfClass
	character.FindFirstChildOfClass = function(self: any, class: string): any
		if class == "Tool" then
			return held[1]
		end
		return findHumanoid(self, class)
	end
	local player = F.newPlayer("Hero")
	player.Character = character
	player.FindFirstChildOfClass = function(_self: any, class: string): any
		if class ~= "Backpack" then
			return nil
		end
		return {
			GetChildren = function()
				return table.clone(backpack)
			end,
		}
	end

	local inv = { OldSword = 1, StoneAxe = 1 }
	local storage: { [string]: any } = {
		EldoriaGetInventory = {
			Invoke = function()
				return inv
			end,
		},
		EldoriaInventoryChanged = { Event = F.newSignal() },
		EldoriaEquipTool = {
			Fire = function(_self: any, _player: any, itemId: string)
				if not t.noBridge[itemId] then
					table.insert(backpack, newTool(itemId))
				end
			end,
		},
	}
	local getService = w.env.game.GetService
	w.env.game.GetService = function(self: any, name: string): any
		if name == "ServerStorage" then
			return {
				WaitForChild = function(_self: any, child: string): any
					return storage[child]
				end,
			}
		end
		return getService(self, name)
	end
	w.env.task.wait = function(seconds: number)
		w.clock:advance(seconds)
	end
	w.env.warn = function(text: any)
		error("unexpected warn: " .. tostring(text))
	end
	w.env.print = function() end
	w.env.script = F.node({ "ServerScriptService", "EldoriaHotbar" })
	w.env.require = F.makeRequire({
		["Eldoria/ItemData"] = s.modules.ItemData,
		["Eldoria/QuickSelect"] = s.modules.QuickSelect,
		["Eldoria/CooldownGate"] = s.modules.CooldownGate,
		["ServerScriptService/EldoriaSurvivorCorePort"] = {
			weaponAllowed = function(_player: any, itemId: string): boolean
				return not t.refused[itemId]
			end,
		},
	}, "EldoriaHotbar")
	s.load("src/server/EldoriaHotbar.server.luau", w.env)
	w.players:join(player)

	function t.equip(itemId: string)
		w.clock:advance(0.2) -- past the per-player request gate
		remotes.EquipItem:Fire(player, itemId)
	end
	function t.held(): any
		return held[1] and held[1]:GetAttribute("ItemId")
	end
	-- The last pushed state: selected item id ("" = none) and the slot list as one string.
	function t.state(): (string, string)
		local sent = remotes.HotbarState.sentToClients
		local state = sent[#sent].args[1]
		return state.slots[state.selected] or "", table.concat(state.slots, ",")
	end
	function t.drift(itemId: string?)
		while held[1] do
			move(held[1], backpack)
		end
		if itemId then
			local tool = newTool(itemId)
			table.insert(held, tool)
		end
	end
	return t
end

local cases: { Case } = {
	{
		name = "hotbar Equip: a drifted Tool or an empty hand is equipped again, the selection stays",
		run = function(s)
			local t = world(s)
			t.equip("OldSword")
			expect(t.held() == "OldSword" and t.state() == "OldSword", "first equip")
			for _, other in { "StoneAxe", false } :: { any } do
				t.drift(other or nil)
				t.equip("OldSword")
				expect(t.held() == "OldSword" and t.state() == "OldSword", "re-equipped")
			end
			expect(t.equips == 3 and t.unequips == 0, "one equip per intent")
		end,
	},
	{
		name = "hotbar Equip: the item already held is left alone, never holstered",
		run = function(s)
			local t = world(s)
			t.equip("OldSword")
			t.equip("OldSword")
			expect(t.held() == "OldSword" and t.state() == "OldSword", "still held")
			expect(t.equips == 1 and t.unequips == 0, "no second equip")
		end,
	},
	{
		name = "hotbar Equip: shield refusal, bridge timeout and an unowned item keep the state",
		run = function(s)
			local t = world(s)
			t.equip("OldSword")
			local _, slots = t.state()
			local function unchanged(label: string)
				local selected, now = t.state()
				expect(t.held() == "OldSword" and selected == "OldSword" and now == slots, label)
				expect(t.equips == 1 and t.unequips == 0, label .. ": no equip call")
			end
			t.refused.StoneAxe = true
			t.equip("StoneAxe")
			unchanged("shield")
			expect(#t.notify.sentToClients == 1, "player told")
			t.refused.StoneAxe = nil
			t.noBridge.StoneAxe = true
			t.equip("StoneAxe")
			unchanged("timeout")
			t.equip("WoodenShield")
			unchanged("unowned")
			t.equip("NoSuchItem")
			unchanged("unknown")
		end,
	},
}

return cases
