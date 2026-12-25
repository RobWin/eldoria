import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { execFileSync } from 'node:child_process';
import { decodeBlend, findPaths, scanFile, scrubFile } from '../tools/scrub-blend-paths.mjs';

// Dirty files that other open PRs still modify (binary conflicts). Clean them with
// `node tools/scrub-blend-paths.mjs FILE` after those PRs land, then delete the entries.
const KNOWN_EXCEPTIONS = new Set([
  'assets/source/eldoria-characters-human-people-v1.blend',
  'assets/source/eldoria-characters-human-bandits-v1.blend',
  'assets/source/eldoria-characters-human-body-v1.blend',
  'assets/source/eldoria-characters-human-mage-v1.blend',
]);

const WIN = 'C:\\Users\\someone\\Documents\\render\\';

function blend(extra) {
  const head = Buffer.from('BLENDER17-01v0503');
  const body = Buffer.concat([head, Buffer.alloc(64, 7), extra]);
  return body;
}
const endb = Buffer.concat([Buffer.from('ENDB'), Buffer.alloc(20)]);

function frameBuf(chunks) {
  const frames = chunks.map((c) => zlib.zstdCompressSync(c));
  const t = Buffer.alloc(8 + frames.length * 8 + 9);
  t.writeUInt32LE(0x184d2a5e, 0);
  t.writeUInt32LE(t.length - 8, 4);
  frames.forEach((f, i) => {
    t.writeUInt32LE(f.length, 8 + i * 8);
    t.writeUInt32LE(chunks[i].length, 12 + i * 8);
  });
  t.writeUInt32LE(frames.length, t.length - 9);
  t.writeUInt32LE(0x8f92eab1, t.length - 4);
  return Buffer.concat([...frames, t]);
}

