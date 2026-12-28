"""Render raw icons: python render.py name [name ...] -> raw/<name>.png"""
import bpy, bmesh, sys, os, math, random, colorsys
from mathutils import Vector, Matrix
HERE = os.path.dirname(os.path.abspath(__file__))
ART = '/home/claude/VintherBusinessSolutions/roblox/red-rush/art'
BOSS = '/tmp/art2/characters/boss.glb'
RES = 400
R = math.radians

def lin(c):
    f = lambda v: v/12.92 if v <= 0.04045 else ((v+0.055)/1.055)**2.4
    return tuple(f(v/255) for v in c) + (1.0,)

_mats = {}
def mat(col, rough=0.3, metal=0.0, emit=0.12, bottom=None, zr=(-1, 1), spec=0.5):
    """glossy material; optional vertical gradient bottom->col over world z in zr"""
    key = (col, rough, metal, emit, bottom, zr, spec)
    if key in _mats: return _mats[key]
    m = bpy.data.materials.new('m'); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Specular IOR Level'].default_value = spec
    b.inputs['Base Color'].default_value = lin(col)
    b.inputs['Emission Color'].default_value = lin(col)
    b.inputs['Emission Strength'].default_value = emit
    if bottom:
        g = nt.nodes.new('ShaderNodeNewGeometry'); s = nt.nodes.new('ShaderNodeSeparateXYZ')
        r = nt.nodes.new('ShaderNodeMapRange'); x = nt.nodes.new('ShaderNodeMix'); x.data_type = 'RGBA'
        nt.links.new(g.outputs['Position'], s.inputs[0]); nt.links.new(s.outputs['Z'], r.inputs['Value'])
        r.inputs['From Min'].default_value, r.inputs['From Max'].default_value = zr
        nt.links.new(r.outputs['Result'], x.inputs['Factor'])
        x.inputs['A'].default_value = lin(bottom); x.inputs['B'].default_value = lin(col)
        nt.links.new(x.outputs['Result'], b.inputs['Base Color'])
        nt.links.new(x.outputs['Result'], b.inputs['Emission Color'])
    _mats[key] = m
    return m

def flat(col, strength=1.0):
    m = bpy.data.materials.new('e'); m.use_nodes = True
    nt = m.node_tree; e = nt.nodes.new('ShaderNodeEmission')
    e.inputs['Color'].default_value = lin(col); e.inputs['Strength'].default_value = strength
    nt.links.new(e.outputs[0], nt.nodes['Material Output'].inputs['Surface'])
    return m

def add(name, verts, faces, m, bevel=0.0, seg=3, smooth=True):
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.update()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    me.materials.append(m)
    finish(o, bevel, seg, smooth)
    return o

def finish(o, bevel, seg=3, smooth=True):
    if smooth:
        for p in o.data.polygons: p.use_smooth = True
        o.data.set_sharp_from_angle(angle=R(38))
    if bevel > 0:
        md = o.modifiers.new('b', 'BEVEL'); md.width = bevel; md.segments = seg
        md.limit_method = 'ANGLE'; md.angle_limit = R(30); md.harden_normals = False
        for p in o.data.polygons: p.use_smooth = True

def prism(pts, d, m, y=0.0, bevel=0.08, seg=3, name='p'):
    """extrude 2D (x,z) outline along y, centred at y"""
    n = len(pts)
    v = [(x, y-d/2, z) for x, z in pts] + [(x, y+d/2, z) for x, z in pts]
    f = [list(range(n)), [n+i for i in range(n)][::-1]]
    for i in range(n):
        j = (i+1) % n; f.append([i, n+i, n+j, j])
    return add(name, v, f, m, bevel, seg)

def inset(pts, t):
    """mitre offset of a ccw polygon inward by t"""
    n = len(pts); out = []
    area = sum(pts[i][0]*pts[(i+1) % n][1]-pts[(i+1) % n][0]*pts[i][1] for i in range(n))
    s = 1 if area > 0 else -1
    for i in range(n):
        a, b, c = Vector(pts[i-1]), Vector(pts[i]), Vector(pts[(i+1) % n])
        e1 = (b-a).normalized(); e2 = (c-b).normalized()
        n1 = Vector((-e1.y, e1.x))*s; n2 = Vector((-e2.y, e2.x))*s
        k = max(1+n1.dot(n2), 0.25)
        p = b + (n1+n2)*(t/k); out.append((p.x, p.y))
    return out

def candy(pts, d, side, face, t=0.14, y=0.0, bev=0.09):
    """two-layer chunky shape: darker body, lighter raised face"""
    a = prism(pts, d, side, y, bevel=bev)
    b = prism(inset(pts, t), 0.16, face, y-d/2-0.03, bevel=0.07)
    return [a, b]

def star_pts(r1, r2, n=5, cx=0, cz=0, rot=90):
    return [(cx+(r1 if i % 2 == 0 else r2)*math.cos(R(rot+i*180/n)),
             cz+(r1 if i % 2 == 0 else r2)*math.sin(R(rot+i*180/n))) for i in range(2*n)]

def rrect(w, h, r, cx=0, cz=0, n=5):
    pts = []
    for sx, sz, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for i in range(n+1):
            a = R(a0+90*i/n)
            pts.append((cx+sx*(w/2-r)+r*math.cos(a), cz+sz*(h/2-r)+r*math.sin(a)))
    return pts

