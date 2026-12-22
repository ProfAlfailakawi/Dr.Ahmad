import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene; s.render.engine = 'CYCLES'
    try:
        p = bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type = 'METAL'; p.get_devices()
        for d in p.devices: d.use = d.type != 'CPU'
        s.cycles.device = 'GPU'
    except Exception as e: print('cpu', e)
    s.view_settings.view_transform = 'Standard'; return s
def srgb(h):
    f = lambda c: c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(f(((h >> k) & 255) / 255) for k in (16, 8, 0)) + (1.0,)
def node(nt, kind): return nt.nodes.new(kind)
def material(name, color, rough=0.6, metal=0.0, grain=None, color2=None, scale=1.0, emit=0.0, coat=0.0, axis='X', bump=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); b.inputs['Roughness'].default_value = rough; b.inputs['Metallic'].default_value = metal; b.inputs['Base Color'].default_value = srgb(color)
    if 'Coat Weight' in b.inputs: b.inputs['Coat Weight'].default_value = coat
    if emit: b.inputs['Emission Color'].default_value = srgb(color); b.inputs['Emission Strength'].default_value = emit
    if grain:
        tc = node(nt, 'ShaderNodeTexCoord'); mp = node(nt, 'ShaderNodeMapping'); nt.links.new(tc.outputs['Object'], mp.inputs['Vector']); ramp = node(nt, 'ShaderNodeValToRGB')
        n = node(nt, 'ShaderNodeTexNoise'); n.inputs['Detail'].default_value = 8; n.inputs['Scale'].default_value = 6 * scale
        if grain == 'wood': s = {'X': (0.12, 1.6, 1.6), 'Y': (1.6, 0.12, 1.6), 'Z': (1.6, 1.6, 0.12)}[axis]; mp.inputs['Scale'].default_value = s; n.inputs['Distortion'].default_value = 0.8
        nt.links.new(mp.outputs['Vector'], n.inputs['Vector']); nt.links.new(n.outputs[0], ramp.inputs['Fac'])
        ramp.color_ramp.elements[0].position = 0.32; ramp.color_ramp.elements[1].position = 0.7; ramp.color_ramp.elements[0].color = srgb(color2 if color2 is not None else color); ramp.color_ramp.elements[1].color = srgb(color)
        nt.links.new(ramp.outputs['Color'], b.inputs['Base Color'])
        if bump:
            bp = node(nt, 'ShaderNodeBump'); bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = 0.02; nt.links.new(n.outputs[0], bp.inputs['Height']); nt.links.new(bp.outputs['Normal'], b.inputs['Normal'])
    return m
def obj(name, bm, mat, bevel=0.0, seg=2, smooth=True, loc=(0, 0, 0), rot=(0, 0, 0)):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); o.location = loc; o.rotation_euler = rot
    if mat: me.materials.append(mat)
    if bevel: b = o.modifiers.new('b', 'BEVEL'); b.width = bevel; b.segments = seg; b.limit_method = 'ANGLE'; b.angle_limit = math.radians(35); b.harden_normals = False
    if smooth:
        for p in me.polygons: p.use_smooth = True
        w = o.modifiers.new('w', 'WEIGHTED_NORMAL'); w.keep_sharp = True
    return o
def box(x, y, z, sx, sy, sz, mat, bevel=0.01, seg=2, rot=(0, 0, 0), name='box'):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((sx, sy, sz, 1))); return obj(name, bm, mat, bevel, seg, loc=(x, y, z), rot=rot)
def cyl(x, y, z, r, h, mat, r2=None, seg=24, bevel=0.0, rot=(0, 0, 0), name='cyl'):
    bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r, radius2=r if r2 is None else r2, depth=h); return obj(name, bm, mat, bevel, 2, loc=(x, y, z), rot=rot)
