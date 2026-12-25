--!strict
-- Tests for the swing path log: src/shared/Eldoria/MeleePathReport.luau (pure line text and rate limiter),
-- MeleeAnimator's real-reason reports (fakes), the EldoriaCombat fallback source pins and the pinned
-- (POSE_REV, checksum) of the melee pose data.
-- subject = { report, poses, animations, driver, combo, trail, load(path, env), read }
type Case = { name: string, run: (any) -> () }

-- Pinned pair: when the pose data of the listed weapons changes, bump MeleePoseData.POSE_REV and update both.
local PINNED_POSE_REV = 3
local PINNED_CHECKSUM = "8e8478c7"
local CHECKED_WEAPONS = { "sword", "axe", "hammer", "dagger", "spear", "staff" } -- sword = sword_1..sword_3

local function contains(haystack: string, needle: string): boolean
	return string.find(haystack, needle, 1, true) ~= nil
end

-- Deterministic text of a value: sorted keys, numbers as %.4f.
local function serialize(value: any, out: { string })
	local kind = type(value)
	if kind == "number" then
		table.insert(out, string.format("%.4f", value))
	elseif kind == "table" then
		local keys = {}
		for key in pairs(value) do
			table.insert(keys, key)
		end
		table.sort(keys, function(a: any, b: any): boolean
			if type(a) == type(b) then
				return a < b
			end
			return type(a) < type(b)
		end)
		table.insert(out, "{")
		for _, key in ipairs(keys) do
			serialize(key, out)
			table.insert(out, "=")
			serialize(value[key], out)
			table.insert(out, ",")
		end
		table.insert(out, "}")
	else
		table.insert(out, tostring(value))
	end
end

local function digest(out: { string }): string
	local text = table.concat(out)
	local h = 5381
	for i = 1, #text do
		h = (h * 33 + string.byte(text, i)) % 4294967296
	end
	return string.format("%08x", h)
end

local function checksum(poses: any): string
	local out = {}
	for _, weapon in ipairs(CHECKED_WEAPONS) do
		table.insert(out, weapon .. ":")
		serialize(poses.animations[weapon], out)
	end
	return digest(out)
end

local function passThrough(module: any): any
	return module
end

local function fakeTool(attribute: string?, pitchRad: number?): any
	local tool: any = { Grip = nil }
	function tool.GetAttribute(_self: any, _name: string): any
		return attribute
	end
	function tool.FindFirstChild(_self: any, _name: string): any
		return nil
	end
	if pitchRad then
		tool.Grip = {
			ToEulerAnglesYXZ = function(_self: any): (number, number, number)
				return pitchRad, 0, 0
			end,
		}
	end
	return tool
end

-- writer: { resolves: boolean, layer: boolean, missing: string? }
local function fakeWriter(options: any): any
	return {
		resolve = function(_self: any, _requests: any): any
			return if options.resolves then {} else nil
		end,
		firstMissing = function(_self: any, _requests: any): string?
			return options.missing
		end,
		addLayer = function(_self: any, _spec: any): any
			return if options.layer then {} else nil
		end,
		removeLayer = function(_self: any, _layer: any) end,
	}
end

-- MeleeAnimator without a ShieldWatch next to it: every swing plays its normal clip.
local NO_SHIELD_WATCH = {
	Parent = {
		WaitForChild = function(): any
			return nil
		end,
	},
}

