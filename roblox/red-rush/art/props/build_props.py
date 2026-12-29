"""Rebuilds every Red Rush weapon, prop and scenery model.

    /tmp/bpy/v/bin/python build_props.py            # models, palette, props.json, checks, previews
    /tmp/bpy/v/bin/python build_props.py --no-render

All geometry is written in ROBLOX axes (x right, y up, +z towards the camera), 1 unit = 1 stud.
`bl()` converts to Blender (z up); the glTF exporter (Y up) converts it back.
Guns point to -z with the origin at the grip. Props stand on the origin and face +z.
"""
import json
import math
import os
import random
import sys

import bpy  # must come before bmesh
import bmesh
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image

OUT = os.path.dirname(os.path.abspath(__file__))
PI = math.pi

# ---------------------------------------------------------------- palette
COLORS = {
    "white": (248, 248, 252), "cloud": (214, 218, 230), "stone": (214, 208, 198), "stone_d": (160, 154, 152),
    "slate": (108, 120, 148), "steel": (168, 180, 200), "iron": (70, 76, 98), "black": (36, 38, 52),
    "wood": (206, 126, 56), "wood_d": (150, 84, 40), "wood_l": (232, 160, 80), "brass": (255, 190, 52),
    "gold": (255, 214, 50), "gold_d": (226, 146, 24), "orange": (255, 138, 36), "red": (232, 52, 56),
    "blue": (45, 125, 255), "blue_d": (28, 62, 160), "sky": (110, 210, 255), "cyan": (60, 245, 240),
    "green": (66, 182, 96), "green_d": (38, 118, 74), "lime": (176, 240, 80), "yellow": (255, 236, 90),
    "purple": (164, 82, 246), "purple_d": (92, 46, 160), "pink": (240, 130, 255), "glow": (255, 248, 190),
    "trim": (255, 255, 255), "trim_d": (178, 178, 182), "gem": (40, 214, 190), "gem_l": (150, 255, 228),
}
NAMES = list(COLORS)
GRID, CELL = 8, 8


