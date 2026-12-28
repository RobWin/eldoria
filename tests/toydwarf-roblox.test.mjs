import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

// Checks the generated data of tools/studio/vr_toydwarf.luau against the specs of the frozen commit (shallow clone: against the working tree).
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const P = 'env-toydwarf-';

// Reads the plain tables that the two generators write (strings, numbers, booleans, nested tables).
function readTable(file, start) {
  const text = fs.readFileSync(path.join(root, file), 'utf8');
  let i = text.indexOf(start) + start.length;
  const skip = () => { while (/[\s,]/.test(text[i])) i++; };
  const value = () => {
    skip();
    if (text[i] === '"') { const end = text.indexOf('"', i + 1), s = text.slice(i + 1, end); i = end + 1; return s; }
    if (text[i] !== '{') { const word = /^[\w.+-]+/.exec(text.slice(i, i + 40))[0]; i += word.length; return word === 'true' ? true : word === 'false' ? false : Number(word); }
    i++;
    const list = [], map = {};
    for (skip(); text[i] !== '}'; skip()) {
      const key = /^(?:(\w+)|\["([^"]+)"\]) = /.exec(text.slice(i, i + 120));
      if (key) { i += key[0].length; map[key[1] ?? key[2]] = value(); } else list.push(value());
    }
    i++;
    return Object.keys(map).length ? map : list;
  };
  return value();
}
const data = readTable('tools/studio/vr_toydwarf_data.luau', 'return ');
const bundle = readTable('tools/studio/vr_kit_manifest_toydwarf.luau', 'local manifest = ').bundles[0];
const ids = Object.keys(data.modules);
const readSpecs = () => {
  const files = ids.map(id => `assets/specs/${id}.json`);
  try {
    const text = execFileSync('git', ['show', ...files.map(f => `${data.rev}:${f}`)], {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1e8});
    return text.replace(/\r/g, '').split(/(?<=^\}\n)/m).map(part => JSON.parse(part));
  } catch {
    return files.map(f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8')));
  }
};
const specs = Object.fromEntries(readSpecs().map(spec => [spec.id, spec]));

const toRoblox = ([x, y, z]) => [x, z, -y];
const near = (a, b, eps, msg) => a.forEach((v, k) => assert.ok(Math.abs(v - b[k]) <= eps, `${msg}: ${a}, expected ${b}`));
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const EPS = 0.002;
// Point inside a Block or Wedge (Roblox wedge: upright face at local +Z, flat face at local -Y).
const inside = (shape, p, eps = EPS) => {
  const d = p.map((v, k) => v - shape.p[k]), x = shape.x ?? [1, 0, 0], y = shape.y ?? [0, 1, 0];
  const q = [dot(d, x), dot(d, y), dot(d, cross(x, y))], s = shape.s;
  if (q.some((v, k) => Math.abs(v) > s[k] / 2 + eps)) return false;
  return shape.shape === 'Block' || q[1] / s[1] <= q[2] / s[2] + eps;
};
// CFrame.Angles(0, yaw, 0) * scale, then the position: frame of the module -> layout.
const place = (item, [x, y, z]) => {
  const a = item.yaw * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), k = item.scale ?? 1;
  return [item.p[0] + k * (x * c + z * s), item.p[1] + k * y, item.p[2] + k * (z * c - x * s)];
};
const unplace = (item, [x, y, z]) => {
  const a = item.yaw * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), k = item.scale ?? 1;
  const [u, v] = [x - item.p[0], z - item.p[2]];
  return [(u * c - v * s) / k, (y - item.p[1]) / k, (u * s + v * c) / k];
};
const corners = b => [0, 1, 2, 3, 4, 5, 6, 7].map(n => b.p.map((v, k) => v + b.s[k] / 2 * (n >> k & 1 ? 1 : -1)));
// Is a point of the layout inside solid collision (closed door colliders not counted)?
const reach = Object.fromEntries(ids.map(id => [id, Math.max(...data.modules[id].boxes.flatMap(corners).map(c => Math.hypot(...c)))]));
const blocked = p => data.fills.some(f => inside({...f, shape: 'Block'}, p))
  || data.layout.some(item => Math.hypot(...p.map((v, k) => v - item.p[k])) <= reach[item.id] * (item.scale ?? 1) + 1 && data.modules[item.id].boxes.some(b => inside(b, unplace(item, p))));

