import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import test from 'node:test';
import fs from 'node:fs';
import {combinations, composeCaster, loadCasters, picksOf, renderCasterParts, selectCaster, casterStats} from '../tools/caster-compose.mjs';
import {adaptSpec, validateSidecar} from '../tools/model-catalog.mjs';

const data = loadCasters();
const {manifest, spec} = data;
const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8').replace(/\r\n/g, '\n');
const hash = seed => createHash('sha256').update(JSON.stringify({...composeCaster(seed, data), recipeVersion: undefined})).digest('hex').slice(0, 16);

test('same seed gives the same caster, golden seeds', () => {
  assert.deepEqual([1, 7, 42].map(hash), ['a0906f5732cd9931', '4ab7b7418a5da113', '80738cefaa62f899']);
  assert.equal(hash(7), hash(7));
});

test('only body types that passed the mage gates are offered', () => {
  assert.ok(spec.qa.tall.pass);
  for (const body of Object.keys(manifest.bodies)) assert.ok(spec.qa[body]?.pass, `${body} is in the manifest but fails its gates`);
  for (const body of spec.bodyTypes.failing) {
    assert.ok(!Object.hasOwn(manifest.bodies, body), `${body} fails but is offered`);
    assert.ok(spec.qa[body].errors.length > 0);
    assert.ok(spec.unverified.some(u => u.startsWith(`body type ${body} fails`)), body);
  }
  assert.deepEqual([...Object.keys(manifest.bodies), ...spec.bodyTypes.failing].sort(), [...spec.bodyTypes.gated].sort());
});

// The valid loadouts of the manifest: top x outer (only on the tops it lists) x hat x belt.
const loadouts = () => {
  const out = [];
  for (const top of Object.keys(manifest.top)) {
    for (const outer of Object.keys(manifest.outer).filter(o => !manifest.outer[o].tops || manifest.outer[o].tops.includes(top))) {
      for (const hat of Object.keys(manifest.hat)) for (const belt of Object.keys(manifest.belt)) out.push(`top=${top} outer=${outer} hat=${hat} belt=${belt}`);
    }
  }
  return out;
};

test('the gated loadouts of the spec are exactly the valid options of the manifest, both ways', () => {
  const expected = loadouts();
  assert.equal(expected.length, 24);
  for (const body of Object.keys(manifest.bodies)) {
    const gated = spec.qa[body].loadoutNames;
    assert.equal(spec.qa[body].loadoutsGated, gated.length, body);
    for (const name of expected) assert.ok(gated.includes(name), `${body}: manifest loadout ${name} was not gated`);
    for (const name of gated) assert.ok(expected.includes(name), `${body}: gated ${name} is not a manifest loadout`);
  }
});

test('every piece of the manifest options is a mesh of the spec, and every spec piece is an option (both ways)', () => {
  const used = new Set(manifest.familyAddons.male);
  for (const slot of ['top', 'outer', 'hat', 'legwear']) for (const def of Object.values(manifest[slot])) for (const p of def.pieces ?? []) used.add(spec.fits.male[p] ?? spec.headFits.man[p]);
  for (const options of Object.values(manifest.sleeves)) for (const list of Object.values(options)) for (const p of list) used.add(spec.fits.male[p]);
  for (const list of [...Object.values(manifest.footwear), ...Object.values(manifest.belt)]) for (const p of list) used.add(spec.fits.male[p]);
  for (const style of manifest.hairStyle.man.filter(h => h !== 'none')) used.add(spec.headFits.man[style]);
  for (const style of manifest.beard.man.filter(b => b !== 'none')) used.add(`Mage_Beard_${style}`);
  for (const name of used) assert.ok(Number.isFinite(spec.triangles[name]), `option mesh ${name} has no triangles in the spec`);
  const meshes = spec.meshes.map(m => m.name).filter(n => n !== 'Mage_Moustache');  // the moustache only exists inside the merged beard
  for (const name of meshes) assert.ok(used.has(name), `spec mesh ${name} is no option of the manifest`);
  for (const name of used) assert.ok(spec.meshes.some(m => m.name === name) || name === 'Mage_Beard_LongMoustache', `${name} is not a spec mesh`);
});