def box(size, loc, m, bevel=0.06, rot=(0, 0, 0), name='box'):
    x, y, z = (s/2 for s in size)
    v = [(sx*x, sy*y, sz*z) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    f = [[0,1,3,2],[4,6,7,5],[0,4,5,1],[2,3,7,6],[0,2,6,4],[1,5,7,3]]
    o = add(name, v, f, m, bevel)
    o.location = loc; o.rotation_euler = [R(a) for a in rot]
    return o

def cyl(r1, r2, h, loc, m, n=40, bevel=0.05, rot=(0, 0, 0)):
    v = [(r1*math.cos(2*math.pi*i/n), r1*math.sin(2*math.pi*i/n), -h/2) for i in range(n)]
    if r2 > 0:
        v += [(r2*math.cos(2*math.pi*i/n), r2*math.sin(2*math.pi*i/n), h/2) for i in range(n)]
        f = [list(range(n))[::-1], list(range(n, 2*n))] + [[i, (i+1) % n, n+(i+1) % n, n+i] for i in range(n)]
    else:
        v.append((0, 0, h/2))
        f = [list(range(n))[::-1]] + [[i, (i+1) % n, n] for i in range(n)]
    o = add('cyl', v, f, m, bevel)
    o.location = loc; o.rotation_euler = [R(a) for a in rot]
    return o

def ball(r, loc, m, scale=(1, 1, 1), rot=(0, 0, 0), sub=4):
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    me = bpy.data.meshes.new('s'); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new('s', me); bpy.context.collection.objects.link(o); me.materials.append(m)
    for p in me.polygons: p.use_smooth = True
    o.location = loc; o.scale = scale; o.rotation_euler = [R(a) for a in rot]
    return o

def tube(path, radii, m, n=20):
    """tapered tube along points"""
    v = []; f = []
    P = [Vector(p) for p in path]
    for i, p in enumerate(P):
        t = (P[min(i+1, len(P)-1)]-P[max(i-1, 0)]).normalized()
        a = t.orthogonal().normalized() if i == 0 else (a - t*a.dot(t)).normalized()
        b = t.cross(a)
        v += [tuple(p+(a*math.cos(2*math.pi*k/n)+b*math.sin(2*math.pi*k/n))*radii[i]) for k in range(n)]
    for i in range(len(P)-1):
        for k in range(n):
            f.append([i*n+k, i*n+(k+1) % n, (i+1)*n+(k+1) % n, (i+1)*n+k])
    f.append(list(range(n))[::-1]); f.append([(len(P)-1)*n+k for k in range(n)])
    return add('tube', v, f, m)

def group(objs, loc=(0, 0, 0), rot=(0, 0, 0), scale=1.0):
    e = bpy.data.objects.new('g', None); bpy.context.collection.objects.link(e)
    for o in objs:
        if o.parent is None: o.parent = e
    e.location = loc; e.rotation_euler = [R(a) for a in rot]; e.scale = (scale,)*3
    return e

def collect(fn, *a, **k):
    before = set(bpy.context.collection.objects)
    fn(*a, **k)
    return [o for o in bpy.context.collection.objects if o not in before]

GOLD, GOLD_HI, GOLD_D, ORANGE = (255, 204, 26), (255, 232, 92), (226, 140, 8), (240, 156, 0)
def gold(z=(-1.2, 1.2), rough=0.22):
    return mat((255, 222, 56), rough, 0.35, 0.16, bottom=(245, 160, 6), zr=z)

# ---------------------------------------------------------------- icons
def make_coin(detail=True):
    n = 72
    body = gold((-1.3, 1.3))
    side = mat((236, 155, 10), 0.25, 0.4, 0.14)
    cyl(1.2, 1.2, 0.34, (0, 0, 0), side, n, bevel=0.04, rot=(90, 0, 0))
    if detail:  # reeded edge
        for i in range(56):
            a = 2*math.pi*i/56
            box((0.07, 0.25, 0.06), (1.205*math.cos(a), 0.01, 1.205*math.sin(a)), mat((255, 196, 35), 0.25, 0.4, 0.16),
                0.015, rot=(0, -math.degrees(a)+90, 0))
    # recessed face
    cyl(0.93, 0.93, 0.06, (0, -0.18, 0), mat((255, 190, 18), 0.3, 0.3, 0.16, bottom=(255, 214, 50), zr=(-0.9, 0.9)), n, rot=(90, 0, 0), bevel=0.01)
    # raised rim (lathe)
    prof = [(1.21, -0.15), (1.19, -0.26), (1.11, -0.31), (1.00, -0.31), (0.93, -0.27), (0.90, -0.19), (0.90, -0.1)]
    v = []; f = []
    for i in range(n):
        a = 2*math.pi*i/n
        v += [(r*math.cos(a), y, r*math.sin(a)) for r, y in prof]
    k = len(prof)
    for i in range(n):
        j = (i+1) % n
        for q in range(k-1):
            f.append([i*k+q, j*k+q, j*k+q+1, i*k+q+1])
    add('rim', v, f, body)
    # embossed star: faceted
    sp = star_pts(0.77, 0.36, cz=-0.03)
    for i in range(10):
        a, b = sp[i], sp[(i+1) % 10]
        ang = math.atan2((a[1]+b[1])/2, (a[0]+b[0])/2)
        li = math.cos(ang - R(115))
        col = (255, 244, 140) if li > 0.55 else (255, 222, 62) if li > -0.1 else (236, 160, 8) if li > -0.75 else (214, 128, 0)
        fm = mat(col, 0.25, 0.2, 0.35)
        add('sf', [(a[0], -0.27, a[1]), (b[0], -0.27, b[1]), (0, -0.46, -0.03)], [[0, 1, 2]], fm, smooth=False)
    prism(star_pts(0.87, 0.425, cz=-0.03), 0.08, mat((220, 135, 0), 0.3, 0.3, 0.15), y=-0.23, bevel=0.02)

def coin():
    g = group(collect(make_coin), rot=(-9, -10, 27))
    # glossy crescent on the raised rim
    def arc(a0, a1, r, w, col):
        pts = [(r*math.cos(R(a)), -0.335, r*math.sin(R(a))) for a in range(a0, a1+1, 4)]
        k = len(pts)-1
        return tube(pts, [max(w*math.sin(math.pi*i/k), 0.004) for i in range(k+1)], flat(col), 10)
    group([arc(96, 190, 1.055, 0.075, (255, 255, 225)), arc(282, 350, 1.055, 0.045, (255, 236, 140))], rot=(-9, -10, 27))

def gem():
    n = 8
    def ring(r, z, off=0.0):
        return [Vector((r*math.cos(2*math.pi*(i+off)/n), r*math.sin(2*math.pi*(i+off)/n), z)) for i in range(n)]
    t = ring(0.80, 0.68, 0.5); m1 = ring(1.15, 0.38, 0.0); g = ring(1.34, 0.05, 0.5); tip = Vector((0, 0, -1.32))
    faces = [list(t)]
    for i in range(n):
        j = (i+1) % n
        faces.append([t[i], m1[j], t[j]])                 # star facet
        faces.append([t[i], g[i], m1[j]]) ; faces.append([m1[j], g[i], g[j]])
        mid = (g[i]+g[j])/2; low = Vector((mid.x*0.5, mid.y*0.5, -0.6))
        faces.append([g[i], low, mid]); faces.append([mid, low, g[j]])
        faces.append([g[i], tip, low]); faces.append([low, tip, g[j]])
    tilt = Matrix.Rotation(R(26), 3, 'X') @ Matrix.Rotation(R(6), 3, 'Z')
    ramp = [(0.0, (18, 52, 190)), (0.3, (12, 102, 232)), (0.52, (0, 160, 250)), (0.72, (40, 214, 255)), (0.88, (140, 244, 255)), (1.0, (232, 255, 255))]
    def rc(v):
        v = min(max(v, 0), 1)
        for (a, ca), (b, cb) in zip(ramp, ramp[1:]):
            if v <= b:
                u = (v-a)/(b-a); return tuple(round(x+(y-x)*u) for x, y in zip(ca, cb))
    L = Vector((-0.55, -0.62, 0.62)).normalized()
    random.seed(5)
    for fi, fc in enumerate(faces):
        c = sum(fc, Vector())/len(fc)
        nm = (fc[1]-fc[0]).cross(fc[2]-fc[0]).normalized()
        if nm.dot(c - Vector((0, 0, 0))) < 0: nm = -nm
        nw = tilt @ nm
        val = 0.38 + 0.52*nw.dot(L) + (0.13 if fi % 2 else -0.05) - 0.10*(c.x/1.3)
        if fi == 0: val = 0.78
        o = add('f', [tuple(tilt @ v) for v in fc], [list(range(len(fc)))], flat(rc(val)), smooth=False)
        # thin light facet edges
        pts = [tilt @ v for v in fc]
        cw = sum(pts, Vector())/len(pts)
        if (tilt @ nm).y < 0.1:
            for a, b in zip(pts, pts[1:]+pts[:1]):
                tube([a, b], [0.009, 0.009], flat((150, 232, 255)), 6)
    # table glare
    tp = [tilt @ v for v in t]
    c = sum(tp, Vector())/n
    s = sorted(tp, key=lambda p: p.x - p.z*0.3)[:3]
    add('gl', [tuple(p.lerp(c, 0.12)+Vector((0, -0.012, 0.012))) for p in sorted(s, key=lambda p: math.atan2(p.y-c.y, p.x-c.x))], [[0, 1, 2]], flat((235, 255, 255)), smooth=False)

def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    bpy.context.view_layer.update()
    for o in new:
        if o.type == 'MESH':
            mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
            o.data.transform(mw); o.matrix_world = Matrix()
    return [o for o in new if o.type == 'MESH']

def brighten(objs, sat=1.15, val=1.15, lift=0.04, emit=0.18, rough=0.32):
    import numpy as np
    done = set()
    for o in objs:
        for m in o.data.materials:
            if m.name in done: continue
            done.add(m.name)
            nt = m.node_tree
            tex = next(n for n in nt.nodes if n.type == 'TEX_IMAGE')
            img = tex.image
            a = np.empty(img.size[0]*img.size[1]*4, np.float32); img.pixels.foreach_get(a)
            a = a.reshape(-1, 4); rgb = a[:, :3]
            grey = rgb.mean(1, keepdims=True)
            rgb = grey + (rgb-grey)*sat
            rgb = np.clip(rgb*val + lift*(1-rgb), 0, 1)
            a[:, :3] = rgb
            im2 = bpy.data.images.new('b', img.size[0], img.size[1], alpha=True)
            im2.pixels.foreach_set(a.ravel()); im2.pack(); tex.image = im2
            b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
            b.inputs['Roughness'].default_value = rough
            b.inputs['Metallic'].default_value = 0.0
            nt.links.new(tex.outputs['Color'], b.inputs['Emission Color'])
            b.inputs['Emission Strength'].default_value = emit

def soldiers():
    def bust(loc, yaw, s, parts):
        me = parts.data.copy()
        o = bpy.data.objects.new('bust', me); bpy.context.collection.objects.link(o)
        bm = bmesh.new(); bm.from_mesh(me)
        r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:]+bm.edges[:]+bm.faces[:], plane_co=(0, 0, 2.1), plane_no=(0, 0, 1), clear_inner=True)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary and all(abs(v.co.z-2.1) < 1e-4 for v in e.verts)])
        # drop backpack / shoulder leftovers beside the neck
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < 2.35 and (abs(v.co.x) > 0.48 or v.co.y < -0.45)], context='VERTS')
        for v in bm.verts:   # chunkier head and helmet
            k = min(max((v.co.z-2.05)/0.2, 0), 1)
            if k > 0:
                c = Vector((0, 0, 2.2)); v.co = c + (v.co-c)*(1+0.22*k)
        bm.to_mesh(me); bm.free()
        o.location = loc; o.rotation_euler.z = R(yaw); o.scale = (s,)*3
        bpy.context.view_layer.update()
        # clean toy torso under the glb head
        def torso():
            coat = mat((26, 100, 236), 0.3, 0, 0.16, bottom=(20, 62, 180), zr=(0.9, 2.1))
            prism([(-0.66, 1.22), (0.66, 1.22), (0.64, 1.7), (0.46, 1.95), (0.2, 2.04), (-0.2, 2.04), (-0.46, 1.95), (-0.64, 1.7)], 0.72, coat, bevel=0.2, seg=4)
            for sx in (-1, 1):
                ball(0.27, (sx*0.63, 0, 1.73), mat((18, 58, 170), 0.3, 0, 0.14), (0.95, 1, 1.15))
            prism([(-0.5, 1.93), (-0.32, 2.03), (0.5, 1.33), (0.32, 1.23)], 0.08, mat((150, 84, 36), 0.4, 0, 0.14), y=0.4, bevel=0.025)
            box((0.2, 0.1, 0.2), (0.0, 0.45, 1.63), gold((1.5, 1.8)), 0.04)
        g = group(collect(torso))
        g.parent = o
        bpy.context.view_layer.update()
        # smile + gold helmet star, placed by ray casting onto the face / helmet
        inv = o.matrix_world.inverted()
        def hit(x, z):
            d = Matrix.Rotation(R(yaw), 3, 'Z') @ Vector((0, 1, 0))       # towards the camera side
            if d.y > 0: d = -d
            start = o.matrix_world @ Vector((0, 0, z)) + d*5 + Vector((x*s, 0, 0))
            ok, p, *_ = o.ray_cast(inv @ start, inv.to_3x3() @ -d)
            return (o.matrix_world @ p) + d*0.03 if ok else None
        sm = [hit(x, z) for x, z in ((-0.14, 2.17), (-0.07, 2.13), (0, 2.115), (0.07, 2.13), (0.14, 2.17))]
        if all(sm):
            tube(sm, [0.02, 0.032, 0.035, 0.032, 0.02], mat((120, 40, 40), 0.4, 0, 0.1), 8)
        c = hit(0, 2.95)
        if c:
            prism([(c.x+a, c.z+b) for a, b in star_pts(0.19, 0.09)], 0.06, gold((c.z-.2, c.z+.2)), y=c.y-0.03, bevel=0.015)
        return o
    objs = import_glb(f'{ART}/characters/soldier.glb')
    brighten(objs, 1.35, 1.04, 0.0, 0.16)
    body = next(o for o in objs if o.name.startswith('soldier_body'))
    bust((-0.78, 0.55, 0.36), SOLDIER_YAW+14, 0.94, body)
    bust((0.48, -0.45, -0.05), SOLDIER_YAW-10, 1.0, body)
    for o in objs: bpy.data.objects.remove(o)
