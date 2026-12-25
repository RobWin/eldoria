// Fur texture pilot (creatures-deer-v1): the textured variant's maps exist, are <= 1024 px, match the hashes the
// spec records, and the spec/catalog describe the fur blend. If a --textured handoff export exists locally
// (git-ignored), its delivered maps must be byte copies of the committed ones and carry no vertex-colour layer.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import crypto from 'node:crypto';
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p));
const spec = JSON.parse(read('assets/specs/creatures-deer-v1.json').toString('utf8'));

test('spec records the three fur maps with matching size and hash', () => {
  assert.deepEqual(spec.textures.map((t) => t.role).sort(), ['colour', 'normal', 'roughness']);
  for (const t of spec.textures) {
    const buf = read(t.path);
    assert.equal(crypto.createHash('sha256').update(buf).digest('hex'), t.sha256, t.path);
    const w = buf.readUInt32BE(16), h = buf.readUInt32BE(20);
    assert.ok(w <= 1024 && h <= 1024, `${t.path} ${w}x${h}`);
    assert.deepEqual([w, h], t.size);
    assert.equal(buf[24], 8, 'bit depth');
    assert.equal(buf[25], t.channels === 1 ? 0 : 2, 'colour type');
  }
});

test('spec and catalog describe the fur blend and its provenance', () => {
  assert.ok(fs.existsSync(path.join(root, spec.textured.blend)));
  assert.equal(spec.textured.material, 'Deer_Fur');
  assert.match(spec.textured.provenance, /own work/);
  assert.match(spec.textured.handoff, /--textured/);
  assert.match(read('assets/catalog/models/creatures-deer-v1.json').toString('utf8'), /Fur-textured variant/);
});

test('local textured handoff export (if present) carries byte-identical maps and no colour layer', (t) => {
  const dir = path.join(root, 'assets/export/handoff/deer-fur');
  if (!fs.existsSync(path.join(dir, 'Deer.fbx'))) return t.skip('no local handoff export');
  for (const m of spec.textures) {
    assert.ok(read(path.join('assets/export/handoff/deer-fur', path.basename(m.path))).equals(read(m.path)), m.path);
  }
  assert.ok(!read('assets/export/handoff/deer-fur/Deer.fbx').includes('LayerElementColor'));
});