test('new options carry weight 0 in every old role, the new role is explicit', () => {
  for (const [name, role] of Object.entries(manifest.roles)) {
    if (name === 'wise-wanderer') continue;
    assert.equal(role.weights.top['simple-long'], 0, name);
    assert.equal(role.weights.hat['wizard-pointed'], 0, name);
    assert.ok(role.weights.top['robe-long'] > 0, name);
  }
  const w = manifest.roles['wise-wanderer'].weights;
  assert.deepEqual([w.top['robe-long'], w.hat.none, w.hat.cowl, w.outer['over-sleeves'], w.outer['cloak-ragged'], w.beard.none], [0, 0, 0, 0, 0, 0]);
  assert.ok(w.top['simple-long'] > 0 && w.hat['wizard-pointed'] > 0 && w.beard.Long > 0 && w.beard.LongMoustache > 0);
});

test('the heaviest WORN loadout is within the mage budget, not the sum of all pieces', () => {
  const tri = name => spec.triangles[name];
  let heaviest = 0;
  for (const label of loadouts()) {
    const o = Object.fromEntries(label.split(' ').map(x => x.split('=')));
    const names = [...manifest.familyAddons.male, ...manifest.top[o.top].pieces, ...Object.values(manifest.sleeves[o.top])[0], ...manifest.legwear['under-robe'].pieces,
      ...manifest.outer[o.outer].pieces ?? [], ...manifest.hat[o.hat].pieces ?? [], ...manifest.footwear.slippers, ...manifest.belt[o.belt]].map(p => spec.fits.male[p] ?? spec.headFits.man[p] ?? p);
    names.push('Mage_Hair_Sides', 'Mage_Beard_LongMoustache');
    heaviest = Math.max(heaviest, names.reduce((a, n) => a + tri(n), 0));
  }
  assert.ok(heaviest <= spec.budgets.maxTrianglesMagePieces, `${heaviest} worn mage triangles`);
  assert.ok(spec.triangles.Mage_Hat_Wizard <= 1328, `hat ${spec.triangles.Mage_Hat_Wizard} triangles`);
  const sumAll = spec.meshes.filter(m => m.name !== 'Mage_Beard_LongMoustache').reduce((a, m) => a + m.triangles, 0);
  assert.ok(sumAll > spec.budgets.maxTrianglesMagePieces, 'the sum of every piece is above the worn cap by design');
});

