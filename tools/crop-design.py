# Headless Blender batch: crop design-sheet pictures for the asset overview (tools/asset-pictures.mjs, buildDesign).
#   blender -b --factory-startup -P tools/crop-design.py -- jobs.json results.json
# jobs.json: [{"id","src","dst","sheetSize":[w,h],"crop":[x0,y0,x1,y1],"max":320}]  (crop in pixels, origin top-left)
# results.json: {"<id>": {"ok": true} | {"ok": false, "reason": "..."}}. Never raises for a single bad job.
import json
import os
import sys

import bpy
import numpy as np

jobs_file, out_file = sys.argv[sys.argv.index("--") + 1:][:2]
jobs = json.load(open(jobs_file, encoding="utf-8"))
results = {}

for j in jobs:
    try:
        img = bpy.data.images.load(j["src"])
        w, h = img.size
        if [w, h] != list(j["sheetSize"]):
            results[j["id"]] = {"ok": False, "reason": "Bildgroesse %dx%d, erwartet %dx%d" % (w, h, *j["sheetSize"])}
            continue
        x0, y0, x1, y1 = j["crop"]
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(h, w, 4)
        part = px[h - y1:h - y0, x0:x1, :]  # Blender rows start at the bottom
        cw, ch = x1 - x0, y1 - y0
        out = bpy.data.images.new("crop", cw, ch, alpha=False)
        out.pixels.foreach_set(np.ascontiguousarray(part).ravel())
        m = j.get("max", 320)
        if max(cw, ch) > m:
            s = m / max(cw, ch)
            out.scale(max(1, round(cw * s)), max(1, round(ch * s)))
        out.file_format = "JPEG"
        scene = bpy.context.scene
        scene.render.image_settings.file_format = "JPEG"
        scene.render.image_settings.quality = 80
        tmp = j["dst"] + ".part"  # write beside the target, then rename: a cache hit is never a half-written file
        out.save_render(tmp, scene=scene)
        os.replace(tmp, j["dst"])
        results[j["id"]] = {"ok": True}
    except Exception as err:  # noqa: BLE001 - report per job
        results[j["id"]] = {"ok": False, "reason": "Blender: %s" % str(err)[:160]}

json.dump(results, open(out_file, "w", encoding="utf-8"))
