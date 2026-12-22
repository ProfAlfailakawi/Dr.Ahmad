# Page 58: two carved heads that face each other; a window in each shows the brass works of the mind.
import sys; sys.path.insert(0, sys.argv[-1]); from common import *
OUT = sys.argv[-1]; reset(); PREV = os.environ.get('PREV')
clay = material('m0', 0xd9582c, 0.42, grain='noise', color2=0xc24a22, scale=3, coat=0.35); dark = material('m1', 0x3a1a10, 0.7); brassm = material('m2', 0xe0b25a, 0.25, 1.0); wal = material('m3', 0x6a4027, 0.45, grain='wood', color2=0x452613, scale=1.4, coat=0.4)
PROF = [(-0.78, 0), (-0.64, 0.45), (-0.74, 0.95), (-1.12, 1.45), (-1.34, 2.05), (-1.2, 2.72), (-0.7, 3.2), (0.0, 3.37), (0.62, 3.2), (0.98, 2.8), (1.07, 2.4), (1.0, 2.14), (1.18, 1.86), (1.38, 1.62), (1.24, 1.5), (1.06, 1.45), (1.17, 1.3), (1.07, 1.19), (1.15, 1.06), (1.0, 0.93), (1.08, 0.76), (0.92, 0.56), (0.5, 0.5), (0.34, 0.32), (0.42, 0)]
def curve(P, n=7):
    out = []
    for i in range(len(P) - 1):
        a, b, c, d = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
        for k in range(n):
            t = k / n; out.append(tuple(0.5 * (2 * b[q] + (c[q] - a[q]) * t + (2 * a[q] - 5 * b[q] + 4 * c[q] - d[q]) * t * t + (3 * b[q] - a[q] - 3 * c[q] + d[q]) * t ** 3) for q in (0, 1)))
    return out + [P[-1]]
def upright(o, y): o.rotation_euler = (math.radians(90), 0, 0); o.location = (0, y, 0); return o
def apply(o):
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); o.modifiers.clear(); me.transform(o.matrix_world); o.data = me; o.matrix_world = Matrix.Identity(4); bpy.context.view_layer.update(); return o
h = upright(poly(curve(PROF), 1.7, clay, 0, 0, 0, bevel=0), 0.85)
m = h.modifiers.new('r', 'REMESH'); m.mode = 'VOXEL'; m.voxel_size = 0.045; m.use_smooth_shade = True
s = h.modifiers.new('s', 'SMOOTH'); s.factor = 0.5; s.iterations = 16
apply(h)   # swell the cut-out into a carved head: thick in the middle, soft toward its outline
LN = [Vector((x, z)) for x, z in curve(PROF)]; LN = LN[1:-1]
def edge(x, z):
    q = Vector((x, z)); best = 9
    for u, v in zip(LN, LN[1:]):
        w = v - u; t = max(0, min(1, (q - u).dot(w) / max(w.length_squared, 1e-9))); best = min(best, (q - u - w * t).length)
    return best
for v in h.data.vertices:
    k = min(1, edge(v.co.x, v.co.z) / 0.95); f = 0.30 + 0.70 * math.sqrt(max(0, 1 - (1 - k) ** 2)); v.co.y *= f * (1.0 if v.co.z > 0.7 else 0.86 + 0.2 * v.co.z)