test('200 seeds: valid, within budget, every mesh known, rules hold', () => {
  const roles = new Set();
  for (let seed = 1; seed <= 200; seed++) {
    const p = composeCaster(seed, data);
    roles.add(p.role);
    assert.ok(Object.hasOwn(manifest.bodies, p.body), `seed ${seed}: body ${p.body}`);
    assert.ok(p.triangles <= 24000, `seed ${seed}: ${p.triangles}`);
    for (const name of [...p.swaps, ...p.addons]) assert.ok(Number.isFinite(spec.triangles[name]), `seed ${seed}: ${name}`);
    assert.equal(new Set(p.addons).size, p.addons.length, `seed ${seed}: piece twice`);
    const wearsRobe = p.slots.top === 'robe-long' ? ['Mage_Robe_Torso', 'Mage_Robe_Skirt', 'Mage_Sleeve_Drape_Right'] : ['Mage_Robe_Plain_Torso', 'Mage_Robe_Plain_Skirt', 'Mage_Sleeve_Bell_Right', 'Mage_Under_Plain_Left', 'Mage_Under_Plain_Right'];
    for (const must of ['Mage_Brows_White', 'Mage_Slipper_Left', 'Mage_Slipper_Right', ...wearsRobe]) {
      assert.ok(p.addons.includes(must), `seed ${seed}: ${must}`);
    }
    assert.ok(!(p.addons.includes('Mage_Cowl_Hood') && p.addons.includes('Mage_Hat_Wizard')), `seed ${seed}: two hats`);
    assert.ok(!(p.addons.includes('Mage_Robe_Torso') && p.addons.includes('Mage_Robe_Plain_Torso')), `seed ${seed}: two robes`);
    if (p.slots.top === 'simple-long') assert.equal(p.slots.outer, 'none', `seed ${seed}: outer on the simple robe`);
    assert.equal(p.slots.hat === 'wizard-pointed', p.addons.includes('Mage_Hat_Wizard'), `seed ${seed}`);
    for (const mesh of Object.keys(p.dye)) assert.ok(p.addons.includes(mesh), `seed ${seed}: dye of ${mesh}`);
    if (p.slots.outer === 'cloak-ragged') assert.ok(p.addons.includes('Mage_Cloak'));
    else assert.ok(!p.addons.includes('Mage_Cloak'));
    if (p.slots.beard === 'LongMoustache') assert.ok(p.addons.includes('Mage_Beard_LongMoustache') && !p.addons.includes('Mage_Moustache'));
    if (p.role === 'wise-wanderer') {
      assert.deepEqual([p.slots.top, p.slots.hat, p.slots.outer, p.slots.sleeves], ['simple-long', 'wizard-pointed', 'none', 'bell']);
      assert.ok(['Long', 'LongMoustache'].includes(p.slots.beard), `seed ${seed}: beard ${p.slots.beard}`);
    }
    if (p.role === 'archmage-boss') {
      assert.deepEqual([p.body, p.tone, p.slots.hat, p.slots.outer, p.slots.beard, p.slots.hair], ['tall', 'aged', 'cowl', 'cloak-ragged', 'LongMoustache', 'Hair_Sides']);
    }
  }
  assert.deepEqual([...roles].sort(), Object.keys(manifest.roles).sort());
});

test('select rebuilds every composed caster from its picks, and rejects what is not offered', () => {
  for (let seed = 0; seed < 200; seed++) {
    const {seed: _s, role: _r, id: _i, ...expected} = composeCaster(seed, data);
    const {id: _sel, ...actual} = selectCaster(picksOf(composeCaster(seed, data), data), data);
    assert.deepEqual(actual, expected, `seed ${seed}`);
  }
  const base = picksOf(composeCaster(3, data), data);
  const swap = (slot, pick) => ({...base, picks: [...base.picks.filter(p => !p.startsWith(`${slot}.`)), pick]});
  assert.throws(() => selectCaster(swap('body', 'body.reference'), data), /not allowed/);
  assert.throws(() => selectCaster(swap('body', 'body.fat'), data), /not allowed/);
  assert.throws(() => selectCaster(swap('hat', 'hat.crown'), data), /not allowed/);
  // the cloak and the over-sleeves belong to the long robe: on the simple robe they are not offered
  const simple = picksOf(composeCaster(3, data), data);
  const onSimple = pick => ({picks: [...simple.picks.filter(p => !/^(top|sleeves|outer)\./.test(p)), 'top.simple-long', 'sleeves.simple-long-bell', pick], colourway: simple.colourway});  // the colourway stays
  assert.throws(() => selectCaster(onSimple('outer.cloak-ragged'), data), /not allowed/);
  assert.equal(selectCaster(onSimple('outer.none'), data).slots.sleeves, 'bell');
  assert.throws(() => selectCaster({...base, picks: [...base.picks, 'body.thin']}, data), /two picks/);
});

