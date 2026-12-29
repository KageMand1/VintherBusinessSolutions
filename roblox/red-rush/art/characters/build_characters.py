"""Rebuilds every Red Rush character, the palette, the GLBs, characters.json and the previews.

    python build_characters.py              (add --no-render to skip the previews)

Units are studs. In Blender (Z up) soldiers face +Y and enemies face -Y, which the glTF
export (Y up) turns into -Z and +Z. Shapes are written in a local frame: x = the
character's right, f = forward, z = up. legL / legR are the character's own left / right.
"""
import json, math, os, sys
import numpy as np
import bpy
import bmesh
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
    # enemy armour and accents (appended, so older UVs keep their cells)
    "iron": (46, 40, 62), "iron_light": (132, 124, 156), "glow": (255, 244, 40), "wood": (150, 84, 40),
    "gem": (40, 236, 255), "flame": (255, 146, 16),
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

    def __init__(self, flat=False):
        self.flat = flat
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
            normals = [normal] * len(idx) if self.flat else (normals or [normal] * len(idx))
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


# ---------------------------------------------------------------- enemy shapes (flat shaded)
def hull(g, colour, points):
    """Convex chunk round a set of points, faces wound outwards."""
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in points]
    bmesh.ops.convex_hull(bm, input=vs)
    bm.verts.index_update()
    faces = [[v.index for v in f.verts] for f in bm.faces]
    coords = [v.co.copy() for v in bm.verts]
    bm.free()
    used = sorted({i for f in faces for i in f})
    new = {old: k for k, old in enumerate(used)}
    verts = [coords[i] for i in used]
    centre = sum(verts, Vector()) / len(verts)
    out = []
    for f in faces:
        idx = [new[i] for i in f]
        a, b, c = (verts[i] for i in idx[:3])
        if (b - a).cross(c - a).dot(a - centre) < 0:
            idx.reverse()
        out.append((idx, None))
    g.add([tuple(v) for v in verts], out, colour)


def ring(w, d, f, z, x=0.0, cut=0.28):
    """Eight corner cross section: width w, depth d, centred on (x, f) at height z."""
    a, b, ca, cb = w / 2, d / 2, w * cut / 2, d * cut / 2
    return [(x + px, f + pf, z) for px, pf in ((-a + ca, -b), (a - ca, -b), (a, -b + cb), (a, b - cb),
                                                (a - ca, b), (-a + ca, b), (-a, b - cb), (-a, -b + cb))]


def chunk(g, colour, *rings):
    hull(g, colour, [p for r in rings for p in r])


def plate(g, colour, outline, f, depth, x=0.0, z=0.0, side=1):
    """Convex outline (x, z) given for the character's right side, extruded from f - depth to f."""
    hull(g, colour, [(x + side * px, ff, z + pz) for px, pz in outline for ff in (f - depth, f)])


def spike(g, colour, base, tip, radius, sides=4):
    b, t = Vector(base), Vector(tip)
    d = (t - b).normalized()
    u = d.orthogonal().normalized()
    v = d.cross(u)
    hull(g, colour, [b + (u * math.cos(a) + v * math.sin(a)) * radius
                     for a in (2 * math.pi * (i + 0.5) / sides for i in range(sides))] + [t])


def tube(g, colour, points, radii, sides=5):
    horn(g, colour, points, radii, sides=sides)


def merge(g, part, pivot, pitch=0.0, yaw=0.0):
    """Adds a part built round the origin, tipped back by pitch degrees (face up) and moved to pivot."""
    m = place(pivot, (pitch, 0, yaw))
    nm = m.to_3x3()
    base = len(g.verts)
    g.verts += [m @ v for v in part.verts]
    g.faces += [([base + i for i in idx], [nm @ n for n in ns], c) for idx, ns, c in part.faces]


def face(g, w, f, gap, eye_w, eye_h, z):
    """Dark mask, slanted glowing eyes and a heavy brow that dips to the middle."""
    plate(g, "black", [(-w / 2, -eye_h * 0.75), (w / 2, -eye_h * 0.45), (w / 2, eye_h * 0.95), (-w / 2, eye_h * 0.7)],
          f + 0.02, 0.1, z=z)
    for s in (-1, 1):
        plate(g, "glow", [(-eye_w / 2, -eye_h * 0.45), (eye_w * 0.2, -eye_h * 0.5), (eye_w / 2, eye_h * 0.62),
                          (-eye_w / 2, eye_h * 0.02)], f + 0.07, 0.07, x=s * gap, z=z, side=s)


