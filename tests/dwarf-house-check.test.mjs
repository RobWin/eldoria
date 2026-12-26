import test from 'node:test';
import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {join, dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {findCoplanarOverlaps, doorwayIntrusions, stairClearWidth, boxBounds, groupHits, checkAll, allIds, COURT_DOOR, PLANE_TOL} from '../tools/dwarf-house-check.mjs';

// GLB frame: x, up (y), proud (z). A quad on the plane proud = p facing +z, as two triangles.
const quad = (x0, x1, y0, y1, p, mesh = 'm', flip = false) => {
  const a = [x0, y0, p], b = [x1, y0, p], c = [x1, y1, p], d = [x0, y1, p];
  return (flip ? [[a, c, b], [a, d, c]] : [[a, b, c], [a, c, d]]).map(v => ({mesh, v}));
};
const box = (x0, x1, y0, y1, z0, z1, mesh = 'b') => {
  const P = (x, y, z) => [x, y, z], t = [];
  const f = (a, b, c, d) => { t.push({mesh, v: [a, b, c]}, {mesh, v: [a, c, d]}); };
  f(P(x0, y0, z1), P(x1, y0, z1), P(x1, y1, z1), P(x0, y1, z1));   // +z
  f(P(x1, y0, z0), P(x0, y0, z0), P(x0, y1, z0), P(x1, y1, z0));   // -z
  f(P(x1, y0, z1), P(x1, y0, z0), P(x1, y1, z0), P(x1, y1, z1));   // +x
  f(P(x0, y0, z0), P(x0, y0, z1), P(x0, y1, z1), P(x0, y1, z0));   // -x
  f(P(x0, y1, z1), P(x1, y1, z1), P(x1, y1, z0), P(x0, y1, z0));   // +y
  f(P(x0, y0, z0), P(x1, y0, z0), P(x1, y0, z1), P(x0, y0, z1));   // -y
  return t;
};

test('overlapping same-facing coplanar faces are found', () => {
  const hits = findCoplanarOverlaps([...quad(0, 4, 0, 4, 0.5), ...quad(2, 6, 1, 3, 0.5)]);
  assert.ok(hits.reduce((s, h) => s + h.area, 0) > 3.9 && hits.reduce((s, h) => s + h.area, 0) < 4.1);
  assert.equal(groupHits(hits).length, 1);
});
test('a plane gap above the tolerance, opposite facing, touching edges and tiny overlaps are not reported', () => {
  assert.equal(findCoplanarOverlaps([...quad(0, 4, 0, 4, 0.5), ...quad(2, 6, 1, 3, 0.5 + PLANE_TOL * 2)]).length, 0);
  assert.equal(findCoplanarOverlaps([...quad(0, 4, 0, 4, 0.5), ...quad(2, 6, 1, 3, 0.5, 'n', true)]).length, 0);
  assert.equal(findCoplanarOverlaps([...quad(0, 4, 0, 4, 0.5), ...quad(4, 6, 0, 4, 0.5)]).length, 0);
  assert.equal(findCoplanarOverlaps([...quad(0, 4, 0, 4, 0.5), ...quad(3.95, 6, 0, 0.1, 0.5)]).length, 0);
});
test('two boxes whose front faces share a plane overlap; separated planes do not', () => {
  assert.ok(findCoplanarOverlaps([...box(0, 4, 0, 2, 0, 0.5), ...box(1, 3, 1, 3, 0, 0.5)]).length > 0);
  assert.equal(findCoplanarOverlaps([...box(0, 4, 0, 2, 0, 0.5), ...box(1, 3, 1, 3, 0, 0.56)]).filter(h => h.normal[2] > 0.9).length, 0);
});
test('doorway: a plinth crossing it or a high threshold is caught, a low threshold is allowed', () => {
  const door = {...COURT_DOOR};
  assert.ok(doorwayIntrusions(box(-9, 9, 0, 1.2, 0, 0.55), door).length > 0);
  assert.ok(doorwayIntrusions(box(-4.05, 4.05, 0, 0.45, 0, 0.7), door).length > 0);
  assert.equal(doorwayIntrusions(box(-4.05, 4.05, 0, 0.25, 0, 0.7), door).length, 0);
  assert.equal(doorwayIntrusions(box(4.3, 9, 0, 1.2, 0, 0.55), door).length, 0);
  assert.ok(doorwayIntrusions(box(3, 5, 5, 6, -0.5, 0.2), door).length > 0, 'full depth incl. behind the plane');
});
test('stair clear width needs rail boxes and 6 studs against the collision boxes', () => {
  const steps = [], rails = [];
  for (let i = 0; i < 3; i++) {
    steps.push(...box(i, i + 1, 0, i + 1, 0, 6.5, 'COL step ' + i));
    rails.push(...box(i, i + 1, 0, i + 3, 6.5, 7.0, 'COL rail ' + i));
  }
  const r = stairClearWidth(boxBounds([...steps, ...rails]));
  assert.equal(r.rails, 3);
  assert.ok(Math.abs(r.worst - 6.0) < 1e-9);
  const narrow = stairClearWidth(boxBounds([...steps, ...box(0, 3, 0, 5, 6.2, 7.0, 'COL rail 0')]));
  assert.ok(narrow.worst < 6.0);
});

const here = dirname(fileURLToPath(import.meta.url));
const exported = existsSync(join(here, '..', 'assets', 'export', 'env-dwarfhouse-stair-run.glb'));
test('exported env-dwarfhouse GLBs: no coplanar overlaps, clear court doorway, clear stair collision', {skip: !exported && 'assets/export is local-only and not built'}, () => {
  const {issues} = checkAll(allIds());
  assert.deepEqual(issues, []);
});
