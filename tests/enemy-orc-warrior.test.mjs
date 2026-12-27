import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const spec = JSON.parse(fs.readFileSync(path.join(root, 'assets/specs/enemy-orc-warrior-v1.json'), 'utf8'));
const script = fs.readFileSync(path.join(root, 'tools/gen/characters/enemy_orc_warrior.py'), 'utf8');
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];

test('spec is consistent with its meshes', () => {
  assert.equal(spec.id, 'enemy-orc-warrior-v1');
  assert.equal(spec.category, 'character-body');
  assert.equal(spec.forwardAxisBlender, '-Y');
  assert.equal(spec.meshCount, spec.meshes.length);
  assert.equal(spec.triangles, spec.meshes.reduce((a, m) => a + m.triangles, 0));
  assert.ok(fs.existsSync(path.join(root, spec.source)));
  for (const m of spec.meshes) assert.ok(m.name.length <= 63 && m.name.split('__').length === 4, m.name);
});

test('all 15 R15 parts are covered', () => {
  assert.deepEqual([...spec.r15Parts].sort(), [...R15].sort());
  const covered = new Set(spec.meshes.map(m => m.r15Part));
  for (const p of R15) assert.ok(covered.has(p), `missing ${p}`);
});

test('triangle limits', () => {
  assert.ok(spec.triangles <= 45000, String(spec.triangles));
  for (const m of spec.meshes) assert.ok(m.triangles <= 19000, m.name);
  assert.equal(spec.triangleBudget.maxTotal, 45000);
  assert.equal(spec.triangleBudget.raisedFrom, 40000);
  assert.match(script, /MAX_MESH_TRIANGLES, MAX_TOTAL_TRIANGLES = 19000, 45000/);
});

test('head-top ratio against the human 5.327 studs (uniform figure scale)', () => {
  assert.equal(spec.humanHeightStuds, 5.327);
  const r = spec.heightStuds / spec.humanHeightStuds;
  assert.ok(r >= 1.15 && r <= 1.35, String(r));
  assert.ok(Math.abs(r - spec.heightRatio.headTop) < 0.002);
  assert.ok(spec.heightRatio.scaleFactor > 1 && spec.heightRatio.scaleFactor < 1.3);
  assert.ok(spec.figureHeightStuds > spec.heightStuds, 'whole-figure height is recorded');
  const head = spec.meshes.filter(m => m.r15Part === 'Head');
  assert.ok(head.length >= 4);
});

test('base is PROVISIONAL, pinned, and hashes match the generator table', () => {
  assert.equal(spec.base.status, 'PROVISIONAL');
  assert.equal(spec.base.sourceCommit, 'aceea9a9');
  const table = Object.fromEntries([...script.matchAll(/^\s+"([^"]+)": "([0-9a-f]{40})",$/gm)].map(m => [m[1], m[2]]));
  assert.deepEqual(spec.base.blobHashes, Object.fromEntries(Object.entries(table).sort()));
  assert.ok(Object.keys(table).length >= 20);
});

test('no absolute paths in spec or generator output fields', () => {
  const text = JSON.stringify(spec);
  assert.doesNotMatch(text, /[A-Za-z]:[\\/]|\\\\|\/Users\/|\/home\//);
});
