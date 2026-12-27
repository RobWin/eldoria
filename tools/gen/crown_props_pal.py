"""Palette of the Crown props (env-crown-prop-*). Blender-embedded Python only.

Colours are taken from the owner's design sheet crops (warm toy wood, light blue-grey chunky stone, blue bedding, blue/white awning,
blue well roof). Importing this module registers every key at import time in crown_kit_geo.LIN and elf_kit_geo.CELL: crown_kit_geo's
CP.emit stops the build for a cell name that is missing from LIN, and cell_uv needs the key in EG.CELL. crown_kit_geo is imported read-only;
the keys are prefixed `cp ` so they never collide with the townhouse palette. The material stays "Crown | flat colour" (white, colour in Col).
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_geo as KG  # noqa: E402
import elf_kit_geo as EG  # noqa: E402

PROPS_PAL = {
    # warm toy wood
    "cp wood": "#C4762E", "cp wood light": "#DE9443", "cp wood dark": "#95541F", "cp wood deep": "#66391B",
    # light chunky grey stone with a faint blue-violet cast
    "cp stone": "#A0A0B8", "cp stone light": "#BDB9CC", "cp stone dark": "#6C7392",
    # bedding
    "cp blue": "#2E62DA", "cp blue dark": "#2349AD", "cp linen": "#F0EDF2", "cp linen dark": "#D2CFDA",
    # market awning
    "cp awning blue": "#3D6CDB", "cp awning white": "#F5F1F3",
    # well roof
    "cp roof": "#3254C8", "cp roof dark": "#1D3290",
    # iron hoops (blue-grey as on the sheet), gold, rope, water
    "cp iron": "#565E7C", "cp gold": "#F2B72E", "cp gold bright": "#FFD23A", "cp rope": "#B68E52", "cp water": "#1F3860",
    # fire
    "cp fire": "#FF8A1F", "cp fire yellow": "#FFD540", "cp fire red": "#E5481B", "cp coal": "#2A1B15", "cp hearth in": "#A04D1E",
}

for _k, _h in PROPS_PAL.items():
    KG.PAL.setdefault(_k, _h)
    KG.LIN[_k] = tuple(KG.s2l(c) for c in KG._rgb(_h))
    EG.CELL.setdefault(_k, len(EG.CELL))

FLAT_MATERIAL = KG.FLAT_MATERIAL
