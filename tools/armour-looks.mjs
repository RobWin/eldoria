#!/usr/bin/env node
// Look palettes of the human armour: one PNG per look, one cell per material. Cells are flat colour, but in worn looks
// the steel cell carries rust (`rust`) or the leather cell scuffs and stains (`scuff`, `scuffColour`). Meshes stay `inset` pixels inside their cell; those 8 pixels are one texel at mip level 3,
// so up to there neither filtering nor mipmaps mix in the next cell.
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

const MIP = 3; // the last mip level without bleeding
const isColour = c => Array.isArray(c) && c.length === 3 && c.every(v => Number.isInteger(v) && v >= 0 && v <= 255);

// What is wrong with a table, as a list; empty means usable.
export function tableFlaws(table) {
  const flaws = [], {image: [width, height], grid: [cols, rows], inset, cells, looks} = table;
  if (width % cols || height % rows) flaws.push('cells are not whole pixels');
  const texel = 2 ** MIP;
  if ((width / cols) % texel || (height / rows) % texel || !Number.isInteger(inset) || inset < texel || 2 * inset >= Math.min(width / cols, height / rows)) flaws.push(`cells bleed before mip level ${MIP}`);
  const numbers = Object.values(cells);
  if (new Set(numbers).size !== numbers.length) flaws.push('two materials share a cell');
  if (numbers.some(n => !Number.isInteger(n) || n < 0 || n >= cols * rows)) flaws.push('cell outside the grid');
  for (const [id, look] of Object.entries(looks)) {
    if (!/^[a-z]+(_[a-z]+)*$/.test(id)) flaws.push(`${id}: not a stable id`);
    if (path.posix.basename(look.file) !== `${id}.png`) flaws.push(`${id}: file ${look.file}`);
    if (Object.keys(look.colours).sort().join() !== Object.keys(cells).sort().join()) flaws.push(`${id}: colours do not match the cells`);
    if (!Object.values(look.colours).every(isColour)) flaws.push(`${id}: bad colour`);
    const patched = String(look.colours.Armour_Patch) !== String(look.colours.Armour_Metal);
    const {rust, scuff = 0, scuffColour} = look;
    if (patched !== rust > 0) flaws.push(`${id}: the rust colour differs from the metal in rusty, so worn looks only`);
    if (!(scuff >= 0 && scuff <= 1) || (scuff > 0 ? !isColour(scuffColour) : scuffColour !== undefined)) flaws.push(`${id}: bad scuff`);
    if (!['clean', 'worn'].includes(look.wear) || !(rust >= 0 && rust <= 1) || (rust > 0 || scuff > 0) !== (look.wear === 'worn')) flaws.push(`${id}: rust in worn looks only (worn means rust or scuffs)`);
  }
  return flaws;
}

// Value noise in 0..1, periodic in u with `nu` lattice cells; integer hashing only, so every machine gets the same.
function noise(u, v, nu, nv, seed) {
  const x = u * nu, y = v * nv, i = Math.floor(x), j = Math.floor(y), soft = t => t * t * (3 - 2 * t);
  const at = (a, b) => {
    let h = (Math.imul(((a % nu) + nu) % nu, 374761393) + Math.imul(b, 668265263) + Math.imul(seed, 974634777)) | 0;
    h = Math.imul(h ^ (h >>> 13), 1274126177);
    h = Math.imul(h ^ (h >>> 15), 2246822519);
    return ((h ^ (h >>> 16)) >>> 0) / 2 ** 32;
  };
  const s = soft(x - i), t = soft(y - j);
  return (at(i, j) * (1 - s) + at(i + 1, j) * s) * (1 - t) + (at(i, j + 1) * (1 - s) + at(i + 1, j + 1) * s) * t;
}

const ramp = (lo, hi, x) => Math.min(1, Math.max(0, (x - lo) / (hi - lo)));

