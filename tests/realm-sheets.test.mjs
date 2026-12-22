import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const textures = path.resolve(import.meta.dirname, '..', 'assets/textures');

// Modular-kit realm sheets (tools/gen/realm_trim.py): 1024 x 1024, 8 bit; albedo/normal RGB, roughness grey, never alpha.
for (const realm of ['crownguard', 'blacktusk', 'silverwood', 'ironpeak']) {
  for (const sheet of [`${realm}-trim`, `${realm}-interior-trim`]) {
    for (const [kind, ctype] of [['albedo', 2], ['normal', 2], ['roughness', 0]]) {
      test(`${sheet}-${kind}.png is 1024x1024 8-bit, colour type ${ctype}`, () => {
        const b = fs.readFileSync(path.join(textures, realm, `${sheet}-${kind}.png`));
        assert.equal(b.subarray(1, 4).toString(), 'PNG');
        assert.deepEqual([b.readUInt32BE(16), b.readUInt32BE(20), b[24], b[25]], [1024, 1024, 8, ctype]);
      });
    }
  }
}
