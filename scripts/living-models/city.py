import sys; sys.path.insert(0, sys.argv[-1]); from common import *; import random
OUT = sys.argv[-1]; reset(); PREV = os.environ.get('PREV'); R = random.Random(21); HR = 1.85
# a city cut out of the book itself: page edges on top, deep teal below, a glowing core
pal = [0xf3e8cf, 0xe8d9b4, 0x8fc7bd, 0x4ea79f, 0x2b8583, 0x1a6569, 0x124a52, 0x0d343d]; LM = [material('L%d' % i, c, 0.75) for i, c in enumerate(pal)]
win = material('win', 0xffd58a, 0.5, emit=5.0); cy = material('cy', 0x54e6ff, 0.5, emit=7.0); gold = material('gold', 0xe7b65a, 0.45); path = material('path', 0xcdeee4, 0.6)
def hexp(r, rot=0): return [(r * math.cos(k * math.pi / 3 + rot), r * math.sin(k * math.pi / 3 + rot)) for k in range(6)]
def edge(r, wob, seed, n=72):
    out = []
    for k in range(n):
        a = k / n * math.tau; m = (a % (math.pi / 3)) - math.pi / 6; hx = r * math.cos(math.pi / 6) / math.cos(m); w = wob * (math.sin(a * 3 + seed) + 0.6 * math.sin(a * 5 - seed * 1.7) + 0.35 * math.sin(a * 9 + seed * 0.6)); out.append((math.cos(a) * (hx + w), math.sin(a) * (hx + w)))
    return out
