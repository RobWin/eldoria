import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {UPLOADED, UPLOADED_SCENE} from './elfland-uploaded.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const ids = [...UPLOADED].sort();                 // the pack holds the uploaded modules only
const specs = Object.fromEntries(ids.map(id => [id, read(`assets/specs/${id}.json`)]));
const city = read('tools/gen/elfland_city_baum2.json');
const near = (a, b, tol, what) => a.forEach((v, i) => assert.ok(Math.abs(v - b[i]) <= tol, `${what}: ${a} / ${b}`));

const py = [['py', '-I'], ['python3', '-I'], ['python', '-I']].find(c => spawnSync(c[0], [...c.slice(1), '--version'], {encoding: 'utf8'}).status === 0);
const noPy = py ? false : 'no Python 3 here';
const noGlb = noPy || (ids.every(id => fs.existsSync(path.join(root, `assets/export/${id}.glb`))) ? false : 'assets/export is not tracked: GLBs are missing');
const noLune = noPy || (spawnSync('lune', ['--version']).status === 0 ? false : 'no lune here');
const temp = [];
test.after(() => temp.forEach(d => fs.rmSync(d, {recursive: true, force: true})));
function build(...args) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'elfland-pack-'));
  temp.push(dir);
  const r = spawnSync(py[0], [...py.slice(1), path.join(root, 'tools/gen/elfland_pack.py'), '--out', dir, ...args], {encoding: 'utf8'});
  assert.equal(r.status, 0, r.stderr);
  return dir;
}
let shared;
const data = () => shared ??= build('--data-only');
const files = dir => fs.readdirSync(dir, {recursive: true, withFileTypes: true}).filter(e => e.isFile()).map(e => path.join(e.parentPath, e.name)).sort();

const scene = [...UPLOADED_SCENE].sort();
const sceneSpecs = Object.fromEntries(scene.map(id => [id, read(`assets/specs/${id}.json`)]));
const noSceneGlb = noPy || (scene.every(id => fs.existsSync(path.join(root, `assets/export/${id}.glb`))) ? false : 'assets/export is not tracked: GLBs are missing');
let sceneShared;
const sceneData = () => sceneShared ??= build('--pack', 'scene', '--data-only');

// Second decoder, written from the format description in elfland_pack.py encode().
function decode(text) {
  const [magic, names, stream] = text.split('|').length === 3 ? text.split('|') : [text.split('|')[0], text.split('|')[1], text.split('|').slice(2).join('|')];
  assert.equal(magic, 'ELF1');
  const alphabet = Array.from({length: 94}, (_, i) => String.fromCharCode(33 + i)).filter(c => !`"'\\[]\``.includes(c));
  let at = 0;
  const u = () => { let n = 0, f = 1; for (;;) { const d = alphabet.indexOf(stream[at++]); assert.ok(d >= 0); n += d % 44 * f; if (d < 44) return n; f *= 44; } };
  const s = () => { const n = u(); return n % 2 ? -(n + 1) / 2 : n / 2; };
  const list = f => Array.from({length: u()}, f), three = f => [f() / 1000, f() / 1000, f() / 1000];
  const modules = names.split(',').map(n => 'env-elfland-' + n);
  const meshes = list(() => ({module: modules[u()], suffix: ['', '_Neon', '_Water'][u()], offset: three(s), size: three(u), triangles: u()}));
  const shapes = list(() => ({module: modules[u()], shape: ['block', 'wedge', 'cylinder'][u()], center: three(s), size: three(u), yawDeg: s() / 1000, rotXDeg: s() / 1000, walkable: u() === 1}));
  const pads = list(() => ({pos: [s() / 1000, s() / 1000], radius: u() / 1000, z: s() / 1000}));
  const rect = [s(), s(), s(), s()].map(v => v / 1000);
  const items = list(() => {
    const id = modules[u()], flag = u(), scale = u() ? 1000 : 1, turn = u() ? 90 : 1 / 1000, p = [0, 0, 0];
    return list(() => { for (let a = 0; a < 3; a++) p[a] += s(); return {id, flag, pos: p.map(v => v / scale), yaw: u() * turn}; });
  }).flat();
  assert.equal(at, stream.length, 'nothing left over');
  return {modules, meshes, shapes, pads, rect, items};
}