test('31 modules, the same in data, manifest and specs; the glowing meshes are marked', () => {
  assert.equal(ids.length, 31);
  assert.deepEqual([...new Set(bundle.meshes.map(m => m.module))].sort(), [...ids].sort());
  assert.equal(bundle.meshCount, bundle.meshes.length + bundle.markers.length);
  assert.ok(bundle.meshCount <= 250 && bundle.bytes < 20e6);
  assert.ok(bundle.meshes.every(m => m.vertexColor && !m.neon && m.color.every(c => c === 1)), 'colours stay in the vertices');
  for (const id of ids) {
    const glows = specs[id].modules.some(m => m.name === `${id}_Neon`);
    assert.equal(bundle.meshes.filter(m => m.module === id && m.name.endsWith('__neon')).length, glows ? 1 : 0, id);
    assert.equal(bundle.meshes.filter(m => m.module === id).length, specs[id].modules.filter(m => m.name.startsWith(id)).length, `${id} meshes`);
  }
});

test('meshes and pivots of the bundle give the spec bounds: Blender (x, y, z) -> Roblox (x, z, -y)', () => {
  for (const id of ids) {
    const lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
    for (const m of bundle.meshes.filter(q => q.module === id)) for (let k = 0; k < 3; k++) {
      lo[k] = Math.min(lo[k], m.center[k] - m.size[k] / 2 - m.pivot[k]);
      hi[k] = Math.max(hi[k], m.center[k] + m.size[k] / 2 - m.pivot[k]);
    }
    const {min, max} = specs[id].boundsStuds;
    near(lo, [min[0], min[2], -max[1]], 0.01, `${id} low`);
    near(hi, [max[0], max[2], -min[1]], 0.01, `${id} high`);
    near(data.modules[id].bounds.p, lo.map((v, k) => (v + hi[k]) / 2), 0.01, `${id} bounds`);
  }
});

test('every placed id exists and every module is placed; nothing of the nature kit', () => {
  assert.ok(data.layout.length > 500);
  for (const item of data.layout) assert.ok(data.modules[item.id], item.id);
  assert.deepEqual([...new Set(data.layout.map(i => i.id))].sort(), [...ids].sort());
});

test('pieces of the scene are at their transformed places', () => {
  const [cx, cy] = data.centre;
  // Written out from render_scene(): id, Blender position, degrees, scale.
  for (const [n, at, yaw, scale] of [['viaduct-end', [31, 20, 0], 180, 1], ['stairs-carved', [-72, -14, 0], -90, 1], ['stairs-landing', [-48, -14, 0], 180, 1], ['cliff-hall-gate', [-48, 48, 16], 0, 1],
    ['cliff-hall-gate', [-48, 72, 48], 0, 1], ['cliff-hall-gate', [152, 20, 16], -90, 1], ['cliff-mine-gate', [0, 0, 0], 0, 1], ['crane', [21, -31, 0], -62, 1], ['ore-crystal-amber', [137, -10, -0.5], 60, 1.2],
    ['ore-cart', [0, -13, 1.1], 0, 1], ['rock-snow-small', [12, 32, 16], 200, 1]]) {
    const want = toRoblox([at[0] - cx, at[1] - cy, at[2]]);
    assert.ok(data.layout.some(i => i.id === P + n && i.p.every((v, k) => Math.abs(v - want[k]) < 0.002) && i.yaw === yaw && (i.scale ?? 1) === scale), `${n} at ${want}`);
  }
});