s = h.modifiers.new('s2', 'SMOOTH'); s.factor = 0.5; s.iterations = 6
# the window of the mind, cut from both sides so the works can be seen through
win = [(-0.12 + 0.86 * math.cos(a) * (1 + 0.05 * math.cos(3 * a)), 2.32 + 0.70 * math.sin(a) * (1 + 0.06 * math.sin(2 * a))) for a in (k / 64 * math.tau for k in range(64))]
cut = upright(poly(win, 2.4, dark, 0, 0, 0, bevel=0), 1.2); b = h.modifiers.new('b', 'BOOLEAN'); b.operation = 'DIFFERENCE'; b.object = cut; b.solver = 'EXACT'
d = h.modifiers.new('d', 'DECIMATE'); d.ratio = 0.35; bpy.context.view_layer.update(); apply(h); bpy.data.objects.remove(cut)
for p in h.data.polygons: p.use_smooth = True
h.data.set_sharp_from_angle(angle=math.radians(38))
ob = [h]
back = upright(poly([(x * 0.99 - 0.001, z) for x, z in win], 0.05, dark, 0, 0, 0, bevel=0), 0.12); ob.append(back)
def tube(pts, r, mat, closed=True):
    c = bpy.data.curves.new('c', 'CURVE'); c.dimensions = '3D'; c.bevel_depth = r; c.bevel_resolution = 3; sp = c.splines.new('POLY'); sp.points.add(len(pts) - 1); sp.use_cyclic_u = closed
    for q, p in zip(sp.points, pts): q.co = (*p, 1)
    o = bpy.data.objects.new('t', c); bpy.context.collection.objects.link(o); o.data.materials.append(mat); dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); n = bpy.data.objects.new('tube', me); bpy.context.collection.objects.link(n); bpy.data.objects.remove(o); return n
dg = bpy.context.evaluated_depsgraph_get(); rimp = []
for x, z in win:
    ex, ez = -0.12 + (x + 0.12) * 1.03, 2.32 + (z - 2.32) * 1.03; ok, hit, _, _ = h.ray_cast(Vector((ex, -3, ez)), Vector((0, 1, 0))); rimp.append((x, (hit.y if ok else -0.6) - 0.01, z))
rim = tube(rimp, 0.05, brassm)
ob += [lathe([(0, 0), (1.0, 0), (1.03, 0.05), (1.0, 0.12), (0.86, 0.17), (0.82, 0.24), (0, 0.24)], wal, -0.18, 0, -0.24, 64)]
def gear(r, n, t=0.12, y=0.0):
    pts = []
    for k in range(n):
        for f, rr in ((-0.30, r * 0.86), (-0.17, r), (0.17, r), (0.30, r * 0.86)): a = (k + f) / n * math.tau; pts.append((rr * math.cos(a), rr * math.sin(a)))
    g = poly(pts, t, brassm, 0, 0, 0, bevel=0.012); hub = cyl(0, 0, t / 2, r * 0.22, t * 1.9, brassm, seg=24); return join([g, hub], 'gear%d' % n)
