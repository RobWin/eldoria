"""Render batch B (gear) icons and build its contact sheet from the PNGs on disk.

    PYTHONDONTWRITEBYTECODE=1 blender -t 6 --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/icons/run_batch_b.py -- [--only id,id]
"""
import argparse
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

import icon_studio as s  # noqa: E402

FAMILIES = ("fam_gear", "fam_gear2")
ORDER = ("old-sword", "wooden-sword", "iron-sword", "stone-axe", "stone-pickaxe", "elder-staff", "shortbow",
         "arrow", "wooden-shield", "moon-salve", "water-flask", "wildberries", "leather-cap", "padded-trousers",
         "travel-boots", "leather-gloves", "copper-ring", "ward-amulet")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--only", help="comma separated icon ids to render")
    args = p.parse_args(argv)
    made = {}
    for name in FAMILIES:
        if os.path.isfile(os.path.join(HERE, name + ".py")):
            made.update(importlib.import_module(name).ICONS)
    wanted = args.only.split(",") if args.only else [i for i in ORDER if i in made]
    unknown = [w for w in wanted if w not in made]
    if unknown:
        raise SystemExit(f"unknown icon ids: {unknown}")
    for icon_id in wanted:
        fn, view = made[icon_id]
        s.render_icon(icon_id, fn, view)
        print("rendered", icon_id, flush=True)
    sources = [s.load_rgba(s.icon_path(i, s.RENDER_SIZE)) for i in ORDER
               if os.path.isfile(s.icon_path(i, s.RENDER_SIZE))]
    out = os.path.join(s.ICONS_ROOT, "_contact", "batch-b.png")
    s.contact_sheet(sources, out, columns=6)
    print("contact sheet ->", out)


main()
