import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {ROOT, REALMS, TAG_ALIASES, EXCLUDED_SPECS, adaptSpec, buildCatalog, find, isCurrent, loadBacklog, loadSidecars, loadSpecs, renderMarkdown, renderOrcKit, statusOf, validateSidecar} from '../tools/model-catalog.mjs';
import {seed, BUILT_WITHOUT_ARSENAL_ID} from '../tools/model-catalog-seed.mjs';

// Two kinds of test. Live data is only checked for structural invariants, so that editing sidecars, tables or
// specs does not need a test change. Exact ids, counts and seed output are checked on a frozen fixture.
const specs = loadSpecs();
const sidecars = loadSidecars().map(s => ({...s.data, file: s.file}));
const catalog = buildCatalog();

const FIXTURE = path.join(ROOT, 'tests', 'fixtures', 'model-catalog');
function copyFixture() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'model-catalog-'));
  fs.cpSync(FIXTURE, tmp, {recursive: true});
  process.on('exit', () => fs.rmSync(tmp, {recursive: true, force: true}));
  return tmp;
}
const frozen = copyFixture();
const frozenSpecs = loadSpecs(frozen);
const frozenSeed = seed(frozen, frozenSpecs);
const frozenCatalog = buildCatalog(frozen);
const byId = Object.fromEntries(frozenCatalog.map(r => [r.id, r]));
const state = (model, id) => byId[model].ids.find(i => i.id === id)?.state;

test('sidecars match the schema', () => {
  assert.deepEqual(loadSidecars().flatMap(s => validateSidecar(s.data, s.file)), []);
});

test('model ids and Roblox ids are unique', () => {
  assert.equal(new Set(sidecars.map(s => s.id.toLowerCase())).size, sidecars.length);
  const roblox = sidecars.flatMap(s => s.ids.map(i => i.id));
  assert.deepEqual(roblox.filter((id, i) => roblox.indexOf(id) !== i), []);
});

test('every current Roblox id appears in an assets/catalog table', () => {
  const dir = path.join(ROOT, 'assets', 'catalog');
  const text = fs.readdirSync(dir).filter(f => f.endsWith('.md')).map(f => fs.readFileSync(path.join(dir, f), 'utf8')).join('\n');
  const known = new Set(text.match(/\d{6,}/g));
  assert.deepEqual(sidecars.flatMap(s => s.ids.filter(i => i.state === 'current' && !known.has(i.id)).map(i => `${s.id} ${i.id}`)), []);
});

test('each spec model is in exactly one of sidecar or backlog, and backlog ids exist', () => {
  const have = new Set(sidecars.map(s => s.id)), backlog = loadBacklog();
  assert.deepEqual(Object.keys(specs).filter(id => have.has(id) === backlog.includes(id)), [],
    'run node tools/model-catalog.mjs seed (or fix models-backlog.json)');
  assert.deepEqual(backlog.filter(id => !specs[id]), []);
});

test('excluded specs are not models', () => {
  const ids = new Set(catalog.map(r => r.id));
  for (const id of EXCLUDED_SPECS) assert.ok(!specs[id] && !ids.has(id), id);
  assert.deepEqual(Object.keys(specs).filter(id => id.endsWith('-attachments')), []);
  assert.ok(!byId['demo-crate'] && !byId['characters-human-v2-attachments']);
  assert.ok(byId['characters-human-v2'].pieces.length > 1);
});

test('sizes are named studs with a source; kit and weapon metres are converted', () => {
  for (const r of catalog) {
    assert.deepEqual(Object.keys(r.size), ['widthStuds', 'depthStuds', 'heightStuds', 'source'], r.id);
  }
  const kit = JSON.parse(fs.readFileSync(path.join(FIXTURE, 'assets', 'specs', 'greenvale-kit.json'))).assets[0];
  assert.equal(byId[kit.id].size.heightStuds, Math.round(kit.dimensions[2] / 0.28 * 1000) / 1000);
  assert.equal(byId['env-veg-oak-a'].size.heightStuds, frozenSpecs['env-veg-oak-a'].size.heightStuds);
  const staff = {id: 'w', kind: 'WEAPON', dimensions: [0.14, 0.14, 1.68], length: {studs: 6, metres: 1.68}};
  assert.equal(adaptSpec('w', staff).w.size.heightStuds, 6);
  assert.throws(() => adaptSpec('w', {...staff, length: {studs: 6}}), /no known size field/);
});

