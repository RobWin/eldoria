import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));

for (const sex of ['m', 'f']) {
  const spec = json(`assets/specs/characters-hero-human-${sex}-v1.json`);
  const slot = name => spec.kit.slots.find(s => s.slot === name);
  const picks = spec.kit.presetPicks;
  const presets = spec.recipes.slice(1);
  const id = `human_${sex}_`;

  test(`human ${sex} kit: the player picks face, hair, torso and more separately`, () => {
    assert.ok(slot('face').options.length >= 3);
    assert.ok(slot('hair').options.length >= 4);
    assert.ok(slot('torso').options.length >= 6);
    for (const name of ['headgear', 'shins', 'footwear']) assert.ok(slot(name).options.length >= 3, name);
    assert.deepEqual(slot('legs').options.map(o => o.option), ['none', 'trousers', 'plate']);
    for (const [name, opt] of [['torso', 'none'], ['torso', 'plate'], ['shins', 'none'], ['footwear', 'none']]) {
      assert.ok(slot(name).options.some(o => o.option === opt), `${name}=${opt}`);
    }
    assert.ok(slot('shins').options.some(o => o.option === `human_${sex}_greaves`));
    for (const name of ['face', 'hair']) for (const o of slot(name).options) assert.ok(o.option.startsWith(id), o.option);
    if (sex === 'm') assert.ok(slot('beard').options.length >= 5);
    else assert.equal(slot('beard'), undefined);
  });

  test(`human ${sex} presets: eleven of them, ids carry the prefix, faces, hair, outfits and skin vary`, () => {
    assert.equal(presets.length, 11);
    for (const r of spec.recipes) assert.ok(r.id.startsWith(id), r.id);
    for (const name of ['face', 'hair', 'torso', 'legs']) {
      assert.equal(new Set(presets.map(r => picks[r.id][name])).size, slot(name).options.length, name);
    }
    assert.ok(new Set(presets.map(r => r.skinTone)).size >= 4);
    assert.ok(Object.keys(spec.skinTones).length >= 5);
  });

  test(`human ${sex} checks: within the triangle limit, no pokes, eyes visible`, () => {
    const max = spec.qa.kitQa.triangleMaximum.maximum;
    assert.ok(max <= 30000, `${max}`);
    for (const r of spec.recipes) {
      assert.ok(r.triangles <= 30000, r.id);
      assert.deepEqual(spec.qa.layerQa[r.id].pokes, [], r.id);
      assert.ok(spec.qa.pokeCheck[r.id].every(x => x.poking === 0), r.id);
    }
  });
}

// accepted exemptions of the generator QA: exact module/style pairs and measured counts, nothing else
const heads = (sex, faces, n) => faces.map(f => [`body.Head.human_${sex}_${f}`, n]);
const EXEMPT = {
  m: {
    headSlivers: heads('m', ['plain', 'scarred', 'veteran', 'weathered'], 5),
    hairNeedles: [['human_m_crop', 30], ['human_m_shoulder', 127], ['human_m_side-part', 25], ['human_m_swept', 52]],
    peltPokes: [],
  },
  f: {
    headSlivers: heads('f', ['browcut', 'plain', 'scarred', 'weathered'], 9),
    hairNeedles: [['human_f_braids', 27], ['human_f_bun', 44], ['human_f_ponytail', 61], ['human_f_wavy', 214]],
    peltPokes: [['human_f_trap_jerkin+human_f_trap_mantle', 1], ['human_f_wavy+human_f_trap_mantle', 7]],
  },
};

for (const sex of ['m', 'f']) {
  test(`human ${sex} QA: every exemption is listed with its measured count, cap and reason`, () => {
    const { qa } = json(`assets/specs/characters-hero-human-${sex}-v1.json`);
    assert.deepEqual(Object.keys(qa.acceptedExemptions).sort(), Object.keys(EXEMPT[sex]).sort());
    for (const [name, rows] of Object.entries(qa.acceptedExemptions)) {
      const got = rows.map(r => [r.module ?? r.style ?? `${r.lower}+${r.garment}`, r.measured]);
      assert.deepEqual(got, EXEMPT[sex][name], name);
      for (const r of rows) {
        assert.equal(r.cap, r.measured);
        assert.ok(r.reason.length > 20);
      }
    }
    assert.match(qa.acceptedFindingsNote, /acceptedExemptions/);
    assert.ok(qa.notChecked.some(n => n.includes('NOT_LOWER')));
    assert.deepEqual(qa.moduleErrors, []);
  });
}