SOLDIER_YAW = 180

def damage():
    random.seed(3)
    def burst(r1, r2, n, seed, rot=90):
        random.seed(seed); p = []
        for i in range(2*n):
            r = (r1*random.uniform(0.86, 1.12)) if i % 2 == 0 else r2*random.uniform(0.92, 1.08)
            a = R(rot+i*180/n)
            p.append((r*math.cos(a), r*math.sin(a)))
        return p
    prism(burst(1.6, 1.02, 11, 4), 0.34, mat((226, 30, 20), 0.3, 0, 0.2), bevel=0.06)
    prism(burst(1.3, 0.83, 11, 9, 106), 0.2, mat((255, 112, 8), 0.3, 0, 0.3), y=-0.24, bevel=0.06)
    prism(burst(0.92, 0.52, 9, 2), 0.2, mat((255, 206, 20), 0.3, 0, 0.4), y=-0.40, bevel=0.06)
    prism(burst(0.52, 0.3, 8, 7, 70), 0.14, mat((255, 250, 170), 0.3, 0, 0.55), y=-0.54, bevel=0.05)

def bolt_pts():
    return [(0.30, 1.55), (-0.78, -0.12), (-0.14, -0.12), (-0.48, -1.55), (0.80, 0.30), (0.12, 0.30), (0.72, 1.55)]

