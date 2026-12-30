// Big toy enemies (demon, treant): uploaded as static Models, not wired. Data files, specs, sidecars; plain Node, no Blender.
// When a family is uploaded or wired, change its states together with the sidecar and move the checks to that state; never fake one of them.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = rel => fs.readFileSync(path.join(root, rel), 'utf8');
const json = rel => JSON.parse(read(rel));
const CHARS = 'assets/characters';
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];
const FAMILIES = [
  {slug: 'demon', ids: ['76578074467724', '77594136653214', '92641184215855', '75584797726843'], cap: 28000, over: 'horns', noWeapon: /glowing orange sword of the sheet is a weapon and is not built/},
  {slug: 'treant', ids: ['70660110269512', '77996458096496', '108802631489857', '72882144495741'], cap: 34000, over: 'crown', noWeapon: /the sheet shows no weapon/},
];

test('mesh, part and preset ids are unique across all enemy kits', () => {
  const kits = suffix => fs.readdirSync(path.join(root, CHARS)).filter(n => n.endsWith(suffix)).map(n => json(`${CHARS}/${n}`)).filter(d => ['robelior-enemies', 'enemy-beasts'].includes(d.kit));
  const parts = kits('.parts.json').flatMap(d => d.parts);
  for (const {slug} of FAMILIES) assert.ok(parts.some(p => p.id.startsWith(`body.${slug}_`)), slug);
  assert.ok(kits('.parts.json').length >= 14);
  for (const list of [parts.map(p => p.id), parts.flatMap(p => p.meshes), kits('.presets.json').flatMap(d => d.presets.map(p => p.id))]) assert.equal(new Set(list).size, list.length);
});

for (const {slug, ids, cap, over, noWeapon} of FAMILIES) {
  const id = `enemy-${slug}-v1`;
  const spec = json(`assets/specs/${id}.json`);
  const script = read(`tools/gen/characters/enemy_${slug}.py`);
  const parts = json(`${CHARS}/robelior-${slug}.parts.json`);
  const presets = json(`${CHARS}/robelior-${slug}.presets.json`).presets;
  const side = json(`assets/catalog/models/${id}.json`);
  const byId = new Map(parts.parts.map(p => [p.id, p]));

  test(`${slug}: spec is consistent, 15 R15 parts, no absolute paths, .blend exists`, () => {
    assert.equal(spec.id, id);
    assert.equal(spec.meshCount, spec.meshes.length);
    assert.equal(spec.triangles, spec.meshes.reduce((a, m) => a + m.triangles, 0));
    assert.ok(fs.existsSync(path.join(root, spec.source)));
    for (const p of R15) assert.ok(spec.meshes.some(m => m.r15Part === p), p);
    for (const m of spec.meshes) assert.ok(m.name.length <= 63 && m.name.split('__').length === 4 && m.kind === 'fixed', m.name);
    assert.match(spec.validation, /tests\/enemy-big-toy\.test\.mjs/);
    for (const data of [spec, parts, presets, side]) assert.doesNotMatch(JSON.stringify(data), /[A-Za-z]:[\\/]|\\\\|\/Users\/|\/home\//);
  });

  test(`${slug}: size between player and minotaur, uniform scales, triangle caps`, () => {
    const minotaur = json('assets/specs/enemy-minotaur-v1.json');
    assert.equal(spec.heightStuds, 9.5);
    assert.ok(Math.abs(spec.headMeshTopStuds - 9.5) < 0.01);
    assert.ok(Math.abs(spec.heightStuds / minotaur.heightStuds - 1) < 0.05);
    assert.ok(spec.restExtentStuds[0] > 8, 'broad');
    assert.equal(spec.gearTopsStuds[over], spec.figureHeightStuds);
    assert.ok(spec.figureHeightStuds > 10.5 && spec.figureHeightStuds < 11.5);
    for (const value of [spec.maxTriangles, spec.triangleBudget.maxTotal, parts.maxTriangles, ...presets.map(p => p.maxTriangles), ...spec.presets.map(p => p.maxTriangles)]) assert.equal(value, cap);
    for (const row of spec.presets) assert.ok(row.triangles <= cap, row.id);
    for (const m of spec.meshes) assert.ok(m.triangles <= 8000, m.name);
  });

  test(`${slug}: four presets with valid picks, matching the spec; default is Uncommon`, () => {
    assert.deepEqual(presets.map(p => p.id), ['common', 'uncommon', 'rare', 'legendary'].map(t => `${slug}_${t}`));
    assert.deepEqual(spec.presets.map(p => p.id), presets.map(p => p.id));
    assert.equal(spec.preset, `${slug}_uncommon`);
    for (const pre of presets) {
      const meshes = Object.entries(pre.picks).flatMap(([slot, part]) => {
        assert.equal(byId.get(part)?.slot, slot, part);
        assert.ok(script.includes(`"${part}": (`), `${part} has no builder`);
        return byId.get(part).meshes;
      });
      for (const p of R15) assert.ok(meshes.some(n => n.split('__')[2] === p), `${pre.id}: ${p}`);
      const row = spec.presets.find(p => p.id === pre.id);
      assert.deepEqual([...row.parts].sort(), Object.values(pre.picks).sort());
      assert.equal(row.meshCount, meshes.length);
    }
    const colours = Object.values(spec.tierPalette.tiers).map(t => JSON.stringify(t));
    assert.equal(new Set(colours).size, 4);
  });

  test(`${slug}: hands empty, weapon note says so`, () => {
    assert.deepEqual(spec.weapons, []);
    assert.ok(!spec.meshes.some(m => m.r15Part.endsWith('Hand') && m.slot !== 'body'));
    assert.match(spec.weaponNote, noWeapon);
  });

  test(`${slug}: uploaded ids match the table and sidecar, nothing claims a place in the game`, () => {
    assert.match(spec.status, /uploaded 2026-12-30, loaded in a Studio edit view \(static\); not wired into the game/);
    for (const p of parts.parts) {
      assert.equal(p.states.uploaded.state, 'done', p.id);
      assert.match(p.states.uploaded.evidence, /Uploaded 2026-12-30/);
      assert.deepEqual(p.states.usable, {state: 'none'}, p.id);
      assert.match(p.states.blender.evidence, /2026-12-30/);
      assert.equal(p.sheet, 'enemy-large-20261229');
    }
    assert.deepEqual(side.ids, presets.map((p, i) => ({type: 'Model', id: ids[i], state: 'current', name: p.id})));
    assert.equal(side.placed, undefined);
    assert.match(side.notes, /^Uploaded 2026-12-30 .*not wired into the game/);
    assert.match(side.notes, /Claude worker, 2026-12-30 \(not reviewed by the owner\)/);
    assert.match(script, /uploaded=True, current_ids=True, upload_date="2026-12-30"/);
    for (const {id: preset} of presets) {
      assert.ok(!read('src/server/EnemyRigData.luau').includes(`"${preset}"`), preset);
      const rows = [...read('assets/catalog/roblox-asset-ids.md').matchAll(new RegExp(`^\\| ${preset} \\| (\\d+) \\| [0-9a-f]{64} \\|`, 'gm'))];
      assert.deepEqual(rows.map(r => r[1]), [side.ids.find(e => e.name === preset).id], preset);
    }
    const {design} = json('assets/catalog/catalog-pictures.json')[id];
    assert.match(design.file, /uebersicht-20261229\/grosse-vorne\.webp$/);
    assert.equal(design.crop.length, 4);
  });
}
