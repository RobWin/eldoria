import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MAX = 3000;
const JUMP = 10.4; // highest jump of any race, studs
const read = f => fs.readFileSync(path.join(root, f), 'utf8').replace(/\r\n/g, '\n');

function run(...flags) {
  for (const [cmd, ...args] of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    if (spawnSync(cmd, [...args, '--version'], {encoding: 'utf8'}).status === 0) return spawnSync(cmd, [...args, 'tools/gen/toy_orc_plants_layout.py', ...flags], {encoding: 'utf8', cwd: root});
  }
  assert.fail('no Python interpreter (py -I / python3 -I / python -I) on PATH: the toy orc plant check cannot run');
}

const ids = run('--list').stdout.split(/\s+/).filter(s => s.startsWith('env-toyorc-'));
const spec = id => JSON.parse(read(`assets/specs/${id}.json`));
const short = id => id.replace('env-toyorc-', '');

test('the kit has the 16 asked modules and no id of the landscape kit', () => {
  assert.deepEqual(ids.map(short).sort(), ['fungus-ash-cluster', 'fungus-ember-a', 'fungus-ember-b', 'fungus-giant', 'mushroom-farm-a', 'mushroom-farm-b', 'pod-plant-a', 'pod-plant-b', 'root-arch',
    'thorn-hedge-arch', 'thorn-hedge-corner', 'thorn-hedge-end', 'thorn-hedge-straight', 'trophy-tree', 'vine-wall-a', 'vine-wall-b']);
  const other = read('tools/studio/toy_orc_landscape_data.luau');
  for (const id of ids) assert.ok(!other.includes(`asset = "${id}"`), id);
});

test('every module has a spec, a sidecar, a design entry and an honest status', () => {
  const pics = JSON.parse(read('assets/catalog/catalog-pictures.json')), table = read('assets/catalog/roblox-model-ids-toyorc.md');
  for (const id of ids) {
    const s = spec(id), side = JSON.parse(read(`assets/catalog/models/${id}.json`)), d = pics[id]?.design;
    assert.equal(s.realm, 'orc', id);
    for (const m of s.modules) assert.ok(m.triangles <= MAX, `${id}: ${m.name} ${m.triangles}`);
    assert.ok(!/toy_orc_landscape|TOY-ORC-LANDSCAPE/.test(JSON.stringify(s)), `${id}: names files of the landscape kit`);
    assert.deepEqual(side.realms, ['orc'], id);
    assert.ok(side.summary && side.tags.length && side.placement, id);
    assert.match(s.approval, /not walk-tested; no owner approval recorded$/, id);
    const row = table.match(new RegExp(`^\\| ${id} \\| (\\d+) \\|`, 'm'));
    if (row) {
      assert.deepEqual(side.ids, [{type: 'Model', id: row[1], state: 'current'}], id);
      assert.ok(s.approval.includes(`uploaded (Model ${row[1]}`) && !/not uploaded/.test(s.approval + side.notes), id);
    } else {
      assert.deepEqual(side.ids, [], id);
      assert.ok(s.approval.includes('not uploaded'), id);
    }
    assert.ok(d, `${id}: no design entry`);
    const [x0, y0, x1, y1] = d.crop;
    assert.ok(0 <= x0 && x0 < x1 && x1 <= d.sheetSize[0] && 0 <= y0 && y0 < y1 && y1 <= d.sheetSize[1], `${id}: crop outside the sheet`);
    assert.match(d.file, /^(robelior-design\/buildings-orc|toyorc\/orc-mountain-fortress)\.webp$/, id);
    assert.match(d.caption, /Stilvorbild \(keine direkte Vorlage\)/, id);
  }
});

test('hedges block above the highest jump and the arch leaves headroom', () => {
  const rows = run('--barriers').stdout.trim().split(/\r?\n/).map(l => l.split('\t'));
  assert.deepEqual([...new Set(rows.map(r => short(r[0])))].sort(), ['thorn-hedge-arch', 'thorn-hedge-corner', 'thorn-hedge-end', 'thorn-hedge-straight']);
  for (const [id, box, top] of rows) assert.ok(Number(top) > JUMP && Number(top) >= 15, `${id}: ${box} ${top}`);
  const crest = spec('env-toyorc-thorn-hedge-arch').collision.proxies.find(p => p.name === 'COL hedge crest');
  assert.ok(crest, 'arch has a crest collider');
});

