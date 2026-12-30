import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

// assets/modular/<asset id>.json is written by tools/gen/build_traced_modular.py: the split of the traced toy swords into
// Blade, Guard, Grip, Pommel and Glow parts (base build, plus the 15 rarity x wear variants of longsword and elf leaf blade).
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = (...p) => JSON.parse(fs.readFileSync(path.join(ROOT, ...p), 'utf8'));
const SWORDS = ['dwarf-broadsword', 'dwarf-shortsword', 'elf-leafblade', 'elf-shortsword', 'goblin-rusty', 'goblin-scrap',
  'human-arming', 'human-bastard', 'longsword', 'orc-slab', 'undead-grave'].map(n => `eldoria-weapon-toy-${n}-v2`);
const TOL = 1e-5;
const near = (a, b, msg) => assert.ok(a.length === b.length && a.every((x, i) => Math.abs(x - b[i]) <= TOL), `${msg}: ${a} vs ${b}`);

test('all 11 traced toy swords have a modular manifest', () => {
  for (const id of SWORDS) assert.ok(fs.existsSync(path.join(ROOT, 'assets', 'modular', `${id}.json`)), id);
});

for (const id of SWORDS) {
  const file = path.join(ROOT, 'assets', 'modular', `${id}.json`);
  if (!fs.existsSync(file)) continue;
  const m = read('assets', 'modular', `${id}.json`);
  const spec = read('assets', 'specs', `${id}.json`);
  const vpath = path.join(ROOT, 'assets', 'variants', `${id}.json`);
  const vm = fs.existsSync(vpath) ? read('assets', 'variants', `${id}.json`) : null;
  const builds = [m.base, ...(m.variants || [])];

  test(`${id}: hashes agree with the spec and the variant manifest`, () => {
    assert.equal(m.asset, id);
    assert.equal(m.base.meshSha256, spec.meshSha256);
    assert.equal(m.base.triangles, spec.triangles);
    if (vm) {
      assert.equal(m.variants.length, 15);
      for (const v of m.variants) {
        const w = vm.variants.find(x => x.rarity === v.rarity && x.wear === v.wear);
        assert.equal(v.meshSha256, w.meshSha256, `${v.build}`);
        assert.equal(v.triangles, w.triangles, `${v.build}`);
      }
    } else assert.equal(m.variants, undefined);
  });

  test(`${id}: part triangles sum to the whole and part boxes union to the whole box`, () => {
    for (const b of builds) {
      const sum = Object.values(b.parts).reduce((a, p) => a + p.triangles, 0);
      assert.equal(sum, b.triangles, `${b.build} triangle sum`);
      for (const n of ['Blade', 'Guard', 'Grip', 'Pommel']) assert.ok(b.parts[n] && b.parts[n].triangles > 0, `${b.build} ${n}`);
      const ps = Object.values(b.parts);
      const lo = [0, 1, 2].map(i => Math.min(...ps.map(p => p.rawBboxMinCm[i])));
      const hi = [0, 1, 2].map(i => Math.max(...ps.map(p => p.rawBboxMaxCm[i])));
      near(lo, b.whole.rawBboxMinCm, `${b.build} union min`);
      near(hi, b.whole.rawBboxMaxCm, `${b.build} union max`);
      for (const p of ps) {  // offset = part centre minus whole centre
        const c = [0, 1, 2].map(i => (p.rawBboxMinCm[i] + p.rawBboxMaxCm[i]) / 2 - b.whole.centreCm[i]);
        assert.ok(c.every((x, i) => Math.abs(x - p.offsetFromWholeCentreCm[i]) <= 1e-3), `${b.build} offset`);
      }
    }
  });

  test(`${id}: Glow part only for Rare/Epic/Legendary and equal to the rune triangles`, () => {
    for (const b of builds) {
      const glow = b.parts.Glow ? b.parts.Glow.triangles : 0;
      const w = vm && b.variants === undefined && b.rarity ? vm.variants.find(x => x.rarity === b.rarity && x.wear === b.wear) : null;
      if (b.rarity && ['Rare', 'Epic', 'Legendary'].includes(b.rarity)) assert.equal(glow, w.glow.runeTriangles, b.build);
      else assert.equal(glow, 0, `${b.build} has no Glow part`);
      if (b.parts.Glow) assert.equal(b.parts.Glow.openBoundaryEdges, 0, `${b.build} glow prisms are closed`);
    }
  });

  test(`${id}: anchors identical in all builds, gate passed`, () => {
    assert.equal(m.anchorsIdenticalAcrossBuilds, true);
    assert.equal(m.reassemblyGateOk, true);
    assert.equal(m.buildsChecked, builds.length);
    for (const b of builds) {
      assert.deepEqual(b.anchors, m.anchors, b.build);
      assert.equal(b.reassemblyGate.ok, true, `${b.build}: ${b.reassemblyGate.errors}`);
      assert.ok(b.reassemblyGate.worstPositionCm <= b.reassemblyGate.positionToleranceCm);
      assert.ok(b.reassemblyGate.worstColourDeviation <= b.reassemblyGate.colourTolerance);
      assert.equal(b.reassemblyGate.trianglesCompared, b.triangles);
    }
    for (const a of Object.values(m.anchors)) assert.equal(a.blenderM[0] === 0 && a.blenderM[2] === 0, true, 'anchor on the grip axis');
  });
}

for (const id of ['eldoria-weapon-toy-longsword-v2', 'eldoria-weapon-toy-elf-leafblade-v2']) {
  test(`${id}: unique part counts are recorded`, () => {
    const u = read('assets', 'modular', `${id}.json`).uniqueParts;
    assert.equal(u.variantBuilds, 15);
    assert.equal(u.wholeMeshes, 15);
    for (const k of ['colourAndGeometry', 'geometryOnly']) {
      const t = Object.values(u[k].perPart).reduce((a, b) => a + b, 0);
      assert.equal(u[k].total, t);
      assert.ok(u[k].perPart.Glow <= 9);
    }
    assert.ok(u.geometryOnly.total <= u.colourAndGeometry.total);
  });
}
