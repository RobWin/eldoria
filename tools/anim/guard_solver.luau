--!nocheck
-- Offline solver of the two-handed guard rows of src/shared/Eldoria/RaceGuard.luau (axe2h, hammer2h, sword2h).
-- Deterministic: a compass search over the angles of one row, no random numbers, so the same repository gives the same rows.
-- The forward kinematics are the ones of the tests: tests/shared/GuardRigs.luau (default R15 block body of WeaponGripCases,
-- scaled; the bodies of RosterManifest / KitManifest*), the envelopes of WeaponGripCases (TWO_HANDED) with the head of the
-- axe meshes eldoria-weapon-toy-*-axe-v3 read from assets/specs, and src/shared/Eldoria/HaftHand.luau for the left arm.
--
--   lune run tools/anim/guard_solver.luau -- report            numbers of the rows in RaceGuard.luau now
--   lune run tools/anim/guard_solver.luau -- solve [race ...]  new rows (all races if none), printed as Luau, nothing written
--
-- Goals per row (all must hold, see GOALS): in the front view of the face neither weapon, forearm nor hand covers the face
-- box (FACE_MIN); the weapon keeps the clearances of tests/shared/RaceGuardCases (ground, body, head, plus the model error)
-- on the default bodies and a smaller one on the measured bodies; the left hand reaches the haft on the default bodies with
-- the row's own left arm (gap) and on every body with HaftHand; angles stay in RaceGuard.BOUNDS. Near-ties go to the row
-- with the smaller change (REGULARISE), so the stances keep their character.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local serde = require("@lune/serde")

local GuardRigs = require("../../tests/shared/GuardRigs")
local WeaponGripCases = require("../../tests/shared/WeaponGripCases")

local GOALS = {
	FACE_MIN = 0.12, -- studs outside the face rectangle in the front view
	GROUND = 0.3 + 0.42 + 0.04, -- WeaponGripCases: 0.3 + MODEL_E, plus a margin
	BODY = 0.42 + 0.04, -- default bodies: MODEL_E, plus a margin
	HEAD = 0.42 + 0.04,
	MEASURED_BODY = 0.12, -- measured bodies: the sizes are known, only the pose is not
	MEASURED_HEAD = 0.12,
	GAP = 0.15, -- left fingers off the haft with the row's own left arm (test limit 0.25)
	HAFT_GAP = 0.05, -- with HaftHand, on every body
	REGULARISE = 0.002, -- cost per degree squared of change against the current row
}
local TYPES = { "axe2h", "hammer2h", "sword2h" }
local BASE = { axe2h = "axe", hammer2h = "hammer", sword2h = "sword" }
local GRIPS = { -- WeaponGrips (pinned against it by tests/shared/HaftHandCases)
	sword = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0 },
	axe = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0.55 },
	hammer = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0.55 },
}

local function load(path: string, environment: any?): any
	return luau.load(fs.readFile(path), {
		debugName = path,
		environment = environment or {},
		injectGlobals = true,
	})()
end
local function loadPlain(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, injectGlobals = true })()
end

local raceGuard = loadPlain("src/shared/Eldoria/RaceGuard.luau")
local poseSample = loadPlain("src/shared/Eldoria/PoseSample.luau")
local datatypes = { CFrame = roblox.CFrame, Vector3 = roblox.Vector3 }
local function withModules(path: string, modules: any): any
	local environment = table.clone(datatypes)
	environment.script = { Parent = modules }
	environment.require = function(module: any): any
		return module
	end
	return load(path, environment)
end
local bowIK = withModules("src/shared/Eldoria/BowIK.luau", { PoseSample = poseSample })
local haftHand = withModules("src/shared/Eldoria/HaftHand.luau", { BowIK = bowIK })
local model = WeaponGripCases.model

local PARTS = {
	"UpperTorso",
	"Head",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
}

-- ===== bodies and envelopes =====

local function manifest(path: string): any
	return load(path)
end
local rigs = GuardRigs.all(roblox, manifest)

local function axeSpecs(): { any }
	local list = {}
	for _, name in ipairs(fs.readDir("assets/specs")) do
		if string.match(name, "^eldoria%-weapon%-toy%-.*%-axe%-v3%.json$") then
			table.insert(list, serde.decode("json", fs.readFile("assets/specs/" .. name)))
		end
	end
	return list
end
local envelopes = model.TWO_HANDED
local v3 = GuardRigs.axeV3Envelope(model.TWO_HANDED.axe2h, axeSpecs(), 0.05)