-- Loads the real MeleeAnimator with fakes. Returns animator, reports, printed lines.
local function newAnimator(
	s: any,
	writer: any,
	withReport: boolean,
	humanoid: any?
): (any, { any }, { string })
	local reports: { any } = {}
	local lines: { string } = {}
	local game = {
		GetService = function(_: any, name: string): any
			if name == "ReplicatedStorage" then
				return {
					Eldoria = {
						MeleeAnimations = s.animations,
						MeleeCombo = s.combo,
						TrailMarkers = s.trail,
						MeleePoseDriver = s.driver,
						MeleePathReport = s.report,
					},
				}
			end
			return nil
		end,
	}
	local module = s.load("src/client/MeleeAnimator.luau", {
		game = game,
		script = NO_SHIELD_WATCH,
		require = passThrough,
		os = {
			clock = function()
				return 10
			end,
		},
		task = {
			delay = function(_seconds: number, _run: () -> ()) end,
		},
		Enum = { AnimationPriority = { Action = 1 } },
		Instance = {
			new = function(): any
				return { Destroy = function() end }
			end,
		},
		print = function(line: string)
			table.insert(lines, line)
		end,
	})
	local character: any = {
		Parent = {},
		FindFirstChildOfClass = function(_self: any, _class: string): any
			return humanoid
		end,
	}
	local options = if withReport
		then {
			report = function(info: any)
				table.insert(reports, info)
			end,
		}
		else nil
	local animator = module.new(character, function() end, function() end, writer, options)
	return animator, reports, lines
end

