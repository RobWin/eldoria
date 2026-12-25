import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const orc = json('assets/specs/characters-race-heroes-v1.json');
const b = orc.bodyTypes.hero_orc;
const edge = (p, k) => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] + k * b.scaledSizesStuds[p][1] / 2;
const sole = edge('LeftFoot', -1);
const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);

test('orc hero proportions: longer legs, high shoulders, long arms, unchanged height and head', () => {
  within(b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole, 5.48, 5.52, 'skull top');
  assert.equal(b.scalesByPart.Head.join(), '1.04,1.04,1.04');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), tips = edge(`${s}Hand`, -1) - sole;
    within(hip, 2.50, 2.56, 'hip joint (first draft 2.19)');
    within(knee / hip, 0.55, 0.60, 'knee / hip height');
    within(shoulder, 3.97, 4.03, 'shoulder joint (first draft 3.86)');
    within(shoulder - tips, 2.25, 2.35, 'arm with hand (first draft 2.40)');
    within(tips, 1.67, 1.74, 'finger tips');
    assert.equal(b.scalesByPart[`${s}Hand`].join(), '1,1,1');
    assert.ok(edge(`${s}UpperArm`, 1) < edge('Head', -1) + 0.06, 'the deltoid stays at the level of the neck, below the chin');
  }
});

test('orc hero stays broad: torso and limb widths of the first draft', () => {
  assert.ok(b.scaledSizesStuds.UpperTorso[0] >= 2.2, `torso ${b.scaledSizesStuds.UpperTorso[0]}`);
  // first draft: arm box 0.857 (its lean axis reached higher), deltoid 0.78, thigh 0.72
  assert.ok(b.scaledSizesStuds.LeftUpperArm[0] >= 0.84 && b.scaledSizesStuds.LeftUpperLeg[0] >= 0.72);
});

test('orc hero armour: caps are the measured maxima, no unresolved shoulder ball, layer checks are not empty', () => {
  const c = orc.qa.crossQa, p = orc.qa.kitQa.pairs;
  for (const a of c.allowed) {
    const key = a.styles.join('|');
    assert.equal(a.capPerModulePair, Math.max(...c.overlaps.filter(o => o.styles.join('|') === key).map(o => o.triangles)), key);
  }
  for (const a of p.allowed) {
    const key = [...a.styles, a.scope].join('|');
    assert.equal(a.capPerModulePair, Math.max(...p.overlaps.filter(o => [...o.styles, o.scope].join('|') === key).map(o => o.triangles)), key);
  }
  assert.deepEqual(orc.qa.moduleErrors, []);
  assert.deepEqual(orc.qa.unresolvedFailures, []);
  for (const style of ['hero_mantle', 'hero_harness']) { // hand-shaped, without the displacement fit
    const row = Object.entries(orc.qa.layerQa.hero_orc_v1.verified).find(([k]) => k.startsWith(style));
    assert.ok(row && row[1].verified > 0, style);
  }
});

test('orc hero sidecar: the uploaded model with the old proportions is superseded', () => {
  const id = json('assets/catalog/models/characters-race-heroes-v1.json').ids.find(i => i.id === '118555624790828');
  assert.equal(id.state, 'superseded');
});

const presets = orc.recipes.slice(1);
const slot = name => orc.kit.slots.find(s => s.slot === name);

test('orc presets: eight distinct named rows with stable ids, only options of the slot table', () => {
  assert.equal(orc.recipes[0].id, 'hero_orc_v1');
  assert.deepEqual(presets.map(r => r.id), ['orc_ironjaw_v1', 'orc_redcrest_v1', 'orc_topknot_v1', 'orc_pitfighter_v1',
    'orc_scout_v1', 'orc_frostfang_v1', 'orc_bronzeguard_v1', 'orc_brawler_v1']);
  assert.equal(new Set(orc.recipes.map(r => r.name)).size, 9);
  const picks = presets.map(r => orc.kit.presetPicks[r.id]);
  assert.equal(new Set(picks.map(p => JSON.stringify(p))).size, 8);
  for (const p of picks) for (const [name, option] of Object.entries(p)) assert.ok(slot(name).options.some(o => o.option === option), `${name}=${option}`);
  for (const name of ['headgear', 'face', 'torso', 'shins', 'footwear']) {
    const worn = name === 'torso' ? [orc.kit.presetPicks.hero_orc_v1, ...picks] : picks; // the war-leader wears cuirass_horn
    assert.equal(new Set(worn.map(p => p[name])).size, slot(name).options.length, `every ${name} option is worn by a preset`);
  }
  const tones = new Set(presets.map(r => r.skinTone));
  assert.ok(tones.size >= 2 && tones.size <= 3);
  for (const r of orc.recipes) {
    assert.ok(r.twoHanded && r.triangles <= 30000, r.id);
    assert.ok(orc.qa.pokeCheck[r.id].every(x => x.poking === 0), r.id);
    assert.deepEqual(orc.qa.layerQa[r.id].pokes, [], r.id);
    for (const e of Object.values(orc.qa.layerQa[r.id].eyes)) assert.ok(e.visibleFraction >= 0.3, r.id);
  }
});

