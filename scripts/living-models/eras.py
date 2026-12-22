# Six pictures for the television: each is a small set, lit and rendered here.
import sys; sys.path.insert(0, sys.argv[-1]); from common import *; import random
OUT = sys.argv[-1]; which = os.environ['ERA']; R = random.Random(5)
def load(f):
    with bpy.data.libraries.load(OUT + '/' + f, link=False) as (a, b): b.objects = list(a.objects)
    r = {}
    for o in b.objects:
        if o and o.type == 'MESH': r[o.name] = o
    return r
s = reset()
def put(o, x, y, z, rot=(0, 0, 0), k=1.0, mats=None):
    n = o.copy(); n.data = o.data.copy(); bpy.context.collection.objects.link(n); n.location = (x, y, z); n.rotation_euler = rot; n.scale = (k, k, k)
    if mats:
        for i, m in mats.items():
            for j, q in enumerate(n.data.materials):
                if q and (q.name.split('.')[0] == 'm%d' % i or (i == 0 and q.name.startswith('scr'))): n.data.materials[j] = m
    return n
wood = material('w', 0x9a6236, 0.35, grain='wood', color2=0x56311a, scale=1.4, coat=0.5); woodV = material('wv', 0x9a6236, 0.35, grain='wood', color2=0x56311a, scale=1.4, axis='Z', coat=0.4); cream = material('cr', 0xf1e6cc, 0.5); dark = material('d', 0x1d1a18, 0.5); brass = material('b', 0xe0b25a, 0.25, 1.0); wall = material('wall', 0xd9c7a2, 0.9, grain='noise', color2=0xc9b48a, scale=1); lampm = material('lamp', 0xffd9a0, 0.6, emit=6.0); green = material('gr', 0x4f9a3a, 0.6); teal = material('tl', 0x2f8a88, 0.5); red = material('rd', 0xc4553b, 0.5); white = material('wh', 0xf4f2ec, 0.35)
def table(m=wood, z=0): box(0, 0, z - 0.06, 9, 4, 0.12, m, 0.03)
def lamp(x, y): lathe([(0, 0), (0.3, 0), (0.3, 0.05), (0.06, 0.1), (0.04, 1.2), (0, 1.2)], brass, x, y, 0); lathe([(0.55, 1.05), (0.3, 1.65)], lampm, x, y, 0); d = bpy.data.lights.new('p', 'POINT'); d.energy = 90; d.color = (1, 0.72, 0.42); d.shadow_soft_size = 0.2; o = bpy.data.objects.new('p', d); bpy.context.collection.objects.link(o); o.location = (x, y, 1.0)
def books(x, y, n, z=0):
    for i in range(n): box(x + R.uniform(-0.04, 0.04), y, z + 0.07 + i * 0.15, 1.0, 0.7, 0.13, R.choice((red, teal, brass, cream)), 0.015, rot=(0, 0, R.uniform(-0.2, 0.2)))
W, H = 768, 618; cam = ((0, -6.2, 2.2), (0, 0, 1.0), 45)
if which == '0':   # 1920s: the school radio
    world(0xffd9a8, 0.25); sun((0.6, 0.5, -0.6), 3.2, 0xffdca8, 2); table(); box(0, 2, 2, 12, 0.1, 6, wall, 0); lamp(-2.1, 0.4); books(2.0, 0.2, 4)
    pts = [(-0.95, 0), (0.95, 0), (0.95, 1.25)] + [(0.95 * math.cos(a), 1.25 + 0.95 * math.sin(a)) for a in (k / 24 * math.pi for k in range(1, 24))] + [(-0.95, 1.25)]
    o = poly(pts, 0.9, wood, bevel=0.05); o.rotation_euler = (math.radians(90), 0, 0); o.location = (0, 0.4, 0.05); g = poly([(x * 0.8, 0.95 + (y - 0.95) * 0.82) for x, y in pts if y > 0.9], 0.05, material('cl', 0xcfae74, 0.95, grain='noise', color2=0xa07c44, scale=14), bevel=0.01); g.rotation_euler = (math.radians(90), 0, 0); g.location = (0, -0.5, 0.05)
    for x in (-0.42, 0, 0.42): box(x, -0.58, 1.55, 0.07, 0.06, 1.2 - abs(x) * 0.6, woodV, 0.02)
    box(0, -0.52, 0.78, 0.7, 0.05, 0.26, lampm, 0.03)
    for x in (-0.55, 0, 0.55): lathe([(0, 0), (0.12, 0), (0.1, 0.12), (0, 0.13)], brass, x, -0.5, 0.36, 20).rotation_euler = (math.radians(90), 0, 0)
    for k in range(3): bpy.ops.mesh.primitive_torus_add(location=(1.25 + k * 0.3, 0.2, 1.75), rotation=(0, math.radians(90), 0), major_radius=0.22 + k * 0.2, minor_radius=0.018, major_segments=48); bpy.context.object.data.materials.append(lampm)
