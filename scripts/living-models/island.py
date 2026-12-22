# The electronic classroom: an open laptop whose screen is a chalkboard and whose keys are the classroom floor.
import sys; sys.path.insert(0, sys.argv[-1]); from common import *; import random
OUT = sys.argv[-1]; Q = float(os.environ.get('Q', 1)); reset(); R = random.Random(7)
src = open(OUT + '/room.py').read()
oak = material('oak', 0xd9a566, 0.5, grain='wood', color2=0xb07a3e, scale=1.5); oakV = material('oakv', 0xd9a566, 0.5, grain='wood', color2=0xb07a3e, scale=1.5, axis='Z'); wal = material('wal', 0x8a5631, 0.45, grain='wood', color2=0x5e3619, scale=1.6); walV = material('walv', 0x8a5631, 0.45, grain='wood', color2=0x5e3619, scale=1.6, axis='Z')
alu = material('alu', 0xe6ddcd, 0.42, grain='noise', color2=0xdccfb9, scale=5); well = material('well', 0x1d2c33, 0.6); key = material('key', 0xf4ecdc, 0.5); keyT = material('keyt', 0x2f8a88, 0.5); keyC = material('keyc', 0xd9603f, 0.5); keyG = material('keyg', 0xe6aa3a, 0.5); dark = material('dark', 0x23282d, 0.4); white = material('white', 0xf6f4ee, 0.5)
pot = material('pot', 0xf1e8d8, 0.6); terra = material('terra', 0xc9673f, 0.6, grain='noise', color2=0xb4552f, scale=3); soil = material('soil', 0x3a2618, 1); L1, L2, L3 = material('l1', 0x4f9a2f, 0.6), material('l2', 0x7cbf3c, 0.6), material('l3', 0x2f7430, 0.6)
books = [material('bk%d' % i, c, 0.6) for i, c in enumerate((0xc4553b, 0x2f7f80, 0xe0a63a, 0x35557a, 0xe9dcc2, 0x7b9a4a, 0x9a4a5c))]; paper = material('paper', 0xf6edd8, 0.9)
i = src.index('def case('); j = src.index('ob += case('); exec(src[i:j]); i = src.index('def plant('); j = src.index('ob += plant('); exec(src[i:j])
W, D = 6.3, 3.9; ob = []
# deck: rounded slab, keyboard well, keys
def slab(w, d, h, r, mat, z, bev=0.03, x=0, y=0):
    pts = []
    for cx, cy, a0 in ((w / 2 - r, d / 2 - r, 0), (-w / 2 + r, d / 2 - r, 90), (-w / 2 + r, -d / 2 + r, 180), (w / 2 - r, -d / 2 + r, 270)):
        for k in range(9): a = math.radians(a0 + k * 90 / 8); pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return poly(pts, h, mat, x, y, z, bevel=bev, name='slab')
ob.append(slab(W, D, 0.2, 0.28, alu, 0.0, 0.05)); ob.append(slab(W - 0.36, 2.62, 0.012, 0.12, well, 0.194, 0.002, 0, -0.36))
accent = {(0, 0): keyC, (0, 12): keyT, (4, 0): keyT, (2, 12): keyG, (4, 12): keyC, (3, 0): keyG, (4, 1): keyT}
kx, ky = (W - 0.5) / 13, 2.46 / 5
for r in range(5):
    c = 0
    while c < 13:
        w = 5 if (r == 4 and c == 4) else 1
        m = accent.get((r, c), key); ob.append(box(-W / 2 + 0.25 + (c + w / 2) * kx, 0.87 - (r + 0.5) * ky, 0.235, kx * w - 0.055, ky - 0.055, 0.08, m, 0.028, 2)); c += w
for sx in (-1, 1):   # speaker grilles beside the hinge
    for k in range(16): ob.append(box(sx * (1.0 + k * 0.11), 1.28, 0.202, 0.05, 0.16, 0.006, well, 0.002, 1))
# hinge, lid, frame, chalk tray
hy, hz, tilt = 1.72, 0.2, math.radians(9)
def lid(x, z, sx, sy, sz, mat, bev, dy=0.0): return box(x, hy + math.sin(tilt) * z + math.cos(tilt) * dy, hz + math.cos(tilt) * z - math.sin(tilt) * dy, sx, sy, sz, mat, bev, 3, rot=(-tilt, 0, 0))
ob.append(cyl(0, hy, 0.2, 0.1, 5.2, dark, seg=24, rot=(0, math.radians(90), 0)))
LH = 3.62; ob.append(lid(0, LH / 2 + 0.06, W, 0.13, LH, alu, 0.05, 0.05))
fw = 0.17
for s in (-1, 1): ob.append(lid(s * (W / 2 - 0.1 - fw / 2), LH / 2 + 0.06, fw, 0.1, LH - 0.16, walV, 0.022, -0.05))
for z in (0.15 + fw / 2, LH - 0.02 - fw / 2): ob.append(lid(0, z, W - 0.2, 0.1, fw, wal, 0.022, -0.05))
ob.append(lid(0, 0.31, 3.2, 0.2, 0.045, wal, 0.012, -0.16))
for x, m, l in ((-0.9, white, 0.2), (-0.6, books[2], 0.14), (0.7, white, 0.17), (1.0, books[0], 0.12)): ob.append(cyl(x, hy + 0.05 - 0.21, hz + 0.385, 0.022, l, m, seg=10, rot=(0, math.radians(90), 0.1)))
ob.append(lid(-0.1, 0.37, 0.34, 0.1, 0.075, books[3], 0.015, -0.18))
# desks on the keys
def desk(x, y, a):
    c, s = math.cos(a), math.sin(a); o = []
    def at(px, py): return x + c * px - s * py, y + s * px + c * py
    X, Y = at(0, 0); o.append(box(X, Y, 0.86, 1.02, 0.6, 0.05, oak, 0.02, 3, rot=(0, 0, a))); o.append(box(X, Y, 0.78, 0.9, 0.48, 0.1, oak, 0.008, 1, rot=(0, 0, a)))
    for sx in (-1, 1):
        for sy in (-1, 1): X, Y = at(sx * 0.43, sy * 0.22); o.append(cyl(X, Y, 0.53, 0.026, 0.52, white, r2=0.021, seg=12))
        X, Y = at(sx * 0.43, 0); o.append(box(X, Y, 0.42, 0.03, 0.44, 0.03, white, 0.006, 1, rot=(0, 0, a)))
    return o
