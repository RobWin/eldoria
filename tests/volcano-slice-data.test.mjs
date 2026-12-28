import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

// tools/studio/vr_volcano_slice.luau carries a copy of the placements that tools/gen/robelior_slice_export.py writes to
// vr_volcano_slice_data.json (Studio cannot read the file). Both must stay equal.
const DIR = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'tools', 'studio');
const data = JSON.parse(fs.readFileSync(path.join(DIR, 'vr_volcano_slice_data.json'), 'utf8'));
const luau = fs.readFileSync(path.join(DIR, 'vr_volcano_slice.luau'), 'utf8');

const rows = text => text.split(';').map(r => r.split(',').map(Number));
const text = name => {
  const m = luau.match(new RegExp(`local ${name}\\s*=\\s*"([^"]*)"`));
  assert.ok(m, `${name} not found in the Luau file`);
  return rows(m[1]);
};
const table = Object.fromEntries([...luau.matchAll(/\["(ENV-\d+)"\]\s*=\s*\{\s*(\d+),\s*(\d+),\s*"([^"]*)",?\s*\}/g)]
  .map(m => [m[1], {visual: m[2], collision: m[3], placements: rows(m[4])}]));

test('Luau DATA has the same modules and placements as the exported JSON', () => {
  assert.equal([...luau.matchAll(/\["ENV-\d+"\]\s*=/g)].length, Object.keys(table).length, 'an entry has an unexpected form');
  assert.deepEqual(Object.keys(table).sort(), Object.keys(data.placements).sort());
  for (const [id, list] of Object.entries(data.placements)) assert.deepEqual(table[id].placements, list, id);
});

test('Luau ROUTE and BRANCH equal the exported JSON', () => {
  assert.deepEqual(text('ROUTE'), data.route);
  assert.deepEqual(text('BRANCH'), data.branch);
});
