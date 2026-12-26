// Assembly checks on the exported env-dwarfhouse-* GLBs (not on the generator's pre-finish geometry).
// GLB frame: x along the wall, y up, z proud of the wall plane (generator -y). Units: studs.
//   node tools/dwarf-house-check.mjs [id ...]   (default: all env-dwarfhouse-* visual GLBs in assets/export)
import {readFileSync, readdirSync, existsSync} from 'node:fs';
import {join, dirname} from 'node:path';
import {fileURLToPath} from 'node:url';

export const PLANE_TOL = 0.02;      // studs: two faces closer than this to one plane count as coplanar
export const NORMAL_COS = 0.9999;   // same facing: normals within ~0.8 degrees
export const MIN_AREA = 0.01;       // stud^2 of overlap that is reported
export const THRESHOLD_MAX = 0.3;   // the only allowance in a doorway: a threshold up to this height
export const COURT_DOOR = {halfWidth: 4.05, height: 8.0, depth: [-1.0, 1.0], eps: 0.01};   // walkway 8.1 clear up to 8 studs (corbel wedges above narrow the head to 7.5)

export function readGlbTriangles(buf) {
  if (buf.toString('ascii', 0, 4) !== 'glTF') throw Error('not a GLB');
  const jl = buf.readUInt32LE(12);
  const g = JSON.parse(buf.toString('utf8', 20, 20 + jl));
  const bin = buf.subarray(28 + jl, 28 + jl + buf.readUInt32LE(20 + jl));
  const comp = {5126: [4, 'readFloatLE'], 5123: [2, 'readUInt16LE'], 5125: [4, 'readUInt32LE'], 5121: [1, 'readUInt8']};
  const ncomp = {SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4};
  const read = (ai) => {
    const a = g.accessors[ai], bv = g.bufferViews[a.bufferView], [sz, fn] = comp[a.componentType], n = ncomp[a.type];
    const stride = bv.byteStride || sz * n, base = (bv.byteOffset || 0) + (a.byteOffset || 0), out = new Array(a.count);
    for (let i = 0; i < a.count; i++) { const r = []; for (let k = 0; k < n; k++) r.push(bin[fn](base + i * stride + k * sz)); out[i] = n === 1 ? r[0] : r; }
    return out;
  };
  const tris = [];
  for (const node of g.nodes || []) {
    if (node.mesh === undefined) continue;
    if (node.matrix || node.translation || node.rotation || node.scale) throw Error('node transforms are not supported: ' + node.name);
    const mesh = g.meshes[node.mesh];
    for (const p of mesh.primitives) {
      const pos = read(p.attributes.POSITION), idx = p.indices !== undefined ? read(p.indices) : pos.map((_, i) => i);
      for (let i = 0; i + 2 < idx.length; i += 3) tris.push({mesh: node.name || mesh.name, v: [pos[idx[i]], pos[idx[i + 1]], pos[idx[i + 2]]]});
    }
  }
  return tris;
}

const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];

function prepare(tris) {
  const out = [];
  for (const t of tris) {
    const c = cross(sub(t.v[1], t.v[0]), sub(t.v[2], t.v[0])), len = Math.hypot(...c);
    if (len < 1e-9) continue;
    const n = [c[0] / len, c[1] / len, c[2] / len];
    out.push({...t, n, area: len / 2, min: [0, 1, 2].map(k => Math.min(t.v[0][k], t.v[1][k], t.v[2][k])), max: [0, 1, 2].map(k => Math.max(t.v[0][k], t.v[1][k], t.v[2][k]))});
  }
  return out;
}

function polyArea(p) { let s = 0; for (let i = 0; i < p.length; i++) { const a = p[i], b = p[(i + 1) % p.length]; s += a[0] * b[1] - a[1] * b[0]; } return Math.abs(s) / 2; }

function clip(subject, a, b) {   // keep the left side of a->b (counter-clockwise clip polygon)
  const side = (p) => (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]);
  const out = [];
  for (let i = 0; i < subject.length; i++) {
    const p = subject[i], q = subject[(i + 1) % subject.length], sp = side(p), sq = side(q);
    if (sp >= 0) out.push(p);
    if ((sp >= 0) !== (sq >= 0)) { const t = sp / (sp - sq); out.push([p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])]); }
  }
  return out;
}