DK = [(-1.95, -0.42, 0.24), (0.0, -0.62, 0.0), (1.95, -0.42, -0.24)]
for d in DK: ob += desk(*d)
gx, gy, gz = -2.25, -0.33, 0.885; ob.append(lathe([(0, 0), (0.085, 0), (0.09, 0.015), (0.03, 0.03), (0.016, 0.07), (0, 0.07)], wal, gx, gy, gz)); sea = material('sea', 0x2e7fb0, 0.35, grain='noise', color2=0x57a05a, scale=2.6); ob.append(ball(gx, gy, gz + 0.2, 0.13, sea, seg=24))
bpy.ops.mesh.primitive_torus_add(location=(gx, gy, gz + 0.2), rotation=(math.radians(90), 0.4, 0), major_radius=0.15, minor_radius=0.008, major_segments=36, minor_segments=8); t = bpy.context.object; t.data.materials.append(wal); ob.append(t)
for k, (m, a) in enumerate(((0, 0.1), (2, -0.18), (1, 0.28))): ob.append(box(0.3, -0.52, 0.91 + k * 0.05, 0.3 - k * 0.02, 0.22, 0.045, books[m], 0.008, 2, rot=(0, 0, a))); ob.append(box(0.306, -0.525, 0.91 + k * 0.05, 0.29 - k * 0.02, 0.215, 0.034, paper, 0.001, 1, rot=(0, 0, a)))
ob.append(ball(0.3, -0.52, 1.085, 0.05, books[0], seg=14))
# a low bookcase, plants, a vine over the corner of the lid, a mug of pencils
cs = case(2.55, 1.18, 0.78, 0.62, 1, 1)
for o in cs: o.location.z += 0.2
ob += cs; ob += plant(2.55, 1.16, 0.82, 1.15, 3, 80); ob += plant(-2.72, 1.2, 0.2, 2.1, 5, 130); ob += plant(-2.05, 1.32, 0.2, 1.1, 2, 60)
def onlid(x, z, dy=-0.1): return x, hy + math.sin(tilt) * z + math.cos(tilt) * dy, hz + math.cos(tilt) * z
for k in range(15):
    u = k / 14; x, y, z = onlid(3.05 - 1.75 * u, LH + 0.06 + 0.05 * math.sin(k * 1.7)); ob += leaf_cloud(x, y, z, 17, (0.13, 0.1, 0.09), 0.14, [L1, L2, L3], 40 + k, 0.3, 0.5)
for k in range(13):
    x, y, z = onlid(3.02 - 0.09 * math.sin(k * 1.1), LH - 0.1 - k * 0.16, -0.14); ob += leaf_cloud(x, y, z, int(16 - k * 0.7), (0.1, 0.05, 0.1), 0.13, [L2, L1, L3], 70 + k, 0.5, 0.1)
ob.append(lathe([(0, 0), (0.07, 0), (0.075, 0.17), (0.066, 0.17), (0.06, 0.02), (0, 0.02)], keyT, 2.3, -0.32, 0.885))
for k in range(5): a = k * 1.3; ob.append(cyl(2.3 + 0.03 * math.cos(a), -0.32 + 0.03 * math.sin(a), 1.06, 0.011, 0.26, (books[0], books[2], books[3], books[5], white)[k], seg=8, rot=(0.12 * math.sin(a), 0.12 * math.cos(a), 0)))
isl = join(ob, 'island'); print('ISLAND', len(isl.data.polygons))
# the screen: its own part, and a soft light while baking
glowm = material('scr', 0xcfe6d6, 1, emit=0.55); sc = lid(0, LH / 2 + 0.06, W - 0.52, 0.01, LH - 0.5, glowm, 0.0, -0.035)
world(0xdfe9f5, 0.62); sun((0.62, 0.5, -0.78), 7.5, 0xffd7a2, 0.9)
if os.environ.get('PREV'): preview(OUT + '/island.jpg', (2.6, -8.6, 6.4), (0, 0.2, 1.3), 900, 760, 40, 46); sys.exit()
def W8(n, m, c):
    if n.z < -0.6: return 0.08
    if n.y > 0.7 and m == 'alu': return 0.15
    if m in ('key', 'keyt', 'keyc', 'keyg'): return 1.7 if n.z > 0.5 else 0.35
    if m == 'alu': return 1.3 if n.z > 0.5 else 0.5
    if m in ('l1', 'l2', 'l3'): return 0.7
    return 1.1
unwrap(isl, 0.0016, weight=W8); im = bake(isl, int(1536 * Q), int(160 * Q), '', margin=5); save(im, OUT + '/isl'); dump(isl, OUT + '/island.bin'); print('DONE')