def bullet(loc, rot, s=1.0):
    def b():
        brass = mat((255, 196, 50), 0.2, 0.4, 0.15)
        cyl(0.27, 0.27, 0.72, (0, 0, -0.18), brass)
        cyl(0.29, 0.29, 0.1, (0, 0, -0.56), mat((214, 130, 20), 0.25, 0.4, 0.15), bevel=0.02)
        cop = mat((244, 110, 40), 0.22, 0.25, 0.18)
        prof = [(0.265, 0.18), (0.25, 0.36), (0.20, 0.52), (0.12, 0.64), (0.0, 0.71)]
        for i in range(len(prof)-1):
            pass
        tube([(0, 0, z) for _, z in prof], [max(r, 0.012) for r, _ in prof], cop, 32)
    group(collect(b), loc=loc, rot=rot, scale=s)

def firerate():
    f = candy(bolt_pts(), 0.42, mat((245, 150, 0), 0.25, 0, 0.2), mat((255, 236, 40), 0.22, 0, 0.3, bottom=(255, 190, 0), zr=(-1.4, 1.4)), 0.11)
    group(f, loc=(-0.22, 0, 0), rot=(0, 6, 12))
    bullet((0.82, -0.3, -0.62), (0, 42, 0), 1.0)
    bullet((1.30, 0.1, -0.12), (0, 42, 0), 0.9)

def arrow_pts():
    return [(0, 1.45), (-1.25, 0.12), (-0.56, 0.12), (-0.56, -1.3), (0.56, -1.3), (0.56, 0.12), (1.25, 0.12)]

def arrow_obj():
    return candy(arrow_pts(), 0.5, mat((18, 140, 30), 0.25, 0, 0.18), mat((140, 250, 50), 0.22, 0, 0.22, bottom=(36, 200, 40), zr=(-1.2, 1.3)), 0.15, bev=0.12)

def arrow():
    group(arrow_obj(), rot=(0, 0, 16))

def income():
    def c(loc, rot, s):
        group(collect(make_coin, False), loc=loc, rot=rot, scale=s)
    # two stacks lying flat + one standing coin
    random.seed(2)
    for i in range(4):
        c((-0.55+random.uniform(-.07, .07), 0.2, -1.0+i*0.27), (-90, 0, random.uniform(-20, 20)), 0.68)
    for i in range(2):
        c((0.75+random.uniform(-.07, .07), -0.15, -1.04+i*0.27), (-90, 0, random.uniform(-20, 20)), 0.68)
    c((-0.62, -0.75, -0.68), (-10, -12, 20), 0.66)
    group(arrow_obj(), loc=(0.78, -0.65, 0.35), rot=(0, 0, 12), scale=0.78)