def brow(g, colour, gap, w, h, f, z, depth=0.2, slope=0.55):
    for s in (-1, 1):
        x0, x1 = 0.0, gap + w / 2
        plate(g, colour, [(x0, -h * 0.2), (x1, x1 * slope), (x1, x1 * slope + h), (x0, h)], f, depth, z=z, side=s)


def mouth(g, jaw, w, f, z, h, fang=0.2, teeth=3):
    """Gaping mouth: black hole, jutting lower jaw, upper teeth and two tusks."""
    plate(g, "black", [(-w / 2, 0), (w / 2, 0), (w * 0.36, h), (-w * 0.36, h)], f, 0.14, z=z)
    chunk(g, jaw, ring(w * 0.88, 0.22, f - 0.02, z - 0.17), ring(w * 1.14, 0.34, f + 0.02, z + 0.02))
    step = w * 0.68 / teeth
    for i in range(teeth):
        x = (i - (teeth - 1) / 2) * step
        hull(g, "white", [(x - step * 0.4, f + 0.03, z + h), (x + step * 0.4, f + 0.03, z + h),
                          (x, f + 0.04, z + h - h * 0.45), (x, f - 0.08, z + h)])
    for s in (-1, 1):
        spike(g, "bone", (s * w * 0.4, f + 0.11, z - 0.02), (s * w * 0.46, f + 0.17, z + fang), fang * 0.34)


def claws(g, at, spread, length, radius, down=(0, 0.55, -0.85), colour="bone"):
    x, f, z = at
    d = Vector(down).normalized()
    for k in (-1, 0, 1):
        base = Vector((x + k * spread, f, z))
        spike(g, colour, base, base + d * length + Vector((k * spread * 0.35, 0, 0)), radius)


def legs_of(thigh, boot, cap, spread, radius, width, length, height, knee=None, toe="bone"):
    """One leg per hip pivot (x = +-spread, z = 1.1). width stays below 2 * spread so they never touch."""
    legs = {}
    for s in (-1, 1):
        g = legs[s] = Geo(flat=True)
        x = s * spread
        tube(g, thigh, [(x, 0, 1.2), (x, 0.08, 0.68), (x, -0.02, 0.28)], [radius, radius * 0.84, radius * 0.8], sides=6)
        chunk(g, boot, ring(width, length, 0.12, 0, x=x), ring(width, length * 0.9, 0.1, height * 0.6, x=x),
              ring(width * 0.78, length * 0.55, -0.02, height * 1.25, x=x))
        if knee:
            chunk(g, knee, ring(radius * 1.9, 0.14, radius * 0.9 + 0.02, 0.56, x=x),
                  ring(radius * 1.4, 0.14, radius * 0.9, 0.86, x=x))
        if toe:
            spike(g, toe, (x, 0.12 + length / 2 - 0.05, height * 0.38), (x, 0.12 + length / 2 + 0.16, height * 0.55),
                  height * 0.24)
    return legs


