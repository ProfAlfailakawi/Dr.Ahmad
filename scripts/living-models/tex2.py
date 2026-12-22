# tex2.py name out gain quality [size]: soft-filter a light picture and write it as webp
import numpy as np, sys, subprocess, os
src = open('common.py').read(); g = {}
for name in ('tone', 'denoise', 'png'):
    i = src.index('def ' + name); j = src.find('\ndef ', i + 5); exec('import numpy as np\n' + src[i:j], g)
n, out, gain, q = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4]; it = int(sys.argv[5]) if len(sys.argv) > 5 else 2
a = np.load(n + '.npy').astype(np.float32); print(n, np.percentile(a, [5, 50, 95, 99])); a = (g['denoise'](a, it) if it else a) * gain; g['png'](n + '.png', g['tone'](a)); subprocess.run(['cwebp', '-quiet', '-q', q, '-m', '6', n + '.png', '-o', out]); print(out, os.path.getsize(out))