H = join(ob, 'mind'); print('MIND', len(H.data.polygons))
red = material('m4', 0xc8402c, 0.4); cream = material('m5', 0xf6ead0, 0.6); wax = material('m6', 0xb3281c, 0.35)
# the aim: a turned target with an arrow in it, on a walnut foot
rings = [(1.0, 0.16, red), (0.80, 0.19, cream), (0.60, 0.22, red), (0.40, 0.25, cream), (0.20, 0.28, red)]; tg = []
for r, t, m in rings: q = lathe([(0, 0), (r, 0), (r + 0.012, 0.02), (r + 0.012, t - 0.02), (r, t), (0, t)], m, 0, 0, 0, 56); q.rotation_euler = (math.radians(90), 0, 0); tg.append(q)
for sx in (-1, 1): tg.append(cyl(sx * 0.42, 0.22, -0.72, 0.045, 1.5, wal, seg=14, rot=(math.radians(-14), sx * math.radians(-9), 0)))
tg.append(cyl(0, 0.55, -0.62, 0.045, 1.7, wal, seg=14, rot=(math.radians(22), 0, 0))); T = join(tg, 'target')
ar = [cyl(0, -0.75, 0, 0.026, 1.1, wal, seg=12, rot=(math.radians(90), 0, 0)), cyl(0, -0.24, 0, 0.055, 0.14, brassm, r2=0.0, seg=14, rot=(math.radians(-90), 0, 0))]
for k in range(3): a = k * math.tau / 3 + 0.5; ar.append(poly([(-1.28, 0.02), (-1.02, 0.02), (-0.98, 0.05), (-1.1, 0.17), (-1.34, 0.17)], 0.012, red, bevel=0)); f = ar[-1]; f.matrix_world = Matrix.Rotation(a, 4, 'Y') @ Matrix(((0, 0, 1, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
AR = join(ar, 'arrow')
# the message: folded paper with a wax seal
W2, H2 = 0.62, 0.40; lt = [box(0, 0, 0, W2 * 2, 0.07, H2 * 2, cream, 0.018, 3)]
def flap(P, y): q = poly(P, 0.018, cream, bevel=0.006); q.rotation_euler = (math.radians(90), 0, 0); q.location = (0, y, 0); return q
lt += [flap([(-W2 + 0.02, -H2 + 0.02), (W2 - 0.02, -H2 + 0.02), (0.06, 0.03), (-0.06, 0.03)], -0.036), flap([(-W2 + 0.01, H2 - 0.01), (-0.05, -0.05), (0.05, -0.05), (W2 - 0.01, H2 - 0.01)][::-1], -0.056)]
sl = [(0.145 * (1 + 0.07 * math.sin(5 * a) + 0.04 * math.sin(8 * a + 1)) * math.cos(a), 0.145 * (1 + 0.07 * math.sin(5 * a) + 0.04 * math.sin(8 * a + 1)) * math.sin(a)) for a in (k / 40 * math.tau for k in range(40))]
q = poly(sl, 0.05, wax, bevel=0.018); q.rotation_euler = (math.radians(90), 0, 0); q.location = (0, -0.07, -0.02); lt.append(q)
bpy.ops.mesh.primitive_torus_add(location=(0, -0.118, -0.02), rotation=(math.radians(90), 0, 0), major_radius=0.085, minor_radius=0.012, major_segments=30, minor_segments=8); q = bpy.context.object; q.data.materials.append(wax); lt.append(q); L = join(lt, 'letter')
G = {'gear%d' % n: gear(r, n) for n, r in ((14, 0.42), (10, 0.30), (8, 0.17))}
rim.name = 'rim'; J = {'mind': H, 'rim': rim, 'target': T, 'arrow': AR, 'letter': L, **G}
if PREV:
    for o in J.values(): o.location.x += 50
    def put(k, x, y, z, r=(0, 0, 0), s=1): n = J[k].copy(); bpy.context.collection.objects.link(n); n.location = (x, y, z); n.rotation_euler = r; n.scale = (s, s, s); return n
    put('mind', 0, 0, 0); put('rim', 0, 0, 0); put('target', 2.6, 0, 1.4); put('arrow', 2.6, -0.28, 1.4, (0.12, 0, 0.1)); put('letter', 2.6, -0.6, 2.9, (0, 0, 0.2)); box(1.8, 0, -0.29, 9, 6, 0.1, cream, 0.0)
    world(0xffffff, 0.7); sun((0.5, 0.6, -0.7), 3.6, 0xfff0d8, 0.6); preview(OUT + '/minds.jpg', (1.6, -8.5, 3.0), (1.5, 0, 1.6), 600, 420, 12, 50); sys.exit()
world(0xffffff, 1.0)
for k, o in J.items():
    if k.startswith('gear') or k == 'rim': unwrap(o, 0.01); dump(o, OUT + '/' + k + '.bin'); import numpy as np; np.save(OUT + '/ao_' + k + '.npy', np.ones((64, 64, 3), np.float16)); continue
    for q in J.values(): q.hide_render = q is not o
    unwrap(o, 0.006); im = bake(o, 512 if k == 'mind' else 256, 64, '', 'AO', 4); save(im, OUT + '/ao_' + k); dump(o, OUT + '/' + k + '.bin')
print('DONE')
