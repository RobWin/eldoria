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
  assert.deepEqual([1, 7, 42].map(hash), ['1c56a249ff9805e5', 'c7f1c0e753044638', 'f62e741edcc3e455']);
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

test('the gated outer x hat x belt variants of the spec are exactly the options of the manifest', () => {
  const expected = [];
  for (const outer of Object.keys(manifest.outer)) for (const hat of Object.keys(manifest.hat)) for (const belt of Object.keys(manifest.belt)) {
    expected.push(`outer=${outer} hat=${hat} belt=${belt}`);
  }
  assert.ok(expected.length > 1);
  for (const body of Object.keys(manifest.bodies)) {
    const gated = spec.qa[body].variantNames;
    assert.equal(spec.qa[body].variantsGated, gated.length, body);
    for (const name of expected) assert.ok(gated.includes(name), `${body}: manifest option ${name} was not gated`);
    for (const name of gated) assert.ok(expected.includes(name), `${body}: gated ${name} is not a manifest option`);
  }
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
    for (const must of ['Mage_Brows_White', 'Mage_Robe_Torso', 'Mage_Robe_Skirt', 'Mage_Slipper_Left', 'Mage_Slipper_Right', 'Mage_Sleeve_Drape_Right']) {
      assert.ok(p.addons.includes(must), `seed ${seed}: ${must}`);
    }
    for (const mesh of Object.keys(p.dye)) assert.ok(p.addons.includes(mesh), `seed ${seed}: dye of ${mesh}`);
    if (p.slots.outer === 'cloak-ragged') assert.ok(p.addons.includes('Mage_Cloak'));
    else assert.ok(!p.addons.includes('Mage_Cloak'));
    if (p.slots.beard === 'LongMoustache') assert.ok(p.addons.includes('Mage_Beard_LongMoustache') && !p.addons.includes('Mage_Moustache'));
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
  assert.equal(c.geometry, 2 * 3 * 2 * 2 * 2 * 3);
  const s = casterStats(500, data);
  assert.ok(s.distinctGeometry <= c.geometry);
  assert.ok(s.maxTriangles <= 24000);
});