test('elfland pack: the same bytes twice, one node per mesh at the origin, names survive an import', {skip: noGlb}, () => {
  const [a, b] = [build(), build()];
  const names = files(a).map(f => path.relative(a, f));
  assert.deepEqual(files(b).map(f => path.relative(b, f)), names);
  for (const n of names) assert.ok(fs.readFileSync(path.join(a, n)).equals(fs.readFileSync(path.join(b, n))), `${n} differs`);

  const glb = fs.readFileSync(path.join(a, 'env-elfland-pack.glb')), size = glb.readUInt32LE(12);
  const doc = JSON.parse(glb.subarray(20, 20 + size).toString('utf8')), manifest = JSON.parse(fs.readFileSync(path.join(a, 'manifest.json'), 'utf8'));
  assert.equal(glb.readUInt32LE(8), glb.length);
  assert.equal(glb.readUInt32LE(20 + size), doc.buffers[0].byteLength);
  assert.deepEqual(doc.nodes.map(n => n.name), manifest.meshes.map(m => m.name));
  assert.equal(doc.scenes[0].nodes.length, doc.nodes.length);
  doc.nodes.forEach((n, k) => {
    assert.deepEqual(Object.keys(n).sort(), ['mesh', 'name']);
    assert.match(n.name, /^elfland_[a-z0-9_]+(_Neon|_Water)?$/);
    const prim = doc.meshes[n.mesh].primitives[0], pos = doc.accessors[prim.attributes.POSITION], m = manifest.meshes[k];
    near(pos.max.map((v, i) => (v + pos.min[i]) / 2), m.offset, 0.003, `${n.name} offset`);
    near(pos.max.map((v, i) => v - pos.min[i]), m.size, 0.003, `${n.name} size`);
    assert.equal(doc.accessors[prim.indices].count, 3 * m.triangles);
    assert.equal(/_Neon$/.test(doc.materials[prim.material].name), n.name.endsWith('_Neon'));
  });
  for (const v of doc.bufferViews) assert.ok(v.byteOffset % 4 === 0 && v.byteOffset + v.byteLength <= doc.buffers[0].byteLength);
});

test('elfland pack manifest: 55 modules, unique names, every proxy present, round hulls never one box', {skip: noPy}, () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(data(), 'manifest.json'), 'utf8'));
  assert.deepEqual(manifest.modules.map(m => m.id), ids);
  assert.equal(ids.length, 55);
  assert.ok(UPLOADED_SCENE.every(id => !manifest.modules.some(m => m.id === id)), 'a module of the scene pack is in the kit pack');
  assert.equal(new Set(manifest.meshes.map(m => m.name)).size, ids.reduce((n, id) => n + specs[id].modules.length, 0));
  for (const m of manifest.modules) {
    for (const p of specs[m.id].collision.proxies) {
      const own = m.colliders.filter(c => c.source === p.name), [w, d, h] = p.sizeStuds, [x, y, z] = p.centerStuds;
      if (p.fidelity === 'Hull') {
        assert.ok(own.some(c => c.shape === 'cylinder'), `${m.id} ${p.name}`);
        if (w === d && !p.walkable) assert.deepEqual(own.map(c => c.shape), ['cylinder']);
      } else assert.deepEqual(own.map(c => c.shape), [p.fidelity === 'Wedge' ? 'wedge' : 'block']);
      // the shapes together fill exactly the height of the proxy and stay inside its footprint
      const reach = (axis, sign) => Math.max(...own.map(c => sign * c.center[axis] + c.size[axis] / 2));
      near([reach(1, 1), reach(1, -1)], [z + h / 2, h / 2 - z], 0.002, `${m.id} ${p.name} height`);
      const slack = p.walkable && p.fidelity === 'Hull' ? 1.5 : 0.002;
      near([reach(0, 1), reach(0, -1), reach(2, 1), reach(2, -1)], [w / 2 + x, w / 2 - x, d / 2 - y, d / 2 + y], slack, `${m.id} ${p.name} footprint`);
    }
    assert.equal(m.colliders.length > 0, specs[m.id].collision.proxies.length > 0, m.id);
  }
});

test('elfland pack data: decodes to the manifest, the whole city and a row of all unused modules', {skip: noPy}, () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(data(), 'manifest.json'), 'utf8'));
  const d = decode(fs.readFileSync(path.join(data(), 'data.txt'), 'utf8'));
  assert.deepEqual(d.modules, ids);
  assert.deepEqual(d.meshes, manifest.meshes.map(({name, ...m}) => ({module: m.module, suffix: name.match(/(_Neon|_Water)?$/)[0], offset: m.offset, size: m.size, triangles: m.triangles})));
  assert.deepEqual(d.shapes, manifest.modules.flatMap(m => m.colliders.map(({source, ...c}) => ({module: m.id, ...c}))).map(c => ({module: c.module, shape: c.shape, center: c.center, size: c.size, yawDeg: c.yawDeg, rotXDeg: c.rotXDeg, walkable: c.walkable})));
  assert.deepEqual(d.pads, city.pads.map(p => ({pos: p.pos, radius: p.radius, z: p.z})));
  const key = i => [i.id, i.flag, ...i.pos.map(v => (v + 0).toFixed(3)), i.yaw.toFixed(3)].join(' ');
  const want = city.items.map(i => ({id: i.id, flag: i.grounded && !i.pad ? 1 : 0, pos: i.pos, yaw: (i.yaw + 360) % 360}));
  assert.deepEqual(d.items.filter(i => i.flag !== 2).map(key).sort(), want.map(key).sort());
  const used = new Set(city.items.map(i => i.id));
  assert.deepEqual(d.items.filter(i => i.flag === 2).map(i => i.id).sort(), ids.filter(id => !used.has(id)));
  assert.ok(d.rect.every(v => Math.abs(v) <= 300), `${d.rect} fits the area of half size 300`);
});

