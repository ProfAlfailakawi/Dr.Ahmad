import sys; sys.path.insert(0, sys.argv[-1]); from common import *; import random
OUT = sys.argv[-1]; reset(); PREV = os.environ.get('PREV')
# material slots are only numbers for the page's palette: 0 skin 1 hair 2 top 3 trousers 4 shoes 5 collar/paper 6 wood 7 metal 8 seat 9 accent
C = [0xe8b893, 0x33241b, 0x2f8a88, 0x35445c, 0x2a2320, 0xf4efe4, 0xdca868, 0xc9ccd0, 0x2f8a88, 0xe0a63a]
M = [material('m%d' % i, c, 0.6) for i, c in enumerate(C)]
def limb(pts, mat, seg=14):   # a soft tube through points (x, y, z, r); its ends are round
    bm = bmesh.new(); P = [Vector(p[:3]) for p in pts]; T = [(P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized() for i in range(len(P))]; X = T[0].orthogonal().normalized(); rows = []
    for i, p in enumerate(pts):
        if i: X = (T[i - 1].rotation_difference(T[i])) @ X
        Y = T[i].cross(X); r = p[3]
        ks = [(0, 1)]
        if i == 0: ks = [(-0.55 * r, 0.55), (-0.3 * r, 0.9), (0, 1)]
        if i == len(pts) - 1: ks = [(0, 1), (0.3 * r, 0.9), (0.55 * r, 0.55)]
        for off, k in ks: rows.append([bm.verts.new(P[i] + T[i] * off + (X * math.cos(a / seg * math.tau) + Y * math.sin(a / seg * math.tau)) * r * k) for a in range(seg)])
    for A, B in zip(rows, rows[1:]):
        for i in range(seg): bm.faces.new([A[i], A[(i + 1) % seg], B[(i + 1) % seg], B[i]])
    bm.faces.new(rows[0][::-1]); bm.faces.new(rows[-1]); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); o = obj('limb', bm, mat, smooth=False)
    for p in o.data.polygons: p.use_smooth = True
    return o
def body(rings, mat, seg=20):   # torso: (z, y, halfwidth, halfdepth)
    bm = bmesh.new(); R = [[bm.verts.new((w * math.copysign(abs(math.cos(a)) ** 0.8, math.cos(a)), y + d * math.copysign(abs(math.sin(a)) ** 0.9, math.sin(a)), z)) for a in (k / seg * math.tau for k in range(seg))] for z, y, w, d in rings]
    for A, B in zip(R, R[1:]):
        for i in range(seg): bm.faces.new([A[i], A[(i + 1) % seg], B[(i + 1) % seg], B[i]])
    bm.faces.new(R[0][::-1]); bm.faces.new(R[-1]); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); o = obj('body', bm, mat, smooth=False)
    for p in o.data.polygons: p.use_smooth = True
    s = o.modifiers.new('s', 'SUBSURF'); s.levels = s.render_levels = 1; return o
def cap(r, s, z, y, cut, mat, tilt=0.0):   # hair: part of a sphere
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=26, v_segments=18, radius=r); bmesh.ops.rotate(bm, verts=bm.verts, matrix=Matrix.Rotation(tilt, 3, 'X')); geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, cut * r), plane_no=(0, 0.55, 1), clear_inner=True); bmesh.ops.scale(bm, vec=s, verts=bm.verts); o = obj('cap', bm, mat, loc=(0, y, z)); so = o.modifiers.new('t', 'SOLIDIFY'); so.thickness = 0.007; so.offset = 1; return o
def head(kind):   # local origin at the neck; looks to -y (front)
    o = [limb([(0, 0, -0.02, 0.043), (0, 0, 0.05, 0.04)], M[0]), ball(0, -0.004, 0.155, 0.118, M[0], (0.93, 0.98, 1.06), 24), ball(0, -0.118, 0.14, 0.016, M[0], (0.8, 0.8, 1), 10)]
    o += [ball(s * 0.108, 0.005, 0.145, 0.024, M[0], (0.5, 0.8, 1.1), 12) for s in (-1, 1)]
    o += [ball(s * 0.041, -0.108, 0.165, 0.0095, M[1], (1, 0.5, 1.25), 10) for s in (-1, 1)]
    if kind == 0: o += [cap(0.121, (0.97, 1.02, 1.06), 0.163, 0.002, 0.12, M[1], 0.0), ball(0.03, -0.085, 0.262, 0.045, M[1], (1.5, 0.8, 0.55), 14)]
    elif kind == 1: o += [cap(0.122, (0.98, 1.03, 1.05), 0.162, 0.004, 0.05, M[1]), ball(0, 0.125, 0.2, 0.052, M[1], (1, 1, 1), 16), limb([(0, 0.15, 0.2, 0.034), (0, 0.19, 0.12, 0.036), (0, 0.17, 0.02, 0.012)], M[1]), ball(0, 0.128, 0.205, 0.03, M[9], (1.2, 0.6, 1.2), 12)]
    else: o += [cap(0.123, (1.0, 1.04, 1.05), 0.163, 0.006, -0.02, M[1])] + [limb([(s * 0.085, 0.03, 0.2, 0.05), (s * 0.108, 0.045, 0.08, 0.05), (s * 0.095, 0.05, -0.05, 0.04), (s * 0.08, 0.05, -0.12, 0.014)], M[1]) for s in (-1, 1)] + [limb([(0, 0.07, 0.2, 0.08), (0, 0.095, 0.06, 0.082), (0, 0.095, -0.07, 0.07), (0, 0.085, -0.15, 0.02)], M[1])]
    return o
