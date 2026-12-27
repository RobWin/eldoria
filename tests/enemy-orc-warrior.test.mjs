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

test('head-top ratio against the human 5.327 studs (uniform figure scale), target 1.33', () => {
  assert.equal(spec.humanHeightStuds, 5.327);
  const exact = spec.heightRatio.headTopExact / spec.humanHeightStuds;
  assert.ok(exact >= 1.15 && exact <= 1.35, String(exact));
  assert.ok(Math.abs(exact - 1.33) < 1e-6, String(exact));
  assert.ok(Math.abs(spec.heightStuds - spec.heightRatio.headTopExact) < 0.0006);
  assert.ok(Math.abs(exact - spec.heightRatio.ratioHeadTopExact) < 1e-9);
  assert.ok(spec.heightRatio.scaleFactor > 1 && spec.heightRatio.scaleFactor < 1.4);
  assert.ok(spec.figureHeightStuds > spec.heightStuds, 'whole-figure height is recorded');
  const head = spec.meshes.filter(m => m.r15Part === 'Head');
  assert.ok(head.length >= 4);
  assert.match(script, /HEAD_TARGET = 1\.33/);
});

test('enemy orc is broader and thicker than the player orc (own part-scale table)', () => {
  const w = spec.widthVsPlayerOrc;
  for (const k of ['shoulderWidth', 'upperArmThickness', 'forearmThickness', 'fistWidth', 'thighWidth', 'bootWidth']) assert.ok(w[k].ratio > 1, `${k} ${w[k].ratio}`);
  assert.ok(w.shoulderWidth.ratio >= 1.3, String(w.shoulderWidth.ratio));
  assert.ok(w.upperArmThickness.ratio >= 1.5, String(w.upperArmThickness.ratio));
  assert.ok(Math.abs(w.shoulderWidth.ratio - w.shoulderWidth.enemyStuds / w.shoulderWidth.playerOrcStuds) < 1e-3);
  assert.ok(spec.base.enemyScales.table.UpperArm[0] > 1 && spec.base.enemyScales.table.UpperTorso[0] > 1);
  assert.match(spec.partScalesNote, /own proportions/);
});

test('muscle skin meshes replace the reused torso and arm skin', () => {
  const skin = spec.meshes.filter(m => m.slot === 'body' && m.kind === 'skin').map(m => m.r15Part);
  for (const p of ['UpperTorso', 'LeftUpperArm', 'RightUpperArm', 'LeftLowerArm', 'RightLowerArm']) assert.equal(skin.filter(x => x === p).length, 1, p);
  assert.ok(spec.base.newlyBuilt.some(x => /muscle skin meshes/.test(x)));
  assert.equal(spec.meshes.filter(m => m.slot === 'outfit' && /paint/.test(m.option)).length, 2);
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
