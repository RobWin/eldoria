--[[
	Eldoria - melee integration scenario, client driver (Studio tool, NOT shipped).
	Not mapped in default.project.json or tests.project.json. Do not upload; no publishing.

	PURPOSE
	LocalScript half of the melee integration scenario (see melee-integration-server.luau). It executes the
	commands the server sends and reports observations back: race selection through the real SelectRace remote,
	raw CombatSwing probes at controlled times, tool:Activate() clicks that go through the game's own
	EldoriaCombat/MeleeAnimator controller, CombatResult payloads, HitFX damage-number anchors, hitstop
	(animation tracks stuck at speed 0) and whether each weapon has a 'Blade' part. It changes no game code.

	USE
	Install as a LocalScript named 'MeleeIntegrationClient' in StarterPlayerScripts of the scratch place, next to
	the LocalScript 'MeleeHarness' (tools/studio/melee-animation-harness.luau, injects placeholder animation ids
	into the shared MeleeAnimations module of this client) and the server Script 'MeleeIntegrationServer'.
	It waits for the server's ReplicatedStorage.MeleeIntegration.Link remote and prints '[IT]' lines. The server
	prints the verdicts; client lines are supporting evidence.

	SAFETY
	- Scratch place only: errors unless game.PlaceId == 0 and game.GameId == 0. It only fires the game's own
	  remotes (SelectRace, CombatSwing) and calls Tool:Activate(); it destroys only the race selection GUI.
	- Never the persisted 'Eldoria' place; nothing saved, uploaded or published. Valid only for the pinned
	  source commit the scratch place was built from (git archive + rojo build).
	Status: ran against commit 405e866 in a scratch place. Run 1 (unmodified game code) 58/49 (require race), run 2
	(require fix patched in the scratch copy only) 107/0, run 3 (100 ms +/-40 ms latency) 104/3 (the old strict
	buffered-gap assertion). These scripts and the game fix were edited after those runs, so the committed
	versions have not been run as committed; re-running from a fresh build of the committed SHA is the first
	thing to do. See docs/MELEE-ANIMATION.md.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

if game.PlaceId ~= 0 or game.GameId ~= 0 then
	error("[IT client] refusing to run: PlaceId/GameId are not 0 (not a scratch place).")
end

local player = Players.LocalPlayer

local function log(message)
	print(string.format("[IT] %.3f client %s", os.clock(), message))
end

local sync = ReplicatedStorage:WaitForChild("MeleeIntegration", 120)
local link = sync and sync:WaitForChild("Link", 30)
local scRemotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 120)
local swingRemote = scRemotes and scRemotes:WaitForChild("CombatSwing", 30)
local resultRemote = scRemotes and scRemotes:WaitForChild("CombatResult", 30)
if not (link and swingRemote and resultRemote) then
	log("FAIL missing link or SurvivorCore remotes")
	return
end

local MeleeAnimations = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("MeleeAnimations"))

-- ===== observation state =====
local obs = nil -- active observation window
local anchorCount = 0 -- all HitFX damage-number anchors seen so far

resultRemote.OnClientEvent:Connect(function(payload)
	if obs then
		table.insert(obs.results, {
			t = os.clock() - obs.t0,
			ok = type(payload) == "table" and payload.ok == true,
			source = type(payload) == "table" and payload.source or nil,
			hit = type(payload) == "table" and payload.hit or nil,
		})
	end
end)

task.spawn(function()
	local fxFolder = workspace:WaitForChild("EldoriaHitFX", 60)
	if fxFolder then
		fxFolder.ChildAdded:Connect(function(child)
			if child.Name == "HitFXAnchor" then
				anchorCount += 1
			end
		end)
	end
end)

local function getAnimator()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid:FindFirstChildOfClass("Animator")
end

-- Heartbeat sampling: distinct Action tracks started and how long any track stayed at speed 0 (hitstop).
local zeroSince = {}
RunService.Heartbeat:Connect(function()
	if not obs then
		return
	end
	local animator = getAnimator()
	if not animator then
		return
	end
	local now = os.clock()
	local seen = {}
	for _, track in animator:GetPlayingAnimationTracks() do
		if track.Priority == Enum.AnimationPriority.Action then
			obs.tracks[track] = true
			seen[track] = true
			if track.Speed == 0 then
				obs.zeroSamples += 1
				zeroSince[track] = zeroSince[track] or now
				obs.zeroMax = math.max(obs.zeroMax, now - zeroSince[track])
			else
				zeroSince[track] = nil
			end
		end
	end
	for track in zeroSince do
		if not seen[track] then
			zeroSince[track] = nil
		end
	end
end)

local function beginObservation()
	obs = {
		t0 = os.clock(),
		results = {},
		tracks = {},
		zeroSamples = 0,
		zeroMax = 0,
		anchors0 = anchorCount,
	}
	table.clear(zeroSince)
	return obs
