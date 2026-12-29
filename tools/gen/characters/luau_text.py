"""Luau literal of generated manifests, plain Python (export_bandit_kit.py and the exporters after it, export_race_kit_manifest.py)."""
import json

COLUMN_WIDTH = 110  # stylua.toml: the manifest is written as stylua formats it


def lua(v, indent=0, used=0):
    """Luau literal as stylua leaves it: tables of tables expanded, plain lists on one line while they fit.
    used: characters already on the line behind the indentation (key and trailing comma)."""
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, (int, float)):
        return repr(round(v, 4) + 0)
    if not v:
        return "{}"
    pad = "\t" * (indent + 1)
    if isinstance(v, (list, tuple)):
        if all(isinstance(x, (str, int, float)) for x in v):
            line = "{ " + ", ".join(lua(x) for x in v) + " }"
            if indent * 4 + used + len(line) <= COLUMN_WIDTH:
                return line
        items = [f"{pad}{lua(x, indent + 1, 1)}," for x in v]
    else:
        items = []
        for k, x in v.items():
            key = k if k.isidentifier() else f"[{json.dumps(k)}]"
            items.append(f"{pad}{key} = {lua(x, indent + 1, len(key) + 4)},")
    return "\n".join(["{", *items, "\t" * indent + "}"])
