// The local roster export of the three colourway casters (tools/gen/characters/export_human_caster_glb.py). Needs no
// Blender: it reads the committed report assets/characters/human-caster-roster.json (the GLB itself is not in the repo)
// and checks it against the presets, the composer and the casters spec. A stale report fails here.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import test from 'node:test';
import {loadCasters, picksOf, selectCaster} from '../tools/caster-compose.mjs';

const data = loadCasters();
const {manifest, spec} = data;
const bytes = file => fs.readFileSync(new URL(`../${file}`, import.meta.url));
const json = file => JSON.parse(bytes(file).toString('utf8'));
const presetsFile = 'assets/characters/human-caster-presets.json';
const {recipes} = json(presetsFile);
const roster = json('assets/characters/human-caster-roster.json');
const PARTS = ['Head', 'UpperTorso', 'LowerTorso', 'LeftUpperArm', 'LeftLowerArm', 'LeftHand', 'RightUpperArm', 'RightLowerArm',
  'RightHand', 'LeftUpperLeg', 'LeftLowerLeg', 'LeftFoot', 'RightUpperLeg', 'RightLowerLeg', 'RightFoot'];
const IDS = ['human_caster_grey_v1', 'human_caster_offwhite_v1', 'human_caster_dark_v1'];

const hostOf = name => spec.meshes.find(m => m.name === name)?.r15Part ?? name.replace(/^Human_/, '');
const baseOf = recipe => {
  const base = Object.fromEntries(PARTS.map(p => [p, `Human_${p}`]));
  for (const swap of recipe.swaps) base[hostOf(swap)] = swap;
  return base;
};
const rgbOf = name => {  // the colour values of tools/gen/characters/human_mage.py
  const src = bytes('tools/gen/characters/human_mage.py').toString('utf8');
  const m = new RegExp(`"${name}": \\((\\d+), (\\d+), (\\d+)\\)`).exec(src);
  assert.ok(m, `no colour value for ${name} in human_mage.py`);
  return m.slice(1).map(Number);
};

test('the presets are exactly what the composer selects for the same picks, plus their ids', () => {
  assert.deepEqual(recipes.map(r => r.id), IDS);
  assert.deepEqual(recipes.map(r => r.colourway), ['grey', 'off-white', 'dark']);
  for (const recipe of recipes) {
    const {id, ...rest} = recipe;
    const {id: selected, ...fresh} = selectCaster(picksOf(recipe, data), data);
    assert.equal(selected, 'selected');
    assert.deepEqual(rest, fresh, id);
    assert.equal(recipe.body, 'tall');
    assert.equal(recipe.tone, 'aged');
    assert.equal(recipe.hairColour, 'black');
    assert.equal(recipe.slots.face, 'plain');
    assert.equal(recipe.slots.legwear, 'under-robe');
    assert.equal(recipe.slots.beard, 'LongMoustache');
    assert.equal(recipe.slots.footwear, 'slippers');
    assert.equal(recipe.slots.belt, 'sash');
  }
  const [grey, offwhite, dark] = recipes;
  for (const r of [grey, offwhite]) assert.deepEqual([r.slots.top, r.slots.sleeves, r.slots.outer, r.slots.hat], ['simple-long', 'bell', 'none', 'wizard-pointed']);
  assert.deepEqual([dark.slots.top, dark.slots.sleeves, dark.slots.outer, dark.slots.hat], ['robe-long', 'drape', 'cloak-ragged', 'cowl']);
  for (const id of ['grey', 'off-white', 'dark']) assert.ok(manifest.colourways.ways[id]);
});

