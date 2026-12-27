"""Dwarf toy shortsword v2 (eldoria-weapon-toy-dwarf-shortsword-v2), traced after the owner's RobelioR design sheet.

The sheet is private; the dwarf sword of the weapons-rarity-kit panel "Rassen-Designvarianten" was looked at and traced
BY EYE (see _dwarf_blade.py for the drawing as read and the shared builder). 1 trace unit = 1 mm; v = 0 at the grip
centre, pommel end v = -65, blade tip v = 747 (Y extents of the replaced v3 spec).
Deviations from the sheet, on purpose: the sheet sword is drawn diagonally and squat; the blade is stretched to the real
length of the v3 row, the guard is limited to 0.28 m, the runes are a painted pattern, not readable glyphs.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import traced_lib as T  # noqa: E402
import _dwarf_blade as D  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-shortsword-v2"
V_END, V_TIP = -65.0, 747.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Dwarf toy shortsword v2 (traced)", weapon_type="shortsword", race="dwarf",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-dwarf-shortsword-v3", replaces_row="SwordDwarfShort",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; bbox centred in X and Z; double-edged, symmetric in X and Z, one-handed",
    label="toy dwarf-shortsword v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

T0 = 607
P = dict(
    v_tip=V_TIP, tip_v0=T0, W=64, blade_v0=124, inlay_stop=16, rune_from=200, rune_step=14,
    rows=[124, 150, 176, 188, T0 - 16, T0 - 6],
    hw=[(124, 50), (176, 50), (188, 64), (T0 - 6, 64), (T0, 78)],
    guard_v=106, guard_u=140, guard_t=24, guard_h=28,
    grip_top=84, grip_bot=-24, grip_r=29, grip_step=13, sides=12,
    pommel=[(24, -22, (.55, .42, .14)), (34, -30, (.9, .62, .3)), (44, -40, (.98, .78, .5)), (45, -49, (1.0, .74, .46)),
            (38, -58, (.7, .46, .12)), (22, -65, (.5, .34, .08))],
    pommel_flat=0.92,
)


def build(p):
    D.build(p, P)