local samples = {}
for variant, base in pairs(BASE) do
	samples[variant] =
		GuardRigs.guardSamples(model, variant, GRIPS[base].gripPosZ, if variant == "axe2h" then v3 else nil)
end

-- ===== rows as variables =====

local function toFrame(pose: any): any
	return roblox.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* roblox.CFrame.fromEulerAnglesYXZ(
			math.rad(pose.rx or 0),
			math.rad(pose.ry or 0),
			math.rad(pose.rz or 0)
		)
end

local function variablesOf(row: any): { any }
	local list = {}
	for _, part in ipairs(PARTS) do
		for _, axis in ipairs({ "rx", "ry", "rz" }) do
			if row[part][axis] ~= nil then
				table.insert(list, { part = part, axis = axis })
			end
		end
	end
	return list
end

local function cloneRow(row: any): any
	local out = {}
	for part, pose in pairs(row) do
		out[part] = table.clone(pose)
	end
	return out
end

local function framesOfRow(row: any): any
	local out = {}
	for part, pose in pairs(row) do
		out[part] = toFrame(pose)
	end
	return out
end

-- ===== measurement =====

type Report = {
	face: number,
	faceWho: string,
	ground: number?,
	body: number,
	head: number,
	gap: number?,
	haftGap: number,
	haftFace: number,
	haftBody: number,
	haftHead: number,
}

local function measure(rig: any, variant: string, row: any): Report
	local grip = GRIPS[BASE[variant]]
	local pose = framesOfRow(row)
	local f = GuardRigs.frames(roblox, rig, pose, grip)
	local ground, body, head = GuardRigs.clearance(roblox, rig, f, samples[variant])
	local face, who = GuardRigs.face(roblox, rig, f, samples[variant])
	local hand = haftHand.rig(GuardRigs.measured(roblox, rig, grip))
	local report: Report = {
		face = face,
		faceWho = who,
		ground = ground,
		body = body,
		head = head,
		gap = if rig.groundY then GuardRigs.gap(roblox, rig, f, envelopes[variant].leftAt) else nil,
		haftGap = math.huge,
		haftFace = face,
		haftBody = body,
		haftHead = head,
	}
	if hand then
		local solved = haftHand.solve(hand, variant, pose)
		if solved then
			local withHaft = table.clone(pose)
			withHaft.LeftUpperArm, withHaft.LeftLowerArm, withHaft.LeftHand =
				solved.LeftUpperArm, solved.LeftLowerArm, solved.LeftHand
			local g = GuardRigs.frames(roblox, rig, withHaft, grip)
			report.haftGap = GuardRigs.gap(roblox, rig, g, solved.at)
			report.haftFace = GuardRigs.face(roblox, rig, g, samples[variant])
			local _, haftBody, haftHead = GuardRigs.clearance(roblox, rig, g, samples[variant])
			report.haftBody, report.haftHead = haftBody, haftHead
		end
	end
	return report
end

local function raceRigs(race: string): { any }
	local list = {}
	for _, rig in ipairs(rigs) do
		if table.find(rig.races, race) then
			table.insert(list, rig)
		end
	end
	return list
end

local function shortfall(value: number, goal: number): number
	return math.max(goal - value, 0)
end

-- Sum of the squared shortfalls (studs) of one row on the bodies of its race.
local function penalty(race: string, variant: string, row: any, bounds: any): number
	local total = 0
	for _, rig in ipairs(raceRigs(race)) do
		local r = measure(rig, variant, row)
		local measuredBody = rig.groundY == nil
		total += shortfall(math.min(r.face, r.haftFace), GOALS.FACE_MIN) ^ 2
		total += shortfall(r.body, if measuredBody then GOALS.MEASURED_BODY else GOALS.BODY) ^ 2
		total += shortfall(r.head, if measuredBody then GOALS.MEASURED_HEAD else GOALS.HEAD) ^ 2
		total += shortfall(r.haftBody, if measuredBody then GOALS.MEASURED_BODY else GOALS.BODY) ^ 2
		total += shortfall(r.haftHead, if measuredBody then GOALS.MEASURED_HEAD else GOALS.HEAD) ^ 2
		if r.ground then
			total += shortfall(r.ground, GOALS.GROUND) ^ 2
		end
		if r.gap then
			total += math.max(r.gap - GOALS.GAP, 0) ^ 2
		end
		total += math.max(r.haftGap - GOALS.HAFT_GAP, 0) ^ 2
	end
	-- The character of the torso (tests/shared/RaceGuardCases "four stances differ clearly").
	local torso = row.UpperTorso
	if race == "Dwarf" then
		total += math.max(torso.rx + 30, 0) ^ 2 / 100
	elseif race == "Orc" then
		total += math.max(torso.rx + 14, 0) ^ 2 / 100
	elseif race == "Human" then
		total += math.max(math.abs(torso.rx) - 5, 0) ^ 2 / 100
	elseif race == "Elf" then
		total += (math.max(-torso.rx, 0) ^ 2 + math.max(30 - math.abs(torso.ry), 0) ^ 2) / 100
	end
	for part, axes in pairs(row) do
		for axis, value in pairs(axes) do
			local limit = bounds[part] and bounds[part][axis]
			if limit and math.abs(value) > limit then
				total += ((math.abs(value) - limit) / 10) ^ 2
			end
		end
	end
	return total