test('elfland pack snippets: small, ASCII, and together the exact tool and data', {skip: noPy}, () => {
  const dir = path.join(data(), 'chunks'), got = {tool: '', data: ''};
  for (const f of fs.readdirSync(dir).sort()) {
    const text = fs.readFileSync(path.join(dir, f), 'utf8');
    assert.ok(Buffer.byteLength(text) <= 4096 && /^[\n\x20-\x7e]*$/.test(text), f);
    const kind = f.match(/^\d\d-(tool|data)\.luau$/)?.[1];
    if (!kind) continue;
    const part = text.match(/local d=\[==\[\n([\s\S]*)\]==\]/)[1];
    let h = 5381;
    for (const c of Buffer.from(part)) h = (h * 33 + c) % 4294967296;
    assert.ok(text.includes(`#d==${part.length} and H(d)==${h},`), `${f} checksum`);
    got[kind] += part;
  }
  assert.equal(got.tool, fs.readFileSync(path.join(data(), 'tool.luau'), 'utf8'));
  assert.equal(got.data, fs.readFileSync(path.join(data(), 'data.txt'), 'utf8'));
});

test('elfland place tool: prepare, test, place and remove against fake Studio services', {skip: noLune}, () => {
  const r = spawnSync('lune', ['run', path.join(root, 'tests/elfland-place.luau'), data()], {encoding: 'utf8', maxBuffer: 1 << 26});
  assert.equal(r.status, 0, r.stderr);
  const out = JSON.parse(r.stdout), manifest = JSON.parse(fs.readFileSync(path.join(data(), 'manifest.json'), 'utf8'));
  assert.match(out.prepare, /OK: templates ready/);
  assert.match(out.turned, /yaw = 0 /);
  assert.match(out.damaged, /SIZE elfland_banner_leaf/);
  assert.match(out.test, /OK: the stair rises the right way/);
  assert.match(out.probe, /ground, city and row/);

  const mesh = Object.fromEntries(manifest.meshes.map(m => [m.name, m])), colliders = Object.fromEntries(manifest.modules.map(m => [m.id, m.colliders]));
  const group = g => out.parts.filter(p => p.group === g), ground = (x, z) => 20 + (x + 6000) * 0.02 - (z - 1500) * 0.01;
  const [ox, oy, oz] = out.root;
  assert.ok(out.parts.every(p => p.anchored));
  assert.ok(group('Visuals').every(p => !p.solid && !p.hidden && (p.material === 'Neon') === p.name.endsWith('_Neon')));
  assert.ok(group('Colliders').every(p => p.solid && p.hidden));
  assert.equal(group('Colliders').length, city.items.reduce((n, i) => n + colliders[i.id].length, 0));

  // every mesh centre and direction, computed here from the city file and the manifest
  const key = (n, p) => `${n} ${p.map(v => Math.round(v * 10)).join(' ')}`;
  const bag = new Map();
  for (const p of group('Visuals')) (bag.get(p.name) ?? bag.set(p.name, []).get(p.name)).push(p);
  let count = 0;
  for (const it of city.items) for (const name of manifest.modules.find(m => m.id === it.id).meshes) {
    const a = it.yaw * Math.PI / 180, [x, y, z] = mesh[name].offset;
    const loose = it.grounded && !it.pad, pad = city.pads.filter(p => Math.hypot(p.pos[0] - it.pos[0], p.pos[1] - it.pos[1]) <= p.radius).map(p => oy + p.z);
    const base = loose ? Math.max(ground(ox + it.pos[0], oz - it.pos[1]), ...pad) : oy + it.pos[2];
    const at = [ox + it.pos[0] + x * Math.cos(a) + z * Math.sin(a), base + y, oz - it.pos[1] - x * Math.sin(a) + z * Math.cos(a)];
    const hit = bag.get(name).findIndex(p => Math.hypot(...p.at.map((v, i) => v - at[i])) < 0.01 && Math.hypot(p.right[0] + Math.cos(a), p.right[2] - Math.sin(a)) < 0.001);
    assert.ok(hit >= 0, key(it.name, at));
    bag.get(name).splice(hit, 1);
    count++;
  }
  assert.equal(count, group('Visuals').length);

  // plinths: upright cylinders from the pad top down to the lowest ground
  assert.ok(group('Plinths').length === city.pads.length);
  group('Plinths').forEach((p, k) => {
    const pad = city.pads[k];
    assert.ok(p.shape === 'Cylinder' && Math.abs(Math.abs(p.right[1]) - 1) < 1e-6 && p.solid && !p.hidden);
    near([p.at[1] + p.size[0] / 2, p.size[1]], [oy + pad.z, 2 * pad.radius], 0.01, pad.name);
    assert.ok(p.at[1] - p.size[0] / 2 <= ground(ox + pad.pos[0], oz - pad.pos[1]));
  });
  // the unturned stair of the row: wedge high at -Z (module +y), mesh turned by 180 degrees
  const wedge = group('UnusedModules').filter(p => p.class === 'WedgePart');
  assert.equal(wedge.length, 1);
  near(wedge[0].back, [0, 0, -1], 1e-5, 'wedge');
  assert.ok(out.parts.filter(p => p.name === 'COL tree-trunk-a').every(p => p.shape === 'Cylinder' && Math.abs(Math.abs(p.right[1]) - 1) < 1e-6));

  assert.match(out.remove, /ElflandPack_City, ElflandPack_Test, ElflandPack_Templates/);
  assert.equal(out.left, 2, 'terrain and the foreign folder with the same name stay');
});

