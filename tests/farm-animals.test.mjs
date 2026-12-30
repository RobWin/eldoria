// Farm animals (tools/gen/creatures): the committed spec, source blend, generator and catalog sidecar of each
// animal agree; quadrupeds use the CreaturePose quad rig, birds the 10-part bird rig. No Blender needed.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');

const QUADS = ['pig', 'sheep', 'goat', 'cow', 'horse'];
const BIRDS = ['hen', 'rooster', 'goose'];
const QUAD_PARTS = ['Torso', 'Head', 'Tail1', 'Tail2', 'UpperLeg_FL', 'UpperLeg_FR', 'UpperLeg_BL', 'UpperLeg_BR',
  'LowerLeg_FL', 'LowerLeg_FR', 'LowerLeg_BL', 'LowerLeg_BR'];
const BIRD_PARTS = ['Body', 'Neck', 'Head', 'Wing_L', 'Wing_R', 'UpperLeg_L', 'UpperLeg_R', 'Foot_L', 'Foot_R', 'Tail'];
const BIRD_JOINTS = ['Root', 'Neck', 'Head', 'Tail', 'Wing_L', 'Wing_R', 'Hip_L', 'Hip_R', 'Ankle_L', 'Ankle_R'];
const poseSource = read('src/shared/Eldoria/CreaturePose.luau');
const QUAD_JOINTS = [...poseSource.match(/CreaturePose\.QuadJoints = \{([^}]*)\}/)[1].matchAll(/"(\w+)"/g)].map((m) => m[1]);

for (const name of [...QUADS, ...BIRDS]) {
  const bird = BIRDS.includes(name);
  test(`farm animal ${name}: spec, rig and files agree`, () => {
    const id = `creatures-${name}-v1`;
    const spec = JSON.parse(read(`assets/specs/${id}.json`));
    const prefix = `${spec.creature}_`;
    assert.equal(spec.id, id);
    assert.equal(spec.rigKind, bird ? 'Bird' : 'Quad');
    assert.deepEqual(spec.parts.map((p) => p.name.slice(prefix.length)), bird ? BIRD_PARTS : spec.creature === 'Wolf' ? [...QUAD_PARTS, 'Jaw'] : QUAD_PARTS);
    assert.deepEqual(spec.joints.map((j) => j.name), bird ? BIRD_JOINTS : spec.creature === 'Wolf' ? QUAD_JOINTS : QUAD_JOINTS.filter((j) => j !== 'Jaw'));
    const parts = new Set([...spec.parts.map((p) => p.name), 'HumanoidRootPart']);
    for (const j of spec.joints) assert.ok(parts.has(j.parentPart) && parts.has(j.childPart), j.name);
    assert.equal(spec.totalTriangles, spec.parts.reduce((n, p) => n + p.tris, 0));
    assert.ok(spec.totalTriangles <= spec.maxTriangles);
    for (const p of spec.parts) assert.ok(p.tris <= spec.maxTrianglesPerMesh && p.tris < 20000, p.name);
    assert.ok(Math.abs(spec.bboxStuds.lo[1]) <= 0.01, 'stands on the ground');
    assert.ok(fs.existsSync(path.join(root, spec.source)), spec.source);
    assert.ok(fs.existsSync(path.join(root, spec.generator)), spec.generator);
    assert.equal(JSON.parse(read(`assets/catalog/models/${id}.json`)).id, id);
  });
}

test('farm animals keep their relative size', () => {
  const height = (n) => JSON.parse(read(`assets/specs/creatures-${n}-v1.json`)).bboxStuds.hi[1];
  assert.ok(height('hen') < height('rooster') && height('rooster') < height('goose'));
  assert.ok(height('goose') < height('pig') + 0.1 && height('cow') < height('horse'));
});
