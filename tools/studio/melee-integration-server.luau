--[[
	Eldoria - melee integration scenario, server half (Studio tool, NOT shipped).
	Not mapped in default.project.json or tests.project.json. Do not upload; no publishing.

	PURPOSE
	Runs an automated integration scenario of the melee controller (MeleeAnimator/MeleeCombo, client) against
	the REAL vendored SurvivorCore Combat/Mobs on the server, for the swords (OldSword, IronSword) and the
	axe (StoneAxe). It asserts on the SERVER side and prints '[IT]' lines, PASS/FAIL per check, and a final
	'[IT] SUMMARY pass=N fail=M'.

	USE
	Install as a real Script named 'MeleeIntegrationServer' in ServerScriptService of a scratch place that was
	prepared with tools/studio/melee-integration-install.luau (same pinned SHA), next to the LocalScripts
	'MeleeIntegrationClient' (melee-integration-client.luau) and 'MeleeHarness' (melee-animation-harness.luau)
	in StarterPlayerScripts. Start a playtest (one player) and read the output / console.
	Phases (more than 1.2 s idle between all of them):
	  Boot   wait for the game's own boot message; fail on any 'server halted' message.
	  Setup  race selection through the real SelectRace remote (real starter kit: OldSword, StoneAxe, ...),
	         ForceField on the character, one real adopted slime set to 1000 health and kept next to the player.
	  P1     raw CombatSwing probes at 0.2 s spacing (proof that the server silently drops swings in cooldown).
	  P2     controller-driven swings (tool:Activate() on the client): 3 clicks 0.8 s apart, 2 clicks 0.3 s
	         apart (buffered click must be accepted, never dropped), 6 clicks 0.1 s apart (spam).
	  P3     hit feedback: a damage-number anchor appears in the client's HitFX folder after a real hit and
	         hitstop leaves no animation track at speed 0.
	The server drives, the client script executes commands and reports back through the RemoteEvent
	ReplicatedStorage.MeleeIntegration.Link (client changes never replicate to the server, so no attributes).
	IronSword is not part of the starter kit: it is added through the game's own bridges (ServerStorage
	'EldoriaPickupCollected' adds it to the inventory, 'EldoriaEquipTool' creates the Tool via makeToolInstance).

	SAFETY
	- Scratch place only: the script errors unless game.PlaceId == 0, game.GameId == 0 and the nonce marker
	  'MeleeIntegrationNonce' written by the installer exists in ServerStorage. Never the persisted 'Eldoria'
	  place; nothing is saved, uploaded or published. It does not modify game code or the real world.
	- Results are valid only for the pinned source commit the scratch place was built from (git archive + rojo
	  build). Record that SHA with the observed output.
	Status: ran against commit 405e866 in a scratch place. Run 1 (unmodified game code) 58/49 (require race), run 2
	(require fix patched in the scratch copy only) 107/0, run 3 (100 ms +/-40 ms latency) 104/3 (the old strict
	buffered-gap assertion). These scripts and the game fix were edited after those runs, so the committed
	versions have not been run as committed; re-running from a fresh build of the committed SHA is the first
	thing to do. See docs/MELEE-ANIMATION.md.

	LATENCY_MODE (below): set true by the executor when settings().Network delay is enabled. Then the strict
	'buffered gap >= 0.64' check is only an INFO line; never-dropped, min server gap >= 0.6 and
	accepted == CombatResult stay assertions.
]]

-- Set to true when a network delay/jitter is emulated (settings().Network). Default false = strict.
local LATENCY_MODE = false

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local LogService = game:GetService("LogService")
local RunService = game:GetService("RunService")

if game.PlaceId ~= 0 or game.GameId ~= 0 then
	error("[IT] refusing to run: PlaceId/GameId are not 0 (not a scratch place).")
end
if not ServerStorage:FindFirstChild("MeleeIntegrationNonce") then
	error("[IT] refusing to run: nonce marker missing (run melee-integration-install.luau first).")
end

local passCount, failCount = 0, 0
local overallMinGap = math.huge -- smallest server-side gap between accepted swings over all scenarios

local function log(message)
	print(string.format("[IT] %.3f %s", os.clock(), message))
end

local function check(name, condition, detail)
	if condition then
		passCount += 1
		log("PASS " .. name .. (detail and (" - " .. detail) or ""))
	else
		failCount += 1
		log("FAIL " .. name .. (detail and (" - " .. detail) or ""))
	end
end