def uv_of(color):
    i = NAMES.index(color)
    return ((i % GRID + 0.5) / GRID, 1 - (i // GRID + 0.5) / GRID)


def write_palette():
    img = np.zeros((GRID * CELL, GRID * CELL, 3), np.uint8)
    img[:] = 128
    for i, name in enumerate(NAMES):
        y, x = i // GRID * CELL, i % GRID * CELL
        img[y:y + CELL, x:x + CELL] = COLORS[name]
    Image.fromarray(img).save(os.path.join(OUT, "palette.png"))


# ---------------------------------------------------------------- primitives
def bl(p):
    return Vector((p[0], -p[2], p[1]))


class Mesh:
    """Collects closed, coloured shells and turns them into one object."""

    def __init__(self):
        self.verts, self.faces, self.uvs = [], [], []

    def add(self, verts, faces, color, bevel=0.0):
        bm = bmesh.new()
        vs = [bm.verts.new(bl(v)) for v in verts]
        for f in faces:
            bm.faces.new([vs[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        if bevel > 0:
            sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(35)]
            bmesh.ops.bevel(bm, geom=sharp, offset=bevel, segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        bm.verts.index_update()
        base = len(self.verts)
        self.verts += [v.co.copy() for v in bm.verts]
        for f in bm.faces:
            self.faces.append([base + v.index for v in f.verts])
            self.uvs.append(uv_of(color))
        bm.free()

    def box(self, size, at, color, bevel=0.0, rot=(0, 0, 0)):
        sx, sy, sz = (s / 2 for s in size)
        m = (Matrix.Rotation(rot[2], 3, "Z") @ Matrix.Rotation(rot[1], 3, "Y") @ Matrix.Rotation(rot[0], 3, "X"))
        v = [m @ Vector((x, y, z)) + Vector(at) for x in (-sx, sx) for y in (-sy, sy) for z in (-sz, sz)]
        f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        self.add(v, f, color, bevel)

    def prism(self, points, depth, at, color, axis="x", bevel=0.0):
        """Extrudes a 2D outline. axis x: points are (forward, y) = gun side view. axis z: points are (x, y)."""
        n = len(points)
        v = []
        for d in (-depth / 2, depth / 2):
            for a, b in points:
                p = (d, b, -a) if axis == "x" else (a, b, d)
                v.append((p[0] + at[0], p[1] + at[1], p[2] + at[2]))
        f = [list(range(n)), [i + n for i in range(n)]]
        f += [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
        self.add(v, f, color, bevel)

    def lathe(self, profile, n, at, color, axis="y", spin=None, squash=(1, 1)):
        """profile: [(radius, height), ...] along `axis`. A radius of 0 makes a point."""
        spin = PI / n if spin is None else spin
        v, rings = [], []
        for r, h in profile:
            ring = []
            for i in range(1 if r == 0 else n):
                a = spin + i * 2 * PI / n
                u, w = r * math.cos(a) * squash[0], r * math.sin(a) * squash[1]
                p = {"y": (u, h, w), "z": (u, w, h), "x": (h, w, u)}[axis]
                ring.append(len(v))
                v.append((p[0] + at[0], p[1] + at[1], p[2] + at[2]))
            rings.append(ring)
        f = []
        for a, b in zip(rings, rings[1:]):
            for i in range(n):
                j = (i + 1) % n
                if len(a) == 1:
                    f.append((a[0], b[j], b[i]))
                elif len(b) == 1:
                    f.append((a[i], a[j], b[0]))
                else:
                    f.append((a[i], a[j], b[j], b[i]))
        for ring in (rings[0], rings[-1]):
            if len(ring) > 1:
                f.append(ring)
        self.add(v, f, color)

    def cyl(self, r, length, at, color, n=8, axis="y", chamfer=0.0, spin=None):
        h = length / 2
        if chamfer:
            prof = [(r - chamfer, -h), (r, -h + chamfer), (r, h - chamfer), (r - chamfer, h)]
        else:
            prof = [(r, -h), (r, h)]
        self.lathe(prof, n, at, color, axis, spin)

    def build(self, name, material):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        uv = me.uv_layers.new(name="UVMap")
        for poly, c in zip(me.polygons, self.uvs):
            for li in poly.loop_indices:
                uv.data[li].uv = c
        me.materials.append(material)
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        me.set_sharp_from_angle(angle=math.radians(50))
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        bpy.context.view_layer.objects.active = ob
        mod = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
        mod.keep_sharp = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        return ob


# ---------------------------------------------------------------- guns (f = forward = -z)
def grip(m, color, width=0.24, h=0.62, lean=0.22):
    m.prism([(-0.17, 0.2), (0.17, 0.2), (0.17 - lean, -h / 2 - 0.1), (-0.19 - lean, -h / 2 - 0.1)],
            width, (0, 0, 0), color, bevel=0.05)


def barrel(m, r, f0, f1, y, color, x=0.0, n=8, chamfer=0.0):
    m.cyl(r, f1 - f0, (x, y, -(f0 + f1) / 2), color, n=n, axis="z", chamfer=chamfer)


def pistol():
    m = Mesh()
    grip(m, "wood", 0.28)
    m.prism([(-0.32, 0.14), (0.78, 0.14), (0.78, 0.3), (-0.26, 0.3)], 0.28, (0, 0, 0), "iron")
    m.prism([(-0.36, 0.3), (0.82, 0.3), (0.82, 0.55), (0.68, 0.64), (-0.26, 0.64), (-0.36, 0.52)],
            0.36, (0, 0, 0), "steel", bevel=0.05)
    barrel(m, 0.14, 0.8, 1.02, 0.46, "orange", chamfer=0.03)
    m.box((0.1, 0.1, 0.14), (0, 0.68, -0.68), "black")
    m.box((0.2, 0.1, 0.12), (0, 0.68, 0.22), "black")
    m.prism([(0.2, 0.16), (0.46, 0.16), (0.42, -0.08), (0.34, -0.08), (0.37, 0.06), (0.2, 0.06)],
            0.08, (0, 0, 0), "black")
    return m, 1.02, 0.46


def smg():
    m = Mesh()
    grip(m, "black", 0.26)
    m.prism([(-0.45, 0.14), (0.95, 0.14), (1.05, 0.32), (1.05, 0.66), (-0.35, 0.66), (-0.45, 0.52)],
            0.42, (0, 0, 0), "yellow", bevel=0.06)
    m.box((0.46, 0.14, 0.7), (0, 0.7, -0.25), "iron", 0.03)
    m.prism([(0.42, 0.16), (0.76, 0.16), (0.82, -0.72), (0.48, -0.72)], 0.24, (0, 0, 0), "iron", bevel=0.04)
    m.box((0.3, 0.14, 0.4), (0, -0.76, -0.66), "orange")
    barrel(m, 0.2, 1.02, 1.3, 0.42, "iron", chamfer=0.04)
    barrel(m, 0.1, 1.28, 1.52, 0.42, "black", n=6)
    # wire stock
    m.box((0.1, 0.09, 0.5), (0, 0.55, 0.68), "iron")
    m.box((0.14, 0.52, 0.12), (0, 0.34, 0.95), "iron", 0.03)
    return m, 1.52, 0.42


def shotgun():
    m = Mesh()
    grip(m, "wood_d", 0.28)
    m.prism([(-0.3, 0.1), (-1.05, -0.14), (-1.05, 0.42), (-0.3, 0.6)], 0.32, (0, 0, 0), "wood", bevel=0.06)
    m.box((0.48, 0.52, 0.9), (0, 0.37, -0.12), "iron", 0.08)
    for x in (-0.17, 0.17):
        barrel(m, 0.17, 0.5, 2.0, 0.48, "steel", x=x)
        barrel(m, 0.215, 1.98, 2.16, 0.48, "brass", x=x)
        barrel(m, 0.11, 2.16, 2.17, 0.48, "black", x=x, n=6)
    m.box((0.62, 0.3, 0.68), (0, 0.19, -1.14), "wood_l", 0.08)
    barrel(m, 0.12, 0.3, 1.8, 0.26, "iron", n=6)  # magazine tube carrying the pump
    for f in (-0.15, 0.08, 0.31):
        m.box((0.54, 0.24, 0.13), (0, 0.38, -f), "red")
    return m, 2.17, 0.48


def rifle():
    m = Mesh()
    grip(m, "black", 0.26)
    m.prism([(-0.35, 0.16), (-1.0, -0.12), (-1.15, -0.12), (-1.15, 0.56), (-0.35, 0.62)],
            0.3, (0, 0, 0), "green_d", bevel=0.05)
    m.box((0.34, 0.74, 0.14), (0, 0.22, 1.2), "black")
    m.box((0.42, 0.48, 1.2), (0, 0.38, -0.22), "green", 0.07)
    m.box((0.46, 0.34, 0.8), (0, 0.38, -1.2), "green_d")
    for f in (1.0, 1.22, 1.44):
        m.box((0.49, 0.1, 0.08), (0, 0.38, -f), "lime")
    barrel(m, 0.11, 1.6, 2.2, 0.42, "iron", n=6)
    barrel(m, 0.17, 2.18, 2.48, 0.42, "black")
    m.prism([(0.35, 0.16), (0.72, 0.16), (0.82, -0.28), (1.02, -0.66), (0.7, -0.74), (0.5, -0.36)],
            0.24, (0, 0, 0), "brass")
    m.box((0.14, 0.2, 0.7), (0, 0.69, -0.25), "black")  # scope mount
    barrel(m, 0.17, -0.3, 0.8, 0.92, "iron", n=6)
    barrel(m, 0.23, 0.76, 1.0, 0.92, "black")
    barrel(m, 0.17, 1.0, 1.02, 0.92, "cyan", n=6)
    return m, 2.48, 0.42


def minigun():
    m = Mesh()
    grip(m, "black", 0.28)
    m.box((0.78, 0.74, 1.05), (0, 0.42, -0.1), "blue", 0.14)
    m.box((0.82, 0.16, 0.6), (0, 0.42, -0.05), "gold")
    barrel(m, 0.46, 0.58, 0.86, 0.42, "iron", n=10)
    for i in range(6):
        a = PI / 2 + i * PI / 3
        barrel(m, 0.125, 0.84, 2.42, 0.42 + 0.29 * math.sin(a), "steel", x=0.29 * math.cos(a), n=5)
    barrel(m, 0.45, 1.5, 1.68, 0.42, "blue_d", n=8)
    barrel(m, 0.46, 2.14, 2.3, 0.42, "gold", n=10)
    # carry handle
    for f in (-0.3, 0.4):
        m.box((0.12, 0.36, 0.12), (0, 0.93, -f), "iron")
    m.box((0.18, 0.15, 0.95), (0, 1.15, -0.05), "black")
    # ammo drum under the back
    m.cyl(0.42, 0.56, (0, -0.2, -0.64), "blue_d", n=10, axis="x")
    m.cyl(0.18, 0.64, (0, -0.2, -0.64), "gold", n=8, axis="x")
    return m, 2.42, 0.42


def railgun():
    m = Mesh()
    grip(m, "purple_d", 0.28)
    m.prism([(-0.55, 0.14), (0.75, 0.14), (1.0, 0.36), (1.0, 0.56), (0.75, 0.82), (-0.4, 0.82), (-0.95, 0.66),
             (-1.15, -0.1), (-0.85, -0.1)], 0.52, (0, 0, 0), "white", bevel=0.08)
    m.box((0.56, 0.2, 0.75), (0, 0.48, -0.15), "purple", 0.04)
    # two long prongs with a glowing core and rings
    for y, s in ((0.8, 1), (0.1, -1)):
        m.prism([(0.7, y - 0.12), (2.55, y - 0.1), (3.05, y + s * 0.12), (2.6, y + 0.12), (0.7, y + 0.12)],
                0.34, (0, 0, 0), "white")
        m.box((0.2, 0.07, 1.4), (0, y - s * 0.13, -1.75), "cyan")
    barrel(m, 0.1, 0.95, 2.55, 0.45, "pink", n=6)
    for f, r in ((1.25, 0.34), (1.7, 0.3), (2.15, 0.26)):
        barrel(m, r, f - 0.08, f + 0.08, 0.45, "purple", n=8)
    m.lathe([(0, -0.26), (0.19, 0), (0, 0.26)], 6, (0, 0.45, -2.72), "cyan", axis="z")
    m.prism([(-0.55, 0.78), (0.15, 0.78), (-0.6, 1.22), (-0.95, 1.22)], 0.12, (0, 0, 0), "purple")
    m.cyl(0.22, 0.6, (0, 0.5, 0.4), "cyan", n=8, axis="x")
    return m, 3.05, 0.45


# ---------------------------------------------------------------- props
def crate():
    m = Mesh()
    m.box((6.5, 4.1, 3.6), (0, 2.15, -0.1), "wood", 0.15)
    # plain front panel for the number (front at z = 1.82)
    m.box((5.4, 3.0, 0.12), (0, 2.15, 1.72), "wood_d", 0.04)
    for y in (0.33, 3.97):
        for z in (1.72, -1.92):
            m.box((6.7, 0.62, 0.55), (0, y, z), "iron", 0.1 if z > 0 else 0)
        for x in (-3.08, 3.08):
            m.box((0.55, 0.55, 3.3), (x, y, -0.1), "iron")
    for x in (-3.08, 3.08):
        for z in (1.72, -1.92):
            m.box((0.55, 3.2, 0.55), (x, 2.15, z), "iron", 0.1 if z > 0 else 0)
    for x in (-3.08, 3.08):
        for y in (0.45, 3.85):
            m.box((0.85, 0.9, 0.3), (x, y, 1.95), "steel")
            m.lathe([(0.19, 0), (0, 0.14)], 6, (x, y, 2.09), "brass", axis="z")
    # dented lid plank and a gold lock plate on top
    m.box((5.4, 0.18, 2.7), (0, 4.27, -0.1), "wood_l")
    for x in (-1.6, 1.6):
        m.box((0.42, 0.22, 3.0), (x, 4.42, -0.1), "brass", rot=(0, 0.06 * x, 0))
    return m


def gate_frame():
    m = Mesh()
    for x in (-12, 0, 12):
        m.box((0.7, 0.55, 1.5), (x, 0.275, 0), "slate")
        m.box((0.55, 6.0, 0.55), (x, 3.4, 0), "white", 0.1)
        for y in (1.9, 4.6):
            m.box((0.66, 0.34, 0.66), (x, y, 0), "brass")
    m.box((24.7, 0.62, 0.8), (0, 6.72, 0), "white", 0.14)
    for x in (-12, 0, 12):
        m.box((0.7, 0.9, 1.0), (x, 6.95, 0), "blue", 0.14)
        m.lathe([(0.26, 0), (0, 0.001)], 6, (x, 7.399, 0), "gold")
    for x in (-6, 6):
        m.box((7.0, 0.3, 0.9), (x, 6.72, 0), "blue")
        for dx in (-2.6, 0, 2.6):
            m.lathe([(0.2, 0), (0, 0.14)], 6, (x + dx, 6.72, 0.45), "yellow", axis="z")
    # corner braces, above the panels
    for x in (-12, 0, 12):
        for s in (-1, 1):
            if abs(x + s) <= 12:
                m.prism([(0, 0), (0.95 * s, 0), (0, -0.6)], 0.3, (x + 0.27 * s, 6.45, 0), "brass", axis="z")
    return m


def tower():
    m, t = Mesh(), Mesh()
    m.lathe([(2.3, 0), (2.3, 0.5), (2.05, 0.75)], 8, (0, 0, 0), "stone_d")
    m.lathe([(1.85, 0.7), (1.5, 5.6)], 8, (0, 0, 0), "white")
    m.lathe([(1.6, 2.4), (1.83, 2.4), (1.8, 2.7), (1.6, 2.7)], 8, (0, 0, 0), "stone")
    # door and windows on the front
    m.prism([(-0.5, 0), (0.5, 0), (0.5, 1.15), (0.25, 1.55), (-0.25, 1.55), (-0.5, 1.15)], 0.5,
            (0, 0.6, 1.65), "wood_d", axis="z")
    m.box((0.7, 0.9, 0.3), (0, 4.0, 1.5), "blue_d")
    m.box((0.9, 0.16, 0.4), (0, 3.48, 1.56), "stone")
    # balcony (tinted)
    t.lathe([(1.5, 5.3), (2.3, 5.9), (2.3, 6.45), (2.05, 6.45)], 8, (0, 0, 0), "trim")
    for i in range(8):
        a = i * PI / 4
        t.box((0.75, 0.55, 0.4), (2.0 * math.sin(a), 6.65, 2.0 * math.cos(a)), "trim", rot=(0, a, 0))
    m.lathe([(1.25, 6.4), (1.25, 7.9)], 8, (0, 0, 0), "stone")
    for s in (-1, 1):
        m.box((0.34, 0.7, 0.2), (s * 0.45, 7.2, 1.18), "black")
    t.lathe([(1.7, 7.8), (1.75, 8.1), (1.5, 8.1)], 8, (0, 0, 0), "trim_d")
    m.lathe([(2.2, 8.05), (2.2, 8.25), (0, 10.0)], 8, (0, 0, 0), "blue")
    m.cyl(0.08, 0.9, (0, 10.25, 0), "iron", n=5)
    t.prism([(0, 0), (1.15, -0.28), (0, -0.55)], 0.08, (0.06, 10.68, 0), "trim", axis="z")
    m.lathe([(0, 10.6), (0.16, 10.76), (0, 10.92)], 6, (0, 0, 0), "gold")
    return m, t


def banner():
    m, t = Mesh(), Mesh()
    m.lathe([(0.9, 0), (0.9, 0.3), (0.55, 0.6), (0.3, 0.75)], 8, (0, 0, 0), "stone_d")
    m.cyl(0.2, 7.2, (0, 4.2, 0), "white", n=8)
    for y in (1.2, 7.3):
        m.cyl(0.29, 0.28, (0, y, 0), "brass", n=8, chamfer=0.05)
    m.lathe([(0, 7.75), (0.36, 8.0), (0.36, 8.15), (0, 8.45)], 8, (0, 0, 0), "gold")
    m.cyl(0.13, 2.9, (0, 7.3, 0.28), "brass", n=6, axis="x")
    for x in (-1.5, 1.5):
        m.lathe([(0, -0.2), (0.21, 0), (0, 0.2)], 6, (x, 7.3, 0.28), "gold", axis="x")
    t.prism([(-1.25, 0), (-1.25, -4.3), (0, -3.5), (1.25, -4.3), (1.25, 0)], 0.16, (0, 7.22, 0.34), "trim",
            axis="z", bevel=0.04)
    for x in (-1.05, 1.05):
        t.box((0.14, 3.6, 0.06), (x, 5.35, 0.43), "trim_d")
    # our emblem: a shield with a star
    m.prism([(-0.72, 0.65), (0.72, 0.65), (0.72, -0.15), (0, -0.85), (-0.72, -0.15)], 0.12, (0, 5.6, 0.46),
            "gold", axis="z", bevel=0.03)
    star = [((0.5 if i % 2 == 0 else 0.21) * math.sin(i * PI / 5), (0.5 if i % 2 == 0 else 0.21) * math.cos(i * PI / 5))
            for i in range(10)]
    m.prism(star, 0.1, (0, 5.65, 0.55), "blue", axis="z")
    return m, t


def lamp():
    m = Mesh()
    m.lathe([(0.8, 0), (0.8, 0.3), (0.45, 0.55), (0.28, 1.1)], 8, (0, 0, 0), "iron")
    m.cyl(0.19, 4.4, (0, 3.2, 0), "slate", n=8)
    m.cyl(0.3, 0.25, (0, 2.2, 0), "brass", n=8, chamfer=0.05)
    m.lathe([(0.25, 5.2), (0.7, 5.55), (0.55, 5.65)], 8, (0, 0, 0), "iron")
    m.lathe([(0.5, 5.6), (0.68, 6.65)], 8, (0, 0, 0), "glow")
    for i in range(4):
        a = PI / 4 + i * PI / 2
        m.box((0.1, 1.15, 0.1), (0.62 * math.sin(a), 6.12, 0.62 * math.cos(a)), "iron",
              rot=(0.17, a, 0))
    m.lathe([(0.85, 6.62), (0.95, 6.75), (0.35, 7.25), (0, 7.3)], 8, (0, 0, 0), "blue")
    m.lathe([(0, 7.2), (0.2, 7.42), (0, 7.68)], 6, (0, 0, 0), "gold")
    return m


def rock(seed, rings, n=9):
    """Floating island body in white/grey (tinted by the biome). rings: (radius, y)."""
    m = Mesh()
    rnd = random.Random(seed)
    v, ids = [], []
    for k, (r, y) in enumerate(rings):
        ring = []
        for i in range(1 if r == 0 else n):
            a = i * 2 * PI / n + (0.3 if k % 2 else 0)
            j = 1 + rnd.uniform(-0.16, 0.14)
            flat = k >= len(rings) - 2
            ring.append(len(v))
            v.append((r * j * math.cos(a), y + (0 if flat or r == 0 else rnd.uniform(-0.6, 0.6)), r * j * math.sin(a)))
        ids.append(ring)
    bands = []
    for a, b in zip(ids, ids[1:]):
        fs = []
        for i in range(n):
            j = (i + 1) % n
            if len(a) == 1:
                fs.append((a[0], b[i], b[j]))
            else:
                fs += [(a[i], a[j], b[j]), (a[i], b[j], b[i])]
        bands.append(fs)
    faces = [f for fs in bands for f in fs] + [ids[-1]]
    m.add(v, faces, "trim_d")
    # flat overhanging cap: lighter, so it keeps a second tone when tinted
    top = rings[-1][1]
    pts = [v[i] for i in ids[-1]]
    cap = [(p[0] * 1.08, top - 0.5, p[2] * 1.08) for p in pts] + [(p[0] * 1.04, top + 0.55, p[2] * 1.04) for p in pts]
    cf = [list(range(n)), [i + n for i in range(n)]] + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    m.add(cap, cf, "trim")
    return m, top + 0.55


def rock_a():
    t, top = rock(7, [(0, 0), (2.4, 2.6), (3.9, 5.2), (5.0, 7.4), (5.7, 9.4)])
    m = Mesh()
    # small supply post: crates and a signal flag
    m.box((2.0, 1.8, 2.0), (-1.6, top + 0.9, -0.6), "wood", 0.14, rot=(0, 0.4, 0))
    m.box((1.3, 1.2, 1.3), (-1.4, top + 2.4, -0.7), "wood_l", 0.1, rot=(0, -0.3, 0))
    m.box((1.4, 1.2, 1.4), (0.4, top + 0.6, 0.8), "wood_d", 0.1, rot=(0, -0.5, 0))
    m.cyl(0.14, 4.4, (2.2, top + 2.2, -1.0), "white", n=6)
    m.prism([(0, 0), (2.1, -0.6), (0, -1.25)], 0.12, (2.3, top + 4.3, -1.0), "blue", axis="z")
    m.lathe([(0, 4.3), (0.26, 4.55), (0, 4.8)], 6, (2.2, top, -1.0), "gold")
    return m, t


def rock_b():
    t, top = rock(21, [(0, 0), (1.8, 2.0), (3.0, 5.0), (5.2, 7.0), (5.9, 8.6)])
    # a second stone spike hanging beside the main one
    t.lathe([(0, 2.6), (1.5, 5.6), (1.9, 8.2)], 6, (2.8, 0, 1.0), "trim_d")
    m = Mesh()
    for x, z, r, h, tilt, c in ((-0.8, -0.4, 1.1, 4.6, 0.1, "purple"), (0.9, 0.5, 0.75, 3.0, -0.35, "pink"),
                                (-2.4, 0.8, 0.6, 2.2, 0.4, "pink"), (2.6, -1.6, 0.85, 2.6, -0.2, "purple")):
        before = len(m.verts)
        m.lathe([(r * 0.7, -0.3), (r, h * 0.65), (0, h)], 6, (0, 0, 0), c)
        rot = Matrix.Rotation(tilt, 3, "Y")  # Blender Y = roll in the game
        for i in range(before, len(m.verts)):
            m.verts[i] = rot @ m.verts[i] + bl((x, top, z))
    for x, z, s in ((1.8, 2.6, 1.1), (-3.0, -2.2, 1.4), (-1.0, 2.8, 0.8)):
        m.lathe([(s * 0.8, 0), (s * 0.65, s * 0.55), (0, s * 0.8)], 6, (x, top - 0.1, z), "stone_d")
    return m, t


def coin():
    m = Mesh()
    r = 1.1
    m.lathe([(r - 0.18, -0.24), (r, -0.1), (r, 0.1), (r - 0.18, 0.24)], 12, (0, r, 0), "gold", axis="z", spin=0)
    for s in (-1, 1):
        star = [((0.68 if i % 2 == 0 else 0.3) * math.sin(i * PI / 5), (0.68 if i % 2 == 0 else 0.3) * math.cos(i * PI / 5))
                for i in range(10)]
        m.prism(star, 0.08, (0, r, s * 0.27), "gold_d", axis="z")
    return m


def gem():
    m = Mesh()
    v = [(0, 0, 0)]
    for rad, y, off in ((1.0, 1.35, 0.0), (0.62, 1.95, 0.5)):
        for i in range(8):
            a = (i + off) * PI / 4
            v.append((rad * math.sin(a), y, rad * math.cos(a) * 0.8))
    v.append((0, 2.05, 0))
    lower, crown, table = [], [], []
    for i in range(8):
        j = (i + 1) % 8
        lower.append((0, 1 + i, 1 + j))
        crown.append((1 + i, 1 + j, 9 + i))
        crown.append((9 + i, 1 + j, 9 + j))
        table.append((9 + i, 9 + j, 17))
    faces = lower + crown + table
    colors = ["gem" if i % 2 else "blue" for i in range(len(lower))] + \
             ["gem_l" if i % 4 < 2 else "gem" for i in range(len(crown))] + ["gem_l" if i % 2 else "white" for i in range(8)]
    # one shell so the normals are consistent, then colour face by face
    base = len(m.faces)
    m.add(v, faces, "gem")
    for i, c in enumerate(colors):
        m.uvs[base + i] = uv_of(c)
    return m


def arch(w, depth):
    """Lid outline (z, y): half round, `depth` front to back."""
    d = depth / 2
    return [(d, 0), (d, 0.45), (d * 0.7, 0.95), (d * 0.25, 1.2), (-d * 0.25, 1.2), (-d * 0.7, 0.95), (-d, 0.45), (-d, 0)]


def lid(m, hinge, angle):
    """Arched lid; angle 0 = closed, positive = swung open around the back edge."""
    before = len(m.verts)
    pts = [(z, y) for z, y in arch(4.0, 2.8)]

    def shell(width, x, grow, color):
        n = len(pts)
        v = [(x + s * width / 2, y * grow, z * grow) for s in (-1, 1) for z, y in pts]
        f = [list(range(n)), [i + n for i in range(n)]] + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
        m.add(v, f, color)

    shell(4.0, 0, 1.0, "wood")
    for x in (-1.75, 0, 1.75):
        shell(0.45, x, 1.07, "brass")
    m.box((0.7, 0.55, 0.22), (0, 0.15, 1.5), "gold", 0.05)
    rot = Matrix.Rotation(-angle, 3, "X")
    pivot = bl((0, 0, -1.4))
    for i in range(before, len(m.verts)):
        m.verts[i] = rot @ (m.verts[i] - pivot) + pivot + bl(hinge)


def chest(opened):
    m = Mesh()
    if opened:  # hollow body
        m.box((4.0, 0.4, 2.8), (0, 0.2, 0), "wood", 0.1)
        for z in (-1.25, 1.25):
            m.box((4.0, 1.5, 0.3), (0, 1.05, z), "wood", 0.08)
        for x in (-1.85, 1.85):
            m.box((0.3, 1.5, 2.2), (x, 1.05, 0), "wood", 0.06)
    else:
        m.box((4.0, 1.8, 2.8), (0, 0.9, 0), "wood", 0.14)
    for x in (-1.75, 0, 1.75):
        for z in (-1.43, 1.43):
            m.box((0.47, 1.82, 0.14), (x, 0.91, z), "brass")
    for z in (-1.43, 1.43):
        m.box((4.14, 0.3, 0.16), (0, 1.66, z * 1.01), "gold_d")
    for x in (-2.0, 2.0):
        for z in (-1.4, 1.4):
            m.box((0.4, 0.4, 0.4), (x * 0.99, 0.2, z), "iron", 0.08)
    if opened:
        lid(m, (0, 1.85, 0), math.radians(105))
        m.lathe([(1.0, 0.5), (0.9, 1.5), (0.55, 1.95), (0, 2.15)], 10, (0, 0, 0), "gold", squash=(1.7, 1.1))
        rnd = random.Random(3)
        for x, z in ((-1.2, 0.3), (-0.4, 0.75), (0.5, 0.5), (1.3, -0.2), (0.1, -0.4), (-0.8, -0.5)):
            m.box((0.66, 0.14, 0.66), (x, 1.9 + rnd.uniform(-0.1, 0.15), z), "yellow",
                  rot=(rnd.uniform(-0.4, 0.4), rnd.uniform(0, 1.5), rnd.uniform(-0.4, 0.4)))
        m.lathe([(0, 1.9), (0.34, 2.3), (0.22, 2.55), (0, 2.6)], 6, (0.85, 0, 0.3), "gem")
        m.lathe([(0, 1.8), (0.28, 2.15), (0, 2.45)], 6, (-0.7, 0, 0.1), "pink")
    else:
        lid(m, (0, 1.8, 0), 0)
        m.box((0.8, 0.8, 0.22), (0, 1.55, 1.55), "gold", 0.07)
        m.box((0.18, 0.34, 0.08), (0, 1.5, 1.68), "black")
    return m


def cannon_turret():
    m = Mesh()
    m.lathe([(2.6, 0), (2.6, 0.5), (2.3, 0.8)], 10, (0, 0, 0), "stone_d")
    m.lathe([(1.9, 0.75), (1.9, 1.3), (1.7, 1.45)], 10, (0, 0, 0), "iron")
    m.lathe([(1.75, 1.4), (1.8, 2.2), (1.45, 3.0), (0.75, 3.45), (0, 3.55)], 10, (0, 0, 0), "blue")
    m.lathe([(1.86, 1.75), (1.88, 2.05)], 10, (0, 0, 0), "gold")
    m.cyl(0.8, 1.2, (0, 2.25, 1.6), "blue_d", n=10, axis="z", chamfer=0.12)
    m.cyl(0.55, 2.4, (0, 2.25, 3.0), "slate", n=10, axis="z")
    m.cyl(0.66, 0.3, (0, 2.25, 2.9), "gold", n=10, axis="z", chamfer=0.07)
    m.cyl(0.76, 0.65, (0, 2.25, 4.3), "iron", n=10, axis="z", chamfer=0.12)
    m.cyl(0.45, 0.04, (0, 2.25, 4.63), "black", n=10, axis="z")
    for x in (-1, 1):
        m.cyl(0.6, 0.5, (x * 1.85, 2.15, 0), "gold", n=10, axis="x", chamfer=0.1)
        m.cyl(0.25, 0.6, (x * 1.9, 2.15, 0), "iron", n=8, axis="x")
    m.cyl(0.55, 0.25, (0, 3.55, -0.3), "iron", n=8, chamfer=0.06)
    m.cyl(0.07, 1.2, (0.9, 3.6, -0.7), "iron", n=5)
    m.prism([(0, 0), (1.0, -0.3), (0, -0.6)], 0.07, (0.95, 4.2, -0.7), "red", axis="z")
    for i in range(6):
        a = i * PI / 3 + PI / 6
        m.box((0.6, 0.35, 0.3), (2.35 * math.sin(a), 0.75, 2.35 * math.cos(a)), "brass", rot=(0, a, 0))
    return m


GUNS = [("gun1", "Pistol", pistol), ("gun2", "SMG", smg), ("gun3", "Shotgun", shotgun),
        ("gun4", "Rifle", rifle), ("gun5", "Minigun", minigun), ("gun6", "Railgun", railgun)]
# overall size per gun, so each tier reads bigger than the one before
GUN_SCALE = {"gun1": 1.0, "gun2": 0.9, "gun3": 0.86, "gun4": 0.82, "gun5": 1.07, "gun6": 0.9}
PROPS = {
    "crate": (crate, 500), "gate_frame": (gate_frame, 600), "tower": (tower, 500), "banner": (banner, 500),
    "lamp": (lamp, 500), "rock_a": (rock_a, 300), "rock_b": (rock_b, 300), "coin": (coin, 200), "gem": (gem, 200),
    "chest_closed": (lambda: chest(False), 900), "chest_open": (lambda: chest(True), 900),
    "cannon_turret": (cannon_turret, 900),
}


# ---------------------------------------------------------------- build, export, verify
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_material():
    img = bpy.data.images.load(os.path.join(OUT, "palette.png"))
    img.pack()
    mat = bpy.data.materials.new("palette")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.55
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def stats(ob):
    ob.data.calc_loop_triangles()
    co = np.array([tuple(ob.matrix_world @ v.co) for v in ob.data.vertices])
    co = np.stack([co[:, 0], co[:, 2], -co[:, 1]], 1)  # back to Roblox axes
    lo, hi = co.min(0), co.max(0)
    return {"size": [round(float(a), 3) for a in hi - lo],
            "center": [round(float(a), 3) for a in (hi + lo) / 2],
            "triangles": len(ob.data.loop_triangles)}


def build_one(name, mat):
    """Returns the objects of one model: [main] or [main, trim]."""
    gun = next((g for g in GUNS if g[0] == name), None)
    extra = {}
    if gun:
        mesh, f, y = gun[2]()
        k = GUN_SCALE[name]
        mesh.verts = [v * k for v in mesh.verts]  # the grip stays on the origin
        f, y = round(f * k, 3), round(y * k, 3)
        meshes = (mesh,)
        extra = {"weapon": gun[1], "muzzle": [0, y, -f]}
    else:
        result = PROPS[name][0]()
        meshes = result if isinstance(result, tuple) else (result,)
    obs = [mesh.build(name + suffix, mat) for mesh, suffix in zip(meshes, ("", "_trim"))]
    return obs, extra


def export_all():
    names = [g[0] for g in GUNS] + list(PROPS)
    table, problems = {}, []
    for name in names:
        reset()
        obs, extra = build_one(name, make_material())
        total = 0
        for ob in obs:
            table[ob.name] = {"file": name + ".glb", **stats(ob), **(extra if ob.name == name else {})}
            total += table[ob.name]["triangles"]
        budget = 400 if name.startswith("gun") else PROPS[name][1]
        if total > budget:
            problems.append(f"{name}: {total} triangles over budget {budget}")
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", export_yup=True,
                                  export_normals=True, export_texcoords=True, export_materials="EXPORT",
                                  export_animations=False)
    with open(os.path.join(OUT, "props.json"), "w") as fh:
        json.dump(table, fh, indent=1)
    # re-import every file and compare names, triangles and bounds (bounds also prove the facing)
    for name in names:
        reset()
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, name + ".glb"))
        found = {o.name: stats(o) for o in bpy.context.scene.objects if o.type == "MESH"}
        want = {k: v for k, v in table.items() if v["file"] == name + ".glb"}
        if set(found) != set(want):
            problems.append(f"{name}: names {sorted(found)}")
            continue
        for k, got in found.items():
            w = want[k]
            if got["triangles"] != w["triangles"] or not np.allclose(got["size"], w["size"], atol=0.01) \
                    or not np.allclose(got["center"], w["center"], atol=0.01):
                problems.append(f"{k}: reimport differs {got}")
        if len(bpy.data.images) != 1 or len(bpy.data.materials) != 1:
            problems.append(f"{name}: expected one material and one embedded texture")
    for gun, _, _ in GUNS:
        w = table[gun]
        if not w["center"][2] < 0:
            problems.append(f"{gun}: does not point to -z")
    for k, v in table.items():
        print(f"{k:18s} tris {v['triangles']:4d} size {v['size']} center {v['center']}")
    print("PROBLEMS:", problems or "none")


# ---------------------------------------------------------------- previews
def tinted(mat, rgb):
    out = mat.copy()
    nt = out.node_tree
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
    mix.inputs[0].default_value = 1
    mix.inputs[7].default_value = (*[(c / 255) ** 2.2 for c in rgb], 1)
    nt.links.new(tex.outputs["Color"], mix.inputs[6])
    nt.links.new(mix.outputs[2], nt.nodes["Principled BSDF"].inputs["Base Color"])
    return out


def setup_scene(res, target, direction, scale, sky):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 32
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("w")
    sc.world = world
    world.use_nodes = True  # still needed before 6.0
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (*[(c / 255) ** 2.2 for c in sky], 1)
    bg.inputs["Strength"].default_value = 0.75
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle = 2.4, 0.2
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type, cam.data.ortho_scale = "ORTHO", scale
    d = bl(direction).normalized()
    cam.location = bl(target) + d * 100
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    # key light from the camera's upper left
    light = (d + Vector((0, 0, 0.9)) + cam.rotation_euler.to_matrix() @ Vector((-0.6, 0, 0))).normalized()
    sun.rotation_euler = (-light).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(sun)
    sc.collection.objects.link(cam)
    sc.camera = cam


def render(path):
    bpy.context.scene.render.filepath = os.path.join(OUT, path)
    bpy.ops.render.render(write_still=True)


def preview_guns():
    reset()
    mat = make_material()
    z = 0.0  # guns laid out along -z, so a camera on +x sees them left to right
    for name, _, _ in GUNS:
        obs, _ = build_one(name, mat)
        s = stats(obs[0])
        front = s["center"][2] - s["size"][2] / 2
        back = s["center"][2] + s["size"][2] / 2
        obs[0].location = bl((0, 0, z - back))
        z += front - back - 0.45
    setup_scene((1600, 420), (0, 0.25, (z + 0.45) / 2), (1, 0.22, 0.12), -z + 0.3, (196, 222, 250))
    render("preview_guns.png")


def preview_props():
    reset()
    mat = make_material()
    trim = tinted(mat, (245, 178, 60))
    stone = tinted(mat, (190, 150, 130))
    layout = {
        "rock_a": (-17, -7, -30), "gate_frame": (0, 4, -18), "rock_b": (17, -7, -30),
        "tower": (-16, 0, -6), "banner": (-10, 0, -3), "lamp": (-5.5, 0, -3), "crate": (1.5, 0, -4),
        "cannon_turret": (10.5, 0, -6), "chest_closed": (-12, 0, 7), "chest_open": (-5.5, 0, 7),
        "coin": (0.5, 0, 8), "gem": (4, 0, 8),
    }
    for name, at in layout.items():
        obs, _ = build_one(name, mat)
        for ob in obs:
            ob.location = bl(at)
            if ob.name.endswith("_trim"):
                ob.data.materials[0] = stone if name.startswith("rock") else trim
    setup_scene((960, 640), (0, 5.5, -8), (0.22, 0.45, 1), 49, (150, 205, 250))
    render("preview_props.png")


if __name__ == "__main__":
    write_palette()
    export_all()
    if "--no-render" not in sys.argv:
        preview_guns()
        preview_props()
