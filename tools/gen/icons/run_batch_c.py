"""Render batch C (emblems, shop symbols, empty slots) and build its contact sheet from the PNGs on disk.

    PYTHONDONTWRITEBYTECODE=1 blender -t 6 --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/icons/run_batch_c.py -- [--only id,id]
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True

import fam_emblems2  # noqa: E402
import fam_symbols  # noqa: E402
import icon_studio as s  # noqa: E402


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--only", help="comma separated icon ids to render")
    args = p.parse_args(argv)
    made = {**fam_emblems2.ICONS, **fam_symbols.ICONS}
    wanted = args.only.split(",") if args.only else list(made)
    unknown = [w for w in wanted if w not in made]
    if unknown:
        raise SystemExit(f"unknown icon ids: {unknown}")
    for icon_id in wanted:
        fn, view = made[icon_id]
        s.render_icon(icon_id, fn, view)
        print("rendered", icon_id, flush=True)
    sources = [s.load_rgba(s.icon_path(i, s.RENDER_SIZE)) for i in made
               if os.path.isfile(s.icon_path(i, s.RENDER_SIZE))]
    s.contact_sheet(sources, os.path.join(s.ICONS_ROOT, "_contact", "batch-c.png"), columns=5)
    print(f"sheet: {len(sources)}/{len(made)} icons", flush=True)


main()