function overlapArea(A, B) {
  // project both triangles into A's plane basis
  const u = (() => { const e = sub(A.v[1], A.v[0]), l = Math.hypot(...e); return [e[0] / l, e[1] / l, e[2] / l]; })();
  const w = cross(A.n, u), o = A.v[0];
  const pr = (p) => { const d = sub(p, o); return [dot(d, u), dot(d, w)]; };
  const orient = (P) => (((P[1][0] - P[0][0]) * (P[2][1] - P[0][1]) - (P[1][1] - P[0][1]) * (P[2][0] - P[0][0])) < 0 ? [P[0], P[2], P[1]] : P);
  const P = orient(A.v.map(pr));
  let poly = orient(B.v.map(pr));
  for (let i = 0; i < 3 && poly.length; i++) poly = clip(poly, P[i], P[(i + 1) % 3]);
  return poly.length < 3 ? 0 : polyArea(poly);
}

/** Same-facing, coplanar (within planeTol) triangle pairs whose overlap exceeds minArea. */
export function findCoplanarOverlaps(rawTris, {planeTol = PLANE_TOL, normalCos = NORMAL_COS, minArea = MIN_AREA} = {}) {
  const T = prepare(rawTris).sort((a, b) => a.min[0] - b.min[0]);
  const hits = [];
  for (let i = 0; i < T.length; i++) {
    const A = T[i];
    for (let j = i + 1; j < T.length && T[j].min[0] <= A.max[0] + planeTol; j++) {
      const B = T[j];
      if (dot(A.n, B.n) < normalCos) continue;
      if (B.min[1] > A.max[1] + planeTol || A.min[1] > B.max[1] + planeTol || B.min[2] > A.max[2] + planeTol || A.min[2] > B.max[2] + planeTol) continue;
      if (B.v.some(p => Math.abs(dot(A.n, sub(p, A.v[0]))) > planeTol) || A.v.some(p => Math.abs(dot(B.n, sub(p, B.v[0]))) > planeTol)) continue;
      const area = overlapArea(A, B);
      if (area > minArea) hits.push({a: A.mesh, b: B.mesh, area, plane: +dot(A.n, A.v[0]).toFixed(2), lo: [0, 1, 2].map(k => Math.max(A.min[k], B.min[k])), hi: [0, 1, 2].map(k => Math.min(A.max[k], B.max[k])), at: [0, 1, 2].map(k => +((Math.max(A.min[k], B.min[k]) + Math.min(A.max[k], B.max[k])) / 2).toFixed(3)), normal: A.n.map(x => +x.toFixed(3))});
    }
  }
  return hits;
}

export function groupHits(hits) {
  const m = new Map();
  for (const h of hits) {
    const k = h.normal.join(',') + '|' + h.plane;
    const g = m.get(k) || {normal: h.normal, plane: h.plane, area: 0, n: 0, lo: [1e9, 1e9, 1e9], hi: [-1e9, -1e9, -1e9]};
    g.area += h.area; g.n++;
    for (let i = 0; i < 3; i++) { g.lo[i] = Math.min(g.lo[i], h.lo[i]); g.hi[i] = Math.max(g.hi[i], h.hi[i]); }
    m.set(k, g);
  }
  return [...m.values()].sort((a, b) => b.area - a.area);
}

function clipPoly3(poly, axis, value, keepGreater) {
  const out = [], f = (p) => (keepGreater ? p[axis] - value : value - p[axis]);
  for (let i = 0; i < poly.length; i++) {
    const p = poly[i], q = poly[(i + 1) % poly.length], fp = f(p), fq = f(q);
    if (fp >= 0) out.push(p);
    if ((fp >= 0) !== (fq >= 0)) { const t = fp / (fp - fq); out.push([0, 1, 2].map(k => p[k] + t * (q[k] - p[k]))); }
  }
  return out;
}

/** Triangles that intrude into the court doorway volume: |x| < halfWidth, 0..height up, over the full depth. Only a threshold <= thresholdMax high is allowed. */
export function doorwayIntrusions(rawTris, {halfWidth, height, depth, eps}, thresholdMax = THRESHOLD_MAX) {
  const lo = [-halfWidth + eps, thresholdMax + eps, depth[0] + eps], hi = [halfWidth - eps, height - eps, depth[1] - eps];
  const hits = [];
  for (const t of rawTris) {
    let poly = t.v;
    for (let k = 0; k < 3 && poly.length; k++) { poly = clipPoly3(poly, k, lo[k], true); if (poly.length) poly = clipPoly3(poly, k, hi[k], false); }
    if (poly.length >= 3) hits.push({mesh: t.mesh, min: [0, 1, 2].map(k => +Math.min(...poly.map(p => p[k])).toFixed(3)), max: [0, 1, 2].map(k => +Math.max(...poly.map(p => p[k])).toFixed(3))});
  }
  return hits;
}