test('orc face scars: grooves only, cut inward, all heads are variants of one skull and share its garments', () => {
  const g = orc.qa.faceGrooves;
  assert.deepEqual(Object.keys(g.byHead).sort(), ['body.Head.brute_scar_claw', 'body.Head.brute_scar_slash']);
  for (const rows of Object.values(g.byHead)) for (const r of rows) {
    assert.ok(r.maxOutsideStuds <= g.vertexToleranceStuds && r.maxSkinFaceOutsideStuds <= g.skinFaceToleranceStuds);
    assert.ok(r.shallowestGrooveStuds >= g.minRecessStuds);
  }
  assert.ok(!orc.modules.some(m => /^(scar|paint)_/.test(m.style)), 'no raised marks');
  for (const m of orc.modules.filter(m => m.r15Part === 'Head' && m.kind !== 'body')) assert.equal(m.bodyStyle, 'brute', m.id);
  const size = id => orc.modules.find(m => m.id === id).bboxSizeStuds;
  for (const id of Object.keys(g.byHead)) assert.deepEqual(size(id), size('body.Head.brute'));
});

test('orc kit coverage: groups in full, every cross-group option pair, triangle maximum from the slot maxima', () => {
  const q = orc.qa.kitQa;
  assert.deepEqual(q.coverage.byGroup, {legs: 9, head: 15, torso: 6, cross: q.combinations.filter(c => c.group === 'cross').length});
  const group = Object.fromEntries(orc.kit.slots.map(s => [s.slot, s.group ?? 'legs']));
  const open = orc.kit.slots.filter(s => s.open);
  const crossed = q.combinations.filter(c => c.group === 'cross').map(c => c.picks);
  let pairs = 0;
  for (const [i, a] of open.entries()) for (const b of open.slice(i + 1)) {
    if (group[a.slot] === group[b.slot]) continue;
    for (const x of a.options) for (const y of b.options) {
      pairs += 1;
      assert.ok(crossed.some(p => (p[a.slot] ?? 'none') === x.option && (p[b.slot] ?? 'none') === y.option), `${x.option} + ${y.option}`);
    }
  }
  assert.equal(pairs, q.coverage.crossGroupOptionPairs);
  const t = q.triangleMaximum;
  assert.equal(t.maximum, t.fixed + Object.values(t.bySlot).reduce((n, r) => n + Math.max(...Object.values(r)), 0));
  assert.ok(t.maximum <= 30000 && t.maximum >= Math.max(...q.combinations.map(c => c.triangles)));
});

test('orc shoulders: no arm skin shows under any shoulder piece, bare shoulders and bare chests are closed and really bare', () => {
  const s = orc.qa.kitQa.shoulderSkin;
  assert.deepEqual(Object.keys(s), slot('torso').options.map(o => `kit-torso-${o.option}`));
  const covered = {cuirass_horn: ['Left'], cuirass_leather: ['Left', 'Right'], bare_chains: ['Left'], ring_fur: ['Left', 'Right'], warlord: ['Left', 'Right']};
  for (const [option, sides] of Object.entries(covered)) {
    const rows = s[`kit-torso-${option}`];
    for (const side of sides) assert.ok(rows.some(r => r.part === `${side}UpperArm` && r.zone && r.checkedFaces > 0), `${option} ${side}`);
    assert.ok(rows.every(r => r.visibleFaces === 0), option);
  }
  // the torso flank under the shoulder piece is judged for every outfit that covers the chest
  for (const option of ['cuirass_horn', 'cuirass_leather', 'warlord']) {
    assert.ok(s[`kit-torso-${option}`].some(r => r.part === 'UpperTorso' && r.zone && r.checkedFaces > 0), option);
  }
  const bare = option => s[`kit-torso-${option}`].filter(r => r.zone === null);
  assert.deepEqual(bare('cuirass_open').map(r => r.part), ['LeftUpperArm', 'RightUpperArm']);
  assert.deepEqual(bare('bare_chains').map(r => r.part), ['RightUpperArm', 'UpperTorso']);
  assert.deepEqual(bare('ring_fur').map(r => r.part), ['UpperTorso']);
  for (const option of ['cuirass_horn', 'cuirass_leather', 'warlord']) assert.deepEqual(bare(option), []);
  for (const o of slot('torso').options) for (const r of bare(o.option)) {
    assert.ok(r.rays > 0 && r.backFacesSeen === 0 && (r.bareArmSeen ?? r.bareTorsoSeen) > 0, `${o.option} ${r.part}`);
  }
  const pieces = ['hero_pauldron', 'leather_pauldron', 'spiked_pauldron', 'fur_shoulders', 'warlord_pauldrons'];
  assert.ok(!orc.qa.crossQa.allowed.some(a => a.styles.some(x => pieces.includes(x))), 'shoulder pairs are in the kit pair table');
  for (const piece of pieces) {
    const pairs = orc.qa.kitQa.pairs.overlaps.filter(o => o.styles.includes(piece));
    for (const pose of ['standing', 'bent']) assert.ok(pairs.some(o => o.pose === pose), `${piece} ${pose}`);
  }
});