test('collision: boxes are exact, prisms are exact wedges, other hulls are contained', () => {
  let proxies = 0, hulls = 0, wedges = 0;
  for (const id of ids) {
    const {boxes, door} = data.modules[id];
    for (const proxy of specs[id].collision.proxies) {
      proxies++;
      const shapes = proxy.name === 'COL doors' ? [door.collider] : boxes.filter(b => b.name === proxy.name);
      assert.ok(shapes.length, `${id} ${proxy.name}`);
      if (proxy.fidelity === 'Box') {
        assert.equal(shapes.length, 1);
        near(shapes[0].p, toRoblox(proxy.centerStuds), EPS, `${id} ${proxy.name}`);
        near(shapes[0].s, [proxy.sizeStuds[0], proxy.sizeStuds[2], proxy.sizeStuds[1]], EPS, `${id} ${proxy.name}`);
        continue;
      }
      hulls++;
      const pts = proxy.verticesStuds.map(toRoblox);
      let seed = 7;
      const random = () => (seed = seed * 16807 % 2147483647) / 2147483647;
      const samples = [...pts];
      for (let n = 0; n < 400; n++) {
        const w = pts.map(() => -Math.log(random())), sum = w.reduce((a, b) => a + b);
        samples.push([0, 1, 2].map(k => pts.reduce((a, p, j) => a + p[k] * w[j] / sum, 0)));
      }
      for (const p of samples) assert.ok(shapes.some(b => inside(b, p, 0.01)), `${id} ${proxy.name}: hole at ${p}`);
      // Nothing sticks out of the box around the hull.
      for (const c of shapes.flatMap(corners)) if (!shapes.some(b => b.x)) c.forEach((v, k) => assert.ok(v >= Math.min(...pts.map(p => p[k])) - 0.01 && v <= Math.max(...pts.map(p => p[k])) + 0.01, `${id} ${proxy.name}`));
      if (/arch|ramp|cheek/.test(proxy.name)) {
        wedges++;
        assert.equal(shapes.filter(b => b.shape === 'Wedge').length, 1, `${id} ${proxy.name}`);
        // Prism volume = area of the section x length: vertices come as two equal ends.
        const a = [0, 2].find(k => new Set(pts.map(p => p[k])).size === 2 && [...new Set(pts.map(p => p[k]))].every(e => pts.filter(p => p[k] === e).length === pts.length / 2)), h = 2 - a;
        const end = pts.filter(p => p[a] === pts[0][a]).map(p => [p[h], p[1]]);
        const mid = end.reduce((m, p) => [m[0] + p[0] / end.length, m[1] + p[1] / end.length], [0, 0]);
        end.sort((p, q) => Math.atan2(p[1] - mid[1], p[0] - mid[0]) - Math.atan2(q[1] - mid[1], q[0] - mid[0]));
        const area = Math.abs(end.reduce((sum, p, n) => { const q = end[(n + 1) % end.length]; return sum + p[0] * q[1] - p[1] * q[0]; }, 0)) / 2;
        const length = Math.max(...pts.map(p => p[a])) - Math.min(...pts.map(p => p[a]));
        const volume = shapes.reduce((sum, b) => sum + b.s[0] * b.s[1] * b.s[2] * (b.shape === 'Wedge' ? 0.5 : 1), 0);
        assert.ok(Math.abs(volume - area * length) < 0.05, `${id} ${proxy.name}: volume ${volume}, expected ${area * length}`);
      } else assert.ok(shapes.every(b => b.shape === 'Block'));
    }
  }
  assert.deepEqual([proxies, hulls, wedges], [72, 28, 15]);
});

test('stairs rise towards -Z and end at the landing', () => {
  const ramp = data.modules[`${P}stairs-carved`].boxes.find(b => b.name === 'COL ramp');
  assert.equal(ramp.shape, 'Wedge');
  near(ramp.x, [-1, 0, 0], 0, 'a turn of 180 degrees about Y');
  near(ramp.y, [0, 1, 0], 0, 'upright');
  const height = z => { let y = 0; while (inside(ramp, [0, y + 0.05, z], 1e-6)) y += 0.05; return y; };
  for (const [z, y] of [[15.9, 0.05], [8, 4], [0, 8], [-8, 12], [-15.9, 15.95]]) assert.ok(Math.abs(height(z) - y) < 0.12, `height at z ${z}: ${height(z)}`);
  const flight = data.layout.find(i => i.id === `${P}stairs-carved`), landing = data.layout.find(i => i.id === `${P}stairs-landing`);
  const top = place(flight, [0, 16, -16]), local = unplace(landing, top);
  assert.ok(Math.abs(local[1] - 16) < EPS && Math.max(Math.abs(local[0]), Math.abs(local[2])) < 8.01, `top of the flight in the landing: ${local}`);
});

test('everything is inside the area, also the turned corners', () => {
  assert.equal(data.area, 600);
  const half = data.area / 2, {p, s} = data.bounds;
  const all = [...data.layout.flatMap(i => corners(data.modules[i.id].bounds).map(c => place(i, c))), ...data.fills.flatMap(corners)];
  for (const c of all) {
    assert.ok(Math.abs(c[0]) < half && Math.abs(c[2]) < half, `outside the area: ${c}`);
    c.forEach((v, k) => assert.ok(Math.abs(v - p[k]) <= s[k] / 2 + 0.02, `outside the bounds: ${c}`));
  }
  assert.ok(Math.abs(p[0]) < 1.1 && Math.abs(p[2]) < 1.1, 'centred');
});

