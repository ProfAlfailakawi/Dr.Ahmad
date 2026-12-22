import numpy as np, sys, subprocess, types
src = open('common.py').read(); g = {}
import re
for name in ('tone', 'denoise', 'png'):
    i = src.index('def ' + name); j = src.find('\ndef ', i + 5); exec('import numpy as np\n' + src[i:j], g)
for n, gain in (('dull', 1.35), ('sun', 0.78)):
    a = np.load(f'room_{n}.npy').astype(np.float32); print(n, np.percentile(a, [5, 50, 95, 99])); a = g['denoise'](a, 2) * gain; g['png'](f'room_{n}.png', g['tone'](a)); subprocess.run(['cwebp', '-quiet', '-q', '80', '-m', '6', f'room_{n}.png', '-o', f'room_{n}.webp'])
