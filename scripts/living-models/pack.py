# python pack.py out.bin atlas.webp SIZE name... : one file of meshes; their AO pictures go into one atlas (uv rewritten)
import sys, os, struct, json, subprocess, numpy as np; sys.path.insert(0, '.')
import zlib
def png(path, a):
    a = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8); h, w = a.shape[:2]; raw = np.concatenate([np.zeros((h, 1), np.uint8), a.reshape(h, -1)], 1).tobytes(); ck = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ck(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 0 if a.ndim == 2 else 2, 0, 0, 0)) + ck(b'IDAT', zlib.compress(raw, 5)) + ck(b'IEND', b''))
out, atlas, size = sys.argv[1], sys.argv[2], int(sys.argv[3]); names = sys.argv[4:]
ims = []
for n in names:
    a = np.load('ao_' + n + '.npy').astype(np.float32)[..., 0]
    for k in range(1):
        a = (np.roll(a, 1, 0) + np.roll(a, -1, 0) + np.roll(a, 1, 1) + np.roll(a, -1, 1) + 2 * a) / 6
    ims.append(a)
order = sorted(range(len(names)), key=lambda i: -ims[i].shape[0]); A = np.ones((size, size), np.float32); x = y = row = 0; place = {}
for i in order:
    s = ims[i].shape[0]
    if x + s > size: x = 0; y += row; row = 0
    A[y:y + s, x:x + s] = ims[i]; place[names[i]] = (x / size, y / size, s / size); row = max(row, s); x += s
H = y + row; hh = 1
while hh < H: hh *= 2
A = A[:hh]; png('t.png', A); subprocess.run(['cwebp', '-quiet', '-q', '78', 't.png', '-o', atlas]); print('atlas', size, hh, os.path.getsize(atlas))
body = b''; idx = {}
for n in names:
    b = bytearray(open(n + '.bin', 'rb').read()); nv, ni, big = struct.unpack_from('<III', b, 4); p = 32; pad = lambda k: (k + 3) & ~3; u0 = p + pad(nv * 6) + pad(nv * 3); uv = np.frombuffer(bytes(b[u0:u0 + nv * 4]), '<u2').reshape(-1, 2).astype(np.float64) / 65535; px, py, s = place[n]
    U = px + uv[:, 0] * s; Vv = 1 - (py + (1 - uv[:, 1]) * s) * size / hh; uv = np.round(np.stack([U, Vv], 1) * 65535).astype('<u2'); b[u0:u0 + nv * 4] = uv.tobytes(); idx[n] = [len(body), len(b)]; body += bytes(b)
j = json.dumps(idx).encode(); j += b' ' * (-len(j) % 4); raw = b'LIVP' + struct.pack('<I', len(j)) + j + body; open(out, 'wb').write(raw); print(out, len(raw), 'gz', len(zlib.compress(raw, 9)))