test('elfland scene pack: exactly the ten scene modules in one row, no city, no pads', {skip: noPy}, () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(sceneData(), 'manifest.json'), 'utf8'));
  const d = decode(fs.readFileSync(path.join(sceneData(), 'data.txt'), 'utf8'));
  assert.equal(scene.length, 10);
  assert.equal(manifest.pack, 'env-elfland-scene-pack.glb');
  assert.deepEqual(manifest.modules.map(m => m.id), scene);
  assert.deepEqual(d.modules, scene);
  assert.equal(d.meshes.length, scene.reduce((n, id) => n + sceneSpecs[id].modules.length, 0));
  assert.equal(d.shapes.length, scene.reduce((n, id) => n + sceneSpecs[id].collision.proxies.length, 0));
  assert.deepEqual(d.pads, []);
  assert.deepEqual(d.items.map(i => [i.id, i.flag, i.yaw]).sort(), scene.map(id => [id, 2, 0]));
  assert.ok(d.rect.every(v => Math.abs(v) <= 300) && d.rect[2] < -201, `${d.rect}: inside the area, west of the kit row`);
});

test('elfland scene pack GLB: one node per mesh, the same bytes twice', {skip: noSceneGlb}, () => {
  const [a, b] = [build('--pack', 'scene'), build('--pack', 'scene')];
  const glb = fs.readFileSync(path.join(a, 'env-elfland-scene-pack.glb'));
  assert.ok(glb.equals(fs.readFileSync(path.join(b, 'env-elfland-scene-pack.glb'))));
  const doc = JSON.parse(glb.subarray(20, 20 + glb.readUInt32LE(12)).toString('utf8'));
  const manifest = JSON.parse(fs.readFileSync(path.join(a, 'manifest.json'), 'utf8'));
  assert.equal(glb.readUInt32LE(8), glb.length);
  assert.deepEqual(doc.nodes.map(n => n.name), manifest.meshes.map(m => m.name));
});

test('elfland place tool with the scene pack: prepare, test, place and remove', {skip: noLune}, () => {
  const r = spawnSync('lune', ['run', path.join(root, 'tests/elfland-place.luau'), sceneData()], {encoding: 'utf8', maxBuffer: 1 << 26});
  assert.equal(r.status, 0, r.stderr);
  const out = JSON.parse(r.stdout);
  assert.match(out.prepare, /OK: templates ready/);
  assert.match(out.test, /OK: the waterfall rim rises the right way/);
  const colliders = scene.reduce((n, id) => n + sceneSpecs[id].collision.proxies.length, 0);
  assert.equal(out.parts.filter(p => p.group === 'Colliders' || p.group === 'Plinths' || p.group === 'Visuals').length, 0);
  assert.ok(out.parts.filter(p => p.group === 'UnusedModules' && p.hidden).length >= colliders);
  assert.equal(out.left, 2);
});
