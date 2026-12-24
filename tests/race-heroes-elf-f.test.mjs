import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const spec = json('assets/specs/characters-hero-elf-f-v1.json');
const b = spec.bodyTypes.hero_elf_f;
const low = p => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] - b.scaledSizesStuds[p][1] / 2;
const sole = low('LeftFoot');
const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);

test('female elf hero: leg and arm lengths are those of a slim adult human, unlike the first draft', () => {
  const h = b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole;
  within(h, 5.47, 5.53, 'skull top');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), elbow = joint(`${s}LowerArm`, `${s}Elbow`), wrist = joint(`${s}Hand`, `${s}Wrist`);
    within(hip, 2.77, 2.83, 'hip joint');
    within(knee, 1.55, 1.62, 'knee');
    within(shoulder, 4.25, 4.31, 'shoulder joint');
    within((shoulder - wrist) / hip, 0.56, 0.63, 'arm without hand / leg');
    within((elbow - wrist) / (shoulder - elbow), 0.74, 0.86, 'forearm / upper arm');
  }
  const tips = low('LeftHand') - sole; // the open hand
  within(joint('LeftUpperArm', 'LeftShoulder') - tips, 2.37, 2.47, 'arm with the open hand');
  assert.ok(tips > joint('LeftLowerLeg', 'LeftKnee') + 0.2, 'finger tips end above the knee');
});

test('female elf hero: head is smaller than in the first draft and she keeps adult head-to-body proportions', () => {
  within(b.scalesByPart.Head[1] / 0.89, 0.93, 0.97, 'head scale against the first draft');
  within(5.5 / b.scaledSizesStuds.Head[1], 4.8, 6, 'body height in head meshes (the mesh includes the neck)');
  assert.deepEqual(b.scalesByPart.LeftHand, [1, 1, 1]);
});

test('female elf hero: collar and plates follow the raised shoulder and leave no torso skin open', () => {
  const c = spec.qa.chestCoverage;
  const pivot = b.scaledAttachmentsStuds.UpperTorso.LeftShoulderRigAttachment[1] / b.scalesByPart.UpperTorso[1];
  within(c.shoulderPivotY - pivot, -0.05, 0.05, 'recorded shoulder pivot against the rig');
  for (const edge of [c.gorgetLowerEdgeY.front, c.gorgetLowerEdgeY.back]) {
    assert.ok(edge < c.cuirassTopY, `collar point ${edge} reaches over the cuirass edge ${c.cuirassTopY}`);
  }
  assert.ok(c.gorgetLowerEdgeY.sides < c.lowestSkinY.UpperTorso);
});

test('female elf hero: the uploaded model has the old proportions and is marked as superseded', () => {
  const ids = json('assets/catalog/models/characters-hero-elf-f-v1.json').ids;
  assert.equal(ids.find(i => i.id === '139438365208573').state, 'superseded');
});

// --------------------------------------------------------------------------- kit: outfits, heads, presets (hero_elf_kit.py with her own tables)
const elf = spec;
const weaponDefs = fs.readFileSync(new URL('../src/shared/Eldoria/WeaponDefs.luau', import.meta.url), 'utf8');
const picks = elf.kit.presetPicks;
const presets = elf.recipes.slice(1);
const slot = name => elf.kit.slots.find(s => s.slot === name);
const tris = Object.fromEntries(elf.modules.map(m => [`${m.style}.${m.r15Part}`, m.triangles]));

test('female elf kit: hero_elf_f_v1 keeps its pieces and triangle counts', () => {
  assert.deepEqual(picks.hero_elf_f_v1, {head: 'circlet', torso: 'leaf', shins: 'elf_greaves', footwear: 'elf_boots'});
  assert.equal(elf.recipes[0].triangles, 28660);
  assert.deepEqual(['elf_woman.Head', 'elf_hair_f.Head', 'elf_circlet.Head', 'elf_gorget.UpperTorso', 'elf_cuirass.UpperTorso', 'elf_pauldrons.LeftUpperArm',
    'elf_bracers.LeftLowerArm', 'elf_skirt.LowerTorso', 'elf_tassets.LowerTorso', 'elf_belt.LowerTorso'].map(k => tris[k]),
  [2996, 3968, 592, 936, 1456, 1088, 704, 1184, 312, 456]);
});

test('female elf outfits: seen level from all sides no torso skin shows up to the neck base in any of the five outfits', () => {
  const o = elf.qa.chestCoverage.outfits;
  assert.deepEqual(Object.keys(o).sort(), ['barkwarden', 'leaf', 'leafweave', 'moonweave', 'strider']);
  assert.equal(o.leaf.preset, 'hero_elf_f_v1');
  for (const [name, r] of Object.entries(o)) {
    assert.equal(picks[r.preset].torso, name);
    assert.equal(r.raysSkin, 0, name);
    assert.ok(r.raysGarment + r.raysClothBody > 2300, `${name}: rays`);
    assert.ok(r.raysGarment > 0.8 * (r.raysGarment + r.raysClothBody), `${name}: garment share`);
  }
});

test('female elf kit: her own hair colour in every head, no head and outfit combination twice', () => {
  for (const m of elf.modules.filter(m => m.category === 'hair' || /^elf_(hair|hood_hair|tied_hair|braids)/.test(m.style))) {
    assert.ok(m.materials.includes('ElfH_HairAuburn') && !m.materials.includes('ElfH_Hair') && !m.materials.includes('ElfH_HairDark'), m.id);
  }
  assert.equal(new Set(presets.map(r => `${picks[r.id].head}|${picks[r.id].torso}`)).size, 8);
  assert.equal(elf.kit.combinations, 80);
});

