"""Orc slab sword v2 (eldoria-weapon-toy-orc-slab-v2), traced after the owner's RobelioR design sheets.

The sheets are private. The red "Ork" longsword of the rarity kit (wide barbed blade, red groove, massive gold guard
with a red diamond gem, red wrapped grip with gold collar, red diamond pommel) was looked at, straightened (rotated
upright) and traced BY EYE into the tables below; this module never reads it. Trace units are millimetres about the
grip origin (see _blade4.py). Y extents are those of the replaced v3 spec (-0.225 / +0.895 m).

Built symmetric and double-edged (the sheet sword is symmetric apart from the blade tone): bbox centred about the grip
axis. Silver half left, warm steel half right, the red groove just left of the axis, two hooked barbs on the left, one
small barb and a stepped ricasso lobe on the right, arrow-shaped stepped tip. Sheet proportions are kept (all
distances scaled 0.524 mm per straightened sheet pixel); the guard is 8 percent narrower than the sheet (width cap)
and the grip is shorter than the sheet because the Y extents are fixed. Thickness is estimated.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-slab-v2"
V_END, V_TIP = -225.0, 895.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy slab sword v2 (traced)", weapon_type="sword", race="orc",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-orc-slab-sword-v3", replaces_row="SwordOrcSlab",
    supersedes="eldoria-weapon-toy-orc-slab-v1",
    supersedes_note="candidate replacing row SwordOrcSlab; the local v1 candidate is superseded by this one",
    centre_z=True, two_handed=True,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; symmetric double-edged blade, bbox centred about the grip axis (guard width decides); two-handed",
    label="toy orc-slab v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# ================================================================ blade: (v, uL, uR, h); barbs are single-station spikes
STATIONS = [
    (120, -62, 66, 15), (200, -68, 80, 16), (232, -70, 108, 16), (263, -72, 120, 16), (285, -72, 106, 16),
    (305, -72, 82, 16), (318, -72, 80, 16), (321, -108, 80, 16), (356, -72, 78, 16),   # left barb 1
    (397, -72, 78, 16), (400, -72, 90, 16), (428, -72, 76, 16),                        # small right barb
    (444, -70, 74, 16), (447, -105, 74, 16), (482, -70, 74, 16),                        # left barb 2
    (560, -68, 76, 16), (660, -70, 80, 16), (672, -94, 89, 16), (689, -92, 89, 16), (702, -66, 72, 15)]
# columns across: left edge, left bevel, silver face, groove wall, groove floor, groove wall, steel face, bevel, right edge
COLS = [(0.0, .30), (0.10, .80), (0.28, 1.0), (0.40, .70), (0.48, .42), (0.57, .70), (0.70, 1.0), (0.90, .80), (1.0, .30)]
SILVER = [(0.0, "#4A4A62"), (0.3, "#8E8EAA"), (0.6, "#C8C8E0"), (0.85, "#E6E6F6"), (1.0, "#FAFAFF")]
STEEL = [(0.0, "#3A2E22"), (0.3, "#7A6248"), (0.6, "#A48A68"), (0.85, "#C4AA84"), (1.0, "#E0CCA6")]
GROOVE = [(0.0, "#6A0E0A"), (0.5, "#C4201A"), (1.0, "#F04A30")]
TONES = [0.30, 0.55, 0.80, 0.60, 0.0, 0.50, 0.62, 0.80, 0.50]


def paint(ci, f, v, u, si):
    g = 0.10 * (K.hn(ci, si, 2.0) - .5)
    if ci in (3, 4, 5):
        return ramp(GROOVE, K.clamp((0.55 if ci == 4 else 0.30 if ci == 3 else 0.42) + 0.25 * (v - 120) / 780 + g))
    tone = K.clamp(TONES[ci] + 0.10 * (v - 120) / 780 + g)
    return ramp(SILVER if ci < 3 else STEEL, tone)


# ================================================================ guard (gold, flared forked ends) and gem
GOLDW = [(0.0, "#5A2E08"), (0.25, "#9A5E18"), (0.5, "#D09A34"), (0.75, "#EEC25A"), (1.0, "#FFF0B0")]
# (u, v_top, v_bottom, thickness scale); u scaled 0.46 mm per sheet px, v 0.524
ARM_ROWS = [(46, 189, 95, 1.0), (92, 189, 108, 1.0), (138, 192, 114, 0.95), (166, 197, 116, 0.9), (189, 228, 82, 0.8),
            (207, 236, 74, 0.55)]
ARM_XS = (16, 24, 28, 24, 14)
ARM_TONES = (0.95, 0.80, 0.62, 0.42, 0.20)
GEM = [(0.0, "#4A0608"), (0.4, "#A81418"), (0.7, "#E83A28"), (1.0, "#FFB898")]

# ================================================================ grip (red wrap, gold collar), pommel (red diamond)
GRIP = [(40, 100, 2), (48, 92, 2), (48, 66, 2), (42, 62, 0), (42, 20, 0), (42, 14, 1), (42, 8, 0), (42, -50, 0),
        (42, -56, 1), (42, -62, 0), (42, -110, 0), (42, -116, 1), (42, -122, 0), (42, -150, 0), (40, -156, 0)]
WRAP = [(-1.0, "#C85A3A"), (-0.5, "#A83A26"), (0.0, "#8A2A1E"), (0.5, "#661810"), (1.0, "#420C0A")]
POMMEL = [(46, -150, .30), (64, -170, .78), (46, -196, .55), (1.5, V_END, .30)]
POMMEL_RAMP = [(0.0, "#4A0A08"), (0.35, "#9A2418"), (0.65, "#D44A2C"), (1.0, "#FFB090")]


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, paint, (3, V_TIP, rgb("#FFFFFF")), fixed=(-72, 78))
    with p.part("guard"):
        for sign in (-1, 1):
            K.arm(p, sign, ARM_ROWS, ARM_XS, ARM_TONES, GOLDW, f"arm{'LR'[sign > 0]}", shift=0.05 if sign < 0 else -0.03)
        cen = [[(u, 196 - 3 * abs(u) / 20), (u, 94)] for u in (-46, 0, 46)]
        K.slab(p, cen, [[26, 26]] * 3, lambda i, k: ramp(GOLDW, (0.78, 0.5)[k] + (0.08 if i == 0 else -0.04 * i)), "hub")
        K.pyramid(p, (0, 158), 58, 76, 27, 36, rgb("#C8861C"), ramp(GOLDW, 0.85), "gemframe")
        K.pyramid(p, (0, 158), 46, 63, 35, 44, rgb("#6A0A0C"), ramp(GEM, 0.85), "gem")
    with p.part("grip"):
        T.lathe(p, "grip", GRIP, lambda u, v, t, k: ramp(GOLDW, .55 + .3 * u) if t == 2 else mix(
            ramp(WRAP, u), rgb("#2A0808"), .75 if t and abs(u) < .6 else 0), groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL, lambda u, v, t, k: ramp(POMMEL_RAMP, K.clamp(t + .22 * u)), 1.0, smooth=False, sides=8)
