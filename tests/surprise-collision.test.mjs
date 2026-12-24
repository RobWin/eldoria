import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { checkCollisionSpec } from '../tools/collision-spec.mjs';

const specs = path.resolve(import.meta.dirname, '..', 'assets/specs');
const ids = fs.readdirSync(specs).filter((f) => f.startsWith('env-surprise-') && f.endsWith('.json'));

test('surprise kit has specs to check', () => assert.ok(ids.length >= 90));
for (const f of ids) {
  test(`${f} declares collision proxies, openings and non-collidable parts`, () => {
    const spec = JSON.parse(fs.readFileSync(path.join(specs, f), 'utf8'));
    assert.deepEqual(checkCollisionSpec(spec), []);
  });
}
test('checker rejects a spec without collisionSpec and a blocked opening', () => {
  assert.equal(checkCollisionSpec({ id: 'env-surprise-x-y' }).length, 1);
  const bad = { id: 'env-surprise-x-y', collisionSpec: { proxies: [{ name: 'a', fidelity: 'Box', sizeStuds: [1, 1, 1], centerStuds: [0, 0, 0] }], nonCollidable: ['x'], passable: [{ name: 'door', blockedBy: ['COL a'] }], surfaceCoverage: 0.9 } };
  assert.equal(checkCollisionSpec(bad).length, 1);
});
test('other asset ids are ignored', () => assert.deepEqual(checkCollisionSpec({ id: 'env-greenvale-oak-a' }), []));