test('the report is the one of these presets and this kit', () => {
  const normal = bytes(presetsFile).toString('utf8').replace(/\r\n/g, '\n');
  assert.equal(roster.presetsSha256, createHash('sha256').update(normal).digest('hex'), 'presets changed: export again');
  assert.equal(roster.meshSha256, spec.meshSha256);
  assert.equal(roster.specMeshSha256, spec.meshSha256);
  assert.match(roster.glbSha256, /^[0-9a-f]{64}$/);
  assert.match(roster.status, /not uploaded, not in Studio, not walk-tested/);
  assert.equal(roster.id, 'human_caster');
  assert.deepEqual(roster.presets.map(p => p.id), IDS);
  assert.match(roster.blender, /^\d+\.\d+\.\d+/);
  assert.match(roster.gitCommit, /^[0-9a-f]{40}$/);
});

test('45 unique mesh names: every preset has the 15 R15 parts', () => {
  const names = roster.presets.flatMap(p => PARTS.map(part => p.meshes[part]?.meshName));
  assert.equal(names.length, 45);
  assert.equal(new Set(names).size, 45);
  assert.deepEqual(names, IDS.flatMap(id => PARTS.map(part => `${id}__${part}`)));
  assert.equal(roster.meshCount, 45);
  assert.deepEqual(Object.keys(roster.glbVertices).sort(), [...names].sort());
  for (const p of roster.presets) assert.deepEqual(Object.keys(p.meshes).sort(), [...PARTS].sort());
});

test('triangles per part and per preset equal the spec sums and the recipe', () => {
  for (const [i, recipe] of recipes.entries()) {
    const preset = roster.presets[i];
    const base = baseOf(recipe);
    const expected = Object.fromEntries(PARTS.map(p => [p, spec.triangles[base[p]]]));
    const pieces = Object.fromEntries(PARTS.map(p => [p, [base[p]]]));
    for (const name of recipe.addons) {
      expected[hostOf(name)] += spec.triangles[name];
      pieces[hostOf(name)].push(name);
    }
    for (const part of PARTS) {
      assert.equal(preset.meshes[part].triangles, expected[part], `${preset.id} ${part}`);
      assert.deepEqual([...preset.meshes[part].sourcePieces].sort(), pieces[part].sort(), `${preset.id} ${part} pieces`);
      assert.ok(preset.meshes[part].vertices > 0 && roster.glbVertices[preset.meshes[part].meshName] > 0);
    }
    const total = PARTS.reduce((sum, p) => sum + preset.meshes[p].triangles, 0);
    assert.equal(total, recipe.triangles);
    assert.equal(preset.totalTriangles, recipe.triangles);
  }
  assert.deepEqual(roster.presets.map(p => p.totalTriangles), [22732, 22732, 21642]);
});

test('caps: 24,000 per character, 9,800 mage triangles, 4,000 per piece, 20,000 per mesh, 20 MB per file', () => {
  const {limits} = roster;
  assert.equal(limits.maxTrianglesPerCharacter, spec.budgets.maxTrianglesCharacter);
  assert.equal(limits.maxMageTriangles, spec.budgets.maxTrianglesMagePieces);
  assert.equal(limits.maxTrianglesPerPiece, spec.budgets.maxTrianglesPerPiece);
  assert.equal(limits.maxTrianglesPerMesh, 20000);
  assert.equal(limits.maxFileBytes, 20000000);
  assert.ok(roster.fileBytes <= limits.maxFileBytes);
  assert.ok(roster.maxTrianglesPerMesh.triangles < limits.maxTrianglesPerMesh);
  for (const [i, recipe] of recipes.entries()) {
    const preset = roster.presets[i];
    const mage = recipe.addons.filter(n => n.startsWith('Mage_')).map(n => spec.triangles[n]);
    assert.equal(preset.mageTriangles, mage.reduce((a, b) => a + b, 0));
    assert.ok(preset.mageTriangles <= limits.maxMageTriangles);
    assert.ok(Math.max(...mage) <= limits.maxTrianglesPerPiece);
    assert.ok(preset.totalTriangles <= limits.maxTrianglesPerCharacter);
    for (const part of PARTS) assert.ok(preset.meshes[part].triangles <= limits.maxTrianglesPerMesh);
  }
});

