--!strict
-- #12 slice 1b: pure LoadReadiness decisions (fake signal, fake state) plus source guards for its
-- consumers (Port mutators, EldoriaServer join default and starter kit, EldoriaRaceSystem SelectRace).
-- Subject: { rules, read }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local RACE = "src/server/EldoriaRaceSystem.server.luau"
local MODULE = "src/shared/Eldoria/LoadReadiness.luau"

local function check(condition: any, message: string?)
	if not condition then
		error(message or "assertion failed", 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function slice(text: string, startNeedle: string, endNeedle: string): string
	local a = string.find(text, startNeedle, 1, true)
	check(a, "missing: " .. startNeedle)
	local b = string.find(text, endNeedle, a :: number, true)
	check(b, "missing end after: " .. startNeedle)
	return string.sub(text, a :: number, b :: number)
end

local function count(text: string, needle: string): number
	local n, at = 0, 1
	while true do
		local found = string.find(text, needle, at, true)
		if not found then
			return n
		end
		n += 1
		at = found + #needle
	end
end

-- Fake attribute + changed signal: set(state) updates the value and fires every live handler.
local function newSignal()
	local self =
		{ state = nil :: any, handlers = {} :: { [number]: () -> () }, connects = 0, disconnects = 0 }
	local nextId = 0
	function self.subscribe(handler: () -> ()): () -> ()
		nextId += 1
		local id = nextId
		self.handlers[id] = handler
		self.connects += 1
		return function()
			if self.handlers[id] then
				self.handlers[id] = nil
				self.disconnects += 1
			end
		end
	end
	function self.read(): any
		return self.state
	end
	function self.set(state: any)
		self.state = state
		local list = {}
		for _, h in pairs(self.handlers) do
			table.insert(list, h)
		end
		for _, h in ipairs(list) do
			h()
		end
	end
	function self.live(): number
		local n = 0
		for _ in pairs(self.handlers) do
			n += 1
		end
		return n
	end
	return self
end

local STATES: { any } = { nil, "Loading", "Ready", "Failed", "ready", "", 1, true }

local cases: { Case } = {
	{
		name = "LoadReadiness.isReady: only exactly 'Ready' is loaded (nil, Loading, Failed wait or refuse)",
		run = function(s)
			local r = s.rules
			check(r.isReady("Ready") == true, "Ready")
			check(r.isReady(nil) == false, "nil is NOT loaded")
			check(r.isReady("Loading") == false, "Loading")
			check(r.isReady("Failed") == false, "Failed")
			check(r.isReady("ready") == false, "case-sensitive")
			check(r.isReady(1) == false and r.isReady(true) == false, "non-strings")
			check(r.refusalCode == "unavailable", "refusal code is 'unavailable', never 'invalid'")
			check(r.ATTRIBUTE == "EldoriaLoadState", "attribute name")
		end,
	},
	{
		name = "LoadReadiness.joinDefaultAction: grant only when Ready and not initialized",
		run = function(s)
			local r = s.rules
			check(r.joinDefaultAction("Ready", false) == "grant", "Ready + empty -> grant")
			check(r.joinDefaultAction("Ready", nil) == "grant", "Ready + nil initialized -> grant")
			check(r.joinDefaultAction("Ready", true) == "skip", "Ready + loaded inventory -> skip")
			check(r.joinDefaultAction(nil, false) == "wait", "nil -> wait")
			check(r.joinDefaultAction(nil, true) == "wait", "nil + initialized -> wait")
			check(r.joinDefaultAction("Loading", false) == "wait", "Loading -> wait")
			check(r.joinDefaultAction("Loading", true) == "wait", "Loading + initialized -> wait")
			check(r.joinDefaultAction("Failed", false) == "skip", "Failed -> skip (grant nothing)")
			check(r.joinDefaultAction("Failed", true) == "skip", "Failed + initialized -> skip")
			check(r.joinDefaultAction("Bogus", false) == "wait", "unknown state waits")
		end,
	},
	{
		name = "LoadReadiness.starterKitAction: grant only when Ready and not yet granted; never on Failed",
		run = function(s)
			local r = s.rules
			check(r.starterKitAction("Ready", false) == "grant", "grant")
			check(r.starterKitAction("Ready", true) == "skip", "already granted")
			check(r.starterKitAction(nil, false) == "wait", "nil waits")
			check(r.starterKitAction("Loading", false) == "wait", "Loading waits")
			check(r.starterKitAction("Failed", false) == "skip", "Failed never")
			check(r.starterKitAction("Failed", true) == "skip", "Failed + granted")
			-- Exhaustive: grant implies Ready, for every state x flag.
			for _, state in ipairs(STATES) do
				for _, flag in ipairs({ false, true }) do
					for _, fn in ipairs({ r.joinDefaultAction, r.starterKitAction }) do
						local action = fn(state, flag)
						check(action == "grant" or action == "wait" or action == "skip", "known action")
						if action == "grant" then
							check(state == "Ready" and flag == false, "grant only for Ready + not done")
						end
					end
				end
			end
		end,
	},
	{
		name = "LoadReadiness.drive: nil -> Loading -> Ready grants once and disconnects",
		run = function(s)
			local r = s.rules
			local sig = newSignal()
			local applied = 0
			local cancel = r.drive(sig.subscribe, sig.read, function(state)
				return r.joinDefaultAction(state, applied > 0)
			end, function()
				applied += 1
			end)
			check(applied == 0 and sig.live() == 1, "nil waits, connected")
			sig.set("Loading")
			check(applied == 0 and sig.live() == 1, "Loading waits")
			sig.set("Ready")
			check(applied == 1, "granted on Ready")
			check(sig.live() == 0 and sig.disconnects == 1, "disconnected after grant")
			sig.set("Ready")
			check(applied == 1, "no second grant")
			cancel()
			cancel()
			check(sig.disconnects == 1, "cancel after completion is a no-op")
		end,
	},
	{
		name = "LoadReadiness.drive: state already Ready or Failed at connect time is read immediately",
		run = function(s)
			local r = s.rules
			local ready = newSignal()
			ready.state = "Ready"
			local applied = 0
			r.drive(ready.subscribe, ready.read, function(state)
				return r.starterKitAction(state, false)
			end, function()
				applied += 1
			end)
			check(applied == 1, "already Ready -> granted at once")
			check(ready.connects == 1 and ready.live() == 0, "connected first, then dropped")

			local failed = newSignal()
			failed.state = "Failed"
			local appliedFailed = 0
			r.drive(failed.subscribe, failed.read, function(state)
				return r.starterKitAction(state, false)
			end, function()
				appliedFailed += 1
			end)
			check(appliedFailed == 0, "Failed -> nothing")
			check(failed.live() == 0, "Failed -> disconnected")
			failed.set("Ready")
			check(appliedFailed == 0, "no grant after Failed even if the value changed")
		end,
	},
	{
		name = "LoadReadiness.drive: Loading -> Failed grants nothing; cancel (player left) stops a wait",
		run = function(s)
			local r = s.rules
			local sig = newSignal()
			local applied = 0
			r.drive(sig.subscribe, sig.read, function(state)
				return r.joinDefaultAction(state, false)
			end, function()
				applied += 1
			end)
			sig.set("Loading")
			sig.set("Failed")
			check(applied == 0 and sig.live() == 0, "Failed: nothing, disconnected")

			local left = newSignal()
			local appliedLeft = 0
			local cancel = r.drive(left.subscribe, left.read, function(state)
				return r.joinDefaultAction(state, false)
			end, function()
				appliedLeft += 1
			end)
			check(left.live() == 1, "waiting")
			cancel()
			check(left.live() == 0, "cancel disconnects")
			left.set("Ready")
			check(appliedLeft == 0, "no grant after cancel")
		end,
	},
	{
		name = "LoadReadiness.drive: 'initialized' is re-read at execution time (loaded inventory wins)",
		run = function(s)
			local r = s.rules
			local sig = newSignal()
			local initialized = false
			local applied = 0
			r.drive(sig.subscribe, sig.read, function(state)
				return r.joinDefaultAction(state, initialized)
			end, function()
				applied += 1
			end)
			sig.set("Loading")
			initialized = true -- EldoriaSetInventory applied the saved inventory while Loading
			sig.set("Ready")
			check(applied == 0, "default not applied over the loaded inventory")
			check(sig.live() == 0, "skip disconnects")
		end,
	},
	{
		name = "LoadReadiness.drive: a subscribe that fires synchronously still applies once and disconnects",
		run = function(s)
			local r = s.rules
			local disconnected = 0
			local applied = 0
			r.drive(function(handler)
				handler() -- fires during Connect with the current (Ready) state
				return function()
					disconnected += 1
				end
			end, function()
				return "Ready"
			end, function(state)
				return r.starterKitAction(state, applied > 0)
			end, function()
				applied += 1
			end)
			check(applied == 1, "applied once")
			check(disconnected == 1, "connection dropped")
		end,
	},
	{
		name = "LoadReadiness module is pure (no Instance, service, task or require access)",
		run = function(s)
			local text = s.read(MODULE)
			for _, needle in ipairs({ "game:", "GetService", "Instance", "require(", "task.", "workspace" }) do
				local code = string.gsub(text, "%-%-%[%[.-%]%]", "")
				code = string.gsub(code, "%-%-[^\n]*", "")
				check(not has(code, needle), "LoadReadiness must not use " .. needle)
			end
		end,
	},
	{
		name = "Port: every inventory mutator checks Port.isLoaded; replace, restoreDropped and ready() do not",
		run = function(s)
			local port = s.read(PORT)
			check(
				has(port, 'local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))'),
				"requires module"
			)
			local isLoaded = slice(port, "function Port.isLoaded(player)", "\nend\n")
			check(
				has(isLoaded, 'LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState"))'),
				"Port.isLoaded reads the attribute through LoadReadiness.isReady"
			)
			for _, fn in ipairs({
				"function Port.add(",
				"function Port.addBasket(",
				"function Port.addUpTo(",
				"function Port.remove(",
				"function Port.drainForDeath(",
				"function Port.craft(",
				"function Port.harvest(",
				"function Port.layout(",
				"function Port.dropStack(",
			}) do
				local body = slice(port, fn, "\nend\n")
				check(has(body, "if not Port.isLoaded(player) then"), fn .. " must check Port.isLoaded")
			end
			for _, fn in ipairs({
				"function Port.replace(",
				"function Port.restoreDropped(",
				"local function ready(",
			}) do
				local body = slice(port, fn, "\nend\n")
				check(not has(body, "isLoaded"), fn .. " must stay ungated")
			end
			local seam = slice(port, "function Port.startEquipment(", "\nend\n")
			check(
				has(seam, 'LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState"))'),
				"owner seam: Ready only"
			)
			check(not has(seam, "state == nil"), "nil no longer counts as loaded")
			-- Existing guards unchanged.
			check(count(port, "Port.add(") == 2, "Port.add( exactly twice")
			check(count(port, "function Port.replace(") == 1, "one Port.replace")
		end,
	},
	{
		name = "EldoriaServer: join default and starter kit wait for Ready via LoadReadiness and the changed signal",
		run = function(s)
			local server = s.read(SERVER)
			check(
				has(server, "local LoadReadiness = require(ReplicatedStorage.Eldoria.LoadReadiness)"),
				"require"
			)
			local helper = slice(server, "local function whenLoadAllows(player, decide, apply)", "\nend\n")
			check(has(helper, "LoadReadiness.drive("), "drive")
			check(
				has(helper, 'player:GetAttributeChangedSignal("EldoriaLoadState"):Connect(handler)'),
				"signal"
			)
			check(has(helper, 'player:GetAttribute("EldoriaLoadState")'), "current state read")
			check(has(helper, "conn:Disconnect()"), "disconnect")
			check(has(helper, "player.Parent ~= nil"), "nothing for a player who left")

			local joined = slice(server, "local function onPlayerAdded(player)", "\nend\n")
			check(has(joined, "LoadReadiness.joinDefaultAction("), "join default decision")
			check(has(joined, "loadedInventory[player] == true or inventories[player] ~= nil"), "initialized")
			check(
				has(joined, "replaceInventory(player, table.clone(JOIN_DEFAULT_INVENTORY))"),
				"default applied"
			)
			check(not has(joined, "replaceInventory(player, {"), "no direct join replace")

			local setInv = slice(server, "setInvEvent.Event:Connect(function(player, inv)", "\nend)\n")
			check(has(setInv, "loadedInventory[player] = true"), "bridge marks the loaded inventory")
			check(not has(setInv, "LoadReadiness"), "EldoriaSetInventory stays ungated")

			local kit = slice(server, "raceChanged.Event:Connect(function(player, _raceId)", "\n\tend)\n")
			check(has(kit, "LoadReadiness.starterKitAction("), "kit decision")
			check(has(kit, "whenLoadAllows("), "kit deferred")
			check(not has(kit, "starterKitGranted[player.UserId] = true"), "flag not set on the event")
			local grant = slice(server, "local function grantStarterKit(player)", "\n\tend\n")
			local topAt = string.find(grant, "topUpStarterKit(player)", 1, true)
			local flagAt = string.find(grant, "starterKitGranted[player.UserId] = true", 1, true)
			check(topAt and flagAt and topAt < flagAt, "flag set only after the top-up ran")

			local leave = slice(
				server,
				"Players.PlayerRemoving:Connect(function(player)\n\tinventories[player] = nil",
				"\nend)\n"
			)
			check(has(leave, "cancelJoin()") and has(leave, "loadedInventory[player] = nil"), "join cleanup")
			local kitLeave = slice(
				server,
				"Players.PlayerRemoving:Connect(function(player)\n\tstarterKitGranted",
				"\nend)\n"
			)
			check(has(kitLeave, "cancelKit()"), "kit cleanup")
		end,
	},
	{
		name = "EldoriaRaceSystem: SelectRace refuses unless Ready; the EldoriaSetRace bridge stays ungated",
		run = function(s)
			local race = s.read(RACE)
			check(
				has(race, "local LoadReadiness = require(ReplicatedStorage.Eldoria.LoadReadiness)"),
				"require"
			)
			local selectBody = slice(race, "Remotes.SelectRace.OnServerEvent:Connect(", "\nend)\n")
			local gateAt = string.find(
				selectBody,
				'LoadReadiness.isReady(player:GetAttribute("EldoriaLoadState"))',
				1,
				true
			)
			local setAt = string.find(selectBody, "selectedRaces[player] = raceId", 1, true)
			local fireAt = string.find(selectBody, "raceChanged:Fire(", 1, true)
			check(
				gateAt and setAt and fireAt and gateAt < setAt and gateAt < fireAt,
				"check before any change"
			)
			local refusal = string.sub(selectBody, gateAt :: number, setAt :: number)
			check(has(refusal, "Remotes.Notify:FireClient(player,"), "refusal notifies the player")
			check(has(refusal, "return"), "refusal returns")
			local bridge = slice(race, "setRaceEvent.Event:Connect(function(player, raceId)", "\nend)\n")
			check(not has(bridge, "EldoriaLoadState") and not has(bridge, "LoadReadiness"), "bridge ungated")
		end,
	},
	{
		name = "race selector: never in a realm; sandbox once without a race; hub only in front of a gate",
		run = function(s)
			local r = s.rules
			check(r.ARRIVAL_PENDING_ATTRIBUTE == "EldoriaArrivalPending", "attribute name")
			for _, state in ipairs({ "none", "Loading", "Ready", "Failed" }) do
				for _, saved in ipairs({ true, false }) do
					for _, pending in ipairs({ true, false }) do
						check(r.raceSelector("realm", state, saved, pending) == "never", "realm")
					end
				end
			end
			check(r.raceSelector("realm", nil, nil, nil) == "never", "realm before any attribute")
			for _, role in ipairs({ "hub", "sandbox" }) do
				check(r.raceSelector(role, nil, nil, nil, true) == "wait", "nothing published yet")
				check(r.raceSelector(role, "Loading", false, false, true) == "wait", "loading")
				check(
					r.raceSelector(role, "Failed", false, false, true) == "wait",
					"failed: a choice is refused"
				)
				check(r.raceSelector(role, "Ready", false, true, true) == "wait", "a race may still arrive")
			end
			-- The sandbox has no gate: unchanged, once per session.
			check(r.raceSelector("sandbox", "Ready", false, false) == "show", "no race")
			check(r.raceSelector("sandbox", "Ready", nil, nil) == "show", "no race, no transit here")
			check(r.raceSelector("sandbox", "Ready", true, false) == "never", "race known")
			check(
				r.raceSelector("sandbox", "Ready", true, true) == "never",
				"late race, pending not cleared yet"
			)
			-- The hub asks on every visit of the zone, also when a race is known.
			for _, saved in ipairs({ true, false }) do
				check(r.raceSelector("hub", "Ready", saved, false) == "wait", "no zone information")
				check(r.raceSelector("hub", "Ready", saved, false, false) == "wait", "away from the gate")
				check(r.raceSelector("hub", "Ready", saved, false, true) == "show", "in front of the gate")
			end
		end,
	},
	{
		name = "race selector: hub hides while the chest panel is open; other roles unaffected",
		run = function(s)
			local r = s.rules
			check(r.CHEST_PANEL_ATTRIBUTE == "EldoriaChestPanelOpen", "attribute name")
			for _, saved in ipairs({ true, false }) do
				check(r.raceSelector("hub", "Ready", saved, false, true, true) == "hide", "open: hidden")
				check(r.raceSelector("hub", "Ready", saved, false, true, false) == "show", "closed: back")
				check(r.raceSelector("hub", "Ready", saved, false, true, nil) == "show", "unset: shown")
			end
			check(r.raceSelector("sandbox", "Ready", false, false, nil, true) == "show", "sandbox unaffected")
			check(r.raceSelector("sandbox", "Ready", true, false, nil, true) == "never", "sandbox known race")
			check(r.raceSelector("realm", "Ready", false, false, true, true) == "never", "realm unaffected")
			local client = s.read("src/client/EldoriaSettlement.client.luau")
			check(
				has(client, "player:SetAttribute(LoadReadiness.CHEST_PANEL_ATTRIBUTE, open)"),
				"panel sets it"
			)
			local _, direct = string.gsub(client, "panel%.Visible = ", "")
			check(direct == 1, "only the helper assigns Visible")
			local ui = s.read("src/client/EldoriaRaceUI.client.luau")
			check(has(ui, "player:GetAttribute(LoadReadiness.CHEST_PANEL_ATTRIBUTE)"), "overlay reads it")
			check(has(ui, "GetAttributeChangedSignal(LoadReadiness.CHEST_PANEL_ATTRIBUTE)"), "overlay reacts")
		end,
	},
	{
		name = "race selector wiring: the client follows the attributes; the server refuses a choice in a realm",
		run = function(s)
			local client = s.read("src/client/EldoriaRaceUI.client.luau")
			local realmAt = string.find(client, 'if role == "realm" then\n\treturn\nend\n', 1, true)
			local guiAt = string.find(client, "Instance.new(", 1, true)
			check(realmAt and guiAt and realmAt < guiAt, "a realm builds no screen")
			check(has(client, "LoadReadiness.raceSelector("), "shared decision")
			check(has(client, "LoadReadiness.zoneDismissed("), "shared latch")
			check(has(client, "LoadReadiness.atGate("), "shared zone test")
			check(has(client, 'CollectionService:GetTagged("RealmGate")'), "the gates define the zone")
			check(has(client, 'CollectionService:AddTag(overlay, "EldoriaCursorPanel")'), "cursor freed")
			check(has(client, 't("race.continue")'), "Continue button")
			check(
				has(client, "RaceSelectLayout.closable(role, currentRace())"),
				"close only with a known race"
			)
			check(has(client, "RaceSelectLayout.confirm(role, currentRace(), pick)"), "Continue decides")
			check(not has(client, "FireServer(current"), "keeping sends nothing")
			check(has(client, "player:GetAttributeChangedSignal(name):Connect(refresh)"), "reacts to changes")
			check(
				has(
					client,
					'{ LoadReadiness.ATTRIBUTE, "HasSavedRace", LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE }'
				),
				"all three attributes"
			)
			check(not has(client, "os.clock() + 8"), "no one-shot timeout")

			local race = s.read(RACE)
			check(
				has(race, "local role = PlaceConfig.role(game.PlaceId, game.GameId)"),
				"role from PlaceConfig"
			)
			check(has(race, 'local isRealm = role == "realm"'), "realm flag from that role")
			local selectBody = slice(race, "Remotes.SelectRace.OnServerEvent:Connect(", "\nend)\n")
			local refuseAt = string.find(selectBody, "if isRealm then", 1, true)
			local setAt = string.find(selectBody, "selectedRaces[player] = raceId", 1, true)
			check(refuseAt and setAt and refuseAt < setAt, "refused before any change")
			local bridge = slice(race, "setRaceEvent.Event:Connect(function(player, raceId)", "\nend)\n")
			check(not has(bridge, "isRealm"), "the bridge works in a realm")
		end,
	},
	{
		name = "race zone: the box of a gate plus 20 studs",
		run = function(s)
			local r = s.rules
			check(r.RACE_ZONE_STUDS == 20, "zone size")
			check(r.atGate(0, 0, 0, 10, 20, 2), "inside")
			check(r.atGate(25, 0, 0, 10, 20, 2), "20 studs beside the side face")
			check(not r.atGate(25.1, 0, 0, 10, 20, 2), "further")
			check(r.atGate(0, 0, -21, 10, 20, 2), "20 studs in front")
			check(not r.atGate(20, 0, 16, 10, 20, 2), "corners are round")
		end,
	},
	{
		name = "race zone: a choice closes it until the player left; first visit, saved race, two runs",
		run = function(s)
			local r = s.rules
			local dismissed = false
			local function visible(state: any, saved: boolean, pending: boolean, atGate: boolean): boolean
				dismissed = r.zoneDismissed(dismissed, atGate)
				return r.raceSelector("hub", state, saved, pending, atGate) == "show" and not dismissed
			end
			check(not visible("Ready", false, false, false), "first visit, spawned away")
			check(visible("Ready", false, false, true), "first visit, zone entered")
			dismissed = true -- chosen
			check(not visible("Ready", true, false, true), "closed while still standing there")
			check(not visible("Ready", true, false, false), "walked out")
			check(visible("Ready", true, false, true), "saved race: asked again on the next entry")
			dismissed = true -- kept
			visible("Ready", true, false, false)
			-- Back from a run: the race is still on its way, then the zone asks as before.
			check(not visible("Ready", false, true, true), "arrival pending")
			check(visible("Ready", true, false, true), "back from a run")
			dismissed = true
			visible("Ready", true, false, false)
			check(visible("Ready", true, false, true), "second run")
		end,
	},
	{
		name = "race choice: the hub changes it any time except while travelling or applying; else once",
		run = function(s)
			local r = s.rules
			check(r.raceChoice("hub", nil, "Elf", false, false) == "apply", "first")
			check(r.raceChoice("hub", "Elf", "Orc", false, false) == "apply", "changed")
			check(r.raceChoice("hub", "Elf", "Elf", false, false) == "same", "no-op success")
			check(r.raceChoice("hub", "Elf", "Orc", true, false) == "travelling", "travelling")
			check(r.raceChoice("hub", nil, "Orc", true, false) == "travelling", "travelling, no race")
			check(r.raceChoice("hub", "Elf", "Orc", false, true) == "busy", "still applying")
			check(r.raceChoice("sandbox", nil, "Elf", false, false) == "apply", "sandbox first")
			check(r.raceChoice("sandbox", "Elf", "Orc", false, false) == "chosen", "once per session")
			check(r.raceChoice("sandbox", "Elf", "Elf", false, false) == "chosen", "once per session")
		end,
	},
	{
		name = "race change wiring: the server uses the pure choice and strips the previous race",
		run = function(s)
			local race = s.read(RACE)
			local selectBody = slice(race, "Remotes.SelectRace.OnServerEvent:Connect(", "\nend)\n")
			local choiceAt = string.find(selectBody, "LoadReadiness.raceChoice(", 1, true)
			local setAt = string.find(selectBody, "selectedRaces[player] = raceId", 1, true)
			check(choiceAt and setAt and choiceAt < setAt, "decided before any change")
			check(has(selectBody, "isTravelling(player)"), "travelling is asked from the transit")
			check(has(race, "player:SetAttribute(RACE_ATTRIBUTE, raceId)"), "published")
			local apply = slice(race, "local function applyRace(", "\nend\n")
			local stripAt = string.find(apply, "stripPreviousRace(character)", 1, true)
			local lookAt = string.find(apply, "CreatureFactory.ApplyRaceAppearance", 1, true)
			check(stripAt and lookAt and stripAt < lookAt, "strip before the new look")
			local strip = slice(race, "local function stripPreviousRace(", "\nend\n")
			check(has(strip, "REMOVABLE_PARTS[child.Name]"), "procedural parts")
			check(has(strip, "restoreBody(character)"), "body meshes")
		end,
	},
}

return cases
