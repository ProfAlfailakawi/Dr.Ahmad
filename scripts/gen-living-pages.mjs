// Writes public/living/v3/ready.js: which hand-built scenes exist and the `meta` of each one.
//   node scripts/gen-living-pages.mjs           rewrite the file
//   node scripts/gen-living-pages.mjs --check   fail when it no longer matches the scenes
import { readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
const root = fileURLToPath(new URL('../public/living/v3/', import.meta.url)), file = root + 'ready.js', old = readFileSync(file, 'utf8');
const pages = readdirSync(root + 'pages').map((f) => +(f.match(/^p(\d+)\.js$/)?.[1] || 0)).filter(Boolean).sort((a, b) => a - b), meta = {};
for (const n of pages) {
  const m = readFileSync(`${root}pages/p${n}.js`, 'utf8').match(/export const meta = (\{[\s\S]*?\});/);
  if (!m) throw new Error(`p${n}.js has no literal meta`);
  meta[n] = Function(`return (${m[1]})`)();
}
const out = old.replace(/READY = \[[^\]]*\]/, () => `READY = ${JSON.stringify(pages)}`).replace(/META = \{.*\}(?=;)/s, () => `META = ${JSON.stringify(meta)}`);
if (process.argv.includes('--check')) { if (out !== old) { console.error('ready.js is out of date: run node scripts/gen-living-pages.mjs'); process.exit(1); } console.log(`ready.js matches ${pages.length} scenes`); }
else { writeFileSync(file, out); console.log(`ready.js: ${pages.length} scenes`); }
