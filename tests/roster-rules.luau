-- Rules and rig builder of the disposable character test place (tools/roblox/test-roster).
-- Run: lune run tests/roster-rules.luau [path to an exported RosterManifest.luau]
-- The builder runs on Lune's Roblox datatypes and Instances: numbers and joints are checked, the engine is not.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local DIR = "tools/roblox/test-roster/"
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local rules = luau.load(fs.readFile(DIR .. "RosterRules.luau"), { debugName = "RosterRules" })()

local BODY_HEIGHT = 1
local ATTACHMENTS = {
	Head = { NeckRigAttachment = { 0, -0.5, 0 } },
	UpperTorso = {
		NeckRigAttachment = { 0, 0.5, 0 },
		WaistRigAttachment = { 0, -0.5, 0 },
		LeftShoulderRigAttachment = { -1, 0.4, 0 },
		RightShoulderRigAttachment = { 1, 0.4, 0 },
	},
	LowerTorso = {
		WaistRigAttachment = { 0, 0.5, 0 },
		RootRigAttachment = { 0, -0.5, 0 },
		LeftHipRigAttachment = { -0.5, -0.5, 0 },
		RightHipRigAttachment = { 0.5, -0.5, 0 },
	},
}
for _, side in { "Left", "Right" } do
	for _, row in
		{
			{ "UpperArm", "Shoulder", "Elbow" },
			{ "LowerArm", "Elbow", "Wrist" },
			{ "UpperLeg", "Hip", "Knee" },
			{ "LowerLeg", "Knee", "Ankle" },
		}
	do
		ATTACHMENTS[side .. row[1]] = {
			[side .. row[2] .. "RigAttachment"] = { 0, 0.5, 0 },
			[side .. row[3] .. "RigAttachment"] = { 0, -0.5, 0 },
		}
	end
	ATTACHMENTS[side .. "Hand"] = {
		[side .. "WristRigAttachment"] = { 0, 0.5, 0 },
		[side .. "GripAttachment"] = { 0, -0.2, 0 },
	}
	ATTACHMENTS[side .. "Foot"] = { [side .. "AnkleRigAttachment"] = { 0, 0.5, 0 } }
end

local function sampleManifest(): any
	local body, mesh = {}, {}
	for _, part in rules.PARTS do
		body[part] = { size = { 1, BODY_HEIGHT, 1 }, attachments = ATTACHMENTS[part] }
		mesh[part] = { { 0.1, 0.2, -0.3 }, { 1.2, 1.4, 1.6 } }
	end
	return {
		races = {
			{
				id = "orc",
				label = "Orc",
				body = body,
				presets = {
					{ id = "orc_a_v1", name = "A", hipHeight = 3, mesh = mesh },
					{ id = "orc_b_v1", name = "B", hipHeight = 3, mesh = mesh },
				},
			},
		},
	}
end

-- Rest position of every body part from the attachments alone, HumanoidRootPart bottom at hipHeight.
local PARENTS = {
	{ "LowerTorso", "UpperTorso", "Waist" },
	{ "UpperTorso", "Head", "Neck" },
}
for _, side in { "Left", "Right" } do
	table.insert(PARENTS, { "UpperTorso", side .. "UpperArm", side .. "Shoulder" })
	table.insert(PARENTS, { side .. "UpperArm", side .. "LowerArm", side .. "Elbow" })
	table.insert(PARENTS, { side .. "LowerArm", side .. "Hand", side .. "Wrist" })
	table.insert(PARENTS, { "LowerTorso", side .. "UpperLeg", side .. "Hip" })
	table.insert(PARENTS, { side .. "UpperLeg", side .. "LowerLeg", side .. "Knee" })
	table.insert(PARENTS, { side .. "LowerLeg", side .. "Foot", side .. "Ankle" })
end
local function vec(t: { number }): any
	return Vector3.new(t[1], t[2], t[3])
end
local function restCentres(race: any, preset: any): { [string]: any }
	local function at(part: string, joint: string): any
		return vec(race.body[part].attachments[joint .. "RigAttachment"])
	end
	local centres = { LowerTorso = Vector3.new(0, preset.hipHeight, 0) - at("LowerTorso", "Root") }
	for _, row in PARENTS do
		centres[row[2]] = centres[row[1]] + at(row[1], row[3]) - at(row[2], row[3])
	end
	return centres
end

