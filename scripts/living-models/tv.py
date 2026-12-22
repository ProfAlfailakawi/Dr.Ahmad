import sys; sys.path.insert(0, sys.argv[-1]); from common import *
OUT = sys.argv[-1]; reset(); PREV = os.environ.get('PREV')
wal = material('walnut', 0xa5683a, 0.4, grain='wood', color2=0x5a321a, scale=1.7, coat=0.4); walV = material('walnutv', 0x9a5f34, 0.4, grain='wood', color2=0x54301a, scale=1.7, axis='Z'); cream = material('cream', 0xf3e6c8, 0.45); dark = material('dark', 0x1c1815, 0.6); cloth = material('cloth', 0xb99a68, 0.95, grain='noise', color2=0x8d713f, scale=14); brass = material('brass', 0xe0b25a, 0.3, 1.0)
def rbox(x, y, z, sx, sy, sz, r, mat, seg=6, name='rb'):   # rounded in the front (x, z) plane, soft edges in depth
    pts = []
    for cx, cz, a0 in ((sx / 2 - r, sz / 2 - r, 0), (-sx / 2 + r, sz / 2 - r, 90), (-sx / 2 + r, -sz / 2 + r, 180), (sx / 2 - r, -sz / 2 + r, 270)):
        for k in range(seg + 1): a = math.radians(a0 + 90 * k / seg); pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    o = poly(pts, sy, mat, bevel=0.035, name=name); o.rotation_euler = (math.radians(90), 0, 0); o.location = (x, y + sy / 2, z); return o
B = []; zc = 1.56; FEET = []
B.append(rbox(0, 0, zc, 3.1, 1.35, 2.2, 0.3, wal)); B.append(rbox(0, -0.66, zc, 2.86, 0.12, 1.96, 0.24, cream)); B.append(rbox(-0.38, -0.715, zc, 2.02, 0.07, 1.66, 0.3, walV)); B.append(rbox(-0.38, -0.735, zc, 1.9, 0.07, 1.54, 0.28, dark))
B.append(rbox(0.99, -0.72, zc, 0.62, 0.05, 1.66, 0.1, walV))
for k in range(9): B.append(box(0.99, -0.752, zc - 0.68 + k * 0.074, 0.48, 0.03, 0.03, cream, 0.01))
B.append(box(0.99, -0.742, zc - 0.385, 0.5, 0.012, 0.68, cloth, 0.004))
B.append(rbox(0, 0.72, zc, 2.3, 0.35, 1.5, 0.25, dark))
for x in (-1.15, 1.15):
    for y in (-0.42, 0.42):
        d = Vector((x * 0.2, y * 0.42, -1)).normalized(); top = Vector((x, y, 0.5)); L = 0.47; o = cyl(0, 0, 0, 0.068, L, wal, r2=0.036, seg=16); o.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); o.location = top + d * L / 2; B.append(o); FEET.append((top + d * (L + 0.01), d))
G = [lathe([(0, 0), (0.24, 0), (0.24, 0.05), (0.1, 0.09), (0.07, 0.13), (0, 0.13)], brass, 0, 0.05, zc + 1.09, 28)]
for s, a, L in ((-1, -34, 1.55), (1, 27, 1.75)):
    o = cyl(0, 0, 0, 0.016, L, brass, r2=0.011, seg=10); d = Vector((math.sin(math.radians(a)), 0.0, math.cos(math.radians(a)))); o.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); o.location = Vector((0, 0.05, zc + 1.2)) + d * L / 2; G.append(o); G.append(ball(*(Vector((0, 0.05, zc + 1.2)) + d * L), 0.045, brass, seg=16))
fr = rbox(-0.38, -0.752, zc, 1.93, 0.03, 1.57, 0.29, brass); q = rbox(-0.38, -0.752, zc, 1.85, 0.3, 1.49, 0.26, brass); m = fr.modifiers.new('x', 'BOOLEAN'); m.object = q; m.operation = 'DIFFERENCE'; bpy.context.view_layer.update(); G.append(fr)
for c, d in FEET: o = cyl(0, 0, 0, 0.042, 0.06, brass, r2=0.036, seg=14); o.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); o.location = c; G.append(o)
# bulging screen with clean uv
bm = bmesh.new(); uvl = bm.loops.layers.uv.new('bake'); N, M = 22, 18; W, H, r = 1.84, 1.48, 0.3; g = []
for j in range(M + 1):
    row = []
    for i in range(N + 1):
        u, v = i / N * 2 - 1, j / M * 2 - 1; e = 4.6; k = (abs(u) ** e + abs(v) ** e) ** (1 / e); m0 = max(abs(u), abs(v)); s = m0 / k if k > 0 else 1; row.append(bm.verts.new((u * s * W / 2 - 0.38, -0.775 - 0.085 * (1 - (u * s) ** 2) * (1 - (v * s) ** 2), zc + v * s * H / 2)))
    g.append(row)
for j in range(M):
    for i in range(N):
        f = bm.faces.new([g[j][i], g[j][i + 1], g[j + 1][i + 1], g[j + 1][i]]); f.smooth = True
        for l in f.loops: l[uvl].uv = ((l.vert.co.x + 0.38) / W + 0.5, (l.vert.co.z - zc) / H + 0.5)
SC = obj('screen', bm, material('scr', 0x8fb8c8, 0.1), smooth=False)
def knob(r, h): return [lathe([(0, 0), (r * 1.12, 0), (r * 1.12, h * 0.25), (r, h * 0.35), (r * 0.92, h * 0.95), (r * 0.8, h), (0, h * 0.94)], cream, seg=32), box(0, r * 0.55, h, r * 0.12, r * 0.6, 0.02, dark, 0.004)] + [box(math.cos(a) * r * 0.97, math.sin(a) * r * 0.97, h * 0.62, 0.012, 0.012, h * 0.5, brass, 0.002, 1, rot=(0, 0, a)) for a in (k / 20 * math.tau for k in range(20))]
BODY = join(B, 'tv'); q.hide_render = True; bpy.context.view_layer.update(); GOLD = join(G, 'tvgold'); bpy.data.objects.remove(q); KN = join(knob(0.17, 0.12), 'knob')
print('TV', len(BODY.data.polygons), len(GOLD.data.polygons))
if os.environ.get('SAVE'): bpy.ops.wm.save_as_mainfile(filepath=OUT + '/tv.blend'); sys.exit()
if PREV:
    world(0xeef2f8, 0.8); sun((0.6, 0.6, -0.8), 5); box(0, 0, -0.05, 14, 14, 0.1, material('paper', 0xf3ead8, 0.9), 0); KN.rotation_euler = (math.radians(90), 0, 0); KN.location = (0.99, -0.74, zc + 0.55); preview(OUT + '/tv.jpg', (2.4, -6.6, 3.6), (0, 0, 1.6), 560, 520, 24, 50); sys.exit()
world(0xffffff, 1.0); GOLD.hide_render = SC.hide_render = KN.hide_render = True; unwrap(BODY, 0.003, weight=lambda n, m, c: 0.35 if (n.y > 0.6 or n.z < -0.7) else 1.25 if n.y < -0.6 else 1); im = bake(BODY, 1024, 110, '', margin=5); save(im, OUT + '/tvb')
KN.hide_render = False; BODY.hide_render = True; unwrap(KN, 0.01); im = bake(KN, 256, 90, '', margin=4); save(im, OUT + '/kn')
for o, n in ((BODY, 'tv'), (GOLD, 'tvgold'), (SC, 'screen'), (KN, 'knob')): dump(o, OUT + '/' + n + '.bin')
print('DONE')
