import sys; sys.path.insert(0, sys.argv[-1]); from common import *; import random
from mathutils import noise
OUT = sys.argv[-1]; reset(); R = random.Random(11); PREV = os.environ.get('PREV')
bark = material('bark', 0x8a6242, 0.85, grain='wood', color2=0x4c3120, scale=2.2, axis='Z', bump=0.6); L = [material('l1', 0x5aa832, 0.55), material('l2', 0x79b83a, 0.55), material('l3', 0x357f33, 0.55), material('l4', 0x9fc646, 0.55)]
def smoothpath(P, n):   # Catmull-Rom through (x, y, z, r)
    out = []; Q = [P[0]] + P + [P[-1]]
    for i in range(1, len(Q) - 2):
        for k in range(n):
            t = k / n; out.append(tuple(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3) for a, b, c, d in zip(Q[i - 1], Q[i], Q[i + 1], Q[i + 2])))
    return out + [P[-1]]
def frames(P):
    V = [Vector(p[:3]) for p in P]; T = [(V[min(i + 1, len(V) - 1)] - V[max(i - 1, 0)]).normalized() for i in range(len(V))]; X = Vector((0, -1, 0)); X = (X - T[0] * X.dot(T[0])).normalized(); F = []
    for i in range(len(V)):
        if i: X = T[i - 1].rotation_difference(T[i]) @ X; X = (X - T[i] * X.dot(T[i])).normalized()
        F.append((V[i], T[i], X.copy(), T[i].cross(X)))
    return F
def rad(p, a, flute): 
    n = noise.noise(Vector((p[0] * 3 + math.cos(a) * 1.4, p[1] * 3 + math.sin(a) * 1.4, p[2] * 1.3))); return p[3] * (1 + flute * (0.09 * math.sin(a * 5 + p[2]) + 0.05 * math.sin(a * 9 - p[2] * 2)) + 0.16 * n)
def tube(P, seg, flute=0.0):
    bm = bmesh.new(); rows = []
    for p, (c, t, x, y) in zip(P, frames(P)): rows.append([bm.verts.new(c + (x * math.cos(a) + y * math.sin(a)) * rad(p, a, flute)) for a in (k / seg * math.tau for k in range(seg))])
    for A, B in zip(rows, rows[1:]):
        for i in range(seg): bm.faces.new([A[i], A[(i + 1) % seg], B[(i + 1) % seg], B[i]])
    bm.faces.new(rows[-1]); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); o = obj('wood', bm, bark, smooth=False)
    for p in o.data.polygons: p.use_smooth = True
    return o
trunk = smoothpath([(0, 0, -0.05, 0.46), (0.02, 0, 0.22, 0.30), (0.09, 0.02, 0.8, 0.235), (-0.05, 0.03, 1.5, 0.21), (0.02, 0.0, 2.2, 0.23)], 8)
HANG = [(-1.86, -0.75, 2.2), (-1.18, -1.45, 1.6), (-0.42, -1.72, 2.25), (0.46, -1.78, 1.55), (1.16, -1.42, 2.2), (1.88, -0.72, 1.65)]
top = trunk[-1]; limbs = []; wood = [tube(trunk, 26, 1.0)]; tips = []
for i, (x, y, z) in enumerate(HANG):
    st = trunk[-1 - (i % 3) * 3]; a = [(st[0], st[1], st[2] - 0.08, 0.13), (st[0] + x * 0.22, st[1] + y * 0.2, st[2] + 0.34, 0.115), (x * 0.62, y * 0.62, max(z + 0.5, 2.62), 0.075), (x * 0.9, y * 0.9, z + 0.5, 0.045), (x, y, z + 0.36, 0.024)]; p = smoothpath(a, 6); limbs.append(p); wood.append(tube(p, 12, 0.5)); small = [p2[-7] for p2 in limbs]; tips = []
for a, h, d, r in ((0.3, 3.9, 0.85, 0.12), (1.5, 3.7, 1.15, 0.1), (2.6, 3.85, 1.0, 0.1), (3.9, 4.15, 0.4, 0.12), (5.5, 3.95, 0.7, 0.1), (0.95, 3.2, 1.5, 0.08), (2.2, 3.25, 1.45, 0.08), (4.6, 4.4, 0.2, 0.12)):
    e = (math.cos(a) * d, math.sin(a) * d * 0.8, h); p = smoothpath([(top[0], top[1], top[2] - 0.1, r + 0.03), (e[0] * 0.3, e[1] * 0.3, top[2] + (h - top[2]) * 0.4, r), (e[0] * 0.75, e[1] * 0.75, top[2] + (h - top[2]) * 0.78, r * 0.6), (*e, 0.02)], 5); wood.append(tube(p, 9, 0.4)); tips += [p[-1], p[-5]]
    for s in (-1, 1):
        q = p[-6]; b = a + s * 0.8; w = smoothpath([(q[0], q[1], q[2], r * 0.5), (q[0] + math.cos(b) * 0.3, q[1] + math.sin(b) * 0.3, q[2] + 0.2, r * 0.32), (q[0] + math.cos(b) * 0.6, q[1] + math.sin(b) * 0.55, q[2] + 0.32, 0.014)], 4); wood.append(tube(w, 7)); tips.append(w[-1])
roots = []
for i in range(9):
    a = i / 9 * math.tau + 0.2; Lr = 1.25 + 0.55 * R.random() + (0.25 if math.sin(a) < 0 else 0); w = R.uniform(-0.35, 0.35); f = lambda d, k: (math.cos(a + w * k) * d, math.sin(a + w * k) * d)
    p = smoothpath([(*f(0.06, 0), 0.34, 0.15), (*f(0.34, 0), 0.13, 0.135), (*f(0.68, 0.5), 0.035, 0.095), (*f(Lr * 0.75, 0.9), 0.012, 0.055), (*f(Lr, 1.5), -0.01, 0.014)], 6); roots.append(p); wood.append(tube(p, 12, 0.6))
