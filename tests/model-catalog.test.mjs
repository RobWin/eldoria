import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {ROOT, REALMS, TAG_ALIASES, adaptSpec, buildCatalog, find, isCurrent, loadBacklog, loadSidecars, loadSpecs, renderMarkdown, statusOf, validateSidecar} from '../tools/model-catalog.mjs';
import {seed, BUILT_WITHOUT_ARSENAL_ID} from '../tools/model-catalog-seed.mjs';

const specs = loadSpecs();
const sidecars = loadSidecars().map(s => ({...s.data, file: s.file}));
const catalog = buildCatalog();
const byId = Object.fromEntries(catalog.map(r => [r.id, r]));
const state = (model, id) => byId[model].ids.find(i => i.id === id)?.state;

test('sidecars match the schema', () => {
  assert.deepEqual(loadSidecars().flatMap(s => validateSidecar(s.data, s.file)), []);
});

test('model ids and Roblox ids are unique', () => {
  assert.equal(new Set(sidecars.map(s => s.id.toLowerCase())).size, sidecars.length);
  const roblox = sidecars.flatMap(s => s.ids.map(i => i.id));
  assert.deepEqual(roblox.filter((id, i) => roblox.indexOf(id) !== i), []);
});

test('every Roblox id appears in an assets/catalog table', () => {
  const dir = path.join(ROOT, 'assets', 'catalog');
  const text = fs.readdirSync(dir).filter(f => f.endsWith('.md')).map(f => fs.readFileSync(path.join(dir, f), 'utf8')).join('\n');
  const known = new Set(text.match(/\d{6,}/g));
  assert.deepEqual(sidecars.flatMap(s => s.ids.filter(i => !known.has(i.id)).map(i => `${s.id} ${i.id}`)), []);
});

test('each spec model is in exactly one of sidecar or backlog, and backlog ids exist', () => {
  const have = new Set(sidecars.map(s => s.id)), backlog = loadBacklog();
  assert.deepEqual(Object.keys(specs).filter(id => have.has(id) === backlog.includes(id)), [],
    'run node tools/model-catalog.mjs seed, then node tools/model-catalog.mjs generate (or fix models-backlog.json)');
  assert.deepEqual(backlog.filter(id => !specs[id]), []);
});

test('excluded specs are not models and each character kit is one entry', () => {
  for (const id of ['demo-crate', 'r15-reference-rig', 'env-veg-scatter-guide', 'characters-orc-v2-attachments']) assert.ok(!specs[id] && !byId[id], id);
  assert.ok(byId['characters-human-v2'].pieces.length > 1);
});

test('sizes are named studs with a source; kit metres are converted', () => {
  for (const r of catalog) {
    assert.deepEqual(Object.keys(r.size), ['widthStuds', 'depthStuds', 'heightStuds', 'source'], r.id);
  }
  const kit = JSON.parse(fs.readFileSync(path.join(ROOT, 'assets', 'specs', 'greenvale-kit.json'))).assets[0];
  assert.equal(byId[kit.id].size.heightStuds, Math.round(kit.dimensions[2] / 0.28 * 1000) / 1000);
  assert.equal(byId['env-veg-oak-a'].size.heightStuds, specs['env-veg-oak-a'].size.heightStuds);
});

test('unknown spec shapes fail loudly', () => {
  assert.throws(() => adaptSpec('mystery', {id: 'mystery', dimensions: [1, 2, 3]}), /unknown spec shape/);
  assert.throws(() => adaptSpec('w', {id: 'w', kind: 'WEAPON'}), /no known size field/);
});

test('status is derived, approval text is ignored', () => {
  const s = {ids: []};
  assert.equal(statusOf(s, undefined), 'planned');
  assert.equal(statusOf(s, {approval: 'approved'}), 'built');
  assert.equal(statusOf({ids: [{type: 'Image', id: '1', state: 'current'}]}, {}), 'built');
  assert.equal(statusOf({ids: [{type: 'Mesh', id: '1', state: 'superseded'}]}, {}), 'built');
  assert.equal(statusOf({ids: [{type: 'Mesh', id: '1', state: 'current'}]}, {}), 'uploaded');
  assert.equal(statusOf({ids: [], placed: {evidence: 'x'}}, {}), 'placed');
});

