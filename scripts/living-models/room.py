import sys; sys.path.insert(0, sys.argv[-1]); from common import *; import random
OUT = sys.argv[-1]; Q = float(os.environ.get('Q', 1)); reset(); R = random.Random(4)
cream = material('cream', 0xf2e6d2, 0.85, grain='noise', color2=0xe6d6bc, scale=1.2); teal = material('teal', 0x2f7f80, 0.8, grain='noise', color2=0x27696c, scale=1.0); trim = material('trim', 0x2b7274, 0.45)
oak = material('oak', 0xd9a566, 0.5, grain='wood', color2=0xb07a3e, scale=1.5); oakV = material('oakv', 0xd9a566, 0.5, grain='wood', color2=0xb07a3e, scale=1.5, axis='Z'); cork = material('cork', 0xc98d55, 0.95, grain='noise', color2=0x9a5f30, scale=9)
dark = material('dark', 0x23282d, 0.4); white = material('white', 0xf6f4ee, 0.5); pot = material('pot', 0xe9e2d4, 0.6); terra = material('terra', 0x2f8a80, 0.5); soil = material('soil', 0x3a2618, 1)
L1, L2, L3 = material('l1', 0x4f9a2f, 0.6), material('l2', 0x7cbf3c, 0.6), material('l3', 0x2f7430, 0.6)
books = [material('bk%d' % i, c, 0.6) for i, c in enumerate((0xc4553b, 0x2f7f80, 0xe0a63a, 0x35557a, 0xe9dcc2, 0x7b9a4a, 0x9a4a5c))]; paper = material('paper', 0xf6edd8, 0.9)
# floor tiles with thin joints
fl = material('floor', 0xcbb79c, 0.55); nt = fl.node_tree; b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); tc = node(nt, 'ShaderNodeTexCoord'); br = node(nt, 'ShaderNodeTexBrick'); br.offset = 0; br.inputs['Color1'].default_value = srgb(0xd3c0a6); br.inputs['Color2'].default_value = srgb(0xc3ae92); br.inputs['Mortar'].default_value = srgb(0x9d8a72); br.inputs['Scale'].default_value = 1; br.inputs['Mortar Size'].default_value = 0.012; br.inputs['Brick Width'].default_value = 0.4; br.inputs['Row Height'].default_value = 0.4; nt.links.new(tc.outputs['Object'], br.inputs['Vector']); nt.links.new(br.outputs['Color'], b.inputs['Base Color'])
W, D, H, T = 5.8, 4.5, 2.55, 0.16; ob = []
ob.append(box(0, 0, -0.06, W + 0.24, D + 0.24, 0.16, cream, 0.03)); ob.append(box(T / 2, -T / 2, 0.026, W - T, D - T, 0.03, fl, 0.004))
# back wall
yb, xl = D / 2 - T / 2, -W / 2 + T / 2
ob.append(box(0, yb, 0.42, W, T, 0.8, cream, 0.01)); ob.append(box(0, yb, 0.82 + (H - 0.82) / 2, W, T - 0.012, H - 0.82, teal, 0.004)); ob.append(box(0, yb, H + 0.03, W + 0.05, T + 0.06, 0.07, cream, 0.012)); ob.append(box(T / 2, yb - T / 2 - 0.012, 0.09, W - T, 0.025, 0.12, white, 0.006)); ob.append(box(T / 2, yb - T / 2 - 0.01, 0.83, W - T, 0.022, 0.05, oak, 0.006))
# left wall with three tall windows
wins = [(-1.45, 1.05), (-0.18, 1.05), (1.09, 1.05)]; z0, z1 = 0.78, 2.2
ob.append(box(xl, 0, z0 / 2 + 0.01, T, D, z0, cream, 0.01)); ob.append(box(xl, 0, (z1 + H) / 2, T, D, H - z1, cream, 0.01)); ob.append(box(xl, -0.08, H + 0.026, T + 0.05, D - 0.1, 0.07, cream, 0.012))
edges = [-D / 2] + sum([[y - w / 2, y + w / 2] for y, w in wins], []) + [D / 2]
for a, c in zip(edges[::2], edges[1::2]): ob.append(box(xl, (a + c) / 2, (z0 + z1) / 2, T, c - a, z1 - z0 + 0.01, cream, 0.006))
for y, w in wins:
    ob.append(box(xl + 0.03, y, z0 + 0.015, T + 0.16, w + 0.1, 0.045, white, 0.012))
    for s in (-1, 1): ob.append(box(xl, y + s * (w / 2 - 0.03), (z0 + z1) / 2, 0.09, 0.06, z1 - z0, trim, 0.008))
    for z in (z0 + 0.05, z1 - 0.03, z0 + (z1 - z0) * 0.67): ob.append(box(xl, y, z, 0.085, w, 0.05, trim, 0.008))
    for q in (-1 / 6, 1 / 6): ob.append(box(xl, y + q * w, (z0 + z1) / 2, 0.06, 0.032, z1 - z0, trim, 0.005))
    ob.append(box(xl, y, z0 + (z1 - z0) * 0.34, 0.06, w, 0.03, trim, 0.005))