test('parts file is current (also through the CLI) and the sidecar and spec are accepted by the catalogue', () => {
  assert.equal(text(manifest.partsFile), renderCasterParts(data), 'run node tools/caster-compose.mjs parts');
  assert.match(text(manifest.partsFile), /"generatedBy": "node tools\/caster-compose\.mjs parts"/);
  const run = spawnSync(process.execPath, ['tools/caster-compose.mjs', 'parts', '--check'], {cwd: new URL('..', import.meta.url), encoding: 'utf8'});
  assert.equal(run.status, 0, run.stderr);
  const file = 'characters-human-casters-v1.json';
  const sidecar = JSON.parse(text(`assets/catalog/models/${file}`));
  assert.equal(sidecar.parts, manifest.partsFile);
  assert.deepEqual(validateSidecar(sidecar, file), []);
  assert.ok(adaptSpec('characters-human-casters-v1', spec)['characters-human-casters-v1']);
});

test('spec agrees with the mage spec and the body spec', () => {
  const mage = JSON.parse(text('assets/specs/characters-human-mage-v1.json'));
  for (const p of mage.pieces) assert.equal(spec.triangles[p.name], p.triangles, p.name);
  assert.equal(spec.meshSha256, mage.meshSha256);
  const people = JSON.parse(text('assets/specs/characters-human-people-v1.json'));
  for (const [name, n] of Object.entries(spec.triangles)) if (name.startsWith('Human_')) assert.equal(n, people.triangles[name], name);
  const beard = spec.triangles.Mage_Beard_Long + spec.triangles.Mage_Moustache;
  assert.equal(spec.triangles.Mage_Beard_LongMoustache, beard);
  const full = Object.entries(spec.triangles).filter(([n]) => n.startsWith('Human_')).reduce((a, [, n]) => a + n, 0) + mage.triangles.magePieces;
  assert.ok(full <= manifest.maxTriangles && full === mage.triangles.assembledCharacter);
});

test('variety is counted from the manifest, not claimed', () => {
  const c = combinations(data);
  assert.equal(c.geometry, 2 * 2 * 3 * 2 * (3 * 3 + 1 * 3));  // bodies x hair x beard x belt x (robe-long: 3 outers x 3 hats, simple-long: 1 outer x 3 hats)
  const s = casterStats(500, data);
  assert.ok(s.distinctGeometry <= c.geometry);
  assert.ok(s.maxTriangles <= 24000);
});

test('simple robe front (2e): arch opening and front shading are in the spec on the passing bodies', () => {
  for (const body of ['tall', 'thin']) {
    const q = spec.qa[body];
    assert.equal(q.pass, true);
    assert.equal(q.errors.length, 0);
    const f = q.flowSimpleRobe;
    assert.equal(f.arch.monotonic, true);
    assert.ok(f.arch.riseM >= 0.04, `${body}: the arch centre stands at least 40 mm over the corners (2d had 5 mm)`);
    assert.ok(f.shadeSpreadDeg.front_centre >= 50, `${body}: front centre shading (2d had 40)`);
    assert.ok(f.seamNormalDeg <= 1 && f.seamStepM <= 0.002);
  }
});

test('wizard hat (2f): fold, roll, shading and brim gates are in the spec, brim within the limit on every body', () => {
  const h = spec.hatMetrics;
  assert.ok(h.measured.foldM >= h.limitsMin.foldM && h.measured.rollM >= h.limitsMin.rollM && h.measured.shadeDeg >= h.limitsMin.shadeDeg);
  assert.ok(h.measured.foldM > 0.0037 * 2 && h.measured.rollM > 0.0024 * 4 && h.measured.shadeDeg > 0);  // the 2e hat measured 3.7 mm, 2.4 mm and flat shading
  for (const [body, q] of Object.entries(spec.qa)) assert.ok(q.hatBrimWidthM <= 0.70, `${body} brim ${q.hatBrimWidthM}`);
  for (const body of ['tall', 'thin']) {
    assert.ok(spec.qa[body].faceVisibleMin.front >= 0.8 && spec.qa[body].faceVisibleMin.left30 >= 0.75);
    assert.ok(spec.qa[body].faceVisibleHatOnlyMin.front >= 0.9);
  }
});

