import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const elf = JSON.parse(text('assets/specs/characters-hero-elf-m-v1.json'));
const weaponDefs = text('src/shared/Eldoria/WeaponDefs.luau');
const picks = elf.kit.presetPicks;
const presets = elf.recipes.slice(1);
const slot = name => elf.kit.slots.find(s => s.slot === name);
const tris = Object.fromEntries(elf.modules.map(m => [`${m.style}.${m.r15Part}`, m.triangles]));

test('male elf kit: hero_elf_m_v1 keeps its pieces and triangle counts', () => {
  assert.deepEqual(picks.hero_elf_m_v1, {head: 'circlet', torso: 'leaf', shins: 'elf_greaves', footwear: 'elf_boots'});
  assert.equal(elf.recipes[0].triangles, 28548);
  assert.deepEqual(['elf_man.Head', 'elf_hair.Head', 'elf_circlet.Head', 'elf_gorget.UpperTorso', 'elf_cuirass.UpperTorso', 'elf_pauldrons.LeftUpperArm',
    'elf_bracers.LeftLowerArm', 'elf_skirt.LowerTorso', 'elf_tassets.LowerTorso', 'elf_belt.LowerTorso'].map(k => tris[k]),
  [2900, 3952, 592, 936, 1456, 1088, 704, 1184, 312, 456]);
});

test('male elf kit: 80 combinations', () => {
  assert.equal(elf.kit.combinations, 80);
});

test('male elf outfits: five coupled outfits without a shared piece, each dresses the same parts; the four woodland sets are worn twice, leaf by hero v1 only', () => {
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

test('male elf heads: hair and headgear are one coupled slot, each option is worn twice', () => {
  const h = slot('head');
  assert.ok(h.coupled);
  assert.deepEqual(h.options.map(o => o.option), ['circlet', 'hood', 'tied', 'braids']);
  for (const o of h.options) assert.equal(presets.filter(r => picks[r.id].head === o.option).length, 2, o.option);
});

test('male elf triangle allotments: the sum of the heaviest options stays below 30000', () => {
  const m = elf.qa.kitQa.triangleMaximum;
  assert.equal(m.maximum, m.fixed + Object.values(m.bySlot).reduce((n, r) => n + Math.max(...Object.values(r)), 0));
  assert.ok(m.maximum <= 30000);
  for (const n of Object.values(m.bySlot.head)) assert.ok(n <= m.bySlot.head.circlet);
  for (const [o, n] of Object.entries(m.bySlot.torso)) assert.ok(n <= 8732, `${o}: ${n}`);
});

test('male elf presets: skin and hair vary, weapons exist and are one-handed, checks are clean', () => {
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

test('male elf back pieces: no hair or hood touches quiver, strap, half cloak or leaf cloak; caps are the measured maxima', () => {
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

test('male elf kit checks: nothing below is seen or pokes through, the lowered visibility floor is named', () => {
  const q = elf.qa.kitQa;
  assert.equal(q.visibility.lowerLayerSeen, 0);
  for (const v of Object.values(q.bodyPokes)) assert.equal(v.poking, 0);
  for (const v of Object.values(q.layerPokes)) assert.deepEqual(v, []);
  assert.deepEqual(elf.qa.relaxedVisibility.map(r => [r.style, r.minVisibleFraction]), [['elf_hood_hair', 0.08]]);
  assert.ok(elf.qa.notChecked.some(n => n.includes('leaf tails')));
});
