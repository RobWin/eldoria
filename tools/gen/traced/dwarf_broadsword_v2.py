"""Dwarf toy broadsword v2 (eldoria-weapon-toy-dwarf-broadsword-v2), traced after the owner's RobelioR design sheet.

Same drawing as the dwarf shortsword v2 (the sheet shows one dwarf sword, see _dwarf_blade.py), on the longer and
broader v3 broadsword proportions: leaf-swelling blade, heavier guard, longer grip and a larger pommel. 1 trace unit =
1 mm; v = 0 at the grip centre, pommel end v = -100, blade tip v = 824 (Y extents of the replaced v3 spec).
Deviations from the sheet, on purpose: the sheet has no broadsword; this is the same sword scaled up and made broader
(swelling outline, larger guard 0.33 m wide and pommel); the runes are six angular glyphs built as closed prisms on a dark inlay channel (invented shapes, not readable lettering).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import traced_lib as T  # noqa: E402
import _dwarf_blade as D  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-broadsword-v2"
V_END, V_TIP = -100.0, 824.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Dwarf toy broadsword v2 (traced)", weapon_type="broadsword", race="dwarf",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-dwarf-broadsword-v3", replaces_row="SwordDwarfBroad",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; bbox centred in X and Z; double-edged, symmetric in X and Z, one-handed",
    label="toy dwarf-broadsword v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

T0 = 694
P = dict(
    v_tip=V_TIP, tip_v0=T0, W=76, blade_v0=134, inlay_stop=18, rune_from=230, rune_step=16,
    rows=[134, 165, 196, 208, 330, 500, T0 - 18, T0 - 6],
    hw=[(134, 58), (196, 58), (208, 76), (420, 84), (T0 - 6, 80), (T0, 96)],
    guard_v=114, guard_u=165, guard_t=26, guard_h=30,
    grip_top=92, grip_bot=-52, grip_r=30, grip_step=14, sides=12,
    pommel=[(26, -50, (.55, .42, .14)), (38, -60, (.9, .62, .3)), (50, -72, (.98, .78, .5)), (52, -84, (1.0, .74, .46)),
            (44, -93, (.7, .46, .12)), (26, -100, (.5, .34, .08))],
    pommel_flat=0.92,
)


def build(p):
    D.build(p, P)
