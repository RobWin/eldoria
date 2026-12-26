--!strict
-- Code-mesh weapon visual (INTERIM): pure data, injected preload/get with fakes (spawn, delay, createMeshPart),
-- and source pins for the makeToolInstance wiring. Subject: { visual, data, read }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function slice(text: string, startNeedle: string, endNeedle: string): string
	local a = string.find(text, startNeedle, 1, true)
	check(a, "missing: " .. startNeedle)
	local b = string.find(text, endNeedle, a :: number, true)
	check(b, "missing end after: " .. startNeedle)
	return string.sub(text, a :: number, b :: number)
end

-- Code without comments (block and line), so pins match code and not explanations.
local function code(text: string): string
	text = string.gsub(text, "%-%-%[%[.-%]%]", "")
	text = string.gsub(text, "%-%-[^\n]*", "")
	return text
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

type FakePart = { MeshSize: { X: number, Y: number, Z: number }, destroyed: boolean, clones: number }

local function fakePart(x: number, y: number, z: number): any
	local part: any = { MeshSize = { X = x, Y = y, Z = z }, destroyed = false, clones = 0 }
	function part:Destroy()
		self.destroyed = true
	end
	function part:Clone()
		self.clones += 1
		return { cloneOf = self, id = self.clones }
	end
	return part
end

-- Harness: spawn runs the function as a coroutine (so a fake createMeshPart may yield), delay queues.
local function harness(subject: any, createMeshPart: (string, any) -> any, data: any?)
	local h: any = { delays = {}, warnings = {}, ready = {}, parked = nil }
	h.visual = subject.visual.new({
		data = data or { IronSword = subject.data.IronSword },
		createMeshPart = function(meshId: string)
			return createMeshPart(meshId, h)
		end,
		spawn = function(fn: () -> ())
			local co = coroutine.create(fn)
			h.co = co
			assert(coroutine.resume(co))
		end,
		delay = function(seconds: number, fn: () -> ())
			table.insert(h.delays, { seconds = seconds, fn = fn })
		end,
		timeoutSeconds = 15,
		warn = function(message: string)
			table.insert(h.warnings, message)
		end,
		onReady = function(itemId: string)
			table.insert(h.ready, itemId)
		end,
	})
	return h
end

local function rawPart(subject: any)
	local e = subject.data.IronSword.expectedMeshSize
	return fakePart(e.x, e.y, e.z)
end

