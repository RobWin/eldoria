"""Assembled previews of the dwarf house kit (images only, nothing is saved to the kit): assets/previews/dwarf-house-kit/ (not in Git).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/dwarf_house_preview.py -- [shot ...] [--draft]

Hall frame: X = hall d - 178, Y = hall x - 75 (the wall plane is Y = 0, the nave is -Y), Z = height. Every stone surface is a kit model; the floor, the end wall,
the rock above z 57, the dark door void and all lights are STAND-INS for the preview (the game has its own lighting).
"""
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402

OUT = IM.REPO / "assets/previews/dwarf-house-kit"
ARGV = [a for a in sys.argv[sys.argv.index("--") + 1:] if not a.startswith("--")] if "--" in sys.argv else []
DRAFT = "--draft" in sys.argv


def at(x, y, z=0.0, yaw=0.0, sx=1.0, sy=1.0, sz=1.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Diagonal((sx, sy, sz, 1))


def put(key, *mats, prefix="env-dwarfhouse-"):
    IM.instance(f"{prefix}{key}", mats)


def lamp(x, y, z, power, colour=(1.0, 0.55, 0.22), radius=0.8):
    d = bpy.data.lights.new("l", "POINT")
    d.energy, d.color, d.shadow_soft_size = power, colour, radius
    o = bpy.data.objects.new("l", d)
    o.location = (x, y, z)
    bpy.context.scene.collection.objects.link(o)


def area(x, y, z, power, size, target, colour=(0.62, 0.7, 1.0)):
    d = bpy.data.lights.new("a", "AREA")
    d.energy, d.color, d.size = power, colour, size
    o = bpy.data.objects.new("a", d)
    o.location = (x, y, z)
    o.rotation_euler = (Vector(target) - Vector((x, y, z))).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(o)


def plane(name, pts, colour, rough=0.95, emit=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata(pts, [], [tuple(range(len(pts)))])
    m = IM.L.C.material(name, colour, rough)
    me.materials.append(m)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, 960 if DRAFT else 1500, 600 if DRAFT else 940, 24 if DRAFT else 96)
    w = bpy.data.worlds.new("cave")
    s.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value, bg.inputs[1].default_value = (0.05, 0.055, 0.075, 1), 0.5
    s.view_settings.view_transform = "AgX"
    s.view_settings.exposure = 1.2
    return s


def hall():
    """Stand-ins: floor, end wall, ceiling, rock above the panels, the dark door void."""
    plane("floor", [(-40, -110, 0), (140, -110, 0), (140, 0, 0), (-40, 0, 0)], (0.09, 0.085, 0.08))
    plane("end wall", [(-0.2, -110, 0), (-0.2, 0, 0), (-0.2, 0, 80), (-0.2, -110, 80)], (0.10, 0.095, 0.09))
    plane("rock above", [(-40, 0.1, 57), (140, 0.1, 57), (140, 0.1, 80), (-40, 0.1, 80)], (0.09, 0.085, 0.08))
    plane("ceiling", [(-40, -110, 80), (140, -110, 80), (140, 4, 80), (-40, 4, 80)], (0.05, 0.05, 0.05))
    plane("door void", [(27.0, 0.3, 0), (37.0, 0.3, 0), (37.0, 0.3, 14.0), (27.0, 0.3, 14.0)], (0.01, 0.01, 0.012))
    plane("behind wall", [(-0.1, 0.12, 0), (140, 0.12, 0), (140, 0.12, 57), (-0.1, 0.12, 57)], (0.03, 0.03, 0.03))


def pillars():
    for ypos in (-25.0,):
        for d in (184, 199, 221, 236):
            x = d - 178
            put("pillar-base", at(x, ypos), prefix="env-dwarfkit-")
            put("pillar-shaft", at(x, ypos, 10), at(x, ypos, 38), prefix="env-dwarfkit-")
            put("pillar-capital", at(x, ypos, 66), prefix="env-dwarfkit-")
    for d in (184, 221):
        x = d - 178
        put("pillar-base", at(x, -49.0), prefix="env-dwarfkit-")
        put("pillar-shaft", at(x, -49.0, 10), at(x, -49.0, 38), prefix="env-dwarfkit-")
        put("pillar-capital", at(x, -49.0, 66), prefix="env-dwarfkit-")


def wall_and_house():
    # wall run before the side door (tool: one panel stretched to 27), over the door (squeezed 10 x 43), then three panels to the next door
    put("rockwall-calm", at(13.5, 0, 0, 0, 27 / 22), at(49.65, 0, 0, 0, 25.3 / 22))
    put("rockwall-b", at(32, 0, 14, 0, 10 / 22, 1, 43 / 57))
    put("rockwall-a", at(75.0, 0, 0, 0, 25.3 / 22))
    put("rockwall-c", at(100.3, 0, 0, 0, 25.3 / 22))
    put("rockwall-door-frame", at(32, 0, 0))
    put("rock-outcrop", at(80, 0, 0), at(-0.0 + 112, 0, 0, 0, -1))
    # house: nave facade at Y -18, court return at X 24
    put("house-facade-nave", at(12, -18, 0))
    put("house-facade-court", at(24, -9, 0, 90))
    put("door-leaf", at(23.7, -13.2, 0, 128))      # ajar 38 degrees into the room
    put("house-tier2-nave", at(10, -12, 17.5))
    put("house-tier2-court", at(20, -6, 17.5, 90))
    put("house-tier3", at(8, -6, 33))
    put("terrace-parapet", at(6, -18, 17.5), at(18, -18, 17.5), at(23.2, -13, 17.5, 90, 10 / 12))
    # gallery, craft portal, stair
    put("gallery-ledge", at(32.5, 0, 17.5 - 3.5))
    put("craft-portal", at(28, 0, 17.5))
    put("stair-run", at(51, 0, 0))
    # braziers of the hall and the door
    put("brazier", at(52, -37), at(21.7, -11.7 - 3), at(21.7, -3.3), prefix="env-dwarfkit-")


def calm_trim(strength=0.25):
    """Preview only: weaken the fine trim-sheet bump on the stone so the modelled rock forms read; the kit materials stay as they are."""
    for mat in bpy.data.materials:
        if mat.use_nodes and "interior" in str(mat.get("eldoria_trim_sheet", "")):
            for n in mat.node_tree.nodes:
                if n.type == "NORMAL_MAP":
                    n.inputs["Strength"].default_value = strength


def lights():
    lamp(25.5, -9, 15, 1400)                 # court door lantern
    lamp(26.5, -9, 6, 700)
    lamp(52, -37, 8, 2200)
    lamp(28.5, -4, 20, 900, (1.0, 0.42, 0.12), 1.5)   # forge glow of the portal
    lamp(12, -22, 6, 500)
    lamp(12, -22, 22, 500)
    lamp(45, -10, 8, 500)
    lamp(80, -10, 12, 600, (1.0, 0.5, 0.2), 1.0)
    lamp(105, -10, 12, 500, (1.0, 0.5, 0.2), 1.0)
    lamp(66, -12, 3, 300, (0.9, 0.5, 0.25), 1.0)
    lamp(32, -3.5, 12, 400, (1.0, 0.6, 0.3), 1.0)
    area(40, -70, 60, 9000, 40, (40, 0, 20))                           # cool fill from the nave, preview only
    area(96, -50, 50, 6000, 30, (90, 0, 15))
    area(62, -26, 58, 7000, 10, (96, 0, 22))                            # raking light along the natural wall, preview only


def shot(s, name, eye, target, lens):
    IM.shoot(s, OUT / f"{name}.png", eye, target, lens, 4000)


SHOTS = {
    "1-nave-eye-level": ((32, -37, 5.5), (30, 0, 17), 21),
    "2-court-door": ((44, -10, 5.5), (24, -9, 8), 23),
    "3-three-quarter": ((50, -46, 14), (20, -8, 16), 24),
    "4-side-door": ((32, -17, 5.5), (32, 0, 11), 24),
    "5-wall-natural": ((92, -34, 9), (88, 0, 22), 28),
    "7-wall-overview": ((88, -72, 22), (88, 0, 26), 28),
    "9-over-door": ((40, -20, 27), (32.5, 0, 42), 22),
    "10-rock-close": ((66, -17, 6), (84, 0, 16), 26),
    "8-debug": ((75, -12, 17.2), (75, 0, 17.2), 40),
    "6-stair-gallery": ((60, -20, 3.5), (44, -2, 14), 30),
}


def main():
    s = scene()
    hall()
    pillars()
    wall_and_house()
    lights()
    calm_trim()
    figs = [(34, -3.5, 17.5), (50.0, -4.0, 10.0), (22, -9, 0), (30, -20, 0)]
    for x, y, z in figs:
        IM.figure(s, (x, y, z))
    for name, (eye, tgt, lens) in SHOTS.items():
        if not ARGV or any(a in name for a in ARGV):
            shot(s, name, eye, tgt, lens)


main()
