#!/usr/bin/env node
// Remove absolute personal paths (user folders) from .blend files by an in-place
// byte patch. Never re-saves through Blender. Handles raw, gzip and Blender's
// multi-frame seekable zstd. Fails closed on anything unexpected.
//
// Usage: node tools/scrub-blend-paths.mjs [--check] FILE...
//   (default) scrub in place and verify; --check only reports, exit 1 if dirty.
// Needs Node with node:zlib zstd support (22.15+; mise pins 22.x).
import fs from 'node:fs';
import zlib from 'node:zlib';
import { pathToFileURL } from 'node:url';

const ZSTD_MAGIC = 0xfd2fb528;
const SKIPPABLE_SEEK = 0x184d2a5e;
const SEEK_FOOTER_MAGIC = 0x8f92eab1;
// Personal path core: "Users" + one or more slashes + name (not preceded by a letter/digit),
// or "/home/name". The name stops at path-illegal characters; the tail runs on to the
// next control byte, quote or illegal character. Case-insensitive.
const ILLEGAL = '\\x00-\\x1f"<>|:*?';
const CORE_RE = new RegExp(
  `(?<![A-Za-z0-9])(?:(Users)[\\\\/]+|(/home/))([^\\\\/${ILLEGAL}]+)[^${ILLEGAL}]*`,
  'gi',
);
const NAMECH = `[^\\\\/${ILLEGAL}]`;
// Left-extension steps, tried on the printable text before the core (end-anchored).
const LEFT_STEPS = [
  /[\\/]+$/, // separators (also doubled, escaped)
  /(?<![^\\/\x00-\x1f])mnt[\\/]+[A-Za-z]$/i, // /mnt/c
  /(?<![A-Za-z0-9])[A-Za-z]:$/, // drive letter
  /(?<![^\\/\x00-\x1f])\.{1,2}$/, // . and .. segments
  new RegExp(`^[\\\\/]{2}${NAMECH}+$`), // UNC host, only at the start of the string
];

function need(cond, msg) {
  if (!cond) throw new Error(msg);
}

export function requireZstd() {
  need(typeof zlib.zstdDecompressSync === 'function' && typeof zlib.zstdCompressSync === 'function',
    'node:zlib zstd is missing; use Node 22.15+ (mise exec -- node ...)');
}

/** Split a seekable-zstd buffer into frames using the seek table. */
function parseSeekable(buf) {
  const n = buf.length;
  need(n > 17, 'file too short for a seek table');
  need(buf.readUInt32LE(n - 4) === SEEK_FOOTER_MAGIC, 'zstd without seek table (unexpected layout)');
  const count = buf.readUInt32LE(n - 9);
  const desc = buf[n - 5];
  need((desc & 0x7c) === 0, 'unknown seek table descriptor bits');
  const checksum = (desc & 0x80) !== 0;
  need(!checksum, 'seek table with checksums is not supported');
  need(count > 0, 'empty seek table');
  const entry = 8;
  const tableSize = 8 + count * entry + 9;
  const tableStart = n - tableSize;
  need(tableStart > 0, 'seek table larger than file');
  need(buf.readUInt32LE(tableStart) === SKIPPABLE_SEEK, 'seek table skippable magic missing');
  need(buf.readUInt32LE(tableStart + 4) === tableSize - 8, 'seek table size mismatch');
  const frames = [];
  let pos = 0;
  for (let i = 0; i < count; i++) {
    const c = buf.readUInt32LE(tableStart + 8 + i * entry);
    const d = buf.readUInt32LE(tableStart + 12 + i * entry);
    need(pos + c <= tableStart, 'frame exceeds table start');
    need(buf.readUInt32LE(pos) === ZSTD_MAGIC, `frame ${i} has no zstd magic`);
    frames.push({ comp: buf.subarray(pos, pos + c), size: d });
    pos += c;
  }
  need(pos === tableStart, 'frames do not cover the file up to the seek table');
  return frames;
}

function checkBlend(data, label) {
  need(data.length > 32 && data.subarray(0, 7).toString('latin1') === 'BLENDER', `${label}: BLENDER header missing`);
  const tail = data.subarray(data.length - 32).toString('latin1');
  need(tail.includes('ENDB'), `${label}: ENDB marker missing`);
}