test('main ids are current and PR 115 ids of the same name are superseded', () => {
  assert.equal(state('env-veg-oak-a', '71152783196400'), 'current');
  assert.equal(state('env-veg-oak-a', '109794747040773'), 'superseded');
  const dir = path.join(ROOT, 'assets', 'catalog');
  const rows = file => [...fs.readFileSync(path.join(dir, file), 'utf8').matchAll(/^\| (?:env-veg-)?([a-z0-9-]+) \| `?(\d+)`? \|/gm)].map(m => [m[1], m[2]]);
  const main = new Map(rows('roblox-vegetation-asset-ids.md'));
  const differing = rows('roblox-model-ids-provenance.md').filter(([name, id]) => main.has(name) && main.get(name) !== id);
  assert.equal(differing.length, 17);
  for (const [name, id] of differing) {
    assert.equal(state(`env-veg-${name}`, id), 'superseded', name);
    assert.equal(state(`env-veg-${name}`, main.get(name)), 'current', name);
  }
});

test('names shared by the Ashlands and vegetation kits stay apart', () => {
  assert.equal(state('env-ashlands-dead-tree-a', '134863513797453'), 'current');
  assert.equal(state('env-veg-dead-tree-a', '93341784974299'), 'current');
  assert.equal(state('env-veg-dead-tree-a', '134863513797453'), undefined);
});

test('PR 110 v3 uploads supersede the older main uploads', () => {
  for (const [model, v3, old] of [
    ['env-greenvale-sunken-abbey', '91422259373103', '71838423532512'],
    ['env-greenvale-willowmill', '125789794255765', '91419017468959'],
    ['env-greenvale-fence-wood', '113484080560627', '87116552935586'],
  ]) {
    assert.equal(state(model, v3), 'current', model);
    assert.equal(state(model, old), 'superseded', model);
  }
});

test('every model has at most one current Model id unless the sidecar explains it', () => {
  const many = catalog.filter(r => r.ids.filter(i => i.type === 'Model' && i.state === 'current' && !i.name).length > 1);
  assert.deepEqual(many.map(r => r.id), ['eldoria-weapon-longsword-v3']);
});

test('sidecar beats spec beats scatter guide', () => {
  const oak = byId['env-veg-oak-a'];
  assert.equal(oak.summary, specs['env-veg-oak-a'].summary);
  assert.equal(oak.summarySource, 'spec description');
  assert.ok(oak.placement.ground && oak.placement.goesWith);
  assert.equal(byId['eldoria-weapon-dagger-goblin-v1'].summarySource, 'sidecar');
});

// Synthetic catalogue root, so these assertions do not depend on which specs are merged today.
function fixture(t, sidecarList, specList = {}) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'model-catalog-'));
  t.after(() => fs.rmSync(tmp, {recursive: true, force: true}));
  const put = (file, data) => {
    fs.mkdirSync(path.dirname(path.join(tmp, file)), {recursive: true});
    fs.writeFileSync(path.join(tmp, file), JSON.stringify(data));
  };
  put('assets/specs/env-veg-scatter-guide.json', {assets: {}});
  for (const s of sidecarList) put(`assets/catalog/models/${s.id}.json`, {summary: s.id, category: 'weapon', realms: [], tags: [], ids: [], ...s});
  for (const [id, spec] of Object.entries(specList)) put(`assets/specs/${id}.json`, spec);
  return {tmp, put};
}
const weaponSpec = (id, arsenalId) => ({id, arsenalId, kind: 'WEAPON', weaponType: 'hammer', dimensionsStuds: [1, 1, 3]});
const flagged = {id: 'eldoria-weapon-test-v1', arsenalId: 'H99', specMissing: true, unmergedBranch: 'claude/test'};
const planned = {id: 'planned-weapon-h98', planned: {source: 'test', arsenalId: 'H98'}};

test('models without a spec are flagged and rendered as unmerged', t => {
  const {tmp} = fixture(t, [flagged, {id: 'eldoria-weapon-bare-v1', specMissing: true}, planned]);
  const rows = Object.fromEntries(buildCatalog(tmp).map(r => [r.id, r]));
  assert.equal(rows[flagged.id].status, 'built');
  assert.equal(rows[flagged.id].specMissing, true);
  assert.equal(rows['eldoria-weapon-bare-v1'].status, 'planned');
  assert.equal(rows[planned.id].status, 'planned');
  assert.match(renderMarkdown([rows[flagged.id]]), /built \(built on branch claude\/test, unmerged\)/);
});