end

local function cost(race: string, variant: string, row: any, start: any, bounds: any): number
	local change = 0
	for part, axes in pairs(row) do
		for axis, value in pairs(axes) do
			change += (value - start[part][axis]) ^ 2
		end
	end
	return penalty(race, variant, row, bounds) * 1000 + GOALS.REGULARISE * change
end

-- Compass search: the steps of every variable in turn, halved whenever a pass finds nothing.
local function solveRow(race: string, variant: string, start: any, bounds: any): any
	local row = cloneRow(start)
	local variables = variablesOf(row)
	local best = cost(race, variant, row, start, bounds)
	local step = 8
	while step >= 0.25 do
		local improved = false
		for _, variable in ipairs(variables) do
			for _, direction in ipairs({ 1, -1 }) do
				local before = row[variable.part][variable.axis]
				row[variable.part][variable.axis] = before + direction * step
				local trial = cost(race, variant, row, start, bounds)
				if trial < best - 1e-12 then
					best, improved = trial, true
					break
				end
				row[variable.part][variable.axis] = before
			end
		end
		if not improved then
			step /= 2
		end
	end
	for _, axes in pairs(row) do
		for axis, value in pairs(axes) do
			axes[axis] = math.floor(value * 10 + 0.5) / 10
		end
	end
	return row
end

-- ===== output =====

local function number(value: number): string
	local text = string.format("%.1f", value)
	return (string.gsub(text, "%.0$", ""))
end

local function rowText(row: any, indent: string): string
	local lines = {}
	for _, part in ipairs(PARTS) do
		local fields = {}
		for _, axis in ipairs({ "rx", "ry", "rz" }) do
			if row[part][axis] ~= nil then
				table.insert(fields, axis .. " = " .. number(row[part][axis]))
			end
		end
		table.insert(lines, string.format("%s%s = { %s },", indent, part, table.concat(fields, ", ")))
	end
	return table.concat(lines, "\n")
end

local function line(race: string, variant: string, rig: any, r: Report)
	print(
		string.format(
			"%-6s %-8s %-30s face %.2f (%s) haftFace %.2f | ground %s body %.2f head %.2f | gap %s haftGap %.3f",
			race,
			variant,
			rig.name,
			r.face,
			r.faceWho,
			r.haftFace,
			if r.ground then string.format("%.2f", r.ground) else "-",
			r.body,
			r.head,
			if r.gap then string.format("%.3f", r.gap) else "-",
			r.haftGap
		)
	)
end

local function report(race: string, variant: string, row: any)
	for _, rig in ipairs(raceRigs(race)) do
		line(race, variant, rig, measure(rig, variant, row))
	end
end

local args = process.args
local mode = args[1] or "report"
local wanted = {}
local raceNamed, variantNamed = false, false -- races and variants among the arguments limit the rows solved
for index = 2, #args do
	-- key=value overrides a goal (GROUND, BODY, HEAD, REGULARISE ... as spelled in GOALS), anything else is a race
	local key, value = string.match(args[index], "^(%u+)=([%d%.]+)$")
	if key and GOALS[key] then
		GOALS[key] = tonumber(value)
	else
		wanted[args[index]] = true
		if BASE[args[index]] then
			variantNamed = true
		else
			raceNamed = true
		end
	end
end
for _, race in ipairs({ "Human", "Elf", "Dwarf", "Orc" }) do
	if mode == "report" or not raceNamed or wanted[race] then
		for _, variant in ipairs(TYPES) do
			if mode ~= "report" and variantNamed and not wanted[variant] then
				continue
			end
			local start = raceGuard.guards[race][variant]
			if mode == "report" then
				report(race, variant, start)
			else
				local row = solveRow(race, variant, start, raceGuard.BOUNDS)
				print(string.format("-- %s %s", race, variant))
				print(rowText(row, "\t"))
				report(race, variant, row)
			end
		end
	end
end