# leaves: clusters at every tip, denser on the crown
lv = []
for i, t in enumerate(tips): lv += leaf_cloud(t[0], t[1], t[2] + 0.1, 34, (0.5, 0.46, 0.34), 0.25, L, 100 + i, 0.12, 0.35)
for i, t in enumerate(small): lv += leaf_cloud(t[0], t[1], t[2] + 0.12, 16, (0.34, 0.26, 0.16), 0.2, L, 300 + i, 0.12, 0.6)
lv += leaf_cloud(0, 0.15, 3.8, 360, (1.3, 1.05, 0.72), 0.25, L, 5, 0.12, 0.3)
W = join(wood, 'wood'); LV = join(lv, 'leaves')
print('WOOD', len(W.data.polygons), 'LEAVES', len(LV.data.polygons))
# copper circuit traces: root → trunk → limb, with 45° jogs around the trunk; uv.x runs along the current
copper = material('copper', 0xe08a4a, 0.3, 1.0); bm = bmesh.new(); uvl = bm.loops.layers.uv.new('bake'); TR = []
def ribbon(pts, i, r=0.017, u0=0.0, u1=1.0):
    n = len(pts); ln = [0]
    for a, b in zip(pts, pts[1:]): ln.append(ln[-1] + (b - a).length)
    P = [(*p, r) for p in pts]; rows = [[bm.verts.new(c + (x * math.cos(k / 6 * math.tau) + y * math.sin(k / 6 * math.tau)) * r) for k in range(6)] for c, t, x, y in frames(P)]
    for j, (A, B) in enumerate(zip(rows, rows[1:])):
        for k in range(6):
            f = bm.faces.new([A[k], A[(k + 1) % 6], B[(k + 1) % 6], B[k]]); f.smooth = True; f.material_index = i
            for l, m in zip(f.loops, (0, 0, 1, 1)): l[uvl].uv = (u0 + (u1 - u0) * ln[j + m] / ln[-1], (i + 0.5) / 8)
def pad(c, r, i, u):
    q = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=r, matrix=Matrix.Translation(c))
    for f in {f for v in q['verts'] for f in v.link_faces}:
        f.material_index = i; f.smooth = True
        for l in f.loops: l[uvl].uv = (u, (i + 0.5) / 8)
def on(P, j, ang, fl, lift=1.05): c, t, x, y = frames(P)[j]; return c + (x * math.cos(ang) + y * math.sin(ang)) * (rad(P[j], ang, fl) * lift + 0.004)
for i, lp in enumerate(limbs):
    rt = min(roots, key=lambda q: abs(math.atan2(q[-1][1], q[-1][0]) - (-math.pi / 2 + (i - 2.5) * 0.52)) % math.tau); a0 = (i - 2.5) * 0.30; pts = []
    for lane in (0,): pts += [on(rt, j, math.pi / 2 if False else 0, 0.6) if False else Vector((rt[j][0], rt[j][1], rt[j][2] + rt[j][3] * 1.12 + 0.012)) for j in range(len(rt) - 1, 7, -1)]
    seg = len(trunk); jog = R.choice((9, 13, 17))
    for j in range(5, seg - 4): pts.append(on(trunk, j, a0 * (1.35 if j < jog else 0.95) + (0.10 if (j // 5) % 2 else -0.04), 1.0))
    for j in range(4, len(lp)): c, t, x, y = frames(lp)[j]; up = Vector((0, -0.8, 0.6)); up = (up - t * up.dot(t)).normalized(); pts.append(c + up * (lp[j][3] * 1.12 + 0.008))
    ribbon(pts, i); pad(pts[0], 0.05, i, 0.0); pad(pts[len(pts) // 2], 0.032, i, 0.5); pad(pts[-1], 0.035, i, 1.0)
    # traces that leave the roots and run on the paper like a printed circuit
    e = pts[0]; d = Vector((e.x, e.y, 0)).normalized(); s = 1 if i % 2 else -1; q = Vector((-d.y, d.x, 0)) * s; ribbon([Vector((e.x, e.y, 0.012)) - d * 0.25 + q * 0.12, Vector((e.x, e.y, 0.012)) + d * 0.1 + q * 0.12, Vector((e.x, e.y, 0.012)) + d * 0.22 + q * 0.26, Vector((e.x, e.y, 0.012)) + d * 0.5 + q * 0.26], 6, 0.014); pad(Vector((e.x, e.y, 0.012)) + d * 0.5 + q * 0.26, 0.04, 6, 0.6)
T = obj('traces', bm, copper, smooth=False); 
for k in range(6): T.data.materials.append(copper)
w = world(0xe4eefb, 0.85); s = sun((0.62, 0.42, -0.86), 6.5, 0xffe2b4, 1.2); fl = box(0, 0, -0.06, 14, 14, 0.1, material('paper', 0xf3ead8, 0.9), 0)
if PREV:
    preview(OUT + '/tree.jpg', (2.2, -8.6, 4.4), (0, 0, 1.75), 640, 640, 20, 50); sys.exit()
T.hide_render = True
unwrap(W, 0.002); im = bake(W, 1024, 120, '', margin=4); save(im, OUT + '/tw')
unwrap(LV, 0.0012, 80); im = bake(LV, 1024, 90, '', margin=2); save(im, OUT + '/tl')
dump(W, OUT + '/wood.bin'); dump(LV, OUT + '/leaves.bin'); dump(T, OUT + '/traces.bin'); print('DONE')