# low bookcase in the corner, books, globe, plant
def case(x, y, w, h, n, sh):
    d = 0.34; o = [box(x, y, h - 0.02, w, d, 0.045, oak, 0.008), box(x, y + d / 2 - 0.01, h / 2, w - 0.03, 0.02, h - 0.04, oak, 0.002)]
    for i in range(n + 1): o.append(box(x - w / 2 + 0.02 + i * (w - 0.04) / n, y, h / 2, 0.035, d, h - 0.03, oakV, 0.006))
    for j in range(sh): o.append(box(x, y, 0.07 + j * (h - 0.1) / sh, w - 0.03, d - 0.01, 0.03, oak, 0.005))
    for i in range(n):
        for j in range(sh):
            px = x - w / 2 + 0.05 + i * (w - 0.04) / n; end = px + (w - 0.04) / n - 0.07; z = 0.087 + j * (h - 0.1) / sh; lim = end - R.uniform(0, 0.14)
            while px < lim: t = R.uniform(0.022, 0.05); bh = min((h - 0.1) / sh - 0.05, R.uniform(0.17, 0.26)); o.append(box(px + t / 2, y - 0.04, z + bh / 2, t * 0.92, 0.2, bh, R.choice(books), 0.004, 1)); px += t
    return o
ob += case(-1.62, yb - 0.27, 1.65, 0.86, 3, 2); ob += case(2.35, yb - 0.27, 0.72, 0.72, 1, 1)
gx, gy, gz = -2.2, yb - 0.27, 0.87; ob.append(lathe([(0, 0), (0.09, 0), (0.095, 0.015), (0.03, 0.03), (0.018, 0.08), (0, 0.08)], oak, gx, gy, gz)); sea = material('sea', 0x2e7fb0, 0.35, grain='noise', color2=0x57a05a, scale=2.6); sea.node_tree.nodes; ob.append(ball(gx, gy, gz + 0.235, 0.145, sea, seg=32))
bpy.ops.mesh.primitive_torus_add(location=(gx, gy, gz + 0.235), rotation=(math.radians(90), 0.3, 0), major_radius=0.165, minor_radius=0.009, major_segments=40, minor_segments=8); t = bpy.context.object; t.data.materials.append(oak); ob.append(t)
def plant(x, y, z, s, seed, n=70): return [lathe([(0, 0), (0.075 * s, 0), (0.1 * s, 0.15 * s), (0.107 * s, 0.155 * s), (0.107 * s, 0.175 * s), (0.092 * s, 0.175 * s), (0.088 * s, 0.15 * s), (0, 0.15 * s)], terra if seed % 2 else pot, x, y, z), cyl(x, y, z + 0.15 * s, 0.088 * s, 0.012, soil)] + leaf_cloud(x, y, z + 0.2 * s, n, (0.17 * s, 0.17 * s, 0.24 * s), 0.13 * s, [L1, L2, L3], seed, 0.25, 0.8)
ob += plant(-1.05, yb - 0.27, 0.86, 1.0, 2); ob += plant(2.35, yb - 0.27, 0.72, 1.35, 3, 90); ob += plant(-2.42, -1.85, 0.03, 2.2, 5, 120)
# hanging vine at the first window
hv = (-2.52, -0.82, 2.02); ob.append(lathe([(0, 0), (0.08, 0.01), (0.12, 0.12), (0.125, 0.14), (0, 0.13)], pot, *hv)); ob += leaf_cloud(hv[0], hv[1], hv[2] + 0.14, 60, (0.18, 0.2, 0.12), 0.11, [L1, L2, L3], 8, 0.3, 0.5)
for k in range(7):
    a = k * 0.9; ob += leaf_cloud(hv[0] + 0.1 * math.cos(a), hv[1] + 0.13 * math.sin(a), hv[2] - 0.28 - 0.07 * (k % 4), 16, (0.05, 0.05, 0.36 + 0.05 * (k % 3)), 0.075, [L2, L1], 20 + k, 0.4, 0)
