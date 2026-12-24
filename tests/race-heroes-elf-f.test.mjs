import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const spec = json('assets/specs/characters-hero-elf-f-v1.json');
const b = spec.bodyTypes.hero_elf_f;
const low = p => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] - b.scaledSizesStuds[p][1] / 2;
const sole = low('LeftFoot');
const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);

test('female elf hero: leg and arm lengths are those of a slim adult human, unlike the first draft', () => {
  const h = b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole;
  within(h, 5.47, 5.53, 'skull top');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), elbow = joint(`${s}LowerArm`, `${s}Elbow`), wrist = joint(`${s}Hand`, `${s}Wrist`);
    within(hip, 2.77, 2.83, 'hip joint');
    within(knee, 1.55, 1.62, 'knee');
    within(shoulder, 4.25, 4.31, 'shoulder joint');
    within((shoulder - wrist) / hip, 0.56, 0.63, 'arm without hand / leg');
    within((elbow - wrist) / (shoulder - elbow), 0.74, 0.86, 'forearm / upper arm');
  }
  const tips = low('LeftHand') - sole; // the open hand
  within(joint('LeftUpperArm', 'LeftShoulder') - tips, 2.37, 2.47, 'arm with the open hand');
  assert.ok(tips > joint('LeftLowerLeg', 'LeftKnee') + 0.2, 'finger tips end above the knee');
});

test('female elf hero: head is smaller than in the first draft and she keeps adult head-to-body proportions', () => {
  within(b.scalesByPart.Head[1] / 0.89, 0.93, 0.97, 'head scale against the first draft');
  within(5.5 / b.scaledSizesStuds.Head[1], 4.8, 6, 'body height in head meshes (the mesh includes the neck)');
  assert.deepEqual(b.scalesByPart.LeftHand, [1, 1, 1]);
});

test('female elf hero: collar and plates follow the raised shoulder and leave no torso skin open', () => {
  const c = spec.qa.chestCoverage;
  const pivot = b.scaledAttachmentsStuds.UpperTorso.LeftShoulderRigAttachment[1] / b.scalesByPart.UpperTorso[1];
  within(c.shoulderPivotY - pivot, -0.05, 0.05, 'recorded shoulder pivot against the rig');
  for (const edge of [c.gorgetLowerEdgeY.front, c.gorgetLowerEdgeY.back]) {
    assert.ok(edge < c.cuirassTopY, `collar point ${edge} reaches over the cuirass edge ${c.cuirassTopY}`);
  }
  assert.ok(c.gorgetLowerEdgeY.sides < c.lowestSkinY.UpperTorso);
});

test('female elf hero: the uploaded model has the old proportions and is marked as superseded', () => {
  const ids = json('assets/catalog/models/characters-hero-elf-f-v1.json').ids;
  assert.equal(ids.find(i => i.id === '139438365208573').state, 'superseded');
});