def ball(x, y, z, r, mat, s=(1, 1, 1), seg=20, name='ball', rot=(0, 0, 0)):
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=max(8, seg // 2 + 2), radius=r); bmesh.ops.scale(bm, vec=s, verts=bm.verts); return obj(name, bm, mat, loc=(x, y, z), rot=rot)
def lathe(pts, mat, x=0, y=0, z=0, seg=32, name='lathe', bevel=0):
    bm = bmesh.new(); rings = []
    for r, h in pts: rings.append([bm.verts.new((r * math.cos(a / seg * math.tau), r * math.sin(a / seg * math.tau), h)) for a in range(seg)] if r > 1e-6 else [bm.verts.new((0, 0, h))])
    for A, B in zip(rings, rings[1:]):
        for i in range(seg):
            j = (i + 1) % seg
            if len(A) == 1 and len(B) == 1: continue
            f = [A[0], B[j], B[i]] if len(A) == 1 else ([A[i], A[j], B[0]] if len(B) == 1 else [A[i], A[j], B[j], B[i]]); bm.faces.new(f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); return obj(name, bm, mat, bevel, loc=(x, y, z))
def poly(pts, h, mat, x=0, y=0, z=0, bevel=0.01, rot=0, name='poly'):
    bm = bmesh.new(); f = bm.faces.new([bm.verts.new((a, b, 0)) for a, b in pts]); r = bmesh.ops.extrude_face_region(bm, geom=[f]); bmesh.ops.translate(bm, vec=(0, 0, h), verts=[v for v in r['geom'] if isinstance(v, bmesh.types.BMVert)]); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); return obj(name, bm, mat, bevel, loc=(x, y, z), rot=(0, 0, rot))
def leaf_cloud(cx, cy, cz, n, spread, size, mats, seed=1, droop=0.0, up=0.3):
    import random; r = random.Random(seed); bms = [bmesh.new() for _ in mats]
    for i in range(n):
        d = Vector((r.gauss(0, 1), r.gauss(0, 1), r.gauss(up, 0.8))).normalized(); p = Vector((cx, cy, cz)) + Vector((d.x * spread[0], d.y * spread[1], d.z * spread[2])) * r.uniform(0.35, 1.0)
        L = size * r.uniform(0.7, 1.3); W = L * 0.42; q = d.to_track_quat('Y', 'Z').to_matrix() @ Matrix.Rotation(r.uniform(-1.2, 1.2), 3, 'Y'); bm = bms[i % len(mats)]
        v = [bm.verts.new(p + q @ Vector(c)) for c in ((0, 0, 0), (-W * 0.8, L * 0.35, 0.12 * L), (0, L * 0.45, 0), (W * 0.8, L * 0.35, 0.12 * L), (-W * 0.55, L * 0.72, 0.06 * L), (W * 0.55, L * 0.72, 0.06 * L), (0, L, -0.18 * L - droop * L))]
        for f in ((0, 2, 1), (0, 3, 2), (1, 2, 4), (2, 3, 5), (2, 6, 4), (2, 5, 6)): bm.faces.new([v[k] for k in f])
    return [obj('leaves', b, m) for b, m in zip(bms, mats)]
def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT'); dg = bpy.context.evaluated_depsgraph_get(); out = []
    for o in objs:
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); me.transform(o.matrix_world); n = bpy.data.objects.new('t', me); bpy.context.collection.objects.link(n); out.append(n)
    for o in objs: bpy.data.objects.remove(o)
    for o in out: o.select_set(True)
    bpy.context.view_layer.objects.active = out[0]; bpy.ops.object.join(); r = bpy.context.view_layer.objects.active; r.name = name; return r
