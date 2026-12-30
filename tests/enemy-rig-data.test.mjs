// Drift test: src/server/EnemyRigData.luau must be what tools/gen/characters/enemy_rig_data.mjs generates, and its numbers must be the ones
// of the enemy specs (read here on their own, not through the generator).
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { FAMILIES, OUTPUT, assetIds, render } from '../tools/gen/characters/enemy_rig_data.mjs';

const root = new URL('../', import.meta.url);
const read = (path) => fs.readFileSync(new URL(path, root), 'utf8');
const data = fs.readFileSync(OUTPUT, 'utf8').replace(/\r\n/g, '\n');
const numbers = (text) => text.split(',').map(Number);
const near = (got, want, what) => got.forEach((v, i) => assert.ok(Math.abs(v - want[i]) < 1e-4, `${what}: ${got} / ${want}`));

test('EnemyRigData.luau is up to date', () => {
  assert.equal(data, render(), 'run: node tools/gen/characters/enemy_rig_data.mjs');
});

test('pivots, centres and mesh counts are the ones of the specs', () => {
  const blocks = data.split('\t\ttemplate = ').slice(1);
  assert.equal(blocks.length, FAMILIES.length);
  FAMILIES.forEach(({ spec: name, template }, index) => {
    const block = blocks[index];
    assert.ok(block.startsWith(`"${template}"`));
    const spec = JSON.parse(read(`assets/specs/${name}.json`));
    const parts = [...block.matchAll(/\t\t\t(\w+) = \{\n\t+centre = \{ (.+) \},\n\t+pivot = \{ (.+) \},\n\t+size = \{ (.+) \},/g)];
    assert.deepEqual(parts.map((p) => p[1]).sort(), Object.keys(spec.partCentresStuds).sort());
    assert.equal(parts.length, 15);
    for (const [, part, centre, pivot, size] of parts) {
      near(numbers(centre), spec.partCentresStuds[part], `${name} ${part} centre`);
      if (part !== 'LowerTorso') near(numbers(pivot), spec.jointPivotsStuds[part], `${name} ${part} pivot`);
      assert.ok(numbers(size).every((v) => v > 0.1 && v < 8), `${name} ${part} size`);
    }
    near([Number(block.match(/hipHeight = ([\d.]+)/)[1])], [spec.jointPivotsStuds.LeftUpperLeg[1]], `${name} hip`);
    const presets = [...block.matchAll(/id = "(\w+)", assetId = (\d+), meshCount = (\d+)/g)].map((p) => [p[1], p[2], Number(p[3])]);
    assert.deepEqual(presets, spec.presets.map((p) => [p.id, assetIds().get(p.id), p.meshCount]));
  });
});

test('forty-two presets, no id of the FigureLibrary roster', () => {
  const ids = [...data.matchAll(/id = "(\w+)", assetId/g)].map((p) => p[1]);
  assert.equal(new Set(ids).size, 42);
  assert.equal(assetIds().size, 42);
  const roster = read('src/server/RosterManifest.luau');
  assert.ok(roster.includes('id = "orc_ironjaw_v1"'));
  for (const id of ids) assert.ok(!roster.includes(`"${id}"`), id);
});
