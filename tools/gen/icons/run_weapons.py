"""Render weapon item icons (fam_weapons); the manifest is left to build_icons.py.

    PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/icons/run_weapons.py -- [--only key,key] \
      [--sheet name] [--export DIR] [--dagger DIR] [--hammer DIR] [--spear DIR]

The roots default to the sibling worktrees. A weapon whose inputs are missing is skipped and named.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

import fam_weapons as w  # noqa: E402
import icon_studio as s  # noqa: E402


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--only", help="comma separated asset keys")
    p.add_argument("--sheet", help="also write _contact/<name>.png of the rendered weapons")
    for name, folder in w.ROOTS.items():
        p.add_argument(f"--{name}", default=os.path.join(s.REPO, "..", folder), help=f"root of {folder}")
    args = p.parse_args(argv)
    roots = {name: os.path.abspath(getattr(args, name)) for name in w.ROOTS}
    shapes = dict(w.weapons())
    wanted = args.only.split(",") if args.only else list(shapes)
    unknown = [k for k in wanted if k not in shapes]
    if unknown:
        raise SystemExit(f"unknown weapon keys: {unknown}")
    done, skipped = [], []
    for key in wanted:
        if w.render(roots, key, shapes[key]):
            done.append(key)
            print("rendered", key, flush=True)
        else:
            skipped.append(key)
            print("skipped, inputs missing:", key, flush=True)
    if args.sheet and done:
        out = os.path.join(s.ICONS_ROOT, "_contact", f"{os.path.basename(args.sheet)}.png")
        s.contact_sheet([s.load_rgba(s.icon_path(k, s.RENDER_SIZE)) for k in done], out)
        print("contact sheet ->", out)
    print(f"{len(done)} rendered, {len(skipped)} skipped of {len(wanted)}: {skipped}")


main()
