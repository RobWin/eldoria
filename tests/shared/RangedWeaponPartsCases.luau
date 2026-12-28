--!strict
-- Tests for src/shared/Eldoria/RangedWeaponParts.luau (prototype bow and crossbow geometry), its alignment with
-- WeaponGrips, and the builder/branch in EldoriaServer.server.luau. The builder is the REAL source text run on Lune's
-- Roblox instances; that is not a Studio run (no welds are simulated, nothing is rendered).
-- subject = { parts, grips, ranged (RangedWeapon), defs (WeaponDefs), items (ItemData.Items), read, roblox, compile }
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local AXES = { "x", "y", "z" }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function byName(parts: { any }): { [string]: any }
	local map = {}
	for _, part in ipairs(parts) do
		assert(map[part.name] == nil, "duplicate part " .. part.name)
		map[part.name] = part
	end
	return map
end

-- Axis-aligned bounds in the Handle frame over all part corners (real CFrame maths).
local function bounds(s: any, parts: { any }): ({ [string]: number }, { [string]: number })
	local low = { x = math.huge, y = math.huge, z = math.huge }
	local high = { x = -math.huge, y = -math.huge, z = -math.huge }
	local CF = s.roblox.CFrame
	for _, part in ipairs(parts) do
		local at = CF.new(part.position.x, part.position.y, part.position.z)
			* CF.fromEulerAnglesYXZ(
				math.rad(part.rotation.x),
				math.rad(part.rotation.y),
				math.rad(part.rotation.z)
			)
		for _, sx in ipairs({ -0.5, 0.5 }) do
			for _, sy in ipairs({ -0.5, 0.5 }) do
				for _, sz in ipairs({ -0.5, 0.5 }) do
					local corner = (at * CF.new(part.size.x * sx, part.size.y * sy, part.size.z * sz)).Position
					local v = { x = corner.X, y = corner.Y, z = corner.Z }
					for _, axis in ipairs(AXES) do
						low[axis] = math.min(low[axis], v[axis])
						high[axis] = math.max(high[axis], v[axis])
					end
				end
			end
		end
	end
	return low, high
end

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

