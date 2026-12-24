import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {compose, load, signature, stats} from '../tools/human-compose.mjs';

const data = load();
const GOLDEN = ['a3d2b2486d0f747b','b6f657df97da94bd','13e125311f25da6b'];
const hash = seed => createHash('sha256').update(JSON.stringify(compose(seed, data))).digest('hex').slice(0, 16);

test('same seed gives the same person, golden seeds', () => {
  assert.deepEqual([1, 7, 42].map(hash), GOLDEN);
  assert.equal(hash(7), hash(7));
});

test('1000 seeds: every piece exists for its family, rules and triangle limit hold', () => {
  const meshes = new Set(data.spec.meshes.map(m => m.name));
  const roles = new Set();
  for (let seed = 1; seed <= 1000; seed++) {
    const p = compose(seed, data);
    roles.add(p.role);
    const fitted = new Set([...Object.values(data.spec.fits[p.family]), ...Object.values(data.spec.headFits[p.headKind])]);
    for (const name of [...p.swaps, ...p.addons]) {
      assert.ok(Number.isFinite(data.spec.triangles[name]), `seed ${seed}: unknown mesh ${name}`);
      if (name.startsWith('Bandit_')) assert.ok(fitted.has(name), `seed ${seed}: ${name} does not fit ${p.family}/${p.headKind}`);
      if (name.startsWith('People_')) assert.ok(meshes.has(name), `seed ${seed}: ${name} not in the people spec`);
      // Injury heads and limbs are meshes of the male body only.
      if (name.startsWith('Human_Head_')) assert.equal(p.headKind, 'man', `seed ${seed}: ${name}`);
      if (/^Human_.*(Peg|Stump|Hook)/.test(name)) assert.ok(['male', 'fat'].includes(p.family), `seed ${seed}: ${name}`);
      if (name.startsWith('People_Beard_')) assert.ok(['man', 'heavy-man'].includes(p.headKind), `seed ${seed}: beard`);
    }
    assert.equal(new Set(p.addons).size, p.addons.length, `seed ${seed}: piece twice`);
    assert.ok(p.triangles <= 24000, `seed ${seed}: ${p.triangles} triangles`);
    if (p.slots.hat === 'hood') assert.equal(p.slots.hair, 'none');
    if (['floppy', 'headscarf'].includes(p.slots.hat)) {
      assert.match(p.slots.hair, /^under-/, `seed ${seed}: bald under ${p.slots.hat}`);
      assert.ok(p.addons.includes(`People_Hair_${p.slots.hair}`), `seed ${seed}: under-hat piece missing`);
    } else assert.doesNotMatch(p.slots.hair, /^under-/);
    if (p.slots.mask !== 'none') assert.equal(p.slots.beard, 'none');
    for (const mesh of Object.keys(p.dye)) assert.ok(p.addons.includes(mesh), `seed ${seed}: dye of ${mesh}`);
  }
  assert.deepEqual([...roles].sort(), Object.keys(data.manifest.roles).sort());
});

test('hidden slots do not count as variety, and people rarely repeat', () => {
  const p = compose(1, data);
  const masked = {...p, slots: {...p.slots, mask: 'face-mask', face: 'plain'}};
  const covered = {...masked, slots: {...masked.slots, face: 'broken-nose'}};
  assert.equal(signature(covered).full, signature(masked).full);
  const s = stats(1000, data);
  assert.ok(s.repeatRate < 0.02, `repeat rate ${s.repeatRate}`);
  assert.ok(s.geometryRepeatRate < 0.05, `geometry repeat rate ${s.geometryRepeatRate}`);
});
