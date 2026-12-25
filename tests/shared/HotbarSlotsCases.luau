--!nonstrict
-- Hotbar slots 4 (healing) and 5 (mana), slot-kind styling data, the weapon and tool highlight of the equipment panel,
-- and the server minors of the equipment slice (refusal notices, respawn wear, unworn-Tool guard, CanBeDropped).
-- The Roblox scripts cannot run on Lune: their wiring is checked on the source, the rules on the real pure modules.
-- subject = { Kinds, Healing, View, Core, defs, HandTools, loadQuickHeal(), read }
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	if not condition then
		error(message or "expectation failed", 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local HOTBAR = "src/client/EldoriaHotbar.client.luau"
local CLIENT = "src/client/EldoriaClient.client.luau"
local PANEL = "src/client/EldoriaEquipmentPanel.luau"
local SERVER = "src/server/EldoriaServer.server.luau"

-- A QuickHeal with a fake world: health, inventory, and what was sent or said.
local function healWorld(s: any, inv: any, health: number, maxHealth: number)
	local q = s.loadQuickHeal()
	local w = { sent = {}, said = {}, humanoid = { Health = health, MaxHealth = maxHealth } }
	q.install({
		healing = s.Healing,
		items = s.defs,
		humanoid = function()
			return w.humanoid
		end,
		fire = function(itemId: string)
			table.insert(w.sent, itemId)
		end,
		notify = function(message: string, color: string)
			table.insert(w.said, message .. "|" .. color)
		end,
	})
	q.setInventory(inv)
	w.q = q
	return w
end

local cases: { Case } = {
	{
		name = "slot kinds: weapon, tool, healing and mana each have an icon of Frames, a colour and a short label",
		run = function(s)
			local K = s.Kinds
			expect(table.concat(K.ORDER, ",") == "weapon,tool,healing,mana")
			local colors, labels, shapes = {}, {}, {}
			for _, id in ipairs(K.ORDER) do
				local def = K.get(id)
				expect(def and def.id == id, id)
				expect(#def.label >= 1 and #def.label <= 6, id .. " label is short")
				expect(#def.color == 3, id .. " colour")
				for _, c in ipairs(def.color) do
					expect(c >= 0 and c <= 255 and c % 1 == 0, id .. " colour channel")
				end
				expect(#def.parts >= 2 and #def.parts <= 8, id .. " has an icon")
				local shape = {}
				for _, p in ipairs(def.parts) do
					for _, key in ipairs({ "x", "y", "w", "h" }) do
						expect(type(p[key]) == "number" and p[key] > 0 and p[key] <= 1, id .. " part " .. key)
					end
					expect(type(p.round) == "boolean" and type(p.rot) == "number", id .. " part flags")
					table.insert(
						shape,
						string.format("%g,%g,%g,%g,%s,%g", p.x, p.y, p.w, p.h, tostring(p.round), p.rot)
					)
				end
				expect(not colors[table.concat(def.color, ",")], id .. " colour is its own")
				expect(not labels[def.label], id .. " label is its own")
				expect(not shapes[table.concat(shape, ";")], id .. " icon is its own")
				colors[table.concat(def.color, ",")] = true
				labels[def.label] = true
				shapes[table.concat(shape, ";")] = true
			end
			expect(K.get("nope") == nil and K.get(nil) == nil and K.get(5) == nil)
		end,
	},
	{
		name = "slot kinds: hotbar slots 1-2 weapon, 3 tool, 4 healing, 5 mana; panel slots weapon1, weapon2, tool",
		run = function(s)
			local K = s.Kinds
			local expected = { "weapon", "weapon", "tool", "healing", "mana" }
			for i, kind in ipairs(expected) do
				expect(K.ofHotbarSlot(i) == kind, "hotbar " .. i)
			end
			for _, bad in ipairs({ 0, 6, 1.5, "1", -1 } :: { any }) do
				expect(K.ofHotbarSlot(bad) == nil, "bad slot " .. tostring(bad))
			end
			expect(K.ofEquipSlot("weapon1") == "weapon" and K.ofEquipSlot("weapon2") == "weapon")
			expect(K.ofEquipSlot("tool") == "tool")
			for _, slot in ipairs({ "head", "chest", "offhand", "ring1", "neck", false, 3 } :: { any }) do
				expect(K.ofEquipSlot(slot) == nil, "no kind for " .. tostring(slot))
			end
			-- The hotbar slots 1-3 are exactly the worn hand slots, in the kinds of the panel.
			local hand = { "weapon1", "weapon2", "tool" }
			for i, slot in ipairs(hand) do
				expect(K.ofHotbarSlot(i) == K.ofEquipSlot(slot), "hotbar " .. i .. " matches " .. slot)
			end
			expect(s.Healing.HOTBAR_SLOT == K.HEAL_SLOT and K.ofHotbarSlot(K.HEAL_SLOT) == "healing")
		end,
	},
	{
		name = "hotbar press: 1-3 select, 4 heals, 5 and the rest do nothing, a failed UI kit does nothing at all",
		run = function(s)
			local K = s.Kinds
			for i, action in ipairs({ "select", "select", "select", "heal", "none" }) do
				expect(K.hotbarPress(i, false) == action, "slot " .. i)
				expect(K.hotbarPress(i, nil) == action, "slot " .. i .. " default")
				expect(K.hotbarPress(i, true) == "none", "slot " .. i .. " with the kit failed")
			end
			for _, bad in ipairs({ 0, 6, 9, 2.5, "4", 0 / 0 } :: { any }) do
				expect(K.hotbarPress(bad, false) == "none", "bad " .. tostring(bad))
			end
		end,
	},
	{
		name = "quick heal: count is the total of healing items; use sends the item HealingUse.pick names",
		run = function(s)
			local inv = { Bandage = 2, HealingSalve = 1, Wood = 5, Bread = 3 }
			local w = healWorld(s, inv, 40, 200)
			expect(w.q.count() == 3, "bandages and salve, not wood or bread: " .. w.q.count())
			local want = s.Healing.pick(inv, s.defs, 40, 200)
			expect(want ~= nil)
			expect(w.q.use() == "used" and #w.sent == 1 and w.sent[1] == want, "same pick as the G key")
			expect(#w.said == 0)
			local changes = 0
			w.q.onChanged(function()
				changes += 1
			end)
			w.q.setInventory({ Bandage = 1 })
			expect(changes == 1 and w.q.count() == 1, "the hotbar redraws on a new inventory")
			w.q.setInventory({})
			expect(w.q.count() == 0)
		end,
	},
	{
		name = "quick heal: nothing held, a dead player and an uninstalled module send nothing",
		run = function(s)
			local w = healWorld(s, { Wood = 3 }, 40, 200)
			expect(w.q.use() == "none" and #w.sent == 0 and #w.said == 1, "told once, nothing sent")
			expect(has(w.said[1], "no healing item") and has(w.said[1], "yellow"))
			w.humanoid.Health = 0
			w.q.setInventory({ Bandage = 1 })
			expect(w.q.use() == "dead" and #w.sent == 0 and #w.said == 1, "dead: no intent, no notice")
			local bare = s.loadQuickHeal()
			bare.setInventory({ Bandage = 4 })
			expect(bare.count() == 0 and bare.use() == "off", "not installed")
		end,
	},
	{
		name = "quick heal wiring: G and hotbar slot 4 share QuickHeal.use, no copy of the pick, no server rule",
		run = function(s)
			local client = s.read(CLIENT)
			local hotbar = s.read(HOTBAR)
			expect(has(client, "QuickHeal.use()") and has(client, "Enum.KeyCode[HealingUse.KEY_NAME]"))
			expect(has(client, "QuickHeal.setInventory(inv)"), "the inventory mirror feeds it")
			expect(not has(client, "HealingUse.pick("), "the pick lives in QuickHeal only")
			expect(has(hotbar, "QuickHeal.use()") and not has(hotbar, "HealingUse"), "slot 4 reuses it")
			expect(not has(hotbar, "UseItemRequest"), "the hotbar has no remote of its own for it")
			expect(has(hotbar, "QuickHeal.onChanged(render)"), "count follows the inventory")
			-- Keys and taps both go through pressSlot; only a select intent reaches SelectSlot.
			local _, fires = string.gsub(hotbar, "selectRemote:FireServer", "")
			expect(
				fires == 1 and has(hotbar, "selectRemote:FireServer(index)"),
				"one select call, in pressSlot"
			)
			expect(has(hotbar, "SlotKinds.hotbarPress(index, kitFailed)"))
			expect(has(hotbar, "pressSlot(slot)") and has(hotbar, "pressSlot(i)"), "key and tap")
			-- Keys 1-9 are only bound while the kit works (fallback: the Backpack owns them, key 4 cannot heal).
			local keys = string.find(hotbar, "if not kitFailed then\n\t\tfor slot, keyCode", 1, true)
			expect(
				keys ~= nil and string.find(hotbar, "pressSlot(slot)", keys, true) ~= nil,
				"keys under not kitFailed"
			)
			expect(
				not has(client, "script.Parent.QuickHeal"),
				"required with a timeout like the other siblings"
			)
			expect(has(client, 'WaitForChild("QuickHeal", 10)'))
			local _, feeds = string.gsub(client, "QuickHeal%.setInventory%(inv%)", "")
			expect(feeds == 2, "every inventory listener feeds it: " .. feeds)
			expect(
				has(s.read("src/shared/Eldoria/QuickSelect.luau"), '"inert-slot"'),
				"the server still refuses 4 and 5"
			)
		end,
	},
	{
		name = "quick heal cooldown: fraction from the server clock, clamped, 0 without a source or on bad values",
		run = function(s)
			local clock = { now = 100, readyAt = nil :: any }
			local q = s.loadQuickHeal()
			expect(q.cooldownFraction() == 0, "not installed")
			q.install({
				healing = s.Healing,
				items = s.defs,
				humanoid = function()
					return nil
				end,
				fire = function() end,
				notify = function() end,
				readyAt = function()
					return clock.readyAt
				end,
				now = function()
					return clock.now
				end,
			})
			local total = s.Healing.COOLDOWN_SECONDS
			expect(total > 0, "a real cooldown")
			expect(q.cooldownFraction() == 0, "no attribute: ready")
			clock.readyAt = clock.now + total
			expect(q.cooldownFraction() == 1, "just started")
			clock.now += total / 4
			expect(math.abs(q.cooldownFraction() - 0.75) < 1e-9, "a quarter gone")
			clock.now = clock.readyAt
			expect(q.cooldownFraction() == 0, "ready at the end")
			clock.now += 50
			expect(q.cooldownFraction() == 0, "after the end")
			clock.readyAt = clock.now + total * 5
			expect(q.cooldownFraction() == 1, "clamped to 1")
			for _, bad in { 0 / 0, "x", true } :: { any } do
				clock.readyAt = bad
				expect(q.cooldownFraction() == 0, "bad readyAt " .. tostring(bad))
			end
			clock.readyAt = 200
			clock.now = 0 / 0
			expect(q.cooldownFraction() == 0, "bad clock")
			-- install without a source (the older shape) still works
			local w = healWorld(s, { Bandage = 1 }, 40, 200)
			expect(w.q.cooldownFraction() == 0 and w.q.use() == "used", "no source, use unchanged")
		end,
	},
	{
		name = "quick heal cooldown: refreshCooldown tells the listeners, a throwing listener does not block the others",
		run = function(s)
			local q = s.loadQuickHeal()
			local calls = 0
			local off = q.onChanged(function()
				calls += 1
			end)
			q.onChanged(function()
				error("boom")
			end)
			local before = calls
			q.refreshCooldown()
			expect(calls == before + 1, "listener called")
			off()
			q.refreshCooldown()
			expect(calls == before + 1, "removed listener stays quiet")
		end,
	},
	{
		name = "hotbar cooldown wiring: attribute feeds QuickHeal, hotbar draws only setCooldown per frame (source pins)",
		run = function(s)
			local client = s.read(CLIENT)
			local hotbar = s.read(HOTBAR)
			expect(
				has(client, "readyAt = function()")
					and has(client, "player:GetAttribute(HealingUse.READY_ATTRIBUTE)")
			)
			expect(has(client, "workspace:GetServerTimeNow()"), "server time")
			expect(
				has(
					client,
					"player:GetAttributeChangedSignal(HealingUse.READY_ATTRIBUTE):Connect(QuickHeal.refreshCooldown)"
				),
				"attribute changes reach QuickHeal"
			)
			expect(not has(hotbar, "HealingUse"), "the hotbar stays free of the healing rules")
			expect(not has(hotbar, "no cooldown source"), "stale header removed")
			expect(has(hotbar, "QuickHeal.cooldownFraction()"), "fraction from QuickHeal")
			-- per frame: setCooldown only, never render()
			local beat = string.find(hotbar, "RunService.Heartbeat:Connect(function()", 1, true)
			expect(beat ~= nil, "a heartbeat while cooling")
			local close = string.find(hotbar, "\n\t\tend)\n", beat :: number, true)
			local body = string.sub(hotbar, beat :: number, close or (beat :: number) + 200)
			expect(has(body, "applyCooldown()") and has(body, "stopCooldown()"), "applies and stops at 0")
			expect(not has(body, "render()"), "no full render per frame")
			local _, connects = string.gsub(hotbar, "RunService%.Heartbeat:Connect", "")
			expect(connects == 1, "one connection site")
			expect(has(hotbar, "cooldownConnection:Disconnect()"), "disconnects")
			-- rebuild destroys the slots: render (called after every rebuild) redraws the overlay
			local rebuildAt = string.find(hotbar, "local function rebuild()", 1, true) :: number
			local stateAt = string.find(hotbar, "stateRemote.OnClientEvent:Connect", 1, true) :: number
			local renderAfter = string.find(hotbar, "\trender()", stateAt, true)
			expect(rebuildAt < stateAt and renderAfter ~= nil, "state handler renders after the rebuild")
			local render = string.sub(
				hotbar,
				string.find(hotbar, "local function render()", 1, true) :: number,
				rebuildAt
			)
			expect(has(render, "watchCooldown()"), "render restarts the overlay")
			expect(
				has(hotbar, "stopCooldown()\n\t\tfor _, slot in ipairs(slots)")
					or has(hotbar, "kitReady = false\n\t\tstopCooldown()"),
				"kit failure stops it"
			)
		end,
	},
	{
		name = "healing tooltip does not claim only G",
		run = function(s)
			local text = s.Healing.describe(s.defs.Bandage)
			expect(has(text, "G") and has(text, "slot 4"), text)
			expect(has(text, "health in"), "the effect is still described")
			expect(s.Healing.describe(s.defs.Bread) == nil)
		end,
	},
	{
		name = "kind icons: dimming colours only the parts, never the transparent container",
		run = function(s)
			local function newInstance(class: string): any
				local o: any = { ClassName = class, kids = {}, BackgroundTransparency = 0 }
				function o.GetChildren(self: any): { any }
					return table.clone(self.kids)
				end
				function o.IsA(_self: any, other: string): boolean
					return other == class
				end
				return setmetatable(o, {
					__newindex = function(t: any, key: string, value: any)
						rawset(t, key, value)
						if key == "Parent" and value then
							table.insert(value.kids, t)
						end
					end,
				})
			end
			local env = {
				Instance = { new = newInstance },
				Color3 = {
					fromRGB = function(r: number, g: number, b: number): any
						return { r, g, b }
					end,
				},
				Vector2 = {
					new = function(x: number, y: number): any
						return { x, y }
					end,
				},
				UDim2 = {
					fromScale = function(x: number, y: number): any
						return { x, y }
					end,
					fromOffset = function(x: number, y: number): any
						return { x, y }
					end,
				},
				UDim = {
					new = function(a: number, b: number): any
						return { a, b }
					end,
				},
			}
			local Icons = s.loadHudIcons(env)
			local holder = newInstance("Frame")
			local kind = s.Kinds.get("weapon")
			local icon = Icons.fromParts(holder, nil, kind.parts, kind.color)
			expect(icon.BackgroundTransparency == 1, "the container starts clear")
			Icons.setTransparency(icon, 0.45)
			expect(icon.BackgroundTransparency == 1, "the container stays clear (no grey square)")
			local frames = 0
			for _, child in icon:GetChildren() do
				if child:IsA("Frame") then
					frames += 1
					expect(child.BackgroundTransparency == 0.45, "a part is dimmed")
				end
			end
			expect(frames == #kind.parts, "one Frame per part")
			for _, path in ipairs({ HOTBAR, PANEL }) do
				local text = s.read(path)
				expect(not has(text, "GetDescendants"), path .. " must not recolour descendants")
				expect(has(text, "HudIcons.setTransparency("), path)
			end
		end,
	},
	{
		name = "kind styling is drawn from Frames: no font glyph, no asset id, shown while empty",
		run = function(s)
			local icons = s.read("src/client/HudIcons.luau")
			local from = string.find(icons, "function HudIcons.fromParts", 1, true)
			expect(from ~= nil)
			local body = string.sub(icons, from)
			expect(not has(body, "TextLabel") and not has(body, "ImageLabel") and not has(body, "rbxassetid"))
			for _, path in ipairs({ HOTBAR, PANEL, "src/shared/Eldoria/SlotKinds.luau" }) do
				expect(
					not string.find(s.read(path), "rbxassetid%s*:")
						and not string.find(s.read(path), "rbxassetid://"),
					path
				)
			end
			local hotbar = s.read(HOTBAR)
			-- The kind icon is not inside UiKit's own icon frame (setItem(nil) clears that one) and shows when empty.
			expect(has(hotbar, "decorate(slot, i)") and has(hotbar, "icon.Visible = itemId == nil"))
			expect(has(hotbar, "KindLabel") and has(hotbar, "KindBar"), "colour and label")
			expect(
				has(hotbar, 'name = "Disabled"') or has(hotbar, 'veil.Name = "Disabled"'),
				"slot 5 looks disabled"
			)
			local panel = s.read(PANEL)
			expect(
				has(panel, "markKind(b, slot, v.empty or v.itemId == nil,")
					and has(panel, "SlotKinds.get(kind)")
			)
		end,
	},
	{
		name = "panel highlight: a selected weapon or tool lights exactly the panel slots it fits, nothing else",
		run = function(s)
			local K = s.Kinds
			local function slots(itemId)
				return table.concat(K.panelSlotsFor(s.defs[itemId], s.Core), ",")
			end
			expect(slots("OldSword") == "weapon1,weapon2", slots("OldSword"))
			expect(slots("StoneAxe") == "tool", slots("StoneAxe"))
			for _, itemId in ipairs({ "LeatherCap", "WoodenShield", "Bandage", "Wood" }) do
				if s.defs[itemId] then
					expect(slots(itemId) == "", itemId .. " lights nothing: " .. slots(itemId))
				end
			end
			for itemId, def in pairs(s.defs) do
				if def.Type == "Tool" and def.equipSlot == "weapon" then
					expect(slots(itemId) == "weapon1,weapon2", itemId)
				elseif def.Type == "Tool" and def.equipSlot == "tool" then
					expect(slots(itemId) == "tool", itemId)
				elseif def.Type == "Consumable" then
					expect(slots(itemId) == "", itemId .. " consumable")
				end
			end
			expect(#K.panelSlotsFor(nil, s.Core) == 0 and #K.panelSlotsFor(s.defs.OldSword, nil) == 0)
			-- Only the panel cells light: the hotbar has no highlight for a selected item (slot 4 stays unlit).
			local hotbar = s.read(HOTBAR)
			expect(not has(hotbar, "model.selectedId") and not has(hotbar, "panelSlotsFor"))
			local panel = s.read(PANEL)
			expect(has(panel, "SlotKinds.panelSlotsFor(ItemData.Items[stack.itemId], core)"))
			expect(has(panel, "EquipmentView.isEquippable(stack, ItemData.Items)"), "same rule as the click")
		end,
	},
	{
		name = "equip refusals: every reason of the owner has a text, an unknown one the generic one",
		run = function(s)
			local V = s.View
			for _, code in ipairs({
				"not_allowed",
				"full",
				"unavailable",
				"rate_limited",
				"bad_request",
				"not_found",
			}) do
				local text = V.refusalText(code)
				expect(type(text) == "string" and #text > 3, code)
			end
			expect(V.refusalText("full") ~= V.refusalText("not_found"))
			for _, code in ipairs({ "offhand_blocked", "nonsense", 7, false } :: { any }) do
				expect(V.refusalText(code) == V.refusalText("not_allowed"), tostring(code))
			end
			expect(V.refusalText(nil) == "Cannot equip that")
		end,
	},
	{
		name = "server wearFromGrid: full keeps its own notice, every other refusal is told, throttled",
		run = function(s)
			local server = s.read(SERVER)
			local from = string.find(server, "local function wearFromGrid(player, itemId)", 1, true)
			local to = string.find(server, "Remotes.UseItemRequest.OnServerEvent", from, true)
			expect(from and to)
			local body = string.sub(server, from, to)
			expect(has(body, 'elseif code == "full" then\n\t\tnotifyFull(player)'))
			expect(has(body, "WorldGrantRules.allowNotify(wearNoticeAt, player, os.clock(), 1)"))
			expect(has(body, 'notify(player, EquipmentView.refusalText(code), "yellow")'))
			expect(has(server, "wearNoticeAt[player] = nil"), "cleared on leave")
			expect(has(body, 'refusalText("not_found")'), "a missing stack is told too")
		end,
	},
	{
		name = "server respawn: the starter kit is worn first (only once granted), then the Tools follow the worn pieces",
		run = function(s)
			local server = s.read(SERVER)
			local from = string.find(server, "player.CharacterAdded:Connect(function(character)", 1, true)
			expect(from ~= nil)
			local wear = string.find(
				server,
				"if starterKitGranted[player.UserId] then\n\t\t\twearStarterKit(player)",
				from,
				true
			)
			local reconcile = string.find(server, "reconcileHandTools(player) -- the old Tools", from, true)
			expect(wear and reconcile and wear < reconcile, "wear before reconcile")
			expect(reconcile - wear < 600, "in the same handler")
			local _, wears = string.gsub(server, "wearStarterKit%(player%)", "")
			expect(wears == 4, "definition and use sites: " .. wears) -- the definition, the grant, replaceInventory and here
		end,
	},
	{
		name = "weapon guard: a Tool of no worn piece is rejected, a worn one is judged by the two-handed rule only",
		run = function(s)
			local H = s.HandTools
			local function tool(slot: string?, id: string?)
				local attributes = { HandSlot = slot, InstanceId = id }
				return {
					GetAttribute = function(_self: any, key: string): any
						return attributes[key]
					end,
				}
			end
			local worn = {
				{ slot = "weapon1", instanceId = "g1", itemId = "OldSword" },
				{ slot = "tool", instanceId = "g3", itemId = "StoneAxe" },
			}
			expect(H.isWornTool(tool("weapon1", "g1"), worn), "the worn sword")
			expect(not H.isWornTool(tool("weapon1", "g2"), worn), "same slot, another stack: a stale Tool")
			expect(not H.isWornTool(tool("weapon2", "g1"), worn), "same stack, another slot")
			expect(not H.isWornTool(tool(nil, nil), worn), "an untagged Tool with an ItemId")
			expect(not H.isWornTool(tool("weapon1", "g1"), {}), "nothing worn")
			expect(H.guardNotice(true) ~= H.guardNotice(false) and has(H.guardNotice(true), "shield"))
			local server = s.read(SERVER)
			local from = string.find(server, "local function guardWeapons(player, character)", 1, true)
			local body = string.sub(server, from, from + 2200)
			expect(has(body, "HandTools.isWornTool(child, SurvivorCorePort.wornPieces(player))"))
			expect(not has(body, 'child:GetAttribute("ItemId") ~= itemId'))
			expect(has(body, "HandTools.guardNotice(worn)"))
		end,
	},
	{
		name = "hand tools cannot be dropped by the client",
		run = function(s)
			local server = s.read(SERVER)
			local from = string.find(server, "local function makeToolInstance(player, piece)", 1, true)
			local to = string.find(server, "reconcileHandTools = function(player)", from, true)
			local body = string.sub(server, from, to)
			expect(has(body, "tool.CanBeDropped = false"))
			expect(string.find(body, "SetAttribute%(HandTools.INSTANCE_ATTRIBUTE, piece.instanceId%)") ~= nil)
		end,
	},
}

return cases
