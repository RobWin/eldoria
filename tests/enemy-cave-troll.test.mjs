import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const spec = JSON.parse(read('assets/specs/enemy-cave-troll-v1.json'));
const script = read('tools/gen/characters/enemy_cave_troll.py');
const common = read('tools/gen/characters/enemy_common.py');
const partsFile = JSON.parse(read('assets/characters/robelior-cave-troll.parts.json'));
const presetsFile = JSON.parse(read('assets/characters/robelior-cave-troll.presets.json'));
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
  assert.equal(spec.id, 'enemy-cave-troll-v1');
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
  assert.match(spec.status, /no rig, no animation/);
});

test('triangle caps and the recorded deviation from the sheet', () => {
  assert.ok(spec.triangles <= spec.triangleBudget.maxTotal, String(spec.triangles));
  for (const m of spec.meshes) assert.ok(m.triangles <= spec.maxTrianglesPerMesh && m.triangles <= 19000);
  assert.equal(spec.triangleBudget.sheetTarget, 6000);
  assert.match(spec.triangleBudget.deviation, /6000/);
  assert.match(script, /MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = \d+, \d+/);
});

test('own proportions: about 11 studs, hunched heavy brute, broad, long arms, short legs', () => {
  const h = spec.heightRatio;
  assert.ok(spec.topStuds > 10.5 && spec.topStuds < 11.5, String(spec.topStuds));
  assert.ok(h.headTopExact > 9.2 && h.headTopExact < 9.9);
  assert.ok(spec.topStuds > 1.9 * spec.humanHeightStuds);
  assert.equal(h.scaleFactor, 1);
  assert.ok(h.legShare >= 0.29 && h.legShare <= 0.38, String(h.legShare));
  assert.ok(spec.figureExtentStuds[0] >= 8 && spec.figureExtentStuds[0] <= 10.5, String(spec.figureExtentStuds));
  assert.ok(spec.figureExtentStuds[2] >= 5 && spec.figureExtentStuds[2] <= 7.5, String(spec.figureExtentStuds));
  assert.ok(h.scales.UpperTorso[0] > 2 && h.scales.UpperArm[0] > 1.5 && h.scales.UpperArm[1] > 2.5 && h.scales.UpperLeg[0] > 1.5);
  assert.ok(h.scales.UpperArm[1] + h.scales.LowerArm[1] > h.scales.UpperLeg[1] + h.scales.LowerLeg[1] + 2, 'arms are long');
  assert.match(script, /SCALES = \{/);
  assert.match(script, /R\.Rig\(SCALES\)/);
});

test('hands empty; weapon noted; static (rig and animation later) in spec and sidecar; sidecar has no realms', () => {
  assert.deepEqual(spec.weapons, []);
  assert.match(spec.weaponNote, /fists/);
  const side = JSON.parse(read('assets/catalog/models/enemy-cave-troll-v1.json'));
  assert.match(side.notes, /club or hammer/);
  assert.match(side.notes, /NO rig/);
  assert.deepEqual(side.realms, []);
  assert.ok(side.tags.includes('troll'));
  assert.equal(side.category, 'character-body');
  assert.equal(side.parts, 'assets/characters/robelior-cave-troll.parts.json');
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
  for (const id of ['body.troll_hunched', 'face.troll_brute', 'tusks.troll_ivory', 'eyes.troll_glow', 'hair.troll_mane', 'beard.troll_goatee', 'spots.troll_blotches', 'necklace.troll_fangs',
    'torso.troll_bandolier', 'shoulders.troll_spiked', 'bracers.troll_wrist', 'belt.troll_skull', 'accessory.troll_loincloth']) assert.ok(partById.has(id), id);
});

test('preset: one base preset, valid picks, builders, R15 coverage, spec rows match', () => {
  assert.equal(presetsFile.kit, 'robelior-enemies');
  const otherPresets = new Set(['robelior-enemies', 'robelior-skeleton'].flatMap(n => JSON.parse(read(`assets/characters/${n}.presets.json`)).presets.map(p => p.id)));
  assert.equal(presetsFile.presets.length, 1);
  const pre = presetsFile.presets[0];
  assert.ok(!otherPresets.has(pre.id));
  assert.equal(pre.tier, 'Common');
  assert.equal(pre.race, 'troll');
  assert.match(script, /DEFAULT_PRESET = "cave_troll_common"/);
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