/** Decode any supported file into { kind, data, frameSizes, frames }. */
export function decodeBlend(file) {
  const raw = fs.readFileSync(file);
  if (raw.subarray(0, 7).toString('latin1') === 'BLENDER') {
    checkBlend(raw, file);
    return { kind: 'raw', data: raw, frameSizes: [raw.length] };
  }
  if (raw[0] === 0x1f && raw[1] === 0x8b) {
    const data = zlib.gunzipSync(raw);
    checkBlend(data, file);
    return { kind: 'gzip', data, frameSizes: [data.length] };
  }
  need(raw.readUInt32LE(0) === ZSTD_MAGIC, `${file}: unknown file format`);
  requireZstd();
  const frames = parseSeekable(raw);
  const parts = frames.map((f, i) => {
    const out = zlib.zstdDecompressSync(f.comp);
    need(out.length === f.size, `${file}: frame ${i} decompressed ${out.length} bytes, seek table says ${f.size}`);
    return out;
  });
  const data = Buffer.concat(parts);
  checkBlend(data, file);
  return { kind: 'zstd', data, frameSizes: frames.map((f) => f.size), frames };
}


/** Extend a core start leftwards over drive/UNC/dots/mnt/separators. Returns the new start. */
function extendLeft(str, start) {
  let b = start;
  for (;;) {
    let lo = b;
    while (lo > 0 && b - lo < 4096 && str.charCodeAt(lo - 1) >= 0x20) lo--;
    const prefix = str.slice(lo, b);
    let took = 0;
    for (const re of LEFT_STEPS) {
      const m = re.exec(prefix);
      if (m && m[0].length) {
        took = m[0].length;
        break;
      }
    }
    if (!took) return b;
    b -= took;
  }
}

/**
 * Find personal path fields. Returns [{start,end,wide,replacement,label,refuse}] (byte
 * offsets). `refuse` is set when the field cannot be patched safely (mid-string, quoted,
 * not NUL-terminated); such hits still count as detected.
 */
export function findPaths(data) {
  const hits = [];
  const make = (str, byteAt, wide) => {
    const unit = wide ? 2 : 1;
    for (const m of str.matchAll(CORE_RE)) {
      const coreStart = m.index;
      const end = m.index + m[0].length;
      const start = extendLeft(str, coreStart);
      let refuse = '';
      if (start > 0 && str.charCodeAt(start - 1) >= 0x20) refuse = 'preceded by text (quoted or mid-string)';
      else if (end >= str.length) refuse = 'not NUL-terminated (end of data)';
      else if (str[end] === '"') refuse = 'quoted';
      else if (str[end] !== '\0') refuse = 'not NUL-terminated';
      const text = str.slice(start, end);
      const tail = m[0].slice(/^(?:Users[\\/]+|\/home\/)/i.exec(m[0])[0].length + m[3].length);
      const lastSep = Math.max(tail.lastIndexOf('/'), tail.lastIndexOf('\\'));
      const base = lastSep >= 0 ? tail.slice(lastSep + 1) : '';
      let rep = base && !/[^\x20-\x7e]/.test(base) && 2 + base.length <= text.length ? `//${base}` : '//';
      if (rep.length > text.length) rep = '//'.slice(0, text.length);
      hits.push({
        start: byteAt(start),
        end: byteAt(start) + text.length * unit,
        wide,
        replacement: rep,
        refuse,
        label: `${m[1] ? 'Users' : 'home'}/<user>${tail ? '/...' : ''}${refuse ? ` [REFUSED: ${refuse}]` : ''}`,
      });
    }
  };
  make(data.toString('latin1'), (i) => i, false);
  for (const p of [0, 1]) {
    const n = (data.length - p) >> 1;
    const w = Buffer.alloc(n);
    for (let i = 0; i < n; i++) w[i] = data[p + 2 * i + 1] === 0 ? data[p + 2 * i] : 0xff;
    make(w.toString('latin1'), (i) => p + 2 * i, true);
  }
  hits.sort((a, b) => a.start - b.start);
  const out = [];
  for (const h of hits) if (!out.length || h.start >= out[out.length - 1].end) out.push(h);
  return out;
}

function patchData(data, hits) {
  const out = Buffer.from(data);
  for (const h of hits) {
    const unit = h.wide ? 2 : 1;
    for (let o = h.start; o < h.end; o++) out[o] = 0;
    for (let i = 0; i < h.replacement.length; i++) out[h.start + i * unit] = h.replacement.charCodeAt(i);
  }
  return out;
}

