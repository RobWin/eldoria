import assert from 'node:assert/strict';
import test from 'node:test';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const run = (cmd, args) => spawnSync(cmd, args, {encoding: 'utf8'});

test('modular kit split rules (tools/gen/characters/test_kit_split.py)', () => {
  const python = ['python3', 'python', 'py'].find(c => run(c, ['-c', '']).status === 0);
  assert.ok(python, 'no Python interpreter found');
  const r = run(python, ['-I', fileURLToPath(new URL('../tools/gen/characters/test_kit_split.py', import.meta.url))]);
  assert.equal(r.status, 0, r.stderr);
});