const rgbOf = name => {  // the colour values of tools/gen/characters/human_mage.py (_COLOURS and DYE_COLOURS)
  const src = fs.readFileSync(new URL('../tools/gen/characters/human_mage.py', import.meta.url), 'utf8');
  const m = new RegExp(`"${name}": \\((\\d+), (\\d+), (\\d+)\\)`).exec(src);
  assert.ok(m, `no colour value for ${name} in human_mage.py`);
  return m.slice(1).map(Number);
};

test('every composed caster has exactly one colourway, applied to every worn cloth mesh', () => {
  const ways = manifest.colourways.ways, seen = new Set();
  for (let seed = 1; seed <= 400; seed++) {
    const p = composeCaster(seed, data);
    assert.ok(Object.hasOwn(ways, p.colourway), `seed ${seed}: ${p.colourway}`);
    seen.add(p.colourway);
    const way = ways[p.colourway];
    const cloth = p.addons.filter(n => n.startsWith('Mage_') && !/^Mage_(Hair|Beard|Brows|Moustache)/.test(n));
    assert.deepEqual(Object.keys(p.dye).sort(), cloth.sort(), `seed ${seed}: every worn cloth mesh is remapped, nothing else`);
    const targets = new Set(Object.values(p.dye).flatMap(map => Object.values(map)));
    for (const t of targets) assert.ok([way.base, way.shade, way.trim].map(n => `Mage_${n}`).includes(t), `seed ${seed}: ${t} is not of the colourway`);
    for (const map of Object.values(p.dye)) assert.deepEqual(map, p.dye[cloth[0]], `seed ${seed}: one map for all meshes`);
    for (const material of ['Wine', 'Glow', 'Bone', 'Rune']) {
      assert.equal(Object.values(p.dye)[0][`Mage_${material}`], `Mage_${way[manifest.colourways.map[material]]}`, `seed ${seed}: ${material}`);
    }
  }
  assert.deepEqual([...seen].sort(), Object.keys(ways).sort(), 'all colourways occur');
});

test('the colours of every colourway are neutral and muted (RGB max - min <= 16)', () => {
  for (const [name, way] of Object.entries(manifest.colourways.ways)) {
    for (const colour of Object.values(way)) {
      const rgb = rgbOf(colour);
      assert.ok(Math.max(...rgb) - Math.min(...rgb) <= 16, `${name}: ${colour} ${rgb}`);
    }
  }
  assert.deepEqual(Object.keys(manifest.dye).sort(), ['hat', 'mask', 'outer', 'top']);
  for (const slot of Object.values(manifest.dye)) assert.deepEqual(slot, {});  // no per-slot (chromatic) recolours any more
});

test('the colourway is a separate stream: every other pick of a seed is the one the stock composer made (fixture from HEAD)', () => {
  const fixture = JSON.parse(text('tests/fixtures/caster-compose/slots-1-1000.json'));
  for (const [seed, want] of Object.entries(fixture)) {
    const p = composeCaster(Number(seed), data);
    const core = {role: p.role, body: p.body, tone: p.tone, hairColour: p.hairColour, slots: p.slots, swaps: p.swaps, addons: p.addons, triangles: p.triangles};
    assert.equal(createHash('sha256').update(JSON.stringify(core)).digest('hex').slice(0, 12), want, `seed ${seed}`);
  }
});

test('select needs a known colourway; the parts file lists the colourways', () => {
  const base = picksOf(composeCaster(3, data), data);
  const {colourway, ...withoutWay} = base;
  assert.ok(colourway);
  assert.throws(() => selectCaster(withoutWay, data), /pick required for colourway/);
  assert.throws(() => selectCaster({...base, colourway: 'crimson'}, data), /unknown colourway/);
  assert.deepEqual(selectCaster({...base, colourway: 'dark'}, data).colourway, 'dark');
  assert.deepEqual(base.colours, {});
  const parts = JSON.parse(text(manifest.partsFile));
  assert.deepEqual(Object.keys(parts.colourways.ways), Object.keys(manifest.colourways.ways));
  assert.ok(parts.parts.every(p => !p.recolour), 'no slot recolours in the parts file');
});