def chest():
    wood = mat((182, 96, 38), 0.45, 0, 0.12, bottom=(128, 60, 24), zr=(-1, 0.4))
    wood2 = mat((204, 114, 46), 0.45, 0, 0.12, bottom=(146, 70, 28), zr=(-1, 0.4))
    g = gold((-1.0, 1.2))
    dark = mat((66, 28, 18), 0.6, 0, 0.05)
    W, D = 2.5, 1.5
    # base: floor, walls made of planks
    for i, z in enumerate((-0.74, -0.36, 0.02)):
        box((W, 0.2, 0.37), (0, -D/2+0.1, z), wood if i % 2 else wood2, 0.07)
        box((0.2, D-0.2, 0.37), (-W/2+0.1, 0, z), wood, 0.07)
        box((0.2, D-0.2, 0.37), (W/2-0.1, 0, z), wood, 0.07)
    box((W, 0.2, 1.13), (0, D/2-0.1, -0.36), dark)
    box((W-0.3, D-0.3, 0.2), (0, 0, -0.85), dark)
    for x in (-W/2+0.14, W/2-0.14):
        box((0.3, D+0.1, 1.18), (x, 0, -0.36), g, 0.07)
    box((W+0.1, D+0.1, 0.17), (0, 0, -0.92), g, 0.05)
    box((W+0.1, 0.18, 0.17), (0, -D/2+0.05, 0.22), g, 0.05)
    box((0.18, D, 0.17), (-W/2+0.05, 0, 0.22), g, 0.05); box((0.18, D, 0.17), (W/2-0.05, 0, 0.22), g, 0.05)
    # treasure
    box((W-0.45, D-0.45, 0.1), (0, 0, 0.08), flat((236, 150, 0), 1.0), 0.02)
    random.seed(11)
    for i in range(48):
        x = random.uniform(-0.93, 0.93); y = random.uniform(-0.48, 0.42)
        z = 0.14 + 0.24*(1-(x/1.1)**2)*random.uniform(0.3, 1)
        cyl(0.24, 0.24, 0.085, (x, y, z), mat(random.choice([(255, 224, 40), (255, 184, 0), (255, 242, 110)]), 0.2, 0.35, 0.22), 20, 0.025,
            rot=(random.uniform(-35, 35), random.uniform(-35, 35), 0))
    for x, col in ((-0.45, (40, 210, 255)), (0.55, (255, 60, 110))):
        ball(0.2, (x, -0.25, 0.42), mat(col, 0.08, 0, 0.35), sub=1, rot=(20, 30, 10))
    # lock plate
    box((0.52, 0.14, 0.56), (0, -D/2-0.05, 0.02), g, 0.1)
    cyl(0.1, 0.1, 0.06, (0, -D/2-0.13, 0.08), dark, 24, 0.01, rot=(90, 0, 0))
    box((0.09, 0.06, 0.2), (0, -D/2-0.13, -0.06), dark, 0.02)
    # lid: half cylinder, hinged at the back
    def lid():
        rz = 0.62
        def arc(a): return (-(D/2)*math.cos(a), rz*math.sin(a))  # (y,z)
        def strip(x0, x1, a0, a1, m, grow=0.0, th=0.16, bev=0.05, n=4):
            v = []; f = []
            for i in range(n+1):
                a = a0+(a1-a0)*i/n
                for off in (grow, grow-th):
                    y, z = -(D/2+off)*math.cos(a), (rz+off)*math.sin(a)
                    v += [(x0, y, z), (x1, y, z)]
            for i in range(n):
                b = i*4; c = b+4
                f += [[b, b+1, c+1, c], [b+2, c+2, c+3, b+3], [b, c, c+2, b+2], [b+1, b+3, c+3, c+1]]
            f += [[0, 2, 3, 1], [n*4, n*4+1, n*4+3, n*4+2]]
            add('lid', v, f, m, bev)
        for k in range(4):
            strip(-W/2+0.1, W/2-0.1, k*math.pi/4, (k+1)*math.pi/4-0.02, wood2 if k % 2 else wood)
        for x in (-W/2+0.14, W/2-0.14):
            strip(x-0.16, x+0.16, 0, math.pi, g, grow=0.07, th=0.2, n=20)
        for a0 in (0, math.pi-0.16):
            strip(-W/2, W/2, a0, a0+0.16, g, grow=0.06, th=0.2)
        for x in (-W/2+0.14, W/2-0.14):   # end caps
            pts = [arc(math.pi*i/20) for i in range(21)]
            v = [(x-0.08, y, z) for y, z in pts]+[(x+0.08, y, z) for y, z in pts]
            n = 21
            add('cap', v, [list(range(n)), list(range(n, 2*n))[::-1]]+[[i, (i+1) % n, n+(i+1) % n, n+i] for i in range(n)], wood, 0.02)
        box((0.36, 0.1, 0.3), (0, -D/2-0.05, 0.1), g, 0.07)
    objs = collect(lid)
    for o in objs:   # shift so that the hinge (back edge) is at the origin
        o.location.y -= D/2
    group(objs, loc=(0, D/2, 0.40), rot=(-34, 0, 0))
    # big coins and a gem standing proud of the pile
    for x, y, z, rx, rz in ((-0.72, -0.42, 0.42, 62, 25), (0.12, -0.3, 0.55, 70, -15), (0.82, -0.45, 0.38, 55, -30)):
        group(collect(make_coin, False), loc=(x, y, z), rot=(rx-90, 0, rz), scale=0.24)
    bpy.context.view_layer.update()
    group(list(bpy.context.collection.objects), rot=(0, 0, 18))

def calendar():
    white = mat((250, 250, 255), 0.35, 0, 0.14, bottom=(214, 220, 240), zr=(-1.3, 0.6))
    red = mat((240, 45, 45), 0.25, 0, 0.18, bottom=(196, 20, 38), zr=(0.5, 1.4))
    prism(rrect(2.6, 2.6, 0.28, 0, -0.1), 0.3, mat((150, 160, 200), 0.4, 0, 0.1), y=0.22, bevel=0.07)
    prism(rrect(2.6, 2.55, 0.28, 0.0, 0.0), 0.34, white, y=0.0, bevel=0.09)
    top = [(-1.3, 0.55), (1.3, 0.55)] + [p for p in rrect(2.6, 1.0, 0.28, 0, 0.82) if p[1] > 0.7]
    prism(top, 0.5, red, y=-0.03, bevel=0.08)
    for x in (-0.66, 0.66):
        tube([(x, -0.34, 0.95), (x, -0.42, 1.2), (x, -0.32, 1.48), (x, 0.0, 1.62), (x, 0.3, 1.45)], [0.13]*5, mat((215, 225, 245), 0.15, 0.6, 0.15), 20)
        cyl(0.19, 0.19, 0.08, (x, -0.29, 0.93), mat((90, 20, 35), 0.4, 0, 0.1), 24, 0.02, rot=(90, 0, 0))
    candy(star_pts(0.82, 0.41, cz=-0.38), 0.1, mat((228, 130, 0), 0.25, 0, 0.18), gold((-1.1, 0.4)), 0.08, y=-0.2, bev=0.04)