test('one body for all presets, and every attachment BuildRoster needs', () => {
  const body = p => Object.fromEntries(PARTS.map(part => [part, [p.meshes[part].bodyPartSizeStuds, p.meshes[part].attachmentsRelativeToCentre]]));
  for (const p of roster.presets.slice(1)) assert.deepEqual(body(p), body(roster.presets[0]), p.id);
  const joints = [['Waist', 'LowerTorso', 'UpperTorso'], ['Neck', 'UpperTorso', 'Head'], ['LeftShoulder', 'UpperTorso', 'LeftUpperArm'],
    ['LeftElbow', 'LeftUpperArm', 'LeftLowerArm'], ['LeftWrist', 'LeftLowerArm', 'LeftHand'], ['RightShoulder', 'UpperTorso', 'RightUpperArm'],
    ['RightElbow', 'RightUpperArm', 'RightLowerArm'], ['RightWrist', 'RightLowerArm', 'RightHand'], ['LeftHip', 'LowerTorso', 'LeftUpperLeg'],
    ['LeftKnee', 'LeftUpperLeg', 'LeftLowerLeg'], ['LeftAnkle', 'LeftLowerLeg', 'LeftFoot'], ['RightHip', 'LowerTorso', 'RightUpperLeg'],
    ['RightKnee', 'RightUpperLeg', 'RightLowerLeg'], ['RightAnkle', 'RightLowerLeg', 'RightFoot']];
  const atts = part => roster.presets[0].meshes[part].attachmentsRelativeToCentre;
  for (const [joint, parent, child] of joints) {
    assert.ok(atts(parent)[`${joint}RigAttachment`], `${joint} on ${parent}`);
    assert.ok(atts(child)[`${joint}RigAttachment`], `${joint} on ${child}`);
  }
  assert.ok(atts('LowerTorso').RootRigAttachment);
  for (const p of roster.presets) {
    assert.ok(p.hipHeightStuds > 0 && p.hipHeightStuds < 20);
    assert.ok(p.largestJointGapStuds.studs <= 0.05, `${p.id} joint gap`);
    assert.ok(p.orientationCheck.leftArmIsRobloxNegativeX && p.orientationCheck.faceFrontIsRobloxNegativeZ);
  }
});

test('the colours in the GLB are the colourway, skin, hair and iron: none of the old accents', () => {
  const forbidden = ['Wine', 'Glow', 'Rune', 'Bone'].map(rgbOf);
  const near = (a, b) => a.every((v, i) => Math.abs(v - b[i]) <= 1);
  for (const [i, preset] of roster.presets.entries()) {
    const way = manifest.colourways.ways[recipes[i].colourway];
    assert.deepEqual(preset.colourwayColours8bit, {base: rgbOf(way.base), shade: rgbOf(way.shade), trim: rgbOf(way.trim)}, preset.id);
    for (const rgb of Object.values(preset.colourwayColours8bit)) assert.ok(preset.decodedColours8bit.some(c => near(c, rgb)), `${preset.id} ${rgb}`);
    for (const c of preset.decodedColours8bit) {
      assert.ok(preset.expectedColours8bit.some(e => near(c, e)), `${preset.id}: ${c} is not expected`);
      assert.ok(!forbidden.some(f => near(c, f)), `${preset.id}: ${c} is an old accent`);
    }
  }
});

test('custom normals of the hat and the plain robe survive the export', () => {
  const pieces = new Set(roster.normalCheck.map(n => n.piece));
  for (const piece of ['Mage_Hat_Wizard', 'Mage_Robe_Plain_Torso', 'Mage_Robe_Plain_Skirt']) assert.ok(pieces.has(piece), piece);
  for (const n of roster.normalCheck) {
    assert.ok(n.importedVsSourceMaxDeg < 1, `${n.preset} ${n.piece}`);
    assert.ok(n.sourceCustomVsSmoothVertexMeanDeg > 1, `${n.piece}: the check would not notice lost normals`);
  }
});
