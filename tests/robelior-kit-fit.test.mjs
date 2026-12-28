import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const fit = JSON.parse(fs.readFileSync(new URL('../assets/characters/robelior-fit.json', import.meta.url), 'utf8'));
const PARTS = ['Head', 'UpperTorso', 'LowerTorso', 'UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'];
const triple = v => Array.isArray(v) && v.length === 3 && v.every(x => typeof x === 'number' && Number.isFinite(x) && x > 0);

test('fit spec: base scales and every race cover all nine part kinds with positive triples', () => {
  assert.deepEqual(Object.keys(fit.modelling.baseScales), PARTS);
  assert.deepEqual(Object.keys(fit.races.human.scales), PARTS);
  for (const p of PARTS) assert.ok(triple(fit.modelling.baseScales[p]) && triple(fit.races.human.scales[p]), p);
  for (const r of ['elf', 'dwarf', 'orc']) {
    assert.equal(fit.races[r].status, 'provisional', r);
    assert.deepEqual(Object.keys(fit.races[r].multiplesOfHuman), PARTS);
    for (const p of PARTS) assert.ok(triple(fit.races[r].multiplesOfHuman[p]), `${r} ${p}`);
  }
});

test('fit spec: one shared head form, the old block stays for carried pieces, layers are ordered', () => {
  const h = fit.head.form;
  for (const k of ['halfWidth', 'halfDepth', 'cornerRadius', 'edgeRadius', 'pillow']) assert.ok(h[k] > 0, k);
  assert.ok(h.chin < 0, 'the chin sits below the neck joint, in the scarf');
  assert.ok(h.eye > (h.chin + h.crown) / 2 && h.eye < h.crown, 'eyes lie above the middle of the head');
  const c = fit.head.corner;
  assert.ok(h.cornerRadius > c.B.radius && h.edgeRadius > c.B.bevel, 'clearly rounder than the old block');
  assert.ok(h.cornerRadius < h.halfDepth && h.edgeRadius < h.cornerRadius);
  assert.equal(fit.head.halfWidth, 0.715);
  assert.deepEqual(c.B, {radius: 0.36, bevel: 0.32});
  assert.deepEqual(c.A, {radius: 0.25, bevel: 0.23});
  assert.deepEqual(c.C, {radius: 0.56, bevel: 0.28});
  assert.equal(c.default, 'B');
  const order = fit.layers.order;
  for (const [slot, s] of Object.entries(fit.slots)) assert.ok(order.includes(s.layer) && s.standoff > 0, slot);
  const rank = s => order.indexOf(fit.slots[s].layer);
  assert.ok(rank('underwear') < rank('outfit') && rank('outfit') <= rank('belt') && rank('belt') < rank('shoulders') && rank('shoulders') < rank('cape'));
});

test('fit spec: grip mirrors, skin tint is neutral, tones and slot mapping exist', () => {
  const g = fit.grip;
  assert.deepEqual(g.leftHandCentreStuds, [-g.rightHandCentreStuds[0], g.rightHandCentreStuds[1], g.rightHandCentreStuds[2]]);
  assert.equal(fit.skin.neutralTint.length, 3);
  for (const t of Object.values(fit.skin.tones)) assert.ok(t.skin.length === 3 && t.skinShade.length === 3);
  assert.deepEqual(['torso', 'boots', 'helmet', 'hair'].map(k => fit.naming.slotMapping[k]), ['outfit', 'footwear', 'headgear', 'hairstyle']);
});

test('fit spec: the rounded head lies inside the headgear cavity with the stated standoff', () => {
  const {form: h, headgearEnvelope: e} = fit.head, c = e.cavity;
  // signed distance to a rounded rectangle, negative inside
  const plan = (x, y, w, d, r) => { const a = Math.abs(x) - (w - r), b = Math.abs(y) - (d - r); return Math.hypot(Math.max(a, 0), Math.max(b, 0)) + Math.min(Math.max(a, b), 0) - r; };
  assert.ok(h.chin - c.bottom >= e.cavityStandoff - 1e-9 && c.top - h.crown >= e.cavityStandoff - 1e-9);
  for (const [widen, gap] of [[1, e.cavityStandoff], [1.07, 0.01]]) {
    for (let k = 0; k <= 90; k++) {
      const a = k * Math.PI / 180;
      const x = (h.halfWidth - h.cornerRadius + h.cornerRadius * Math.cos(a)) * widen, y = h.halfDepth - h.cornerRadius + h.cornerRadius * Math.sin(a);
      assert.ok(plan(x, y, c.halfWidth, c.halfDepth, e.cavityCornerRadius) <= -gap + 1e-9, `widened ${widen} at ${k} degrees`);
    }
  }
});