function encodeZstd(parts, original) {
  const frames = parts.map((p, i) => {
    if (Buffer.compare(p.plain, original.data.subarray(p.offset, p.offset + p.plain.length)) === 0) return original.frames[i].comp;
    return zlib.zstdCompressSync(p.plain, { params: { [zlib.constants.ZSTD_c_compressionLevel]: 3 } });
  });
  const tableSize = 8 + frames.length * 8 + 9;
  const table = Buffer.alloc(tableSize);
  table.writeUInt32LE(SKIPPABLE_SEEK, 0);
  table.writeUInt32LE(tableSize - 8, 4);
  frames.forEach((f, i) => {
    table.writeUInt32LE(f.length, 8 + i * 8);
    table.writeUInt32LE(parts[i].plain.length, 12 + i * 8);
  });
  table.writeUInt32LE(frames.length, tableSize - 9);
  table[tableSize - 5] = 0;
  table.writeUInt32LE(SEEK_FOOTER_MAGIC, tableSize - 4);
  return Buffer.concat([...frames, table]);
}

/** Scan a file; returns hits (empty when clean). */
export function scanFile(file) {
  return findPaths(decodeBlend(file).data);
}

/** Scrub a file in place and verify. Returns number of fields patched. */
export function scrubFile(file) {
  const dec = decodeBlend(file);
  const hits = findPaths(dec.data);
  if (hits.length === 0) return 0;
  const refused = hits.filter((h) => h.refuse);
  if (refused.length) {
    for (const h of refused) console.log(`  REFUSED @${h.start}: ${h.label}`);
    throw new Error(`${file}: ${refused.length} personal path field(s) cannot be patched safely; nothing written`);
  }
  const patched = patchData(dec.data, hits);
  need(patched.length === dec.data.length, 'length changed');
  let out;
  if (dec.kind === 'raw') out = patched;
  else if (dec.kind === 'gzip') out = zlib.gzipSync(patched, { level: 9 });
  else {
    let offset = 0;
    const parts = dec.frameSizes.map((s) => {
      const plain = patched.subarray(offset, offset + s);
      offset += s;
      return { plain, offset: offset - s };
    });
    out = encodeZstd(parts, dec);
  }
  // Proof: decode the result, same length and frame layout, only listed ranges differ.
  const tmp = `${file}.scrub-tmp`;
  fs.writeFileSync(tmp, out);
  try {
    const back = decodeBlend(tmp);
    need(back.data.length === dec.data.length, 'proof: decompressed length differs');
    need(JSON.stringify(back.frameSizes) === JSON.stringify(dec.frameSizes), 'proof: frame layout differs');
    const allowed = new Uint8Array(dec.data.length);
    for (const h of hits) allowed.fill(1, h.start, h.end);
    for (let i = 0; i < dec.data.length; i++) {
      if (back.data[i] !== dec.data[i]) need(allowed[i] === 1, `proof: byte ${i} changed outside listed ranges`);
    }
    need(Buffer.compare(back.data, patched) === 0, 'proof: result differs from patch');
    need(findPaths(back.data).length === 0, 'proof: personal path remains');
    fs.renameSync(tmp, file);
  } catch (e) {
    fs.rmSync(tmp, { force: true });
    throw e;
  }
  for (const h of hits) console.log(`  ${h.wide ? 'utf16' : 'ascii'} @${h.start} len ${(h.end - h.start) / (h.wide ? 2 : 1)} ${h.label} -> ${h.replacement}`);
  return hits.length;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const check = args.includes('--check');
  const files = args.filter((a) => !a.startsWith('--'));
  need(files.length > 0, 'usage: scrub-blend-paths.mjs [--check] FILE...');
  let dirty = 0;
  for (const f of files) {
    if (check) {
      const hits = scanFile(f);
      console.log(`${f}: ${hits.length} personal path field(s)`);
      for (const h of hits) console.log(`  @${h.start} ${h.label}`);
      if (hits.length) dirty++;
    } else {
      console.log(f);
      console.log(`  ${scrubFile(f)} field(s) patched`);
    }
  }
  if (check && dirty) process.exit(1);
}
