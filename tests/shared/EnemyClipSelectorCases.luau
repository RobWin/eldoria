-- Pure clip choice for the RigStyle "Clips" enemies, driven by a fake clock.
local cases = {}

local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "enemy clips: " .. name, run = run })
end

local function close(a: number, b: number)
	assert(math.abs(a - b) < 1e-6, `expected {b}, got {a}`)
end

local CLIPS = {
	MovementIdle = { duration = 2 },
	MovementWalk = { duration = 1.3333 },
	EnemyAttack = { duration = 1, markers = { Impact = 0.4, End = 0.9 } },
	EnemyHit = { duration = 0.5 },
	EnemyZombieIdle = { duration = 2 },
	EnemyZombieWalk = { duration = 2 },
	EnemyZombieAttack = { duration = 1, markers = { Impact = 0.5 } },
	EnemyJabAttack = { duration = 1, markers = { Impact = 0.2 } },
	EnemyCrossAttack = { duration = 1, markers = { Impact = 0.25 } },
	EnemySlashAttack = { duration = 1.5, markers = { Impact = 0.45 } },
	EnemyHookAttack = { duration = 0.5, markers = { Impact = 0.3 } },
	EnemyBackhandAttack = { duration = 1.5, markers = { Impact = 0.2 } },
	EnemyOverheadAttack = { duration = 1.2, markers = { Impact = 0.35 } },
	EnemySmashAttack = { duration = 1.7, markers = { Impact = 0.45 } },
	EnemySweepAttack = { duration = 0.7, markers = { Impact = 0.5 } },
	EnemyBowAttack = { duration = 2, markers = { Impact = 1.3 } },
	EnemySpellAttack = { duration = 1.1, markers = { Impact = 0.5 } },
}
local MOVES = { "strike", "quick", "heavy", "sweep", "charge" }

local function input(now: number, extra: any?): any
	local value: any = { now = now, dt = 0.1, speed = 0, scale = 1, health = 100, enemyType = "OrcRaider" }
	for key, entry in extra or {} do
		value[key] = entry
	end
	return value
end

case("skeleton and zombie use the zombie set, others the movement set", function(selector)
	for _, enemyType in
		{ "Skeleton", "Zombie", "SkeletonArcher", "ShadowCultist", "OrcRaider", "Minotaur", "CaveTroll" }
	do
		local undead = enemyType == "Skeleton" or enemyType == "Zombie"
		local choice = selector.step(selector.newState(), CLIPS, input(10, { enemyType = enemyType }))
		assert(choice.clip == (if undead then "EnemyZombieIdle" else "MovementIdle"), "unexpected choice")
		choice = selector.step(selector.newState(), CLIPS, input(10, { enemyType = enemyType, speed = 5 }))
		assert(choice.clip == (if undead then "EnemyZombieWalk" else "MovementWalk"), "unexpected choice")
	end
end)

case("walk rate follows speed and body scale", function(selector)
	local function advance(speed: number, scale: number): number
		return selector.step(selector.newState(), CLIPS, input(1, { speed = speed, scale = scale })).time
	end
	close(advance(2.055, 1), 0.1)
	close(advance(4.11, 1), 0.2)
	close(advance(4.11, 2), 0.1)
end)

case("impact marker lands at stamp plus windup", function(selector)
	for _, windup in { 0.25, 0.4, 1.2 } do
		local extra = { attackStamp = 50, attackWindup = windup }
		local choice = selector.step(selector.newState(), CLIPS, input(50 + windup, extra))
		assert(choice.clip == "EnemyAttack", "unexpected choice")
		close(choice.time, 0.4)
		close(selector.step(selector.newState(), CLIPS, input(50 + windup / 2, extra)).time, 0.2)
	end
	local late =
		selector.step(selector.newState(), CLIPS, input(60, { attackStamp = 50, attackWindup = 0.5 }))
	assert(late.clip == "MovementIdle", "a finished swing must end")
	close(selector.attackTime(CLIPS.EnemyAttack, 50.2, 50, nil), 0.2)
	assert(selector.attackTime(CLIPS.EnemyAttack, 50, 0 / 0, 1) == nil, "unexpected choice")
end)