test('a spec for a flagged sidecar makes it built, with a warning and no unmerged text', t => {
  const {tmp, put} = fixture(t, [flagged]);
  put(`assets/specs/${flagged.id}.json`, weaponSpec(flagged.id, 'H99'));
  const warn = t.mock.method(console, 'warn', () => {});
  const [r] = buildCatalog(tmp);
  assert.equal(r.status, 'built');
  assert.ok(!('specMissing' in r) && !('unmergedBranch' in r));
  assert.doesNotMatch(renderMarkdown([r]).split('## weapon')[1], /unmerged|no spec/);
  assert.match(warn.mock.calls[0].arguments[0], /ignoring specMissing and unmergedBranch/);
});

test('planned sidecars collide with specs by id and by arsenal row', t => {
  const same = fixture(t, [planned], {[planned.id]: weaponSpec(planned.id)});
  assert.throws(() => buildCatalog(same.tmp), /has a spec, remove planned/);
  const id = 'eldoria-weapon-new-v1';
  const row = fixture(t, [planned, {id}], {[id]: weaponSpec(id, 'H98')});
  assert.throws(() => buildCatalog(row.tmp), /delete assets\/catalog\/models\/planned-weapon-h98\.json/);
});

test('lenient mode skips unknown spec shapes and their sidecars, strict mode throws', t => {
  const {tmp} = fixture(t, [{id: 'mystery'}, {id: 'ENV-999'}, planned], {
    mystery: {id: 'mystery'},
    'odd-kit': {kit: 'odd', units: 'feet', assets: [{id: 'ENV-999'}]},
  });
  assert.throws(() => buildCatalog(tmp), /kit units|unknown spec shape/);
  const warn = t.mock.method(console, 'warn', () => {});
  assert.deepEqual(buildCatalog(tmp, {lenient: true}).map(r => r.id), [planned.id]);
  assert.equal(warn.mock.callCount(), 2);
});

test('body with meshes and clothing with pieces are adapted', () => {
  const units = {specs: 'studs, Roblox axes (front -Z)'};
  const body = adaptSpec('b', {id: 'b', category: 'character-body', race: 'Human', units, meshes: [{name: 'N', r15Part: 'Head', sizeStuds: [1, 2, 3]}]}).b;
  assert.equal(body.front, '-Z in Roblox axes');
  assert.equal(body.pieces[0].size.heightStuds, 2);
  const cloth = adaptSpec('c-bandits', {id: 'c-bandits', category: 'character-clothing', race: 'Human', pieces: [{name: 'P', sizeStuds: [1, 2, 3]}]})['c-bandits'];
  assert.equal(cloth.front, 'unknown');
  assert.deepEqual(cloth.realms, []);
  assert.equal(byId['characters-human-body-v1'].category, 'character-body');
  assert.equal(byId['characters-human-bandits-v1'].category, 'character-kit');
});

test('find filters combine', () => {
  const hits = find(catalog, {category: 'weapon', realm: 'elf'});
  assert.ok(hits.length > 0 && hits.every(r => r.category === 'weapon' && r.realms.includes('elf')));
  assert.equal(find(catalog, {id: 'env-veg-oak-a'}).length, 1);
  assert.throws(() => find(catalog, {colour: 'red'}), /unknown filter/);
});

test('docs/MODEL-CATALOG.md is current (line endings ignored)', () => {
  assert.ok(isCurrent(), 'run node tools/model-catalog.mjs generate');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'model-catalog-'));
  try {
    for (const dir of ['assets/specs', 'assets/catalog', 'docs']) fs.cpSync(path.join(ROOT, dir), path.join(tmp, dir), {recursive: true});
    const file = path.join(tmp, 'docs', 'MODEL-CATALOG.md');
    fs.writeFileSync(file, renderMarkdown(catalog).replace(/\n/g, '\r\n'));
    assert.ok(isCurrent(tmp));
    fs.appendFileSync(file, 'stale\n');
    assert.ok(!isCurrent(tmp));
  } finally {
    fs.rmSync(tmp, {recursive: true, force: true});
  }
});

