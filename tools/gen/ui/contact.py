import os, sys, json
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..", "icons"))
sys.dont_write_bytecode = True
import numpy as np, icon_studio as I

SL = json.load(open(os.path.join(HERE, "slices.json")))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "..", "assets", "ui", "frames"))
def load(n): return I.load_rgba(os.path.join(OUT, n + ".png"))

def axis_map(comp, final, m0, m1):
    x = np.arange(final) + 0.5
    src = np.where(x < m0, x, np.where(x >= final - m1, x - final + comp, m0 + (x - m0) * (comp - m0 - m1) / max(final - m0 - m1, 1e-6))) - 0.5
    return np.clip(src, 0, comp - 1)

def slice9(a, name, FW, FH):
    s = SL[name + ".png"]; h, w = a.shape[:2]
    pm = a.copy(); pm[..., :3] *= pm[..., 3:4]
    for axis, comp, fin, m0, m1 in ((1, w, FW, s["left"], s["right"]), (0, h, FH, s["top"], s["bottom"])):
        src = axis_map(comp, fin, m0, m1)
        i0 = np.floor(src).astype(int); i1 = np.minimum(i0 + 1, comp - 1); f = (src - i0).astype(np.float32)
        shp = [1, 1, 1]; shp[axis] = fin; f = f.reshape(shp)
        pm = np.take(pm, i0, axis=axis) * (1 - f) + np.take(pm, i1, axis=axis) * f
    al = pm[..., 3:4]
    return np.concatenate([np.where(al > 1e-5, pm[..., :3] / np.maximum(al, 1e-5), 0), al], -1)

def put(cv, a, x, y):
    h, w = a.shape[:2]
    al = a[..., 3:4]
    cv[y:y + h, x:x + w, :3] = a[..., :3] * al + cv[y:y + h, x:x + w, :3] * (1 - al)

W, H = 1900, 1560
cv = np.zeros((H, W, 4), np.float32); cv[..., :3] = (0.10, 0.11, 0.13); cv[..., 3] = 1
# parchment-ish and grey bands behind some assets to judge transparency
cv[1080:1560, :, :3] = (0.20, 0.21, 0.23)
win = load("window"); par = load("parchment"); pan = load("panel"); btn = load("button")
slot = load("slot"); tab = load("tab"); ban = load("banner"); div = load("divider")
put(cv, win, 20, 20); put(cv, par, 820, 20); put(cv, pan, 1360, 20)
put(cv, btn, 1360, 300); put(cv, slot, 1360, 450); put(cv, I.resize(slot, 52), 1520, 450)
put(cv, tab, 1360, 600)
put(cv, ban, 20, 820); put(cv, div, 20, 1000)
put(cv, slice9(win, "window", 280, 280), 20, 1100)
put(cv, slice9(win, "window", 480, 340), 330, 1100)
put(cv, slice9(win, "window", 760, 300), 830, 1100)
put(cv, slice9(btn, "button", 220, 70), 1620, 1100)
put(cv, slice9(pan, "panel", 260, 120), 1620, 1200)
put(cv, slice9(par, "parchment", 240, 180), 1620, 1340)
put(cv, slice9(ban, "banner", 600, 160), 830, 1000 - 160 + 0) if False else None
I.save_rgba(cv, os.path.join(os.environ.get("EL_UI_CONTACT_DIR", __import__("tempfile").gettempdir()), "contact.png"))