def grunt():
    body = Geo(flat=True)
    legs = legs_of("red_dark", "iron", None, 0.27, 0.22, 0.46, 0.68, 0.34, knee="iron")
    # hips, belt and buckle
    chunk(body, "wine", ring(0.82, 0.6, -0.02, 0.98), ring(0.9, 0.66, 0, 1.3))
    chunk(body, "iron", ring(0.98, 0.74, 0.01, 1.2), ring(1.0, 0.76, 0.02, 1.42))
    plate(body, "gold", [(-0.19, -0.13), (0.19, -0.13), (0.19, 0.13), (-0.19, 0.13)], 0.46, 0.1, z=1.31)
    plate(body, "iron", [(-0.08, -0.05), (0.08, -0.05), (0.08, 0.05), (-0.08, 0.05)], 0.49, 0.04, z=1.31)
    plate(body, "iron", [(-0.2, 0.3), (0.2, 0.3), (0.09, -0.06), (-0.09, -0.06)], 0.42, 0.08, z=1.0)
    # hunched V torso and hump
    chunk(body, "red", ring(0.84, 0.64, 0.02, 1.38), ring(1.5, 0.94, 0.28, 2.18), ring(1.4, 0.94, 0.14, 2.62),
          ring(0.86, 0.6, -0.12, 3.0))
    # chest strap with studs
    hull(body, "iron", [(x, f, z + dz) for x, f, z in ((-0.62, 0.62, 2.3), (0.4, 0.5, 1.45)) for dz in (-0.14, 0.14)]
         + [(x, f - 0.2, z + dz) for x, f, z in ((-0.62, 0.62, 2.3), (0.4, 0.5, 1.45)) for dz in (-0.14, 0.14)])
    spike(body, "gold", (-0.11, 0.55, 1.88), (-0.11, 0.73, 1.88), 0.14)
    # head: small, low and pushed forward, face tipped up to the camera
    head = Geo(flat=True)
    chunk(head, "red", ring(0.62, 0.52, 0.02, -0.34), ring(0.9, 0.7, 0, 0.0), ring(0.84, 0.66, -0.02, 0.3),
          ring(0.5, 0.42, -0.06, 0.48))
    face(head, 0.82, 0.36, 0.21, 0.34, 0.24, 0.06)
    mouth(head, "red_dark", 0.6, 0.38, -0.36, 0.2, fang=0.25)
    chunk(head, "iron", ring(1.02, 0.84, 0, 0.26), ring(0.94, 0.78, -0.02, 0.48), ring(0.5, 0.42, -0.05, 0.66))
    brow(head, "iron_light", 0.21, 0.4, 0.13, 0.54, 0.17, depth=0.22, slope=0.42)
    spike(head, "iron_light", (0, -0.03, 0.6), (0, -0.05, 0.94), 0.15)
    for s in (-1, 1):
        tube(head, "bone", [(s * 0.44, 0.02, 0.36), (s * 0.73, 0.04, 0.48), (s * 0.82, 0.08, 0.86)], [0.15, 0.11, 0])
    merge(body, head, (0, 0.72, 2.42), pitch=16)
    # shoulder pads
    for s in (-1, 1):
        chunk(body, "iron", ring(0.6, 0.72, 0.1, 2.38, x=s * 0.86), ring(0.66, 0.76, 0.1, 2.6, x=s * 0.9),
              ring(0.3, 0.4, 0.08, 2.86, x=s * 0.84))
        chunk(body, "iron_light", ring(0.7, 0.8, 0.1, 2.34, x=s * 0.89), ring(0.73, 0.83, 0.1, 2.47, x=s * 0.9))
        spike(body, "bone", (s * 0.96, 0.1, 2.72), (s * 1.26, 0.1, 3.18), 0.17)
    # left arm: low clawed hand
    tube(body, "red", [(-0.82, 0.08, 2.34), (-1.06, 0.26, 1.82), (-0.86, 0.72, 1.42)], [0.2, 0.19, 0.2])
    chunk(body, "iron", ring(0.42, 0.42, 0.56, 1.44, x=-0.93), ring(0.4, 0.4, 0.68, 1.62, x=-0.93))
    chunk(body, "red", ring(0.4, 0.34, 0.8, 1.14, x=-0.84), ring(0.46, 0.4, 0.78, 1.46, x=-0.84))
    claws(body, (-0.84, 0.92, 1.18), 0.15, 0.34, 0.08)
    # right arm: club raised beside the head
    tube(body, "red", [(0.82, 0.08, 2.34), (1.22, 0.14, 1.84), (1.16, 0.62, 2.02)], [0.2, 0.19, 0.2])
    chunk(body, "red", ring(0.42, 0.42, 0.7, 1.86, x=1.17), ring(0.42, 0.42, 0.72, 2.22, x=1.17))
    tube(body, "wood", [(1.15, 0.78, 1.66), (1.19, 0.66, 2.5), (1.27, 0.52, 3.0)], [0.11, 0.11, 0.16], sides=6)
    chunk(body, "wood", ring(0.34, 0.34, 0.54, 2.86, x=1.26), ring(0.66, 0.66, 0.46, 3.28, x=1.33),
          ring(0.5, 0.5, 0.42, 3.6, x=1.36))
    chunk(body, "iron", ring(0.7, 0.7, 0.475, 3.1, x=1.315), ring(0.72, 0.72, 0.455, 3.24, x=1.33))
    for tip, base in (((1.98, 0.45, 3.34), (1.58, 0.46, 3.3)), ((0.76, 0.48, 3.42), (1.08, 0.46, 3.34)),
                      ((1.34, 1.05, 3.38), (1.33, 0.72, 3.32)), ((1.46, 0.36, 3.79), (1.36, 0.42, 3.55))):
        spike(body, "bone", base, tip, 0.13)
    return body, legs