/** Collision boxes of the stair collision GLB: clear width between the rail and the calm wall collision (proud 0.5), measured along z at every step. */
export function boxBounds(rawTris) {
  const b = new Map();
  for (const t of rawTris) {
    const e = b.get(t.mesh) || {min: [1e9, 1e9, 1e9], max: [-1e9, -1e9, -1e9]};
    for (const p of t.v) for (let k = 0; k < 3; k++) { e.min[k] = Math.min(e.min[k], p[k]); e.max[k] = Math.max(e.max[k], p[k]); }
    b.set(t.mesh, e);
  }
  return b;
}

export function stairClearWidth(boxes, wallProud = 0.5, bandLow = 0.6, bandHigh = 6.0) {
  // For every x slice with a step box: walking band is bandLow..bandHigh above the tread; the narrowest obstacle on the rail side counts.
  const steps = [...boxes].filter(([n]) => /^COL step /.test(n)), rails = [...boxes].filter(([n]) => /^COL rail /.test(n));
  if (!steps.length) throw Error('no step collision boxes');
  let worst = Infinity;
  for (const [, s] of steps) {
    const tread = s.max[1];
    let wall = s.max[2];       // the step box itself ends at the rail side
    for (const [, r] of rails) {
      if (r.max[0] <= s.min[0] + 1e-4 || r.min[0] >= s.max[0] - 1e-4) continue;
      if (r.max[1] < tread + bandLow || r.min[1] > tread + bandHigh) continue;
      wall = Math.min(wall, r.min[2]);
    }
    if (!rails.length) wall = s.max[2];
    worst = Math.min(worst, wall - wallProud);
  }
  return {worst, steps: steps.length, rails: rails.length};
}

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
export function checkAll(ids) {
  const issues = [], log = [];
  const dir = join(root, 'assets', 'export');
  for (const id of ids) {
    const tris = readGlbTriangles(readFileSync(join(dir, id + '.glb')));
    const hits = findCoplanarOverlaps(tris);
    for (const g of groupHits(hits)) issues.push(`${id}: coplanar overlap ${g.area.toFixed(2)} stud2 (${g.n} tri pairs) normal [${g.normal}] plane ${g.plane} x ${g.lo[0].toFixed(2)}..${g.hi[0].toFixed(2)} up ${g.lo[1].toFixed(2)}..${g.hi[1].toFixed(2)} proud ${g.lo[2].toFixed(2)}..${g.hi[2].toFixed(2)}`);
    log.push(`${id}: ${tris.length} tris, ${hits.length} coplanar overlaps (plane tol ${PLANE_TOL}, min area ${MIN_AREA}, normal cos ${NORMAL_COS})`);
    if (id === 'env-dwarfhouse-house-facade-court') {
      const dh = doorwayIntrusions(tris, COURT_DOOR);
      if (dh.length) issues.push(`${id}: doorway intrusion by ${dh.length} triangles, x ${Math.min(...dh.map(h => h.min[0]))}..${Math.max(...dh.map(h => h.max[0]))} up ${Math.min(...dh.map(h => h.min[1]))}..${Math.max(...dh.map(h => h.max[1]))} proud ${Math.min(...dh.map(h => h.min[2]))}..${Math.max(...dh.map(h => h.max[2]))}`);
      log.push(`${id}: doorway |x|<${COURT_DOOR.halfWidth}, up ${THRESHOLD_MAX}..${COURT_DOOR.height}, proud ${COURT_DOOR.depth}: ${dh.length} intrusions`);
    }
    if (id === 'env-dwarfhouse-stair-run') {
      const col = join(dir, id + '-collision.glb');
      if (!existsSync(col)) issues.push(id + ': collision GLB missing');
      else {
        const r = stairClearWidth(boxBounds(readGlbTriangles(readFileSync(col))));
        if (!(r.rails >= 1) || r.worst < 6.0 - 1e-4) issues.push(`${id}: collision clear width ${r.worst.toFixed(4)} (rail boxes ${r.rails}, need >= 6 and rails present)`);
        log.push(`${id}: collision clear width ${r.worst.toFixed(4)} over ${r.steps} step boxes, ${r.rails} rail boxes`);
      }
    }
  }
  return {issues, log};
}

export function allIds() {
  return readdirSync(join(root, 'assets', 'export')).filter(f => /^env-dwarfhouse-.*\.glb$/.test(f) && !f.endsWith('-collision.glb')).map(f => f.slice(0, -4)).sort();
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const ids = process.argv.slice(2).length ? process.argv.slice(2) : allIds();
  const {issues, log} = checkAll(ids);
  log.forEach(l => console.log(l));
  issues.slice(0, 200).forEach(l => console.log('FAIL', l));
  console.log(issues.length ? `${issues.length} issue(s)` : 'dwarf house assembly checks ok');
  process.exitCode = issues.length ? 1 : 0;
}
