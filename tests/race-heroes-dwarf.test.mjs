import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const dwarf = json('assets/specs/characters-hero-dwarf-v1.json');
const b = dwarf.bodyTypes.hero_dwarf;
const low = p => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] - b.scaledSizesStuds[p][1] / 2;
const sole = low('LeftFoot');
const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);

test('dwarf hero proportions: longer legs, shorter arms, smaller head at unchanged height', () => {
  within(b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole, 4.55, 4.61, 'skull top');
  within(b.scalesByPart.Head[1] / 1.02, 0.90, 0.94, 'head against the first draft');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), elbow = joint(`${s}LowerArm`, `${s}Elbow`), wrist = joint(`${s}Hand`, `${s}Wrist`);
    within(hip, 1.90, 1.96, 'hip joint');
    within(knee / hip, 0.55, 0.61, 'knee / hip height');
    within(shoulder, 3.07, 3.14, 'shoulder joint');
    within((shoulder - wrist) / hip, 0.60, 0.68, 'arm without hand / leg (first draft 0.90)');
    within((elbow - wrist) / (shoulder - elbow), 0.80, 0.95, 'forearm / upper arm');
    within(low(`${s}Hand`) - sole, 1.27, 1.34, 'finger tips');
    assert.ok(low(`${s}Hand`) - sole > knee + 0.1, 'finger tips end above the knee');
    assert.equal(b.scalesByPart[`${s}Hand`].join(), '1,1,1');
  }
});

test('dwarf hero stays stocky: shoulders and torso as broad as in the first draft', () => {
  assert.ok(b.scaledSizesStuds.UpperTorso[0] > 2.4);
  assert.ok(b.scaledSizesStuds.UpperTorso[0] / 4.58 > 0.5, 'torso width / body height');
  assert.ok(b.scaledSizesStuds.LeftUpperLeg[0] >= 0.74);
});

test('dwarf hero armour: caps are the measured maxima, the beard only touches the collar', () => {
  const c = dwarf.qa.crossQa;
  const worst = styles => Math.max(...c.overlaps.filter(o => o.styles.join('|') === styles.join('|')).map(o => o.triangles));
  for (const a of c.allowed) assert.equal(a.capPerModulePair, worst(a.styles), a.styles.join('|'));
  const beard = c.overlaps.filter(o => o.styles.includes('dwarf_beard'));
  assert.ok(beard.every(o => o.styles.includes('dwarf_gorget') && o.triangles <= 12), JSON.stringify(beard));
  const p = dwarf.qa.kitQa.pairs;
  for (const a of p.allowed) {
    const key = [...a.styles, a.scope].join('|');
    assert.equal(a.capPerModulePair, Math.max(...p.overlaps.filter(o => [...o.styles, o.scope].join('|') === key).map(o => o.triangles)), key);
  }
  assert.deepEqual(dwarf.qa.moduleErrors, []);
});

test('dwarf hero sidecar: the uploaded model with the old proportions is superseded', () => {
  const id = json('assets/catalog/models/characters-hero-dwarf-v1.json').ids.find(i => i.id === '133142309539235');
  assert.equal(id.state, 'superseded');
});