def runner():
    body = Geo(flat=True)
    legs = legs_of("flame", "iron", None, 0.2, 0.15, 0.34, 0.6, 0.27, knee="yellow")
    chunk(body, "iron", ring(0.56, 0.44, 0, 1.0), ring(0.66, 0.5, 0.04, 1.3))
    plate(body, "yellow", [(-0.11, -0.09), (0.11, -0.09), (0.11, 0.09), (-0.11, 0.09)], 0.33, 0.08, z=1.2)
    # lean torso thrown forward
    chunk(body, "flame", ring(0.56, 0.44, 0.04, 1.28), ring(1.1, 0.66, 0.42, 2.06), ring(0.92, 0.6, 0.36, 2.38))
    a, b = (-0.42, 0.76, 2.1), (0.26, 0.4, 1.45)
    hull(body, "iron", [(p[0], p[1] + df, p[2] + dz) for p in (a, b) for df in (-0.14, 0.02) for dz in (-0.08, 0.08)])
    chunk(body, "yellow", ring(0.3, 0.1, 0.62, 1.55), ring(0.46, 0.1, 0.72, 1.9))
    # head
    head = Geo(flat=True)
    chunk(head, "flame", ring(0.4, 0.4, 0.08, -0.36), ring(0.82, 0.66, 0, -0.02), ring(0.76, 0.62, -0.02, 0.28),
          ring(0.36, 0.34, -0.1, 0.46))
    face(head, 0.74, 0.34, 0.19, 0.32, 0.23, 0.05)
    mouth(head, "flame", 0.46, 0.34, -0.33, 0.16, fang=0.19, teeth=2)
    brow(head, "iron", 0.19, 0.36, 0.11, 0.5, 0.15, depth=0.2, slope=0.55)
    for s in (-1, 1):  # long swept back horns
        tube(head, "yellow", [(s * 0.3, 0.06, 0.26), (s * 0.66, -0.08, 0.68), (s * 0.84, -0.42, 1.1),
                              (s * 0.9, -0.82, 1.4)], [0.2, 0.16, 0.1, 0])
    for k, (f, z, h) in enumerate(((0.14, 0.4, 0.42), (-0.1, 0.38, 0.5), (-0.3, 0.26, 0.42))):  # crest
        hull(head, "flame", [(-0.09, f + 0.14, z - 0.04), (0.09, f + 0.14, z - 0.04), (-0.09, f - 0.18, z - 0.14),
                            (0.09, f - 0.18, z - 0.14), (0, f - 0.3, z + h)])
    merge(body, head, (0, 0.72, 2.56), pitch=14)
    # scarf wrap with two tails flying out
    chunk(body, "purple", ring(0.78, 0.72, 0.52, 2.12), ring(0.94, 0.84, 0.54, 2.3), ring(0.66, 0.6, 0.52, 2.42))
    hull(body, "purple", [(-0.22, 0.92, 2.2), (0.22, 0.92, 2.2), (0, 0.82, 1.74), (0, 0.78, 2.2)])
    for p, q in (((-0.3, 0.34, 2.28), (-0.9, -0.05, 2.02)), ((-0.9, -0.05, 2.02), (-1.45, -0.5, 2.32)),
                 ((-1.45, -0.5, 2.32), (-1.9, -0.95, 2.1))):
        hull(body, "purple", [(v[0], v[1] + df, v[2] + dz) for v in (p, q) for df in (0, 0.08) for dz in (-0.17, 0.17)])
    # arms swept wide with long claws
    for s in (-1, 1):
        chunk(body, "iron", ring(0.34, 0.42, 0.36, 2.02, x=s * 0.54), ring(0.3, 0.36, 0.36, 2.34, x=s * 0.52))
        spike(body, "yellow", (s * 0.58, 0.36, 2.26), (s * 0.84, 0.3, 2.56), 0.11)
        tube(body, "flame", [(s * 0.52, 0.36, 2.14), (s * 0.94, 0.14, 1.72), (s * 1.02, 0.66, 1.5)],
             [0.16, 0.14, 0.14], sides=5)
        chunk(body, "iron", ring(0.3, 0.3, 0.52, 1.4, x=s * 1.01), ring(0.3, 0.3, 0.46, 1.66, x=s * 1.0))
        chunk(body, "flame", ring(0.3, 0.28, 0.76, 1.32, x=s * 1.03), ring(0.34, 0.32, 0.74, 1.58, x=s * 1.03))
        claws(body, (s * 1.03, 0.86, 1.38), 0.12, 0.55, 0.065, down=(s * 0.2, 0.7, -0.6))
    return body, legs