def arm(mat, L=0.17, F=0.15, bend=0.0): return [limb([(0, 0, 0.012, 0.03), (0, 0, -0.02, 0.041), (0, 0, -L * 0.6, 0.035), (0, 0, -L, 0.031)], mat)], [limb([(0, 0, 0.01, 0.028), (0, 0, -0.02, 0.031), (0, 0, -F * 0.72, 0.026), (0, 0, -F, 0.024)], mat), limb([(0, 0, -F + 0.008, 0.02), (0, 0, -F - 0.02, 0.02)], M[0]), ball(0, -0.002, -F - 0.04, 0.03, M[0], (0.62, 0.95, 1.2), 14), limb([(0, -0.018, -F - 0.025, 0.01), (0, -0.036, -F - 0.05, 0.0085)], M[0], 8)]
def chair():
    o = []; seat = poly([(-0.17, -0.17), (0.17, -0.17), (0.185, 0.0), (0.165, 0.17), (-0.165, 0.17), (-0.185, 0.0)], 0.025, M[8], 0, 0, 0.42, 0.011); o.append(seat)
    bm = bmesh.new(); g = [[bm.verts.new((x * (0.17 - 0.012 * j), 0.175 + 0.045 * j / 4 - 0.05 * x * x + 0.03, 0.56 + 0.29 * j / 4)) for x in (-1, -0.5, 0, 0.5, 1)] for j in range(5)]
    for a in range(4):
        for b in range(4): bm.faces.new([g[a][b], g[a][b + 1], g[a + 1][b + 1], g[a + 1][b]])
    bk = obj('back', bm, M[8]); so = bk.modifiers.new('t', 'SOLIDIFY'); so.thickness = 0.02; b = bk.modifiers.new('b', 'BEVEL'); b.width = 0.008; b.segments = 2; o.append(bk)
    for s in (-1, 1): o += [limb([(s * 0.18, -0.19, 0.0, 0.012), (s * 0.15, -0.14, 0.425, 0.012)], M[7], 8), limb([(s * 0.185, 0.21, 0.0, 0.012), (s * 0.15, 0.15, 0.41, 0.012), (s * 0.145, 0.165, 0.5, 0.012), (s * 0.13, 0.215, 0.74, 0.011)], M[7], 8)]
    return o
def student(kind):
    o = [body([(0.43, 0.02, 0.1, 0.09), (0.47, 0.01, 0.125, 0.1), (0.56, 0.0, 0.115, 0.085), (0.68, -0.01, 0.128, 0.088), (0.76, -0.008, 0.118, 0.075), (0.795, 0.0, 0.066, 0.05), (0.81, 0.0, 0.05, 0.045)], M[2])]
    o.append(limb([(0, 0, 0.785, 0.057), (0, 0, 0.812, 0.052)], M[5], 18))
    for s in (-1, 1): o += [limb([(s * 0.062, 0.03, 0.475, 0.06), (s * 0.07, -0.1, 0.482, 0.057), (s * 0.075, -0.24, 0.475, 0.048), (s * 0.076, -0.28, 0.44, 0.043), (s * 0.077, -0.275, 0.3, 0.04), (s * 0.078, -0.27, 0.09, 0.036)], M[3]), ball(s * 0.08, -0.315, 0.042, 0.05, M[4], (0.82, 1.6, 0.72), 14)]
    return o
