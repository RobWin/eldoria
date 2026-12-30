#!/bin/sh
# Preview all converted clips: dump through lune (real PoseSample maths), then render sheets with Blender.
# Usage: tools/anim/preview_all.sh OUTDIR   (run from the repo root; needs mise and lune)
set -e
OUT="$1"
mkdir -p .cache/anim/dump
for pair in harvest.chop:HarvestChop harvest.mine:HarvestMine harvest.gather:HarvestGather \
  movement.idle:MovementIdle movement.walk:MovementWalk movement.jog:MovementJog movement.sprint:MovementSprint \
  movement.jumpStart:MovementJumpStart movement.fall:MovementFall movement.land:MovementLand \
  combat.chop:CombatChop combat.sliceDiagonal:CombatSliceDiagonal \
  combat.sliceHorizontal:CombatSliceHorizontal \
  combat.swordRight:CombatSwordRight combat.swordLeft:CombatSwordLeft \
  combat.swordOverhead:CombatSwordOverhead combo.sword:ComboSword \
  enemy.zombieIdle:EnemyZombieIdle enemy.zombieWalk:EnemyZombieWalk enemy.zombieAttack:EnemyZombieAttack \
  enemy.attack:EnemyAttack enemy.jabAttack:EnemyJabAttack enemy.crossAttack:EnemyCrossAttack enemy.slashAttack:EnemySlashAttack \
  enemy.hookAttack:EnemyHookAttack enemy.backhandAttack:EnemyBackhandAttack enemy.overheadAttack:EnemyOverheadAttack \
  enemy.smashAttack:EnemySmashAttack enemy.sweepAttack:EnemySweepAttack enemy.bowAttack:EnemyBowAttack \
  enemy.spellAttack:EnemySpellAttack enemy.hit:EnemyHit; do
  id="${pair%%:*}"; mod="${pair##*:}"
  lune run tools/anim/dump_clip.luau "src/shared/Eldoria/AnimationClips/$mod.luau" > ".cache/anim/dump/$mod.json"
  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/anim/preview.py -- "$OUT" "$id" ".cache/anim/dump/$mod.json" $2 > /dev/null
done
