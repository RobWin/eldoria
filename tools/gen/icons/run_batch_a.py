"""Render batch A material icons and its contact sheet.

blender -t 6 --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/icons/run_batch_a.py -- --only stone,iron-ore
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import icon_studio as s  # noqa: E402
import fam_materials2  # noqa: E402
import fam_materials3  # noqa: E402

ORDER = ("stone", "iron-ore", "herb", "goblin-trinket", "elderwood", "moonpetal", "glowcap", "boar-hide",
         "bandit-coin", "bone-shard", "spider-silk", "rat-tail", "slime-gel", "stone-shard", "imp-ash",
         "wyvern-scale")


def main():
    icons = {**fam_materials2.ICONS, **fam_materials3.ICONS}
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = args[args.index("--only") + 1].split(",") if "--only" in args else list(ORDER)
    unknown = [i for i in only if i not in icons]
    if unknown:
        raise SystemExit(f"unknown icon ids: {unknown}")
    for icon_id in only:
        build, view = icons[icon_id]
        s.render_icon(icon_id, build, view)
        print("rendered", icon_id, flush=True)
    paths = [s.icon_path(i, s.RENDER_SIZE) for i in ORDER]
    sources = [s.load_rgba(p) for p in paths if os.path.isfile(p)]
    s.contact_sheet(sources, os.path.join(s.ICONS_ROOT, "_contact", "batch-a.png"), columns=4)
    print(f"sheet: {len(sources)}/{len(ORDER)} icons", flush=True)


main()