-- Imported models as an importer could leave them: scaled, and each preset turned as a whole.
-- glbAxes: mesh axes are those of the GLB (front +Z), else already Roblox axes.
local function build(manifest: any, glbAxes: boolean, change: ((any) -> ())?): (boolean, any, any)
	local game = roblox.Instance.new("DataModel")
	local workspace = game:GetService("Workspace")
	local scene = CFrame.new(40, 7, -12) * CFrame.Angles(0, 0.7, 0)
	local axes = if glbAxes then CFrame.Angles(0, math.pi, 0) else CFrame.new()
	for _, race in manifest.races do
		local import = roblox.Instance.new("Model")
		import.Name = "roster_" .. race.id
		for _, preset in race.presets do
			for part, centre in restCentres(race, preset) do
				local mesh = roblox.Instance.new("MeshPart")
				mesh.Name = `{preset.id}__{part}`
				mesh.Size = vec(preset.mesh[part][2]) * 0.28
				mesh.CFrame = scene * CFrame.new((centre + vec(preset.mesh[part][1])) * 0.28) * axes
				mesh.Parent = import
			end
		end
		import.Parent = workspace
	end
	local folder = roblox.Instance.new("Folder")
	folder.Name = "RosterTest"
	folder.Parent = game:GetService("ReplicatedStorage")
	local modules = { RosterManifest = manifest, RosterRules = rules }
	if change then
		change(workspace)
	end
	-- The one replacement: Lune Instances cannot yield, so modules are served by name.
	local source = fs.readFile(DIR .. "BuildRoster.luau")
	local call = '(require :: any)(ReplicatedStorage:WaitForChild("RosterTest"):WaitForChild(name):Clone())'
	local first, last = source:find(call, 1, true)
	assert(first and last, "module loading in BuildRoster changed, update this test")
	source = source:sub(1, first - 1) .. "modules[name]" .. source:sub(last + 1)
	local ok, result = pcall(luau.load(source, {
		debugName = "BuildRoster",
		environment = {
			game = game,
			modules = modules,
			CFrame = CFrame,
			Vector3 = Vector3,
			Color3 = roblox.Color3,
			Enum = roblox.Enum,
			Instance = roblox.Instance,
			print = function() end,
			warn = function() end,
		},
		injectGlobals = true,
	}))
	return ok, result, game:GetService("ServerStorage"):FindFirstChild("Roster")
end

local function near(a: any, b: any, what: string)
	assert((a - b).Magnitude < 0.002, `{what}: {a} instead of {b}`)
end

