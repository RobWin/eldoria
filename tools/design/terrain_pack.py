"""Packs the four terrain tiles of the compact map into ModuleScripts for tools/studio/vr_terrain_import.luau.

  py -I tools/design/terrain_pack.py [SRC_DIR] [OUT_DIR]

SRC_DIR (default ~/Documents/EldoriaBackup/compact) holds import.json, world.json and tile_XX_heightmap.png /
tile_XX_colormap_import.png written by compact_generator.py. OUT_DIR (default SRC_DIR/lua) gets:
  data/Manifest.luau, data/T00_01.luau ...   the chunks, each file below 200,000 characters (limit of Script.Source)
  terrain-data.project.json                  Rojo project: data -> ServerStorage.VR_TerrainData and
                                             vr_terrain_import.luau -> ServerStorage._VR_Tools.TerrainImport, nothing else
Rerunnable: run it again after the PNGs were regenerated. Everything is checked before the first file is written.

Bytes of one quadrant, before base64: heights as u16 little endian, row by row (row 0 = north, column 0 = west), then one
material id (index in Manifest.materials, from 0) per pixel. An unknown colour is an error, never a guess.
Standard library only.
"""
import base64
import hashlib
import json
import os
import re
import struct
import sys
import zlib

# Colours of the import colormap, same as PALETTE in compact_generator.py.
PALETTE = {"Grass": "6A7F3F", "Ground": "665C3B", "LeafyGrass": "73844A", "Rock": "666C6F", "Snow": "C3C7DA", "Basalt": "1E1E25",
           "Sandstone": "895A47", "Sand": "8F7E5F", "Mud": "3A2E24", "Slate": "3F7F6B", "CrackedLava": "E89C4A"}
NAMES = list(PALETTE)
ID_OF = {bytes.fromhex(v): i for i, v in enumerate(PALETTE.values())}
BEDS = {NAMES.index("Sand"), NAMES.index("Mud")}
LAVA = NAMES.index("CrackedLava")
QUADRANTS = ("00", "01", "10", "11")  # row, column: 00 = north-west
CHUNK_BYTES = 149250  # multiple of 3: 199,000 base64 characters
MAX_SOURCE = 200000


