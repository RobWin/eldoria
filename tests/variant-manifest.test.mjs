import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

// assets/variants/<asset id>.json is written by tools/gen/build_traced_variants.py (rarity x wear variants of a traced
// sword). Each manifest must belong to the current base mesh and list all 15 combinations with passing gates.
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DIR = path.join(ROOT, 'assets', 'variants');
const RARITIES = ['Common', 'Uncommon', 'Rare', 'Epic', 'Legendary'];
const WEARS = ['good', 'used', 'broken'];
const manifests = fs.existsSync(DIR) ? fs.readdirSync(DIR).filter(f => f.endsWith('.json')) : [];

test('at least one variant manifest exists', () => {
  assert.ok(manifests.length >= 1);
});

for (const file of manifests) {
  const m = JSON.parse(fs.readFileSync(path.join(DIR, file), 'utf8'));
  test(`${file}: base hash equals the spec's`, () => {
    assert.equal(file, `${m.asset}.json`);
    const spec = JSON.parse(fs.readFileSync(path.join(ROOT, 'assets', 'specs', `${m.asset}.json`), 'utf8'));
    assert.equal(m.base.meshSha256, spec.meshSha256);
    assert.equal(m.base.triangles, spec.triangles);
  });
  test(`${file}: all 15 rarity x wear combinations, gates passed`, () => {
    assert.deepEqual(m.rarities, RARITIES);
    assert.deepEqual(m.wears, WEARS);
    const keys = m.variants.map(v => `${v.rarity}-${v.wear}`);
    assert.deepEqual(keys, RARITIES.flatMap(r => WEARS.map(w => `${r}-${w}`)));
    for (const v of m.variants) {
      assert.match(v.meshSha256, /^[0-9a-f]{64}$/, keys.join());
      assert.ok(v.triangles > 0 && v.triangles <= m.variantMaxTriangles, `${v.rarity}-${v.wear} triangles ${v.triangles}`);
      assert.equal(v.gate.ok, true, `${v.rarity}-${v.wear}: ${v.gate.errors}`);
      assert.ok(v.gate.widthM <= 0.448 + 1e-6, `${v.rarity}-${v.wear} width`);
    }
    assert.ok(m.variantMaxTriangles <= 3999, 'variant cap stays under the 4000 accessory limit');
    for (const w of WEARS) {
      const tri = r => m.variants.find(v => v.rarity === r && v.wear === w).triangles;
      for (const r of ['Rare', 'Epic', 'Legendary']) assert.ok(tri(r) > tri('Common'), `${r}-${w} has runes: more triangles than Common`);
    }
    for (const v of m.variants.filter(x => ['Epic', 'Legendary'].includes(x.rarity))) {
      assert.ok(v.glow && v.glow.runeTriangles > 0 && v.glow.edgeVertices > 0, `${v.rarity}-${v.wear} glow group recorded`);
    }
    assert.equal(new Set(m.variants.map(v => v.meshSha256)).size, 15, 'every variant mesh is distinct');
  });
  // Thresholds fixed before the builds (HSV of blade body vertices, good row; polished edge and rune channel excluded).
  test(`${file}: Epic/Legendary blades are bright, saturated and above Rare; runes hot inside a dark channel`, () => {
    const good = r => m.variants.find(v => v.rarity === r && v.wear === 'good').blade;
    const rare = good('Rare');
    for (const r of ['Epic', 'Legendary']) {
      const b = good(r);
      assert.ok(b.bodyVertices >= 100, `${r} body vertices ${b.bodyVertices}`);
      assert.ok(b.satP50 >= 0.35, `${r} median saturation ${b.satP50}`);
      assert.ok(b.valP50 >= 0.85, `${r} median value ${b.valP50}`);
      assert.ok(b.valP10 >= 0.6, `${r} 10th percentile value ${b.valP10} (no murky blade)`);
      assert.ok(b.satP50 >= rare.satP50 + 0.08, `${r} saturation ${b.satP50} above Rare ${rare.satP50}`);
      assert.ok(b.valP10 >= rare.valP10, `${r} dark end ${b.valP10} not below Rare ${rare.valP10}`);
      assert.ok(b.runeTopVal >= 0.95 && b.runeTopSat <= 0.4, `${r} rune top near-white-hot ${b.runeTopSat}/${b.runeTopVal}`);
      assert.ok(b.channelValP50 <= 0.45, `${r} channel value ${b.channelValP50}`);
      assert.ok(b.runeChannelContrast >= 0.5, `${r} rune vs channel contrast ${b.runeChannelContrast}`);
    }
  });
}