def tower():
    stone = [mat(c, 0.55, 0, 0.12) for c in ((174, 184, 206), (192, 201, 221), (154, 164, 192))]
    blue = mat((40, 140, 255), 0.25, 0, 0.2); blue2 = mat((20, 80, 200), 0.3, 0, 0.18)
    random.seed(8)
    cyl(0.82, 0.74, 1.36, (0, 0, -0.38), mat((118, 126, 156), 0.6, 0, 0.1), 48, 0.02)
    rows = 4
    for k in range(rows):
        z = -0.89 + k*0.34
        r = 0.85 - k*0.018
        for i in range(10):
            a = 360*(i+0.5*(k % 2))/10
            x, y = r*math.cos(R(a)), r*math.sin(R(a))
            box((0.18, 0.50, 0.31), (x, y, z), random.choice(stone), 0.06, rot=(0, 0, a))
    cyl(1.02, 1.12, 0.2, (0, 0, 0.43), blue2, 40, 0.05)
    cyl(1.14, 1.14, 0.2, (0, 0, 0.62), blue, 40, 0.07)
    cyl(0.98, 0.98, 0.14, (0, 0, 0.76), mat((100, 108, 140), 0.6, 0, 0.1), 40, 0.02)
    for i in range(8):
        a = 360*(i+0.5)/8 + 0
        x, y = 0.98*math.cos(R(a)), 0.98*math.sin(R(a))
        if y < -0.7: continue
        box((0.24, 0.40, 0.36), (x, y, 0.98), stone[1], 0.07, rot=(0, 0, a))
    # door + window
    prism([(-0.27, -1.04), (0.27, -1.04)]+[(0.27*math.cos(R(a)), -0.6+0.27*math.sin(R(a))) for a in range(0, 181, 20)], 0.14, mat((110, 58, 30), 0.5, 0, 0.1), y=-0.9, bevel=0.04)
    prism(rrect(0.2, 0.36, 0.1, 0, -0.04), 0.1, mat((30, 34, 66), 0.5, 0, 0.05), y=-0.9, bevel=0.02)
    # crossbow
    def xbow():
        wood = mat((196, 108, 40), 0.4, 0, 0.15); steel = mat((225, 232, 248), 0.15, 0.5, 0.16)
        box((1.7, 0.3, 0.34), (0.05, 0, 0), wood, 0.08)
        arm = []
        pts = [(0.45+0.0, -1.05), (0.72, -0.72), (0.88, -0.3), (0.92, 0)]
        for sgn in (1, -1):
            tube([(x, 0, sgn*z) for x, z in [(0.34, 1.0), (0.66, 0.74), (0.86, 0.36), (0.92, 0.0)]], [0.11, 0.15, 0.18, 0.2], mat((255, 190, 30), 0.25, 0.3, 0.18))
            tube([(0.34, 0, sgn*1.0), (-0.45, -0.05, 0.02)], [0.042, 0.042], flat((245, 245, 255)), 8)
        box((1.45, 0.1, 0.14), (0.3, -0.16, 0.05), steel, 0.02)
        prism([(0.98, 0.36), (1.62, 0.05), (0.98, -0.26)], 0.18, steel, y=-0.16, bevel=0.03)
        for sgn in (1, -1):
            prism([(-0.6, 0.05), (-0.25, 0.05), (-0.42, 0.05+sgn*0.22), (-0.72, 0.05+sgn*0.22)], 0.08, mat((240, 50, 50), 0.3, 0, 0.2), y=-0.16, bevel=0.02)
    group(collect(xbow), loc=(0.02, -0.55, 1.62), rot=(0, -22, 0), scale=1.25)
    cyl(0.1, 0.14, 0.5, (0, -0.4, 1.0), mat((150, 80, 30), 0.4, 0, 0.12), 16, 0.02)

def skull():
    red = mat((240, 52, 48), 0.32, 0, 0.16, bottom=(182, 14, 40), zr=(-1.2, 0.8))
    dred = mat((168, 14, 40), 0.35, 0, 0.14)
    horn = mat((255, 236, 196), 0.3, 0, 0.18, bottom=(224, 180, 130), zr=(0, 1.4))
    ink = mat((40, 14, 34), 0.3, 0, 0.05)
    white = flat((255, 255, 255))
    ball(1.12, (0, 0, -0.1), red, (1.06, 0.82, 0.94))
    for s in (-1, 1):
        tube([(s*0.78, 0, 0.3), (s*1.22, -0.05, 0.38), (s*1.5, -0.08, 0.7), (s*1.54, -0.1, 1.06), (s*1.42, -0.1, 1.38)], [0.33, 0.29, 0.21, 0.12, 0.015], horn, 24)
        ball(0.26, (s*1.12, 0.05, -0.18), red, (1.0, 0.6, 1.0))
        ball(0.14, (s*1.17, -0.1, -0.18), dred, (1.0, 0.6, 1.0))
        # eyes
        ball(0.29, (s*0.43, -0.78, 0.04), flat((255, 228, 40)), (1, 0.55, 1))
        ball(0.15, (s*0.38, -0.94, 0.0), ink, (1, 0.45, 1.1))
        ball(0.052, (s*0.38-0.05, -1.02, 0.07), white, (1, 0.5, 1))
        tube([(s*0.10, -1.0, 0.16), (s*0.46, -1.02, 0.35), (s*0.80, -0.82, 0.44)], [0.085, 0.11, 0.075], ink, 16)
    ball(0.17, (0, -0.94, -0.23), dred, (1.25, 0.8, 0.8))
    # grin
    def on(x, z, off=0.0):
        t = max(1-(x/(1.12*1.06))**2-((z+0.1)/(1.12*0.94))**2, 0.02)
        return (x, -1.12*0.82*math.sqrt(t)-off, z)
    top = [(-0.6+1.2*i/16, -0.45-0.06*math.sin(math.pi*i/16)) for i in range(17)]
    bot = [(-0.6+1.2*i/16, -0.45-0.42*math.sin(math.pi*i/16)) for i in range(17)]
    v = [on(x, z, 0.03) for x, z in top]+[on(x, z, 0.03) for x, z in bot]
    add('mouth', v, [[i, i+1, 18+i, 17+i] for i in range(16)], ink)
    tube([on(x, z, 0.04) for x, z in bot], [0.05]*17, dred, 10)
    for x, w, h, up in ((-0.33, 0.17, 0.2, False), (0.33, 0.17, 0.2, False), (0.0, 0.13, 0.12, False), (-0.2, 0.12, 0.14, True), (0.2, 0.12, 0.14, True)):
        arr = bot if up else top
        z = min(arr, key=lambda p: abs(p[0]-x))[1] + (0.02 if up else 0)
        y = on(x, z)[1]-0.08
        prism([(x-w/2, z), (x+w/2, z), (x, z+(h if up else -h))], 0.08, white, y=y, bevel=0.02)
    # crown
    def crown():
        gm = gold((0.8, 1.9))
        cyl(0.56, 0.62, 0.3, (0, 0, 0), gm, 40, 0.05)
        for i in range(8):
            a = 2*math.pi*i/8 - math.pi/2
            x, y = 0.55*math.cos(a), 0.55*math.sin(a)
            cyl(0.18, 0, 0.46, (x*1.02, y*1.02, 0.34), gm, 16, 0.01)
            ball(0.085, (x*1.02, y*1.02, 0.58), gm)
        ball(0.11, (0, -0.62, 0.0), mat((40, 200, 255), 0.08, 0, 0.4), (1, 0.6, 1.2))
        for s in (-1, 1):
            ball(0.07, (s*0.4, -0.47, 0.0), mat((60, 230, 90), 0.1, 0, 0.4))
    group(collect(crown), loc=(0, -0.12, 1.03), rot=(5, 4, 0))

