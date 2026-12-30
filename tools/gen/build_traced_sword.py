"""Driver for the traced toy swords. One module per sword in tools/gen/traced/<name>.py (CONFIG + build(p)); the
reusable primitives and the gates are in tools/gen/traced_lib.py (see its docstring for the module skeleton).

Runs inside Blender's bundled Python only (PYTHONDONTWRITEBYTECODE=1):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/build_traced_sword.py -- --only <asset_id> [--force]

--only takes an asset id (or module name); --list prints the known swords. --force replaces earlier outputs of that
asset id only; without it an existing output stops the run.
"""

import argparse
import importlib.util
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import traced_lib as T  # noqa: E402


def index_modules():
    """asset id -> module path, read as text: a broken or unfinished sibling module never breaks another build."""
    ids = {}
    for path in sorted((HERE / "traced").glob("*.py")):
        if path.name.startswith("_"):
            continue
        text = path.read_text(encoding="utf-8")
        found = set(re.findall(r"""["'](eldoria-weapon-[a-z0-9-]+-v\d+)["']""", text.split("def build")[0]))
        own = [i for i in found if i.removeprefix("eldoria-weapon-toy-").replace("-", "_") == path.stem]
        if len(own) != 1:
            print(f"skipped {path.name}: no asset id matching its file name")
            continue
        ids[own[0]] = path
    return ids


def load_module(path):
    spec = importlib.util.spec_from_file_location(f"traced_{path.stem}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="blender ... --python tools/gen/build_traced_sword.py --")
    ap.add_argument("--only")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args(argv)
    mods = index_modules()
    if args.list or not args.only:
        print("swords:", ", ".join(f"{i} ({p.stem})" for i, p in mods.items()))
        if not args.list:
            raise SystemExit("give --only <asset id>")
        return
    hit = [(i, p) for i, p in mods.items() if args.only in (i, p.stem)]
    if len(hit) != 1:
        raise SystemExit(f"--only {args.only!r} matches {len(hit)} modules")
    asset_id, path = hit[0]
    mod = load_module(path)
    if mod.CONFIG.asset_id != asset_id:
        raise SystemExit(f"{path.name}: CONFIG.asset_id {mod.CONFIG.asset_id!r} does not match its file name")
    T.run(mod.CONFIG, mod.build, args.force)


main()
