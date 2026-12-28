import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const spec = JSON.parse(read('assets/specs/enemy-minotaur-v1.json'));
const script = read('tools/gen/characters/enemy_minotaur.py');
const common = read('tools/gen/characters/enemy_common.py');
const partsFile = JSON.parse(read('assets/characters/robelior-minotaur.parts.json'));
const presetsFile = JSON.parse(read('assets/characters/robelior-minotaur.presets.json'));
const otherParts = ['robelior-enemies', 'robelior-skeleton'].map(n => JSON.parse(read(`assets/characters/${n}.parts.json`)));
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];
const blobTable = (text, name) => {
  const m = text.match(new RegExp(name + ' = \\{([^}]*)\\}'));
  assert.ok(m, name);
  return Object.fromEntries([...m[1].matchAll(/"([^"]+)": "([0-9a-f]{40})"/g)].map(x => [x[1], x[2]]));
};
const partById = new Map(partsFile.parts.map(p => [p.id, p]));
const picked = pre => Object.values(pre.picks).flatMap(v => (Array.isArray(v) ? v : [v]));
const meshNames = new Set(spec.meshes.map(m => m.name));

test('blob table of the spec equals the one of enemy_common', () => {
  const t = blobTable(common, 'EXPECTED_BLOBS');
  assert.deepEqual(spec.base.blobHashes, Object.fromEntries(Object.entries(t).sort()));
  assert.equal(spec.base.sourceCommit, 'aceea9a9');
});

test('spec: no top-level race, consistent meshes, 15 R15 parts, no absolute paths', () => {
  assert.equal(spec.id, 'enemy-minotaur-v1');
  assert.equal(spec.category, 'character-body');
  assert.ok(!('race' in spec));
  assert.equal(spec.forwardAxisBlender, '-Y');
  assert.equal(spec.meshCount, spec.meshes.length);
  assert.equal(spec.triangles, spec.meshes.reduce((a, m) => a + m.triangles, 0));
  assert.ok(fs.existsSync(path.join(root, spec.source)));
  for (const m of spec.meshes) assert.ok(m.name.length <= 63 && m.name.split('__').length === 4, m.name);
  assert.deepEqual([...spec.r15Parts].sort(), [...R15].sort());
  const covered = new Set(spec.meshes.map(m => m.r15Part));
  for (const p of R15) assert.ok(covered.has(p), p);
  assert.doesNotMatch(JSON.stringify(spec), /[A-Za-z]:[\\/]|\\\\|\/Users\/|\/home\//);
});

test('triangle caps and the recorded deviation from the sheet', () => {
  assert.ok(spec.triangles <= spec.triangleBudget.maxTotal, String(spec.triangles));
  for (const m of spec.meshes) assert.ok(m.triangles <= spec.maxTrianglesPerMesh && m.triangles <= 19000);
  assert.equal(spec.triangleBudget.sheetTarget, 12000);
  assert.ok(spec.triangleBudget.maxTotal <= 17000 && spec.maxTrianglesPerMesh <= 19000);
  assert.match(spec.triangleBudget.deviation, /12000/);
  assert.match(script, /MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = \d+, \d+/);
});

test('own proportions: much bigger than a player, horns, broad shoulders, heavy build', () => {
  const h = spec.heightRatio;
  assert.ok(spec.hornTopStuds > 10.8 && spec.hornTopStuds < 11.5, String(spec.hornTopStuds));
  assert.ok(h.headTopExact > 9.2 && h.headTopExact < 9.9);
  assert.ok(spec.hornTopStuds > 1.9 * spec.humanHeightStuds);
  assert.ok(spec.heightRatio.hipJointStuds / spec.hornTopStuds <= 0.4 && spec.heightRatio.scales.UpperLeg[1] >= 2 && spec.heightRatio.scales.Foot[2] >= 2.6, 'long heavy legs and big boots');
  assert.equal(h.scaleFactor, 1);
  assert.ok(h.legShare >= 0.3 && h.legShare <= 0.4, String(h.legShare));
  assert.ok(spec.figureExtentStuds[0] >= 8, String(spec.figureExtentStuds));
  assert.ok(h.scales.UpperTorso[0] > 2 && h.scales.UpperArm[0] > 1.5 && h.scales.UpperLeg[0] > 1.5);
  assert.match(script, /SCALES = \{/);
  assert.match(script, /R\.Rig\(SCALES\)/);
});

test('hands empty; the sheet weapon is noted in spec and sidecar; sidecar has no realms', () => {
  assert.deepEqual(spec.weapons, []);
  assert.match(spec.weaponNote, /battle axe/);
  const side = JSON.parse(read('assets/catalog/models/enemy-minotaur-v1.json'));
  assert.match(side.notes, /battle axe/);
  assert.match(side.notes, /Known gaps/);
  assert.doesNotMatch(side.notes, /mushroom|rounded caps rather than angular/);
  assert.deepEqual(side.realms, []);
  assert.ok(side.tags.includes('minotaur'));
  assert.equal(side.category, 'character-body');
  assert.equal(side.parts, 'assets/characters/robelior-minotaur.parts.json');
});

test('parts file: header, ids and meshes disjoint from the other enemy kits, all meshes fixed', () => {
  assert.equal(partsFile.kit, 'robelior-enemies');
  assert.deepEqual(partsFile.owners, ['enemies']);
  const otherIds = new Set(otherParts.flatMap(f => f.parts.map(p => p.id)));
  const otherMeshes = new Set(otherParts.flatMap(f => f.parts.flatMap(p => p.meshes)));
  const owned = new Set();
  for (const p of partsFile.parts) {
    assert.ok(!otherIds.has(p.id), p.id);
    assert.equal(p.owner, 'enemies');
    for (const n of p.meshes) {
      assert.ok(!owned.has(n) && !otherMeshes.has(n), n);
      owned.add(n);
      assert.ok(n.endsWith('__fixed'), n);
      if (p.states.blender.blend) assert.ok(meshNames.has(n), `${p.id}: ${n}`);
    }
    assert.equal(p.states.uploaded.state, 'none');
    assert.equal(p.states.usable.state, 'none');
  }
  for (const n of meshNames) assert.ok(owned.has(n), n);
  for (const id of ['body.mino_muscle', 'face.mino_bull', 'horns.mino_curved', 'eyes.mino_glow', 'ring.mino_gold', 'fur.mino_shaggy', 'shoulders.mino_layered', 'torso.mino_harness',
    'bracers.mino_vambrace', 'gloves.mino_wraps', 'belt.mino_skull', 'accessory.mino_kilt', 'legs.mino_greaves', 'boots.mino_hooves']) assert.ok(partById.has(id), id);
});

test('preset: valid picks, builders, R15 coverage, spec rows match, default preset', () => {
  assert.equal(presetsFile.kit, 'robelior-enemies');
  const otherPresets = new Set(['robelior-enemies', 'robelior-skeleton'].flatMap(n => JSON.parse(read(`assets/characters/${n}.presets.json`)).presets.map(p => p.id)));
  assert.equal(presetsFile.presets.length, 1);
  const pre = presetsFile.presets[0];
  assert.ok(!otherPresets.has(pre.id));
  assert.equal(pre.tier, 'Uncommon');
  assert.equal(pre.race, 'minotaur');
  assert.match(script, /DEFAULT_PRESET = "minotaur_brute_uncommon"/);
  assert.equal(spec.preset, pre.id);
  const ids = picked(pre);
  assert.equal(new Set(ids).size, ids.length);
  for (const [slot, v] of Object.entries(pre.picks)) for (const id of (Array.isArray(v) ? v : [v])) assert.equal(partById.get(id)?.slot, slot, id);
  for (const id of ids) assert.match(script, new RegExp(`"${id.replace('.', '\\.')}": \\(`), `${id} has no builder`);
  const cov = new Set(ids.flatMap(id => partById.get(id).meshes).map(n => n.split('__')[2]));
  for (const p of R15) assert.ok(cov.has(p), p);
  const row = spec.presets[0];
  assert.equal(row.id, pre.id);
  assert.equal(row.triangles, spec.triangles);
  assert.ok(row.triangles <= pre.maxTriangles);
  assert.deepEqual([...row.parts].sort(), ids.sort());
  assert.equal(row.meshCount, ids.flatMap(id => partById.get(id).meshes).length);
});