# hexagon shelf, cork boards with notes, board frame, projector, clock
hx, hz = -2.18, 1.72
for i in range(6): a = i * math.pi / 3 + math.pi / 6; ob.append(box(hx + 0.235 * math.cos(a), yb - 0.17, hz + 0.235 * math.sin(a), 0.035, 0.2, 0.3, oak, 0.006, rot=(0, -a, 0)))
px = hx - 0.13
for t, h, m in ((0.05, 0.2, 0), (0.04, 0.24, 2), (0.055, 0.21, 1), (0.04, 0.18, 5)): ob.append(box(px + t / 2, yb - 0.16, hz - 0.185 + h / 2, t * 0.92, 0.14, h, books[m], 0.004)); px += t
def corkb(x, w, h, z, n):
    o = [box(x, yb - T / 2 - 0.02, z, w, 0.03, h, cork, 0.002)] + [box(x, yb - T / 2 - 0.025, z + s * h / 2, w + 0.06, 0.05, 0.05, oak, 0.008) for s in (-1, 1)] + [box(x + s * w / 2, yb - T / 2 - 0.025, z, 0.05, 0.05, h + 0.05, oakV, 0.008) for s in (-1, 1)]
    for i, (a, c, m) in enumerate(n): o.append(box(x + a * w, yb - T / 2 - 0.041, z + c * h, w * 0.33, 0.006, w * 0.33, (paper, books[2], books[5], books[1])[m], 0.002, 1, rot=(0, R.uniform(-0.08, 0.08), 0)))
    return o
ob += corkb(-1.42, 0.62, 0.72, 1.62, [(-0.22, 0.24, 0), (0.22, 0.2, 1), (-0.2, -0.24, 2), (0.23, -0.22, 0)]); ob += corkb(2.32, 0.52, 0.72, 1.62, [(-0.18, 0.22, 3), (0.2, -0.18, 0)])
bx, bz, bw, bh = 0.52, 1.52, 2.3, 1.3
for s in (-1, 1): ob.append(box(bx, yb - T / 2 - 0.045, bz + s * (bh / 2 + 0.03), bw + 0.16, 0.09, 0.08, dark, 0.016)); ob.append(box(bx + s * (bw / 2 + 0.04), yb - T / 2 - 0.045, bz, 0.08, 0.09, bh + 0.1, dark, 0.016))
ob.append(box(bx, yb - T / 2 - 0.02, bz, bw, 0.03, bh, dark, 0)); ob.append(box(bx, yb - T / 2 - 0.1, bz - bh / 2 - 0.08, 1.0, 0.09, 0.03, dark, 0.008))
ob.append(box(bx, yb - 0.3, H - 0.12, 0.42, 0.34, 0.13, white, 0.03)); ob.append(box(bx, yb - 0.12, H - 0.06, 0.1, 0.2, 0.06, dark, 0.01)); ob.append(cyl(bx - 0.1, yb - 0.48, H - 0.12, 0.045, 0.03, dark, rot=(math.radians(90), 0, 0)))
room = join(ob, 'room'); print('ROOM tris', len(room.data.polygons))
# bring the light in: low sun from the left through the windows, blue sky, warm bounce; a glowing garden outside
bg = world(0xdfe9f5, 0.75); garden = material('garden', 0xcfe08a, 1, emit=0.0); s = sun((0.86, 0.12, -0.52), 0.0, 0xffd49a, 0.5)
bk = box(xl, 0, H + 3.05, 0.02, 14, 6, cream, 0); [setattr(bk, k, False) for k in ('visible_camera', 'visible_diffuse', 'visible_glossy', 'visible_transmission')]
if os.environ.get('SAVE'): bpy.ops.wm.save_as_mainfile(filepath=OUT + '/room.blend'); sys.exit()
if os.environ.get('PREV'):
    s.data.energy = 14; preview(OUT + '/room.jpg', (5.6, -7.4, 6.2), (0, 0, 0.75), 900, 760, 40, 46); sys.exit()
def W8(n, m, c):
    if n.z < -0.7 or n.y > 0.8 or n.x < -0.8 and c.x < -2.5: return 0.12
    if m == 'floor': return 2.3 if n.z > 0.5 else 0.3
    if m in ('l1', 'l2', 'l3'): return 0.8
    if m == 'teal' and n.y < -0.5: return 1.5
    if m == 'cream': return 1.0 if n.x > 0.5 or n.y < -0.5 else 0.5
    return 1.2
unwrap(room, 0.0018, weight=W8)
im = bake(room, int(1536 * Q), int(160 * Q), '', margin=5); save(im, OUT + '/room_dull')
s.data.energy = 14.0; im = bake(room, int(1536 * Q), int(160 * Q), '', margin=5); save(im, OUT + '/room_sun')
dump(room, OUT + '/room.bin'); print('DONE')