test('unknown spec shapes fail loudly and name the spec file', t => {
  assert.throws(() => adaptSpec('mystery', {id: 'mystery', dimensions: [1, 2, 3]}), /unknown spec shape/);
  assert.throws(() => adaptSpec('w', {id: 'w', kind: 'WEAPON'}), /no known size field/);
  const {tmp} = fixture(t, [], {w: {id: 'w', kind: 'WEAPON'}});
  assert.throws(() => loadSpecs(tmp), /assets\/specs\/w\.json: .*no known size field/);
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
  assert.deepEqual(many.filter(r => !r.notes).map(r => r.id), []);
});

test('sidecar beats spec beats scatter guide', () => {
  const oak = byId['env-veg-oak-a'];
  assert.equal(oak.summary, frozenSpecs['env-veg-oak-a'].summary);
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

test('character variant kits are adapted to their assembled variants', () => {
  const rec = adaptSpec('v', {id: 'v', category: 'character-variants', race: 'Orc', meshOrigin: 'part box centre', modules: [{id: 'm'}], recipes: [{id: 'runt'}, {id: 'brute'}]}).v;
  assert.deepEqual(rec.realms, ['orc']);
  assert.deepEqual(rec.pieces, [{name: 'runt'}, {name: 'brute'}]);
  assert.equal(rec.pivot, 'part box centre');
});

test('find filters combine', () => {
  const hits = find(frozenCatalog, {category: 'weapon', realm: 'elf'});
  assert.ok(hits.length > 0 && hits.every(r => r.category === 'weapon' && r.realms.includes('elf')));
  assert.equal(find(frozenCatalog, {id: 'env-veg-oak-a'}).length, 1);
  assert.throws(() => find(frozenCatalog, {colour: 'red'}), /unknown filter/);
});

// The committed file is not compared: it is regenerated on main after a merge (.github/workflows/model-catalog.yml).
test('the live catalogue renders every model once, and --check ignores line endings', () => {
  const listed = [...renderMarkdown(catalog).matchAll(/^- `([^`]+)` \| /gm)].map(m => m[1]).sort();
  assert.deepEqual(listed, catalog.map(r => r.id).sort());
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'model-catalog-'));
  try {
    for (const dir of ['assets/specs', 'assets/catalog', 'docs']) fs.cpSync(path.join(ROOT, dir), path.join(tmp, dir), {recursive: true});
    const file = path.join(tmp, 'docs', 'MODEL-CATALOG.md');
    const kitFile = path.join(tmp, 'docs', 'ORC-KIT.md');
    const kit = () => renderOrcKit(catalog, id => fs.existsSync(path.join(tmp, 'docs', 'images', 'orc-kit', `${id}.jpg`)));
    fs.writeFileSync(file, renderMarkdown(catalog).replace(/\n/g, '\r\n'));
    assert.ok(!isCurrent(tmp), 'ORC-KIT.md missing');
    fs.writeFileSync(kitFile, kit().replace(/\n/g, '\r\n'));
    assert.ok(isCurrent(tmp));
    fs.appendFileSync(kitFile, 'stale\n');
    assert.ok(!isCurrent(tmp), 'stale ORC-KIT.md');
    fs.writeFileSync(kitFile, kit());
    fs.appendFileSync(file, 'stale\n');
    assert.ok(!isCurrent(tmp));
  } finally {
    fs.rmSync(tmp, {recursive: true, force: true});
  }
});

test('seed creates the expected sidecars, never overwrites and reports unknown names and tables', t => {
  assert.deepEqual(frozenSeed.unmatched, []);
  for (const [id, roblox] of [['env-veg-poppy', '127106151047537'], ['env-greenvale-willowmill', '125789794255765']]) {
    assert.equal(state(id, roblox), 'current', id);
    assert.equal(byId[id].status, 'placed', id);
  }
  assert.match(byId['env-veg-poppy'].placed.evidence, /^PR 115/);
  assert.equal(byId['planned-weapon-h98'].status, 'planned');
  assert.ok(byId['planned-weapon-o98'] && !byId['planned-weapon-h01']);

  const tmp = copyFixture();
  seed(tmp, frozenSpecs);
  const models = path.join(tmp, 'assets', 'catalog', 'models');
  const edited = path.join(models, 'env-veg-oak-a.json'), removed = path.join(models, 'env-veg-birch-a.json');
  const original = fs.readFileSync(removed, 'utf8');
  fs.writeFileSync(edited, 'hand written');
  fs.rmSync(removed);
  assert.deepEqual(seed(tmp, frozenSpecs), {created: ['env-veg-birch-a'], unmatched: []});
  assert.equal(fs.readFileSync(edited, 'utf8'), 'hand written');
  assert.equal(fs.readFileSync(removed, 'utf8'), original);
  assert.deepEqual(seed(tmp, frozenSpecs).created, []);
  const tables = path.join(tmp, 'assets', 'catalog');
  fs.appendFileSync(path.join(tables, 'roblox-vegetation-asset-ids.md'), '\n## New rows\n\n| env-veg-unheard-of | 123456789 |\n');
  fs.writeFileSync(path.join(tables, 'roblox-new-ids.md'), '| Model | Asset ID |\n|---|---|\n| x | 123456780 |\n');
  const unmatched = seed(tmp, frozenSpecs).unmatched.join('\n');
  assert.match(unmatched, /env-veg-unheard-of/);
  assert.match(unmatched, /roblox-new-ids\.md \(id table not read by seed\)/);
});

test('surprise pieces get ids, realms and listed categories; unknown ids throw only when a sidecar is missing', t => {
  for (const [id, category, realm, status] of [
    ['env-surprise-dwa-barrel', 'prop', 'dwarf', 'uploaded'],
    ['env-surprise-dwa-ore-outcrop', 'rock', 'dwarf', 'built'],
    ['env-surprise-elf-fairy-ring', 'vegetation', 'elf', 'uploaded'],
    ['env-surprise-hum-hermit-hut', 'structure', 'human', 'built'],
    ['env-surprise-orc-iron-gate', 'structure', 'orc', 'uploaded'],
  ]) {
    assert.deepEqual([byId[id].category, byId[id].realms, byId[id].status], [category, [realm], status], id);
  }
  const {tmp, put} = fixture(t, []);
  const id = 'env-surprise-orc-new-thing';
  put('assets/specs/' + id + '.json', {id, category: 'environment', dimensions: [1, 1, 1], units: 'studs', modules: []});
  put('assets/catalog/roblox-asset-ids.md', '');
  for (const f of ['roblox-landscape-asset-ids.md', 'roblox-vegetation-asset-ids.md', 'roblox-model-ids-provenance.md']) put('assets/catalog/' + f, '');
  put('docs/WEAPON-ARSENAL.md', '');
  assert.throws(() => seed(tmp, loadSpecs(tmp)), /no category for env-surprise-orc-new-thing/);
  put('assets/catalog/models/' + id + '.json', {id});
  assert.doesNotThrow(() => seed(tmp, loadSpecs(tmp)));
});

test('every arsenal row is covered by exactly one entry or listed as built without arsenalId', () => {
  const rows = [...fs.readFileSync(path.join(ROOT, 'docs', 'WEAPON-ARSENAL.md'), 'utf8').matchAll(/^\| ([HEDOGBUTL]\d\d) \|/gm)].map(m => m[1]);
  assert.ok(rows.length >= 100);
  const covered = row => catalog.filter(r => r.arsenalId === row).length;
  assert.deepEqual(rows.filter(row => covered(row) !== (BUILT_WITHOUT_ARSENAL_ID[row] ? 0 : 1)), []);
  for (const id of Object.values(BUILT_WITHOUT_ARSENAL_ID)) assert.ok(specs[id], id);
});

test('find sees weapon realms and tag aliases; enemy peoples are not realms', () => {
  const ids = filters => find(frozenCatalog, filters).map(r => r.id);
  for (const [realm, id] of [['human', 'eldoria-weapon-longsword-v3'], ['orc', 'eldoria-weapon-cleaver-v3'], ['elf', 'GEAR-002'], ['dwarf', 'eldoria-weapon-hammer-dwarf-greathammer-v1']]) {
    assert.ok(ids({realm}).includes(id), id);
  }
  assert.deepEqual(byId['eldoria-weapon-dagger-goblin-v1'].realms, []);
  assert.deepEqual(byId['eldoria-weapon-arrow-plain-v1'].realms, []);
  assert.deepEqual(ids({tag: 'trees'}), ids({tag: 'tree'}));
  assert.ok(ids({tag: 'ruin'}).includes('ENV-011'));
  for (const r of catalog) {
    assert.ok(r.realms.every(x => REALMS.includes(x)), r.id);
    assert.ok(r.tags.every(x => !Object.hasOwn(TAG_ALIASES, x)), r.id);
  }
});

test('invalid filter values list the valid ones; a valid empty combination returns []', () => {
  assert.throws(() => find(frozenCatalog, {realm: 'goblin'}), /use --tag goblin.*valid values: human, elf, dwarf, orc/);
  assert.throws(() => find(frozenCatalog, {category: 'weapons'}), /valid values: vegetation/);
  assert.throws(() => find(frozenCatalog, {status: 'done'}), /valid values: planned, built, uploaded, placed/);
  assert.throws(() => find(frozenCatalog, {tag: 'nope'}), /valid values: /);
  assert.throws(() => find(frozenCatalog, {id: 'nope'}), /valid values: /);
  assert.deepEqual(find(frozenCatalog, {category: 'creature', realm: 'elf'}), []);
});

test('the legend says what "placed" rests on', () => {
  assert.match(renderMarkdown(catalog), /"placed" rests on catalogue text, not on a Studio check/);
});

test('the orc kit is derived from env- ids, the orc realm and the toy tag', () => {
  const kit = catalog.filter(r => r.tags.includes('orc-kit'));
  assert.ok(kit.length > 0);
  for (const r of kit) assert.ok(r.id.startsWith('env-') && r.realms.includes('orc') && r.tags.includes('toy'), r.id);
  for (const r of catalog.filter(r => !kit.includes(r))) assert.ok(!(r.id.startsWith('env-') && r.realms.includes('orc') && r.tags.includes('toy')), r.id);
  const families = ['env-toyorc-', 'env-toy-orc-', 'env-orc-prop-', 'env-toy-bldg-'];
  for (const f of families) assert.ok(kit.some(r => r.id.startsWith(f)), f);
  for (const f of ['env-ashlands-', 'env-surprise-orc-', 'env-orchouse-', 'env-furniture-orc-']) assert.ok(!kit.some(r => r.id.startsWith(f)), f);
  assert.ok(sidecars.every(s => !s.tags.includes('orc-kit')), 'the tag is derived, not written into sidecars');
});

test('the orc kit overview lists every piece once, uploaded first, and tolerates missing pictures', () => {
  const kit = catalog.filter(r => r.tags.includes('orc-kit'));
  const withPictures = renderOrcKit(catalog, () => true), without = renderOrcKit(catalog);
  for (const text of [withPictures, without]) {
    const listed = [...text.matchAll(/^\| [^|]+ \| `([^`]+)` \| /gm)].map(m => m[1]).sort();
    assert.deepEqual(listed, kit.map(r => r.id).sort());
    assert.ok(text.includes('docs/TOY-ORC-LANDSCAPE.md') || text.includes('(TOY-ORC-LANDSCAPE.md)'));
    assert.ok(text.includes('(TOY-ORC-BUILDINGS.md)'));
    assert.ok(text.indexOf('## Uploaded pieces') < text.indexOf('## Not uploaded yet'));
  }
  assert.ok(withPictures.includes('![env-toyorc-gate-tusk](images/orc-kit/env-toyorc-gate-tusk.jpg)'));
  assert.ok(without.includes('no picture') && !without.includes('!['));
  const uploaded = without.slice(without.indexOf('## Uploaded pieces'), without.indexOf('## Not uploaded yet'));
  for (const r of kit) assert.equal(uploaded.includes(`\`${r.id}\``), r.ids.some(i => i.state === 'current' && i.type === 'Model'), r.id);
});