local function finish()
	local sync = ReplicatedStorage:FindFirstChild("MeleeIntegration")
	if sync then
		sync:SetAttribute("Done", true)
	end
	print(
		string.format(
			"[IT] SUMMARY pass=%d fail=%d mode=%s minServerGap=%s",
			passCount,
			failCount,
			LATENCY_MODE and "latency" or "strict",
			overallMinGap == math.huge and "n/a" or string.format("%.3f", overallMinGap)
		)
	)
end

-- ===== sync folder and link remote (created first so the client can attach) =====
local sync = Instance.new("Folder")
sync.Name = "MeleeIntegration"
local link = Instance.new("RemoteEvent")
link.Name = "Link"
link.Parent = sync
sync.Parent = ReplicatedStorage

local replies, helloReceived = {}, false
link.OnServerEvent:Connect(function(_sender, id, command, data)
	-- One-player scenario; the sender is the only client.
	if command == "hello" then
		helloReceived = true
	else
		replies[id] = data or {}
	end
end)

-- ===== boot gate =====
-- The game prints "[Eldoria] Server systems online." as the last statement of EldoriaServer.server.luau
-- (:1054). A fatal boot step raises an error containing "server halted" (:29-146). Both are read from the
-- log (history first, because this script may start after the message).
local booted, haltedMessage = false, nil
local function scanLog(message)
	if string.sub(message, 1, 4) == "[IT]" then
		return
	end
	if string.find(message, "Server systems online.", 1, true) then
		booted = true
	end
	if string.find(message, "server halted", 1, true) then
		haltedMessage = haltedMessage or message
	end
end
LogService.MessageOut:Connect(scanLog)
for _, entry in LogService:GetLogHistory() do
	scanLog(entry.message)
end

