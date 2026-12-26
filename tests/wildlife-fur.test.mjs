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

test('deer fur report is current: its three map hashes equal the committed maps', () => {
  const rep = JSON.parse(read('assets/textures/creatures/creatures-deer-v1/creatures-deer-v1_fur-report.json').toString('utf8'));
  assert.equal(rep.assetId, 'creatures-deer-v1');
  assert.deepEqual(Object.keys(rep.maps).sort(), ['color', 'normal', 'roughness']);
  for (const m of Object.values(rep.maps)) {
    const p = `assets/textures/creatures/creatures-deer-v1/${m.file}`;
    assert.equal(crypto.createHash('sha256').update(read(p)).digest('hex'), m.sha256, `${p}: report is stale, re-run fur_texture.py --force --report`);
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

// Fur maps of the roe deer, rabbit, wolf, pig, sheep, goat, cow, horse, hen, rooster and goose (tools/gen/creatures/fur_species.py + fur_<species>.py). Only a
// provenance/QA report sits next to the maps; every hash below is recomputed, never trusted from the report.
import { execFileSync } from 'node:child_process';

const sha = (p) => crypto.createHash('sha256').update(read(p)).digest('hex');
const FUR_SPECIES = [
  ['creatures-roedeer-v1', 'roedeer'],
  ['creatures-rabbit-v1', 'rabbit'],
  ['creatures-wolf-v1', 'wolf'],
  ['creatures-pig-v1', 'pig'],
  ['creatures-sheep-v1', 'sheep'],
  ['creatures-goat-v1', 'goat'],
  ['creatures-cow-v1', 'cow'],
  ['creatures-horse-v1', 'horse'],
  ['creatures-hen-v1', 'hen', 10],
  ['creatures-rooster-v1', 'rooster', 10],
  ['creatures-goose-v1', 'goose', 10],
];
for (const [id, name, parts = 12] of FUR_SPECIES) {
  const dir = `assets/textures/creatures/${id}`;
  const reportPath = `${dir}/${id}_fur-report.json`;
  const have = fs.existsSync(path.join(root, reportPath));
  test(`${name} fur: report exists`, () => assert.ok(have, `${reportPath} is missing`));
  if (!have) continue;
  const rep = JSON.parse(read(reportPath).toString('utf8'));
  test(`${name} fur: three maps <= 1024 px, 8 bit, hashes recomputed`, () => {
    assert.equal(rep.assetId, id);
    assert.deepEqual(Object.keys(rep.maps).sort(), ['color', 'normal', 'roughness']);
    for (const [role, m] of Object.entries(rep.maps)) {
      const p = `${dir}/${m.file}`;
      assert.equal(m.file, `${id}_${role}.png`);
      assert.equal(sha(p), m.sha256, p);
      const buf = read(p);
      const w = buf.readUInt32BE(16), h = buf.readUInt32BE(20);
      assert.ok(w <= 1024 && h <= 1024, `${p} ${w}x${h}`);
      assert.equal(buf[24], 8);
      assert.equal(buf[25], role === 'roughness' ? 0 : 2);
    }
  });
  test(`${name} fur: provenance, source and fur blend hashes, clean QA`, () => {
    assert.match(rep.provenance, /own work/);
    assert.match(rep.licence, /no third-party/);
    assert.equal(sha(rep.sourceBlend.path), rep.sourceBlend.sha256);
    assert.equal(sha(rep.furBlend.path), rep.furBlend.sha256);
    assert.equal(rep.furBlend.path, `assets/source/${id}-fur.blend`);
    assert.equal(rep.uvLayer, 'FurUV');
    assert.equal(rep.measurements.uvOverlapTexels, 0);
    assert.equal(rep.measurements.geometryChanged, false);
    assert.deepEqual(rep.errors, []);
    assert.ok(rep.consumption.includes('FurUV'));
  });
  test(`${name} fur: blend keeps names, vertices and triangle count; one UV, one material, GLB has TEXCOORD_0`, (t) => {
    const blender = process.env.BLENDER;
    if (!blender || !fs.existsSync(blender)) return t.skip('set BLENDER to the pinned Blender 5.2.5 to run the contract check');
    const out = execFileSync(blender, ['--background', '--factory-startup', '--disable-autoexec', '--python-exit-code', '1',
      '--python', path.join(root, 'tools/gen/creatures/fur_check.py'), '--', path.join(root, rep.sourceBlend.path),
      path.join(root, rep.furBlend.path)], { encoding: 'utf8' });
    const line = out.split('\n').find((l) => l.startsWith('FURCHECK '));
    assert.ok(line, 'no FURCHECK line');
    const res = JSON.parse(line.slice(9));
    assert.deepEqual(res.errors, []);
    assert.equal(res.objects, parts);
    assert.equal(res.glbPrimitives, parts);
  });
}