test('scrub tool patches a path in a later zstd frame and keeps the layout', () => {
  const pathField = Buffer.concat([Buffer.from(`${WIN}`), Buffer.alloc(8)]);
  const c1 = blend(Buffer.alloc(5000, 1));
  const c2 = Buffer.concat([Buffer.alloc(300, 2), Buffer.from('//ok\0'), pathField, Buffer.alloc(100, 3)]);
  const c3 = Buffer.concat([Buffer.alloc(200, 4), endb]);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'blendscrub-'));
  const f = path.join(dir, 't.blend');
  fs.writeFileSync(f, frameBuf([c1, c2, c3]));
  try {
    assert.equal(scanFile(f).length, 1);
    assert.equal(scrubFile(f), 1);
    assert.equal(scanFile(f).length, 0);
    const back = decodeBlend(f);
    assert.deepEqual(back.frameSizes, [c1.length, c2.length, c3.length]);
    const expected = Buffer.concat([c1, c2, c3]);
    const at = expected.indexOf('C:\\Users');
    expected.fill(0, at, at + pathField.length);
    expected.write('//', at);
    assert.deepEqual(back.data, expected);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('finder redacts ASCII and UTF-16LE paths and ignores lookalikes', () => {
  const wide = Buffer.from('C:\\Users\\bob\\x\\a.png', 'utf16le');
  const data = Buffer.concat([Buffer.from('\0/home/alice/pics/a.png\0 /usr/home/x \0/Users/z\0no C:/Users data'), Buffer.alloc(3), wide, Buffer.alloc(4)]);
  const hits = findPaths(data);
  assert.equal(hits.filter((h) => h.wide).length, 1);
  assert.ok(hits.some((h) => !h.wide && h.replacement === '//a.png'));
  for (const h of hits) assert.ok(!/alice|bob/i.test(h.label));
});

const z = (str) => Buffer.from(str, 'latin1');
const nul = (...parts) => Buffer.concat(parts.map((p) => (typeof p === 'string' ? Buffer.concat([z(p), Buffer.alloc(1)]) : p)));
const scan = (...parts) => findPaths(nul('', ...parts, ''));
const detectedAndPatchable = (str) => {
  const hits = scan(str);
  assert.equal(hits.length, 1, str);
  assert.equal(hits[0].refuse, '', str);
  return hits[0];
};

test('finder catches every separator and prefix bypass, extended to the whole field', () => {
  const cases = [
    ['C:\\Users\\someone\\a.png', 'C:\\Users\\someone\\a.png'],
    ['//\0Users\\someone\\AppData\\Local\\Temp\\r.png', 'Users\\someone\\AppData\\Local\\Temp\\r.png'], // stale tail behind NUL
    ['\\\\host\\Users\\someone\\a.png', '\\\\host\\Users\\someone\\a.png'], // UNC
    ['//../../Users/someone/a.png', '//../../Users/someone/a.png'],
    ['/mnt/c/Users/someone/a.png', '/mnt/c/Users/someone/a.png'],
    ['C:\\\\Users\\\\someone\\\\a.png', 'C:\\\\Users\\\\someone\\\\a.png'], // escaped
    ['C:\\USERS\\Someone\\a.png', 'C:\\USERS\\Someone\\a.png'],
    ['C:\\Users///someone/a.png', 'C:\\Users///someone/a.png'],
    ['/home/someone/a.png', '/home/someone/a.png'],
    ['Users\\someone', 'Users\\someone'], // no separator after the name
    ["C:\\Users\\o'brien\\a.png", "C:\\Users\\o'brien\\a.png"], // apostrophe stays in the name
  ];
  for (const [text, field] of cases) {
    const parts = text.split('\0');
    const buf = nul('x', ...parts.map((p, k) => (k < parts.length - 1 ? Buffer.concat([z(p), Buffer.alloc(1)]) : p)));
    const hits = findPaths(buf);
    assert.equal(hits.length, 1, text);
    assert.equal(hits[0].refuse, '', text);
    assert.equal(hits[0].end - hits[0].start, field.length, text);
    assert.equal(buf.subarray(hits[0].start, hits[0].end).toString('latin1'), field, text);
    assert.ok(!/someone|brien/i.test(hits[0].label));
  }
});

test('finder handles UTF-16LE in both alignments, any case', () => {
  for (const pad of [0, 1]) {
    for (const text of ['C:\\USERS\\someone\\a.png', '//\\Users\\someone\\a.png']) {
      const buf = Buffer.concat([Buffer.alloc(8), Buffer.alloc(pad), Buffer.from(text, 'utf16le'), Buffer.alloc(8)]);
      const hits = findPaths(buf);
      assert.equal(hits.length, 1, text);
      assert.ok(hits[0].wide);
      assert.equal(hits[0].refuse, '');
    }
  }
});

test('mid-string, quoted and unterminated fields are detected but refused', () => {
  const refused = [
    nul('D:\\backup\\Users\\someone\\a.png'),
    nul('x=C:\\Users\\someone\\a.png'),
    nul('"C:\\Users\\someone\\a.png"'),
    nul('C:\\Users\\someone\\a.png"; more'),
    nul('prefix /usr/Users/someone/a'),
    Buffer.concat([Buffer.alloc(2), z('C:\\Users\\someone\\a.png\x01tail')]),
    Buffer.concat([Buffer.alloc(2), z('C:\\Users\\someone\\a.png')]), // end of data
  ];
  for (const buf of refused) {
    const hits = findPaths(buf);
    assert.equal(hits.length, 1, buf.toString('latin1'));
    assert.notEqual(hits[0].refuse, '');
  }
});

test('lookalikes without a name or with a letter before are not paths', () => {
  for (const t of ['MyUsers\\x\\a', 'Users', 'Users\\', 'Users data', '/usr/home/x', 'C:/Users data']) {
    assert.equal(scan(t).length, 0, t);
  }
});

test('scrub zero-fills a stale tail, keeps the next field intact and refuses unsafe files', () => {
  const before = Buffer.concat([z('NEXT'), Buffer.alloc(1), z('//'), Buffer.alloc(1)]);
  const stale = nul('Users\\someone\\AppData\\Local\\Temp\\r.png');
  const after = nul('//keep.png');
  const c1 = blend(Buffer.concat([before, stale, after, Buffer.alloc(40), endb]));
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'blendscrub-'));
  const f = path.join(dir, 's.blend');
  try {
    fs.writeFileSync(f, frameBuf([c1]));
    assert.equal(scrubFile(f), 1);
    const back = decodeBlend(f).data;
    assert.equal(back.length, c1.length);
    const at = c1.indexOf('Users');
    const expected = Buffer.from(c1);
    expected.fill(0, at, at + stale.length - 1);
    expected.write('//r.png', at);
    assert.deepEqual(back, expected);
    assert.ok(back.includes(Buffer.from('//keep.png\0')));
    assert.equal(scanFile(f).length, 0);
    assert.ok(!back.includes('AppData'));
    // refusal: nothing is written, the error does not carry the name
    const bad = frameBuf([blend(Buffer.concat([z('x="C:\\Users\\someone\\a.png"'), Buffer.alloc(1), endb]))]);
    fs.writeFileSync(f, bad);
    assert.throws(() => scrubFile(f), (e) => /cannot be patched/.test(e.message) && !/someone/.test(e.message));
    assert.deepEqual(fs.readFileSync(f), bad);
    assert.equal(scanFile(f).length, 1);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('a patched field never spills into its neighbour', () => {
  const buf = Buffer.concat([Buffer.alloc(2), nul('C:\\Users\\someone\\a.png'), z('/home/other/b.png'), Buffer.alloc(3)]);
  const hits = findPaths(buf);
  assert.equal(hits.length, 2);
  assert.equal(buf[hits[0].end], 0);
  assert.ok(hits[0].end < hits[1].start);
});

test('tracked .blend files contain no personal absolute paths; exceptions stay dirty', () => {
  const root = path.resolve(import.meta.dirname, '..');
  const files = execFileSync('git', ['ls-files', '*.blend'], { cwd: root, encoding: 'utf8' }).split('\n').filter(Boolean);
  assert.ok(files.length > 0);
  const dirty = [];
  for (const file of files) {
    if (KNOWN_EXCEPTIONS.has(file)) continue;
    const hits = scanFile(path.join(root, file));
    if (hits.length) dirty.push(`${file}: ${hits.map((h) => h.label).join(', ')}`);
  }
  assert.deepEqual(dirty, [], `Personal paths in .blend files. Fix with: node tools/scrub-blend-paths.mjs <file>\n${dirty.join('\n')}`);
  const stale = [];
  for (const file of KNOWN_EXCEPTIONS) {
    if (!files.includes(file)) stale.push(`${file}: not tracked, remove from KNOWN_EXCEPTIONS`);
    else if (scanFile(path.join(root, file)).length === 0) stale.push(`${file}: clean, remove from KNOWN_EXCEPTIONS`);
  }
  assert.deepEqual(stale, []);
});

// Tracked text files: the detector sources and this test legitimately contain path patterns
// (regexes and synthetic fixtures). Counts are exact so that a new hit in them also fails.
const TEXT_ALLOWLIST = new Map([
  ['tools/gen/common.py', 2],
  ['tools/scrub-blend-paths.mjs', 2],
  ['tests/blend-paths.test.mjs', 27],
]);

// Returns "file: label, label" entries for hits in text files (files with NUL bytes and empty files are skipped).
function scanTextFiles(root, files) {
  const found = new Map();
  for (const file of files) {
    let data;
    try {
      data = fs.readFileSync(path.join(root, file));
    } catch {
      continue;
    }
    if (data.length === 0 || data.includes(0)) continue;
    const hits = findPaths(data);
    if (hits.length) found.set(file, hits.map((h) => h.label));
  }
  return found;
}

test('tracked text files contain no personal absolute paths (allowlist is exact)', () => {
  const root = path.resolve(import.meta.dirname, '..');
  const files = execFileSync('git', ['ls-files', '-z'], { cwd: root, encoding: 'utf8', maxBuffer: 1 << 29 }).split('\0').filter(Boolean);
  const found = scanTextFiles(root, files);
  const extra = [];
  for (const [file, labels] of found) {
    if (!TEXT_ALLOWLIST.has(file)) extra.push(`${file}: ${labels.join(', ')}`);
    else if (labels.length !== TEXT_ALLOWLIST.get(file)) extra.push(`${file}: ${labels.length} hits, expected ${TEXT_ALLOWLIST.get(file)}`);
  }
  for (const file of TEXT_ALLOWLIST.keys()) {
    if (!files.includes(file)) extra.push(`${file}: not tracked, remove from TEXT_ALLOWLIST`);
    else if (!found.has(file)) extra.push(`${file}: clean, remove from TEXT_ALLOWLIST`);
  }
  assert.deepEqual(extra, [], `Personal paths in tracked text files. Replace with %USERPROFILE%, a repo-relative path or a placeholder like <name>.\n${extra.join('\n')}`);
});

test('text scan catches a new path, passes placeholders and redacts the label', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'textscan-'));
  try {
    const name = 'zq' + 'name';
    const bad = ['C:\\Us', 'ers\\', name, '\\Documents\\a.png'].join('');
    fs.writeFileSync(path.join(dir, 'bad.md'), `see ${bad}\n`);
    fs.writeFileSync(path.join(dir, 'good.md'), 'see C:\\Users\\<name>\\Documents and %USERPROFILE%\\Documents\n');
    const found = scanTextFiles(dir, ['bad.md', 'good.md', 'missing.md']);
    assert.deepEqual([...found.keys()], ['bad.md']);
    assert.ok(!found.get('bad.md').join('').includes(name));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