def unwrap(o, margin=0.003, angle=60, weight=None):
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o
    for u in list(o.data.uv_layers): o.data.uv_layers.remove(u)
    o.data.uv_layers.new(name='bake'); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=margin, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    if weight:   # texels go where the eye goes: scale(face normal, material name, centre) -> factor
        bpy.ops.object.mode_set(mode='OBJECT'); bm = bmesh.new(); bm.from_mesh(o.data); uv = bm.loops.layers.uv.active; seen = set(); bm.faces.ensure_lookup_table()
        for f0 in bm.faces:
            if f0.index in seen: continue
            isl = [f0]; seen.add(f0.index); st = [f0]
            while st:
                f = st.pop()
                for l in f.loops:
                    for g in l.edge.link_faces:
                        if g.index in seen: continue
                        a = {tuple(round(c, 5) for c in q[uv].uv) for q in f.loops if q.vert in l.edge.verts}; b = {tuple(round(c, 5) for c in q[uv].uv) for q in g.loops if q.vert in l.edge.verts}
                        if a == b: seen.add(g.index); isl.append(g); st.append(g)
            big = max(isl, key=lambda f: f.calc_area()); k = weight(big.normal, o.data.materials[big.material_index].name, big.calc_center_median())
            if k != 1:
                for f in isl:
                    for l in f.loops: l[uv].uv = l[uv].uv * k
        bm.to_mesh(o.data); bm.free(); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.select_all(action='SELECT')
    try: bpy.ops.uv.pack_islands(margin=margin, rotate=True)
    except Exception as e: print('pack', e)
    bpy.ops.object.mode_set(mode='OBJECT')
def bake(o, size, samples, path, kind='COMBINED', margin=6):
    s = bpy.context.scene; s.cycles.samples = samples; s.cycles.use_denoising = False
    im = bpy.data.images.new('bk', size, size, float_buffer=True); 
    for m in o.data.materials:
        n = m.node_tree.nodes.get('BK') or m.node_tree.nodes.new('ShaderNodeTexImage'); n.name = 'BK'; n.image = im; m.node_tree.nodes.active = n
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); bpy.context.view_layer.objects.active = o; s.render.bake.margin = margin
    if kind == 'AO': bpy.ops.object.bake(type='AO')
    else:
        b = s.render.bake; b.use_pass_direct = b.use_pass_indirect = True; b.use_pass_diffuse = b.use_pass_emit = True; b.use_pass_glossy = False; b.use_pass_transmission = False
        bpy.ops.object.bake(type='COMBINED', pass_filter={'EMIT', 'DIRECT', 'INDIRECT', 'DIFFUSE'})
    return im
def save(im, path, gain=1.0, gray=False):
    import numpy as np; w, h = im.size; a = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(a); a = a.reshape(h, w, 4); a = a[::-1, :, :3] * gain; np.save(path + '.npy', a.astype(np.float16)); return a
def tone(a):   # soft shoulder, then display sRGB
    import numpy as np; a = np.maximum(a, 0); a = np.where(a < 0.6, a, 0.6 + 0.4 * (1 - np.exp(-(a - 0.6) / 0.4))); return np.where(a <= 0.0031308, a * 12.92, 1.055 * np.power(a, 1 / 2.4) - 0.055)
def denoise(a, it=2):
    import numpy as np   # small edge-aware filter (a-trous), keeps sun edges
    g = np.log1p(a * 4)
    for k in range(it):
        st = 1 << k; acc = np.zeros_like(a); ws = np.zeros(a.shape[:2] + (1,), np.float32)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                b = np.roll(a, (dy * st, dx * st), (0, 1)); gb = np.roll(g, (dy * st, dx * st), (0, 1)); w = np.exp(-((g - gb) ** 2).sum(-1, keepdims=True) / 0.02) * ((2 - abs(dx)) * (2 - abs(dy)) / 4); acc += b * w; ws += w
        a = acc / ws; g = np.log1p(a * 4)
    return a
def png(path, a):
    import numpy as np, zlib, struct; a = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8); h, w = a.shape[:2]; raw = np.concatenate([np.zeros((h, 1), np.uint8), a.reshape(h, -1)], 1).tobytes(); ck = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ck(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 0 if a.ndim == 2 else 2, 0, 0, 0)) + ck(b'IDAT', zlib.compress(raw, 5)) + ck(b'IEND', b''))