local cases: { Case } = {
	{
		name = "rangedparts exist exactly for the ranged weaponTypes, never as WeaponDefs rows",
		run = function(s)
			local count = 0
			for weaponType in pairs(s.parts.byType) do
				count += 1
				assert(s.ranged.isRanged(weaponType), weaponType .. " is ranged")
			end
			assert(count == 2, "bow and crossbow")
			for id, item in pairs(s.items) do
				if s.ranged.isRanged(item.weaponType) then
					assert(s.parts.get(item.weaponType) ~= nil, id .. " has prototype parts")
					assert(s.defs.byId[id] == nil, id .. " is not a WeaponDefs row (loot and catalog source)")
				end
			end
			for _, row in ipairs(s.defs.rows) do
				assert(not s.ranged.isRanged(row.weaponType), row.id .. " is not ranged")
			end
			for _, other in ipairs({ "sword", "Bow", "", 5, {} } :: { any }) do
				assert(s.parts.get(other) == nil, "nothing for " .. tostring(other))
			end
			assert(s.parts.get(nil) == nil, "nothing for nil")
		end,
	},
	{
		name = "rangedparts are finite and bounded: Handle first at the origin, sizes, colours, materials",
		run = function(s)
			for weaponType, parts in pairs(s.parts.byType) do
				assert(#parts >= 3 and #parts <= 8, weaponType .. " part count")
				byName(parts)
				local handle = parts[1]
				assert(handle.name == "Handle", weaponType .. " part 1 is the Handle")
				for index, part in ipairs(parts) do
					local label = weaponType .. "." .. part.name
					for _, axis in ipairs(AXES) do
						assert(isFinite(part.size[axis]), label .. " size finite")
						assert(
							part.size[axis] >= 0.05 and part.size[axis] <= 4,
							label .. " size in [0.05, 4]"
						)
						assert(
							isFinite(part.position[axis]) and math.abs(part.position[axis]) <= 2.5,
							label .. " position"
						)
						assert(
							isFinite(part.rotation[axis]) and math.abs(part.rotation[axis]) <= 90,
							label .. " rotation"
						)
						if index == 1 then
							assert(
								part.position[axis] == 0 and part.rotation[axis] == 0,
								label .. " at the origin"
							)
						end
					end
					for _, channel in ipairs({ "r", "g", "b" }) do
						local value = part.color[channel]
						assert(isFinite(value) and value >= 0 and value <= 255, label .. " colour")
					end
					local ok = pcall(function()
						return s.roblox.Enum.Material[part.material]
					end)
					assert(ok, label .. " material exists")
				end
				local map = byName(parts)
				local wood = map.UpperLimb or map.RightLimb
				local function sum(color: any): number
					return color.r + color.g + color.b
				end
				assert(sum(wood.color) < 200, weaponType .. " dark wood")
				assert(sum(map.String.color) > 600, weaponType .. " light string")
			end
		end,
	},
	{
		name = "rangedparts bow: about 4 studs tall and 0.6 deep, mirrored limbs angled back to an upright string",
		run = function(s)
			local parts = s.parts.get("bow")
			local low, high = bounds(s, parts)
			assert(near(high.y - low.y, 4.1, 0.15), string.format("height %.3f", high.y - low.y))
			assert(near(high.z - low.z, 0.65, 0.1), string.format("depth %.3f", high.z - low.z))
			assert(high.x - low.x <= 0.3, "thin sideways")
			local map = byName(parts)
			for _, pair in ipairs({ { "UpperLimb", "LowerLimb" }, { "UpperTip", "LowerTip" } }) do
				local up, down = map[pair[1]], map[pair[2]]
				assert(
					up.position.y == -down.position.y and up.position.z == down.position.z,
					pair[1] .. " mirrored"
				)
				assert(
					up.rotation.x == -down.rotation.x and up.rotation.x > 5,
					pair[1] .. " angled to the archer"
				)
			end
			local str = map.String
			assert(
				str.rotation.x == 0 and str.rotation.y == 0 and str.rotation.z == 0,
				"string along Handle Y"
			)
			assert(str.size.y > 3.5 and str.size.x <= 0.06 and str.size.z <= 0.06, "thin string")
			-- string end inside the tip: distance from the tip centre line at that height
			local tip = map.UpperTip
			local along = (str.size.y / 2 - tip.position.y) / math.cos(math.rad(tip.rotation.x))
			assert(math.abs(along) <= tip.size.y / 2, "string end height within the tip")
			local tipZ = tip.position.z + along * math.sin(math.rad(tip.rotation.x))
			assert(near(tipZ, str.position.z, tip.size.z / 2 + str.size.z / 2), "string touches the tip")
		end,
	},
	{
		name = "rangedparts crossbow: about 3 studs long, mirrored prod limbs, string across the stock",
		run = function(s)
			local parts = s.parts.get("crossbow")
			local low, high = bounds(s, parts)
			assert(near(high.z - low.z, 3, 0.1), string.format("length %.3f", high.z - low.z))
			assert(near(high.x - low.x, 2.45, 0.15), string.format("width %.3f", high.x - low.x))
			local map = byName(parts)
			local right, left = map.RightLimb, map.LeftLimb
			assert(right.position.x == -left.position.x and right.position.z == left.position.z, "mirrored")
			assert(right.rotation.y == -left.rotation.y and right.rotation.y < -5, "limbs swept back")
			local str, stock = map.String, map.Handle
			assert(str.size.x > 2 and str.size.y <= 0.06 and str.size.z <= 0.06, "thin string sideways")
			assert(
				str.position.y - str.size.y / 2 >= stock.size.y / 2 - 1e-9,
				"string on top of the stock, not inside"
			)
			local limbEndZ = right.position.z + math.sin(math.rad(20)) * right.size.x / 2
			assert(near(limbEndZ, str.position.z, 0.12), "string joins the limb ends")
		end,
	},
	{
		name = "rangedparts grip alignment: the fist point lies on the Handle, string behind (bow) or in front (crossbow)",
		run = function(s)
			for weaponType, parts in pairs(s.parts.byType) do
				local grip = s.grips.byType[weaponType]
				assert(grip ~= nil, weaponType .. " has its own WeaponGrips entry")
				local handle = parts[1]
				assert(grip.gripPosX == 0 and grip.gripPosY == 0, weaponType .. " held on the centre line")
				-- half the depth of the hand box is 0.5: the palm must reach the Handle
				assert(
					grip.gripPosZ >= 0 and grip.gripPosZ <= handle.size.z / 2 + 0.1,
					weaponType .. " fist at the Handle"
				)
			end
			local bowGrip = s.grips.byType.bow
			local bowString = byName(s.parts.get("bow")).String
			local gap = bowString.position.z - bowGrip.gripPosZ
			assert(near(gap, 0.25, 1e-9), "string 0.25 behind the hand centre")
			-- hand centre -> grip point 0.15, wrist joint 0.125 on the other side
			assert(gap <= 0.15 + 0.125, "string not behind the wrist joint")
			local crossGrip = s.grips.byType.crossbow
			local crossbow = byName(s.parts.get("crossbow"))
			assert(
				near(crossbow.Handle.size.z / 2 - crossGrip.gripPosZ, 0.4, 1e-9),
				"butt 0.4 behind the fist, as the spear"
			)
			assert(crossbow.String.position.z < crossGrip.gripPosZ - 1, "string well in front of the fist")
		end,
	},
	{
		name = "rangedparts server: the real builder places, welds and grips every part (Lune instances)",
		run = function(s)
			local server = s.read(SERVER)
			local source = string.match(server, "local function buildRangedParts%(.-\nend\n")
			assert(source, "builder source")
			local r = s.roblox
			local build = s.compile(source .. "\nreturn buildRangedParts", {
				Instance = r.Instance,
				Vector3 = r.Vector3,
				Color3 = r.Color3,
				CFrame = r.CFrame,
				Enum = r.Enum,
			})
			for weaponType, parts in pairs(s.parts.byType) do
				local tool = r.Instance.new("Tool")
				local grip = r.CFrame.new(0, 0, s.grips.byType[weaponType].gripPosZ)
				build(tool, parts, grip)
				-- Lune stores Tool.Grip with a small rounding error
				assert((tool.Grip.Position - grip.Position).Magnitude < 1e-3, weaponType .. " Grip set")
				assert(#tool:GetChildren() == #parts, weaponType .. " one Part per entry")
				local handle = tool:FindFirstChild("Handle")
				assert(handle, "Handle present")
				for index, spec in ipairs(parts) do
					local part = tool:FindFirstChild(spec.name)
					local label = weaponType .. "." .. spec.name
					assert(part and part.ClassName == "Part", label .. " built")
					assert(near(part.Size.Y, spec.size.y, 1e-5), label .. " size")
					assert(part.Massless and not part.CanCollide, label .. " massless, no collision")
					assert(not part.CanTouch and not part.CanQuery, label .. " no touch, no query")
					local offset = handle.CFrame:Inverse() * part.CFrame
					for _, axis in ipairs({ "X", "Y", "Z" }) do
						assert(
							near(offset.Position[axis], spec.position[string.lower(axis)], 1e-4),
							label .. " position " .. axis
						)
					end
					-- the rotation reaches the part: its local axes, not only its position
					local up = offset.UpVector
					assert(near(up.Z, math.sin(math.rad(spec.rotation.x)), 1e-4), label .. " tilt")
					assert(
						near(offset.RightVector.Z, -math.sin(math.rad(spec.rotation.y)), 1e-4),
						label .. " sweep"
					)
					local weld = part:FindFirstChildOfClass("WeldConstraint")
					assert((weld ~= nil) == (index > 1), label .. " welded unless it is the Handle")
				end
			end
		end,
	},
	{
		name = "rangedparts: a bow with a mesh keeps Handle and String only, the string at its own place",
		run = function(s)
			local parts = s.parts.forMeshBow(0.6, 3.7)
			assert(
				#parts == 2 and parts[1].name == "Handle" and parts[2].name == "String",
				"two parts, Handle first"
			)
			assert(parts[2].position.z == 0.6 and parts[2].size.y == 3.7, "string of the mesh")
			local rest = s.parts.get("bow")[6]
			assert(
				rest.name == "String" and rest.position.z == 0.45 and rest.size.y == 3.9,
				"prototype unchanged"
			)
		end,
	},
	{
		name = "ranged ammo: a choice counts only for the weapon type it is made for",
		run = function(s)
			local function of(weapon: string, chosen: any): any
				return s.ranged.ammoOf(s.items, s.items[weapon], chosen)
			end
			for _, id in ipairs({ "Arrow", "WarArrow", "FireArrow" }) do
				assert(of("BowElfYew", id) == id, id .. " for a bow")
				assert(of("HuntingCrossbow", id) == "CrossbowBolt", id .. " not for a crossbow")
			end
			assert(of("Shortbow", "CrossbowBolt") == "Arrow", "no bolt on a bow")
			for _, bad in ipairs({ "Wood", "", "Nothing", 5, {}, true } :: { any }) do
				assert(of("Shortbow", bad) == "Arrow", tostring(bad))
			end
			assert(of("Shortbow", nil) == "Arrow", "no choice")
			assert(
				of("IronSword", "WarArrow") == nil and s.ranged.ammoOf(s.items, nil, "Arrow") == nil,
				"no ammo"
			)
			for id, item in pairs(s.items) do
				if item.weaponAmmo then
					assert(
						s.items[item.weaponAmmo].ammoFor == item.weaponType,
						id .. " and its own ammo agree"
					)
				end
			end
		end,
	},
	{
		name = "rangedparts server: ranged branch needs no template, comes after the code mesh, melee branches kept",
		run = function(s)
			local server = s.read(SERVER)
			local tool = string.match(server, "local function makeToolInstance%(player, piece%).-\nend\n")
			assert(tool, "makeToolInstance")
			local function at(needle: string): number
				local position = string.find(tool, needle, 1, true)
				assert(position, "missing: " .. needle)
				return position
			end
			at(
				"if RangedWeapon.isRanged(data.weaponType)\n\t\tthen RangedWeaponParts.get(data.weaponType)\n\t\telse nil"
			)
			local codeMesh = at("if codeMesh and codeEntry then")
			local sword = at('elseif not weaponTemplate and string.find(itemId, "Sword", 1, true) then')
			local rows = at("elseif not weaponTemplate and prototypeParts then")
			local ranged = at(
				"elseif not weaponTemplate and rangedParts then\n\t\tbuildRangedParts(tool, rangedParts, prototypeGrip(data.weaponType, itemId))"
			)
			local generic = at("elseif not weaponTemplate then")
			assert(
				codeMesh < sword and sword < rows and rows < ranged and ranged < generic,
				"template > code mesh > prototypes, ranged before the generic block"
			)
			-- Every Grip write of the server script, whatever the variable is called: code mesh, sword,
			-- spear/hammer/dagger, generic, the sword template turn (pinned in MeleeDriverCases) and the ranged builder.
			assert(select(2, string.gsub(server, "%.Grip%s*=[^=]", "")) == 6, "exactly six Grip writes")
			assert(
				select(2, string.gsub(server, "buildRangedParts%(", "")) == 3,
				"builder: prototype and mesh bow"
			)
		end,
	},
}

return cases