local cases: { Case } = {
	{
		name = "CodeWeaponMeshes: IronSword data is numbers-only and valid",
		run = function(s)
			local entry = s.data.IronSword
			check(s.visual.validateEntry(entry) == nil, tostring(s.visual.validateEntry(entry)))
			check(entry.meshId == "rbxassetid://140629651417842", "mesh id")
			check(entry.expectedMeshSize.x == 9.5 and entry.expectedMeshSize.y == 44.781, "raw size x/y")
			check(entry.expectedMeshSize.z == 131.5, "raw size z")
			check(entry.gripPosZ == 1.491 and entry.weaponType == "sword", "grip and type")
			-- 28x raw to studs, within rounding of the measured scaled size.
			check(
				math.abs(entry.size.z - entry.expectedMeshSize.z / 28) < 0.01,
				"size consistent with raw/28"
			)
			local raw = s.read("src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau")
			local text = code(raw)
			for _, needle in ipairs({ "Vector3", "CFrame", "Color3", "Enum.", "game:", "require(" }) do
				check(not string.find(text, needle, 1, true), "data module must not contain " .. needle)
			end
			check(string.find(raw, "cb24504", 1, true) and string.find(raw, "INTERIM", 1, true), "provenance")
		end,
	},
	{
		name = "CodeWeaponMeshes: every entry is valid; raw size is 28x studs; bows hold a string",
		run = function(s)
			local bows, shields, ammo = 0, 0, 0
			for id, entry in s.data do
				check(
					s.visual.validateEntry(entry) == nil,
					id .. ": " .. tostring(s.visual.validateEntry(entry))
				)
				for _, axis in ipairs({ "x", "y", "z" }) do
					local ratio = entry.expectedMeshSize[axis] / entry.size[axis]
					check(math.abs(ratio / 28 - 1) < 0.01, id .. " raw/28 on " .. axis)
				end
				check((entry.weaponType == "bow") == (entry.bow ~= nil), id .. " bow data")
				bows += if entry.bow then 1 else 0
				shields += if entry.weaponType == "shield" then 1 else 0
				ammo += if entry.weaponType == "ammo" then 1 else 0
				if entry.bow then
					check(entry.bow.stringLength < entry.size.z, id .. " string shorter than the bow")
				end
			end
			check(bows == 3 and shields == 4 and ammo == 4, "three bows, four shields, four ammunitions")
			local broken = table.clone(s.data.Shortbow)
			for _, bow in
				ipairs(
					{ {}, { position = { x = 0, y = 0, z = 0 }, stringZ = 0, stringLength = 0 }, 5 } :: { any }
				)
			do
				broken.bow = bow
				check(s.visual.validateEntry(broken) ~= nil, "bad bow data")
			end
		end,
	},
	{
		name = "onReady reports usable meshes only; an error in it changes nothing",
		run = function(s)
			local h = harness(s, function()
				return rawPart(s)
			end)
			h.visual.preload()
			check(table.concat(h.ready, " ") == "IronSword", "reported once")
			local failing = harness(s, function()
				return nil
			end)
			failing.visual.preload()
			check(#failing.ready == 0, "a failed mesh is not reported")
			local loud = s.visual.new({
				data = { IronSword = s.data.IronSword },
				createMeshPart = function()
					return rawPart(s)
				end,
				spawn = function(fn: () -> ())
					fn()
				end,
				delay = function() end,
				timeoutSeconds = 15,
				onReady = function()
					error("x")
				end,
			})
			loud.preload()
			check(loud.get("IronSword") ~= nil, "still usable")
		end,
	},
	{
		name = "bow and shield wiring: own bow branch first, enemies skip bows, shields share the loader (source pins)",
		run = function(s)
			local server = code(s.read(SERVER))
			local tool = slice(server, "local function makeToolInstance(player, piece)", "\nend\n")
			local bowAt = string.find(tool, "if codeMesh and codeEntry and codeEntry.bow then", 1, true)
			local meshAt = string.find(tool, "elseif codeMesh and codeEntry then", 1, true)
			check(bowAt and meshAt and bowAt < meshAt, "bow branch before the Handle branch")
			check(
				string.find(
					tool,
					'buildMeshBow(tool, codeMesh, codeEntry, prototypeGrip("bow", itemId))',
					1,
					true
				),
				"prototype grip"
			)
			local build = slice(server, "local function buildMeshBow(", "\nend\n")
			check(string.find(build, "handle.Transparency = 1", 1, true), "invisible Handle")
			check(string.find(build, "weld.Part1 = mesh", 1, true), "welded")
			local enemy = slice(server, "local function buildEnemyWeapon(", "\nend\n")
			check(
				string.find(enemy, "if codeEntry and codeEntry.bow then\n\t\treturn nil", 1, true),
				"enemies"
			)
			check(string.find(server, "visualMesh = CodeWeapons.get,", 1, true), "one loader")
			check(string.find(server, "SurvivorCorePort.refreshWornLook()", 1, true), "refresh when ready")
		end,
	},
	{
		name = "validateEntry rejects malformed data",
		run = function(s)
			local function mutate(f: (any) -> ())
				local copy = {
					meshId = "rbxassetid://1",
					size = { x = 1, y = 1, z = 1 },
					expectedMeshSize = { x = 1, y = 1, z = 1 },
					ratioTolerance = 0.02,
					gripPosZ = 0,
					weaponType = "sword",
				}
				f(copy)
				return s.visual.validateEntry(copy)
			end
			check(mutate(function() end) == nil, "baseline valid")
			check(mutate(function(e)
				e.meshId = "http://x"
			end) ~= nil, "bad mesh id")
			check(mutate(function(e)
				e.size.x = 0
			end) ~= nil, "zero size")
			check(mutate(function(e)
				e.size.y = 0 / 0
			end) ~= nil, "nan size")
			check(mutate(function(e)
				e.expectedMeshSize.z = -1
			end) ~= nil, "negative raw size")
			check(mutate(function(e)
				e.ratioTolerance = 1
			end) ~= nil, "tolerance 1")
			check(mutate(function(e)
				e.expectedMeshSizeAlt = { x = 1, y = 2, z = 3 }
			end) == nil, "valid alt size")
			check(mutate(function(e)
				e.expectedMeshSizeAlt = { x = 1, y = 0, z = 3 }
			end) ~= nil, "zero alt size")
			check(mutate(function(e)
				e.expectedMeshSizeAlt = "stud"
			end) ~= nil, "alt size not a table")
			check(mutate(function(e)
				e.gripPosZ = math.huge
			end) ~= nil, "inf grip")
			check(mutate(function(e)
				e.weaponType = ""
			end) ~= nil, "empty weapon type")
			check(s.visual.validateEntry(nil) ~= nil, "nil entry")
		end,
	},
	{
		name = "preload returns immediately even when the mesh load never finishes",
		run = function(s)
			local h = harness(s, function()
				coroutine.yield() -- never resumed
				return nil
			end)
			h.visual.preload()
			check(h.visual.status("IronSword") == "pending", "pending, not blocked")
			check(h.visual.get("IronSword") == nil, "no clone while pending")
			check(#h.delays == 1 and h.delays[1].seconds == 15, "one bounded timeout of 15 s")
		end,
	},
	{
		name = "preload success caches the template and get returns independent clones",
		run = function(s)
			local part = rawPart(s)
			local h = harness(s, function(meshId)
				check(meshId == "rbxassetid://140629651417842", "requested mesh id")
				return part
			end)
			h.visual.preload()
			check(h.visual.status("IronSword") == "ready", "ready")
			local a, entryA = h.visual.get("IronSword")
			local b = h.visual.get("IronSword")
			check(a ~= nil and b ~= nil and a ~= b, "two distinct clones")
			check(a.cloneOf == part and b.cloneOf == part, "clones come from the cached template")
			check(entryA == s.data.IronSword, "entry returned")
			check(h.visual.get("OldSword") == nil, "unknown item has no code mesh")
			-- timeout firing after success changes nothing
			h.delays[1].fn()
			check(h.visual.status("IronSword") == "ready" and h.visual.get("IronSword") ~= nil, "still ready")
			-- second preload is a no-op
			h.visual.preload()
			check(#h.delays == 1, "no second attempt")
		end,
	},
	{
		name = "createMeshPart error falls back (no clone, warning, no throw)",
		run = function(s)
			local h = harness(s, function()
				error("CreateMeshPartAsync failed")
			end)
			h.visual.preload()
			check(h.visual.status("IronSword") == "failed", "failed")
			check(h.visual.get("IronSword") == nil, "no clone")
			check(#h.warnings >= 1, "warned")
		end,
	},
	{
		name = "timeout marks failed and a late result is discarded",
		run = function(s)
			local late = rawPart(s)
			local h = harness(s, function()
				coroutine.yield()
				return late
			end)
			h.visual.preload()
			h.delays[1].fn() -- timeout fires first
			check(h.visual.status("IronSword") == "failed", "failed after timeout")
			assert(coroutine.resume(h.co)) -- the late result arrives now
			check(late.destroyed, "late part destroyed")
			check(h.visual.status("IronSword") == "failed", "stays failed")
			check(h.visual.get("IronSword") == nil, "prototype stays: no clone")
		end,
	},
	{
		name = "MeshSize mismatch falls back and destroys the part",
		run = function(s)
			local wrong = fakePart(9.5 / 28, 44.781 / 28, 131.5 / 28) -- already in studs: 28x off
			local h = harness(s, function()
				return wrong
			end)
			h.visual.preload()
			check(h.visual.status("IronSword") == "failed" and h.visual.get("IronSword") == nil, "failed")
			check(wrong.destroyed, "destroyed")
			local e = s.data.IronSword
			check(
				s.visual.meshSizeMatches(fakePart(e.expectedMeshSize.x * 1.01, 44.781, 131.5).MeshSize, e),
				"1% ok"
			)
			check(
				not s.visual.meshSizeMatches(fakePart(e.expectedMeshSize.x * 1.05, 44.781, 131.5).MeshSize, e),
				"5% rejected"
			)
			check(not s.visual.meshSizeMatches(nil, e), "nil rejected")
			check(not s.visual.meshSizeMatches({ X = 0 / 0, Y = 1, Z = 1 }, e), "nan rejected")
		end,
	},
	{
		name = "expectedMeshSizeAlt: all axes match the primary or all match the alt size, never a mix",
		run = function(s)
			check(s.data.IronSword.expectedMeshSizeAlt == nil, "IronSword accepts only its raw size")
			local entry = {
				meshId = "rbxassetid://1",
				size = { x = 1, y = 2, z = 3 },
				expectedMeshSize = { x = 28, y = 56, z = 84 },
				expectedMeshSizeAlt = { x = 1, y = 2, z = 3 },
				ratioTolerance = 0.02,
				gripPosZ = 0,
				weaponType = "spear",
			}
			local function matches(x: number, y: number, z: number): boolean
				return s.visual.meshSizeMatches({ X = x, Y = y, Z = z }, entry)
			end
			check(matches(28, 56, 84), "primary")
			check(matches(1, 2, 3), "alt")
			check(matches(1.01, 2, 3), "alt within tolerance")
			check(not matches(28, 56, 3), "mixed axes rejected")
			check(not matches(1, 56, 84), "mixed axes rejected (x alt)")
			check(not matches(1.05, 2, 3), "alt outside tolerance")
			local h = harness(s, function()
				return fakePart(1, 2, 3)
			end, { Spear = entry })
			h.visual.preload()
			check(h.visual.status("Spear") == "ready", "alt size loads")
		end,
	},
	{
		name = "composition root merges WeaponDefs mesh entries into a copy of the data table",
		run = function(s)
			local server = s.read(SERVER)
			local root = slice(server, "local codeWeaponData", "CodeWeapons.preload()")
			check(
				string.find(
					root,
					"table.clone(require(ServerStorage.EldoriaAssets.CodeWeaponMeshes))",
					1,
					true
				),
				"copy, the module table is not mutated"
			)
			check(string.find(root, "WeaponDefs.codeMeshEntry(row)", 1, true), "rows with a mesh join")
			check(string.find(root, "data = codeWeaponData,", 1, true), "merged table injected")
			check(
				string.find(root, "part.Color = Color3.new(1, 1, 1)", 1, true),
				"white part keeps vertex colours"
			)
		end,
	},
	{
		name = "invalid data entry is skipped without spawning a load",
		run = function(s)
			local called = false
			local h = harness(s, function()
				called = true
				return nil
			end, { Bad = { meshId = 5 } })
			h.visual.preload()
			check(not called and h.visual.status("Bad") == "failed", "skipped")
		end,
	},
	{
		name = "makeToolInstance: precedence, no yielding call, exclusive grip (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			local tool = slice(server, "local function makeToolInstance(player, piece)", "\nend\n")
			local template = string.find(tool, "VisualAssets.GetWeapon(itemId)", 1, true)
			local codeAt = string.find(tool, "CodeWeapons.get(itemId)", 1, true)
			check(template and codeAt and template < codeAt, "template, then code mesh")
			for _, needle in ipairs({
				"tool:SetAttribute(HandTools.SLOT_ATTRIBUTE, piece.slot)",
				"tool:SetAttribute(HandTools.INSTANCE_ATTRIBUTE, piece.instanceId)",
			}) do
				check(string.find(tool, needle, 1, true), needle)
			end
			check(
				string.find(
					tool,
					"if not weaponTemplate then\n\t\tcodeMesh, codeEntry = CodeWeapons.get(itemId)",
					1,
					true
				),
				"code mesh only asked when no Approved template"
			)
			for _, needle in ipairs({ "task.wait", ":Wait(", "WaitForChild", "Async(", "Async\n" }) do
				check(not string.find(tool, needle, 1, true), "makeToolInstance must not yield: " .. needle)
			end
			check(string.find(tool, '"CodeMesh"', 1, true), "status CodeMesh")
			-- exclusive branch first; prototype branches unchanged below it
			local branch = code(
				slice(tool, "if codeMesh and codeEntry then", "elseif not weaponTemplate and string.find")
			)
			check(count(branch, "tool.Grip =") == 1, "exactly one Grip write in the code-mesh branch")
			check(
				string.find(
					branch,
					"gripRotation(WeaponGrips.getForItem(codeEntry.weaponType, itemId))",
					1,
					true
				),
				"pitch and roll read from WeaponGrips"
			)
			check(not string.find(branch, "math.rad(-", 1, true), "no hard-coded pitch")
			check(
				not string.find(branch, "Blade", 1, true) and not string.find(branch, "Guard", 1, true),
				"no Blade/Guard"
			)
			check(string.find(branch, 'codeMesh.Name = "Handle"', 1, true), "Handle name")
			check(string.find(branch, "codeMesh.Massless = true", 1, true), "massless")
			check(string.find(branch, "codeMesh.CanCollide = false", 1, true), "no collision")
			check(string.find(server, "timeoutSeconds = 15", 1, true), "bounded attempt")
			check(
				string.find(server, "CodeWeapons.preload()", 1, true),
				"explicit preload in the composition root"
			)
			local preloadAt = string.find(server, "CodeWeapons.preload()", 1, true) :: number
			local addedAt =
				string.find(server, "Players.PlayerAdded:Connect(onPlayerAdded)", 1, true) :: number
			check(preloadAt < addedAt, "preload runs before player wiring (and returns immediately)")
		end,
	},
	{
		name = "CodeWeaponVisual module: no yielding call in get, no import side effects",
		run = function(s)
			local text = code(s.read("src/server/CodeWeaponVisual.luau"))
			local get = slice(text, "function self.get(", "\n\tend\n")
			for _, needle in ipairs({ "task.wait", ":Wait(", "WaitForChild", "Async" }) do
				check(not string.find(get, needle, 1, true), "get must not yield: " .. needle)
			end
			for _, needle in ipairs({ "game:", "game.", "task.", "Instance.new", "require(" }) do
				check(not string.find(text, needle, 1, true), "module must stay engine-free: " .. needle)
			end
		end,
	},
}

return cases
