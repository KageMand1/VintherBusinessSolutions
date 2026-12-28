"""Rebuilds every Red Rush character, the palette, the GLBs, characters.json and the previews.

    python build_characters.py              (add --no-render to skip the previews)

Units are studs. In Blender (Z up) soldiers face +Y and enemies face -Y, which the glTF
export (Y up) turns into -Z and +Z. Shapes are written in a local frame: x = the
character's right, f = forward, z = up. legL / legR are the character's own left / right.
"""
import json, math, os, sys
import numpy as np
import bpy
from mathutils import Matrix, Vector
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = HERE

# ---------------------------------------------------------------- palette
COLOURS = {
    "blue": (30, 132, 255), "blue_dark": (26, 66, 170), "navy": (22, 36, 92), "sky": (130, 214, 255),
    "skin": (255, 200, 150), "white": (255, 255, 255), "black": (24, 18, 30), "tan": (250, 176, 52),
    "red": (236, 34, 44), "red_dark": (150, 14, 34), "maroon": (168, 18, 36), "wine": (92, 8, 30),
    "orange": (255, 104, 26), "orange_dark": (190, 48, 20), "yellow": (255, 226, 46), "gold": (255, 186, 24),
    "bone": (255, 236, 200), "purple": (98, 44, 160), "purple_dark": (56, 24, 100), "steel": (84, 78, 112),
    "steel_light": (170, 172, 200), "boss_red": (206, 20, 44), "brown": (110, 62, 40), "floor": (178, 180, 192),
}
KEYS = list(COLOURS)
PALETTE_PATH = os.path.join(HERE, "palette.png")


def write_palette():
    img = np.zeros((64, 64, 3), np.uint8)
    for i, key in enumerate(KEYS):
        row, col = divmod(i, 8)
        img[row * 8:row * 8 + 8, col * 8:col * 8 + 8] = COLOURS[key]
    Image.fromarray(img).save(PALETTE_PATH)


def uv_of(key):
    row, col = divmod(KEYS.index(key), 8)
    return ((col + 0.5) / 8, 1 - (row + 0.5) / 8)


# ---------------------------------------------------------------- geometry
class Geo:
    """Closed shells collected as vertices plus faces with their own corner normals."""

    def __init__(self):
        self.verts, self.faces = [], []  # face = (indices, normals, colour)

    def add(self, verts, faces, colour, matrix=None):
        """colour is a palette key, or a list with one key per face."""
        m = matrix or Matrix()
        nm = m.to_3x3().inverted().transposed()
        base = len(self.verts)
        self.verts += [m @ Vector(v) for v in verts]
        for n_face, (idx, normals) in enumerate(faces):
            pts = [Vector(verts[i]) for i in idx]
            normal = Vector((0, 0, 0))
            for a, b in zip(pts, pts[1:] + pts[:1]):  # Newell
                normal += Vector(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
            normals = normals or [normal] * len(idx)
            self.faces.append(([base + i for i in idx], [(nm @ Vector(n)).normalized() for n in normals], colour[n_face] if isinstance(colour, list) else colour))

    def tris(self):
        return sum(len(f[0]) - 2 for f in self.faces)


def place(at, rot=(0, 0, 0)):
    rx, ry, rz = (math.radians(a) for a in rot)
    return Matrix.Translation(at) @ Matrix.Rotation(rz, 4, "Z") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rx, 4, "X")