test('soft plants have no collider, every other module has one', () => {
  const data = read('tools/studio/toy_orc_plants_data.luau');
  for (const id of ids) {
    const soft = /fungus-ember|vine-wall/.test(id), n = spec(id).collision.proxies.length;
    assert.equal(n === 0, soft, `${id}: ${n} proxies`);
    const block = data.match(new RegExp(`asset = "${id}",\n[\\s\\S]*?\\t\\t\\tboxes = \\{\n([\\s\\S]*?)\\t\\t\\t\\},`));
    assert.ok(block && block[0].includes(`solid = ${!soft}`), id);
    assert.deepEqual(spec(id).collision.proxies.map(p => p.name), [...block[1].matchAll(/^\t{4}\{ name = "([^"]+)"/gm)].map(m => `COL ${m[1]}`), id);
  }
});

test('plant plan passes: module rules, hedge run, closed ring and sample scene', () => {
  const r = run('--check');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /hedge_run: 5 modules, 4 joints, 0 open ends/);
  assert.match(r.stdout, /hedge_ring: 14 modules, 14 joints, 0 open ends/);
  assert.match(r.stdout, /toy orc plants plan OK: 16 modules/);
});

test('the check reports every broken variant (negative test)', () => {
  const r = run('--selftest');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  const n = [...r.stdout.matchAll(/negative check \(([^)]+)\): (\d+) errors/g)];
  assert.ok(n.length >= 22, `${n.length} negative checks`);
  for (const [, label, errors] of n) assert.ok(Number(errors) > 0, label);
  for (const label of ['hedge low enough to jump over', 'hedge stops before the join', 'arch narrowed', 'arch passage lower than the headroom', 'soft mushrooms with a collider', 'trophy tree without a collider', 'ring segment missing', 'thorn hanging into the passage']) assert.ok(n.some(m => m[1] === label), label);
  assert.match(r.stdout, /selftest OK/);
});

// exports are git-ignored (CI has no Blender): the next two tests skip when they are absent
test('GLBs: COLOR_0 on every primitive and at most 3000 triangles per mesh', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(root, 'assets/export', `${id}.glb`);
    if (!fs.existsSync(f)) continue;
    const b = fs.readFileSync(f), j = JSON.parse(b.toString('utf8', 20, 20 + b.readUInt32LE(12)));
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
  if (!checked) return t.skip('no exports of the plant kit on disk');
});

test('colliders match the exported meshes and the arches are free of mesh', t => {
  const r = run('--check-mesh');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  for (const id of ids) assert.match(r.stdout, new RegExp(`^(ok  |SKIP) ${short(id)}: `, 'm'), id);
  if (/mesh check: 0 of/.test(r.stdout)) return t.skip('no exports of the plant kit on disk');
  assert.match(r.stdout, /mesh check OK/);
});

test('data file and the module table of the document are current', () => {
  const r = run('--check-data');
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.ok(read('docs/TOY-ORC-PLANTS.md').includes(run('--table').stdout.replace(/\r\n/g, '\n').trim()), 'stale table: py -I tools/gen/toy_orc_plants_layout.py --table');
});

test('four old vegetation models point to this kit in both replacement tables', () => {
  const veg = read('docs/TOY-VEGETATION-REPLACEMENTS.md'), land = read('docs/TOY-ORC-LANDSCAPE.md');
  for (const [old, now] of [['fire-cap-a', 'fungus-ember-a'], ['fire-cap-b', 'fungus-ember-b'], ['charred-roots', 'root-arch'], ['bldg-ash-creeper-wall', 'vine-wall-a']]) {
    assert.match(veg, new RegExp(`^\\| env-veg-${old} \\| owned elsewhere \\(session\\): env-toyorc-${now}[ ,]`, 'm'), old);
    assert.match(land, new RegExp(`^\\| \`env-veg-${old}\` \\|.*\`env-toyorc-${now}\``, 'm'), old);
  }
});
