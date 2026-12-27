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

test('enemy orc is taller and broader at the shoulders than the new player-orc draft; limbs follow the sheet, not a blanket factor', () => {
  const d = spec.widthVsNewPlayerOrcDraft.rows;
  assert.ok(d.shoulderWidth.ratio > 1, String(d.shoulderWidth.ratio));
  assert.ok(d.headTop.ratio > 1, String(d.headTop.ratio));
  assert.doesNotMatch(spec.widthVsNewPlayerOrcDraft.note, /in every measure/);
  const w = spec.widthVsPlayerOrc;
  assert.ok(w.shoulderWidth.ratio > 1, String(w.shoulderWidth.ratio));
  assert.ok(Math.abs(w.shoulderWidth.ratio - w.shoulderWidth.enemyStuds / w.shoulderWidth.playerOrcStuds) < 1e-3);
  assert.ok(spec.base.enemyScales.table.UpperTorso[0] > 0.9);
  assert.ok(spec.base.enemyScales.table.UpperArm[0] < 1.3, 'arms are no longer widened by the old 1.55 factor');
  assert.match(spec.partScalesNote, /own proportions/);
});

test('model ratios stay near the ratios recorded from the design sheet (ESTIMATES, pixel measurements, +-10 percent)', () => {
  const r = spec.sheetRatios;
  assert.match(r.estimateSource, /estimates/);
  assert.deepEqual(Object.keys(r.sheet).sort(), Object.keys(r.model).sort());
  for (const k of Object.keys(r.sheet)) {
    const rel = r.model[k] / r.sheet[k];
    // the face width is allowed to be larger on purpose (owner: head relatively bigger); boots carry a steel toe cap
    const hi = k === 'headWidth' ? 1.4 : 1.3;
    assert.ok(rel > 0.75 && rel < hi, `${k}: model ${r.model[k]} vs sheet ${r.sheet[k]}`);
  }
  assert.ok(r.model.upperArmWidth <= 0.27 && r.model.thighWidth < 0.23 && r.model.fistWidth < 0.27, "limbs must not be widened blanket-wise again");
  assert.ok(r.model.forearmBracerWidth <= 0.28, `forearm incl. bracer ${r.model.forearmBracerWidth}`);
  assert.ok(spec.gearRatios.forearmSkinWidth < r.model.upperArmWidth, "bare forearm thinner than upper arm");
  assert.ok(r.model.bootWidth <= 0.235 && spec.gearRatios.legsShareOfFigure >= 0.37, "boots narrow, legs long");
  assert.ok(r.model.armLength > 0.60, 'arms reach to the crotch like on the sheet');
  assert.ok(r.model.chestWidth > r.model.waistWidth * 1.05, 'V taper: chest broader than waist');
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

test('gear included: pauldrons stay near the upper arm width (no ball-like oversized shoulders)', () => {
  const g = spec.gearRatios;
  assert.ok(g.pauldronRightOverUpperArm <= 1.3, String(g.pauldronRightOverUpperArm));
  assert.ok(g.pauldronLeftOverUpperArm <= 1.2, String(g.pauldronLeftOverUpperArm));
  assert.ok(g.pauldronLeftOverUpperArm < g.pauldronRightOverUpperArm, 'left pauldron is the smaller one');
  assert.match(script, /def lame\(/);
  assert.match(script, /def flat\(/);
});