def brute():
    body = Geo(flat=True)
    legs = legs_of("wine", "iron", None, 0.44, 0.32, 0.72, 0.9, 0.42, knee="iron_light")
    chunk(body, "wine", ring(1.2, 0.86, 0, 0.98), ring(1.36, 0.96, 0, 1.45))
    chunk(body, "iron", ring(1.46, 1.08, 0.02, 1.24), ring(1.5, 1.1, 0.02, 1.54))
    plate(body, "gold", [(-0.26, -0.18), (0.26, -0.18), (0.26, 0.18), (-0.26, 0.18)], 0.68, 0.12, z=1.38)
    plate(body, "iron", [(-0.3, 0.3), (0.3, 0.3), (0.18, -0.08), (-0.18, -0.08)], 0.6, 0.1, z=0.95)
    # huge torso and hump
    chunk(body, "maroon", ring(1.34, 0.94, 0, 1.45), ring(2.2, 1.3, 0.14, 2.3), ring(1.9, 1.16, 0.02, 2.76),
          ring(1.1, 0.7, -0.14, 3.02))
    for f, z, h in ((-0.36, 2.9, 0.42), (-0.56, 2.56, 0.36), (-0.55, 2.16, 0.28)):  # spine spikes
        spike(body, "bone", (0, f, z), (0, f - h, z + h * 0.7), 0.17)
    # riveted chest plate
    hull(body, "iron", [(s * x, f, z) for s in (-1, 1) for x, f, z in
                        ((0.48, 0.73, 1.62), (0.9, 0.82, 2.22), (0.5, 0.92, 2.26), (0.5, 0.4, 1.6), (0.9, 0.4, 2.26))])
    hull(body, "iron_light", [(s * x, f, z) for s in (-1, 1) for x, f, z in
                              ((0.12, 0.86, 1.66), (0.2, 0.96, 2.1), (0.12, 0.5, 1.66), (0.2, 0.5, 2.1))])
    for s in (-1, 1):
        for x, f, z in ((0.42, 0.81, 1.78), (0.68, 0.84, 2.12)):
            spike(body, "gold", (s * x, f, z), (s * x, f + 0.14, z + 0.02), 0.11)
    # small head sunk between the shoulders
    head = Geo(flat=True)
    chunk(head, "maroon", ring(0.74, 0.6, 0.04, -0.38), ring(1.02, 0.78, 0, -0.04), ring(0.9, 0.72, -0.02, 0.24),
          ring(0.56, 0.46, -0.08, 0.42))
    face(head, 0.88, 0.4, 0.23, 0.34, 0.23, 0.05)
    mouth(head, "red", 0.72, 0.42, -0.36, 0.18, fang=0.46, teeth=3)
    chunk(head, "iron", ring(1.1, 0.86, 0, 0.23), ring(0.98, 0.8, -0.02, 0.42), ring(0.5, 0.42, -0.06, 0.58))
    brow(head, "iron_light", 0.23, 0.42, 0.13, 0.55, 0.16, depth=0.22, slope=0.4)
    for f, h in ((0.16, 0.24), (-0.14, 0.2)):
        spike(head, "bone", (0, f, 0.52), (0, f, 0.52 + h), 0.11)
    merge(body, head, (0, 0.84, 2.55), pitch=14)
    for s in (-1, 1):
        # layered spiked pauldrons
        chunk(body, "iron_light", ring(0.98, 1.14, 0.06, 2.34, x=s * 1.3), ring(1.04, 1.2, 0.06, 2.5, x=s * 1.32))
        chunk(body, "iron", ring(0.92, 1.06, 0.06, 2.46, x=s * 1.3), ring(0.96, 1.1, 0.06, 2.74, x=s * 1.3),
              ring(0.5, 0.6, 0.02, 3.1, x=s * 1.2))
        spike(body, "bone", (s * 1.45, 0.1, 2.9), (s * 1.84, 0.1, 3.5), 0.23, sides=5)
        spike(body, "bone", (s * 1.04, 0.3, 2.98), (s * 0.98, 0.42, 3.44), 0.14)
        spike(body, "bone", (s * 1.68, 0.3, 2.62), (s * 2.14, 0.38, 2.76), 0.14)
    # left arm: huge fist with a spiked bracer
    tube(body, "maroon", [(-1.26, 0.06, 2.4), (-1.68, 0.3, 1.76), (-1.46, 0.86, 1.34)], [0.3, 0.3, 0.3], sides=6)
    chunk(body, "iron", ring(0.72, 0.72, 0.62, 1.34, x=-1.55), ring(0.66, 0.66, 0.78, 1.68, x=-1.55))
    spike(body, "bone", (-1.84, 0.7, 1.5), (-2.22, 0.68, 1.68), 0.14)
    chunk(body, "red", ring(0.66, 0.56, 1.08, 0.78, x=-1.42), ring(0.8, 0.68, 1.06, 1.12, x=-1.43),
          ring(0.68, 0.56, 1.02, 1.42, x=-1.44))
    for k in (-1, 0, 1):
        spike(body, "bone", (-1.42 + k * 0.22, 1.36, 1.08), (-1.42 + k * 0.24, 1.6, 1.0), 0.1)
    # right arm and the war hammer
    tube(body, "maroon", [(1.26, 0.06, 2.4), (1.82, 0.22, 1.76), (1.66, 0.84, 1.76)], [0.3, 0.3, 0.3], sides=6)
    chunk(body, "iron", ring(0.66, 0.5, 0.56, 1.5, x=1.74), ring(0.66, 0.5, 0.56, 2.0, x=1.74))
    chunk(body, "red", ring(0.6, 0.6, 0.98, 1.5, x=1.62), ring(0.64, 0.64, 0.96, 1.98, x=1.62))
    tube(body, "wood", [(1.58, 1.08, 1.0), (1.72, 0.9, 2.2), (1.86, 0.7, 2.8)], [0.15, 0.15, 0.17], sides=6)
    chunk(body, "iron", ring(0.86, 0.74, 0.66, 2.62, x=1.86), ring(1.04, 0.92, 0.66, 2.84, x=1.88),
          ring(1.04, 0.92, 0.62, 3.14, x=1.9), ring(0.86, 0.74, 0.6, 3.34, x=1.92))
    chunk(body, "iron_light", ring(1.1, 0.98, 0.64, 2.9, x=1.89), ring(1.1, 0.98, 0.62, 3.06, x=1.9))
    for base, tip in (((2.36, 0.64, 2.98), (2.82, 0.64, 2.98)), ((1.42, 0.64, 2.98), (1.04, 0.64, 2.98)),
                      ((1.9, 1.06, 2.98), (1.9, 1.5, 2.98)), ((1.92, 0.6, 3.28), (1.96, 0.56, 3.58))):
        spike(body, "bone", base, tip, 0.2)
    return body, legs


