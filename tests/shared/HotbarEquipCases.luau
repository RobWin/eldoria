--!strict
-- Executes src/server/EldoriaHotbar.server.luau on Lune against fake remotes, bridges, Port and Tools
-- and sends slot intents (Studio UNVERIFIED). HandTools is real; the bridge runs its reconcile on the fake Tools.
-- Subject: { modules, fakes, load }.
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
	for _, name in { "SelectSlot", "CycleSlot", "RequestState", "HotbarState" } do
		remotes[name] = hotbar:add(F.newRemoteEvent(name))
	end
	local notify = F.newRemoteEvent("Notify")
	local w = F.newEnvironment(nil, nil, {
		["Eldoria/HotbarRemotes"] = hotbar,
		["Eldoria/Remotes/Notify"] = notify,
	})

	local t: any = { equips = 0, unequips = 0, refused = {}, made = 0, notify = notify }
	local HandTools = s.modules.HandTools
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
	local function newTool(piece: any): any
		local attributes = { ItemId = piece.itemId, HandSlot = piece.slot, InstanceId = piece.instanceId }
		local tool: any = {}
		function tool.IsA(_self: any, class: string): boolean
			return class == "Tool"
		end
		function tool.GetAttribute(_self: any, key: string): any
			return attributes[key]
		end
		function tool.Destroy(_self: any)
			for _, list in { held, backpack } do
				local at = table.find(list, tool)
				if at then
					table.remove(list, at)
				end
			end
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

	-- Worn pieces by slot. Two swords of one item, so only the stack id tells them apart.
	t.worn = {
		weapon1 = { slot = "weapon1", instanceId = "g1", itemId = "OldSword" },
		weapon2 = { slot = "weapon2", instanceId = "g2", itemId = "OldSword" },
		tool = { slot = "tool", instanceId = "g3", itemId = "StoneAxe" },
	}
	local function wornPieces(): { any }
		local out = {}
		for _, slot in HandTools.SLOTS do
			table.insert(out, t.worn[slot])
		end
		return out
	end
	local function reconcile()
		if t.noBridge then
			return
		end
		HandTools.reconcile({
			worn = wornPieces,
			tools = function()
				local all = table.clone(held)
				table.move(backpack, 1, #backpack, #all + 1, all)
				return all
			end,
			canHold = function(): boolean
				return humanoid.Health > 0
			end,
			make = function(_player: any, piece: any)
				t.made += 1
				table.insert(backpack, newTool(piece))
			end,
		}, player)
	end
	local storage: { [string]: any } = {
		EldoriaInventoryChanged = { Event = F.newSignal() },
		EldoriaEquipTool = {
			Fire = function(_self: any, who: any, itemId: any)
				expect(who == player and itemId == nil, "the bridge gets no item")
				reconcile()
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
		["Eldoria/QuickSelect"] = s.modules.QuickSelect,
		["Eldoria/CooldownGate"] = s.modules.CooldownGate,
		["ServerScriptService/HandTools"] = HandTools,
		["ServerScriptService/EldoriaSurvivorCorePort"] = {
			wornPieces = wornPieces,
			weaponAllowed = function(_player: any, itemId: string): boolean
				return not t.refused[itemId]
			end,
		},
	}, "EldoriaHotbar")
	s.load("src/server/EldoriaHotbar.server.luau", w.env)
	w.players:join(player)

	function t.select(slot: any)
		w.clock:advance(0.2) -- past the per-player request gate
		remotes.SelectSlot:Fire(player, slot)
	end
	function t.cycle(direction: any)
		w.clock:advance(0.2)
		remotes.CycleSlot:Fire(player, direction)
	end
	-- An inventory sync of EldoriaServer: the Tools first, then the event.
	function t.sync()
		reconcile()
		storage.EldoriaInventoryChanged.Event:Fire(player)
	end
	-- A new character: empty hand, new empty Backpack.
	function t.respawn()
		table.clear(held)
		table.clear(backpack)
	end
	function t.held(): any
		return held[1] and held[1]:GetAttribute("InstanceId")
	end
	function t.tools(): string
		local out = {}
		for _, list in { held, backpack } do
			for _, tool in list do
				table.insert(out, tool:GetAttribute("InstanceId"))
			end
		end
		table.sort(out)
		return table.concat(out, " ")
	end
	-- The last pushed state: selected slot, item ids and stack ids.
	function t.state(): (number, string, string)
		local sent = remotes.HotbarState.sentToClients
		local state = sent[#sent].args[1]
		return state.selected, table.concat(state.slots, ","), table.concat(state.ids, ",")
	end
	t.sync()
	return t
end

local cases: { Case } = {
	{
		name = "hotbar: shows the worn hand slots; 4 and 5 are inert for select and cycle",
		run = function(s)
			local t = world(s)
			local selected, slots, ids = t.state()
			expect(selected == 0 and slots == "OldSword,OldSword,StoneAxe,,", "items " .. slots)
			expect(ids == "g1,g2,g3,,", "ids " .. ids)
			t.select(1)
			for _, slot in { 4, 5, 6, 0, 1.5, "2", 0 / 0 } :: { any } do
				t.select(slot)
				expect(t.held() == "g1" and t.state() == 1, "slot " .. tostring(slot))
			end
			for _, id in { "g2", "g3", "g1" } do
				t.cycle(1)
				expect(t.held() == id, "forwards " .. id)
			end
			t.cycle(-1)
			expect(t.held() == "g3" and t.state() == 3, "backwards")
			t.worn = {}
			t.sync()
			t.cycle(1)
			expect(t.held() == nil and t.state() == 0 and t.tools() == "", "nothing worn, nothing drawn")
		end,
	},
	{
		name = "hotbar: one item in both weapon slots draws two different Tools; again holsters",
		run = function(s)
			local t = world(s)
			t.select(1)
			expect(t.held() == "g1", "weapon1")
			t.select(2)
			expect(t.held() == "g2" and t.state() == 2, "weapon2")
			t.select(2)
			expect(t.held() == nil and t.state() == 0, "holstered")
			expect(t.tools() == "g1 g2 g3" and t.made == 3, "one Tool per worn piece")
		end,
	},
	{
		name = "hotbar: a two-handed weapon is refused at the draw while a shield is worn, nothing changes",
		run = function(s)
			local t = world(s)
			t.worn.weapon2 = { slot = "weapon2", instanceId = "g4", itemId = "ElderStaff" }
			t.sync()
			t.select(1)
			t.refused.ElderStaff = true -- Port.weaponAllowed with a shield
			for _, draw in { t.select, t.cycle } do
				draw(if draw == t.select then 2 else 1)
				expect(t.held() == "g1" and t.state() == 1, "still the sword")
			end
			expect(t.equips == 1 and t.unequips == 0, "no equip call")
			expect(#t.notify.sentToClients == 2, "the player is told")
			t.refused.ElderStaff = nil
			t.select(2)
			expect(t.held() == "g4", "without the shield")
		end,
	},
	{
		name = "hotbar: a respawn draws the worn piece again, its Tool is made once",
		run = function(s)
			local t = world(s)
			t.select(1)
			t.respawn()
			t.select(1) -- the Tools are not there yet: the bridge makes them
			expect(t.held() == "g1" and t.tools() == "g1 g2 g3", "drawn again")
			t.sync()
			expect(t.made == 6 and t.tools() == "g1 g2 g3", "no second Tool")
		end,
	},
	{
		name = "hotbar: a missing Tool times out without a change; a swap in the hand empties it",
		run = function(s)
			local t = world(s)
			t.select(1)
			t.worn.weapon1 = { slot = "weapon1", instanceId = "g9", itemId = "IronSword" }
			t.sync()
			local selected, slots = t.state()
			expect(t.held() == nil and selected == 0, "the old weapon is gone from the hand")
			expect(slots == "IronSword,OldSword,StoneAxe,,", "the new one is shown")
			t.respawn()
			t.noBridge = true
			t.select(1)
			expect(t.held() == nil and t.state() == 0, "no Tool, no selection")
		end,
	},
	{
		name = "hand tools: reconcile destroys foreign, untagged and double Tools; a dead player gets none",
		run = function(s)
			local HandTools = s.modules.HandTools
			local function fake(slot: any, id: any): any
				local tool: any = { alive = true }
				function tool.GetAttribute(_: any, key: string): any
					return if key == "HandSlot" then slot elseif key == "InstanceId" then id else nil
				end
				function tool.Destroy(_: any)
					tool.alive = false
				end
				return tool
			end
			local keep = fake("weapon1", "g1")
			local tools = {
				keep,
				fake("weapon1", "g1"),
				fake("weapon1", "old"),
				fake("weapon2", "g1"),
				fake(nil, nil),
				fake(5, "g1"),
			}
			local made = {}
			local able = false
			local deps = {
				worn = function(): any
					return {
						{ slot = "weapon1", instanceId = "g1", itemId = "OldSword" },
						{ slot = "tool", instanceId = "g2", itemId = "StoneAxe" },
						{ slot = "head", instanceId = "g3", itemId = "LeatherCap" },
					}
				end,
				tools = function(): any
					return tools
				end,
				canHold = function(): boolean
					return able
				end,
				make = function(_: any, piece: any)
					table.insert(made, piece.instanceId)
				end,
			}
			HandTools.reconcile(deps, {})
			for _, tool in tools do
				expect(tool.alive == (tool == keep), "only the first match stays")
			end
			expect(#made == 0, "dead: nothing made")
			tools = { keep }
			able = true
			HandTools.reconcile(deps, {})
			expect(table.concat(made, " ") == "g2", "only the missing hand piece, never armor")
		end,
	},
}

return cases