elif which == '1':   # 1950s: a lesson by television in the classroom
    r = load('room.blend'); room = next(iter(r.values())); bpy.context.collection.objects.link(room); P = load('people.blend'); T = load('tv.blend'); world(0xdfe9f5, 0.55); sun((0.86, 0.12, -0.52), 12, 0xffe8c8, 0.6)
    t = put(T['tv'], 0.5, 1.15, 0.78, (0, 0, -0.08), 0.42); put(T['tvgold'], 0.5, 1.15, 0.78, (0, 0, -0.08), 0.42); put(T['screen'], 0.5, 1.15, 0.78, (0, 0, -0.08), 0.42, {0: material('on', 0xdff4ff, 0.3, emit=3.5)}); box(0.5, 1.2, 0.4, 1.5, 0.75, 0.75, oak if False else wood, 0.03)
    for i, (x, y) in enumerate(((-1.35, -0.35), (0.0, -0.35), (1.35, -0.35), (-0.7, -1.45), (0.7, -1.45), (2.0, -1.45))):
        q = (0, 0, math.pi); ax = {2: (teal, red, cream, brass)[i % 4]}
        for k in ('chair', 'student'): put(P[k], x, y, 0.04, q, 1.0, ax)
        put(P['head%d' % (i % 3)], x, y, 0.85, q); put(P['uarm'], x - 0.14, y, 0.78, (-0.6, 0, math.pi), 1, ax); put(P['uarm'], x + 0.14, y, 0.78, (0 if i != 1 else 2.6, 0, math.pi), 1, ax); put(P['wedge'], x, y + 0.42, 0.04, (0, 0, 0), 0.9)
    cam = ((1.1, -5.6, 2.9), (0.25, 0.7, 0.85), 40)