def boss():
    body = Geo(flat=True)
    legs = legs_of("wine", "iron", None, 0.48, 0.34, 0.8, 0.98, 0.46, knee="gold", toe="gold")
    for s, g in legs.items():
        lathe(g, "gold", [(0.34, 0.5), (0.38, 0.57), (0.33, 0.66)], at=(s * 0.48, 0.02, 0), sides=8)
    chunk(body, "wine", ring(1.34, 0.94, 0, 0.98), ring(1.46, 1.02, 0, 1.5))
    chunk(body, "iron", ring(1.58, 1.16, 0.02, 1.28), ring(1.62, 1.18, 0.02, 1.62))
    chunk(body, "gold", ring(1.64, 1.2, 0.02, 1.56), ring(1.64, 1.2, 0.02, 1.64))
    # tabard between the legs
    plate(body, "purple", [(-0.34, 0.45), (0.34, 0.45), (0.26, -0.12), (0, -0.28), (-0.26, -0.12)], 0.66, 0.1, z=1.28)
    plate(body, "gold", [(-0.3, -0.09), (0, -0.28), (0.3, -0.09), (0, -0.16)], 0.7, 0.06, z=1.28)
    lathe(body, "gold", [(0.27, 0), (0.27, 0.08), (0.16, 0.16), (0, 0.17)], at=(0, 0.62, 1.45), sides=8, rot=(-90, 0, 0))
    # torso, layered breastplate, chest gem
    chunk(body, "boss_red", ring(1.46, 1.0, 0, 1.6), ring(2.3, 1.36, 0.08, 2.55), ring(1.9, 1.16, 0, 3.0),
          ring(1.1, 0.7, -0.1, 3.2))
    hull(body, "iron", [(s * x, f, z) for s in (-1, 1) for x, f, z in
                        ((0.5, 0.74, 1.72), (1.02, 0.84, 2.45), (0.6, 0.86, 2.68), (0.6, 0.4, 1.7), (1.0, 0.4, 2.68))])
    plate(body, "gold", [(-0.5, 0), (0, -0.56), (0.5, 0), (0, 0.42)], 0.97, 0.16, z=2.14)
    hull(body, "gem", [(-0.34, 0.96, 2.14), (0.34, 0.96, 2.14), (0, 0.96, 2.46), (0, 0.96, 1.77), (0, 1.17, 2.14)])
    for s in (-1, 1):
        spike(body, "gold", (s * 0.7, 0.84, 2.4), (s * 0.7, 0.99, 2.4), 0.13)
    # high collar behind the head
    for s in (-1, 1):
        hull(body, "purple", [(s * x, f, z) for x, f, z in ((0.2, -0.45, 2.7), (1.2, -0.3, 2.8), (1.36, -0.4, 4.0),
             (0.7, -0.62, 3.72), (0.2, -0.72, 2.7), (1.1, -0.6, 2.8), (1.3, -0.56, 3.94))])
        spike(body, "gold", (s * 1.3, -0.46, 3.9), (s * 1.52, -0.42, 4.36), 0.13)
    # head
    head = Geo(flat=True)
    chunk(head, "boss_red", ring(0.9, 0.72, 0.04, -0.5), ring(1.24, 0.94, 0, -0.06), ring(1.1, 0.88, -0.02, 0.32),
          ring(0.72, 0.6, -0.08, 0.54))
    face(head, 1.08, 0.48, 0.28, 0.42, 0.29, 0.06)
    mouth(head, "maroon", 0.82, 0.5, -0.46, 0.23, fang=0.4, teeth=4)
    brow(head, "iron", 0.28, 0.5, 0.15, 0.68, 0.2, depth=0.26, slope=0.42)
    spike(head, "gold", (0, 0.66, 0.24), (0, 0.72, -0.04), 0.1)
    # crown: band, five tall points, gems
    chunk(head, "gold", ring(1.02, 0.86, 0, 0.36), ring(1.12, 0.96, 0, 0.66))
    for x, f, h, r in ((0, 0.4, 0.62, 0.2), (-0.42, 0.3, 0.46, 0.17), (0.42, 0.3, 0.46, 0.17),
                       (-0.3, -0.34, 0.42, 0.16), (0.3, -0.34, 0.42, 0.16)):
        spike(head, "gold", (x, f, 0.62), (x * 1.18, f * 1.18, 0.66 + h), r)
    hull(head, "gem", [(-0.13, 0.48, 0.51), (0.13, 0.48, 0.51), (0, 0.48, 0.66), (0, 0.48, 0.38), (0, 0.58, 0.51)])
    for s in (-1, 1):
        tube(head, "bone", [(s * 0.52, 0.02, 0.12), (s * 1.08, 0.02, 0.14), (s * 1.46, 0.08, 0.55),
                            (s * 1.44, 0.18, 1.1)], [0.27, 0.23, 0.15, 0], sides=7)
        for x in (0.86, 1.14):
            lathe(head, "gold", [(0.27 - (x - 0.86) * 0.14, -0.06), (0.27 - (x - 0.86) * 0.14, 0.06)],
                  at=(s * x, 0.025, 0.14 + (x - 0.86) * 0.2), sides=7, rot=(0, s * (80 if x < 1 else 62), 0))
    merge(body, head, (0, 0.62, 3.12), pitch=12)
    for s in (-1, 1):
        # three layer pauldrons
        chunk(body, "gold", ring(1.14, 1.3, 0, 2.42, x=s * 1.45), ring(1.22, 1.38, 0, 2.58, x=s * 1.48))
        chunk(body, "purple", ring(1.1, 1.24, 0, 2.56, x=s * 1.46), ring(1.12, 1.26, 0, 2.8, x=s * 1.46),
              ring(0.8, 0.9, 0, 3.04, x=s * 1.38))
        chunk(body, "gold", ring(0.86, 0.96, 0, 2.98, x=s * 1.4), ring(0.82, 0.92, 0, 3.08, x=s * 1.39))
        chunk(body, "iron", ring(0.74, 0.82, 0, 3.04, x=s * 1.38), ring(0.4, 0.46, 0, 3.36, x=s * 1.32))
        spike(body, "bone", (s * 1.62, 0, 3.08), (s * 2.14, 0, 3.66), 0.21, sides=5)
        spike(body, "bone", (s * 1.92, 0.3, 2.74), (s * 2.4, 0.36, 2.98), 0.16)
        # arms and huge gauntlets
        tube(body, "boss_red", [(s * 1.36, 0, 2.5), (s * 1.82, 0.26, 1.86), (s * 1.66, 0.84, 1.52)],
             [0.3, 0.29, 0.3], sides=7)
        chunk(body, "gold", ring(0.82, 0.56, 0.7, 1.3, x=s * 1.68), ring(0.82, 0.56, 0.58, 1.86, x=s * 1.72))
        chunk(body, "iron", ring(0.86, 0.66, 1.14, 0.84, x=s * 1.63), ring(1.04, 0.84, 1.12, 1.24, x=s * 1.66),
              ring(0.9, 0.7, 1.04, 1.74, x=s * 1.68))
        chunk(body, "gold", ring(1.08, 0.88, 1.11, 1.3, x=s * 1.665), ring(1.07, 0.87, 1.1, 1.42, x=s * 1.67))
        for k in (-1, 0, 1):
            spike(body, "bone", (s * 1.65 + k * 0.28, 1.46, 1.12), (s * 1.65 + k * 0.32, 1.76, 1.04), 0.13)
        spike(body, "bone", (s * 2.08, 0.86, 1.62), (s * 2.42, 0.82, 1.98), 0.15)
    # cape, gold hem, emblem on the back
    cape(body, "purple", [(2.95, 0.95, -0.66, 0.1), (2.3, 1.4, -0.98, 0.18), (1.4, 1.72, -1.2, 0.22),
                          (0.36, 2.05, -1.42, 0.28)], 0.1)
    cape(body, "gold", [(0.52, 1.996, -1.437, 0.272), (0.34, 2.068, -1.47, 0.282)], 0.14)
    star(body, "gold", 0.5, 0.1, (0, -1.19, 1.8), rot=(-12, 0, 0))
    return body, legs


