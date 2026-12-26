--!strict
-- Death ragdoll: the shared rules on fake rigs, EldoriaDeathRagdoll server and client scripts against fakes, and
-- the applyRace guard for dead bodies. Physics itself (falling, settling) cannot run here: Studio only.
-- subject = { ragdoll, pose, CFrame, Vector3, load(path, env), loadText(text, env), read }
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function count(map: any): number
	local n = 0
	for _ in pairs(map) do
		n += 1
	end
	return n
end

-- ===== fakes =====

local function newSignal(): any
	local signal: any = { connections = {} }
	function signal.Connect(_: any, fn: any): any
		local connection: any = { fn = fn }
		function connection.Disconnect(self: any)
			local index = table.find(signal.connections, self)
			if index then
				table.remove(signal.connections, index)
			end
		end
		table.insert(signal.connections, connection)
		return connection
	end
	function signal.Once(_: any, fn: any): any
		local connection
		connection = signal:Connect(function(...)
			connection:Disconnect()
			fn(...)
		end)
		return connection
	end
	function signal.fire(_: any, ...: any)
		for _, connection in ipairs(table.clone(signal.connections)) do
			if table.find(signal.connections, connection) then
				connection.fn(...)
			end
		end
	end
	return signal
end

local function newInstance(className: string, name: string, parent: any): any
	local inst: any = { ClassName = className, Name = name, children = {}, Parent = parent }
	function inst.IsA(_: any, class: string): boolean
		return class == className
			or (class == "BasePart" and (className == "Part" or className == "MeshPart"))
	end
	function inst.FindFirstChild(_: any, childName: string): any
		for _, child in ipairs(inst.children) do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	function inst.WaitForChild(_: any, childName: string): any
		return inst:FindFirstChild(childName)
	end
	function inst.FindFirstChildOfClass(_: any, class: string): any
		for _, child in ipairs(inst.children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function inst.GetChildren(_: any): { any }
		return table.clone(inst.children)
	end
	function inst.GetDescendants(_: any): { any }
		local out = {}
		for _, child in ipairs(inst.children) do
			table.insert(out, child)
			for _, nested in ipairs(child:GetDescendants()) do
				table.insert(out, nested)
			end
		end
		return out
	end
	if parent then
		table.insert(parent.children, inst)
	end
	return inst
end

local function newPart(s: any, name: string, parent: any): any
	local part = newInstance("MeshPart", name, parent)
	part.CanCollide = false
	part.CFrame = s.CFrame.identity
	part.AssemblyLinearVelocity = s.Vector3.new(0, 0, 0)
	return part
end

-- variant: nil (AnimationConstraint + BallSocketConstraint), "motor", "noSocket", "socketOff", "noHand"
local function newCharacter(s: any, variant: string?): any
	local character = newInstance("Model", "Character", nil)
	character.Parent = {}
	character.AncestryChanged = newSignal()
	character.ChildAdded = newSignal()
	character.joints = {}
	character.parts = {}
	local root = newPart(s, "HumanoidRootPart", character)
	root.CanCollide = true
	root.CFrame = s.CFrame.new(10, 3, -4) * s.CFrame.fromEulerAnglesYXZ(0, 1.1, 0)
	character.root = root
	for _, spec in ipairs(s.pose.PARTS) do
		if not (variant == "noHand" and spec.key == "LeftHand") then
			local part = newPart(s, spec.key, character)
			character.parts[spec.key] = part
			local from =
				newInstance("Attachment", spec.joint .. "RigAttachment", character.parts[spec.parent] or root)
			local to = newInstance("Attachment", spec.joint .. "RigAttachment", part)
			from.CFrame, to.CFrame = s.CFrame.new(0, -1, 0), s.CFrame.new(0, -0.2, 0.1)
			local class = if variant == "motor" then "Motor6D" else "AnimationConstraint"
			local joint = newInstance(class, spec.joint, part)
			joint.Attachment0, joint.Attachment1 = from, to
			joint.Enabled, joint.Transform = true, s.CFrame.identity
			character.joints[spec.key] = joint
			if spec.joint ~= "Root" and variant ~= "noSocket" then
				local socket = newInstance("BallSocketConstraint", spec.joint .. "Socket", part)
				socket.Attachment0, socket.Attachment1 = from, to
				socket.Enabled = variant ~= "socketOff"
			end
		end
	end
	-- Race outfit pieces hang directly under the character; one even reuses a joint name.
	character.piece = newPart(s, "Belt", character)
	local pieceJoint = newInstance("AnimationConstraint", "Waist", character.piece)
	pieceJoint.Attachment0 = newInstance("Attachment", "A", root)
	pieceJoint.Attachment1 = newInstance("Attachment", "B", character.piece)
	pieceJoint.Enabled = true
	character.pieceJoint = pieceJoint
	local tool = newInstance("Tool", "Sword", character)
	character.handle = newPart(s, "Handle", tool)
	character.handle.CanCollide = true
	local humanoid = newInstance("Humanoid", "Humanoid", character)
	humanoid.Health = 100
	humanoid.BreakJointsOnDeath = true
	humanoid.Died = newSignal()
	humanoid.HealthChanged = newSignal()
	character.humanoid = humanoid
	return character
end

local function isRagdoll(character: any): boolean
	for key, joint in pairs(character.joints) do
		if joint.Enabled ~= (key == "LowerTorso") then
			return false
		end
	end
	for _, part in pairs(character.parts) do
		if not part.CanCollide then
			return false
		end
	end
	return true
end

local function isUntouched(character: any): boolean
	for _, joint in pairs(character.joints) do
		if not joint.Enabled then
			return false
		end
	end
	for _, part in pairs(character.parts) do
		if part.CanCollide then
			return false
		end
	end
	return character.root.CanCollide and character.handle.CanCollide
end

-- Places the pelvis the way the joint does: root * c0 * Transform * c1^-1.
local function pelvisOf(character: any): any
	local joint = character.joints.LowerTorso
	return character.root.CFrame
		* joint.Attachment0.CFrame
		* joint.Transform
		* joint.Attachment1.CFrame:Inverse()
end

local function sameFrame(a: any, b: any): boolean
	local left, right = { a:GetComponents() }, { b:GetComponents() }
	for index, value in ipairs(left) do
		if math.abs(value - right[index]) > 1e-4 then
			return false
		end
	end
	return true
end

local function newPlayer(character: any): any
	return { Character = character, CharacterAdded = newSignal(), CharacterRemoving = newSignal() }
end

local function die(character: any)
	character.humanoid.Health = 0
	character.humanoid.HealthChanged:fire(0)
	character.humanoid.Died:fire()
end

local function runScript(s: any, path: string, players: { any }): any
	local world: any = { warnings = {} }
	world.players = {
		LocalPlayer = players[1],
		PlayerAdded = newSignal(),
		PlayerRemoving = newSignal(),
		GetPlayers = function(): any
			return players
		end,
	}
	local replicated = newInstance("ReplicatedStorage", "ReplicatedStorage", nil)
	local eldoria = newInstance("Folder", "Eldoria", replicated)
	newInstance("ModuleScript", "DeathRagdoll", eldoria).module = s.ragdoll
	world.signal = newSignal()
	local services: any = {
		Players = world.players,
		ReplicatedStorage = replicated,
		RunService = { PreSimulation = world.signal },
	}
	local fakeGame = {
		GetService = function(_: any, name: string): any
			return services[name]
		end,
	}
	world.writers = s.load("src/client/CharacterJointWriter.luau", { game = fakeGame })
	s.load(path, {
		game = fakeGame,
		CFrame = s.CFrame,
		script = {
			Parent = {
				WaitForChild = function(): any
					return { module = world.writers }
				end,
			},
		},
		require = function(target: any): any
			return target.module
		end,
		task = {
			spawn = function(fn: any, ...: any)
				fn(...)
			end,
		},
		warn = function(message: string)
			table.insert(world.warnings, message)
		end,
	})
	return world
end

local SERVER = "src/server/EldoriaDeathRagdoll.server.luau"
local CLIENT = "src/client/EldoriaDeathRagdoll.client.luau"

local cases: { Case } = {
	{
		name = "DeathRagdoll: whitelist is exactly the 15 R15 parts and their joints",
		run = function(s)
			expect(count(s.ragdoll.JOINT_OF) == 15, "15 parts")
			for _, part in ipairs(s.pose.PARTS) do
				expect(s.ragdoll.JOINT_OF[part.key] == part.joint, part.key .. " joint")
			end
		end,
	},
	{
		name = "DeathRagdoll: limbs go limp and collide; Root, race pieces, root part and held tool do not",
		run = function(s)
			local character = newCharacter(s)
			expect(s.ragdoll.apply(character) == true, "applied")
			expect(isRagdoll(character), "14 joints off, Root on, 15 parts collide")
			expect(not character.piece.CanCollide and character.pieceJoint.Enabled, "race piece untouched")
			expect(not character.root.CanCollide, "root part does not collide")
			expect(not character.handle.CanCollide, "held tool does not collide")
		end,
	},
	{
		name = "DeathRagdoll: no-op for Motor6D, missing or disabled ball sockets and a missing part",
		run = function(s)
			for _, variant in ipairs({ "motor", "noSocket", "socketOff", "noHand" }) do
				local character = newCharacter(s, variant)
				expect(s.ragdoll.apply(character) == false, variant .. " refused")
				expect(isUntouched(character), variant .. " unchanged")
				local settled = false
				local owned = s.ragdoll.applyOwned(character, function()
					settled = true
				end)
				expect(owned == false and not settled, variant .. " owner refused")
			end
		end,
	},
	{
		name = "DeathRagdoll: velocity cap keeps direction and slow speeds, non-finite becomes zero",
		run = function(s)
			local V = s.Vector3
			local slow = V.new(3, -4, 0)
			expect(s.ragdoll.capVelocity(slow, 40) == slow, "slow kept")
			local capped = s.ragdoll.capVelocity(V.new(300, 0, -400), 40)
			expect((capped - V.new(24, 0, -32)).Magnitude < 1e-3, "fast scaled to 40")
			expect(s.ragdoll.capVelocity(V.new(0 / 0, 0, 0), 40) == V.zero, "nan")
			expect(s.ragdoll.capVelocity(V.new(math.huge, 0, 0), 40) == V.zero, "infinite")
			local character = newCharacter(s)
			character.parts.Head.AssemblyLinearVelocity = V.new(0, -90, 0)
			character.root.AssemblyLinearVelocity = V.new(90, 0, 0)
			s.ragdoll.apply(character)
			expect(math.abs(character.parts.Head.AssemblyLinearVelocity.Y + 40) < 1e-3, "head capped")
			expect(math.abs(character.root.AssemblyLinearVelocity.X - 40) < 1e-3, "root capped")
		end,
	},
	{
		name = "DeathRagdoll: resetting Root keeps the pelvis world position (standing, crouched, mid-roll)",
		run = function(s)
			local C = s.CFrame
			for _, transform in ipairs({
				C.identity,
				C.new(0, -0.6, 0),
				C.new(0.2, -0.9, 0.4) * C.fromEulerAnglesYXZ(2.4, 0.3, 0),
			}) do
				local character = newCharacter(s)
				local joint = character.joints.LowerTorso
				joint.Transform = transform
				local before = pelvisOf(character)
				character.parts.LowerTorso.CFrame = before
				local limbsFree = false
				s.ragdoll.applyOwned(character, function(target: any)
					limbsFree = not character.joints.LeftUpperLeg.Enabled
					target.Transform = C.identity
				end)
				expect(limbsFree, "limbs released before the root part moves")
				expect(joint.Transform == C.identity, "Root reset")
				expect(sameFrame(pelvisOf(character), before), "pelvis did not move")
			end
		end,
	},
	{
		name = "EldoriaDeathRagdoll server: existing, new and respawned characters; once per death; cleaned up",
		run = function(s)
			local first, second, dead = newCharacter(s), newCharacter(s), newCharacter(s)
			dead.humanoid.Health = 0
			local existing, joining, corpse = newPlayer(first), newPlayer(nil), newPlayer(dead)
			local world = runScript(s, SERVER, { existing, corpse })
			expect(first.humanoid.BreakJointsOnDeath == false, "joints are kept on death")
			expect(isUntouched(first), "alive: unchanged")
			expect(isRagdoll(dead), "already dead at script start")
			die(first)
			expect(isRagdoll(first), "existing character")
			expect(#first.humanoid.Died.connections == 0, "Died used once")

			world.players.PlayerAdded:fire(joining)
			joining.CharacterAdded:fire(second)
			local respawned = newCharacter(s)
			joining.CharacterRemoving:fire(second)
			expect(#second.humanoid.Died.connections == 0, "removed character unhooked")
			joining.CharacterAdded:fire(respawned)
			die(respawned)
			expect(isRagdoll(respawned) and isUntouched(second), "only the current character")

			local last = newCharacter(s)
			joining.CharacterAdded:fire(last)
			world.players.PlayerRemoving:fire(joining)
			expect(#last.humanoid.Died.connections == 0, "leaving unhooks the character")
			expect(#joining.CharacterAdded.connections == 0, "and the player")
			expect(#world.warnings == 0, "no warnings")
		end,
	},
	{
		name = "EldoriaDeathRagdoll client: owner hands the crouch offset over, remotes only clear Root",
		run = function(s)
			local own, other = newCharacter(s), newCharacter(s)
			local world = runScript(s, CLIENT, { newPlayer(own), newPlayer(other) })
			local crouched = s.CFrame.new(0, -0.6, 0)
			for _, character in ipairs({ own, other }) do
				newInstance("Animator", "Animator", character.humanoid).EvaluationThrottled = false
				world.writers.forCharacter(character):addLayer({
					order = 1,
					joints = { root = character.joints.LowerTorso },
					apply = function(): any
						return crouched
					end,
				})
			end
			world.signal:fire()
			local before = pelvisOf(own)
			own.parts.LowerTorso.CFrame = before
			own.parts.Head.AssemblyLinearVelocity = s.Vector3.new(0, 0, 80)
			local otherRoot = other.root.CFrame
			die(own)
			die(other)
			world.signal:fire() -- the layers are still there and must not write any more
			expect(own.joints.LowerTorso.Transform == s.CFrame.identity, "own Root reset")
			expect(sameFrame(pelvisOf(own), before), "own pelvis stays")
			expect(isRagdoll(own), "own joints released locally")
			expect(own.parts.Head.AssemblyLinearVelocity.Magnitude < 40.01, "own speed capped")
			expect(other.joints.LowerTorso.Transform == s.CFrame.identity, "remote Root reset")
			expect(other.root.CFrame == otherRoot and isUntouched(other), "remote physics is not ours")
			expect(#own.humanoid.Died.connections == 0, "death handled once")
			expect(#own.humanoid.HealthChanged.connections == 0, "death handled once (health)")
		end,
	},
	{
		name = "EldoriaDeathRagdoll client: late Humanoid is hooked, respawn and leaving disconnect",
		run = function(s)
			local character = newCharacter(s)
			local humanoid = table.remove(character.children) -- not streamed in yet
			local player = newPlayer(character)
			local world = runScript(s, CLIENT, { player })
			table.insert(character.children, humanoid)
			character.ChildAdded:fire(humanoid)
			character.ChildAdded:fire(humanoid)
			expect(#humanoid.Died.connections == 1, "hooked once")
			local following = newCharacter(s)
			player.CharacterAdded:fire(following)
			expect(#humanoid.Died.connections == 0, "old character unhooked")
			expect(#character.ChildAdded.connections == 0, "old character not watched")
			world.players.PlayerRemoving:fire(player)
			expect(#following.humanoid.Died.connections == 0, "leaving unhooks")
			expect(#following.humanoid.HealthChanged.connections == 0, "leaving unhooks health")
			expect(#player.CharacterAdded.connections == 0, "player connections closed")
		end,
	},
	{
		name = "EldoriaRaceSystem applyRace: a dead body is not refilled or rebuilt, before and after the yield",
		run = function(s)
			local source = string.gsub(s.read("src/server/EldoriaRaceSystem.server.luau"), "\r\n", "\n")
			local from = string.find(source, "local function applyRace(", 1, true)
			local to = string.find(source, "\nlocal function onCharacterAdded(", 1, true)
			expect(from and to, "applyRace found")
			local body = string.sub(source, from :: number, to :: number)
			local function run(health: number, diesInYield: boolean, duringStrip: string?): (any, any)
				local log = { descriptions = 0, outfits = 0, strips = 0, attributes = {} }
				local character = newInstance("Model", "Character", nil)
				function character.SetAttribute(_: any, name: string, value: any)
					log.attributes[name] = value
				end
				function character.GetAttribute(): any
					return nil
				end
				local humanoid = newInstance("Humanoid", "Humanoid", character)
				humanoid.Health, humanoid.MaxHealth, humanoid.RigType = health, 100, "R15"
				function humanoid.GetAppliedDescription(): any
					return {}
				end
				function humanoid.ApplyDescriptionResetAsync()
					log.descriptions += 1
					if diesInYield then
						humanoid.Health = 0
					end
				end
				local current = character
				local player = {}
				local applyRace = s.loadText(body .. "\nreturn applyRace", {
					-- No figures here (RaceRespawnCases covers them).
					FigureLibrary = { PLAYER_RACES = {}, RACE_KITS = {} },
					wearFigure = function(): boolean
						return false
					end,
					reseatGrip = function() end,
					RaceData = {
						Get = function(): any
							return {
								MaxHealth = 150,
								WalkSpeedMult = 1,
								DamageMult = 1,
								HarvestBonus = 0,
								Name = "Orc",
							}
						end,
					},
					selectedRaces = { [player] = "Orc" },
					lives = { [player] = { character = character } },
					waitForAppearance = function(): boolean
						return true -- RaceRespawnCases runs the real wait
					end,
					VisualAssets = {
						GetBody = function(): any
							return {}
						end,
					},
					Enum = { HumanoidRigType = { R15 = "R15" } },
					Players = {
						GetPlayerFromCharacter = function(_: any, target: any): any
							return if target == current then player else nil
						end,
					},
					originalDescriptions = {},
					stripPreviousRace = function()
						log.strips += 1
						if duringStrip == "dies" then
							humanoid.Health = 0
						elseif duringStrip == "respawns" then
							current = nil
						end
					end,
					applyBodyMeshes = function(): boolean
						return false
					end,
					applyOutfit = function()
						log.outfits += 1
					end,
					refreshLook = function() end, -- RaceRespawnCases runs the real look
					bumpAppearance = function() end,
				})
				applyRace(character, "Orc")
				return log, humanoid
			end
			local log, humanoid = run(100, false)
			expect(humanoid.Health == 150 and log.descriptions == 1 and log.outfits == 1, "alive: applied")
			expect(log.strips == 1, "alive: previous race stripped once")
			log, humanoid = run(0, false)
			expect(humanoid.Health == 0 and humanoid.MaxHealth == 100, "dead: health untouched")
			expect(log.descriptions == 0 and log.outfits == 0 and log.strips == 0, "dead: body untouched")
			log, humanoid = run(100, true)
			expect(humanoid.Health == 0 and log.outfits == 0, "died in the yield: nothing more is applied")
			for _, event in ipairs({ "dies", "respawns" }) do
				log, humanoid = run(100, false, event)
				expect(log.strips == 1, event .. " while the previous race is stripped")
				expect(log.descriptions == 0 and log.outfits == 0, event .. ": nothing more is applied")
				expect(next(log.attributes) == nil, event .. ": no race attributes")
				expect(event ~= "dies" or humanoid.Health == 0, "dead: not refilled")
			end
		end,
	},
	{
		name = "DeathRagdoll source guards: no loot, remotes, assets or respawn in the ragdoll scripts",
		run = function(s)
			for _, path in ipairs({ SERVER, CLIENT, "src/shared/Eldoria/DeathRagdoll.luau" }) do
				local text = s.read(path)
				for _, needle in ipairs({
					"FireServer",
					"FireClient",
					"rbxassetid",
					"LoadCharacter",
					"groundBags",
					"while true",
					"task.wait",
					":Destroy()",
					".Health =",
				}) do
					expect(not string.find(text, needle, 1, true), path .. " must not use " .. needle)
				end
			end
		end,
	},
}

return cases
