"""Safe .blend save for the orc druid generators (druid-owned helper).

save_clean(target): write the scenes uncompressed through tools/gen/common.py save_blend (bpy.data.libraries.write, which does not
store the OS document folder the way wm.save_as_mainfile does) into a temp file next to the target, scan the bytes for absolute
personal paths, and only then replace the target. A scan hit, a compressed (zstd or gzip) file or an unreadable file is an error,
nothing is replaced and the temp file is removed. Returns the target path.
"""
import os
import re
import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import common as C  # noqa: E402

ZSTD_MAGIC = b"\x28\xb5\x2f\xfd"
GZIP_MAGIC = b"\x1f\x8b"
# drive or unix style user folders, OneDrive/AppData/document folders in any language, and a bare "Users\" or "Users/" component
PATTERNS = (rb"[A-Za-z]:[\\/]", rb"Users[\\/]", rb"/home/[A-Za-z0-9_.-]+/", rb"OneDrive", rb"AppData", rb"Dokumente", rb"Documents and Settings")


def scan_bytes(data):
    """Return the personal-path strings found in an uncompressed .blend; refuse compressed input (it cannot be scanned)."""
    if data[:4] == ZSTD_MAGIC or data[:2] == GZIP_MAGIC:
        raise RuntimeError("the .blend is compressed (zstd or gzip) and cannot be scanned for absolute paths; save it uncompressed")
    if data[:7] != b"BLENDER":
        raise RuntimeError("not a .blend file (no BLENDER header)")
    hits = set()
    for pat in PATTERNS:
        for m in re.finditer(pat + rb"[^\x00]{0,100}", data):
            ctx = data[max(0, m.start() - 70):m.start()].split(b"\x00")[-1]  # the bytes before the hit up to the previous NUL: the field it sits in
            hits.add((ctx + m.group(0)).decode("latin-1"))
    return sorted(hits)


def scan_file(path):
    return scan_bytes(Path(path).read_bytes())


def save_clean(target):
    target = Path(target).resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_name(target.name + ".tmp.blend")
    for sc in bpy.data.scenes:  # render.filepath is a fixed 1024 byte buffer: "//" after a render leaves the old absolute path behind the NUL
        sc.render.filepath = "_" * 1000
        sc.render.filepath = "//"
    try:
        C.save_blend(tmp)
        hits = scan_file(tmp)
        if hits:
            raise RuntimeError(f"absolute personal paths in the saved .blend (target left unchanged): {hits[:6]}")
        os.replace(tmp, target)
    finally:
        if tmp.exists():
            tmp.unlink()
    return target
