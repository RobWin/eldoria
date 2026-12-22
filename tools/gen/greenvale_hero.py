"""Driver for the Greenvale hero-slice assets (landmarks + scatter).

  blender --background --factory-startup --disable-autoexec --python tools/gen/greenvale_hero.py -- \
      [--only env-greenvale-willowmill,...] [--replace] [--no-previews]

Writes per id: assets/source/<id>.blend, assets/specs/<id>.json, assets/reports/<id>.build.json,
assets/export/<id>-collision.glb / -lodN.glb (generated, ignored by Git) and Workbench previews
(assets/previews/<id>/workbench/). Then run `node tools/assets.mjs prepare <id>` (mise run assets prepare <id>)
for the LOD0 GLB, validation report and the four Cycles previews.
"""
import sys

sys.dont_write_bytecode = True
from pathlib import Path  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib  # noqa: E402
import greenvale_landmarks as L  # noqa: E402

BUILDERS = {
    "env-greenvale-willowmill": L.build_willowmill,
    "env-greenvale-kingsbridge": L.build_kingsbridge,
    "env-greenvale-sunken-abbey": L.build_sunken_abbey,
    "env-greenvale-abbey-roof": L.build_abbey_roof,
    "env-greenvale-abbey-crypt": L.build_abbey_crypt,
}
import greenvale_scatter as S  # noqa: E402

BUILDERS.update(S.BUILDERS)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = None
    if "--only" in argv:
        only = set(argv[argv.index("--only") + 1].split(","))
    replace = "--replace" in argv
    previews = "--no-previews" not in argv
    for cid, fn in BUILDERS.items():
        if only and cid not in only:
            continue
        b, extra = fn()
        gv_lib.finalize(b, extra, previews=previews, replace=replace)


main()
