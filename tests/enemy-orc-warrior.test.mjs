import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const spec = JSON.parse(fs.readFileSync(path.join(root, 'assets/specs/enemy-orc-warrior-v1.json'), 'utf8'));
const script = fs.readFileSync(path.join(root, 'tools/gen/characters/enemy_orc_warrior.py'), 'utf8');
// blob table of one dict in the generator (the fit file appears in both tables with different hashes)
const blobTable = name => {
  const m = script.match(new RegExp(name + ' = \\{([^}]*)\\}'));
  assert.ok(m, name);
  return Object.fromEntries([...m[1].matchAll(/"([^"]+)": "([0-9a-f]{40})"/g)].map(x => [x[1], x[2]]));
};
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
  const table = blobTable('EXPECTED_BLOBS');
  assert.deepEqual(spec.base.blobHashes, Object.fromEntries(Object.entries(table).sort()));
  assert.ok(Object.keys(table).length >= 20);
});

test('shared head: second pinned root, own table and spec field, head still PROVISIONAL', () => {
  const head = blobTable('HEAD_BLOBS');
  assert.deepEqual(Object.keys(head).sort(), ['assets/characters/robelior-fit.json', 'tools/gen/characters/robelior_head.py']);
  assert.equal(spec.sharedHead.sourceCommit, 'f27af97b');
  assert.equal(spec.sharedHead.status, 'PROVISIONAL');
  assert.deepEqual(spec.sharedHead.blobHashes, Object.fromEntries(Object.entries(head).sort()));
  assert.notEqual(head['assets/characters/robelior-fit.json'], spec.base.blobHashes['assets/characters/robelior-fit.json'], 'the two fit files differ');
  assert.match(script, /HEAD_COMMIT = "f27af97b"/);
  assert.equal(spec.sharedHead.form.lower, 1.07);
  assert.equal(spec.sharedHead.form.upper, 0.96);
  assert.ok(spec.sharedHead.headSize.widthStuds >= spec.sharedHead.headSize.oldBlockWidthStuds, 'head not narrower than the old block');
  assert.ok(spec.sharedHead.headSize.heightStuds >= spec.sharedHead.headSize.oldBlockHeightStuds, 'head not lower than the old block');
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

// ---- modular parts and presets (no Blender: reads the JSON data and the generator text)
const partsFile = JSON.parse(fs.readFileSync(path.join(root, 'assets/characters/robelior-enemies.parts.json'), 'utf8'));
const presetsFile = JSON.parse(fs.readFileSync(path.join(root, 'assets/characters/robelior-enemies.presets.json'), 'utf8'));
const partById = new Map(partsFile.parts.map(p => [p.id, p]));
const meshNames = new Set(spec.meshes.map(m => m.name));
const picked = preset => Object.values(preset.picks).flatMap(v => (Array.isArray(v) ? v : [v]));
const RARITIES = ['Common', 'Uncommon', 'Rare', 'Epic', 'Legendary'];

test('parts file: header, unique enemy-prefixed ids, slot, fits, states, real meshes', () => {
  assert.equal(partsFile.kit, 'robelior-enemies');
  assert.deepEqual(partsFile.owners, ['enemies']);
  assert.equal(new Set(partsFile.parts.map(p => p.id)).size, partsFile.parts.length, 'duplicate part id');
  const owned = new Map();
  for (const p of partsFile.parts) {
    assert.ok(p.id.startsWith(p.slot + '.enemy_'), p.id);
    assert.deepEqual(p.fits, ['orc']);
    assert.ok(p.fitting.orc && p.sheet === 'enemy-ork-krieger-a' && p.owner === 'enemies', p.id);
    for (const k of ['blender', 'uploaded', 'usable']) assert.ok(partsFile.states[k].includes(p.states[k].state), `${p.id} ${k}`);
    assert.equal(p.states.uploaded.state, 'none', p.id);
    assert.equal(p.states.usable.state, 'none', p.id);
    if (p.states.blender.state === 'done') assert.ok(p.states.blender.blend && p.states.blender.evidence, `${p.id} done needs blend and evidence`);
    if (p.states.blender.state === 'done') assert.ok(fs.existsSync(path.join(root, p.states.blender.blend)), p.id);
    for (const e of p.excludes ?? []) {
      assert.ok(partById.has(e), `${p.id} excludes unknown ${e}`);
      assert.ok(partById.get(e).excludes?.includes(p.id), `${p.id}/${e} excludes must be symmetric`);
    }
    for (const n of p.meshes) {
      assert.ok(!owned.has(n), `${n} owned by two parts`);
      owned.set(n, p.id);
      // parts that are not in the .blend (in-progress, no blend path) are exempt by state
      if (p.states.blender.blend) assert.ok(meshNames.has(n), `${p.id}: ${n} is not a mesh of the spec`);
      else assert.equal(p.states.blender.state, 'in-progress', p.id);
    }
  }
  for (const n of meshNames) assert.ok(owned.has(n), `mesh ${n} belongs to no part`);
});

test('presets: unknown ids, slot mismatch, excludes, rarities, triangle caps, all 15 R15 parts', () => {
  assert.equal(presetsFile.kit, 'robelior-enemies');
  assert.equal(new Set(presetsFile.presets.map(p => p.id)).size, presetsFile.presets.length);
  assert.deepEqual(presetsFile.presets.map(p => p.id).slice(0, 3), ['orc_warrior_common', 'orc_warrior_rare', 'orc_raider_light']);
  for (const pre of presetsFile.presets) {
    assert.equal(pre.race, 'orc');
    assert.ok(RARITIES.includes(pre.tier), `${pre.id} tier ${pre.tier}`);
    assert.ok(pre.maxTriangles <= 45000);
    const ids = picked(pre);
    assert.equal(new Set(ids).size, ids.length, `${pre.id}: part picked twice`);
    for (const [slot, v] of Object.entries(pre.picks)) for (const id of (Array.isArray(v) ? v : [v])) {
      assert.ok(partById.has(id), `${pre.id}: unknown ${id}`);
      assert.equal(partById.get(id).slot, slot, `${pre.id}: ${id} in slot ${slot}`);
    }
    for (const id of ids) for (const e of partById.get(id).excludes ?? []) assert.ok(!ids.includes(e), `${pre.id}: ${id} excludes ${e}`);
    assert.ok(Object.keys(pre.picks).includes('body') && ['face', 'ears', 'hair'].every(s => pre.picks[s]), `${pre.id} lacks body/head parts`);
    // the generator has a builder for every pick, and the tier has a palette
    for (const id of ids) assert.match(script, new RegExp(`"${id.replace('.', '\\.')}": \\(`), `${id} has no builder`);
    assert.match(script, new RegExp(`TIERS\\["${pre.tier}"\\]|"${pre.tier}": \\{`), `${pre.tier} palette`);
    // R15 coverage from the part meshes (the .blend only holds the common preset, so only its meshes are in the spec)
    const covered = new Set(ids.flatMap(id => partById.get(id).meshes).map(n => n.split('__')[2]));
    for (const p of R15) assert.ok(covered.has(p), `${pre.id}: missing R15 part ${p}`);
  }
});

test('spec preset table matches the presets file and the common preset is the model', () => {
  assert.equal(spec.partsFile, 'assets/characters/robelior-enemies.parts.json');
  assert.deepEqual(spec.presets.map(p => p.id), presetsFile.presets.map(p => p.id));
  for (const row of spec.presets) {
    const pre = presetsFile.presets.find(p => p.id === row.id);
    assert.equal(row.tier, pre.tier);
    assert.equal(row.maxTriangles, pre.maxTriangles);
    assert.ok(row.triangles <= row.maxTriangles, `${row.id}: ${row.triangles}`);
    assert.deepEqual([...row.parts].sort(), picked(pre).sort());
    const meshes = picked(pre).flatMap(id => partById.get(id).meshes);
    assert.equal(row.meshCount, meshes.length, row.id);
  }
  const common = spec.presets.find(p => p.id === 'orc_warrior_common');
  assert.equal(common.triangles, spec.triangles);
  assert.equal(common.meshCount, spec.meshCount);
  assert.equal(spec.preset, 'orc_warrior_common');
  const light = spec.presets.find(p => p.id === 'orc_raider_light');
  assert.ok(light.triangles < common.triangles);
  assert.ok(!light.parts.includes('cape.enemy_orc_fur'));
});

test('sidecar points at the parts file and notes the open head alignment', () => {
  const side = JSON.parse(fs.readFileSync(path.join(root, 'assets/catalog/models/enemy-orc-warrior-v1.json'), 'utf8'));
  assert.equal(side.parts, 'assets/characters/robelior-enemies.parts.json');
  assert.match(side.notes, /bundles skull and eyes/);
  assert.match(side.notes, /head alignment/);
});

test('shared and old head parts exclude each other across slots; presets use the shared set', () => {
  const oldIds = ['face.enemy_orc_angry', 'ears.enemy_orc_pointed', 'hair.enemy_orc_topknot_braids'];
  const sharedIds = ['face.enemy_orc_shared', 'ears.enemy_orc_shared', 'hair.enemy_orc_topknot_braids_shared'];
  for (const id of oldIds) {
    assert.deepEqual([...partById.get(id).excludes].sort(), [...sharedIds].sort());
    assert.equal(partById.get(id).states.blender.state, 'in-progress');
    assert.ok(!partById.get(id).states.blender.blend);
  }
  for (const id of sharedIds) {
    assert.deepEqual([...partById.get(id).excludes].sort(), [...oldIds].sort());
    assert.equal(partById.get(id).states.blender.state, 'done');
  }
  for (const pre of presetsFile.presets) for (const id of sharedIds) assert.ok(picked(pre).includes(id), `${pre.id}: ${id}`);
});