ob = []
def ring(outer, inner, z, h, mat):   # one sheet with an opening
    bm = bmesh.new(); n = len(inner); T = [[bm.verts.new((x, y, zz)) for x, y in P] for zz in (z, z - h) for P in (outer, inner)]
    for i in range(n):
        j = (i + 1) % n; bm.faces.new([T[0][i], T[0][j], T[1][j], T[1][i]]); bm.faces.new([T[1][i], T[1][j], T[3][j], T[3][i]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); o = obj('sheet', bm, mat, 0.012, 2, smooth=False)
    for f in o.data.polygons:
        if f.normal.z < -0.5: f.flip()
    return o
N = 15; z = -0.02
for i in range(N):   # terraces: each page is cut a little further in
    k = i / (N - 1); r = HR * (1.0 - 0.42 * k ** 0.85); h = 0.11 + 0.10 * k; ob.append(ring(edge(HR * 1.06, 0, 0), edge(r, 0.012 + 0.10 * k, 1.3 + i * 0.21), z, h, LM[min(7, int(k * 7.99))])); z -= h + 0.012
FL = z; ob.append(poly(hexp(HR * 1.1), 0.05, LM[7], z=FL - 0.05, bevel=0))
def tower(x, y, w, d, h, rot, i):
    o = []; n = max(4, int(h / 0.085)); base = 3 + i % 3
    for k in range(n):
        t = k / n; s = 1 - 0.10 * (k // 5) if i % 2 else 1 - 0.22 * t; m = LM[max(0, min(7, int(base + 3 - t * (base + 2.6))))]; hh = h / n; b = box(0, 0, 0, w * s, d * s, hh * 0.72, m, 0.012, 1); b.location = (x, y, FL + (k + 0.5) * hh); b.rotation_euler = (0, 0, rot); o.append(b)
        c = box(0, 0, 0, w * s * 0.9, d * s * 0.9, hh * 0.4, win if R.random() < 0.42 else LM[6], 0, 1); c.location = (x, y, FL + (k + 0.95) * hh); c.rotation_euler = (0, 0, rot); o.append(c)
    return o
T = [(-0.52, 0.42, 0.34, 0.30, 2.05), (0.02, 0.62, 0.30, 0.34, 2.45), (0.58, 0.34, 0.34, 0.28, 1.75), (0.62, -0.28, 0.28, 0.3, 1.25), (-0.68, -0.22, 0.28, 0.32, 1.4), (-0.12, -0.02, 0.30, 0.30, 2.75), (0.28, -0.05, 0.22, 0.24, 1.55), (-0.32, -0.6, 0.26, 0.24, 0.85), (0.22, -0.68, 0.3, 0.22, 0.7), (-0.86, 0.12, 0.2, 0.2, 0.9), (0.3, 0.86, 0.22, 0.2, 1.2), (-0.36, 0.88, 0.2, 0.24, 1.35)]
for i, (x, y, w, d, h) in enumerate(T): ob += tower(x, y, w, d, h, 0.2 * (i % 3) - 0.2, i)
for (x, y, w, d, h) in (T[5], T[1]):
    ob.append(cyl(x, y, FL + h + 0.13, 0.014, 0.3, gold, r2=0.004, seg=8)); ob.append(ball(x, y, FL + h + 0.3, 0.028, cy, seg=12))
def bridge(a, b, z0, sag, w=0.075, m=path):
    A, Bv = Vector((*a, 0)), Vector((*b, 0)); n = 14; d = (Bv - A).normalized(); q = Vector((-d.y, d.x, 0)) * w; bm = bmesh.new(); P = []
    for k in range(n + 1): t = k / n; c = A.lerp(Bv, t); zz = FL + z0 + math.sin(t * math.pi) * sag; P.append([bm.verts.new((c.x + q.x * s, c.y + q.y * s, zz + dz)) for s, dz in ((-1, 0), (1, 0), (1, -0.035), (-1, -0.035))])
    for u, v in zip(P, P[1:]):
        for i in range(4): bm.faces.new([u[i], u[(i + 1) % 4], v[(i + 1) % 4], v[i]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); o = [obj('bridge', bm, m, 0, smooth=False)]
    for k in range(1, n, 2): c = A.lerp(Bv, k / n); o.append(box(c.x, c.y, FL + z0 + math.sin(k / n * math.pi) * sag + 0.03, 0.012, w * 1.9, 0.05, gold, 0, rot=(0, 0, math.atan2(d.y, d.x))))
    return o
ob += bridge((-0.12, -0.02), (-1.25, -0.5), 1.18, 0.16); ob += bridge((-0.12, 0.0), (0.62, 0.3), 1.42, 0.12); ob += bridge((0.6, 0.34), (1.32, 0.1), 1.1, 0.12); ob += bridge((-0.5, 0.42), (0.02, 0.62), 1.6, 0.1); ob += bridge((-0.12, -0.05), (0.3, -1.25), 0.72, 0.15); ob += bridge((-0.52, 0.42), (-1.1, 0.85), 1.3, 0.12)
for k in range(5): r = 0.25 + k * 0.27; pts = [(math.cos(a) * r, math.sin(a) * r) for a in (j / 48 * math.tau for j in range(48))]; ob.append(ring([(x * 1.022, y * 1.022) for x, y in pts], pts, FL + 0.03, 0.02, cy))
for k in range(26): a = R.random() * math.tau; r = R.uniform(0.95, 1.25); ob.append(ball(math.cos(a) * r, math.sin(a) * r, FL + 0.05, R.uniform(0.05, 0.09), LM[2 + k % 3], (1, 1, 1.2), 10))
C = join(ob, 'city'); print('CITY', len(C.data.polygons), 'FL', FL)
bpy.context.scene.cycles.max_bounces = 6; world(0xdff4ff, 0.75); sun((0.42, 0.34, -0.86), 4.2, 0xfff0d2, 2.0)
for x, y, zz, p, c in ((0, -0.3, FL + 0.6, 26, 0x4fe3ff), (-0.6, 0.6, FL + 0.9, 12, 0x3ad0e8), (0.7, 0.2, FL + 0.5, 14, 0xffb766)):
    d = bpy.data.lights.new('p', 'POINT'); d.energy = p; d.color = srgb(c)[:3]; d.shadow_soft_size = 0.2; o = bpy.data.objects.new('p', d); bpy.context.collection.objects.link(o); o.location = (x, y, zz)
if PREV: preview(OUT + '/city.jpg', (0.5, -3.4, 4.6), (0, 0, -1.0), 560, 560, 24, 45); sys.exit()
unwrap(C, 0.0016, weight=lambda n, m, c: 0.15 if n.z < -0.7 else 0.35 if math.hypot(c.x, c.y) > HR else 1); im = bake(C, 1024, 160, '', margin=3); save(im, OUT + '/ct'); dump(C, OUT + '/city.bin'); print('DONE')
