// Toy enemies (goblin, kobold, zombie, skeleton archer, bandit, orc shaman, shadow cultist, necromancer): data files, specs, sidecars. Runs plain Node, no Blender.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const json = rel => JSON.parse(read(rel));
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];
const common = read('tools/gen/characters/enemy_common.py');
const toy = read('tools/gen/characters/enemy_toy_common.py');
const blobs = Object.fromEntries([...common.match(/EXPECTED_BLOBS = \{([^}]*)\}/)[1].matchAll(/"([^"]+)": "([0-9a-f]{40})"/g)].map(x => [x[1], x[2]]));
const picked = pre => Object.values(pre.picks);
const otherParts = ['enemies', 'skeleton', 'minotaur', 'cave-troll'].flatMap(k => json(`assets/characters/robelior-${k}.parts.json`).parts);

const FAMILIES = [
  {slug: 'goblin', script: 'enemy_goblin', top: 5.0, cap: 16000, uploaded: '2026-12-30'},
  {slug: 'kobold', script: 'enemy_kobold', top: 5.0, cap: 19000, uploaded: '2026-12-30'},
  {slug: 'zombie', script: 'enemy_zombie', top: 5.3, cap: 16000, uploaded: '2026-12-30'},
  {slug: 'skeleton-archer', script: 'enemy_skeleton_archer', top: 5.3, cap: 19000, uploaded: '2026-12-30'},
  {slug: 'bandit', script: 'enemy_bandit', top: 5.3, cap: 19000},
  {slug: 'orc-shaman', script: 'enemy_orc_shaman', top: 5.3, cap: 24000},
  {slug: 'shadow-cultist', script: 'enemy_shadow_cultist', top: 5.3, cap: 21000},
  {slug: 'necromancer', script: 'enemy_necromancer', top: 5.3, cap: 22000},
];