def check():
    p = [(-1.45, 0.02), (-0.85, 0.62), (-0.36, 0.14), (0.92, 1.42), (1.52, 0.82), (-0.36, -1.08)]
    group(candy(p, 0.55, mat((18, 140, 30), 0.25, 0, 0.18), mat((140, 250, 50), 0.22, 0, 0.22, bottom=(36, 200, 40), zr=(-1.1, 1.3)), 0.14, bev=0.13), rot=(0, 0, 14))

def cross():
    a, b = 0.42, 1.38
    base = [(-a, b), (-a, a), (-b, a), (-b, -a), (-a, -a), (-a, -b), (a, -b), (a, -a), (b, -a), (b, a), (a, a), (a, b)]
    c, s = math.cos(R(45)), math.sin(R(45))
    p = [(x*c-z*s, x*s+z*c) for x, z in base]
    group(candy(p, 0.5, mat((150, 164, 208), 0.3, 0, 0.16), mat((255, 255, 255), 0.25, 0, 0.3, bottom=(214, 224, 250), zr=(-1.2, 1.2)), 0.13, bev=0.15), rot=(0, 0, 14))

def star():
    o = [prism(star_pts(1.55, 0.82), 0.45, mat((232, 134, 0), 0.25, 0.2, 0.18), bevel=0.11)]
    sp = star_pts(1.29, 0.68)
    for i in range(10):
        a, b = sp[i], sp[(i+1) % 10]
        ang = math.atan2((a[1]+b[1])/2, (a[0]+b[0])/2)
        li = math.cos(ang - R(115))
        col = (255, 246, 130) if li > 0.55 else (255, 222, 40) if li > -0.1 else (255, 188, 10) if li > -0.75 else (246, 160, 0)
        o.append(add('sf', [(a[0], -0.25, a[1]), (b[0], -0.25, b[1]), (0, -0.62, 0)], [[0, 1, 2]], mat(col, 0.22, 0.1, 0.35), smooth=False))
    group(o, rot=(0, 0, 14))

def lathe(prof, m, n=56):
    v = []; f = []; k = len(prof)
    for i in range(n):
        a = 2*math.pi*i/n
        v += [(r*math.cos(a), r*math.sin(a), z) for r, z in prof]
    for i in range(n):
        j = (i+1) % n
        for q in range(k-1):
            f.append([i*k+q, j*k+q, j*k+q+1, i*k+q+1])
    return add('lathe', v, f, m)

def trophy():
    g = mat((255, 222, 50), 0.16, 0.55, 0.16, bottom=(244, 154, 6), zr=(-1, 1.3))
    lathe([(0.01, -0.1), (0.3, -0.05), (0.66, 0.2), (0.9, 0.62), (0.98, 1.3), (1.08, 1.34), (1.08, 1.48), (0.96, 1.52), (0.86, 1.44), (0.8, 0.9), (0.01, 0.6)], g)
    lathe([(0.01, -0.62), (0.34, -0.62), (0.2, -0.45), (0.16, -0.3), (0.27, -0.2), (0.2, -0.08), (0.01, -0.02)], g)
    lathe([(0.01, -0.58), (0.55, -0.6), (0.66, -0.72), (0.68, -0.86), (0.01, -0.86)], g)
    box((1.3, 1.0, 0.56), (0, 0, -1.12), mat((150, 70, 36), 0.35, 0, 0.14), 0.12)
    box((0.7, 0.08, 0.26), (0, -0.52, -1.12), g, 0.04)
    for s in (-1, 1):
        tube([(s*0.9, 0, 1.18), (s*1.38, 0, 1.2), (s*1.48, 0, 0.82), (s*1.24, 0, 0.45), (s*0.66, 0, 0.26)], [0.15, 0.15, 0.14, 0.13, 0.13], g)
    candy(star_pts(0.42, 0.2, cz=0.8), 0.08, mat((214, 120, 0), 0.25, 0.3, 0.15), mat((255, 248, 170), 0.2, 0.2, 0.4), 0.05, y=-0.96, bev=0.02)

