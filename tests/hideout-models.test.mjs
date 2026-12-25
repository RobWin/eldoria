// Drift test: src/shared/Eldoria/HideoutModels.luau must be exactly what tools/hideout-models.mjs generates from the
// tracked specs, sidecars and generator colours. A spec change without a regeneration fails here.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { OUTPUT, STAGES, blenderRotation, flatColours, gameRotation, render, stageData } from '../tools/hideout-models.mjs';

test('HideoutModels.luau is up to date', () => {
  const now = fs.readFileSync(OUTPUT, 'utf8').replace(/\r\n/g, '\n');
  assert.equal(now, render(), 'run: node tools/hideout-models.mjs');
});

test('the generator reads the flat colours and one current Model id per stage', () => {
  const colours = flatColours();
  assert.equal(colours.flame.hex.toUpperCase(), 'FF6410');
  assert.equal(colours['window glass'].alpha, 0.4);
  for (const stage of STAGES) assert.match(stageData(stage, colours).assetId, /^\d{10,}$/);
});

test('blender z rotation turns into a game y rotation', () => {
  const g = gameRotation([0, 0, 90]); // Blender x axis -> Blender y -> game -z
  assert.ok(Math.abs(g[2][0] - -1) < 1e-9 && Math.abs(g[0][0]) < 1e-9);
  const id = blenderRotation([0, 0, 0]).flat();
  assert.ok(id.every((v, i) => Math.abs(v - [1, 0, 0, 0, 1, 0, 0, 0, 1][i]) < 1e-12));
});
