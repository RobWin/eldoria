import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const dwarf = json('assets/specs/characters-hero-dwarf-v1.json');
const b = dwarf.bodyTypes.hero_dwarf;
const low = p => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] - b.scaledSizesStuds[p][1] / 2;
const sole = low('LeftFoot');
const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);

test('dwarf hero proportions: longer legs, shorter arms, smaller head at unchanged height', () => {
  within(b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole, 4.55, 4.61, 'skull top');
  within(b.scalesByPart.Head[1] / 1.02, 0.90, 0.94, 'head against the first draft');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), elbow = joint(`${s}LowerArm`, `${s}Elbow`), wrist = joint(`${s}Hand`, `${s}Wrist`);
    within(hip, 1.90, 1.96, 'hip joint');
    within(knee / hip, 0.55, 0.61, 'knee / hip height');
    within(shoulder, 3.07, 3.14, 'shoulder joint');
    within((shoulder - wrist) / hip, 0.60, 0.68, 'arm without hand / leg (first draft 0.90)');
    within((elbow - wrist) / (shoulder - elbow), 0.80, 0.95, 'forearm / upper arm');
    within(low(`${s}Hand`) - sole, 1.27, 1.34, 'finger tips');
    assert.ok(low(`${s}Hand`) - sole > knee + 0.1, 'finger tips end above the knee');
    assert.equal(b.scalesByPart[`${s}Hand`].join(), '1,1,1');
  }
});

test('dwarf hero stays stocky: shoulders and torso as broad as in the first draft', () => {
  assert.ok(b.scaledSizesStuds.UpperTorso[0] > 2.4);
  assert.ok(b.scaledSizesStuds.UpperTorso[0] / 4.58 > 0.5, 'torso width / body height');
  assert.ok(b.scaledSizesStuds.LeftUpperLeg[0] >= 0.74);
});

test('dwarf hero armour: caps are the measured maxima, the beard only touches the collar', () => {
  const c = dwarf.qa.crossQa;
  const worst = styles => Math.max(...c.overlaps.filter(o => o.styles.join('|') === styles.join('|')).map(o => o.triangles));
  for (const a of c.allowed) assert.equal(a.capPerModulePair, worst(a.styles), a.styles.join('|'));
  const p = dwarf.qa.kitQa.pairs;
  assert.ok(!c.overlaps.some(o => o.styles.includes('dwarf_beard')), 'the beard is an open slot: its pairs are in the kit pair table');
  const thane = dwarf.kit.slots.find(s => s.slot === 'torso').options.find(o => o.option === 'thane').styles;
  const beard = p.overlaps.filter(o => o.styles.includes('dwarf_beard') && o.styles.some(x => thane.includes(x)));
  assert.ok(beard.length > 0 && beard.every(o => o.styles.includes('dwarf_gorget') && o.triangles <= 12), JSON.stringify(beard));
  for (const a of p.allowed) {
    const key = [...a.styles, a.scope].join('|');
    assert.equal(a.capPerModulePair, Math.max(...p.overlaps.filter(o => [...o.styles, o.scope].join('|') === key).map(o => o.triangles)), key);
  }
  assert.deepEqual(dwarf.qa.moduleErrors, []);
});

test('dwarf hero sidecar: the uploaded model with the old proportions is superseded', () => {
  const id = json('assets/catalog/models/characters-hero-dwarf-v1.json').ids.find(i => i.id === '133142309539235');
  assert.equal(id.state, 'superseded');
});

test('dwarf hero face: wrinkles are cut into the skin, never raised, and the head stays in budget', () => {
  const g = dwarf.qa.faceGrooves;
  assert.equal(g.grooves, 14);
  assert.ok(g.vertices >= 14 * 8);
  within(g.maxOutsideStuds, 0, 1e-5, 'groove vertex outside the uncut skin');
  within(g.maxSkinFaceOutsideStuds, 0, 0.003, 're-triangulated skin outside the uncut skin');
  within(g.shallowestGrooveStuds, 0.01, 0.03, 'shallowest groove');
  within(g.deepestGrooveStuds, g.shallowestGrooveStuds, 0.03, 'deepest groove');
  assert.ok(dwarf.modules.find(m => m.id === g.module).triangles <= 3000);
  assert.ok(dwarf.recipes[0].triangles <= 30000);
});

test('dwarf faces: the creased head stays the default, the others are cut inward and no heavier', () => {
  const face = dwarf.kit.slots.find(s => s.slot === 'face');
  assert.equal(face.default, 'dwarf_broadnose');
  assert.deepEqual(face.options.map(o => o.option), ['dwarf_broadnose', 'dwarf_face_young', 'dwarf_face_browscar', 'dwarf_face_clawed']);
  const tris = id => dwarf.modules.find(m => m.id === id).triangles;
  const others = dwarf.qa.faceGrooves.otherFaces;
  assert.deepEqual(Object.keys(others).sort(), face.options.slice(1).map(o => `body.Head.${o.option}`).sort());
  for (const [id, g] of Object.entries(others)) {
    within(g.maxOutsideStuds, 0, 1e-5, `${id} outside the uncut skin`);
    within(g.shallowestGrooveStuds, 0.01, 0.04, `${id} shallowest groove`);
    assert.ok(tris(id) <= tris('body.Head.dwarf_broadnose'), id);
  }
  for (const r of dwarf.recipes) assert.equal(r.bodyStyles.Head, 'dwarf_broadnose', r.id);
});

// --------------------------------------------------------------------------- modular kit
const kitSlot = name => dwarf.kit.slots.find(s => s.slot === name);
const presets = dwarf.recipes.slice(1);