CHARACTERS = {  # name: (builder, faces_forward_plus_y, hip height, hip spread, triangle budget)
    "soldier": (soldier, True, 1.1, 0.25, 900),
    "leader": (lambda: soldier(True), True, 1.1, 0.25, 900),
    "grunt": (grunt, False, 1.1, 0.25, 1100),
    "runner": (runner, False, 1.1, 0.2, 1100),
    "brute": (brute, False, 1.1, 0.44, 1800),
    "boss": (boss, False, 1.1, 0.48, 3500),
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
    scene = bpy.context.scene
    out = os.path.join("..", "previews")

    def clear(roots):
        for r in roots:
            for c in list(r.children):
                bpy.data.objects.remove(c)
            bpy.data.objects.remove(r)

    enemies = (("grunt", -6.6), ("runner", -3.4), ("brute", 0.6), ("boss", 5.8))
    scene.render.resolution_x, scene.render.resolution_y = 1400, 640
    for name, yaw, tilt in (("front.png", 0, 0.32), ("back.png", 180, 0.45)):
        row = [instance(objects[n], x, 0, yaw) for n, x in enemies]
        shoot(cam, os.path.join(out, name), (-0.1, 0, 2.2), (0, -1, tilt), 56, 122)
        clear(row)
    # game view: 35 degrees above, phone shaped, a grunt is about 80 pixels tall
    rng = np.random.default_rng(3)
    crowd = []
    kinds = ["grunt"] * 30 + ["runner"] * 5
    rng.shuffle(kinds)
    for i, kind in enumerate(kinds):
        r, c = divmod(i, 7)
        crowd.append(instance(objects[kind], (c - 3) * 2.8 + rng.uniform(-0.35, 0.35),
                              r * 3.1 + rng.uniform(-0.35, 0.35), rng.uniform(-8, 8)))
    for x in (-6, 6):
        crowd.append(instance(objects["brute"], x, 19, 0, 1.6))
    crowd.append(instance(objects["boss"], 0, 26, 0, 2.3))
    for i in range(9):
        crowd.append(instance(objects["soldier"], (i % 3 - 1) * 1.7, -11 - (i // 3) * 1.7, 0))
    scene.render.resolution_x, scene.render.resolution_y = 720, 1280
    e = math.radians(35)
    shoot(cam, os.path.join(out, "game.png"), (0, 9, 1.5), (0, -math.cos(e), math.sin(e)), 112, 70)


if __name__ == "__main__":
    objects, _ = build()
    if "--no-render" not in sys.argv:
        previews(objects)