// Colour of rusty steel at u (0..1 once round the head) and v (0 = top, 1 = bottom of the inset area). The cell is
// about twice as wide as high on the helmet, hence twice the lattice cells in u: the blotches come out round.
export function rusty(u, v, amount, metal, rust) {
  const bent = [u + 0.05 * (noise(u, v, 12, 6, 1) - 0.5), v + 0.10 * (noise(u, v, 12, 6, 2) - 0.5)];
  const field = 0.50 * noise(...bent, 8, 4, 3) + 0.27 * noise(...bent, 18, 9, 4) + 0.15 * noise(u, v, 36, 18, 5) + 0.08 * noise(u, v, 56, 56, 6);
  const low = Math.max(0, v) ** 1.5, edge = 0.72 - 0.22 * amount - 0.19 * low; // the field has to rise above this
  const blotch = ramp(edge - 0.03, edge + 0.07, field);
  const speck = ramp(0.80, 0.92, noise(u, v, 56, 40, 7)) * ramp(edge - 0.18, edge - 0.02, field);
  const cover = Math.max(blotch, 0.8 * speck), tone = 0.78 + 0.5 * (0.6 * noise(...bent, 14, 9, 8) + 0.4 * noise(u, v, 45, 31, 9)) - 0.16 * ramp(edge + 0.05, edge + 0.2, field);
  return metal.map((m, k) => Math.round(Math.min(255, m * (1 - cover) + rust[k] * tone * cover)));
}

// Colour of used leather at u, v as for `rusty`: broad dark stains and short pale scuffs across the grain. Periodic
// in u like the rust.
export function scuffed(u, v, amount, leather, scuff) {
  const bent = [u + 0.06 * (noise(u, v, 9, 7, 11) - 0.5), v + 0.08 * (noise(u, v, 9, 7, 12) - 0.5)];
  const stain = amount * ramp(0.52, 0.72, 0.7 * noise(...bent, 6, 5, 13) + 0.3 * noise(...bent, 17, 13, 14));
  const worn = ramp(0.62 - 0.22 * amount, 0.80 - 0.22 * amount, noise(...bent, 8, 6, 15));
  const scrape = ramp(0.60, 0.78, noise(...bent, 16, 44, 16)) * worn;
  const speck = ramp(0.80, 0.92, noise(u, v, 52, 52, 17));
  const cover = Math.min(1, amount * (1.3 * scrape + 0.6 * speck)), grain = 0.93 + 0.14 * noise(u, v, 40, 40, 18);
  return leather.map((c, k) => Math.round(Math.min(255, c * grain * (1 - 0.45 * stain) * (1 - cover) + scuff[k] * cover)));
}

// RGB rows of one look.
export function pixels(table, id) {
  const {image: [width, height], grid: [cols, rows], inset, cells, unused, looks} = table;
  const w = width / cols, h = height / rows, {rust, scuff, scuffColour, colours} = looks[id];
  const colour = Array.from({length: cols * rows}, () => unused);
  for (const [material, cell] of Object.entries(cells)) colour[cell] = looks[id].colours[material];
  const out = Buffer.alloc(width * height * 3);
  for (let y = 0, at = 0; y < height; y++) {
    for (let x = 0; x < width; x++, at += 3) out.set(colour[Math.floor(y / (height / rows)) * cols + Math.floor(x / (width / cols))], at);
  }
  const paint = (material, shade) => { // over the whole cell: the inset repeats the pattern of the other side
    const left = cells[material] % cols * w, top = Math.floor(cells[material] / cols) * h;
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const u = (((x - inset + 0.5) / (w - 2 * inset)) % 1 + 1) % 1, v = (y - inset + 0.5) / (h - 2 * inset);
        out.set(shade(u, v), ((top + y) * width + left + x) * 3);
      }
    }
  };
  if (rust) paint('Armour_Metal', (u, v) => rusty(u, v, rust, colours.Armour_Metal, colours.Armour_Patch));
  if (scuff) paint('Armour_Leather', (u, v) => scuffed(u, v, scuff, colours.Armour_Leather, scuffColour));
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