case("a health drop plays the hit once; the attack has priority", function(selector)
	local state = selector.newState()
	selector.step(state, CLIPS, input(1))
	local choice = selector.step(state, CLIPS, input(1.1, { health = 80 }))
	assert(choice.clip == "EnemyHit" and choice.changed, "unexpected choice")
	assert(selector.step(state, CLIPS, input(1.3, { health = 80 })).clip == "EnemyHit", "unexpected choice")
	assert(
		selector.step(state, CLIPS, input(1.7, { health = 80 })).clip == "MovementIdle",
		"unexpected choice"
	)
	local attack = { health = 60, attackStamp = 2, attackWindup = 0.4 }
	assert(selector.step(state, CLIPS, input(2.1, attack)).clip == "EnemyAttack", "unexpected choice")
	assert(
		selector.step(state, CLIPS, input(3.5, { health = 60 })).clip == "MovementIdle",
		"unexpected choice"
	)
end)

case("dead enemies are not written", function(selector)
	local choice = selector.step(selector.newState(), CLIPS, input(1, { health = 0, attackStamp = 1 }))
	assert(choice.dead and choice.clip == nil, "unexpected choice")
end)

case("a missing clip skips its state", function(selector)
	local only = { MovementIdle = CLIPS.MovementIdle }
	local extra = { speed = 5, attackStamp = 1, attackWindup = 0.5 }
	assert(
		selector.step(selector.newState(), only, input(1.2, extra)).clip == "MovementIdle",
		"unexpected choice"
	)
	assert(selector.step(selector.newState(), {}, input(1.2, extra)).clip == nil, "unexpected choice")
end)

case("a clip change crossfades", function(selector)
	local state = selector.newState()
	selector.step(state, CLIPS, input(1))
	selector.step(state, CLIPS, input(1.1))
	local choice = selector.step(state, CLIPS, input(1.2, { speed = 5 }))
	assert(choice.changed and choice.blend < 1, "unexpected choice")
	choice = selector.step(state, CLIPS, input(1.3, { speed = 5 }))
	assert(not choice.changed and choice.blend == 1, "unexpected choice")
end)

local ARMED = {
	strike = "EnemyAttack EnemySlashAttack",
	quick = "EnemyBackhandAttack",
	heavy = "EnemyOverheadAttack EnemySmashAttack",
	sweep = "EnemySweepAttack",
	charge = "EnemySlashAttack",
}
local SMALL = {
	strike = "EnemyAttack EnemyBackhandAttack",
	quick = "EnemyAttack EnemyBackhandAttack",
	heavy = "EnemyOverheadAttack",
	sweep = "EnemySweepAttack",
	charge = "EnemySlashAttack",
}
local GIANT = {
	strike = "EnemyHookAttack EnemySlashAttack",
	quick = "EnemyHookAttack",
	heavy = "EnemyOverheadAttack EnemySmashAttack",
	sweep = "EnemySweepAttack",
	charge = "EnemyHookAttack",
}
local PLAIN = {
	strike = "EnemyAttack",
	quick = "EnemyAttack",
	heavy = "EnemyAttack",
	sweep = "EnemyAttack",
	charge = "EnemyAttack",
}
local WANT: { [string]: { [string]: string } } = {
	OrcRaider = ARMED,
	Bandit = ARMED,
	Skeleton = ARMED,
	SkeletonArcher = ARMED,
	Goblin = SMALL,
	Kobold = SMALL,
	Minotaur = GIANT,
	CaveTroll = GIANT,
	Zombie = {
		strike = "EnemyHookAttack EnemyZombieAttack",
		quick = "EnemyCrossAttack EnemyJabAttack",
		heavy = "EnemyHookAttack",
		sweep = "EnemyZombieAttack",
		charge = "EnemyZombieAttack",
	},
	OrcShaman = PLAIN,
	ShadowCultist = PLAIN,
	Necromancer = PLAIN,
}

case("every move of every type plays exactly its clips, over the stamps", function(selector)
	local known = {}
	for _, name in selector.NAMES do
		known[name] = true
	end
	for enemyType, moves in WANT do
		for _, move in MOVES do
			local seen, names = {}, {}
			for index = 0, 39 do
				local stamp = 1000 + index * 0.137
				local name = selector.attackClip(enemyType, move, stamp)
				assert(name == selector.attackClip(enemyType, move, stamp), "the choice must be stable")
				assert(known[name] and CLIPS[name], name .. " is not loaded by the client")
				if not seen[name] then
					seen[name] = true
					table.insert(names, name)
				end
			end
			table.sort(names)
			assert(table.concat(names, " ") == moves[move], `{enemyType} {move}: {table.concat(names, " ")}`)
		end
	end
end)

