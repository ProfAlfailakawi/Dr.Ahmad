// The living encyclopedia's lecture mode: what arrives from the other side is checked and shown as text only.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { isCode, makeCode, peerName, readCommand, readState } from '../public/living/remote-link.js';

const read = (path) => readFileSync(new URL(`../public/living/${path}`, import.meta.url), 'utf8');

// The code
const codes = new Set(Array.from({ length: 500 }, () => makeCode()));
assert.equal(codes.size, 500, 'codes repeat');
for (const code of codes) { assert.ok(isCode(code), code); assert.match(peerName(code), /^[a-z0-9][a-z0-9-]*[a-z0-9]$/); }
for (const bad of ['1234', '', null, undefined, 'a'.repeat(15), 'a'.repeat(17), 'A'.repeat(16), '<b>aaaaaaaaaaaaa', 'ilo01ilo01ilo01i']) assert.equal(isCode(bad), false, String(bad));
assert.equal(makeCode((bytes) => bytes.map((_, i) => (i % 2 ? 255 : 0))).length, 16, 'uneven bytes are skipped, not kept');

// The projector's state
assert.deepEqual(readState({ type: 'state', title: ' الفصل\n الإلكتروني ', label: 'مجسّم', chapter: 'الباب الأول', free: true, choices: ['أ', 'ب'] }),
  { title: 'الفصل الإلكتروني', label: 'مجسّم', chapter: 'الباب الأول', free: true, choices: ['أ', 'ب'] });
assert.deepEqual(readState({ type: 'state', title: {}, label: 5, free: 'yes', choices: 'abc' }), { title: '', label: '', chapter: '', free: false, choices: [] });
const long = readState({ type: 'state', title: 'م'.repeat(5000), choices: Array(500).fill('خ'.repeat(900)) });
assert.equal(long.title.length, 140); assert.equal(long.choices.length, 12); assert.equal(long.choices[0].length, 80);
for (const other of [null, undefined, 'state', 5, [], {}, { type: 'next' }]) assert.equal(readState(other), null);

// One press on the remote
assert.deepEqual(readCommand({ type: 'next', extra: 1 }), { type: 'next' });
assert.deepEqual(readCommand({ type: 'yaw', v: 99 }), { type: 'yaw', v: 3.14 });
assert.deepEqual(readCommand({ type: 'zoom', v: 0 }), { type: 'zoom', v: 0.6 });
assert.deepEqual(readCommand({ type: 'choice', k: 2 }), { type: 'choice', k: 2 });
for (const bad of [null, 'next', {}, { type: 'other' }, { type: 'yaw', v: '1' }, { type: 'yaw', v: NaN }, { type: 'zoom' }, { type: 'choice', k: 'forEach' }, { type: 'choice', k: -1 }, { type: 'choice', k: 1.5 }, { type: 'choice', k: 99 }]) assert.equal(readCommand(bad), null, JSON.stringify(bad));

// The page uses them, and writes nothing it received as markup
const app = read('app.js');
const lecture = app.slice(app.indexOf('const lecture = {'), app.indexOf('// ------------------------------------------------------------ navigation'));
assert.ok(lecture.length > 1000, 'the lecture section moved');
for (const write of lecture.matchAll(/innerHTML = (`[^`]*`|'[^']*')/g)) {
  const inserted = [...write[1].matchAll(/\$\{([^}]*)\}/g)].map((x) => x[1]);
  assert.ok(inserted.every((x) => x === 'qr'), `only our own picture goes into markup: ${inserted}`);
}
assert.equal((lecture.match(/innerHTML/g) || []).length, [...lecture.matchAll(/innerHTML = (`[^`]*`|'[^']*')/g)].length, 'every innerHTML in the lecture section is a fixed text');
assert.ok(lecture.includes('this.onRemote(readCommand(m))') && lecture.includes('readState(message)') && lecture.includes('isCode(code)'));

// A phone that kept the old files gets the new ones
const page = read('index.html'), worker = read('sw.js');
const version = page.match(/\/living\/app\.js\?v=(\d+)/)[1];
assert.ok(worker.includes(`'app.js?v=${version}'`) && worker.includes(`const CACHE = 'living-v${version}'`), 'the offline copy keeps the same app.js as the page');
assert.ok(worker.includes(app.match(/remote-link\.js\?v=\d+/)[0]), 'the offline copy has remote-link.js');
console.log('living-remote: ok');
