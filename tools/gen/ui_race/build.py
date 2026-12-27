"""Builds the race UI kit. Run from the repository root:
blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/ui_race/build.py -- [--race human] [--only window,slot] [--no-render]
--only takes part and icon names; the mock-ups are composed whenever every PNG exists.
"""
import json
import os
import re
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "icons"))

import bpy

import icon_studio as I
import parts
import previews
import rig
from themes import THEMES

# UiTheme.rarityColors / rarityPips are parsed from the game source so they cannot drift.
THEME_LUAU = os.path.join(I.REPO, "src", "shared", "Eldoria", "UiTheme.luau")


def rarity_table(name):
    with open(THEME_LUAU, encoding="utf-8") as f:
        body = re.search(r"UiTheme\.%s = \{(.*?)\n\}" % name, f.read(), re.S).group(1)
    out = {}
    for key, rgb, num in re.findall(r"(\w+) = (?:\{ (\d+, \d+, \d+) \}|(\d+))", body):
        out[key] = tuple(int(v) for v in rgb.split(",")) if rgb else int(num)
    return out


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    race = argv[argv.index("--race") + 1] if "--race" in argv else "human"
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    theme = THEMES[race]
    root = os.path.join(I.REPO, "assets", "ui-race", race)
    for sub in ("kit", "icons"):
        os.makedirs(os.path.join(root, sub), exist_ok=True)
    colours, pips = rarity_table("rarityColors"), rarity_table("rarityPips")
    slices, names = {}, []

    def wanted(n):
        return "--no-render" not in argv and (only is None or n in only)

    def save(rel, a):
        I.save_rgba(a, os.path.join(root, rel + ".png"))
        print("wrote", rel, a.shape, flush=True)

    def render(build, w, h):
        return rig.render(w, h, lambda w, h: build(theme, w, h))

    def margins(name, sl, w, h, **extra):
        slices[name] = dict(zip(("left", "top", "right", "bottom"), sl), width=w, height=h, **extra)

    def part(name, build, w, h, sl, hz, uy):
        names.append("kit/" + name)
        if sl:
            extra = {"horizontalOnly": True} if hz else {}
            if name == "slot-selected":
                extra["glowPad"] = parts.GLOW_PAD
            margins(name, sl, w, h, **extra)
        if wanted(name):
            a = render(build, w, h)
            if sl:
                a = rig.uniform(a, *sl, y=uy, k=3)
            if name == "slot-selected":
                a = previews.glow(a, (255, 190, 60), parts.GLOW_PAD)
            save("kit/" + name, a)

    for name, spec in parts.KIT.items():
        part(name, *spec)
    for rarity, rgb in colours.items():
        part("ring-" + rarity.lower(), parts.ring(rgb, pips[rarity]), 128, 128, parts.RING_SLICE, False, True)
    for name, build in parts.ICONS.items():
        names.append("icons/" + name)
        if wanted(name):
            save("icons/" + name, render(build, 256, 256))
    with open(os.path.join(root, "kit", "slices.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(slices, f, indent=1)
        f.write("\n")
    if all(os.path.exists(os.path.join(root, n + ".png")) for n in names):
        previews.all_previews(root, names, os.path.join(I.REPO, "assets", "previews", "ui-race"), race, theme)
        print("previews done")
    print("blender", bpy.app.version_string)


main()
