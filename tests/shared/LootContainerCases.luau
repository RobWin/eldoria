--!strict
-- Tests for src/server/LootContainerService.luau (the real module over the real WorldGrantRules and CampGuards with fake
-- services), src/server/HouseLootRules.luau (pure) and the wiring of HouseContainers. No Studio execution.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local point: any = {}
point.__sub = function(a: any, b: any): any
	return { Magnitude = math.abs(a.x - b.x) }
end
local function at(x: number): any
	return setmetatable({ x = x }, point)
end

local function newPlayer(x: number, health: number?): any
	local parts: any = {
		Humanoid = { Health = health or 100 },
		HumanoidRootPart = { Position = at(x) },
	}
	local character = {
		FindFirstChildOfClass = function(_self: any, name: string): any
			return parts[name]
		end,
		FindFirstChild = function(_self: any, name: string): any
			return parts[name]
		end,
	}
	return { Character = character }
end

-- One container in front of a player. options: roll, grant, guard, isOpen, noBridge.
local function setup(s: any, options: any): any
	local w: any = { rolls = 0, asked = {}, emptied = 0, refilled = 0, player = newPlayer(3) }
	local grant = options.grant or function(): boolean
		return true
	end
	local bridge = {
		Invoke = function(_self: any, player: any, itemId: string, count: number): (any, any)
			table.insert(w.asked, { player = player, itemId = itemId, count = count })
			return grant(itemId, count)
		end,
	}
	w.env = s.load(if options.noBridge then nil else bridge)
	w.guards = w.env.guards
	local trigger: any = nil
	local prompt = {
		Parent = { Position = at(0) },
		MaxActivationDistance = 6,
		Triggered = {
			Connect = function(_self: any, run: any)
				trigger = run
			end,
		},
	}
	w.prompt = prompt
	w.env.service.start()
	w.env.service.attach({
		prompt = prompt,
		container = "the crate",
		guard = options.guard,
		label = "crate",
		isOpen = options.isOpen,
		allowed = options.allowed,
		noRefill = options.noRefill,
		roll = function(): any
			w.rolls += 1
			return options.roll(w.rolls)
		end,
		onEmptied = function()
			w.emptied += 1
		end,
		onRefilled = function()
			w.refilled += 1
		end,
	})
	function w.search(player: any?)
		trigger(player or w.player)
	end
	-- What the client shows for a notice: a string as it is, { key, args } through the catalog.
	function w.text(notice: any, language: string?): string
		local resolved = s.loc.resolve(notice.text, language or "en-us")
		return resolved
	end
	function w.said(): string
		local last = w.env.notices[#w.env.notices]
		return if last then w.text(last) else ""
	end
	return w
end

local cases: { Case } = {
	{
		name = "loot container: repeated Search of an empty one never rolls again and never asks the bridge",
		run = function(s)
			local w = setup(s, {
				roll = function(): any
					return {}
				end,
			})
			for _ = 1, 6 do
				w.search()
			end
			check(w.rolls == 1 and #w.asked == 0, "one roll, no grant")
			check(w.emptied == 1 and #w.env.delays == 1, "closed once, one refill")
			check(#w.env.notices == 6 and has(w.said(), "The crate is empty"), "the player is told")
			check(w.env.delays[1].seconds == 180, "refill after 180 s")
			w.env.delays[1].run()
			check(w.refilled == 1, "refilled")
			w.search()
			check(w.rolls == 2 and #w.env.delays == 2, "the refill rolls once")
		end,
	},
	{
		name = "loot container: an owner-bound one-time chest refuses others silently, is checked per grant and never refills",
		run = function(s)
			local owner = newPlayer(3)
			local stranger = newPlayer(2)
			local asked = 0
			local w = setup(s, {
				allowed = function(who: any): boolean
					asked += 1
					return who == owner
				end,
				noRefill = true,
				roll = function(): any
					return { { itemId = "LeatherCap", count = 1 } }
				end,
			})
			w.search(stranger)
			check(
				#w.asked == 0 and #w.env.notices == 0 and w.rolls == 0,
				"a stranger learns and gets nothing"
			)
			w.search(owner)
			check(
				#w.asked == 1 and w.asked[1].player == owner and w.asked[1].itemId == "LeatherCap",
				"owner granted"
			)
			check(asked >= 3, "asked before the content and again before the grant")
			check(w.emptied == 1 and #w.env.delays == 0, "emptied once, no refill scheduled")
			w.search(owner)
			check(#w.asked == 1, "nothing a second time")
			-- Allowed turns false between the first check and the grant: no grant, the loot stays.
			local revoked = false
			local v = setup(s, {
				allowed = function(): boolean
					return not revoked
				end,
				roll = function(): any
					revoked = true
					return { { itemId = "LeatherCap", count = 1 } }
				end,
			})
			v.search()
			check(#v.asked == 0, "no grant after the permission was lost")
		end,
	},
	{
		name = "loot container: repeated Search of a looted one grants once",
		run = function(s)
			local w = setup(s, {
				roll = function(n: number): any
					return { { itemId = "Wood", count = n } }
				end,
			})
			w.search()
			w.search()
			w.search(newPlayer(2))
			check(#w.asked == 1 and w.asked[1].player == w.player and w.asked[1].count == 1, "one grant")
			check(w.text(w.env.notices[1]) == "Found 1x Name of Wood!", w.text(w.env.notices[1]))
			check(w.env.notices[1].text.key == "loot.found", "sent as a catalog key")
			check(w.text(w.env.notices[1], "de-de") == "Gefunden: 1x Name of Wood!", "German")
			check(has(w.said(), "is empty"), "empty for the next one")
			w.env.delays[1].run()
			w.search()
			check(#w.asked == 2 and w.asked[2].count == 2, "fresh roll after the refill")
		end,
	},
	{
		name = "loot container: a partial grant tells and removes only what was granted",
		run = function(s)
			local full = true
			local w = setup(s, {
				roll = function(): any
					return { { itemId = "Wood", count = 3 }, { itemId = "Herb", count = 1 } }
				end,
				grant = function(itemId: string): (boolean, string?)
					if itemId == "Wood" and full then
						return false, "full"
					end
					return true, nil
				end,
			})
			w.search()
			check(#w.asked == 2 and w.said() == "Found 1x Name of Herb!", w.said())
			check(w.emptied == 0 and #w.env.delays == 0, "still open: no refill yet")
			w.search()
			check(
				#w.asked == 3 and w.asked[3].itemId == "Wood" and #w.env.notices == 1,
				"only the rest again"
			)
			full = false
			w.search(newPlayer(1))
			check(#w.asked == 4 and w.asked[4].itemId == "Wood" and w.asked[4].count == 3, "the same rest")
			check(w.said() == "Found 3x Name of Wood!" and w.rolls == 1, "no new roll")
			check(w.emptied == 1 and #w.env.delays == 1, "closed now")
		end,
	},
	{
		name = "loot container: living guards, a missing bridge and a failing bridge keep the loot",
		run = function(s)
			local function wood(): any
				return { { itemId = "Wood", count = 1 } }
			end
			local w = setup(s, { roll = wood, guard = "Wreck" })
			w.search()
			check(w.rolls == 0 and has(w.said(), "Die Wachen leben noch"), "locked before anything is rolled")
			w.guards.register(function(id: string): boolean
				return id == "Wreck"
			end)
			w.search()
			check(#w.asked == 1, "open after the fight")

			w = setup(s, { roll = wood, noBridge = true })
			w.search()
			check(w.rolls == 0 and w.emptied == 0 and #w.env.warned == 1, "no bridge: closed")

			local broken = true
			w = setup(s, {
				roll = wood,
				grant = function(): any
					if broken then
						error("boom")
					end
					return true
				end,
			})
			w.search()
			check(w.emptied == 0 and #w.env.notices == 0, "an error grants nothing")
			broken = false
			w.search()
			check(w.rolls == 1 and w.emptied == 1, "the roll waited")
		end,
	},
	{
		name = "loot container: only a living player in reach of an open lid can search",
		run = function(s)
			local open = false
			local w = setup(s, {
				roll = function(): any
					return { { itemId = "Wood", count = 1 } }
				end,
				isOpen = function(): boolean
					return open
				end,
			})
			w.search()
			check(w.rolls == 0, "closed lid")
			open = true
			w.search(newPlayer(10.5))
			w.search(newPlayer(3, 0))
			w.search({})
			check(w.rolls == 0 and #w.env.notices == 0, "too far, dead or without a character")
			w.search(newPlayer(9.5))
			check(w.rolls == 1 and #w.asked == 1, "in reach with the latency slack")
		end,
	},
	{
		name = "loot container: a refused place gives the reason, rolls nothing and tells nothing about the content",
		run = function(s)
			local w = setup(s, {
				roll = function(): any
					return {}
				end,
			})
			local asked: any = nil
			w.env.refuse = function(player: any, container: any): string?
				asked = { player, container }
				return "wall"
			end
			w.search()
			check(asked[1] == w.player and asked[2] == "the crate", "asked for this player and container")
			check(
				w.rolls == 0 and w.said() == "wall" and w.env.notices[1].color == "red",
				"refused with a reason"
			)
			w.env.refuse = nil
			w.search()
			check(w.rolls == 1 and has(w.said(), "is empty"), "allowed")
			w.env.refuse = function(): string?
				return "wall"
			end
			w.search()
			check(w.said() == "wall", "an empty one is not given away")
		end,
	},
	{
		name = "loot container: the place is checked again for every item, the rest stays inside",
		run = function(s)
			local w: any
			local function two(): any
				return { { itemId = "Wood", count = 1 }, { itemId = "Herb", count = 1 } }
			end
			w = setup(s, {
				roll = two,
				grant = function(): boolean
					w.env.refuse = function(): string?
						return "wall"
					end
					return true
				end,
			})
			w.search()
			check(#w.asked == 1 and w.emptied == 0, "nothing after the player left")
			check(w.text(w.env.notices[1]) == "Found 1x Name of Wood!" and w.said() == "wall", "told both")
			w.env.refuse = nil
			w.search()
			check(#w.asked == 2 and w.asked[2].itemId == "Herb" and w.rolls == 1, "the rest, once")
			w = setup(s, {
				roll = two,
				grant = function(): boolean
					w.player.Character = nil
					return true
				end,
			})
			w.search()
			check(#w.asked == 1 and w.emptied == 0, "out of reach in between")
		end,
	},
	{
		name = "house loot: 35 % empty, 55 % one common, 9 % two common, 1 % one weapon or armor",
		run = function(s)
			local loot = s.loot
			local function near(a: number, b: number): boolean
				return math.abs(a - b) < 1e-9
			end
			check(
				near(loot.EMPTY, 0.35) and near(loot.ONE_COMMON, 0.55) and near(loot.TWO_COMMON, 0.09),
				"shares"
			)
			local rares = 0
			local function rare(): string?
				rares += 1
				return "IronSword"
			end
			local function rolls(first: number): any
				local used = false
				return loot.rolls(function(): number
					local u = if used then 0.5 else first
					used = true
					return u
				end, rare)
			end
			check(#rolls(0) == 0 and #rolls(0.349) == 0, "empty")
			check(#rolls(0.351) == 1 and #rolls(0.899) == 1, "one")
			check(#rolls(0.901) == 2 and #rolls(0.989) == 2 and rares == 0, "two")
			local found = rolls(0.991)
			check(
				#found == 1 and found[1].itemId == "IronSword" and found[1].count == 1 and rares == 1,
				"rare"
			)
			local fallback = loot.rolls(function(): number
				return 0.995
			end, function(): string?
				return nil
			end)
			check(#fallback == 1 and s.items[fallback[1].itemId], "an empty pool gives a common item")
		end,
	},
	{
		name = "house loot: the common table holds real Common items in valid amounts",
		run = function(s)
			for _, row in ipairs(s.loot.COMMON) do
				local item = s.items[row[1]]
				check(item, "unknown item " .. tostring(row[1]))
				check((item.rarity or "Common") == "Common", row[1] .. " is not common")
				check(item.Type ~= "Weapon" and item.Type ~= "Armor", row[1] .. " is gear")
				check(s.rules.validCount(row[2]) and s.rules.validCount(row[3]) and row[2] <= row[3], row[1])
				check(row[4] > 0, row[1] .. " weight")
			end
			for i = 0, 99 do
				for _, second in ipairs({ 0, 0.5, 0.999999 }) do
					local first = true
					local one = s.loot.common(function(): number
						local u = if first then i / 100 else second
						first = false
						return u
					end)
					check(s.rules.validCount(one.count) and one.count <= 3, "amount")
				end
			end
		end,
	},
	{
		name = "house containers wiring: after the chests, on the server, through doors and service, within the caps",
		run = function(s)
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			check(has(chests, "\tplaceRealmChests()\n\tplaceHouseContainers()\n"), "chests first in a realm")
			local listAt = string.find(chests, "for _, loc in ipairs(LOCATIONS) do", 1, true)
			local lastAt = string.find(chests, "\nplaceHouseContainers()\n", 1, true)
			check(listAt and lastAt and listAt < lastAt, "chests first in the sandbox")
			check(
				has(chests, "chests = chestSpots,") and has(chests, "table.insert(chestSpots, position)"),
				"reserved"
			)
			check(has(chests, "HouseLootRules.rolls(math.random, rollRare)"), "house loot")
			local houses = s.read("src/server/HouseContainers.luau")
			check(has(houses, "HouseLayout.allowance(ContainerUse.used())"), "caps")
			check(has(houses, "model:AddTag(TAG)") and has(houses, "opens = true"), "opened first")
			check(
				has(houses, 'model:SetAttribute("Doorway", false)'),
				"a player beside a lid does not hold it open"
			)
			check(not has(houses, "GetDescendants"), "no scan of the place")
			local doors = s.read("src/server/EldoriaDoors.server.luau")
			check(has(doors, 'entry.model:GetAttribute("Doorway") ~= false'), "real doors keep the check")
			local client = s.read("src/client/EldoriaDoors.client.luau")
			check(has(client, 'GetAttribute("SlideDistance")'), "drawers slide")
		end,
	},
}

return cases
