"""Standalone tileable bark SurfaceAppearance sets (albedo/normal/roughness, 240 px core tiled to 480x480 RGB, no alpha).

    blender --background --factory-startup --python tools/gen/veg_bark.py   (or py -I; numpy only)

Same procedural cells as the trim sheets (smoothed), one set per realm look:
  bark-oak (Greenvale oak), bark-birch, bark-pine (conifer plates), bark-orc (ashlands, dark charcoal, no embers
  so it stays a plain material), bark-elven (pale silver with moss).  Written to assets/textures/envveg-bark/."""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import veg_trim as T  # noqa: E402
import veg_trim_realm as R  # noqa: E402
from gv_trim import write_png, _clip, _pad  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / "assets" / "textures" / "envveg-bark"
SETS = {"bark-oak": ("base", "bark oak", 1000), "bark-birch": ("base", "bark birch", 1037), "bark-pine": ("base", "bark conifer", 1074),
        "bark-orc": ("ash", "bark oak", 1000), "bark-elven": ("lumen", "bark oak", 1000)}


def one(key, name, seed):
    T.use(key)
    a, h = T._cell(name, seed)
    h = _clip(h)
    lum = a.mean(-1)
    r = _clip(T.ROUGH[name] - 0.08 + 0.18 * (0.5 - h) + 0.1 * (0.5 - lum))
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    s = T.STRENGTH[name] * 9.0                      # gentler relief than the sheet: smooth bark
    nv = np.stack([-gx * s, gy * s, np.ones_like(h)], -1)
    nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
    tile = lambda x: np.tile(x, (2, 2, 1)) if x.ndim == 3 else np.tile(x, (2, 2))
    return (tile(a) * 255 + 0.5).astype(np.uint8), (tile(nv * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8), (tile(r) * 255 + 0.5).astype(np.uint8)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for sid, (key, name, seed) in SETS.items():
        al, no, ro = one(key, name, seed)
        for k, arr in (("albedo", al), ("normal", no), ("roughness", ro)):
            write_png(OUT / f"env-veg-{sid}-{k}.png", arr)
        print("WROTE", sid)