test('gates: floor below, free passage and closed room behind; mine tunnel', () => {
  const gates = data.layout.filter(i => i.id === `${P}cliff-hall-gate`);
  assert.equal(gates.length, 3);
  const passages = [...gates.map(g => [g, 6, 22.5]), [data.layout.find(i => i.id === `${P}cliff-mine-gate`), 5, 39]];
  passages.forEach(([gate, half, depth], n) => {
    for (let z = 7.5; z > -depth; z -= 0.5) for (let x = -half; x <= half; x += 1) {
      for (const y of [2, 5, 9]) assert.ok(!blocked(place(gate, [x, y, z])), `passage ${n} is blocked at ${[x, y, z]}`);
      assert.ok([-0.02, -0.1, -0.2, -0.45].some(y => blocked(place(gate, [x, y, z]))), `passage ${n} has no floor at ${[x, z]}`);
    }
    // Rays from the middle of the room to the sides, the rear and up end at something solid.
    for (const z of [-9, -depth + 0.5]) for (const [dx, dy, dz] of [[1, 0, 0], [-1, 0, 0], [0, 0, -1], [0, 1, 0]]) {
      let t = 0;
      while (t < 45 && !blocked(place(gate, [dx * t, 4 + dy * t, z + dz * t]))) t += 0.25;
      assert.ok(t < 45, `room ${n} is open towards ${[dx, dy, dz]} at z ${z}`);
    }
  });
});

test('court and upper terrace have no hole up to the castle front', () => {
  const [court, upper] = data.layout.filter(i => i.id === `${P}cliff-hall-gate`);
  const solidBelow = (gate, x, z) => [-0.02, -0.2, -0.6].some(y => blocked(place(gate, [x, y, z])));
  for (let x = -63; x <= 63; x += 2.1) for (let z = 7; z < 39; z += 1.1) assert.ok(solidBelow(court, x, z), `hole in the court at ${[x, z]}`);
  for (let x = -47; x <= 47; x += 2.1) for (let z = Math.abs(x) > 32 ? -1 : 7; z < 22; z += 1.1) assert.ok(solidBelow(upper, x, z), `hole in the terrace at ${[x, z]}`);
});

test('doors: one collider, two leaves with the pivots of the spec, swinging inwards', () => {
  const doors = ids.filter(id => data.modules[id].door);
  assert.deepEqual(doors, [`${P}cliff-hall-gate`]);
  const {leaves} = data.modules[doors[0]].door;
  assert.equal(leaves.length, 2);
  leaves.forEach((leaf, n) => {
    const want = specs[doors[0]].fit.doors.leaves[n];
    near(leaf.hinge, toRoblox(want.pivotStuds), EPS, leaf.name);
    assert.equal(leaf.sign * 90, want.openDeg);
    const mesh = bundle.meshes.find(m => m.name === `toydwarf_cliff_hall_gate__${leaf.part}`);
    const d = [0, 2].map(k => mesh.center[k] - mesh.pivot[k] - leaf.hinge[k]), a = leaf.sign * Math.PI / 2;
    // Open: the middle of the leaf is behind the hinge (-Z) and beside the opening of 14 studs.
    const open = [d[0] * Math.cos(a) + d[1] * Math.sin(a), d[1] * Math.cos(a) - d[0] * Math.sin(a)];
    assert.ok(open[1] < -2, `${leaf.name} opens to the front`);
    assert.ok(Math.abs(leaf.hinge[0] + open[0]) > 7, `${leaf.name} stays in the opening`);
  });
});

test('turned by 180 degrees about the centre, the footprint stays inside the area', () => {
  const half = data.area / 2, {p, s} = data.bounds;
  // The tool mirrors the offset of the bounds; the extent stays.
  const centre = [-p[0], -p[2]];
  assert.ok(Math.abs(centre[0]) + s[0] / 2 < half && Math.abs(centre[1]) + s[2] / 2 < half);
  for (const c of [...data.layout.flatMap(i => corners(data.modules[i.id].bounds).map(q => place(i, q))), ...data.fills.flatMap(corners)]) {
    assert.ok(Math.abs(-c[0]) < half && Math.abs(-c[2]) < half, `outside the area: ${c}`);
    assert.ok(Math.abs(-c[0] - centre[0]) <= s[0] / 2 + 0.02 && Math.abs(-c[2] - centre[1]) <= s[2] / 2 + 0.02, `outside the turned bounds: ${c}`);
  }
});
