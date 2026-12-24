import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const orc = json('assets/specs/characters-race-heroes-v1.json');
const b = orc.bodyTypes.hero_orc;
const edge = (p, k) => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] + k * b.scaledSizesStuds[p][1] / 2;
const sole = edge('LeftFoot', -1);
const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);

test('orc hero proportions: longer legs, high shoulders, long arms, unchanged height and head', () => {
  within(b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole, 5.48, 5.52, 'skull top');
  assert.equal(b.scalesByPart.Head.join(), '1.04,1.04,1.04');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), tips = edge(`${s}Hand`, -1) - sole;
    within(hip, 2.50, 2.56, 'hip joint (first draft 2.19)');
    within(knee / hip, 0.55, 0.60, 'knee / hip height');
    within(shoulder, 3.97, 4.03, 'shoulder joint (first draft 3.86)');
    within(shoulder - tips, 2.25, 2.35, 'arm with hand (first draft 2.40)');
    within(tips, 1.67, 1.74, 'finger tips');
    assert.equal(b.scalesByPart[`${s}Hand`].join(), '1,1,1');
    assert.ok(edge(`${s}UpperArm`, 1) < edge('Head', -1) + 0.06, 'the deltoid stays at the level of the neck, below the chin');
  }
});

test('orc hero stays broad: torso and limb widths of the first draft', () => {
  assert.ok(b.scaledSizesStuds.UpperTorso[0] >= 2.2, `torso ${b.scaledSizesStuds.UpperTorso[0]}`);
  // first draft: arm box 0.857 (its lean axis reached higher), deltoid 0.78, thigh 0.72
  assert.ok(b.scaledSizesStuds.LeftUpperArm[0] >= 0.84 && b.scaledSizesStuds.LeftUpperLeg[0] >= 0.72);
});

test('orc hero armour: caps are the measured maxima, no unresolved shoulder ball, layer checks are not empty', () => {
  const c = orc.qa.crossQa, p = orc.qa.kitQa.pairs;
  for (const a of c.allowed) {
    const key = a.styles.join('|');
    assert.equal(a.capPerModulePair, Math.max(...c.overlaps.filter(o => o.styles.join('|') === key).map(o => o.triangles)), key);
  }
  for (const a of p.allowed) {
    const key = [...a.styles, a.scope].join('|');
    assert.equal(a.capPerModulePair, Math.max(...p.overlaps.filter(o => [...o.styles, o.scope].join('|') === key).map(o => o.triangles)), key);
  }
  assert.deepEqual(orc.qa.moduleErrors, []);
  assert.deepEqual(orc.qa.unresolvedFailures, []);
  for (const style of ['hero_mantle', 'hero_harness']) { // hand-shaped, without the displacement fit
    const row = Object.entries(orc.qa.layerQa.hero_orc_v1.verified).find(([k]) => k.startsWith(style));
    assert.ok(row && row[1].verified > 0, style);
  }
});

test('orc hero sidecar: the uploaded model with the old proportions is superseded', () => {
  const id = json('assets/catalog/models/characters-race-heroes-v1.json').ids.find(i => i.id === '118555624790828');
  assert.equal(id.state, 'superseded');
});