local function checkBuilt(manifest: any, glbAxes: boolean)
	local ok, result, roster = build(manifest, glbAxes)
	assert(ok, tostring(result))
	local count = 0
	for _, race in manifest.races do
		for _, preset in race.presets do
			count += 1
			local model = roster:FindFirstChild(preset.id)
			assert(model, `{preset.id} is missing: {result}`)
			local centres = restCentres(race, preset)
			for part, centre in centres do
				local body = model:FindFirstChild(part)
				local skin = model:FindFirstChild("Skin_" .. part)
				near(body.CFrame.Position, centre, `{preset.id} {part}`)
				near(skin.CFrame.Position, centre + vec(preset.mesh[part][1]), `{preset.id} skin {part}`)
				near(skin.Size, vec(preset.mesh[part][2]), `{preset.id} skin size {part}`)
				local front = skin.CFrame:VectorToWorldSpace(Vector3.new(0, 0, if glbAxes then 1 else -1))
				near(front, Vector3.new(0, 0, -1), `{preset.id} front of {part}`)
				local weld = skin:FindFirstChildOfClass("Weld")
				near((body.CFrame * weld.C0).Position, skin.CFrame.Position, `{preset.id} weld {part}`)
				assert(
					skin.Massless and not skin.CanCollide and body.Transparency == 1,
					preset.id .. " part flags"
				)
			end
			local motors = 0
			for _, item in model:GetDescendants() do
				if item.ClassName == "Motor6D" then
					motors += 1
					near(
						(item.Part0.CFrame * item.C0).Position,
						(item.Part1.CFrame * item.C1).Position,
						`{preset.id} joint {item.Name}`
					)
				end
			end
			assert(motors == 15, `{preset.id}: {motors} joints`)
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			assert(humanoid and humanoid:FindFirstChildOfClass("Animator"), preset.id .. " humanoid")
			assert(math.abs(humanoid.HipHeight - preset.hipHeight) < 0.001, preset.id .. " hip height")
		end
	end
	assert(#roster:GetChildren() == count, "extra or missing rigs")
end

local cases: { { name: string, run: () -> () } } = {
	{
		name = "roster manifest: a complete one has no problems, defects are named",
		run = function()
			assert(#rules.manifestProblems(sampleManifest()) == 0, "sample must be valid")
			assert(
				#rules.manifestProblems(nil) == 1 and #rules.manifestProblems({ races = {} }) == 1,
				"empty"
			)
			local double = sampleManifest()
			double.races[1].presets[2].id = "orc_a_v1"
			assert(rules.manifestProblems(double)[1] == "orc_a_v1: duplicate id", "duplicate")
			local hole = sampleManifest()
			hole.races[1].presets[1].mesh = { Head = hole.races[1].presets[1].mesh.Head }
			assert(#rules.manifestProblems(hole) == 14, "missing meshes")
			local hip = sampleManifest()
			hip.races[1].presets[1].hipHeight = 0 / 0
			assert(#rules.manifestProblems(hip) == 1, "NaN hip height")
		end,
	},
	{
		name = "roster request: only built whitelisted ids of type string pass",
		run = function()
			local allowed = rules.whitelist(sampleManifest(), function(id)
				return id ~= "orc_b_v1"
			end)
			local function ask(raw: any): (string?, string?)
				return rules.check(rules.newGate(), allowed, raw, 100)
			end
			assert(ask("orc_a_v1") == "orc_a_v1", "known preset")
			local refused: { any } = {
				"orc_b_v1",
				"",
				"Roster",
				"../orc_a_v1",
				5,
				0 / 0,
				true,
				{},
				{ "orc_a_v1" },
				string.rep("a", 1000),
			}
			for _, raw in refused do
				local id, reason = ask(raw)
				assert(id == nil and reason ~= nil, "must be refused: " .. tostring(raw))
			end
			local id, reason = ask(nil)
			assert(id == nil and reason == "bad type", "nil")
		end,
	},
	{
		name = "roster request: the rate limit covers refused ids and is not extended by spam",
		run = function()
			local allowed = { orc_a_v1 = true }
			local gate = rules.newGate()
			assert(rules.check(gate, allowed, "nope", 10) == nil, "unknown id")
			local _, reason = rules.check(gate, allowed, "orc_a_v1", 10.5)
			assert(reason == "too fast", "inside the interval")
			assert(rules.check(gate, allowed, "orc_a_v1", 10 + rules.MIN_INTERVAL) == "orc_a_v1", "after it")
			assert(
				rules.check(rules.newGate(), allowed, "orc_a_v1", 10.5) == "orc_a_v1",
				"gates are per player"
			)
		end,
	},
	{
		name = "roster builder: rest pose, joints and mesh turn, for both possible import axes",
		run = function()
			checkBuilt(sampleManifest(), true)
			checkBuilt(sampleManifest(), false)
		end,
	},
	{
		name = "roster builder: a missing or distorted mesh drops only that preset, a double import stops",
		run = function()
			local function mesh(workspace: any, name: string): any
				return workspace:FindFirstChild("roster_orc"):FindFirstChild(name)
			end
			local ok, _, roster = build(sampleManifest(), true, function(workspace)
				mesh(workspace, "orc_a_v1__Head"):Destroy()
			end)
			assert(ok and #roster:GetChildren() == 1 and roster:FindFirstChild("orc_b_v1"), "missing mesh")
			ok, _, roster = build(sampleManifest(), true, function(workspace)
				local head = mesh(workspace, "orc_b_v1__Head")
				head.Size = head.Size * Vector3.new(1.2, 1, 1)
			end)
			assert(ok and #roster:GetChildren() == 1 and roster:FindFirstChild("orc_a_v1"), "distorted mesh")
			ok = build(sampleManifest(), true, function(workspace)
				workspace:FindFirstChild("roster_orc"):Clone().Parent = workspace
			end)
			assert(not ok, "double import")
		end,
	},
}
local exported = process.args[1]
if exported then
	table.insert(cases, {
		name = "roster builder: exported manifest " .. exported,
		run = function()
			local manifest = luau.load(fs.readFile(exported), { debugName = "RosterManifest" })()
			local problems = rules.manifestProblems(manifest)
			assert(#problems == 0, table.concat(problems, "\n"))
			checkBuilt(manifest, true)
		end,
	})
end

local failed = 0
for _, case in cases do
	local ok, err = pcall(case.run)
	print(if ok then "PASS " .. case.name else `FAIL {case.name}: {err}`)
	if not ok then
		failed += 1
	end
end
print(`{#cases - failed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
