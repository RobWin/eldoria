import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';

// bpy-free loop/joint/knee/travel checks for the preview-only wildlife motion clips.
function findPython() {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    const r = spawnSync(cmd[0], [...cmd.slice(1), '--version'], { encoding: 'utf8' });
    if (r.status === 0) return cmd;
  }
  return null;
}

test('wildlife motion clips close, use known joints and flex knees only', (t) => {
  const py = findPython();
  if (!py) return t.skip('no Python interpreter on PATH');
  const r = spawnSync(py[0], [...py.slice(1), 'tools/gen/creatures/check_wildlife_motion.py'], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /0 errors/);
});
