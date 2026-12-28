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
    "cp awning blue": "#3D6CDB", "cp awning white": "#F5F1F3", "cp awning red": "#E8483A",
    # well roof
    "cp roof": "#3254C8", "cp roof dark": "#1D3290",
    # iron hoops (blue-grey as on the sheet), gold, rope, water
    "cp iron": "#565E7C", "cp gold": "#F2B72E", "cp gold bright": "#FFD23A", "cp rope": "#B68E52", "cp water": "#1F3860",
    # fire
    "cp fire": "#FF8A1F", "cp fire yellow": "#FFD540", "cp fire red": "#E5481B", "cp coal": "#2A1B15", "cp hearth in": "#A04D1E",
    # embers in the lower alcove of the oven (dark back to hot core)
    "cp ember back": "#2B110B", "cp ember deep": "#6E1D0C", "cp ember red": "#B8330F", "cp ember": "#EE6A1A", "cp ember hot": "#FF9A2C",
    # handcart wheels, lantern metal (warm grey-brown), crate panels, sack cloth and grain, fruit
    "cp wheel": "#A8622C", "cp tyre": "#6B5148", "cp lamp": "#84614F", "cp lamp light": "#A38C94", "cp lamp warm": "#8A5030",
    "cp crate": "#D07A38", "cp crate light": "#E48F4B", "cp crate in": "#A0592B", "cp sack": "#F6BC80", "cp grain": "#D9962F",
    "cp fruit red": "#EC4327", "cp fruit orange": "#F8782B", "cp fruit yellow": "#FBC22C", "cp fruit lime": "#D8D22E",
    # shelf goods and books (colours of the sheet drawings)
    "cp glass green": "#5FC4A0", "cp glass yellow": "#E3B53A", "cp glass blue": "#5B6D9C", "cp glass lime": "#8CCB84", "cp bowl": "#D9792F",
    "cp book purple": "#A5428F", "cp book green": "#86B83E", "cp book teal": "#2E9C8E", "cp book red": "#B8472F", "cp book blue": "#4C72B8",
    "cp book yellow": "#E8B93B", "cp book brown": "#6E4731", "cp book orange": "#D96B2B", "cp book navy": "#3D4C88",
    # village signs, notice board and hay bales (sheet row "Stadt-Dekoration & Kleinteile"): bright yellow straw with a darker groove tone, cream notes, dark sign board, beer and foam
    "cp straw": "#FFC622", "cp straw light": "#FFDA3C", "cp straw dark": "#DB9416",
    "cp paper": "#FFEFD2", "cp paper dark": "#F5DDB4", "cp sign board": "#5B4538", "cp foam": "#FFF0D8", "cp beer": "#EF9020", "cp beer dark": "#D1701A",
    # market table cloth, rope coil, banner
    "cp cloth": "#FFEFE4", "cp rope light": "#FFC066", "cp banner blue": "#1F45A8", "cp banner sleeve": "#8F98CC",
}

for _k, _h in PROPS_PAL.items():
    KG.PAL.setdefault(_k, _h)
    KG.LIN[_k] = tuple(KG.s2l(c) for c in KG._rgb(_h))
    EG.CELL.setdefault(_k, len(EG.CELL))

KG.GLOW_HEX.setdefault("lantern", "#FFAE2B")        # Neon glass of the street lantern (more orange than "amber")

FLAT_MATERIAL = KG.FLAT_MATERIAL