def teacher():
    o = [body([(0.02, 0.0, 0.05, 0.05), (0.05, 0, 0.05, 0.05)], M[4])] if False else []
    for s in (-1, 1): o += [limb([(s * 0.05, 0, 0.62, 0.055), (s * 0.055, -0.005, 0.38, 0.044), (s * 0.055, 0.0, 0.06, 0.03)], M[0]), ball(s * 0.057, -0.035, 0.032, 0.045, M[4], (0.75, 1.75, 0.62), 14)]
    o.append(body([(0.43, 0, 0.105, 0.085), (0.45, 0, 0.115, 0.095), (0.62, 0.0, 0.135, 0.108), (0.76, 0.0, 0.142, 0.105), (0.86, 0, 0.112, 0.085)], M[3]))
    o.append(body([(0.80, 0, 0.128, 0.1), (0.83, 0, 0.13, 0.1), (0.9, 0, 0.108, 0.083), (1.03, -0.008, 0.134, 0.098), (1.13, -0.004, 0.142, 0.085), (1.19, 0, 0.105, 0.066), (1.225, 0, 0.055, 0.048)], M[2]))
    o.append(poly([(-0.045, 0), (0.045, 0), (0, -0.17)], 0.012, M[5], 0, 0, 0, 0.003)); v = o[-1]; v.rotation_euler = (math.radians(82), 0, 0); v.location = (0, -0.092, 1.195); return o
def wedge():   # a sixth of a hexagonal table: opens like a petal; origin on the inner edge
    r0, r1 = 0.34, 0.86; a = math.radians(29.2); f = lambda r, k: (r * math.tan(a) * k, -(r - r0)); top = [f(r0, -1), f(r0, 1), f(r1, 1), f(r1, -1)]
    o = [poly(top[::-1], 0.034, M[6], 0, 0, 0.6, 0.009), poly([(x * 0.93, y * 0.93 - 0.02) for x, y in top][::-1], 0.03, M[7], 0, 0, 0.568, 0.004)]
    for r, k in ((r0 + 0.07, 1), (r0 + 0.07, -1), (r1 - 0.09, 1), (r1 - 0.09, -1)): x, y = f(r, k * 0.82); o += [limb([(x, y, 0.58, 0.017), (x * 1.02, y * 1.01, 0.02, 0.014)], M[6], 10), cyl(x * 1.02, y * 1.01, 0.012, 0.018, 0.024, M[4], seg=12)]
    return o
def tablet(): return [box(0, 0, 0.008, 0.2, 0.15, 0.014, M[4], 0.006)]
def book(): return [box(0, 0, 0.012, 0.15, 0.2, 0.022, M[9], 0.003, 1), box(0.004, 0, 0.012, 0.148, 0.192, 0.017, M[5], 0.0)]
parts = {}
for i in range(3): parts['head%d' % i] = head(i)
parts['student'] = student(0); u, f = arm(M[2]); parts['uarm'] = u; parts['farm'] = f; parts['chair'] = chair(); parts['wedge'] = wedge(); parts['tablet'] = tablet(); parts['book'] = book(); parts['teacher'] = teacher(); u, f = arm(M[2], 0.21, 0.19); parts['tuarm'] = u; parts['tfarm'] = f
J = {k: join(v, k) for k, v in parts.items()}
if os.environ.get('SAVE'): bpy.ops.wm.save_as_mainfile(filepath=OUT + '/people.blend'); sys.exit()
if PREV:
    world(0xffffff, 1.0); sun((0.5, 0.5, -0.8), 3)
    def put(k, x, y, z, r=(0, 0, 0)): n = J[k].copy(); bpy.context.collection.objects.link(n); n.location = (x, y, z); n.rotation_euler = r; return n
    put('chair', 0, 0, 0); put('student', 0, 0, 0); put('head0', 0, 0, 0.81); put('wedge', 0, -0.75 + 0.0, 0, (0, 0, math.pi)); 
    for s in (-1, 1): put('uarm', s * 0.135, 0, 0.745, (-0.7, s * -0.12, 0)); put('farm', s * 0.155, -0.11, 0.61, (-1.45, 0, 0))
    put('chair', 1.1, 0, 0, (0, 0, 0.6)); put('student', 1.1, 0, 0, (0, 0, 0.6)); put('head1', 1.1, 0, 0.81, (0, 0, 0.6)); put('teacher', 2.1, 0, 0); put('head2', 2.1, 0, 1.235)
    for s in (-1, 1): put('tuarm', 2.1 + s * 0.15, 0, 1.15, (0, s * -0.12, 0)); put('tfarm', 2.1 + s * 0.175, 0, 0.945, (-0.3, 0, 0))
    for o in J.values(): o.location.x += 50
    preview(OUT + '/people.jpg', (2.6, -4.2, 2.3), (1.0, -0.1, 0.6), 640, 410, 14, 55); sys.exit()
w = world(0xffffff, 1.0); print('BAKE')
for k, o in J.items():
    for q in J.values(): q.hide_render = q is not o
    unwrap(o, 0.012); im = bake(o, 256 if k in ('student', 'teacher', 'chair', 'wedge', 'head0', 'head1', 'head2') else 128, 96, '', 'AO', 4); save(im, OUT + '/ao_' + k); dump(o, OUT + '/' + k + '.bin')
print('DONE')
