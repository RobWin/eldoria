"""Render the UI icons, write assets/specs/ui-icons.json and the contact sheets.

    PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
      --python-exit-code 1 --python tools/gen/icons/build_icons.py -- [--only id,id] \
      [--no-render]
"""
import argparse
import collections
import glob
import json
import os
import re
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

import fam_armor  # noqa: E402
import fam_consumables  # noqa: E402
import fam_emblems  # noqa: E402
import fam_emblems2  # noqa: E402
import fam_gear  # noqa: E402
import fam_gear2  # noqa: E402
import fam_materials  # noqa: E402
import fam_materials2  # noqa: E402
import fam_materials3  # noqa: E402
import fam_supplies  # noqa: E402
import fam_symbols  # noqa: E402
import fam_weapons  # noqa: E402
import icon_studio as s  # noqa: E402

FAMILIES = (fam_consumables, fam_armor, fam_materials, fam_materials2, fam_materials3, fam_gear, fam_gear2,
            fam_emblems, fam_emblems2, fam_symbols, fam_supplies)
SHEET_SIZE = 20
LICENCE = ("Eldoria Source-Available License; AI-assisted own work, ownership not legally reviewed, "
           "no commercial release before review")
SHOP_AND_UI = [("travellers-cape", None), ("shop-potion", None), ("shop-gate-key", None)] + [
    (f"emblem-{p}", None) for p in ("human", "elf", "dwarf", "orc", "neutral")] + [
    (f"slot-empty-{n}", None) for n in
    ("head", "neck", "hands", "chest", "offhand", "ring", "legs", "feet", "mainhand")]


def builders():
    out = {}
    for fam in FAMILIES:
        for icon_id, (fn, view) in fam.ICONS.items():
            out[icon_id] = (fn, view, f"tools/gen/icons/{fam.__name__}.py::{fn.__name__}")
    return out


def kebab(name):
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "-", name).lower()


def read(rel):
    with open(os.path.join(s.REPO, rel), encoding="utf-8") as f:
        return f.read()


def committed():
    """Rows of the manifest on disk, by icon id: what a checkout without renders or inputs keeps."""
    path = os.path.join(s.REPO, "assets", "specs", "ui-icons.json")
    if not os.path.isfile(path):
        return {}
    with open(path, encoding="utf-8") as f:
        return {e["id"]: e for e in json.load(f)["icons"]}


def weapon_row(icon_id, item_id, key, previous):
    """"rendered" needs the 512 PNG and the record fam_weapons wrote with it; else keep the old row."""
    record = os.path.join(s.ICONS_ROOT, key, "provenance.json")
    entry = {"id": icon_id, "itemId": item_id, "generator": None, "status": "planned",
             "source": "own work, generated", "licence": LICENCE}
    if os.path.isfile(s.icon_path(key, s.RENDER_SIZE)) and os.path.isfile(record):
        with open(record, encoding="utf-8") as f:
            made = json.load(f)
        version = made.pop("blenderVersion")
        # a part that could not be read this time keeps its earlier value
        old = previous.get("input", {}) if previous else {}
        if old.get("fbxSha256") == made["fbxSha256"]:
            made = {**old, **made}
        entry.update(generator="tools/gen/icons/fam_weapons.py::render", status="rendered",
                     blenderVersion=version, input=made)
    elif previous and previous["status"] != "planned":
        entry = {**previous, "licence": LICENCE}
    entry["assetKey"] = key
    entry["output"] = f"assets/previews/icons/{key}/icon-{key}-{s.RENDER_SIZE}.png"
    return {k: v for k, v in entry.items() if v is not None}


def manifest():
    items = read("src/shared/Eldoria/ItemData.luau")
    table = items[items.index("ItemData.Items = {"):]
    table = table[:table.index("\n}")]
    ids = re.findall(r"^\t([A-Za-z0-9]+) = \{", table, re.M)
    weapons = dict(re.findall(r'\bid = "([A-Za-z0-9]+)",\s*assetKey = "([a-z0-9-]+)"',
                              read("src/shared/Eldoria/WeaponDefs.luau")))
    rows = [(kebab(i), i) for i in ids] + [(kebab(i), i) for i in weapons if i not in ids] + SHOP_AND_UI
    made = builders()
    before = committed()
    entries, seen = [], set()
    for icon_id, item_id in rows:
        if icon_id in seen:  # an item that is also listed in SHOP_AND_UI
            continue
        seen.add(icon_id)
        if icon_id not in made and item_id in weapons:
            entries.append(weapon_row(icon_id, item_id, weapons[item_id], before.get(icon_id)))
            continue
        gen, status = None, "planned"
        if icon_id in made:
            if not os.path.isfile(s.icon_path(icon_id, s.RENDER_SIZE)):
                raise SystemExit(f"{icon_id} has a generator but no {s.RENDER_SIZE}px render; render it first")
            gen, status = made[icon_id][2], "rendered"
        entry = {"id": icon_id, "itemId": item_id, "generator": gen, "status": status,
                 "source": "own work, generated", "licence": LICENCE,
                 "blenderVersion": bpy.app.version_string if status == "rendered" else None}
        entries.append({k: v for k, v in entry.items() if v is not None})
    missing = set(made) - {e["id"] for e in entries}
    if missing:
        raise SystemExit(f"generators without a manifest row: {sorted(missing)}")
    path = os.path.join(s.REPO, "assets", "specs", "ui-icons.json")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write('{\n  "schema": 1,\n  "icons": [\n')
        f.write(",\n".join("    " + json.dumps(e) for e in entries))
        f.write("\n  ]\n}\n")
    counts = collections.Counter(e["status"] for e in entries)
    print("manifest", len(entries), "entries", dict(counts), "->", path)
    return entries


def contact_sheets(entries):
    """_contact/all-N.png: every icon that has a picture on disk, at most SHEET_SIZE per file."""
    paths = []
    for e in entries:
        if e["status"] == "planned":
            continue
        path = s.icon_path(e.get("assetKey", e["id"]), s.RENDER_SIZE)
        if os.path.isfile(path):
            paths.append(path)
        else:
            print("not on this machine, left off the sheets:", e["id"])
    folder = os.path.join(s.ICONS_ROOT, "_contact")
    for old in glob.glob(os.path.join(folder, "all-*.png")):
        os.remove(old)
    for n, i in enumerate(range(0, len(paths), SHEET_SIZE), 1):
        out = os.path.join(folder, f"all-{n}.png")
        s.contact_sheet([s.load_rgba(p) for p in paths[i:i + SHEET_SIZE]], out)
        print("contact sheet ->", out)
    print("icons on sheets:", len(paths))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--only", help="comma separated icon ids to render")
    p.add_argument("--no-render", action="store_true", help="only manifest and contact sheets")
    args = p.parse_args(argv)
    made = builders()
    wanted = args.only.split(",") if args.only else list(made)
    unknown = [w for w in wanted if w not in made]
    if unknown:
        raise SystemExit(f"unknown icon ids: {unknown}")
    if not args.no_render:
        for icon_id in wanted:
            fn, view, _ = made[icon_id]
            s.render_icon(icon_id, fn, view)
            print("rendered", icon_id, flush=True)
    contact_sheets(manifest())


main()
