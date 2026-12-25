--!strict
-- Spell visuals of the mage staff (client presentation only): charge, projectile, impact and aura. No damage, hit
-- detection, mana, cooldown, remote or input binding lives here; nothing calls this module yet (docs/FX-KIT.md).
-- This is the public face (API unchanged): the effects themselves are built by SpellFxStaff (layered rigs, data in
-- SpellStaffDefs); the registry, the folder "EldoriaSpellFxLocal", the one Heartbeat connection (alive only while an effect
-- is active), budgets and cleanup are in SpellFxCore (shared with SpellFxSpells). This module owns no connection and creates
-- no instance itself; nothing runs on require. Effects expire on their own, are budgeted per kind (oldest evicted; an
-- evicted bolt keeps its timing, and its flight direction, so onArrive and the impact still happen), are skipped beyond the
-- camera cull distance and honour GuiService.ReducedMotionEnabled.
--
--   SpellFx.playCharge(source, element?)                      -> Handle   motes gather at the staff tip
--   SpellFx.playProjectile(from, to, element?, onArrive?)     -> Handle   bolt with a two-layer Trail, then an impact
--   SpellFx.playImpact(position, element?)                    -> Handle   one-shot burst, flash and light
--   SpellFx.playAura(center, radius?, element?)               -> Handle   ground ring and rising motes
--   SpellFx.stopAll()                                         immediate cleanup of these four kinds
--   SpellFx.tipPosition(tool)                                 -> Vector3? SpellTip attachment, else -Z face of Blade, else Handle
-- source: a Tool (tip re-resolved every frame; the effect stops when the tool is destroyed or is no longer under a
-- Model in the workspace), a CFrame or a Vector3. center: Vector3, CFrame or BasePart (followed, bottom of the part).
-- onArrive runs once when the bolt reaches its (range-limited) end point; it does not run after stop() or stopAll().
-- Handle.stop() lets particles and the trail die out (the instances are gone after the entry's fade at most).

local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local Staff = require(script.Parent:WaitForChild("SpellFxStaff"))

export type Handle = Core.Handle

local SpellFx = {}

function SpellFx.tipPosition(tool: any): Vector3?
	return Core.tipPosition(tool)
end

function SpellFx.playCharge(source: any, element: any?): Handle
	return Staff.charge(source, element)
end

-- Direction-neutral: the spray of the impact goes up. (The projectile calls the rig with its flight direction.)
function SpellFx.playImpact(position: any, element: any?): Handle
	return Staff.impact(position, element, nil)
end

function SpellFx.playProjectile(from: any, to: any, element: any?, onArrive: (() -> ())?): Handle
	return Staff.projectile(from, to, element, onArrive)
end

function SpellFx.playAura(center: any, radius: any?, element: any?): Handle
	return Staff.aura(center, radius, element)
end

-- Immediate cleanup: every instance of these four kinds is gone when this returns; when nothing else is active the
-- folder and the frame connection are gone too.
function SpellFx.stopAll()
	Core.stopAll("legacy")
end

return SpellFx
