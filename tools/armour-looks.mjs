#!/usr/bin/env node
// Look palettes of the human armour: one small PNG per look, one flat colour cell per material.
// Source: assets/characters/human-armour-looks.json (cell table and colours, also read by
// tools/gen/characters/human_helmets.py for the UVs). No dependencies.
// node tools/armour-looks.mjs generate [--check]
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import {fileURLToPath, pathToFileURL} from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const LOOKS_FILE = 'assets/characters/human-armour-looks.json';
export const loadLooks = () => JSON.parse(fs.readFileSync(path.join(ROOT, LOOKS_FILE), 'utf8'));

// What is wrong with a table, as a list; empty means usable.
export function tableFlaws(table) {
  const flaws = [], {image: [width, height], grid: [cols, rows], cells, looks} = table;
  if (width % cols || height % rows) flaws.push('cells are not whole pixels');
  const numbers = Object.values(cells);
  if (new Set(numbers).size !== numbers.length) flaws.push('two materials share a cell');
  if (numbers.some(n => !Number.isInteger(n) || n < 0 || n >= cols * rows)) flaws.push('cell outside the grid');
  for (const [id, look] of Object.entries(looks)) {
    if (!/^[a-z]+(_[a-z]+)*$/.test(id)) flaws.push(`${id}: not a stable id`);
    if (path.posix.basename(look.file) !== `${id}.png`) flaws.push(`${id}: file ${look.file}`);
    if (Object.keys(look.colours).sort().join() !== Object.keys(cells).sort().join()) flaws.push(`${id}: colours do not match the cells`);
    if (Object.values(look.colours).some(c => c.length !== 3 || c.some(v => !Number.isInteger(v) || v < 0 || v > 255))) flaws.push(`${id}: bad colour`);
    const patched = String(look.colours.Armour_Patch) !== String(look.colours.Armour_Metal);
    if (!['clean', 'worn'].includes(look.wear) || patched !== (look.wear === 'worn')) flaws.push(`${id}: patches differ from the metal in worn looks only`);
  }
  return flaws;
}

// RGB rows of one look.
export function pixels(table, id) {
  const {image: [width, height], grid: [cols, rows], cells, unused, looks} = table;
  const colour = Array.from({length: cols * rows}, () => unused);
  for (const [material, cell] of Object.entries(cells)) colour[cell] = looks[id].colours[material];
  const out = Buffer.alloc(width * height * 3);
  for (let y = 0, at = 0; y < height; y++) {
    for (let x = 0; x < width; x++, at += 3) out.set(colour[Math.floor(y / (height / rows)) * cols + Math.floor(x / (width / cols))], at);
  }
  return out;
}

function chunk(type, data) {
  const body = Buffer.concat([Buffer.from(type, 'latin1'), data]), out = Buffer.alloc(body.length + 8);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(zlib.crc32(body), body.length + 4);
  return out;
}

const SIGNATURE = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);

export function encodePng(width, height, rgb) {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header.set([8, 2, 0, 0, 0], 8); // 8 bit RGB
  const rows = [];
  for (let y = 0; y < height; y++) rows.push(Buffer.from([0]), rgb.subarray(y * width * 3, (y + 1) * width * 3));
  return Buffer.concat([SIGNATURE, chunk('IHDR', header), chunk('IDAT', zlib.deflateSync(Buffer.concat(rows), {level: 9})), chunk('IEND', Buffer.alloc(0))]);
}

// Reads back only what encodePng writes (8 bit RGB, no row filters); anything else is an error.
export function decodePng(file) {
  if (!file.subarray(0, 8).equals(SIGNATURE)) throw new Error('not a PNG');
  const data = [];
  let width, height;
  for (let at = 8; at < file.length;) {
    const size = file.readUInt32BE(at), type = file.toString('latin1', at + 4, at + 8), body = file.subarray(at + 8, at + 8 + size);
    if (zlib.crc32(file.subarray(at + 4, at + 8 + size)) !== file.readUInt32BE(at + 8 + size)) throw new Error(`${type}: bad checksum`);
    if (type === 'IHDR') {
      [width, height] = [body.readUInt32BE(0), body.readUInt32BE(4)];
      if (body.subarray(8).join() !== '8,2,0,0,0') throw new Error('not 8 bit RGB');
    }
    if (type === 'IDAT') data.push(body);
    at += size + 12;
  }
  const raw = zlib.inflateSync(Buffer.concat(data)), stride = width * 3 + 1, rows = [];
  if (raw.length !== stride * height) throw new Error('wrong pixel count');
  for (let y = 0; y < height; y++) {
    if (raw[y * stride] !== 0) throw new Error('filtered row');
    rows.push(raw.subarray(y * stride + 1, (y + 1) * stride));
  }
  return {width, height, rgb: Buffer.concat(rows)};
}

// A committed palette against the table: compared by pixel, because the compressed bytes depend on the zlib version.
export function paletteFlaw(table, id, file) {
  try {
    const {width, height, rgb} = decodePng(file);
    if (width !== table.image[0] || height !== table.image[1]) return `${id}: ${width} x ${height}`;
    return rgb.equals(pixels(table, id)) ? null : `${id}: colours differ from the table`;
  } catch (error) {
    return `${id}: ${error.message}`;
  }
}

function main([command, flag]) {
  if (command !== 'generate' || (flag && flag !== '--check')) {
    console.error('usage: armour-looks.mjs generate [--check]');
    process.exitCode = 2;
    return;
  }
  const table = loadLooks(), flaws = tableFlaws(table);
  for (const [id, look] of flaws.length ? [] : Object.entries(table.looks)) {
    const file = path.join(ROOT, look.file);
    if (flag) flaws.push(fs.existsSync(file) ? paletteFlaw(table, id, fs.readFileSync(file)) : `${id}: missing`);
    else {
      fs.mkdirSync(path.dirname(file), {recursive: true});
      fs.writeFileSync(file, encodePng(...table.image, pixels(table, id)));
    }
  }
  const found = flaws.filter(Boolean);
  if (found.length) {
    console.error(found.join('\n'));
    process.exitCode = 1;
  } else console.log(`${Object.keys(table.looks).length} look palettes ${flag ? 'are current' : 'written'}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) main(process.argv.slice(2));