elif which == '2':   # 1960s: programmed instruction
    world(0xbfd2d6, 0.5); sun((0.55, 0.6, -0.7), 3.6, 0xfff0d8, 2); table(cream); box(0, 2.2, 2, 14, 0.1, 6, material('w6', 0x7fa8a0, 0.9), 0)
    box(-1.75, 1.2, 1.5, 1.7, 0.9, 3.0, material('mf', 0xd8d4c6, 0.4), 0.05); box(-1.75, 0.72, 2.35, 1.5, 0.05, 1.0, dark, 0.03)
    for x in (-2.12, -1.38): lathe([(0, 0), (0.3, 0), (0.31, 0.05), (0.1, 0.07), (0, 0.07)], white, x, 0.69, 2.4, 36).rotation_euler = (math.radians(90), 0, 0); lathe([(0, 0), (0.1, 0), (0.1, 0.1), (0, 0.1)], red, x, 0.66, 2.4, 24).rotation_euler = (math.radians(90), 0, 0)
    for i in range(24): box(-2.35 + (i % 8) * 0.17, 0.72, 1.55 - (i // 8) * 0.17, 0.08, 0.05, 0.08, (lampm if R.random() < 0.45 else red if R.random() < 0.4 else teal), 0.01)
    o = poly([(-1.0, 0), (0.55, 0), (0.55, 0.35), (-0.75, 1.55), (-1.0, 1.55)], 2.0, material('mc', 0xe7dfc8, 0.4), bevel=0.05); o.rotation_euler = (math.radians(90), 0, math.radians(-90)); o.location = (1.75, 0.1, 0)
    m = Matrix.Rotation(math.radians(-42.7), 4, 'X'); 
    for x, y, z, w, h, mt in ((0.75, -0.02, 1.0, 1.4, 0.55, lampm), (0.35, -0.42, 0.63, 0.3, 0.2, teal), (0.75, -0.42, 0.63, 0.3, 0.2, brass), (1.15, -0.42, 0.63, 0.3, 0.2, red)): box(x, y - 0.12, z, w, h, 0.07, mt, 0.03, rot=(math.radians(42.7), 0, 0))
elif which == '3':   # 1990s: the web
    world(0x9fc4e8, 0.55); sun((0.5, 0.6, -0.7), 3, 0xffffff, 2); table(material('t9', 0xcfd6dc, 0.4)); box(0, 2.4, 2, 14, 0.1, 6, material('w9', 0x31538a, 0.9), 0); bg = material('pc', 0xe9e4d6, 0.45)
    box(-0.9, 0.5, 0.3, 2.3, 1.7, 0.5, bg, 0.05); box(-0.9, 0.55, 1.55, 2.0, 1.5, 1.6, bg, 0.12); box(-0.9, -0.24, 1.6, 1.66, 0.08, 1.24, dark, 0.06); box(-0.9, -0.29, 1.6, 1.5, 0.04, 1.08, material('sc', 0x2f8fe0, 0.3, emit=1.6), 0.05); box(-0.9, -0.95, 0.07, 2.2, 0.75, 0.12, bg, 0.03)
    for i in range(44): box(-1.86 + (i % 11) * 0.192, -1.2 + (i // 11) * 0.17, 0.15, 0.16, 0.14, 0.07, white, 0.015)
    ball(1.35, 0.3, 1.35, 0.82, material('gl', 0x2f86d0, 0.25, grain='noise', color2=0x4caf62, scale=0.45), seg=48)
    for a, t in ((0, 0.4), (0.9, -0.5), (1.9, 0.9)): bpy.ops.mesh.primitive_torus_add(location=(1.35, 0.3, 1.35), rotation=(math.pi / 2 + t, a, 0), major_radius=1.02, minor_radius=0.014, major_segments=72); bpy.context.object.data.materials.append(lampm)
    for i in range(14): a, b = R.random() * math.tau, R.uniform(-1, 1); ball(1.35 + 1.02 * math.cos(a) * math.cos(b), 0.3 + 1.02 * math.sin(a) * math.cos(b), 1.35 + 1.02 * math.sin(b), 0.055, lampm, seg=12)
elif which == '4':   # 2010s: the lesson in a pocket
    world(0xbfe4ff, 0.8); sun((0.55, 0.45, -0.7), 5, 0xfff0d0, 1.2); table(material('gr4', 0xcfe3a8, 0.9)); box(0, 6, 2, 30, 0.1, 14, material('sky', 0x9fd6ff, 1, emit=0.35), 0)
    ph = box(0, 0, 1.4, 1.3, 0.14, 2.6, dark, 0.13, 5); ph.rotation_euler = (0, 0, 0.32); d = Vector((math.sin(0.32), -math.cos(0.32), 0))
    def on(x, z, w, h, m, k=0.075): c = Vector((math.cos(0.32), math.sin(0.32), 0)) * x + d * k; b = box(c.x, c.y, 1.4 + z, w, 0.02, h, m, 0.01); b.rotation_euler = (0, 0, 0.32)
    on(0, 0, 1.16, 2.4, material('s4', 0xeaf6ff, 0.3, emit=0.9)); on(0, 0.62, 1.0, 0.8, material('v4', 0x2f8a88, 0.4, emit=0.4), 0.085)
    for i, c in enumerate((0xe0a63a, 0xc9573f, 0x4f82c4)): on(-0.33 + i * 0.33, -0.12, 0.26, 0.26, material('i%d' % i, c, 0.4, emit=0.3), 0.085)
    for i in range(3): on(-0.05 * i, -0.55 - i * 0.2, 1.0 - 0.1 * i, 0.09, material('ln%d' % i, 0x9fb6c4, 0.5), 0.085)
    books(-2.0, 0.6, 3); cyl(2.1, 0.7, 1.0, 0.2, 2.0, woodV, r2=0.13); leaf_cloud(2.1, 0.8, 2.7, 420, (1.1, 0.9, 0.85), 0.32, [green, material('g2', 0x8ccb3f, 0.6), material('g3', 0x357f33, 0.6)], 4)
    for i in range(3): bpy.ops.mesh.primitive_torus_add(location=(0, 0, 2.95), rotation=(math.radians(90), 0, 0.32), major_radius=0.3 + i * 0.22, minor_radius=0.02, major_segments=48); bpy.context.object.data.materials.append(lampm)
else:   # today: the page wakes
    world(0xffe2b8, 0.35); sun((0.6, 0.45, -0.65), 3.4, 0xffdca8, 1.6); table(); box(0, 3, 2, 16, 0.1, 8, material('w5', 0x274a52, 0.95), 0); lamp(2.6, 1.0)
    for sx in (-1, 1):
        for k in range(7): b = poly([(0, -0.95), (1.45 - k * 0.012, -0.95), (1.45 - k * 0.012, 0.95), (0, 0.95)], 0.018, cream, bevel=0.004); b.location = (0, -0.1, 0.05 + k * 0.022); b.rotation_euler = (0, math.radians((-7 + k) * 1), 0 if sx > 0 else math.pi)
        for i in range(6): box(sx * 0.78, -0.75 + i * 0.27, 0.36, 1.0, 0.05, 0.004, material('ink', 0xb7a78a, 0.9), 0)
    cyl(0, -0.1, 0.75, 0.09, 1.0, woodV, r2=0.05); leaf_cloud(0, -0.1, 1.55, 260, (0.62, 0.55, 0.5), 0.2, [green, material('g2', 0x8ccb3f, 0.6), material('g5', 0xffd27a, 0.6, emit=1.5)], 4)
    for i in range(3): bpy.ops.mesh.primitive_torus_add(location=(0, -0.1, 0.5 + i * 0.5), rotation=(0.12 * i, 0.1, 0), major_radius=1.0 - i * 0.16, minor_radius=0.013, major_segments=80); bpy.context.object.data.materials.append(material('ring', 0x7fe6ff, 0.4, emit=6))
    for i in range(30): a = R.random() * math.tau; r = R.uniform(0.3, 1.3); ball(math.cos(a) * r, math.sin(a) * r * 0.7, R.uniform(0.5, 2.5), R.uniform(0.012, 0.03), lampm, seg=8)
    cam = ((0, -5.6, 3.0), (0, 0, 0.95), 45)
s.render.film_transparent = False; preview(OUT + '/era%s.jpg' % which, cam[0], cam[1], W, H, 60, cam[2]); print('DONE')
