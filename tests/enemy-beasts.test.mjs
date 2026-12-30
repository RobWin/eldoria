// Creature enemies (giant spider, basilisk, dragon): specs, presets, sidecars, honest states. Runs plain Node, no Blender.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {adaptSpec, validateSidecar} from '../tools/model-catalog.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const json = rel => JSON.parse(read(rel));
const PLAYER = 5.3;
const sides = names => names.flatMap(n => [`${n}_l`, `${n}_r`]);
const BEASTS = [
  {slug: 'giant_spider', ids: ['112550743942074', '70887303293481', '91847307076316', '87208225993169'], height: 3.6, cap: 6000, glow: ['Common', 'Uncommon', 'Rare', 'Legendary'],
    moving: ['head', 'abdomen', ...sides([1, 2, 3, 4].flatMap(i => [`leg${i}_upper`, `leg${i}_lower`]))]},
  {slug: 'basilisk', ids: ['134373281930380', '112293470758257', '112787949039449', '91249350689394'], height: 6.9, cap: 10000, glow: ['Rare', 'Legendary'], moving: ['head', 'neck_lower', 'neck_upper', 'tail', 'crest', ...sides(['frill'])]},
  {slug: 'dragon', ids: ['117169183426499', '77569432044009', '115166751526623', '106428391939275'], height: 10.6, cap: 12000, glow: ['Rare', 'Legendary'], moving: ['head', 'neck', 'tail_base', 'tail_tip', ...sides(['wing', 'leg_front', 'leg_hind'])]},
];

test('sizes against the player: spider hip to chest, basilisk about 1.3x, dragon about 2x', () => {
  const [spider, basilisk, dragon] = BEASTS.map(b => b.height / PLAYER);
  assert.ok(spider > 0.5 && spider < 0.8);
  assert.ok(Math.abs(basilisk - 1.3) < 0.05);
  assert.ok(Math.abs(dragon - 2) < 0.05);
});

test('the exporter needs --out, never overwrites and knows all three creatures', () => {
  const script = read('tools/gen/creatures/toy/export_enemy_beasts.py');
  assert.match(script, /"--out", required=True/);
  assert.match(script, /open\(target, "xb"\)/);
  assert.doesNotMatch(script, /EldoriaUpload|USERPROFILE/);
  for (const {slug} of BEASTS) assert.ok(script.includes(`"${slug}": "enemy_${slug}"`), slug);
});

for (const {slug, ids, height, cap, glow, moving} of BEASTS) {
  const id = `enemy-${slug.replace('_', '-')}-v1`;
  const spec = json(`assets/specs/${id}.json`);
  const kit = json(`assets/characters/beast-${slug}.presets.json`);
  const side = json(`assets/catalog/models/${id}.json`);
  const names = spec.parts.map(p => p.name);

  test(`${slug}: spec is a catalog creature with real sizes and existing files`, () => {
    assert.equal(spec.id, id);
    assert.equal(spec.category, 'creature');
    const record = adaptSpec(id, spec)[id];
    assert.equal(record.pieces.length, names.length);
    assert.equal(spec.heightStuds, height);
    assert.equal(spec.bboxStuds.size.length, 3);
    assert.ok(Math.abs(spec.bboxStuds.size[1] - height) < 0.01);
    assert.ok(Math.abs(spec.bboxStuds.lo[1]) < 0.01, 'stands on the ground');
    for (const f of [spec.source, spec.generator, spec.exporter, ...spec.sharedModules]) assert.ok(fs.existsSync(path.join(root, f)), f);
    assert.doesNotMatch(JSON.stringify([spec, kit, side]), /[A-Za-z]:[\\/]|\\\\|\/Users\/|\/home\//);
  });

  test(`${slug}: triangle caps per mesh and in total, for every preset`, () => {
    assert.equal(spec.maxTriangles, cap);
    assert.equal(spec.maxTrianglesPerMesh, 8000);
    assert.equal(spec.totalTriangles, spec.parts.reduce((a, p) => a + p.tris, 0));
    for (const p of spec.parts) assert.ok(p.tris > 0 && p.tris <= 8000, p.name);
    for (const r of spec.presets) assert.ok(r.triangles <= cap && r.largestMeshTriangles <= 8000, r.id);
    assert.equal(spec.presets.find(r => r.id === spec.preset).triangles, spec.totalTriangles);
  });

  test(`${slug}: moving parts are separate named meshes with a provisional joint each`, () => {
    assert.equal(new Set(names).size, names.length);
    for (const n of moving) assert.ok(names.includes(`${slug}__${n}`), n);
    for (const n of names) assert.match(n, new RegExp(`^${slug}__[a-z0-9_]+$`));
    const joints = spec.joints.list;
    assert.deepEqual(joints.map(j => j.mesh).sort(), [...names].sort());
    assert.equal(joints.filter(j => j.parent === null).length, 1);
    for (const j of joints) assert.ok(j.parent === null || names.includes(j.parent), j.mesh);
    assert.match(spec.joints.status, /PROVISIONAL/);
  });

  test(`${slug}: four presets, Uncommon is the default, glowing eyes only as *_glow meshes`, () => {
    assert.deepEqual(kit.presets.map(p => p.tier), ['Common', 'Uncommon', 'Rare', 'Legendary']);
    assert.deepEqual(kit.presets.map(p => p.id), spec.presets.map(p => p.id));
    assert.equal(spec.preset, `${slug}_uncommon`);
    assert.notEqual(kit.kit, 'robelior-enemies');
    for (const p of kit.presets) {
      assert.equal(p.id, `${slug}_${p.tier.toLowerCase()}`);
      assert.equal(p.maxTriangles, cap);
      for (const c of Object.values(p.palette)) assert.match(c, /^#[0-9a-f]{6}$/);
      assert.deepEqual(spec.presets.find(r => r.id === p.id).glowMeshes, glow.includes(p.tier) ? [`${slug}__eyes_glow`] : [], p.id);
    }
    assert.equal(new Set(kit.presets.map(p => JSON.stringify(p.palette))).size, 4);
    for (const p of spec.parts) assert.equal(p.glow, p.name.endsWith('_glow'));
  });

  test(`${slug}: uploaded ids match the table, sidecar and spec say what was not done`, () => {
    assert.deepEqual(validateSidecar(side, `${id}.json`), []);
    assert.deepEqual(side.ids, kit.presets.map((p, i) => ({type: 'Model', id: ids[i], state: 'current', name: p.id})));
    for (const e of side.ids) {
      const rows = [...read('assets/catalog/roblox-asset-ids.md').matchAll(new RegExp(`^\\| ${e.name} \\| (\\d+) \\| [0-9a-f]{64} \\|`, 'gm'))];
      assert.deepEqual(rows.map(r => r[1]), [e.id], e.name);
      assert.ok(!read('src/server/EnemyRigData.luau').includes(`"${e.name}"`), e.name);
    }
    assert.deepEqual(side.usage, {characters: [id.replace(/-v1$/, '')]});
    assert.equal(side.category, 'creature');
    for (const text of [spec.status, side.notes]) {
      assert.match(text, /uploaded 2026-12-30/i);
      assert.match(text, /not wired into the game, no rig/);
      assert.match(text, /Studio edit view/);
    }
    for (const r of spec.presets) assert.ok(side.notes.includes(`${r.tier.toLowerCase()} ${r.triangles}`), r.id);
  });
}