def lock():
    steel = mat((226, 234, 250), 0.18, 0.65, 0.14, bottom=(140, 156, 196), zr=(0, 1.5))
    path = [(-0.66, 0, -0.1), (-0.66, 0, 0.6)]+[(0.66*math.cos(R(a)), 0, 0.6+0.66*math.sin(R(a))) for a in range(170, -1, -10)]+[(0.66, 0, -0.1)]
    tube(path, [0.22]*len(path), steel, 24)
    prism(rrect(2.2, 1.75, 0.36, 0, -0.75), 0.75, mat((150, 164, 198), 0.25, 0.4, 0.12, bottom=(92, 104, 142), zr=(-1.6, 0.1)), bevel=0.16)
    prism(rrect(1.82, 1.38, 0.24, 0, -0.75), 0.14, mat((196, 208, 236), 0.22, 0.45, 0.12, bottom=(132, 146, 186), zr=(-1.4, -0.1)), y=-0.4, bevel=0.06)
    g = gold((-1.3, -0.2))
    cyl(0.46, 0.46, 0.14, (0, -0.48, -0.74), g, 48, 0.05, rot=(90, 0, 0))
    ink = mat((40, 30, 52), 0.5, 0, 0.03)
    cyl(0.15, 0.15, 0.08, (0, -0.56, -0.64), ink, 32, 0.01, rot=(90, 0, 0))
    prism([(-0.07, -0.68), (0.07, -0.68), (0.14, -1.0), (-0.14, -1.0)], 0.08, ink, y=-0.56, bevel=0.015)
    for x in (-0.86, 0.86):
        for z in (-0.22, -1.28):
            ball(0.1, (x*0.86, -0.48, z+(0.04 if z < -1 else -0.04)), g, (1, 0.6, 1))
    group(list(bpy.context.collection.objects), rot=(0, 0, 14))

def gun(i):
    objs = import_glb(f'{ART}/props/gun{i}.glb')
    brighten(objs, 1.3, 1.12, 0.05, 0.16, 0.26)
    for o in objs:
        o.data.transform(Matrix.Diagonal((1.15, 0.93, 1.18, 1.0)))   # chunkier silhouette
        finish(o, 0.032, 3, False)
    # yaw to show a bit of depth, then pitch muzzle up
    g = group(objs)
    g.rotation_mode = 'XYZ'; g.rotation_euler = (R(28), R(-12), R(-13))

# ---------------------------------------------------------------- scene
CAMERA = {'soldiers': (14, 0), 'chest': (24, 0), 'tower': (12, 0), 'income': (16, 0), 'trophy': (10, 0),
          'skull': (3, 0), 'gem': (0, 0), 'coin': (0, 0)}

def render(name):
    global _mats
    bpy.ops.wm.read_factory_settings(use_empty=True); _mats = {}
    sc = bpy.context.scene
    isgun = name.startswith('gun')
    gun(int(name[3:])) if isgun else globals()[name]()
    el, az = CAMERA.get(name, (0, 0))
    cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'
    co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
    az_ = R(90) if isgun else 0   # guns are seen from +X so the muzzle points right
    base = Matrix.Rotation(az_ + R(az), 4, 'Z') @ Matrix.Rotation(R(90-el), 4, 'X')
    co.rotation_euler = base.to_euler()
    bpy.context.view_layer.update()
    inv = base.inverted()
    dg = bpy.context.evaluated_depsgraph_get()
    pts = []
    for o in sc.objects:
        if o.type != 'MESH': continue
        ev = o.evaluated_get(dg)
        pts += [inv @ (ev.matrix_world @ v.co) for v in ev.to_mesh().vertices]
    mn = [min(p[i] for p in pts) for i in range(3)]; mx = [max(p[i] for p in pts) for i in range(3)]
    cam.ortho_scale = max(mx[0]-mn[0], mx[1]-mn[1])*1.04
    co.location = base @ Vector(((mn[0]+mx[0])/2, (mn[1]+mx[1])/2, mx[2]+10))
    # lights (relative to camera)
    def sun(d, e, col=(1, 1, 1), ang=30):
        l = bpy.data.lights.new('s', 'SUN'); l.energy = e; l.color = col; l.angle = R(ang)
        o = bpy.data.objects.new('s', l); sc.collection.objects.link(o)
        v = base.to_3x3() @ Vector(d).normalized()
        o.rotation_euler = v.to_track_quat('Z', 'Y').to_euler()
    sun((-0.55, 0.65, 0.55), 2.2, (1, 0.97, 0.92), 25)
    sun((0.8, -0.1, 0.45), 0.6, (0.75, 0.85, 1), 60)
    sun((0.55, 0.6, -0.45), 1.8, (0.9, 0.95, 1), 15)
    w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
    nt = w.node_tree; bg = nt.nodes['Background']
    tc = nt.nodes.new('ShaderNodeTexCoord'); sp = nt.nodes.new('ShaderNodeSeparateXYZ')
    mr = nt.nodes.new('ShaderNodeMapRange'); cr = nt.nodes.new('ShaderNodeValToRGB')
    nt.links.new(tc.outputs['Generated'], sp.inputs[0]); nt.links.new(sp.outputs['Z'], mr.inputs['Value'])
    mr.inputs['From Min'].default_value = -1
    nt.links.new(mr.outputs[0], cr.inputs['Fac'])
    els = cr.color_ramp.elements
    els[0].position = 0.0; els[0].color = (0.35, 0.3, 0.32, 1); els[1].position = 1.0; els[1].color = (1, 1, 1, 1)
    for pos, c in ((0.45, (0.28, 0.3, 0.4, 1)), (0.62, (0.85, 0.87, 0.95, 1))):
        e = els.new(pos); e.color = c
    nt.links.new(cr.outputs[0], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 0.7
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'; sc.cycles.samples = 48; sc.cycles.use_denoising = False
    sc.cycles.max_bounces = 4
    sc.render.threads_mode = 'FIXED'; sc.render.threads = 2
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.view_settings.view_transform = 'Standard'
    sc.render.image_settings.file_format = 'PNG'; sc.render.image_settings.color_mode = 'RGBA'
    sc.render.filepath = f'{HERE}/raw/{name}.png'
    bpy.ops.render.render(write_still=True)
    print('DONE', name, flush=True)

if __name__ == '__main__':
    for n in sys.argv[1:]:
        render(n)
