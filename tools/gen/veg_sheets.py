"""Write the vegetation trim sheets: blender --background --factory-startup --python tools/gen/veg_sheets.py -- [base|ash|frost|lumen ...]"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import veg_trim as T  # noqa: E402

argv = [a for a in (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]) if a in T.SHEET_KEYS]
for key in argv or T.SHEET_KEYS:
    T.use(key)
    for k, p in T.write_sheet().items():
        print("WROTE", p)
