import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const spec = JSON.parse(read('assets/specs/enemy-skeleton-warrior-v1.json'));
const script = read('tools/gen/characters/enemy_skeleton_warrior.py');
const common = read('tools/gen/characters/enemy_common.py');
const orc = read('tools/gen/characters/enemy_orc_warrior.py');
const partsFile = JSON.parse(read('assets/characters/robelior-skeleton.parts.json'));
const presetsFile = JSON.parse(read('assets/characters/robelior-skeleton.presets.json'));
const orcParts = JSON.parse(read('assets/characters/robelior-enemies.parts.json'));
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];
const blobTable = (text, name) => {
  const m = text.match(new RegExp(name + ' = \\{([^}]*)\\}'));
  assert.ok(m, name);
  return Object.fromEntries([...m[1].matchAll(/"([^"]+)": "([0-9a-f]{40})"/g)].map(x => [x[1], x[2]]));
};
const partById = new Map(partsFile.parts.map(p => [p.id, p]));
const picked = pre => Object.values(pre.picks).flatMap(v => (Array.isArray(v) ? v : [v]));
const meshNames = new Set(spec.meshes.map(m => m.name));

test('blob table of enemy_common equals the one of the orc script and the spec', () => {
  const t = blobTable(common, 'EXPECTED_BLOBS');
  assert.ok(Object.keys(t).length >= 20);
  assert.deepEqual(t, blobTable(orc, 'EXPECTED_BLOBS'));
  assert.deepEqual(spec.base.blobHashes, Object.fromEntries(Object.entries(t).sort()));
  assert.equal(spec.base.sourceCommit, 'aceea9a9');
});

test('spec: no top-level race, consistent meshes, 15 R15 parts, no absolute paths', () => {
  assert.equal(spec.id, 'enemy-skeleton-warrior-v1');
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
  assert.ok(spec.triangles <= 10000, String(spec.triangles));
  for (const m of spec.meshes) assert.ok(m.triangles <= spec.maxTrianglesPerMesh);
  assert.equal(spec.triangleBudget.maxTotal, 10000);
  assert.equal(spec.triangleBudget.sheetTarget, 6000);
  assert.match(spec.triangleBudget.deviation, /6000/);
  assert.match(script, /MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = \d+, 10000/);
});

test('own proportions: scales table, head top 5.3-5.7, helmet top about 5.6, long legs, slim limbs', () => {
  const h = spec.heightRatio;
  assert.ok(h.headTopExact > 5.3 && h.headTopExact < 5.7, String(h.headTopExact));
  assert.ok(spec.helmetTopStuds > 5.45 && spec.helmetTopStuds < 5.85, String(spec.helmetTopStuds));
  assert.equal(h.scaleFactor, 1);
  assert.ok(h.legShare >= 0.43 && h.legShare <= 0.5, String(h.legShare));
  assert.ok(h.hipJointStuds > 2.4 && h.hipJointStuds < 2.9);
  // legs longer and limbs slimmer than the human fit (UpperLeg h 0.8, UpperArm w 0.94, LowerLeg h 0.74)
  assert.ok(h.scales.UpperLeg[1] > 1.0 && h.scales.LowerLeg[1] > 0.9);
  assert.ok(h.scales.UpperArm[0] < 0.7 && h.scales.UpperLeg[0] < 0.7 && h.scales.LowerLeg[0] < 0.7);
  assert.match(script, /SCALES = \{/);
  assert.match(script, /R\.Rig\(SCALES\)/);
  assert.doesNotMatch(script, /5\.327\)? *<|abs\(EC\.head_top\(rig\) - HUMAN_HEIGHT\)/);
});

test('hands empty; weapon and missing shield are noted', () => {
  assert.deepEqual(spec.weapons, []);
  assert.match(spec.weaponNote, /eldoria-weapon-toy-undead-grave-v2/);
  assert.match(spec.weaponNote, /shield/);
  const side = JSON.parse(read('assets/catalog/models/enemy-skeleton-warrior-v1.json'));
  assert.match(side.notes, /eldoria-weapon-toy-undead-grave-v2/);
  assert.deepEqual(side.realms, []);
  assert.ok(side.tags.includes('undead'));
  assert.equal(side.category, 'character-body');
  assert.equal(side.parts, 'assets/characters/robelior-skeleton.parts.json');
});

test('parts file: header, disjoint ids from the orc file, real meshes, bones are fixed', () => {
  assert.equal(partsFile.kit, 'robelior-enemies');
  assert.deepEqual(partsFile.owners, ['enemies']);
  const orcIds = new Set(orcParts.parts.map(p => p.id));
  const orcMeshes = new Set(orcParts.parts.flatMap(p => p.meshes));
  const owned = new Set();
  for (const p of partsFile.parts) {
    assert.ok(!orcIds.has(p.id), p.id);
    assert.equal(p.owner, 'enemies');
    for (const n of p.meshes) {
      assert.ok(!owned.has(n) && !orcMeshes.has(n), n);
      owned.add(n);
      assert.ok(n.endsWith('__fixed'), n);
      if (p.states.blender.blend) assert.ok(meshNames.has(n), `${p.id}: ${n}`);
    }
    assert.equal(p.states.uploaded.state, 'none');
    assert.equal(p.states.usable.state, 'none');
  }
  for (const n of meshNames) assert.ok(owned.has(n), n);
  for (const id of ['body.skel_bones', 'face.skel_skull', 'jaw.skel_jaw', 'eyes.skel_glow', 'helmet.skel_ridged', 'torso.skel_breastplate', 'shoulders.skel_layered', 'bracers.skel_vambrace', 'gloves.skel_gauntlet', 'belt.skel_buckle', 'accessory.skel_loincloth', 'cowl.skel_red', 'cape.skel_torn', 'legs.skel_greaves', 'boots.skel_boots']) assert.ok(partById.has(id), id);
});

test('presets: valid picks, tiers (Common Verfallen without helmet, Uncommon default), caps, builders, eyes off in Common and on above', () => {
  assert.equal(presetsFile.kit, 'robelior-enemies');
  assert.deepEqual(presetsFile.presets.map(p => p.id), ['skeleton_warrior_common', 'skeleton_warrior_uncommon', 'skeleton_warrior_rare', 'skeleton_warrior_legendary']);
  const orcPresets = new Set(JSON.parse(read('assets/characters/robelior-enemies.presets.json')).presets.map(p => p.id));
  for (const pre of presetsFile.presets) {
    assert.ok(!orcPresets.has(pre.id));
    assert.ok(['Common', 'Uncommon', 'Rare', 'Epic', 'Legendary'].includes(pre.tier));
    assert.ok(pre.maxTriangles <= 10000);
    const ids = picked(pre);
    assert.equal(new Set(ids).size, ids.length);
    for (const [slot, v] of Object.entries(pre.picks)) for (const id of (Array.isArray(v) ? v : [v])) assert.equal(partById.get(id)?.slot, slot, id);
    for (const id of ids) assert.match(script, new RegExp(`"${id.replace('.', '\\.')}": \\(`), `${id} has no builder`);
    assert.match(script, new RegExp(`TIERS\\["${pre.tier}"\\]|"${pre.tier}": `));
    const cov = new Set(ids.flatMap(id => partById.get(id).meshes).map(n => n.split('__')[2]));
    for (const p of R15) assert.ok(cov.has(p), `${pre.id}: ${p}`);
  }
  const by = Object.fromEntries(presetsFile.presets.map(p => [p.id, picked(p)]));
  assert.ok(!by.skeleton_warrior_common.includes('eyes.skel_glow'));
  assert.ok(!by.skeleton_warrior_common.includes('helmet.skel_ridged'));
  for (const id of ['uncommon', 'rare', 'legendary']) assert.ok(by['skeleton_warrior_' + id].includes('eyes.skel_glow') && by['skeleton_warrior_' + id].includes('helmet.skel_ridged'), id);
  assert.equal(presetsFile.presets.find(p => p.id === 'skeleton_warrior_uncommon').tier, 'Uncommon');
  assert.ok(by.skeleton_warrior_legendary.includes('helmet_trim.skel_crown'));
});

test('spec preset table matches the presets file; Uncommon (Verstaerkt) is the model', () => {
  assert.deepEqual(spec.presets.map(p => p.id), presetsFile.presets.map(p => p.id));
  for (const row of spec.presets) {
    const pre = presetsFile.presets.find(p => p.id === row.id);
    assert.ok(row.triangles <= row.maxTriangles && row.maxTriangles === pre.maxTriangles);
    assert.deepEqual([...row.parts].sort(), picked(pre).sort());
    assert.equal(row.meshCount, picked(pre).flatMap(id => partById.get(id).meshes).length);
  }
  const c = spec.presets.find(p => p.id === 'skeleton_warrior_uncommon');
  assert.equal(c.triangles, spec.triangles);
  assert.equal(spec.preset, 'skeleton_warrior_uncommon');
  assert.match(script, /DEFAULT_PRESET = "skeleton_warrior_uncommon"/);
  for (const row of spec.presets) assert.ok(row.triangles <= 10000, row.id);
  assert.doesNotMatch(JSON.stringify(partsFile), /human R15|Human R15|5\.327/);
  assert.doesNotMatch(spec.description, /human R15 proportions|dark eye sockets/);
});