def box(g, colour, size, at, bevel=0.08, rot=(0, 0, 0), top=(1, 1)):
    """Chamfered box (44 triangles, shaded round). bevel=0 gives a hard 12 triangle box.
    top scales the upper end in x and f, for tapered shapes."""
    half = [s / 2 for s in size]

    def taper(p):
        t = (p[2] / half[2] + 1) / 2
        return (p[0] * (1 + (top[0] - 1) * t), p[1] * (1 + (top[1] - 1) * t), p[2])

    bevel = min(bevel, min(half) * 0.9)
    verts, faces, index = [], [], {}

    def vert(corner, axis):
        key = (corner, axis if bevel else 0)
        if key not in index:
            p = [corner[a] * (half[a] - (0 if a == axis else bevel)) for a in range(3)]
            index[key] = len(verts)
            verts.append(taper(p))
        return index[key]

    def face(items):  # items = [(corner, axis)], wound outwards automatically
        idx = [vert(c, a) for c, a in items]
        pts = [Vector(verts[i]) for i in idx]
        centre = sum(pts, Vector()) / len(pts)
        if (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(centre) < 0:
            idx.reverse()
            items = items[::-1]
        normals = None
        if bevel:
            normals = [tuple(c[i] if i == a else 0 for i in range(3)) for c, a in items]
        faces.append((idx, normals))

    def corner(a, sa, b, sb, c, sc):
        out = [0, 0, 0]
        out[a], out[b], out[c] = sa, sb, sc
        return tuple(out)

    ring = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    for a in range(3):
        b, c = (a + 1) % 3, (a + 2) % 3
        for s in (-1, 1):
            face([(corner(a, s, b, u, c, v), a) for u, v in ring])
    if bevel:
        for a in range(3):  # edges running along axis a
            b, c = (a + 1) % 3, (a + 2) % 3
            for sb, sc in ring:
                lo, hi = corner(a, -1, b, sb, c, sc), corner(a, 1, b, sb, c, sc)
                face([(lo, b), (hi, b), (hi, c), (lo, c)])
        for x in (-1, 1):
            for y in (-1, 1):
                for z in (-1, 1):
                    face([((x, y, z), 0), ((x, y, z), 1), ((x, y, z), 2)])
    g.add(verts, faces, colour, place(at, rot))


def lathe(g, colour, profile, at=(0, 0, 0), sides=8, stretch=(1, 1), rot=(0, 0, 0), matrix=None, crease=50):
    """Revolves (radius, z) points, bottom to top. Ends with radius 0 become poles, others get a flat cap."""
    verts, rings = [], []
    for r, z in profile:
        if r <= 1e-6:
            rings.append([len(verts)] * sides)
            verts.append((0, 0, z))
        else:
            rings.append(list(range(len(verts), len(verts) + sides)))
            for i in range(sides):
                a = 2 * math.pi * (i + 0.5) / sides
                verts.append((r * math.cos(a) * stretch[0], r * math.sin(a) * stretch[1], z))
    seg = []  # profile normals (radial, up)
    for (r0, z0), (r1, z1) in zip(profile, profile[1:]):
        n = np.array((z1 - z0, r0 - r1), float)
        seg.append(n / np.linalg.norm(n))

    def pnormal(s, end, angle):
        n = seg[s]
        other = s - 1 if end == 0 else s + 1
        if 0 <= other < len(seg) and np.dot(n, seg[other]) > math.cos(math.radians(crease)):
            n = n + seg[other]
        return (math.cos(angle) * n[0] / stretch[0], math.sin(angle) * n[0] / stretch[1], n[1])

    faces = []
    for s in range(len(profile) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            corners = [(s, 0, i), (s, 0, j), (s + 1, 1, j), (s + 1, 1, i)]
            idx, normals = [], []
            for ring, end, k in corners:
                v = rings[ring][k]
                if v not in idx:
                    idx.append(v)
                    normals.append(pnormal(s, end, 2 * math.pi * (k + 0.5) / sides))
            faces.append((idx, normals))
    if profile[0][0] > 1e-6:
        faces.append((rings[0][::-1], None))
    if profile[-1][0] > 1e-6:
        faces.append((rings[-1], None))
    if isinstance(colour, list):  # one per profile segment, caps take the nearest
        caps = [colour[0]] * (profile[0][0] > 1e-6) + [colour[-1]] * (profile[-1][0] > 1e-6)
        colour = [c for c in colour for _ in range(sides)] + caps
    g.add(verts, faces, colour, matrix or place(at, rot))


def rod(g, colour, a, b, r0, r1, sides=6, soft=0.35):
    """Chamfer ended limb from a to b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    length = d.length
    m = Matrix.Translation(a) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    c0, c1 = r0 * soft, r1 * soft
    lathe(g, colour, [(r0 - c0, 0), (r0, c0), (r1, length - c1), (r1 - c1, length)], sides=sides, matrix=m)


def horn(g, colour, points, radii, sides=6):
    """Curved tube through points; a radius of 0 at the end makes a tip."""
    pts = [Vector(p) for p in points]
    verts, rings = [], []
    for k, (p, r) in enumerate(zip(pts, radii)):
        d = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        u = d.orthogonal() if k == 0 else (u - d * u.dot(d))
        u.normalize()
        v = d.cross(u)
        if r <= 0:
            rings.append([len(verts)] * sides)
            verts.append(tuple(p))
        else:
            rings.append(list(range(len(verts), len(verts) + sides)))
            for i in range(sides):
                a = 2 * math.pi * i / sides
                verts.append(tuple(p + (u * math.cos(a) + v * math.sin(a)) * r))
    faces = []
    for s in range(len(pts) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            idx, normals = [], []
            for ring, k in ((s, i), (s, j), (s + 1, j), (s + 1, i)):
                vi = rings[ring][k]
                if vi not in idx:
                    idx.append(vi)
                    n = Vector(verts[vi]) - pts[ring]
                    normals.append(n if n.length > 0 else pts[ring] - pts[ring - 1])
            faces.append((idx, normals))
    faces.append((rings[0][::-1], None))
    if radii[-1] > 0:
        faces.append((rings[-1], None))
    g.add(verts, faces, colour)


def slab(g, colour, outline, depth, at, rot=(0, 0, 0)):
    """Extrudes a 2D outline (x, z), counter clockwise seen from the front (+f)."""
    n = len(outline)
    verts = [(x, -depth / 2, z) for x, z in outline] + [(x, depth / 2, z) for x, z in outline]
    faces = [(list(range(n)), None), (list(range(2 * n - 1, n - 1, -1)), None)]
    faces += [([i, i + n, (i + 1) % n + n, (i + 1) % n], None) for i in range(n)]
    g.add(verts, faces, colour, place(at, rot))


def star(g, colour, radius, depth, at, rot=(0, 0, 0)):
    pts = []
    for i in range(10):
        a = math.pi / 2 + i * math.pi / 5
        r = radius if i % 2 == 0 else radius * 0.48
        pts.append((r * math.cos(a), r * math.sin(a)))
    # +f facing view has x mirrored, so reverse to keep the winding outward
    slab(g, colour, pts, depth, at, rot)


def cape(g, colour, rows, thickness):
    """Curved sheet hanging behind the back. rows = [(z, half width, f, wrap)], top first."""
    cols = (-1, -0.5, 0, 0.5, 1) if len(rows) > 3 else (-1, 0, 1)
    nr, nc = len(rows), len(cols)
    verts = []
    for side in (-1, 1):  # outer (rear), inner
        for z, w, f, wrap in rows:
            verts += [(u * w, f + wrap * u * u + (side + 1) / 2 * thickness, z) for u in cols]
    faces = []
    at = lambda s, r, c: s * nr * nc + r * nc + c
    quad = lambda a, b, c, d: faces.append(([a, b, c, d], None))
    for r in range(nr - 1):
        for c in range(nc - 1):
            quad(at(0, r, c), at(0, r + 1, c), at(0, r + 1, c + 1), at(0, r, c + 1))
            quad(at(1, r, c), at(1, r, c + 1), at(1, r + 1, c + 1), at(1, r + 1, c))
        quad(at(0, r, 0), at(1, r, 0), at(1, r + 1, 0), at(0, r + 1, 0))
        quad(at(0, r, nc - 1), at(0, r + 1, nc - 1), at(1, r + 1, nc - 1), at(1, r, nc - 1))
    for c in range(nc - 1):
        quad(at(0, 0, c), at(0, 0, c + 1), at(1, 0, c + 1), at(1, 0, c))
        quad(at(0, nr - 1, c), at(1, nr - 1, c), at(1, nr - 1, c + 1), at(0, nr - 1, c + 1))
    # make winding outward (signed volume positive)
    vol = sum(Vector(verts[f[0]]).dot(Vector(verts[f[i]]).cross(Vector(verts[f[i + 1]])))
              for f, _ in faces for i in range(1, len(f) - 1))
    if vol < 0:
        faces = [(f[::-1], n) for f, n in faces]
    g.add(verts, faces, colour)


# ---------------------------------------------------------------- characters
def soldier(leader=False):
    body, legs = Geo(), {}
    for side in (-1, 1):
        g = legs[side] = Geo()
        x = side * 0.25
        rod(g, "blue_dark", (x, 0, 0.3), (x, 0, 1.2), 0.22, 0.24, sides=6)
        box(g, "navy", (0.48, 0.66, 0.4), (x, 0.08, 0.2), bevel=0.12)

    # torso, belt, collar
    box(body, "blue", (0.94, 0.62, 1.05), (0, 0, 1.69), bevel=0.2, top=(1.08, 1.0))
    box(body, "navy", (0.99, 0.67, 0.18), (0, 0, 1.25), bevel=0.05)
    if not leader:
        box(body, "gold", (0.22, 0.06, 0.15), (0, 0.33, 1.25), bevel=0)
    # head and face
    lathe(body, "skin", [(0, 2.14), (0.31, 2.22), (0.42, 2.45), (0.41, 2.75), (0, 2.95)], sides=8)
    for side in (-1, 1):
        box(body, "black", (0.1, 0.05, 0.15), (side * 0.15, 0.405, 2.52), bevel=0)
    # helmet in one piece: rim, team stripe, dome
    band = "gold" if leader else "sky"
    lathe(body, ["blue_dark", "blue_dark", "blue", band, "blue", "blue", "blue", "blue"],
          [(0.54, 2.64), (0.64, 2.69), (0.56, 2.78), (0.55, 2.8), (0.54, 2.92), (0.51, 3.0), (0.41, 3.14),
           (0.23, 3.25), (0, 3.29)], sides=10, crease=60, stretch=(1.12, 1.12))

    # shoulders, arms, hands: held forward round the gun at x=+0.38, z=1.7
    for side in (-1, 1):
        lathe(body, "blue_dark", [(0, 1.93), (0.2, 1.99), (0.23, 2.11), (0.16, 2.24), (0, 2.29)],
              at=(side * 0.54, 0, -0.03), sides=6)
    right = [(0.57, 0, 2.02), (0.64, 0.08, 1.56), (0.43, 0.44, 1.52)]
    left = [(-0.57, 0, 2.02), (-0.5, 0.36, 1.55), (0.14, 0.68, 1.52)]
    for elbow_path in (right, left):
        s, e, h = elbow_path
        rod(body, "blue", s, e, 0.2, 0.19, sides=5)
        rod(body, "blue", e, h, 0.19, 0.16, sides=5)
    box(body, "skin", (0.31, 0.3, 0.29), (0.4, 0.47, 1.5), bevel=0.09)
    box(body, "skin", (0.31, 0.29, 0.27), (0.23, 0.73, 1.48), bevel=0.09)

    if leader:
        cape(body, "gold", [(2.25, 0.5, -0.45, 0.1), (1.75, 0.62, -0.55, 0.1), (0.85, 0.74, -0.74, 0.14)], 0.08)
        star(body, "white", 0.3, 0.06, (0, -0.64, 1.65), rot=(-10, 0, 0))
        horn(body, "gold", [(0, 0.05, 3.22), (0, -0.05, 3.55), (0, -0.3, 3.68), (0, -0.55, 3.56)],
             [0.09, 0.17, 0.14, 0], sides=6)
    else:
        box(body, "tan", (0.64, 0.34, 0.7), (0, -0.46, 1.72), bevel=0.12)
        rod(body, "sky", (-0.43, -0.46, 2.15), (0.43, -0.46, 2.15), 0.15, 0.15, sides=6)
    return body, legs


def horde_legs(colour, foot, spread, radius, foot_size, hip=1.1, sides=6, soft=True):
    legs = {}
    for side in (-1, 1):
        g = legs[side] = Geo()
        x = side * spread
        rod(g, colour, (x, 0, foot_size[2] * 0.6), (x, 0, hip + 0.1), radius * 0.9, radius, sides=sides)
        box(g, foot, foot_size, (x, 0.08, foot_size[2] / 2), bevel=foot_size[2] * 0.3 if soft else 0,
            top=(1, 1) if soft else (0.85, 0.8))
    return legs


def angry_face(g, f, z, gap, w, eye="white", brow="black", pupil=True):
    """Two slanted eyes under heavy brows that dip to the middle. f = front surface."""
    for side in (-1, 1):
        x = side * gap
        inner, outer = -side * w / 2, side * w / 2
        pts = [(inner, -w * 0.42), (outer, -w * 0.36), (outer, w * 0.42), (inner, w * 0.04)]
        if side < 0:
            pts = [(outer, -w * 0.36), (inner, -w * 0.42), (inner, w * 0.04), (outer, w * 0.42)]
        slab(g, eye, pts, 0.08, (x, f + 0.01, z))
        if pupil:
            box(g, "black", (w * 0.36, 0.05, w * 0.42), (x - side * w * 0.12, f + 0.06, z - w * 0.16), bevel=0)
        box(g, brow, (w * 1.3, 0.14, w * 0.34), (x, f + 0.05, z + w * 0.36), bevel=0, rot=(0, -side * 24, 0))


def grunt():
    body = Geo()
    legs = horde_legs("red_dark", "wine", 0.27, 0.23, (0.46, 0.6, 0.32), sides=5, soft=False)
    box(body, "red", (0.86, 0.66, 1.08), (0, 0, 1.6), bevel=0.22, top=(1.2, 1.05))
    box(body, "red", (1.24, 1.04, 1.04), (0, 0.06, 2.56), bevel=0.32)  # big head
    lathe(body, "red_dark", [(0.19, 3.02), (0.2, 3.18), (0.13, 3.29), (0, 3.31)], sides=5)  # toy peg
    angry_face(body, 0.58, 2.65, 0.28, 0.35)
    box(body, "wine", (0.6, 0.06, 0.18), (0, 0.565, 2.27), bevel=0)
    for x in (-0.17, 0.17):
        box(body, "white", (0.14, 0.05, 0.08), (x, 0.59, 2.32), bevel=0)
    for side in (-1, 1):
        rod(body, "red_dark", (side * 0.54, 0, 1.98), (side * 0.68, 0.72, 1.72), 0.19, 0.18, sides=5)
        box(body, "red", (0.42, 0.42, 0.4), (side * 0.68, 0.86, 1.7), bevel=0.13)
    return body, legs


def runner():
    body = Geo()
    legs = horde_legs("orange_dark", "wine", 0.2, 0.15, (0.3, 0.52, 0.26), sides=5, soft=False)
    box(body, "orange", (0.62, 0.48, 1.12), (0, 0.08, 1.62), bevel=0.19, top=(1.18, 1.0), rot=(-9, 0, 0))
    lathe(body, ["orange", "orange", "yellow", "yellow", "orange", "orange"],
          [(0, 2.13), (0.36, 2.26), (0.47, 2.68), (0.5, 2.72), (0.45, 2.94), (0.28, 3.1), (0, 3.18)],
          at=(0, 0.2, 0), sides=8)
    for side, z in ((-1, 2.98), (1, 2.72)):  # headband tails
        horn(body, "yellow", [(side * 0.06, -0.22, 2.85), (side * 0.18, -0.55, (z + 2.85) / 2 + 0.03), (side * 0.3, -0.9, z)],
             [0.08, 0.11, 0], sides=4)
    angry_face(body, 0.63, 2.5, 0.17, 0.23)
    for side, hand in ((-1, (-0.48, 0.66, 1.9)), (1, (0.5, -0.5, 1.55))):  # pumping arms
        shoulder = (side * 0.38, 0.14, 2.0)
        elbow = (side * 0.56, 0.22 if side < 0 else -0.18, 1.58 if side < 0 else 1.78)
        rod(body, "orange_dark", shoulder, elbow, 0.11, 0.1, sides=4)
        rod(body, "orange_dark", elbow, hand, 0.1, 0.09, sides=4)
        box(body, "orange", (0.24, 0.26, 0.24), hand, bevel=0)
    return body, legs


def brute():
    body = Geo()
    legs = horde_legs("wine", "black", 0.44, 0.31, (0.66, 0.76, 0.36))
    box(body, "maroon", (1.24, 0.88, 0.6), (0, 0, 1.26), bevel=0.2)
    box(body, "maroon", (1.6, 1.12, 1.25), (0, 0.04, 1.95), bevel=0.36, top=(1.14, 1.04))
    box(body, "steel", (1.34, 0.98, 0.2), (0, 0.02, 1.34), bevel=0.06)
    box(body, "gold", (0.34, 0.08, 0.28), (0, 0.52, 1.34), bevel=0.04)
    box(body, "maroon", (0.86, 0.82, 0.76), (0, 0.36, 2.74), bevel=0.24)  # small head, pushed forward
    angry_face(body, 0.77, 2.82, 0.2, 0.24, eye="yellow", pupil=False)
    box(body, "wine", (0.66, 0.2, 0.22), (0, 0.72, 2.47), bevel=0.06)  # jaw
    for side in (-1, 1):
        lathe(body, "bone", [(0.08, 0), (0, 0.22)], at=(side * 0.22, 0.79, 2.54), sides=5)
        lathe(body, "steel", [(0.52, 0), (0.52, 0.3), (0.28, 0.51), (0, 0.55)],
              at=(side * 1.06, 0, 2.3), sides=8, rot=(0, side * 20, 0))  # shoulder pads
        lathe(body, "bone", [(0.15, 0), (0, 0.4)], at=(side * 1.2, 0, 2.77), sides=6, rot=(0, side * 24, 0))
        rod(body, "wine", (side * 1.02, 0, 2.3), (side * 1.3, 0.28, 1.65), 0.27, 0.25)
        rod(body, "wine", (side * 1.3, 0.28, 1.65), (side * 1.2, 0.82, 1.35), 0.25, 0.3)
        box(body, "maroon", (0.64, 0.64, 0.6), (side * 1.18, 0.98, 1.3), bevel=0.2)
    return body, legs


def boss():
    body, legs = Geo(), {}
    for side in (-1, 1):
        g = legs[side] = Geo()
        x = side * 0.48
        rod(g, "wine", (x, 0, 0.3), (x, 0, 1.24), 0.3, 0.34, sides=10)
        box(g, "purple_dark", (0.74, 0.92, 0.46), (x, 0.1, 0.23), bevel=0.15)
        box(g, "gold", (0.66, 0.18, 0.16), (x, 0.56, 0.2), bevel=0.05)
        lathe(g, "gold", [(0.37, 0.46), (0.4, 0.52), (0.36, 0.64)], at=(x, 0, 0), sides=10)

    box(body, "boss_red", (1.34, 0.96, 0.7), (0, 0, 1.32), bevel=0.24)
    box(body, "boss_red", (1.66, 1.16, 1.3), (0, 0, 2.0), bevel=0.38, top=(1.16, 1.02))
    box(body, "black", (1.46, 1.06, 0.22), (0, 0, 1.38), bevel=0.07)
    lathe(body, "gold", [(0.24, 0), (0.24, 0.07), (0.15, 0.13), (0, 0.14)], at=(0, 0.52, 1.38), sides=8, rot=(-90, 0, 0))
    box(body, "purple", (1.24, 0.2, 0.86), (0, 0.55, 2.12), bevel=0.09, top=(1.12, 1))
    star(body, "gold", 0.33, 0.1, (0, 0.68, 2.14))
    # head
    box(body, "boss_red", (1.24, 1.02, 0.96), (0, 0.16, 3.02), bevel=0.32)
    angry_face(body, 0.68, 3.08, 0.28, 0.36, eye="yellow", pupil=True)
    box(body, "black", (0.66, 0.08, 0.22), (0, 0.65, 2.74), bevel=0)
    for x in (-0.22, 0.22):
        lathe(body, "bone", [(0.09, 0), (0, 0.24)], at=(x, 0.71, 2.64), sides=5)
    for x in (-0.07, 0.07):
        box(body, "bone", (0.11, 0.05, 0.08), (x, 0.69, 2.81), bevel=0)
    # crown
    lathe(body, "gold", [(0.45, 3.42), (0.48, 3.5), (0.48, 3.66), (0.53, 3.74), (0.42, 3.75)], at=(0, 0.12, 0), sides=10)
    for i in range(5):
        a = math.radians(90 + i * 72)
        x, f = 0.43 * math.cos(a), 0.12 + 0.43 * math.sin(a)
        lathe(body, "gold", [(0.13, 3.7), (0.02, 4.06)], at=(x, f, 0), sides=5)
        lathe(body, "gold", [(0, 4.0), (0.08, 4.07), (0, 4.14)], at=(x, f, 0), sides=6)
    box(body, "sky", (0.18, 0.08, 0.14), (0, 0.6, 3.58), bevel=0.04)
    for side in (-1, 1):
        s = side
        horn(body, "bone", [(s * 0.5, 0.12, 3.15), (s * 0.98, 0.12, 3.18), (s * 1.3, 0.16, 3.5), (s * 1.32, 0.2, 3.95)],
             [0.23, 0.2, 0.13, 0], sides=8)
        # pauldrons with spikes
        lathe(body, "purple", [(0.55, 0), (0.62, 0.11), (0.52, 0.4), (0.3, 0.56), (0, 0.6)],
              at=(s * 1.18, 0, 2.32), sides=10, rot=(0, s * 22, 0))
        lathe(body, "gold", [(0.6, 0), (0.66, 0.06), (0.62, 0.14)], at=(s * 1.18, 0, 2.31), sides=10, rot=(0, s * 22, 0))
        lathe(body, "bone", [(0.14, 0), (0, 0.42)], at=(s * 1.4, -0.05, 2.84), sides=6, rot=(0, s * 35, 0))
        # arms and fists
        rod(body, "boss_red", (s * 1.14, 0, 2.3), (s * 1.44, 0.3, 1.68), 0.27, 0.26, sides=8)
        rod(body, "boss_red", (s * 1.44, 0.3, 1.68), (s * 1.3, 0.82, 1.4), 0.26, 0.3, sides=8)
        rod(body, "gold", (s * 1.34, 0.66, 1.47), (s * 1.3, 0.86, 1.39), 0.37, 0.37, sides=10, soft=0.2)
        box(body, "wine", (0.74, 0.72, 0.68), (s * 1.28, 1.08, 1.33), bevel=0.23)
        for k in (-1, 1):
            box(body, "bone", (0.18, 0.14, 0.18), (s * 1.28 + k * 0.17, 1.45, 1.45), bevel=0.05)
    cape(body, "purple_dark", [(2.68, 0.85, -0.66, 0.14), (2.2, 1.02, -0.84, 0.2), (1.4, 1.2, -0.95, 0.22),
                               (0.36, 1.42, -1.18, 0.26)], 0.1)
    cape(body, "gold", [(0.5, 1.412, -1.20, 0.26), (0.34, 1.442, -1.225, 0.265)], 0.14)
    star(body, "gold", 0.46, 0.1, (0, -0.99, 1.68), rot=(-10, 0, 0))
    return body, legs


CHARACTERS = {  # name: (builder, faces_forward_plus_y, hip height, hip spread, triangle budget)
    "soldier": (soldier, True, 1.1, 0.25, 900),
    "leader": (lambda: soldier(True), True, 1.1, 0.25, 900),
    "grunt": (grunt, False, 1.1, 0.25, 500),
    "runner": (runner, False, 1.1, 0.2, 500),
    "brute": (brute, False, 1.1, 0.44, 900),
    "boss": (boss, False, 1.1, 0.48, 2500),
}


# ---------------------------------------------------------------- blender
def material():
    mat = bpy.data.materials.new("palette")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(PALETTE_PATH)
    tex.image.pack()
    tex.interpolation = "Closest"
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.42
    bsdf.inputs["Specular IOR Level"].default_value = 0.3
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def make_object(name, geo, mat, forward_plus_y, origin):
    turn = Matrix() if forward_plus_y else Matrix.Rotation(math.pi, 4, "Z")
    origin = turn @ Vector(origin)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([turn @ v - origin for v in geo.verts], [], [f[0] for f in geo.faces])
    mesh.materials.append(mat)
    uvs = mesh.uv_layers.new(name="UVMap")
    normals = []
    for poly, (_, ns, colour) in zip(mesh.polygons, geo.faces):
        poly.use_smooth = True
        for li, n in zip(poly.loop_indices, ns):
            uvs.data[li].uv = uv_of(colour)
            normals.append(turn.to_3x3() @ n)
    mesh.normals_split_custom_set(normals)
    assert not mesh.validate(), name
    obj = bpy.data.objects.new(name, mesh)
    obj.location = origin
    bpy.context.scene.collection.objects.link(obj)
    return obj


def roblox(v):
    return [round(v[0], 3), round(v[2], 3), round(-v[1], 3) + 0.0]


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    write_palette()
    mat = material()
    info, objects = {}, {}
    for name, (builder, plus_y, hip, spread, budget) in CHARACTERS.items():
        body, legs = builder()
        objs = [make_object(f"{name}_body", body, mat, plus_y, (0, 0, 0))]
        for side, suffix in ((-1, "legL"), (1, "legR")):
            objs.append(make_object(f"{name}_{suffix}", legs[side], mat, plus_y, (side * spread, 0, hip)))
        bpy.context.view_layer.update()
        meshes, total = {}, 0
        for obj in objs:
            pts = np.array([obj.matrix_world @ v.co for v in obj.data.vertices])
            lo, hi = pts.min(0), pts.max(0)
            obj.data.calc_loop_triangles()
            tris = len(obj.data.loop_triangles)
            total += tris
            size, centre = hi - lo, (lo + hi) / 2
            entry = {"size": [round(float(size[i]), 3) for i in (0, 2, 1)], "centre": roblox(centre.tolist()), "triangles": tris}
            if not obj.name.endswith("_body"):
                entry["hipPivot"] = roblox(tuple(obj.location))
            meshes[obj.name] = entry
        info[name] = {"facing": "-Z" if plus_y else "+Z", "triangles": total, "budget": budget, "meshes": meshes}
        print(f"{name:8s} {total:5d} / {budget}  height {max(m['centre'][1] + m['size'][1] / 2 for m in meshes.values()):.2f}")
        objects[name] = objs
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objs:
            obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, f"{name}.glb"), export_format="GLB",
                                  use_selection=True, export_yup=True, export_apply=True)
    with open(os.path.join(OUT, "characters.json"), "w") as f:
        json.dump(info, f, indent=1)
    return objects, info


# ---------------------------------------------------------------- previews
def instance(objs, x, y, yaw, scale=1.0):
    root = bpy.data.objects.new("root", None)
    bpy.context.scene.collection.objects.link(root)
    root.location, root.rotation_euler, root.scale = (x, y, 0), (0, 0, math.radians(yaw)), (scale,) * 3
    for obj in objs:
        copy = obj.copy()
        copy.parent = root
        copy.hide_render = False
        bpy.context.scene.collection.objects.link(copy)
    return root


def studio():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 960, 640
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("w")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.75, 0.82, 1.0, 1)
    bg.inputs["Strength"].default_value = 0.55
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.angle = 2.6, math.radians(15)
    sun.rotation_euler = (math.radians(45), 0, math.radians(-30))
    scene.collection.objects.link(sun)
    bpy.ops.mesh.primitive_plane_add(size=400)
    floor = bpy.context.object
    mat = bpy.data.materials.new("floor")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.36, 0.38, 0.46, 1)
    floor.data.materials.append(mat)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam


def shoot(cam, path, target, direction, distance, lens):
    d = Vector(direction).normalized()
    cam.location = Vector(target) + d * distance
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    bpy.context.scene.render.filepath = os.path.join(HERE, path)
    bpy.ops.render.render(write_still=True)


def previews(objects):
    for objs in objects.values():
        for o in objs:
            o.hide_render = True
    cam = studio()
    front = {n: (180 if CHARACTERS[n][1] else 0) for n in CHARACTERS}  # turn everyone to the camera
    row = []
    for name, x, s in (("soldier", -7.0, 1), ("leader", -5.0, 1), ("grunt", -2.9, 1), ("runner", -0.9, 1),
                       ("brute", 1.8, 1), ("boss", 5.9, 1.3)):
        row.append(instance(objects[name], x, 0, front[name] + 24, s))
    shoot(cam, "preview.png", (0, 0, 2.3), (0, -1, 0.3), 46, 100)
    for r in row:
        for c in r.children:
            bpy.data.objects.remove(c)
        bpy.data.objects.remove(r)
    # game view: squad from behind (large pair on the left, small squad) facing the horde
    instance(objects["soldier"], -8.2, -3, -8, 1.6)
    instance(objects["leader"], -5.2, -3, 8, 1.6)
    rng = np.random.default_rng(3)
    instance(objects["leader"], 4, -1.2, 0)
    for i in range(11):
        instance(objects["soldier"], 4 + (i % 4 - 1.5) * 1.6 + (i // 4) % 2 * 0.5, -3.2 - (i // 4) * 1.6, 0)
    for r in range(6):
        for c in range(9):
            kind = "runner" if rng.random() < 0.18 else "grunt"
            instance(objects[kind], -4 + c * 1.75 + rng.uniform(-0.3, 0.3), 9 + r * 1.7 + rng.uniform(-0.3, 0.3), 0)
    instance(objects["brute"], -2, 6, 0, 1.9)
    instance(objects["brute"], 9, 7, 0, 1.9)
    instance(objects["boss"], 2, 24, 0, 3)
    shoot(cam, "preview_back.png", (0, 9.5, 2.0), (0, -1, 0.7), 70, 70)


if __name__ == "__main__":
    objects, _ = build()
    if "--no-render" not in sys.argv:
        previews(objects)