def read_png(data, name):
    """(width, height, bits, channels, rows) of a non-interlaced grey or RGB PNG."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit("%s is not a PNG" % name)
    pos, idat, head, ended = 8, [], None, False
    while pos + 12 <= len(data):
        size, tag = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + size]
        crc = data[pos + 8 + size:pos + 12 + size]
        if len(crc) != 4 or struct.unpack(">I", crc)[0] != zlib.crc32(tag + body) & 0xFFFFFFFF:
            sys.exit("%s is damaged or still being written (chunk %r)" % (name, tag))
        if tag == b"IHDR":
            head = struct.unpack(">IIBBBBB", body)
        elif tag == b"IDAT":
            idat.append(body)
        elif tag == b"IEND":
            ended = True
            break
        pos += 12 + size
    if head is None or not ended:
        sys.exit("%s is incomplete" % name)
    w, h, bits, kind, _, _, interlace = head
    if interlace or kind not in (0, 2) or bits not in (8, 16):
        sys.exit("%s: unsupported PNG (type %d, %d bit, interlace %d)" % (name, kind, bits, interlace))
    channels = 3 if kind == 2 else 1
    bpp = channels * bits // 8
    stride = w * bpp
    raw = zlib.decompress(b"".join(idat))
    if len(raw) != h * (stride + 1):
        sys.exit("%s: %d bytes of pixels, expected %d" % (name, len(raw), h * (stride + 1)))
    rows, last = [], bytearray(stride)
    for r in range(h):
        start = r * (stride + 1)
        mode, row = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        if mode == 1:
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 255
        elif mode == 2:
            for i in range(stride):
                row[i] = (row[i] + last[i]) & 255
        elif mode == 3:
            for i in range(stride):
                row[i] = (row[i] + (((row[i - bpp] if i >= bpp else 0) + last[i]) >> 1)) & 255
        elif mode == 4:
            for i in range(stride):
                a, b, c = (row[i - bpp], last[i], last[i - bpp]) if i >= bpp else (0, last[i], 0)
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        elif mode != 0:
            sys.exit("%s: unknown row filter %d" % (name, mode))
        rows.append(row)
        last = row
    return w, h, bits, channels, rows


def num(v):
    return repr(round(float(v), 3)).removesuffix(".0")


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.expanduser("~"), "Documents", "EldoriaBackup", "compact")
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(src, "lua")
    tool = os.path.normpath(os.path.join(here, "..", "studio", "vr_terrain_import.luau"))
    if not os.path.isfile(tool):
        sys.exit("missing: " + tool)

    files = ["import.json", "world.json"] + ["tile_%s_%s.png" % (q, k) for q in QUADRANTS for k in ("heightmap", "colormap_import")]
    blobs = {}
    for name in files:
        with open(os.path.join(src, name), "rb") as fh:
            blobs[name] = fh.read()
    build = hashlib.sha256(b"".join(hashlib.sha256(blobs[n]).digest() for n in files)).hexdigest()[:16]
    info, world = json.loads(blobs["import.json"]), json.loads(blobs["world.json"])
    y_min, y_max = float(info["y_min"]), float(info["y_max"])
    if info["sea_level_y"] != 0 or y_min % 4 != 0:
        sys.exit("the importer expects sea level 0 and a lower edge on the 4 stud grid")

    tiles = {}
    for q in QUADRANTS:
        name = "tile_" + q
        meta = next(t for t in info["tiles"] if t["name"] == name)["studio_import"]
        w, h, bits, ch, hrows = read_png(blobs[name + "_heightmap.png"], name + "_heightmap.png")
        cw, chh, cbits, cch, crows = read_png(blobs[name + "_colormap_import.png"], name + "_colormap_import.png")
        if (bits, ch, cbits, cch) != (16, 1, 8, 3) or not w == h == cw == chh:
            sys.exit("%s: heightmap must be 16 bit grey, colormap 8 bit RGB, same square size" % name)
        step = meta["size_studs"][0] / (w - 1)
        if meta["size_studs"] != [step * (w - 1), y_max - y_min, step * (w - 1)] or step % 4 != 0:
            sys.exit("%s: size %s does not fit %d pixels" % (name, meta["size_studs"], w))
        if [c - s / 2 for c, s in zip(meta["center_studs"], meta["size_studs"])] != [meta["min_corner_xz"][0], y_min, meta["min_corner_xz"][1]]:
            sys.exit("%s: centre and corner do not fit" % name)
        values = [struct.unpack(">%dH" % w, bytes(r)) for r in hrows]
        ids = []
        for r, row in enumerate(crows):
            line = bytearray(w)
            for c in range(w):
                found = ID_OF.get(bytes(row[c * 3:c * 3 + 3]))
                if found is None:
                    sys.exit("%s: unknown colour %s at column %d, row %d" % (name, bytes(row[c * 3:c * 3 + 3]).hex(), c, r))
                line[c] = found
            ids.append(line)
        tiles[q] = dict(n=w, step=step, corner=meta["min_corner_xz"], values=values, ids=ids)

    n, step = tiles["00"]["n"], tiles["00"]["step"]
    if any((t["n"], t["step"]) != (n, step) for t in tiles.values()):
        sys.exit("the tiles differ in size")
    side = step * (n - 1)
    x0, z0 = tiles["00"]["corner"]
    for q in QUADRANTS:
        if tiles[q]["corner"] != [x0 + side * int(q[1]), z0 + side * int(q[0])]:
            sys.exit("tile_%s is not where its name says" % q)
    # Shared edges: a mismatch means PNGs of two different generator runs.
    for key in ("values", "ids"):
        for a, b in (("00", "01"), ("10", "11")):
            if any(tiles[a][key][r][n - 1] != tiles[b][key][r][0] for r in range(n)):
                sys.exit("tile_%s and tile_%s do not share their edge (%s)" % (a, b, key))
        for a, b in (("00", "10"), ("01", "11")):
            if tiles[a][key][n - 1] != tiles[b][key][0]:
                sys.exit("tile_%s and tile_%s do not share their edge (%s)" % (a, b, key))

    # Lava lines of world.json; every point has to lie on a lava pixel, otherwise the two files are from different runs.
    lava, points, off = [], 0, 0
    for v in world["lava"]:
        if v["kind"] == "stream":
            line = [q for p in v["points"] for q in p]
            lava.append("{ width = %s, points = { %s } }" % (num(v["width"]), ", ".join(map(num, line))))
            spots = v["points"]
        elif v["kind"] == "crater":
            lava.append("{ x = %s, z = %s, radius = %s }" % (num(v["x"]), num(v["z"]), num(v["radius"])))
            spots = [[v["x"], v["z"]]]
        else:
            sys.exit("unknown kind of lava: %s" % v["kind"])
        for x, z in spots:
            c, r = round((x - x0) / step), round((z - z0) / step)
            if 0 <= c <= 2 * (n - 1) and 0 <= r <= 2 * (n - 1):
                qr, qc = min(1, r // (n - 1)), min(1, c // (n - 1))
                points += 1
                off += tiles["%d%d" % (qr, qc)]["ids"][r - qr * (n - 1)][c - qc * (n - 1)] != LAVA
    if off:
        sys.exit("%d of %d lava points of world.json are not lava in the colormaps" % (off, points))

    sea = -y_min / (y_max - y_min) * 65535
    texts, quads = {}, []
    for q in QUADRANTS:
        t = tiles[q]
        flat = [v for row in t["values"] for v in row]
        mats = b"".join(t["ids"])
        data = struct.pack("<%dH" % len(flat), *flat) + mats
        wet = [k for k, v in enumerate(flat) if v < sea - 0.5]
        lava_low = sum(mats[k] == LAVA for k in wet)
        odd = sum(mats[k] != LAVA and mats[k] not in BEDS for k in wet)
        parts = [data[i:i + CHUNK_BYTES] for i in range(0, len(data), CHUNK_BYTES)]
        for i, part in enumerate(parts):
            texts["T%s_%02d" % (q, i + 1)] = 'return "%s"\n' % base64.b64encode(part).decode("ascii")
        quads.append('\t\t["%s"] = { minX = %s, minZ = %s, chunks = %d, bytes = %d, adler = %d },' % (
            q, num(t["corner"][0]), num(t["corner"][1]), len(parts), len(data), zlib.adler32(data)))
        print("tile_%s: %d chunks, y %.1f to %.1f, %d pixels under water, %d lava pixels below sea level, %d wet pixels that are "
              "neither Sand nor Mud" % (q, len(parts), y_min + min(flat) / 65535 * (y_max - y_min),
                                        y_min + max(flat) / 65535 * (y_max - y_min), len(wet) - lava_low, lava_low, odd))
    texts["Manifest"] = "\n".join(
        ["-- Generated by tools/design/terrain_pack.py. Do not edit.", "return {", '\tversion = 1,', '\tbuild = "%s",' % build,
         "\tpixels = %d," % n, "\tstep = %s," % num(step), "\tyMin = %s," % num(y_min), "\tyMax = %s," % num(y_max),
         "\tmaterials = { %s }," % ", ".join('"%s"' % m for m in NAMES), "\tquadrants = {"] + quads + ["\t},", "\tlava = {"]
        + ["\t\t%s," % v for v in lava] + ["\t},", "}", ""])
    big = [k for k, v in texts.items() if len(v) >= MAX_SOURCE]
    if big:
        sys.exit("too long for a ModuleScript: %s" % big)

    folder = os.path.join(out, "data")
    os.makedirs(folder, exist_ok=True)
    for old in os.listdir(folder):  # only files this script writes
        if re.fullmatch(r"(Manifest|T[01]{2}_\d\d)\.luau", old) and old[:-5] not in texts:
            os.remove(os.path.join(folder, old))
    for key, text in texts.items():
        with open(os.path.join(folder, key + ".luau"), "w", encoding="ascii", newline="\n") as fh:
            fh.write(text)
    project = {"name": "VR_TerrainData", "tree": {"$className": "DataModel", "$ignoreUnknownInstances": True, "ServerStorage": {
        "$ignoreUnknownInstances": True,
        "VR_TerrainData": {"$path": "data", "$ignoreUnknownInstances": True},
        "_VR_Tools": {"$className": "Folder", "$ignoreUnknownInstances": True, "TerrainImport": {"$path": tool.replace("\\", "/")}}}}}
    with open(os.path.join(out, "terrain-data.project.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(project, fh, indent=2)
        fh.write("\n")
    print("build %s: %d modules, %.2f million characters, longest %d, %d lava features -> %s" % (
        build, len(texts), sum(map(len, texts.values())) / 1e6, max(map(len, texts.values())), len(lava), out))


if __name__ == "__main__":
    main()