test('orc outfits: four coupled outfits, nothing shared between them, each worn by a preset, cuirass presets unchanged', () => {
  const t = slot('torso');
  assert.ok(t.coupled);
  const styles = Object.fromEntries(t.options.map(o => [o.option, o.styles.map(x => x.split(':')[0])]));
  const kinds = ['cuirass_horn', 'bare_chains', 'ring_fur', 'warlord'];
  for (const [i, a] of kinds.entries()) for (const b of kinds.slice(i + 1)) {
    assert.deepEqual(styles[a].filter(x => styles[b].includes(x)), [], `${a} / ${b}`);
  }
  for (const o of t.options) {
    const parts = new Set(Object.keys(o.modules).map(k => k.split('.')[0]));
    for (const p of ['UpperTorso', 'LowerTorso', 'LeftLowerArm', 'RightLowerArm']) assert.ok(parts.has(p), `${o.option} dresses ${p}`);
  }
  const worn = Object.values(orc.kit.presetPicks).map(p => p.torso);
  assert.deepEqual(['bare_chains', 'ring_fur', 'warlord'].map(o => worn.filter(w => w === o).length), [2, 2, 2]);
  // triangle counts of the build before the outfits existed, minus 4: the fur mantle has 1348 instead of 1352
  const tris = Object.fromEntries(orc.recipes.map(r => [r.id, r.triangles]));
  assert.deepEqual([tris.hero_orc_v1, tris.orc_scout_v1, tris.orc_brawler_v1], [28948, 29168, 25658]);
});

test('orc kit: the nine shin and footwear pairs keep the caps of the first kit slice', () => {
  const caps = Object.fromEntries(orc.qa.kitQa.pairs.allowed.map(a => [[...a.styles, a.scope].join('|'), a.capPerModulePair]));
  const first = {'boots|boots|cross': 77, 'hero_boots|hero_boots|cross': 74, 'boots|hero_legs|cross': 63, 'hero_boots|hero_legs|cross': 62,
    'foot_wraps|hero_legs|cross': 69, 'boots|hero_legs|same': 102, 'hero_boots|hero_legs|same': 101, 'hero_greaves|hero_legs|same': 180,
    'hero_legs|hero_splints|same': 110, 'boots|hero_greaves|same': 112, 'hero_boots|hero_greaves|same': 102, 'boots|hero_splints|same': 251,
    'hero_boots|hero_splints|same': 206, 'hero_greaves|hero_legs|cross': 132, 'hero_legs|hero_splints|cross': 75};
  for (const [k, v] of Object.entries(first)) assert.equal(caps[k], v, k);
});

test('fur: pelts are many small locks in three distinct shades per preset, inside the module and outfit budgets', () => {
  const dwarf = json('assets/specs/characters-hero-dwarf-v1.json');
  const pelts = {fur_shoulders: 150, fur_cuffs: 40, fur_skirt: 80, hero_mantle: 150, ranger_mantle: 120, ranger_furs: 80, ranger_coat: 45};
  const mats = ['OrcV_Fur_Under', 'OrcV_Fur_Grey', 'OrcV_Fur_Tip'];
  const seen = new Set();
  for (const spec of [orc, dwarf]) {
    for (const m of spec.modules.filter(m => m.style in pelts)) {
      seen.add(m.style);
      for (const x of mats) assert.ok(m.materials.includes(x), `${m.id} ${x}`);
      assert.ok(m.materials.length <= 6 && m.triangles <= 1500 && m.triangles >= 6 * pelts[m.style], m.id);
    }
    for (const r of spec.recipes) {
      const to = mats.map(x => r.colours.recolor[x]);
      if (!to[1]) { assert.ok(!to[0] && !to[2], `${r.id}: shades without a pelt colour`); continue; }
      assert.equal(to[0].to, `${to[1].to}_Under`, r.id);
      assert.equal(to[2].to, `${to[1].to}_Tip`, r.id);
      const [u, mid, tip] = to.map(x => x.srgb.reduce((n, c) => n + c, 0));
      assert.ok(mid - u >= 18 && tip - mid >= 18, `${r.id}: ${u} ${mid} ${tip}`);
    }
  }
  assert.deepEqual([...seen].sort(), Object.keys(pelts).sort());
  assert.ok(orc.qa.kitQa.triangleMaximum.maximum <= 29896 && dwarf.qa.kitQa.triangleMaximum.maximum <= 29926);
});
