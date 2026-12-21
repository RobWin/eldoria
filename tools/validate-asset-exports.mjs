// Validates the extra GLBs listed in assets/specs/<id>.json (LODs, collision) with the basic checks of tools/glb.mjs
// and reports the POSITION bounds in file units (studs for the Greenvale hero slice).
// usage: node tools/validate-asset-exports.mjs <asset-id> [<asset-id> ...]
import { readFileSync, existsSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { inspectGlb } from './glb.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
function bounds(buf) {
  const len = buf.readUInt32LE(12);
  const g = JSON.parse(buf.toString('utf8', 20, 20 + len));
  const lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
  for (const m of g.meshes ?? []) for (const p of m.primitives ?? []) {
    const a = g.accessors[p.attributes.POSITION];
    for (let i = 0; i < 3; i++) { lo[i] = Math.min(lo[i], a.min[i]); hi[i] = Math.max(hi[i], a.max[i]); }
  }
  return hi.map((h, i) => +(h - lo[i]).toFixed(3));
}
let bad = 0;
for (const id of process.argv.slice(2)) {
  const spec = JSON.parse(readFileSync(join(root, 'assets/specs', id + '.json'), 'utf8'));
  const files = [join('assets/export', id + '.glb')];
  for (const l of Object.values(spec.lods ?? {})) files.push(l.export);
  if (spec.collision?.export) files.push(spec.collision.export);
  for (const f of files) {
    const p = join(root, f);
    if (!existsSync(p)) { console.log(`MISSING ${f}`); bad++; continue; }
    const buf = readFileSync(p);
    const r = inspectGlb(buf, { maxTriangles: spec.maxTriangles, maxTrianglesPerMesh: spec.maxTrianglesPerMesh });
    const meshAxes = bounds(buf);
    console.log(`${r.ok ? 'ok  ' : 'FAIL'} ${f} tris=${r.totalTriangles} materials=${r.materials} bytes=${r.bytes} local mesh bounds, node transforms NOT applied (gltf x,y,z)=${meshAxes.join('x')}${r.ok ? '' : ' ' + r.issues.join('; ')}`);
    if (!r.ok) bad++;
  }
}
process.exitCode = bad ? 1 : 0;