test('female elf outfits: five coupled outfits without a shared piece, each dresses the same parts; the four woodland sets are worn twice, leaf by hero v1 only', () => {
  const t = slot('torso');
  assert.ok(t.coupled);
  assert.deepEqual(t.options.map(o => o.option), ['leaf', 'leafweave', 'strider', 'moonweave', 'barkwarden']);
  assert.ok(!elf.modules.some(m => /^(ranger|mage|guard)_/.test(m.style)), 'the old human-looking sets are gone');
  const all = t.options.flatMap(o => o.styles);
  assert.equal(new Set(all).size, all.length);
  for (const o of t.options) {
    const parts = new Set(Object.keys(o.modules).map(k => k.split('.')[0]));
    for (const p of ['UpperTorso', 'LowerTorso', 'LeftUpperArm', 'RightUpperArm', 'LeftLowerArm', 'RightLowerArm']) assert.ok(parts.has(p), `${o.option} ${p}`);
    assert.equal(presets.filter(r => picks[r.id].torso === o.option).length, o.option === 'leaf' ? 0 : 2, o.option); // leaf: hero v1 only
  }
});

test('female elf heads: hair and headgear are one coupled slot, each option is worn twice', () => {
  const h = slot('head');
  assert.ok(h.coupled);
  assert.deepEqual(h.options.map(o => o.option), ['circlet', 'hood', 'tied', 'braids']);
  for (const o of h.options) assert.equal(presets.filter(r => picks[r.id].head === o.option).length, 2, o.option);
});

test('female elf triangle allotments: the sum of the heaviest options stays below 30000', () => {
  const m = elf.qa.kitQa.triangleMaximum;
  assert.equal(m.maximum, m.fixed + Object.values(m.bySlot).reduce((n, r) => n + Math.max(...Object.values(r)), 0));
  assert.ok(m.maximum <= 30000);
  for (const n of Object.values(m.bySlot.head)) assert.ok(n <= m.bySlot.head.circlet);
  for (const x of ['elf_hair_f.Head', 'elf_braids.Head', 'elf_tied_hair.Head', 'elf_hood_hair.Head']) assert.ok(tris[x] <= 4000, x);
  for (const [o, n] of Object.entries(m.bySlot.torso)) assert.ok(n <= 8732, `${o}: ${n}`);
});

test('female elf presets: skin and hair vary, weapons exist and are one-handed, checks are clean', () => {
  assert.equal(presets.length, 8);
  assert.deepEqual([...new Set(presets.map(r => r.skinTone))].sort(), Object.keys(elf.skinTones).sort());
  for (const name of ['shins', 'footwear']) assert.equal(new Set(presets.map(r => picks[r.id][name])).size, slot(name).options.length, name);
  assert.equal(new Set(presets.map(r => JSON.stringify(r.colours.recolor))).size, 8);
  for (const r of elf.recipes) {
    assert.match(weaponDefs, new RegExp(`id = "${r.weaponId}",[^}]*?hands = 1,`), r.id);
    assert.equal(r.twoHanded, false);
    assert.ok(elf.qa.pokeCheck[r.id].every(x => x.poking === 0), r.id);
    assert.deepEqual(elf.qa.layerQa[r.id].pokes, [], r.id);
    for (const e of Object.values(elf.qa.layerQa[r.id].eyes)) assert.ok(e.visibleFraction >= 0.3, r.id);
  }
});

test('female elf back pieces: no hair or hood touches quiver, strap, half cloak or leaf cloak; caps are the measured maxima', () => {
  const p = elf.qa.kitQa.pairs, c = elf.qa.crossQa;
  const head = slot('head').options.flatMap(o => o.styles);
  const pairs = [...p.overlaps, ...c.overlaps];
  for (const back of ['strider_quiver', 'strider_strap', 'strider_halfcloak', 'barkwarden_cloak']) {
    assert.ok(!pairs.some(o => o.styles.includes(back) && o.styles.some(s => head.includes(s))), back);
  }
  const combos = new Set(elf.qa.kitQa.combinations.filter(x => x.group === 'cross').map(x => `${x.picks.head}|${x.picks.torso}`));
  assert.equal(combos.size, 20, 'every head is built with every outfit');
  const worst = (rows, key, k) => Math.max(...rows.filter(o => key(o) === k).map(o => o.triangles));
  const pair = o => [...o.styles, o.scope].join('|'), style = o => o.styles.join('|');
  for (const a of p.allowed) assert.ok(a.reason && a.capPerModulePair === worst(p.overlaps, pair, pair(a)), pair(a));
  for (const a of c.allowed) assert.ok(a.reason && a.capPerModulePair === worst(c.overlaps, style, style(a)), style(a));
});

test('female elf kit checks: nothing below is seen or pokes through, the lowered visibility floor is named', () => {
  const q = elf.qa.kitQa;
  assert.equal(q.visibility.lowerLayerSeen, 0);
  for (const v of Object.values(q.bodyPokes)) assert.equal(v.poking, 0);
  for (const v of Object.values(q.layerPokes)) assert.deepEqual(v, []);
  assert.deepEqual(elf.qa.relaxedVisibility.map(r => [r.style, r.minVisibleFraction]), [['elf_hood_hair', 0.08]]);
  assert.ok(elf.qa.notChecked.some(n => n.includes('leaf tails')));
});
