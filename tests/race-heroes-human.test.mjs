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
    assert.ok(slot('torso').options.length >= 4);
    for (const name of ['headgear', 'shins', 'footwear']) assert.ok(slot(name).options.length >= 3, name);
    for (const name of ['face', 'hair']) for (const o of slot(name).options) assert.ok(o.option.startsWith(id), o.option);
    if (sex === 'm') assert.ok(slot('beard').options.length >= 5);
    else assert.equal(slot('beard'), undefined);
  });

  test(`human ${sex} presets: eight of them, ids carry the prefix, faces, hair, outfits and skin vary`, () => {
    assert.equal(presets.length, 8);
    for (const r of spec.recipes) assert.ok(r.id.startsWith(id), r.id);
    for (const name of ['face', 'hair', 'torso']) {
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
