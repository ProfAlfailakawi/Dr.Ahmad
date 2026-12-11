// The native shell (DuoRail.attributeScript) sets data-duo-rail="1" when a web tab on iPhone Duo closed starts
// below the rail bar; the page must then drop its own top inset, and change nothing without the attribute.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';

const css = readFileSync(new URL('../src/duo.css', import.meta.url), 'utf8');
const rail = css.indexOf(':root[data-duo-rail="1"] { --duo-safe-top: 0px; }');
const duo = css.indexOf('html[data-device="duo"] {');
assert.ok(rail > 0, 'the data-duo-rail rule is missing');
assert.ok(duo >= 0 && rail > duo, 'the rail rule must follow the Duo root rule');
assert.equal(css.match(/data-duo-rail/g)?.length, 2, 'the attribute is used for nothing else');

// One search per screen: the shell sets data-native-search where its own search sits on the same screen
// (DuoRail.pageDropsSearch); only then does the top bar's search button go, and nothing else.
const signature = readFileSync(new URL('../src/design/signature.css', import.meta.url), 'utf8');
const ui = readFileSync(new URL('../src/components/ui.tsx', import.meta.url), 'utf8');
assert.ok(signature.includes('html[data-native-shell][data-native-search] .site-nav .site-nav-search{display:none!important}'), 'the native-search rule is missing');
assert.equal(signature.match(/data-native-search/g)?.length, 2, 'data-native-search hides the top-bar search only');
assert.equal(ui.match(/site-nav-search/g)?.length, 1, 'exactly one top-bar search button carries the hook (the Arabic one)');
assert.ok(/aria-label="مركز البحث الموحد"[\s\S]{0,120}className=\{`site-nav-search /.test(ui), 'the hook sits on the Arabic top-bar search button');
console.log('duo-rail: ok');