test('dwarf kit: hero_dwarf_v1 keeps its first pieces and triangle count', () => {
  assert.deepEqual(dwarf.kit.presetPicks.hero_dwarf_v1, {headgear: 'dwarf_helm', face: 'dwarf_broadnose', beard: 'dwarf_beard', torso: 'thane', legs: 'hero_legs',
    shins: 'hero_greaves', footwear: 'hero_boots'});
  assert.equal(dwarf.recipes[0].triangles, 29542);
  const tris = Object.fromEntries(dwarf.modules.map(m => [`${m.style}.${m.r15Part}`, m.triangles]));
  assert.deepEqual([tris['dwarf_helm.Head'], tris['dwarf_beard.Head'], tris['dwarf_gorget.UpperTorso'], tris['hero_plate.UpperTorso'],
    tris['dwarf_pauldrons.LeftUpperArm']], [1292, 2636, 832, 1368, 1168]);
});

test('dwarf outfits: four coupled outfits without a shared piece, each worn twice by the eight presets, none heavier than the plate', () => {
  const t = kitSlot('torso');
  assert.ok(t.coupled);
  assert.deepEqual(t.options.map(o => o.option), ['thane', 'smith', 'ranger', 'mail']);
  const all = t.options.flatMap(o => o.styles);
  assert.equal(new Set(all).size, all.length, 'no garment is shared between outfits');
  for (const o of t.options) {
    const parts = new Set(Object.keys(o.modules).map(k => k.split('.')[0]));
    for (const p of ['UpperTorso', 'LowerTorso', 'LeftLowerArm', 'RightLowerArm']) assert.ok(parts.has(p), `${o.option} dresses ${p}`);
    assert.equal(parts.has('LeftUpperArm'), o.option !== 'smith', o.option);
    assert.equal(presets.filter(r => dwarf.kit.presetPicks[r.id].torso === o.option).length, 2, o.option);
  }
  const m = dwarf.qa.kitQa.triangleMaximum;
  for (const [slot, first] of [['headgear', 'dwarf_helm'], ['beard', 'dwarf_beard'], ['torso', 'thane']]) {
    for (const [o, n] of Object.entries(m.bySlot[slot])) assert.ok(n <= m.bySlot[slot][first], `${o}: ${n}`);
  }
  assert.equal(m.maximum, m.fixed + Object.values(m.bySlot).reduce((n, r) => n + Math.max(...Object.values(r)), 0));
  assert.ok(m.maximum <= 29926, 'the heaviest character of the plate-only kit');
});

test('dwarf presets: every option is worn, tones and hair vary, checks are clean', () => {
  assert.equal(presets.length, 8);
  for (const name of ['headgear', 'beard', 'torso', 'shins', 'footwear']) {
    assert.deepEqual([...new Set(presets.map(r => dwarf.kit.presetPicks[r.id][name]))].sort(), kitSlot(name).options.map(o => o.option).sort(), name);
  }
  assert.equal(new Set(presets.map(r => r.skinTone)).size, 4);
  assert.ok(new Set(presets.map(r => r.colours.recolor.DwarfH_Beard.to)).size >= 5);
  for (const r of dwarf.recipes) {
    assert.ok(r.twoHanded, r.id);
    assert.ok(dwarf.qa.pokeCheck[r.id].every(x => x.poking === 0), r.id);
    assert.deepEqual(dwarf.qa.layerQa[r.id].pokes, [], r.id);
    for (const e of Object.values(dwarf.qa.layerQa[r.id].eyes)) assert.ok(e.visibleFraction >= 0.3, r.id);
  }
});

test('dwarf shoulders: the smith arms are really bare and closed, no arm skin shows under any shoulder piece', () => {
  const s = dwarf.qa.kitQa.shoulderSkin;
  assert.deepEqual(Object.keys(s), ['kit-torso-thane', 'kit-torso-smith', 'kit-torso-ranger', 'kit-torso-mail']);
  for (const option of ['thane', 'ranger', 'mail']) {
    const rows = s[`kit-torso-${option}`];
    for (const side of ['Left', 'Right']) assert.ok(rows.some(r => r.part === `${side}UpperArm` && r.zone && r.checkedFaces > 50), `${option} ${side}`);
    assert.ok(rows.every(r => r.zone && r.visibleFaces === 0), option);
  }
  for (const rows of [s['kit-torso-smith'], dwarf.qa.skinVisibleInShoulderZone.perInstance.dwarf_forgemaster_v1]) {
    assert.deepEqual(rows.map(r => r.part), ['LeftUpperArm', 'RightUpperArm']);
    for (const r of rows) assert.ok(r.zone === null && r.rays > 4000 && r.backFacesSeen === 0 && r.bareArmSeen > 0.5 * r.rays, r.part);
  }
});

test('dwarf kit checks: every combination inside a group, no lower layer seen, pieces seated, exceptions named', () => {
  const q = dwarf.qa.kitQa;
  assert.equal(q.visibility.lowerLayerSeen, 0);
  for (const v of Object.values(q.bodyPokes)) assert.equal(v.poking, 0);
  for (const v of Object.values(q.layerPokes)) assert.deepEqual(v, []);
  for (const m of q.modules) {
    assert.ok(m.bulkStuds <= m.bulkCapStuds, m.module);
    const off = m.innerSurfaceMaxOffBodyStuds ?? m.deepestVertexOffBodyStuds;
    assert.ok(off <= (m.module.startsWith('dwarf_pauldrons') ? 0.02 : 0), `${m.module} floats over the body`);
  }
  assert.deepEqual(q.detachedPieces.map(d => [d.style, d.allowed]), [['dwarf_beard', 2]]);
  assert.ok(q.pairs.allowed.every(a => a.reason) && dwarf.qa.crossQa.allowed.every(a => a.reason));
});