end

local function endObservation()
	local current = obs
	obs = nil
	local zeroAtEnd = false
	local animator = getAnimator()
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			if track.Speed == 0 then
				zeroAtEnd = true
			end
		end
	end
	local distinct = 0
	for _ in current.tracks do
		distinct += 1
	end
	return {
		results = current.results,
		distinctTracks = distinct,
		zeroSamples = current.zeroSamples,
		zeroMax = current.zeroMax,
		zeroAtEnd = zeroAtEnd,
		anchors = anchorCount - current.anchors0,
	}
end

local function equippedTool()
	local character = player.Character
	return character and character:FindFirstChildOfClass("Tool")
end

-- ===== commands =====
local commands = {}

function commands.env()
	local folder = workspace:WaitForChild("EldoriaHitFX", 20)
	return { hitFxFolder = folder ~= nil }
end

-- The harness LocalScript injects ids into the shared MeleeAnimations module; wait until all steps have one.
function commands.harness()
	local deadline = os.clock() + 20
	local set, total
	repeat
		set, total = 0, 0
		for _, config in MeleeAnimations.weapons do
			for _, step in config.steps do
				total += 1
				if type(step.animationId) == "string" and step.animationId ~= "" then
					set += 1
				end
			end
		end
		if set < total then
			task.wait(0.25)
		end
	until set == total or os.clock() > deadline
	return { ready = total > 0 and set == total, set = set, total = total }
end

function commands.selectrace(args)
	local remotes = ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("Remotes")
	local gui = player:WaitForChild("PlayerGui"):WaitForChild("EldoriaRaceSelect", 10)
	remotes:WaitForChild("SelectRace"):FireServer(args.raceId)
	if gui then
		gui:Destroy()
	end
	return { guiHidden = gui ~= nil }
end

function commands.inspect()
	local tool = equippedTool()
	if not tool then
		return { hasBlade = false, trailTarget = "no tool equipped" }
	end
	local blade = tool:FindFirstChild("Blade")
	local handle = tool:FindFirstChild("Handle")
	local target = blade or handle
	local welded = false
	if blade then
		for _, descendant in tool:GetDescendants() do
			if
				descendant:IsA("WeldConstraint") and (descendant.Part1 == blade or descendant.Part0 == blade)
			then
				welded = descendant.Parent ~= nil
			end
		end
	end
	return {
		hasBlade = blade ~= nil,
		bladeWelded = welded,
		bladeDistance = (blade and handle)
				and string.format("%.1f", (blade.Position - handle.Position).Magnitude)
			or "n/a",
		trailTarget = blade and "Blade" or (handle and "Handle" or "none"),
		hasTrail = target ~= nil and target:FindFirstChild("EldoriaMeleeTrail") ~= nil,
	}
end

-- Raw CombatSwing probes: bypass the controller to prove the server's silent cooldown drop.
function commands.probe(args)
	beginObservation()
	local sent = 0
	for _ = 1, args.count do
		swingRemote:FireServer()
		sent += 1
		task.wait(args.spacing)
	end
	task.wait(1.0)
	local report = endObservation()
	report.sent = sent
	log(string.format("probes sent=%d results=%d anchors=%d", sent, #report.results, report.anchors))
	return report
end

-- Controller-driven swings: tool:Activate() reaches EldoriaCombat's Activated listener and MeleeAnimator.
function commands.clicks(args)
	local tool = equippedTool()
	if not tool then
		return { activated = 0, results = {}, anchors = 0, zeroAtEnd = false, zeroMax = 0, distinctTracks = 0 }
	end
	local activated = 0
	local connection = tool.Activated:Connect(function()
		activated += 1
	end)
	beginObservation()
	local t0 = os.clock()
	for _, offset in args.offsets do
		local remaining = t0 + offset - os.clock()
		if remaining > 0 then
			task.wait(remaining)
		end
		tool:Activate()
	end
	task.wait(args.settle or 1.2)
	connection:Disconnect()
	local report = endObservation()
	report.activated = activated
	log(
		string.format(
			"clicks=%d activated=%d results=%d tracks=%d anchors=%d zeroMax=%.3f",
			#args.offsets,
			activated,
			#report.results,
			report.distinctTracks,
			report.anchors,
			report.zeroMax
		)
	)
	return report
end

link.OnClientEvent:Connect(function(id, command, args)
	local handler = commands[command]
	task.spawn(function()
		local ok: boolean, result: any = true, {}
		if handler then
			ok, result = pcall(handler, args or {})
		else
			ok, result = false, "unknown command " .. tostring(command)
		end
		if not ok then
			log("FAIL command " .. tostring(command) .. ": " .. tostring(result))
			result = { error = tostring(result) }
		end
		link:FireServer(id, command, result)
	end)
end)

link:FireServer(0, "hello", {})
log("ready")
