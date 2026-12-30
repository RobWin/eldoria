// Axe knight (toy style, after the owner's cardboard figure): data files, spec and sidecar. Runs plain Node, no Blender.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const json = rel => JSON.parse(fs.readFileSync(path.join(root, rel), 'utf8'));
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];
const id = 'enemy-axe-knight-v1';
const spec = json(`assets/specs/${id}.json`);
const parts = json('assets/characters/robelior-axe-knight.parts.json').parts;
const presets = json('assets/characters/robelior-axe-knight.presets.json').presets;

test('spec: 15 R15 parts, head top 5.3 studs, triangle caps, source present, no absolute paths', () => {
  assert.equal(spec.id, id);
  assert.deepEqual([...new Set(spec.meshes.map(m => m.r15Part))].sort(), [...R15].sort());
  assert.ok(Math.abs(spec.headMeshTopStuds - 5.3) < 0.01);
  assert.equal(spec.triangles, spec.meshes.reduce((a, m) => a + m.triangles, 0));
  assert.ok(spec.triangles <= 19000 && spec.meshes.every(m => m.triangles <= 8000));
  assert.ok(fs.existsSync(path.join(root, spec.source)));
  assert.doesNotMatch(JSON.stringify(spec), /[A-Za-z]:[\\/]|\/home\//);
});

test('the axe is one separate mesh on the right hand and no other gear sits on the hands', () => {
  assert.deepEqual(spec.weapons, ['weapon__axe_knight_axe__RightHand__fixed']);
  assert.deepEqual(spec.meshes.filter(m => m.r15Part.endsWith('Hand') && m.slot !== 'body').map(m => m.name), spec.weapons);
});

test('preset picks resolve to the parts and exactly the meshes of the spec', () => {
  assert.deepEqual(presets.map(p => p.id), ['axe_knight_uncommon']);
  const byId = new Map(parts.map(p => [p.id, p]));
  const meshes = Object.values(presets[0].picks).flatMap(p => byId.get(p).meshes);
  assert.deepEqual([...meshes].sort(), spec.meshes.map(m => m.name).sort());
});

test('nothing claims an upload or wiring that did not happen', () => {
  const side = json(`assets/catalog/models/${id}.json`);
  assert.deepEqual(side.ids, []);
  assert.match(spec.status, /not uploaded.*not wired into the game/);
  assert.match(side.notes, /Not uploaded/);
  for (const p of parts) assert.equal(p.states.uploaded.state, 'none');
});