test('shared toy module: rig fitted to the target, asserted on rig and head mesh, no tinted mesh kinds', () => {
  assert.match(toy, /R\.Rig\(/);
  assert.match(toy, /abs\(EC\.head_top\(rig\) - target\)/);
  assert.match(toy, /abs\(top - target\)/);
  assert.doesNotMatch(toy, /"skin", \[|"hair", \[|R\.body\(/);
});

test('mesh and part ids are unique across all enemy kits', () => {
  const all = [...otherParts, ...FAMILIES.flatMap(f => json(`assets/characters/robelior-${f.slug}.parts.json`).parts)];
  for (const list of [all.map(p => p.id), all.flatMap(p => p.meshes)]) assert.equal(new Set(list).size, list.length);
});

for (const {slug, script: name, top, cap = 16000, uploaded = '2026-12-29'} of FAMILIES) {
  const id = `enemy-${slug}-v1`;
  const race = slug.replace('-', '_');
  const spec = json(`assets/specs/${id}.json`);
  const script = read(`tools/gen/characters/${name}.py`);
  const parts = json(`assets/characters/robelior-${slug}.parts.json`);
  const presets = json(`assets/characters/robelior-${slug}.presets.json`);
  const byId = new Map(parts.parts.map(p => [p.id, p]));
  const meshNames = new Set(spec.meshes.map(m => m.name));

  test(`${slug}: spec is consistent, 15 R15 parts, pinned base, no absolute paths`, () => {
    assert.equal(spec.id, id);
    assert.equal(spec.category, 'character-body');
    assert.equal(spec.forwardAxisBlender, '-Y');
    assert.deepEqual(spec.base.blobHashes, Object.fromEntries(Object.entries(blobs).sort()));
    assert.equal(spec.sharedHead.sourceCommit, 'f27af97b');
    assert.equal(Object.keys(spec.sharedHead.blobHashes).length, 2);
    assert.equal(spec.meshCount, spec.meshes.length);
    assert.equal(spec.triangles, spec.meshes.reduce((a, m) => a + m.triangles, 0));
    assert.ok(fs.existsSync(path.join(root, spec.source)));
    for (const m of spec.meshes) assert.ok(m.name.length <= 63 && m.name.split('__').length === 4 && m.kind === 'fixed', m.name);
    assert.deepEqual([...spec.r15Parts].sort(), [...R15].sort());
    for (const p of R15) assert.ok(spec.meshes.some(m => m.r15Part === p), p);
    assert.doesNotMatch(JSON.stringify(spec), /[A-Za-z]:[\\/]|\\\\|\/Users\/|\/home\//);
  });

  test(`${slug}: head top ${top} studs (rig and head mesh), gear tops reported, triangle caps`, () => {
    assert.equal(spec.targetHeadTopStuds, top);
    assert.equal(spec.heightStuds, top);
    assert.ok(Math.abs(spec.headMeshTopStuds - top) < 0.01, String(spec.headMeshTopStuds));
    assert.match(script, new RegExp(`TARGET_TOP = ${top.toFixed(1)}\\b`));
    assert.ok(spec.figureHeightStuds >= top - 0.01 && spec.figureHeightStuds < top + 0.6);
    assert.equal(spec.maxTriangles, cap);
    assert.equal(spec.triangleBudget.maxTotal, cap);
    assert.ok(spec.triangles <= cap);
    for (const row of spec.presets) assert.ok(row.triangles <= cap && row.maxTriangles === cap, row.id);
    assert.equal(parts.maxTriangles, cap);
    for (const pre of presets.presets) assert.equal(pre.maxTriangles, cap, pre.id);
    for (const m of spec.meshes) assert.ok(m.triangles <= 8000, m.name);
  });

  test(`${slug}: hands empty and the weapon note is honest`, () => {
    assert.deepEqual(spec.weapons, []);
    assert.ok(!spec.meshes.some(m => m.r15Part.endsWith('Hand') && m.slot !== 'body'), 'only body meshes on the hands');
    if (slug === 'zombie') assert.match(spec.weaponNote, /the game attaches none \(no entry for template Zombie in src\/server\/EnemyWeapons\.luau\)/);
    else assert.match(spec.weaponNote, /at runtime \(src\/server\/EnemyWeapons\.luau/);
    assert.ok(script.includes(`weapon_note="${spec.weaponNote}"`), 'spec and generator agree');
  });

  test(`${slug}: parts file header, real meshes, honest states`, () => {
    assert.equal(parts.kit, 'robelior-enemies');
    assert.deepEqual(parts.owners, ['enemies']);
    for (const p of parts.parts) {
      assert.equal(p.owner, 'enemies');
      assert.deepEqual(p.fits, [race]);
      const used = presets.presets.some(pre => picked(pre).includes(p.id));
      assert.equal(p.states.uploaded.state, used ? 'done' : 'none', p.id);
      assert.equal(p.states.usable.state, 'none');
      for (const n of p.meshes) assert.ok(n.endsWith('__fixed'), n);
      if (p.states.blender.blend) for (const n of p.meshes) assert.ok(meshNames.has(n), `${p.id}: ${n}`);
    }
    for (const n of meshNames) assert.ok(parts.parts.some(p => p.meshes.includes(n)), n);
  });

  test(`${slug}: four presets with valid picks, matching the spec table; default is Uncommon`, () => {
    assert.equal(presets.kit, 'robelior-enemies');
    assert.deepEqual(presets.presets.map(p => p.tier), ['Common', 'Uncommon', 'Rare', 'Legendary']);
    assert.deepEqual(spec.presets.map(p => p.id), presets.presets.map(p => p.id));
    for (const pre of presets.presets) {
      assert.equal(pre.id, `${race}_${pre.tier.toLowerCase()}`);
      const ids = picked(pre);
      for (const [slot, part] of Object.entries(pre.picks)) assert.equal(byId.get(part)?.slot, slot, part);
      for (const part of ids) assert.ok(script.includes(`"${part}": (`), `${part} has no builder`);
      const covered = new Set(ids.flatMap(part => byId.get(part).meshes).map(n => n.split('__')[2]));
      for (const p of R15) assert.ok(covered.has(p), `${pre.id}: ${p}`);
      const row = spec.presets.find(p => p.id === pre.id);
      assert.deepEqual([...row.parts].sort(), [...ids].sort());
      assert.equal(row.meshCount, ids.flatMap(part => byId.get(part).meshes).length);
    }
    assert.equal(spec.preset, `${race}_uncommon`);
    assert.equal(spec.presets.find(p => p.id === spec.preset).triangles, spec.triangles);
    assert.match(script, new RegExp(`DEFAULT_PRESET = "${race}_uncommon"`));
  });

  // All eight are wired behind the switch; only goblin and kobold had a Studio playtest (with the previous meshes).
  const playtested = slug === 'goblin' || slug === 'kobold';
  test(`${slug}: sidecar, spec and catalog state the upload and the wiring honestly`, () => {
    const side = json(`assets/catalog/models/${id}.json`);
    const current = side.ids.filter(i => i.state === 'current');
    assert.ok(side.ids.every(i => ['current', 'superseded'].includes(i.state)));
    assert.deepEqual(current.map(i => [i.name, i.type, i.state]), presets.presets.map(p => [p.id, 'Model', 'current']));
    const catalog = read('assets/catalog/roblox-asset-ids.md');
    const wiredData = read('src/server/EnemyRigData.luau');
    for (const {name, id: assetId} of current) {
      assert.match(catalog, new RegExp(`\\| ${name} \\| ${assetId} \\| [0-9a-f]{16} \\|`));
      assert.ok(wiredData.includes(`id = "${name}", assetId = ${assetId},`), name);
    }
    for (const {id: assetId} of side.ids.filter(i => i.state === 'superseded')) assert.ok(!wiredData.includes(`assetId = ${assetId},`), assetId);
    assert.deepEqual(side.realms, []);
    assert.equal(side.category, 'character-body');
    assert.equal(side.parts, `assets/characters/robelior-${slug}.parts.json`);
    assert.match(side.notes, new RegExp(`Uploaded ${uploaded}`));
    for (const text of [spec.status, spec.weaponNote, side.notes]) {
      assert.match(text, /EldoriaEnemyRigs \(default off\)/);
      assert.doesNotMatch(text, /not wired|Uploaded only/);
    }
    assert.match(spec.status, new RegExp(`uploaded ${uploaded}, loaded in a Studio edit view \\(static\\)`));
    assert.doesNotMatch(spec.status + side.notes, /previous head version/);
    if (playtested) {
      assert.match(side.notes, /Studio playtest in a throwaway place 2026-12-29/);
      for (const text of [spec.status, spec.weaponNote, side.notes]) assert.match(text, /with the previous v2 meshes.*current uploaded meshes were not playtested/);
    } else {
      assert.match(spec.status, /rig and clips not Studio-tested/);
      for (const text of [spec.weaponNote, side.notes]) assert.match(text, /not playtested/i);
      for (const text of [spec.status, spec.weaponNote, side.notes]) assert.doesNotMatch(text, /Studio playtest/);
    }
    assert.match(side.notes, /Claude worker, 2026-12-29/);
    assert.ok(json('assets/catalog/catalog-pictures.json')[id].design.crop.length === 4);
  });
}