case("an archer draws the bow, a caster casts with the hand, nobody else shoots", function(selector)
	assert(selector.attackClip("SkeletonArcher", "arrow", 5) == "EnemyBowAttack", "archer")
	for _, enemyType in { "OrcShaman", "ShadowCultist", "Necromancer" } do
		assert(selector.attackClip(enemyType, "bolt", 5) == "EnemySpellAttack", enemyType)
	end
	assert(selector.attackClip("OrcRaider", "arrow", 5) == "EnemyAttack", "the plain swing")
	assert(selector.attackClip("Bandit", "bolt", 5) == "EnemyAttack", "the plain swing")
end)

case("the impact lands at stamp plus windup in every attack clip", function(selector)
	for enemyType in WANT do
		for _, move in MOVES do
			for index = 0, 7 do
				local stamp = 50 + index * 0.13
				local extra =
					{ enemyType = enemyType, attackStamp = stamp, attackWindup = 0.8, attackMove = move }
				local choice = selector.step(selector.newState(), CLIPS, input(stamp + 0.8, extra))
				assert(choice.clip == selector.attackClip(enemyType, move, stamp), "unexpected choice")
				close(choice.time, CLIPS[choice.clip].markers.Impact)
			end
		end
	end
end)

case("the move is latched per stamp", function(selector)
	local state = selector.newState()
	local function at(now: number, stamp: number, move: string?): string
		local extra = { enemyType = "Minotaur", attackStamp = stamp, attackWindup = 0.5, attackMove = move }
		return selector.step(state, CLIPS, input(now, extra)).clip
	end
	assert(at(10, 10, "sweep") == "EnemySweepAttack", "unexpected choice")
	-- the server writes the next move before the next stamp
	assert(at(10.1, 10, "quick") == "EnemySweepAttack", "the running blow changed its clip")
	assert(at(10.2, 10, nil) == "EnemySweepAttack", "the running blow changed its clip")
	assert(at(10.3, 10.3, "quick") == "EnemyHookAttack", "the next blow has its own move")
end)

case("unknown move or missing clip falls back to the plain attack", function(selector)
	local plain = {
		MovementIdle = CLIPS.MovementIdle,
		EnemyZombieIdle = CLIPS.EnemyZombieIdle,
		EnemyAttack = CLIPS.EnemyAttack,
		EnemyZombieAttack = CLIPS.EnemyZombieAttack,
	}
	for enemyType in WANT do
		local want = if enemyType == "Zombie" then "EnemyZombieAttack" else "EnemyAttack"
		local function clip(clips: any, move: any, stamp: number): string
			local extra =
				{ enemyType = enemyType, attackStamp = stamp, attackWindup = 0.5, attackMove = move }
			local choice = selector.step(selector.newState(), clips, input(stamp + 0.5, extra))
			close(choice.time, clips[choice.clip].markers.Impact) -- the marker of the clip that plays
			return choice.clip
		end
		assert(clip(CLIPS, "bite", 5) == want, "unknown move")
		assert(clip(CLIPS, nil, 5) == want, "no move")
		assert(clip(CLIPS, 7, 5) == want, "no text")
		for _, move in MOVES do
			for index = 0, 3 do
				assert(clip(plain, move, 5 + index * 0.13) == want, "missing clip")
			end
		end
	end
end)

case("after the impact the clip runs at least at source speed; leaving it blends longer", function(selector)
	close(selector.attackTime(CLIPS.EnemySmashAttack, 51, 50, 0.8), 0.45 + 0.2)
	close(selector.attackTime(CLIPS.EnemySmashAttack, 50.4, 50, 0.225), 0.45 + 0.175 * 2)
	local state = selector.newState()
	local extra = { enemyType = "CaveTroll", attackStamp = 50, attackWindup = 0.5, attackMove = "sweep" }
	assert(selector.step(state, CLIPS, input(50.5, extra)).clip == "EnemySweepAttack", "unexpected choice")
	local choice = selector.step(state, CLIPS, input(51, extra))
	assert(choice.clip == "MovementIdle" and choice.changed, "unexpected choice")
	close(choice.blend, 0.1 / 0.3)
end)

return cases
