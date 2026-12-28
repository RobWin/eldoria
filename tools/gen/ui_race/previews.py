"""Mock-ups composed from the finished PNGs, laid out in Roblox UI units, with the SliceScale rule of
UiFrameImages.luau (MAX_SCALE 0.5, FILL 0.4, horizontalOnly follows the height). Text is Blender text
(bundled Inter, emboldened). The rule and compositing are re-implemented here; nothing runs in Roblox."""
import json
import os

import bpy
import numpy as np

import icon_studio as I
import parts
import rig

ICONS = os.path.join(I.REPO, "assets", "ui", "item-icons")
MAX_SCALE, MIN_SCALE, FILL = 0.5, 0.05, 0.4
CREAM, GOLD, MUTED = "#fbf0d4", "#ffd36a", "#b9bdd0"


def resize(a, w, h):
    """Area filter when shrinking, linear when enlarging; premultiplied."""
    def weights(src, dst):
        if dst >= src:
            pos = np.clip((np.arange(dst) + 0.5) * src / dst - 0.5, 0, src - 1)
            i = np.floor(pos).astype(int)
            f = pos - i
            m = np.zeros((dst, src), np.float32)
            m[np.arange(dst), i] += 1 - f
            m[np.arange(dst), np.minimum(i + 1, src - 1)] += f
            return m
        edges = np.linspace(0, src, dst + 1)
        left = np.arange(src)
        ov = np.clip(np.minimum(edges[1:, None], left + 1) - np.maximum(edges[:-1, None], left), 0, None)
        return (ov / ov.sum(1, keepdims=True)).astype(np.float32)

    pm = a.copy()
    pm[..., :3] *= pm[..., 3:4]
    out = np.tensordot(weights(a.shape[0], h), pm, axes=(1, 0))
    out = np.tensordot(weights(a.shape[1], w), out, axes=(1, 1)).transpose(1, 0, 2)
    al = out[..., 3:4]
    rgb = np.where(al > 1e-5, out[..., :3] / np.maximum(al, 1e-5), 0)
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(al, 0, 1)], -1).astype(np.float32)


def put(canvas, a, x, y, alpha=1.0):
    h, w = a.shape[:2]
    x0, y0 = max(0, x), max(0, y)
    x1, y1 = min(canvas.shape[1], x + w), min(canvas.shape[0], y + h)
    if x1 <= x0 or y1 <= y0:
        return
    src = a[y0 - y:y1 - y, x0 - x:x1 - x]
    al = src[..., 3:4] * alpha
    canvas[y0:y1, x0:x1, :3] = src[..., :3] * al + canvas[y0:y1, x0:x1, :3] * (1 - al)


def blur(a, r):
    """Three box passes per axis (close to a gaussian)."""
    r = max(1, int(r))
    for axis in (0, 1):
        for _ in range(3):
            pad = [(r + 1, r) if i == axis else (0, 0) for i in range(a.ndim)]
            c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis, dtype=np.float64)
            n = a.shape[axis]
            hi = np.take(c, range(2 * r + 1, 2 * r + 1 + n), axis=axis)
            a = ((hi - np.take(c, range(0, n), axis=axis)) / (2 * r + 1)).astype(np.float32)
    return a


def glow(a, rgb, pad):
    """Soft halo around and just inside the opaque rim (slot-selected)."""
    al = a[..., 3]
    halo = np.clip(blur(al, pad * 0.45) * 1.5, 0, 1) * (1 - al)
    out = a.copy()
    total = al + halo * 0.9
    col = np.array(rgb, np.float32) / 255
    out[..., :3] = (a[..., :3] * al[..., None] + col * (halo * 0.9)[..., None]) / np.maximum(total, 1e-5)[..., None]
    out[..., 3] = np.clip(total, 0, 1)
    inner = np.zeros_like(al)
    inner[pad + 10:-pad - 10, pad + 10:-pad - 10] = 1
    k = np.clip(inner - blur(inner, 9), 0, 1)[..., None] * 1.1 * inner[..., None]
    out[..., :3] = out[..., :3] * (1 - k) + col * k
    return out


