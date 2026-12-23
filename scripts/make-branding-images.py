"""Make the RobelioR icon (512x512) and thumbnail (1920x1080) from the square key art.

Run headless with the pinned Blender (bundled Python and numpy):
  mise exec -- blender --background --python scripts/make-branding-images.py

The thumbnail keeps the whole square key art centred and fills the sides with a darkened,
blurred copy of it (nothing is cropped, so the title and all four heroes stay visible).
"""

import os

import bpy
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "branding", "robelior-key-art-source.webp")
OUT = os.path.join(ROOT, "assets", "branding")


def load(path):
    image = bpy.data.images.load(path)
    image.colorspace_settings.name = "sRGB"
    return image


def pixels(image):
    w, h = image.size
    return np.array(image.pixels[:], dtype=np.float32).reshape(h, w, 4)


def resized(image, w, h):
    copy = image.copy()
    copy.scale(w, h)
    return pixels(copy)


def save(arr, name):
    h, w, _ = arr.shape
    image = bpy.data.images.new(name, w, h, alpha=False)
    image.colorspace_settings.name = "sRGB"
    image.pixels.foreach_set(arr.reshape(-1))
    image.filepath_raw = os.path.join(OUT, name)
    image.file_format = "PNG"
    image.save()
    print("wrote", image.filepath_raw, w, h)


src = load(SRC)

# Icon: the key art itself, square.
save(resized(src, 512, 512), "robelior-icon-512.png")

# Thumbnail: blurred, darkened cover background plus the whole art centred.
W, H = 1920, 1080
def upscale(arr, w, h):
    """Bilinear resize with numpy only (separable np.interp)."""
    sh, sw, _ = arr.shape
    xs = np.linspace(0, sw - 1, w)
    ys = np.linspace(0, sh - 1, h)
    rows = np.empty((sh, w, 4), dtype=np.float32)
    for y in range(sh):
        for c in range(4):
            rows[y, :, c] = np.interp(xs, np.arange(sw), arr[y, :, c])
    out = np.empty((h, w, 4), dtype=np.float32)
    for x in range(w):
        for c in range(4):
            out[:, x, c] = np.interp(ys, np.arange(sh), rows[:, x, c])
    return out


small = resized(src, 24, 24)
for _ in range(3):  # soften further
    small = (small + np.roll(small, 1, 0) + np.roll(small, -1, 0)) / 3
    small = (small + np.roll(small, 1, 1) + np.roll(small, -1, 1)) / 3
background = upscale(small, W, H)  # stretched to 16:9: only colour and light remain
canvas = background * 0.6
canvas[:, :, 3] = 1.0
art = resized(src, H, H)
left = (W - H) // 2
canvas[:, left : left + H, :] = art
canvas[:, :, 3] = 1.0
save(canvas, "robelior-thumbnail-1920x1080.png")