def dump(o, path, scale=0.1, uv=True, color=False):
    """One mesh as a compact binary our own loader reads: positions int16, normals int8, uv uint16, index. y up."""
    import numpy as np, struct; me = o.data; me.calc_loop_triangles(); L = me.loops; n = len(L)
    vi = np.empty(n, np.int32); L.foreach_get('vertex_index', vi); co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)[vi] * scale
    no = np.empty(n * 3, np.float32); me.corner_normals.foreach_get('vector', no); no = no.reshape(-1, 3)
    P = np.stack([co[:, 0], co[:, 2], -co[:, 1]], -1); Nn = np.stack([no[:, 0], no[:, 2], -no[:, 1]], -1)
    U = np.zeros((n, 2), np.float32)
    if uv and me.uv_layers: u = np.empty(n * 2, np.float32); me.uv_layers[0].uv.foreach_get('vector', u); U = u.reshape(-1, 2)
    ti = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get('loops', ti)
    lo, hi = P.min(0), P.max(0); c = (lo + hi) / 2; r = float((hi - lo).max() / 2) or 1
    q = np.round((P - c) / r * 32767).astype(np.int16); nq = np.round(np.clip(Nn, -1, 1) * 127).astype(np.int8); uq = np.round(np.clip(U, 0, 1) * 65535).astype(np.uint16)
    mi = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get('material_index', mi); lt = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get('loop_total', lt); mv = np.repeat(mi, lt)
    import re; nm = [re.match(r'^m(\d+)$', (m.name if m else '').split('.')[0]) for m in me.materials]
    if nm and all(nm): mv = np.array([int(q.group(1)) for q in nm], np.int32)[mv]
    key = np.concatenate([q.astype(np.int32), nq.astype(np.int32), uq.astype(np.int32), mv[:, None]], 1)
    un, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.reshape(-1); idx = inv[ti].astype(np.uint32); nv = len(un)
    # keep neighbours together for the vertex cache and for compression
    order = np.full(nv, -1, np.int64); seen = 0; flat = idx
    uq1, fi = np.unique(flat, return_index=True); rank = np.argsort(fi); new = np.empty(nv, np.uint32); new[uq1[rank]] = np.arange(len(uq1), dtype=np.uint32); idx = new[flat]; un = un[uq1[rank]]; nv = len(un)
    big = nv > 65535; head = struct.pack('<4sIIIffff', b'LIV1', nv, len(idx), 1 if big else 0, float(c[0]), float(c[1]), float(c[2]), r)
    pad = lambda b: b + b'\0' * (-len(b) % 4)
    body = pad(un[:, 0:3].astype('<i2').tobytes()) + pad(un[:, 3:6].astype('<i1').tobytes()) + un[:, 6:8].astype('<u2').tobytes() + pad(un[:, 8].astype('<u1').tobytes()) + pad(idx.astype('<u4' if big else '<u2').tobytes())
    open(path, 'wb').write(head + body); print('DUMP', path, nv, len(idx) // 3, len(head + body))
def preview(path, loc, look, w=900, h=700, samples=48, lens=50):
    s = bpy.context.scene; cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); bpy.context.collection.objects.link(cam); cam.location = loc; cam.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); cam.data.lens = lens; s.camera = cam
    s.render.resolution_x = w; s.render.resolution_y = h; s.cycles.samples = samples; s.cycles.use_denoising = True; s.render.image_settings.file_format = 'JPEG'; s.render.filepath = path; bpy.ops.render.render(write_still=True); bpy.data.objects.remove(cam)
def sun(direction, strength, color=0xffe0b0, angle=0.6):
    d = bpy.data.lights.new('sun', 'SUN'); d.energy = strength; d.color = srgb(color)[:3]; d.angle = math.radians(angle); o = bpy.data.objects.new('sun', d); bpy.context.collection.objects.link(o); o.rotation_euler = Vector(direction).to_track_quat('-Z', 'Y').to_euler(); return o
def world(color, k):
    w = bpy.data.worlds.new('w'); bpy.context.scene.world = w; w.use_nodes = True; b = next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND'); b.inputs['Color'].default_value = srgb(color); b.inputs['Strength'].default_value = k; return b
