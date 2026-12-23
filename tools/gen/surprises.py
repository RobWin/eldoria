"""Driver for the surprise-site pieces (humans, elves, dwarves, orcs).

  mise run assets run tools/gen/surprises.py -- [--only id,id] [--replace] [--no-previews] [--realm hum,elf]

Writes per id: assets/source/<id>.blend, assets/specs/<id>.json, assets/reports/<id>.build.json,
assets/export/<id>-collision.glb, Workbench previews. Then `mise run assets prepare <id>` for the LOD0 GLB,
validation and the four Cycles previews. Never uploads anything.
"""
import sys

sys.dont_write_bytecode = True
from pathlib import Path  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib  # noqa: E402
import surprises_trim  # noqa: E402

BUILDERS = {}
for mod in ("surprises_hum", "surprises_elf", "surprises_dwa", "surprises_dwf", "surprises_orc", "surprises_batch2", "surprises_batch3", "surprises_hum2", "surprises_hum3"):
    try:
        m = __import__(mod)
    except ModuleNotFoundError as e:
        if e.name != mod:
            raise
        continue
    for aid, fn in m.PIECES:
        BUILDERS[aid] = fn


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    realms = set(argv[argv.index("--realm") + 1].split(",")) if "--realm" in argv else None
    replace = "--replace" in argv
    previews = "--no-previews" not in argv
    flat = "--flat" in argv          # old flat-palette build, no trim sheet
    for aid, fn in BUILDERS.items():
        if only and aid not in only:
            continue
        if realms and aid.split("-")[2] not in realms:
            continue
        try:
            b, extra = fn()
            if flat:
                gv_lib.finalize(b, extra, previews=previews, replace=replace)
            else:
                surprises_trim.finalize(b, extra, previews=previews, replace=replace)
        except SystemExit as e:
            print("FAILED", aid, e)


main()
