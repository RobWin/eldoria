import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MAX = 3000;
const read = f => fs.readFileSync(path.join(root, f), 'utf8').replace(/\r\n/g, '\n');

function runLayout(flag) {
  for (const [cmd, ...args] of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd, [...args, '--version'], {encoding: 'utf8'}).status === 0) return spawnSync(cmd, [...args, 'tools/gen/toy_orc_buildings_layout.py', flag], {encoding: 'utf8', cwd: root});
  }
  assert.fail('no Python interpreter (py -I / python3 -I / python -I) on PATH: the toy orc building check cannot run');
}

const ids = runLayout('--list').stdout.split(/\s+/).filter(s => s.startsWith('env-toyorc-'));
const spec = id => JSON.parse(read(`assets/specs/${id}.json`));

test('the kit replaces all 20 old models: 8 buildings, 6 leaves, 5 pieces of furniture, the broken gatehouse', () => {
  assert.equal(ids.length, 20);
  assert.equal(new Set(ids).size, 20);
  for (const [part, n] of [['house-', 8], ['door-', 6], ['furn-', 5], ['rampart-gatehouse-broken', 1]]) assert.equal(ids.filter(i => i.startsWith(`env-toyorc-${part}`)).length, n, part);
  const old = fs.readdirSync(path.join(root, 'assets/catalog/models')).map(f => f.replace(/\.json$/, '')).filter(i => /^env-(orchouse|furniture-orc)-/.test(i));
  const table = runLayout('--mapping').stdout;
  for (const id of [...old, 'env-ashlands-fortress-gatehouse-broken']) assert.ok(table.includes(`| \`${id}\` |`), id);
});

test('contracts, doorways, leaf sweeps, loot spots, closed walls and headroom hold', () => {
  const r = runLayout('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /long-hut: \d+ boxes, 2 leaves swept, 3 container spots free/);
  assert.match(r.stdout, /watchtower: \d+ boxes, 0 leaves swept, 1 container spots free/);
  assert.match(r.stdout, /toy orc buildings plan OK: 20 ids/);
});

test('the check reports every broken variant (negative test)', () => {
  const r = runLayout('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const n = [...r.stdout.matchAll(/negative check \(([^)]+)\): (\d+) errors/g)];
  assert.ok(n.length >= 26, `${n.length} negative checks`);
  for (const [, label, errors] of n) assert.ok(Number(errors) > 0, label);
  for (const label of ['hinge moved', 'tusk in the leaf sweep', 'wall left out', 'loot spot walled off', 'ladder blocked', 'chest hinge moved', 'broken gatehouse lane blocked']) assert.ok(n.some(m => m[1] === label), label);
  assert.match(r.stdout, /selftest OK/);
});

test('every id has a spec, a sidecar and a design entry within the limits', () => {
  const pics = JSON.parse(read('assets/catalog/catalog-pictures.json'));
  for (const id of ids) {
    const s = spec(id);
    assert.equal(s.realm, 'orc', id);
    for (const m of s.modules) {
      assert.ok(m.triangles <= MAX, `${id}: ${m.name} ${m.triangles}`);
      for (const e of m.extentStuds) assert.ok(e < 64, `${id}: ${m.name} ${e}`);
    }
    const side = JSON.parse(read(`assets/catalog/models/${id}.json`));
    assert.deepEqual(side.realms, ['orc'], id);
    const row = read('assets/catalog/roblox-model-ids-toyorc.md').match(new RegExp(`\\| ${id} \\| (\\d+) \\| Approved \\|`));
    assert.ok(row, `${id}: no row in the asset id table`);
    assert.deepEqual(side.ids, [{type: 'Model', id: row[1], state: 'current'}], id);
    assert.ok(side.summary && side.tags.length && side.placement, id);
    assert.match(s.approval, /not walk-tested; no owner approval recorded$/, id);
    assert.ok(s.approval.includes(`uploaded (Model ${row[1]}`) && !s.approval.includes('not uploaded'), `${id}: spec approval`);
    assert.ok(s.colour.studioStatus.startsWith(`uploaded (Model ${row[1]}`), `${id}: spec studioStatus`);
    assert.ok(!/not uploaded/.test(side.notes), `${id}: sidecar notes`);
    assert.ok(!/feat\/robelior-mountains|unmerged/.test(JSON.stringify([s, side])), `${id}: stale branch wording`);
    const d = pics[id]?.design;
    assert.ok(d, `${id}: no design entry in catalog-pictures.json`);
    const [x0, y0, x1, y1] = d.crop;
    assert.ok(0 <= x0 && x0 < x1 && x1 <= d.sheetSize[0] && 0 <= y0 && y0 < y1 && y1 <= d.sheetSize[1], `${id}: crop outside the sheet`);
  }
});

test('furniture keeps the old mesh names; door leaves are one mesh', () => {
  for (const id of ids.filter(i => i.includes('-furn-'))) assert.deepEqual(spec(id).modules.map(m => m.name), spec(id.replace('env-toyorc-furn-', 'env-furniture-orc-')).modules.map(m => m.name), id);
  for (const id of ids.filter(i => i.includes('-door-'))) assert.deepEqual(spec(id).modules.map(m => m.name), ['leaf'], id);
});

// exports are git-ignored (CI has no Blender): this GLB test skips when they are absent
test('GLBs: COLOR_0 on every primitive and at most 3000 triangles per mesh', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(root, 'assets/export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const b = fs.readFileSync(f);
    const j = JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
    for (const m of j.meshes) {
      let tris = 0;
      for (const p of m.primitives) {
        tris += j.accessors[p.indices].count / 3;
        assert.ok('COLOR_0' in p.attributes, `${id}: ${m.name} has no COLOR_0`);
        checked++;
      }
      assert.ok(tris <= MAX, `${id}: ${m.name} has ${tris} triangles`);
    }
  }
  if (!checked) return t.skip('no exports of the building kit on disk');
});

test('data file, floor plans and the table of the document are current', () => {
  const r = runLayout('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const text = read('tools/studio/toy_orc_buildings_data.luau');
  for (const id of ids) assert.ok(text.includes(`"${id}"`), id);
  const m = runLayout('--mapping');
  assert.equal(m.status, 0, m.stderr);
  assert.ok(read('docs/TOY-ORC-BUILDINGS.md').includes(m.stdout.replace(/\r\n/g, '\n').trim()), 'stale table: py -I tools/gen/toy_orc_buildings_layout.py --mapping');
});
