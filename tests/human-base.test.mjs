// Human base bodies (tools/gen/characters/human_base.py): the spec must keep the originals' rig data, the budgets and
// the underwear materials. Geometry itself (surface, skin at the waist) is checked by the generator's QA.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {ROOT} from '../tools/model-catalog.mjs';

const read = id => JSON.parse(fs.readFileSync(path.join(ROOT, 'assets', 'specs', `${id}.json`), 'utf8'));
const spec = read('characters-human-base-v1');
const originals = new Map([...read('characters-human-body-v1').meshes, ...read('characters-human-people-v1').meshes]
  .map(m => [m.name, m]));
const meshes = new Map(spec.meshes.map(m => [m.name, m]));
const UNDERWEAR = ['Human_Underwear', 'Human_Underwear_Dark'];
const PAINTED = ['UpperTorso', 'LowerTorso', 'LeftUpperLeg', 'RightUpperLeg'];

test('both bodies have all 15 R15 parts within the budgets', () => {
  assert.deepEqual(Object.keys(spec.bodies).sort(), ['female', 'male']);
  for (const [sex, body] of Object.entries(spec.bodies)) {
    const parts = Object.entries(body.meshes).map(([part, name]) => {
      const mesh = meshes.get(name);
      assert.equal(mesh?.r15Part, part, `${sex} ${name}`);
      return mesh;
    });
    assert.equal(parts.length, 15, sex);
    const total = parts.reduce((sum, m) => sum + m.triangles, 0);
    assert.equal(total, body.triangles, sex);
    assert.ok(total <= spec.budgets.maxTrianglesBody, `${sex}: ${total}`);
    for (const m of parts.filter(m => m.r15Part !== 'Head')) {
      assert.ok(m.triangles <= spec.budgets.maxTrianglesPerPart, `${m.name}: ${m.triangles}`);
    }
  }
});

test('size, centre and rig attachments equal the originals', () => {
  for (const mesh of spec.meshes) {
    const source = originals.get(mesh.original ?? mesh.name);
    assert.ok(source, mesh.name);
    assert.deepEqual(mesh.sizeStuds, source.sizeStuds, mesh.name);
    assert.deepEqual(mesh.centreInReferencePartStuds, source.centreInReferencePartStuds, mesh.name);
    if (source.rigAttachments) {
      for (const [name, at] of Object.entries(source.rigAttachments)) {
        assert.deepEqual(mesh.rigAttachments[name].slice(0, 3), at.slice(0, 3), `${mesh.name} ${name}`);
      }
    }
  }
});

test('underwear is on the torso and upper legs only; everything else keeps bare skin', () => {
  for (const mesh of spec.meshes) {
    assert.ok(mesh.materials.length, mesh.name);
    assert.equal(mesh.materials.some(m => UNDERWEAR.includes(m)), PAINTED.includes(mesh.r15Part), mesh.name);
    assert.ok(!mesh.materials.includes('Human_Linen'), mesh.name);
  }
  for (const colour of UNDERWEAR) {
    for (const skin of Object.values(spec.skinTonesSrgb)) {
      const distance = Math.hypot(...skin.map((v, i) => v - spec.coloursSrgb[colour][i]));
      assert.ok(distance > 30, `${colour} is too close to a skin tone (${distance.toFixed(0)})`);
    }
  }
});