local function main()
	local bootDeadline = os.clock() + 90
	while not booted and not haltedMessage and os.clock() < bootDeadline do
		task.wait(0.25)
	end
	if haltedMessage then
		check("boot", false, "server halted: " .. haltedMessage)
		print("[IT] FAIL boot: server halted ... " .. haltedMessage)
		return
	end
	check("boot", booted, "game boot message seen")
	if not booted then
		return
	end

	local scRemotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
	local swingRemote = scRemotes and scRemotes:WaitForChild("CombatSwing", 30)
	local resultRemote = scRemotes and scRemotes:WaitForChild("CombatResult", 30)
	check(
		"remotes",
		swingRemote ~= nil and resultRemote ~= nil,
		"SurvivorCoreRemotes CombatSwing/CombatResult"
	)
	if not (swingRemote and resultRemote) then
		return
	end

	local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
	local Adapter = require(ReplicatedStorage.Eldoria.SurvivorCoreAdapter)

	-- ===== recorder: server-side receipts of CombatSwing and mob health decreases =====
	local rec = nil
	swingRemote.OnServerEvent:Connect(function()
		-- Connected after SurvivorCore's own handler; both see the same event.
		if rec then
			table.insert(rec.receipts, os.clock())
		end
	end)
	local function startRec()
		rec = { receipts = {}, hits = {} }
		return rec
	end
	local function stopRec()
		local result = rec
		rec = nil
		return result
	end

	-- ===== player =====
	local player
	local playerDeadline = os.clock() + 120
	while not player and os.clock() < playerDeadline do
		player = Players:GetPlayers()[1]
		task.wait(0.25)
	end
	check("player", player ~= nil, "a player joined")
	if not player then
		return
	end

	local function addForceField(character)
		if not character:FindFirstChildOfClass("ForceField") then
			local forceField = Instance.new("ForceField")
			forceField.Visible = false
			forceField.Parent = character
		end
	end
	player.CharacterAdded:Connect(function(character)
		addForceField(character)
	end)

	local function waitCharacter()
		local deadline = os.clock() + 30
		while os.clock() < deadline do
			local character = player.Character
			if
				character
				and character:FindFirstChildOfClass("Humanoid")
				and character:FindFirstChild("HumanoidRootPart")
				and character.Parent == workspace
			then
				return character
			end
			task.wait(0.2)
		end
		return nil
	end
	local character = waitCharacter()
	check("character", character ~= nil, "spawned")
	if not character then
		return
	end
	addForceField(character)

	-- ===== client link (OnServerEvent is connected at the top: the client's hello may arrive early) =====
	local helloDeadline = os.clock() + 60
	while not helloReceived and os.clock() < helloDeadline do
		task.wait(0.25)
	end
	check("client link", helloReceived, "MeleeIntegrationClient answered")
	if not helloReceived then
		return
	end

	local nextId = 0
	local function call(command, args, timeout)
		nextId += 1
		local id = nextId
		link:FireClient(player, id, command, args or {})
		local deadline = os.clock() + (timeout or 30)
		while replies[id] == nil and os.clock() < deadline do
			task.wait(0.05)
		end
		return replies[id]
	end

	local env = call("env", {}, 30) or {}
	check("hit feedback script present", env.hitFxFolder == true, "client workspace.EldoriaHitFX exists")
	local harness = call("harness", {}, 30) or {}
	check(
		"placeholder animations",
		harness.ready == true,
		string.format("%s of %s step ids set", tostring(harness.set), tostring(harness.total))
	)

	-- ===== race selection through the real SelectRace remote, starter kit =====
	local selected = call("selectrace", { raceId = "Human" }, 30) or {}
	log("selectrace sent, race GUI hidden=" .. tostring(selected.guiHidden))

	local function findTool(itemId)
		local containers = { player:FindFirstChildOfClass("Backpack"), player.Character }
		for _, container in containers do
			if container then
				for _, child in container:GetChildren() do
					if child:IsA("Tool") and child:GetAttribute("_ItemId") == itemId then
						return child
					end
				end
			end
		end
		return nil
	end
	local function waitTool(itemId, timeout)
		local deadline = os.clock() + timeout
		while os.clock() < deadline do
			local tool = findTool(itemId)
			if tool then
				return tool
			end
			task.wait(0.2)
		end
		return nil
	end

	check("starter kit OldSword", waitTool("OldSword", 15) ~= nil, "from the real SelectRace path")
	check("starter kit StoneAxe", waitTool("StoneAxe", 15) ~= nil, "from the real SelectRace path")

	local pickupBridge = ServerStorage:WaitForChild("EldoriaPickupCollected", 15)
	local equipBridge = ServerStorage:WaitForChild("EldoriaEquipTool", 15)
	if pickupBridge and equipBridge then
		pickupBridge:Fire(player, "IronSword", 1) -- game bridge: addItem to the SurvivorCore inventory
		equipBridge:Fire(player, "IronSword") -- game bridge: makeToolInstance (the real Tool)
	end
	check("IronSword tool", waitTool("IronSword", 15) ~= nil, "via EldoriaPickupCollected + EldoriaEquipTool")

	character = player.Character
	addForceField(character)

	-- ===== real mob =====
	local enemies = workspace:WaitForChild("Enemies", 30)
	local mob
	local mobDeadline = os.clock() + 90
	while not mob and os.clock() < mobDeadline do
		for _, model in (enemies and enemies:GetChildren()) or {} do
			if
				model:IsA("Model")
				and model:GetAttribute("_MobType") ~= nil
				and model:FindFirstChildOfClass("Humanoid")
				and model:FindFirstChild("HumanoidRootPart")
			then
				mob = model
				break
			end
		end
		task.wait(0.5)
	end
	check(
		"mob adopted",
		mob ~= nil,
		mob and (mob.Name .. " _MobType=" .. tostring(mob:GetAttribute("_MobType")))
	)
	if not mob then
		return
	end
	local mobHumanoid = mob:FindFirstChildOfClass("Humanoid")
	mobHumanoid.MaxHealth = 1000
	mobHumanoid.Health = 1000
	local lastHealth = mobHumanoid.Health
	mobHumanoid.HealthChanged:Connect(function(health)
		local delta = lastHealth - health
		lastHealth = health
		if delta > 0 and rec then
			table.insert(rec.hits, { t = os.clock(), amount = delta })
		end
	end)

	-- Keep the mob next to the player (it flees after being struck). It is moved, never the player.
	RunService.Heartbeat:Connect(function()
		local playerRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local mobRoot = mob.Parent and mob:FindFirstChild("HumanoidRootPart")
		if not playerRoot or not mobRoot then
			return
		end
		if (mobRoot.Position - playerRoot.Position).Magnitude > 7 then
			local look = playerRoot.CFrame.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
			mob:PivotTo(CFrame.new(playerRoot.Position + flat * 4.5))
			mobRoot.AssemblyLinearVelocity = Vector3.zero
		end
	end)

	-- ===== helpers =====
	local function equip(itemId)
		local tool = waitTool(itemId, 10)
		if not tool then
			return false
		end
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return false
		end
		humanoid:EquipTool(tool)
		local deadline = os.clock() + 5
		while tool.Parent ~= player.Character and os.clock() < deadline do
			task.wait(0.1)
		end
		task.wait(1.5) -- client wiring, cooldown and combo reset (> 1.2 s idle)
		return tool.Parent == player.Character
	end

	local function expectedDamage(itemId)
		local def = ItemData.Get(itemId)
		local mult = player.Character and player.Character:GetAttribute("DamageMult")
		return Adapter.scaleDamage(def.Damage, mult)
	end

	-- Matches mob health decreases to the CombatSwing receipt that caused them.
	local function analyse(record)
		local used, accepted, stray = {}, {}, 0
		for _, hit in record.hits do
			local match = nil
			for index, receivedAt in record.receipts do
				if receivedAt <= hit.t + 0.005 then
					match = index
				end
			end
			if match and not used[match] then
				used[match] = true
				table.insert(accepted, { t = record.receipts[match], amount = hit.amount })
			else
				stray += 1
			end
		end
		table.sort(accepted, function(a, b)
			return a.t < b.t
		end)
		local minGap = math.huge
		for index = 2, #accepted do
			minGap = math.min(minGap, accepted[index].t - accepted[index - 1].t)
		end
		overallMinGap = math.min(overallMinGap, minGap)
		return {
			receipts = #record.receipts,
			accepted = #accepted,
			dropped = #record.receipts - #accepted,
			stray = stray,
			minGap = minGap,
			amounts = accepted,
		}
	end

	local function gapText(gap)
		return gap == math.huge and "n/a" or string.format("%.3f", gap)
	end

	local function resultStats(report)
		local results = report.results or {}
		local allHit = true
		for _, result in results do
			if result.hit ~= true or result.source ~= "melee" then
				allHit = false
			end
		end
		return #results, allHit
	end

	local function checkDamage(label, analysis, itemId)
		local expected = expectedDamage(itemId)
		local good = #analysis.amounts > 0
		for _, entry in analysis.amounts do
			if entry.amount ~= expected then
				good = false
			end
		end
		check(label .. " damage per accepted hit", good, string.format("expected %d each", expected))
	end

	local function inspect(itemId, when)
		local info = call("inspect", {}, 15) or {}
		log(
			string.format(
				"FINDING %s %s: Blade part=%s welded=%s distanceToHandle=%s trailTarget=%s trail=%s (expected for StoneAxe: Blade weld never parented, EldoriaServer ~:228-232)",
				itemId,
				when,
				tostring(info.hasBlade),
				tostring(info.bladeWelded),
				tostring(info.bladeDistance),
				tostring(info.trailTarget),
				tostring(info.hasTrail)
			)
		)
	end

	-- ===== P1: raw CombatSwing probes =====
	local PROBES, PROBE_SPACING, COOLDOWN = 12, 0.2, 0.6
	for _, entry in { { "OldSword", "sword" }, { "StoneAxe", "axe" } } do
		local itemId, kind = entry[1], entry[2]
		if equip(itemId) then
			inspect(itemId, "equipped")
			local label = "P1 " .. kind .. " probes"
			startRec()
			local report = call("probe", { count = PROBES, spacing = PROBE_SPACING }, 40) or {}
			local analysis = analyse(stopRec())
			local count, allHit = resultStats(report)
			log(
				string.format(
					"%s: sent=%s receipts=%d accepted=%d dropped=%d minGap=%s clientResults=%d",
					label,
					tostring(report.sent),
					analysis.receipts,
					analysis.accepted,
					analysis.dropped,
					gapText(analysis.minGap),
					count
				)
			)
			check(label .. " all reach the server", analysis.receipts == PROBES)
			check(label .. " some swings accepted", analysis.accepted >= 2)
			check(
				label .. " in-cooldown swings dropped",
				analysis.dropped >= 4 and analysis.stray == 0,
				string.format("dropped=%d stray hits=%d", analysis.dropped, analysis.stray)
			)
			check(
				label .. " accepted >= 0.6 s apart",
				analysis.minGap >= COOLDOWN - 0.01,
				"min server gap " .. gapText(analysis.minGap)
			)
			check(
				label .. " no CombatResult for dropped swings",
				count == analysis.accepted and allHit,
				string.format("clientResults=%d accepted=%d", count, analysis.accepted)
			)
			checkDamage(label, analysis, itemId)
			task.wait(1.5)
		else
			check("P1 " .. kind .. " equip", false, itemId)
		end
	end

	-- ===== P2/P3: controller-driven swings =====
	local STEPS = { sword = 3, axe = 2 }
	local WEAPONS = {
		{ "IronSword", "sword" },
		{ "OldSword", "sword" },
		{ "StoneAxe", "axe" },
	}
	for _, entry in WEAPONS do
		local itemId, kind = entry[1], entry[2]
		if not equip(itemId) then
			check("P2 " .. itemId .. " equip", false)
			continue
		end
		local scenarios = {
			{
				name = "3 clicks 0.8s",
				offsets = { 0, 0.8, 1.6 },
				accepted = 3,
				noDrops = true,
				distinct = math.min(3, STEPS[kind]),
			},
			{
				name = "2 clicks 0.3s (buffered)",
				offsets = { 0, 0.3 },
				accepted = 2,
				noDrops = true,
				distinct = 2,
				bufferedGap = true,
			},
			{
				name = "6 clicks 0.1s (spam)",
				offsets = { 0, 0.1, 0.2, 0.3, 0.4, 0.5 },
				accepted = 1,
				noDrops = true,
				distinct = 1,
			},
		}
		for _, scenario in scenarios do
			local label = string.format("P2 %s %s", itemId, scenario.name)
			startRec()
			local report = call("clicks", { offsets = scenario.offsets, settle = 1.2 }, 40) or {}
			local analysis = analyse(stopRec())
			local count, allHit = resultStats(report)
			log(
				string.format(
					"%s: activated=%s receipts=%d accepted=%d dropped=%d minGap=%s clientResults=%d tracks=%s anchors=%s",
					label,
					tostring(report.activated),
					analysis.receipts,
					analysis.accepted,
					analysis.dropped,
					gapText(analysis.minGap),
					count,
					tostring(report.distinctTracks),
					tostring(report.anchors)
				)
			)
			check(label .. " clicks reached the tool", report.activated == #scenario.offsets)
			check(
				label .. " animated (placeholder tracks)",
				(report.distinctTracks or 0) >= scenario.distinct,
				string.format("distinct tracks %s >= %d", tostring(report.distinctTracks), scenario.distinct)
			)
			if scenario.name == "6 clicks 0.1s (spam)" then
				check(label .. " accepted >= 1", analysis.accepted >= 1)
			else
				check(
					label .. " accepted count",
					analysis.accepted == scenario.accepted,
					string.format("accepted=%d expected %d", analysis.accepted, scenario.accepted)
				)
			end
			check(
				label .. " never dropped by the server",
				analysis.dropped == 0 and analysis.stray == 0,
				string.format("receipts=%d accepted=%d", analysis.receipts, analysis.accepted)
			)
			check(
				label .. " min server gap",
				analysis.accepted < 2 or analysis.minGap >= COOLDOWN - 0.01,
				gapText(analysis.minGap)
			)
			if scenario.bufferedGap then
				-- Nominal buffered gap is cooldown 0.6 + jitter 0.05 = 0.65 s; 0.64 allows 10 ms timer jitter.
				-- Under emulated latency jitter the gap legitimately shrinks toward 0.6: INFO only.
				local bufferedOk = analysis.accepted >= 2 and analysis.minGap >= 0.64
				if LATENCY_MODE then
					log(
						string.format(
							"INFO %s buffered gap >= 0.64 would be %s (latency mode, not asserted): %s",
							label,
							bufferedOk and "met" or "NOT met",
							gapText(analysis.minGap)
						)
					)
				else
					check(
						label .. " buffered gap >= 0.65 (0.64 tolerated)",
						bufferedOk,
						gapText(analysis.minGap)
					)
				end
			end
			check(
				label .. " CombatResult melee hit seen on client",
				count == analysis.accepted and allHit and count >= 1,
				string.format("clientResults=%d accepted=%d", count, analysis.accepted)
			)
			checkDamage(label, analysis, itemId)
			-- P3 hit feedback reaction on the client.
			check(
				label .. " P3 HitFX damage-number anchor",
				(report.anchors or 0) >= analysis.accepted and analysis.accepted >= 1,
				string.format("anchors=%s accepted=%d", tostring(report.anchors), analysis.accepted)
			)
			check(
				label .. " P3 hitstop restored",
				report.zeroAtEnd == false and (report.zeroMax or 0) < 0.3,
				string.format(
					"zero-speed at end=%s longest=%.3fs samples=%s",
					tostring(report.zeroAtEnd),
					report.zeroMax or -1,
					tostring(report.zeroSamples)
				)
			)
			task.wait(1.5)
		end
		inspect(itemId, "after swings")
	end
end

local ok, err = pcall(main)
if not ok then
	check("scenario crashed", false, tostring(err))
end
finish()
