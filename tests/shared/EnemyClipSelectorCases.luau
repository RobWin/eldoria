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
}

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

return cases