local cases: { Case } = {
	{
		name = "meleepathreport: line format and categories",
		run = function(s)
			local r = s.report
			assert(r.PROCEDURAL == "procedural" and r.AUTHORED == "authored-track", "category names")
			assert(r.category("no-writer") == "default-slash (no-writer)", "default-slash category")
			local line = r.describe({
				category = r.PROCEDURAL,
				weaponType = "sword",
				poseRev = 1,
				visual = "ok",
				gripPitch = -90,
			})
			assert(
				line
					== "[Eldoria] melee swing path: procedural sword | poseRev=1 | visual=ok | gripPitch=-90.0",
				line
			)
			local none = r.describe({ category = r.category("swing-false"), weaponType = "axe", poseRev = 2 })
			assert(
				none
					== "[Eldoria] melee swing path: default-slash (swing-false) axe | poseRev=2 | visual=none | gripPitch=none",
				none
			)
		end,
	},
	{
		name = "meleepathreport: every reason string is known and described",
		run = function(s)
			local r = s.report
			local reasons = {
				"no-animator-module",
				"no-writer",
				"no-pose-data",
				r.jointMissing("RightUpperArm"),
				"layer-refused",
				"swing-false",
				"no-animation-config",
			}
			assert(r.jointMissing("RightUpperArm") == "joint-missing:RightUpperArm", "joint reason text")
			for _, reason in ipairs(reasons) do
				assert(r.isKnownReason(reason), reason .. " known")
				assert(
					contains(
						r.describe({ category = r.category(reason), weaponType = "sword", poseRev = 1 }),
						"default-slash (" .. reason .. ")"
					),
					reason .. " described"
				)
			end
			assert(
				not r.isKnownReason("bogus") and not r.isKnownReason("joint-missing:"),
				"unknown reasons rejected"
			)
		end,
	},
	{
		name = "meleepathreport: grip pitch is the rotation about X in degrees, identity is 0, no grip is none",
		run = function(s)
			local r = s.report
			local grip = {
				ToEulerAnglesYXZ = function(): (number, number, number)
					return math.rad(-90), 0, 0
				end,
			}
			assert(math.abs((r.gripPitch(grip) :: number) + 90) < 1e-6, "-90 degrees")
			local identity = {
				ToEulerAnglesYXZ = function(): (number, number, number)
					return 0, 0, 0
				end,
			}
			assert(r.gripPitch(identity) == 0, "identity is 0")
			assert(r.gripPitch(nil) == nil, "nil grip is none")
		end,
	},
	{
		name = "meleepathreport: rate limiter logs the first swing and only a changed category",
		run = function(s)
			local r = s.report
			local state: { [any]: string } = {}
			local a, b = {}, {}
			local procedural = r.PROCEDURAL
			assert(r.shouldLog(state, a, procedural), "first swing logs")
			for _step = 1, 5 do
				assert(not r.shouldLog(state, a, procedural), "combo steps of the same path do not re-log")
			end
			assert(r.shouldLog(state, b, procedural), "another character is independent")
			local slash = r.category("no-writer")
			assert(r.shouldLog(state, a, slash), "changed category logs")
			assert(not r.shouldLog(state, a, slash), "and not again")
			assert(r.shouldLog(state, a, procedural), "changing back logs again")
			assert(not r.shouldLog(state, b, procedural), "b unaffected by a")
		end,
	},
	{
		name = "meleepathreport animator: procedural, authored-track and every default-slash reason are reported",
		run = function(s)
			-- procedural
			local animator, reports = newAnimator(s, fakeWriter({ resolves = true, layer = true }), true)
			animator:_start(
				fakeTool("ok", math.rad(-90)),
				"sword",
				s.animations.getConfig("sword"),
				{ step = 1, sendAt = -1 }
			)
			assert(reports[1].category == "procedural" and reports[1].weaponType == "sword", "procedural")
			assert(reports[1].poseRev == s.poses.POSE_REV, "pose revision reported")
			assert(
				reports[1].visual == "ok" and math.abs(reports[1].gripPitch + 90) < 1e-6,
				"tool facts reported"
			)
			-- layer refused
			animator, reports = newAnimator(s, fakeWriter({ resolves = true, layer = false }), true)
			animator:_start(fakeTool(), "sword", s.animations.getConfig("sword"), { step = 1, sendAt = -1 })
			assert(reports[1].category == "default-slash (layer-refused)", reports[1].category)
			-- joint missing, names the first missing part
			animator = newAnimator(s, fakeWriter({ resolves = false, missing = "RightUpperArm" }), true)
			local rec: { any }
			animator, rec = newAnimator(s, fakeWriter({ resolves = false, missing = "RightUpperArm" }), true)
			assert(animator:swing(fakeTool(), "sword") == false, "soft fail")
			assert(rec[1].category == "default-slash (joint-missing:RightUpperArm)", rec[1].category)
			assert(animator.reported == true, "reported flag for the combat caller")
			-- no writer
			animator, rec = newAnimator(s, nil, true)
			assert(animator:swing(fakeTool(), "sword") == false, "no writer soft fail")
			assert(rec[1].category == "default-slash (no-writer)", rec[1].category)
			-- no pose data
			animator = newAnimator(s, fakeWriter({ resolves = true, layer = true }), true)
			assert(animator:_stepFailure("sword", 99) == "no-pose-data", "missing step has no pose data")
			-- no animation config
			animator, rec = newAnimator(s, fakeWriter({ resolves = true, layer = true }), true)
			assert(animator:swing(fakeTool(), "no-such-weapon") == false, "unknown weapon")
			assert(rec[1].category == "default-slash (no-animation-config)", rec[1].category)
			-- destroyed: nothing reported, the caller reports swing-false itself
			animator, rec = newAnimator(s, fakeWriter({ resolves = true, layer = true }), true)
			animator:destroy()
			assert(animator:swing(fakeTool(), "sword") == false and not animator.reported, "destroyed")
			assert(#rec == 0, "nothing reported")
		end,
	},
	{
		name = "meleepathreport animator: authored track is reported",
		run = function(s)
			local played = 0
			local track: any = {
				Length = 0.5,
				Stopped = {
					Connect = function(): any
						return { Disconnect = function() end }
					end,
				},
				GetMarkerReachedSignal = function(): any
					return {
						Connect = function(): any
							return { Disconnect = function() end }
						end,
					}
				end,
				Play = function()
					played += 1
				end,
			}
			local humanoid: any = {
				FindFirstChildOfClass = function(): any
					return {
						LoadAnimation = function(): any
							return track
						end,
					}
				end,
			}
			local animator, reports =
				newAnimator(s, fakeWriter({ resolves = true, layer = true }), true, humanoid)
			local config = s.animations.getConfig("sword")
			config.animationIds = { "rbxassetid://1", "", "" }
			animator:_start(fakeTool(), "sword", config, { step = 1, sendAt = -1 })
			assert(played == 1 and reports[1].category == "authored-track", "authored-track")
		end,
	},
	{
		name = "meleepathreport animator: default report prints one line per category change, not per combo step",
		run = function(s)
			local animator, _, lines = newAnimator(s, fakeWriter({ resolves = true, layer = true }), false)
			local tool = fakeTool("ok", 0)
			local config = s.animations.getConfig("sword")
			for step = 1, 3 do
				animator:_start(tool, "sword", config, { step = step, sendAt = -1 })
			end
			animator:_start(tool, "sword", config, { step = 1, sendAt = -1 })
			assert(#lines == 1, "one line for four swings, got " .. #lines)
			assert(contains(lines[1], "melee swing path: procedural sword | poseRev="), lines[1])
			assert(contains(lines[1], "visual=ok | gripPitch=0.0"), lines[1])
			local plain, _, plainLines = newAnimator(s, nil, false)
			plain:swing(tool, "sword")
			plain:swing(tool, "sword")
			assert(
				#plainLines == 1 and contains(plainLines[1], "default-slash (no-writer)"),
				"soft fail logged once"
			)
		end,
	},
	{
		name = "meleepathreport source: EldoriaCombat reports the fallbacks, MeleeAnimator reports through report",
		run = function(s)
			local combat = s.read("src/client/EldoriaCombat.client.luau")
			local animator = s.read("src/client/MeleeAnimator.luau")
			assert(
				contains(combat, "require(ReplicatedStorage.Eldoria.MeleePathReport)"),
				"combat uses the pure module"
			)
			assert(contains(combat, '"no-animator-module"'), "missing animator module reason")
			assert(contains(combat, '"swing-false"'), "swing() false reason")
			assert(contains(combat, 'tool:GetAttribute("EldoriaVisualStatus")'), "visual status in the line")
			assert(contains(combat, "MeleePathReport.gripPitch(tool.Grip)"), "grip pitch in the line")
			assert(
				contains(
					combat,
					"reportDefaultSlash(tool, animationType, animator)\n\t\tplayDefaultSlash(tool)"
				),
				"default slash fallback reports before it plays"
			)
			assert(
				contains(combat, "MeleePathReport.shouldLog(pathState, character, category)"),
				"rate limited"
			)
			assert(
				contains(combat, '__mode = "k" }) -- [character] = last logged'),
				"weak-keyed state in the caller"
			)
			assert(
				contains(animator, "options and options.report or defaultReport"),
				"injectable report with a printing default"
			)
			assert(contains(animator, "self.report({"), "animator reports through the callback")
			assert(
				contains(animator, "MeleePathReport.shouldLog(pathState, info.character, info.category)"),
				"limiter"
			)
			assert(not contains(animator, "RunService"), "no frame work added")
		end,
	},
	{
		name = "meleepathreport: pose data is pinned to POSE_REV by a checksum",
		run = function(s)
			local actual = checksum(s.poses)
			assert(
				s.poses.POSE_REV == PINNED_POSE_REV and actual == PINNED_CHECKSUM,
				"pose data changed: bump MeleePoseData.POSE_REV and update the pinned checksum (POSE_REV="
					.. tostring(s.poses.POSE_REV)
					.. ", checksum="
					.. actual
					.. ")"
			)
			assert(
				math.floor(s.poses.POSE_REV) == s.poses.POSE_REV and s.poses.POSE_REV >= 1,
				"integer revision"
			)
		end,
	},
}

-- The digest for other case files (DirectionalPoseCases); the runner only iterates the list part.
local exported: any = cases
exported.checksum = function(value: any): string
	local out = {}
	serialize(value, out)
	return digest(out)
end

return exported