test('seed reproduces missing sidecars, reports unknown names and never overwrites', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'model-catalog-'));
  try {
    for (const dir of ['assets/specs', 'assets/catalog', 'docs']) fs.cpSync(path.join(ROOT, dir), path.join(tmp, dir), {recursive: true});
    const models = path.join(tmp, 'assets', 'catalog', 'models');
    const edited = path.join(models, 'env-veg-oak-a.json');
    fs.writeFileSync(edited, 'hand written');
    fs.rmSync(path.join(models, 'env-veg-birch-a.json'));
    const first = seed(tmp, specs);
    assert.deepEqual(first, {created: ['env-veg-birch-a'], unmatched: []});
    assert.equal(fs.readFileSync(edited, 'utf8'), 'hand written');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(models, 'env-veg-birch-a.json'))), JSON.parse(fs.readFileSync(path.join(ROOT, 'assets', 'catalog', 'models', 'env-veg-birch-a.json'))));
    assert.deepEqual(seed(tmp, specs).created, []);
    fs.appendFileSync(path.join(tmp, 'assets', 'catalog', 'roblox-vegetation-asset-ids.md'), '\n## New rows\n\n| env-veg-unheard-of | 123456789 |\n');
    assert.match(seed(tmp, specs).unmatched.join(), /env-veg-unheard-of/);
  } finally {
    fs.rmSync(tmp, {recursive: true, force: true});
  }
});

test('a fresh seed yields the same sidecar set and the same placed, including PR 115 Batch rows', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'model-catalog-'));
  try {
    for (const dir of ['assets/specs', 'assets/catalog', 'docs']) fs.cpSync(path.join(ROOT, dir), path.join(tmp, dir), {recursive: true});
    const models = path.join(tmp, 'assets', 'catalog', 'models');
    fs.rmSync(models, {recursive: true});
    seed(tmp, specs);
    assert.deepEqual(fs.readdirSync(models).sort(), sidecars.map(s => s.file).sort());
    for (const s of sidecars) assert.deepEqual(JSON.parse(fs.readFileSync(path.join(models, s.file))).placed, s.placed, s.id);
    assert.equal(sidecars.filter(s => s.placed?.evidence.startsWith('PR 115')).length, 22);
    assert.deepEqual(seed(tmp, specs).created, []);
  } finally {
    fs.rmSync(tmp, {recursive: true, force: true});
  }
});

test('every arsenal row is covered by exactly one entry or listed as built without arsenalId', () => {
  const rows = [...fs.readFileSync(path.join(ROOT, 'docs', 'WEAPON-ARSENAL.md'), 'utf8').matchAll(/^\| ([HEDOGBUTL]\d\d) \|/gm)].map(m => m[1]);
  assert.ok(rows.length >= 100);
  const covered = row => catalog.filter(r => r.arsenalId === row).length;
  assert.deepEqual(rows.filter(row => covered(row) !== (BUILT_WITHOUT_ARSENAL_ID[row] ? 0 : 1)), []);
  for (const id of Object.values(BUILT_WITHOUT_ARSENAL_ID)) assert.ok(specs[id], id);
});

test('find sees weapon realms and tag aliases; enemy peoples are not realms', () => {
  const ids = filters => find(catalog, filters).map(r => r.id);
  for (const [realm, id] of [['human', 'eldoria-weapon-longsword-v3'], ['orc', 'eldoria-weapon-cleaver-v3'], ['elf', 'GEAR-002'], ['dwarf', 'eldoria-weapon-hammer-dwarf-greathammer-v1']]) {
    assert.ok(ids({realm}).includes(id), id);
  }
  for (const r of catalog) assert.ok(r.realms.every(x => REALMS.includes(x)), r.id);
  assert.deepEqual(byId['eldoria-weapon-dagger-goblin-v1'].realms, []);
  assert.deepEqual(byId['eldoria-weapon-arrow-plain-v1'].realms, []);
  assert.deepEqual(ids({tag: 'trees'}), ids({tag: 'tree'}));
  for (const r of catalog) assert.ok(r.tags.every(t => !Object.hasOwn(TAG_ALIASES, t)), r.id);
  for (const id of ['ENV-011', 'env-greenvale-sunken-abbey']) assert.ok(ids({tag: 'ruin'}).includes(id), id);
});

test('invalid filter values list the valid ones; a valid empty combination returns []', () => {
  assert.throws(() => find(catalog, {realm: 'goblin'}), /use --tag goblin.*valid values: human, elf, dwarf, orc/);
  assert.throws(() => find(catalog, {category: 'weapons'}), /valid values: vegetation/);
  assert.throws(() => find(catalog, {status: 'done'}), /valid values: planned, built, uploaded, placed/);
  assert.throws(() => find(catalog, {tag: 'nope'}), /valid values: /);
  assert.throws(() => find(catalog, {id: 'nope'}), /valid values: /);
  assert.deepEqual(find(catalog, {category: 'creature', realm: 'elf'}), []);
});

test('the legend says what "placed" rests on', () => {
  assert.match(renderMarkdown(catalog), /"placed" rests on catalogue text, not on a Studio check/);
});