class Screen:
    """A canvas addressed in UI units (y down), rendered at `dpr` pixels per unit."""

    def __init__(self, root, theme, w, h, dpr):
        self.root, self.theme, self.d = root, theme, dpr
        self.c = backdrop(round(w * dpr), round(h * dpr))
        with open(os.path.join(root, "kit", "slices.json"), encoding="utf-8") as f:
            self.slices = json.load(f)
        self.cache = {}

    def px(self, v):
        return round(v * self.d)

    def img(self, path):
        if path not in self.cache:
            full = path if os.path.isabs(path) else os.path.join(self.root, path + ".png")
            self.cache[path] = I.load_rgba(full)
        return self.cache[path]

    def put(self, a, x, y, alpha=1.0):
        put(self.c, a, self.px(x), self.px(y), alpha)

    def fixed(self, path, x, y, w, h=None, alpha=1.0):
        h = w if h is None else h
        self.put(resize(self.img(path), self.px(w), self.px(h)), x, y, alpha)

    def item(self, name, x, y, w, h):
        s = min(w, h)
        self.fixed(os.path.join(ICONS, name + ".png"), x + (w - s) / 2, y + (h - s) / 2, s)

    def scale(self, name, w, h):
        s = self.slices[name]
        hz, vt = s["left"] + s["right"], s["top"] + s["bottom"]
        if s.get("horizontalOnly"):
            v = min(h / s["height"], 0.8 * w / hz)
        else:
            v = min(MAX_SCALE, FILL * w / hz, FILL * h / vt)
        return max(v, MIN_SCALE)

    def nine(self, name, x, y, w, h):
        s = self.slices[name]
        k = self.scale(name, w, h)
        if "glowPad" in s:  # drawn larger than the slot so that the rim sits on its edge
            k = self.scale("slot", w, h)
            g = s["glowPad"] * k
            x, y, w, h = x - g, y - g, w + 2 * g, h + 2 * g
        a = self.img("kit/" + name)
        H, W = a.shape[:2]
        pw, ph = self.px(w), self.px(h)

        def axis(first, last, size, dst):
            a0, b0 = first, size - last
            if b0 - a0 < 2:
                a0, b0 = size // 2 - 1, size // 2 + 1
            d0, d1 = round(a0 * k * self.d), round((size - b0) * k * self.d)
            return [(0, a0, 0, d0), (a0, b0, d0, dst - d1), (b0, size, dst - d1, dst)]

        out = np.zeros((ph, pw, 4), np.float32)
        for sy0, sy1, dy0, dy1 in axis(s["top"], s["bottom"], H, ph):
            for sx0, sx1, dx0, dx1 in axis(s["left"], s["right"], W, pw):
                if dy1 > dy0 and dx1 > dx0:
                    out[dy0:dy1, dx0:dx1] = resize(a[sy0:sy1, sx0:sx1], dx1 - dx0, dy1 - dy0)
        self.put(out, x, y)

    def text(self, s, x, y, size, col=CREAM, align="c", bold=0.022):
        """y: vertical middle of the capitals. align: c, l or r."""
        a = text_image(s, max(8, round(size * self.d)), col, bold)
        h, w = a.shape[:2]
        left = self.px(x) - {"c": w // 2, "l": round(h * 0.2), "r": w - round(h * 0.2)}[align]
        top = self.px(y) - h // 2
        shadow = a.copy()
        shadow[..., :3] = 0
        put(self.c, shadow, left, top + max(1, self.px(size * 0.07)), 0.55)
        put(self.c, a, left, top)

    def save(self, path):
        I.save_rgba(self.c, path)


_texts = {}


def text_image(s, size, col, bold):
    key = (s, size, col, bold)
    if key not in _texts:
        font_path = os.path.join(bpy.utils.resource_path("LOCAL"), "datafiles", "fonts", "Inter.woff2")

        def make(x, y):
            cu = bpy.data.curves.new("t", "FONT")
            cu.body, cu.size = s, size
            cu.font = bpy.data.fonts.load(font_path, check_existing=True)
            cu.align_x, cu.align_y = "CENTER", "BOTTOM_BASELINE"
            o = bpy.data.objects.new("t", cu)
            bpy.context.scene.collection.objects.link(o)
            o.location = (x, y, 0)
            cu.materials.append(parts.flat(col))
            return o

        probe = make(0, 0)
        bpy.context.view_layer.update()
        h = int(size * 1.4) // 2 * 2
        w = (int(probe.dimensions.x + size * 0.6) // 2 + 1) * 2
        bpy.data.objects.remove(probe)
        a = rig.render(w, h, lambda w, h: make(w / 2, h / 2 - size * 0.36))
        # embolden by stacking shifted copies (a curve offset eats the crossbar of "A")
        d = max(1, round(size * bold))
        out = a.copy()
        for dx, dy in ((d, 0), (0, 1), (d, 1)):
            b = np.roll(a, (dy, dx), (0, 1))
            out = np.where((b[..., 3] > out[..., 3])[..., None], b, out)
        _texts[key] = out
    return _texts[key]


def backdrop(w, h):
    """Blurred placeholder town square: sky, foliage, walls, paving."""
    rng = np.random.default_rng(3)
    a = np.zeros((h, w, 3), np.float32)
    t = np.linspace(0, 1, h)[:, None, None]
    horizon = 0.66
    sky = np.array((0.36, 0.55, 0.85)) * (1 - t) + np.array((0.78, 0.76, 0.78)) * t
    ground = np.array((0.50, 0.44, 0.45)) * (1 - t) + np.array((0.30, 0.26, 0.30)) * t
    a[:] = np.where(t < horizon, sky, ground)
    yy, xx = np.mgrid[0:h, 0:w]

    def blob(cx, cy, r, col):
        a[(xx - cx * w) ** 2 + (yy - cy * h) ** 2 < (r * h) ** 2] = col

    for x0, x1, y0 in ((0.40, 0.55, 0.26), (0.66, 0.73, 0.14), (0.76, 0.92, 0.3), (0.12, 0.2, 0.34)):
        a[int(y0 * h):int(horizon * h), int(x0 * w):int(x1 * w)] = (0.66, 0.62, 0.62)
        a[int((y0 - 0.07) * h):int(y0 * h), int(x0 * w):int(x1 * w)] = (0.22, 0.29, 0.55)
    for _ in range(110):
        side = rng.random()
        x = side * 0.34 if side < 0.5 else 1 - (1 - side) * 0.34
        blob(x, rng.uniform(0, 0.62), rng.uniform(0.03, 0.09), (rng.uniform(0.12, 0.3), rng.uniform(0.3, 0.46), 0.18))
    for _ in range(160):
        blob(rng.random(), rng.uniform(horizon + 0.03, 1), rng.uniform(0.02, 0.05),
             np.array((0.52, 0.46, 0.47)) * rng.uniform(0.6, 1.15))
    for x in (0.06, 0.9):
        a[int(0.22 * h):int(0.52 * h), int(x * w):int((x + 0.045) * w)] = (0.14, 0.24, 0.62)
        blob(x + 0.022, 0.33, 0.025, (0.95, 0.72, 0.2))
    a = blur(a, h * 0.006)
    out = np.ones((h, w, 4), np.float32)
    out[..., :3] = a * 0.82
    return out


def top_bar(s):
    """Roblox's own buttons (placeholder), to show that nothing is under them."""
    yy, xx = np.mgrid[0:s.px(44), 0:s.px(150)].astype(np.float32) / s.d
    a = np.zeros(yy.shape + (4,), np.float32)
    for x0, x1 in ((12, 46), (54, 126)):
        cx = np.clip(xx, x0 + 17, x1 - 17)
        a[(xx - cx) ** 2 + (yy - 27) ** 2 < 17 ** 2] = (0.04, 0.04, 0.05, 0.8)
    for x, y, w, h in ((24, 22, 10, 10), (66, 21, 16, 2), (66, 26, 16, 2), (66, 31, 16, 2), (99, 20, 16, 12)):
        a[s.px(y):s.px(y + h), s.px(x):s.px(x + w)] = (0.95, 0.95, 0.95, 1)
    s.put(a, 0, 0)


def character(s, x, y, w):
    h = w * 540 / 400
    a = rig.render(400, 540, lambda w, h: parts.figure(s.theme, w, h))
    s.put(resize(a, s.px(w), s.px(h)), x, y)


EQUIPPED = ["IronHelm", "LeatherJerkin", "LeatherGloves", "PaddedTrousers", "TravelBoots", "SwordHumanArming",
            "WoodenShield", "Shortbow", "WardAmulet", "CopperRing", None]
# column, row, width, height, icon, rarity
ITEMS = [(0, 0, 2, 2, "SwordHumanBastard", "legendary"), (2, 0, 2, 2, "AxeHumanHatchet", "legendary"),
         (4, 0, 2, 3, "Shortbow", "rare"), (6, 0, 2, 2, "WoodenShield", "common"),
         (8, 0, 1, 1, "HealingSalve", "common"), (9, 0, 1, 1, "MoonSalve", "uncommon"), (8, 1, 2, 1, "Bread", "common"),
         (6, 2, 2, 2, "WolfPelt", "epic"), (8, 2, 2, 2, "LeatherJerkin", "rare"), (0, 2, 1, 1, "Moonpetal", "epic"),
         (1, 2, 1, 1, "Glowcap", "common"), (2, 2, 2, 1, "IronOre", "common"), (0, 3, 2, 2, "IronHelm", "uncommon"),
         (2, 3, 1, 1, "BanditCoin", "common"), (3, 3, 1, 3, "IronSword", "rare")]


def inventory(s, ox, oy, cell, figure_w):
    """Window of (figure_w + 48 + 10*cell + 160 + 52) units; (ox, oy) is its top left."""
    eq = max(44, cell)
    gw, gh = 10 * cell, 6 * cell
    detail = 160 if cell < 44 else 210
    W = 14 + figure_w + 8 + eq + 20 + gw + 14 + detail + 14
    H = gh + 62
    s.nine("window", ox, oy, W, H)
    tw = 170
    for i, (name, ic) in enumerate((("Rucksack", "backpack"), ("Truhe", "lock"))):
        x = ox + W / 2 - tw - 3 + i * (tw + 6)
        s.nine("tab-active" if i == 0 else "tab", x, oy - 20, tw, 44)
        s.fixed("icons/" + ic, x + 30, oy - 14, 32)
        s.text(name, x + 68, oy + 2, 20, align="l")
    s.fixed("kit/close", ox + W - 30, oy - 16, 44)
    top = oy + 46
    x = ox + 14
    character(s, x, top + (gh - figure_w * 1.35) / 2, figure_w)
    x += figure_w + 8
    view = gh
    for i, name in enumerate(EQUIPPED):
        y = top + i * (eq + 4)
        if y >= top + view:
            break
        layer = s.c.copy()
        s.nine("slot", x, y, eq, eq)
        if name:
            s.item(name, x + 5, y + 5, eq - 10, eq - 10)
        cut = s.px(top + view)
        s.c[cut:] = layer[cut:]  # clipped by the scrolling frame
    for y0, h, col in ((top, view, (0.1, 0.11, 0.17)), (top, view * 0.5, (0.72, 0.56, 0.32))):
        a = np.ones((s.px(h), s.px(4), 4), np.float32)
        a[..., :3] = col
        s.put(a, x + eq + 4, y0)
    gx = x + eq + 20
    for c, r in [(c, r) for c in range(10) for r in range(6)]:
        s.nine("slot", gx + c * cell, top + r * cell, cell, cell)
    for c, r, w, h, name, rarity in ITEMS:
        px, py, pw, ph = gx + c * cell, top + r * cell, w * cell, h * cell
        sel = name == "SwordHumanBastard"
        s.nine("slot-selected" if sel else "slot", px, py, pw, ph)
        s.item(name, px + 3, py + 3, pw - 6, ph - 6)
        if not sel:
            s.nine("ring-" + rarity, px, py, pw, ph)
    dx = gx + gw + 14
    s.nine("panel", dx, top, detail, gh)
    big = min(96, gh - 122)
    s.item("SwordHumanBastard", dx + (detail - big) / 2, top + 10, big, big)
    s.text("Bastardschwert", dx + detail / 2, top + big + 24, 18)
    s.text("Legendär", dx + detail / 2, top + big + 46, 13, "#ffab4d")
    s.nine("divider", dx + 14, top + big + 56, detail - 28, 8)
    s.nine("button-primary", dx + 12, top + gh - 56, detail - 24, 46)
    s.text("Ausrüsten", dx + detail / 2, top + gh - 33, 19)


def menu(s, ox):
    """The phone menu, ox: extra left offset for wider screens."""
    character(s, ox + 56, 92, 185)
    for i, (name, ic) in enumerate((("Rucksack", "backpack"), ("Aufträge", "scroll"), ("Einstellungen", "gear"))):
        y = 108 + i * 68
        s.nine("button-menu-highlighted" if i == 1 else "button", ox + 248, y, 196, 56)
        s.fixed("icons/" + ic, ox + 257, y + 6, 44)
        s.text(name, ox + 306, y + 28, 20 if len(name) < 10 else 18, align="l")
    x, w = ox + 458, 340
    s.nine("window", x, 62, w, 300)
    s.nine("header", x - 4, 42, w + 8, 48)
    s.fixed("kit/pennant", x + 28, 36, 48, 72)
    s.text("Aufträge", x + 90, 66, 25, align="l")
    for i, (title, sub) in enumerate((("Der Überfall", "Hol die Beute am Wagen"), ("Der Laternenhüter", None))):
        y = 116 + i * 72
        s.nine("quest-card-active" if i == 0 else "quest-card", x + 14, y, w - 28, 64)
        s.text(title, x + 36, y + (24 if sub else 32), 17, align="l")
        if sub:
            s.text(sub, x + 36, y + 45, 11.5, align="l", bold=0.008)
        s.item("WoodenShield" if i else "IronOre", x + w - 74, y + 8, 52, 48)
    s.nine("focus", x + 17, 276, w - 34, 64)
    s.nine("button-primary", x + 22, 281, w - 44, 54)
    s.fixed("icons/play", x + 56, 293, 30)
    s.text("Weiterspielen", x + 106, 308, 24, align="l")


def contact(root, names, out):
    cell, cols = 220, 6
    c = np.ones((((len(names) + cols - 1) // cols) * cell, cols * cell, 4), np.float32)
    c[..., :3] = 0.35
    for i, key in enumerate(names):
        a = I.load_rgba(os.path.join(root, key + ".png"))
        k = min(1.0, (cell - 16) / a.shape[1], (cell - 16) / a.shape[0])
        w, h = max(1, round(a.shape[1] * k)), max(1, round(a.shape[0] * k))
        put(c, resize(a, w, h), (i % cols) * cell + (cell - w) // 2, (i // cols) * cell + (cell - h) // 2)
    I.save_rgba(c, out)


def all_previews(root, names, out_dir, race, theme):
    os.makedirs(out_dir, exist_ok=True)

    def path(kind):
        return os.path.join(out_dir, "%s-%s.png" % (race, kind))

    contact(root, names, path("contact"))
    s = Screen(root, theme, 852, 393, 1849 / 852)
    top_bar(s)
    inventory(s, 52, 76, 36, 92)
    s.save(path("phone-inventory"))
    s = Screen(root, theme, 852, 393, 1849 / 852)
    top_bar(s)
    menu(s, 0)
    s.save(path("phone-menu"))
    s = Screen(root, theme, 1280, 720, 1.5)
    top_bar(s)
    inventory(s, 122, 165, 52, 200)
    s.save(path("desktop-inventory"))
