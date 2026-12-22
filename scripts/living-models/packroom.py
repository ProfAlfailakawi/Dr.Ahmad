import struct, json, gzip, sys
out = sys.argv[1]; names = sys.argv[2:]; body = b''; idx = {}
for n in names: b = open(n + '.bin', 'rb').read(); idx[n] = [len(body), len(b)]; body += b
j = json.dumps(idx).encode(); j += b' ' * (-len(j) % 4); raw = b'LIVP' + struct.pack('<I', len(j)) + j + body
open(out, 'wb').write(gzip.compress(raw, 9, mtime=0)); print(out, len(raw), len(gzip.compress(raw, 9)))
