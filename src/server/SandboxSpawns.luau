--!strict
-- The authored Greenvale enemy spawns of the sandbox places as plain data: { kind, x, z } in the order EldoriaServer
-- builds its spawnDefs (the spawn index is the position in this list, so the order must not change). `kind` is the name of
-- the enemy config local in EldoriaServer (GOBLIN, WOLF, ...). WorldCamps reads the same list for its exclusions.
-- Realm places do not use it. Coordinates are Greenvale studs.

export type Entry = { kind: string, x: number, z: number }

local list: { Entry } = {}

local function add(kind: string, x: number, z: number)
	table.insert(list, { kind = kind, x = x, z = z })
end

-- Goblin Camp (419, 325): goblins and their kobold cousins
for _, offset in ipairs({ { 0, 0, 0 }, { 10, 0, 6 }, { -8, 0, 10 }, { 5, 0, -9 } }) do
	add("GOBLIN", 420 + offset[1], 338 + offset[3])
end
for _, pos in ipairs({ { 400, 345 }, { 435, 315 } }) do
	add("KOBOLD", pos[1], pos[2])
end
-- Greenvale meadows: wolf packs and wild boars
for _, pos in ipairs({ { 80, 280 }, { 140, 320 }, { 40, 340 }, { -60, 250 }, { 180, 260 } }) do
	add("WOLF", pos[1], pos[2])
end
for _, pos in ipairs({ { 110, 300 }, { 160, 280 }, { 60, 360 } }) do
	add("WILDBOAR", pos[1], pos[2])
end
-- Old Watchtower (348, -258): bandits nest in the ruins, rats scavenge below
for _, pos in ipairs({ { 330, -230 }, { 370, -270 }, { 310, -290 } }) do
	add("BANDIT", pos[1], pos[2])
end
for _, pos in ipairs({ { 340, -240 }, { 362, -248 } }) do
	add("GIANTRAT", pos[1], pos[2])
end
-- Moon Temple ruins (-150, -750): undead and constructs guard the hollow
for _, pos in ipairs({ { -140, -730 }, { -170, -770 }, { -120, -760 } }) do
	add("SKELETON", pos[1], pos[2])
end
for _, pos in ipairs({ { -180, -780 }, { -110, -740 } }) do
	add("STONECREATURE", pos[1], pos[2])
end
for _, pos in ipairs({ { -100, -700 }, { -160, -720 } }) do
	add("CAVESPIDER", pos[1], pos[2])
end
for _, pos in ipairs({ { -190, -800 }, { -130, -790 } }) do
	add("FIREIMP", pos[1], pos[2])
end
for _, pos in ipairs({ { -60, -870 }, { -20, -890 } }) do
	add("YOUNGWYVERN", pos[1], pos[2])
end
-- Forest Guardians protect the Silverwood depths
for _, pos in ipairs({ { -120, -720 }, { 140, -700 }, { -40, -860 }, { 260, -820 } }) do
	add("FORESTGUARDIAN", pos[1], pos[2])
end
-- Glowcap Walkers bloom in the deep forest
for _, pos in ipairs({ { -100, -690 }, { 150, -680 } }) do
	add("MUSHROOMCREATURE", pos[1], pos[2])
end
-- Gentle slimes near HomeBase for early adventurers
for _, pos in ipairs({ { 60, 100 }, { 100, -40 }, { 40, 120 } }) do
	add("SLIME", pos[1], pos[2])
end
-- Figure peoples, apart from the landmarks above (positions not yet walked in Studio)
for _, entry in ipairs({
	{ "ORCRAIDER", 280, -230 },
	{ "ORCRAIDER", 292, -214 },
	{ "DWARFOUTLAW", 230, 70 },
	{ "DWARFOUTLAW", 244, 84 },
	{ "ELFROGUE", -90, -660 },
	{ "ELFROGUE", -74, -672 },
}) do
	add(entry[1] :: string, entry[2] :: number, entry[3] :: number)
end

return table.freeze({ list = list })
