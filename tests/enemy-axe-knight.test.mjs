// Axe knight: pieces of the modular Robelior human kit (after the owner's cardboard figure). Data files, spec and sidecar. Runs plain Node, no Blender.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const json = rel => JSON.parse(fs.readFileSync(path.join(root, rel), 'utf8'));
const id = 'enemy-axe-knight-v1';
const spec = json(`assets/specs/${id}.json`);
const {parts} = json('assets/characters/robelior-axe-knight.parts.json');
const human = json('assets/specs/robelior-human-m-v1.json');

test('built on the human man of the kit: same part scales and joints, so the pieces fit the player', () => {
  assert.equal(spec.baseBody, human.id);
  assert.deepEqual(spec.partScales, human.partScales);
  assert.equal(spec.heightStuds, human.heightStuds);
});

test('helmet, armour and axe are separate items; every mesh is in exactly one, only the arm hair is in none', () => {
  assert.deepEqual(Object.keys(spec.items), ['helmet', 'cuirass', 'shoulders', 'wrist_straps', 'belt', 'leg_armour', 'shoes', 'axe']);
  const all = Object.values(spec.items).flatMap(i => i.meshes);
  assert.equal(new Set(all).size, all.length);
  const loose = spec.meshes.map(m => m.name).filter(n => !all.includes(n));
  assert.ok(loose.length === 2 && loose.every(n => n.startsWith('body__axe_knight_armhair__')), String(loose));
  for (const m of spec.meshes) {
    assert.match(m.name, /^[a-z]+__axe_knight[a-z_]*__[A-Za-z]+__fixed$/);
    assert.ok(m.name.length <= 63);
    assert.equal(m.item === null ? 'body' : m.wearSlot, m.wearSlot);
  }
  assert.deepEqual(spec.items.axe.meshes, ['weapon__axe_knight__RightHand__fixed']);
});

test('parts file lists the same items and meshes; ids do not collide with the kit', () => {
  assert.deepEqual(parts.map(p => [p.item, p.meshes]), Object.entries(spec.items).map(([k, v]) => [k, v.meshes]));
  const kit = ['kit', 'clothing'].flatMap(k => json(`assets/characters/robelior-${k}.parts.json`).parts.map(p => p.id));
  for (const p of parts) assert.ok(!kit.includes(p.id), p.id);
});

test('triangle totals add up and stay under the cap; the source exists; no absolute paths', () => {
  assert.equal(spec.pieceTriangles, spec.meshes.reduce((a, m) => a + m.triangles, 0));
  assert.ok(spec.triangles <= spec.maxTriangles);
  assert.ok(fs.existsSync(path.join(root, spec.source)));
  assert.doesNotMatch(JSON.stringify(spec), /[A-Za-z]:[\\/]|\/home\//);
});

test('upload and wiring are stated as they are: enemy behind the switch, pieces uploaded only', () => {
  const side = json(`assets/catalog/models/${id}.json`);
  const current = side.ids.filter(i => i.state === 'current').map(i => i.id);
  assert.equal(current.length, 3);
  const catalog = fs.readFileSync(path.join(root, 'assets/catalog/roblox-asset-ids.md'), 'utf8');
  for (const {id: asset} of side.ids) assert.ok(catalog.includes(asset), asset);
  const wired = fs.readFileSync(path.join(root, 'src/server/EnemyRigData.luau'), 'utf8').match(/id = "axe_knight_common", assetId = (\d+)/)[1];
  assert.equal(wired, current[0]);
  assert.match(spec.status, /EldoriaEnemyRigs \(default off\).*not playtested.*no item definitions and no loot entries/);
  assert.match(side.notes, /not playtested.*no item definitions and no loot entries/);
  for (const p of parts) {
    assert.ok(current.slice(1).includes(p.states.uploaded.assetId), p.id);
    assert.equal(p.states.usable.state, 'none');
  }
});
