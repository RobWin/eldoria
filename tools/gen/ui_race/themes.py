"""Theme table per race. Only humans ("Crownguard") are filled; add a row to reuse every part.
"ui" holds the flat panel colours, "toy" those of the lit crest, icons and placeholder figure."""

THEMES = {
    "human": {
        "ui": {
            # bevels: (lit top, side, shaded bottom)
            "outline": "#0c0e18",
            "gold": ("#ffdc7a", "#d9a03a", "#9a6820"),
            "bronze": ("#c9a56a", "#8f6d45", "#5e4630"),
            "steel": ("#7b86a8", "#55607f", "#3a425c"),
            "window": "#23273a",
            "panel": "#1d2133",
            "slot": "#2a3048",
            "button": "#171d33",
            "tab": "#222638",
            "active": ("#2c49ae", "#1b2f7c"),       # fill: top, bottom
            "primary": ("#f0a227", "#b96a10"),
            "highlight": ("#8a4a12", "#4c2608"),
            "cloth": "#1f43a6",
        },
        "toy": {
            "crest_gold": "#f2bd3c",
            "crest_dark": "#3a2408",
            "leather": "#8a4a22",
            "leather_dark": "#5b2d14",
            "wood": "#96571f",
            "wood_dark": "#4f2a10",
            "bright_gold": "#f0b73a",
            "gold": "#eeb23a",
            "steel": "#d7dbe6",
            "lock_dark": "#4a2c06",
            "paper": "#efd9a4",
            "paper_edge": "#c8a564",
            "seal": "#a5561c",
            "seal_dark": "#3a1c06",
            "cream": "#fff0cf",
            "skin": "#f0b98a",
            "hair": "#6b3a1c",
            "armour": "#9aa1ad",
            "tunic": "#1f43b0",
            "boot": "#5a2f18",
            "figure_dark": "#22160f",
        },
    },
    # "elf": ..., "dwarf": ..., "orc": ...  (same keys)
}
